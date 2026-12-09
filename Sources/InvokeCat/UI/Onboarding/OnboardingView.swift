import AppKit
import Combine
import InvokeCatCore
import SwiftUI

struct OnboardingView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isTrusted: Bool = AccessibilityHelper.isTrusted
    let onClose: () -> Void

    private let timer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()

    var body: some View {
        let p = MD3Palette(colorScheme)
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(p.primaryContainer)
                        .frame(width: 44, height: 44)
                    Image(systemName: "cat.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(p.onPrimaryContainer)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("欢迎使用 InvokeCat")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(p.onSurface)
                    Text("授予一次辅助功能权限即可启用全部能力，固定签名后更新无需重复授权。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(p.onSurfaceMuted)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 30)
            .padding(.bottom, 18)

            MD3Divider()

            VStack(spacing: 12) {
                stepCard(
                    isDone: isTrusted,
                    title: "授予 InvokeCat 辅助功能权限",
                    description: "用于鼠标划词翻译/解码、剪切板自动粘贴以及清洁模式锁定键盘。请在系统设置中勾选 InvokeCat。",
                    p: p
                ) {
                    if isTrusted {
                        Label("已授权", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(p.success)
                    } else {
                        Button("前往授权") {
                            AccessibilityHelper.requestPermissionPrompt()
                            AccessibilityHelper.openAccessibilitySettings()
                        }
                        .buttonStyle(MD3FilledButtonStyle())
                    }
                }
            }
            .padding(20)

            Spacer(minLength: 0)
            MD3Divider()

            HStack {
                Text("快捷键：⌥Space 启动器 · ⇧⌘V 剪切板")
                    .font(.system(size: 11))
                    .foregroundStyle(p.onSurfaceMuted)

                Spacer()

                if !isTrusted {
                    Button("稍后设置") {
                        AppSettingsStore.shared.data.hasCompletedOnboarding = true
                        onClose()
                    }
                    .buttonStyle(MD3OutlinedButtonStyle())
                }

                Button(isTrusted ? "开始使用" : "完成") {
                    AppSettingsStore.shared.data.hasCompletedOnboarding = true
                    onClose()
                }
                .buttonStyle(MD3FilledButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(p.surfaceContainerLow)
        }
        .frame(width: 504, height: 300)
        .background(p.surface)
        .ignoresSafeArea()
        .onReceive(timer) { _ in
            let nowTrusted = AccessibilityHelper.isTrusted
            let becameTrusted = !isTrusted && nowTrusted
            isTrusted = nowTrusted
            if becameTrusted {
                AppSettingsStore.shared.data.hasCompletedOnboarding = true
                // Close automatically once permission is granted so it won't pop back up on later activation
                let delay: TimeInterval = NSApp.isActive ? 0.6 : 0.1
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    onClose()
                }
            }
        }
    }

    private func stepCard<Action: View>(
        isDone: Bool,
        title: String,
        description: String,
        p: MD3Palette,
        @ViewBuilder action: () -> Action
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle()
                    .fill(isDone ? p.successContainer : p.primaryContainer)
                    .frame(width: 30, height: 30)
                Image(systemName: isDone ? "checkmark" : "hand.raised.fill")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(isDone ? p.success : p.onPrimaryContainer)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(p.onSurface)
                Text(description)
                    .font(.system(size: 11))
                    .foregroundStyle(p.onSurfaceMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            action()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(p.surfaceContainerLowest)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(p.outlineVariant, lineWidth: 1)
        )
    }
}
