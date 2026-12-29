# GameKeyGuard 设计文档

> 文档状态：待审阅确认  
> 创建日期：2026-12-29  
> 应用临时名称：`GameKeyGuard`（**设计默认决定，待审阅确认**，可随时更改）

本文档用「**用户已确认**」与「**设计默认决定（待审阅确认）**」明确区分哪些决策来自对话中的用户确认，哪些是为保证方案完整可执行而提出的默认方案。

---

## 1. 项目概述与核心痛点（Intent & Why）

### 1.1 背景与问题（用户已确认）
在 macOS 上游玩游戏（以 Minecraft Java 版为典型场景）时，系统级快捷键与输入法行为会严重干扰操作：

1. **按住 `Ctrl` 疾跑 + 左键攻击**：macOS 将 `Ctrl + 左键` 解释为右键点击，导致疾跑攻击变成右键操作。
2. **按住 `Ctrl` 疾跑 + 空格跳跃**：误触用户自定义的 `Ctrl + 空格` 切换输入法（或其他系统快捷键），导致游戏失焦或输入失效。
3. **拼音输入法干扰**：使用拼音输入法游玩时，按 `WASD` 移动会触发拼音输入候选窗，严重影响游戏操控。
4. **游戏内打字需求**：玩家在游戏过程中仍需临时输入中文（如聊天、指令），不能简单永久禁用拼音输入法。

### 1.2 核心定位
打造一款轻量、零第三方驱动依赖的 macOS 原生菜单栏工具：**前台聚焦到游戏进程时自动进入游戏防护态，切出自动恢复原状；提供可靠的手工安全切换键在「纯英文游戏态」与「拼音打字态」之间往返切换**（用户已确认）。

---

## 2. 目标、非目标与反目标（Goals, Non-Goals, Anti-Goals）

### 2.1 目标（Goals）
- **自动识别前台游戏进程**：切入游戏即生效，切出非游戏窗口自动复原；支持一键手动加入/排除当前前台应用（自动识别：**用户已确认**；一键手动兜底：**设计默认决定**）。
- **双层防护兼顾「透传」与「拦截」**：
  - 疾跑组合类（如 `Ctrl + 左键`、`Ctrl + 空格`、`Ctrl + 方向键`）必须做到**系统不触发，但底层点击/空格与 `Ctrl` 状态正常送达游戏**（用户已确认痛点，方案 1 选型已确认）。
  - 误触窗口操作类（如 `Cmd+Q/H/M/W`）及用户按「彻底屏蔽」录入的自定义组合键直接拦截，不让系统或游戏收到。
- **方案 A：独立安全切换键**（用户已确认）：在「游戏态（英文 + 防护）」与「打字态（拼音 + 暂停拦截）」之间手动切换，零状态错乱、通吃所有游戏。
- **内置高频预设开关 + 自定义快捷键录入**（用户已确认）：既开箱即用，又允许用户可视化录制任意额外组合键。
- **轻量菜单栏常驻**：低延迟、不占 Dock、不打断全屏游戏画面（**设计默认决定**）。

### 2.2 非目标（Non-Goals，设计默认决定）
- **v1 不做按游戏分套快捷键规则**：采用全局统一防护规则集；游戏列表仅决定「某个前台应用是否触发游戏模式」。
- **不做游戏内聊天触发键自动识别状态机**：用户已明确选择方案 A（独立安全键手动切换），放弃按 `T`/`/`/`Enter`/`Esc` 自动猜聊天框状态的方案 B/C。
- **不支持 Mac App Store 沙盒分发**：受 `CGEventTap` 与 CoreGraphics Symbolic HotKeys API 限制，仅面向非沙盒本地构建/独立分发。
- **不做游戏宏、连点器、全局改键映射器或反作弊绕过工具**。

### 2.3 反目标（Anti-Goals — 即使功能可用也视为失败）
- **系统快捷键或输入法无法恢复**：应用正常退出、崩溃、强杀（`kill -9`）、系统休眠/锁屏或切出游戏后，绝不能让用户的 macOS 系统快捷键永久停用或输入法卡死在英文。
- **疾跑时吃掉游戏输入**：处理 `Ctrl + 左键` 或 `Ctrl + 空格` 时，绝不能吞掉 `左键` 或 `空格` 导致无法攻击/跳跃，也不能伪造 `Ctrl` 抬起打断疾跑。
- **抢夺游戏焦点或退出全屏**：状态提示浮层（HUD）绝不能获取键盘焦点，也不能将全屏游戏拉回桌面空间。
- **非游戏场景干扰与隐私风险**：焦点不在已识别游戏时必须零干预；不记录任何普通按键文本，零网络请求。

---

## 3. 平台约束与本机实测事实（Constraints & Verified Facts）

### 3.1 目标环境
- 操作系统：**macOS 14.0+（Sonoma 及以上）**（**设计默认决定**），Apple Silicon / Universal，原生 Swift + SwiftUI，非沙盒分发。
- 本机开发环境实测：
  - 系统：`macOS 27.3.1`（Build `26C91`），`arm64`
  - 工具链：`Swift 6.4.4`，macOS SDK `27.3`

### 3.2 API 可用性实测结果
1. **CoreGraphics Symbolic HotKeys（已在本机验证符号导出与读写）**：
   - `/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics` 导出：
     - `CGSSetSymbolicHotKeyEnabled`
     - `CGSIsSymbolicHotKeyEnabled`
     - `CGSGetSymbolicHotKeyValue`
   - 本机实测常见 ID 映射与当前状态：
     - 输入法切换：`60`（SelectPrevInputSource，`vk=49`, `mod=0x40000` 即 `Ctrl+Space`）、`61`（SelectNextInputSource，`vk=49`, `mod=0xc0000` 即 `Ctrl+Opt+Space`）
     - Mission Control：`32`（MissionControl，`vk=126`, `mod=0x840000`）、`33`（AppWindows，`vk=125`, `mod=0x840000`）、`34`（MissionControlSlow，`vk=126`, `mod=0x860000`）、`36`（ShowDesktop，`vk=103`, `mod=0x800000`）
     - 空间/桌面切换：`79`（MoveLeftSpace，`vk=123`, `mod=0x840000`）、`81`（MoveRightSpace，`vk=124`, `mod=0x840000`）、`118~127`（SwitchDesktop 1~10）
     - Spotlight：`64`（SpotlightSearch，`vk=49`, `mod=0x100000`）、`65`（SpotlightFinder，`vk=49`, `mod=0x180000`）
2. **Carbon TIS 输入源 API（已在本机验证）**：
   - `TISCreateInputSourceList` / `TISCopyCurrentKeyboardInputSource` / `TISSelectInputSource` 可用。
   - 本机实测可见输入源：
     - `com.apple.keylayout.ABC`（`asciiCapable = true`）
     - `com.apple.inputmethod.SCIM.ITABC`（简体拼音，`asciiCapable = false`）
   - 本机实测 `defaults read -g TISRomanSwitchState` 当前为 `0`（未开启系统级「使用中/英键切换输入法」）。

### 3.3 权限与 macOS 工程约束
- **辅助功能（Accessibility）权限**：`CGEventTap` 与 `AXUIElement` 窗口标题读取需要用户授权「系统设置 → 隐私与安全性 → 辅助功能」，应用通过 `AXIsProcessTrustedWithOptions` 检测并引导授权。
- **不申请屏幕录制（Screen Recording）权限（设计默认决定）**：macOS 10.15+ 上 `CGWindowListCopyWindowInfo` 在无屏幕录制权限时不会返回其他进程的窗口标题（`kCGWindowName`）；为避免额外权限打扰，本应用仅复用已有的辅助功能权限（`AXUIElement` + 短 IPC 超时）读取兜底窗口标题。
- **EventTap 回调性能与保活**：回调必须保持 `O(1)` 极速返回，绝不在回调内同步调用 AppKit、TIS 或磁盘 IO；必须处理 `tapDisabledByTimeout` 与 `tapDisabledByUserInput`，及时重新启用或重建 Tap。
- **`Ctrl + 左键` 修饰位细节**：macOS 的 `CGEventFlags` 中同时存在设备无关位 `.maskControl`（`0x40000`）以及设备相关左右 Control 位（左 Control `0x0001`、右 Control `0x2000`）。剥离鼠标事件上的 Control 修饰时必须一并清除；且**仅修改鼠标事件本身**，绝不向系统发送键盘 Control 抬起事件，以保持游戏内的疾跑状态。
- **TCC 签名绑定**：macOS 辅助功能权限绑定应用签名（CDHash / Designated Requirement）。本地打包脚本需优先使用本机可用开发证书签名；若无证书则使用固定 Bundle ID 的 ad-hoc 签名，并在文档/界面中提示重新构建后可能需要重新勾选辅助功能权限。
- **CJKV 输入法激活延迟**：在现代 macOS 上调用 `TISSelectInputSource` 切回拼音输入法（如 `SCIM.ITABC`）偶发延迟或未立即生效，需在主线程调用后校验当前输入源，必要时执行短延迟单次重试。

---

## 4. 技术方案对比与选型（Approaches）

| 方案 | 做法 | 优点 | 权衡 / 缺点 | 结论 |
|------|------|------|-------------|------|
| **方案 1：独立原生 Swift/SwiftUI 应用（双层防护）** | CoreGraphics Symbolic HotKeys 动态暂停 + `CGEventTap` 改写/拦截 + Carbon TIS 输入法管理 | 零外部驱动依赖、延迟极低；同时解决 `Ctrl+左键` 不变右键与 `Ctrl+空格` 疾跑仍能跳；内置预设与自定义录键一体化体验好 | 使用了 macOS 长期稳定但未公开文档的 Symbolic HotKeys 符号（需做快照恢复与符号缺失降级） | **用户已选** |
| **方案 2：纯公开 API 原生应用** | 仅使用 `CGEventTap` + Carbon TIS，不触碰 Symbolic HotKeys | 100% 公开 API，对未来系统升级最稳，无需恢复快照 | WindowServer 保留系统快捷键（Mission Control、部分 `Ctrl+空格` 场景）优先级高于普通 EventTap，容易拦不住或吞掉空格导致疾跑跳不起来 | 放弃 |
| **方案 3：Karabiner-Elements 驱动 + 伴随程序** | 底层拦截交由 Karabiner 虚拟 HID 驱动，自身仅做游戏检测、输入法切换与规则下发 | 位于驱动最底层，连硬件 `Fn/🌐` 键也能最彻底拦截 | 强依赖第三方安装与 System Extension，不够轻量；键鼠联动和 UI 随手录键体验差 | 放弃 |

---

## 5. 核心产品与系统设计（Detailed Design）

### 5.1 状态机与迁移规则

系统包含 4 个顶层运行状态：

| 状态 | 含义 | `CGEventTap` | Symbolic HotKeys & `TISRomanSwitchState` | 输入法与漂移守护 |
|------|------|--------------|------------------------------------------|------------------|
| `paused` | 用户手动暂停总开关，或缺少辅助功能权限（带权限未就绪提示） | 停用 | 用户原始状态 | 不干预 |
| `idle` | 前台不是已识别游戏（或前台为 `GameKeyGuard` 自身设置窗口） | 停用 | 用户原始状态 | 不干预 |
| `gamingActive` | 前台聚焦在已识别游戏，处于游戏操作态 | 完整拦截与改写 | 暂停已启用规则对应的系统快捷键（及原本为 `1` 的 `TISRomanSwitchState`） | 切至目标英文输入法并开启漂移守护 |
| `typingInGame` | 游戏内按安全切换键进入打字态 | 仅监听安全切换键，放行其他全部键鼠输入 | 恢复已暂停的系统快捷键与 `TISRomanSwitchState`（**设计默认决定**） | 关闭漂移守护并切至打字输入法 |

**设计默认决定**：进入 `typingInGame` 时暂停键盘快捷键屏蔽并恢复系统快捷键（含原本为 `1` 的 `TISRomanSwitchState`），方便玩家使用拼音选词与 `Cmd+C/V/A` 复制粘贴等编辑操作；同时 `Ctrl+左键` 改写在打字态也一并暂停，避免影响游戏内正常右键/操作习惯（如需在打字态保留部分规则，后续版本可再扩展）。

#### 状态迁移规则
| 触发事件 | 起始状态 | 目标状态 | 关键动作 |
|----------|----------|----------|----------|
| 前台切入已识别游戏 | `idle` | `gamingActive` | 记录 `preGameInputSourceID`、写入恢复快照、暂停冲突 Symbolic HotKeys 与原本为 `1` 的 `TISRomanSwitchState`、切英文并开守护、启用 `CGEventTap`、显示 HUD「游戏态 · 英文」 |
| 前台切到另一个已识别游戏 | `gamingActive` / `typingInGame` | `gamingActive` | 保持（或重进）`gamingActive`；**不覆盖**最初的 `preGameInputSourceID`；若从 `typingInGame` 切入则重新暂停冲突系统快捷键与 `TISRomanSwitchState`（若原为 `1`）、切回英文并重新开启防护 |
| 前台切出到非游戏应用 | `gamingActive` / `typingInGame` | `idle` | 停用 `CGEventTap`、解除漂移守护、恢复 Symbolic HotKeys 与 `TISRomanSwitchState` 并删除快照、恢复 `preGameInputSourceID` |
| 前台切到 `GameKeyGuard` 自身设置窗口 | `gamingActive` / `typingInGame` | `idle` | 同上，避免在设置页录入快捷键或操作窗口时被自己拦截 |
| 按下安全切换键 | `gamingActive` | `typingInGame` | 解除漂移守护、恢复 Symbolic HotKeys 与 `TISRomanSwitchState`、切至打字态输入法、更新 Tap 模式为仅监听安全键、显示 HUD「打字态 · 拼音」 |
| 按下安全切换键 | `typingInGame` | `gamingActive` | 记录用户打字态当前输入法作为首选打字输入法、暂停冲突 Symbolic HotKeys 与 `TISRomanSwitchState`（若原为 `1`）、切回英文并开守护、恢复完整 Tap 防护、显示 HUD「游戏态 · 英文」 |
| **切出游戏后再次切回游戏** | `idle` | `gamingActive` | **总是重新进入 `gamingActive`**（不会停留在上次的 `typingInGame`），确保回到游戏直接可按 `WASD` |
| 锁屏 / 系统休眠（`NSWorkspace.willSleepNotification` / `screensDidSleepNotification`） | `gamingActive` / `typingInGame` | `idle` | 立即同步恢复 Symbolic HotKeys、`TISRomanSwitchState` 与 `preGameInputSourceID` 并停用 Tap；唤醒后若前台仍为游戏则按常规切入逻辑重算 |
| 用户关闭总开关 / 辅助功能权限被撤销 | 任意 | `paused` | 立即同步恢复 Symbolic HotKeys、`TISRomanSwitchState` 与 `preGameInputSourceID`、停用 Tap |
| 用户开启总开关（且具备权限） | `paused` | `idle` 或 `gamingActive` | 立即评估当前前台应用，若为游戏则进入 `gamingActive` |
| 应用正常退出（`applicationWillTerminate`） | 任意 | 终止 | 同步恢复全部 Symbolic HotKeys、`TISRomanSwitchState` 与 `preGameInputSourceID` 并删除快照 |

### 5.2 安全切换键（Safe Toggle Key）
- **默认键（设计默认决定）**：**右 `Command`（`kVK_RightCommand = 54`）单独轻按**。
- **可自定义（用户已确认可切换需求，自定义方式为设计默认决定）**：设置页支持重新录制为任意：
  - **单修饰键轻按**（如右 `Option`、右 `Shift`、左/右 `Command`、左/右 `Option` 等）；
  - **常规单键或组合键**（如 `F8`、`Option + \`）。
- **单修饰键轻按判定规则（设计默认决定）**：
  - 按下目标修饰键（`flagsChanged` 且匹配对应设备左右键码）开始计时，记录 `pendingModifierDown`。
  - 在抬起之前，若发生**任何其他键盘按键**（`keyDown` / 其他修饰键按下）或**任何鼠标按键事件**（左/右/中键按下），立即作废本次候选。
  - 抬起时若候选仍有效且按住时长 `≤ 400ms`，才判定为一次有效切换。
  - 这样可以保证打字态下按 `右 Cmd + C` 复制或 `右 Cmd + 左键` 点击时绝不误触发切回游戏态。
- **冲突保护**：
  - 禁止将当前安全切换键录入为被屏蔽规则。
  - 修改安全切换键时若与已有启用规则冲突，提示用户并阻止保存或自动禁用冲突规则（由用户确认）。

### 5.3 双层快捷键防护引擎

#### 第一层：Symbolic HotKeys 动态管理、`Caps Lock` 切换源保护与崩溃安全恢复
- 运行时通过 `dlopen` / `dlsym` 动态解析 `CGSSetSymbolicHotKeyEnabled`、`CGSIsSymbolicHotKeyEnabled`、`CGSGetSymbolicHotKeyValue`。
- **优雅降级**：若未来 macOS 版本移除相关符号或调用失败，系统自动降级为纯 `CGEventTap` 模式，并在「状态与诊断」页显著标明「降级模式（仅 EventTap）」。
- **精确记录**：仅关闭调用前 `CGSIsSymbolicHotKeyEnabled(id) == true` 的 ID，记入 `disabledHotKeyIDs: [Int]`；恢复时仅重新启用该集合内的 ID，绝不篡改用户原本就关闭的系统快捷键。同样地，仅当 `TISRomanSwitchState` 在进入游戏态前为 `1` 时才临时置为 `0` 并记录 `savedTISRomanSwitchState = 1`，退出/恢复时还原为 `1`。
- **崩溃安全快照（Anti-Goal 保障）**：
  - 在暂停任何 Symbolic HotKey 或修改 `TISRomanSwitchState` **之前**，原子写入 `~/Library/Application Support/GameKeyGuard/recovery-snapshot.json`（包含 `schemaVersion`、`disabledHotKeyIDs`、`savedTISRomanSwitchState`（`Int?`，仅在进入前为 `1` 时记录）、`savedInputSourceID`、`updatedAt`）。
  - 恢复全部项目完成后删除该快照文件。
  - 启动时若检测到残留快照，自动按快照恢复 `disabledHotKeyIDs`、`savedTISRomanSwitchState`（若为 `1`）以及 `savedInputSourceID`（若该输入源仍可选），然后删除快照并在诊断日志中记录一次异常恢复事件。
- **信号与生命周期兜底**：监听 `applicationWillTerminate`、`SIGTERM`、`SIGINT` 及系统休眠/锁屏通知，执行同步恢复。
- **伴生看门狗进程（`gamekeyguard-watchdog`，用户已确认）**：随 `GameKeyGuard.app/Contents/MacOS/` 打包一个极轻量独立的伴生可执行文件（无需 LaunchAgent、无需额外权限）。主进程启动后拉起看门狗并通过匿名管道（Pipe）保持写端打开，看门狗阻塞等待读端 EOF（零轮询 CPU 占用）。
  - **正常退出时**：主进程先完成所有系统快捷键、`TISRomanSwitchState` 与输入法恢复并删除 `recovery-snapshot.json`，再退出关闭管道；看门狗收到 EOF 后发现无快照即直接退出。
  - **主进程崩溃或被 `kill -9` 强杀时**：内核立即关闭管道写端，看门狗瞬间收到 EOF，读取残留的 `recovery-snapshot.json`，立刻恢复全部 `disabledHotKeyIDs`、恢复 `TISRomanSwitchState`（若曾修改）并切回 `savedInputSourceID`，随后删除快照并退出。
  - **双保险**：下次启动主进程时仍保留启动快照自检，防止主进程与看门狗同时被强杀。
- **手动恢复语义（设计默认决定）**：
  - 菜单栏主安全阀命名为 **「恢复本次暂停的系统快捷键」**：严格只恢复 `disabledHotKeyIDs`（来自内存或 `recovery-snapshot.json`）、`savedTISRomanSwitchState`（若为 `1`）及 `preGameInputSourceID`，然后转入 `idle` / `paused`，绝不篡改用户原本就在系统设置中关闭的快捷键。
  - 「状态与诊断」Tab 额外提供带二次确认弹窗的灾备按钮 **「强制重新开启常见系统快捷键…」**：仅在快照丢失/损坏且用户确认快捷键异常卡住时使用，提示会强行启用预设 ID（`32/33/34/36/60/61/64/65/79/81/118~127`）。

#### 第二层：`CGEventTap` 事件改写与拦截
- 仅在 `gamingActive`（完整防护）和 `typingInGame`（仅监听安全切换键）时启用；`idle` / `paused` 下执行 `CGEvent.tapEnable(tap: ..., enable: false)` 实现零开销。
- 支持三种事件处理动作：
  1. **`stripControlOnLeftClick`**：针对 `leftMouseDown` / `leftMouseUp` / `leftMouseDragged`，若包含 Control 标志，清除 `.maskControl`（`0x40000`）与设备相关左右 Control 位（`0x0001` / `0x2000`），保留其他修饰位（如 Shift/Option/Cmd）与鼠标坐标/按钮状态，原样放行。
  2. **`swallow`**：针对匹配规则的 `keyDown` 直接返回 `nil` 吞掉，并记录该 `keyCode` 到已吞集合；当对应 `keyUp`（及重复 `keyDown`）到来时一并吞掉并移除记录，避免向游戏发送孤立的 `keyUp` 或造成卡键；状态退出 `gamingActive` 时清空已吞集合。
  3. **`stripModifiers`**：清除触发冲突的修饰键标志位并放行底层主键（用于降级模式下 `Ctrl+空格` 放行纯 `空格`，以及自定义规则选择「仅防系统触发、放行主键」时）。

#### 内置预设规则清单（全部可独立开关，设计默认决定）
| 预设项 | 实现机制 | 默认状态 | 说明 |
|--------|----------|----------|------|
| `Ctrl + 左键` 不触发右键 | `CGEventTap` `stripControlOnLeftClick` | **开** | 解决 Minecraft 疾跑左键变右键 |
| 系统输入法切换防护 | 暂停 Symbolic HotKey `60`、`61`；**`Caps Lock` 策略（用户已确认）**：保留 `Caps Lock` 本身的大小写切换与游戏键位功能，**不在 `CGEventTap` 中吞掉 `Caps Lock`**；若当前系统开启了「使用中/英键切换输入法」（`kCFPreferencesGlobalDomain` 中 `TISRomanSwitchState == 1`），进入 `gamingActive` 时记入恢复快照并临时置为 `0`（通过 `CFPreferencesSetValue` + `CFPreferencesSynchronize` + 随后切英文输入源触发刷新，不重启 `TextInputMenuAgent`），离开 `gamingActive` 或崩溃恢复时还原为 `1`；若原本即为 `0` 则不触碰该偏好项；同时配合输入法漂移回弹守护兜底（仅当「自动切英文」开关同时开启时触发回弹；降级模式下对 `Ctrl+空格` 改用 `stripModifiers` 放行空格） | **开** | 解决 `Ctrl+空格` 疾跑跳跃切输入法与误触切源，同时保留 `Caps Lock` 按键可用 |
| 桌面切换与 Mission Control | 暂停 Symbolic HotKey `32/33/34/36/79/81` 及 `118~127` | **开** | 防止 `Ctrl+方向键`、`Ctrl+1~9` 切桌面/呼出调度中心 |
| Spotlight 搜索 | 暂停 Symbolic HotKey `64`、`65` | **开** | 防止误触 `Cmd+空格` / `Cmd+Opt+空格` 弹出搜索框 |
| 误触窗口操作 | `CGEventTap` `swallow`：`Cmd+Q`（退出）、`Cmd+H`（隐藏）、`Cmd+W`（关闭）、`Cmd+M`（最小化），每项独立开关 | **开** | 防止误按直接退出/隐藏/关闭游戏窗口 |
| 切换应用（`Cmd+Tab`） | `CGEventTap` `swallow`：`Cmd+Tab` | **关** | 默认保留方便切出去查攻略/回消息，玩家可按需开启 |

#### 自定义快捷键规则（用户已确认）
- 数据模型（JSON 持久化）：
  - `id: UUID`
  - `name: String`（默认由键位自动生成可读名称，如 `⌃Space`、`⌥F1`，允许用户重命名）
  - `keyCode: UInt16`
  - `modifiers: ModifierFlags`（标准化为 `cmd` / `ctrl` / `opt` / `shift` 四位）
  - `mode: CustomRuleMode`：
    - `swallow`：**彻底屏蔽**（系统与游戏都收不到）
    - `passThroughKey`：**仅防系统触发、放行主键**（优先通过 `CGSGetSymbolicHotKeyValue` 扫描当前启用的 macOS Symbolic HotKeys，若匹配到相同 `(keyCode, modifiers)` 则联动暂停对应 Symbolic HotKey；否则在 `CGEventTap` 中剥离触发修饰键后放行主键）
  - `enabled: Bool`
- 界面支持可视化录键：点击「添加自定义快捷键」→ 按下任意组合键自动识别 `keyCode` 与修饰键 → 选择模式（彻底屏蔽 / 仅防系统触发并放行主键）→ 保存即刻生效。

### 5.4 输入法管理（Carbon TIS）
- **独立总开关（设计默认决定）**：「通用」Tab 提供 **「进入游戏自动切换英文输入法」** 开关（默认 **开**）。关闭该开关时，进入 `gamingActive` 不自动切换输入法，也不启用漂移回弹守护；「系统输入法切换防护」预设仍可独立暂停 `60`/`61`（如 `Ctrl+空格`）。
- **目标输入源默认选取规则（设计默认决定，均可在设置页自选覆盖）**：
  - **游戏态英文输入法**：默认优先匹配 `com.apple.keylayout.ABC`；若不存在，选取系统已启用的首个 `isASCIICapable == true` 且 `isSelectCapable == true` 的键盘布局。
  - **打字态输入法**：默认优先使用进入游戏前的 `preGameInputSourceID`（如果它是非 ASCII 输入法）；如果玩家进入游戏前原本就是英文，则回退到用户配置的「首选打字输入法」（默认自动选取系统已启用的首个非 ASCII 键盘输入源，如 `com.apple.inputmethod.SCIM.ITABC`）。
- **状态协同（当「进入游戏自动切换英文输入法」开启时）**：
  - 进入 `gamingActive`：记录 `preGameInputSourceID`（仅在从 `idle` 迁移时更新），切换到游戏态英文输入法，若「系统输入法切换防护」同时开启则启用 `kTISNotifySelectedKeyboardInputSourceChanged` 订阅。
  - 漂移守护：在 `gamingActive` 期间若收到输入法变更通知且新输入源 ≠ 目标英文输入法（例如误触 `🌐/Fn` 键或菜单栏切换），立即切回英文输入法；内置防重入标记与最小重试间隔（节流防死循环）。
  - 进入 `typingInGame`：先更新内部状态解除漂移守护，再切至打字态输入法（针对 CJKV 输入法激活延迟做校验与单次短延迟重试）。
  - 从 `typingInGame` 返回 `gamingActive`：记录玩家在打字态最后使用的非 ASCII 输入法作为本次会话首选打字输入法（便于多中文输入法用户），然后切回英文并重新开启漂移守护。
  - 退出游戏回到 `idle`（或暂停/退出/休眠）：解除漂移守护并恢复 `preGameInputSourceID`。

### 5.5 游戏进程自动识别与黑白名单
- **评估优先级**：`手动排除名单（Denylist）` > `手动游戏名单（Allowlist）` > `自动启发式识别`。
- **最近外部应用追踪**：监听 `NSWorkspace.didActivateApplicationNotification`，始终维护 `lastExternalApp`（过滤掉 `GameKeyGuard` 自身 PID / Bundle ID），确保用户点击菜单栏时「一键加入/排除」指向刚刚操作的外部应用/游戏。
- **自动启发式识别（每类规则可在设置页独立开关，设计默认决定）**：
  1. **macOS 游戏分类**：读取应用 `Info.plist` 中 `LSApplicationCategoryType`，匹配 `public.app-category.games` 或以 `-games` 结尾的子类。
  2. **已知游戏安装目录路径**：匹配可执行文件或 `.app` 包路径位于常见游戏库目录下：
     - `~/Library/Application Support/Steam/steamapps/common/`
     - `/Users/Shared/Epic Games/`
     - `~/Library/Application Support/Epic/`
     - `~/Applications/CrossOver/`
     - 显式排除常见启动器客户端本体（如 Steam、Epic Games Launcher、Prism Launcher、HMCL、PCL 等），避免浏览商店或启动器时误开游戏模式。
  3. **Minecraft / Java 游戏精准识别**：当活跃进程可执行名为 `java`（或位于常见 Minecraft runtime 路径）时：
     - 通过 Darwin `sysctl`（`KERN_PROCARGS2`）读取进程启动参数，匹配 `net.minecraft`、`org.lwjgl`、`net.fabricmc`、`cpw.mods.bootstraplauncher` 等特征。
     - 若启动参数不可读或未命中，结合已有辅助功能权限下的 `AXUIElement`（读取 `kAXWindowsAttribute` → `kAXTitleAttribute`，设置短 IPC 超时，避免申请屏幕录制权限）检查主窗口标题兜底（例如匹配 `Minecraft`）；若 AX 树未暴露标题，则由手动游戏名单兜底。
     - 严格避免把 IntelliJ IDEA、Gradle Daemon、Maven 等普通 Java 开发进程误判为游戏。
  4. **内置热门 macOS 游戏清单**：维护一份轻量、可扩展的 Bundle ID 表，覆盖未标注 `LSApplicationCategoryType` 的常见游戏（如部分原生/移植大作）。
- **手动一键加入规则生成规则**：
  - 独立 `.app`：优先按 `bundleIdentifier` 匹配；若无 `bundleIdentifier`，按可执行文件完整路径匹配。
  - 通用宿主进程（如 `java`、`wine64-preloader`、`python`、`mono` 等）：在弹出或生成规则时，优先生成「可执行路径 + 参数特征关键词 / 窗口标题关键词」组合规则，防止用户点一次就把所有 Java 或 Python 进程都当成游戏。

### 5.6 UI 与交互设计（设计默认决定）

#### 菜单栏常驻（`LSUIElement = true`，不占 Dock）
- 三态图标：
  - `idle` / `paused`：柔和线框盾牌/手柄图标
  - `gamingActive`：实心高亮盾牌/锁图标
  - `typingInGame`：键盘/聊天气泡图标
- 菜单栏弹窗草图：
```text
┌────────────────────────────────────┐
│  ● 游戏态 · 英文     [暂停防护 ▾]  │
├────────────────────────────────────┤
│  当前前台：Minecraft (java)        │
│  命中来源：自动识别（Minecraft）   │
│  [ 从游戏模式中排除 ]              │
├────────────────────────────────────┤
│  生效中的防护                      │
│  · 已切换英文 (ABC)                │
│  · 已暂停 14 项系统快捷键          │
│  · 已保护 Ctrl+左键 / 窗口误触     │
│  · 按 右⌘ 切换打字态              │
├────────────────────────────────────┤
│  偏好设置…                    ⌘,   │
│  恢复本次暂停的系统快捷键          │
│  退出 GameKeyGuard            ⌘Q   │
└────────────────────────────────────┘
```

#### 独立设置窗口（4 个 Tab）
```text
┌──────────────────────────────────────────────────────────┐
│   [通用]    [快捷键防护]    [游戏识别]    [状态与诊断]   │
├──────────────────────────────────────────────────────────┤
│  · 通用：总开关、开机自启（SMAppService）、辅助功能状态  │
│          引导、安全切换键录制、自动切英文开关与输入法    │
│          选择、HUD 提示开关                              │
│  · 快捷键防护：内置预设开关表 + 自定义快捷键列表与录制   │
│  · 游戏识别：启发式开关、手动游戏名单、手动排除名单、    │
│              当前/最近外部进程一键添加                   │
│  · 状态与诊断：当前状态与 Symbolic HotKeys 工作/降级模式 │
│                实时已暂停系统热键 ID、恢复本次暂停项、   │
│                强制重新开启常见系统快捷键（确认弹窗）、  │
│                最近 200 条内存脱敏诊断日志               │
└──────────────────────────────────────────────────────────┘
```

#### 轻量状态浮层 HUD
- 无焦点透明 `NSPanel`：配置 `.nonactivatingPanel`、`.canJoinAllSpaces`、`.fullScreenAuxiliary`、`ignoresMouseEvents = true`，层级高于普通与全屏窗口但不抢占键盘焦点。
- 位置与时长：屏幕中上方或右上角（设计默认：中上方避开菜单栏），淡入停留约 `1.2s` 后淡出；支持在「通用」Tab 关闭。
```text
     ╭─────────────────────╮
     │  🛡 游戏态 · ABC    │
     ╰─────────────────────╯
```
```text
     ╭─────────────────────╮
     │  ⌨ 打字态 · 拼音    │
     ╰─────────────────────╯
```

### 5.7 本地数据存储与隐私
- 配置文件：`~/Library/Application Support/GameKeyGuard/config.json`（含 `schemaVersion`，支持未来版本平滑迁移）。
- 恢复快照：`~/Library/Application Support/GameKeyGuard/recovery-snapshot.json`（运行态临时文件，恢复完毕即删除）。
- 诊断日志：仅保存在内存环形缓冲区（上限 200 条），仅记录状态迁移、命中游戏规则原因、被拦截/改写的规则名、权限/API 异常；**严禁记录任何普通按键字符或剪贴板内容**。
- 网络：完全离线，零遥测、零网络请求。

---

## 6. 留给实现者决定的事项（What's Left to the Builder）

1. **项目结构与构建脚本**：SwiftPM `Package.swift` 划分为 3 个 Target：
   - `GameKeyGuardCore`（纯逻辑核心库）
   - `GameKeyGuard`（主菜单栏 App 可执行目标）
   - `gamekeyguard-watchdog`（伴生恢复看门狗可执行目标，打包至 `GameKeyGuard.app/Contents/MacOS/gamekeyguard-watchdog`）
   以及 `scripts/bundle-app.sh` 统一打包 `.app`、生成 `Info.plist` 与签名的实现细节。
2. **内部线程与并发模型**：推荐单独创建高优先级后台线程与 `CFRunLoop` 运行 `CGEventTap`，通过原子/加锁的不可变快照结构体向回调提供当前规则与模式（保证 O(1) 无阻塞），主线程负责 UI、`NSWorkspace`、Carbon TIS 与 Symbolic HotKeys 状态管理。
3. **测试策略**：对纯逻辑模块（状态机迁移、单修饰键轻按判定、EventTap 决策引擎、游戏进程启发式匹配与黑白名单优先级、快捷键冲突校验、快照序列化与恢复逻辑）建立协议抽象并编写单元测试（XCTest 或 Swift Testing）。
4. **视觉与交互微调**：具体的 SF Symbols 选型、配色细节、HUD 动画曲线及设置页 SwiftUI 表单布局。
5. **Symbolic HotKey ID 拓展与去重**：进入游戏时对内置 ID 列表及用户自定义 `passThroughKey` 匹配到的 ID 做统一去重与有效性检查。
