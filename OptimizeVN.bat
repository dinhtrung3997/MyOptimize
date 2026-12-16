@echo off
setlocal

rem Check if run by Admin [https://stackoverflow.com/a/16285248].
net session >nul 2>&1 || (echo This script requires Admin.& pause& goto :eof)

echo.
rem ===== [CHANGE 1: ask before creating restore point] BEGIN =====
rem Ask first, because this can be slow on some drives. Auto Yes after 20s
choice /c YN /n /t 20 /d Y /m "Create a restore point first? [Y/N] (default Y in 20s): "
if errorlevel 2 goto :afterRestore
rem ===== [CHANGE 1: ask before creating restore point] END =====

rem Enable System restore first
powershell.exe -NoProfile -Command "Enable-ComputerRestore -Drive 'C:\'"
echo Create snapshot and backup registry
rem Set disk space max usage to 5GB first
vssadmin resize shadowstorage /for=C: /on=C: /maxsize=5GB
rem Unlimited restore point before in 24 hours
set "srkey=HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore"
reg add "%srkey%" /v SystemRestorePointCreationFrequency /t REG_DWORD /d 0 /f >nul
rem Create System Restore Point to make snapshot
powershell.exe -NoProfile -Command "Checkpoint-Computer -Description 'BeforeOptimize' -RestorePointType 'MODIFY_SETTINGS'"
rem Clear value key return default
reg delete "%srkey%" /v SystemRestorePointCreationFrequency /f >nul 2>&1

rem ===== [CHANGE 1: jump target when user picks N] BEGIN =====
:afterRestore
rem ===== [CHANGE 1: jump target when user picks N] END =====

echo.
echo Adjust some STRING or WORD of registry
call :adjustRegistry

echo.
call :lapOrDesk

echo.
echo Add registry values to stop telemetry
reg delete "HKCU\Software\Policies\Microsoft\Windows\DataCollection" /f /va >nul 2>&1
set "key=HKLM\Software\Policies\Microsoft\Windows\DataCollection"
reg add "%key%" /f /t REG_DWORD /d 0 /v AllowDesktopAnalyticsProcessing
reg add "%key%" /f /t REG_DWORD /d 1 /v LimitEnhancedDiagnosticDataWindowsAnalytics
reg add "%key%" /f /t REG_DWORD /d 0 /v AllowTelemetry
reg add "%key%" /f /t REG_DWORD /d 0 /v AllowDeviceNameInTelemetry
reg add "%key%" /f /t REG_DWORD /d 1 /v DisableTelemetryOptInChangeNotification
reg add "%key%" /f /t REG_DWORD /d 0 /v AllowWUfBCloudProcessing
reg add "%key%" /f /t REG_DWORD /d 0 /v AllowUpdateComplianceProcessing
reg add "%key%" /f /t REG_DWORD /d 1 /v DisableTelemetryOptInSettingsUx

echo.
echo Set timezone to SE Asia Standard Time (GMT+7) and sync time
tzutil /s "SE Asia Standard Time"
net start w32time >nul 2>&1
w32tm /resync

echo.
echo Disable Telemetry Service and set manual for Windows Search
sc stop diagtrack
sc config diagtrack start=disabled
sc config WSearch start=demand

echo.
echo Schedule Windows Update cache cleanup every 7 days
schtasks /create /tn "Clear WU Cache" /tr "cmd /c net stop wuauserv & net stop bits & rd /s /q %windir%\SoftwareDistribution\Download & md %windir%\SoftwareDistribution\Download & net start bits & net start wuauserv" /sc daily /mo 7 /st 12:00 /ru SYSTEM /rl HIGHEST /f

rem ======= [CHANGE 7] Disable ipv6 =======
echo.
echo Disable IPV6 for all network adapter
powershell.exe -Command "Disable-NetAdapterBinding -Name '*' -ComponentID ms_tcpip6"
rem Then, print list network adapter ipv6 disabled to recheck
powershell.exe -Command "Get-NetAdapterBinding -Name '*' -ComponentID ms_tcpip6"

echo.
echo Optimize (TRIM) SSD disk (C, D drive)
defrag C: /O

echo.
echo Turn off BitLocker for C and D and E (if exist)
manage-bde -off c:
manage-bde -off d:
manage-bde -off e:

echo.
echo Reduce CPU usage by WD
powershell.exe -NoProfile -Command "Set-MpPreference -ScanAvgCPULoadFactor 30"

echo.
echo Disable BingSearch Taskbar
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Search" /v BingSearchEnabled /t REG_DWORD /d 0 /f

echo.
echo Remove some apps
set "apps='Microsoft.Copilot','Microsoft.OutlookForWindows','Microsoft.BingNews','Microsoft.MicrosoftOfficeHub','Microsoft.BingWeather','Microsoft.WindowsFeedbackHub','Microsoft.WindowsMaps','Microsoft.XboxSpeechToTextOverlay','Microsoft.SkypeApp','Microsoft.Microsoft3DViewer','Microsoft.MixedReality.Portal','Microsoft.People','Microsoft.Getstarted','Microsoft.BingSearch','Microsoft.GetHelp','MicrosoftCorporationII.MicrosoftFamily','Clipchamp.Clipchamp'"
powershell.exe -NoProfile -Command "%apps% | ForEach-Object { Get-AppxPackage -AllUsers $_ | Remove-AppxPackage -ErrorAction SilentlyContinue }"

echo.
echo HPET optimization
bcdedit /set useplatformtick yes
bcdedit /set disabledynamictick yes
bcdedit /deletevalue useplatformclock

echo.
echo Enabling DirectPlay
dism.exe /online /enable-feature /featurename:DirectPlay /all
echo Enabling .NET Framework 3.5 per OS....
set "sxs=%~dp0..\sxs\sxs10"
if %build% GEQ 22000 set "sxs=%~dp0..\sxs\sxs11"
dism.exe /online /enable-feature /featurename:NetFx3 /all /limitaccess /source:"%sxs%"

echo Done!
exit /b


rem ===== [CHANGE 2: detect Laptop / Mini PC / Desktop] BEGIN =====
:lapOrDesk
echo Checking platform..
rem 1 = Laptop, 2 = Mini PC (or low power CPU), 0 = Desktop
set "platform=0"
for /f %%A in ('powershell -NoProfile -Command "$t=@((Get-CimInstance Win32_SystemEnclosure).ChassisTypes); $b=[bool](Get-CimInstance Win32_Battery); $core=[bool]($t | Where-Object {$_ -in 8,9,10,14,30,31,32}); $amb=[bool]($t | Where-Object {$_ -in 1,2,11,12,18,21}); $mini=[bool]($t | Where-Object {$_ -in 34,35,36}); $cpu=(Get-CimInstance Win32_Processor | Select-Object -First 1).Name; $low=$cpu -match '\bN\d{2,4}\b|\bJ\d{4}\b|\d{3,5}(U|H|HS|HK|HQ|HX|QM|MQ|P|Y|T|GE|G[1-7])\b|Ryzen AI .*\b\d{3}\b'; if($core -or ($b -and $amb)){1}elseif($mini -or $low){2}else{0}"') do set "platform=%%A"

if "%platform%"=="1" goto :setLaptop
if "%platform%"=="2" goto :setMiniPC

echo Desktop: set High Performance power plan
powercfg -setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c
powercfg -change -monitor-timeout-ac 60
goto :eof

:setLaptop
echo Laptop: set Balanced power plan
powercfg -setactive 381b4222-f694-41f0-9685-ff5bb260df2e
powercfg -change -monitor-timeout-ac 60
powercfg -change -monitor-timeout-dc 15
powercfg -change -standby-timeout-ac 0
goto :eof

:setMiniPC
echo Mini PC: set Balanced power plan
powercfg -setactive 381b4222-f694-41f0-9685-ff5bb260df2e
powercfg -change -monitor-timeout-ac 60
powercfg -change -standby-timeout-ac 0
goto :eof
rem ===== [CHANGE 2: detect Laptop / Mini PC / Desktop] END =====

:adjustRegistry
echo Checking OS version first
set /a build=0
for /f "tokens=3" %%A in ('reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v CurrentBuildNumber') do set /a build=%%A

rem Windows 11 = build 22000 or higher, Windows 10 = build 10240 - 21999
if %build% GEQ 22000 (
  echo Applying w11.reg...
  reg import "%~dp0w11.reg"
) else if %build% GEQ 10240 (
  echo Applying w10.reg...
  reg import "%~dp0w10.reg"
  rem ===== [CHANGE 4: call desktop mode routine] BEGIN =====
  call :desktopMode10
  rem ===== [CHANGE 4: call desktop mode routine] END =====
  rem ===== [CHANGE 3: call new unpin routine] BEGIN =====
  call :unpinStart10
  rem ===== [CHANGE 3: call new unpin routine] END =====
) else (
  echo OS not recognized as Windows 10 or Windows 11.
)
goto :eof

rem ===== [CHANGE 3: unpin Start tiles on Win10] BEGIN =====
:unpinStart10
echo Removing all pinned tiles from Start menu..
set "layout=%ProgramData%\EmptyStartLayout.xml"
set "pol=HKCU\Software\Policies\Microsoft\Windows\Explorer"

rem Back up the current layout to the Desktop
powershell.exe -NoProfile -Command "Export-StartLayout -Path ([Environment]::GetFolderPath('Desktop') + '\StartLayout_backup.xml')"

rem Write an empty layout
(
echo ^<LayoutModificationTemplate xmlns="http://schemas.microsoft.com/Start/2014/LayoutModification" xmlns:defaultlayout="http://schemas.microsoft.com/Start/2014/FullDefaultLayout" Version="1"^>
echo   ^<LayoutOptions StartTileGroupCellWidth="6" /^>
echo   ^<DefaultLayoutOverride^>
echo     ^<StartLayoutCollection^>
echo       ^<defaultlayout:StartLayout GroupCellWidth="6" /^>
echo     ^</StartLayoutCollection^>
echo   ^</DefaultLayoutOverride^>
echo ^</LayoutModificationTemplate^>
) > "%layout%"

rem Apply it by policy and restart Explorer
reg add "%pol%" /v StartLayoutFile /t REG_EXPAND_SZ /d "%layout%" /f >nul
reg add "%pol%" /v LockedStartLayout /t REG_DWORD /d 1 /f >nul
powershell.exe -NoProfile -Command "Stop-Process -Name explorer -Force; Start-Sleep -Seconds 10"
rem ===== [CHANGE 5: keep Start as apps list only] BEGIN =====
choice /c YN /n /t 20 /d Y /m "Keep Start as apps list only (no pinning)? [Y/N] (default Y in 20s): "
if errorlevel 2 goto :unlockStart10

rem Keep the empty layout locked and force the small (not full screen) Start
reg add "%pol%" /v ForceStartSize /t REG_DWORD /d 1 /f >nul
powershell.exe -NoProfile -Command "Stop-Process -Name explorer -Force"
goto :eof

:unlockStart10
reg delete "%pol%" /v LockedStartLayout /f >nul
reg delete "%pol%" /v StartLayoutFile /f >nul
reg delete "%pol%" /v ForceStartSize /f >nul 2>&1
powershell.exe -NoProfile -Command "Stop-Process -Name explorer -Force"
del "%layout%" >nul 2>&1
goto :eof
rem ===== [CHANGE 5: keep Start as apps list only] END =====
rem ===== [CHANGE 3: unpin Start tiles on Win10] END =====

rem ===== [CHANGE 4: desktop mode only on Win10] BEGIN =====
:desktopMode10
echo Force desktop mode and hide Tablet mode button..
set "imm=HKCU\Software\Microsoft\Windows\CurrentVersion\ImmersiveShell"
rem Desktop mode now and at sign-in, never switch automatically
reg add "%imm%" /v TabletMode /t REG_DWORD /d 0 /f >nul
reg add "%imm%" /v SignInMode /t REG_DWORD /d 1 /f >nul
reg add "%imm%" /v ConvertibleSlateModePromptPreference /t REG_DWORD /d 0 /f >nul
rem Unpin the Tablet mode button from Action Center
reg add "HKCU\Control Panel\Quick Actions\Control Center\Unpinned" /v Microsoft.QuickAction.TabletMode /t REG_NONE /f >nul
goto :eof
rem ===== [CHANGE 4: desktop mode only on Win10] END =====
