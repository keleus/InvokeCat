import AppKit
import InvokeCatCore
import SwiftUI

/// Computes screen-proportional window sizes clamped to ergonomic min/max bounds for the active display.
enum AdaptiveWindowMetrics {
    static func activeScreen(near point: NSPoint? = nil) -> NSScreen? {
        let loc = point ?? NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(loc) }) ?? NSScreen.main
    }

    static func launcherSize(for screen: NSScreen? = nil) -> NSSize {
        let visible = (screen ?? activeScreen())?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetW = (visible.width * 0.46).rounded()
        let targetH = (visible.height * 0.50).rounded()
        let w = min(visible.width - 48, min(860, max(740, targetW)))
        let h = min(visible.height - 80, min(580, max(480, targetH)))
        return NSSize(width: max(620, w), height: max(420, h))
    }

    static func selectionPopoverWidth(for screen: NSScreen? = nil) -> CGFloat {
        let visible = (screen ?? activeScreen())?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetW = (visible.width * 0.28).rounded()
        return max(420, min(visible.width - 40, min(560, max(460, targetW))))
    }

    static func selectionPopoverMaxHeight(for screen: NSScreen? = nil) -> CGFloat {
        let visible = (screen ?? activeScreen())?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetH = (visible.height * 0.58).rounded()
        return max(400, min(visible.height - 80, min(680, max(460, targetH))))
    }

    static func settingsInitialSize(for screen: NSScreen? = nil) -> NSSize {
        let visible = (screen ?? activeScreen())?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetW = (visible.width * 0.48).rounded()
        let targetH = (visible.height * 0.62).rounded()
        let w = min(visible.width - 60, min(880, max(760, targetW)))
        let h = min(visible.height - 80, min(700, max(600, targetH)))
        return NSSize(width: max(680, w), height: max(540, h))
    }
}

/// Transparent container view that passes clicks outside the inner visible card bounds.
final class TransparentHitTestContainerView: NSView {
    let inset: CGFloat
    let hostingView: NSView

    override var isOpaque: Bool { false }

    init(frame: NSRect, inset: CGFloat, hostingView: NSView) {
        self.inset = inset
        self.hostingView = hostingView
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.isOpaque = false
        layer?.masksToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        let activeRect = bounds.insetBy(dx: inset, dy: inset)
        guard activeRect.contains(local) else { return nil }
        return super.hitTest(point)
    }
}

/// Pure Solid Material Design 3 floating card shell (Surface Container Lowest + Outline Variant + Elevation 3 shadow).
/// Zero glass / NSVisualEffectView / WindowServer corner artifacts.
private struct MD3FloatingCardShell<Content: View>: View {
    let content: Content
    let cornerRadius: CGFloat
    let inset: CGFloat
    let shadowRadius: CGFloat
    let shadowY: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = MD3Palette(colorScheme)
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(p.surfaceContainerLowest)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(p.outlineVariant, lineWidth: 1)
            )
            .shadow(color: p.shadowColor, radius: shadowRadius, x: 0, y: shadowY)
            .padding(inset)
            .background(Color.clear)
    }
}

/// Material Design 3 Mini-FAB circular floating shell (solid Primary Container / Surface + Elevation 3 shadow).
private struct MD3MiniFABShell<Content: View>: View {
    let content: Content
    let inset: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = MD3Palette(colorScheme)
        content
            .background(
                Circle()
                    .fill(p.surfaceContainerLowest)
            )
            .clipShape(Circle())
            .overlay(
                Circle()
                    .strokeBorder(p.outlineVariant, lineWidth: 1)
            )
            .shadow(color: p.shadowColor, radius: 6, x: 0, y: 3)
            .padding(inset)
            .background(Color.clear)
    }
}

/// Mounts any SwiftUI view into a 100% transparent borderless NSPanel using solid Material Design 3 shells.
enum NativeHUDChrome {
    static let standardShadowInset: CGFloat = 22
    static let compactShadowInset: CGFloat = 10

    @MainActor
    static func mount<Content: View>(
        rootView: Content,
        in panel: NSPanel,
        contentSize: NSSize,
        cornerRadius: CGFloat,
        shadowInset: CGFloat = standardShadowInset,
        shadowRadius: CGFloat = 14,
        shadowYOffset: CGFloat = 6,
        forceCleanCircle: Bool = false
    ) {
        let totalSize = NSSize(
            width: contentSize.width + shadowInset * 2,
            height: contentSize.height + shadowInset * 2
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.setContentSize(totalSize)

        if forceCleanCircle {
            let wrapped = MD3MiniFABShell(content: rootView, inset: shadowInset)
            mountPureSwiftUI(wrapped, in: panel, totalSize: totalSize, inset: shadowInset)
        } else {
            let wrapped = MD3FloatingCardShell(
                content: rootView,
                cornerRadius: cornerRadius,
                inset: shadowInset,
                shadowRadius: shadowRadius,
                shadowY: abs(shadowYOffset)
            )
            mountPureSwiftUI(wrapped, in: panel, totalSize: totalSize, inset: shadowInset)
        }
    }

    @MainActor
    private static func mountPureSwiftUI<Wrapped: View>(
        _ wrapped: Wrapped,
        in panel: NSPanel,
        totalSize: NSSize,
        inset: CGFloat
    ) {
        let hosting = NSHostingView(rootView: wrapped)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.layer?.isOpaque = false
        hosting.translatesAutoresizingMaskIntoConstraints = false

        let root = TransparentHitTestContainerView(
            frame: NSRect(origin: .zero, size: totalSize),
            inset: inset,
            hostingView: hosting
        )
        root.autoresizingMask = [.width, .height]
        root.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: root.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        panel.contentView = root
    }

    @MainActor
    static func updateContentSize(_ contentSize: NSSize, in panel: NSPanel) {
        guard let root = panel.contentView as? TransparentHitTestContainerView else {
            panel.setContentSize(contentSize)
            return
        }
        let total = NSSize(
            width: contentSize.width + root.inset * 2,
            height: contentSize.height + root.inset * 2
        )
        panel.setContentSize(total)
    }

    @MainActor
    static func fittingContentSize(in panel: NSPanel) -> NSSize? {
        guard let root = panel.contentView as? TransparentHitTestContainerView else { return nil }
        let fit = root.hostingView.fittingSize
        return NSSize(
            width: max(0, fit.width - root.inset * 2),
            height: max(0, fit.height - root.inset * 2)
        )
    }
}

// Keep lightweight aliases so existing references remain clean
typealias NativeHairlineDivider = MD3Divider
typealias NativeVerticalDivider = MD3VerticalDivider
typealias KeyHint = MD3KeyHint
