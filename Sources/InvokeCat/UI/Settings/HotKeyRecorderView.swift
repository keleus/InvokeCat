import AppKit
import Carbon
import InvokeCatCore
import SwiftUI

struct HotKeyRecorderButton: View {
    @Binding var combo: HotKeyCombo
    var onChanged: (HotKeyCombo) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        let p = MD3Palette(colorScheme)
        Button {
            if isRecording {
                stopRecording()
            } else {
                startRecording()
            }
        } label: {
            Text(isRecording ? "按下新快捷键…" : combo.displayString)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(isRecording ? p.onPrimaryContainer : p.onSurface)
                .frame(minWidth: 112, minHeight: 28)
                .padding(.horizontal, 12)
                .background(
                    Capsule()
                        .fill(isRecording ? p.primaryContainer : p.surfaceContainer)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(isRecording ? p.primary : p.outlineVariant, lineWidth: isRecording ? 1.5 : 1)
                )
        }
        .buttonStyle(.plain)
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape cancels
                stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            var carbonMods: UInt32 = 0
            if flags.contains(.command) { carbonMods |= UInt32(cmdKey) }
            if flags.contains(.option) { carbonMods |= UInt32(optionKey) }
            if flags.contains(.control) { carbonMods |= UInt32(controlKey) }
            if flags.contains(.shift) { carbonMods |= UInt32(shiftKey) }

            guard carbonMods != 0 else { return nil }

            let newCombo = HotKeyCombo(keyCode: UInt32(event.keyCode), modifiers: carbonMods)
            combo = newCombo
            onChanged(newCombo)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
