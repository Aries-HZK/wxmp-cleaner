# wxmp-cleaner

**简体中文** | [English](./README.en.md)

[![Platform](https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D6)](#环境要求)
[![WeChat](https://img.shields.io/badge/WeChat-PC%204.x-07C160)](#环境要求)
[![Dependencies](https://img.shields.io/badge/Dependencies-Zero-brightgreen)](#项目内容与架构介绍)
[![Release](https://img.shields.io/badge/Release-v1.0.0-orange)](https://github.com/Aries-HZK/wxmp-cleaner/releases/tag/v1.0.0)
[![License](https://img.shields.io/badge/License-GPL--3.0-blue)](./LICENSE)

> **Windows 微信 PC 端（4.x）公众号 / 服务号智能清理工具（CLI + Agent Skill）**
>
> 零第三方依赖 · 全分辨率/DPI 自适应 · 自定义清理年限 · 三重防误杀锁 · 5 分钟空白复核 · 末尾自动收官

`wxmp-cleaner` 通过 Windows 原生 UI 自动化（Win32）+ Windows 原生中文 OCR（WinRT），完全模拟人工操作路径（`通讯录 → 公众号、服务号 → 查看历史消息`），**基于历史消息页的真实文章发布日期**，自动筛查并取消关注：

- **封号 / 冻结 / 注销 / 停用账号**：如「该公众号暂不支持完整内容查看」「已被停止使用」「该账号已冻结」「该账号已注销」「已系统注销」「已自主注销」等；
- **超期停更账号**：支持交互手动选择或命令行指定任意年限（如 `0.5 / 1 / 1.5 / 2 / 3` 年）或精准截止日期（`YYYY-MM-DD`）；
- **历史消息完全空白账号**：提示「已无更多消息」且无任何发文（支持开关控制，默认内置银行 / 政务 / 医院 / 运营商 / 交通等民生服务号防误删保护）。

**安全原则**：不扫微信内存、不解密本地数据库、不注入 DLL、不抓包、无需管理员权限、无需安装 Python / Node / Rust，仅靠 Windows 系统自带能力即可开箱运行。

---

## 项目内容与架构介绍

```text
wxmp-cleaner/
├── wxmp-cleaner.cmd          # Windows 命令行快捷入口（自动启用 UTF-8 与 Bypass 策略）
├── wxmp-cleaner.ps1          # 统一 CLI 主程序（probe / scan / clean / report / help）
├── scripts/
│   ├── wx_ui.ps1             # Win32 桌面自动化层：Per-Monitor DPI V2、窗口自测布局、绿条定位、图像对比度增强与安全点击
│   ├── wx_ocr.ps1            # 原生中文 OCR 层：调用 Windows WinRT zh-Hans-CN 引擎与动态中文日期解析器
│   └── wx_engine.ps1         # 核心判定与执行引擎：三重防误杀锁、5 分钟白屏等待复核、双重确认取关、末尾收官与 CSV 报表导出
├── SKILL.md                  # 标准 AI Agent Skill 规范（兼容 Antigravity / Claude Code / Cursor / Codex）
├── README.md                 # 中文说明文档
├── README.en.md              # English Documentation
└── LICENSE                   # GNU GPL-3.0 开源协议
```

### 核心设计亮点

1. **全分辨率 & DPI 自适应**：自动启用 `Per-Monitor DPI V2` 并读取 `GetDpiForWindow`，实时采样左侧通讯录边界、绿条行高、右侧资料卡中轴线、按钮与确认弹窗坐标，适配 1080p / 2K / 4K 及 100% / 125% / 150% / 200% 缩放，窗口化与最大化均可稳定运行。
2. **动态日期 & 自定义清理年限**：
   - 自动读取当前系统日期，支持交互式手动输入年数，或通过 `-Years <N>`（支持小数如 `0.5`、`1.5`） / `-CutoffDate YYYY-MM-DD` 精确设定；
   - 完整识别 `今天`、`昨天`、`前天`、`刚刚`、`X小时前`、`X天前`、`星期一~日`、当年省略年份的 `M月D日`、完整 `YYYY年M月D日`。
3. **三重防误杀锁（准确性优先）**：
   - **锁 1（高对比度日期条增强 OCR）**：对左侧浅灰底浅灰字的日期列先做 2×/3× 高质量双三次放大，再进行平滑对比度拉伸 `[155..234] → [0..255]` 后识别，兼顾 1080p 与 4K，大幅避免漏读；
   - **锁 2（首卡坐标硬校验）**：若识别到的最早日期位于第一篇文章 `阅读数` 下方（且顶部无置顶/贴图），判定首卡日期漏读，强制禁止自动取关并转人工复核（`REVIEW_MISSED_TOP_DATE`）；
   - **锁 3（滚屏禁删锁）**：遇到高大置顶卡/贴图需滚屏查看时，滚屏页只允许触发「保留（`KEEP`）」，严禁触发「超期取关」。
4. **白屏未加载 5 分钟复核 + 空白号二次确认**：
   - 遇到历史页白屏未加载、超时或微信限流提示时，先立即重开 1 次；仍异常则绝不误删，自动等待 **5 分钟（300 秒，可配置）** 后重新核验**同一个账号**再继续；
   - 准备按「历史空白（已无更多消息）」取关前，强制额外等待 2 秒并关闭重开二次确认。
5. **公众号末尾自动识别收官（零误触好友）**：
   - 扫描资料卡时优先识别普通好友特征（`发消息` / `音视频通话` / `语音聊天` / `视频聊天` / `朋友权限` / `朋友圈` 等），**对好友资料卡执行零点击**；连续检测到 2 个非公众号/好友资料卡或底部同一账号重复时，自动以 `COMPLETED_END_OF_OA_LIST` 安全收官。
6. **取关闭环核验 & 断点续跑**：
   - 点击「✓ 已关注」→ 校验弹窗出现「不再关注」→ 定位并点击红色确认按钮 → 复查按钮变回绿色「关注」才算成功，并保存取关前后证据截图；
   - 实时写入 `ledger.jsonl` 与 `status.json`，随时按 `Ctrl+C` 中断后可用 `-Resume` 断点续跑。

---

## 完整操作流程

```mermaid
flowchart TD
    A["1. 打开并登录 Windows 微信 4.x"] --> B["2. 通讯录 → 展开【公众号、服务号】→ 单击第 1 个公众号（出现绿条）"]
    B --> C["3. 运行 wxmp-cleaner probe 自检环境/DPI/OCR"]
    C --> D["4. 运行 wxmp-cleaner scan -Limit 10 只读预演并抽检截图"]
    D --> E{"核验准确率是否满意？"}
    E -- "调整年限/策略" --> D
    E -- "确认无误" --> F["5. 运行 wxmp-cleaner clean 边读边判边取关"]
    F --> G["打开历史消息页 + 三重防误杀锁判定"]
    G --> H{"判定结果"}
    H -- "阈值内有更新" --> I["KEEP 保留并推进下一行"]
    H -- "封号/冻结/注销/超期/空白" --> J["点击取关 → 弹窗校验 → 绿色关注复查 + 存前后截图"]
    H -- "白屏未加载 / 限流" --> K["等待 5 分钟 → 重新复核当前同一账号"]
    H -- "存疑 / 民生服务号保护" --> L["转入 REVIEW 复核清单（不取关）"]
    I --> M{"是否检测到好友资料卡 / 列表末尾？"}
    J --> M
    K --> G
    L --> M
    M -- "否" --> F
    M -- "是（零点击好友）" --> N["自动收官 COMPLETED_END_OF_OA_LIST → 导出 CSV 报表"]
```

### 分步实操指南

#### 第 1 步：检查环境并下载项目
- 确认系统为 **Windows 10 / 11**，已安装并登录 **Windows 微信 4.x（`Weixin.exe`）**。
- 克隆仓库到本地：
  ```powershell
  git clone https://github.com/Aries-HZK/wxmp-cleaner.git
  cd wxmp-cleaner
  ```
- 如后续自检提示缺少 Windows 中文 OCR 语言包（`zh-Hans-CN`），在**管理员 PowerShell** 中运行一行安装（约 10MB）：
  ```powershell
  Add-WindowsCapability -Online -Name "Language.OCR~~~zh-CN~0.0.1.0"
  ```

#### 第 2 步：在微信界面定位起点
1. 打开微信主窗口，点击左侧栏的 **通讯录**；
2. 展开 **公众号、服务号** 分组；
3. 单击列表中的**第 1 个公众号**，确保该行出现**绿色高亮选中条**且右侧显示公众号资料卡。

#### 第 3 步：运行环境与布局自检（纯只读）
```powershell
.\wxmp-cleaner.cmd probe
```
看到以下三项为绿色 `OK` 即表示就绪：
- `WinRT 中文 OCR : OK (zh-Hans-CN)`
- `微信主窗口     : OK (HWND=..., 分辨率, DPI=...)`
- `当前绿条选中项 : 检测到 Y=... (实测行高=...px)`

#### 第 4 步：小批量只读试点（强烈推荐，0 取关）
```powershell
.\wxmp-cleaner.cmd scan -Limit 10 -Years 2 -SaveAllScreenshots
```
- `scan` 模式**绝对不会点击任何取关按钮**，只模拟查看历史消息并输出预演判定；
- 运行完毕后打开 `runs\default\unfollowed_report.csv` 和 `runs\default\evidence\` 中的截图，核对前 10 个账号的日期读取和判定是否准确。

#### 第 5 步：正式清理（边读取、边判断、边取关）
**方式 A：交互模式（手动输入清理几年未更新，以及是否清理历史空白号）**
```powershell
.\wxmp-cleaner.cmd clean
```

**方式 B：命令行直跑（支持任意年数 / 小数年数 / 指定日期 / 断点续跑）**
```powershell
# 清理超过 2 年未更新 + 封号/冻结/注销 + 历史空白（默认等待 5 分钟复核空白页）
.\wxmp-cleaner.cmd clean -Years 2 -NonInteractive

# 清理超过 1 年未更新，但保留“历史空白”的服务号（转入复核清单不自动删）
.\wxmp-cleaner.cmd clean -Years 1 -KeepEmpty -NonInteractive

# 清理超过 3 年未更新
.\wxmp-cleaner.cmd clean -Years 3 -NonInteractive

# 清理超过半年（0.5 年）未更新，或直接指定截止日期
.\wxmp-cleaner.cmd clean -Years 0.5 -NonInteractive
.\wxmp-cleaner.cmd clean -CutoffDate 2024-06-01 -NonInteractive

# 仅清理封号/冻结/注销账号，不清理停更号和空白号
.\wxmp-cleaner.cmd clean -KeepOld -KeepEmpty -NonInteractive

# 中断后断点续跑（若绿条停在上次最后一个账号上，加 -AdvanceFirst 先下移 1 行）
.\wxmp-cleaner.cmd clean -Years 2 -Resume -AdvanceFirst -NonInteractive

# 随时重新汇总并导出最新 CSV 报表
.\wxmp-cleaner.cmd report
```

---

## 输出产物与判定状态说明

每次运行默认在 `runs\default\`（可通过 `-OutDir` 自定义）下生成以下审计文件：

| 文件 / 目录 | 说明 |
| :--- | :--- |
| `ledger.jsonl` | 逐条实时追加的结构化台账（账号名、动作、最新发文日、原因、证据截图路径、时间戳） |
| `status.json` | 实时进度快照（当前处理数、保留数、各分类取关数、复核数、结束状态如 `COMPLETED_END_OF_OA_LIST`） |
| `unfollowed_report.csv` | 已取关（或 `scan` 预演拟取关）清单，UTF-8 BOM 编码，Excel 直接打开不乱码 |
| `review_report.csv` | 保守转人工复核清单（如民生服务号保护、首卡漏读日期拦截、滚屏保护等） |
| `evidence/*.png` | 取关前/后及待复核账号的历史消息页完整证据截图 |

---

## 作为 AI Agent Skill 使用

本项目根目录自带标准 [`SKILL.md`](./SKILL.md)，可直接接入 **Antigravity、Claude Code、Cursor、Codex** 等支持 Agent Skills 的工具：

1. 将本仓库复制到你的 Skills 目录，例如：
   - 项目级（Antigravity / 通用）：`.agents/skills/wxmp-cleaner/`
   - Antigravity 全局：`~/.gemini/config/skills/wxmp-cleaner/`
   - Claude Code：`~/.claude/skills/wxmp-cleaner/`
2. 在对话中直接对 Agent 说：
   > “用 wxmp-cleaner 帮我清理微信里封号和超过 2 年未更新的公众号，先只读试跑 10 个看看效果。”
3. Agent 会自动按 `SKILL.md` 规范引导确认年限与规则、执行自检与试点复核，并在长跑清理期间定期抽检证据截图。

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

## 环境要求与注意事项

- **系统**：Windows 10 / Windows 11（内置 PowerShell 5.1+）
- **微信版本**：Windows PC 端 **微信 4.x**（进程名为 `Weixin.exe`，已在 ~3,000 个公众号规模上完成全量实测）
- **运行期间勿抢占键鼠与锁屏**：工具依赖前台桌面自动化，运行时请保持微信在前台可见、不要锁屏或操作键鼠；可随时按 `Ctrl+C` 安全中止，稍后通过 `-Resume` 续跑。
- **权限匹配**：若微信以管理员身份启动，则终端也需以管理员身份运行；普通启动的微信用普通终端运行即可。
- **免责声明**：本工具仅用于个人整理自己的微信订阅列表，完全采用本地模拟点击与屏幕 OCR，不破解、不篡改微信客户端或通信协议；执行批量取关前请务必先运行 `scan` 试点确认规则。

## License

[GPL-3.0](./LICENSE)
