param(
    [string]$GamePath = "",
    [switch]$Elevated
)

$ErrorActionPreference = "Stop"
$DefaultGamePath = "C:\Program Files (x86)\Steam\steamapps\common\GRID Autosport"
$ScriptPath = $PSCommandPath
$LogPath = Join-Path (Split-Path -Parent $ScriptPath) "elevate.log"

# Clear Mark-of-the-Web on extracted files so SmartScreen does not block the server executable
try {
    Get-ChildItem -LiteralPath (Split-Path -Parent $ScriptPath) -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue
} catch { }

function Write-Log([string]$Message) {
    try {
        Add-Content -LiteralPath $LogPath -Value ("{0:HH:mm:ss} restore: {1}" -f (Get-Date), $Message)
    } catch { }
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Resolve-DefaultGamePath {
    $candidates = New-Object System.Collections.Generic.List[string]
    $steamRoot = $null
    try {
        $steamKey = Get-ItemProperty -Path "HKCU:\Software\Valve\Steam" -Name "SteamPath" -ErrorAction Stop
        if ($steamKey.SteamPath) {
            $steamRoot = $steamKey.SteamPath -replace '/', '\'
        }
    } catch { }
    if ($steamRoot) {
        $candidates.Add((Join-Path $steamRoot "steamapps\common\GRID Autosport")) | Out-Null
        $vdf = Join-Path $steamRoot "steamapps\libraryfolders.vdf"
        if (Test-Path -LiteralPath $vdf) {
            $text = [IO.File]::ReadAllText($vdf)
            foreach ($match in [regex]::Matches($text, '"path"\s+"([^"]+)"')) {
                $library = $match.Groups[1].Value -replace '\\\\', '\'
                $candidates.Add((Join-Path $library "steamapps\common\GRID Autosport")) | Out-Null
            }
        }
    }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Container) {
            return $candidate
        }
    }
    return $DefaultGamePath
}

if ([string]::IsNullOrWhiteSpace($GamePath)) {
    $GamePath = Resolve-DefaultGamePath
}

$isAdmin = Test-IsAdministrator
Write-Log ("start pid={0} isAdmin={1} elevatedFlag={2} gamePath={3}" -f $PID, $isAdmin, $Elevated, $GamePath)

if (-not $isAdmin -and -not $Elevated) {
    Write-Host "Requesting Administrator permission..."
    Write-Log "not elevated, requesting elevation"
    $powershellPath = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`" -GamePath `"$GamePath`" -Elevated"
    try {
        $p = Start-Process -FilePath $powershellPath -ArgumentList $argLine -Verb RunAs -PassThru -ErrorAction Stop
        Write-Log ("elevation accepted, child pid={0}" -f $p.Id)
    } catch {
        Write-Log ("elevation FAILED: {0}" -f $_.Exception.Message)
        Write-Host "Could not request Administrator permission automatically."
        Write-Host "Right-click this file and choose 'Run as administrator'."
        Start-Sleep -Seconds 6
    }
    exit 0
}

try {
    Write-Host "EgoNet Revival - GRID Autosport restore"
    Write-Log "restore body started"

    $runningGame = Get-Process -Name "GRIDAutosport", "GRIDAutosport_avx" -ErrorAction SilentlyContinue
    if ($runningGame) {
        Write-Host "Closing GRID Autosport..."
        $runningGame | Stop-Process -Force
        Start-Sleep -Seconds 2
    }

    foreach ($name in @("GRIDAutosport.exe", "GRIDAutosport_avx.exe")) {
        $exe = Join-Path $GamePath $name
        $bak = "$exe.racenet-original.bak"
        if (Test-Path -LiteralPath $bak) {
            Copy-Item -LiteralPath $bak -Destination $exe -Force
            Remove-Item -LiteralPath $bak -Force
            Write-Host "$name restored from backup."
            Write-Log ("{0} restored from backup" -f $name)
        } else {
            Write-Host "${name}: no backup found, skipped."
            Write-Log ("{0}: no backup found, skipped" -f $name)
        }
    }

    $hostsPath = Join-Path $env:SystemRoot "System32\drivers\etc\hosts"
    $hostsItem = Get-Item -LiteralPath $hostsPath -ErrorAction Stop
    if (($hostsItem.Attributes -band [IO.FileAttributes]::ReadOnly) -ne 0) {
        $hostsItem.Attributes = $hostsItem.Attributes -band (-bnot [IO.FileAttributes]::ReadOnly)
    }
    $lines = [IO.File]::ReadAllLines($hostsPath)
    $out = New-Object System.Collections.Generic.List[string]
    $skip = $false
    foreach ($line in $lines) {
        $trimmed = $line.Trim()
        if ($trimmed -eq "# EgoNet Revival GRID Autosport") { $skip = $true; continue }
        if ($skip) {
            if ($trimmed -eq "" -or $trimmed.StartsWith("#")) { $skip = $false } else { continue }
        }
        $out.Add($line) | Out-Null
    }
    [IO.File]::WriteAllLines($hostsPath, [string[]]$out.ToArray(), [Text.Encoding]::ASCII)
    ipconfig /flushdns | Out-Null
    Write-Host "Hosts entries removed. DNS cache flushed."
    Write-Host "Done. GRID Autosport executables are back to the original state."
    Write-Log "done"
} catch {
    Write-Log ("FAILED: {0}" -f $_.Exception.Message)
    Write-Host "Restore failed: $($_.Exception.Message)"
    if ($Elevated) {
        Read-Host "Press Enter to close" | Out-Null
    }
    exit 1
}

if ($Elevated) {
    Read-Host "Press Enter to close" | Out-Null
}
