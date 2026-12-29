import AppKit
import GameKeyGuardCore
import SwiftUI

struct MenuBarPopoverView: View {
    let controller: AppController
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection

            if !controller.isAccessibilityTrusted {
                accessibilityWarningBanner
            }

            Divider()

            foregroundAppSection

            Divider()

            activeProtectionSection

            Divider()

            footerActions
        }
        .padding(14)
        .frame(width: 308)
        .onAppear {
            controller.refreshAccessibilityTrust(prompt: false)
            controller.refreshInputSources()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                Text(statusTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule(style: .continuous)
                    .fill(statusColor.opacity(0.14))
            )

            Spacer(minLength: 8)

            Button(controller.config.masterEnabled ? "暂停防护" : "开启防护") {
                controller.toggleMaster()
            }
            .controlSize(.small)
        }
    }

    private var accessibilityWarningBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("缺少辅助功能权限")
                .font(.caption)
                .foregroundStyle(.primary)
            Spacer()
            Button("去授权") {
                controller.refreshAccessibilityTrust(prompt: true)
                controller.openAccessibilitySettings()
            }
            .controlSize(.mini)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
    }

    // MARK: - Foreground App

    private var foregroundAppSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let app = controller.lastExternalApp {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("当前前台：")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(appDisplayLabel(for: app))
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("命中来源：")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(matchReasonText(controller.lastExternalClassification))
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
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
                        systemImage: isMatchedGame ? "minus.circle" : "plus.circle"
                    )
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.small)
                .padding(.top, 2)
            } else {
                Text("当前前台：暂无外部应用记录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Active Protection Summary

    private var activeProtectionSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("生效中的防护")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach(summaryLines, id: \.self) { line in
                HStack(alignment: .top, spacing: 6) {
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Footer

    private var footerActions: some View {
        VStack(alignment: .leading, spacing: 2) {
            MenuRowButton(title: "偏好设置…", shortcut: "⌘,") {
                openSettings()
                DispatchQueue.main.async {
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            .keyboardShortcut(",", modifiers: .command)

            MenuRowButton(title: "恢复本次暂停的系统快捷键", shortcut: nil) {
                controller.restoreTrackedNow()
            }

            Divider()
                .padding(.vertical, 4)

            MenuRowButton(title: "退出 GameKeyGuard", shortcut: "⌘Q") {
                controller.quitApp()
            }
            .keyboardShortcut("q", modifiers: .command)
        }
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

    private var summaryLines: [String] {
        let toggleDisplay = ShortcutKeyFormatter.displayString(for: controller.config.safeToggleKey)

        switch controller.appState {
        case .gamingActive:
            var lines: [String] = []
            if controller.config.autoSwitchInputSource {
                lines.append("已切换英文 (\(controller.activeEnglishDisplayName))")
            }
            if controller.isSymbolicHotKeysDegraded {
                lines.append("降级模式：仅 EventTap 防护")
            } else if !controller.disabledHotKeyIDs.isEmpty {
                lines.append("已暂停 \(controller.disabledHotKeyIDs.count) 项系统快捷键")
            }
            if controller.isTISRomanSwitchSuspendedByApp {
                lines.append("已临时关闭系统「中/英」键切换输入法")
            }
            let eventTapSummary = activeEventTapSummary
            if !eventTapSummary.isEmpty {
                lines.append("已保护 \(eventTapSummary)")
            }
            lines.append("按 \(toggleDisplay) 切换打字态")
            return lines

        case .typingInGame:
            return [
                "已暂时恢复系统快捷键与常规键鼠输入",
                "按 \(toggleDisplay) 返回游戏态",
            ]

        case .idle:
            return [
                "当前非游戏窗口，未拦截任何快捷键",
                "进入游戏后按 \(toggleDisplay) 切换打字态",
            ]

        case .paused:
            if !controller.isAccessibilityTrusted {
                return ["请授予辅助功能权限以启用游戏快捷键防护"]
            }
            return ["防护总开关已关闭，系统保持原始状态"]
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

private struct MenuRowButton: View {
    let title: String
    let shortcut: String?
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Spacer()
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered ? Color.accentColor.opacity(0.14) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
