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
function Rect($h) { $r = New-Object W+RECT; [W]::GetWindowRect($h, [ref] $r) | Out-Null; $r }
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
$WM_APP_TRAY = 0x8002; $WM_LBUTTONUP = 0x202; $WM_RBUTTONUP = 0x205

Log "INFO test process DPI aware: $([W]::IsProcessDPIAware()), screen $([System.Windows.Forms.Screen]::PrimaryScreen.Bounds)"
Log "PokeAIlday Windows functional check $(Get-Date -Format s) on $([Environment]::OSVersion.VersionString), $env:PROCESSOR_ARCHITECTURE, UI $((Get-Culture).Name)"

# Fresh state: no save, no transcripts, no running pet.
PetProcesses | Stop-Process -Force
Remove-Item -Recurse -Force "$env:APPDATA\PokeAIlday", "$env:USERPROFILE\.claude" -ErrorAction SilentlyContinue
Remove-Item Env:POKEAILDAY_STARTER, Env:POKEAILDAY_ASSETS -ErrorAction SilentlyContinue
$transcripts = "$env:USERPROFILE\.claude\projects\vmtest"
New-Item -ItemType Directory -Force $transcripts | Out-Null

# 1. First launch asks for a starter.
$started = Get-Date
Start-Process $exe
$dialog = [IntPtr]::Zero
Wait-Until { ($script:dialog = [W]::FindWindowW('#32770', 'PokeAIlday')) -ne [IntPtr]::Zero } 10000 | Out-Null
Check 'starter dialog appears on first launch' ($dialog -ne [IntPtr]::Zero) ("{0:n0} ms" -f ((Get-Date) - $started).TotalMilliseconds)
Shot '01-starter-dialog'
$dialogElement = [System.Windows.Automation.AutomationElement]::FromHandle($dialog)
$names = $dialogElement.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) |
    ForEach-Object { $_.Current.Name } | Where-Object { $_ }
Log "INFO dialog text: $($names -join ' | ')"
$choice = $dialogElement.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition ([System.Windows.Automation.AutomationElement]::NameProperty), '파이리'))
if (-not $choice) {
    $choice = $dialogElement.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) |
        Where-Object { $_.Current.Name -like '*파이리*' -or $_.Current.Name -like '*Charmander*' } | Select-Object -First 1
}
Check 'dialog offers Charmander (파이리)' ($null -ne $choice)
if ($choice) {
    # Command links in a task dialog do not take UI Automation Invoke; click them like a person.
    $b = $choice.Current.BoundingRectangle
    [W]::SetCursorPos([int]($b.X + $b.Width / 2), [int]($b.Y + $b.Height / 2)) | Out-Null
    [W]::mouse_event(0x2, 0, 0, 0, [IntPtr]::Zero); [W]::mouse_event(0x4, 0, 0, 0, [IntPtr]::Zero)
}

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
Key 0x28; Key 0x0D # Down, Enter: first item, hide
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

# 4. Dance while transcript rows arrive, stop 60 s after the last one.
$file = Join-Path $transcripts 'session.jsonl'
$rest = (Rect $h).T
$tops = New-Object System.Collections.Generic.HashSet[int]
$row = 0
$end = (Get-Date).AddSeconds(8)
$shotTaken = $false
while ((Get-Date) -lt $end) {
    $row++
    [IO.File]::AppendAllText($file, '{"type":"assistant","message":{"id":"vm-' + $row + '","usage":{"input_tokens":40000,"output_tokens":10000}}}' + "`n")
    for ($i = 0; $i -lt 4; $i++) { [void]$tops.Add((Rect $h).T); Start-Sleep -Milliseconds 50 }
    if (-not $shotTaken -and $tops.Count -gt 1) { Shot '05-dancing'; $shotTaken = $true }
}
Check 'pet dances while tokens arrive' ($tops.Count -gt 1) ("distinct tops: $(($tops | Sort-Object) -join ',') (rest $rest)")
Check 'dance stays within 3 px x scale' ((($tops | Measure-Object -Maximum).Maximum - ($tops | Measure-Object -Minimum).Minimum) -le 3 * 4)
Usage 'while dancing'
Log 'INFO waiting 65 s for the dance to stop'
Start-Sleep 65
$after = New-Object System.Collections.Generic.HashSet[int]
for ($i = 0; $i -lt 20; $i++) { [void]$after.Add((Rect $h).T); Start-Sleep -Milliseconds 50 }
Check 'dance stops 60 s after the last row' ($after.Count -eq 1) ("tops $(($after) -join ',')")
Check 'pet is back on its ground line' (($after | Select-Object -First 1) -eq $rest) ("now $(($after | Select-Object -First 1)), rest $rest")
$p = PetProcesses | Select-Object -First 1
$cpu0 = $p.TotalProcessorTime.TotalMilliseconds; Start-Sleep 10; $p.Refresh()
$idle = ($p.TotalProcessorTime.TotalMilliseconds - $cpu0) / 100
Check 'idle CPU under 0.5% of a core' ($idle -lt 0.5) ("{0:n3}%" -f $idle)
Usage 'idle after dance'

# 5. Drag the pet, then check the save keeps the position.
$r = Rect $h
$cx = [int](($r.L + $r.R) / 2); $cy = [int](($r.T + $r.B) / 2)
# Aim at an opaque pixel: the middle of the picture.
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
$game = $null
if (Test-Path $save) {
    Add-Type -AssemblyName System.Security
    $bytes = [IO.File]::ReadAllBytes($save)
    try {
        $plain = [Security.Cryptography.ProtectedData]::Unprotect($bytes, $null, 'CurrentUser')
        $game = [Text.Encoding]::UTF8.GetString($plain) | ConvertFrom-Json
        Log "INFO save: $([Text.Encoding]::UTF8.GetString($plain))"
    } catch { Log "INFO save unseal failed: $_" }
    Check 'save is DPAPI sealed (not plain JSON)' ($bytes[0] -ne [byte][char]'{')
}
Check 'save holds Charmander' ($game -and $game.pet.species -eq 'Charmander')
Check 'tokens raised the level above 5' ($game -and $game.pet.level -gt 5) ("level $($game.pet.level), xp $($game.pet.experience)")
Check 'save keeps the dragged position' ($game -and $game.window_x -eq $moved.L -and $game.window_y -eq $moved.T) ("saved $($game.window_x),$($game.window_y)")

# 8. Relaunch: no dialog, same place, same level.
Start-Process $exe
Wait-Until { (PetWindow) -ne [IntPtr]::Zero } 10000 | Out-Null
$h = PetWindow
Start-Sleep 1
Check 'relaunch skips the starter dialog' ([W]::FindWindowW('#32770', 'PokeAIlday') -eq [IntPtr]::Zero)
$again = Rect $h
Check 'relaunch restores the position' ($again.L -eq $moved.L -and $again.T -eq $moved.T) ("now $($again.L),$($again.T)")
Shot '07-relaunched'

# 9. Explorer restart: the tray icon comes back.
Stop-Process -Name explorer -Force
Start-Sleep 2
if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer }
Promote-Tray
$back = Wait-Until { $null -ne (TrayButton) } 20000
Check 'tray icon returns after Explorer restarts' $back
Check 'window answers after Explorer restart' (Responsive $h)
Shot '08-after-explorer-restart'
Usage 'end'

Start-Process $exe -ArgumentList '--quit'
Start-Sleep 3
Log "DONE $(Get-Date -Format s)"
