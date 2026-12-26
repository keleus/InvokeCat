import AppKit
import SwiftUI

/// Material Design 3 (Google Material You) solid tonal color system — adaptive Light & Dark.
struct MD3Palette {
    let isDark: Bool

    init(_ colorScheme: ColorScheme) {
        self.isDark = (colorScheme == .dark)
    }

    // Surfaces (solid, crisp, tonal elevation)
    var surface: Color {
        isDark ? Color(hex: 0x131314) : Color(hex: 0xF8F9FA)
    }
    var surfaceContainerLowest: Color {
        isDark ? Color(hex: 0x1E1F20) : Color(hex: 0xFFFFFF)
    }
    var surfaceContainerLow: Color {
        isDark ? Color(hex: 0x1B1C1E) : Color(hex: 0xF0F4F9)
    }
    var surfaceContainer: Color {
        isDark ? Color(hex: 0x282A2C) : Color(hex: 0xE9EEF6)
    }
    var surfaceContainerHigh: Color {
        isDark ? Color(hex: 0x333537) : Color(hex: 0xDFE6F0)
    }

    // Primary & Containers (Google Blue M3 Baseline)
    var primary: Color {
        isDark ? Color(hex: 0xA8C7FA) : Color(hex: 0x0B57D0)
    }
    var onPrimary: Color {
        isDark ? Color(hex: 0x062E6F) : Color(hex: 0xFFFFFF)
    }
    var primaryContainer: Color {
        isDark ? Color(hex: 0x0842A0) : Color(hex: 0xD3E3FD)
    }
    var onPrimaryContainer: Color {
        isDark ? Color(hex: 0xD3E3FD) : Color(hex: 0x041E49)
    }

    // Secondary Container (Signature M3 Active Selection Pill)
    var secondaryContainer: Color {
        isDark ? Color(hex: 0x004A77) : Color(hex: 0xD3E3FD)
    }
    var onSecondaryContainer: Color {
        isDark ? Color(hex: 0xC2E7FF) : Color(hex: 0x041E49)
    }

    // Tertiary / Semantic
    var success: Color {
        isDark ? Color(hex: 0x81C995) : Color(hex: 0x146C2E)
    }
    var successContainer: Color {
        isDark ? Color(hex: 0x0F5223) : Color(hex: 0xC4EED0)
    }
    var warning: Color {
        isDark ? Color(hex: 0xFDD663) : Color(hex: 0xB06000)
    }
    var error: Color {
        isDark ? Color(hex: 0xF2B8B5) : Color(hex: 0xB3261E)
    }

    var onError: Color {
        isDark ? Color(hex: 0x601410) : Color(hex: 0xFFFFFF)
    }

    // Text & Outlines
    var onSurface: Color {
        isDark ? Color(hex: 0xE3E3E3) : Color(hex: 0x1F1F1F)
    }
    var onSurfaceVariant: Color {
        isDark ? Color(hex: 0xC4C7C5) : Color(hex: 0x444746)
    }
    var onSurfaceMuted: Color {
        isDark ? Color(hex: 0xA6AAA8) : Color(hex: 0x626664)
    }
    var outline: Color {
        isDark ? Color(hex: 0x5E5E5E) : Color(hex: 0xC4C7C5)
    }
    var outlineVariant: Color {
        isDark ? Color(hex: 0x333537) : Color(hex: 0xE0E5EC)
    }
    var shadowColor: Color {
        Color.black.opacity(isDark ? 0.55 : 0.16)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

// MARK: - Material Design 3 Reusable Primitives

enum MD3Typography {
    static let rowTitle = Font.system(size: 12.5, weight: .medium)
    static let control = Font.system(size: 12, weight: .medium)
    static let supporting = Font.system(size: 11.5)
    static let caption = Font.system(size: 11)
}

struct MD3Divider: View {
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        Rectangle()
            .fill(MD3Palette(colorScheme).outlineVariant)
            .frame(height: 1)
    }
}

struct MD3VerticalDivider: View {
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        Rectangle()
            .fill(MD3Palette(colorScheme).outlineVariant)
            .frame(width: 1)
    }
}

struct MD3KeyHint: View {
    let key: String
    let label: String
    @Environment(\.colorScheme) private var colorScheme

    init(_ key: String, _ label: String) {
        self.key = key
        self.label = label
    }

    var body: some View {
        let p = MD3Palette(colorScheme)
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(p.onSurfaceVariant)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text(label)
                .font(MD3Typography.caption)
                .foregroundStyle(p.onSurfaceMuted)
        }
    }
}

struct MD3RowBackground: ViewModifier {
    let p: MD3Palette
    let isSelected: Bool
    let radius: CGFloat
    var idle: Color = .clear
    @State private var hovered = false

    func body(content: Content) -> some View {
        content
            .background(isSelected ? p.secondaryContainer : (hovered ? p.surfaceContainer : idle),
                        in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { hovered = $0 }
    }
}

private struct MD3ButtonFeedback: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if enabled && hovered {
                    Capsule().fill(Color.primary.opacity(0.07)).allowsHitTesting(false)
                }
            }
            .opacity(enabled ? 1 : 0.5)
            .onHover { hovered = $0 }
    }
}

struct MD3FilledButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    var isDestructive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let p = MD3Palette(colorScheme)
        configuration.label
            .font(MD3Typography.control)
            .foregroundStyle(isDestructive ? p.onError : p.onPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill((isDestructive ? p.error : p.primary).opacity(configuration.isPressed ? 0.85 : 1.0))
            )
            .modifier(MD3ButtonFeedback())
    }
}

struct MD3TonalButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        let p = MD3Palette(colorScheme)
        configuration.label
            .font(MD3Typography.control)
            .foregroundStyle(p.onSecondaryContainer)
            .padding(.horizontal, 12)
            .padding(.vertical, 5.5)
            .background(
                Capsule()
                    .fill(p.secondaryContainer.opacity(configuration.isPressed ? 0.78 : 1.0))
            )
            .modifier(MD3ButtonFeedback())
    }
}

struct MD3OutlinedButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        let p = MD3Palette(colorScheme)
        configuration.label
            .font(MD3Typography.control)
            .foregroundStyle(p.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(configuration.isPressed ? p.surfaceContainer : Color.clear)
            )
            .overlay(
                Capsule()
                    .strokeBorder(p.outline, lineWidth: 1)
            )
            .modifier(MD3ButtonFeedback())
    }
}

struct MD3ChipBadge: View {
    let text: String
    var highlighted: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = MD3Palette(colorScheme)
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(highlighted ? p.onPrimaryContainer : p.onSurfaceVariant)
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(highlighted ? p.primaryContainer : p.surfaceContainer)
            )
    }
}

// MARK: - Material Design 3 Exposed Dropdown & Action Menu

struct MD3DropdownOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    let subtitle: String?

    var id: Value { value }

    init(_ value: Value, title: String, subtitle: String? = nil) {
        self.value = value
        self.title = title
        self.subtitle = subtitle
    }
}

struct MD3Dropdown<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [MD3DropdownOption<Value>]
    var width: CGFloat? = nil
    var searchPrompt: String? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var isExpanded = false
    @State private var isHovered = false

    private var selectedTitle: String {
        options.first(where: { $0.value == selection })?.title ?? ""
    }

    var body: some View {
        let p = MD3Palette(colorScheme)
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 8) {
                Text(selectedTitle)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(p.onSurface)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isExpanded ? p.primary : p.onSurfaceVariant)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    .animation(.easeOut(duration: 0.14), value: isExpanded)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .frame(width: width)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isExpanded ? p.surfaceContainerHigh : (isHovered ? p.surfaceContainerHigh.opacity(0.75) : p.surfaceContainer))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isExpanded ? p.primary : p.outlineVariant, lineWidth: isExpanded ? 1.5 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .popover(isPresented: $isExpanded, arrowEdge: .bottom) {
            MD3DropdownMenu(options: options, selected: selection, width: width ?? 180,
                            searchPrompt: searchPrompt, p: p) { value in
                selection = value
                isExpanded = false
            }
            .presentationBackground(p.surfaceContainerLowest)
        }
    }
}

struct MD3DropdownMenu<Value: Hashable>: View {
    let options: [MD3DropdownOption<Value>]
    let selected: Value
    let width: CGFloat
    let searchPrompt: String?
    let p: MD3Palette
    let choose: (Value) -> Void
    @State private var query = ""

    var body: some View {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = keyword.isEmpty ? options : options.filter {
            $0.title.localizedCaseInsensitiveContains(keyword)
        }
        VStack(alignment: .leading, spacing: 6) {
            if let searchPrompt {
                TextField(searchPrompt, text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        if !keyword.isEmpty, let first = matches.first { choose(first.value) }
                    }
            }
            if searchPrompt != nil || options.count > 8 {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) { rows(matches) }
                    }
                    .frame(height: 280)
                    .overlay {
                        if matches.isEmpty { Text("无匹配项").foregroundStyle(p.onSurfaceMuted) }
                    }
                    .onAppear { proxy.scrollTo(selected, anchor: .center) }
                    .onChange(of: query) { _, _ in
                        if let first = matches.first { proxy.scrollTo(first.id, anchor: .top) }
                    }
                }
                .frame(width: max(width, 248))
            } else {
                VStack(spacing: 2) { rows(matches) }
            }
        }
        .padding(6)
        .frame(minWidth: max(width, 170))
        .background(p.surfaceContainerLowest)
    }

    private func rows(_ matches: [MD3DropdownOption<Value>]) -> some View {
        ForEach(matches) { option in
            MD3MenuRowButton(title: option.title, subtitle: option.subtitle,
                             isSelected: option.value == selected, p: p) {
                choose(option.value)
            }
            .help(option.title)
        }
    }
}

/// Keep each control group together when a settings card gets narrow.
struct MD3AdaptiveRow<Fields: View, Actions: View>: View {
    @ViewBuilder let fields: Fields
    @ViewBuilder let actions: Actions

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                HStack(spacing: 8) { fields }
                Spacer(minLength: 0)
                HStack(spacing: 8) { actions }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) { fields }
                HStack(spacing: 8) { actions }
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

struct MD3ActionMenuItem: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String?
    let icon: String?
    let dividerBefore: Bool
    let action: () -> Void

    init(
        title: String,
        subtitle: String? = nil,
        icon: String? = nil,
        dividerBefore: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.dividerBefore = dividerBefore
        self.action = action
    }
}

struct MD3ActionMenuButton: View {
    let title: String
    var systemImage: String = "plus"
    var menuMinWidth: CGFloat = 230
    var maxMenuHeight: CGFloat = 280
    let items: [MD3ActionMenuItem]

    @Environment(\.colorScheme) private var colorScheme
    @State private var isExpanded = false
    @State private var isHovered = false

    var body: some View {
        let p = MD3Palette(colorScheme)
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(MD3Typography.control)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    .animation(.easeOut(duration: 0.14), value: isExpanded)
            }
            .foregroundStyle(p.onPrimaryContainer)
            .padding(.horizontal, 13)
            .frame(height: 30)
            .background(
                Capsule()
                    .fill(isExpanded || isHovered ? p.primaryContainer.opacity(0.85) : p.primaryContainer)
            )
            .overlay(
                Capsule()
                    .strokeBorder(isExpanded ? p.primary : Color.clear, lineWidth: 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .popover(isPresented: $isExpanded, arrowEdge: .bottom) {
            Group {
                if items.count > 7 {
                    ScrollView {
                        menuListContent(p)
                    }
                    .frame(maxHeight: maxMenuHeight)
                    .scrollIndicators(.automatic)
                } else {
                    menuListContent(p)
                }
            }
            .frame(minWidth: menuMinWidth)
            .background(p.surfaceContainerLowest)
            .presentationBackground(p.surfaceContainerLowest)
        }
    }

    private func menuListContent(_ p: MD3Palette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if items.isEmpty {
                Text("无可选项")
                    .font(MD3Typography.supporting)
                    .foregroundStyle(p.onSurfaceMuted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            } else {
                ForEach(items) { item in
                    if item.dividerBefore {
                        MD3Divider()
                            .padding(.vertical, 4)
                            .padding(.horizontal, 6)
                    }
                    MD3MenuRowButton(
                        title: item.title,
                        subtitle: item.subtitle,
                        icon: item.icon,
                        isSelected: false,
                        p: p
                    ) {
                        isExpanded = false
                        item.action()
                    }
                }
            }
        }
        .padding(6)
    }
}

private struct MD3MenuRowButton: View {
    let title: String
    var subtitle: String? = nil
    var icon: String? = nil
    let isSelected: Bool
    let p: MD3Palette
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isSelected ? p.primary : p.onSurfaceVariant)
                        .frame(width: 16)
                }

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? p.onSecondaryContainer : p.onSurface)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(isSelected ? p.onSecondaryContainer.opacity(0.75) : p.onSurfaceMuted)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 10)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(p.primary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, subtitle == nil ? 7 : 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? p.secondaryContainer : (isHovered ? p.surfaceContainerLow : Color.clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
