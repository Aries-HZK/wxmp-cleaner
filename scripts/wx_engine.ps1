# wx_engine.ps1 - Triple-Lock Decision Engine, End-of-OA Detection & Streaming Runner

function Wait-HistoryPageLoaded($hBounds, [int]$MaxWaitMs = 6500) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Start-Sleep -Milliseconds 1000
    $lastInfo = $null
    while ($sw.ElapsedMilliseconds -lt $MaxWaitMs) {
        $info = Get-HistoryCenterNonWhite $hBounds
        $lastInfo = $info
        if ($info.Ratio -ge 0.012 -or $info.Count -ge 45) {
            Start-Sleep -Milliseconds 750
            return $info
        }
        Start-Sleep -Milliseconds 300
    }
    Start-Sleep -Milliseconds 1200
    return (Get-HistoryCenterNonWhite $hBounds)
}

function Classify-HistoryPage {
    param(
        [string]$ImgPath,
        [string]$TmpBoostPath,
        [int]$CropW,
        [double]$Scale,
        [int]$BodyMinY,
        $NonWhiteInfo,
        [string]$AcctName,
        [bool]$IsScrolled,
        [DateTime]$TodayDt,
        [DateTime]$CutoffDt,
        [bool]$AllowUnfollowBan,
        [bool]$AllowUnfollowOld,
        [bool]$AllowUnfollowEmpty,
        [string]$ProtectRegex
    )

    # Pass 1: Full-page raw OCR (bans, empty banner, read counts, general text)
    $rawOcr = Invoke-WxImageOcr $ImgPath 1.0 0
    $flat = $rawOcr.Flat

    # 0) Rate-limit / network error / unloaded blank check
    if ($flat -match "操作过于频繁|访问过于频繁|请稍后再试|操作频繁|安全验证|完成验证|请完成验证|网络异常|加载失败|请检查网络|系统繁忙") {
        return [PSCustomObject]@{ Action = "BLANK_OR_RATELIMIT"; Reason = "命中限流或网络异常提示"; LatestDate = ""; RawDates = @() }
    }
    if (-not $IsScrolled -and $NonWhiteInfo.Ratio -lt 0.010 -and $flat.Length -lt 15) {
        return [PSCustomObject]@{ Action = "BLANK_OR_RATELIMIT"; Reason = ("历史消息页空白未加载(ratio=" + $NonWhiteInfo.Ratio + ")"); LatestDate = ""; RawDates = @() }
    }

    # 1) Official ban / disabled / frozen / cancelled / unsupported check
    if ($flat -match "暂不支持完整内容查看|已被停止使用|已停止使用|停止使用|已自主注销|已系统注销|系统注销|自主注销|账号已注销|帐号已注销|已注销|账号已冻结|帐号已冻结|已冻结|已冫东结|已被封禁|涉嫌违规|存在违规行为|内容无法查看") {
        if ($AllowUnfollowBan) {
            return [PSCustomObject]@{ Action = "UNFOLLOW_BAN"; Reason = "官方封号/停用/冻结/注销提示"; LatestDate = ""; RawDates = @() }
        } else {
            return [PSCustomObject]@{ Action = "KEEP_RULE_SKIP"; Reason = "命中封号/注销（已配置不自动取关封号）"; LatestDate = ""; RawDates = @() }
        }
    }

    # Pass 2 (LOCK 1): DPI-Adaptive Contrast-Stretched Date & Banner Strip OCR
    # Widen strip slightly rightward to also capture centered faint banners like '已无更多消息' on 1080p screens!
    $cropMidX = [int]($CropW / 2)
    $stripX   = [Math]::Max(0, $cropMidX - [int](225 * $Scale))
    $stripW   = [Math]::Min($CropW - $stripX, [int](440 * $Scale))
    $upFactor = if ($Scale -lt 1.4) { 3 } else { 2 }

    [WxmpWin32]::SaveBoostedDateStrip($ImgPath, $TmpBoostPath, $stripX, $stripW, $upFactor)
    $boostOcr = Invoke-WxImageOcr $TmpBoostPath ([double]$upFactor) $stripX
    $combinedFlat = $flat + " " + $boostOcr.Flat

    # Re-check official ban banners against contrast-boosted text too (catches faint gray text on 1080p!)
    if ($combinedFlat -match "暂不支持完整内容查看|已被停止使用|已停止使用|停止使用|已自主注销|已系统注销|系统注销|自主注销|账号已注销|帐号已注销|已注销|账号已冻结|帐号已冻结|已冻结|已冫东结|已被封禁|涉嫌违规|存在违规行为|内容无法查看") {
        if ($AllowUnfollowBan) {
            return [PSCustomObject]@{ Action = "UNFOLLOW_BAN"; Reason = "官方封号/停用/冻结/注销提示"; LatestDate = ""; RawDates = @() }
        } else {
            return [PSCustomObject]@{ Action = "KEEP_RULE_SKIP"; Reason = "命中封号/注销（已配置不自动取关封号）"; LatestDate = ""; RawDates = @() }
        }
    }

    $leftColMinX = [Math]::Max(0, $cropMidX - [int](250 * $Scale))
    $leftColMaxX = $cropMidX + [int](10 * $Scale)

    $r1 = Parse-HistoryDatesFromLines $rawOcr.Lines $BodyMinY $leftColMinX $leftColMaxX $TodayDt $CutoffDt
    $r2 = Parse-HistoryDatesFromLines $boostOcr.Lines $BodyMinY $leftColMinX $leftColMaxX $TodayDt $CutoffDt

    $allParsed = @()
    $allParsed += $r1.Parsed
    $allParsed += $r2.Parsed
    $looseRecent = ($r1.LooseRecent -or $r2.LooseRecent)

    if ($allParsed.Count -gt 0) {
        $maxObj  = ($allParsed | Sort-Object -Property Date -Descending)[0]
        $maxDt   = $maxObj.Date
        $maxStr  = $maxDt.ToString("yyyy-MM-dd")
        $rawList = ($allParsed | Sort-Object -Property Y | Select-Object -ExpandProperty Raw -Unique)

        if ($maxDt -ge $CutoffDt) {
            return [PSCustomObject]@{ Action = "KEEP"; Reason = ("阈值内有更新(" + ($rawList -join ",") + ")"); LatestDate = $maxStr; RawDates = $rawList }
        }

        if (-not $AllowUnfollowOld) {
            return [PSCustomObject]@{ Action = "KEEP_RULE_SKIP"; Reason = ("超期未更(" + $maxStr + ")但已配置不取关旧号"); LatestDate = $maxStr; RawDates = $rawList }
        }

        # Candidate is older than cutoff -> apply Triple-Lock safety checks!
        if ($looseRecent) {
            return [PSCustomObject]@{ Action = "REVIEW_CONFLICT"; Reason = ("解析到旧日期(" + $maxStr + ")但存在近期弱信号，保守转复核"); LatestDate = $maxStr; RawDates = $rawList }
        }

        # LOCK 3: Never auto-unfollow OLD from a scrolled viewport
        if ($IsScrolled) {
            return [PSCustomObject]@{ Action = "REVIEW_SCROLLED_OLD"; Reason = ("滚屏后仅见旧日期(" + $maxStr + ")，保守转复核"); LatestDate = $maxStr; RawDates = $rawList }
        }

        # LOCK 2: Topmost-card invariant (no unread article card above topmost parsed date)
        $minDateY = ($allParsed | Measure-Object -Property Y -Minimum).Minimum
        $hasPinnedOrSticker = ($flat -match "置顶|贴图")
        if (-not $hasPinnedOrSticker) {
            $firstReadY = 99999
            foreach ($ln in $rawOcr.Lines) {
                if ($ln.Y -ge $BodyMinY -and $ln.Text -match "^阅读\d") {
                    if ($ln.Y -lt $firstReadY) { $firstReadY = $ln.Y }
                }
            }
            if ($firstReadY -lt $minDateY) {
                return [PSCustomObject]@{ Action = "REVIEW_MISSED_TOP_DATE"; Reason = ("首卡上方疑似漏读日期(firstReadY=$firstReadY < minDateY=$minDateY, 见$maxStr)，保守转复核"); LatestDate = $maxStr; RawDates = $rawList }
            }
        }

        return [PSCustomObject]@{ Action = "UNFOLLOW_OLD"; Reason = ("最新发文早于截止日(" + $maxStr + " < " + $CutoffDt.ToString("yyyy-MM-dd") + ")"); LatestDate = $maxStr; RawDates = $rawList }
    }

    if ($looseRecent) {
        return [PSCustomObject]@{ Action = "KEEP"; Reason = "命中近期日期弱信号(保守保留)"; LatestDate = "RECENT"; RawDates = @() }
    }

    # 3) Empty history check (only on non-scrolled initial viewport; check both raw and contrast-boosted text!)
    if (-not $IsScrolled) {
        $hasEmptyBanner    = ($combinedFlat -match "已无.{0,2}多消息|无更多消息|已无更多|暂无历史消息|暂无内容|还没有发过消息")
        $hasArticleSignals = ($combinedFlat -match "阅读\d|赞\d|贴图|置顶|余下\d")
        if ($hasEmptyBanner -and (-not $hasArticleSignals) -and $NonWhiteInfo.Ratio -lt 0.12) {
            if ($ProtectRegex -and ($AcctName -match $ProtectRegex)) {
                return [PSCustomObject]@{ Action = "REVIEW_CRITICAL_SERVICE"; Reason = "命中关键民生/银行/政务保护词且历史空白(保护不自动删)"; LatestDate = ""; RawDates = @() }
            }
            if ($AllowUnfollowEmpty) {
                return [PSCustomObject]@{ Action = "UNFOLLOW_EMPTY"; Reason = "历史消息完全空白(已无更多消息)"; LatestDate = ""; RawDates = @() }
            } else {
                return [PSCustomObject]@{ Action = "REVIEW_EMPTY_HISTORY"; Reason = "历史消息空白（已配置仅记录不自动取关空白号）"; LatestDate = ""; RawDates = @() }
            }
        }
    }

    return [PSCustomObject]@{ Action = "NEED_SCROLL"; Reason = "当前视口未读到文章日期"; LatestDate = ""; RawDates = @() }
}

function Invoke-VerifiedUnfollow($hBounds, $folBtn, $tmpModalPath, $evAfterPath) {
    $sc = $hBounds.Scale
    $cx = [int](($hBounds.Left + $hBounds.Right) / 2)
    $cy = [int](($hBounds.Top + $hBounds.Bottom) / 2)

    $mX = [Math]::Max($hBounds.Left, $cx - [int](340 * $sc))
    $mY = [Math]::Max($hBounds.Top,  $cy - [int](220 * $sc))
    $mW = [Math]::Min($hBounds.Right - $mX,  [int](680 * $sc))
    $mH = [Math]::Min($hBounds.Bottom - $mY, [int](440 * $sc))

    $modalReady = $false
    $lastModalFlat = ""
    for ($clickTry = 0; $clickTry -lt 2; $clickTry++) {
        [WxmpWin32]::Click($folBtn.X, $folBtn.Y)
        Start-Sleep -Milliseconds 700
        Save-RegionShot $mX $mY $mW $mH $tmpModalPath
        $mOcr = Invoke-WxImageOcr $tmpModalPath 1.0 0
        $lastModalFlat = $mOcr.Flat
        if ($lastModalFlat -match "不再关注") {
            $modalReady = $true
            break
        }
        Start-Sleep -Milliseconds 300
    }
    if (-not $modalReady) {
        return [PSCustomObject]@{ Success = $false; Note = ("弹窗未见不再关注: " + $lastModalFlat) }
    }

    $redBtn = Find-RedConfirmButtonInWindow $hBounds
    if ($null -eq $redBtn) {
        return [PSCustomObject]@{ Success = $false; Note = "未定位到红色不再关注按钮" }
    }

    [WxmpWin32]::Click($redBtn.X, $redBtn.Y)
    Start-Sleep -Milliseconds 1300

    $greenCheck = Test-GreenFollowButton $folBtn.X $folBtn.Y $sc
    if (-not $greenCheck.IsGreen) {
        Start-Sleep -Milliseconds 900
        $greenCheck = Test-GreenFollowButton $folBtn.X $folBtn.Y $sc
    }

    $aW = [Math]::Min($hBounds.Width, [int](690 * $sc))
    $aX = [Math]::Max($hBounds.Left, $cx - [int]($aW / 2))
    $aH = [Math]::Min($hBounds.Height, [int](500 * $sc))
    Save-RegionShot $aX $hBounds.Top $aW $aH $evAfterPath

    if ($greenCheck.IsGreen) {
        return [PSCustomObject]@{ Success = $true; Note = ("取关成功(greenRatio=" + $greenCheck.Ratio + ")") }
    } else {
        return [PSCustomObject]@{ Success = $false; Note = ("取关后未见绿色关注按钮(greenRatio=" + $greenCheck.Ratio + ")") }
    }
}

function Scroll-GreenRowNearTopAdaptive($layout) {
    $targetTop = $layout.Bounds.Top + [int]([Math]::Max(200 * $layout.Scale, $layout.RowHeight * 4.2))
    $wheelY    = $layout.Bounds.Top + [int]($layout.Bounds.Height * 0.5)
    $prevTop   = -1
    $stagnant  = 0
    for ($step = 0; $step -lt 45; $step++) {
        $g = Get-GreenRow $layout
        if ($null -eq $g) { return $null }
        if ($g.Top -le $targetTop) { return $g }
        if ($g.Top -eq $prevTop) {
            $stagnant++
            if ($stagnant -ge 3) { return $g } # Scroll bar hit bottom
        } else {
            $stagnant = 0
            $prevTop = $g.Top
        }
        [WxmpWin32]::Wheel($layout.ListClickX, $wheelY, -120)
        Start-Sleep -Milliseconds 110
    }
    return (Get-GreenRow $layout)
}

function Run-WxmpCleaner {
    param(
        [string]$Mode, # "scan" or "clean"
        [string]$OutDir,
        [int]$StartIndex = 1,
        [int]$MaxAccounts = 5000,
        [DateTime]$TodayDt,
        [DateTime]$CutoffDt,
        [bool]$AllowUnfollowBan = $true,
        [bool]$AllowUnfollowOld = $true,
        [bool]$AllowUnfollowEmpty = $true,
        [string]$ProtectRegex = "",
        [int]$BlankWaitSeconds = 300,
        [int]$BlankMaxRetries = 2,
        [int]$DelayMs = 500,
        [switch]$AdvanceFirst,
        [switch]$SaveAllScreenshots
    )

    $evDir = Join-Path $OutDir "evidence"
    if (-not (Test-Path $evDir)) { New-Item -ItemType Directory -Path $evDir -Force | Out-Null }
    $ledgerPath = Join-Path $OutDir "ledger.jsonl"
    $statusPath = Join-Path $OutDir "status.json"
    $tmpProf    = Join-Path $OutDir "_tmp_prof.png"
    $tmpHist    = Join-Path $OutDir "_tmp_hist.png"
    $tmpBoost   = Join-Path $OutDir "_tmp_boost.png"
    $tmpModal   = Join-Path $OutDir "_tmp_modal.png"

    $ocrLang = Initialize-WxOcr
    Close-HistoryWindows
    $mainHwnd = Focus-WeChatMain -Maximize
    Start-Sleep -Milliseconds 300
    $layout = Measure-WeChatLayout $mainHwnd

    $curG = Get-GreenRow $layout
    if ($null -eq $curG) {
        throw "未在通讯录左侧检测到当前绿条选中项！请先打开微信 -> 通讯录 -> 展开【公众号、服务号】 -> 单击第一个要检查的公众号，然后再运行。"
    }
    if ($curG.Height -ge [int](30 * $layout.Scale) -and $curG.Height -le [int](95 * $layout.Scale)) {
        $layout.RowHeight = $curG.Height
    }

    # Load cumulative stats if resuming in same OutDir
    $prevProcessed = 0; $prevKept = 0; $prevBan = 0; $prevOld = 0; $prevEmpty = 0; $prevRev = 0
    if (Test-Path $ledgerPath) {
        foreach ($line in (Get-Content $ledgerPath -Encoding UTF8)) {
            if (-not $line.Trim()) { continue }
            try {
                $o = $line | ConvertFrom-Json
                $prevProcessed++
                if ($o.action -match "^KEEP") { $prevKept++ }
                elseif ($o.action -eq "UNFOLLOW_BAN") { $prevBan++ }
                elseif ($o.action -eq "UNFOLLOW_OLD") { $prevOld++ }
                elseif ($o.action -eq "UNFOLLOW_EMPTY") { $prevEmpty++ }
                else { $prevRev++ }
            } catch {}
        }
    }

    $stats = [ordered]@{
        mode               = $Mode
        ocr_lang           = $ocrLang
        window_size        = ("{0}x{1}" -f $layout.Bounds.Width, $layout.Bounds.Height)
        dpi_scale          = $layout.Scale
        row_height         = $layout.RowHeight
        today              = $TodayDt.ToString("yyyy-MM-dd")
        cutoff_date        = $CutoffDt.ToString("yyyy-MM-dd")
        started_at         = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        start_index        = $StartIndex
        processed          = $prevProcessed
        kept               = $prevKept
        unfollowed_ban     = $prevBan
        unfollowed_old     = $prevOld
        unfollowed_empty   = $prevEmpty
        review             = $prevRev
        last_index         = $StartIndex - 1
        last_name          = ""
        state              = "RUNNING"
    }

    Write-Host ("=== wxmp-cleaner [{0}] START #{1} | Win={2} Scale={3}x RowH={4}px | Cutoff={5} ===" -f $Mode.ToUpper(), $StartIndex, $stats.window_size, $layout.Scale, $layout.RowHeight, $stats.cutoff_date)

    $consecutiveErrors       = 0
    $consecutiveFriendCards  = 0
    $sameProfileCount        = 0
    $lastProfileSig          = ""
    $lastActionWasUnfollow   = $false
    $lastAnchorMidY          = $curG.Mid
    $blankWaitCountForCur    = 0

    $rowH      = $layout.RowHeight
    $wheelY    = $layout.Bounds.Top + [int]($layout.Bounds.Height * 0.5)
    $scrollTrig = $layout.Bounds.Bottom - [int]($rowH * 4.0)
    $stepBase  = [Math]::Max(20, [int]($rowH * 0.50))
    $stepInc   = [Math]::Max(18, [int]($rowH * 0.43))
    $stepMax   = [int]($rowH * 2.80)

    for ($step = 0; $step -lt $MaxAccounts; $step++) {
        $idx    = $StartIndex + $step
        $idxStr = "{0:D4}" -f $idx

        Close-HistoryWindows
        try {
            $mainHwnd = Focus-WeChatMain -Maximize
        } catch {
            Write-Host ("[{0}] Focus-WeChatMain failed: {1}" -f $idxStr, $_.Exception.Message)
            $stats.state = "PAUSED_FOCUS_LOST"
            $stats | ConvertTo-Json | Set-Content -Path $statusPath -Encoding UTF8
            break
        }

        # --- Step A: Advance to next account ---
        $needAdvance = (($step -gt 0) -or $AdvanceFirst.IsPresent) -and ($blankWaitCountForCur -eq 0)
        if ($needAdvance) {
            if ($step -gt 0 -and $lastActionWasUnfollow) {
                $clickAnchorY = [Math]::Min($layout.ListScanBottomY - $rowH, [Math]::Max($layout.ListScanTopY + $rowH, $lastAnchorMidY))
                $clicked = $false
                for ($off = 0; $off -le $stepMax; $off += $stepInc) {
                    $ty = $clickAnchorY + $off
                    if ($ty -gt $layout.ListScanBottomY) { break }
                    [WxmpWin32]::Click($layout.ListClickX, $ty)
                    Start-Sleep -Milliseconds 360
                    $ng = Get-GreenRow $layout
                    if ($null -ne $ng) { $curG = $ng; $clicked = $true; break }
                }
                if (-not $clicked) {
                    for ($w = 0; $w -lt 5; $w++) { [WxmpWin32]::Wheel($layout.ListClickX, $wheelY, -120); Start-Sleep -Milliseconds 100 }
                    Start-Sleep -Milliseconds 280
                    for ($tryY = ($layout.ListScanTopY + [int]($rowH * 2)); $tryY -le ($layout.ListScanBottomY - $rowH); $tryY += $rowH) {
                        [WxmpWin32]::Click($layout.ListClickX, $tryY)
                        Start-Sleep -Milliseconds 340
                        $ng = Get-GreenRow $layout
                        if ($null -ne $ng) { $curG = $ng; $clicked = $true; break }
                    }
                    if (-not $clicked) {
                        Write-Host ("[{0}] Reached END_OF_LIST after unfollow!" -f $idxStr)
                        $stats.state = "COMPLETED_END_OF_OA_LIST"
                        break
                    }
                }
            } else {
                $curG = Get-GreenRow $layout
                if ($null -eq $curG) {
                    [WxmpWin32]::Click($layout.ListClickX, $lastAnchorMidY)
                    Start-Sleep -Milliseconds 300
                    $curG = Get-GreenRow $layout
                }
                if ($null -eq $curG) {
                    Write-Host ("[{0}] Lost green selection anchor!" -f $idxStr)
                    $stats.state = "PAUSED_LOST_ANCHOR"
                    break
                }
                if ($curG.Bottom -ge $scrollTrig) {
                    $curG = Scroll-GreenRowNearTopAdaptive $layout
                    Start-Sleep -Milliseconds 220
                }
                $oldTop = $curG.Top
                $minJump = [Math]::Max(20, [int]($rowH * 0.45))
                $advanced = $false
                for ($off = $stepBase; $off -le $stepMax; $off += $stepInc) {
                    $ty = $curG.Bottom + $off
                    if ($ty -gt $layout.ListScanBottomY) { break }
                    [WxmpWin32]::Click($layout.ListClickX, $ty)
                    Start-Sleep -Milliseconds 360
                    $ng = Get-GreenRow $layout
                    if ($null -ne $ng -and $ng.Top -gt ($oldTop + $minJump)) { $curG = $ng; $advanced = $true; break }
                }
                if (-not $advanced) {
                    for ($w = 0; $w -lt 4; $w++) { [WxmpWin32]::Wheel($layout.ListClickX, $wheelY, -120); Start-Sleep -Milliseconds 100 }
                    Start-Sleep -Milliseconds 250
                    $curG2 = Get-GreenRow $layout
                    if ($null -ne $curG2) {
                        $oldTop2 = $curG2.Top
                        for ($off = $stepBase; $off -le $stepMax; $off += $stepInc) {
                            $ty = $curG2.Bottom + $off
                            if ($ty -gt $layout.ListScanBottomY) { break }
                            [WxmpWin32]::Click($layout.ListClickX, $ty)
                            Start-Sleep -Milliseconds 360
                            $ng = Get-GreenRow $layout
                            if ($null -ne $ng -and $ng.Top -gt ($oldTop2 + $minJump)) { $curG = $ng; $advanced = $true; break }
                        }
                    }
                    if (-not $advanced) {
                        Write-Host ("[{0}] Reached END_OF_LIST!" -f $idxStr)
                        $stats.state = "COMPLETED_END_OF_OA_LIST"
                        break
                    }
                }
            }
        }

        $lastAnchorMidY = $curG.Mid

        # --- Step B: Read Profile Card & End-of-OA Boundary Detection ---
        Start-Sleep -Milliseconds 180
        Save-RegionShot $layout.ProfileCropX $layout.ProfileCropY $layout.ProfileCropW $layout.ProfileCropH $tmpProf
        $profOcr = Invoke-WxImageOcr $tmpProf 1.0 0
        $acctName = Parse-ProfileName $profOcr $layout.Scale
        $profSig = $profOcr.Flat.Substring(0, [Math]::Min(60, $profOcr.Flat.Length))

        if ($profOcr.Flat -match "进入群聊") {
            Write-Host ("[{0}] 检测到群聊资料卡，自动停止保护。" -f $idxStr)
            $stats.state = "PAUSED_GROUP_CHAT"
            break
        }

        # Detect repeated bottom-most OA (scrolling reached bottom of OA list)
        if ($blankWaitCountForCur -eq 0 -and $profSig.Length -gt 8 -and $profSig -eq $lastProfileSig) {
            $sameProfileCount++
            if ($sameProfileCount -ge 3) {
                Write-Host ("[{0}] 连续 3 次停留在同一账号（{1}），已到达列表末尾，自动收官！" -f $idxStr, $acctName)
                $stats.state = "COMPLETED_END_OF_OA_LIST"
                break
            }
        } else {
            $sameProfileCount = 0
            $lastProfileSig = $profSig
        }

        # Auto-detect transition from Official Accounts into regular Friends / Enterprise WeChat / empty section!
        # Must check BEFORE clicking any button on the profile card so we never click "发消息 / 语音聊天 / 视频聊天" on a friend!
        $hasOaCardKeywords = ($profOcr.Flat -match "查看历史|历史消息|进入公众号|进入服务号|功能介绍|账号主体")
        $looksLikeFriendCard = ($profOcr.Flat -match "音视频通话|语音聊天|视频聊天|朋友权限|朋友圈|个性签名|设置备注|共同群聊|发消息") -and (-not $hasOaCardKeywords)
        if ($looksLikeFriendCard) {
            $consecutiveFriendCards++
            if ($consecutiveFriendCards -ge 2) {
                Write-Host ("[{0}] 连续检测到 {1} 个好友/非公众号资料卡（如 {2}），已自动识别到达公众号末尾，收官结束！" -f $idxStr, $consecutiveFriendCards, $acctName)
                $stats.state = "COMPLETED_END_OF_OA_LIST"
                break
            }
            Write-Host ("[{0}] 检测到疑似好友/非公众号资料卡（{1}），不执行任何点击，继续核验下一行确认是否已到末尾..." -f $idxStr, $acctName)
            $lastActionWasUnfollow = $false
            continue
        }

        $histScanX = $layout.ProfileCenterX - [int](140 * $layout.Scale)
        $histScanY = $layout.Bounds.Top + [int](140 * $layout.Scale)
        $histScanW = [int](280 * $layout.Scale)
        $histScanH = [int](540 * $layout.Scale)
        $histMinW  = [int](72 * $layout.Scale)
        $histBtn   = Find-GrayButtonInRect $histScanX $histScanY $histScanW $histScanH $histMinW $layout.Scale

        if ($null -eq $histBtn) {
            if (-not $hasOaCardKeywords) {
                $consecutiveFriendCards++
                if ($consecutiveFriendCards -ge 2) {
                    Write-Host ("[{0}] 连续检测到 {1} 个非公众号资料卡（如 {2}），已自动识别到达公众号末尾，收官结束！" -f $idxStr, $consecutiveFriendCards, $acctName)
                    $stats.state = "COMPLETED_END_OF_OA_LIST"
                    break
                }
            }
            $evFile = Join-Path $evDir ("{0}_review_nohistbtn.png" -f $idxStr)
            Copy-Item $tmpProf $evFile -Force
            $rec = [ordered]@{ index = $idx; name = $acctName; action = "REVIEW_NO_HIST_BTN"; latest_date = ""; reason = "资料卡未找到查看历史消息按钮"; evidence = $evFile; ts = (Get-Date -Format "yyyy-MM-dd HH:mm:ss") }
            ($rec | ConvertTo-Json -Compress) | Add-Content -Path $ledgerPath -Encoding UTF8
            $stats.processed++; $stats.review++; $stats.last_index = $idx; $stats.last_name = $acctName
            $lastActionWasUnfollow = $false
            Write-Host ("[{0}] {1} -> REVIEW_NO_HIST_BTN" -f $idxStr, $acctName)
            continue
        } else {
            $consecutiveFriendCards = 0
        }

        # --- Step C: Open History Window & Classify (Triple-Lock) ---
        $decision = $null
        $folBtn   = $null
        $hBounds  = $null
        for ($retry = 0; $retry -lt 2; $retry++) {
            if ($retry -gt 0) {
                Close-HistoryWindows
                Start-Sleep -Milliseconds 500
                Focus-WeChatMain -Maximize | Out-Null
                Start-Sleep -Milliseconds 300
            }
            [WxmpWin32]::Click($histBtn.X, $histBtn.Y)

            $hw = [IntPtr]::Zero
            for ($w = 0; $w -lt 25; $w++) {
                Start-Sleep -Milliseconds 200
                $hw = Get-VisibleHistoryWindow
                if ($hw -ne [IntPtr]::Zero) { break }
            }
            if ($hw -eq [IntPtr]::Zero) { continue }

            [WxmpWin32]::ForceForeground($hw) | Out-Null
            [WxmpWin32]::ShowWindow($hw, 3) | Out-Null
            Start-Sleep -Milliseconds 250
            $hBounds = Get-WindowBounds $hw
            $hSc     = $hBounds.Scale
            $hCx     = [int](($hBounds.Left + $hBounds.Right) / 2)
            $hCy     = [int](($hBounds.Top + $hBounds.Bottom) / 2)

            $nonWhiteInfo = Wait-HistoryPageLoaded $hBounds -MaxWaitMs 6500

            $cropW = [Math]::Min($hBounds.Width, [int](690 * $hSc))
            $cropX = [Math]::Max($hBounds.Left, $hCx - [int]($cropW / 2))
            Save-RegionShot $cropX $hBounds.Top $cropW $hBounds.Height $tmpHist

            $folScanX = [Math]::Max($hBounds.Left, $hCx - [int](215 * $hSc))
            $folScanY = $hBounds.Top + [int](110 * $hSc)
            $folScanW = [int](165 * $hSc)
            $folScanH = [int](360 * $hSc)
            $folMinW  = [int](72 * $hSc)
            $folBtn   = Find-GrayButtonInRect $folScanX $folScanY $folScanW $folScanH $folMinW $hSc

            $bodyMinY = if ($null -ne $folBtn) { ($folBtn.Y - $hBounds.Top) + [int](24 * $hSc) } else { [int](215 * $hSc) }

            $decision = Classify-HistoryPage `
                -ImgPath $tmpHist -TmpBoostPath $tmpBoost -CropW $cropW -Scale $hSc `
                -BodyMinY $bodyMinY -NonWhiteInfo $nonWhiteInfo -AcctName $acctName -IsScrolled $false `
                -TodayDt $TodayDt -CutoffDt $CutoffDt `
                -AllowUnfollowBan $AllowUnfollowBan -AllowUnfollowOld $AllowUnfollowOld `
                -AllowUnfollowEmpty $AllowUnfollowEmpty -ProtectRegex $ProtectRegex

            # Scroll down up to 2 viewports if NEED_SCROLL (tall pinned/sticker header). LOCK 3 prevents UNFOLLOW_OLD on scrolled pages!
            if ($decision.Action -eq "NEED_SCROLL") {
                for ($sc = 1; $sc -le 2; $sc++) {
                    [WxmpWin32]::Wheel($hCx, $hCy, -1080)
                    Start-Sleep -Milliseconds 700
                    Save-RegionShot $cropX $hBounds.Top $cropW $hBounds.Height $tmpHist
                    $scDec = Classify-HistoryPage `
                        -ImgPath $tmpHist -TmpBoostPath $tmpBoost -CropW $cropW -Scale $hSc `
                        -BodyMinY ([int](55 * $hSc)) -NonWhiteInfo ([PSCustomObject]@{ Ratio = 0.2; Count = 500 }) -AcctName $acctName -IsScrolled $true `
                        -TodayDt $TodayDt -CutoffDt $CutoffDt `
                        -AllowUnfollowBan $AllowUnfollowBan -AllowUnfollowOld $AllowUnfollowOld `
                        -AllowUnfollowEmpty $AllowUnfollowEmpty -ProtectRegex $ProtectRegex
                    if ($scDec.Action -ne "NEED_SCROLL") {
                        $decision = $scDec
                        break
                    }
                }
            }

            if ($decision.Action -ne "NEED_SCROLL" -and $decision.Action -ne "BLANK_OR_RATELIMIT") {
                # Double-check guard before UNFOLLOW_EMPTY: wait 2s + reopen once to eliminate slow-load misreads
                if ($decision.Action -eq "UNFOLLOW_EMPTY" -and $retry -eq 0) {
                    Start-Sleep -Milliseconds 2000
                    Save-RegionShot $cropX $hBounds.Top $cropW $hBounds.Height $tmpHist
                    $reNonWhite = Get-HistoryCenterNonWhite $hBounds
                    $reDec = Classify-HistoryPage `
                        -ImgPath $tmpHist -TmpBoostPath $tmpBoost -CropW $cropW -Scale $hSc `
                        -BodyMinY $bodyMinY -NonWhiteInfo $reNonWhite -AcctName $acctName -IsScrolled $false `
                        -TodayDt $TodayDt -CutoffDt $CutoffDt `
                        -AllowUnfollowBan $AllowUnfollowBan -AllowUnfollowOld $AllowUnfollowOld `
                        -AllowUnfollowEmpty $AllowUnfollowEmpty -ProtectRegex $ProtectRegex
                    if ($reDec.Action -ne "UNFOLLOW_EMPTY") {
                        $decision = $reDec
                        break
                    }
                    continue
                }
                break
            }
        }

        if ($null -eq $decision) {
            $decision = [PSCustomObject]@{ Action = "BLANK_OR_RATELIMIT"; Reason = "历史消息窗口打开超时/空白"; LatestDate = "" }
        } elseif ($decision.Action -eq "NEED_SCROLL") {
            $decision = [PSCustomObject]@{ Action = "REVIEW_NO_DATE"; Reason = "滚屏+重试后仍未读到明确日期或封号提示"; LatestDate = "" }
        }

        # --- Step D: Blank / Unloaded / Rate-Limit -> Wait N Seconds (default 5 min) & Re-verify Same Account ---
        if ($decision.Action -eq "BLANK_OR_RATELIMIT") {
            $blankWaitCountForCur++
            $evFile = Join-Path $evDir ("{0}_blank_wait{1}.png" -f $idxStr, $blankWaitCountForCur)
            if (Test-Path $tmpHist) { Copy-Item $tmpHist $evFile -Force }
            Close-HistoryWindows
            if ($blankWaitCountForCur -le $BlankMaxRetries) {
                Write-Host ("[{0}] {1} -> {2}! 等待 {3} 秒后复核同一账号 ({4}/{5})..." -f $idxStr, $acctName, $decision.Reason, $BlankWaitSeconds, $blankWaitCountForCur, $BlankMaxRetries)
                $stats.state = ("WAITING_BLANK_RETRY_AT_" + $idxStr)
                $stats | ConvertTo-Json | Set-Content -Path $statusPath -Encoding UTF8
                Start-Sleep -Seconds $BlankWaitSeconds
                $stats.state = "RUNNING"
                $stats | ConvertTo-Json | Set-Content -Path $statusPath -Encoding UTF8
                $step--
                continue
            } else {
                Write-Host ("[{0}] {1} -> 连续 {2} 次等待后仍空白，安全转入 REVIEW_BLANK_AFTER_WAIT" -f $idxStr, $acctName, $BlankMaxRetries)
                $decision = [PSCustomObject]@{ Action = "REVIEW_BLANK_AFTER_WAIT"; Reason = "多次等待复核后仍空白未加载(保守不取关)"; LatestDate = "" }
                $blankWaitCountForCur = 0
            }
        } else {
            $blankWaitCountForCur = 0
        }

        # --- Step E: Execute Action (Scan dry-run OR Clean auto-unfollow) ---
        $finalAction = $decision.Action
        $finalNote   = $decision.Reason
        $evFile      = ""

        if ($SaveAllScreenshots -and (Test-Path $tmpHist)) {
            $evFile = Join-Path $evDir ("{0}_history.png" -f $idxStr)
            Copy-Item $tmpHist $evFile -Force
        }

        if ($decision.Action -match "^UNFOLLOW_") {
            $evPrefix = "{0}_{1}" -f $idxStr, ($decision.Action.ToLower())
            $evFile = Join-Path $evDir ("{0}_before.png" -f $evPrefix)
            if (Test-Path $tmpHist) { Copy-Item $tmpHist $evFile -Force }

            if ($Mode -eq "scan") {
                # Dry-run: do NOT unfollow!
                $finalAction = "CANDIDATE_" + $decision.Action
                $finalNote   = "[只读预演] " + $decision.Reason
                $lastActionWasUnfollow = $false
                $consecutiveErrors = 0
                if ($decision.Action -eq "UNFOLLOW_BAN") { $stats.unfollowed_ban++ }
                elseif ($decision.Action -eq "UNFOLLOW_OLD") { $stats.unfollowed_old++ }
                else { $stats.unfollowed_empty++ }
            } else {
                if ($null -eq $folBtn -and $null -ne $hBounds) {
                    $hSc = $hBounds.Scale
                    $hCx = [int](($hBounds.Left + $hBounds.Right) / 2)
                    $folBtn = Find-GrayButtonInRect ([Math]::Max($hBounds.Left, $hCx - [int](215 * $hSc))) ($hBounds.Top + [int](110 * $hSc)) ([int](165 * $hSc)) ([int](360 * $hSc)) ([int](72 * $hSc)) $hSc
                }
                if ($null -eq $folBtn) {
                    $finalAction = "REVIEW_NO_FOLLOW_BTN"
                    $finalNote   = $decision.Reason + " | 但未定位到已关注按钮"
                    $lastActionWasUnfollow = $false
                    $stats.review++
                } else {
                    $ufRes = Invoke-VerifiedUnfollow $hBounds $folBtn $tmpModal (Join-Path $evDir ("{0}_after.png" -f $evPrefix))
                    if ($ufRes.Success) {
                        $finalNote = $decision.Reason + " | " + $ufRes.Note
                        $lastActionWasUnfollow = $true
                        $consecutiveErrors = 0
                        if ($decision.Action -eq "UNFOLLOW_BAN") { $stats.unfollowed_ban++ }
                        elseif ($decision.Action -eq "UNFOLLOW_OLD") { $stats.unfollowed_old++ }
                        else { $stats.unfollowed_empty++ }
                    } else {
                        $finalAction = "REVIEW_UNFOLLOW_FAIL"
                        $finalNote   = $decision.Reason + " | " + $ufRes.Note
                        $lastActionWasUnfollow = $false
                        $stats.review++
                    }
                }
            }
        } elseif ($decision.Action -match "^KEEP") {
            $lastActionWasUnfollow = $false
            $consecutiveErrors = 0
            $stats.kept++
        } else {
            if (-not $evFile) {
                $evFile = Join-Path $evDir ("{0}_{1}.png" -f $idxStr, $decision.Action.ToLower())
                if (Test-Path $tmpHist) { Copy-Item $tmpHist $evFile -Force }
            }
            $lastActionWasUnfollow = $false
            $stats.review++
            $consecutiveErrors++
            if ($consecutiveErrors -ge 10) {
                Write-Host ("[{0}] 连续 10 次进入 REVIEW，为安全起见暂停以便排查。" -f $idxStr)
                $stats.state = "PAUSED_CONSECUTIVE_REVIEW"
                $stats | ConvertTo-Json | Set-Content -Path $statusPath -Encoding UTF8
                Close-HistoryWindows
                break
            }
        }

        $stats.processed++
        $stats.last_index = $idx
        $stats.last_name  = $acctName

        $rec = [ordered]@{
            index       = $idx
            name        = $acctName
            action      = $finalAction
            latest_date = $decision.LatestDate
            reason      = $finalNote
            evidence    = $evFile
            ts          = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        }
        ($rec | ConvertTo-Json -Compress) | Add-Content -Path $ledgerPath -Encoding UTF8
        $stats | ConvertTo-Json | Set-Content -Path $statusPath -Encoding UTF8

        $ufTotal = $stats.unfollowed_ban + $stats.unfollowed_old + $stats.unfollowed_empty
        Write-Host ("[{0}] {1} -> {2} ({3}) | Kept={4} UF={5} Rev={6}" -f $idxStr, $acctName, $finalAction, $finalNote, $stats.kept, $ufTotal, $stats.review)

        Close-HistoryWindows
        Start-Sleep -Milliseconds ($DelayMs + (Get-Random -Minimum 40 -Maximum 220))
    }

    Close-HistoryWindows
    if ($stats.state -eq "RUNNING") { $stats.state = "BATCH_DONE" }
    $stats.finished_at = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
    $stats | ConvertTo-Json | Set-Content -Path $statusPath -Encoding UTF8

    # Auto-export CSV reports on completion
    Export-WxmpReports $OutDir
    Write-Host ("=== wxmp-cleaner FINISHED: state={0} processed={1} kept={2} ban={3} old={4} empty={5} review={6} ===" -f $stats.state, $stats.processed, $stats.kept, $stats.unfollowed_ban, $stats.unfollowed_old, $stats.unfollowed_empty, $stats.review)
    return $stats
}

function Export-WxmpReports($OutDir) {
    $ledgerPath = Join-Path $OutDir "ledger.jsonl"
    if (-not (Test-Path $ledgerPath)) { return }
    $objs = Get-Content $ledgerPath -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json }
    $uf  = $objs | Where-Object { $_.action -match "^(CANDIDATE_)?UNFOLLOW_" }
    $rev = $objs | Where-Object { $_.action -match "^REVIEW_" }

    $ufPath  = Join-Path $OutDir "unfollowed_report.csv"
    $revPath = Join-Path $OutDir "review_report.csv"
    if ($uf.Count -gt 0)  { $uf  | Select-Object index, name, action, latest_date, reason, evidence, ts | Export-Csv -Path $ufPath  -NoTypeInformation -Encoding UTF8 }
    if ($rev.Count -gt 0) { $rev | Select-Object index, name, action, latest_date, reason, evidence, ts | Export-Csv -Path $revPath -NoTypeInformation -Encoding UTF8 }
}
