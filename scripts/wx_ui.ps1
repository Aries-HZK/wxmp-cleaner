# wx_ui.ps1 - Resolution & DPI-Adaptive Win32 UI Automation Module for WeChat PC (4.x)

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

if (-not ("WxmpWin32" -as [type])) {
    Add-Type -ReferencedAssemblies System.Drawing @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;

public class WxmpWin32 {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr dpiContext);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern void SwitchToThisWindow(IntPtr hWnd, bool fAltTab);
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
    [DllImport("user32.dll")] public static extern IntPtr FindWindow(string lpClassName, string lpWindowName);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint dwFlags, int dx, int dy, int dwData, UIntPtr dwExtraInfo);
    [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);
    [DllImport("user32.dll")] public static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }

    public const uint MOUSEEVENTF_LEFTDOWN = 0x0002;
    public const uint MOUSEEVENTF_LEFTUP   = 0x0004;
    public const uint MOUSEEVENTF_WHEEL    = 0x0800;
    public const uint KEYEVENTF_KEYUP      = 0x0002;
    public const uint WM_CLOSE             = 0x0010;

    public static void EnablePerMonitorDpi() {
        try {
            // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = (IntPtr)(-4)
            if (!SetProcessDpiAwarenessContext(new IntPtr(-4))) {
                SetProcessDPIAware();
            }
        } catch {
            try { SetProcessDPIAware(); } catch {}
        }
    }

    public static double GetWindowScale(IntPtr hWnd) {
        try {
            uint dpi = GetDpiForWindow(hWnd);
            if (dpi >= 96 && dpi <= 480) return dpi / 96.0;
        } catch {}
        return 1.0;
    }

    public static bool ForceForeground(IntPtr hWnd) {
        if (IsIconic(hWnd)) {
            ShowWindow(hWnd, 9); // SW_RESTORE
            System.Threading.Thread.Sleep(250);
        }
        IntPtr fg = GetForegroundWindow();
        if (fg == hWnd) return true;
        uint curTid = GetCurrentThreadId();
        uint dummyPid;
        uint fgTid = GetWindowThreadProcessId(fg, out dummyPid);
        uint targetTid = GetWindowThreadProcessId(hWnd, out dummyPid);
        // Dummy Alt tap unlocks foreground transfer on Windows
        keybd_event(0x12, 0, 0, UIntPtr.Zero);
        keybd_event(0x12, 0, KEYEVENTF_KEYUP, UIntPtr.Zero);
        if (fgTid != curTid) AttachThreadInput(curTid, fgTid, true);
        if (targetTid != curTid) AttachThreadInput(curTid, targetTid, true);
        SwitchToThisWindow(hWnd, true);
        SetForegroundWindow(hWnd);
        BringWindowToTop(hWnd);
        if (fgTid != curTid) AttachThreadInput(curTid, fgTid, false);
        if (targetTid != curTid) AttachThreadInput(curTid, targetTid, false);
        System.Threading.Thread.Sleep(240);
        return GetForegroundWindow() == hWnd;
    }

    public static void Click(int x, int y) {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(55);
        mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(35);
        mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, UIntPtr.Zero);
    }

    public static void Wheel(int x, int y, int delta) {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(35);
        mouse_event(MOUSEEVENTF_WHEEL, 0, 0, delta, UIntPtr.Zero);
    }

    public static List<string> ListVisibleWechatWindows() {
        var pids = new HashSet<uint>();
        foreach (var p in System.Diagnostics.Process.GetProcesses()) {
            try {
                if (p.ProcessName.IndexOf("Weixin", StringComparison.OrdinalIgnoreCase) >= 0 ||
                    p.ProcessName.IndexOf("WeChatAppEx", StringComparison.OrdinalIgnoreCase) >= 0) {
                    pids.Add((uint)p.Id);
                }
            } catch {}
        }
        var res = new List<string>();
        EnumWindows((hWnd, lParam) => {
            if (!IsWindowVisible(hWnd)) return true;
            uint pid; GetWindowThreadProcessId(hWnd, out pid);
            if (pids.Contains(pid)) {
                var sbT = new StringBuilder(256); GetWindowText(hWnd, sbT, 256);
                var sbC = new StringBuilder(256); GetClassName(hWnd, sbC, 256);
                RECT r; GetWindowRect(hWnd, out r);
                res.Add(string.Format("PID={0} HWND=0x{1:X} Rect=[{2},{3},{4}x{5}] Class=[{6}] Title=[{7}]",
                    pid, hWnd.ToInt64(), r.Left, r.Top, r.Right - r.Left, r.Bottom - r.Top, sbC.ToString(), sbT.ToString()));
            }
            return true;
        }, IntPtr.Zero);
        return res;
    }

    public static void SaveBoostedDateStrip(string srcPath, string dstPath, int cropX, int cropW, int upFactor) {
        using (var src = new Bitmap(srcPath)) {
            int cx = Math.Max(0, Math.Min(cropX, src.Width - 1));
            int w = Math.Max(1, Math.Min(cropW, src.Width - cx));
            int h = src.Height;
            int uf = Math.Max(1, upFactor);
            // Upscale FIRST with HighQualityBicubic, THEN apply smooth linear contrast stretch!
            // Preserves thin CJK anti-aliased strokes on 1080p (1.0x DPI) screens where hard threshold breaks strokes.
            using (var up = new Bitmap(w * uf, h * uf, PixelFormat.Format24bppRgb)) {
                using (var g = Graphics.FromImage(up)) {
                    g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
                    g.DrawImage(src, new Rectangle(0, 0, w * uf, h * uf), new Rectangle(cx, 0, w, h), GraphicsUnit.Pixel);
                }
                int uw = up.Width, uh = up.Height;
                var rect = new Rectangle(0, 0, uw, uh);
                var data = up.LockBits(rect, ImageLockMode.ReadWrite, PixelFormat.Format24bppRgb);
                int bytes = Math.Abs(data.Stride) * uh;
                byte[] buf = new byte[bytes];
                Marshal.Copy(data.Scan0, buf, 0, bytes);
                for (int y = 0; y < uh; y++) {
                    int row = y * data.Stride;
                    for (int x = 0; x < uw; x++) {
                        int idx = row + x * 3;
                        int b = buf[idx], gr = buf[idx + 1], r = buf[idx + 2];
                        int lum = (r * 30 + gr * 59 + b * 11) / 100;
                        // Stretch [155..234] -> [0..255]: faint gray #999..#B5B5B5 becomes crisp dark black, #F5F5F5 card header becomes pure white
                        int stretched = (lum - 155) * 255 / 79;
                        if (stretched < 0) stretched = 0;
                        if (stretched > 255) stretched = 255;
                        byte v = (byte)stretched;
                        buf[idx] = v; buf[idx + 1] = v; buf[idx + 2] = v;
                    }
                }
                Marshal.Copy(buf, 0, data.Scan0, bytes);
                up.UnlockBits(data);
                up.Save(dstPath, ImageFormat.Png);
            }
        }
    }
}
"@
}

[WxmpWin32]::EnablePerMonitorDpi()

function Get-WeChatMainWindow {
    # Primary: WeChat 4.x Qt window titled '微信' or 'WeChat'
    foreach ($title in @("微信", "WeChat")) {
        $h = [WxmpWin32]::FindWindow("Qt51514QWindowIcon", $title)
        if ($h -ne [IntPtr]::Zero) { return $h }
    }
    # Fallback: scan processes named Weixin
    foreach ($p in (Get-Process -Name "Weixin" -ErrorAction SilentlyContinue)) {
        if ($p.MainWindowHandle -ne [IntPtr]::Zero) { return $p.MainWindowHandle }
    }
    return [IntPtr]::Zero
}

function Focus-WeChatMain {
    param([switch]$Maximize)
    $hwnd = Get-WeChatMainWindow
    if ($hwnd -eq [IntPtr]::Zero) {
        throw "未找到运行中的微信 4.x 主窗口（Weixin.exe）。请先登录微信 PC 端（4.x 版本）。"
    }
    $ok = [WxmpWin32]::ForceForeground($hwnd)
    if (-not $ok) {
        Start-Sleep -Milliseconds 200
        $ok = [WxmpWin32]::ForceForeground($hwnd)
    }
    if (-not $ok) {
        $fg = [WxmpWin32]::GetForegroundWindow()
        $sb = New-Object System.Text.StringBuilder 256
        [WxmpWin32]::GetWindowText($fg, $sb, 256) | Out-Null
        throw ("无法将微信切到前台，当前前台窗口为: " + $sb.ToString())
    }
    if ($Maximize) {
        [WxmpWin32]::ShowWindow($hwnd, 3) | Out-Null # SW_MAXIMIZE
        Start-Sleep -Milliseconds 280
    }
    return $hwnd
}

function Get-WindowBounds($hwnd) {
    $r = New-Object WxmpWin32+RECT
    [WxmpWin32]::GetWindowRect($hwnd, [ref]$r) | Out-Null
    # Clamp invisible maximized DWM border overhang (e.g. Left=-11, Top=-11) to primary screen bounds
    $scr = [System.Windows.Forms.Screen]::FromHandle($hwnd).WorkingArea
    $left   = [Math]::Max($scr.Left, $r.Left)
    $top    = [Math]::Max($scr.Top, $r.Top)
    $right  = [Math]::Min($scr.Right, $r.Right)
    $bottom = [Math]::Min($scr.Bottom, $r.Bottom)
    return [PSCustomObject]@{
        Left   = $left
        Top    = $top
        Right  = $right
        Bottom = $bottom
        Width  = ($right - $left)
        Height = ($bottom - $top)
        Scale  = [WxmpWin32]::GetWindowScale($hwnd)
    }
}

function Save-RegionShot($x, $y, $w, $h, $path) {
    $iw = [Math]::Max(1, [int]$w)
    $ih = [Math]::Max(1, [int]$h)
    $bmp = New-Object System.Drawing.Bitmap($iw, $ih)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    $gfx.CopyFromScreen([int]$x, [int]$y, 0, 0, (New-Object System.Drawing.Size($iw, $ih)))
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $gfx.Dispose()
    $bmp.Dispose()
}

function Get-VisibleHistoryWindow {
    foreach ($w in [WxmpWin32]::ListVisibleWechatWindows()) {
        if ($w -match "Class=\[Chrome_WidgetWin_0\]" -and $w -match "HWND=0x([0-9A-Fa-f]+)") {
            return [IntPtr]([Convert]::ToInt64($Matches[1], 16))
        }
    }
    return [IntPtr]::Zero
}

function Close-HistoryWindows {
    for ($i = 0; $i -lt 10; $i++) {
        $hw = Get-VisibleHistoryWindow
        if ($hw -eq [IntPtr]::Zero) { return }
        [WxmpWin32]::PostMessage($hw, [WxmpWin32]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
        Start-Sleep -Milliseconds 200
    }
}

function Measure-WeChatLayout($hwnd) {
    $b = Get-WindowBounds $hwnd
    $sc = $b.Scale

    # Scan a horizontal line at 55% window height to detect exact pane boundaries:
    # [Left Icon Rail (#EAEAEA)] | [Contacts List (#F5F5F5/#F7F7F7)] | [Right Profile Pane (#FFFFFF)]
    $scanW = [Math]::Min($b.Width, [int]($b.Width * 0.5))
    $scanY = $b.Top + [int]($b.Height * 0.55)
    $bmp = New-Object System.Drawing.Bitmap($scanW, 1)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    $gfx.CopyFromScreen($b.Left, $scanY, 0, 0, (New-Object System.Drawing.Size($scanW, 1)))
    $gfx.Dispose()

    $railEndRelX = [int](58 * $sc)
    $listRightRelX = [int](305 * $sc)

    # Detect transition from left rail (lum < 241) into contacts list (lum >= 242)
    $minRailX = [int](36 * $sc)
    $maxRailX = [int](95 * $sc)
    for ($x = $minRailX; $x -lt [Math]::Min($maxRailX, $scanW - 10); $x++) {
        $c = $bmp.GetPixel($x, 0)
        $lum = ($c.R * 30 + $c.G * 59 + $c.B * 11) / 100
        if ($lum -ge 242) {
            $railEndRelX = $x
            break
        }
    }

    # Detect transition from contacts list into pure-white right detail pane (20 consecutive white px)
    $whiteRun = 0
    for ($x = ($railEndRelX + [int](140 * $sc)); $x -lt ($scanW - 2); $x++) {
        $c = $bmp.GetPixel($x, 0)
        if ($c.R -ge 252 -and $c.G -ge 252 -and $c.B -ge 252) {
            $whiteRun++
            if ($whiteRun -ge 20) {
                $listRightRelX = $x - 19
                break
            }
        } else {
            $whiteRun = 0
        }
    }
    $bmp.Dispose()

    $listLeftX  = $b.Left + $railEndRelX
    $listRightX = $b.Left + $listRightRelX
    $listWidth  = $listRightX - $listLeftX

    $layout = [PSCustomObject]@{
        Bounds          = $b
        Scale           = $sc
        RailCenterX     = $b.Left + [int]($railEndRelX / 2)
        ContactsIconY   = $b.Top + [int](168 * $sc)
        ListLeftX       = $listLeftX
        ListRightX      = $listRightX
        ListClickX      = $listLeftX + [int]($listWidth * 0.48)
        GreenScanX      = $listLeftX + [int]($listWidth * 0.72)
        ListScanTopY    = $b.Top + [int](78 * $sc)
        ListScanBottomY = $b.Bottom - [int](20 * $sc)
        ProfileCenterX  = $listRightX + [int](($b.Right - $listRightX) / 2)
        ProfileCropX    = $listRightX + [int](($b.Right - $listRightX) / 2) - [int](300 * $sc)
        ProfileCropY    = $b.Top + [int](50 * $sc)
        ProfileCropW    = [int](600 * $sc)
        ProfileCropH    = [int](520 * $sc)
        RowHeight       = [int](54 * $sc) # Refined dynamically once a green row is seen
    }
    return $layout
}

function Get-GreenRow($layout) {
    $scanTop = $layout.ListScanTopY
    $scanH   = [Math]::Max(50, $layout.ListScanBottomY - $scanTop)
    $bmp = New-Object System.Drawing.Bitmap(1, $scanH)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    $gfx.CopyFromScreen($layout.GreenScanX, $scanTop, 0, 0, (New-Object System.Drawing.Size(1, $scanH)))
    $gfx.Dispose()

    $gy = @()
    for ($y = 0; $y -lt $scanH; $y++) {
        $c = $bmp.GetPixel(0, $y)
        if ($c.G -gt 150 -and $c.R -lt 80 -and $c.B -lt 130) {
            $gy += ($scanTop + $y)
        }
    }
    $bmp.Dispose()

    $minRowPx = [Math]::Max(18, [int](24 * $layout.Scale))
    if ($gy.Count -lt $minRowPx) { return $null }

    $h = $gy[-1] - $gy[0] + 1
    return [PSCustomObject]@{
        Top    = $gy[0]
        Bottom = $gy[-1]
        Mid    = [int](($gy[0] + $gy[-1]) / 2)
        Height = $h
    }
}

function Find-GrayButtonInRect($rx, $ry, $rw, $rh, $minWidth, $scale) {
    $iw = [Math]::Max(10, [int]$rw)
    $ih = [Math]::Max(10, [int]$rh)
    $bmp = New-Object System.Drawing.Bitmap($iw, $ih)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    $gfx.CopyFromScreen([int]$rx, [int]$ry, 0, 0, (New-Object System.Drawing.Size($iw, $ih)))
    $gfx.Dispose()

    $minSamples = [Math]::Max(22, [int]($minWidth * 0.38))
    $minBandH   = [Math]::Max(18, [int](20 * $scale))
    $maxBandH   = [Math]::Max(45, [int](58 * $scale))

    $rows = @()
    for ($y = 0; $y -lt $ih; $y++) {
        $cnt = 0; $minX = 99999; $maxX = -1
        for ($x = 0; $x -lt $iw; $x += 2) {
            $c = $bmp.GetPixel($x, $y)
            if ($c.R -ge 226 -and $c.R -le 245 -and [Math]::Abs($c.R - $c.G) -le 3 -and [Math]::Abs($c.R - $c.B) -le 3) {
                $cnt++
                if ($x -lt $minX) { $minX = $x }
                if ($x -gt $maxX) { $maxX = $x }
            }
        }
        if ($cnt -ge $minSamples -and ($maxX - $minX) -ge $minWidth) {
            $rows += [PSCustomObject]@{ Y = ([int]$ry + $y); MidX = ([int]$rx + [int](($minX + $maxX) / 2)) }
        }
    }
    $bmp.Dispose()

    if ($rows.Count -lt $minBandH) { return $null }

    $bands = @()
    $s = $rows[0].Y; $e = $rows[0].Y; $mx = $rows[0].MidX
    for ($k = 1; $k -lt $rows.Count; $k++) {
        if ($rows[$k].Y -le ($e + 3)) { $e = $rows[$k].Y }
        else {
            $bands += [PSCustomObject]@{ StartY = $s; EndY = $e; Height = ($e - $s + 1); MidX = $mx }
            $s = $rows[$k].Y; $e = $rows[$k].Y; $mx = $rows[$k].MidX
        }
    }
    $bands += [PSCustomObject]@{ StartY = $s; EndY = $e; Height = ($e - $s + 1); MidX = $mx }

    foreach ($b in $bands) {
        if ($b.Height -ge $minBandH -and $b.Height -le $maxBandH) {
            return [PSCustomObject]@{ X = $b.MidX; Y = [int](($b.StartY + $b.EndY) / 2); Height = $b.Height }
        }
    }
    return $null
}

function Find-RedConfirmButtonInWindow($hBounds) {
    $sc = $hBounds.Scale
    $cx = [int](($hBounds.Left + $hBounds.Right) / 2)
    $cy = [int](($hBounds.Top + $hBounds.Bottom) / 2)

    $rx = [Math]::Max($hBounds.Left, $cx - [int](200 * $sc))
    $ry = [Math]::Max($hBounds.Top,  $cy - [int](200 * $sc))
    $rw = [Math]::Min($hBounds.Right - $rx,  [int](400 * $sc))
    $rh = [Math]::Min($hBounds.Bottom - $ry, [int](400 * $sc))

    $bmp = New-Object System.Drawing.Bitmap($rw, $rh)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    $gfx.CopyFromScreen($rx, $ry, 0, 0, (New-Object System.Drawing.Size($rw, $rh)))
    $gfx.Dispose()

    $minX = 99999; $maxX = -1; $minY = 99999; $maxY = -1; $cnt = 0
    for ($y = 0; $y -lt $rh; $y++) {
        for ($x = 0; $x -lt $rw; $x++) {
            $c = $bmp.GetPixel($x, $y)
            if ($c.R -gt 190 -and $c.G -lt 110 -and $c.B -lt 110) {
                $cnt++
                if ($x -lt $minX) { $minX = $x }
                if ($x -gt $maxX) { $maxX = $x }
                if ($y -lt $minY) { $minY = $y }
                if ($y -gt $maxY) { $maxY = $y }
            }
        }
    }
    $bmp.Dispose()

    $minRedPx = [Math]::Max(30, [int](40 * $sc * $sc))
    if ($cnt -lt $minRedPx) { return $null }

    return [PSCustomObject]@{
        X         = $rx + [int](($minX + $maxX) / 2)
        Y         = $ry + [int](($minY + $maxY) / 2)
        RedPixels = $cnt
    }
}

function Test-GreenFollowButton($btnX, $btnY, $scale) {
    $bw = [Math]::Max(40, [int](80 * $scale))
    $bh = [Math]::Max(12, [int](20 * $scale))
    $bmp = New-Object System.Drawing.Bitmap($bw, $bh)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    $gfx.CopyFromScreen(([int]$btnX - [int]($bw / 2)), ([int]$btnY - [int]($bh / 2)), 0, 0, (New-Object System.Drawing.Size($bw, $bh)))
    $gfx.Dispose()

    $total = 0; $green = 0
    for ($y = 0; $y -lt $bh; $y += 2) {
        for ($x = 0; $x -lt $bw; $x += 2) {
            $total++
            $c = $bmp.GetPixel($x, $y)
            if ($c.G -gt 150 -and $c.R -lt 80 -and $c.B -lt 130) { $green++ }
        }
    }
    $bmp.Dispose()
    $ratio = if ($total -gt 0) { [Math]::Round($green / $total, 3) } else { 0 }
    return [PSCustomObject]@{ IsGreen = ($ratio -ge 0.35); GreenPixels = $green; Ratio = $ratio }
}

function Get-HistoryCenterNonWhite($hBounds) {
    $sc = $hBounds.Scale
    $cx = [int](($hBounds.Left + $hBounds.Right) / 2)
    $rw = [Math]::Min($hBounds.Width, [int](430 * $sc))
    $rh = [Math]::Min($hBounds.Height - [int](100 * $sc), [int](800 * $sc))
    $rx = [Math]::Max($hBounds.Left, $cx - [int]($rw / 2))
    $ry = $hBounds.Top + [int](80 * $sc)

    $bmp = New-Object System.Drawing.Bitmap($rw, $rh)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    $gfx.CopyFromScreen($rx, $ry, 0, 0, (New-Object System.Drawing.Size($rw, $rh)))
    $gfx.Dispose()

    $step = [Math]::Max(6, [int](8 * $sc))
    $nonWhite = 0; $total = 0
    for ($y = 0; $y -lt $rh; $y += $step) {
        for ($x = 0; $x -lt $rw; $x += $step) {
            $total++
            $c = $bmp.GetPixel($x, $y)
            if ($c.R -lt 235 -or $c.G -lt 235 -or $c.B -lt 235) { $nonWhite++ }
        }
    }
    $bmp.Dispose()
    $ratio = if ($total -gt 0) { [Math]::Round($nonWhite / $total, 4) } else { 0 }
    return [PSCustomObject]@{ Count = $nonWhite; Total = $total; Ratio = $ratio }
}
