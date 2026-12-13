# wxmp-cleaner

> **Windows 微信 PC 端（4.x）公众号 / 服务号智能清理工具（CLI + Agent Skill）**
>
> 零第三方依赖 · 全分辨率/DPI 自适应 · 自定义清理年限 · 三重防误杀锁 · 自动识别公众号末尾收官

`wxmp-cleaner` 通过 Windows 原生 UI 自动化（Win32）+ Windows 原生中文 OCR（WinRT），完全模拟人工路径（`通讯录 → 公众号、服务号 → 查看历史消息`），**基于历史消息页的真实文章发布日期**，自动筛查并清理：

- **已封号 / 已冻结 / 已注销 / 停用异常账号**（如“已被停止使用”“该公众号暂不支持完整内容查看”“该账号已冻结”“该账号已注销”等）
- **超过自定义年限未更新的僵尸号**（支持自由选择 `0.5 / 1 / 2 / 3` 年或指定具体截止日期 `YYYY-MM-DD`）
- **历史消息完全空白账号**（`已无更多消息`，可选开启/关闭，内置银行/医院/政务/运营商等民生服务号防误删保护）

**不扫微信进程内存、不解密本地数据库、不注入 DLL、不需要管理员权限、无需安装 Python/Node/Rust**，仅靠 Windows 系统自带能力即可开箱运行。

---

## 核心特性

1. **全分辨率 & DPI 自适应**：自动调用 `Per-Monitor DPI V2` 与 `GetDpiForWindow`，通过实时界面颜色边界自动测算左侧通讯录宽度、绿条行高、历史消息中轴线、按钮与弹窗区域，适配 1080p / 2K / 4K 及 100% / 125% / 150% / 200% 缩放。
2. **动态日期 & 清理年限自由选择**：
   - 自动以当前系统日期为基准；
   - 支持交互式手动输入清理几年未更新，也支持命令行 `-Years <N>`（支持小数如 `0.5`、`1.5`）或 `-CutoffDate YYYY-MM-DD`。
   - 完整识别微信各类日期格式：`今天`、`昨天`、`前天`、`刚刚`、`X小时前`、`X天前`、`星期一~日`、当年省略年份的 `M月D日`、完整 `YYYY年M月D日`。
3. **三重防误杀锁（准确性优先）**：
   - **锁 1（高对比度日期条增强 OCR）**：对左侧浅灰底浅灰字的日期列自动裁切，先 2×/3× 高质量双三次放大再平滑对比度拉伸后识别，兼顾 1080p 与 4K 屏幕，大幅降低漏读率；
   - **锁 2（首卡坐标硬校验）**：若识别到的最早日期在第一条文章 `阅读数` 下方，判定首卡日期漏读，强制禁止自动取关并转人工复核；
   - **锁 3（滚屏禁删锁）**：顶部有高大置顶卡/贴图区需要滚屏查看时，滚屏页只允许触发“保留”，绝不触发“超期取关”。
4. **空白未加载强复核（默认等待 5 分钟继续）**：
   - 遇到页面空白未加载、打开超时或微信限流提示时，先立即重开复核 1 次；仍空白则**绝不取关**，自动等待 **5 分钟（300 秒，可配置）** 后重新核验**同一个账号**再继续推进。
   - 准备按“历史空白”取关前，强制额外等 2 秒并关闭重开二次确认。
5. **公众号末尾自动识别收官**：
   - 连续检测到非公众号/好友资料卡（如出现“发消息/音视频通话/朋友圈”且无“查看历史消息”）或底部同一账号重复时，立即安全停止，**绝不误入好友列表**。
6. **全过程可审计、可断点续跑**：
   - 每处理一个账号实时写入 `ledger.jsonl` 与 `status.json`，支持 `-Resume` 断点续跑；
   - 每个被取关或待复核账号均保存前后证据截图，结束自动导出 `unfollowed_report.csv` 与 `review_report.csv`。

---

## 环境要求

- **系统**：Windows 10 / Windows 11（内置 PowerShell 5.1+）
- **微信**：Windows PC 端 **微信 4.x**（进程名为 `Weixin.exe`），已登录并保持桌面不锁屏
- **Windows 中文 OCR 语言包（`zh-Hans-CN`）**：绝大多数中文版 Windows 已自带；若 `probe` 提示缺失，在管理员 PowerShell 中运行一行命令即可安装（约 10MB）：
  ```powershell
  Add-WindowsCapability -Online -Name "Language.OCR~~~zh-CN~0.0.1.0"
  ```

---

## 快速开始（CLI 用法）

### 1. 克隆项目

```powershell
git clone https://github.com/Aries-HZK/wxmp-cleaner.git
cd wxmp-cleaner
```

### 2. 准备微信界面

1. 打开并登录 Windows 微信 4.x；
2. 点击左侧 **通讯录** → 展开 **公众号、服务号** → 单击列表中的**第一个公众号**（使其出现绿色选中条）。

### 3. 第一步：环境与布局自检（只读）

```powershell
.\wxmp-cleaner.cmd probe
```

确认输出 `WinRT 中文 OCR : OK`、`微信主窗口 : OK` 且识别到 `当前绿条选中项`。

### 4. 第二步：只读试点前 10 个（强烈推荐，不会取关任何账号）

```powershell
.\wxmp-cleaner.cmd scan -Limit 10 -Years 2 -SaveAllScreenshots
```

运行后查看 `runs\default\unfollowed_report.csv` 与 `runs\default\evidence\` 里的截图，确认识别准确率符合预期。

### 5. 第三步：开始“边读取、边判断、边取关”

**交互模式（会提示你手动输入清理几年未更新、是否取关空白号）：**

```powershell
.\wxmp-cleaner.cmd clean
```

**常用命令行直跑示例：**

```powershell
# 清理超过 2 年未更新 + 封号/冻结/注销 + 历史空白（默认等待 5 分钟复核空白页）
.\wxmp-cleaner.cmd clean -Years 2 -NonInteractive

# 清理超过 1 年未更新，且保留“历史空白”的服务号（转入复核清单不自动删）
.\wxmp-cleaner.cmd clean -Years 1 -KeepEmpty -NonInteractive

# 清理超过 3 年未更新
.\wxmp-cleaner.cmd clean -Years 3 -NonInteractive

# 清理超过半年（0.5 年）未更新，或直接指定截止日期
.\wxmp-cleaner.cmd clean -Years 0.5 -NonInteractive
.\wxmp-cleaner.cmd clean -CutoffDate 2024-06-01 -NonInteractive

# 仅清理封号/冻结/注销账号，不清理停更号和空白号
.\wxmp-cleaner.cmd clean -KeepOld -KeepEmpty -NonInteractive

# 中断后断点续跑（如绿条停在上次最后一个账号上，加上 -AdvanceFirst 先下移一行）
.\wxmp-cleaner.cmd clean -Years 2 -Resume -AdvanceFirst -NonInteractive

# 随时导出最新 CSV 汇总报表
.\wxmp-cleaner.cmd report
```

---

## 作为 AI Agent Skill 使用

本项目根目录自带标准 [`SKILL.md`](./SKILL.md)，可直接接入 **Antigravity、Claude Code、Cursor、Codex** 等支持 `SKILL.md` 的 AI Agent：

1. 将本仓库复制到你的 Agent Skills 目录，例如：
   - Antigravity / 通用项目级：`.agents/skills/wxmp-cleaner/`
   - Antigravity 全局：`~/.gemini/config/skills/wxmp-cleaner/`
   - Claude Code：`~/.claude/skills/wxmp-cleaner/`
2. 在对话中直接对 Agent 说：
   > “用 wxmp-cleaner 帮我清理微信里封号和超过 2 年未更新的公众号，先只读试跑 10 个看看效果。”
3. Agent 会自动按 `SKILL.md` 规范引导你选择年限、完成探测与试点复核，并在后台长跑期间定期抽检截图防止误杀。

---

## 参数速查表

| 参数 | 说明 | 默认值 |
| :--- | :--- | :--- |
| `-Years <数字>` | 清理超过 N 年未更新的账号（支持小数如 `0.5` / `1` / `2` / `3`） | 交互询问 / 非交互 `2` |
| `-CutoffDate <yyyy-MM-dd>` | 直接指定未更新截止日期（优先级高于 `-Years`） | 自动按 `-Years` 计算 |
| `-Limit <数量>` | 本次最多检查账号数 | `scan`: `10` / `clean`: `5000` |
| `-Resume` | 接着 `OutDir` 中已有台账断点续跑 | 关闭 |
| `-AdvanceFirst` | 启动时先下移一行再开始 | 关闭 |
| `-KeepEmpty` | 历史消息空白号不自动取关，改为写入 `REVIEW` | 关闭（交互模式会询问） |
| `-KeepBan` | 不自动取关封号/冻结/注销号 | 关闭 |
| `-KeepOld` | 不自动取关超期未更新号 | 关闭 |
| `-NoServiceProtect` | 关闭银行/政务/医院/运营商等民生服务号空白保护 | 关闭（默认开启保护） |
| `-ProtectKeywords <正则>` | 自定义空白保护关键词正则 | 内置常见民生服务号词库 |
| `-BlankWaitSeconds <秒>` | 空白未加载/限流时等待复核的秒数 | `300`（5 分钟） |
| `-BlankMaxRetries <次>` | 同一账号最多等待重试次数 | `2` |
| `-DelayMs <毫秒>` | 每个账号之间的温和节流间隔 | `500` |
| `-OutDir <目录>` | 台账、截图与 CSV 输出目录 | `.\runs\default` |
| `-SaveAllScreenshots` | 连同保留账号也保存历史页截图 | 关闭 |
| `-NonInteractive` | 跳过交互提问（供脚本/Agent 调用） | 关闭 |

---

## 注意事项与免责声明

1. **运行期间勿抢占键鼠与锁屏**：工具基于 Windows 前台桌面自动化，运行时请保持微信在前台可见、不要锁屏或同时移动鼠标键盘；可随时按 `Ctrl+C` 中断，后续用 `-Resume` 续跑。
2. **权限匹配**：如果微信是以管理员身份启动的，运行本工具的终端也需要以管理员身份启动；普通权限启动的微信则直接普通终端运行即可。
3. **版本说明**：当前针对 **Windows 微信 4.x（`Weixin.exe`）** 设计与验证（已在约 3,000 个公众号规模上完整实测通过）。
4. **免责声明**：本工具仅用于个人整理自己的微信订阅列表，采用本地模拟点击与屏幕识别，不破解、不篡改微信客户端或通信协议；执行取关前请务必先通过 `scan` 试点验证规则。

## License

[GPL-3.0](./LICENSE)
