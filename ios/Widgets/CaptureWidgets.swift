// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import AppIntents
import SwiftUI
import WidgetKit

// Quick capture's widget and controls (docs/design-decisions.md, "Quick
// capture"): a "New note" and a "New entry" button and nothing else. The
// extension reads nothing (no App Group, no journal), so every surface
// shows the same two neutral buttons. Adding one from the widget gallery
// or the controls gallery is the opt-in (a logged platform exception).

@main
struct CaptureWidgets: WidgetBundle {
    var body: some Widget {
        CaptureWidget()
        if #available(iOS 18.0, *) {
            NewNoteControl()
            NewEntryControl()
        }
    }
}

/// The widget never changes: one entry, never refreshed.
struct CaptureEntry: TimelineEntry {
    let date = Date.distantPast
}

struct CaptureProvider: TimelineProvider {
    func placeholder(in context: Context) -> CaptureEntry { CaptureEntry() }
    func getSnapshot(in context: Context, completion: @escaping (CaptureEntry) -> Void) { completion(CaptureEntry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CaptureEntry>) -> Void) {
        completion(Timeline(entries: [CaptureEntry()], policy: .never))
    }
}

struct CaptureWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "capture", provider: CaptureProvider()) { _ in
            CaptureWidgetView()
        }
        .configurationDisplayName("New note")
        .description("One button for a new note and one for a new entry. Shows nothing from your journal.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct CaptureWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .accessoryRectangular {
                HStack {
                    Button(intent: NewNoteIntent()) { Label("Note", systemImage: "square.and.pencil") }
                    Button(intent: NewEntryIntent()) { Label("Entry", systemImage: "plus") }
                }
                .labelStyle(.iconOnly)
                .font(.title2)
            } else {
                VStack(spacing: 10) {
                    Button(intent: NewNoteIntent()) {
                        Label("New note", systemImage: "square.and.pencil").frame(maxWidth: .infinity)
                    }
                    Button(intent: NewEntryIntent()) {
                        Label("New entry", systemImage: "plus").frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.bordered)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

@available(iOS 18.0, *)
struct NewNoteControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "new-note") {
            ControlWidgetButton(action: NewNoteIntent()) {
                Label("New note", systemImage: "square.and.pencil")
            }
        }
        .displayName("New note")
        .description("Opens a new note. Shows nothing from your journal.")
    }
}

@available(iOS 18.0, *)
struct NewEntryControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "new-entry") {
            ControlWidgetButton(action: NewEntryIntent()) {
                Label("New entry", systemImage: "plus")
            }
        }
        .displayName("New entry")
        .description("Opens a new entry after you unlock. Shows nothing from your journal.")
    }
}
