# wxmp-cleaner

[简体中文](./README.md) | **English**

[![Platform](https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D6)](#requirements--notes)
[![WeChat](https://img.shields.io/badge/WeChat-PC%204.x-07C160)](#requirements--notes)
[![Dependencies](https://img.shields.io/badge/Dependencies-Zero-brightgreen)](#project-contents--architecture)
[![Release](https://img.shields.io/badge/Release-v1.0.0-orange)](https://github.com/Aries-HZK/wxmp-cleaner/releases/tag/v1.0.0)
[![License](https://img.shields.io/badge/License-GPL--3.0-blue)](./LICENSE)

> **Smart Cleaner for WeChat Official Accounts & Service Accounts on Windows PC (WeChat 4.x) — CLI + AI Agent Skill**
>
> Zero Third-Party Dependencies · Full Resolution/DPI Adaptation · Custom Inactivity Period · Triple-Lock Anti-False-Positive · 5-Min Blank Retry · Auto End-of-List Stop

`wxmp-cleaner` combines native Windows Win32 UI Automation with Windows built-in WinRT Simplified Chinese OCR (`zh-Hans-CN`). It follows the exact human UI path inside WeChat (`Contacts → Official Accounts / Service Accounts → View History`), reads **real historical article publish dates**, and automatically cleans up:

- **Banned / Frozen / Cancelled / Disabled accounts** (accounts showing official WeChat notices for restricted content, disabled, frozen, user-cancelled, or system-cancelled status);
- **Inactive accounts past your chosen threshold** (interactive prompt or CLI `-Years <N>` supporting decimals like `0.5 / 1 / 1.5 / 2 / 3`, or an exact `-CutoffDate YYYY-MM-DD`);
- **Empty-history accounts** (accounts displaying "No more messages" with zero published articles — optional, with built-in protection for critical banking, government, hospital, telecom, and utility service accounts).

**Safety by design**: No memory scanning, no local database decryption, no DLL injection, no network interception, no Admin privilege required, and no Python / Node / Rust installation needed.

---

## Project Contents & Architecture

```text
wxmp-cleaner/
├── wxmp-cleaner.cmd          # Windows CLI wrapper (auto-configures UTF-8 & ExecutionPolicy Bypass)
├── wxmp-cleaner.ps1          # Unified CLI entrypoint (probe / scan / clean / report / help)
├── scripts/
│   ├── wx_ui.ps1             # Win32 UI layer: Per-Monitor DPI V2, auto layout measurement, green-row anchor, contrast-stretched date strip & verified clicks
│   ├── wx_ocr.ps1            # Native OCR layer: Windows WinRT zh-Hans-CN OCR engine & dynamic Chinese date parser
│   └── wx_engine.ps1         # Core classification & streaming engine: Triple-Lock guard, 5-min blank/rate-limit retry, verified unfollow, end-of-list detection & CSV reporting
├── SKILL.md                  # Standard AI Agent Skill (Antigravity / Claude Code / Cursor / Codex)
├── README.md                 # Chinese documentation
├── README.en.md              # English documentation
└── LICENSE                   # GNU GPL-3.0 License
```

### Key Features

1. **Full Resolution & DPI Auto-Adaptation**: Enables `Per-Monitor DPI V2` and queries `GetDpiForWindow`, dynamically measuring the left contacts panel boundaries, active row height, right profile card centerline, buttons, and confirmation modals. Tested across 1080p / 2K / 4K, 100% / 125% / 150% / 200% scaling, and both windowed and maximized states.
2. **Dynamic System Date & Selectable Inactivity Threshold**:
   - Automatically anchors to the current system date;
   - Choose interactively on launch or pass `-Years <N>` (supports decimals like `0.5`, `1.5`) or `-CutoffDate YYYY-MM-DD`;
   - Parses all WeChat relative and absolute date formats: Today, Yesterday, Day before yesterday, Just now, N hours ago, N days ago, Weekdays (Mon–Sun), current-year Month/Day, and full Year/Month/Day.
3. **Triple-Lock Anti-False-Positive Engine**:
   - **Lock 1 (Contrast-Stretched Date-Strip OCR)**: Crops the faint light-gray date column, upscales 2×/3× via high-quality bicubic interpolation FIRST, and applies smooth linear contrast stretching `[155..234] → [0..255]` before OCR — preserving thin strokes on both 1080p and 4K displays;
   - **Lock 2 (Topmost-Card Coordinate Invariant)**: If the earliest detected date sits below the first article's read-count line (with no pinned/sticker header above), Lock 2 blocks unfollowing and routes the account to manual review (`REVIEW_MISSED_TOP_DATE`);
   - **Lock 3 (Scrolled-Viewport Guard)**: When scrolling past tall pinned/sticker headers, scrolled viewports may only trigger `KEEP`, never `UNFOLLOW_OLD`.
4. **5-Minute Blank/Rate-Limit Retry + Empty Double-Check**:
   - On blank/unloaded history pages or WeChat rate-limit prompts, retries immediately once; if still blank, never unfollows — waits **5 minutes (300s, configurable)** and re-verifies the **same account** before advancing;
   - Before unfollowing an empty-history ("No more messages") account, waits an extra 2 seconds and reopens the history window to double-check.
5. **Automatic End-of-List Stop (Zero Clicks on Regular Friends)**:
   - Checks profile cards for regular friend cues (Send Message, Audio/Video Call, Moments, Friend Permissions, Bio, etc.) **before** attempting any button click; upon 2 consecutive non-OA/friend cards or repeated bottom-most account, exits cleanly with `COMPLETED_END_OF_OA_LIST`.
6. **Verified Unfollow, Audit Trail & Resume**:
   - Verifies the "Unfollow" confirmation modal, clicks the red confirm button, confirms the button turns back to the green "Follow" state, and saves before/after evidence screenshots;
   - Appends every decision live to `ledger.jsonl` and `status.json`, supporting safe `Ctrl+C` interruption and `-Resume`.

---

## Workflow & Step-by-Step Guide

```mermaid
flowchart TD
    A["1. Sign in to Windows WeChat 4.x"] --> B["2. Contacts → Expand Official Accounts → Click the 1st account (green row)"]
    B --> C["3. Run wxmp-cleaner probe (verify OCR, DPI & layout)"]
    C --> D["4. Run wxmp-cleaner scan -Limit 10 (read-only pilot & inspect screenshots)"]
    D --> E{"Accuracy & threshold look good?"}
    E -- "Adjust years / rules" --> D
    E -- "Confirmed" --> F["5. Run wxmp-cleaner clean (stream: read → judge → unfollow)"]
    F --> G["Open History Viewer + Triple-Lock Classification"]
    G --> H{"Decision"}
    H -- "Updated within threshold" --> I["KEEP and advance to next account"]
    H -- "Banned / Frozen / Cancelled / Stale / Empty" --> J["Verified Unfollow + Save Before/After Screenshots"]
    H -- "Blank / Unloaded / Rate-Limited" --> K["Wait 5 Minutes → Re-verify Same Account"]
    H -- "Uncertain / Critical Service Protected" --> L["Route to REVIEW (never unfollow)"]
    I --> M{"Reached Friend Card / End of OA List?"}
    J --> M
    K --> G
    L --> M
    M -- "No" --> F
    M -- "Yes (0 clicks on friends)" --> N["Auto-Stop COMPLETED_END_OF_OA_LIST → Export CSV Reports"]
```

### Step-by-Step Instructions

#### Step 1: Clone & Prerequisites
- Ensure you are on **Windows 10 / 11** with **WeChat PC 4.x (`Weixin.exe`)** logged in.
- Clone the repository:
  ```powershell
  git clone https://github.com/Aries-HZK/wxmp-cleaner.git
  cd wxmp-cleaner
  ```
- If `probe` reports missing Simplified Chinese OCR (`zh-Hans-CN`), install it once from an **Administrator PowerShell** (~10 MB):
  ```powershell
  Add-WindowsCapability -Online -Name "Language.OCR~~~zh-CN~0.0.1.0"
  ```

#### Step 2: Position WeChat at the Starting Account
1. Open WeChat → click **Contacts** on the left sidebar;
2. Expand **Official Accounts / Service Accounts**;
3. Click the **first account** so it shows the green highlight row and its profile card on the right.

#### Step 3: Probe Environment & Layout (Read-Only)
```powershell
.\wxmp-cleaner.cmd probe
```
Confirm all three checks report green `OK`:
- **WinRT Chinese OCR**: `OK (zh-Hans-CN)`
- **WeChat Main Window**: `OK (HWND=..., Resolution, DPI=...)`
- **Active Green Row**: `Detected (Y=..., RowHeight=...px)`

#### Step 4: Read-Only Pilot Scan (Recommended First — Zero Unfollows)
```powershell
.\wxmp-cleaner.cmd scan -Limit 10 -Years 2 -SaveAllScreenshots
```
- `scan` mode **never clicks any unfollow button**;
- Review `runs\default\unfollowed_report.csv` and screenshots in `runs\default\evidence\` to verify dates and classifications.

#### Step 5: Start Streaming Cleanup (`clean`)
**Interactive mode (prompts you for inactivity years and empty-history preference):**
```powershell
.\wxmp-cleaner.cmd clean
```

**CLI examples:**
```powershell
# Clean accounts inactive > 2 years + banned/frozen/cancelled + empty history (5-min blank retry)
.\wxmp-cleaner.cmd clean -Years 2 -NonInteractive

# Clean accounts inactive > 1 year, but route empty-history accounts to REVIEW instead of unfollowing
.\wxmp-cleaner.cmd clean -Years 1 -KeepEmpty -NonInteractive

# Clean accounts inactive > 3 years
.\wxmp-cleaner.cmd clean -Years 3 -NonInteractive

# Clean accounts inactive > 6 months (0.5 years), or use an exact cutoff date
.\wxmp-cleaner.cmd clean -Years 0.5 -NonInteractive
.\wxmp-cleaner.cmd clean -CutoffDate 2024-06-01 -NonInteractive

# Clean ONLY banned/frozen/cancelled accounts
.\wxmp-cleaner.cmd clean -KeepOld -KeepEmpty -NonInteractive

# Resume after interruption (add -AdvanceFirst if the green row is on the last processed account)
.\wxmp-cleaner.cmd clean -Years 2 -Resume -AdvanceFirst -NonInteractive

# Export/refresh CSV summary reports anytime
.\wxmp-cleaner.cmd report
```

---

## Output Artifacts

Each run writes audit artifacts under `runs\default\` (customizable via `-OutDir`):

| File / Folder | Description |
| :--- | :--- |
| `ledger.jsonl` | Real-time JSONL audit log (index, account name, action, latest date, reason, evidence path, timestamp) |
| `status.json` | Live progress snapshot (counts by category & exit state such as `COMPLETED_END_OF_OA_LIST`) |
| `unfollowed_report.csv` | Unfollowed accounts (or candidate list in `scan` mode), UTF-8 with BOM for Excel compatibility |
| `review_report.csv` | Accounts conservatively routed to manual review (protected services, Lock 2/3 triggers, etc.) |
| `evidence/*.png` | Before/after unfollow screenshots and review evidence screenshots |

---

## Using as an AI Agent Skill

This repository ships with a standard [`SKILL.md`](./SKILL.md) compatible with **Antigravity, Claude Code, Cursor, and Codex**:

1. Copy this repository into your Agent Skills directory:
   - Project-level (Antigravity / universal): `.agents/skills/wxmp-cleaner/`
   - Antigravity global: `~/.gemini/config/skills/wxmp-cleaner/`
   - Claude Code: `~/.claude/skills/wxmp-cleaner/`
2. Ask your Agent:
   > "Use wxmp-cleaner to audit and clean my WeChat official accounts that are banned or inactive for over 2 years. Start with a 10-account read-only scan first."
3. The Agent follows `SKILL.md` to confirm your threshold, run `probe` and a pilot `scan`, and periodically audit evidence screenshots during long runs.

---

## CLI Options Reference

| Flag | Description | Default |
| :--- | :--- | :--- |
| `-Years <number>` | Unfollow accounts with no posts in the last N years (supports decimals: `0.5`, `1.5`, `2`, `3`) | Prompt / `2` (`-NonInteractive`) |
| `-CutoffDate <yyyy-MM-dd>` | Exact cutoff date (overrides `-Years`) | Computed from `-Years` |
| `-Limit <count>` | Max accounts to check in this run | `scan`: `10` / `clean`: `5000` |
| `-Resume` | Resume from existing `OutDir` ledger/status | Off |
| `-AdvanceFirst` | Move down 1 row before scanning the first account | Off |
| `-KeepEmpty` | Route empty-history accounts to `REVIEW` instead of unfollowing | Off (asked interactively) |
| `-KeepBan` | Do not unfollow banned/frozen/cancelled accounts | Off |
| `-KeepOld` | Do not unfollow stale/inactive accounts | Off |
| `-NoServiceProtect` | Disable built-in protection for critical bank/gov/hospital/telecom service accounts | Off (protection enabled) |
| `-ProtectKeywords <regex>` | Custom regex for protected service account names | Built-in critical service list |
| `-BlankWaitSeconds <sec>` | Wait duration before re-checking unloaded/rate-limited blank pages | `300` (5 minutes) |
| `-BlankMaxRetries <count>` | Max wait-and-retry attempts per account | `2` |
| `-DelayMs <ms>` | Polite delay between accounts | `500` |
| `-OutDir <path>` | Output directory for ledger, CSV reports, and screenshots | `.\runs\default` |
| `-SaveAllScreenshots` | Also save history screenshots for `KEEP` accounts | Off |
| `-NonInteractive` | Skip interactive prompts (for scripts / AI Agents) | Off |

---

## Requirements & Notes

- **OS**: Windows 10 / Windows 11 (built-in PowerShell 5.1+)
- **WeChat Version**: Windows PC **WeChat 4.x** (`Weixin.exe`), battle-tested across ~3,000 official accounts
- **Do not lock screen or move mouse/keyboard during runs**: Because it uses foreground desktop UI automation, keep WeChat visible and unlocked. Press `Ctrl+C` anytime to pause and continue later with `-Resume`.
- **Elevation match**: If WeChat runs as Administrator, run your terminal as Administrator as well; otherwise standard user privileges work out of the box.
- **Disclaimer**: Intended solely for personal subscription housekeeping via local UI simulation and on-device OCR. It does not reverse-engineer, modify, or hook the WeChat client or protocol. Always validate rules with `scan` before running `clean`.

## License

[GPL-3.0](./LICENSE)
