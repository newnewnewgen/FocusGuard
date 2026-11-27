import FocusGuardCore
import SwiftUI

/// The one-time tour: shown once the first-open Setup sheet has gone (the real install is step
/// one), and again from Security → App → "Show the tour…". Three pages, each a short
/// instruction over a looping demo: the real controls, driven by a scripted cursor, so the
/// pictures move like the window and never drift from it.
enum Tour {
    /// UserDefaults: set once the tour has been finished or skipped.
    static let seenKey = "tour.seen"
    static let pageCount = 3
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
            demo.frame(height: 250)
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
        switch page {
        case 0: return "Unlock modes"
        case 1: return "Make a block list"
        default: return "Make a schedule"
        }
    }

    private var text: String {
        switch page {
        case 0: return "Security → Unlock mode sets how hard it is to give yourself more access while a window is active."
        case 1: return "In Block Lists, click + and give the list a name. Add the sites and apps you want blocked."
        default: return "In Schedule, click the dashed row to add a window. Pick the days and hours, tick the list it blocks, and turn the switch on."
        }
    }

    /// `.id(page)` so each page's demo starts from its first frame.
    @ViewBuilder private var demo: some View {
        switch page {
        case 0: UnlockModeDemo().id(0)
        case 1: BlockListDemo().id(1)
        default: ScheduleDemo().id(2)
        }
    }
}

// MARK: - Demo stage

/// Frames of the views tagged with `.demoTarget`, so the cursor can be sent to a control by name.
private struct DemoTargetKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

private extension View {
    func demoTarget(_ id: String) -> some View {
        anchorPreference(key: DemoTargetKey.self, value: .bounds) { [id: $0] }
    }
}

/// The scripted pointer: where it is, whether it is pressing, and where the targets are.
@MainActor @Observable
final class DemoCursor {
    var point = CGPoint(x: 400, y: 200)
    var pressing = false
    var targets: [String: CGRect] = [:]

    /// Move to a point inside a target (its centre by default). Waits briefly for a target that
    /// has only just been added to the view tree to get a frame.
    func move(to id: String, at unit: UnitPoint = .center, offset: CGSize = .zero, duration: Double = 0.55) async {
        // A state change just before this call (a row added above the target) moves the target
        // only on the next layout pass, so give layout a moment before reading the frame…
        try? await Task.sleep(for: .milliseconds(150))
        var waited = 0
        while targets[id] == nil, waited < 20 { try? await Task.sleep(for: .milliseconds(50)); waited += 1 }
        guard let f = targets[id] else { return }
        withAnimation(.easeInOut(duration: duration)) { point = Self.point(in: f, at: unit, offset: offset) }
        try? await Task.sleep(for: .seconds(duration + 0.12))
        // …and re-read it at the end: an animated insertion can still be settling when we start.
        if let f2 = targets[id], f2 != f {
            withAnimation(.easeInOut(duration: 0.2)) { point = Self.point(in: f2, at: unit, offset: offset) }
            try? await Task.sleep(for: .milliseconds(280))
        }
    }

    private static func point(in f: CGRect, at unit: UnitPoint, offset: CGSize) -> CGPoint {
        CGPoint(x: f.minX + f.width * unit.x + offset.width, y: f.minY + f.height * unit.y + offset.height)
    }

    func click() async {
        withAnimation(.easeOut(duration: 0.12)) { pressing = true }
        try? await Task.sleep(for: .milliseconds(140))
        withAnimation(.easeIn(duration: 0.2)) { pressing = false }
        try? await Task.sleep(for: .milliseconds(260))
    }

    /// Letter by letter, like someone typing.
    func type(_ text: String, into set: @MainActor (String) -> Void) async {
        var typed = ""
        for ch in text {
            typed.append(ch)
            set(typed)
            try? await Task.sleep(for: .milliseconds(55))
        }
        try? await Task.sleep(for: .milliseconds(300))
    }

    func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}

/// The frame every demo plays in: the content (never clickable), the cursor above it, and a
/// Demo badge with a replay button in the corner.
private struct DemoStage<Content: View>: View {
    let cursor: DemoCursor
    let replay: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: .topTrailing) {
            content()
                .allowsHitTesting(false)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .overlayPreferenceValue(DemoTargetKey.self) { anchors in
                    GeometryReader { geo in
                        let frames = anchors.mapValues { geo[$0] }
                        Color.clear.onChange(of: frames, initial: true) { _, f in cursor.targets = f }
                        CursorView(cursor: cursor)
                    }
                    .allowsHitTesting(false)
                }
            HStack(spacing: 4) {
                Label("Demo", systemImage: "play.fill").font(.caption).labelStyle(.titleAndIcon)
                Button(action: replay) { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.borderless).help("Play again")
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(.thinMaterial))
            .padding(8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .background(RoundedRectangle(cornerRadius: 10).fill(.background))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
    }
}

private struct CursorView: View {
    let cursor: DemoCursor
    var body: some View {
        ZStack {
            Circle().fill(.tint.opacity(0.35)).frame(width: 30, height: 30)
                .scaleEffect(cursor.pressing ? 1 : 0.3)
                .opacity(cursor.pressing ? 1 : 0)
            Image(systemName: "cursorarrow")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.primary)
                .shadow(color: Color(nsColor: .windowBackgroundColor), radius: 1)
                .offset(x: 7, y: 9)   // the arrow's tip sits on the point
        }
        .position(cursor.point)
    }
}

// MARK: - Page 2: block list

private struct BlockListDemo: View {
    @State private var cursor = DemoCursor()
    @State private var hasList = false
    @State private var name = ""
    @State private var site = ""
    @State private var sites: [String] = []
    @State private var run = 0

    var body: some View {
        DemoStage(cursor: cursor, replay: { run += 1 }) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    if hasList {
                        HStack {
                            Text(name.isEmpty ? "New list" : name)
                            Text("Default").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(.selection))
                        .padding(8)
                        .transition(.opacity)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "plus").demoTarget("plus")
                        Image(systemName: "minus").foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(8)
                }
                .frame(width: 160)
                Divider()
                if hasList {
                    Form {
                        Section { TextField("List name", text: $name).demoTarget("name") }
                        Section("Sites") {
                            ForEach(sites, id: \.self) { Text($0).transition(.opacity) }
                            AddRow("Add a site, e.g. reddit.com", text: $site, onSubmit: {}).demoTarget("siteRow")
                        }
                        Section("Apps") { Button("Add app…") {} }
                    }
                    .formStyle(.grouped)
                    .transition(.opacity)
                } else {
                    ContentUnavailableView("No list selected", systemImage: "list.bullet",
                                           description: Text("Click + to create your first block list."))
                }
            }
        }
        .task(id: run) { await play() }
    }

    private func play() async {
        while !Task.isCancelled {
            withAnimation { hasList = false; name = ""; site = ""; sites = [] }
            await cursor.pause(0.8)
            await cursor.move(to: "plus")
            await cursor.click()
            withAnimation { hasList = true }
            await cursor.move(to: "name", at: .leading, offset: CGSize(width: 40, height: 0))
            await cursor.click()
            await cursor.type("Distractions") { name = $0 }
            for s in ["youtube.com", "reddit.com"] {
                await cursor.move(to: "siteRow", at: .leading, offset: CGSize(width: 60, height: 0))
                await cursor.click()
                await cursor.type(s) { site = $0 }
                // The Add button is the last control on the row.
                await cursor.move(to: "siteRow", at: .trailing, offset: CGSize(width: -22, height: 0), duration: 0.4)
                await cursor.click()
                withAnimation { sites.append(s); site = "" }
                await cursor.pause(0.4)   // the new row pushes the add row down; let it land
            }
            await cursor.pause(2)
        }
    }
}

// MARK: - Page 3: schedule

private struct ScheduleDemo: View {
    @State private var cursor = DemoCursor()
    @State private var hasWindow = false
    @State private var name = ""
    @State private var start = 9
    @State private var end = 12
    @State private var enabled = false
    @State private var run = 0

    private static let weekdays: Set<Weekday> = [.mon, .tue, .wed, .thu, .fri]

    var body: some View {
        DemoStage(cursor: cursor, replay: { run += 1 }) {
            VStack(alignment: .leading, spacing: 10) {
                if hasWindow {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("Window name", text: $name).textFieldStyle(.roundedBorder).frame(width: 180).demoTarget("name")
                            Toggle("Enabled", isOn: $enabled).toggleStyle(.switch).labelsHidden().demoTarget("switch")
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
                            DatePicker("from", selection: .constant(Self.time(start)), displayedComponents: .hourAndMinute).demoTarget("from")
                            DatePicker("to", selection: .constant(Self.time(end)), displayedComponents: .hourAndMinute).demoTarget("to")
                        }
                        HStack(spacing: 10) {
                            Text("Lists:").foregroundStyle(.secondary)
                            Toggle("Distractions", isOn: .constant(true)).toggleStyle(.checkbox)
                        }
                    }
                    .transition(.opacity)
                    Divider()
                }
                GhostWindowRow(caption: hasWindow ? nil : "Add a window: the days and hours when your lists are blocked.",
                               enabled: true, permanent: !hasWindow) {}
                    .demoTarget("ghost")
            }
            .padding(16)
        }
        .task(id: run) { await play() }
    }

    private func play() async {
        while !Task.isCancelled {
            withAnimation { hasWindow = false; name = "Deep work"; start = 9; end = 12; enabled = false }
            await cursor.pause(0.8)
            await cursor.move(to: "ghost", at: .leading, offset: CGSize(width: 80, height: 0))
            await cursor.click()
            withAnimation { hasWindow = true }
            await cursor.move(to: "name", at: .leading, offset: CGSize(width: 40, height: 0))
            await cursor.click()
            await cursor.type("Evenings") { name = $0 }
            await cursor.move(to: "from", at: .trailing, offset: CGSize(width: -24, height: 0))
            await cursor.click()
            withAnimation { start = 21 }
            await cursor.move(to: "to", at: .trailing, offset: CGSize(width: -24, height: 0), duration: 0.4)
            await cursor.click()
            withAnimation { end = 23 }
            await cursor.move(to: "switch")
            await cursor.click()
            withAnimation { enabled = true }
            await cursor.pause(2.2)
        }
    }

    private static func time(_ hour: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
    }
}

// MARK: - Page 1: unlock modes

private struct UnlockModeDemo: View {
    @State private var cursor = DemoCursor()
    @State private var mode: UnlockMode = .basic
    @State private var run = 0

    private static let until = TimeOfDay("20:00")!
    private static let captchaWidth: CGFloat = 400
    private let captcha = CaptchaText(sentence: UnlockModeHelp.sampleSentence, width: captchaWidth)

    var body: some View {
        DemoStage(cursor: cursor, replay: { run += 1 }) {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Unlock mode", selection: $mode) {
                    ForEach(UnlockMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().demoTarget("modes")
                Text(caption).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("reddit.com")
                    ProtectionBadge(mode: mode, until: Self.until)
                    Spacer()
                    RemoveButton(locked: mode == .impossible, lockedHelp: "Locked until \(Self.until.string)") {}
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.4)))
                if mode == .friction {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Type these letters to continue").font(.callout)
                        captcha.frame(width: Self.captchaWidth, height: CGFloat(captcha.lines) * CaptchaText.lineHeight + 8)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.background).shadow(color: .black.opacity(0.18), radius: 5, y: 2))
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .padding(16)
        }
        .task(id: run) { await play() }
    }

    private var caption: String {
        switch mode {
        case .basic: return "Changes apply at once, even while a window is active."
        case .friction: return "Loosening anything while a window is active first asks you to type 40 random letters."
        case .impossible: return "Nothing can be loosened while a window is active, not even this mode."
        }
    }

    private func play() async {
        let segments: [(UnlockMode, CGFloat)] = [(.friction, 0.5), (.impossible, 5.0 / 6), (.basic, 1.0 / 6)]
        withAnimation { mode = .basic }
        await cursor.pause(1.2)
        while !Task.isCancelled {
            for (m, x) in segments {
                await cursor.move(to: "modes", at: UnitPoint(x: x, y: 0.5))
                await cursor.click()
                withAnimation { mode = m }
                await cursor.pause(m == .basic ? 1.8 : 2.8)
            }
        }
    }
}
