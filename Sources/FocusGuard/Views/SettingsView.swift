import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Tour.seenKey) private var tourSeen = false
    @State private var tab: Tab = .security

    enum Tab: Hashable { case security, blockLists, schedule }

    var body: some View {
        @Bindable var model = model
        TabView(selection: $tab) {
            SecurityTab().tabItem { Label("Security", systemImage: "lock.shield") }.tag(Tab.security)
            BlockListsTab().tabItem { Label("Block Lists", systemImage: "list.bullet") }.tag(Tab.blockLists)
            ScheduleTab().tabItem { Label("Schedule", systemImage: "calendar") }.tag(Tab.schedule)
        }
        .frame(minWidth: 640, minHeight: 460)
        // onDismiss: a Setup presentation deferred while the challenge was up (see
        // `presentSetupIfNeeded`) is retried once the challenge sheet is actually gone.
        .sheet(item: $model.pendingChallenge, onDismiss: { model.presentSetupIfNeeded() }) { challenge in
            ChallengeSheet(challenge: challenge) { model.pendingChallenge = nil }
        }
        // The window opens at launch until protection is installed (`FocusGuardApp.settingsWindow`);
        // this is what turns that launch into the Setup sheet.
        // On a fresh install the Setup sheet is step one; the tour follows once it is gone.
        .sheet(isPresented: $model.setupSheetPresented, onDismiss: { if !tourSeen { model.tourPresented = true } }) { SetupSheet() }
        // Done (or Skip) lands on the Setup sheet when the blocker still needs attention,
        // otherwise on Block Lists, the next thing to do.
        .sheet(isPresented: $model.tourPresented, onDismiss: finishTour) {
            OnboardingTour { model.tourPresented = false }
        }
        .alert("Locked", isPresented: Binding(get: { model.lockedMessage != nil }, set: { if !$0 { model.lockedMessage = nil } })) {
            Button("OK") { model.lockedMessage = nil }
        } message: {
            Text(model.lockedMessage ?? "")
        }
        .onAppear {
            FocusGuardApp.bringSettingsToFront()
            model.presentSetupIfNeeded()
            // Already installed and never toured: nothing to set up, so the tour comes straight up.
            if !tourSeen, !model.setupSheetPresented { model.tourPresented = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.presentSetupIfNeeded() }
        // A second `open focusguard://settings` (Spotlight, Dock, Terminal) lands here when the
        // window already exists; front it rather than leaving it wherever it was.
        .onOpenURL { _ in FocusGuardApp.bringSettingsToFront() }
    }

    private func finishTour() {
        tourSeen = true
        model.presentSetupIfNeeded()
        if !model.setupSheetPresented { tab = .blockLists }
    }
}
