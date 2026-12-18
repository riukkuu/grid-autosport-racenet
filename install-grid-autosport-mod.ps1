param(
    [string]$Server = "127.0.0.1",
    [string]$GamePath = "",
    [switch]$Elevated
)

$ErrorActionPreference = "Stop"

$DefaultServer = "127.0.0.1"
$DefaultGamePath = "C:\Program Files (x86)\Steam\steamapps\common\GRID Autosport"
$ExpectedRootCertificateLength = 1003

if ([string]::IsNullOrWhiteSpace($Server)) {
    $Server = $DefaultServer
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

$ScriptPath = $PSCommandPath
$LogPath = Join-Path (Split-Path -Parent $ScriptPath) "elevate.log"

# Clear Mark-of-the-Web on extracted files so SmartScreen does not block the server executable
try {
    Get-ChildItem -LiteralPath (Split-Path -Parent $ScriptPath) -Recurse -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue
} catch { }

function Write-Log([string]$Message) {
    try {
        Add-Content -LiteralPath $LogPath -Value ("{0:HH:mm:ss} install: {1}" -f (Get-Date), $Message)
    } catch { }
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

$isAdmin = Test-IsAdministrator
Write-Log ("start pid={0} isAdmin={1} elevatedFlag={2} server={3} gamePath={4}" -f $PID, $isAdmin, $Elevated, $Server, $GamePath)

if (-not $isAdmin -and -not $Elevated) {
    Write-Host "Requesting Administrator permission..."
    Write-Log "not elevated, requesting elevation"
    $powershellPath = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`" -Server `"$Server`" -GamePath `"$GamePath`" -Elevated"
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

Write-Log "install body started"

function Fail([string]$Message) {
    Write-Error $Message
    exit 1
}

function Test-BytesEqual([byte[]]$Left, [byte[]]$Right) {
    if ($Left.Length -ne $Right.Length) {
        return $false
    }

    for ($index = 0; $index -lt $Left.Length; $index++) {
        if ($Left[$index] -ne $Right[$index]) {
            return $false
        }
    }

    return $true
}

function Get-DerSequenceLength([byte[]]$Bytes, [int]$Offset) {
    if ($Bytes[$Offset] -ne 0x30 -or $Offset + 1 -ge $Bytes.Length) {
        return $null
    }

    $marker = [int]$Bytes[$Offset + 1]
    if (($marker -band 0x80) -eq 0) {
        return 2 + $marker
    }

    $lengthBytes = $marker -band 0x7f
    if ($lengthBytes -le 0 -or $lengthBytes -gt 4 -or $Offset + 2 + $lengthBytes -gt $Bytes.Length) {
        return $null
    }

    $length = 0
    for ($index = 0; $index -lt $lengthBytes; $index++) {
        $length = ($length -shl 8) -bor [int]$Bytes[$Offset + 2 + $index]
    }

    return 2 + $lengthBytes + $length
}

function Test-ContainsAscii([byte[]]$Bytes, [string]$Text) {
    $pattern = [Text.Encoding]::ASCII.GetBytes($Text)
    if ($Bytes.Length -lt $pattern.Length) {
        return $false
    }

    for ($offset = 0; $offset -le $Bytes.Length - $pattern.Length; $offset++) {
        $matched = $true
        for ($index = 0; $index -lt $pattern.Length; $index++) {
            if ($Bytes[$offset + $index] -ne $pattern[$index]) {
                $matched = $false
                break
            }
        }

        if ($matched) {
            return $true
        }
    }

    return $false
}

function Find-CodemastersRootCertificates([byte[]]$Bytes) {
    $results = New-Object System.Collections.Generic.List[object]

    for ($offset = 0; $offset -lt $Bytes.Length - 8; $offset++) {
        if ($Bytes[$offset] -ne 0x30) {
            continue
        }

        $length = Get-DerSequenceLength -Bytes $Bytes -Offset $offset
        if ($null -eq $length -or $length -lt 256 -or $length -gt 8192 -or $offset + $length -gt $Bytes.Length) {
            continue
        }

        $candidateBytes = New-Object byte[] $length
        [Array]::Copy($Bytes, $offset, $candidateBytes, 0, $length)

        if (-not (Test-ContainsAscii -Bytes $candidateBytes -Text "Codemasters")) {
            continue
        }

        try {
            $certificate = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 -ArgumentList @(,$candidateBytes)
        }
        catch {
            continue
        }

        if ($certificate.Subject.IndexOf("CN=Codemasters Online Root CA", [StringComparison]::OrdinalIgnoreCase) -ge 0 `
            -and $certificate.Subject.IndexOf("OU=Codemasters Online", [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            $results.Add([pscustomobject]@{
                Offset = $offset
                Bytes = $candidateBytes
                Certificate = $certificate
            }) | Out-Null

            $offset += $length - 1
        }
    }

    return $results
}

function Patch-Executable([string]$ExecutablePath, [byte[]]$RootBytes) {
    if (-not (Test-Path -LiteralPath $ExecutablePath)) {
        Write-Host "Skipping missing file: $ExecutablePath"
        return
    }

    Write-Host "Patching $([IO.Path]::GetFileName($ExecutablePath))..."
    $bytes = [IO.File]::ReadAllBytes($ExecutablePath)
    $candidates = Find-CodemastersRootCertificates -Bytes $bytes

    if ($candidates.Count -eq 0) {
        Write-Host "$([IO.Path]::GetFileName($ExecutablePath)): Codemasters root CA not found."
        return
    }

    $changed = $false
    foreach ($candidate in $candidates) {
        if (Test-BytesEqual -Left $candidate.Bytes -Right $RootBytes) {
            Write-Host "$([IO.Path]::GetFileName($ExecutablePath)): already patched at 0x$($candidate.Offset.ToString('x'))."
            continue
        }

        if ($candidate.Bytes.Length -ne $RootBytes.Length) {
            Fail "$([IO.Path]::GetFileName($ExecutablePath)): embedded certificate length is $($candidate.Bytes.Length), but server root certificate is $($RootBytes.Length)."
        }

        $backupPath = "$ExecutablePath.racenet-original.bak"
        if (-not (Test-Path -LiteralPath $backupPath)) {
            Copy-Item -LiteralPath $ExecutablePath -Destination $backupPath
            Write-Host "$([IO.Path]::GetFileName($ExecutablePath)): backup written."
        }

        [Array]::Copy($RootBytes, 0, $bytes, $candidate.Offset, $RootBytes.Length)
        $changed = $true
        Write-Host "$([IO.Path]::GetFileName($ExecutablePath)): patched at 0x$($candidate.Offset.ToString('x'))."
    }

    if ($changed) {
        [IO.File]::WriteAllBytes($ExecutablePath, $bytes)
    }
}

Write-Host "EgoNet Revival - GRID Autosport installer"
Write-Host "Server: $Server"
Write-Host "Game path: $GamePath"

if (-not (Test-Path -LiteralPath $GamePath -PathType Container)) {
    Fail "Game folder not found: $GamePath"
}

$runningGame = Get-Process -Name "GRIDAutosport", "GRIDAutosport_avx" -ErrorAction SilentlyContinue
if ($runningGame) {
    Write-Host "Closing GRID Autosport before patching..."
    $runningGame | Stop-Process -Force
    Start-Sleep -Seconds 2
}

$hostNames = @(
    "prod.egonet.codemasters.com",
    "egonet.codemasters.com",
    "racenet.codemasters.com",
    "api.racenet.codemasters.com"
)

$hostsPath = Join-Path $env:SystemRoot "System32\drivers\etc\hosts"
$hostsItem = Get-Item -LiteralPath $hostsPath -ErrorAction Stop
if (($hostsItem.Attributes -band [IO.FileAttributes]::ReadOnly) -ne 0) {
    $hostsItem.Attributes = $hostsItem.Attributes -band (-bnot [IO.FileAttributes]::ReadOnly)
}

$existingHosts = [IO.File]::ReadAllLines($hostsPath)
$cleanHosts = New-Object System.Collections.Generic.List[string]

foreach ($line in $existingHosts) {
    $trimmed = $line.Trim()
    if ($trimmed -eq "# EgoNet Revival GRID Autosport") {
        continue
    }

    if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed.StartsWith("#")) {
        $cleanHosts.Add($line) | Out-Null
        continue
    }

    $parts = $trimmed -split "\s+"
    if ($parts.Length -ge 2 -and $hostNames -contains $parts[1].ToLowerInvariant()) {
        continue
    }

    $cleanHosts.Add($line) | Out-Null
}

$cleanHosts.Add("") | Out-Null
$cleanHosts.Add("# EgoNet Revival GRID Autosport") | Out-Null
foreach ($hostName in $hostNames) {
    $cleanHosts.Add("$Server $hostName") | Out-Null
}

[IO.File]::WriteAllLines($hostsPath, [string[]]$cleanHosts.ToArray(), [Text.Encoding]::ASCII)
Write-Host "Windows hosts file updated."

ipconfig /flushdns | Out-Null
Write-Host "DNS cache flushed."

$downloadDirectory = Join-Path $env:TEMP "egonet-revival"
New-Item -ItemType Directory -Path $downloadDirectory -Force | Out-Null
$certificatePath = Join-Path $downloadDirectory "codemasters-local-root-ca.cer"
$certificateUrl = "http://$Server/racenet-root-ca.cer"

Write-Host "Downloading root certificate from $certificateUrl"
Invoke-WebRequest -Uri $certificateUrl -OutFile $certificatePath -UseBasicParsing

$rootBytes = [IO.File]::ReadAllBytes($certificatePath)
if ($rootBytes.Length -ne $ExpectedRootCertificateLength) {
    Fail "Server root certificate must be $ExpectedRootCertificateLength bytes for in-place patching, but it is $($rootBytes.Length) bytes."
}

certutil -addstore -f Root $certificatePath | Out-Host
certutil -urlcache * delete | Out-Null
Write-Host "Root certificate installed."

Write-Host "Patching game executables..."
Patch-Executable -ExecutablePath (Join-Path $GamePath "GRIDAutosport.exe") -RootBytes $rootBytes
Patch-Executable -ExecutablePath (Join-Path $GamePath "GRIDAutosport_avx.exe") -RootBytes $rootBytes

Write-Host "Testing HTTPS health endpoint..."
& curl.exe -fsS --ssl-no-revoke "https://prod.egonet.codemasters.com/health" | Out-Host

Write-Host ""
Write-Host "Done. Open GRID Autosport and enter RaceNet > Challenges."
Write-Log "done"

if ($Elevated) {
    Read-Host "Press Enter to close" | Out-Null
}
