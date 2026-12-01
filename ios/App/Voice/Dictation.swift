// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import AVFoundation
import Speech
import SwiftUI

/// Speaking a note, with on-device recognition only (docs/design-decisions.md,
/// "Voice-first new notes"): the recognizer is asked to stay on the phone
/// (`requiresOnDeviceRecognition`), and where it can't, there is no voice at
/// all, never a fallback to Apple's servers. Audio goes from the microphone
/// to the recognizer in memory and is never written anywhere.
@MainActor
final class Dictation: ObservableObject {
    enum State: Equatable {
        case idle
        case listening
        /// No on-device recognizer for this language on this phone.
        case unavailable
        /// The microphone or speech recognition was refused.
        case noPermission
        case failed
    }

    @Published private(set) var state: State = .idle
    /// The words heard so far in this stretch of listening.
    @Published private(set) var partial = ""

    private let recognizer = SFSpeechRecognizer(locale: Locale.current)
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var onText: ((String) -> Void)?

    /// Whether this phone can recognize speech without the network.
    var available: Bool { recognizer?.supportsOnDeviceRecognition == true }

    /// Starts listening; each finished stretch of speech goes to `onText`.
    func start(onText: @escaping (String) -> Void) {
        guard state != .listening else { return }
        guard available, let recognizer else {
            state = .unavailable
            return
        }
        self.onText = onText
        Task {
            guard await Self.permitted() else {
                state = .noPermission
                return
            }
            do {
                try begin(with: recognizer)
            } catch {
                finish()
                state = .failed
            }
        }
    }

    /// Stops listening and hands over what was heard.
    func stop() {
        request?.endAudio()
        finish()
        if state == .listening { state = .idle }
    }

    private func begin(with recognizer: SFSpeechRecognizer) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        let request = SFSpeechAudioBufferRecognitionRequest()
        // Never Apple's servers: without an on-device recognizer, no voice.
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        self.request = request
        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        try engine.start()
        partial = ""
        state = .listening
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    self.partial = result.bestTranscription.formattedString
                    if result.isFinal { self.deliver() }
                }
                if error != nil {
                    self.deliver()
                    self.finish()
                    if self.state == .listening { self.state = .idle }
                }
            }
        }
    }

    private func deliver() {
        let heard = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        partial = ""
        if !heard.isEmpty { onText?(heard) }
    }

    private func finish() {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        task?.finish()
        task = nil
        request = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func permitted() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}

/// Spoken words added to a note's text, after a space.
func appendSpoken(_ text: String, _ spoken: String) -> String {
    [text.trimmingCharacters(in: .whitespacesAndNewlines), spoken].filter { !$0.isEmpty }.joined(separator: " ")
}

/// The voice choices, kept on this device (Android's `voiceFirst` and
/// `voiceIntroSeen`).
enum VoiceSettings {
    static let firstKey = "privacy.voice_first"
    static let introSeenKey = "voice.intro_seen"

    /// Whether a note opens listening: a new note, after the first-use card,
    /// by the mic button (`startVoice`) or else the user's default.
    static func startsListening(isNew: Bool, startVoice: Bool?, voiceFirst: Bool, introSeen: Bool) -> Bool {
        isNew && introSeen && (startVoice ?? voiceFirst)
    }

    /// "New notes start with voice", the Privacy Center's pair. Voice is the
    /// private choice (keyboards see typing; on-device voice is seen by no
    /// one), so it's the default; neither side creates anything to clean up.
    static let toggle = PrivacyToggle(
        id: "voice_first",
        title: "New notes start with voice",
        does: "A new note starts listening right away, using your phone's on-device speech recognition. Turn off to start with the keyboard instead.",
        leaves: "Nothing. Your voice is turned into text on your phone, never sent to an online service, and the recording isn't kept. When off, notes are typed, and your keyboard sees everything you type.",
        who: "People nearby can hear what you say. With typing, your keyboard sees your words, and third-party keyboards with Full Access may send them elsewhere.",
        undo: "Change it here at any time. You can always switch between voice and typing in the note itself.",
        defaultOn: true,
        onAction: {},
        offAction: {}
    )
}

/// What the note shows while voice is in use: the first-use card, the
/// listening state with the words so far, or why voice isn't available.
struct DictationControls: View {
    @ObservedObject var dictation: Dictation
    let onSpeak: () -> Void
    let onType: () -> Void

    var body: some View {
        switch dictation.state {
        case .listening:
            VStack(alignment: .leading, spacing: 8) {
                Label("Listening…", systemImage: "waveform").font(.headline)
                if !dictation.partial.isEmpty { Text(dictation.partial) }
                Text("Speech is turned into text on your phone. Nothing is sent anywhere, and the recording isn't kept. People nearby can hear you.")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Button("Done") { dictation.stop() }.buttonStyle(.borderedProminent)
                    Button("Type instead") {
                        dictation.stop()
                        onType()
                    }
                    .buttonStyle(.borderless)
                }
            }
        case .unavailable:
            Text("This phone has no on-device speech recognition for your language, and Terpoir never uses online recognition. Type your note instead.")
                .font(.footnote)
        case .noPermission:
            Text("Speaking a note needs the microphone and speech recognition. Terpoir uses them only while you're speaking a note; you can allow them in Settings.")
                .font(.footnote)
        case .failed:
            Text("Speech recognition stopped. Try again, or type instead.").font(.footnote)
            Button("Speak", action: onSpeak)
            ReportButton(report: Reportable("voice_failed"))
        case .idle:
            Button { onSpeak() } label: { Label("Speak", systemImage: "mic") }
        }
    }
}

/// The first-use card: speak or type, neither chosen for you.
struct VoiceIntroCard: View {
    let choose: (_ voice: Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Speak or type your notes?").font(.headline)
            Text("Voice notes are turned into text on your phone and never sent anywhere. The recording isn't kept.")
            Text("Typed notes pass through your keyboard, which sees everything you type.")
            Text("People nearby can hear you speak.").foregroundStyle(.secondary)
            HStack {
                Button("Speak") { choose(true) }.buttonStyle(.borderedProminent)
                Button("Type") { choose(false) }.buttonStyle(.bordered)
            }
        }
        .font(.subheadline)
    }
}
