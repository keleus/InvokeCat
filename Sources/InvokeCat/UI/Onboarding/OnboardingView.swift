import AppKit
import InvokeCatCore
import SwiftUI

struct OnboardingView: View {
    @ObservedObject var helper = HelperManager.shared
    @Environment(\.colorScheme) private var colorScheme
    let onClose: () -> Void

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
                    Text("安装独立 Helper 并授权一次，后续更新主程序无需再重复授权。")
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
                    number: 1,
                    isDone: helper.isInstalled && helper.isRunning,
                    title: "安装独立辅助组件（InvokeCatHelper）",
                    description: "独立常驻于 Application Support 目录，主程序更新不会改变 Helper 签名。",
                    p: p
                ) {
                    if helper.isInstalled && helper.isRunning {
                        Label("已运行", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(p.success)
                    } else if helper.isInstalled {
                        Button("启动 Helper") {
                            helper.launchInstalledHelper()
                        }
                        .buttonStyle(MD3FilledButtonStyle())
                    } else {
                        Button("一键安装") {
                            helper.installAndStartHelper(forceReinstall: false)
                        }
                        .buttonStyle(MD3FilledButtonStyle())
                    }
                }

                stepCard(
                    number: 2,
                    isDone: helper.isRunning && helper.isHelperAXTrusted,
                    title: "授予 InvokeCatHelper 辅助功能权限",
                    description: "用于划词触发与剪切板自动粘贴。请在系统设置中勾选 InvokeCatHelper。",
                    p: p
                ) {
                    if helper.isRunning && helper.isHelperAXTrusted {
                        Label("已授权", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(p.success)
                    } else {
                        HStack(spacing: 6) {
                            if helper.isInstalled {
                                Button("定位") {
                                    helper.revealHelperInFinder()
                                }
                                .buttonStyle(MD3OutlinedButtonStyle())
                                .help("在 Finder 中显示 InvokeCatHelper.app")
                            }
                            Button("前往授权") {
                                helper.requestHelperAccessibilityPrompt()
                            }
                            .buttonStyle(MD3FilledButtonStyle())
                            .disabled(!helper.isInstalled)
                        }
                    }
                }

                if let error = helper.lastError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(p.error)
                        .frame(maxWidth: .infinity, alignment: .leading)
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

                if !(helper.isRunning && helper.isHelperAXTrusted) {
                    Button("稍后设置") {
                        AppSettingsStore.shared.data.hasCompletedOnboarding = true
                        onClose()
                    }
                    .buttonStyle(MD3OutlinedButtonStyle())
                }

                Button(helper.isRunning && helper.isHelperAXTrusted ? "开始使用" : "完成") {
                    AppSettingsStore.shared.data.hasCompletedOnboarding = true
                    onClose()
                }
                .buttonStyle(MD3FilledButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(p.surfaceContainerLow)
        }
        .frame(width: 504, height: 386)
        .background(p.surface)
        .ignoresSafeArea()
    }

    private func stepCard<Action: View>(
        number: Int,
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
                    .frame(width: 28, height: 28)
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(p.success)
                } else {
                    Text("\(number)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(p.onPrimaryContainer)
                }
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
