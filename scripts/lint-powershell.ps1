<#
.SYNOPSIS
Lint every PowerShell script in the repository with PSScriptAnalyzer.

.DESCRIPTION
Runs the default rules at Warning and Error severity, plus the compatibility
rules for Windows PowerShell 5.1 and PowerShell 7 on Windows, because
scripts/setup.ps1 has to run on a fresh Windows install that only has 5.1.
Run it with `just lint-powershell`. Without PSScriptAnalyzer it explains how to
install it and exits 0, except in CI (CI is set), where it fails: the GitHub
runners ship the module.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

if (-not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
    if ($env:CI) {
        throw 'PSScriptAnalyzer is not installed on this runner.'
    }
    Write-Host 'PSScriptAnalyzer is not installed: skipping the PowerShell lint.'
    Write-Host 'Install it with: Install-Module PSScriptAnalyzer -Scope CurrentUser'
    exit 0
}

$root = Split-Path -Parent $PSScriptRoot
$settings = @{
    Severity     = @('Error', 'Warning')
    # These are interactive setup scripts: writing to the host is the point.
    ExcludeRules = @('PSAvoidUsingWriteHost')
    Rules        = @{
        PSUseCompatibleSyntax   = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.0')
        }
        PSUseCompatibleCommands = @{
            Enable         = $true
            TargetProfiles = @(
                'win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework',
                'win-4_x64_10.0.18362.0_7.0.0_x64_3.1.2_core'
            )
        }
        PSUseCompatibleTypes    = @{
            Enable         = $true
            TargetProfiles = @(
                'win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework',
                'win-4_x64_10.0.18362.0_7.0.0_x64_3.1.2_core'
            )
        }
    }
}

$files = Get-ChildItem -Path $root -Recurse -File -Include '*.ps1', '*.psm1', '*.psd1' |
    Where-Object { $_.FullName -notmatch '[\\/](\.git|node_modules|dist|bin)[\\/]' }

$findings = @($files | ForEach-Object { Invoke-ScriptAnalyzer -Path $_.FullName -Settings $settings })
if ($findings.Count -gt 0) {
    $findings | Format-Table -AutoSize -Property Severity, RuleName, ScriptName, Line, Message | Out-String -Width 200 | Write-Host
    throw "PSScriptAnalyzer reported $($findings.Count) finding(s)."
}
Write-Host "PSScriptAnalyzer: $($files.Count) file(s), no findings."
