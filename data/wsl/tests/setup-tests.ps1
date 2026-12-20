$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$source = Join-Path (Split-Path $PSScriptRoot) 'setup.ps1'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$errors)
if ($errors.Count -ne 0) { throw $errors[0] }
foreach ($name in @('Get-AuthKeygrip', 'Add-ConfigLine', 'Copy-Npiperelay')) {
    $definition = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true)
    if ($null -eq $definition) { throw "Missing function $name." }
    Invoke-Expression $definition.Extent.Text
}

$fingerprint = 'A' * 40
$grip = 'B' * 40
$script:records = @(
    'sec:u:255:22:primary:::::::sc:',
    'ssb:u:255:22:subkey:::::::a:',
    "fpr:::::::::$fingerprint`:",
    "grp:::::::::$grip`:"
)
function Test-Gpg {
    $global:LASTEXITCODE = 0
    $script:records
}

if ((Get-AuthKeygrip 'Test-Gpg' $fingerprint).Grip -ne $grip) {
    throw 'Fingerprint lookup failed.'
}
if ((Get-AuthKeygrip 'Test-Gpg' $grip).Fingerprint -ne $fingerprint) {
    throw 'Keygrip lookup failed.'
}
$script:records[1] = 'ssb:r:255:22:subkey:::::::a:'
$rejected = $false
try { Get-AuthKeygrip 'Test-Gpg' $fingerprint } catch { $rejected = $true }
if (-not $rejected) { throw 'Revoked authentication subkey was accepted.' }
$script:records[1] = 'ssb:u:255:22:subkey:::::::s:'
$rejected = $false
try { Get-AuthKeygrip 'Test-Gpg' $fingerprint } catch { $rejected = $true }
if (-not $rejected) { throw 'A non-authentication subkey was accepted.' }

$path = Join-Path ([System.IO.Path]::GetTempPath()) ("envconf-test-" + [guid]::NewGuid())
try {
    [System.IO.File]::WriteAllText($path, '# Existing entry')
    Add-ConfigLine $path $grip "^\s*$grip(\s|$)"
    Add-ConfigLine $path $grip "^\s*$grip(\s|$)"
    $lines = @(Get-Content -LiteralPath $path)
    if ($lines.Count -ne 2 -or $lines[0] -ne '# Existing entry' -or $lines[1] -ne $grip) {
        throw 'Configuration entries were not preserved and added exactly once.'
    }
}
finally {
    if (Test-Path $path) { Remove-Item -LiteralPath $path }
}

$directory = Join-Path ([System.IO.Path]::GetTempPath()) ("envconf-relay-test-" + [guid]::NewGuid())
try {
    New-Item -ItemType Directory -Path $directory | Out-Null
    $source = Join-Path $directory 'winget\npiperelay.exe'
    $destination = Join-Path $directory 'Programs\npiperelay\npiperelay.exe'
    New-Item -ItemType Directory -Path (Split-Path $source) | Out-Null
    [System.IO.File]::WriteAllText($source, 'first version')
    Copy-Npiperelay $source $destination
    if ([System.IO.File]::ReadAllText($destination) -ne 'first version') {
        throw 'Relay was not copied to the stable location.'
    }
    [System.IO.File]::WriteAllText($source, 'updated version')
    Copy-Npiperelay $source $destination
    if ([System.IO.File]::ReadAllText($destination) -ne 'updated version') {
        throw 'Relay copy was not updated on rerun.'
    }
    $rejected = $false
    try { Copy-Npiperelay (Join-Path $directory 'missing.exe') $destination } catch { $rejected = $true }
    if (-not $rejected) { throw 'A missing relay was accepted.' }
}
finally {
    if (Test-Path $directory) { Remove-Item -LiteralPath $directory -Recurse -Force }
}
Write-Host 'PowerShell setup tests passed.'
