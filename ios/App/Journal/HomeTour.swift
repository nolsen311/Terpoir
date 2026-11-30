// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import TerpoirCore
import UIKit

/// The first-run tour of the home screen, as Android's (maintainer,
/// 2026-11-30): the real screen, dimmed, with a ring over one control at a
/// time and a short bubble. "Skip" is on every step; the last offers a
/// sample session that is never saved. Shown once; "Show me around" in
/// "Your data" replays it.
enum TourTarget: Equatable {
    /// The + in the Sessions tab's toolbar: a session or a note.
    case newEntry
    /// A tab of the tab bar, by its index.
    case tab(Int)
    /// Any control, by its accessibility label.
    case control(String)
}

struct TourStep {
    let target: TourTarget?
    let title: String
    let body: String
}

/// The home screen's tabs, in order, for the tour's rings.
let homeTabCount = 3

/// The home tabs' titles, as JournalHome labels them.
let homeTabTitles = ["Sessions", "Products", "Your data"]

/// The Products tab's tour, the first time it opens (as Android's, three
/// steps): its lists, the + (with Label or Receipt in a new product), and
/// the offline catalog on Strains. The last closes it with "Got it".
let productsTourSteps = [
    TourStep(
        target: nil,
        title: "Four lists",
        body: "Products, strains, brands and spots. Switch between them at the top."
    ),
    TourStep(
        target: .control("New product"),
        title: "Add one",
        body: "Tap + to add to the list showing. In a new product, the camera reads a label or a whole receipt, on your phone."
    ),
    TourStep(
        target: nil,
        title: "A catalog of strains",
        body: "New strain suggests names from a catalog on your phone as you type. Nothing is looked up online."
    ),
]

let tourSteps = [
    TourStep(
        target: .newEntry,
        title: "Log an entry",
        body: "Tap + after you try something: what you had, how much, and how it felt, or just a note. Everything is optional."
    ),
    TourStep(
        target: .tab(1),
        title: "Your shelf",
        body: "Products, strains, brands and spots. We'll show you around when you open it."
    ),
    TourStep(
        target: .tab(2),
        title: "You're in control",
        body: "The Privacy Center, export and \"What I track\" are here. Anything that could share something stays off until you turn it on."
    ),
    TourStep(
        target: nil,
        title: "Want to try it?",
        body: "Log a pretend session in four taps. Nothing is saved."
    ),
]

/// The accessibility label a target's control carries.
func tourLabel(_ target: TourTarget) -> String {
    switch target {
    case .newEntry: return "New entry"
    case let .tab(index): return homeTabTitles[index]
    case let .control(label): return label
    }
}

/// Where a target's control really is, in `window`'s coordinates: the
/// smallest visible view carrying its label. Tab bars and toolbars differ
/// between iPhone and iPad and between iOS versions, so nothing is assumed
/// about where they are; nil when it isn't found, and the tour then shows
/// its bubble without a ring rather than a ring in the wrong place.
@MainActor
func tourFrame(_ target: TourTarget, in window: UIView) -> CGRect? {
    let label = tourLabel(target)
    var best: CGRect?
    func visit(_ view: UIView) {
        guard !view.isHidden, view.alpha > 0.01 else { return }
        if view.accessibilityLabel == label, view.bounds.width > 1, view.bounds.height > 1 {
            let frame = view.convert(view.bounds, to: window)
            if frame.intersects(window.bounds), best.map({ frame.width * frame.height < $0.width * $0.height }) ?? true {
                best = frame
            }
        }
        view.subviews.forEach(visit)
    }
    visit(window)
    return best
}

@MainActor
private func keyWindow() -> UIWindow? {
    UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap(\.windows)
        .first(where: \.isKeyWindow)
}

/// The tour over the home screen. Taps outside the bubble do nothing.
struct HomeTourView: View {
    var steps = tourSteps
    let onDone: () -> Void
    /// The last step's sample session; without one it ends with "Got it".
    var onSample: (() -> Void)?
    @State private var index = 0
    /// The current step's control, found on screen.
    @State private var target: CGRect?

    var body: some View {
        GeometryReader { geo in
            let step = steps[index]
            let size = CGSize(
                width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
                height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            )
            let hole = target?.insetBy(dx: -6, dy: -6)
            let width = min(size.width - 32, 440)
            ZStack(alignment: .topLeading) {
                DimWithHole(hole: hole)
                    .fill(Color.black.opacity(0.62), style: FillStyle(eoFill: true))
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .accessibilityHidden(true)
                if let hole {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color(red: 0.62, green: 0.83, blue: 0.67), lineWidth: 3)
                        .frame(width: hole.width, height: hole.height)
                        .offset(x: hole.minX, y: hole.minY)
                        .accessibilityHidden(true)
                }
                bubble(step: step)
                    .frame(width: width)
                    .offset(x: (size.width - width) / 2, y: bubbleY(hole: hole, size: size))
            }
            // Drawn over the whole screen, so the coordinates above are the
            // screen's; the reader itself keeps the safe area to learn the insets.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
            // Looked up for each step, and again when the screen turns.
            .task(id: "\(index) \(size.width) \(size.height)") {
                target = nil
                try? await Task.sleep(for: .milliseconds(150))
                if let target = step.target, let window = keyWindow() {
                    self.target = tourFrame(target, in: window)
                }
            }
        }
    }

    /// Below a ring near the top, above one lower down, centred with none.
    private func bubbleY(hole: CGRect?, size: CGSize) -> CGFloat {
        guard let hole else { return size.height / 2 - 110 }
        return hole.midY < size.height / 2 ? hole.maxY + 12 : hole.minY - 12 - 220
    }

    private func bubble(step: TourStep) -> some View {
        let last = index == steps.count - 1
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(index + 1) of \(steps.count)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(red: 0.62, green: 0.83, blue: 0.67))
            Text(step.title).font(.title3.weight(.semibold))
            Text(step.body).font(.subheadline)
            HStack {
                if last, onSample == nil {
                    Spacer()
                    Button("Got it", action: onDone).buttonStyle(.borderedProminent)
                } else {
                    Button(last ? "Done" : "Skip", action: onDone)
                    Spacer()
                }
                if last, let onSample {
                    Button("Try a sample", action: onSample).buttonStyle(.borderedProminent)
                } else if !last {
                    Button("Next") { index += 1 }.buttonStyle(.borderedProminent)
                }
            }
            .padding(.top, 4)
        }
        .foregroundStyle(.white)
        .tint(Color(red: 0.18, green: 0.37, blue: 0.24))
        .padding(16)
        .frame(height: 220, alignment: .top)
        .background(Color(red: 0.19, green: 0.22, blue: 0.19), in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// The whole screen with a rounded hole, filled even-odd.
private struct DimWithHole: Shape {
    let hole: CGRect?

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        if let hole {
            path.addRoundedRect(in: hole, cornerSize: CGSize(width: 16, height: 16))
        }
        return path
    }
}

/// The sample session's steps, in order.
enum SampleStep: Int, CaseIterable {
    case product, effects, rating, done
}

/// Whether Next is allowed: a product must be picked, and a rating given.
func sampleCanContinue(_ step: SampleStep, product: Int?, rating: Int) -> Bool {
    switch step {
    case .product: return product != nil
    case .rating: return rating > 0
    default: return true
    }
}

/// Made-up products for the sample session; never records in the journal.
let sampleProducts: [(name: String, detail: String, method: String)] = [
    ("Blue Dream", "Flower · Hilltop Farms (example)", "vaped_flower"),
    ("Midnight Gummies", "Edible · Moonlit Co. (example)", "edible"),
    ("Lemon Haze", "Vape cart · Northline (example)", "vape_cart"),
]

/// A pretend session, offered at the end of the tour, as Android's: pick a
/// sample product, tap effects, rate it, and see how the journal would show
/// it. Nothing is saved, and every step can be skipped.
struct SampleSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var step = SampleStep.product
    @State private var product: Int?
    @State private var effects: Set<String> = []
    @State private var rating = 0

    var body: some View {
        let vocab = vocabulary()
        Form {
            Text("Sample: nothing here is saved")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            switch step {
            case .product:
                Section {
                    ForEach(sampleProducts.indices, id: \.self) { i in
                        CheckRow(title: "\(sampleProducts[i].name) · \(sampleProducts[i].detail)", on: product == i) { product = i }
                    }
                } header: {
                    Text("What did you have?")
                } footer: {
                    Text("Pick one. Your own products show here once you add them.")
                }
            case .effects:
                Section {
                    ForEach(vocab.coreEffects, id: \.self) { effect in
                        CheckRow(title: label(effect), on: effects.contains(effect)) {
                            if effects.contains(effect) { effects.remove(effect) } else { effects.insert(effect) }
                        }
                    }
                } header: {
                    Text("How did it feel?")
                } footer: {
                    Text("Tap every effect you noticed. In a real session you can say how strong each one was.")
                }
            case .rating:
                Section {
                    Stepper(rating == 0 ? "No rating" : String(repeating: "★", count: rating), value: $rating, in: 0...5)
                        .accessibilityValue(rating == 0 ? "No rating" : "\(rating) of 5")
                } header: {
                    Text("How was it overall?")
                }
            case .done:
                Section {
                    if let product {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(sampleProducts[product].name).font(.headline)
                            Text(label(sampleProducts[product].method)).font(.subheadline).foregroundStyle(.secondary)
                            if !effects.isEmpty {
                                Text(vocab.coreEffects.filter(effects.contains).map(label).joined(separator: ", "))
                            }
                            Text(String(repeating: "★", count: rating)).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("That's a session")
                } footer: {
                    Text("Your journal would show it like this, encrypted on your phone.")
                }
            }
        }
        .navigationTitle("Sample session")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if step != .done { Button("Skip") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                if step == .done {
                    Button("Start my journal") { dismiss() }
                } else {
                    Button("Next") { step = SampleStep(rawValue: step.rawValue + 1) ?? .done }
                        .disabled(!sampleCanContinue(step, product: product, rating: rating))
                }
            }
        }
    }
}
