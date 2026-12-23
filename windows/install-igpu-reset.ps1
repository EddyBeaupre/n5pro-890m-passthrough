#Requires -RunAsAdministrator
# Disables the iGPU when Windows shuts down and re-enables it at startup.
# Kept in plain ASCII on purpose (Windows PowerShell 5.1).
$ErrorActionPreference = 'Stop'

$dir = 'C:\Program Files\iGPU-Reset'
$id  = 'PCI\VEN_1002&DEV_150E'
$gp  = "$env:SystemRoot\System32\GroupPolicy"
$ini = "$gp\Machine\Scripts\scripts.ini"
$cse = '[{42B5FAAE-6536-11D2-AE5A-0000F87571E3}{40B6664F-4972-11D1-A7CA-0000F87571E3}]'

if (Test-Path $ini) {
    throw "$ini already exists. See 'Automation by hand' in docs/details.md."
}

# 1. disable.cmd and enable.cmd
New-Item -ItemType Directory -Force $dir | Out-Null
foreach ($action in 'disable', 'enable') {
    $lines = @(
        '@echo off'
        'set LOG=%SystemRoot%\Temp\igpu-reset.log'
        "echo %date% %time% $action >> `"%LOG%`""
        "%SystemRoot%\System32\pnputil.exe /$action-device /deviceid `"$id`" >> `"%LOG%`" 2>&1"
        'echo code %errorlevel% >> "%LOG%"'
        'exit /b 0'
    )
    [IO.File]::WriteAllText("$dir\$action.cmd", ($lines -join "`r`n") + "`r`n", [Text.Encoding]::ASCII)
}

# 2. Startup: scheduled task running as SYSTEM
$task = @{
    TaskName    = 'iGPU-Enable'
    Description = "Re-enables the 890M iGPU at startup"
    Action      = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\cmd.exe" -Argument "/c `"`"$dir\enable.cmd`"`""
    Trigger     = New-ScheduledTaskTrigger -AtStartup
    Principal   = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -RunLevel Highest
    Settings    = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
}
Register-ScheduledTask @task -Force | Out-Null

# 3. Shutdown: local group policy script
New-Item -ItemType Directory -Force "$gp\Machine\Scripts\Shutdown", "$gp\Machine\Scripts\Startup" | Out-Null
[IO.File]::WriteAllText($ini, "`r`n[Shutdown]`r`n0CmdLine=$dir\disable.cmd`r`n0Parameters=`r`n", [Text.Encoding]::Unicode)

$gpt = "$gp\gpt.ini"
if (Test-Path $gpt) {
    Copy-Item $gpt "$dir\gpt.ini.bak"
    $t = [IO.File]::ReadAllText($gpt)
} else {
    $t = "[General]`r`nVersion=0`r`n"
}
if ($t -notmatch '42B5FAAE') {
    if ($t -match '(?m)^gPCMachineExtensionNames=') {
        $t = $t -replace '(?m)^(gPCMachineExtensionNames=[^\r\n]*)', ('$1' + $cse)
    } else {
        $t = $t -replace '\[General\]', ("[General]`r`ngPCMachineExtensionNames=" + $cse)
    }
}
$v = [int][regex]::Match($t, '(?m)^Version=(\d+)').Groups[1].Value
$t = $t -replace '(?m)^Version=\d+', "Version=$($v + 1)"
[IO.File]::WriteAllText($gpt, $t, [Text.Encoding]::ASCII)

# 4. Fast Startup off: the shutdown must be a full one
powercfg.exe /h off

gpupdate.exe /target:computer
reg.exe query 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Group Policy\Scripts\Shutdown' /s
Write-Host 'Done. disable.cmd must be listed above.'
