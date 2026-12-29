import AppKit
import GameKeyGuardCore
import os
import SwiftUI

struct SettingsView: View {
    let controller: AppController

    var body: some View {
        TabView {
            GeneralSettingsTab(controller: controller)
                .tabItem {
                    Label("通用", systemImage: "gearshape")
                }

            ShortcutProtectionSettingsTab(controller: controller)
                .tabItem {
                    Label("快捷键防护", systemImage: "command")
                }

            GameDetectionSettingsTab(controller: controller)
                .tabItem {
                    Label("游戏识别", systemImage: "gamecontroller")
                }

            StatusDiagnosticsSettingsTab(controller: controller)
                .tabItem {
                    Label("状态与诊断", systemImage: "waveform.path.ecg")
                }
        }
        .frame(width: 680, height: 540)
        .background(
            SettingsWindowFocusBridge { focused in
                controller.notifySettingsWindowFocused(focused)
            }
        )
        .onAppear {
            controller.refreshAccessibilityTrust(prompt: false)
            controller.refreshInputSources()
            controller.notifySettingsWindowFocused(true)
        }
        .onDisappear {
            controller.notifySettingsWindowFocused(false)
        }
    }
}

// MARK: - Window Focus Bridge (Review Focus #1)

private struct SettingsWindowFocusBridge: NSViewRepresentable {
    let onFocusChanged: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> FocusTrackingView {
        let view = FocusTrackingView()
        view.onFocusChanged = onFocusChanged
        return view
    }

    func updateNSView(_ nsView: FocusTrackingView, context: Context) {
        nsView.onFocusChanged = onFocusChanged
    }

    final class FocusTrackingView: NSView {
        var onFocusChanged: (@MainActor (Bool) -> Void)?
        private weak var trackedWindow: NSWindow?
        private let observerBag = WindowObserverBag()

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observerBag.removeAll()

            guard let window else {
                trackedWindow = nil
                return
            }
            trackedWindow = window

            let center = NotificationCenter.default
            observerBag.store([
                center.addObserver(
                    forName: NSWindow.didBecomeKeyNotification,
                    object: nil,
                    queue: .main
                ) { [weak self] notification in
                    let noteWindow = notification.object as? NSWindow
                    MainActor.assumeIsolated {
                        guard let self, let tracked = self.trackedWindow else {
                            return
                        }
                        if noteWindow === tracked || noteWindow?.sheetParent === tracked {
                            self.onFocusChanged?(true)
                        }
                    }
                },
                center.addObserver(
                    forName: NSWindow.didResignKeyNotification,
                    object: nil,
                    queue: .main
                ) { [weak self] notification in
                    let noteWindow = notification.object as? NSWindow
                    MainActor.assumeIsolated {
                        guard let self, let tracked = self.trackedWindow else {
                            return
                        }
                        guard noteWindow === tracked || noteWindow?.sheetParent === tracked else {
                            return
                        }
                        let keyWindow = NSApp.keyWindow
                        let stillFocused = (keyWindow === tracked)
                            || (keyWindow?.sheetParent === tracked)
                            || (tracked.attachedSheet?.isKeyWindow == true)
                        if !stillFocused {
                            self.onFocusChanged?(false)
                        }
                    }
                },
                center.addObserver(
                    forName: NSWindow.willCloseNotification,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.onFocusChanged?(false)
                    }
                },
            ])

            let isCurrentlyFocused = window.isKeyWindow || window.attachedSheet?.isKeyWindow == true
            if isCurrentlyFocused || window.isVisible {
                MainActor.assumeIsolated {
                    onFocusChanged?(true)
                }
            }
        }

        deinit {
            observerBag.removeAll()
        }
    }
}

private final class WindowObserverBag: @unchecked Sendable {
    private struct Storage: @unchecked Sendable {
        var tokens: [NSObjectProtocol] = []
    }

    private let lock = OSAllocatedUnfairLock(initialState: Storage())

    func store(_ tokens: [NSObjectProtocol]) {
        lock.withLockUnchecked {
            $0.tokens = tokens
        }
    }

    func removeAll() {
        let removed = lock.withLockUnchecked { storage -> [NSObjectProtocol] in
            let copy = storage.tokens
            storage.tokens.removeAll()
            return copy
        }
        let center = NotificationCenter.default
        for token in removed {
            center.removeObserver(token)
        }
    }
}

// MARK: - Tab 1: 通用

private struct GeneralSettingsTab: View {
    let controller: AppController

    @State private var pendingToggleKey: SafeToggleKey?
    @State private var conflictingRuleIDs: [UUID] = []
    @State private var showingToggleConflictAlert = false

    private var asciiInputSources: [InputSourceInfo] {
        controller.availableInputSources.filter { $0.isASCIICapable && $0.isSelectCapable }
    }

    private var nonASCIIInputSources: [InputSourceInfo] {
        controller.availableInputSources.filter { !$0.isASCIICapable && $0.isSelectCapable }
    }

    private var statusAccentColor: Color {
        switch controller.appState {
        case .gamingActive:
            return .green
        case .typingInGame:
            return .orange
        case .idle:
            return .accentColor
        case .paused:
            return controller.isAccessibilityTrusted ? .secondary : .red
        }
    }

    private var statusPillTitle: String {
        switch controller.appState {
        case .gamingActive:
            return "游戏态"
        case .typingInGame:
            return "打字态"
        case .idle:
            return "待机"
        case .paused:
            return controller.isAccessibilityTrusted ? "已暂停" : "待授权"
        }
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    ShieldKeyboardBadgeView(
                        state: controller.appState,
                        accentColor: statusAccentColor,
                        size: 42
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("GameKeyGuard")
                            .font(.system(size: 16, weight: .semibold))
                        Text("macOS 游戏快捷键与输入法双层防护")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusAccentColor)
                            .frame(width: 7, height: 7)
                        Text(statusPillTitle)
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .liquidGlassCapsule(tint: statusAccentColor.opacity(0.18))
                }
                .padding(.vertical, 4)
            }

            Section("运行与启动") {
                Toggle(
                    "启用 GameKeyGuard 总防护",
                    isOn: Binding(
                        get: { controller.config.masterEnabled },
                        set: { controller.setMasterEnabled($0) }
                    )
                )

                Toggle(
                    "开机自动启动（SMAppService）",
                    isOn: Binding(
                        get: { controller.config.launchAtLogin },
                        set: { controller.updateLaunchAtLogin($0) }
                    )
                )

                if let errorText = controller.launchAtLoginError {
                    Text(errorText)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Toggle(
                    "显示状态切换浮层提示 (HUD)",
                    isOn: Binding(
                        get: { controller.config.showHUD },
                        set: { newValue in
                            controller.updateConfig { $0.showHUD = newValue }
                        }
                    )
                )
            }

            Section("辅助功能权限") {
                HStack(spacing: 10) {
                    Label(
                        controller.isAccessibilityTrusted ? "已授权" : "未授权",
                        systemImage: controller.isAccessibilityTrusted
                            ? "checkmark.shield.fill"
                            : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(controller.isAccessibilityTrusted ? Color.green : Color.orange)

                    Spacer()

                    Button("刷新状态") {
                        controller.refreshAccessibilityTrust(prompt: false)
                    }
                    .buttonBorderShape(.capsule)
                    .liquidGlassButton()

                    if !controller.isAccessibilityTrusted {
                        Button("请求授权…") {
                            controller.refreshAccessibilityTrust(prompt: true)
                        }
                        .buttonBorderShape(.capsule)
                        .liquidGlassButton(prominent: true)
                    }

                    Button("打开系统设置…") {
                        controller.openAccessibilitySettings()
                    }
                    .buttonBorderShape(.capsule)
                    .liquidGlassButton()
                }

                Text("仅使用辅助功能权限（不申请屏幕录制）。若使用本地 ad-hoc 签名重新构建，需在系统设置中重新勾选 GameKeyGuard。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("安全切换键（游戏态 ↔ 打字态）") {
                LabeledContent("当前切换键") {
                    SafeToggleKeyRecorderView(
                        currentKey: controller.config.safeToggleKey,
                        existingRules: controller.config.customRules
                    ) { recordedKey in
                        let conflicts = ShortcutConflictChecker.findConflictingRules(
                            for: recordedKey,
                            in: controller.config.customRules
                        )
                        if conflicts.isEmpty {
                            controller.updateSafeToggleKey(recordedKey)
                        } else {
                            pendingToggleKey = recordedKey
                            conflictingRuleIDs = conflicts
                            showingToggleConflictAlert = true
                        }
                    }
                }

                Text("支持单修饰键轻按（如右 ⌘，按住 ≤ 400ms 且无其他键鼠操作时触发）或任意常规单键/组合键（如 F8、⌥\\）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("输入法管理") {
                Toggle(
                    "进入游戏自动切换英文输入法",
                    isOn: Binding(
                        get: { controller.config.autoSwitchInputSource },
                        set: { newValue in
                            controller.updateConfig { $0.autoSwitchInputSource = newValue }
                        }
                    )
                )

                Picker(
                    "游戏态英文输入法",
                    selection: Binding(
                        get: { controller.config.englishInputSourceID ?? "" },
                        set: { newValue in
                            controller.updateConfig {
                                $0.englishInputSourceID = newValue.isEmpty ? nil : newValue
                            }
                        }
                    )
                ) {
                    Text("自动（优先 ABC）").tag("")
                    ForEach(asciiInputSources, id: \.id) { source in
                        Text("\(source.localizedName) (\(source.id))").tag(source.id)
                    }
                }
                .disabled(!controller.config.autoSwitchInputSource)

                Picker(
                    "首选打字输入法",
                    selection: Binding(
                        get: { controller.config.preferredTypingInputSourceID ?? "" },
                        set: { newValue in
                            controller.updateConfig {
                                $0.preferredTypingInputSourceID = newValue.isEmpty ? nil : newValue
                            }
                        }
                    )
                ) {
                    Text("自动（优先进入前或首个非 ASCII 输入法）").tag("")
                    ForEach(nonASCIIInputSources, id: \.id) { source in
                        Text("\(source.localizedName) (\(source.id))").tag(source.id)
                    }
                }
                .disabled(!controller.config.autoSwitchInputSource)

                HStack {
                    Spacer()
                    Button("重新读取输入法列表") {
                        controller.refreshInputSources()
                    }
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .alert("安全切换键与自定义规则冲突", isPresented: $showingToggleConflictAlert) {
            Button("禁用冲突规则并保存") {
                if let pendingToggleKey {
                    controller.updateSafeToggleKey(
                        pendingToggleKey,
                        disablingConflictingRuleIDs: conflictingRuleIDs
                    )
                }
                pendingToggleKey = nil
                conflictingRuleIDs = []
            }
            Button("取消", role: .cancel) {
                pendingToggleKey = nil
                conflictingRuleIDs = []
            }
        } message: {
            Text("所选安全切换键与 \(conflictingRuleIDs.count) 条已启用的自定义快捷键规则冲突。是否自动禁用这些冲突规则并保存？")
        }
    }
}

// MARK: - Tab 2: 快捷键防护

private struct ShortcutProtectionSettingsTab: View {
    let controller: AppController

    @State private var editingRule: CustomShortcutRule?
    @State private var isCreatingNewRule = false

    var body: some View {
        Form {
            Section("内置预设防护") {
                presetToggle(
                    "Ctrl + 左键不触发右键",
                    subtitle: "仅剥离鼠标事件上的 Control 位，保持键盘疾跑与左键攻击正常",
                    get: { $0.presets.fixCtrlLeftClick },
                    set: { $0.presets.fixCtrlLeftClick = $1 }
                )

                presetToggle(
                    "系统输入法切换防护",
                    subtitle: "暂停 Symbolic HotKey 60/61；保留 Caps Lock 按键本身，若 TISRomanSwitchState 原为 1 则临时置为 0",
                    get: { $0.presets.protectInputSourceSwitch },
                    set: { $0.presets.protectInputSourceSwitch = $1 }
                )

                presetToggle(
                    "桌面切换与 Mission Control",
                    subtitle: "暂停 ID 32/33/34/36/79/81 及 118~127",
                    get: { $0.presets.protectMissionControlAndSpaces },
                    set: { $0.presets.protectMissionControlAndSpaces = $1 }
                )

                presetToggle(
                    "Spotlight 搜索",
                    subtitle: "暂停 ID 64/65（Cmd+Space / Cmd+Opt+Space）",
                    get: { $0.presets.protectSpotlight },
                    set: { $0.presets.protectSpotlight = $1 }
                )

                presetToggle(
                    "拦截 Cmd + Q（退出应用）",
                    subtitle: "直接吞掉按下/连发/抬起事件",
                    get: { $0.presets.blockCmdQ },
                    set: { $0.presets.blockCmdQ = $1 }
                )

                presetToggle(
                    "拦截 Cmd + H（隐藏窗口）",
                    subtitle: "防止误触隐藏游戏",
                    get: { $0.presets.blockCmdH },
                    set: { $0.presets.blockCmdH = $1 }
                )

                presetToggle(
                    "拦截 Cmd + W（关闭窗口）",
                    subtitle: "防止误触关闭游戏窗口",
                    get: { $0.presets.blockCmdW },
                    set: { $0.presets.blockCmdW = $1 }
                )

                presetToggle(
                    "拦截 Cmd + M（最小化窗口）",
                    subtitle: "防止误触最小化",
                    get: { $0.presets.blockCmdM },
                    set: { $0.presets.blockCmdM = $1 }
                )

                presetToggle(
                    "拦截 Cmd + Tab（切换应用）",
                    subtitle: "默认关闭，便于查攻略或切回聊天软件",
                    get: { $0.presets.blockCmdTab },
                    set: { $0.presets.blockCmdTab = $1 }
                )
            }

            Section {
                if controller.config.customRules.isEmpty {
                    Text("尚未添加自定义快捷键规则")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(controller.config.customRules) { rule in
                        HStack(spacing: 10) {
                            Toggle(
                                "",
                                isOn: Binding(
                                    get: { rule.enabled },
                                    set: { enabled in
                                        var updated = rule
                                        updated.enabled = enabled
                                        controller.addOrUpdateCustomRule(updated)
                                    }
                                )
                            )
                            .labelsHidden()

                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.name)
                                    .font(.body)
                                Text(rule.mode == .swallow ? "彻底屏蔽" : "仅防系统触发、放行主键")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Text(ShortcutKeyFormatter.displayString(keyCode: rule.keyCode, modifiers: rule.modifiers))
                                .font(.system(.caption, design: .monospaced))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .liquidGlassKeycap()

                            Button("编辑") {
                                editingRule = rule
                            }
                            .controlSize(.small)
                            .buttonBorderShape(.capsule)
                            .liquidGlassButton()

                            Button(role: .destructive) {
                                controller.deleteCustomRule(id: rule.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("自定义快捷键规则")
                    Spacer()
                    Button {
                        isCreatingNewRule = true
                    } label: {
                        Label("添加自定义快捷键…", systemImage: "plus")
                    }
                    .controlSize(.small)
                    .buttonBorderShape(.capsule)
                    .liquidGlassButton(prominent: true)
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $isCreatingNewRule) {
            CustomShortcutEditorSheet(
                existingRule: nil,
                safeToggleKey: controller.config.safeToggleKey,
                existingRules: controller.config.customRules
            ) { savedRule in
                controller.addOrUpdateCustomRule(savedRule)
            }
        }
        .sheet(item: $editingRule) { rule in
            CustomShortcutEditorSheet(
                existingRule: rule,
                safeToggleKey: controller.config.safeToggleKey,
                existingRules: controller.config.customRules
            ) { savedRule in
                controller.addOrUpdateCustomRule(savedRule)
            }
        }
    }

    private func presetToggle(
        _ title: String,
        subtitle: String,
        get: @escaping (AppConfig) -> Bool,
        set: @escaping (inout AppConfig, Bool) -> Void
    ) -> some View {
        Toggle(
            isOn: Binding(
                get: { get(controller.config) },
                set: { newValue in
                    controller.updateConfig { set(&$0, newValue) }
                }
            )
        ) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct CustomShortcutEditorSheet: View {
    let existingRule: CustomShortcutRule?
    let safeToggleKey: SafeToggleKey
    let existingRules: [CustomShortcutRule]
    let onSave: (CustomShortcutRule) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var keyCode: UInt16?
    @State private var modifiers: ModifierFlags
    @State private var mode: CustomRuleMode
    @State private var enabled: Bool

    init(
        existingRule: CustomShortcutRule?,
        safeToggleKey: SafeToggleKey,
        existingRules: [CustomShortcutRule],
        onSave: @escaping (CustomShortcutRule) -> Void
    ) {
        self.existingRule = existingRule
        self.safeToggleKey = safeToggleKey
        self.existingRules = existingRules
        self.onSave = onSave
        _name = State(initialValue: existingRule?.name ?? "")
        _keyCode = State(initialValue: existingRule?.keyCode)
        _modifiers = State(initialValue: existingRule?.modifiers ?? [])
        _mode = State(initialValue: existingRule?.mode ?? .swallow)
        _enabled = State(initialValue: existingRule?.enabled ?? true)
    }

    private var canSave: Bool {
        guard let keyCode else {
            return false
        }
        return !ShortcutConflictChecker.conflictsWithToggleKey(
            keyCode: keyCode,
            modifiers: modifiers,
            toggleKey: safeToggleKey
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(existingRule == nil ? "添加自定义快捷键" : "编辑自定义快捷键")
                .font(.headline)

            Form {
                LabeledContent("快捷键") {
                    KeyComboRecorderView(
                        keyCode: $keyCode,
                        modifiers: $modifiers,
                        safeToggleKey: safeToggleKey,
                        existingRules: existingRules,
                        excludingRuleID: existingRule?.id
                    )
                }

                TextField("规则名称（留空则自动生成）", text: $name)

                Picker("防护模式", selection: $mode) {
                    Text("彻底屏蔽（系统与游戏都收不到）").tag(CustomRuleMode.swallow)
                    Text("仅防系统触发、放行主键").tag(CustomRuleMode.passThroughKey)
                }

                Toggle("启用此规则", isOn: $enabled)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("保存") {
                    guard let keyCode else {
                        return
                    }
                    let autoName = ShortcutKeyFormatter.displayString(keyCode: keyCode, modifiers: modifiers)
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let rule = CustomShortcutRule(
                        id: existingRule?.id ?? UUID(),
                        name: trimmed.isEmpty ? autoName : trimmed,
                        keyCode: keyCode,
                        modifiers: modifiers,
                        mode: mode,
                        enabled: enabled
                    )
                    onSave(rule)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonBorderShape(.capsule)
                .liquidGlassButton(prominent: true)
                .disabled(!canSave)
            }
        }
        .padding(16)
        .frame(width: 460, height: 300)
    }
}

// MARK: - Tab 3: 游戏识别

private struct GameDetectionSettingsTab: View {
    let controller: AppController

    var body: some View {
        Form {
            Section("自动启发式识别规则（优先级：排除名单 > 手动名单 > 自动识别）") {
                heuristicToggle(
                    "macOS 游戏分类（LSApplicationCategoryType）",
                    get: { $0.heuristics.matchAppStoreGameCategory },
                    set: { $0.heuristics.matchAppStoreGameCategory = $1 }
                )
                heuristicToggle(
                    "常见游戏库安装目录（Steam / Epic / CrossOver）",
                    get: { $0.heuristics.matchKnownGamePaths },
                    set: { $0.heuristics.matchKnownGamePaths = $1 }
                )
                heuristicToggle(
                    "Minecraft / Java 游戏进程精准识别",
                    get: { $0.heuristics.matchMinecraftJava },
                    set: { $0.heuristics.matchMinecraftJava = $1 }
                )
                heuristicToggle(
                    "内置热门 macOS 游戏清单",
                    get: { $0.heuristics.matchKnownGameBundleIDs },
                    set: { $0.heuristics.matchKnownGameBundleIDs = $1 }
                )
            }

            Section("当前 / 最近外部应用一键添加") {
                if let app = controller.lastExternalApp {
                    let suggested = GameProcessClassifier.buildSuggestedRule(for: app)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.localizedName)
                                    .font(.body.weight(.medium))
                                if let classification = controller.lastExternalClassification {
                                    Text(MatchReasonFormatter.displayText(for: classification.reason))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("加入游戏名单") {
                                controller.addLastExternalAppToAllowlist()
                            }
                            .controlSize(.small)
                            .buttonBorderShape(.capsule)
                            .liquidGlassButton(prominent: true)
                            Button("加入排除名单") {
                                controller.addLastExternalAppToDenylist()
                            }
                            .controlSize(.small)
                            .buttonBorderShape(.capsule)
                            .liquidGlassButton()
                        }

                        Text("生成规则预览：\(matcherSummary(suggested.matcher))")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                } else {
                    Text("切到目标游戏或应用后再回到这里，即可一键添加。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("手动游戏名单（Allowlist）") {
                if controller.config.allowlist.isEmpty {
                    Text("暂无手动加入的游戏")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(controller.config.allowlist) { rule in
                        ruleRow(rule) {
                            controller.removeRule(id: rule.id, from: .allowlist)
                        }
                    }
                }
            }

            Section("手动排除名单（Denylist）") {
                if controller.config.denylist.isEmpty {
                    Text("暂无手动排除的应用")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(controller.config.denylist) { rule in
                        ruleRow(rule) {
                            controller.removeRule(id: rule.id, from: .denylist)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func heuristicToggle(
        _ title: String,
        get: @escaping (AppConfig) -> Bool,
        set: @escaping (inout AppConfig, Bool) -> Void
    ) -> some View {
        Toggle(
            title,
            isOn: Binding(
                get: { get(controller.config) },
                set: { newValue in
                    controller.updateConfig { set(&$0, newValue) }
                }
            )
        )
    }

    private func ruleRow(_ rule: GameMatchRule, onDelete: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.displayName)
                Text(matcherSummary(rule.matcher))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
    }

    private func matcherSummary(_ matcher: GameMatcher) -> String {
        switch matcher {
        case let .bundleIdentifier(bundleID):
            return "Bundle ID: \(bundleID)"
        case let .executablePath(path):
            return "路径: \(path)"
        case let .executableAndTokens(executablePath, argumentKeywords, windowTitleKeywords):
            var parts = ["宿主: \((executablePath as NSString).lastPathComponent)"]
            if !argumentKeywords.isEmpty {
                parts.append("参数: \(argumentKeywords.joined(separator: ", "))")
            }
            if !windowTitleKeywords.isEmpty {
                parts.append("标题: \(windowTitleKeywords.joined(separator: ", "))")
            }
            return parts.joined(separator: " | ")
        }
    }
}

// MARK: - Tab 4: 状态与诊断

private struct StatusDiagnosticsSettingsTab: View {
    let controller: AppController

    @State private var showingForceRestoreAlert = false
    @State private var copiedLogs = false

    var body: some View {
        Form {
            if let startupRecovery = controller.recoveredOnStartupMessage {
                Section("异常退出自动恢复") {
                    Label(startupRecovery, systemImage: "arrow.counterclockwise.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            if controller.isSymbolicHotKeysDegraded {
                Section("Symbolic HotKeys 状态") {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("降级模式（仅 EventTap）")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.orange)
                            Text("CoreGraphics Symbolic HotKeys 符号不可用或调用失败，系统已降级为仅通过 CGEventTap 防护（如剥离 Ctrl+Space 修饰键）。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("实时运行状态") {
                LabeledContent("当前状态", value: stateDisplayText)
                LabeledContent("Symbolic HotKeys 模式", value: controller.isSymbolicHotKeysDegraded ? "降级模式（仅 EventTap）" : "双层防护正常")
                LabeledContent("伴生看门狗（Watchdog）", value: controller.isWatchdogRunning ? "运行中" : "未运行（开发模式或缺失）")
                LabeledContent("当前活跃游戏", value: controller.activeGame?.localizedName ?? "无")
                LabeledContent("当前输入法", value: controller.currentInputSourceID ?? "未知")
                LabeledContent("进入前输入法", value: controller.preGameInputSourceID ?? "无")
                LabeledContent("TISRomanSwitchState", value: romanSwitchStatusText)
                LabeledContent("已暂停系统热键 ID") {
                    if controller.disabledHotKeyIDs.isEmpty {
                        Text("无")
                            .foregroundStyle(.secondary)
                    } else {
                        Text(controller.disabledHotKeyIDs.map(String.init).joined(separator: ", "))
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }

                if controller.lastTapCreationFailed {
                    Text("最近一次 CGEventTap 创建失败，请确认辅助功能权限已开启。")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("恢复与灾备") {
                HStack(spacing: 10) {
                    Button("恢复本次暂停的系统快捷键") {
                        controller.restoreTrackedNow()
                    }
                    .buttonBorderShape(.capsule)
                    .liquidGlassButton()

                    Button("强制重新开启常见系统快捷键…", role: .destructive) {
                        showingForceRestoreAlert = true
                    }
                    .buttonBorderShape(.capsule)
                    .liquidGlassButton()
                }

                Text("「恢复本次暂停的系统快捷键」仅还原 GameKeyGuard 实际修改过的项；灾备按钮仅在快照丢失且确认系统快捷键异常卡住时使用。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                if controller.diagnosticEntries.isEmpty {
                    Text("暂无诊断日志")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(controller.diagnosticEntries) { entry in
                                Text(formattedLine(for: entry))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(4)
                    }
                    .frame(height: 150)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.secondary.opacity(0.08))
                    )
                }
            } header: {
                HStack {
                    Text("内存脱敏诊断日志（\(controller.diagnosticEntries.count) / 200）")
                    Spacer()
                    Button(copiedLogs ? "已复制" : "复制日志") {
                        copyLogsToPasteboard()
                    }
                    .controlSize(.small)
                    .disabled(controller.diagnosticEntries.isEmpty)

                    Button("清空") {
                        controller.clearDiagnosticLogs()
                    }
                    .controlSize(.small)
                    .disabled(controller.diagnosticEntries.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .alert("强制重新开启常见系统快捷键？", isPresented: $showingForceRestoreAlert) {
            Button("强制开启", role: .destructive) {
                controller.forceReenableCommonShortcuts()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此操作将强行启用以下预设系统快捷键 ID：32、33、34、36、60、61、64、65、79、81、118~127（即使它们原本在系统设置中被您关闭）。")
        }
    }

    private var stateDisplayText: String {
        switch controller.appState {
        case .paused:
            return controller.isAccessibilityTrusted ? "paused（已暂停）" : "paused（缺少辅助功能权限）"
        case .idle:
            return "idle（待机）"
        case .gamingActive:
            return "gamingActive（游戏态）"
        case .typingInGame:
            return "typingInGame（打字态）"
        }
    }

    private var romanSwitchStatusText: String {
        if controller.isTISRomanSwitchSuspendedByApp {
            return "\(controller.currentTISRomanSwitchState)（已由应用临时暂停，原值 1）"
        }
        return "\(controller.currentTISRomanSwitchState)"
    }

    private func copyLogsToPasteboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(controller.formattedDiagnosticLogs(), forType: .string)
        copiedLogs = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            copiedLogs = false
        }
    }

    private func formattedLine(for entry: DiagnosticEntry) -> String {
        let timeString = Self.timeFormatter.string(from: entry.timestamp)
        return "[\(timeString)] [\(entry.category)] \(entry.message)"
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()
}
