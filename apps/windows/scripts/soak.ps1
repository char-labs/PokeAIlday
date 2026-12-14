<#
.SYNOPSIS
  Runs the release pet in an isolated profile and fails on a hang, a leak, idle CPU use or a lost save.

.DESCRIPTION
  Phases: rest (no agent activity), work (Claude transcript rows every 100 ms), rest again (the dance
  must stop after 60 s), then `--quit`. Every second the window must answer WM_NULL within 2 s.
  Thresholds are generous for shared CI machines; the measured numbers are printed for the QA note.

.EXAMPLE
  pwsh apps/windows/scripts/soak.ps1 -Exe apps/windows/target/release/pokeailday.exe
#>
param(
    [Parameter(Mandatory)] [string] $Exe,
    [string] $Assets = "",
    [int] $RestSeconds = 30,
    [int] $WorkSeconds = 120,
    [int] $CoolSeconds = 75,
    [double] $MaxIdleCpuPercent = 0.5,
    [double] $MaxWorkCpuPercent = 5,
    [int] $MaxPrivateGrowthKB = 2048,
    [int] $MaxHandleGrowth = 10,
    [int] $MaxGuiObjectGrowth = 2
)
$ErrorActionPreference = 'Stop'

Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class Probe {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindowW(string cls, string name);
    [DllImport("user32.dll")]
    public static extern IntPtr SendMessageTimeoutW(IntPtr hwnd, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll")]
    public static extern uint GetGuiResources(IntPtr process, uint flags);
}
'@

$exePath = (Resolve-Path $Exe).Path
$root = Join-Path ([IO.Path]::GetTempPath()) "pokeailday-soak-$PID"
$profileDir = Join-Path $root 'home'
$appData = Join-Path $root 'appdata'
$transcripts = Join-Path $profileDir '.claude\projects\soak'
New-Item -ItemType Directory -Force -Path $transcripts, $appData | Out-Null
$env:USERPROFILE = $profileDir
$env:APPDATA = $appData
$env:POKEAILDAY_STARTER = 'Charmander'
if ($Assets) { $env:POKEAILDAY_ASSETS = (Resolve-Path $Assets).Path }
Remove-Item Env:CLAUDE_CONFIG_DIR, Env:CODEX_HOME -ErrorAction SilentlyContinue

$failures = [System.Collections.Generic.List[string]]::new()
$process = Start-Process -FilePath $exePath -PassThru
$window = [IntPtr]::Zero
for ($i = 0; $i -lt 50 -and $window -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 100
    $window = [Probe]::FindWindowW('PokeAIldayPet', [NullString]::Value) # $null would become "" and match only untitled windows
}
if ($window -eq [IntPtr]::Zero) { $process | Stop-Process -Force; throw 'The pet window did not appear within 5 s.' }

function Read-Sample {
    $process.Refresh()
    [pscustomobject]@{
        At         = Get-Date
        PrivateKB  = [math]::Round($process.PrivateMemorySize64 / 1KB)
        WorkingKB  = [math]::Round($process.WorkingSet64 / 1KB)
        Handles    = $process.HandleCount
        Gdi        = [Probe]::GetGuiResources($process.Handle, 0)
        User       = [Probe]::GetGuiResources($process.Handle, 1)
        CpuMs      = $process.TotalProcessorTime.TotalMilliseconds
        Threads    = $process.Threads.Count
    }
}

function Assert-Responsive([string] $phase) {
    $result = [IntPtr]::Zero
    # SMTO_ABORTIFHUNG = 2; WM_NULL = 0
    $ok = [Probe]::SendMessageTimeoutW($window, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref] $result)
    if ($ok -eq [IntPtr]::Zero) { $failures.Add("${phase}: the window did not answer within 2 s") }
    if ($process.HasExited) { throw "${phase}: the app exited (code $($process.ExitCode))." }
}

function Watch-Phase([string] $phase, [int] $seconds, [scriptblock] $each) {
    $samples = [System.Collections.Generic.List[object]]::new()
    $samples.Add((Read-Sample))
    for ($s = 1; $s -le $seconds; $s++) {
        $end = (Get-Date).AddSeconds(1)
        while ((Get-Date) -lt $end) {
            if ($each) { & $each }
            Start-Sleep -Milliseconds 100
        }
        Assert-Responsive $phase
        if ($s % 5 -eq 0 -or $s -eq $seconds) { $samples.Add((Read-Sample)) }
    }
    $samples
}

# Percent of one core, the way a single-threaded idle app is usually judged.
function Get-CpuPercent($samples, [int] $skip = 0) {
    $first = $samples[$skip]; $last = $samples[-1]
    $wall = ($last.At - $first.At).TotalMilliseconds
    if ($wall -le 0) { return 0 }
    [math]::Round(100 * ($last.CpuMs - $first.CpuMs) / $wall, 3)
}

Start-Sleep -Seconds 3 # let launch settle
$rest = Watch-Phase 'rest' $RestSeconds $null

$file = Join-Path $transcripts 'session.jsonl'
$script:row = 0
# Rows as Claude Code writes them: one prompt opens the turn, replies stream, the end rests the pet.
function Write-Row([string] $fields) {
    $stamp = (Get-Date).ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'")
    [IO.File]::AppendAllText($file, '{"timestamp":"' + $stamp + '",' + $fields + '}' + "`n")
}
$writeRow = {
    $script:row++
    if ($script:row -eq 1) { Write-Row '"type":"user","promptId":"soak","turnOrigin":"human","promptSource":"typed"' }
    Write-Row ('"type":"assistant","message":{"id":"soak-' + $script:row + '","usage":{"input_tokens":400,"output_tokens":100}}')
}
$work = Watch-Phase 'work' $WorkSeconds $writeRow
Write-Row '"type":"assistant","message":{"id":"soak-end","stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":1}}'
$cool = Watch-Phase 'cool' $CoolSeconds $null

$quit = Start-Process -FilePath $exePath -ArgumentList '--quit' -PassThru
$quit.WaitForExit(5000) | Out-Null
if (-not $process.WaitForExit(10000)) {
    $failures.Add('exit: the app did not quit within 10 s of --quit')
    $process | Stop-Process -Force
}
$save = Join-Path $appData 'PokeAIlday\local-v1\game.json'
if (-not (Test-Path $save) -or (Get-Item $save).Length -eq 0) { $failures.Add('exit: no save was written') }

# Leak checks compare the second quarter of the work phase with its end, after warm-up allocations.
$warm = $work[[math]::Floor($work.Count / 4)]
$end = $work[-1]
$growth = $end.PrivateKB - $warm.PrivateKB
if ($growth -gt $MaxPrivateGrowthKB) { $failures.Add("work: private memory grew $growth KB while working") }
if ($end.Handles - $warm.Handles -gt $MaxHandleGrowth) { $failures.Add("work: handles grew $($warm.Handles) -> $($end.Handles)") }
if ($cool[-1].Gdi - $rest[0].Gdi -gt $MaxGuiObjectGrowth) { $failures.Add("gdi: $($rest[0].Gdi) -> $($cool[-1].Gdi)") }
if ($cool[-1].User - $rest[0].User -gt $MaxGuiObjectGrowth) { $failures.Add("user objects: $($rest[0].User) -> $($cool[-1].User)") }

$restCpu = Get-CpuPercent $rest
$workCpu = Get-CpuPercent $work 1
# The dance stops 60 s after the last row; measure the tail of the cool-down only.
$coolTail = @($cool | Where-Object { $_.At -ge $cool[0].At.AddSeconds(65) })
$coolCpu = if ($coolTail.Count -ge 2) { Get-CpuPercent $coolTail } else { 0 }
if ($restCpu -gt $MaxIdleCpuPercent) { $failures.Add("rest: CPU $restCpu% (max $MaxIdleCpuPercent%)") }
if ($coolCpu -gt $MaxIdleCpuPercent) { $failures.Add("cool: CPU $coolCpu% after the dance should have stopped") }
if ($workCpu -gt $MaxWorkCpuPercent) { $failures.Add("work: CPU $workCpu% (max $MaxWorkCpuPercent%)") }

Write-Host ''
Write-Host 'phase  private KB  working KB  handles  gdi  user  threads'
foreach ($pair in @(@('rest', $rest[-1]), @('work', $work[-1]), @('cool', $cool[-1]))) {
    $s = $pair[1]
    Write-Host ('{0,-6} {1,10} {2,11} {3,8} {4,4} {5,5} {6,8}' -f $pair[0], $s.PrivateKB, $s.WorkingKB, $s.Handles, $s.Gdi, $s.User, $s.Threads)
}
Write-Host "CPU: rest $restCpu%, work $workCpu%, cool $coolCpu%; rows written $($script:row); private growth while working $growth KB"

Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue
if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Host "FAIL $_" }
    exit 1
}
Write-Host 'PASS'
