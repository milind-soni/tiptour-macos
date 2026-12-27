import SwiftUI

@main
struct TipTourApp: App {
    @NSApplicationDelegateAdaptor(CompanionAppDelegate.self) var appDelegate
    var body: some Scene { Settings { EmptyView() } }
}

@MainActor
final class CompanionAppDelegate: NSObject, NSApplicationDelegate {
    private let companionManager = CompanionManager()
    private let popover = NSPopover()
    private var item: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.item = item
        item.button?.image = NSImage(systemSymbolName: "cursorarrow.rays", accessibilityDescription: "TipTour")
        item.button?.target = self
        item.button?.action = #selector(toggleMenu)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: CompanionPanelView(companionManager: companionManager))
        companionManager.showSetup = { [weak self] in self?.showMenu() }
        companionManager.closeSetup = { [weak self] in self?.popover.performClose(nil) }
        companionManager.start()
    }

    @objc private func toggleMenu() {
        if popover.isShown { popover.performClose(nil) } else { showMenu() }
    }

    private func showMenu() {
        guard let button = item?.button else { return }
        companionManager.refreshPermissions()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func applicationWillTerminate(_ notification: Notification) {
        companionManager.stopVoiceSession()
    }
}
