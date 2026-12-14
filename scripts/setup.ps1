<#
.SYNOPSIS
Set up a native Windows dev station for this repository.

.DESCRIPTION
Installs what is missing with winget: Go, Git and just, and on request a C
compiler (WinLibs GCC) so tests can run with the race detector. Any Go release
from 1.21 on is enough: go.mod's toolchain line makes the go command download
the exact release this module builds with, checksum-verified. Without winget,
just is downloaded from its official release at a pinned version and checked
against a pinned SHA-256. Safe to run again: it only installs what is missing.

On WSL, macOS or Linux, run scripts/setup.sh instead.

Runs in Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII: 5.1
reads a file without a byte-order mark in the system code page.

.PARAMETER Check
Report what is installed and what is missing; change nothing.

.PARAMETER Yes
Do not ask before installing.

.PARAMETER NoTools
Skip building the pinned Go tools at the end.

.PARAMETER WithCompiler
Also install a C compiler (WinLibs GCC, about 250 MB) for the race detector.

.EXAMPLE
powershell -ExecutionPolicy Bypass -File scripts/setup.ps1
#>
[CmdletBinding()]
param(
    [switch]$Check,
    [switch]$Yes,
    [switch]$NoTools,
    [switch]$WithCompiler
)

Set-StrictMode -Version 3.0
# Not 'Stop': Windows PowerShell 5.1 turns a native command's stderr into error
# records when its own stderr is redirected (as in CI), and Stop would end the
# script on the first "go: downloading" line. Native exit codes are checked
# explicitly, and the cmdlets that matter pass -ErrorAction Stop.
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

# just: bump the version and both hashes together, copying the hashes from the
# release's SHA256SUMS (https://github.com/casey/just/releases).
$JustVersion = '1.59.0'
$JustMinVersion = '1.56.0'
$JustSha256 = @{
    'x86_64-pc-windows-msvc'  = '9c5463e2d0974e31bee71346aa5cbf19167de1585a4abc1bae7b3b04604ea9c0'
    'aarch64-pc-windows-msvc' = 'a72808bc8f8028c25aaae87cf26405d2bd85d2769a779380b344c69607216971'
}

$IsWindowsHost = ($PSVersionTable.PSVersion.Major -lt 6) -or $IsWindows
if (-not $IsWindowsHost) {
    Write-Host 'This script is for native Windows. On macOS, Linux or WSL run: scripts/setup.sh'
    exit 1
}

Set-Location -Path (Split-Path -Parent $PSScriptRoot) -ErrorAction Stop

function Write-Status([string]$Mark, [string]$Name, [string]$Detail) {
    Write-Host ('  [{0}] {1,-11} {2}' -f $Mark, $Name, $Detail)
}

function Test-Command([string]$Name) {
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function ConvertTo-Version([string]$Text) {
    $parts = @(($Text -replace '[^0-9.].*$', '').Split('.') | Where-Object { $_ -ne '' })
    while ($parts.Count -lt 3) { $parts += '0' }
    return [version]($parts[0..2] -join '.')
}

function Test-VersionAtLeast([string]$Have, [string]$Want) {
    return (ConvertTo-Version $Have) -ge (ConvertTo-Version $Want)
}

function Get-GoVersion {
    return ((& go env GOVERSION) -replace '^go', '').Trim()
}

function Get-JustVersion {
    return ((& just --version) -split ' ')[1]
}

# Picks up PATH changes an installer made, without opening a new terminal.
function Sync-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = (@($machine, $user) | Where-Object { $_ }) -join ';'
}

# The machine's own architecture, which an emulated (x64 on Arm) shell's
# PROCESSOR_ARCHITECTURE would misreport.
function Get-OSArchitecture {
    $arch = $env:PROCESSOR_ARCHITECTURE
    try {
        $key = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
        $arch = (Get-ItemProperty -Path $key -Name PROCESSOR_ARCHITECTURE -ErrorAction Stop).PROCESSOR_ARCHITECTURE
    } catch {
        Write-Verbose "Falling back to PROCESSOR_ARCHITECTURE=$arch"
    }
    if ($arch -eq 'ARM64') { return 'Arm64' }
    return 'X64'
}

function Test-Prerequisite {
    $missing = $false
    Write-Host 'Required:'
    if (Test-Command go) {
        $v = Get-GoVersion
        $toolchain = (Select-String -Path go.mod -Pattern '^toolchain go(.+)$').Matches[0].Groups[1].Value
        if (Test-VersionAtLeast $v '1.21') {
            Write-Status 'ok' 'go' "go$v (this module builds with go$toolchain, fetched on demand)"
        } else {
            Write-Status '!!' 'go' "go$v is older than 1.21, which cannot fetch the toolchain go.mod pins"
            $missing = $true
        }
    } else {
        Write-Status '!!' 'go' 'not found'
        $missing = $true
    }
    if (Test-Command git) {
        Write-Status 'ok' 'git' (((& git --version) -split ' ')[2])
    } else {
        Write-Status '!!' 'git' 'not found'
        $missing = $true
    }
    if (Test-Command just) {
        $v = Get-JustVersion
        if (Test-VersionAtLeast $v $JustMinVersion) {
            Write-Status 'ok' 'just' $v
        } else {
            Write-Status '!!' 'just' "$v is older than $JustMinVersion"
            $missing = $true
        }
    } else {
        Write-Status '!!' 'just' 'not found'
        $missing = $true
    }

    Write-Host 'Recommended:'
    if ((Test-Command go) -and ((& go env CGO_ENABLED) -eq '1')) {
        if ((Get-OSArchitecture) -eq 'Arm64') {
            Write-Status '--' 'cgo' 'available, but Windows on Arm has no race detector'
        } else {
            Write-Status 'ok' 'cgo' 'tests run with the race detector'
        }
    } else {
        Write-Status '--' 'cgo' 'no C compiler found: tests run without the race detector (-WithCompiler)'
    }
    foreach ($tool in @(
            @{ Name = 'pwsh'; Hint = 'not found (optional: winget install Microsoft.PowerShell)' },
            @{ Name = 'shellcheck'; Hint = 'not found (winget install koalaman.shellcheck)' },
            @{ Name = 'uv'; Hint = 'not found (just zizmor and pre-commit use it; see docs/dev-setup.md)' },
            @{ Name = 'gopls'; Hint = 'not found (just lsp)' },
            @{ Name = 'gh'; Hint = 'not found (winget install GitHub.cli)' },
            @{ Name = 'claude'; Hint = 'not found (https://code.claude.com)' }
        )) {
        if (Test-Command $tool.Name) {
            Write-Status 'ok' $tool.Name 'installed'
        } else {
            Write-Status '--' $tool.Name $tool.Hint
        }
    }
    if (Test-Command git) {
        $autocrlf = (& git config --get core.autocrlf)
        if ($autocrlf -eq 'true') {
            Write-Status '--' 'autocrlf' 'core.autocrlf=true: .gitattributes keeps this repo LF, but tools outside git may not'
        }
    }
    return (-not $missing)
}

if ($Check) {
    if (Test-Prerequisite) { exit 0 }
    Write-Host ''
    Write-Host 'Install what is missing with: powershell -ExecutionPolicy Bypass -File scripts/setup.ps1'
    exit 1
}

$AssumeYes = $Yes.IsPresent

function Confirm-Step([string]$Question) {
    if ($AssumeYes) { return $true }
    if (-not [Environment]::UserInteractive -or [Console]::IsInputRedirected) {
        Write-Host 'Not interactive: re-run with -Yes to install without asking.'
        exit 1
    }
    $answer = Read-Host "$Question [y/N]"
    return ($answer -match '^(y|yes)$')
}

function Install-WingetPackage([string]$Id) {
    Write-Host "winget install $Id"
    & winget install --id $Id --exact --source winget --silent --accept-package-agreements --accept-source-agreements
    # -1978335189 is APPINSTALLER_CLI_ERROR_UPDATE_NOT_APPLICABLE: already installed.
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne -1978335189) {
        throw "winget install $Id failed with exit code $LASTEXITCODE"
    }
}

function Install-Just {
    $target = if ((Get-OSArchitecture) -eq 'Arm64') { 'aarch64-pc-windows-msvc' } else { 'x86_64-pc-windows-msvc' }
    $url = "https://github.com/casey/just/releases/download/$JustVersion/just-$JustVersion-$target.zip"
    $dir = Join-Path $env:LOCALAPPDATA 'Programs\just'
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
    New-Item -ItemType Directory -Path $tmp -ErrorAction Stop | Out-Null
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $zip = Join-Path $tmp 'just.zip'
        Write-Host "Downloading just $JustVersion ($target)"
        Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -ErrorAction Stop
        $actual = (Get-FileHash -Algorithm SHA256 -Path $zip -ErrorAction Stop).Hash.ToLowerInvariant()
        if ($actual -ne $JustSha256[$target]) {
            throw "just download checksum mismatch: expected $($JustSha256[$target]), got $actual"
        }
        Expand-Archive -Path $zip -DestinationPath $tmp -Force -ErrorAction Stop
        New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null
        Copy-Item -Path (Join-Path $tmp 'just.exe') -Destination $dir -Force -ErrorAction Stop
    } finally {
        Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    }
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (-not (($userPath -split ';') -contains $dir)) {
        [Environment]::SetEnvironmentVariable('Path', (@($userPath, $dir) | Where-Object { $_ }) -join ';', 'User')
    }
    Write-Host "Installed $dir\just.exe (added to your user PATH)"
}

$haveWinget = Test-Command winget
$packages = @()
if (-not (Test-Command git)) { $packages += 'Git.Git' }
if (-not (Test-Command go) -or -not (Test-VersionAtLeast (Get-GoVersion) '1.21')) { $packages += 'GoLang.Go' }
$needJust = -not (Test-Command just) -or -not (Test-VersionAtLeast (Get-JustVersion) $JustMinVersion)
if ($needJust -and $haveWinget) { $packages += 'Casey.Just' }
if ($WithCompiler -and -not (Test-Command gcc)) { $packages += 'BrechtSanders.WinLibs.POSIX.UCRT' }

if ($packages.Count -gt 0) {
    if ($haveWinget) {
        Write-Host ('Will install with winget: ' + ($packages -join ', '))
        if (Confirm-Step 'Continue?') {
            foreach ($id in $packages) { Install-WingetPackage $id }
            Sync-SessionPath
        }
    } else {
        Write-Host 'winget was not found (it ships with App Installer from the Microsoft Store).'
        Write-Host 'Install Git from https://git-scm.com and Go from https://go.dev/dl, then run this again.'
    }
}

if ((-not $haveWinget) -and $needJust) {
    if (Confirm-Step "Install just $JustVersion into $env:LOCALAPPDATA\Programs\just?") {
        Install-Just
        Sync-SessionPath
    }
}

if ((-not $NoTools) -and (Test-Command go) -and (Test-Command just)) {
    Write-Host 'Building the pinned dev tools (the first run takes a few minutes)'
    & just tools
    if ($LASTEXITCODE -ne 0) { throw 'just tools failed' }
}

Write-Host ''
[void](Test-Prerequisite)
Write-Host ''
Write-Host 'Next: just --list, then just check before you push. docs/dev-setup.md has the details.'
Write-Host 'Open a new terminal if a freshly installed command is not found.'
