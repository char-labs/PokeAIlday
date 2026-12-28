# Functional check of the PokeAIlday Windows pet. Run it in the signed-in desktop session (not as SYSTEM) of a
# test machine with pokeailday.exe and PokemonSprites in C:\pet: it deletes this user's PokeAIlday save and
# ~/.claude. Writes PASS/FAIL lines to C:\pet\out\results.txt and screenshots to C:\pet\out\*.png.
$ErrorActionPreference = 'Continue'
$pet = 'C:\pet'
$exe = Join-Path $pet 'pokeailday.exe'
$out = Join-Path $pet 'out'
Remove-Item -Recurse -Force $out -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $out | Out-Null
$results = Join-Path $out 'results.txt'

Add-Type -AssemblyName System.Drawing, System.Windows.Forms, UIAutomationClient, UIAutomationTypes
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class W {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string c, string n);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern int GetWindowLongW(IntPtr h, int i);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeoutW(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint f);
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, uint d, IntPtr e);
    [DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, IntPtr e);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern uint GetGuiResources(IntPtr p, uint f);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsProcessDPIAware();
    [StructLayout(LayoutKind.Sequential)] public struct NOTIFYICONIDENTIFIER { public int cbSize; public IntPtr hWnd; public uint uID; public Guid guidItem; }
    [DllImport("shell32.dll")] public static extern int Shell_NotifyIconGetRect(ref NOTIFYICONIDENTIFIER id, out RECT r);
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, System.Text.StringBuilder s, int n);
    // The first top-level window of a class, found without FindWindowW's title matching.
    public static IntPtr ByClass(string name) {
        IntPtr found = IntPtr.Zero;
        EnumWindows((h, l) => {
            var s = new System.Text.StringBuilder(64);
            GetClassNameW(h, s, 64);
            if (s.ToString() == name) { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }
}
'@
[W]::SetProcessDPIAware() | Out-Null

function Log([string] $line) { $line | Out-File -Append -Encoding utf8 $results; Write-Host $line }
function Check([string] $name, [bool] $ok, [string] $detail = '') {
    Log ("{0} {1}{2}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $name, $(if ($detail) { " - $detail" } else { '' }))
}
function Shot([string] $name) {
    Start-Sleep -Milliseconds 400
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
    $bmp.Save((Join-Path $out "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
}
function PetWindow { [W]::ByClass('PokeAIldayPet') }
# A digest of what the screen shows inside the window: the dance moves the sprite inside a still window.
function Look($h) {
    $r = Rect $h
    $bmp = New-Object System.Drawing.Bitmap ($r.R - $r.L), ($r.B - $r.T)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size)
    $ms = New-Object IO.MemoryStream
    $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Bmp)
    $g.Dispose(); $bmp.Dispose()
    $hash = [BitConverter]::ToString([Security.Cryptography.MD5]::Create().ComputeHash($ms.ToArray()))
    $ms.Dispose(); $hash
}
function Rect($h) { $r = New-Object W+RECT; [W]::GetWindowRect($h, [ref] $r) | Out-Null; $r }
# A point on the pet's picture: the window is the whole macOS surface and a click on a see-through pixel goes
# to the window below, so take the centre when it is opaque and otherwise the first opaque point of a 6 px grid.
function PetPoint($h) {
    $r = Rect $h
    # The sprite's body, not an edge: transparent pixels pass clicks through, and an edge pixel turns
    # transparent on the next frame or step. Take the pet pixel nearest the sprite's centre whose
    # neighbours 6 px away are pet too; the window centre itself can be empty around a small sprite.
    $hits = @{}
    for ($y = $r.T; $y -lt $r.B; $y += 2) {
        for ($x = $r.L; $x -lt $r.R; $x += 2) {
            $p = New-Object W+POINT; $p.X = $x; $p.Y = $y
            if ([W]::WindowFromPoint($p) -eq $h) { $hits["$x,$y"] = $true }
        }
    }
    $at = New-Object W+POINT
    $at.X = [int](($r.L + $r.R) / 2); $at.Y = [int]($r.T + ($r.B - $r.T) * 0.6)
    if ($hits.Count -eq 0) { return $at }
    $points = $hits.Keys | ForEach-Object { $xy = $_ -split ','; [pscustomobject]@{ X = [int]$xy[0]; Y = [int]$xy[1] } }
    $cx = ($points | Measure-Object X -Average).Average; $cy = ($points | Measure-Object Y -Average).Average
    $inner = $points | Where-Object {
        $hits["$($_.X - 6),$($_.Y)"] -and $hits["$($_.X + 6),$($_.Y)"] -and $hits["$($_.X),$($_.Y - 6)"] -and $hits["$($_.X),$($_.Y + 6)"]
    }
    if (-not $inner) { $inner = $points }
    $best = $inner | Sort-Object { [Math]::Pow($_.X - $cx, 2) + [Math]::Pow($_.Y - $cy, 2) } | Select-Object -First 1
    $at.X = $best.X; $at.Y = $best.Y
    $at
}
function Responsive($h) { $x = [IntPtr]::Zero; [W]::SendMessageTimeoutW($h, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref] $x) -ne [IntPtr]::Zero }
function PetProcesses { @(Get-Process pokeailday -ErrorAction SilentlyContinue) }
function Usage([string] $phase) {
    $p = PetProcesses | Select-Object -First 1
    if (-not $p) { return }
    $p.Refresh()
    Log ("INFO {0}: private {1} KB, working set {2} KB, handles {3}, gdi {4}, user {5}, threads {6}, cpu {7:n0} ms" -f $phase,
        [math]::Round($p.PrivateMemorySize64 / 1KB), [math]::Round($p.WorkingSet64 / 1KB), $p.HandleCount,
        [W]::GetGuiResources($p.Handle, 0), [W]::GetGuiResources($p.Handle, 1), $p.Threads.Count, $p.TotalProcessorTime.TotalMilliseconds)
}
function Wait-Until([scriptblock] $test, [int] $ms = 5000) {
    $end = (Get-Date).AddMilliseconds($ms)
    while ((Get-Date) -lt $end) { if (& $test) { return $true }; Start-Sleep -Milliseconds 100 }
    & $test
}
function Key([byte] $vk) { [W]::keybd_event($vk, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 50; [W]::keybd_event($vk, 0, 2, [IntPtr]::Zero) }
function TrayButton {
    # Where the shell shows the pet's notification icon (hWnd = pet window, uID 1), or $null when it has none.
    # Asks the shell directly: UI Automation does not expose Windows 10 notification icons.
    $id = New-Object W+NOTIFYICONIDENTIFIER
    $id.cbSize = [Runtime.InteropServices.Marshal]::SizeOf($id); $id.hWnd = PetWindow; $id.uID = 1
    $rect = New-Object W+RECT
    if ([W]::Shell_NotifyIconGetRect([ref]$id, [ref]$rect) -ne 0 -or $rect.R -le $rect.L) { return $null }
    [pscustomobject]@{ X = $rect.L; Y = $rect.T; Width = $rect.R - $rect.L; Height = $rect.B - $rect.T }
}
function Promote-Tray {
    # Windows puts new icons in the overflow (^). Windows 11: the "show in taskbar" switch in Settings.
    # Windows 10: "always show all icons" (EnableAutoTray 0); it applies when Explorer starts.
    Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer' -Name EnableAutoTray -Value 0 -Type DWord
    Get-ChildItem 'HKCU:\Control Panel\NotifyIconSettings' -ErrorAction SilentlyContinue |
        Where-Object { (Get-ItemProperty $_.PSPath).ExecutablePath -like '*pokeailday.exe' } |
        ForEach-Object { Set-ItemProperty $_.PSPath -Name IsPromoted -Value 1 -Type DWord }
}
function Read-Save {
    $save = "$env:APPDATA\PokeAIlday\local-v1\game.json"
    if (-not (Test-Path $save)) { return $null }
    Add-Type -AssemblyName System.Security
    $bytes = [IO.File]::ReadAllBytes($save)
    Check 'save is DPAPI sealed (not plain JSON)' ($bytes[0] -ne [byte][char]'{')
    try {
        $plain = [Security.Cryptography.ProtectedData]::Unprotect($bytes, $null, 'CurrentUser')
        Log "INFO save: $([Text.Encoding]::UTF8.GetString($plain))"
        return [Text.Encoding]::UTF8.GetString($plain) | ConvertFrom-Json
    } catch { Log "INFO save unseal failed: $_"; return $null }
}
$WM_APP_TRAY = 0x8002; $WM_LBUTTONUP = 0x202; $WM_RBUTTONUP = 0x205

Log "INFO test process DPI aware: $([W]::IsProcessDPIAware()), screen $([System.Windows.Forms.Screen]::PrimaryScreen.Bounds)"
Log "PokeAIlday Windows functional check $(Get-Date -Format s) on $([Environment]::OSVersion.VersionString), $env:PROCESSOR_ARCHITECTURE, UI $((Get-Culture).Name)"

# Fresh state: no save, no transcripts, no running pet.
PetProcesses | Stop-Process -Force
# Edge's first-run window takes the foreground right after the first sign-in and would swallow the keys.
Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force
Key 0x1B # an open Start menu after a reboot would take the keys too
Remove-Item -Recurse -Force "$env:APPDATA\PokeAIlday", "$env:USERPROFILE\.claude" -ErrorAction SilentlyContinue
Remove-Item Env:POKEAILDAY_STARTER, Env:POKEAILDAY_ASSETS -ErrorAction SilentlyContinue
$transcripts = "$env:USERPROFILE\.claude\projects\vmtest"
$rollouts = "$env:USERPROFILE\.codex\sessions\2026\12\13"
Remove-Item -Recurse -Force "$env:USERPROFILE\.codex" -ErrorAction SilentlyContinue
$sessions = "$env:USERPROFILE\.claude\sessions"
New-Item -ItemType Directory -Force $transcripts, $rollouts, $sessions | Out-Null
$file = Join-Path $transcripts 'session.jsonl'
$rollout = Join-Path $rollouts 'rollout-vm.jsonl'
# Transcript rows as Claude Code and Codex write them: the pet reacts to confirmed turns (macOS rules).
function Stamp { (Get-Date).ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'") }
function Claude-Row([string] $fields) { [IO.File]::AppendAllText($file, '{"timestamp":"' + (Stamp) + '",' + $fields + '}' + "`n") }
function Codex-Row([string] $fields) { [IO.File]::AppendAllText($rollout, '{"timestamp":"' + (Stamp) + '",' + $fields + '}' + "`n") }

# 1. First launch, as on macOS: the small briefcase on the desktop opens the game panel with the Trainer
# Card (boy or girl, name entry), then the briefcase with the three starters.
$started = Get-Date
Start-Process $exe
Wait-Until { [W]::ByClass('PokeAIldayStarterInvite') -ne [IntPtr]::Zero -and [W]::IsWindowVisible([W]::ByClass('PokeAIldayStarterInvite')) } 10000 | Out-Null
$invite = [W]::ByClass('PokeAIldayStarterInvite')
Check 'desktop briefcase appears on first launch' ($invite -ne [IntPtr]::Zero) ("{0:n0} ms" -f ((Get-Date) - $started).TotalMilliseconds)
$ir = Rect $invite
Log "INFO desktop briefcase rect $($ir.L),$($ir.T) - $($ir.R),$($ir.B)"
Shot '01-starter-invitation'
function Click-Invite { [W]::SetCursorPos([int](($ir.L + $ir.R) / 2), [int](($ir.T + $ir.B) / 2)) | Out-Null; [W]::mouse_event(0x2, 0, 0, 0, [IntPtr]::Zero); [W]::mouse_event(0x4, 0, 0, 0, [IntPtr]::Zero) }
Click-Invite
$panel = [IntPtr]::Zero
Wait-Until { ($script:panel = [W]::ByClass('PokeAIldayStarter')) -ne [IntPtr]::Zero -and [W]::IsWindowVisible($script:panel) } 5000 | Out-Null
Check 'clicking it opens the game panel' ($panel -ne [IntPtr]::Zero -and [W]::IsWindowVisible($panel))
Check 'the desktop briefcase hides while the panel is open' (-not [W]::IsWindowVisible($invite))
Check 'the panel has focus' ((Wait-Until { [W]::GetForegroundWindow() -eq $panel } 2000))
Check 'panel answers within 2 s' (Responsive $panel)
$pr = Rect $panel
Log "INFO panel rect $($pr.L),$($pr.T) - $($pr.R),$($pr.B) at DPI $([W]::GetDpiForWindow($panel))"
Shot '01a-trainer-appearance'
# Esc on the first question closes the panel and brings the desktop briefcase back.
Key 0x1B
Check 'Esc closes the panel' (Wait-Until { -not [W]::IsWindowVisible($panel) } 2000)
Check 'the desktop briefcase comes back' (Wait-Until { [W]::IsWindowVisible($invite) } 2000)
Click-Invite
Wait-Until { [W]::IsWindowVisible($panel) -and [W]::GetForegroundWindow() -eq $panel } 3000 | Out-Null
# Boy, yes, then the name entry.
Key 0x0D; Start-Sleep -Milliseconds 300; Shot '01b-confirm-appearance'
Key 0x0D; Start-Sleep -Milliseconds 500; Shot '01c-name-entry'
# R H F E M: 골드 with a Korean keyboard (두벌식), "rhfem" otherwise.
foreach ($vk in 0x52, 0x48, 0x46, 0x45, 0x4D) { Key $vk; Start-Sleep -Milliseconds 80 }
Start-Sleep -Milliseconds 300; Shot '01d-name-typed'
Key 0x0D; Start-Sleep -Milliseconds 800; Shot '01e-confirm-name'
Key 0x0D; Start-Sleep -Milliseconds 800
Shot '01f-briefcase'
Check 'panel answers within 2 s on the briefcase' (Responsive $panel)
# Keyboard: → to Cyndaquil, Enter to preview; a second Enter at once must not choose (0.5 s guard).
Key 0x27; Start-Sleep -Milliseconds 300; Shot '01g-charmander-highlighted'
Key 0x0D; Key 0x0D
Start-Sleep -Milliseconds 200
Check 'a quick second Enter does not choose' ([W]::ByClass('PokeAIldayStarter') -ne [IntPtr]::Zero)
Start-Sleep -Milliseconds 600
Shot '01h-preview'
# → then Enter is "다시 고르기": back to the briefcase.
Key 0x27; Key 0x0D
Start-Sleep -Milliseconds 500
Shot '01i-back-to-choosing'
Check 'choose again keeps the panel open' ([W]::ByClass('PokeAIldayStarter') -ne [IntPtr]::Zero)
# Mouse: click the middle ball (Cyndaquil) inside the panel's content (8, 36), wait for "함께하기", Enter.
# The panel is 532 points wide; its scale is snapped to whole pixels, so read it from the window.
$k = ((Rect $panel).R - (Rect $panel).L) / 532.0
Check 'each DS pixel covers whole screen pixels' ([math]::Abs(2 * $k - [math]::Round(2 * $k)) -lt 0.01) ("scale $k")
$p = New-Object W+POINT; $p.X = [int]((8 + 128 * 2) * $k); $p.Y = [int]((36 + 118 * 2) * $k)
[W]::ClientToScreen($panel, [ref]$p) | Out-Null
[W]::SetCursorPos($p.X, $p.Y) | Out-Null
Start-Sleep -Milliseconds 200
[W]::mouse_event(0x2, 0, 0, 0, [IntPtr]::Zero); [W]::mouse_event(0x4, 0, 0, 0, [IntPtr]::Zero)
Start-Sleep -Milliseconds 800
Shot '01j-preview-ready'
Key 0x0D
$closed = Wait-Until { [W]::ByClass('PokeAIldayStarter') -eq [IntPtr]::Zero } 5000
Check 'choosing closes the panel' $closed

# 2. The pet window: layered, topmost, tool window, no activation.
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
$h = PetWindow
Check 'pet window appears after choosing' ($h -ne [IntPtr]::Zero)
Start-Sleep 1
$ex = [W]::GetWindowLongW($h, -20)
Check 'window is layered, topmost, tool window, no-activate' ((($ex -band 0x80000) -ne 0) -and (($ex -band 0x8) -ne 0) -and (($ex -band 0x80) -ne 0) -and (($ex -band 0x8000000) -ne 0)) ('exstyle 0x{0:X}' -f $ex)
Check 'pet window is visible' ([W]::IsWindowVisible($h))
$r = Rect $h
Log "INFO pet window rect $($r.L),$($r.T) - $($r.R),$($r.B) at DPI $([W]::GetDpiForWindow($h))"
Check 'window answers within 2 s' (Responsive $h)
# The exe is a GUI-subsystem program: no console window may come with it (conhost, or OpenConsole and
# Windows Terminal on Windows 11).
$pet = (PetProcesses)[0]
$children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $($pet.Id)" | ForEach-Object { $_.Name })
Check 'no console window comes with the pet' (($pet.MainWindowHandle -eq $h -or $pet.MainWindowHandle -eq [IntPtr]::Zero) -and $children.Count -eq 0) ("children: $($children -join ', ')")
Usage 'after launch'
Shot '02-pet-on-desktop'

# 3. Tray icon and menu.
Promote-Tray
Wait-Until { $null -ne (TrayButton) } 5000 | Out-Null
$tray = TrayButton
if ($tray) { Log "INFO tray icon at $($tray.X),$($tray.Y) $($tray.Width)x$($tray.Height)" }
Check 'tray icon is present' ($null -ne $tray)
Shot '03a-tray-icon'
if ($tray) {
    [W]::SetCursorPos([int]($tray.X + $tray.Width / 2), [int]($tray.Y + $tray.Height / 2)) | Out-Null
    [W]::mouse_event(0x8, 0, 0, 0, [IntPtr]::Zero); [W]::mouse_event(0x10, 0, 0, 0, [IntPtr]::Zero) # right click
} else {
    [W]::SetCursorPos($r.R, $r.B) | Out-Null
    [W]::PostMessageW($h, $WM_APP_TRAY, [IntPtr]::Zero, [IntPtr]$WM_RBUTTONUP) | Out-Null
}
$menuOpen = Wait-Until { [W]::ByClass('#32768') -ne [IntPtr]::Zero } 3000
Check 'right click opens the tray menu' $menuOpen
Shot '03-tray-menu'
Check 'window answers while the menu is open' (Responsive $h)
Key 0x28; Key 0x28; Key 0x0D # Down, Down, Enter: second item, hide
$hidden = Wait-Until { -not [W]::IsWindowVisible($h) } 3000
Check 'menu "펫 숨기기" hides the pet' $hidden
Shot '04-hidden'
# Clicking outside must close the menu without choosing anything.
[W]::PostMessageW($h, $WM_APP_TRAY, [IntPtr]::Zero, [IntPtr]$WM_RBUTTONUP) | Out-Null
Wait-Until { [W]::ByClass('#32768') -ne [IntPtr]::Zero } 3000 | Out-Null
[W]::SetCursorPos(400, 300) | Out-Null
[W]::mouse_event(0x2, 0, 0, 0, [IntPtr]::Zero); [W]::mouse_event(0x4, 0, 0, 0, [IntPtr]::Zero)
$closed = Wait-Until { [W]::ByClass('#32768') -eq [IntPtr]::Zero } 3000
Check 'clicking outside closes the menu' $closed
if (-not $closed) { Key 0x1B }
Check 'pet stays hidden after the dismissed menu' (-not [W]::IsWindowVisible($h))
# Left click on the tray icon shows it again.
if ($tray) {
    [W]::SetCursorPos([int]($tray.X + $tray.Width / 2), [int]($tray.Y + $tray.Height / 2)) | Out-Null
    [W]::mouse_event(0x2, 0, 0, 0, [IntPtr]::Zero); [W]::mouse_event(0x4, 0, 0, 0, [IntPtr]::Zero)
} else {
    [W]::PostMessageW($h, $WM_APP_TRAY, [IntPtr]::Zero, [IntPtr]$WM_LBUTTONUP) | Out-Null
}
Check 'tray left click shows the pet again' (Wait-Until { [W]::IsWindowVisible($h) } 3000)

# 4. Claude Code and Codex work at once: the pet dances and the lead earns both agents' tokens. It keeps
# dancing while either turn is open and rests as soon as the last one ends.
# The encounter notice these tokens raise is a toast over the screen's lower right, where the pet starts; the
# frames are read off the screen, so the pet waits higher up (SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE).
$start = Rect $h
[W]::SetWindowPos($h, [IntPtr]::Zero, $start.L, 120, 0, 0, 0x15) | Out-Null
Start-Sleep 1
Claude-Row '"type":"user","promptId":"vm","turnOrigin":"human","promptSource":"typed"'
Codex-Row '"type":"event_msg","payload":{"type":"task_started","turn_id":"vm"}'
$rest = (Rect $h).T
$tops = New-Object System.Collections.Generic.HashSet[int]
$looks = New-Object System.Collections.Generic.HashSet[string]
$row = 0
$end = (Get-Date).AddSeconds(8)
$shotTaken = $false
while ((Get-Date) -lt $end) {
    $row++
    Claude-Row ('"type":"assistant","message":{"id":"vm-' + $row + '","usage":{"input_tokens":40000,"output_tokens":10000}}')
    Codex-Row ('"type":"event_msg","payload":{"type":"token_count","turn_id":"vm","info":{"total_token_usage":{"input_tokens":' + (20000 * $row) + ',"output_tokens":' + (5000 * $row) + '},"last_token_usage":{"input_tokens":20000,"output_tokens":5000}}}')
    for ($i = 0; $i -lt 4; $i++) { [void]$tops.Add((Rect $h).T); [void]$looks.Add((Look $h)); Start-Sleep -Milliseconds 50 }
    if (-not $shotTaken -and $looks.Count -gt 2) { Shot '05-dancing'; $shotTaken = $true }
}
Check 'pet dances while tokens arrive' ($looks.Count -gt 2) ("distinct frames: $($looks.Count), rows $row")
Check 'the window stays put while the sprite dances' ($tops.Count -eq 1) ("tops $(($tops | Sort-Object) -join ',') (rest $rest)")
Usage 'while dancing'
Claude-Row '"type":"assistant","message":{"id":"vm-end","stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":1}}'
Start-Sleep 2
$looks.Clear()
for ($i = 0; $i -lt 20; $i++) { [void]$looks.Add((Look $h)); Start-Sleep -Milliseconds 50 }
Check 'Codex still working keeps the dance after Claude ends its turn' ($looks.Count -gt 2) ("distinct frames: $($looks.Count)")
Codex-Row '"type":"event_msg","payload":{"type":"task_complete","turn_id":"vm"}'
Start-Sleep 2
$after = New-Object System.Collections.Generic.HashSet[int]
$still = New-Object System.Collections.Generic.HashSet[string]
for ($i = 0; $i -lt 20; $i++) { [void]$after.Add((Rect $h).T); [void]$still.Add((Look $h)); Start-Sleep -Milliseconds 50 }
Check 'dance stops as soon as the last turn ends' ($still.Count -eq 1 -and $after.Count -eq 1) ("frames $($still.Count), tops $(($after) -join ',')")
Check 'pet is back on its ground line' (($after | Select-Object -First 1) -eq $rest) ("now $(($after | Select-Object -First 1)), rest $rest")
$p = PetProcesses | Select-Object -First 1
$cpu0 = $p.TotalProcessorTime.TotalMilliseconds; Start-Sleep 10; $p.Refresh()
$idle = ($p.TotalProcessorTime.TotalMilliseconds - $cpu0) / 100
Check 'idle CPU under 0.5% of a core' ($idle -lt 0.5) ("{0:n3}%" -f $idle)
Usage 'idle after dance'

# 4b. Claude Code's status file marks a permission prompt: the pet rests though the tool call is open, and dances
# again once it is approved. A Bash call moved to the background keeps it dancing after the turn ends, while the
# command's process (a child of the session's process, here this shell) runs; its exit rests the pet at once.
function Frames { $set = New-Object System.Collections.Generic.HashSet[string]; for ($i = 0; $i -lt 20; $i++) { [void]$set.Add((Look $h)); Start-Sleep -Milliseconds 50 }; $set.Count }
$status = Join-Path $sessions "$PID.json"
Claude-Row '"type":"user","promptId":"vm2","turnOrigin":"human","promptSource":"typed"'
Claude-Row '"type":"assistant","message":{"id":"vm2-a","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"make"}}],"usage":{"input_tokens":10,"output_tokens":20}}'
Start-Sleep 2
Check 'an open tool call dances' ((Frames) -gt 2)
[IO.File]::WriteAllText($status, '{"pid":' + $PID + ',"sessionId":"session","status":"waiting","waitingFor":"approve Bash"}')
Start-Sleep 2
Check 'a permission prompt rests the pet' ((Frames) -eq 1)
[IO.File]::WriteAllText($status, '{"pid":' + $PID + ',"sessionId":"session","status":"busy"}')
Start-Sleep 2
Check 'the approved call dances again' ((Frames) -gt 2)
Claude-Row '"type":"user","toolUseResult":{"stdout":"ok"},"sourceToolAssistantUUID":"u","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}'
Claude-Row '"type":"assistant","message":{"id":"vm2-b","stop_reason":"tool_use","content":[{"type":"tool_use","id":"bg","name":"Bash","input":{"command":"ping -n 60 127.0.0.1","run_in_background":true}}],"usage":{"input_tokens":10,"output_tokens":20}}'
# The command holds its output file open; a decoy started at the same moment does not, so it does not count.
$command = Start-Process cmd -ArgumentList '/c', 'ping -n 60 127.0.0.1 > C:\pet\vmbg.output' -WindowStyle Hidden -PassThru
$decoy = Start-Process ping -ArgumentList '-n', '60', '127.0.0.1' -WindowStyle Hidden -PassThru
Claude-Row '"type":"user","promptId":"vm2","toolUseResult":{"stdout":"","backgroundTaskId":"vmbg"},"sourceToolAssistantUUID":"u","message":{"content":[{"type":"tool_result","tool_use_id":"bg","content":"Command running in background with ID: vmbg. Output is being written to: C:\\pet\\vmbg.output. You will be notified when it completes."}]}'
Claude-Row '"type":"assistant","message":{"id":"vm2-c","stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":1}}'
Claude-Row '"type":"system","subtype":"turn_duration"'
Start-Sleep 3
Check 'a background command dances after the turn ends' ((Frames) -gt 2)
& taskkill /T /F /PID $command.Id | Out-Null
Start-Sleep 2
Check 'the command ending rests the pet, though a process without its output runs' ((Frames) -eq 1)
$decoy | Stop-Process -Force -ErrorAction SilentlyContinue
Remove-Item $status, 'C:\pet\vmbg.output' -ErrorAction SilentlyContinue

# 4c. Claude Desktop in front and in use dances the pet (a window of a process named Claude.exe stands in).
Copy-Item "$PSHOME\powershell.exe" 'C:\pet\Claude.exe' -Force
$desktop = Start-Process 'C:\pet\Claude.exe' -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile', '-Command',
    'Add-Type -A System.Windows.Forms; $f = New-Object Windows.Forms.Form; $f.Text = ''Claude''; $f.TopMost = $true; $f.Add_Shown({ $f.Activate() }); [void]$f.ShowDialog()'
Start-Sleep 4
[W]::mouse_event(0x1, 1, 0, 0, [IntPtr]::Zero)
Start-Sleep 3
Check 'Claude Desktop in front dances the pet' ((Frames) -gt 2)
$desktop | Stop-Process -Force
Start-Sleep 2
Check 'Claude Desktop closed rests the pet' ((Frames) -eq 1)
Remove-Item 'C:\pet\Claude.exe' -ErrorAction SilentlyContinue

# 5. Drag the pet, then check the save keeps the position. It goes back to where it started first: the drag
# moves it up 160 px.
[W]::SetWindowPos($h, [IntPtr]::Zero, $start.L, $start.T, 0, 0, 0x15) | Out-Null
Start-Sleep 1
$r = Rect $h
$at = PetPoint $h
$cx = $at.X; $cy = $at.Y
[W]::SetCursorPos($cx, $cy) | Out-Null
[W]::mouse_event(0x2, 0, 0, 0, [IntPtr]::Zero)
for ($i = 1; $i -le 20; $i++) { [W]::SetCursorPos($cx - 15 * $i, $cy - 8 * $i) | Out-Null; Start-Sleep -Milliseconds 30 }
[W]::mouse_event(0x4, 0, 0, 0, [IntPtr]::Zero)
Start-Sleep -Milliseconds 500
$moved = Rect $h
Check 'dragging moves the pet' ((($r.L - $moved.L) -ge 250) -and (($r.T - $moved.T) -ge 130)) ("from $($r.L),$($r.T) to $($moved.L),$($moved.T)")
Shot '06-dragged'

# 6. A second launch shows the running pet instead of starting another one.
Start-Process $exe
Start-Sleep 2
Check 'second launch keeps a single pet' ((PetProcesses).Count -eq 1) ("processes: $((PetProcesses).Count)")

# 7. --quit saves and exits.
$proc = PetProcesses | Select-Object -First 1
Start-Process $exe -ArgumentList '--quit'
Check '--quit exits within 10 s' ($proc.WaitForExit(10000))
$save = "$env:APPDATA\PokeAIlday\local-v1\game.json"
Check 'save file exists' (Test-Path $save)
$game = Read-Save
Check 'save holds Cyndaquil' ($game -and $game.pet.species -eq 'Cyndaquil')
Check 'save holds the Trainer Card' ($game -and $game.trainer.name -in @("$([char]0xACE8)$([char]0xB4DC)", 'rhfem') -and $game.trainer.appearance -eq 'male' -and $game.trainer.id.Length -eq 36) ("name $($game.trainer.name), $($game.trainer.appearance)")
Check 'tokens raised the level above 5' ($game -and $game.pet.level -gt 5) ("level $($game.pet.level), xp $($game.pet.experience)")
Check 'save keeps the dragged position' ($game -and $game.window_x -eq $moved.L -and $game.window_y -eq $moved.T) ("saved $($game.window_x),$($game.window_y)")

# 8. Relaunch: no briefcase, same place, same level.
Start-Process $exe
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
$h = PetWindow
Start-Sleep 1
Check 'relaunch skips the starter briefcase' ([W]::ByClass('PokeAIldayStarterInvite') -eq [IntPtr]::Zero)
$again = Rect $h
Check 'relaunch restores the position' ($again.L -eq $moved.L -and $again.T -eq $moved.T) ("now $($again.L),$($again.T)")
Shot '07-relaunched'

# 9. Explorer restart: the tray icon comes back.
Stop-Process -Name explorer -Force
Start-Sleep 2
if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer }
Promote-Tray
# Since the taskbar search box (2026-12-13) the restarted search host leaves an invisible window over the desktop
# that takes every click; it starts again when search is opened.
Start-Sleep 3
Get-Process SearchHost -ErrorAction SilentlyContinue | Stop-Process -Force
# Explorer can take a while to bring the taskbar back on a busy machine.
Wait-Until { [W]::ByClass('Shell_TrayWnd') -ne [IntPtr]::Zero } 60000 | Out-Null
$back = Wait-Until { $null -ne (TrayButton) } 60000
Check 'tray icon returns after Explorer restarts' $back
Check 'window answers after Explorer restart' (Responsive $h)
Shot '08-after-explorer-restart'

# 10. The pet's right-click menu (macOS items, Ctrl shortcuts): "크게" grows the pet around its centre,
# "펫 고정" is saved.
function Pet-Menu {
    $at = PetPoint $h
    [W]::SetCursorPos($at.X, $at.Y) | Out-Null
    [W]::mouse_event(0x8, 0, 0, 0, [IntPtr]::Zero); [W]::mouse_event(0x10, 0, 0, 0, [IntPtr]::Zero)
    $shown = Wait-Until { [W]::ByClass('#32768') -ne [IntPtr]::Zero } 3000
    if (-not $shown) {
        # Right after Explorer restarts the first right click can be lost; try once more.
        [W]::mouse_event(0x8, 0, 0, 0, [IntPtr]::Zero); [W]::mouse_event(0x10, 0, 0, 0, [IntPtr]::Zero)
        $shown = Wait-Until { [W]::ByClass('#32768') -ne [IntPtr]::Zero } 3000
    }
    # The menu takes keys a moment after its window appears; an earlier ↓ was lost once (2026-12-13).
    Start-Sleep -Milliseconds 200
    $shown
}
$before = Rect $h
Check 'right click on the pet opens its menu' (Pet-Menu)
Shot '09-pet-menu'
# Down five times skips the separator to "크게".
foreach ($i in 1..5) { Key 0x28 }; Key 0x0D
Start-Sleep -Milliseconds 500
$after = Rect $h
Check '"크게" grows the pet' (($after.R - $after.L) -gt ($before.R - $before.L)) ("width $($before.R - $before.L) -> $($after.R - $after.L)")
$centre = { param($x) (($x.L + $x.R) / 2) }
Check '"크게" keeps the centre' ([math]::Abs((& $centre $after) - (& $centre $before)) -le 1)
Shot '10-pet-larger'
Pet-Menu | Out-Null
$high = Rect $h
Key 0x28; Key 0x0D # "펫 고정" off
# Unpinned, the pet drops onto the floor above the taskbar (macOS `allowsWalking`) and its timer stops there.
$wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
Check 'an unpinned pet drops onto the floor' (Wait-Until { (Rect $h).B -ge $wa.Bottom - 4 } 5000) ("bottom $($high.B) -> $((Rect $h).B), floor $($wa.Bottom)")
$p = PetProcesses | Select-Object -First 1
$cpu0 = $p.TotalProcessorTime.TotalMilliseconds; Start-Sleep 3; $p.Refresh()
Check 'a landed pet stops stepping' ((($p.TotalProcessorTime.TotalMilliseconds - $cpu0) / 30) -lt 0.5) ("{0:n3}%" -f (($p.TotalProcessorTime.TotalMilliseconds - $cpu0) / 30))
# "미니 펫" shows the smaller menu icon; "이름 표시" off drops the name from under it.
$big = Rect $h
Pet-Menu | Out-Null
Key 0x28; Key 0x28; Key 0x0D
Start-Sleep -Milliseconds 500
$mini = Rect $h
Check '"미니 펫" makes the pet smaller' ((($mini.R - $mini.L) -lt ($big.R - $big.L)) -or (($mini.B - $mini.T) -lt ($big.B - $big.T))) ("$($big.R - $big.L)x$($big.B - $big.T) -> $($mini.R - $mini.L)x$($mini.B - $mini.T)")
Shot '11-mini-pet'
$named = Look $h
Pet-Menu | Out-Null
foreach ($i in 1..3) { Key 0x28 }; Key 0x0D
Start-Sleep -Milliseconds 500
$nameless = Rect $h
# `PetSurfaceMetrics`: the surface keeps its size; the plate under the feet changes inside it.
Check '"이름 표시" off redraws the plate in the same surface' ((($nameless.B - $nameless.T) -eq ($mini.B - $mini.T)) -and ((Look $h) -ne $named)) ("height $($mini.B - $mini.T) -> $($nameless.B - $nameless.T)")
Check 'the feet stay on the floor when the plate changes' ($nameless.B -ge $wa.Bottom - 4) ("bottom $($nameless.B), floor $($wa.Bottom)")
Shot '12-no-name'
# 11. A click on the pet (no drag) opens the game panel on the main menu beside it; Esc closes it, and a
# second click on the pet closes an open panel.
function Panel-Shown { $p = [W]::ByClass('PokeAIldayPanel'); ($p -ne [IntPtr]::Zero) -and [W]::IsWindowVisible($p) }
function Click-Pet {
    $r = Rect $h
    $at = PetPoint $h
    [W]::SetCursorPos($at.X, $at.Y) | Out-Null
    Start-Sleep -Milliseconds 100
    [W]::mouse_event(0x2, 0, 0, 0, [IntPtr]::Zero); [W]::mouse_event(0x4, 0, 0, 0, [IntPtr]::Zero)
}
$still = Rect $h
Click-Pet
Check 'clicking the pet opens the game panel' (Wait-Until { Panel-Shown } 5000)
Check 'a click does not move the pet' ((Rect $h).L -eq $still.L -and (Rect $h).T -eq $still.T)
$gp = [W]::ByClass('PokeAIldayPanel')
$pr = Rect $gp; $pet = Rect $h
Check 'the panel opens beside the pet' (($pr.L -ge $pet.R) -or ($pr.R -le $pet.L)) ("pet $($pet.L)-$($pet.R), panel $($pr.L)-$($pr.R)")
$pk = ($pr.R - $pr.L) / 532.0
Check 'the game panel uses whole screen pixels' ([math]::Abs(2 * $pk - [math]::Round(2 * $pk)) -lt 0.01) ("scale $pk")
Check 'the game panel answers' (Responsive $gp)
Shot '13-main-menu'
Key 0x28; Key 0x27
Shot '14-main-menu-cursor'
# 12. Enter on 포켓몬 opens the party, Enter on the lead its menu; Esc backs out one step at a time.
# The tokens above raised the lead past level 7, so Ember waits (`MoveLearningPanel` over the party): ▼, 예,
# the receipt; a second waiting move is put off with Esc.
$waiting = @((Read-Save).party[0].pending_moves)
Key 0x26; Key 0x25; Key 0x0D
if ($waiting.Count -gt 0) {
    Shot '15a-learn-invitation'
    Check 'the move learning panel answers' (Responsive $gp)
    Key 0x0D
    Shot '15b-learn-offer'
    Key 0x26; Key 0x0D
    Shot '15c-learn-receipt'
    Key 0x0D
    if ($waiting.Count -gt 1) { Key 0x1B }
}
Shot '15-party'
Check 'the party answers' (Responsive $gp)
Key 0x0D
Shot '16-party-menu'
# 13. 능력 보기 opens the summary; ← → turn its three pages; Esc returns to the party.
Key 0x0D
Shot '17-summary-info'
Check 'the summary answers' (Responsive $gp)
Key 0x27
Shot '18-summary-stats'
Key 0x27
Shot '19-summary-moves'
Key 0x1B
Start-Sleep -Milliseconds 300
Check 'Esc in the summary returns to the party' (Panel-Shown)
Key 0x1B
Start-Sleep -Milliseconds 300
Check 'Esc in the party returns to the main menu' (Panel-Shown)
# 14. ↓ ↓ → reaches 트레이너 카드; Enter flips the card, ↓ Enter opens the badge case; Esc returns to the menu.
Key 0x28; Key 0x28; Key 0x27; Key 0x0D
Shot '20-card-front'
Check 'the trainer card answers' (Responsive $gp)
Key 0x0D
Start-Sleep -Milliseconds 600
Shot '21-card-back'
Key 0x28; Key 0x0D
Shot '22-card-badges'
Key 0x1B
Start-Sleep -Milliseconds 300
Check 'Esc on the card returns to the main menu' (Panel-Shown)
# 14b. ↑ ← reaches 가방; Enter on the first potion opens its menu, Esc closes it, Tab turns to the ball pocket.
Key 0x26; Key 0x25; Key 0x0D
Shot '22a-bag-medicine'
Check 'the bag answers' (Responsive $gp)
Key 0x0D
Shot '22b-bag-item-menu'
Key 0x1B; Key 0x09
Shot '22c-bag-balls'
# 14c. Tab round to the medicine pocket; 사용한다 on the potion opens the party (full HP: nothing to pick),
# the Ether opens the move list; Esc steps back to the bag.
Key 0x09; Key 0x09; Key 0x09; Key 0x09
Key 0x0D; Key 0x0D
Shot '22d-recover-party'
Check 'the recovery screen answers' (Responsive $gp)
Key 0x1B
Key 0x27; Key 0x0D; Key 0x0D; Key 0x0D
Shot '22e-recover-moves'
Key 0x1B; Key 0x1B
Start-Sleep -Milliseconds 300
Check 'Esc in the recovery screen returns to the bag' (Panel-Shown)
# 14d. 건네준다 on the potion gives it to the lead; the party's 도구 → 맡다 takes it back.
Key 0x25; Key 0x0D; Key 0x28; Key 0x0D
Shot '22f-held-party'
Key 0x0D
Shot '22g-held-given'
Check 'giving an item answers' (Responsive $gp)
Key 0x0D; Key 0x1B
Start-Sleep -Milliseconds 300
Key 0x26; Key 0x0D; Key 0x0D; Key 0x28; Key 0x0D
Shot '22h-party-item-menu'
Key 0x28; Key 0x0D
Shot '22i-party-taken'
Key 0x1B; Key 0x1B
Start-Sleep -Milliseconds 300
Check 'Esc in the party returns to the main menu after 맡다' (Panel-Shown)
# Back on 가방: 이동 puts the potion after the ether, then 버린다 opens the count and 아니요 keeps it.
Key 0x28; Key 0x0D
Key 0x0D; Key 0x27; Key 0x28; Key 0x0D
Shot '22j-bag-move'
Key 0x27; Key 0x0D
Shot '22k-bag-moved'
Check 'moving an item answers' (Responsive $gp)
Key 0x0D; Key 0x27; Key 0x0D
Shot '22l-bag-toss'
Key 0x0D; Key 0x28
Shot '22m-bag-toss-confirm'
Key 0x0D
Check 'tossing an item answers' (Responsive $gp)
Key 0x1B
Start-Sleep -Milliseconds 300
Check 'Esc in the bag returns to the main menu' (Panel-Shown)
# 14e. ↑ → reaches 배틀: the waiting meadow animates while shown; Esc returns to the menu.
Key 0x26; Key 0x27; Key 0x0D
Start-Sleep -Milliseconds 500
Shot '22n-field-wait'
Check 'the waiting meadow answers' (Responsive $gp)
$p = PetProcesses | Select-Object -First 1
$cpu0 = $p.TotalProcessorTime.TotalMilliseconds; Start-Sleep 3; $p.Refresh()
Log ("INFO waiting meadow CPU {0:n3}% of a core" -f (($p.TotalProcessorTime.TotalMilliseconds - $cpu0) / 30))
# 14f. The tokens above bring a wild Pokémon, so the meadow asks: 배틀하기 opens both screens, the start pages
# play on their own, 싸운다 shows the moves, Esc steps back, 도망 ends it and returns to the menu.
$h0 = (Rect $gp).B - (Rect $gp).T
Key 0x0D
# `HGSSWildEncounterTransition` covers the meadow for 52 frames at 30 Hz first.
Start-Sleep -Milliseconds 700
Shot '22n2-battle-transition'
Start-Sleep -Milliseconds 1800
Shot '22o-battle-start'
# Both screens are taller than wide (532 x 816 unscaled); the scale may drop to fit the work area.
$br = Rect $gp
Check 'the battle takes both screens' ((($br.B - $br.T) / ($br.R - $br.L)) -gt 1.3) ("$($br.R - $br.L) x $($br.B - $br.T), was height $h0")
Check 'the battle answers' (Responsive $gp)
# `BattleEntranceTimeline` (about 5.4 s): the platforms slide in, the announcement, "가랏!" and the throw.
Start-Sleep -Milliseconds 1500
Shot '22o2-battle-entrance'
Start-Sleep 5
Shot '22p-battle-commands'
Key 0x0D
Start-Sleep -Milliseconds 300
Shot '22q-battle-moves'
# 포켓몬 opens the party picker over the lower screen; Esc returns to the commands.
Key 0x1B; Key 0x28; Key 0x27; Key 0x0D
Start-Sleep -Milliseconds 300
Shot '22r-battle-party'
Check 'the battle party answers' (Responsive $gp)
Key 0x1B; Key 0x25; Key 0x0D
Start-Sleep -Milliseconds 300
Shot '22s-battle-run'
Key 0x0D
Start-Sleep -Milliseconds 500
Check 'running ends the battle on the main menu' ((Panel-Shown) -and (((Rect $gp).B - (Rect $gp).T) -eq $h0))
Key 0x1B
Check 'Esc closes the game panel' (Wait-Until { -not (Panel-Shown) } 3000)
Click-Pet
Wait-Until { Panel-Shown } 5000 | Out-Null
Start-Sleep -Milliseconds 300
Click-Pet
Check 'a second click on the pet closes it' (Wait-Until { -not (Panel-Shown) } 3000)
# 15. While an agent works, the unpinned pet walks along the floor, turning to face its way.
$x0 = (Rect $h).L
Claude-Row '"type":"user","promptId":"vm-walk","turnOrigin":"human","promptSource":"typed"'
Claude-Row '"type":"assistant","message":{"id":"vm-walk","usage":{"input_tokens":400,"output_tokens":100}}'
Check 'a working pet walks' (Wait-Until { (Rect $h).L -ne $x0 } 4000) ("x $x0 -> $((Rect $h).L)")
Check 'a walking pet stays on the floor' ((Rect $h).B -ge $wa.Bottom - 40)
Shot '23-walking'
$p = PetProcesses | Select-Object -First 1
$cpu0 = $p.TotalProcessorTime.TotalMilliseconds; Start-Sleep 5; $p.Refresh()
Log ("INFO walking CPU {0:n3}% of a core" -f (($p.TotalProcessorTime.TotalMilliseconds - $cpu0) / 50))
Check 'the pet answers while walking' (Responsive $h)
Claude-Row '"type":"assistant","message":{"id":"vm-walk-end","stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":1}}'
Usage 'end'
$proc = PetProcesses | Select-Object -First 1
Start-Process $exe -ArgumentList '--quit'
$proc.WaitForExit(10000) | Out-Null
$game = Read-Save
Check 'save has the party lead' ($game -and @($game.party).Count -eq 1 -and $game.party[0].hp -gt 0 -and $game.pet.experience -ge 500) ("party $(@($game.party).Count), hp $($game.party[0].hp), experience $($game.pet.experience)")
Check 'the first waiting move was learned' ($game -and ($waiting.Count -eq 0 -or @($game.party[0].moves.id) -contains $waiting[0])) ("waiting $($waiting -join ','), moves $(@($game.party[0].moves.id) -join ','), still waiting $(@($game.party[0].pending_moves) -join ',')")
Check 'save keeps the menu choices' ($game -and $game.display.pinned -eq $false -and $game.display.scale_quarters -gt 3 -and $game.display.mini -eq $true -and $game.display.shows_name -eq $false) ("pinned $($game.display.pinned), scale $($game.display.scale_quarters)/4")
# 16. A capture leaves "...에게 이름을 붙이겠습니까?" in the save: 배틀 asks it on both screens, 예 fades to the
# naming, two typed keys and Enter store the nickname and settle the offer, and the meadow follows.
$savePath = "$env:APPDATA\PokeAIlday\local-v1\game.json"
$plain = [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($savePath), $null, 'CurrentUser'))
$lead = ($plain | ConvertFrom-Json).party[0].id
$plain = $plain.Replace('"encounter":{', '"encounter":{"nickname_offer":"' + $lead + '",')
[IO.File]::WriteAllBytes($savePath, [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($plain), $null, 'CurrentUser'))
Start-Process $exe
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
$h = PetWindow
Start-Sleep 1
Click-Pet
Wait-Until { Panel-Shown } 5000 | Out-Null
$gp = [W]::ByClass('PokeAIldayPanel')
Start-Sleep -Milliseconds 300
Key 0x27; Key 0x0D
Start-Sleep -Milliseconds 800
Shot '24a-nickname-question'
$nr = Rect $gp
Check 'the nickname question takes both screens' ((($nr.B - $nr.T) / ($nr.R - $nr.L)) -gt 1.3) ("$($nr.R - $nr.L) x $($nr.B - $nr.T)")
Check 'the nickname question answers' (Responsive $gp)
Key 0x0D
Start-Sleep -Milliseconds 800
Key 0x52; Key 0x4B
Start-Sleep -Milliseconds 300
Shot '24b-nickname-naming'
Key 0x0D
Start-Sleep -Milliseconds 800
Shot '24c-nickname-done'
Check 'the naming answers' (Responsive $gp)
$proc = PetProcesses | Select-Object -First 1
Start-Process $exe -ArgumentList '--quit'
$proc.WaitForExit(10000) | Out-Null
$game = Read-Save
Check 'the nickname is stored and the offer settled' ($game -and $game.party[0].nickname -and -not $game.encounter.nickname_offer) ("nickname $($game.party[0].nickname), offer $($game.encounter.nickname_offer)")

# 17. A lead waiting to evolve gets `HGSSEvolutionScreen` over the main menu: Enter starts it after the opening,
# the species changes at the congratulations frame, and the pet picture follows.
$targets = @{ Chikorita = 'Bayleef'; Cyndaquil = 'Quilava'; Totodile = 'Croconaw' }
$target = $targets[$game.pet.species]
$plain = [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($savePath), $null, 'CurrentUser'))
$plain = $plain.Replace('"party":[{', '"party":[{"pending_evolution":"' + $target + '",')
[IO.File]::WriteAllBytes($savePath, [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($plain), $null, 'CurrentUser'))
Start-Process $exe
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
$h = PetWindow
Start-Sleep 1
Click-Pet
Wait-Until { Panel-Shown } 5000 | Out-Null
$gp = [W]::ByClass('PokeAIldayPanel')
Start-Sleep 3
Shot '25a-evolution-opening'
Check 'the evolution scene answers' (Responsive $gp)
Key 0x0D
Start-Sleep 4
Shot '25b-evolution-swirl'
# The whole scene (whiten, alternation, reveal, the congratulations) takes about 12 s at 30 Hz.
Start-Sleep 12
Shot '25c-evolution-done'
Check 'the evolution scene answers at its end' (Responsive $gp)
Key 0x0D
Start-Sleep 1
Shot '25d-evolution-after'
Key 0x1B; Key 0x1B
Start-Sleep 1
Shot '25e-pet-evolved'
Check 'the pet answers after the evolution' (Responsive (PetWindow))
$proc = PetProcesses | Select-Object -First 1
Start-Process $exe -ArgumentList '--quit'
$proc.WaitForExit(10000) | Out-Null
$game = Read-Save
Check 'the lead evolved in the save' ($game -and $game.pet.species -eq $target -and -not $game.party[0].pending_evolution) ("species $($game.pet.species), target $target")

# 18. A Heart Scale in the bag: ↓ 가방, Tab ×4 to the items pocket, 사용한다 opens `MoveRelearnerPanel` on both
# screens; Enter on the lead lists its moves, Enter opens the learn panel, Enter and ↑ 예 remember the first one.
$movesBefore = @($game.party[0].moves).Count
$plain = [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($savePath), $null, 'CurrentUser'))
# The lead knows every move of its level: forget the first, so there is one to remember.
$plain = ([regex]'("party":\[\{.*?"moves":\[)\{[^{}]*\},').Replace($plain, '$1', 1)
# A move still waiting from step 14 (the level the battles reached varies) would ask first and shift the keys.
$plain = [regex]::Replace($plain, '"pending_moves":\[[^\]]*\]', '"pending_moves":[]')
$plain = [regex]::Replace($plain, '"stacks":\{(.)', { param($m) '"stacks":{"heartScale":1' + $(if ($m.Groups[1].Value -eq '}') { '}' } else { ',' + $m.Groups[1].Value }) })
[IO.File]::WriteAllBytes($savePath, [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($plain), $null, 'CurrentUser'))
Start-Process $exe
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
$h = PetWindow
Start-Sleep 1
Click-Pet
Wait-Until { Panel-Shown } 5000 | Out-Null
$gp = [W]::ByClass('PokeAIldayPanel')
Start-Sleep -Milliseconds 500
Key 0x28; Key 0x0D
Start-Sleep -Milliseconds 300
Key 0x09; Key 0x09; Key 0x09; Key 0x09
Shot '26a-bag-heart-scale'
Key 0x0D; Key 0x0D
Start-Sleep -Milliseconds 500
Shot '26b-relearner-party'
$rr = Rect $gp
Check 'the relearner takes both screens' ((($rr.B - $rr.T) / ($rr.R - $rr.L)) -gt 1.3) ("$($rr.R - $rr.L) x $($rr.B - $rr.T)")
Check 'the relearner answers' (Responsive $gp)
Key 0x0D
Start-Sleep -Milliseconds 300
Shot '26c-relearner-moves'
Key 0x0D
Start-Sleep -Milliseconds 300
Shot '26d-relearner-learn'
Key 0x0D
Start-Sleep -Milliseconds 300
Shot '26e-relearner-learn-next'
# The offer's cursor starts on 아니요, as on macOS (`MoveLearningFlow`): ↑ picks 예.
Key 0x26; Key 0x0D
Start-Sleep -Milliseconds 300
Shot '26f-relearner-receipt'
Check 'the relearner answers after remembering' (Responsive $gp)
$proc = PetProcesses | Select-Object -First 1
Start-Process $exe -ArgumentList '--quit'
$proc.WaitForExit(10000) | Out-Null
$game = Read-Save
$scales = $game.inventory.stacks.heartScale
Check 'remembering a move takes the Heart Scale' ($game -and -not $scales -and @($game.party[0].moves).Count -ge $movesBefore) ("scales $scales, moves $(@($game.party[0].moves).id -join ',') (before $movesBefore)")

# 19. A second member (a copy of the lead grown as Bulbasaur): 포켓몬 → → its menu shows 대표 펫으로, which makes it
# the lead and the pet; then 순서 바꾸기 on the new lead and Enter on slot 2 puts them back, and 이름 바꾸기 opens the
# one-screen naming over the party.
$plain = [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($savePath), $null, 'CurrentUser'))
$parsed = $plain | ConvertFrom-Json
$lead = $parsed.party[0].id
$leadSpecies = $parsed.pet.species
$second = $parsed.party[0] | ConvertTo-Json -Depth 20 | ConvertFrom-Json
$secondId = [guid]::NewGuid().ToString().ToUpper()
$second.id = $secondId
$second.nickname = $null
$growth = $parsed.pet | ConvertTo-Json -Depth 20 | ConvertFrom-Json
$growth.species = 'Bulbasaur'
$second | Add-Member -NotePropertyName growth -NotePropertyValue $growth -Force
$start = $plain.IndexOf('"party":[') + 9
$depth = 0; $end = -1
for ($j = $start; $j -lt $plain.Length; $j++) {
    $c = $plain[$j]
    if ($c -eq '{' -or $c -eq '[') { $depth++ }
    elseif ($c -eq '}' -or $c -eq ']') { $depth--; if ($depth -lt 0) { $end = $j; break } }
}
$plain = $plain.Insert($end, ',' + ($second | ConvertTo-Json -Depth 20 -Compress))
[IO.File]::WriteAllBytes($savePath, [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($plain), $null, 'CurrentUser'))
Start-Process $exe
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
$h = PetWindow
Start-Sleep 1
Click-Pet
Wait-Until { Panel-Shown } 5000 | Out-Null
$gp = [W]::ByClass('PokeAIldayPanel')
Start-Sleep -Milliseconds 500
Key 0x0D
Start-Sleep -Milliseconds 300
Key 0x27; Key 0x0D
Start-Sleep -Milliseconds 300
Shot '27a-party-menu-lead'
Key 0x28; Key 0x0D
Start-Sleep 2
Shot '27b-party-new-lead'
Check 'the party answers after 대표 펫으로' (Responsive $gp)
Key 0x1B; Key 0x1B
Start-Sleep 1
$proc = PetProcesses | Select-Object -First 1
Start-Process $exe -ArgumentList '--quit'
$proc.WaitForExit(10000) | Out-Null
$game = Read-Save
Check '대표 펫으로 moves the member to the first slot and the pet' ($game -and $game.party[0].id -eq $secondId -and $game.pet.species -eq 'Bulbasaur' -and $game.party[1].growth.species -eq $leadSpecies) ("first $($game.party[0].id), pet $($game.pet.species), second grows as $($game.party[1].growth.species)")
Start-Process $exe
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
$h = PetWindow
Start-Sleep 1
Shot '27c-pet-bulbasaur'
Click-Pet
Wait-Until { Panel-Shown } 5000 | Out-Null
$gp = [W]::ByClass('PokeAIldayPanel')
Start-Sleep -Milliseconds 500
Key 0x0D
Start-Sleep -Milliseconds 300
# The lead's menu: 능력 보기, 도구, 순서 바꾸기.
Key 0x0D; Key 0x28; Key 0x28; Key 0x0D
Start-Sleep -Milliseconds 300
Shot '27d-party-swap-source'
Key 0x27; Key 0x0D
Start-Sleep 1
Shot '27e-party-swapped'
# The cursor follows the Pokémon picked last, the first lead now back in slot 1: 이름 바꾸기 is its fourth entry.
Key 0x0D; Key 0x28; Key 0x28; Key 0x28; Key 0x0D
Start-Sleep 1
Shot '27f-party-rename'
$rn = Rect $gp
Check 'the rename takes one screen' ((($rn.B - $rn.T) / ($rn.R - $rn.L)) -lt 1.0) ("$($rn.R - $rn.L) x $($rn.B - $rn.T)")
Key 0x5A
Start-Sleep -Milliseconds 300
Key 0x0D
Start-Sleep 1
Shot '27g-party-renamed'
Check 'the party answers after the rename' (Responsive $gp)
Key 0x1B; Key 0x1B
Start-Sleep 1
$nameBefore = $parsed.party[0].nickname
$proc = PetProcesses | Select-Object -First 1
Start-Process $exe -ArgumentList '--quit'
$proc.WaitForExit(10000) | Out-Null
$game = Read-Save
Check '순서 바꾸기 puts the first lead back' ($game -and $game.party[0].id -eq $lead -and $game.pet.species -eq $leadSpecies -and $game.party[1].growth.species -eq 'Bulbasaur') ("first $($game.party[0].id), pet $($game.pet.species)")
Check '이름 바꾸기 stores the new name' ($game -and $game.party[0].nickname -and $game.party[0].nickname -ne $nameBefore) ("$nameBefore -> $($game.party[0].nickname)")

# 20. TM35 in the bag: Tab ×2 to the TM pocket, 사용한다 walks the three boot pages (예 on the last) and opens the
# party with 배울 수 있다!/배울 수 없다!; the lead knows four moves, so the learn panel replaces its first one.
$plain = [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($savePath), $null, 'CurrentUser'))
$plain = [regex]::Replace($plain, '"stacks":\{(.)', { param($m) '"stacks":{"tm35":1' + $(if ($m.Groups[1].Value -eq '}') { '}' } else { ',' + $m.Groups[1].Value }) })
[IO.File]::WriteAllBytes($savePath, [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($plain), $null, 'CurrentUser'))
Start-Process $exe
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
$h = PetWindow
Start-Sleep 1
Click-Pet
Wait-Until { Panel-Shown } 5000 | Out-Null
$gp = [W]::ByClass('PokeAIldayPanel')
Start-Sleep -Milliseconds 500
Key 0x28; Key 0x0D
Start-Sleep -Milliseconds 300
Key 0x09; Key 0x09
Key 0x0D; Key 0x0D
Start-Sleep -Milliseconds 300
Shot '28a-machine-boot'
Key 0x0D; Key 0x0D
Start-Sleep -Milliseconds 300
Shot '28b-machine-ask'
Key 0x0D
Start-Sleep -Milliseconds 500
Shot '28c-machine-party'
Check 'the TM party answers' (Responsive $gp)
# Enter picks the lead; then invitation, capacity, 예, the first slot, 예 to forget it.
Key 0x0D; Start-Sleep -Milliseconds 300
Key 0x0D; Start-Sleep -Milliseconds 300
Key 0x0D; Start-Sleep -Milliseconds 300
Key 0x26; Key 0x0D; Start-Sleep -Milliseconds 300
Shot '28d-machine-replace'
Key 0x0D; Start-Sleep -Milliseconds 300
Key 0x26; Key 0x0D; Start-Sleep -Milliseconds 500
Shot '28e-machine-receipt'
Check 'the TM party answers after teaching' (Responsive $gp)
Key 0x1B; Key 0x1B; Key 0x1B; Key 0x1B
Start-Sleep 1
$proc = PetProcesses | Select-Object -First 1
Start-Process $exe -ArgumentList '--quit'
$proc.WaitForExit(10000) | Out-Null
$game = Read-Save
$tms = $game.inventory.stacks.tm35
Check 'teaching TM35 uses it up and the lead knows Flamethrower' ($game -and -not $tms -and @($game.party[0].moves.id) -contains 53) ("tm35 $tms, moves $(@($game.party[0].moves.id) -join ',')")

# 21. A Moon Stone, with the second member grown as Clefairy: 사용한다 opens the party with 사용할 수 있다!/없다!;
# the lead gets "사용해도 효과가 없다!" and the bag returns; Clefairy plays the evolution scene (no Ctrl+C) and
# becomes Clefable, and the stone is used up.
$plain = [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($savePath), $null, 'CurrentUser'))
$plain = $plain.Replace('"species":"Bulbasaur"', '"species":"Clefairy"')
$plain = [regex]::Replace($plain, '"stacks":\{(.)', { param($m) '"stacks":{"moonStone":1' + $(if ($m.Groups[1].Value -eq '}') { '}' } else { ',' + $m.Groups[1].Value }) })
[IO.File]::WriteAllBytes($savePath, [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($plain), $null, 'CurrentUser'))
Start-Process $exe
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
$h = PetWindow
Start-Sleep 1
Click-Pet
Wait-Until { Panel-Shown } 5000 | Out-Null
$gp = [W]::ByClass('PokeAIldayPanel')
Start-Sleep -Milliseconds 500
Key 0x28; Key 0x0D
Start-Sleep -Milliseconds 300
Key 0x09; Key 0x09; Key 0x09; Key 0x09
Key 0x0D; Key 0x0D
Start-Sleep -Milliseconds 500
Shot '29a-stone-party'
Check 'the stone party answers' (Responsive $gp)
Key 0x0D
Start-Sleep -Milliseconds 300
Shot '29b-stone-unable'
Key 0x0D
Start-Sleep -Milliseconds 300
Key 0x0D; Key 0x0D
Start-Sleep -Milliseconds 500
Key 0x27; Key 0x0D
Start-Sleep 3
Shot '29c-stone-scene'
Key 0x0D
Start-Sleep 16
Shot '29d-stone-done'
Check 'the stone scene answers at its end' (Responsive $gp)
Key 0x0D
Start-Sleep 1
Key 0x1B; Key 0x1B; Key 0x1B; Key 0x1B
Start-Sleep 1
$proc = PetProcesses | Select-Object -First 1
Start-Process $exe -ArgumentList '--quit'
$proc.WaitForExit(10000) | Out-Null
$game = Read-Save
$stones = $game.inventory.stacks.moonStone
Check 'the Moon Stone evolves Clefairy and is used up' ($game -and -not $stones -and $game.party[1].growth.species -eq 'Clefable') ("stones $stones, second $($game.party[1].growth.species)")
# 22. ↓ ↓ reaches 배지: the badge case shows Brock next; ↓ Enter asks "웅에게 도전할까요?", ↑ Enter starts the gym
# battle on both screens. 포기 asks twice (the forfeit, then the penalty over two pages) and the defeat plays: no
# badge, no battle left, and the money does not grow.
$money0 = $game.money
Start-Process $exe
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
$h = PetWindow
Start-Sleep 1
Click-Pet
Wait-Until { Panel-Shown } 5000 | Out-Null
$gp = [W]::ByClass('PokeAIldayPanel')
Start-Sleep -Milliseconds 500
Key 0x28; Key 0x28; Key 0x0D
Start-Sleep -Milliseconds 500
Shot '30a-badges'
Check 'the badge case answers' (Responsive $gp)
Key 0x28; Key 0x0D
Start-Sleep -Milliseconds 300
Shot '30b-badges-ask'
Key 0x26; Key 0x0D
# `HGSSGymCutInOverlay` runs 113 frames (3.8 s); at 2.6 s the leader is shown with the name.
Start-Sleep -Milliseconds 2600
Shot '30b2-gym-cut-in'
# After the cut-in the leader slides in, both party gauges roll in and the leader sends out (about 7.8 s).
Start-Sleep 3
Shot '30b3-gym-entrance'
Start-Sleep 8
Shot '30c-gym-battle'
$br = Rect $gp
Check 'the gym battle takes both screens' ((($br.B - $br.T) / ($br.R - $br.L)) -gt 1.3) ("$($br.R - $br.L) x $($br.B - $br.T)")
Key 0x28; Key 0x0D
Start-Sleep -Milliseconds 300
Shot '30d-gym-forfeit'
Key 0x26; Key 0x0D
Start-Sleep -Milliseconds 300
Shot '30e-gym-penalty'
Key 0x0D; Key 0x26; Key 0x0D
Start-Sleep 10
Shot '30f-gym-lost'
Check 'the forfeit answers' (Responsive $gp)
$proc = PetProcesses | Select-Object -First 1
Start-Process $exe -ArgumentList '--quit'
$proc.WaitForExit(10000) | Out-Null
$game = Read-Save
Check 'forfeiting ends the gym battle without a badge or prize' ($game -and -not $game.encounter.battle -and $game.encounter.badges -eq 0 -and $game.money -le $money0) ("battle $($game.encounter.battle -ne $null), badges $($game.encounter.badges), money $money0 -> $($game.money)")
# 23. With eight badges Windows holds the rematch toasts on its own schedule (macOS `scheduleRematches`): four
# weeks of the eight leaders' slots under the app's id, so they come while the app is closed. Back to fewer badges,
# they are taken off the schedule.
function Set-Badges([int] $count) {
    $save = "$env:APPDATA\PokeAIlday\local-v1\game.json"
    Add-Type -AssemblyName System.Security
    $plain = [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($save), $null, 'CurrentUser'))
    $plain = $plain -replace '"badges":\d+', ('"badges":' + $count)
    [IO.File]::WriteAllBytes($save, [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($plain), $null, 'CurrentUser'))
}
function Rematch-Toasts {
    [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
    @([Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('PokeAIlday.Pet').GetScheduledToastNotifications() | Where-Object { $_.Id -like 'rm-*' })
}
Set-Badges 8
Start-Process $exe
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
Wait-Until { (Rematch-Toasts).Count -ge 32 } 10000 | Out-Null
$toasts = Rematch-Toasts
$first = $toasts | Sort-Object DeliveryTime | Select-Object -First 1
$local = if ($first) { $first.DeliveryTime.LocalDateTime } else { $null }
Log "INFO first rematch toast: $($first.Id) at $local, $($first.Content.GetXml())"
Check 'eight badges schedule four weeks of rematch toasts' ($toasts.Count -eq 32) ("$($toasts.Count) scheduled")
Check 'a rematch toast starts its slot on the hour' ($local -and $local.Minute -eq 0 -and $local.Hour -in 12, 18 -and $local -gt (Get-Date)) ("$local")
$proc = PetProcesses | Select-Object -First 1
Start-Process $exe -ArgumentList '--quit'
$proc.WaitForExit(10000) | Out-Null
Set-Badges 0
Start-Process $exe
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
Wait-Until { (Rematch-Toasts).Count -eq 0 } 10000 | Out-Null
Check 'fewer badges take the rematch toasts off' ((Rematch-Toasts).Count -eq 0) ("$((Rematch-Toasts).Count) left")
$proc = PetProcesses | Select-Object -First 1
Start-Process $exe -ArgumentList '--quit'
$proc.WaitForExit(10000) | Out-Null
Log "DONE $(Get-Date -Format s)"
