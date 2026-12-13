<#
.SYNOPSIS
    wxmp-cleaner - Windows WeChat PC (4.x) Official Account / Service Account Cleaner CLI.
.DESCRIPTION
    Zero-dependency Windows UI Automation + Native WinRT Chinese OCR cleaner for WeChat 4.x.
    Checks real historical article dates inside WeChat, removes banned/frozen/cancelled/stale/empty
    accounts safely with Triple-Lock anti-false-positive protection, DPI/resolution auto-adaptation,
    and automatic end-of-OA-list detection.
.EXAMPLE
    .\wxmp-cleaner.ps1 probe
    .\wxmp-cleaner.ps1 scan -Limit 10 -Years 2
    .\wxmp-cleaner.ps1 clean -Years 2
    .\wxmp-cleaner.ps1 clean -Years 3 -KeepEmpty -BlankWaitSeconds 300
    .\wxmp-cleaner.ps1 clean -CutoffDate 2024-06-01 -NonInteractive
    .\wxmp-cleaner.ps1 clean -Resume
    .\wxmp-cleaner.ps1 report
#>

param(
    [Parameter(Position = 0)]
    [ValidateSet("probe", "scan", "clean", "report", "help")]
    [string]$Command = "help",

    [double]$Years = -1,
    [string]$CutoffDate = "",
    [int]$Limit = 0,
    [int]$StartIndex = 1,
    [string]$OutDir = "",
    [switch]$Resume,
    [switch]$AdvanceFirst,
    [switch]$KeepBan,
    [switch]$KeepOld,
    [switch]$KeepEmpty,
    [switch]$NoServiceProtect,
    [string]$ProtectKeywords = "银行|政务|医保|税务|社保|医院|交警|公安|供电|电网|水务|燃气|航空|铁路|12306|中国移动|中国联通|中国电信|顺丰|邮政|EMS|支付宝|微信支付|公积金|粤省事|随申办|浙里办|深圳通|羊城通",
    [int]$BlankWaitSeconds = 300,
    [int]$BlankMaxRetries = 2,
    [int]$DelayMs = 500,
    [switch]$SaveAllScreenshots,
    [switch]$NonInteractive
)

$ErrorActionPreference = "Stop"
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $scriptRoot "scripts\wx_ui.ps1")
. (Join-Path $scriptRoot "scripts\wx_ocr.ps1")
. (Join-Path $scriptRoot "scripts\wx_engine.ps1")

function Show-Usage {
    @"
wxmp-cleaner — 微信 PC 端（4.x）公众号/服务号智能清理工具（零依赖 / 全分辨率自适应）

用法:
  wxmp-cleaner probe                                  探测微信窗口、DPI、OCR环境与布局参数
  wxmp-cleaner scan   [-Limit 10] [-Years 2]          纯只读预演，输出核验清单与截图（不取关）
  wxmp-cleaner clean  [-Years 2] [选项...]             边读取、边判断、边取关（含三重防误杀锁）
  wxmp-cleaner report [-OutDir <目录>]                 汇总导出 CSV 清理/复核报表

常用选项:
  -Years <数字>             清理超过 N 年未更新的账号（支持小数如 0.5 / 1 / 2 / 3；交互模式下可手动输入）
  -CutoffDate <yyyy-MM-dd>  直接指定截止日期（优先级高于 -Years），早于该日期视为停更
  -Limit <数量>             本次最多检查的账号数（scan 默认 10，clean 默认 5000）
  -Resume                   从已有输出目录的台账断点续跑（自动接着上次编号继续）
  -AdvanceFirst             启动后先下移 1 行再开始（适用于当前绿条停在上一批最后一个号时）
  -KeepEmpty                不自动取关【已无更多消息】的历史空白号，改为转入 REVIEW 复核
  -KeepBan                  不自动取关封号/冻结/注销号
  -KeepOld                  不自动取关超期未更新号（仅清理封号/空白）
  -NoServiceProtect         关闭银行/政务/医院/运营商等民生服务号空白保护
  -BlankWaitSeconds <秒>    页面空白未加载或限流时的等待重试时长（默认 300 秒 = 5 分钟）
  -OutDir <路径>            结果与截图保存目录（默认 .\runs\default）
  -SaveAllScreenshots       连同保留（KEEP）账号也保存历史页截图（scan 试点推荐）
  -NonInteractive           非交互模式（供 AI Agent / Skill 自动调用，缺省默认 2 年）

示例:
  .\wxmp-cleaner.ps1 probe
  .\wxmp-cleaner.ps1 scan -Limit 10 -Years 2 -SaveAllScreenshots
  .\wxmp-cleaner.ps1 clean -Years 1.5
  .\wxmp-cleaner.ps1 clean -Years 3 -KeepEmpty -BlankWaitSeconds 300
  .\wxmp-cleaner.ps1 clean -Resume -AdvanceFirst
"@ | Write-Host
}

if ($Command -eq "help") {
    Show-Usage
    exit 0
}

if (-not $OutDir) {
    $OutDir = Join-Path $scriptRoot "runs\default"
}
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

# === PROBE ===
if ($Command -eq "probe") {
    Write-Host "=== wxmp-cleaner 环境与布局自检 ==="
    $today = (Get-Date).Date
    Write-Host ("系统日期       : {0}" -f $today.ToString("yyyy-MM-dd"))

    try {
        $ocrLang = Initialize-WxOcr
        Write-Host ("WinRT 中文 OCR : OK ({0})" -f $ocrLang) -ForegroundColor Green
    } catch {
        Write-Host ("WinRT 中文 OCR : MISSING`n{0}" -f $_.Exception.Message) -ForegroundColor Red
        exit 1
    }

    try {
        $hwnd = Focus-WeChatMain -Maximize
        $layout = Measure-WeChatLayout $hwnd
        Write-Host ("微信主窗口     : OK (HWND=0x{0:X}, {1}x{2}, DPI={3}x)" -f $hwnd.ToInt64(), $layout.Bounds.Width, $layout.Bounds.Height, $layout.Scale) -ForegroundColor Green
        Write-Host ("自适应布局     : 左侧列表=[{0}..{1}] ClickX={2} | 右侧资料卡中心X={3}" -f $layout.ListLeftX, $layout.ListRightX, $layout.ListClickX, $layout.ProfileCenterX)
        $g = Get-GreenRow $layout
        if ($null -ne $g) {
            Write-Host ("当前绿条选中项 : 检测到 Y={0}..{1} (实测行高={2}px)" -f $g.Top, $g.Bottom, $g.Height) -ForegroundColor Green
        } else {
            Write-Host "当前绿条选中项 : 未检测到（请切换到 通讯录 → 展开 公众号、服务号 → 点击第一个要检查的公众号）" -ForegroundColor Yellow
        }
    } catch {
        Write-Host ("微信主窗口     : FAIL ({0})" -f $_.Exception.Message) -ForegroundColor Red
        exit 1
    }
    exit 0
}

# === REPORT ===
if ($Command -eq "report") {
    $ledgerPath = Join-Path $OutDir "ledger.jsonl"
    if (-not (Test-Path $ledgerPath)) {
        Write-Host ("未找到台账文件: {0}" -f $ledgerPath) -ForegroundColor Yellow
        exit 1
    }
    Export-WxmpReports $OutDir
    $objs = Get-Content $ledgerPath -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json }
    Write-Host ("=== 台账汇总 ({0}) ===" -f $OutDir)
    Write-Host ("总记录数: {0}" -f $objs.Count)
    $objs | Group-Object action | Sort-Object Count -Descending | ForEach-Object {
        Write-Host ("  {0,-28} : {1}" -f $_.Name, $_.Count)
    }
    Write-Host ("已导出取关清单: {0}" -f (Join-Path $OutDir "unfollowed_report.csv"))
    Write-Host ("已导出复核清单: {0}" -f (Join-Path $OutDir "review_report.csv"))
    exit 0
}

# === SCAN / CLEAN ===
$todayDt = (Get-Date).Date
$cutoffDt = $null

if ($CutoffDate) {
    try {
        $cutoffDt = [DateTime]::ParseExact($CutoffDate, "yyyy-MM-dd", $null)
    } catch {
        throw "CutoffDate 格式错误，请使用 yyyy-MM-dd（例如 2024-12-12）。"
    }
} else {
    if ($PSBoundParameters.ContainsKey("Years") -and $Years -le 0) {
        throw "无效参数 -Years '$Years'，请输入大于 0 的数字（例如 0.5、1、2、3）。"
    }
    if ($Years -le 0) {
        if ($NonInteractive) {
            $Years = 2
        } else {
            $inputYears = Read-Host "请输入要清理几年内未更新的公众号（支持小数，如 0.5 / 1 / 2 / 3，直接回车默认 2 年）"
            if ([string]::IsNullOrWhiteSpace($inputYears)) {
                $Years = 2
            } else {
                $parsedY = 0.0
                if (-not [double]::TryParse($inputYears.Trim(), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsedY) -or $parsedY -le 0) {
                    throw "无效年数输入: '$inputYears'，请输入大于 0 的数字（例如 1、2、3 或 0.5）。"
                }
                $Years = $parsedY
            }
        }
    }
    if ([Math]::Floor($Years) -eq $Years) {
        $cutoffDt = $todayDt.AddYears(-[int]$Years)
    } else {
        $cutoffDt = $todayDt.AddDays(-[int][Math]::Round($Years * 365.25))
    }
}

# Interactive confirmation for empty-history handling when running clean interactively without explicit flags
if ($Command -eq "clean" -and (-not $NonInteractive) -and (-not $PSBoundParameters.ContainsKey("KeepEmpty")) -and (-not $Resume)) {
    $ansEmpty = Read-Host "历史消息完全空白（已无更多消息，非银行/政务等民生号）是否自动取关？[Y/n，默认 Y]"
    if ($ansEmpty -match "^[nN]") { $KeepEmpty = $true }
}

if ($Limit -le 0) {
    $Limit = if ($Command -eq "scan") { 10 } else { 5000 }
}

if ($Resume) {
    $statusPath = Join-Path $OutDir "status.json"
    if (Test-Path $statusPath) {
        $st = Get-Content $statusPath -Encoding UTF8 -Raw | ConvertFrom-Json
        if ($st.last_index -ge 1) {
            $StartIndex = [int]$st.last_index + 1
            Write-Host ("检测到断点续跑状态，将从 #{0} 继续（上次停在 #{1} {2}）" -f $StartIndex, $st.last_index, $st.last_name) -ForegroundColor Cyan
        }
    }
}

$protectRegexFinal = if ($NoServiceProtect) { "" } else { $ProtectKeywords }

Write-Host ""
Write-Host ("运行模式     : {0}" -f $(if ($Command -eq "scan") { "只读预演 (SCAN - 不会执行任何取关)" } else { "边读边判边取关 (CLEAN)" }))
Write-Host ("当前日期     : {0} | 未更新截止日: {1} ({2})" -f $todayDt.ToString("yyyy-MM-dd"), $cutoffDt.ToString("yyyy-MM-dd"), $(if ($CutoffDate) { "自定义日期" } else { "$Years 年" }))
Write-Host ("清理策略     : 封号/注销/冻结={0} | 超期未更={1} | 历史空白={2} | 民生服务保护={3}" -f (-not $KeepBan), (-not $KeepOld), (-not $KeepEmpty), (-not $NoServiceProtect))
Write-Host ("空白等待复核 : {0} 秒 × 最多 {1} 次 | 输出目录: {2}" -f $BlankWaitSeconds, $BlankMaxRetries, $OutDir)
Write-Host ""

Run-WxmpCleaner `
    -Mode $Command `
    -OutDir $OutDir `
    -StartIndex $StartIndex `
    -MaxAccounts $Limit `
    -TodayDt $todayDt `
    -CutoffDt $cutoffDt `
    -AllowUnfollowBan (-not $KeepBan) `
    -AllowUnfollowOld (-not $KeepOld) `
    -AllowUnfollowEmpty (-not $KeepEmpty) `
    -ProtectRegex $protectRegexFinal `
    -BlankWaitSeconds $BlankWaitSeconds `
    -BlankMaxRetries $BlankMaxRetries `
    -DelayMs $DelayMs `
    -AdvanceFirst:$AdvanceFirst `
    -SaveAllScreenshots:$SaveAllScreenshots | Out-Null
