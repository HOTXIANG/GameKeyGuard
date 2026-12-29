# GameKeyGuard

轻量、零第三方驱动依赖的 macOS 原生菜单栏工具：前台聚焦到游戏时自动进入防护态，切出自动复原；并提供独立安全切换键，在「游戏态（英文 + 防护）」与「打字态（拼音 + 放行）」之间可靠切换。

## 解决的核心痛点

- **按住 `Ctrl` 疾跑 + 左键攻击变右键**：仅剥离鼠标事件上的 Control 修饰位（含设备无关位 `0x40000` 与左右设备位 `0x0001`/`0x2000`），保留其他修饰键与键盘疾跑状态。
- **按住 `Ctrl` 疾跑 + 空格跳跃误切输入法**：动态暂停系统 `Ctrl + 空格` 等冲突热键，不吞掉空格键（降级模式下自动剥离 Control 修饰位放行空格）。
- **拼音输入法干扰 `WASD` 操作，同时仍需游戏内打字**：进入游戏自动切英文并开启漂移回弹守护；按安全切换键即可切回拼音打字态，返回游戏再切回英文。

## 主要功能

- **双层防护引擎**
  - **第一层（CoreGraphics Symbolic HotKeys）**：运行时动态解析 `CGS*SymbolicHotKey*`，仅暂停进入前原本已启用的热键（如输入法切换 `60/61`、Mission Control 与空间切换 `32/33/34/36/79/81/118~127`、Spotlight `64/65`）。若未来系统移除相关符号或调用失败，自动降级为「降级模式（仅 EventTap）」。
  - **第二层（`CGEventTap`）**：独立高优先级后台 RunLoop 处理 `Ctrl + 左键` 改写、误触窗口操作拦截（`Cmd+Q/H/W/M` 默认开、`Cmd+Tab` 默认关）以及自定义规则。
  - **`Caps Lock` 保护**：绝不吞掉 `Caps Lock`（键码 `57`）按键本身；仅当系统 `TISRomanSwitchState` 原为 `1` 时记录快照并临时置为 `0`，退出或恢复时还原为 `1`。
- **方案 A：独立安全切换键**
  - 默认使用 **右 `⌘`（`kVK_RightCommand = 54`）单独轻按**（按住 `≤ 400ms` 且期间无其他键鼠操作才触发，避免 `右⌘+C` 或 `右⌘+左键` 误触）。
  - 设置页支持重新录制为其他单修饰键轻按或常规单键/组合键，并内置冲突检测。
- **内置预设 + 自定义录键**
  - 所有预设均可独立开关。
  - 支持可视化录制自定义快捷键，可选「彻底屏蔽」或「仅防系统触发、放行主键」。
- **自动游戏识别与黑白名单**
  - 优先级：`手动排除名单（Denylist） > 手动游戏名单（Allowlist） > 自动启发式识别`。
  - 支持识别 `LSApplicationCategoryType` 游戏分类、常见游戏库安装目录（Steam / Epic / CrossOver，排除启动器本体）、内置热门游戏清单，以及 **Minecraft / Java** 进程精准识别（通过 `KERN_PROCARGS2` 读取启动参数，必要时以短超时 `AXUIElement` 窗口标题兜底）。
  - 菜单栏弹窗支持对最近外部应用一键加入游戏模式或排除。
- **崩溃 / `kill -9` 即时恢复**
  - 修改任何系统快捷键或 `TISRomanSwitchState` 前，原子写入 `~/Library/Application Support/GameKeyGuard/recovery-snapshot.json`。
  - 随 `.app` 打包伴生看门狗 `Contents/MacOS/gamekeyguard-watchdog`，通过匿名管道阻塞等待 EOF（平时零轮询 CPU 占用）；主进程异常退出或被 `kill -9` 强杀时，看门狗立即按快照恢复并删除快照。
- **菜单栏常驻与隐私**
  - `LSUIElement = true` 不占 Dock；切换状态时显示无焦点、不退出全屏的轻量 HUD（可在设置中关闭）。
  - 完全离线、零网络请求；「状态与诊断」页仅保留最近 200 条内存脱敏日志，不记录普通按键字符或剪贴板内容。

## 环境与权限要求

- **系统版本**：macOS 14.0（Sonoma）及以上，非沙盒独立分发。
- **所需权限**：仅需 **「辅助功能（Accessibility）」** 权限，**不申请屏幕录制权限**。

## 构建、打包与签名

在仓库根目录执行：

```bash
./scripts/bundle-app.sh
```

脚本会编译 release 版本的 `GameKeyGuard` 与 `gamekeyguard-watchdog`，组装 `build/GameKeyGuard.app` 并生成 `Info.plist`，然后按以下优先级签名（先签看门狗，再签主应用）：

1. 若设置了 `CODESIGN_IDENTITY` 环境变量，则使用指定身份签名：
   ```bash
   CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/bundle-app.sh
   # 或显式使用 ad-hoc 签名
   CODESIGN_IDENTITY=- ./scripts/bundle-app.sh
   ```
2. 未设置时，自动检测钥匙串中首个有效的 `Apple Development` 证书。
3. 无可用开发证书时，回退至固定标识符的 ad-hoc 签名（`-`，主应用 `com.hotxiang.GameKeyGuard`、看门狗 `com.hotxiang.GameKeyGuard.watchdog`）。

本地测试命令：

```bash
swift test
```

## 首次启动与权限配置

1. 启动打包后的 `build/GameKeyGuard.app`（图标出现在右上角菜单栏）。
2. 打开 **「系统设置 → 隐私与安全性 → 辅助功能」**，勾选 `GameKeyGuard`（也可在菜单栏弹窗或「偏好设置 → 通用」中点击「请求授权…」/「打开系统设置…」）。
3. 回到设置页点击「刷新状态」确认显示「已授权」。

> **关于 ad-hoc 签名的 TCC 说明**：若使用 `ad-hoc`（`-`）签名，每次重新打包都会生成新的 CDHash，macOS 可能视其为新二进制并导致辅助功能权限失效。届时请在「辅助功能」列表中重新勾选（或先 `-` 移除再重新添加）`GameKeyGuard`。使用本机稳定的 `Apple Development` 或 `Developer ID Application` 证书可避免重复授权。

## 崩溃与应急恢复

- **自动双保险**：
  - 运行时若主进程崩溃或被 `kill -9`，伴生看门狗 `gamekeyguard-watchdog` 收到管道 EOF 后会立刻读取 `recovery-snapshot.json` 恢复已暂停的系统快捷键、`TISRomanSwitchState` 与进入前输入法，然后删除快照。
  - 下次启动主应用时也会再次检查残留快照并自动恢复，结果记录在「状态与诊断」页。
- **手动安全恢复**：
  - 点击菜单栏弹窗或「状态与诊断」Tab 中的 **「恢复本次暂停的系统快捷键」**，严格只还原被 GameKeyGuard 实际修改过的项，不影响你原本就在系统设置中关闭的快捷键。
- **灾备强制开启**：
  - 若快照意外丢失或损坏且系统快捷键异常卡住，可在「状态与诊断」Tab 使用带二次确认弹窗的 **「强制重新开启常见系统快捷键…」**，强行启用预设 ID：`32、33、34、36、60、61、64、65、79、81、118~127`。

## 本地数据位置

- 配置文件：`~/Library/Application Support/GameKeyGuard/config.json`
- 运行态恢复快照：`~/Library/Application Support/GameKeyGuard/recovery-snapshot.json`（恢复完成后自动删除）
