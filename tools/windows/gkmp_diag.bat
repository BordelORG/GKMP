@echo off
rem GKMP Windows diagnostics: finds why BepInEx does not load.
rem Double-click it. It asks for admin rights, starts the game through Steam,
rem waits for the main menu and writes gkmp_diag.txt to your Desktop.
rem It only reads; the one change it makes is removing the "downloaded from
rem the internet" mark from the mod files in the game folder (Unblock-File).

net session >nul 2>&1
if errorlevel 1 (
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)

set "PS1=%TEMP%\gkmp_diag.ps1"
powershell -NoProfile -Command "$s = Get-Content -Raw -LiteralPath '%~f0'; $i = $s.IndexOf('#PS' + 'START'); Set-Content -LiteralPath '%PS1%' -Value $s.Substring($i) -Encoding UTF8"
powershell -NoProfile -ExecutionPolicy Bypass -File "%PS1%"
echo.
echo Done. Send the file gkmp_diag.txt from your Desktop.
pause
exit /b

#PSSTART
$ErrorActionPreference = 'Continue'
$out = Join-Path ([Environment]::GetFolderPath('Desktop')) 'gkmp_diag.txt'
$log = New-Object System.Collections.Generic.List[string]
function W($s) { $log.Add([string]$s); Write-Host $s }
function Section($s) { W ''; W ('==== ' + $s) }

Section 'System'
W ('OS: ' + (Get-CimInstance Win32_OperatingSystem).Caption + ' ' + [Environment]::OSVersion.Version + ' 64bit=' + [Environment]::Is64BitOperatingSystem)
W ('PowerShell 64bit process: ' + [Environment]::Is64BitProcess)

Section 'Find the game'
$game = $null
$steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
$libs = @()
if ($steam) {
  $libs += $steam
  $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
  if (Test-Path $vdf) { $libs += (Select-String -Path $vdf -Pattern '"path"\s+"(.+)"' | % { $_.Matches[0].Groups[1].Value -replace '\\\\', '\' }) }
}
foreach ($l in $libs | Select -Unique) {
  $c = Join-Path $l 'steamapps\common\Graveyard Keeper'
  if (Test-Path (Join-Path $c 'Graveyard Keeper.exe')) { $game = $c; W ('Game folder: ' + $c) }
}
if (-not $game) { W 'Game folder NOT FOUND in Steam libraries'; $libs | % { W ('  library: ' + $_) } }

if ($game) {
  Section 'Files in the game folder'
  Get-ChildItem -LiteralPath $game -Force | % { W ('{0,-40} {1,10}  {2}' -f $_.Name, $_.Length, $_.LastWriteTime) }
  foreach ($n in 'winhttp.dll', 'version.dll', 'doorstop_config.ini', '.doorstop_version') {
    $f = Join-Path $game $n
    if (Test-Path -LiteralPath $f) {
      $zone = Get-Item -LiteralPath $f -Stream Zone.Identifier -ErrorAction SilentlyContinue
      $sig = if ($n -like '*.dll') { (Get-AuthenticodeSignature -LiteralPath $f).Status } else { '-' }
      W ('{0}: present, sha256={1}, downloaded-mark={2}, signature={3}' -f $n, (Get-FileHash -LiteralPath $f).Hash.Substring(0, 16), [bool]$zone, $sig)
    } else { W ($n + ': MISSING') }
  }
  foreach ($n in 'BepInEx\core\BepInEx.Preloader.dll', 'BepInEx\plugins\GraveyardKeeperCoop\GraveyardKeeperCoop.dll', 'BepInEx\LogOutput.log', 'BepInEx\config') {
    W ($n + ': ' + $(if (Test-Path -LiteralPath (Join-Path $game $n)) { 'present' } else { 'MISSING' }))
  }
  $ini = Join-Path $game 'doorstop_config.ini'
  if (Test-Path $ini) { Section 'doorstop_config.ini'; Get-Content $ini | ? { $_ -notmatch '^\s*#' -and $_.Trim() } | % { W $_ } }

  Section 'Write access to the game folder'
  try { $t = Join-Path $game 'gkmp_write_test.tmp'; Set-Content -LiteralPath $t -Value 'x' -ErrorAction Stop; Remove-Item -LiteralPath $t; W 'OK' } catch { W ('NO WRITE ACCESS: ' + $_.Exception.Message) }
  try { $acl = Get-Acl -LiteralPath $game; $acl.Access | % { W ('  ' + $_.IdentityReference + ' ' + $_.FileSystemRights + ' ' + $_.AccessControlType) } } catch {}

  Section 'Unblock mod files'
  Get-ChildItem -LiteralPath $game -Recurse -Force -Include *.dll, *.ini -ErrorAction SilentlyContinue | ? { Get-Item -LiteralPath $_.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue } | % { Unblock-File -LiteralPath $_.FullName; W ('unblocked ' + $_.FullName.Substring($game.Length)) }
}

Section 'Security'
try { $mp = Get-MpComputerStatus; W ('Smart App Control state: ' + $mp.SmartAppControlState); W ('Defender realtime: ' + $mp.RealTimeProtectionEnabled) } catch { W ('Get-MpComputerStatus failed: ' + $_.Exception.Message) }
try { $sac = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' -ErrorAction Stop).VerifiedAndReputablePolicyState; W ('SAC registry state (0=off 1=on 2=evaluation): ' + $sac) } catch { W 'SAC registry state: not present' }
try { Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntivirusProduct | % { W ('Antivirus: ' + $_.displayName) } } catch {}
try { Get-MpThreatDetection | Sort InitialDetectionTime -Descending | Select -First 10 | % { W ('Defender detection: ' + $_.InitialDetectionTime + ' ' + ($_.Resources -join ';')) } } catch {}
try { Get-WinEvent -LogName 'Microsoft-Windows-CodeIntegrity/Operational' -MaxEvents 500 -ErrorAction Stop | ? { $_.Message -match 'winhttp|version\.dll|Graveyard|BepInEx' } | Select -First 10 | % { W ('CodeIntegrity ' + $_.TimeCreated + ' id=' + $_.Id + ': ' + ($_.Message -replace '\s+', ' ')) } } catch { W ('CodeIntegrity log: ' + $_.Exception.Message) }

Section 'Run the game'
Get-Process 'Graveyard Keeper' -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Process 'steam://rungameid/599140'
W 'Started through Steam, waiting for the process...'
$p = $null
for ($i = 0; $i -lt 90 -and -not $p; $i++) { Start-Sleep 1; $p = Get-Process 'Graveyard Keeper' -ErrorAction SilentlyContinue | Select -First 1 }
if (-not $p) { W 'The game process did not appear within 90 s' }
else {
  W ('Process: ' + $p.Path)
  Start-Sleep 30
  $p.Refresh()
  try {
    $mods = $p.Modules
    W ('Modules loaded: ' + $mods.Count)
    $mods | ? { $_.ModuleName -match 'winhttp|version|doorstop|mono' } | % { W ('  ' + $_.ModuleName + ' -> ' + $_.FileName) }
  } catch { W ('Cannot read modules: ' + $_.Exception.Message) }
  if ($game) {
    foreach ($n in 'BepInEx\LogOutput.log', 'BepInEx\config', 'output_log.txt') { W ('after start, ' + $n + ': ' + $(if (Test-Path -LiteralPath (Join-Path $game $n)) { 'present' } else { 'MISSING' })) }
    $bl = Join-Path $game 'BepInEx\LogOutput.log'
    if (Test-Path $bl) { Section 'LogOutput.log (first 60 lines)'; Get-Content $bl -TotalCount 60 | % { W $_ } }
    Get-ChildItem -LiteralPath $game -Filter 'preloader_*.log' -ErrorAction SilentlyContinue | % { Section $_.Name; Get-Content $_.FullName -TotalCount 60 | % { W $_ } }
  }
}

$pl = Join-Path $env:USERPROFILE 'AppData\LocalLow\Lazy Bear Games\Graveyard Keeper\Player.log'
if (Test-Path $pl) { Section 'Player.log (first 40 lines)'; Get-Content $pl -TotalCount 40 | % { W $_ } }

$log | Set-Content -LiteralPath $out -Encoding UTF8
W ''
W ('Saved to ' + $out)
