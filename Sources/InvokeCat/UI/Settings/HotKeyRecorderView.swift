import AppKit
import Carbon
import InvokeCatCore
import SwiftUI

/// One monitor for the whole list, including when the user switches between rows.
@MainActor
final class HotKeyRecorder: ObservableObject {
    @Published private(set) var action: GlobalShortcut.Action?
    private var monitor: Any?
    private var restoreHotKeys: (() -> Void)?

    func start(_ shortcut: GlobalShortcut, restore: @escaping () -> Void,
               onRecord: @escaping (HotKeyCombo) -> Void) {
        stop()
        action = shortcut.id
        restoreHotKeys = restore
        // Carbon would otherwise consume combinations that already have an action.
        HotKeyManager.shared.unregisterAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == kVK_Escape {
                self.stop()
                return nil
            }
            let flags = event.modifierFlags
            var modifiers: UInt32 = 0
            if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
            if flags.contains(.option) { modifiers |= UInt32(optionKey) }
            if flags.contains(.control) { modifiers |= UInt32(controlKey) }
            if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
            guard modifiers != 0 else { return nil }

            onRecord(HotKeyCombo(keyCode: UInt32(event.keyCode), modifiers: modifiers))
            self.stop()
            return nil
        }
    }

    func stop() {
        guard action != nil else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        action = nil
        restoreHotKeys?()
        restoreHotKeys = nil
    }
}

struct HotKeyRecorderButton: View {
    let combo: HotKeyCombo?
    let isRecording: Bool
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = MD3Palette(colorScheme)
        Button(action: action) {
            Text(isRecording ? "按下新快捷键…" : combo?.displayString ?? "录制快捷键")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(isRecording ? p.onPrimaryContainer : combo == nil ? p.onSurfaceMuted : p.onSurface)
                .frame(minWidth: 96, minHeight: 28)
                .padding(.horizontal, 8)
                .background(isRecording ? p.primaryContainer : (hovered ? p.surfaceContainerHigh : p.surfaceContainerLow), in: RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(isRecording ? p.primary : p.outlineVariant)
                }
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}
