// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import TerpoirCore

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
}

struct TourStep {
    let target: TourTarget?
    let title: String
    let body: String
}

/// The home screen's tabs, in order, for the tour's rings.
let homeTabCount = 3

let tourSteps = [
    TourStep(
        target: .newEntry,
        title: "Log a session, or jot a note",
        body: "Tap + after you try something: what you had, how much, and how it felt. Notes are here too, with tags suggested from your words."
    ),
    TourStep(
        target: .tab(1),
        title: "Your shelf",
        body: "Products, strains and brands you can come back to."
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

/// Where a target sits on screen, in a full-screen space of `size` with
/// the given safe-area insets (the standard iPhone navigation and tab bars).
func tourRect(_ target: TourTarget, size: CGSize, top: CGFloat, bottom: CGFloat) -> CGRect {
    switch target {
    case .newEntry:
        return CGRect(x: size.width - 16 - 44, y: top, width: 44, height: 44)
    case let .tab(index):
        let width = size.width / CGFloat(homeTabCount)
        return CGRect(x: width * CGFloat(index), y: size.height - bottom - 49, width: width, height: 49)
    }
}

/// The tour over the home screen. Taps outside the bubble do nothing.
struct HomeTourView: View {
    let onDone: () -> Void
    let onSample: () -> Void
    @State private var index = 0

    var body: some View {
        GeometryReader { geo in
            let step = tourSteps[index]
            let size = CGSize(
                width: geo.size.width,
                height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            )
            let hole = step.target.map {
                tourRect($0, size: size, top: geo.safeAreaInsets.top, bottom: geo.safeAreaInsets.bottom)
                    .insetBy(dx: -6, dy: -6)
            }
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
                    .frame(width: size.width - 32)
                    .offset(x: 16, y: bubbleY(hole: hole, size: size))
            }
            // Drawn over the whole screen, so the coordinates above are the
            // screen's; the reader itself keeps the safe area to learn the insets.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
        }
    }

    /// Below a ring near the top, above one lower down, centred with none.
    private func bubbleY(hole: CGRect?, size: CGSize) -> CGFloat {
        guard let hole else { return size.height / 2 - 110 }
        return hole.midY < size.height / 2 ? hole.maxY + 12 : hole.minY - 12 - 220
    }

    private func bubble(step: TourStep) -> some View {
        let last = index == tourSteps.count - 1
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(index + 1) of \(tourSteps.count)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(red: 0.62, green: 0.83, blue: 0.67))
            Text(step.title).font(.title3.weight(.semibold))
            Text(step.body).font(.subheadline)
            HStack {
                Button(last ? "Done" : "Skip", action: onDone)
                Spacer()
                if last {
                    Button("Try a sample", action: onSample).buttonStyle(.borderedProminent)
                } else {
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
