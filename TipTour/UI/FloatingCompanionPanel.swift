//
//  FloatingCompanionPanel.swift
//  TipTour
//
//  Reusable NSPanel host for compact SwiftUI companion surfaces.
//

import AppKit
import SwiftUI

@MainActor
final class FloatingCompanionPanel<Content: View>: NSPanel {
    private weak var statusBarButton: NSStatusBarButton?
    private var clickOutsideMonitor: Any?

    private let panelWidth: CGFloat
    private let gapBelowStatusItem: CGFloat
    private let isPinnedProvider: () -> Bool
    private let shouldDeferOutsideClickDismissal: () -> Bool
    private let onClose: () -> Void

    private(set) var isPresented = false

    init(
        width: CGFloat,
        initialHeight: CGFloat,
        statusBarButton: NSStatusBarButton?,
        gapBelowStatusItem: CGFloat = 4,
        isPinnedProvider: @escaping () -> Bool,
        shouldDeferOutsideClickDismissal: @escaping () -> Bool,
        onClose: @escaping () -> Void = {},
        content: () -> Content
    ) {
        self.panelWidth = width
        self.gapBelowStatusItem = gapBelowStatusItem
        self.statusBarButton = statusBarButton
        self.isPinnedProvider = isPinnedProvider
        self.shouldDeferOutsideClickDismissal = shouldDeferOutsideClickDismissal
        self.onClose = onClose

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: width, height: initialHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isExcludedFromWindowsMenu = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        // Keep the top edge anchored when setup, errors or saved tours change height.
        let panelContent = content()
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.height.rounded(.up)
            } action: { [weak self] height in
                guard let self, self.isPresented, self.frame.height != height else { return }
                self.repositionToStatusItem(height: height)
            }
        let companionHostingView = NSHostingView(rootView: panelContent)
        companionHostingView.sizingOptions = [.intrinsicContentSize]
        contentView = companionHostingView
    }

    override var canBecomeKey: Bool { true }

    func showAnchoredToStatusItem() {
        isPresented = true
        repositionToStatusItem()
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
        statusBarButton?.isHighlighted = true
        refreshOutsideClickMonitor()
    }

    func hide() {
        guard isPresented else {
            orderOut(nil)
            removeClickOutsideMonitor()
            return
        }

        orderOut(nil)
        isPresented = false
        statusBarButton?.isHighlighted = false
        removeClickOutsideMonitor()
        onClose()
    }

    func toggleAnchoredToStatusItem() {
        if isPresented {
            hide()
        } else {
            showAnchoredToStatusItem()
        }
    }

    func refreshOutsideClickMonitor() {
        removeClickOutsideMonitor()
        guard isPresented, !isPinnedProvider() else { return }

        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            guard let self else { return }

            let clickLocation = NSEvent.mouseLocation
            guard !self.frame.contains(clickLocation) else { return }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                guard self.isPresented else { return }
                if self.shouldDeferOutsideClickDismissal() {
                    return
                }
                self.hide()
            }
        }
    }

    private func repositionToStatusItem(height: CGFloat? = nil) {
        let contentHeight = max(height ?? contentView?.fittingSize.height ?? frame.height, 1)
        let contentSize = NSSize(width: panelWidth, height: contentHeight)
        let origin = anchoredOrigin(for: contentSize)

        setFrame(
            NSRect(origin: origin, size: contentSize),
            display: true,
            animate: false
        )
    }

    private func anchoredOrigin(for panelSize: NSSize) -> NSPoint {
        guard let statusBarButton,
              let buttonWindow = statusBarButton.window else {
            var fallbackPoint = NSEvent.mouseLocation
            fallbackPoint.y -= panelSize.height + gapBelowStatusItem
            return fallbackPoint
        }

        let buttonRectInWindow = statusBarButton.convert(statusBarButton.bounds, to: nil)
        let buttonScreenRect = buttonWindow.convertToScreen(buttonRectInWindow)
        let visibleFrame = buttonWindow.screen?.visibleFrame ?? NSScreen.main?.visibleFrame

        var originX = buttonScreenRect.midX - panelSize.width / 2
        if let visibleFrame {
            originX = min(max(originX, visibleFrame.minX), visibleFrame.maxX - panelSize.width)
        }

        return NSPoint(
            x: originX,
            y: buttonScreenRect.minY - panelSize.height - gapBelowStatusItem
        )
    }

    private func removeClickOutsideMonitor() {
        if let clickOutsideMonitor {
            NSEvent.removeMonitor(clickOutsideMonitor)
            self.clickOutsideMonitor = nil
        }
    }
}
