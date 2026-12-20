[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[0-9a-fA-F]{40}([0-9a-fA-F]{24})?$')]
    [string] $AuthSubkey,

    [string[]] $Distributions = @('FedoraLinux-45', 'Ubuntu')
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-Native {
    param([string] $File, [string[]] $Arguments)

    & $File @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$File failed with exit code $LASTEXITCODE."
    }
}

function Find-GnuPG {
    $directories = @(
        (Join-Path ${env:ProgramFiles(x86)} 'GnuPG\bin'),
        (Join-Path $env:ProgramFiles 'GnuPG\bin')
    )
    foreach ($directory in $directories) {
        if ((Test-Path (Join-Path $directory 'gpg.exe')) -and
            (Test-Path (Join-Path $directory 'gpgconf.exe'))) {
            return $directory
        }
    }
    throw 'Gpg4win executables were not found in the standard installation directories.'
}

function Get-AuthKeygrip {
    param([string] $Gpg, [string] $Identifier)

    $records = & $Gpg --batch --with-colons --with-keygrip --list-secret-keys
    if ($LASTEXITCODE -ne 0) {
        throw "gpg failed to list secret keys (exit code $LASTEXITCODE)."
    }

    $matchingKeys = @()
    $subkey = $null
    foreach ($line in @($records) + @('sec:')) {
        $fields = $line -split ':'
        switch ($fields[0]) {
            { $_ -eq 'sec' -or $_ -eq 'ssb' } {
                if ($null -ne $subkey -and $subkey.Auth -and
                    $subkey.Grip -and $subkey.Fingerprint -and
                    ($subkey.Grip -eq $Identifier -or $subkey.Fingerprint -eq $Identifier)) {
                    $matchingKeys += $subkey
                }
                $subkey = $null
                if ($fields[0] -eq 'ssb' -and $fields.Count -gt 11 -and
                    $fields[11] -cmatch 'a' -and $fields[1] -notmatch '^[redi]$') {
                    $subkey = @{ Auth = $true; Fingerprint = ''; Grip = '' }
                }
            }
            'fpr' {
                if ($null -ne $subkey -and $fields.Count -gt 9) {
                    $subkey.Fingerprint = $fields[9]
                }
            }
            'grp' {
                if ($null -ne $subkey -and $fields.Count -gt 9) {
                    $subkey.Grip = $fields[9]
                }
            }
        }
    }
    if ($matchingKeys.Count -ne 1) {
        throw 'AuthSubkey must match exactly one usable authentication subkey in the Gpg4win secret keyring.'
    }
    return $matchingKeys[0]
}

function Add-ConfigLine {
    param([string] $Path, [string] $Line, [string] $Pattern)

    $lines = @()
    if (Test-Path $Path) {
        $lines = @(Get-Content -LiteralPath $Path)
    }
    if (-not ($lines | Where-Object { $_ -match $Pattern })) {
        $prefix = ''
        if (Test-Path $Path) {
            $content = [System.IO.File]::ReadAllBytes($Path)
            if ($content.Length -gt 0 -and $content[-1] -ne 10) {
                $prefix = [Environment]::NewLine
            }
        }
        [System.IO.File]::AppendAllText($Path, $prefix + $Line + [Environment]::NewLine)
    }
}

function Copy-Npiperelay {
    param([string] $Source, [string] $Destination)

    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        throw "WinGet's npiperelay link was not found at $Source."
    }
    $target = (Get-Item -LiteralPath $Source).Target
    if ($target) {
        if ([System.IO.Path]::IsPathRooted($target)) {
            $Source = $target
        }
        else {
            $Source = [System.IO.Path]::GetFullPath((Join-Path (Split-Path $Source) $target))
        }
    }
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        throw "The npiperelay executable was not found at $Source."
    }
    New-Item -ItemType Directory -Force -Path (Split-Path $Destination) | Out-Null
    Copy-Item -LiteralPath $Source -Destination $Destination -Force
}

$principal = New-Object Security.Principal.WindowsPrincipal(
    [Security.Principal.WindowsIdentity]::GetCurrent()
)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script in an elevated PowerShell session for the Windows user who will use WSL.'
}

$winget = (Get-Command winget.exe -ErrorAction Stop).Source
Invoke-Native $winget @('configure', '--file', (Join-Path $PSScriptRoot 'configuration.winget'))
Copy-Npiperelay (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\npiperelay.exe') `
                (Join-Path $env:LOCALAPPDATA 'Programs\npiperelay\npiperelay.exe')

$restartRequired = $false
foreach ($feature in @('Microsoft-Windows-Subsystem-Linux', 'VirtualMachinePlatform')) {
    $state = Get-WindowsOptionalFeature -Online -FeatureName $feature
    if ($state.State -eq 'EnablePending') {
        $restartRequired = $true
    }
    elseif ($state.State -ne 'Enabled') {
        Enable-WindowsOptionalFeature -Online -FeatureName $feature -All -NoRestart | Out-Null
        $restartRequired = $true
    }
}
if ($restartRequired) {
    Write-Warning 'Windows features were enabled. Restart Windows, then rerun this script.'
    exit 3010
}

$wsl = Join-Path $env:SystemRoot 'System32\wsl.exe'
& $wsl --version | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host 'Installing the current WSL runtime. A reboot may be required.'
    & $wsl --install --no-distribution
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 3010) {
        throw "WSL installation failed with exit code $LASTEXITCODE."
    }
    Write-Warning 'Restart Windows if requested by WSL, then rerun this script.'
    exit 3010
}

$lxss = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss'
$installed = @()
if (Test-Path $lxss) {
    $installed = @(Get-ChildItem $lxss | ForEach-Object {
        (Get-ItemProperty -LiteralPath $_.PSPath).DistributionName
    })
}
$newDistributions = @()
foreach ($distribution in $Distributions) {
    if ($installed -notcontains $distribution) {
        Invoke-Native $wsl @('--install', '--distribution', $distribution, '--no-launch')
        $newDistributions += $distribution
    }
}
if ($newDistributions.Count -gt 0) {
    Write-Warning "Initialize these distributions with 'wsl -d NAME', create their Linux users, then rerun: $($newDistributions -join ', ')."
    exit 2
}

$gnupg = Find-GnuPG
$gpg = Join-Path $gnupg 'gpg.exe'
$gpgconf = Join-Path $gnupg 'gpgconf.exe'
$authKey = Get-AuthKeygrip $gpg $AuthSubkey
$keygrip = $authKey.Grip
$gpgHome = & $gpgconf --list-dirs homedir
if ($LASTEXITCODE -ne 0 -or -not $gpgHome) {
    throw 'Could not determine the GnuPG home directory.'
}
New-Item -ItemType Directory -Force -Path $gpgHome | Out-Null
Add-ConfigLine (Join-Path $gpgHome 'gpg-agent.conf') 'enable-win32-openssh-support' '^\s*enable-win32-openssh-support\s*(#.*)?$'
Add-ConfigLine (Join-Path $gpgHome 'sshcontrol') $keygrip "^\s*$keygrip(\s|$)"

$service = Get-Service -Name ssh-agent -ErrorAction SilentlyContinue
if ($null -ne $service) {
    if ($service.Status -ne 'Stopped') {
        Stop-Service -Name ssh-agent
    }
    Set-Service -Name ssh-agent -StartupType Disabled
}
Invoke-Native $gpgconf @('--kill', 'gpg-agent')
Invoke-Native $gpgconf @('--launch', 'gpg-agent')

Write-Host 'Windows setup complete. Configure and install envconf in each WSL distribution.'