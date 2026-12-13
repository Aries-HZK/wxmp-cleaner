# wx_ocr.ps1 - Windows Native WinRT Chinese OCR & Date Parsing Module (Zero Dependencies)

Add-Type -AssemblyName System.Runtime.WindowsRuntime

$script:AsTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and
    $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]

function Await-WxWinRT($WinRtTask, $ResultType) {
    $asTask = $script:AsTaskGeneric.MakeGenericMethod($ResultType)
    $netTask = $asTask.Invoke($null, @($WinRtTask))
    $netTask.Wait(-1) | Out-Null
    return $netTask.Result
}

[Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime] | Out-Null
[Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType = WindowsRuntime] | Out-Null
[Windows.Storage.StorageFile, Windows.Foundation, ContentType = WindowsRuntime] | Out-Null

$script:OcrEngine = $null

function Initialize-WxOcr {
    $langs = [Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages
    $zhLang = $langs | Where-Object { $_.LanguageTag -match "^zh" } | Select-Object -First 1
    if ($null -eq $zhLang) {
        $avail = ($langs | ForEach-Object { $_.LanguageTag }) -join ", "
        throw @"
未检测到 Windows 中文（简体）OCR 语言包！当前可用语言: [$avail]
请在管理员 PowerShell 中运行以下命令安装（约 10MB，无需重启）后重试：
  Add-WindowsCapability -Online -Name "Language.OCR~~~zh-CN~0.0.1.0"
"@
    }
    $script:OcrEngine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($zhLang)
    if ($null -eq $script:OcrEngine) {
        throw "无法初始化 Windows WinRT 中文 OCR 引擎（$($zhLang.LanguageTag)）。"
    }
    return $zhLang.LanguageTag
}

function Invoke-WxImageOcr($imgPath, [double]$scaleDiv = 1.0, [int]$xOffset = 0) {
    if ($null -eq $script:OcrEngine) { Initialize-WxOcr | Out-Null }
    $file = Await-WxWinRT ([Windows.Storage.StorageFile]::GetFileFromPathAsync($imgPath)) ([Windows.Storage.StorageFile])
    $stream = Await-WxWinRT ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    $decoder = Await-WxWinRT ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
    $bitmap = Await-WxWinRT ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
    $res = Await-WxWinRT ($script:OcrEngine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
    $stream.Dispose()

    $lineObjs = @()
    foreach ($ln in $res.Lines) {
        $minX = 99999.0; $minY = 99999.0; $maxX = 0.0; $maxY = 0.0
        foreach ($w in $ln.Words) {
            $r = $w.BoundingRect
            if ($r.X -lt $minX) { $minX = $r.X }
            if ($r.Y -lt $minY) { $minY = $r.Y }
            if (($r.X + $r.Width) -gt $maxX) { $maxX = $r.X + $r.Width }
            if (($r.Y + $r.Height) -gt $maxY) { $maxY = $r.Y + $r.Height }
        }
        $clean = ($ln.Text -replace "\s+", "")
        $lineObjs += [PSCustomObject]@{
            Text = $clean
            X    = [int]($minX / $scaleDiv) + $xOffset
            Y    = [int]($minY / $scaleDiv)
            W    = [int](($maxX - $minX) / $scaleDiv)
            H    = [int](($maxY - $minY) / $scaleDiv)
        }
    }
    return [PSCustomObject]@{
        Lines = $lineObjs
        Flat  = (($lineObjs | ForEach-Object { $_.Text }) -join "")
    }
}

function Parse-ProfileName($profOcrObj, $scale) {
    $maxHeaderY = [int](125 * $scale)
    foreach ($ln in $profOcrObj.Lines) {
        $t = $ln.Text
        if ($t.Length -ge 1 -and
            $t -notmatch "^(微信号|朋友资料|查看历史|所在地区|微信|公众号|服务号|备注|标签|0|O|o)$" -and
            $ln.Y -lt $maxHeaderY) {
            return $t
        }
    }
    if ($profOcrObj.Flat.Length -gt 0) {
        return $profOcrObj.Flat.Substring(0, [Math]::Min(24, $profOcrObj.Flat.Length))
    }
    return "UNKNOWN"
}

function Parse-HistoryDatesFromLines($lineObjs, $bodyMinY, $leftColMinX, $leftColMaxX, [DateTime]$todayDt, [DateTime]$cutoffDt) {
    $parsed = @()
    $looseRecent = $false
    $curYear = $todayDt.Year

    # Only years strictly greater than cutoffDt.Year are guaranteed >= cutoffDt
    $strictlyNewerYears = @()
    for ($y = ($cutoffDt.Year + 1); $y -le $curYear; $y++) { $strictlyNewerYears += [string]$y }
    $newerYearsRegex = if ($strictlyNewerYears.Count -gt 0) { "(" + ($strictlyNewerYears -join "|") + ")年" } else { "" }

    foreach ($ln in $lineObjs) {
        if ($ln.Y -lt $bodyMinY) { continue }
        if ($ln.X -lt $leftColMinX -or $ln.X -gt $leftColMaxX) { continue }

        $t = $ln.Text
        $tn = $t -replace "[oO]", "0" -replace "[lI\|]", "1"

        # 1) Relative recent dates (today / yesterday / day-before / weekday / hours / mins / days ago)
        if ($tn -match "^(今天|昨天|前天|刚刚|\d{1,2}分钟前|\d{1,2}小时前|\d{1,2}天前|星期[一二三四五六日天])(\d{1,2}:\d{2})?$") {
            $parsed += [PSCustomObject]@{ Date = $todayDt; Raw = $t; Y = $ln.Y }
            continue
        }

        # 2) Current-year M月D日 (WeChat omits year for current calendar year)
        if ($tn.Length -le 13 -and $tn -match "^(1[0-2]|0?[1-9])月(3[01]|[12]\d|0?[1-9])[日曰目E](\d{1,2}:\d{2})?$") {
            $m = [int]$Matches[1]; $d = [int]$Matches[2]
            try {
                $dt = New-Object DateTime($curYear, $m, $d)
                if ($dt -le $todayDt) {
                    $parsed += [PSCustomObject]@{ Date = $dt; Raw = $t; Y = $ln.Y }
                    continue
                }
            } catch {}
        }

        # 3) Full YYYY年M月D日
        if ($tn.Length -le 16 -and $tn -match "^(20[12]\d)年(1[0-2]|0?[1-9])月(3[01]|[12]\d|0?[1-9])[日曰目E](\d{1,2}:\d{2})?$") {
            $yr = [int]$Matches[1]; $m = [int]$Matches[2]; $d = [int]$Matches[3]
            try {
                $dt = New-Object DateTime($yr, $m, $d)
                if ($dt -le $todayDt) {
                    $parsed += [PSCustomObject]@{ Date = $dt; Raw = $t; Y = $ln.Y }
                    continue
                }
            } catch {}
        }

        # Loose safety check: only years strictly > cutoffDt.Year or relative date hints
        if ($tn.Length -le 16 -and (($newerYearsRegex -and $tn -match $newerYearsRegex) -or $tn -match "^(今天|昨天|前天|\d{1,2}天前|星期[一二三四五六日天])")) {
            $looseRecent = $true
        }
    }
    return [PSCustomObject]@{ Parsed = $parsed; LooseRecent = $looseRecent }
}
