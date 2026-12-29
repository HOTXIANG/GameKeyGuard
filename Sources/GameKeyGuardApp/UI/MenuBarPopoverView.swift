import AppKit
import GameKeyGuardCore
import SwiftUI

struct MenuBarPopoverView: View {
    let controller: AppController
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        LiquidGlassGroup(spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                headerCard

                if !controller.isAccessibilityTrusted {
                    accessibilityWarningCard
                }

                foregroundAppCard

                activeProtectionCard

                footerCard
            }
            .padding(12)
            .frame(width: 320)
        }
        .onAppear {
            controller.refreshAccessibilityTrust(prompt: false)
            controller.refreshInputSources()
        }
    }

    // MARK: - Header

    private var headerCard: some View {
        HStack(spacing: 10) {
            ShieldKeyboardBadgeView(
                state: controller.appState,
                accentColor: statusColor,
                size: 36
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(statusTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                Text(statusSubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Toggle(
                "",
                isOn: Binding(
                    get: { controller.config.masterEnabled },
                    set: { controller.setMasterEnabled($0) }
                )
            )
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.small)
            .help(controller.config.masterEnabled ? "暂停防护" : "开启防护")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .liquidGlassSurface(cornerRadius: 16)
    }

    private var accessibilityWarningCard: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 1) {
                Text("缺少辅助功能权限")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                Text("授权后方可拦截冲突快捷键")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 6)

            Button("去授权") {
                controller.refreshAccessibilityTrust(prompt: true)
                controller.openAccessibilitySettings()
            }
            .controlSize(.small)
            .buttonBorderShape(.capsule)
            .tint(.orange)
            .liquidGlassButton(prominent: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .liquidGlassCard(cornerRadius: 14, tint: .orange.opacity(0.22))
    }

    // MARK: - Foreground App

    private var foregroundAppCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let app = controller.lastExternalApp {
                HStack(spacing: 10) {
                    appIconView(for: app)
                        .frame(width: 32, height: 32)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(appDisplayLabel(for: app))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        let isMatchedGame = controller.lastExternalClassification?.isGame == true
                        Text(matchReasonText(controller.lastExternalClassification))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(isMatchedGame ? Color.green : Color.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                Capsule(style: .continuous)
                                    .fill((isMatchedGame ? Color.green : Color.secondary).opacity(0.14))
                            )
                    }

                    Spacer(minLength: 0)
                }

                let isMatchedGame = controller.lastExternalClassification?.isGame == true
                Button {
                    if isMatchedGame {
                        controller.addLastExternalAppToDenylist()
                    } else {
                        controller.addLastExternalAppToAllowlist()
                    }
                } label: {
                    Label(
                        isMatchedGame ? "从游戏模式中排除" : "加入游戏模式",
                        systemImage: isMatchedGame ? "minus.circle.fill" : "plus.circle.fill"
                    )
                    .font(.system(size: 12.5, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 1)
                }
                .controlSize(.regular)
                .buttonBorderShape(.capsule)
                .tint(isMatchedGame ? .orange : .accentColor)
                .liquidGlassButton(prominent: !isMatchedGame)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "app.dashed")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                    Text("暂无外部应用记录")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
        .padding(12)
        .liquidGlassSurface(cornerRadius: 16)
    }

    // MARK: - Active Protection Summary

    private var activeProtectionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("生效中的防护")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(summaryItems.enumerated()), id: \.offset) { _, item in
                    ProtectionStatusRow(
                        icon: item.icon,
                        tint: item.tint,
                        text: item.text
                    )
                }
            }
        }
        .padding(12)
        .liquidGlassSurface(cornerRadius: 16)
    }

    // MARK: - Footer

    private var footerCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            MenuRowButton(icon: "gearshape", title: "偏好设置…", shortcut: "⌘,") {
                openSettings()
                DispatchQueue.main.async {
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            .keyboardShortcut(",", modifiers: .command)

            MenuRowButton(icon: "arrow.counterclockwise", title: "恢复本次暂停的系统快捷键", shortcut: nil) {
                controller.restoreTrackedNow()
            }

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 0.5)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)

            MenuRowButton(icon: "power", title: "退出 GameKeyGuard", shortcut: "⌘Q") {
                controller.quitApp()
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .padding(4)
        .liquidGlassSurface(cornerRadius: 14)
    }

    // MARK: - App Icon Lookup

    @ViewBuilder
    private func appIconView(for app: ProcessDescriptor) -> some View {
        if let icon = appIcon(for: app) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.08))
                .overlay {
                    Image(systemName: "app.dashed")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                }
        }
    }

    private func appIcon(for app: ProcessDescriptor) -> NSImage? {
        if let running = NSRunningApplication(processIdentifier: app.pid),
           let icon = running.icon {
            return icon
        }
        if let bundlePath = app.bundlePath, !bundlePath.isEmpty {
            return NSWorkspace.shared.icon(forFile: bundlePath)
        }
        if let executablePath = app.executablePath, !executablePath.isEmpty {
            return NSWorkspace.shared.icon(forFile: executablePath)
        }
        return nil
    }

    // MARK: - Formatting Helpers

    private var statusColor: Color {
        switch controller.appState {
        case .gamingActive:
            return .green
        case .typingInGame:
            return .orange
        case .idle:
            return .secondary
        case .paused:
            return controller.isAccessibilityTrusted ? .secondary : .red
        }
    }

    private var statusTitle: String {
        switch controller.appState {
        case .gamingActive:
            return controller.config.autoSwitchInputSource
                ? "游戏态 · \(controller.activeEnglishDisplayName)"
                : "游戏态"
        case .typingInGame:
            return controller.config.autoSwitchInputSource
                ? "打字态 · \(controller.activeTypingDisplayName)"
                : "打字态"
        case .idle:
            return "待机"
        case .paused:
            return controller.isAccessibilityTrusted ? "已暂停" : "待授权"
        }
    }

    private var statusSubtitle: String {
        let toggleDisplay = ShortcutKeyFormatter.displayString(for: controller.config.safeToggleKey)
        switch controller.appState {
        case .gamingActive:
            return "按 \(toggleDisplay) 切换打字态"
        case .typingInGame:
            return "按 \(toggleDisplay) 返回游戏态"
        case .idle:
            return "聚焦游戏后自动开启防护"
        case .paused:
            return controller.isAccessibilityTrusted ? "打开右侧开关恢复防护" : "需要辅助功能权限"
        }
    }

    private struct SummaryItem {
        let icon: String
        let tint: Color
        let text: String
    }

    private var summaryItems: [SummaryItem] {
        let toggleDisplay = ShortcutKeyFormatter.displayString(for: controller.config.safeToggleKey)

        switch controller.appState {
        case .gamingActive:
            var items: [SummaryItem] = []
            if controller.config.autoSwitchInputSource {
                items.append(
                    SummaryItem(
                        icon: "globe",
                        tint: .blue,
                        text: "已切换英文 (\(controller.activeEnglishDisplayName))"
                    )
                )
            }
            if controller.isSymbolicHotKeysDegraded {
                items.append(
                    SummaryItem(
                        icon: "exclamationmark.shield",
                        tint: .orange,
                        text: "降级模式：仅 EventTap 防护"
                    )
                )
            } else if !controller.disabledHotKeyIDs.isEmpty {
                items.append(
                    SummaryItem(
                        icon: "command.square",
                        tint: .green,
                        text: "已暂停 \(controller.disabledHotKeyIDs.count) 项系统快捷键"
                    )
                )
            }
            if controller.isTISRomanSwitchSuspendedByApp {
                items.append(
                    SummaryItem(
                        icon: "capslock",
                        tint: .indigo,
                        text: "已临时关闭系统「中/英」键切换输入法"
                    )
                )
            }
            let eventTapSummary = activeEventTapSummary
            if !eventTapSummary.isEmpty {
                items.append(
                    SummaryItem(
                        icon: "cursorarrow.click.2",
                        tint: .teal,
                        text: "已保护 \(eventTapSummary)"
                    )
                )
            }
            items.append(
                SummaryItem(
                    icon: "keyboard",
                    tint: .secondary,
                    text: "按 \(toggleDisplay) 切换打字态"
                )
            )
            return items

        case .typingInGame:
            return [
                SummaryItem(
                    icon: "keyboard.badge.ellipsis",
                    tint: .orange,
                    text: "已暂时恢复系统快捷键与常规键鼠输入"
                ),
                SummaryItem(
                    icon: "shield.lefthalf.filled",
                    tint: .green,
                    text: "按 \(toggleDisplay) 返回游戏态"
                ),
            ]

        case .idle:
            return [
                SummaryItem(
                    icon: "shield.lefthalf.filled",
                    tint: .secondary,
                    text: "当前非游戏窗口，未拦截任何快捷键"
                ),
                SummaryItem(
                    icon: "keyboard",
                    tint: .secondary,
                    text: "进入游戏后按 \(toggleDisplay) 切换打字态"
                ),
            ]

        case .paused:
            if !controller.isAccessibilityTrusted {
                return [
                    SummaryItem(
                        icon: "hand.raised.fill",
                        tint: .red,
                        text: "请授予辅助功能权限以启用游戏快捷键防护"
                    ),
                ]
            }
            return [
                SummaryItem(
                    icon: "pause.circle",
                    tint: .secondary,
                    text: "防护总开关已关闭，系统保持原始状态"
                ),
            ]
        }
    }

    private var activeEventTapSummary: String {
        var items: [String] = []
        if controller.config.presets.fixCtrlLeftClick {
            items.append("Ctrl+左键")
        }
        let presets = controller.config.presets
        if presets.blockCmdQ || presets.blockCmdH || presets.blockCmdW || presets.blockCmdM {
            items.append("窗口误触")
        }
        if presets.blockCmdTab {
            items.append("Cmd+Tab")
        }
        let enabledCustomCount = controller.config.customRules.filter(\.enabled).count
        if enabledCustomCount > 0 {
            items.append("\(enabledCustomCount) 条自定义规则")
        }
        return items.joined(separator: " / ")
    }

    private func appDisplayLabel(for app: ProcessDescriptor) -> String {
        if let execPath = app.executablePath, !execPath.isEmpty {
            let base = (execPath as NSString).lastPathComponent
            if GameProcessClassifier.isGenericHostProcess(app)
                && base.caseInsensitiveCompare(app.localizedName) != .orderedSame {
                return "\(app.localizedName) (\(base))"
            }
        }
        return app.localizedName
    }

    private func matchReasonText(_ result: ClassificationResult?) -> String {
        guard let result else {
            return "未检测"
        }
        return MatchReasonFormatter.displayText(for: result.reason)
    }
}

enum MatchReasonFormatter {
    static func displayText(for reason: MatchReason) -> String {
        switch reason {
        case let .denylisted(name):
            return "手动排除（\(name)）"
        case let .allowlisted(name):
            return "手动名单（\(name)）"
        case .gameCategory:
            return "自动识别（游戏分类）"
        case .knownGamePath:
            return "自动识别（游戏库路径）"
        case .minecraftJava:
            return "自动识别（Minecraft）"
        case .knownBundleID:
            return "自动识别（内置游戏清单）"
        case .excludedLauncher:
            return "已跳过（游戏启动器）"
        case .notMatched:
            return "未命中游戏规则"
        }
    }
}

private struct ProtectionStatusRow: View {
    let icon: String
    let tint: Color
    let text: String

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 16, height: 16)

            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct MenuRowButton: View {
    let icon: String
    let title: String
    let shortcut: String?
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isHovered ? .primary : .secondary)
                    .frame(width: 16)

                Text(title)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary)

                Spacer()

                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.10) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
