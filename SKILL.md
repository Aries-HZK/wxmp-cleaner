---
name: wxmp-cleaner
description: >-
  Clean up inactive, banned, frozen, cancelled, or empty WeChat Official Accounts / Service Accounts
  (微信公众号/服务号) on Windows PC WeChat 4.x using zero-dependency Win32 UI Automation and native
  Windows WinRT Chinese OCR. Supports customizable inactivity period (e.g. 1/2/3 years or exact
  cutoff date), full DPI/resolution auto-adaptation, Triple-Lock anti-false-positive protection,
  5-minute blank-page retry, and automatic end-of-list stop before friends. Use when the user asks
  to clean, audit, or unfollow WeChat official accounts / service accounts on Windows.
---

# wxmp-cleaner Agent Skill

Automatically audit and clean followed WeChat Official Accounts / Service Accounts on Windows PC (**WeChat 4.x / `Weixin.exe`**) by reading **real historical article dates** directly inside WeChat's built-in history viewer (`通讯录 → 公众号、服务号 → 查看历史消息`).

## Prerequisites

- **OS**: Windows 10 / 11 with PowerShell 5.1+
- **WeChat**: Windows PC WeChat **4.x** (`Weixin.exe`), logged in and unlocked
- **OCR**: Windows built-in Simplified Chinese OCR (`zh-Hans-CN`). If missing, guide the user to install via admin PowerShell:
  ```powershell
  Add-WindowsCapability -Online -Name "Language.OCR~~~zh-CN~0.0.1.0"
  ```
- **Desktop**: Keep WeChat visible (do not lock screen or move mouse/keyboard during automated runs).

## Standard Operating Procedure (SOP)

Follow this phased, accuracy-first workflow. **Never skip straight to bulk unfollowing without user confirmation.**

### Step 1: Confirm Rules With the User

Before running, clarify these user-selectable parameters (do not guess destructive rules):
1. **Inactivity threshold (`-Years` or `-CutoffDate`)**: Ask how many years without new articles should be unfollowed (e.g., `1`, `2`, `3`, or `0.5` years — or an exact `yyyy-MM-dd` cutoff date).
2. **Banned / Frozen / Cancelled accounts**: Default unfollow (`该公众号暂不支持完整内容查看`, `已被停止使用`, `该账号已冻结`, `该账号已注销`, `已系统注销`, `已自主注销`). Pass `-KeepBan` if the user wants to keep them.
3. **Empty history accounts (`已无更多消息` with 0 articles)**: Ask whether to auto-unfollow (default, with built-in protection for critical bank/government/hospital/telecom/utility service accounts) or keep in `REVIEW` (`-KeepEmpty`).
4. **Blank / unloaded page wait time**: Default `-BlankWaitSeconds 300` (wait 5 minutes and re-verify the same account before continuing).

### Step 2: Environment & Layout Probe (Read-Only)

Ask the user to open WeChat → **通讯录** → expand **公众号、服务号** → click the first account to check, then run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<skill_dir>\wxmp-cleaner.ps1" probe
```

Verify output shows:
- `WinRT 中文 OCR : OK (zh-Hans-CN)`
- `微信主窗口     : OK (...)` with detected resolution & DPI scale
- `当前绿条选中项 : 检测到 ...`

### Step 3: Read-Only Pilot Scan (Recommended: First 10 Accounts)

Run a non-destructive dry-run first:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<skill_dir>\wxmp-cleaner.ps1" scan -Limit 10 -Years <N> -SaveAllScreenshots -NonInteractive -OutDir "<run_dir>\pilot10"
```

1. Inspect `<run_dir>\pilot10\ledger.jsonl` and visually verify screenshots in `<run_dir>\pilot10\evidence\` using image-reading tools.
2. Present a clear summary table to the user (Account Name, Latest Publish Date, Decision, Screenshot links).
3. Wait for the user's explicit execution instruction before switching to `clean`.

### Step 4: Streaming Clean (Read → Judge → Unfollow) + Live Auditing

Once the user confirms, launch streaming cleanup in the background:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<skill_dir>\wxmp-cleaner.ps1" clean -Years <N> -BlankWaitSeconds 300 -NonInteractive -OutDir "<run_dir>\main"
```

Optional flags:
- `-CutoffDate "yyyy-MM-dd"` instead of `-Years <N>`
- `-KeepEmpty` to route empty-history accounts to `REVIEW` instead of unfollowing
- `-NoServiceProtect` to disable built-in bank/hospital/gov empty-history protection
- `-Resume -AdvanceFirst` if resuming from a previously interrupted run (when the green highlight is on the last processed account)

**Mandatory Safety Auditing During Long Runs:**
- Check `<run_dir>\main\status.json` and recent `ledger.jsonl` lines every 15–30 minutes.
- Visually inspect a sample of recent `evidence\*_unfollow_old_before.png` screenshots to verify **zero false positives**.
- If any misjudgment is ever detected, cancel the background task immediately, inspect the root cause, report transparently to the user, and fix before resuming.

### Step 5: Completion & Final Report

The engine automatically detects the end of the Official Accounts section (transition into regular Friends cards or repeated bottom-most account) and exits cleanly with `COMPLETED_END_OF_OA_LIST`, exporting:
- `<run_dir>\main\unfollowed_report.csv`
- `<run_dir>\main\review_report.csv`
- `<run_dir>\main\ledger.jsonl`

Report total cleaned counts (by category: banned/frozen/cancelled, stale > N years, empty), total kept, and total routed to `REVIEW`, along with clickable links to the CSV reports.

## Built-in Safety Architecture (Triple-Lock)

1. **Lock 1 — DPI-Adaptive 2×/3× Contrast-Stretched Date-Strip OCR**: Upscales low-contrast light-gray date headers (`#999` on `#F5F5F5`) 2×/3× first and then applies smooth linear contrast stretching before OCR so `2025年`/`2026年`/`今天`/`昨天`/`星期X`/`M月D日` are preserved across both 1080p and 4K displays.
2. **Lock 2 — Topmost-Card Coordinate Invariant**: Forbids `UNFOLLOW_OLD` if the earliest parsed date sits below the first article's `阅读` count (proving Card #1's date was missed).
3. **Lock 3 — Scrolled-Viewport Guard**: Scrolling down to pass tall pinned/sticker blocks may only trigger `KEEP`, never `UNFOLLOW_OLD`.
4. **Blank-Page 5-Minute Retry + Empty Double-Check**: Unloaded/rate-limited blank pages wait 5 minutes and re-verify the same account; empty `已无更多消息` pages wait 2s and reopen once before unfollowing.
5. **Verified Unfollow**: Confirms `不再关注` modal text, detects red confirm button, and verifies the `✓ 已关注` button turns green (`关注`) after clicking.
