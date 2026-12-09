# First logon in the PokeAIlday test VM: guest tools (agent, network, display), no sleep or lock, test files on C:\pet.
param([string] $Drive)
$log = 'C:\pet-setup.log'
"start $(Get-Date)" | Out-File $log
powercfg /hibernate off
powercfg /change monitor-timeout-ac 0
powercfg /change standby-timeout-ac 0
reg add 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization' /v NoLockScreen /t REG_DWORD /d 1 /f | Out-Null
reg add 'HKCU\Control Panel\Desktop' /v ScreenSaveActive /t REG_SZ /d 0 /f | Out-Null
# Show every tray icon so the pet's icon is visible in screenshots.
reg add 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer' /v EnableAutoTray /t REG_DWORD /d 0 /f | Out-Null
Copy-Item -Recurse -Force "$Drive\pet" 'C:\pet'
"guest tools $(Get-Date)" | Out-File -Append $log
Start-Process -Wait -FilePath "$Drive\utm-guest-tools.exe" -ArgumentList '/S'
"done $(Get-Date)" | Out-File -Append $log
