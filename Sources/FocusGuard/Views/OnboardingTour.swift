import FocusGuardCore
import SwiftUI

/// The one-time tour: shown once the first-open Setup sheet has gone (the real install is step
/// one), and again from Security → App → "Show the tour…". Two pages, each a short instruction
/// over a live, non-interactive preview built from the real controls, so the pictures never
/// drift from the window they describe.
enum Tour {
    /// UserDefaults: set once the tour has been finished or skipped.
    static let seenKey = "tour.seen"
    static let pageCount = 2
}

struct OnboardingTour: View {
    @State private var page = 0
    /// Done or Skip. The caller marks the tour seen and decides where to land.
    let finish: () -> Void

    private var isLast: Bool { page == Tour.pageCount - 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            Text(text).fixedSize(horizontal: false, vertical: true)
            TourPreview { preview }
                .frame(height: 230)
            HStack {
                dots
                Spacer()
                if !isLast { Button("Skip") { finish() } }
                if page > 0 { Button("Back") { page -= 1 } }
                Button(isLast ? "Done" : "Next") {
                    if isLast { finish() } else { page += 1 }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
        .animation(.default, value: page)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(0..<Tour.pageCount, id: \.self) { i in
                Circle().fill(i == page ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary)).frame(width: 7, height: 7)
            }
        }
        .accessibilityLabel("Page \(page + 1) of \(Tour.pageCount)")
    }

    private var title: String {
        page == 0 ? "Make a block list" : "Make a schedule"
    }

    private var text: String {
        page == 0
            ? "In Block Lists, click + and give the list a name. Add the sites and apps you want blocked."
            : "In Schedule, click the dashed row to add a window. Pick the days and hours, tick the list it blocks, and turn the switch on."
    }

    @ViewBuilder private var preview: some View {
        if page == 0 { BlockListPreview() } else { SchedulePreview() }
    }
}

/// A framed, hit-test-free picture of part of the window.
private struct TourPreview<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        content()
            .allowsHitTesting(false)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .background(RoundedRectangle(cornerRadius: 10).fill(.background))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
    }
}

/// Block Lists with one list and two sites.
private struct BlockListPreview: View {
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Distractions")
                    Text("Default").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(.selection))
                .padding(8)
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "plus").foregroundStyle(.tint)
                    Image(systemName: "minus").foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(8)
            }
            .frame(width: 160)
            Divider()
            Form {
                Section("Sites") {
                    Text("youtube.com")
                    Text("reddit.com")
                    AddRow("Add a site, e.g. reddit.com", text: .constant(""), onSubmit: {})
                }
                Section("Apps") {
                    Button("Add app…") {}
                }
            }
            .formStyle(.grouped)
        }
    }
}

/// One schedule window, filled in, over the dashed row that adds the next one.
private struct SchedulePreview: View {
    private static let weekdays: Set<Weekday> = [.mon, .tue, .wed, .thu, .fri]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Window name", text: .constant("Evenings")).textFieldStyle(.roundedBorder).frame(width: 180)
                    Toggle("Enabled", isOn: .constant(true)).toggleStyle(.switch).labelsHidden()
                    Spacer()
                    Image(systemName: "trash").foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    HStack(spacing: 2) {
                        ForEach(Weekday.allCases, id: \.self) { day in
                            Toggle(day.rawValue.prefix(2).capitalized, isOn: .constant(Self.weekdays.contains(day)))
                                .toggleStyle(.button).controlSize(.small)
                        }
                    }
                    DatePicker("from", selection: .constant(Self.time(21)), displayedComponents: .hourAndMinute)
                    DatePicker("to", selection: .constant(Self.time(23)), displayedComponents: .hourAndMinute)
                }
                HStack(spacing: 10) {
                    Text("Lists:").foregroundStyle(.secondary)
                    Toggle("Distractions", isOn: .constant(true)).toggleStyle(.checkbox)
                }
            }
            Divider()
            GhostWindowRow(caption: nil, enabled: true, permanent: true) {}
        }
        .padding(16)
    }

    private static func time(_ hour: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
    }
}
