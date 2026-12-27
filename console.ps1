# Handle command-line parameters
param(
    [switch]$Version,
    [switch]$v,
    [switch]$Help,
    [switch]$h
)

# Version constant
$script:ConsoleVersion = "1.24.12"

# Detect environment based on script path
$scriptPath = $PSScriptRoot
if ($scriptPath -match '[\\/]_dev[\\/]?$') {
    $script:Environment = "DEV"
    $script:EnvColor = "Yellow"
} elseif ($scriptPath -match '[\\/]_prod[\\/]?$') {
    $script:Environment = "PROD"
    $script:EnvColor = "Green"
} else {
    # Regular users don't need environment indicator
    $script:Environment = ""
    $script:EnvColor = "Gray"
}

# Handle double-dash arguments (--version, --help) by checking $MyInvocation
if ($MyInvocation.Line -match '--version') {
    # Load config to get configVersion
    $configPath = Join-Path $PSScriptRoot "config.json"
    $configVersion = "unknown"
    if (Test-Path $configPath) {
        try {
            $config = Get-Content $configPath -Raw | ConvertFrom-Json
            $configVersion = $config.configVersion
        } catch {
            $configVersion = "error"
        }
    }

    Write-Host ""
    if ($script:Environment) {
        Write-Host "[$script:Environment] " -ForegroundColor $script:EnvColor -NoNewline
    }
    Write-Host "powershell-console" -ForegroundColor Cyan
    Write-Host "  Console version: " -ForegroundColor Gray -NoNewline
    Write-Host $script:ConsoleVersion -ForegroundColor Cyan
    Write-Host "  Config version:  " -ForegroundColor Gray -NoNewline
    Write-Host $configVersion -ForegroundColor Cyan
    Write-Host ""
    exit 0
}

if ($MyInvocation.Line -match '--help') {
    Write-Host ""
    Write-Host "PowerShell Console" -ForegroundColor Cyan
    Write-Host "==================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Usage:" -ForegroundColor Yellow
    Write-Host "  .\console.ps1                Run the interactive console menu"
    Write-Host "  .\console.ps1 --version      Display version information"
    Write-Host "  .\console.ps1 --help         Display this help message"
    Write-Host ""
    Write-Host "Options:" -ForegroundColor Yellow
    Write-Host "  --version, -Version, -v      Show version number"
    Write-Host "  --help, -Help, -h            Show this help message"
    Write-Host ""
    Write-Host "Sponsor: " -ForegroundColor Magenta -NoNewline
    Write-Host "https://github.com/sponsors/Gronsten" -ForegroundColor Blue
    Write-Host ""
    exit 0
}

# Handle -Version or -v flag
if ($Version -or $v) {
    if ($script:Environment) {
        Write-Host "[$script:Environment] " -ForegroundColor $script:EnvColor -NoNewline
    }
    Write-Host "powershell-console version $script:ConsoleVersion" -ForegroundColor Cyan
    exit 0
}

# Handle -Help or -h flag
if ($Help -or $h) {
    Write-Host ""
    Write-Host "PowerShell Console" -ForegroundColor Cyan
    Write-Host "==================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Usage:" -ForegroundColor Yellow
    Write-Host "  .\console.ps1                Run the interactive console menu"
    Write-Host "  .\console.ps1 --version      Display version information"
    Write-Host "  .\console.ps1 --help         Display this help message"
    Write-Host ""
    Write-Host "Options:" -ForegroundColor Yellow
    Write-Host "  --version, -Version, -v      Show version number"
    Write-Host "  --help, -Help, -h            Show this help message"
    Write-Host ""
    Write-Host "Sponsor: " -ForegroundColor Magenta -NoNewline
    Write-Host "https://github.com/sponsors/Gronsten" -ForegroundColor Blue
    Write-Host ""
    exit 0
}

# ==========================================
# CONSOLE INITIALIZATION
# ==========================================

# Save original console state
$script:OriginalOutputEncoding = [Console]::OutputEncoding
$script:OriginalInputEncoding = [Console]::InputEncoding
$script:OriginalPSOutputEncoding = $OutputEncoding

# Set console encoding to UTF-8 for proper character rendering
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding = [System.Text.Encoding]::UTF8

# Set PowerShell output encoding
$OutputEncoding = [System.Text.Encoding]::UTF8

# Don't modify PSStyle.OutputRendering - let it stay as ANSI for Oh-My-Posh compatibility

# Set window title with environment indicator
if ($script:Environment) {
    $host.UI.RawUI.WindowTitle = "Console [$script:Environment] v$script:ConsoleVersion"
} else {
    $host.UI.RawUI.WindowTitle = "Console v$script:ConsoleVersion"
}

# Display startup banner with environment indicator
Write-Host ""
if ($script:Environment) {
    Write-Host "[$script:Environment] " -ForegroundColor $script:EnvColor -NoNewline
}
Write-Host "PowerShell Console " -ForegroundColor Cyan -NoNewline
Write-Host "v$script:ConsoleVersion" -ForegroundColor Gray
Write-Host ""

# Shared AWS credentials INI helpers (named-profile → [default] sync)
$script:AwsCredentialProfileScript = Join-Path $PSScriptRoot "scripts\AwsCredentialProfile.ps1"
if (Test-Path $script:AwsCredentialProfileScript) {
    . $script:AwsCredentialProfileScript
}

# Function to restore console state on exit
function Restore-ConsoleState {
    # Restore original encoding settings
    [Console]::OutputEncoding = $script:OriginalOutputEncoding
    [Console]::InputEncoding = $script:OriginalInputEncoding
    $global:OutputEncoding = $script:OriginalPSOutputEncoding

    # Clear any lingering keyboard buffer
    while ([Console]::KeyAvailable) {
        [Console]::ReadKey($true) | Out-Null
    }

    # Reset console cursor visibility
    [Console]::CursorVisible = $true

    # Write a newline to ensure clean prompt rendering
    Write-Host ""
}

function Reset-ConsoleForMenu {
    <#
    .SYNOPSIS
    Clears direct-console output (winget deployment progress, scoop bars) that can survive Clear-Host.
    #>
    $esc = [char]27
    if ($Host.UI.SupportsVirtualTerminal) {
        [Console]::Out.Write("${esc}[0m${esc}[?25h")
    }
    [Console]::ResetColor()
    while ([Console]::KeyAvailable) {
        [Console]::ReadKey($true) | Out-Null
    }
    try {
        [Console]::Clear()
    }
    catch {
        Clear-Host
    }
    [Console]::CursorVisible = $true
    try {
        $host.UI.RawUI.CursorPosition = New-Object System.Management.Automation.Host.Coordinates 0, 0
    }
    catch {
        # Host may not support cursor positioning
    }
}

# ==========================================
# CONFIGURATION LOADING
# ==========================================

function Import-Configuration {
    $configPath = Join-Path $PSScriptRoot "config.json"
    if (-not (Test-Path $configPath)) {
        throw "Configuration file not found: $configPath"
    }

    try {
        $config = Get-Content $configPath -Raw | ConvertFrom-Json
        return $config
    }
    catch {
        throw "Error loading configuration: $($_.Exception.Message)"
    }
}

function Update-ScriptConfiguration {
    Write-Host "Reloading configuration..." -ForegroundColor Gray
    $script:Config = Import-Configuration
    Write-Host "✓ Configuration reloaded" -ForegroundColor Green
}

function Save-Menu {
    param(
        [string]$MenuTitle,
        [array]$MenuItems
    )

    $configPath = Join-Path $PSScriptRoot "config.json"
    $config = Get-Content $configPath -Raw | ConvertFrom-Json

    # Initialize menus section if it doesn't exist
    if (-not $config.PSObject.Properties['menus']) {
        $config | Add-Member -NotePropertyName 'menus' -NotePropertyValue @{} -Force
    }

    # Convert menu items to saveable format
    $menuData = @()
    foreach ($item in $MenuItems) {
        $text = if ($item -is [string]) { $item } else { $item.Text }
        $action = if ($item -is [hashtable] -and $item.Action) {
            # Store the action as a string representation
            $item.Action.ToString()
        } else {
            ""
        }

        $menuData += @{
            text = $text
            action = $action
        }
    }

    # Save menu to config
    if ($config.menus.PSObject.Properties[$MenuTitle]) {
        $config.menus.$MenuTitle = $menuData
    } else {
        $config.menus | Add-Member -NotePropertyName $MenuTitle -NotePropertyValue $menuData -Force
    }

    # Save back to file
    $config | ConvertTo-Json -Depth 10 | Set-Content $configPath -Encoding UTF8
}

function Get-MenuFromConfig {
    param(
        [string]$MenuTitle,
        [array]$DefaultMenuItems
    )

    # Check if menu exists in config
    if ($script:Config.PSObject.Properties['menus'] -and
        $script:Config.menus.PSObject.Properties[$MenuTitle]) {

        # Load menu from config
        $savedMenu = $script:Config.menus.$MenuTitle
        $menuItems = @()

        foreach ($item in $savedMenu) {
            # Reconstruct menu item with action
            if ($item.action -and $item.action -ne "") {
                $menuItems += New-MenuAction $item.text ([scriptblock]::Create($item.action))
            } else {
                $menuItems += $item.text
            }
        }

        # Check if default menu has new items not in saved config
        # This handles cases where code updates add new menu options
        foreach ($defaultItem in $DefaultMenuItems) {
            $defaultText = $defaultItem.Text
            $existsInSaved = $false

            foreach ($savedItem in $savedMenu) {
                if ($savedItem.text -eq $defaultText) {
                    $existsInSaved = $true
                    break
                }
            }

            # If default item doesn't exist in saved menu, append it
            if (-not $existsInSaved) {
                $menuItems += $defaultItem
            }
        }

        return $menuItems
    }

    # Return default menu if not in config
    return $DefaultMenuItems
}

function Get-AwsAccountMenuOrder {
    <#
    .SYNOPSIS
    Gets the saved menu order for AWS accounts, or returns null if not saved
    #>
    if ($script:Config.PSObject.Properties['awsAccountMenuOrder']) {
        return $script:Config.awsAccountMenuOrder
    }
    return $null
}

function Save-AwsAccountMenuOrder {
    <#
    .SYNOPSIS
    Saves the AWS account menu order to config.json
    .PARAMETER MenuItems
    Array of menu item hashtables with Environment and Role properties
    #>
    param(
        [array]$MenuItems
    )

    $configPath = Join-Path $PSScriptRoot "config.json"
    $config = Get-Content $configPath -Raw | ConvertFrom-Json

    # Build order array from menu items
    # Format: "envKey" or "envKey:Role" for role-specific items
    $orderArray = @()
    foreach ($item in $MenuItems) {
        if ($item.Environment -eq "sync" -or $item.Environment -eq "manual") {
            # Skip special items - they're always added at the end
            continue
        }

        if ($item.Role) {
            $orderArray += "$($item.Environment):$($item.Role)"
        } else {
            $orderArray += $item.Environment
        }
    }

    # Save to config
    if ($config.PSObject.Properties['awsAccountMenuOrder']) {
        $config.awsAccountMenuOrder = $orderArray
    } else {
        $config | Add-Member -NotePropertyName 'awsAccountMenuOrder' -NotePropertyValue $orderArray -Force
    }

    # Save back to file
    $config | ConvertTo-Json -Depth 10 | Set-Content $configPath -Encoding UTF8

    # Reload config
    $script:Config = Import-Configuration
}

function Save-AwsAccountCustomName {
    <#
    .SYNOPSIS
    Saves a custom display name for an AWS account menu item
    .PARAMETER Environment
    The environment key
    .PARAMETER Role
    The role (optional)
    .PARAMETER CustomName
    The custom display text
    #>
    param(
        [string]$Environment,
        [string]$Role,
        [string]$CustomName
    )

    $configPath = Join-Path $PSScriptRoot "config.json"
    $config = Get-Content $configPath -Raw | ConvertFrom-Json

    # Find the environment
    if (-not $config.environments.PSObject.Properties[$Environment]) {
        Write-Warning "Environment '$Environment' not found in config"
        return
    }

    # Initialize customMenuNames if it doesn't exist
    if (-not $config.environments.$Environment.PSObject.Properties['customMenuNames']) {
        $config.environments.$Environment | Add-Member -NotePropertyName 'customMenuNames' -NotePropertyValue @{} -Force
    }

    # Save the custom name
    $key = if ($Role) { $Role } else { "default" }

    if ($config.environments.$Environment.customMenuNames.PSObject.Properties[$key]) {
        $config.environments.$Environment.customMenuNames.$key = $CustomName
    } else {
        $config.environments.$Environment.customMenuNames | Add-Member -NotePropertyName $key -NotePropertyValue $CustomName -Force
    }

    # Save back to file
    $config | ConvertTo-Json -Depth 10 | Set-Content $configPath -Encoding UTF8

    # Reload config
    $script:Config = Import-Configuration
}

function Get-AwsAccountCustomName {
    <#
    .SYNOPSIS
    Gets the custom display name for an AWS account menu item if it exists
    .PARAMETER Environment
    The environment key
    .PARAMETER Role
    The role (optional)
    .RETURNS
    Custom name if exists, otherwise $null
    #>
    param(
        [string]$Environment,
        [string]$Role
    )

    if (-not $script:Config.environments.PSObject.Properties[$Environment]) {
        return $null
    }

    $env = $script:Config.environments.$Environment

    if (-not $env.PSObject.Properties['customMenuNames']) {
        return $null
    }

    $key = if ($Role) { $Role } else { "default" }

    if ($env.customMenuNames.PSObject.Properties[$key]) {
        return $env.customMenuNames.$key
    }

    return $null
}

$script:Config = Import-Configuration


# Dot-source line counter exclusion management functions
$lineCounterExclusionsPath = Join-Path $PSScriptRoot "modules\line-counter\line-counter-exclusions.ps1"
if (Test-Path $lineCounterExclusionsPath) {
    . $lineCounterExclusionsPath
}

# Global variables for connection state
$global:awsInstance = ""
$global:remoteIP = ""
$global:localPort = ""
$global:remotePort = ""
$global:currentAwsEnvironment = ""
$global:currentAwsRegion = ""
# Hashtable to store per-account default instance IDs
$global:accountDefaultInstances = @{}
# Hashtable to store menu position memory (remembers last selected item per menu)
$global:MenuPositionMemory = @{}

# ==========================================
# PACKAGE MANAGER UPDATE AUTOMATION
# ==========================================

function Get-NpmInstallInfo {
    <#
    .SYNOPSIS
    Detects how npm/nodejs is installed and whether npm package updates should be managed.

    .DESCRIPTION
    Returns information about npm installation:
    - IsScoopManaged: Whether npm is installed via Scoop
    - CliVersion: Version from 'npm --version'
    - GlobalVersion: Version from 'npm list -g npm' (if npm is globally installed)
    - ShouldManageNpmPackage: Whether npm package itself should appear in updates

    .EXAMPLE
    $npmInfo = Get-NpmInstallInfo
    if (-not $npmInfo.ShouldManageNpmPackage) {
        # Skip npm package in update list
    }
    #>
    [CmdletBinding()]
    param()

    $result = @{
        IsScoopManaged = $false
        CliVersion = $null
        GlobalVersion = $null
        ShouldManageNpmPackage = $false
        NpmPath = $null
    }

    try {
        # Get npm executable path
        $npmCmd = Get-Command npm -ErrorAction SilentlyContinue
        if (-not $npmCmd) {
            return $result
        }

        $result.NpmPath = $npmCmd.Path

        # Check if npm is installed via Scoop (path contains 'scoop')
        if ($result.NpmPath -match '\\scoop\\') {
            $result.IsScoopManaged = $true
        }

        # Get CLI version (the npm that runs when you type 'npm')
        $result.CliVersion = (npm --version 2>&1).Trim()

        # Check if npm is globally installed as a package
        $npmListOutput = npm list -g npm --depth=0 2>&1 | Out-String
        if ($npmListOutput -match 'npm@([\d\.]+)') {
            $result.GlobalVersion = $matches[1]
        }

        # Determine if we should manage npm package updates
        # Only manage if:
        # 1. NOT Scoop-managed, OR
        # 2. Scoop-managed BUT there's a global override (GlobalVersion exists and differs from CliVersion)
        if (-not $result.IsScoopManaged) {
            # Standalone npm installation - we should manage it
            $result.ShouldManageNpmPackage = $true
        } elseif ($result.GlobalVersion -and $result.GlobalVersion -ne $result.CliVersion) {
            # Scoop-managed but has global override - we should manage the override
            $result.ShouldManageNpmPackage = $true
        } else {
            # Scoop-managed with no override - let Scoop handle it
            $result.ShouldManageNpmPackage = $false
        }

    } catch {
        Write-Host "  ⚠️  Error detecting npm installation: $_" -ForegroundColor Red
    }

    return $result
}

function Test-NpmGlobalUpgradeResolvable {
    <#
    .SYNOPSIS
    Dry-runs a global npm install to detect registry gaps (e.g. latest on npmjs not mirrored in JFrog).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageName,

        [Parameter(Mandatory = $true)]
        [string]$NewVersion
    )

    $spec = "${PackageName}@${NewVersion}"
    $output = npm install -g $spec --dry-run 2>&1 | Out-String

    if ($LASTEXITCODE -ne 0 -or $output -match 'npm error code ETARGET|No matching version found') {
        $reason = 'dependency version not available in configured npm registry'
        if ($output -match 'No matching version found for ([^\r\n]+)\.') {
            $reason = "missing in registry: $($Matches[1])"
        }
        return @{ Ok = $false; Reason = $reason }
    }

    return @{ Ok = $true; Reason = $null }
}

function Test-IsElevatedAdmin {
    [CmdletBinding()]
    param()

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-WingetUnelevatedUpgradeIds {
    <#
    .SYNOPSIS
    Winget package IDs that must be upgraded from a non-elevated shell (portable / elevationProhibited).
    #>
    [CmdletBinding()]
    param()

    $defaults = @('spacelift-io.spacectl')
    if ($script:Config.PSObject.Properties['packageManager'] -and
        $script:Config.packageManager.PSObject.Properties['wingetUnelevatedUpgradeIds']) {
        $configured = @($script:Config.packageManager.wingetUnelevatedUpgradeIds)
        if ($configured.Count -gt 0) {
            return $configured
        }
    }
    return $defaults
}

function Get-WingetUnelevatedShell {
    <#
    .SYNOPSIS
    Shell used to run winget from a separate window when the console is elevated.
    Config: packageManager.wingetUnelevatedShell - "pwsh" (default), "bash", or full path.
    #>
    [CmdletBinding()]
    param()

    $shellSetting = 'pwsh'
    if ($script:Config.PSObject.Properties['packageManager'] -and
        $script:Config.packageManager.PSObject.Properties['wingetUnelevatedShell']) {
        $shellSetting = [string]$script:Config.packageManager.wingetUnelevatedShell
    }

    $normalized = $shellSetting.Trim().ToLowerInvariant()
    if ($normalized -in @('bash', 'git-bash')) {
        $candidates = @(
            'C:\AppInstall\scoop\apps\git\current\bin\bash.exe'
            (Get-Command bash -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
        ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
        if ($candidates.Count -eq 0) {
            throw "bash not found (set packageManager.wingetUnelevatedShell to pwsh or a full bash.exe path)"
        }
        return @{ Type = 'bash'; Path = $candidates[0] }
    }

    if ($normalized -eq 'pwsh') {
        $pwshPath = (Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
        if (-not $pwshPath) {
            $pwshPath = (Get-Command powershell -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
        }
        if (-not $pwshPath) {
            throw 'PowerShell (pwsh or powershell) not found on PATH'
        }
        return @{ Type = 'pwsh'; Path = $pwshPath }
    }

    if (Test-Path -LiteralPath $shellSetting) {
        $type = if ($shellSetting -match 'bash(\.exe)?$') { 'bash' } else { 'pwsh' }
        return @{ Type = $type; Path = $shellSetting }
    }

    throw "Invalid packageManager.wingetUnelevatedShell: $shellSetting"
}

function Write-WingetUnelevatedRunnerScripts {
    param(
        [string]$PackageId,
        [string]$WingetPath,
        [string]$LogFile,
        [string]$ExitFile,
        [string]$RunnerPs1,
        [string]$RunnerSh
    )

    $logLiteral = $LogFile.Replace("'", "''")
    $exitLiteral = $ExitFile.Replace("'", "''")
    $wingetLiteral = $WingetPath.Replace("'", "''")
    $pkgLiteral = $PackageId.Replace("'", "''")
    $logBash = ($LogFile -replace '\\', '/')
    $exitBash = ($ExitFile -replace '\\', '/')
    $wingetBash = ($WingetPath -replace '\\', '/')

    # Line array (no here-strings) for Windows PowerShell 5.1 parser compatibility.
    $ps1Lines = @(
        '$ErrorActionPreference = ''Continue'''
        ('$logFile = ''{0}''' -f $logLiteral)
        ('$exitFile = ''{0}''' -f $exitLiteral)
        ('$winget = ''{0}''' -f $wingetLiteral)
        'Write-Host ''Running winget upgrade as standard user (separate PowerShell window)...'' -ForegroundColor Cyan'
        'Write-Host (''Log file: '' + $logFile)'
        'Write-Host '''''
        ('& $winget upgrade --id ''{0}'' --accept-package-agreements --accept-source-agreements --disable-interactivity *>&1 | Tee-Object -FilePath $logFile' -f $pkgLiteral)
        '$ec = $LASTEXITCODE'
        'Write-Host '''''
        'Write-Host (''Exit code: '' + $ec)'
        'if ($ec -eq 0) {'
        '    Read-Host ''Upgrade finished. Press Enter to close this window'''
        '} else {'
        '    Read-Host ''Upgrade failed. Press Enter to close this window'''
        '}'
        'Set-Content -LiteralPath $exitFile -Value $ec -Encoding ASCII -NoNewline'
        'exit $ec'
    )
    Set-Content -LiteralPath $RunnerPs1 -Value $ps1Lines -Encoding UTF8

    $shLines = @(
        '#!/usr/bin/env bash'
        'set +e'
        ('LOG=''{0}''' -f $logBash)
        ('EXIT=''{0}''' -f $exitBash)
        ('WINGET=''{0}''' -f $wingetBash)
        'echo "Running winget upgrade as standard user (separate bash window)..."'
        'echo "Log file: $LOG"'
        'echo'
        ('"$WINGET" upgrade --id ''{0}'' --accept-package-agreements --accept-source-agreements --disable-interactivity > "$LOG" 2>&1' -f $pkgLiteral)
        'ec=$?'
        'cat "$LOG"'
        'echo'
        'echo "Exit code: $ec"'
        'if [ "$ec" -eq 0 ]; then'
        '  read -r -p ''Upgrade finished. Press Enter to close this window '''
        'else'
        '  read -r -p ''Upgrade failed. Press Enter to close this window '''
        'fi'
        'printf ''%s'' "$ec" > "$EXIT"'
        'exit "$ec"'
    )
    Set-Content -LiteralPath $RunnerSh -Value $shLines -Encoding UTF8
}

function Get-WingetStagingUpgradeSettings {
    <#
    .SYNOPSIS
    Returns winget package IDs configured for download-to-staging-directory upgrades.
    #>
    [CmdletBinding()]
    param()

    $map = @{}
    if (-not $script:Config.PSObject.Properties['packageManager']) {
        return $map
    }

    $pm = $script:Config.packageManager
    if (-not $pm.PSObject.Properties['wingetStagingUpgrades'] -or -not $pm.wingetStagingUpgrades) {
        return $map
    }

    foreach ($entry in @($pm.wingetStagingUpgrades)) {
        if (-not $entry -or -not $entry.PSObject.Properties['id']) {
            continue
        }

        $id = [string]$entry.id
        if ([string]::IsNullOrWhiteSpace($id)) {
            continue
        }

        $downloadDirectory = $null
        if ($entry.PSObject.Properties['downloadDirectory'] -and $entry.downloadDirectory) {
            $downloadDirectory = [Environment]::ExpandEnvironmentVariables([string]$entry.downloadDirectory)
        }

        $extensions = @('.exe', '.msi')
        if ($entry.PSObject.Properties['installerExtensions'] -and $entry.installerExtensions) {
            $extensions = @($entry.installerExtensions | ForEach-Object { [string]$_ })
        }

        $installArguments = @()
        if ($entry.PSObject.Properties['installArguments']) {
            $rawArgs = $entry.installArguments
            if ($rawArgs -is [array]) {
                $installArguments = @($rawArgs | ForEach-Object { [string]$_ })
            }
            elseif (-not [string]::IsNullOrWhiteSpace([string]$rawArgs)) {
                $installArguments = @([string]$rawArgs)
            }
        }

        $silentInstall = $true
        if ($entry.PSObject.Properties['silentInstall']) {
            $silentInstall = [bool]$entry.silentInstall
        }

        $map[$id] = [PSCustomObject]@{
            Id                         = $id
            DownloadDirectory          = $downloadDirectory
            InstallerExtensions        = $extensions
            InstallArguments           = $installArguments
            SilentInstall              = $silentInstall
            DeleteDownloadAfterSuccess = ($entry.PSObject.Properties['deleteDownloadAfterSuccess'] -and [bool]$entry.deleteDownloadAfterSuccess)
            RunUnelevated              = ($entry.PSObject.Properties['runUnelevated'] -and [bool]$entry.runUnelevated)
            DisplayName                = if ($entry.PSObject.Properties['displayName'] -and $entry.displayName) { [string]$entry.displayName } else { $id }
        }
    }

    return $map
}

function Get-WingetStagingUpgradeForPackage {
    param([Parameter(Mandatory = $true)][string]$PackageId)

    $settings = Get-WingetStagingUpgradeSettings
    if ($settings.ContainsKey($PackageId)) {
        return $settings[$PackageId]
    }

    return $null
}

function Add-WingetDownloadWatchPath {
    param(
        [System.Collections.Generic.List[string]]$Paths,
        [string]$Candidate
    )

    if ([string]::IsNullOrWhiteSpace($Candidate)) {
        return
    }

    if ($Paths -notcontains $Candidate) {
        [void]$Paths.Add($Candidate)
    }
}

function Get-WingetDownloadWatchPaths {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PrimaryDirectory,

        [Parameter(Mandatory = $false)]
        [string]$PackageId
    )

    $paths = [System.Collections.Generic.List[string]]::new()
    Add-WingetDownloadWatchPath -Paths $paths -Candidate $PrimaryDirectory
    Add-WingetDownloadWatchPath -Paths $paths -Candidate (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Downloads')

    foreach ($tempRoot in @($env:TEMP, (Join-Path $env:LOCALAPPDATA 'Temp'))) {
        if ([string]::IsNullOrWhiteSpace($tempRoot)) {
            continue
        }

        Add-WingetDownloadWatchPath -Paths $paths -Candidate (Join-Path $tempRoot 'WinGet')
        if (Test-Path -LiteralPath $tempRoot) {
            foreach ($child in (Get-ChildItem -LiteralPath $tempRoot -Directory -ErrorAction SilentlyContinue)) {
                Add-WingetDownloadWatchPath -Paths $paths -Candidate (Join-Path $child.FullName 'WinGet')
            }
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($PackageId)) {
        foreach ($watchRoot in @($paths)) {
            if (-not (Test-Path -LiteralPath $watchRoot)) {
                continue
            }

            foreach ($dir in (Get-ChildItem -LiteralPath $watchRoot -Directory -Recurse -ErrorAction SilentlyContinue)) {
                if ($dir.Name -like "*$PackageId*") {
                    Add-WingetDownloadWatchPath -Paths $paths -Candidate $dir.FullName
                }
            }
        }
    }

    return @($paths)
}

function Test-WingetDownloadActiveFile {
    param(
        [System.IO.FileInfo]$File,
        [string]$PrimaryDirectory,
        [datetime]$StartedUtc
    )

    $touchCutoff = $StartedUtc.AddSeconds(-5)
    if ($File.LastWriteTimeUtc -lt $touchCutoff -and $File.CreationTimeUtc -lt $touchCutoff) {
        return $false
    }

    $fullName = $File.FullName
    if ($fullName -match '\\WinGet\\') {
        return $true
    }

    if (-not [string]::IsNullOrWhiteSpace($PrimaryDirectory) -and ($fullName -like "$PrimaryDirectory*")) {
        return $true
    }

    return $false
}

function Get-WingetDownloadProgressBytes {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$WatchPaths,

        [Parameter(Mandatory = $true)]
        [string]$PrimaryDirectory,

        [Parameter(Mandatory = $true)]
        [datetime]$StartedUtc
    )

    $largestActive = 0L
    foreach ($path in $WatchPaths) {
        if (-not (Test-Path -LiteralPath $path)) {
            continue
        }

        foreach ($file in (Get-ChildItem -LiteralPath $path -Recurse -File -ErrorAction SilentlyContinue)) {
            if (-not (Test-WingetDownloadActiveFile -File $file -PrimaryDirectory $PrimaryDirectory -StartedUtc $StartedUtc)) {
                continue
            }

            if ($file.Length -gt $largestActive) {
                $largestActive = $file.Length
            }
        }
    }

    return $largestActive
}

function Format-WingetDownloadByteStatus {
    param([long]$Bytes)

    if ($Bytes -ge 1GB) {
        return ('{0:N2} GB' -f ($Bytes / 1GB))
    }
    if ($Bytes -ge 1MB) {
        return ('{0:N1} MB' -f ($Bytes / 1MB))
    }
    if ($Bytes -ge 1KB) {
        return ('{0:N0} KB' -f ($Bytes / 1KB))
    }
    return "$Bytes bytes"
}

function Write-WingetDownloadProgressFromLine {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Activity,

        [Parameter(Mandatory = $true)]
        [string]$Line,

        [ref]$LastPercent,
        [ref]$LastStatus
    )

    $trimmed = $Line.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmed)) {
        return $false
    }

    if ($trimmed -match '^\s*[\-\\/|]\s*$') {
        return $true
    }

    if ($trimmed -match '(?i)(\d{1,3})\s*%') {
        $pct = [Math]::Min(100, [int]$Matches[1])
        if ($pct -ne $LastPercent.Value) {
            $LastPercent.Value = $pct
            $LastStatus.Value = $trimmed
            Write-Progress -Activity $Activity -Status $trimmed -PercentComplete $pct
        }
        return $true
    }

    if ($trimmed -match '(?i)(\d+(?:\.\d+)?)\s*(KB|MB|GB)\s*/\s*(\d+(?:\.\d+)?)\s*(KB|MB|GB)') {
        $LastStatus.Value = $trimmed
        return $true
    }

    return $false
}

function Write-WingetDownloadByteProgressLine {
    param(
        [Parameter(Mandatory = $true)]
        [long]$BytesDownloaded,

        [Parameter(Mandatory = $false)]
        [double]$BytesPerSecond = 0,

        [Parameter(Mandatory = $true)]
        [int]$AnimationTick,

        [Parameter(Mandatory = $false)]
        [int]$BarWidth = 28,

        [Parameter(Mandatory = $false)]
        [double]$WaitingSeconds = 0
    )

    $sizeLabel = Format-WingetDownloadByteStatus -Bytes $BytesDownloaded
    $speedLabel = if ($BytesPerSecond -gt 0) {
        "$([math]::Round($BytesPerSecond / 1MB, 2)) MB/s"
    }
    else {
        '-'
    }

    if ($BytesDownloaded -le 0) {
        $spin = @('|', '/', '-', '\')[$AnimationTick % 4]
        $waitLabel = if ($PSBoundParameters.ContainsKey('WaitingSeconds') -and $WaitingSeconds -ge 5) {
            "Waiting for download bytes ({0}s)…" -f [int]$WaitingSeconds
        }
        else {
            'Waiting for download bytes…'
        }
        Write-Host ("`r  {0} {1}  " -f $spin, $waitLabel) -NoNewline -ForegroundColor DarkCyan
        return
    }

    $head = ($AnimationTick % ($BarWidth - 2)) + 1
    $left = [Math]::Max(0, $head - 1)
    $right = [Math]::Max(0, $BarWidth - $head - 1)
    $bar = ('#' * $left) + '>' + ('-' * $right)
    Write-Host ("`r  [{0}] {1} ({2})  " -f $bar, $sizeLabel, $speedLabel) -NoNewline -ForegroundColor Cyan
}

function Invoke-WingetDownloadWithProgress {
    <#
    .SYNOPSIS
    Runs winget with live progress (percent from winget output or bytes written to watchDirectory).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Activity,

        [Parameter(Mandatory = $true)]
        [string[]]$WingetArguments,

        [Parameter(Mandatory = $false)]
        [string]$WatchDirectory,

        [Parameter(Mandatory = $false)]
        [string]$PackageId
    )

    $wingetExe = (Get-Command winget -ErrorAction Stop).Source
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $stdoutLog = Join-Path $env:TEMP "powershell-console-winget-download-$stamp.log"
    $stderrLog = Join-Path $env:TEMP "powershell-console-winget-download-$stamp.err.log"
    foreach ($logPath in @($stdoutLog, $stderrLog)) {
        if (Test-Path -LiteralPath $logPath) {
            Remove-Item -LiteralPath $logPath -Force
        }
    }

    $watchPaths = @()
    if ($WatchDirectory) {
        $watchPaths = Get-WingetDownloadWatchPaths -PrimaryDirectory $WatchDirectory -PackageId $PackageId
    }

    $downloadStartedUtc = [datetime]::UtcNow

    $proc = Start-Process -FilePath $wingetExe -ArgumentList $WingetArguments -PassThru -Wait:$false `
        -WindowStyle Hidden -RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog

    $lastPercent = -1
    $lastStatus = ''
    $animationTick = 0
    $stdoutOffset = 0L
    $stderrOffset = 0L
    $infoLines = [System.Collections.Generic.List[string]]::new()
    $lastByteSample = 0L
    $lastByteSampleTime = [datetime]::UtcNow
    $useConsoleByteMeter = ($watchPaths.Count -gt 0)
    if ($useConsoleByteMeter) {
        Write-Host "  → Watching WinGet cache and staging folder for growing download files" -ForegroundColor DarkGray
    }

    function Read-NewLogLines {
        param(
            [string]$Path,
            [ref]$Offset
        )

        if (-not (Test-Path -LiteralPath $Path)) {
            return @()
        }

        $lines = @()
        $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $stream.Position = $Offset.Value
            $reader = New-Object System.IO.StreamReader($stream)
            while ($null -ne ($line = $reader.ReadLine())) {
                $lines += $line
            }
            $Offset.Value = $stream.Position
            $reader.Dispose()
        }
        finally {
            $stream.Dispose()
        }
        return $lines
    }

    try {
        while (-not $proc.HasExited) {
            foreach ($line in (Read-NewLogLines -Path $stdoutLog -Offset ([ref]$stdoutOffset))) {
                if (-not (Write-WingetDownloadProgressFromLine -Activity $Activity -Line $line -LastPercent ([ref]$lastPercent) -LastStatus ([ref]$lastStatus))) {
                    if ($line.Trim().Length -gt 0) {
                        [void]$infoLines.Add($line.Trim())
                    }
                }
            }
            foreach ($line in (Read-NewLogLines -Path $stderrLog -Offset ([ref]$stderrOffset))) {
                if (-not (Write-WingetDownloadProgressFromLine -Activity $Activity -Line $line -LastPercent ([ref]$lastPercent) -LastStatus ([ref]$lastStatus))) {
                    if ($line.Trim().Length -gt 0) {
                        [void]$infoLines.Add($line.Trim())
                    }
                }
            }

            if ($lastPercent -lt 0 -and $useConsoleByteMeter) {
                $nowUtc = [datetime]::UtcNow
                $bytes = Get-WingetDownloadProgressBytes -WatchPaths $watchPaths `
                    -PrimaryDirectory $WatchDirectory -StartedUtc $downloadStartedUtc
                $elapsedSec = ($nowUtc - $lastByteSampleTime).TotalSeconds
                $bytesPerSec = 0.0
                if ($elapsedSec -ge 0.25) {
                    $bytesPerSec = ($bytes - $lastByteSample) / $elapsedSec
                    $lastByteSample = $bytes
                    $lastByteSampleTime = $nowUtc
                }

                $waitingSeconds = ([datetime]::UtcNow - $downloadStartedUtc).TotalSeconds
                Write-WingetDownloadByteProgressLine -BytesDownloaded $bytes `
                    -BytesPerSecond $bytesPerSec -AnimationTick $animationTick `
                    -WaitingSeconds $waitingSeconds
                $animationTick++
            }

            Start-Sleep -Milliseconds 200
        }

        $proc.WaitForExit()
        $exitCode = $proc.ExitCode

        foreach ($line in (Read-NewLogLines -Path $stdoutLog -Offset ([ref]$stdoutOffset))) {
            if (-not (Write-WingetDownloadProgressFromLine -Activity $Activity -Line $line -LastPercent ([ref]$lastPercent) -LastStatus ([ref]$lastStatus))) {
                if ($line.Trim().Length -gt 0) {
                    [void]$infoLines.Add($line.Trim())
                }
            }
        }
        foreach ($line in (Read-NewLogLines -Path $stderrLog -Offset ([ref]$stderrOffset))) {
            if (-not (Write-WingetDownloadProgressFromLine -Activity $Activity -Line $line -LastPercent ([ref]$lastPercent) -LastStatus ([ref]$lastStatus))) {
                if ($line.Trim().Length -gt 0) {
                    [void]$infoLines.Add($line.Trim())
                }
            }
        }

        if ($infoLines.Count -gt 0) {
            foreach ($infoLine in $infoLines) {
                Write-Host "  $infoLine" -ForegroundColor DarkGray
            }
        }

        return [PSCustomObject]@{
            ExitCode   = $exitCode
            StdOutLog  = $stdoutLog
            StdErrLog  = $stderrLog
        }
    }
    finally {
        if ($lastPercent -ge 0) {
            Write-Progress -Activity $Activity -Completed -Status 'Done'
        }
        if ($useConsoleByteMeter) {
            Write-Host ''
        }
    }
}

function Remove-WingetStagingLooseInstallers {
    param(
        [Parameter(Mandatory = $true)]
        [string]$DownloadDirectory
    )

    if (-not (Test-Path -LiteralPath $DownloadDirectory)) {
        return
    }

    foreach ($file in (Get-ChildItem -LiteralPath $DownloadDirectory -File -ErrorAction SilentlyContinue)) {
        if ($file.Extension.Equals('.zip', [StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        if ($file.Extension -in @('.exe', '.msi')) {
            Write-Host "  → Removing winget dependency artifact from staging folder: $($file.Name)" -ForegroundColor DarkGray
            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue
        }
    }
}

function Select-WingetStagingInstallerFile {
    param(
        [Parameter(Mandatory = $true)]
        [System.IO.FileInfo[]]$Candidates,

        [Parameter(Mandatory = $false)]
        [string]$PackageId,

        [Parameter(Mandatory = $false)]
        [string]$DisplayName
    )

    if (-not $Candidates -or $Candidates.Count -eq 0) {
        return $null
    }

    $nameHints = @()
    if ($DisplayName) {
        $nameHints += $DisplayName
        foreach ($token in ($DisplayName -split '\s+')) {
            if ($token.Length -ge 4) {
                $nameHints += $token
            }
        }
    }
    if ($PackageId) {
        $nameHints += $PackageId
        foreach ($token in ($PackageId -split '\.')) {
            if ($token.Length -ge 4) {
                $nameHints += $token
            }
        }
    }

    $scored = foreach ($file in $Candidates) {
        $score = 0
        if ($file.Extension.Equals('.msi', [StringComparison]::OrdinalIgnoreCase)) {
            $score += 20
        }

        $leaf = $file.Name
        foreach ($hint in $nameHints) {
            if ($leaf -like "*$hint*") {
                $score += 15
            }
        }

        if ($leaf -match '(?i)(\.NET|DotNet|Desktop Runtime|WindowsDesktop|burn_en-US|vcredist|VCRUN)') {
            $score -= 100
        }

        [PSCustomObject]@{ File = $file; Score = $score; SortTime = $file.LastWriteTimeUtc }
    }

    $best = @($scored | Sort-Object -Property Score, SortTime -Descending | Select-Object -First 1)
    if ($best.Count -eq 0 -or $best[0].Score -lt 0) {
        return $null
    }

    return $best[0].File
}

function Get-WingetStagingInstallerPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$DownloadDirectory,

        [Parameter(Mandatory = $true)]
        [string[]]$InstallerExtensions,

        [Parameter(Mandatory = $false)]
        [string]$PackageId,

        [Parameter(Mandatory = $false)]
        [string]$DisplayName
    )

    if (-not (Test-Path -LiteralPath $DownloadDirectory)) {
        return $null
    }

    $extSet = @{}
    foreach ($ext in $InstallerExtensions) {
        $normalized = $ext.Trim().ToLowerInvariant()
        if (-not $normalized.StartsWith('.')) {
            $normalized = ".$normalized"
        }
        $extSet[$normalized] = $true
    }

    $candidates = @(Get-ChildItem -LiteralPath $DownloadDirectory -Recurse -File -ErrorAction SilentlyContinue |
        Where-Object { $extSet.ContainsKey($_.Extension.ToLowerInvariant()) })

    $selected = Select-WingetStagingInstallerFile -Candidates $candidates -PackageId $PackageId -DisplayName $DisplayName
    if (-not $selected) {
        return $null
    }

    return $selected.FullName
}

function Expand-WingetStagingDownloadArchives {
    <#
    .SYNOPSIS
    Extracts winget-downloaded .zip archives when the payload is an MSI/EXE inside the archive.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DownloadDirectory,

        [Parameter(Mandatory = $false)]
        [datetime]$SinceUtc
    )

    $zipFiles = @(Get-ChildItem -LiteralPath $DownloadDirectory -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension.Equals('.zip', [StringComparison]::OrdinalIgnoreCase) } |
            Sort-Object LastWriteTime -Descending)

    if ($zipFiles.Count -eq 0) {
        return $false
    }

    $expandedAny = $false
    foreach ($zipFile in $zipFiles) {
        if ($SinceUtc -and $zipFile.LastWriteTimeUtc -lt $SinceUtc -and $zipFile.CreationTimeUtc -lt $SinceUtc) {
            continue
        }

        $extractRoot = Join-Path $DownloadDirectory '_extracted'
        $extractDest = Join-Path $extractRoot $zipFile.BaseName
        if (-not (Test-Path -LiteralPath $extractRoot)) {
            New-Item -ItemType Directory -Path $extractRoot -Force | Out-Null
        }

        Write-Host "  → Extracting $($zipFile.Name) ..." -ForegroundColor Gray
        if (Test-Path -LiteralPath $extractDest) {
            Remove-Item -LiteralPath $extractDest -Recurse -Force -ErrorAction SilentlyContinue
        }
        New-Item -ItemType Directory -Path $extractDest -Force | Out-Null
        Expand-Archive -LiteralPath $zipFile.FullName -DestinationPath $extractDest -Force
        Write-Host "  → Extracted to: $extractDest" -ForegroundColor DarkGray
        $expandedAny = $true
    }

    return $expandedAny
}

function Resolve-WingetStagingInstallerPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$DownloadDirectory,

        [Parameter(Mandatory = $true)]
        [string[]]$InstallerExtensions,

        [Parameter(Mandatory = $false)]
        [datetime]$DownloadStartedUtc,

        [Parameter(Mandatory = $false)]
        [string]$PackageId,

        [Parameter(Mandatory = $false)]
        [string]$DisplayName
    )

    $null = Expand-WingetStagingDownloadArchives -DownloadDirectory $DownloadDirectory -SinceUtc $DownloadStartedUtc

    $extractedRoot = Join-Path $DownloadDirectory '_extracted'
    if (-not (Test-Path -LiteralPath $extractedRoot)) {
        return $null
    }

    return Get-WingetStagingInstallerPath -DownloadDirectory $extractedRoot `
        -InstallerExtensions $InstallerExtensions -PackageId $PackageId -DisplayName $DisplayName
}

function Format-MsiExecQuotedPath {
    param([Parameter(Mandatory = $true)][string]$Path)
    return '"' + ($Path.Replace('"', '\"')) + '"'
}

function Get-WingetStagingMsiExecArguments {
    param(
        [Parameter(Mandatory = $true)]
        [string]$InstallerPath,

        [Parameter(Mandatory = $false)]
        [string[]]$InstallArguments,

        [Parameter(Mandatory = $false)]
        [bool]$SilentInstall = $true
    )

    $args = [System.Collections.Generic.List[string]]::new()
    $argText = ($InstallArguments -join ' ')

    if ($SilentInstall -and ($argText -notmatch '(?i)(/q[nbrf]\b|/quiet\b|/passive\b)')) {
        # Bluebeam Revu deployment guide: /qn unattended silent MSI (msiexec)
        [void]$args.Add('/qn')
    }

    if ($SilentInstall -and ($argText -notmatch '(?i)\bREBOOT=')) {
        [void]$args.Add('REBOOT=ReallySuppress')
    }

    if ($InstallArguments) {
        foreach ($entry in $InstallArguments) {
            if (-not [string]::IsNullOrWhiteSpace($entry)) {
                [void]$args.Add([string]$entry)
            }
        }
    }

    return $args.ToArray()
}

function Invoke-WingetStagingInstaller {
    param(
        [Parameter(Mandatory = $true)]
        [string]$InstallerPath,

        [Parameter(Mandatory = $false)]
        [string[]]$InstallArguments,

        [Parameter(Mandatory = $false)]
        [bool]$SilentInstall = $true
    )

    if (-not (Test-Path -LiteralPath $InstallerPath)) {
        throw "Installer not found: $InstallerPath"
    }

    $extension = [System.IO.Path]::GetExtension($InstallerPath).ToLowerInvariant()
    if ($extension -eq '.msi') {
        $silentInstall = $true
        if ($PSBoundParameters.ContainsKey('SilentInstall')) {
            $silentInstall = [bool]$SilentInstall
        }

        $msiArgs = Get-WingetStagingMsiExecArguments -InstallerPath $InstallerPath `
            -InstallArguments $InstallArguments -SilentInstall $silentInstall

        # Start-Process splits array ArgumentList on spaces; quote the MSI path in one argument string.
        $msiArgString = '/i ' + (Format-MsiExecQuotedPath -Path $InstallerPath)
        if ($msiArgs.Count -gt 0) {
            $msiArgString += ' ' + ($msiArgs -join ' ')
        }

        Write-Host "  → msiexec $msiArgString" -ForegroundColor DarkGray
        $proc = Start-Process -FilePath 'msiexec.exe' -ArgumentList $msiArgString -Wait -PassThru
        return $proc.ExitCode
    }

    if ($InstallArguments -and $InstallArguments.Count -gt 0) {
        $proc = Start-Process -FilePath $InstallerPath -ArgumentList $InstallArguments -Wait -PassThru
        return $proc.ExitCode
    }

    $proc = Start-Process -FilePath $InstallerPath -Wait -PassThru
    return $proc.ExitCode
}

function Invoke-WingetStagingPackageUpgrade {
    <#
    .SYNOPSIS
    Downloads a winget package to a configured directory and runs the local installer.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId,

        [Parameter(Mandatory = $false)]
        [string]$TargetVersion
    )

    $staging = Get-WingetStagingUpgradeForPackage -PackageId $PackageId
    if (-not $staging) {
        throw "No wingetStagingUpgrades entry for package '$PackageId'."
    }

    if ([string]::IsNullOrWhiteSpace($staging.DownloadDirectory)) {
        throw "wingetStagingUpgrades entry for '$PackageId' is missing downloadDirectory."
    }

    $downloadDirectory = $staging.DownloadDirectory
    if (-not (Test-Path -LiteralPath $downloadDirectory)) {
        New-Item -ItemType Directory -Path $downloadDirectory -Force | Out-Null
    }

    $versionLabel = if ([string]::IsNullOrWhiteSpace($TargetVersion)) { 'latest' } else { $TargetVersion }
    Write-Host "  → Staged winget upgrade for $($staging.DisplayName)" -ForegroundColor Gray
    Write-Host "  → Downloading via winget to: $downloadDirectory (version: $versionLabel)" -ForegroundColor Gray

    $downloadStartedUtc = [datetime]::UtcNow
    $downloadArgs = @(
        'download', '--id', $PackageId,
        '--download-directory', $downloadDirectory,
        '--skip-dependencies',
        '--accept-package-agreements', '--accept-source-agreements'
    )
    if (-not [string]::IsNullOrWhiteSpace($TargetVersion)) {
        $downloadArgs += @('--version', $TargetVersion)
    }

    $downloadResult = Invoke-WingetDownloadWithProgress `
        -Activity "Downloading $($staging.DisplayName)" `
        -WingetArguments $downloadArgs `
        -WatchDirectory $downloadDirectory `
        -PackageId $PackageId

    if ($downloadResult.ExitCode -ne 0) {
        Write-Host "  ❌ winget download failed (exit $($downloadResult.ExitCode))" -ForegroundColor Red
        if (Test-Path -LiteralPath $downloadResult.StdOutLog) {
            Write-Host "  Log: $($downloadResult.StdOutLog)" -ForegroundColor DarkGray
        }
        return [int]$downloadResult.ExitCode
    }

    Remove-WingetStagingLooseInstallers -DownloadDirectory $downloadDirectory

    $installerPath = Resolve-WingetStagingInstallerPath -DownloadDirectory $downloadDirectory `
        -InstallerExtensions $staging.InstallerExtensions -DownloadStartedUtc $downloadStartedUtc `
        -PackageId $PackageId -DisplayName $staging.DisplayName
    if (-not $installerPath) {
        Write-Host "  ❌ No installer found under $downloadDirectory (extensions: $($staging.InstallerExtensions -join ', '); .zip archives are extracted automatically)" -ForegroundColor Red
        return 1
    }

    Write-Host "  → Running installer: $installerPath" -ForegroundColor Gray
    if ($staging.InstallArguments.Count -gt 0) {
        Write-Host "  → Install arguments: $($staging.InstallArguments -join ' ')" -ForegroundColor DarkGray
    }

    $unelevatedIds = Get-WingetUnelevatedUpgradeIds
    $useUnelevated = $staging.RunUnelevated -or ($unelevatedIds -contains $PackageId)
    if ($useUnelevated -and (Test-IsElevatedAdmin)) {
        Write-Host "  ⚠️  Staged install from elevated console may still trigger security agents; configure runUnelevated only when tested." -ForegroundColor Yellow
    }

    $installExit = Invoke-WingetStagingInstaller -InstallerPath $installerPath `
        -InstallArguments $staging.InstallArguments -SilentInstall $staging.SilentInstall
    if ($installExit -ne 0) {
        Write-Host "  ❌ Installer exited with code $installExit" -ForegroundColor Red
        return [int]$installExit
    }

    if ($staging.DeleteDownloadAfterSuccess) {
        try {
            Remove-Item -LiteralPath $installerPath -Force -ErrorAction Stop
            Write-Host "  → Removed installer after successful install" -ForegroundColor DarkGray
        }
        catch {
            Write-Host "  ⚠️  Install succeeded but could not remove installer: $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }

    return 0
}

function Invoke-WingetUpgradeViaLimitedScheduledTask {
    param(
        [string]$TaskName,
        [string]$Executable,
        [string]$Arguments
    )

    $action = New-ScheduledTaskAction -Execute $Executable -Argument $Arguments
    $principal = New-ScheduledTaskPrincipal `
        -UserId "$env:USERDOMAIN\$env:USERNAME" `
        -LogonType Interactive `
        -RunLevel Limited
    Register-ScheduledTask -TaskName $TaskName -Action $action -Principal $principal -Force | Out-Null
    try {
        Start-ScheduledTask -TaskName $TaskName | Out-Null
    }
    catch {
        throw "Scheduled task could not start: $_"
    }
}

function Invoke-WingetProcess {
    <#
    .SYNOPSIS
    Runs winget in a hidden console so deployment progress does not paint our interactive buffer.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string[]]$WingetArguments,

        [scriptblock]$OutputFilter = {
            param($line)
            if ($line -match '^\s*$') { return }
            if ($line -match '^Deployment operation progress:') { return }
            Write-Host "  $line" -ForegroundColor DarkGray
        }
    )

    $wingetExe = (Get-Command winget -ErrorAction Stop).Source
    $tempOut = [System.IO.Path]::GetTempFileName()
    $tempErr = [System.IO.Path]::GetTempFileName()
    $ansiPattern = [System.Text.RegularExpressions.Regex]'\x1B\[[0-9;]*[a-zA-Z]'
    $exitCode = 1

    $readNewLines = {
        param(
            [string]$Path,
            [ref]$Offset
        )

        if (-not (Test-Path -LiteralPath $Path)) {
            return @()
        }

        $lines = [System.Collections.Generic.List[string]]::new()
        $stream = [System.IO.File]::Open(
            $Path,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::ReadWrite
        )
        try {
            $stream.Position = $Offset.Value
            $reader = [System.IO.StreamReader]::new($stream)
            while ($null -ne ($raw = $reader.ReadLine())) {
                $normalized = $ansiPattern.Replace($raw, '').Trim()
                if ($normalized.Length -gt 0) {
                    [void]$lines.Add($normalized)
                }
            }
            $Offset.Value = $stream.Position
            $reader.Dispose()
        }
        finally {
            $stream.Dispose()
        }
        return $lines
    }

    try {
        $proc = Start-Process -FilePath $wingetExe -ArgumentList $WingetArguments -PassThru `
            -WindowStyle Hidden -RedirectStandardOutput $tempOut -RedirectStandardError $tempErr

        $stdoutOffset = 0L
        $stderrOffset = 0L

        while (-not $proc.HasExited) {
            foreach ($line in (& $readNewLines -Path $tempOut -Offset ([ref]$stdoutOffset))) {
                & $OutputFilter $line
            }
            foreach ($line in (& $readNewLines -Path $tempErr -Offset ([ref]$stderrOffset))) {
                & $OutputFilter $line
            }
            Start-Sleep -Milliseconds 100
        }

        $proc.WaitForExit()
        $exitCode = $proc.ExitCode

        foreach ($line in (& $readNewLines -Path $tempOut -Offset ([ref]$stdoutOffset))) {
            & $OutputFilter $line
        }
        foreach ($line in (& $readNewLines -Path $tempErr -Offset ([ref]$stderrOffset))) {
            & $OutputFilter $line
        }
    }
    finally {
        Remove-Item -LiteralPath $tempOut, $tempErr -Force -ErrorAction SilentlyContinue
    }

    $global:LASTEXITCODE = $exitCode
    return $exitCode
}

function Invoke-WingetPackageUpgrade {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId,

        [Parameter(Mandatory = $false)]
        [string]$TargetVersion
    )

    if (Get-WingetStagingUpgradeForPackage -PackageId $PackageId) {
        return Invoke-WingetStagingPackageUpgrade -PackageId $PackageId -TargetVersion $TargetVersion
    }

    $wingetArgs = @(
        'upgrade', '--id', $PackageId,
        '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity'
    )

    $unelevatedIds = Get-WingetUnelevatedUpgradeIds
    if (($unelevatedIds -contains $PackageId) -and (Test-IsElevatedAdmin)) {
        Write-Host "  → Running winget as standard user (required for $PackageId)..." -ForegroundColor Gray
        Write-Host "  → Opens a separate shell window (no runas); press Enter there when done." -ForegroundColor DarkGray

        $wingetPath = (Get-Command winget -ErrorAction Stop).Source
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $safeId = ($PackageId -replace '[^\w\-]', '_')
        $logFile = Join-Path $env:TEMP "powershell-console-winget-$safeId-$stamp.log"
        $exitFile = Join-Path $env:TEMP "powershell-console-winget-$safeId-$stamp.exitcode"
        $runnerPs1 = Join-Path $env:TEMP "powershell-console-winget-$safeId-$stamp.ps1"
        $runnerSh = Join-Path $env:TEMP "powershell-console-winget-$safeId-$stamp.sh"
        $taskName = "powershell-console-winget-$safeId-$stamp"

        if (Test-Path -LiteralPath $exitFile) { Remove-Item -LiteralPath $exitFile -Force }
        Write-WingetUnelevatedRunnerScripts -PackageId $PackageId -WingetPath $wingetPath `
            -LogFile $logFile -ExitFile $exitFile -RunnerPs1 $runnerPs1 -RunnerSh $runnerSh

        $shell = Get-WingetUnelevatedShell
        Write-Host "  → Shell: $($shell.Path)" -ForegroundColor DarkGray

        $taskStarted = $false
        $proc = $null
        try {
            if ($shell.Type -eq 'bash') {
                $taskArgs = "`"$runnerSh`""
                $startArgs = @($runnerSh)
            }
            else {
                $taskArgs = "-NoProfile -NoLogo -ExecutionPolicy Bypass -File `"$runnerPs1`""
                $startArgs = @('-NoProfile', '-NoLogo', '-ExecutionPolicy', 'Bypass', '-File', $runnerPs1)
            }

            try {
                Invoke-WingetUpgradeViaLimitedScheduledTask -TaskName $taskName `
                    -Executable $shell.Path -Arguments $taskArgs
                $taskStarted = $true
                Write-Host "  → Started via scheduled task (limited / non-admin token)." -ForegroundColor DarkGray
            }
            catch {
                Write-Host "  ⚠️  Limited scheduled task unavailable: $_" -ForegroundColor Yellow
                Write-Host "  → Falling back to Start-Process (window may still be elevated)." -ForegroundColor Yellow
                $proc = Start-Process -FilePath $shell.Path -ArgumentList $startArgs `
                    -Wait -PassThru -WindowStyle Normal
            }

            if ($taskStarted) {
                $deadline = [datetime]::UtcNow.AddMinutes(15)
                while ([datetime]::UtcNow -lt $deadline) {
                    if (Test-Path -LiteralPath $exitFile) { break }
                    Start-Sleep -Milliseconds 300
                }
            }

            $exitCode = $null
            if (Test-Path -LiteralPath $exitFile) {
                $exitCode = [int](Get-Content -LiteralPath $exitFile -Raw).Trim()
            }
            elseif ($null -ne $proc) {
                $exitCode = $proc.ExitCode
            }
            else {
                $exitCode = 1
                Write-Host "  ⚠️  Timed out or exit file missing: $exitFile" -ForegroundColor Yellow
            }

            if (Test-Path -LiteralPath $logFile) {
                Write-Host "  --- winget output (standard-user) ---" -ForegroundColor DarkGray
                Get-Content -LiteralPath $logFile -ErrorAction SilentlyContinue | ForEach-Object {
                    Write-Host "  $_"
                }
                Write-Host "  --- end winget output ---" -ForegroundColor DarkGray
                Write-Host "  Log file: $logFile" -ForegroundColor DarkGray
            }

            return $exitCode
        }
        finally {
            if ($taskStarted) {
                Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
            }
            Remove-Item -LiteralPath $runnerPs1, $runnerSh -Force -ErrorAction SilentlyContinue
        }
    }

    return Invoke-WingetProcess -WingetArguments $wingetArgs
}

function Test-CheckboxItemSelectable {
    param(
        $Item,
        [bool]$AllowAllItemsSelection
    )

    $unselectable = ($Item -is [hashtable] -and $Item.ContainsKey('Unselectable') -and $Item.Unselectable)
    if ($unselectable) {
        return $false
    }

    $installed = ($Item -is [hashtable] -and $Item.ContainsKey('Installed') -and $Item.Installed)
    if ($installed -and -not $AllowAllItemsSelection) {
        return $false
    }

    return $true
}

function Get-PackageUpdateManagerRank {
    param([string]$Manager)

    switch ($Manager) {
        'Scoop' { return 0 }
        'npm' { return 1 }
        'pip' { return 2 }
        'winget' { return 3 }
        default { return 4 }
    }
}

function Sort-PackageUpdateItems {
    param([array]$Items)

    if ($null -eq $Items -or $Items.Count -eq 0) {
        return @()
    }

    return @($Items | Sort-Object `
            @{ Expression = { Get-PackageUpdateManagerRank -Manager $_.Manager } }, `
            @{ Expression = {
                if ($_.DisplayName) { $_.DisplayName.ToLowerInvariant() }
                else { $_.Name.ToLowerInvariant() }
            } })
}

function Get-PackageManagerBlockedUpdatesExpanded {
    if ($script:Config.PSObject.Properties['packageManager'] -and
        $script:Config.packageManager.PSObject.Properties['blockedUpdatesSectionExpanded']) {
        return [bool]$script:Config.packageManager.blockedUpdatesSectionExpanded
    }
    return $false
}

function Set-PackageManagerBlockedUpdatesExpanded {
    param([bool]$Expanded)

    $configPath = Join-Path $PSScriptRoot 'config.json'
    if (-not (Test-Path -LiteralPath $configPath)) {
        return
    }

    $configToSave = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    if (-not $configToSave.PSObject.Properties['packageManager']) {
        $configToSave | Add-Member -NotePropertyName 'packageManager' -NotePropertyValue ([PSCustomObject]@{}) -Force
    }
    if ($configToSave.packageManager.PSObject.Properties['blockedUpdatesSectionExpanded']) {
        $configToSave.packageManager.blockedUpdatesSectionExpanded = $Expanded
    }
    else {
        $configToSave.packageManager | Add-Member -NotePropertyName 'blockedUpdatesSectionExpanded' -NotePropertyValue $Expanded -Force
    }
    $configToSave | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $configPath -Encoding UTF8
    $script:Config = $configToSave
}

function Show-ManageUpdatesSelection {
    <#
    .SYNOPSIS
    Checkbox UI for Manage Updates: selectable updates first, blocked updates in a collapsible footer.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [array]$SelectableUpdates = @(),

        [Parameter(Mandatory = $false)]
        [array]$BlockedUpdates = @()
    )

    $selectable = @($SelectableUpdates | Where-Object { $null -ne $_ })
    $blocked = @($BlockedUpdates | Where-Object { $null -ne $_ })
    $blockedExpanded = Get-PackageManagerBlockedUpdatesExpanded

    $selected = @(foreach ($null in $selectable) { $false })

    function Get-TruncatedDisplayText {
        param([string]$Text)
        $maxWidth = [Math]::Max(40, [Console]::WindowWidth - 10)
        if ($Text.Length -gt $maxWidth) {
            return $Text.Substring(0, [Math]::Max(0, $maxWidth - 3)) + '...'
        }
        return $Text
    }

    function Build-ManageUpdateRows {
        param([bool]$Expanded)

        $rowList = [System.Collections.Generic.List[object]]::new()
        for ($si = 0; $si -lt $selectable.Count; $si++) {
            [void]$rowList.Add(@{ Type = 'selectable'; SelectableIndex = $si; Item = $selectable[$si] })
        }
        if ($selectable.Count -eq 0) {
            [void]$rowList.Add(@{ Type = 'empty' })
        }
        if ($blocked.Count -gt 0) {
            [void]$rowList.Add(@{ Type = 'header' })
            if ($Expanded) {
                foreach ($blockedItem in $blocked) {
                    [void]$rowList.Add(@{ Type = 'blocked'; Item = $blockedItem })
                }
            }
        }
        if ($rowList.Count -eq 0) {
            return @()
        }
        return @($rowList.ToArray())
    }

    function Get-ManageUpdateHeaderRowIndex {
        param([array]$RowSet)
        for ($i = 0; $i -lt $RowSet.Count; $i++) {
            if ($RowSet[$i].Type -eq 'header') {
                return $i
            }
        }
        return -1
    }

    function Set-ManageUpdateFocusAfterToggle {
        param(
            [array]$RowSet,
            [bool]$Expanded,
            [ref]$CurrentIndex
        )

        $headerIdx = Get-ManageUpdateHeaderRowIndex -RowSet $RowSet
        if ($headerIdx -ge 0 -and -not $Expanded) {
            $CurrentIndex.Value = $headerIdx
            return
        }
        if ($CurrentIndex.Value -ge $RowSet.Count) {
            $CurrentIndex.Value = [Math]::Max(0, $RowSet.Count - 1)
        }
    }

    $rows = Build-ManageUpdateRows -Expanded $blockedExpanded
    if ($rows.Count -eq 0) {
        return @()
    }

    $currentIndex = 0
    $done = $false

    $drawUI = {
        Clear-Host
        Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
        Write-Host "║ MANAGE PACKAGE UPDATES                     ║" -ForegroundColor Cyan
        Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan
        Write-Host 'Up/Down navigate, Space select, A/N all/none, Enter install' -ForegroundColor Gray
        if ($blocked.Count -gt 0) {
            Write-Host 'Blocked section at bottom: E or Enter on header to expand/collapse' -ForegroundColor Gray
        }
        Write-Host 'Press Q to cancel' -ForegroundColor Gray
        Write-Host ''

        if ($rows.Count -eq 0) {
            Write-Host '  (No update rows to display.)' -ForegroundColor DarkGray
            return
        }

        for ($ri = 0; $ri -lt $rows.Count; $ri++) {
            $row = $rows[$ri]
            if (-not $row.Type) {
                continue
            }
            $arrow = if ($ri -eq $currentIndex) { '>' } else { ' ' }

            switch ($row.Type) {
                'empty' {
                    $line = "$arrow   No installable updates (registry or dependency blocks)."
                    $line = Get-TruncatedDisplayText -Text $line
                    if ($ri -eq $currentIndex) {
                        Write-Host $line -ForegroundColor Yellow
                    }
                    else {
                        Write-Host $line -ForegroundColor DarkYellow
                    }
                }
                'selectable' {
                    $item = $row.Item
                    $displayText = if ($item.DisplayText) { $item.DisplayText } else { $item.ToString() }
                    $displayText = Get-TruncatedDisplayText -Text $displayText
                    $checkbox = if ($selected[$row.SelectableIndex]) { '[x]' } else { '[ ]' }
                    $line = "$arrow $checkbox $displayText"
                    if ($ri -eq $currentIndex) {
                        Write-Host $line -ForegroundColor Green
                    }
                    else {
                        Write-Host $line
                    }
                }
                'header' {
                    $glyph = if ($blockedExpanded) { 'v' } else { '>' }
                    $hint = if ($blockedExpanded) { 'collapse' } else { 'expand' }
                    $headerText = "$glyph Blocked updates ($($blocked.Count)) - E/Enter to $hint"
                    $headerText = Get-TruncatedDisplayText -Text $headerText
                    $line = "$arrow   $headerText"
                    if ($ri -eq $currentIndex) {
                        Write-Host $line -ForegroundColor Cyan
                    }
                    else {
                        Write-Host $line -ForegroundColor White
                    }
                }
                'blocked' {
                    $item = $row.Item
                    $displayText = if ($item.DisplayText) { $item.DisplayText } else { $item.ToString() }
                    $displayText = Get-TruncatedDisplayText -Text $displayText
                    $line = "    [—] $displayText"
                    if ($ri -eq $currentIndex) {
                        Write-Host $line -ForegroundColor DarkGray
                    }
                    else {
                        Write-Host $line -ForegroundColor DarkGray
                    }
                }
            }
        }
    }

    & $drawUI

    while (-not $done) {
        $key = [Console]::ReadKey($true)
        $row = $rows[$currentIndex]

        switch ($key.Key) {
            'UpArrow' {
                $currentIndex = ($currentIndex - 1 + $rows.Count) % $rows.Count
            }
            'DownArrow' {
                $currentIndex = ($currentIndex + 1) % $rows.Count
            }
            'Spacebar' {
                if ($row.Type -eq 'selectable') {
                    $selected[$row.SelectableIndex] = -not $selected[$row.SelectableIndex]
                }
            }
            default {
                if ($key.KeyChar.ToString().ToUpperInvariant() -eq 'A') {
                    for ($si = 0; $si -lt $selected.Count; $si++) {
                        $selected[$si] = $true
                    }
                }
                elseif ($key.KeyChar.ToString().ToUpperInvariant() -eq 'N') {
                    for ($si = 0; $si -lt $selected.Count; $si++) {
                        $selected[$si] = $false
                    }
                }
                elseif ($key.KeyChar.ToString().ToUpperInvariant() -eq 'E') {
                    if ($blocked.Count -gt 0) {
                        $blockedExpanded = -not $blockedExpanded
                        Set-PackageManagerBlockedUpdatesExpanded -Expanded $blockedExpanded
                        $rows = Build-ManageUpdateRows -Expanded $blockedExpanded
                        Set-ManageUpdateFocusAfterToggle -RowSet $rows -Expanded $blockedExpanded -CurrentIndex ([ref]$currentIndex)
                    }
                }
            }
            'Enter' {
                if ($row.Type -eq 'header' -and $blocked.Count -gt 0) {
                    $blockedExpanded = -not $blockedExpanded
                    Set-PackageManagerBlockedUpdatesExpanded -Expanded $blockedExpanded
                    $rows = Build-ManageUpdateRows -Expanded $blockedExpanded
                    Set-ManageUpdateFocusAfterToggle -RowSet $rows -Expanded $blockedExpanded -CurrentIndex ([ref]$currentIndex)
                }
                elseif ($row.Type -in @('empty', 'blocked')) {
                    # Informational rows only — Enter does not exit
                }
                else {
                    $done = $true
                }
            }
            'Q' {
                Write-Host "`nCancelled." -ForegroundColor Yellow
                return $null
            }
        }

        & $drawUI
    }

    $result = @()
    for ($si = 0; $si -lt $selectable.Count; $si++) {
        if ($selected[$si]) {
            $result += $selectable[$si]
        }
    }
    return $result
}

function Invoke-PackageUninstall {
    <#
    .SYNOPSIS
    Uninstalls packages across multiple package managers.

    .PARAMETER Packages
    Array of package objects with Manager, Name, and Version properties.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [array]$Packages
    )

    $results = @{ Uninstalled = 0; Failed = 0; Errors = @() }

    foreach ($pkg in $Packages) {
        Write-Host "  → $($pkg.Name)..." -ForegroundColor Yellow -NoNewline
        try {
            $output = switch ($pkg.Manager) {
                "scoop" { scoop uninstall $pkg.Name 2>&1 }
                "npm" { npm uninstall -g $pkg.Name 2>&1 }
                "pip" { pip uninstall -y $pkg.Name 2>&1 }
                "winget" {
                    # Include --version if available to handle multiple installed versions
                    $uninstallArgs = @("uninstall", "--id", $pkg.Name, "--exact")
                    if ($pkg.Version) {
                        $uninstallArgs += @("--version", $pkg.Version)
                    }
                    & winget $uninstallArgs 2>&1
                }
            }
            if ($LASTEXITCODE -eq 0) {
                Write-Host " ✅" -ForegroundColor Green
                $results.Uninstalled++
            } else {
                Write-Host " ❌" -ForegroundColor Red
                $results.Failed++
                $results.Errors += "$($pkg.Manager): $($pkg.Name) - $output"
            }
        } catch {
            Write-Host " ❌" -ForegroundColor Red
            $results.Failed++
            $results.Errors += "$($pkg.Manager): $($pkg.Name) - $_"
        }
    }

    return $results
}

function Get-InstalledPackages {
    [CmdletBinding()]
    param()

    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  INSTALLED PACKAGES                        ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

    Write-Host "Select packages to uninstall (or press ESC/Q to exit without changes)`n" -ForegroundColor Gray

    # Collection for uninstall selections
    $allPackagesToUninstall = @()

    # Scoop packages
    Write-Host "📦 Scoop packages:" -ForegroundColor Yellow
    Write-Host ""
    try {
        $scoopList = scoop list 2>&1 | Out-String
        $scoopLines = $scoopList -split "`n"
        $scoopPackages = @()
        $inData = $false

        foreach ($line in $scoopLines) {
            if ($line -match 'Name.*Version.*Source') {
                $inData = $true
                continue
            }
            if ($line -match '^-+') {
                continue
            }
            if ($inData -and $line.Trim().Length -gt 0) {
                $parts = $line -split '\s+' | Where-Object { $_.Trim() -ne '' }
                if ($parts.Count -ge 2) {
                    $scoopPackages += @{
                        Manager = "scoop"
                        Name = $parts[0]
                        Version = $parts[1]
                        Source = if ($parts.Count -ge 3) { $parts[2] } else { "" }
                        DisplayText = "$($parts[0]) - $($parts[1])"
                    }
                }
            }
        }

        if ($scoopPackages.Count -eq 0) {
            Write-Host "  No Scoop packages installed" -ForegroundColor Gray
        } else {
            Write-Host "  Found $($scoopPackages.Count) packages" -ForegroundColor Cyan

            # Use pagination for large lists
            $batchSize = 20
            $allSelections = @()
            $allSelectionsRef = [ref]$allSelections

            if ($scoopPackages.Count -gt $batchSize) {
                $startIndex = 0
                $batchNumber = 1
                $continueSelecting = $true

                while ($continueSelecting -and $startIndex -lt $scoopPackages.Count) {
                    $endIndex = [Math]::Min($startIndex + $batchSize, $scoopPackages.Count)
                    $currentBatch = $scoopPackages[$startIndex..($endIndex - 1)]

                    $result = Show-InlineBatchSelection `
                        -CurrentBatch $currentBatch `
                        -AllSelections $allSelectionsRef `
                        -Title "SCOOP PACKAGES (BATCH $batchNumber)" `
                        -BatchNumber $batchNumber `
                        -TotalShown $endIndex `
                        -TotalAvailable $scoopPackages.Count

                    if ($result.Cancelled) {
                        $continueSelecting = $false
                    } elseif (-not $result.FetchMore) {
                        $continueSelecting = $false
                    }

                    $startIndex = $endIndex
                    $batchNumber++
                }
            } else {
                $selectedPackages = Show-CheckboxSelection -Items $scoopPackages -Title "SELECT SCOOP PACKAGES TO UNINSTALL"
                if ($selectedPackages) { $allSelections = $selectedPackages }
            }

            if ($allSelections.Count -gt 0) {
                $allPackagesToUninstall += $allSelections
                Write-Host "`n  ✅ Added $($allSelections.Count) Scoop packages to uninstall queue" -ForegroundColor Green
            }
        }
    } catch {
        Write-Host "  ⚠️  Scoop not found" -ForegroundColor Red
    }

    # npm global packages
    Write-Host "`n📦 npm global packages:" -ForegroundColor Yellow
    Write-Host ""
    try {
        $npmList = npm list -g --depth=0 --json 2>&1 | Out-String
        $npmPackages = @()

        try {
            $npmData = $npmList | ConvertFrom-Json
            if ($npmData.dependencies) {
                foreach ($pkg in $npmData.dependencies.PSObject.Properties) {
                    $npmPackages += @{
                        Manager = "npm"
                        Name = $pkg.Name
                        Version = $pkg.Value.version
                        DisplayText = "$($pkg.Name) - $($pkg.Value.version)"
                    }
                }
            }
        } catch {
            # JSON parse failed, npm might not be available
        }

        if ($npmPackages.Count -eq 0) {
            Write-Host "  No npm global packages installed" -ForegroundColor Gray
        } else {
            Write-Host "  Found $($npmPackages.Count) packages" -ForegroundColor Cyan

            $batchSize = 20
            $allSelections = @()
            $allSelectionsRef = [ref]$allSelections

            if ($npmPackages.Count -gt $batchSize) {
                $startIndex = 0
                $batchNumber = 1
                $continueSelecting = $true

                while ($continueSelecting -and $startIndex -lt $npmPackages.Count) {
                    $endIndex = [Math]::Min($startIndex + $batchSize, $npmPackages.Count)
                    $currentBatch = $npmPackages[$startIndex..($endIndex - 1)]

                    $result = Show-InlineBatchSelection `
                        -CurrentBatch $currentBatch `
                        -AllSelections $allSelectionsRef `
                        -Title "NPM PACKAGES (BATCH $batchNumber)" `
                        -BatchNumber $batchNumber `
                        -TotalShown $endIndex `
                        -TotalAvailable $npmPackages.Count

                    if ($result.Cancelled) {
                        $continueSelecting = $false
                    } elseif (-not $result.FetchMore) {
                        $continueSelecting = $false
                    }

                    $startIndex = $endIndex
                    $batchNumber++
                }
            } else {
                $selectedPackages = Show-CheckboxSelection -Items $npmPackages -Title "SELECT NPM PACKAGES TO UNINSTALL"
                if ($selectedPackages) { $allSelections = $selectedPackages }
            }

            if ($allSelections.Count -gt 0) {
                $allPackagesToUninstall += $allSelections
                Write-Host "`n  ✅ Added $($allSelections.Count) npm packages to uninstall queue" -ForegroundColor Green
            }
        }
    } catch {
        Write-Host "  ⚠️  npm not found" -ForegroundColor Red
    }

    # pip packages
    Write-Host "`n📦 pip packages:" -ForegroundColor Yellow
    Write-Host ""
    try {
        $pythonCmd = Get-Command python -ErrorAction SilentlyContinue
        if (-not $pythonCmd) {
            Write-Host "  ⚠️  Python not found" -ForegroundColor Red
        } else {
            $pipList = pip list 2>&1 | Out-String
            $pipLines = $pipList -split "`n"
            $pipPackages = @()
            $inData = $false

            foreach ($line in $pipLines) {
                if ($line -match '^Package\s+Version') {
                    $inData = $true
                    continue
                }
                if ($line -match '^-+\s+-+') {
                    continue
                }
                if ($inData -and $line.Trim().Length -gt 0) {
                    $parts = $line -split '\s+' | Where-Object { $_.Trim() -ne '' }
                    if ($parts.Count -ge 2) {
                        $pipPackages += @{
                            Manager = "pip"
                            Name = $parts[0]
                            Version = $parts[1]
                            DisplayText = "$($parts[0]) - $($parts[1])"
                        }
                    }
                }
            }

            if ($pipPackages.Count -eq 0) {
                Write-Host "  No pip packages installed" -ForegroundColor Gray
            } else {
                Write-Host "  Found $($pipPackages.Count) packages" -ForegroundColor Cyan

                $batchSize = 20
                $allSelections = @()
                $allSelectionsRef = [ref]$allSelections

                if ($pipPackages.Count -gt $batchSize) {
                    $startIndex = 0
                    $batchNumber = 1
                    $continueSelecting = $true

                    while ($continueSelecting -and $startIndex -lt $pipPackages.Count) {
                        $endIndex = [Math]::Min($startIndex + $batchSize, $pipPackages.Count)
                        $currentBatch = $pipPackages[$startIndex..($endIndex - 1)]

                        $result = Show-InlineBatchSelection `
                            -CurrentBatch $currentBatch `
                            -AllSelections $allSelectionsRef `
                            -Title "PIP PACKAGES (BATCH $batchNumber)" `
                            -BatchNumber $batchNumber `
                            -TotalShown $endIndex `
                            -TotalAvailable $pipPackages.Count

                        if ($result.Cancelled) {
                            $continueSelecting = $false
                        } elseif (-not $result.FetchMore) {
                            $continueSelecting = $false
                        }

                        $startIndex = $endIndex
                        $batchNumber++
                    }
                } else {
                    $selectedPackages = Show-CheckboxSelection -Items $pipPackages -Title "SELECT PIP PACKAGES TO UNINSTALL"
                    if ($selectedPackages) { $allSelections = $selectedPackages }
                }

                if ($allSelections.Count -gt 0) {
                    $allPackagesToUninstall += $allSelections
                    Write-Host "`n  ✅ Added $($allSelections.Count) pip packages to uninstall queue" -ForegroundColor Green
                }
            }
        }
    } catch {
        Write-Host "  ⚠️  pip not found" -ForegroundColor Red
    }

    # winget packages
    Write-Host "`n📦 winget packages:" -ForegroundColor Yellow
    Write-Host ""
    try {
        $wingetOutput = winget list 2>&1 | Out-String

        $cleanedLines = $wingetOutput -split "`n" | Where-Object {
            $line = $_
            if (-not $line.Trim()) { return $false }
            if ($line -match '^\s*[\-\\/\|]\s*$') { return $false }
            if ($line.Trim() -match '^[\-\\/\|]$') { return $false }
            return $true
        }

        $headerLine = $null
        $separatorLine = $null
        $dataLines = @()
        $inData = $false

        foreach ($line in $cleanedLines) {
            if ($line -match 'Name.*Id.*Version' -and -not $headerLine) {
                $headerLine = $line
                continue
            }
            elseif ($line -match '^-+' -and $headerLine -and -not $separatorLine) {
                $separatorLine = $line
                $inData = $true
                continue
            }
            elseif ($line -match '^\d+\s+(package|upgrade|installed)' -or $line -match 'The following packages') {
                $inData = $false
            }
            elseif ($inData) {
                $dataLines += $line
            }
        }

        # Parse into structured objects
        $wingetPackages = @()
        if ($headerLine) {
            $namePos = $headerLine.IndexOf("Name")
            $idPos = $headerLine.IndexOf("Id")
            $versionPos = $headerLine.IndexOf("Version")

            foreach ($line in $dataLines) {
                try {
                    $packageName = if ($idPos -gt $namePos) {
                        $line.Substring($namePos, $idPos - $namePos).Trim()
                    } else { "" }

                    $packageId = if ($versionPos -gt $idPos) {
                        $line.Substring($idPos, $versionPos - $idPos).Trim()
                    } else { "" }

                    $sourcePos = $headerLine.IndexOf("Source")
                    $versionEndPos = if ($sourcePos -gt $versionPos) { $sourcePos } else { $line.Length }
                    $packageVersion = if ($versionEndPos -gt $versionPos -and $versionPos -lt $line.Length) {
                        $line.Substring($versionPos, [Math]::Min($versionEndPos - $versionPos, $line.Length - $versionPos)).Trim()
                    } else { "" }

                    if ($packageId -ne "") {
                        $wingetPackages += @{
                            Manager = "winget"
                            Name = $packageId
                            DisplayName = $packageName
                            Version = $packageVersion
                            DisplayText = "$packageName - $packageId ($packageVersion)"
                        }
                    }
                } catch {
                    continue
                }
            }
        }

        if ($wingetPackages.Count -eq 0) {
            Write-Host "  No winget packages found" -ForegroundColor Gray
        } else {
            Write-Host "  Found $($wingetPackages.Count) packages" -ForegroundColor Cyan

            $batchSize = 20
            $allSelections = @()
            $allSelectionsRef = [ref]$allSelections

            if ($wingetPackages.Count -gt $batchSize) {
                $startIndex = 0
                $batchNumber = 1
                $continueSelecting = $true

                while ($continueSelecting -and $startIndex -lt $wingetPackages.Count) {
                    $endIndex = [Math]::Min($startIndex + $batchSize, $wingetPackages.Count)
                    $currentBatch = $wingetPackages[$startIndex..($endIndex - 1)]

                    $result = Show-InlineBatchSelection `
                        -CurrentBatch $currentBatch `
                        -AllSelections $allSelectionsRef `
                        -Title "WINGET PACKAGES (BATCH $batchNumber)" `
                        -BatchNumber $batchNumber `
                        -TotalShown $endIndex `
                        -TotalAvailable $wingetPackages.Count

                    if ($result.Cancelled) {
                        $continueSelecting = $false
                    } elseif (-not $result.FetchMore) {
                        $continueSelecting = $false
                    }

                    $startIndex = $endIndex
                    $batchNumber++
                }
            } else {
                $selectedPackages = Show-CheckboxSelection -Items $wingetPackages -Title "SELECT WINGET PACKAGES TO UNINSTALL"
                if ($selectedPackages) { $allSelections = $selectedPackages }
            }

            if ($allSelections.Count -gt 0) {
                $allPackagesToUninstall += $allSelections
                Write-Host "`n  ✅ Added $($allSelections.Count) winget packages to uninstall queue" -ForegroundColor Green
            }
        }
    } catch {
        Write-Host "  ⚠️  winget not found" -ForegroundColor Red
    }

    # Process uninstallations
    if ($allPackagesToUninstall.Count -gt 0) {
        Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Red
        Write-Host "║  ⚠️  WARNING: PACKAGES TO UNINSTALL         ║" -ForegroundColor Red
        Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Red

        $byManager = $allPackagesToUninstall | Group-Object Manager
        Write-Host "Total: $($allPackagesToUninstall.Count) packages selected for removal`n" -ForegroundColor White

        foreach ($group in $byManager) {
            $managerName = $group.Name.ToUpper()
            Write-Host ('  {0} ({1} packages):' -f $managerName, $group.Count) -ForegroundColor Yellow
            foreach ($pkg in $group.Group) {
                Write-Host "    • $($pkg.Name) ($($pkg.Version))" -ForegroundColor White
            }
            Write-Host ""
        }

        Write-Host "⚠️  This action CANNOT be undone!" -ForegroundColor Red
        Write-Host ""

        # First confirmation
        Write-Host "Are you sure you want to uninstall these packages? (y/N): " -ForegroundColor Yellow -NoNewline
        $confirm1 = Read-Host
        if ($confirm1.ToLower() -ne "y") {
            Write-Host "`nUninstallation cancelled." -ForegroundColor Cyan
            return
        }

        # Second confirmation - type UNINSTALL
        Write-Host ""
        Write-Host "Type 'UNINSTALL' to confirm: " -ForegroundColor Red -NoNewline
        $confirm2 = Read-Host
        if ($confirm2 -ne "UNINSTALL") {
            Write-Host "`nUninstallation cancelled." -ForegroundColor Cyan
            return
        }

        Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Red
        Write-Host "║  UNINSTALLING PACKAGES                     ║" -ForegroundColor Red
        Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Red

        $results = Invoke-PackageUninstall -Packages $allPackagesToUninstall

        Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
        Write-Host "║  COMPLETE                                  ║" -ForegroundColor Cyan
        Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

        Write-Host "  ✅ Successfully uninstalled: $($results.Uninstalled)" -ForegroundColor Green
        if ($results.Failed -gt 0) {
            Write-Host "  ❌ Failed: $($results.Failed)" -ForegroundColor Red
            Write-Host "`nErrors:" -ForegroundColor Red
            foreach ($errorMsg in $results.Errors) {
                Write-Host "  • $errorMsg" -ForegroundColor Gray
            }
        }
    } else {
        Write-Host "`nNo packages selected for uninstallation." -ForegroundColor Gray
    }
}

function Test-PipVersionSatisfiesConstraint {
    param([string]$Version, [string]$ConstraintExpr)

    function Get-NormalizedVersion([string]$v) {
        if ($v -match '^\s*(\d+(?:\.\d+)*)') {
            $parts = @($Matches[1] -split '\.')
            while ($parts.Count -lt 4) { $parts += '0' }
            return [version]("{0}.{1}.{2}.{3}" -f $parts[0], $parts[1], $parts[2], $parts[3])
        }
        return $null
    }

    $targetVer = Get-NormalizedVersion $Version
    if (-not $targetVer) { return $true }

    foreach ($clause in ($ConstraintExpr -split ',')) {
        $clause = $clause.Trim()
        if ($clause -notmatch '^(==|!=|<=|>=|<|>|~=)\s*(.+)$') { continue }
        $op = $Matches[1]
        $clauseVer = Get-NormalizedVersion $Matches[2].Trim()
        if (-not $clauseVer) { continue }

        $satisfied = switch ($op) {
            '==' { $targetVer -eq $clauseVer }
            '!=' { $targetVer -ne $clauseVer }
            '<=' { $targetVer -le $clauseVer }
            '>=' { $targetVer -ge $clauseVer }
            '<'  { $targetVer -lt $clauseVer }
            '>'  { $targetVer -gt $clauseVer }
            '~=' { $targetVer -ge $clauseVer }
            default { $true }
        }
        if (-not $satisfied) { return $false }
    }
    return $true
}

function Get-PipOutputDependencyConflictSummary {
    param([string]$PipOutput)

    if ([string]::IsNullOrWhiteSpace($PipOutput)) {
        return $null
    }
    if ($PipOutput -notmatch 'dependency conflicts') {
        return $null
    }

    $lines = @($PipOutput -split "`r?`n" | Where-Object {
        $_ -match 'requires .+ but you have .+ which is incompatible'
    })
    if ($lines.Count -gt 0) {
        return ($lines | Select-Object -First 3) -join '; '
    }
    return 'pip reported dependency conflicts (see output above)'
}

function Write-PipUpgradeResult {
    param(
        [string]$PackageName,
        [string]$PipOutput,
        [int]$ExitCode
    )

    if ($ExitCode -ne 0) {
        Write-Host "  ❌ $PackageName update failed (exit $ExitCode)" -ForegroundColor Red
        return
    }

    $conflictSummary = Get-PipOutputDependencyConflictSummary -PipOutput $PipOutput
    if ($conflictSummary) {
        Write-Host "  ⚠️  $PackageName updated, but pip reported dependency conflicts" -ForegroundColor Yellow
        Write-Host "      $conflictSummary" -ForegroundColor DarkYellow
    }
    else {
        Write-Host "  ✅ $PackageName updated successfully" -ForegroundColor Green
    }
}

function Get-ScoopInstalledVersion {
    <#
    .SYNOPSIS
        Returns the version Scoop actually has linked as 'current' for a package.
    .DESCRIPTION
        Reads the installed manifest under <app>\current via 'scoop prefix'. Returns
        $null when the 'current' junction or its manifest is missing (e.g. after a
        failed update that uninstalled the old version but never finished installing
        the new one).
    #>
    param([Parameter(Mandatory)][string]$PackageName)

    try {
        $prefix = (scoop prefix $PackageName 6>$null 2>$null | Select-Object -Last 1)
        if ([string]::IsNullOrWhiteSpace($prefix)) { return $null }
        # Newer Scoop writes scoop-manifest.json; older releases used manifest.json
        $manifestPath = @('scoop-manifest.json', 'manifest.json') |
            ForEach-Object { Join-Path $prefix.Trim() $_ } |
            Where-Object { Test-Path -LiteralPath $_ } |
            Select-Object -First 1
        if (-not $manifestPath) { return $null }
        return (Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json).version
    }
    catch {
        return $null
    }
}

function Invoke-ScoopPackageUpdate {
    <#
    .SYNOPSIS
        Runs 'scoop update <name>' and reports the real outcome.
    .DESCRIPTION
        Scoop's exit code is not reliable: some failures (e.g. "isn't installed")
        exit 0, so success is only reported when the exit code is 0 AND the version
        linked as 'current' matches the expected new version afterwards.
    #>
    param(
        [Parameter(Mandatory)][string]$PackageName,
        [string]$ExpectedVersion
    )

    $global:LASTEXITCODE = 0
    scoop update $PackageName
    $exitCode = $LASTEXITCODE

    $installedVersion = Get-ScoopInstalledVersion -PackageName $PackageName

    if ($null -eq $installedVersion) {
        Write-Host "  ❌ $PackageName update failed: package is no longer installed correctly" -ForegroundColor Red
        Write-Host "      Try 'scoop reset $PackageName' to relink the previous version." -ForegroundColor DarkYellow
    }
    elseif ($exitCode -ne 0) {
        Write-Host "  ❌ $PackageName update failed (exit $exitCode); installed version is $installedVersion" -ForegroundColor Red
    }
    elseif ($ExpectedVersion -and $installedVersion -ne $ExpectedVersion) {
        Write-Host "  ❌ $PackageName update failed: still at $installedVersion (expected $ExpectedVersion)" -ForegroundColor Red
    }
    else {
        Write-Host "  ✅ $PackageName updated successfully ($installedVersion)" -ForegroundColor Green
    }
}

function Get-PipUpgradeBlockReason {
    param(
        [string]$PackageName,
        [hashtable]$ConstrainedPackages,
        [string]$TargetVersion = $null
    )

    $pkgNameLower = $PackageName.ToLower()

    if ($TargetVersion -and $ConstrainedPackages.ContainsKey($pkgNameLower)) {
        foreach ($constraint in $ConstrainedPackages[$pkgNameLower]) {
            if (-not (Test-PipVersionSatisfiesConstraint -Version $TargetVersion -ConstraintExpr $constraint.Constraint)) {
                return "blocked: $($TargetVersion) violates $($constraint.Parent)'s constraint ($($constraint.Constraint))"
            }
        }
    }

    $dryRunOutput = pip install --upgrade --upgrade-strategy only-if-needed $PackageName --dry-run 2>&1 | Out-String
    $wouldInstallLine = ($dryRunOutput -split "`r?`n") | Where-Object { $_ -match '^Would install ' } | Select-Object -First 1
    if (-not $wouldInstallLine) {
        return $null
    }

    $entries = ($wouldInstallLine -replace '^Would install ', '').Trim() -split '\s+'
    $entryNamesInThisInstall = @{}
    foreach ($entry in $entries) {
        if ($entry -match '^(?<name>.+)-(?<version>\d.*)$') {
            $entryNamesInThisInstall[$Matches['name'].ToLower()] = $true
        }
    }

    foreach ($entry in $entries) {
        if ($entry -notmatch '^(?<name>.+)-(?<version>\d.*)$') { continue }
        $entryName = $Matches['name'].ToLower()
        $entryVersion = $Matches['version']

        if (-not $ConstrainedPackages.ContainsKey($entryName)) { continue }

        foreach ($constraint in $ConstrainedPackages[$entryName]) {
            if ($entryNamesInThisInstall.ContainsKey($constraint.Parent.ToLower())) { continue }

            if (-not (Test-PipVersionSatisfiesConstraint -Version $entryVersion -ConstraintExpr $constraint.Constraint)) {
                return "blocked: would install $entryName $entryVersion, but $($constraint.Parent) requires $($constraint.Constraint)"
            }
        }
    }

    return $null
}

function Select-PackagesToUpdate {
    [CmdletBinding()]
    param()

    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  MANAGE PACKAGE UPDATES                    ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

    # Collect available updates
    $availableUpdates = @()

    # Map of package name -> list of {Parent, Constraint} for pip packages that another
    # installed package pins via < or ==. Populated during the pip check below (if
    # pipdeptree is available) and consulted again at install time, since an update can
    # pull in a constrained sub-dependency even when the selected package itself isn't
    # directly constrained (e.g. updating nab-project drags nab-index/nab-resolver along).
    $constrainedPackages = @{}

    # Check Scoop
    Write-Host "Checking Scoop for updates..." -ForegroundColor Gray
    try {
        # First, refresh bucket metadata (this is required for accurate status)
        Write-Host "  → Refreshing bucket metadata..." -ForegroundColor Gray
        scoop update

        Write-Host "  → Checking package status..." -ForegroundColor Gray
        $scoopStatus = scoop status *>&1 | Out-String
        Write-Host $scoopStatus

        if ($scoopStatus -notmatch "Latest versions for all apps are installed") {
            # Parse scoop status output for outdated packages
            # Format: Name Installed Version Latest Version Missing Dependencies Info
            #         ---- ----------------- -------------- -------------------- ----
            #         aws  2.31.16           2.31.18
            $scoopLines = $scoopStatus -split "`n"
            $inTable = $false

            foreach ($line in $scoopLines) {
                # Find the header line
                if ($line -match 'Name\s+Installed Version\s+Latest Version') {
                    $inTable = $true
                    continue
                }

                # Skip separator line
                if ($line -match '^-+') {
                    continue
                }

                # Parse table rows - only lines that have package data
                if ($inTable -and $line.Trim().Length -gt 0) {
                    # Split by whitespace, filtering empty entries
                    $parts = $line -split '\s+' | Where-Object { $_.Trim() -ne '' }

                    # Need at least 3 parts: Name, InstalledVersion, LatestVersion
                    if ($parts.Count -ge 3) {
                        $name = $parts[0]
                        $currentVer = $parts[1]
                        $newVer = $parts[2]

                        $availableUpdates += @{
                            Manager = "Scoop"
                            Name = $name
                            CurrentVersion = $currentVer
                            NewVersion = $newVer
                            DisplayText = "[$name] Scoop: $currentVer -> $newVer"
                        }
                    }
                }
            }
        }
    } catch {
        Write-Host "  ⚠️  Error checking Scoop" -ForegroundColor Red
    }

    # Check npm
    Write-Host "Checking npm for updates..." -ForegroundColor Gray
    try {
        # Get npm installation info to determine if we should manage npm package
        $npmInfo = Get-NpmInstallInfo

        # Capture npm output (includes both stderr and stdout)
        $npmRawOutput = npm outdated -g --json 2>&1 | Out-String

        # Extract JSON from output (npm outputs error text, then JSON, then more error text)
        # Find lines that form valid JSON (between first { and last })
        $lines = $npmRawOutput -split "`n"
        $jsonLines = @()
        $inJson = $false
        $braceCount = 0

        foreach ($line in $lines) {
            # Start capturing when we see opening brace
            if ($line.Trim() -match '^[\{\[]') {
                $inJson = $true
            }

            if ($inJson) {
                $jsonLines += $line

                # Count braces to find where JSON ends
                $braceCount += ($line.ToCharArray() | Where-Object { $_ -eq '{' -or $_ -eq '[' }).Count
                $braceCount -= ($line.ToCharArray() | Where-Object { $_ -eq '}' -or $_ -eq ']' }).Count

                # When braces are balanced, JSON object is complete
                if ($braceCount -eq 0) {
                    break
                }
            }
        }

        $npmOutdated = $null
        if ($jsonLines.Count -gt 0) {
            $jsonString = $jsonLines -join "`n"
            try {
                $npmOutdated = $jsonString | ConvertFrom-Json
            } catch {
                # JSON parsing failed, likely not valid JSON
                $npmOutdated = $null
            }
        }

        # Check if response contains authentication error (E401)
        if ($npmOutdated -and $npmOutdated.error -and $npmOutdated.error.code -eq "E401") {
            Write-Host "  ⚠️  npm authentication required (corporate registry)" -ForegroundColor Yellow
            $loginResponse = Read-Host "  Would you like to login now? (Y/n)"

            if ($loginResponse -notmatch '^[Nn]') {
                Write-Host "  Starting npm web authentication..." -ForegroundColor Cyan
                npm login --auth-type=web

                # Retry the outdated check after login
                Write-Host "  Retrying npm update check..." -ForegroundColor Gray
                $npmRawOutput = npm outdated -g --json 2>&1 | Out-String

                # Extract JSON from retry output
                $lines = $npmRawOutput -split "`n"
                $jsonLines = @()
                $inJson = $false
                $braceCount = 0

                foreach ($line in $lines) {
                    if ($line.Trim() -match '^[\{\[]') {
                        $inJson = $true
                    }

                    if ($inJson) {
                        $jsonLines += $line
                        $braceCount += ($line.ToCharArray() | Where-Object { $_ -eq '{' -or $_ -eq '[' }).Count
                        $braceCount -= ($line.ToCharArray() | Where-Object { $_ -eq '}' -or $_ -eq ']' }).Count

                        if ($braceCount -eq 0) {
                            break
                        }
                    }
                }

                $npmOutdated = $null
                if ($jsonLines.Count -gt 0) {
                    $jsonString = $jsonLines -join "`n"
                    try {
                        $npmOutdated = $jsonString | ConvertFrom-Json
                    } catch {
                        $npmOutdated = $null
                    }
                }

                # Check if retry still has error
                if ($npmOutdated -and $npmOutdated.error) {
                    Write-Host "  ⚠️  Still unable to check npm updates" -ForegroundColor Red
                    $npmOutdated = $null
                }
            } else {
                Write-Host "  Skipping npm update check" -ForegroundColor Gray
                $npmOutdated = $null
            }
        }

        if ($npmOutdated) {
            foreach ($pkg in $npmOutdated.PSObject.Properties) {
                # Skip error property if present
                if ($pkg.Name -eq "error") {
                    continue
                }

                # Skip npm package itself if it's Scoop-managed (let Scoop handle nodejs-lts updates)
                if ($pkg.Name -eq "npm" -and -not $npmInfo.ShouldManageNpmPackage) {
                    Write-Host "  → Skipping npm (managed by Scoop nodejs-lts)" -ForegroundColor DarkGray
                    continue
                }

                $availableUpdates += @{
                    Manager = "npm"
                    Name = $pkg.Name
                    CurrentVersion = $pkg.Value.current
                    NewVersion = $pkg.Value.latest
                    DisplayText = "[$($pkg.Name)] npm: $($pkg.Value.current) -> $($pkg.Value.latest)"
                }
            }
        }

        # npm outdated uses the configured registry for "latest", but transitive deps may still
        # be missing from corporate mirrors (e.g. yauzl@^3.4.0 not in JFrog while @vscode/vsce latest requires it).
        if ($availableUpdates | Where-Object { $_.Manager -eq 'npm' }) {
            Write-Host "  → Verifying npm updates against configured registry..." -ForegroundColor Gray
            for ($npmIdx = 0; $npmIdx -lt $availableUpdates.Count; $npmIdx++) {
                $npmUpdate = $availableUpdates[$npmIdx]
                if ($npmUpdate.Manager -ne 'npm') { continue }

                $resolveCheck = Test-NpmGlobalUpgradeResolvable -PackageName $npmUpdate.Name -NewVersion $npmUpdate.NewVersion
                if (-not $resolveCheck.Ok) {
                    Write-Host "    ⚠️  $($npmUpdate.Name): $($resolveCheck.Reason)" -ForegroundColor Yellow
                    $availableUpdates[$npmIdx] = @{
                        Manager = 'npm'
                        Name = $npmUpdate.Name
                        CurrentVersion = $npmUpdate.CurrentVersion
                        NewVersion = $npmUpdate.NewVersion
                        Unselectable = $true
                        BlockReason = $resolveCheck.Reason
                        DisplayText = "[$($npmUpdate.Name)] npm: $($npmUpdate.CurrentVersion) -> $($npmUpdate.NewVersion) - $($resolveCheck.Reason)"
                    }
                }
            }
        }
    } catch {
        Write-Host "  ⚠️  Error checking npm" -ForegroundColor Red
    }

    # Check pip
    Write-Host "Checking pip for updates..." -ForegroundColor Gray
    try {
        # Check if Python is available
        $pythonCmd = Get-Command python -ErrorAction SilentlyContinue
        if ($pythonCmd) {
            $pipOutdated = pip list --outdated 2>&1 | Out-String
            if ($pipOutdated -match "Package\s+Version\s+Latest") {
                # Parse pip list output
                # Format: Package    Version    Latest    Type
                #         -------    -------    ------    ----
                #         requests   2.28.0     2.31.0    wheel
                $pipLines = $pipOutdated -split "`n"
                $inTable = $false

                foreach ($line in $pipLines) {
                    # Skip notice lines
                    if ($line -match '^\[notice\]') {
                        continue
                    }

                    # Find the header line
                    if ($line -match 'Package\s+Version\s+Latest') {
                        $inTable = $true
                        continue
                    }

                    # Skip separator line
                    if ($line -match '^-+') {
                        continue
                    }

                    # Parse table rows - only lines that have package data
                    if ($inTable -and $line.Trim().Length -gt 0) {
                        # Split by whitespace, filtering empty entries
                        $parts = $line -split '\s+' | Where-Object { $_.Trim() -ne '' }

                        # Need at least 3 parts: Package, Version, Latest (Type is optional)
                        # Also verify the first part doesn't start with special characters
                        if ($parts.Count -ge 3 -and $parts[0] -notmatch '^\[') {
                            $name = $parts[0]
                            $currentVer = $parts[1]
                            $newVer = $parts[2]

                            $availableUpdates += @{
                                Manager = "pip"
                                Name = $name
                                CurrentVersion = $currentVer
                                NewVersion = $newVer
                                DisplayText = "[$name] pip: $currentVer -> $newVer"
                            }
                        }
                    }
                }

                # Filter out packages with strict dependency constraints using pipdeptree
                Write-Host "  → Checking dependency constraints..." -ForegroundColor Gray
                try {
                    $pipdeptreeCmd = Get-Command pipdeptree -ErrorAction SilentlyContinue
                    if ($pipdeptreeCmd) {
                        $depTree = pipdeptree --json 2>&1 | ConvertFrom-Json

                        # Build a map of packages that are dependencies with version constraints
                        foreach ($pkg in $depTree) {
                            foreach ($dep in $pkg.dependencies) {
                                $depName = $dep.package_name.ToLower()
                                $reqVer = $dep.required_version

                                # Check if there's an upper bound constraint (e.g. less than 79.0.0)
                                if ($reqVer -match '<' -or $reqVer -match '==') {
                                    if (-not $constrainedPackages.ContainsKey($depName)) {
                                        $constrainedPackages[$depName] = @()
                                    }
                                    $constrainedPackages[$depName] += @{
                                        Parent = $pkg.package.package_name
                                        Constraint = $reqVer
                                    }
                                }
                            }
                        }

                        # Mark pip updates that would fail (direct pin or dry-run cascade) as unselectable
                        Write-Host "  → Dry-run pip updates for dependency conflicts..." -ForegroundColor Gray
                        for ($pipIdx = 0; $pipIdx -lt $availableUpdates.Count; $pipIdx++) {
                            $pipUpdate = $availableUpdates[$pipIdx]
                            if ($pipUpdate.Manager -ne 'pip') { continue }

                            $blockReason = Get-PipUpgradeBlockReason -PackageName $pipUpdate.Name `
                                -ConstrainedPackages $constrainedPackages `
                                -TargetVersion $pipUpdate.NewVersion

                            if ($blockReason) {
                                Write-Host "    ⚠️  $($pipUpdate.Name): $blockReason" -ForegroundColor Yellow
                                $availableUpdates[$pipIdx] = @{
                                    Manager = 'pip'
                                    Name = $pipUpdate.Name
                                    CurrentVersion = $pipUpdate.CurrentVersion
                                    NewVersion = $pipUpdate.NewVersion
                                    Unselectable = $true
                                    BlockReason = $blockReason
                                    DisplayText = "[$($pipUpdate.Name)] pip: $($pipUpdate.CurrentVersion) -> $($pipUpdate.NewVersion) - $blockReason"
                                }
                            }
                        }
                    } else {
                        Write-Host "    ℹ️  pipdeptree not found - install with 'pip install pipdeptree' for dependency checking" -ForegroundColor Gray
                    }
                } catch {
                    Write-Host "    ⚠️  Error checking dependencies: $_" -ForegroundColor Yellow
                }
            }
        }
    } catch {
        Write-Host "  ⚠️  Error checking pip" -ForegroundColor Red
    }

    # Check winget
    Write-Host "Checking winget for updates..." -ForegroundColor Gray
    try {
        $wingetOutput = winget upgrade 2>&1 | Out-String
        $wingetLines = $wingetOutput -split "`n"

        $inTable = $false

        foreach ($line in $wingetLines) {
            # Find the header line (contains "Name" and "Id" and "Version" and "Available")
            if ($line -match 'Name.*Id.*Version.*Available') {
                $inTable = $true
                continue
            }

            # Skip the separator line (dashes)
            if ($line -match '^-+$') {
                continue
            }

            # Stop parsing when we hit the summary line
            if ($line -match '^\d+\s+upgrade') {
                break
            }

            # Parse table rows - only lines that are in the table and not empty
            if ($inTable -and $line.Trim().Length -gt 0) {
                # winget uses fixed-width columns with single spaces
                # Split by single or multiple spaces
                $parts = $line -split '\s+' | Where-Object { $_.Trim() -ne '' }

                # We need at least 4 parts: Name, Id, Version, Available (Source is optional 5th)
                if ($parts.Count -ge 4) {
                    # Name might be multiple words, so we need to be smart about this
                    # The last part is Source (if present), before that is Available, before that is Version, before that is Id
                    # Everything before Id is the Name

                    if ($parts.Count -eq 5) {
                        # Has Source column: Name Id Version Available Source
                        # But Name might be multiple words, so check if last item looks like a source
                        # $parts[-1] is source (not used)
                        $newVer = $parts[-2]
                        $currentVer = $parts[-3]
                        $id = $parts[-4]
                        # Everything else is the name
                        $name = ($parts[0..($parts.Count - 5)] -join ' ').Trim()
                    } elseif ($parts.Count -eq 4) {
                        # No Source or Name is single word: Name Id Version Available
                        $newVer = $parts[-1]
                        $currentVer = $parts[-2]
                        $id = $parts[-3]
                        $name = $parts[0]
                    } else {
                        # More than 5 parts means Name has multiple words
                        # Assume format: Name(multi-word) Id Version Available Source
                        # $parts[-1] is source (not used)
                        $newVer = $parts[-2]
                        $currentVer = $parts[-3]
                        $id = $parts[-4]
                        $name = ($parts[0..($parts.Count - 5)] -join ' ').Trim()
                    }

                    # Validate this is actually a data row (not a header or separator)
                    # Check that ID looks like a real package ID (contains a dot usually)
                    if ($id -and $id -match '\.' -and
                        $currentVer -notmatch '^(Version|-+)$' -and
                        $newVer -notmatch '^(Available|Source|-+)$' -and
                        $newVer -ne $currentVer) {

                        $displaySuffix = ''
                        if (Get-WingetStagingUpgradeForPackage -PackageId $id) {
                            $displaySuffix = ' [staged install]'
                        }

                        $availableUpdates += @{
                            Manager = "winget"
                            Name = $id
                            DisplayName = $name
                            CurrentVersion = $currentVer
                            NewVersion = $newVer
                            DisplayText = "[$name] winget: $currentVer -> $newVer$displaySuffix"
                        }
                    }
                }
            }
        }
    } catch {
        Write-Host "  ⚠️  Error checking winget" -ForegroundColor Red
    }

    if ($availableUpdates.Count -eq 0) {
        Write-Host "`n✅ All packages are up to date!" -ForegroundColor Green
        return
    }

    $selectableUpdates = @(Sort-PackageUpdateItems -Items @($availableUpdates | Where-Object { -not $_.Unselectable }))
    $blockedUpdates = @(Sort-PackageUpdateItems -Items @($availableUpdates | Where-Object { $_.Unselectable }))

    if ($selectableUpdates.Count -eq 0 -and $blockedUpdates.Count -gt 0) {
        Write-Host "`nNo installable updates (all candidates blocked by registry or dependencies)." -ForegroundColor Yellow
    }
    else {
        Write-Host "`nAvailable updates:" -ForegroundColor Yellow
    }

    $selectedPackages = Show-ManageUpdatesSelection `
        -SelectableUpdates $selectableUpdates `
        -BlockedUpdates $blockedUpdates

    if (-not $selectedPackages -or $selectedPackages.Count -eq 0) {
        if ($null -eq $selectedPackages) {
            Write-Host "`nCancelled." -ForegroundColor Yellow
        } else {
            Write-Host "`nNo packages selected." -ForegroundColor Yellow
        }
        return
    }

    Clear-Host
    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Magenta
    Write-Host "║  INSTALLING SELECTED UPDATES               ║" -ForegroundColor Magenta
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Magenta

    Write-Host "Installing $($selectedPackages.Count) packages...`n" -ForegroundColor Cyan

    try {
        foreach ($pkg in $selectedPackages) {
            Write-Host "→ Updating $($pkg.Name) ($($pkg.Manager))..." -ForegroundColor Yellow

            try {
                if ($pkg.Manager -eq "Scoop") {
                    Invoke-ScoopPackageUpdate -PackageName $pkg.Name -ExpectedVersion $pkg.NewVersion
                } elseif ($pkg.Manager -eq "npm") {
                    if ($pkg.Unselectable) {
                        Write-Host "  ⚠️  Skipped $($pkg.Name): $($pkg.BlockReason)" -ForegroundColor Yellow
                    } else {
                        npm install -g "$($pkg.Name)@$($pkg.NewVersion)"
                        if ($LASTEXITCODE -eq 0) {
                            Write-Host "  ✅ $($pkg.Name) updated successfully" -ForegroundColor Green
                        } else {
                            Write-Host "  ❌ $($pkg.Name) update failed (exit $LASTEXITCODE)" -ForegroundColor Red
                        }
                    }
                } elseif ($pkg.Manager -eq "winget") {
                    $wingetExit = Invoke-WingetPackageUpgrade -PackageId $pkg.Name -TargetVersion $pkg.NewVersion
                    if ($wingetExit -is [array]) {
                        $wingetExit = ($wingetExit | Select-Object -Last 1)
                    }
                    try {
                        $wingetExit = [int]$wingetExit
                    }
                    catch {
                        $wingetExit = 1
                    }
                    if ($wingetExit -eq 0) {
                        Write-Host "  ✅ $($pkg.Name) updated successfully" -ForegroundColor Green
                    } else {
                        Write-Host "  ❌ $($pkg.Name) update failed (exit $wingetExit)" -ForegroundColor Red
                    }
                } elseif ($pkg.Manager -eq "pip") {
                    # pip itself requires special update command
                    if ($pkg.Name -eq "pip") {
                        $pipOutput = python.exe -m pip install --upgrade pip 2>&1 | Out-String
                        if ($pipOutput.Trim().Length -gt 0) {
                            Write-Host $pipOutput.TrimEnd()
                        }
                        Write-PipUpgradeResult -PackageName $pkg.Name -PipOutput $pipOutput -ExitCode $LASTEXITCODE
                    } elseif ($pkg.Unselectable) {
                        Write-Host "  ⚠️  Skipped $($pkg.Name): $($pkg.BlockReason)" -ForegroundColor Yellow
                    } else {
                        $blockReason = Get-PipUpgradeBlockReason -PackageName $pkg.Name -ConstrainedPackages $constrainedPackages -TargetVersion $pkg.NewVersion
                        if ($blockReason) {
                            Write-Host "  ⚠️  Skipped $($pkg.Name): $blockReason" -ForegroundColor Yellow
                        } else {
                            $pipOutput = pip install --upgrade --upgrade-strategy only-if-needed $pkg.Name 2>&1 | Out-String
                            if ($pipOutput.Trim().Length -gt 0) {
                                Write-Host $pipOutput.TrimEnd()
                            }
                            Write-PipUpgradeResult -PackageName $pkg.Name -PipOutput $pipOutput -ExitCode $LASTEXITCODE
                        }
                    }
                }
            } catch {
                Write-Host "  ❌ Error updating $($pkg.Name): $_" -ForegroundColor Red
            }
            Write-Host ""
        }
    }
    finally {
        Reset-ConsoleForMenu
    }

    Write-Host "✅ Update process complete!" -ForegroundColor Green
}

function Show-CheckboxSelection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [array]$Items,

        [Parameter(Mandatory=$true)]
        [string]$Title,

        [Parameter(Mandatory=$false)]
        [string]$Instructions = "Use Up/Down arrows to navigate, Space to select/deselect, Enter to confirm",

        [Parameter(Mandatory=$false)]
        [switch]$UseClearHost = $false,

        [Parameter(Mandatory=$false)]
        [scriptblock]$CustomKeyHandler = $null,

        [Parameter(Mandatory=$false)]
        [hashtable]$CustomInstructions = @{},

        [Parameter(Mandatory=$false)]
        [switch]$AllowAllItemsSelection = $false
    )

    if ($Items.Count -eq 0) {
        return @()
    }

    $selectedIndexes = @()
    for ($i = 0; $i -lt $Items.Count; $i++) {
        $selectedIndexes += $false
    }

    $currentIndex = 0
    $done = $false
    $startLine = 0

    # Function to draw the UI (for Clear-Host mode only in loop)
    $drawUI = {
        Clear-Host

        # Draw header (skip if title is blank/whitespace - caller is providing their own header)
        if (-not [string]::IsNullOrWhiteSpace($Title)) {
            Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
            Write-Host "║ $($Title.PadRight(42)) ║" -ForegroundColor Cyan
            Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

            Write-Host $Instructions -ForegroundColor Gray

            # Show custom instructions if provided
            if ($CustomInstructions.Count -gt 0) {
                foreach ($key in $CustomInstructions.Keys) {
                    Write-Host $CustomInstructions[$key] -ForegroundColor Gray
                }
            } else {
                Write-Host "Press A to select all, N to deselect all, Q to cancel`n" -ForegroundColor Gray
            }
        }

        # Draw items
        for ($i = 0; $i -lt $Items.Count; $i++) {
            $item = $Items[$i]
            $isInstalled = if ($item -is [hashtable] -and $item.ContainsKey('Installed')) { $item.Installed } else { $false }
            $isUnselectable = if ($item -is [hashtable] -and $item.ContainsKey('Unselectable')) { $item.Unselectable } else { $false }
            $displayText = if ($item.DisplayText) { $item.DisplayText } else { $item.ToString() }

            # Truncate to console width
            $maxWidth = [Console]::WindowWidth - 10
            if ($displayText.Length -gt $maxWidth) {
                $displayText = $displayText.Substring(0, $maxWidth - 3) + "..."
            }

            $checkbox = if ($selectedIndexes[$i]) { "[x]" } else { "[ ]" }
            $arrow = if ($i -eq $currentIndex) { ">" } else { " " }
            $line = "$arrow $checkbox $displayText"

            # Simple color output for Clear-Host mode
            $color = if ($i -eq $currentIndex) { "Green" } else { "White" }
            if ($isInstalled -or $isUnselectable) { $color = "DarkGray" }
            Write-Host $line -ForegroundColor $color
        }
    }

    # Initial draw based on mode
    if ($UseClearHost) {
        & $drawUI
    } else {
        # Draw header once for cursor positioning mode (skip if title is blank/whitespace)
        if (-not [string]::IsNullOrWhiteSpace($Title)) {
            Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
            Write-Host "║ $($Title.PadRight(42)) ║" -ForegroundColor Cyan
            Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

            Write-Host $Instructions -ForegroundColor Gray

            # Show custom instructions if provided
            if ($CustomInstructions.Count -gt 0) {
                foreach ($key in $CustomInstructions.Keys) {
                    Write-Host $CustomInstructions[$key] -ForegroundColor Gray
                }
            } else {
                Write-Host "Press A to select all, N to deselect all, Q to cancel`n" -ForegroundColor Gray
            }
        }

        $startLine = [Console]::CursorTop

        # Draw initial list once (let console scroll naturally)
        for ($i = 0; $i -lt $Items.Count; $i++) {
            $item = $Items[$i]
            $isInstalled = if ($item -is [hashtable] -and $item.ContainsKey('Installed')) { $item.Installed } else { $false }
            $isUnselectable = if ($item -is [hashtable] -and $item.ContainsKey('Unselectable')) { $item.Unselectable } else { $false }
            $displayText = if ($item.DisplayText) { $item.DisplayText } else { $item.ToString() }

            # Truncate to console width
            $maxWidth = [Console]::WindowWidth - 10
            if ($displayText.Length -gt $maxWidth) {
                $displayText = $displayText.Substring(0, $maxWidth - 3) + "..."
            }

            # Use same format as redraw: arrow space checkbox space text
            $line = "  [ ] $displayText"
            if ($isInstalled -or $isUnselectable) {
                Write-Host $line -ForegroundColor DarkGray
            } else {
                Write-Host $line
            }
        }

        # After drawing, recalculate startLine (window may have scrolled)
        $endLine = [Console]::CursorTop
        $startLine = $endLine - $Items.Count
    }

    while (-not $done) {
        # Redraw UI based on mode
        if ($UseClearHost) {
            & $drawUI
        } else {
            # Redraw selection list using cursor positioning
            for ($i = 0; $i -lt $Items.Count; $i++) {
                try {
                    [Console]::SetCursorPosition(0, $startLine + $i)
                } catch {
                    # If we can't set position, we're likely at buffer limit
                    continue
                }

                $item = $Items[$i]
                $isInstalled = if ($item -is [hashtable] -and $item.ContainsKey('Installed')) { $item.Installed } else { $false }
                $isUnselectable = if ($item -is [hashtable] -and $item.ContainsKey('Unselectable')) { $item.Unselectable } else { $false }
                $checkbox = if ($selectedIndexes[$i]) { "[x]" } else { "[ ]" }
                $arrow = if ($i -eq $currentIndex) { ">" } else { " " }

                $displayText = if ($item.DisplayText) { $item.DisplayText } else { $item.ToString() }

                # Truncate to console width to prevent wrapping
                $maxWidth = [Console]::WindowWidth - 10
                if ($displayText.Length -gt $maxWidth) {
                    $displayText = $displayText.Substring(0, $maxWidth - 3) + "..."
                }

                # Build line with padding to clear entire line
                $line = "$arrow $checkbox $displayText"
                # Ensure we pad to full console width to clear any previous content
                $line = $line.PadRight([Console]::WindowWidth - 1)

                # Write with color based on current selection and installed status
                if ($isInstalled -or $isUnselectable) {
                    [Console]::ForegroundColor = [ConsoleColor]::DarkGray
                } elseif ($i -eq $currentIndex) {
                    [Console]::ForegroundColor = [ConsoleColor]::Green
                } else {
                    [Console]::ForegroundColor = [ConsoleColor]::White
                }
                [Console]::Write($line)
                [Console]::ResetColor()
            }
        }

        $key = [Console]::ReadKey($true)

        # Try custom key handler first
        $customHandled = $false
        if ($CustomKeyHandler) {
            $customResult = & $CustomKeyHandler -Key $key -CurrentIndex ([ref]$currentIndex) -SelectedIndexes ([ref]$selectedIndexes) -Done ([ref]$done) -Items $Items
            if ($customResult -eq $true) {
                $customHandled = $true
            }
        }

        # Standard key handling if not handled by custom handler
        if (-not $customHandled) {
            switch ($key.Key) {
                'UpArrow' {
                    $currentIndex = ($currentIndex - 1 + $Items.Count) % $Items.Count
                }
                'DownArrow' {
                    $currentIndex = ($currentIndex + 1) % $Items.Count
                }
                'Spacebar' {
                    $item = $Items[$currentIndex]
                    if (Test-CheckboxItemSelectable -Item $item -AllowAllItemsSelection:$AllowAllItemsSelection) {
                        $selectedIndexes[$currentIndex] = -not $selectedIndexes[$currentIndex]
                    }
                }
                'A' {
                    for ($i = 0; $i -lt $selectedIndexes.Count; $i++) {
                        $item = $Items[$i]
                        if (Test-CheckboxItemSelectable -Item $item -AllowAllItemsSelection:$AllowAllItemsSelection) {
                            $selectedIndexes[$i] = $true
                        }
                    }
                }
                'N' {
                    for ($i = 0; $i -lt $selectedIndexes.Count; $i++) {
                        $selectedIndexes[$i] = $false
                    }
                }
                'Enter' {
                    $done = $true
                }
                'Q' {
                    # Clean up based on mode
                    if (-not $UseClearHost) {
                        [Console]::SetCursorPosition(0, $startLine + $Items.Count)
                        Write-Host ""
                    } else {
                        Write-Host "`nCancelled." -ForegroundColor Yellow
                    }
                    return $null  # Return null to indicate cancellation
                }
            }
        }
    }

    # Clean up based on mode
    if (-not $UseClearHost) {
        [Console]::SetCursorPosition(0, $startLine + $Items.Count)
        Write-Host ""
    }

    # Return selected items
    $selected = @()
    for ($i = 0; $i -lt $Items.Count; $i++) {
        if ($selectedIndexes[$i]) {
            $selected += $Items[$i]
        }
    }

    return $selected
}

function Show-InlineBatchSelection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [array]$CurrentBatch,

        [Parameter(Mandatory=$true)]
        [ref]$AllSelections,

        [Parameter(Mandatory=$true)]
        [string]$Title,

        [Parameter(Mandatory=$false)]
        [int]$BatchNumber = 1,

        [Parameter(Mandatory=$false)]
        [int]$TotalShown = 0,

        [Parameter(Mandatory=$false)]
        [int]$TotalAvailable = 0
    )

    if ($CurrentBatch.Count -eq 0) {
        return @{
            Continue = $false
            FetchMore = $false
        }
    }

    $selectedIndexes = @()
    for ($i = 0; $i -lt $CurrentBatch.Count; $i++) {
        $selectedIndexes += $false
    }

    $currentIndex = 0
    $done = $false

    # Draw initial UI
    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║ $($Title.PadRight(42)) ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝" -ForegroundColor Cyan

    $moreAvailable = $TotalShown -lt $TotalAvailable
    Write-Host "Showing $TotalShown of $TotalAvailable | Selected: $($AllSelections.Value.Count)" -ForegroundColor Yellow
    Write-Host "Use Up/Down arrows, Space to select, Enter when done" -ForegroundColor Gray
    if ($moreAvailable) {
        Write-Host "Press M to save selections and fetch More, A for all, N for none, Q to cancel" -ForegroundColor Cyan
    } else {
        Write-Host "Press A to select all, N to deselect all, Q to cancel" -ForegroundColor Gray
    }
    Write-Host ""

    $startLine = [Console]::CursorTop

    # Draw initial list once (let console scroll naturally)
    for ($i = 0; $i -lt $CurrentBatch.Count; $i++) {
        $item = $CurrentBatch[$i]
        $isInstalled = if ($item -is [hashtable] -and $item.ContainsKey('Installed')) { $item.Installed } else { $false }
        $displayText = if ($item.DisplayText) { $item.DisplayText } else { $item.ToString() }

        # Truncate to console width
        $maxWidth = [Console]::WindowWidth - 10
        if ($displayText.Length -gt $maxWidth) {
            $displayText = $displayText.Substring(0, $maxWidth - 3) + "..."
        }

        $line = "  [ ] $displayText"
        if ($isInstalled) {
            Write-Host $line -ForegroundColor DarkGray
        } else {
            Write-Host $line
        }
    }

    # After drawing, recalculate startLine (window may have scrolled)
    $endLine = [Console]::CursorTop
    $startLine = $endLine - $CurrentBatch.Count

    while (-not $done) {
        # Redraw selection list
        for ($i = 0; $i -lt $CurrentBatch.Count; $i++) {
            try {
                [Console]::SetCursorPosition(0, $startLine + $i)
            } catch {
                # If we can't set position, we're likely at buffer limit
                continue
            }

            $item = $CurrentBatch[$i]
            $isInstalled = if ($item -is [hashtable] -and $item.ContainsKey('Installed')) { $item.Installed } else { $false }
            $checkbox = if ($selectedIndexes[$i]) { "[x]" } else { "[ ]" }
            $arrow = if ($i -eq $currentIndex) { ">" } else { " " }

            $displayText = if ($item.DisplayText) { $item.DisplayText } else { $item.ToString() }

            # Truncate to console width to prevent wrapping
            $maxWidth = [Console]::WindowWidth - 10
            if ($displayText.Length -gt $maxWidth) {
                $displayText = $displayText.Substring(0, $maxWidth - 3) + "..."
            }

            # Build line
            $line = "$arrow $checkbox $displayText"

            # Pad to clear any previous longer content
            $lineWidth = [Math]::Min($line.Length + 5, [Console]::WindowWidth - 1)
            $line = $line.PadRight($lineWidth)

            # Write with color based on current selection and installed status
            if ($isInstalled) {
                [Console]::ForegroundColor = [ConsoleColor]::DarkGray
            } elseif ($i -eq $currentIndex) {
                [Console]::ForegroundColor = [ConsoleColor]::Green
            } else {
                [Console]::ForegroundColor = [ConsoleColor]::White
            }
            [Console]::Write($line)
            [Console]::ResetColor()
        }

        $key = [Console]::ReadKey($true)

        switch ($key.Key) {
            'UpArrow' {
                $currentIndex = ($currentIndex - 1 + $CurrentBatch.Count) % $CurrentBatch.Count
            }
            'DownArrow' {
                $currentIndex = ($currentIndex + 1) % $CurrentBatch.Count
            }
            'Spacebar' {
                # Only allow selection of non-installed packages
                $item = $CurrentBatch[$currentIndex]
                $isInstalled = if ($item -is [hashtable] -and $item.ContainsKey('Installed')) { $item.Installed } else { $false }
                if (-not $isInstalled) {
                    $selectedIndexes[$currentIndex] = -not $selectedIndexes[$currentIndex]
                }
            }
            'A' {
                # Select all non-installed packages only
                for ($i = 0; $i -lt $selectedIndexes.Count; $i++) {
                    $item = $CurrentBatch[$i]
                    $isInstalled = if ($item -is [hashtable] -and $item.ContainsKey('Installed')) { $item.Installed } else { $false }
                    if (-not $isInstalled) {
                        $selectedIndexes[$i] = $true
                    }
                }
            }
            'N' {
                for ($i = 0; $i -lt $selectedIndexes.Count; $i++) {
                    $selectedIndexes[$i] = $false
                }
            }
            'M' {
                if ($moreAvailable) {
                    # Move cursor past the selection list to continue normal output
                    [Console]::SetCursorPosition(0, $startLine + $CurrentBatch.Count)
                    Write-Host ""  # Add blank line after selection

                    # Add selections from this batch
                    for ($i = 0; $i -lt $CurrentBatch.Count; $i++) {
                        if ($selectedIndexes[$i]) {
                            $AllSelections.Value += $CurrentBatch[$i]
                        }
                    }
                    return @{
                        Continue = $true
                        FetchMore = $true
                    }
                }
            }
            'Enter' {
                $done = $true
            }
            'Q' {
                # Move cursor past the selection list to continue normal output
                [Console]::SetCursorPosition(0, $startLine + $CurrentBatch.Count)
                Write-Host ""  # Add blank line after selection

                return @{
                    Continue = $false
                    FetchMore = $false
                    Cancelled = $true
                }
            }
        }
    }

    # Move cursor past the selection list to continue normal output
    [Console]::SetCursorPosition(0, $startLine + $CurrentBatch.Count)
    Write-Host ""  # Add blank line after selection

    # Add final selections from this batch
    for ($i = 0; $i -lt $CurrentBatch.Count; $i++) {
        if ($selectedIndexes[$i]) {
            $AllSelections.Value += $CurrentBatch[$i]
        }
    }

    return @{
        Continue = $true
        FetchMore = $false
    }
}

function Search-Packages {
    [CmdletBinding()]
    param()

    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  SEARCH PACKAGES                           ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

    $searchTerm = Read-Host "Enter search term"

    if ([string]::IsNullOrWhiteSpace($searchTerm)) {
        Write-Host "Search cancelled - no search term provided." -ForegroundColor Yellow
        return
    }

    # Determine default scope from config (defaults to installed)
    $defaultScopeIndex = 0  # 0 = installed, 1 = globally available
    if ($script:Config.PSObject.Properties['packageManager'] -and
        $script:Config.packageManager.PSObject.Properties['lastSearchScope'] -and
        $script:Config.packageManager.lastSearchScope -eq 'global') {
        $defaultScopeIndex = 1
    }

    # Interactive horizontal scope selection — ◄► arrows or single-key I/G
    $scopeIndex = $defaultScopeIndex
    Write-Host "  I / G to select, ◄► arrows to toggle + ⏎ to confirm" -ForegroundColor DarkGray
    $promptRow = [Console]::CursorTop

    $renderScope = {
        param([int]$idx)
        Write-Host "  Search scope: " -NoNewline
        if ($idx -eq 0) {
            Write-Host '[ (I)nstalled ] ' -ForegroundColor Cyan -NoNewline
            Write-Host "  (G)lobally available  " -ForegroundColor DarkGray
        }
        else {
            Write-Host "  (I)nstalled   " -ForegroundColor DarkGray -NoNewline
            Write-Host '[ (G)lobally available ]' -ForegroundColor Cyan
        }
    }

    & $renderScope $scopeIndex

    $scopeDone = $false
    while (-not $scopeDone) {
        $key = [Console]::ReadKey($true)
        switch ($key.Key) {
            'LeftArrow'  { $scopeIndex = 0 }
            'RightArrow' { $scopeIndex = 1 }
            'Enter'      { $scopeDone = $true }
        }
        switch ($key.KeyChar.ToString().ToLower()) {
            'i' { $scopeIndex = 0; $scopeDone = $true }
            'g' { $scopeIndex = 1; $scopeDone = $true }
        }
        [Console]::SetCursorPosition(0, $promptRow)
        & $renderScope $scopeIndex
    }

    $searchInstalled = ($scopeIndex -eq 0)

    # Persist chosen scope to config.json for next session
    $configPath = Join-Path $PSScriptRoot "config.json"
    $configToSave = Get-Content $configPath -Raw | ConvertFrom-Json
    if (-not $configToSave.PSObject.Properties['packageManager']) {
        $configToSave | Add-Member -NotePropertyName 'packageManager' -NotePropertyValue ([PSCustomObject]@{}) -Force
    }
    $scopeValue = if ($searchInstalled) { 'installed' } else { 'global' }
    if ($configToSave.packageManager.PSObject.Properties['lastSearchScope']) {
        $configToSave.packageManager.lastSearchScope = $scopeValue
    }
    else {
        $configToSave.packageManager | Add-Member -NotePropertyName 'lastSearchScope' -NotePropertyValue $scopeValue -Force
    }
    $configToSave | ConvertTo-Json -Depth 10 | Set-Content $configPath -Encoding UTF8
    $script:Config = $configToSave

    if (-not $searchInstalled) {
        Write-Host "`nSearching globally for '$searchTerm' (installed packages highlighted in green)...`n" -ForegroundColor Cyan
    }
    else {
        Write-Host "`nSearching installed packages for '$searchTerm'...`n" -ForegroundColor Cyan
    }

    # Master collection for ALL package manager selections
    $script:AllPackageSelections = @()

    # Get list of installed packages for highlighting when searching globally
    $installedScoop = @()
    $installedNpm = @()
    $installedPip = @()
    $installedWinget = @()

    if (-not $searchInstalled) {
        Write-Host "  Loading installed packages for highlighting..." -ForegroundColor Gray -NoNewline

        # Get installed Scoop packages using JSON export (silent)
        try {
            # Use scoop export which outputs JSON without console headers
            $scoopExportJson = scoop export 2>&1 | Out-String | ConvertFrom-Json
            $installedScoop = @()

            # Extract package names from JSON
            if ($scoopExportJson.apps) {
                foreach ($app in $scoopExportJson.apps) {
                    if ($app.Name) {
                        $installedScoop += $app.Name
                    }
                }
            }
            Write-Host " Scoop ✓" -ForegroundColor Green -NoNewline
        } catch { }

        # Get installed npm packages
        try {
            $npmList = npm list -g --depth=0 --json 2>&1 | ConvertFrom-Json
            if ($npmList.dependencies) {
                $installedNpm = $npmList.dependencies.PSObject.Properties.Name
            }
            Write-Host " npm ✓" -ForegroundColor Green -NoNewline
        } catch { }

        # Get installed pip packages
        try {
            $pythonCmd = Get-Command python -ErrorAction SilentlyContinue
            if ($pythonCmd) {
                $pipList = pip list --format=freeze 2>&1 | Out-String
                $installedPip = ($pipList -split "`n" | Where-Object { $_ -match '\S' } | ForEach-Object {
                    if ($_ -match '^([^=]+)') { $matches[1] }
                })
            }
            Write-Host " pip ✓" -ForegroundColor Green -NoNewline
        } catch { }

        # Get installed winget packages
        try {
            $wingetListOutput = winget list 2>&1 | Out-String
            $wingetListLines = $wingetListOutput -split "`n"
            $inTable = $false
            foreach ($line in $wingetListLines) {
                if ($line -match 'Name.*Id.*Version') {
                    $inTable = $true
                    continue
                }
                if ($inTable -and $line.Trim().Length -gt 0 -and $line -notmatch '^-+$' -and $line -notmatch '^\d+\s+(upgrade|package)') {
                    # Extract package ID (second column typically)
                    # Use more robust parsing to handle various winget output formats
                    $parts = $line -split '\s{2,}' | Where-Object { $_.Trim() -ne '' }
                    if ($parts.Count -ge 2) {
                        # Trim and normalize the package ID (remove extra whitespace, special chars)
                        $packageId = $parts[1].Trim() -replace '\s+$',''
                        if ($packageId -ne '' -and $packageId -notmatch '^[\-\\/\|]') {
                            $installedWinget += $packageId
                        }
                    }
                }
            }
            Write-Host " winget ✓" -ForegroundColor Green
        } catch { }
        Write-Host ""
    }

    # Search Scoop
    Write-Host "📦 Scoop results:" -ForegroundColor Yellow
    Write-Host ""
    try {
        if ($searchInstalled) {
            # Search installed packages only - with uninstall selection
            $scoopList = scoop list 2>&1 | Out-String
            $allLines = $scoopList -split "`n"

            # Parse into structured objects for checkbox selection
            $scoopInstalledResults = @()
            $inData = $false

            foreach ($line in $allLines) {
                if ($line -match 'Name.*Version.*Source') {
                    $inData = $true
                    continue
                }
                if ($line -match '^-+') {
                    continue
                }
                if ($inData -and $line.Trim().Length -gt 0 -and $line -match $searchTerm) {
                    # Parse: Name Version Source Updated
                    $parts = $line -split '\s+' | Where-Object { $_.Trim() -ne '' }
                    if ($parts.Count -ge 2) {
                        $pkgName = $parts[0]
                        $pkgVersion = $parts[1]
                        $pkgSource = if ($parts.Count -ge 3) { $parts[2] } else { "" }

                        $scoopInstalledResults += @{
                            Manager = "scoop"
                            Name = $pkgName
                            Version = $pkgVersion
                            Source = $pkgSource
                            DisplayText = "$pkgName - $pkgVersion ($pkgSource)"
                        }
                    }
                }
            }

            if ($scoopInstalledResults.Count -eq 0) {
                Write-Host "  No matches found" -ForegroundColor Gray
            } else {
                Write-Host "  Found $($scoopInstalledResults.Count) installed packages matching '$searchTerm'" -ForegroundColor Cyan
                Write-Host "  Select packages to uninstall..." -ForegroundColor Gray
                Write-Host ""

                # Use pagination for large result sets
                $batchSize = 20
                $allSelections = @()
                $allSelectionsRef = [ref]$allSelections

                if ($scoopInstalledResults.Count -gt $batchSize) {
                    $startIndex = 0
                    $batchNumber = 1
                    $continueSelecting = $true

                    while ($continueSelecting -and $startIndex -lt $scoopInstalledResults.Count) {
                        $endIndex = [Math]::Min($startIndex + $batchSize, $scoopInstalledResults.Count)
                        $currentBatch = $scoopInstalledResults[$startIndex..($endIndex - 1)]

                        $result = Show-InlineBatchSelection `
                            -CurrentBatch $currentBatch `
                            -AllSelections $allSelectionsRef `
                            -Title "SCOOP PACKAGES TO UNINSTALL (BATCH $batchNumber)" `
                            -BatchNumber $batchNumber `
                            -TotalShown $endIndex `
                            -TotalAvailable $scoopInstalledResults.Count

                        if ($result.Cancelled) {
                            $continueSelecting = $false
                            $allSelections = @()  # Clear selections on cancel
                        } elseif (-not $result.FetchMore) {
                            $continueSelecting = $false
                        }

                        $startIndex = $endIndex
                        $batchNumber++
                    }
                } else {
                    $selectedPackages = Show-CheckboxSelection -Items $scoopInstalledResults -Title "SELECT SCOOP PACKAGES TO UNINSTALL"
                    if ($selectedPackages) { $allSelections = $selectedPackages }
                }

                if ($allSelections.Count -gt 0) {
                    foreach ($pkg in $allSelections) {
                        $pkg.Action = "uninstall"
                    }
                    $script:AllPackageSelections += $allSelections
                    Write-Host "`n✅ Added $($allSelections.Count) Scoop packages to uninstall queue" -ForegroundColor Green
                } else {
                    Write-Host "`nNo Scoop packages selected." -ForegroundColor Yellow
                }
            }
        } else {
            # Search globally available packages
            $scoopResults = scoop search $searchTerm 2>&1 | Out-String
            if ($scoopResults -match "No matches found" -or [string]::IsNullOrWhiteSpace($scoopResults)) {
                Write-Host "  No matches found" -ForegroundColor Gray
            } else {
                # Parse scoop search output
                $scoopLines = $scoopResults -split "`n"
                $scoopSearchResults = @()

                foreach ($line in $scoopLines) {
                    # Skip header lines and empty lines
                    if ($line -match "^'.*'.*bucket" -or
                        $line -match "^Results from" -or
                        $line -match "^Name\s+Version\s+Source" -or
                        $line -match "^\*Name\s+Version\s+Source" -or
                        $line -match "^-+\s+-+\s+-+" -or
                        $line.Trim().Length -eq 0) {
                        continue
                    }

                    # Try multiple parsing patterns for scoop search output
                    $pkgName = $null
                    $pkgVersion = $null
                    $pkgBucket = $null

                    # Pattern 1: "name version (bucket)" - with parentheses
                    if ($line -match '^\s*(\S+)\s+(\S+)\s+\((\S+)\)') {
                        $pkgName = $matches[1]
                        $pkgVersion = $matches[2]
                        $pkgBucket = $matches[3]
                    }
                    # Pattern 2: "name version bucket" - space-separated (newer scoop format)
                    elseif ($line -match '^\s*(\S+)\s+(\S+)\s+(\S+)\s*$') {
                        $pkgName = $matches[1]
                        $pkgVersion = $matches[2]
                        $pkgBucket = $matches[3]
                    }

                    # If we successfully parsed a package
                    if ($pkgName) {
                        $isInstalled = $false
                        foreach ($pkg in $installedScoop) {
                            if ($pkgName -eq $pkg) {
                                $isInstalled = $true
                                break
                            }
                        }

                        $scoopSearchResults += @{
                            Manager = "Scoop"
                            Name = $pkgName
                            Version = $pkgVersion
                            Bucket = $pkgBucket
                            Installed = $isInstalled
                            DisplayText = if ($isInstalled) {
                                "$pkgName - $pkgVersion ($pkgBucket) [INSTALLED]"
                            } else {
                                "$pkgName - $pkgVersion ($pkgBucket)"
                            }
                        }
                    }
                }

                Write-Host "  Found $($scoopSearchResults.Count) packages" -ForegroundColor Cyan
                Write-Host ""

                # Always show results, even if all are installed
                if ($scoopSearchResults.Count -eq 0) {
                    Write-Host "  No packages found to install" -ForegroundColor Gray
                } else {
                    # Count packages available for installation (non-installed)
                    $availableCount = ($scoopSearchResults | Where-Object { -not $_.Installed }).Count
                    $installedCount = ($scoopSearchResults | Where-Object { $_.Installed }).Count

                    if ($installedCount -gt 0) {
                        Write-Host "  $installedCount packages already installed (shown in gray in selection menu)" -ForegroundColor Gray
                    }
                    if ($availableCount -eq 0 -and $installedCount -gt 0) {
                        Write-Host "  All matching packages are already installed!" -ForegroundColor Green
                        Write-Host "  Showing anyway for reference..." -ForegroundColor Gray
                        Write-Host ""
                    } elseif ($availableCount -gt 0) {
                        Write-Host "  $availableCount packages available to install" -ForegroundColor Cyan
                        Write-Host "  Select packages to install using the interactive menu..." -ForegroundColor Gray
                        Write-Host ""
                    }

                    # Show interactive selection even if all are installed (for reference)
                    $selectedPackages = Show-CheckboxSelection -Items $scoopSearchResults -Title "SELECT SCOOP PACKAGES TO INSTALL"

                    if ($selectedPackages -and $selectedPackages.Count -gt 0) {
                        # Ensure each package has Manager property for unified installation
                        foreach ($pkg in $selectedPackages) {
                            if (-not $pkg.Manager) {
                                $pkg.Manager = "scoop"
                            }
                        }
                        $script:AllPackageSelections += $selectedPackages
                        Write-Host "`n✅ Added $($selectedPackages.Count) Scoop packages to installation queue" -ForegroundColor Green
                    } elseif ($null -eq $selectedPackages) {
                        Write-Host "`nScoop selection cancelled." -ForegroundColor Yellow
                    } else {
                        Write-Host "`nNo Scoop packages selected." -ForegroundColor Yellow
                    }
                }
            }
        }
    } catch {
        Write-Host "  ⚠️  Scoop not found or error searching" -ForegroundColor Red
    }

    # Search npm
    Write-Host "`n📦 npm results:" -ForegroundColor Yellow
    Write-Host ""
    try {
        if ($searchInstalled) {
            # Search installed npm packages - with uninstall selection
            $npmList = npm list -g --depth=0 --json 2>&1 | Out-String
            $npmInstalledResults = @()

            try {
                $npmData = $npmList | ConvertFrom-Json
                if ($npmData.dependencies) {
                    foreach ($pkg in $npmData.dependencies.PSObject.Properties) {
                        if ($pkg.Name -match $searchTerm) {
                            $npmInstalledResults += @{
                                Manager = "npm"
                                Name = $pkg.Name
                                Version = $pkg.Value.version
                                DisplayText = "$($pkg.Name) - $($pkg.Value.version)"
                            }
                        }
                    }
                }
            } catch {
                # Fallback to text parsing if JSON fails
                $matchedLines = $npmList -split "`n" | Where-Object { $_ -match $searchTerm -and $_ -match '@' }
                foreach ($line in $matchedLines) {
                    if ($line -match '[\+\`]\-\-\s*(@?[^@]+)@(.+)$') {
                        $npmInstalledResults += @{
                            Manager = "npm"
                            Name = $matches[1].Trim()
                            Version = $matches[2].Trim()
                            DisplayText = "$($matches[1].Trim()) - $($matches[2].Trim())"
                        }
                    }
                }
            }

            if ($npmInstalledResults.Count -eq 0) {
                Write-Host "  No matches found" -ForegroundColor Gray
            } else {
                Write-Host "  Found $($npmInstalledResults.Count) installed packages matching '$searchTerm'" -ForegroundColor Cyan
                Write-Host "  Select packages to uninstall..." -ForegroundColor Gray
                Write-Host ""

                # Use pagination for large result sets
                $batchSize = 20
                $allSelections = @()
                $allSelectionsRef = [ref]$allSelections

                if ($npmInstalledResults.Count -gt $batchSize) {
                    $startIndex = 0
                    $batchNumber = 1
                    $continueSelecting = $true

                    while ($continueSelecting -and $startIndex -lt $npmInstalledResults.Count) {
                        $endIndex = [Math]::Min($startIndex + $batchSize, $npmInstalledResults.Count)
                        $currentBatch = $npmInstalledResults[$startIndex..($endIndex - 1)]

                        $result = Show-InlineBatchSelection `
                            -CurrentBatch $currentBatch `
                            -AllSelections $allSelectionsRef `
                            -Title "NPM PACKAGES TO UNINSTALL (BATCH $batchNumber)" `
                            -BatchNumber $batchNumber `
                            -TotalShown $endIndex `
                            -TotalAvailable $npmInstalledResults.Count

                        if ($result.Cancelled) {
                            $continueSelecting = $false
                            $allSelections = @()
                        } elseif (-not $result.FetchMore) {
                            $continueSelecting = $false
                        }

                        $startIndex = $endIndex
                        $batchNumber++
                    }
                } else {
                    $selectedPackages = Show-CheckboxSelection -Items $npmInstalledResults -Title "SELECT NPM PACKAGES TO UNINSTALL"
                    if ($selectedPackages) { $allSelections = $selectedPackages }
                }

                if ($allSelections.Count -gt 0) {
                    foreach ($pkg in $allSelections) {
                        $pkg.Action = "uninstall"
                    }
                    $script:AllPackageSelections += $allSelections
                    Write-Host "`n✅ Added $($allSelections.Count) npm packages to uninstall queue" -ForegroundColor Green
                } else {
                    Write-Host "`nNo npm packages selected." -ForegroundColor Yellow
                }
            }
        } else {
            # Search globally available npm packages by name
            Write-Host "  Searching npm registry for '$searchTerm'..." -ForegroundColor Gray

            try {
                # Load local npm package list (3.6M+ packages from npm registry)
                $packageListFile = Join-Path $PSScriptRoot "resources\npm-packages.json"

                # Download package list if it doesn't exist
                if (-not (Test-Path $packageListFile)) {
                    Write-Host "  Package list not found. Download now? (90MB) (Y/n)" -ForegroundColor Yellow
                    $downloadResponse = Read-Host "  "

                    if ($downloadResponse -notmatch '^[Nn]') {
                        Write-Host "  Downloading package list (90MB)..." -ForegroundColor Cyan

                        # Ensure resources directory exists
                        $resourcesDir = Join-Path $PSScriptRoot "resources"
                        if (-not (Test-Path $resourcesDir)) {
                            New-Item -ItemType Directory -Path $resourcesDir -Force | Out-Null
                        }

                        try {
                            $packageListUrl = "https://raw.githubusercontent.com/nice-registry/all-the-package-names/master/names.json"
                            Invoke-WebRequest -Uri $packageListUrl -OutFile $packageListFile -ErrorAction Stop
                            Write-Host "  Package list downloaded successfully!" -ForegroundColor Green
                            Write-Host ""
                        }
                        catch {
                            Write-Host "  Error: Failed to download package list." -ForegroundColor Red
                            Write-Host "  $_" -ForegroundColor Red
                            throw "Download failed"
                        }
                    } else {
                        Write-Host "  Skipping download. Falling back to npm search command..." -ForegroundColor Yellow
                        throw "Package list download declined"
                    }
                }

                # Check if package list needs updating (older than 24 hours)
                $fileAge = (Get-Date) - (Get-Item $packageListFile).LastWriteTime
                if ($fileAge.TotalHours -gt 24) {
                    $days = [int]$fileAge.TotalDays
                    $hours = [int]$fileAge.TotalHours
                    $ageText = if ($days -gt 0) { "$days day(s)" } else { "$hours hour(s)" }

                    Write-Host "  Package list is $ageText old." -ForegroundColor Yellow
                    $updateResponse = Read-Host "  Update now? (Y/n)"

                    if ($updateResponse -notmatch '^[Nn]') {
                        Write-Host "  Downloading updated package list (90MB)..." -ForegroundColor Cyan
                        try {
                            $packageListUrl = "https://raw.githubusercontent.com/nice-registry/all-the-package-names/master/names.json"
                            Invoke-WebRequest -Uri $packageListUrl -OutFile $packageListFile -ErrorAction Stop
                            Write-Host "  Package list updated successfully!" -ForegroundColor Green
                        }
                        catch {
                            Write-Host "  Warning: Failed to update package list. Using existing version." -ForegroundColor Yellow
                        }
                    }
                    Write-Host ""
                }

                # Load and cache the package list (global variable for performance)
                if (-not $global:npmPackageCache) {
                    Write-Host "  Loading package database (one-time per session)..." -ForegroundColor Gray
                    $global:npmPackageCache = Get-Content $packageListFile -Raw | ConvertFrom-Json
                }
                $allPackages = $global:npmPackageCache

                # Filter packages by name (case-insensitive substring match)
                $matchedNamesAll = $allPackages | Where-Object { $_ -like "*$searchTerm*" }

                # Sort by relevance: shorter names first, then alphabetical
                # This prioritizes exact matches and similar names
                $sortedMatches = $matchedNamesAll | Sort-Object { $_.Length }, { $_ }

                # Prioritize non-scoped packages (without @) for better visibility
                $nonScoped = $sortedMatches | Where-Object { -not $_.StartsWith('@') } | Select-Object -First 20
                $scoped = $sortedMatches | Where-Object { $_.StartsWith('@') } | Select-Object -First (20 - $nonScoped.Count)
                $matchedNames = @($nonScoped) + @($scoped)

                if ($sortedMatches.Count -eq 0) {
                    Write-Host "  No matches found" -ForegroundColor Gray
                } else {
                    # Show total matches found
                    Write-Host "  Found $($sortedMatches.Count) matching packages" -ForegroundColor Cyan
                    Write-Host ""

                    # Track all selections across batches
                    $allSelections = @()
                    $allSelectionsRef = [ref]$allSelections

                    # Fetch and display metadata in batches with inline selection
                    $batchSize = 20
                    $startIndex = 0
                    $batchNumber = 1
                    $continueSearching = $true

                    while ($continueSearching -and $startIndex -lt $sortedMatches.Count) {
                        # Get next batch (prioritize non-scoped first)
                        $remainingMatches = $sortedMatches | Select-Object -Skip $startIndex
                        $nonScoped = $remainingMatches | Where-Object { -not $_.StartsWith('@') } | Select-Object -First $batchSize
                        $scoped = $remainingMatches | Where-Object { $_.StartsWith('@') } | Select-Object -First ($batchSize - $nonScoped.Count)
                        $currentBatch = @($nonScoped) + @($scoped)

                        if ($currentBatch.Count -eq 0) { break }

                        Write-Host "  Fetching metadata for batch $batchNumber..." -ForegroundColor Gray

                        # Fetch package metadata in parallel using runspaces for better performance
                        $runspacePool = [runspacefactory]::CreateRunspacePool(1, 20)
                        $runspacePool.Open()

                        $runspaces = @()
                        foreach ($pkgName in $currentBatch) {
                            $powershell = [powershell]::Create()
                            $powershell.RunspacePool = $runspacePool

                            [void]$powershell.AddScript({
                                param($name)
                                try {
                                    $jsonText = & npm view $name version description --json 2>$null | Out-String
                                    if (-not $jsonText.Trim()) {
                                        return @{ name = $name; success = $false }
                                    }
                                    $data = $jsonText | ConvertFrom-Json
                                    return @{
                                        name = $name
                                        version = $data.version
                                        description = $data.description
                                        success = $true
                                    }
                                } catch {
                                    return @{
                                        name = $name
                                        success = $false
                                    }
                                }
                            })
                            [void]$powershell.AddArgument($pkgName)

                            $runspaces += @{
                                Pipe = $powershell
                                Status = $powershell.BeginInvoke()
                                PackageName = $pkgName
                            }
                        }

                        # Wait for all runspaces to complete and collect results
                        $results = @{}
                        foreach ($runspace in $runspaces) {
                            $result = $runspace.Pipe.EndInvoke($runspace.Status)
                            if ($result) {
                                $results[$result.name] = $result
                            }
                            $runspace.Pipe.Dispose()
                        }

                        $runspacePool.Close()
                        $runspacePool.Dispose()

                        # Build batch of package objects for inline selection
                        $batchPackages = @()
                        foreach ($pkgName in $currentBatch) {
                            $result = $results[$pkgName]
                            $isInstalled = $installedNpm -contains $pkgName

                            if ($result -and $result.success) {
                                $version = $result.version
                                $description = if ($result.description) { $result.description } else { "" }

                                # Truncate description for display
                                $descriptionShort = if ($description.Length -gt 40) { $description.Substring(0, 37) + "..." } else { $description }

                                $batchPackages += @{
                                    Manager = "npm"
                                    Name = $pkgName
                                    Version = $version
                                    Description = $description
                                    Installed = $isInstalled
                                    DisplayText = if ($isInstalled) {
                                        "$pkgName - $version - $descriptionShort [INSTALLED]"
                                    } else {
                                        "$pkgName - $version - $descriptionShort"
                                    }
                                }
                            }
                        }

                        $startIndex += $currentBatch.Count

                        # Show inline batch selection if we have packages
                        if ($batchPackages.Count -gt 0) {
                            $result = Show-InlineBatchSelection `
                                -CurrentBatch $batchPackages `
                                -AllSelections $allSelectionsRef `
                                -Title "SELECT NPM PACKAGES (BATCH $batchNumber)" `
                                -BatchNumber $batchNumber `
                                -TotalShown $startIndex `
                                -TotalAvailable $sortedMatches.Count

                            if ($result.Cancelled) {
                                $continueSearching = $false
                            } elseif (-not $result.FetchMore) {
                                $continueSearching = $false
                            }
                        }

                        $batchNumber++
                    }

                    # Add selections to master collection for later installation
                    if ($allSelections.Count -gt 0) {
                        # Ensure each package has Manager property for unified installation
                        foreach ($pkg in $allSelections) {
                            if (-not $pkg.Manager) {
                                $pkg.Manager = "npm"
                            }
                        }
                        $script:AllPackageSelections += $allSelections
                        Write-Host "`n✅ Added $($allSelections.Count) npm packages to installation queue" -ForegroundColor Green
                    } elseif (-not $result.Cancelled) {
                        Write-Host "`nNo npm packages selected." -ForegroundColor Yellow
                    }
                }
            }
            catch {
                # Fallback to npm search command if API fails
                Write-Host "  API search failed, trying npm search command..." -ForegroundColor Gray
                $npmSearch = npm search $searchTerm 2>&1 | Out-String

                if ($npmSearch -match "No matches found" -or [string]::IsNullOrWhiteSpace($npmSearch)) {
                    Write-Host "  No matches found" -ForegroundColor Gray
                } else {
                    $npmLines = $npmSearch -split "`n"
                    $headerShown = $false

                    foreach ($line in $npmLines) {
                        if ($line.Trim().Length -eq 0) { continue }

                        # Show header line
                        if ($line -match '^NAME' -or $line -match '^=+') {
                            Write-Host $line
                            $headerShown = $true
                            continue
                        }

                        # Check if this package is installed
                        if ($headerShown) {
                            $isInstalled = $false
                            # Extract package name (first column)
                            if ($line -match '^\s*(\S+)') {
                                $pkgName = $matches[1]
                                if ($installedNpm -contains $pkgName) {
                                    $isInstalled = $true
                                }
                            }

                            if ($isInstalled) {
                                Write-Host $line -ForegroundColor Green
                            } else {
                                Write-Host $line
                            }
                        }
                    }
                }
            }
        }
    } catch {
        Write-Host "  ⚠️  npm not found or error searching" -ForegroundColor Red
    }

    # Search pip
    Write-Host "`n📦 pip results:" -ForegroundColor Yellow
    Write-Host ""
    try {
        # Check if Python is available
        $pythonCmd = Get-Command python -ErrorAction SilentlyContinue
        if (-not $pythonCmd) {
            Write-Host "  ⚠️  Python not found" -ForegroundColor Red
        } else {
            if ($searchInstalled) {
                # Search installed pip packages - with uninstall selection
                $pipList = pip list 2>&1 | Out-String
                $pipLines = $pipList -split "`n"
                $pipInstalledResults = @()
                $inData = $false

                foreach ($line in $pipLines) {
                    if ($line -match '^Package\s+Version') {
                        $inData = $true
                        continue
                    }
                    if ($line -match '^-+\s+-+') {
                        continue
                    }
                    if ($inData -and $line -match $searchTerm -and $line.Trim().Length -gt 0) {
                        # Parse: Package Version
                        $parts = $line -split '\s+' | Where-Object { $_.Trim() -ne '' }
                        if ($parts.Count -ge 2) {
                            $pipInstalledResults += @{
                                Manager = "pip"
                                Name = $parts[0]
                                Version = $parts[1]
                                DisplayText = "$($parts[0]) - $($parts[1])"
                            }
                        }
                    }
                }

                if ($pipInstalledResults.Count -eq 0) {
                    Write-Host "  No matches found" -ForegroundColor Gray
                } else {
                    Write-Host "  Found $($pipInstalledResults.Count) installed packages matching '$searchTerm'" -ForegroundColor Cyan
                    Write-Host "  Select packages to uninstall..." -ForegroundColor Gray
                    Write-Host ""

                    # Use pagination for large result sets
                    $batchSize = 20
                    $allSelections = @()
                    $allSelectionsRef = [ref]$allSelections

                    if ($pipInstalledResults.Count -gt $batchSize) {
                        $startIndex = 0
                        $batchNumber = 1
                        $continueSelecting = $true

                        while ($continueSelecting -and $startIndex -lt $pipInstalledResults.Count) {
                            $endIndex = [Math]::Min($startIndex + $batchSize, $pipInstalledResults.Count)
                            $currentBatch = $pipInstalledResults[$startIndex..($endIndex - 1)]

                            $result = Show-InlineBatchSelection `
                                -CurrentBatch $currentBatch `
                                -AllSelections $allSelectionsRef `
                                -Title "PIP PACKAGES TO UNINSTALL (BATCH $batchNumber)" `
                                -BatchNumber $batchNumber `
                                -TotalShown $endIndex `
                                -TotalAvailable $pipInstalledResults.Count

                            if ($result.Cancelled) {
                                $continueSelecting = $false
                                $allSelections = @()
                            } elseif (-not $result.FetchMore) {
                                $continueSelecting = $false
                            }

                            $startIndex = $endIndex
                            $batchNumber++
                        }
                    } else {
                        $selectedPackages = Show-CheckboxSelection -Items $pipInstalledResults -Title "SELECT PIP PACKAGES TO UNINSTALL"
                        if ($selectedPackages) { $allSelections = $selectedPackages }
                    }

                    if ($allSelections.Count -gt 0) {
                        foreach ($pkg in $allSelections) {
                            $pkg.Action = "uninstall"
                        }
                        $script:AllPackageSelections += $allSelections
                        Write-Host "`n✅ Added $($allSelections.Count) pip packages to uninstall queue" -ForegroundColor Green
                    } else {
                        Write-Host "`nNo pip packages selected." -ForegroundColor Yellow
                    }
                }
            } else {
                # Use PyPI JSON API to search (pip search was disabled in 2021)
                Write-Host "  Searching PyPI for '$searchTerm'..." -ForegroundColor Gray
                try {
                    # Collect packages for potential installation
                    $pipSearchResults = @()

                    # Use PyPI's simple search via web scraping alternative
                    $searchUrl = "https://pypi.org/search/?q=$searchTerm"
                    Write-Host "  Note: Using web search. For more results visit: $searchUrl" -ForegroundColor Cyan
                    Write-Host ""

                    # Try to get exact package info if searchTerm looks like a package name
                    if ($searchTerm -match '^[a-zA-Z0-9_-]+$') {
                        $foundExact = $false
                        try {
                            $response = Invoke-RestMethod -Uri "https://pypi.org/pypi/$searchTerm/json" -ErrorAction SilentlyContinue -TimeoutSec 5
                            if ($response) {
                                $foundExact = $true
                                $pkgInfo = $response.info
                                $isInstalled = pip list 2>&1 | Select-String -Pattern "^$searchTerm\s" -Quiet

                                $installStatus = if ($isInstalled) { " [INSTALLED]" } else { "" }
                                $color = if ($isInstalled) { "Green" } else { "White" }

                                # Add to results collection
                                $pipSearchResults += @{
                                    Manager = "pip"
                                    Name = $pkgInfo.name
                                    Version = $pkgInfo.version
                                    Summary = $pkgInfo.summary
                                    Installed = $isInstalled
                                    DisplayText = if ($isInstalled) {
                                        "$($pkgInfo.name) - $($pkgInfo.version) - $($pkgInfo.summary) [INSTALLED]"
                                    } else {
                                        "$($pkgInfo.name) - $($pkgInfo.version) - $($pkgInfo.summary)"
                                    }
                                }

                                Write-Host "  Package: $($pkgInfo.name)$installStatus" -ForegroundColor $color
                                Write-Host "  Version: $($pkgInfo.version)" -ForegroundColor Gray
                                Write-Host "  Summary: $($pkgInfo.summary)" -ForegroundColor Gray
                                if ($pkgInfo.home_page) {
                                    Write-Host "  Homepage: $($pkgInfo.home_page)" -ForegroundColor Gray
                                }
                                Write-Host ""
                            }
                        } catch {
                            # Exact package not found, try common variations
                            $variations = @("py$searchTerm", "${searchTerm}svg", "python-$searchTerm")
                            foreach ($variant in $variations) {
                                try {
                                    $response = Invoke-RestMethod -Uri "https://pypi.org/pypi/$variant/json" -ErrorAction SilentlyContinue -TimeoutSec 3
                                    if ($response) {
                                        $foundExact = $true
                                        $pkgInfo = $response.info
                                        $isInstalled = pip list 2>&1 | Select-String -Pattern "^$variant\s" -Quiet

                                        $installStatus = if ($isInstalled) { " [INSTALLED]" } else { "" }
                                        $color = if ($isInstalled) { "Green" } else { "White" }

                                        # Add to results collection
                                        $pipSearchResults += @{
                                            Manager = "pip"
                                            Name = $pkgInfo.name
                                            Version = $pkgInfo.version
                                            Summary = $pkgInfo.summary
                                            Installed = $isInstalled
                                            DisplayText = if ($isInstalled) {
                                                "$($pkgInfo.name) - $($pkgInfo.version) - $($pkgInfo.summary) [INSTALLED]"
                                            } else {
                                                "$($pkgInfo.name) - $($pkgInfo.version) - $($pkgInfo.summary)"
                                            }
                                        }

                                        Write-Host "  Found similar package:" -ForegroundColor Cyan
                                        Write-Host "  Package: $($pkgInfo.name)$installStatus" -ForegroundColor $color
                                        Write-Host "  Version: $($pkgInfo.version)" -ForegroundColor Gray
                                        Write-Host "  Summary: $($pkgInfo.summary)" -ForegroundColor Gray
                                        if ($pkgInfo.home_page) {
                                            Write-Host "  Homepage: $($pkgInfo.home_page)" -ForegroundColor Gray
                                        }
                                        Write-Host ""
                                    }
                                } catch {
                                    # Continue to next variation
                                }
                            }
                        }

                        if (-not $foundExact) {
                            # No exact match or variations found
                            Write-Host "  No exact match for '$searchTerm' on PyPI." -ForegroundColor Yellow
                            Write-Host "  💡 Try: 'py$searchTerm' or '${searchTerm}svg' or search on PyPI web" -ForegroundColor Cyan
                            Write-Host ""
                            Write-Host "  Showing installed packages matching '$searchTerm':" -ForegroundColor Gray
                            Write-Host ""

                            $pipList = pip list 2>&1 | Out-String
                            $pipLines = $pipList -split "`n"
                            $matchedLines = @()
                            $headerLines = @()

                            foreach ($line in $pipLines) {
                                if ($line -match '^Package\s+Version' -or $line -match '^-+\s+-+') {
                                    $headerLines += $line
                                } elseif ($line -match $searchTerm -and $line.Trim().Length -gt 0 -and $line -notmatch '^\[notice\]') {
                                    $matchedLines += $line
                                }
                            }

                            if ($matchedLines.Count -eq 0) {
                                Write-Host "  No matches found in installed packages" -ForegroundColor Gray
                                Write-Host "  💡 Try searching on PyPI: $searchUrl" -ForegroundColor Cyan
                            } else {
                                $headerLines | ForEach-Object { Write-Host $_ }
                                $matchedLines | Sort-Object | ForEach-Object {
                                    Write-Host $_ -ForegroundColor Green
                                }
                            }
                        }
                    } else {
                        # For non-exact searches, just show the web link and installed matches
                        Write-Host "  For multiple results, visit: $searchUrl" -ForegroundColor Cyan
                        Write-Host ""
                        Write-Host "  Showing installed packages matching '$searchTerm':" -ForegroundColor Gray
                        Write-Host ""

                        $pipList = pip list 2>&1 | Out-String
                        $pipLines = $pipList -split "`n"
                        $matchedLines = @()
                        $headerLines = @()

                        foreach ($line in $pipLines) {
                            if ($line -match '^Package\s+Version' -or $line -match '^-+\s+-+') {
                                $headerLines += $line
                            } elseif ($line -match $searchTerm -and $line.Trim().Length -gt 0 -and $line -notmatch '^\[notice\]') {
                                $matchedLines += $line
                            }
                        }

                        if ($matchedLines.Count -eq 0) {
                            Write-Host "  No matches found in installed packages" -ForegroundColor Gray
                        } else {
                            $headerLines | ForEach-Object { Write-Host $_ }
                            $matchedLines | Sort-Object | ForEach-Object {
                                Write-Host $_ -ForegroundColor Green
                            }
                        }
                    }

                    # Offer to install packages from search results
                    if ($pipSearchResults.Count -eq 0) {
                        Write-Host "  No packages found to install" -ForegroundColor Gray
                    } else {
                        # Count packages available for installation (non-installed)
                        $availableCount = ($pipSearchResults | Where-Object { -not $_.Installed }).Count
                        $installedCount = ($pipSearchResults | Where-Object { $_.Installed }).Count

                        if ($installedCount -gt 0) {
                            Write-Host "  $installedCount packages already installed (shown in gray in selection menu)" -ForegroundColor Gray
                        }
                        if ($availableCount -eq 0) {
                            Write-Host "  All matching packages are already installed!" -ForegroundColor Green
                        } else {
                            Write-Host ""
                            Write-Host "  $availableCount packages available to install" -ForegroundColor Cyan
                            Write-Host "  Select packages to install using the interactive menu..." -ForegroundColor Gray
                            Write-Host ""

                            # Show interactive selection (includes all packages, but installed ones are unselectable)
                            $selectedPackages = Show-CheckboxSelection -Items $pipSearchResults -Title "SELECT PIP PACKAGES TO INSTALL"

                            if ($selectedPackages -and $selectedPackages.Count -gt 0) {
                                # Ensure each package has Manager property for unified installation
                                foreach ($pkg in $selectedPackages) {
                                    if (-not $pkg.Manager) {
                                        $pkg.Manager = "pip"
                                    }
                                }
                                $script:AllPackageSelections += $selectedPackages
                                Write-Host "`n✅ Added $($selectedPackages.Count) pip packages to installation queue" -ForegroundColor Green
                            } elseif ($null -eq $selectedPackages) {
                                Write-Host "`nPip selection cancelled." -ForegroundColor Yellow
                            } else {
                                Write-Host "`nNo pip packages selected." -ForegroundColor Yellow
                            }
                        }
                    }
                } catch {
                    Write-Host "  ⚠️  Error searching PyPI. Visit https://pypi.org/search/?q=$searchTerm" -ForegroundColor Yellow
                }
            }
        }
    } catch {
        Write-Host "  ⚠️  pip not found or error searching" -ForegroundColor Red
    }

    # Search winget
    Write-Host "`n📦 winget results:" -ForegroundColor Yellow
    Write-Host ""
    try {
        if ($searchInstalled) {
            # Search installed packages only
            $wingetListOutput = winget list $searchTerm 2>&1 | Out-String
        } else {
            # Search globally available packages
            $wingetListOutput = winget search $searchTerm 2>&1 | Out-String
        }

        # Filter out progress indicators
        $cleanedLines = $wingetListOutput -split "`n" | Where-Object {
            $line = $_
            if (-not $line.Trim()) { return $false }
            if ($line -match '^\s*[\-\\/\|]\s*$') { return $false }
            if ($line.Trim() -match '^[\-\\/\|]$') { return $false }
            return $true
        }

        if ($wingetListOutput -match "No package found" -or $wingetListOutput -match "No installed package found" -or $cleanedLines.Count -eq 0) {
            Write-Host "  No matches found" -ForegroundColor Gray
        } else {
            # Parse and sort winget output
            $headerLine = $null
            $separatorLine = $null
            $dataLines = @()
            $footerLines = @()
            $inData = $false

            foreach ($line in $cleanedLines) {
                # Detect header line (contains "Name" and "Id" and "Version")
                if ($line -match 'Name.*Id.*Version' -and -not $headerLine) {
                    $headerLine = $line
                    continue
                }
                # Detect separator line (dashes)
                elseif ($line -match '^-+' -and $headerLine -and -not $separatorLine) {
                    $separatorLine = $line
                    $inData = $true
                    continue
                }
                # Detect footer (upgrade count or other summary)
                elseif ($line -match '^\d+\s+(package|upgrade|installed|available)' -or $line -match 'The following packages') {
                    $inData = $false
                    $footerLines += $line
                }
                # Data lines
                elseif ($inData) {
                    $dataLines += $line
                }
                # Other lines (pre-header or post-footer)
                else {
                    $footerLines += $line
                }
            }

            # Parse data lines into structured objects using header column positions
            $wingetSearchResults = @()
            $sortedDataLines = $dataLines | Sort-Object

            # Determine column positions from header line
            $namePos = $headerLine.IndexOf("Name")
            $idPos = $headerLine.IndexOf("Id")
            $versionPos = $headerLine.IndexOf("Version")

            foreach ($line in $sortedDataLines) {
                try {
                    # Use header positions to extract columns (more reliable than splitting on spaces)
                    # Extract Name (from start to Id column)
                    $packageName = if ($idPos -gt $namePos) {
                        $line.Substring($namePos, $idPos - $namePos).Trim()
                    } else { "" }

                    # Extract Id (from Id column to Version column)
                    $packageId = if ($versionPos -gt $idPos) {
                        $line.Substring($idPos, $versionPos - $idPos).Trim()
                    } else { "" }

                    # Extract Version (from Version column to end, or to Match column if it exists)
                    $matchPos = $headerLine.IndexOf("Match")
                    $sourcePos = $headerLine.IndexOf("Source")
                    $versionEndPos = if ($matchPos -gt $versionPos) {
                        $matchPos
                    } elseif ($sourcePos -gt $versionPos) {
                        $sourcePos
                    } else {
                        $line.Length
                    }

                    $packageVersion = if ($versionEndPos -gt $versionPos -and $versionPos -lt $line.Length) {
                        $line.Substring($versionPos, [Math]::Min($versionEndPos - $versionPos, $line.Length - $versionPos)).Trim()
                    } else { "" }

                    # Only add if we have at minimum a package ID
                    if ($packageId -ne "") {
                        # Robust comparison for package IDs
                        $isInstalled = ($installedWinget | Where-Object { $_ -eq $packageId } | Select-Object -First 1) -ne $null

                        $wingetSearchResults += @{
                            Manager = "winget"
                            Name = $packageId
                            DisplayName = $packageName
                            Version = $packageVersion
                            Installed = $isInstalled
                            DisplayText = if ($isInstalled) {
                                "$packageName - $packageId ($packageVersion) [INSTALLED]"
                            } else {
                                "$packageName - $packageId ($packageVersion)"
                            }
                        }
                    }
                } catch {
                    # Skip lines that can't be parsed
                    continue
                }
            }

            if ($searchInstalled) {
                # Installed search - with uninstall selection and pagination
                if ($wingetSearchResults.Count -eq 0) {
                    Write-Host "  No matches found" -ForegroundColor Gray
                } else {
                    Write-Host "  Found $($wingetSearchResults.Count) installed packages matching '$searchTerm'" -ForegroundColor Cyan
                    Write-Host "  Select packages to uninstall..." -ForegroundColor Gray
                    Write-Host ""

                    # Use pagination for large result sets (>20 items)
                    $batchSize = 20
                    $allSelections = @()
                    $allSelectionsRef = [ref]$allSelections

                    if ($wingetSearchResults.Count -gt $batchSize) {
                        $startIndex = 0
                        $batchNumber = 1
                        $continueSelecting = $true

                        while ($continueSelecting -and $startIndex -lt $wingetSearchResults.Count) {
                            $endIndex = [Math]::Min($startIndex + $batchSize, $wingetSearchResults.Count)
                            $currentBatch = $wingetSearchResults[$startIndex..($endIndex - 1)]

                            if ($currentBatch.Count -eq 0) { break }

                            $result = Show-InlineBatchSelection `
                                -CurrentBatch $currentBatch `
                                -AllSelections $allSelectionsRef `
                                -Title "SELECT WINGET PACKAGES TO UNINSTALL (BATCH $batchNumber)" `
                                -BatchNumber $batchNumber `
                                -TotalShown $endIndex `
                                -TotalAvailable $wingetSearchResults.Count

                            if ($result.Cancelled) {
                                $continueSelecting = $false
                                $allSelections = @()  # Clear selections on cancel
                            } elseif (-not $result.FetchMore) {
                                $continueSelecting = $false
                            }

                            $startIndex = $endIndex
                            $batchNumber++
                        }
                    } else {
                        # Small list - use simple checkbox selection
                        $selectedPackages = Show-CheckboxSelection -Items $wingetSearchResults -Title "SELECT WINGET PACKAGES TO UNINSTALL"
                        if ($selectedPackages) {
                            $allSelections = $selectedPackages
                        }
                    }

                    if ($allSelections -and $allSelections.Count -gt 0) {
                        foreach ($pkg in $allSelections) {
                            $pkg.Action = "uninstall"
                        }
                        $script:AllPackageSelections += $allSelections
                        Write-Host "`n✅ Added $($allSelections.Count) winget packages to uninstall queue" -ForegroundColor Green
                    } elseif ($null -eq $allSelections -or $allSelections.Count -eq 0) {
                        Write-Host "`nNo winget packages selected." -ForegroundColor Yellow
                    }
                }
            } else {
                # Display with highlighting, then offer selection with pagination
                Write-Host "  Found $($wingetSearchResults.Count) packages" -ForegroundColor Cyan
                Write-Host ""

                # Offer to install packages from search results with pagination
                if ($wingetSearchResults.Count -eq 0) {
                    Write-Host "  No packages found to install" -ForegroundColor Gray
                } else {
                    # Count packages available for installation (non-installed)
                    $availableCount = ($wingetSearchResults | Where-Object { -not $_.Installed }).Count
                    $installedCount = ($wingetSearchResults | Where-Object { $_.Installed }).Count

                    if ($installedCount -gt 0) {
                        Write-Host "  $installedCount packages already installed (shown in gray in selection menu)" -ForegroundColor Gray
                    }
                    if ($availableCount -eq 0) {
                        Write-Host "  All matching packages are already installed!" -ForegroundColor Green
                    } else {
                        Write-Host "  $availableCount packages available to install" -ForegroundColor Cyan
                        Write-Host "  Displaying results in batches for easier browsing..." -ForegroundColor Gray
                        Write-Host ""

                        # Use pagination for large result sets
                        $batchSize = 20
                        $startIndex = 0
                        $allSelections = @()
                        $allSelectionsRef = [ref]$allSelections
                        $continueSearching = $true
                        $batchNumber = 1

                        while ($continueSearching -and $startIndex -lt $wingetSearchResults.Count) {
                            $endIndex = [Math]::Min($startIndex + $batchSize, $wingetSearchResults.Count)
                            $currentBatch = $wingetSearchResults[$startIndex..($endIndex - 1)]

                            if ($currentBatch.Count -eq 0) { break }

                            # Show inline batch selection
                            $result = Show-InlineBatchSelection `
                                -CurrentBatch $currentBatch `
                                -AllSelections $allSelectionsRef `
                                -Title "SELECT WINGET PACKAGES (BATCH $batchNumber)" `
                                -BatchNumber $batchNumber `
                                -TotalShown $endIndex `
                                -TotalAvailable $wingetSearchResults.Count

                            if ($result.Cancelled) {
                                $continueSearching = $false
                            } elseif (-not $result.FetchMore) {
                                $continueSearching = $false
                            }

                            $startIndex = $endIndex
                            $batchNumber++
                        }

                        # Add selections to master collection for later installation
                        if ($allSelections.Count -gt 0) {
                            # Ensure each package has Manager property for unified installation
                            foreach ($pkg in $allSelections) {
                                if (-not $pkg.Manager) {
                                    $pkg.Manager = "winget"
                                }
                            }
                            $script:AllPackageSelections += $allSelections
                            Write-Host "`n✅ Added $($allSelections.Count) winget packages to installation queue" -ForegroundColor Green
                        } elseif (-not $result.Cancelled) {
                            Write-Host "`nNo winget packages selected." -ForegroundColor Yellow
                        }
                    }
                }
            }
        }
    } catch {
        Write-Host "  ⚠️  winget not found or error searching" -ForegroundColor Red
    }

    # ═══════════════════════════════════════════════════════════════
    # PACKAGE ACTION SUMMARY & UNIFIED EXECUTION
    # ═══════════════════════════════════════════════════════════════

    Write-Host ""

    # Check if any packages were selected across all package managers
    if ($script:AllPackageSelections.Count -eq 0) {
        Write-Host "No packages selected." -ForegroundColor Gray
        return
    }

    # Separate packages by action
    $packagesToInstall = @($script:AllPackageSelections | Where-Object { $_.Action -ne "uninstall" })
    $packagesToUninstall = @($script:AllPackageSelections | Where-Object { $_.Action -eq "uninstall" })

    # Display summary
    if ($packagesToInstall.Count -gt 0) {
        Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
        Write-Host "║  PACKAGES TO INSTALL                       ║" -ForegroundColor Cyan
        Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

        $byManager = $packagesToInstall | Group-Object Manager
        Write-Host "Total: $($packagesToInstall.Count) packages to install`n" -ForegroundColor White

        foreach ($group in $byManager) {
            $managerName = $group.Name.ToUpper()
            Write-Host ('  {0} ({1} packages):' -f $managerName, $group.Count) -ForegroundColor Yellow
            foreach ($pkg in $group.Group) {
                if ($pkg.Version) {
                    Write-Host "    • $($pkg.Name) ($($pkg.Version))" -ForegroundColor White
                } else {
                    Write-Host "    • $($pkg.Name)" -ForegroundColor White
                }
            }
            Write-Host ""
        }
    }

    if ($packagesToUninstall.Count -gt 0) {
        Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Red
        Write-Host "║  PACKAGES TO UNINSTALL                     ║" -ForegroundColor Red
        Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Red

        $byManager = $packagesToUninstall | Group-Object Manager
        Write-Host "Total: $($packagesToUninstall.Count) packages to uninstall`n" -ForegroundColor White

        foreach ($group in $byManager) {
            $managerName = $group.Name.ToUpper()
            Write-Host ('  {0} ({1} packages):' -f $managerName, $group.Count) -ForegroundColor Yellow
            foreach ($pkg in $group.Group) {
                if ($pkg.Version) {
                    Write-Host "    • $($pkg.Name) ($($pkg.Version))" -ForegroundColor White
                } else {
                    Write-Host "    • $($pkg.Name)" -ForegroundColor White
                }
            }
            Write-Host ""
        }
    }

    # Confirm action - with extra confirmation for uninstalls
    if ($packagesToUninstall.Count -gt 0) {
        # Warning banner for uninstalls
        Write-Host "╔════════════════════════════════════════════════════════════════╗" -ForegroundColor Red
        Write-Host "║                        ⚠️  WARNING ⚠️                          ║" -ForegroundColor Red
        $uninstallMsg = "  You are about to UNINSTALL $($packagesToUninstall.Count) packages."
        Write-Host "║$($uninstallMsg.PadRight(64))║" -ForegroundColor Red
        Write-Host "║  This action CANNOT be undone!                                 ║" -ForegroundColor Red
        Write-Host "╚════════════════════════════════════════════════════════════════╝" -ForegroundColor Red
        Write-Host ""

        # First confirmation
        if ($packagesToInstall.Count -gt 0) {
            Write-Host "Are you sure you want to install $($packagesToInstall.Count) AND uninstall $($packagesToUninstall.Count) packages? (y/N): " -ForegroundColor Yellow -NoNewline
        } else {
            Write-Host "Are you sure you want to uninstall $($packagesToUninstall.Count) packages? (y/N): " -ForegroundColor Yellow -NoNewline
        }
        $confirm1 = Read-Host
        if ($confirm1.ToLower() -ne "y") {
            Write-Host "`nCancelled." -ForegroundColor Cyan
            return
        }

        # Second confirmation - type UNINSTALL
        Write-Host ""
        Write-Host "Type 'UNINSTALL' to confirm: " -ForegroundColor Red -NoNewline
        $confirm2 = Read-Host
        if ($confirm2 -ne "UNINSTALL") {
            Write-Host "`nCancelled." -ForegroundColor Cyan
            return
        }
        Write-Host ""
    } else {
        # Simple confirmation for install-only
        Write-Host "Proceed with installation? (Y/n): " -ForegroundColor Cyan -NoNewline
        $confirm = Read-Host
        if ($confirm -match '^[Nn]') {
            Write-Host "`nCancelled." -ForegroundColor Yellow
            return
        }
    }

    $results = @{
        Installed = 0
        Uninstalled = 0
        Failed = 0
        Errors = @()
    }

    # ═══════════════════════════════════════════════════════════════
    # UNIFIED INSTALLATION PHASE
    # ═══════════════════════════════════════════════════════════════

    if ($packagesToInstall.Count -gt 0) {
        Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
        Write-Host "║  INSTALLING PACKAGES                       ║" -ForegroundColor Cyan
        Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

        # Install npm packages
        $npmPackages = $packagesToInstall | Where-Object { $_.Manager -eq "npm" }
        if ($npmPackages.Count -gt 0) {
            Write-Host "Installing npm packages..." -ForegroundColor Cyan
            foreach ($pkg in $npmPackages) {
                Write-Host "  → $($pkg.Name) ($($pkg.Version))..." -ForegroundColor Yellow -NoNewline
                try {
                    $output = npm install -g "$($pkg.Name)@$($pkg.Version)" 2>&1
                    if ($LASTEXITCODE -eq 0) {
                        Write-Host " ✅" -ForegroundColor Green
                        $results.Installed++
                    } else {
                        Write-Host " ❌" -ForegroundColor Red
                        $results.Failed++
                        $results.Errors += "npm install: $($pkg.Name) - $output"
                    }
                } catch {
                    Write-Host " ❌" -ForegroundColor Red
                    $results.Failed++
                    $results.Errors += "npm install: $($pkg.Name) - $_"
                }
            }
            Write-Host ""
        }

        # Install Scoop packages
        $scoopPackages = $packagesToInstall | Where-Object { $_.Manager -eq "scoop" }
        if ($scoopPackages.Count -gt 0) {
            Write-Host "Installing Scoop packages..." -ForegroundColor Cyan
            foreach ($pkg in $scoopPackages) {
                Write-Host "  → $($pkg.Name)..." -ForegroundColor Yellow -NoNewline
                try {
                    $output = scoop install $pkg.Name 2>&1
                    if ($LASTEXITCODE -eq 0) {
                        Write-Host " ✅" -ForegroundColor Green
                        $results.Installed++
                    } else {
                        Write-Host " ❌" -ForegroundColor Red
                        $results.Failed++
                        $results.Errors += "scoop install: $($pkg.Name) - $output"
                    }
                } catch {
                    Write-Host " ❌" -ForegroundColor Red
                    $results.Failed++
                    $results.Errors += "scoop install: $($pkg.Name) - $_"
                }
            }
            Write-Host ""
        }

        # Install pip packages
        $pipPackages = $packagesToInstall | Where-Object { $_.Manager -eq "pip" }
        if ($pipPackages.Count -gt 0) {
            Write-Host "Installing pip packages..." -ForegroundColor Cyan
            foreach ($pkg in $pipPackages) {
                Write-Host "  → $($pkg.Name)..." -ForegroundColor Yellow -NoNewline
                try {
                    $output = pip install $pkg.Name 2>&1
                    if ($LASTEXITCODE -eq 0) {
                        Write-Host " ✅" -ForegroundColor Green
                        $results.Installed++
                    } else {
                        Write-Host " ❌" -ForegroundColor Red
                        $results.Failed++
                        $results.Errors += "pip install: $($pkg.Name) - $output"
                    }
                } catch {
                    Write-Host " ❌" -ForegroundColor Red
                    $results.Failed++
                    $results.Errors += "pip install: $($pkg.Name) - $_"
                }
            }
            Write-Host ""
        }

        # Install winget packages
        $wingetPackages = $packagesToInstall | Where-Object { $_.Manager -eq "winget" }
        if ($wingetPackages.Count -gt 0) {
            Write-Host "Installing winget packages..." -ForegroundColor Cyan
            foreach ($pkg in $wingetPackages) {
                Write-Host "  → $($pkg.Name)..." -ForegroundColor Yellow -NoNewline
                try {
                    $output = winget install --id $pkg.Name --exact --accept-package-agreements --accept-source-agreements 2>&1
                    if ($LASTEXITCODE -eq 0) {
                        Write-Host " ✅" -ForegroundColor Green
                        $results.Installed++
                    } else {
                        Write-Host " ❌" -ForegroundColor Red
                        $results.Failed++
                        $results.Errors += "winget install: $($pkg.Name) - $output"
                    }
                } catch {
                    Write-Host " ❌" -ForegroundColor Red
                    $results.Failed++
                    $results.Errors += "winget install: $($pkg.Name) - $_"
                }
            }
            Write-Host ""
        }
    }

    # ═══════════════════════════════════════════════════════════════
    # UNIFIED UNINSTALLATION PHASE
    # ═══════════════════════════════════════════════════════════════

    if ($packagesToUninstall.Count -gt 0) {
        Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Red
        Write-Host "║  UNINSTALLING PACKAGES                     ║" -ForegroundColor Red
        Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Red

        # Uninstall packages using consolidated helper function
        $uninstallResults = Invoke-PackageUninstall -Packages $packagesToUninstall
        $results.Uninstalled += $uninstallResults.Uninstalled
        $results.Failed += $uninstallResults.Failed
        $results.Errors += $uninstallResults.Errors
    }

    # Display final summary
    Write-Host "╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  COMPLETE                                  ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

    if ($results.Installed -gt 0) {
        Write-Host "  ✅ Successfully installed: $($results.Installed)" -ForegroundColor Green
    }
    if ($results.Uninstalled -gt 0) {
        Write-Host "  ✅ Successfully uninstalled: $($results.Uninstalled)" -ForegroundColor Green
    }
    if ($results.Failed -gt 0) {
        Write-Host "  ❌ Failed: $($results.Failed)" -ForegroundColor Red
        Write-Host "`nErrors:" -ForegroundColor Red
        foreach ($errorMsg in $results.Errors) {
            Write-Host "  • $errorMsg" -ForegroundColor Gray
        }
    }

    Write-Host ""
}

function Invoke-ScoopProcess {
    <#
    .SYNOPSIS
    Executes a scoop command in an isolated hidden process to prevent console artifacts.

    .DESCRIPTION
    Scoop's progress bars use direct Windows Console API calls (cursor positioning,
    ANSI sequences) that target the process's inherited console handle, bypassing
    PowerShell's output pipeline. Start-Job shares the parent console handle, so
    artifacts from large progress bars (e.g. AWS with thousands of files) still
    bleed through.

    This function runs scoop via Start-Process -WindowStyle Hidden, which creates a
    new hidden console window. All of scoop's direct console writes target that
    hidden window instead of ours. Stdout is redirected to a temp file and streamed
    in real-time so per-package output still appears as it happens.

    .PARAMETER Command
    The scoop command to execute (e.g., "cleanup * -k", "cache rm *")

    .PARAMETER OutputFilter
    Optional scriptblock to filter/format output lines. Default shows "Removing" lines.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Command,

        [scriptblock]$OutputFilter = {
            param($line)
            # Default: show "Removing" lines with formatted output
            if ($line -match 'Removing\s+(.+):\s+(.+)') {
                Write-Host "    • $($matches[1]): $($matches[2])" -ForegroundColor Gray
            }
        }
    )

    $tempOut = [System.IO.Path]::GetTempFileName()
    $tempErr = [System.IO.Path]::GetTempFileName()

    # Regex to strip ANSI escape sequences from captured output before it reaches our console
    $ansiPattern = [System.Text.RegularExpressions.Regex]'\x1B\[[0-9;]*[a-zA-Z]'

    try {
        # Encode the command to avoid argument-escaping issues with * and spaces
        $psCommand = "scoop $Command"
        $encodedCommand = [Convert]::ToBase64String(
            [System.Text.Encoding]::Unicode.GetBytes($psCommand)
        )

        # Launch scoop in a new hidden console window. Its direct console writes
        # (progress bars, cursor movement) target that hidden window, not ours.
        $proc = Start-Process -FilePath "pwsh" `
            -ArgumentList @("-NoProfile", "-NonInteractive", "-EncodedCommand", $encodedCommand) `
            -WindowStyle Hidden `
            -RedirectStandardOutput $tempOut `
            -RedirectStandardError $tempErr `
            -PassThru

        # Open the temp file with ReadWrite sharing so we can tail it while the process writes
        $fileStream = [System.IO.File]::Open(
            $tempOut,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::ReadWrite
        )
        $reader = [System.IO.StreamReader]::new($fileStream)

        try {
            # Stream output in real-time while process runs
            while (!$proc.HasExited) {
                while (!$reader.EndOfStream) {
                    $raw  = $reader.ReadLine()
                    $line = $ansiPattern.Replace($raw, '').Trim()
                    if ($line) { & $OutputFilter $line }
                }
                Start-Sleep -Milliseconds 100
            }
            $proc.WaitForExit()

            # Drain any remaining output after process exits
            while (!$reader.EndOfStream) {
                $raw  = $reader.ReadLine()
                $line = $ansiPattern.Replace($raw, '').Trim()
                if ($line) { & $OutputFilter $line }
            }
        } finally {
            $reader.Dispose()
            $fileStream.Dispose()
        }
    } finally {
        Remove-Item $tempOut, $tempErr -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-PackageManagerCleanup {
    [CmdletBinding()]
    param()

    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  PACKAGE MANAGER CLEANUP                   ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

    Write-Host "This will clean caches and perform maintenance for all package managers." -ForegroundColor Yellow
    Write-Host ""

    # Scoop cleanup
    Write-Host "📦 Scoop Cleanup:" -ForegroundColor Yellow
    Write-Host ""
    try {
        $scoopCmd = Get-Command scoop -ErrorAction SilentlyContinue
        if ($scoopCmd) {
            # Resolve scoop root (respects custom SCOOP env var)
            $scoopRoot = if ($env:SCOOP) { $env:SCOOP } else { "$env:USERPROFILE\scoop" }

            # Run scoop checkup
            Write-Host "  Running scoop checkup..." -ForegroundColor Cyan
            Invoke-ScoopProcess -Command "checkup" -OutputFilter {
                param($line)
                # Show all checkup output but filter progress artifacts
                if ($line -notmatch '^\s*$' -and $line -notmatch '\[[\d\/]+\]') {
                    Write-Host "    $line" -ForegroundColor Gray
                }
            }
            Write-Host ""

            # Check how many apps have old versions before running cleanup
            $appsNeedingCleanup = @(
                Get-ChildItem "$scoopRoot\apps" -Directory -ErrorAction SilentlyContinue |
                Where-Object {
                    (Get-ChildItem $_.FullName -Directory -ErrorAction SilentlyContinue |
                        Where-Object { $_.Name -ne 'current' }).Count -gt 1
                }
            )
            if ($appsNeedingCleanup.Count -gt 0) {
                Write-Host ('  Cleaning up old versions ({0} apps)...' -f $appsNeedingCleanup.Count) -ForegroundColor Cyan
                Invoke-ScoopProcess -Command "cleanup * -k"
                Write-Host "  ✅ Old versions cleaned" -ForegroundColor Green
            } else {
                Write-Host "  ✅ No old versions to clean" -ForegroundColor Green
            }
            Write-Host ""

            # Check cache contents before prompting
            $cacheFiles = @(Get-ChildItem "$scoopRoot\cache" -File -ErrorAction SilentlyContinue)
            if ($cacheFiles.Count -gt 0) {
                $cacheSizeMB = [math]::Round(
                    ($cacheFiles | Measure-Object -Property Length -Sum).Sum / 1MB, 1
                )
                Write-Host ('  Clear cache ({0} files, {1} MB)? (y/N): ' -f $cacheFiles.Count, $cacheSizeMB) -ForegroundColor Yellow -NoNewline
                $wipeCacheResponse = Read-Host
                if ($wipeCacheResponse -match '^[Yy]') {
                    Write-Host "  Removing all cached installers..." -ForegroundColor Cyan

                    # Track removal count for progress feedback
                    $script:removeCount = 0
                    Invoke-ScoopProcess -Command "cache rm *" -OutputFilter {
                        param($line)
                        if ($line -match 'Removing') {
                            $script:removeCount++
                            if ($script:removeCount % 10 -eq 0) {
                                Write-Host "    • Removed $($script:removeCount) files..." -ForegroundColor Gray
                            }
                        }
                    }

                    if ($script:removeCount -gt 0) {
                        Write-Host "    • Removed $($script:removeCount) total files" -ForegroundColor Gray
                    }
                    Write-Host "  ✅ Scoop cache cleared" -ForegroundColor Green
                } else {
                    Write-Host "  Skipping cache wipe" -ForegroundColor Gray
                }
            } else {
                Write-Host "  ✅ Scoop cache is empty" -ForegroundColor Green
            }
        } else {
            Write-Host "  ⚠️  Scoop not found" -ForegroundColor Red
        }
    } catch {
        Write-Host "  ⚠️  Error during Scoop cleanup: $_" -ForegroundColor Red
    }
    Write-Host ""

    # npm cleanup
    Write-Host "📦 npm Cleanup:" -ForegroundColor Yellow
    Write-Host ""
    try {
        $npmCmd = Get-Command npm -ErrorAction SilentlyContinue
        if ($npmCmd) {
            # Clean cache
            Write-Host "  Cleaning npm cache..." -ForegroundColor Cyan
            npm cache clean --force
            Write-Host "  ✅ npm cache cleaned" -ForegroundColor Green
            Write-Host ""

            # Verify cache
            Write-Host "  Verifying npm cache integrity..." -ForegroundColor Cyan
            npm cache verify
            Write-Host "  ✅ npm cache verified" -ForegroundColor Green
        } else {
            Write-Host "  ⚠️  npm not found" -ForegroundColor Red
        }
    } catch {
        Write-Host "  ⚠️  Error during npm cleanup: $_" -ForegroundColor Red
    }
    Write-Host ""

    # pip cleanup
    Write-Host "📦 pip Cleanup:" -ForegroundColor Yellow
    Write-Host ""
    try {
        $pythonCmd = Get-Command python -ErrorAction SilentlyContinue
        if ($pythonCmd) {
            # Check if pip itself needs updating
            Write-Host "  Checking pip version..." -ForegroundColor Cyan
            $pipVersionOutput = python -m pip --version 2>&1 | Out-String
            $pipNeedsUpdate = $false
            $currentPipVer = ""
            $latestPipVer = ""

            # Extract just the version number from "pip X.Y.Z from ..."
            if ($pipVersionOutput -match 'pip ([\d\.]+)') {
                $currentPipVer = $matches[1]
                try {
                    # Check latest version available
                    $pipIndexOutput = python -m pip index versions pip 2>&1 | Out-String
                    if ($pipIndexOutput -match 'LATEST:\s+([\d\.]+)') {
                        $latestPipVer = $matches[1]
                        Write-Host "  Current: $currentPipVer | Latest: $latestPipVer" -ForegroundColor Gray

                        # Check if versions differ
                        if ($currentPipVer -ne $latestPipVer) {
                            $pipNeedsUpdate = $true
                        }
                    } else {
                        Write-Host "  Current: $currentPipVer" -ForegroundColor Gray
                        $pipNeedsUpdate = $true  # Assume update needed if we can't check latest
                    }
                } catch {
                    Write-Host "  Current: $currentPipVer" -ForegroundColor Gray
                    $pipNeedsUpdate = $true  # Assume update needed if check fails
                }
            } else {
                Write-Host "  Current pip: $pipVersionOutput" -ForegroundColor Gray
                $pipNeedsUpdate = $true  # Assume update needed if we can't parse version
            }

            if ($pipNeedsUpdate) {
                Write-Host "  Update pip to latest? (Y/n): " -ForegroundColor Yellow -NoNewline
                $updatePipResponse = Read-Host
                if ($updatePipResponse -notmatch '^[Nn]') {
                    Write-Host "  Updating pip..." -ForegroundColor Cyan
                    python -m pip install --upgrade pip
                    Write-Host "  ✅ pip updated" -ForegroundColor Green
                } else {
                    Write-Host "  Skipping pip update" -ForegroundColor Gray
                }
            } else {
                Write-Host "  ✅ pip is already up to date" -ForegroundColor Green
            }
            Write-Host ""

            # Check pip cache before purging
            $pipCacheInfo = pip cache info 2>&1 | Out-String
            $pipCachePackages = 0
            if ($pipCacheInfo -match 'Number of cached packages:\s*(\d+)') {
                $pipCachePackages = [int]$matches[1]
            }
            if ($pipCachePackages -gt 0) {
                Write-Host ('  Purging pip cache ({0} packages)...' -f $pipCachePackages) -ForegroundColor Cyan
                pip cache purge
                Write-Host "  ✅ pip cache purged" -ForegroundColor Green
            } else {
                Write-Host "  ✅ pip cache is empty" -ForegroundColor Green
            }
        } else {
            Write-Host "  ⚠️  Python/pip not found" -ForegroundColor Red
        }
    } catch {
        Write-Host "  ⚠️  Error during pip cleanup: $_" -ForegroundColor Red
    }
    Write-Host ""

    # winget cleanup
    Write-Host "📦 winget Cleanup:" -ForegroundColor Yellow
    Write-Host ""
    try {
        $wingetCmd = Get-Command winget -ErrorAction SilentlyContinue
        if ($wingetCmd) {
            # Update winget source catalogs
            Write-Host "  Updating winget source catalogs..." -ForegroundColor Cyan
            winget source update 2>&1 | Out-Null
            Write-Host "  ✅ winget sources updated" -ForegroundColor Green
            Write-Host ""

            # Note: winget validate requires a manifest file, skip this operation
            # It's used for package manifest validation, not winget itself
            # winget source update already validates the installation

            # Check winget cache before prompting
            $wingetCachePath = "$env:LOCALAPPDATA\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\AC\INetCache"
            if (Test-Path $wingetCachePath) {
                $wingetCacheItems = @(Get-ChildItem "$wingetCachePath\*" -Recurse -File -ErrorAction SilentlyContinue)
                if ($wingetCacheItems.Count -gt 0) {
                    $wingetSizeMB = [math]::Round(
                        ($wingetCacheItems | Measure-Object -Property Length -Sum).Sum / 1MB, 1
                    )
                    Write-Host ('  Clear winget cache ({0} files, {1} MB)? (y/N): ' -f $wingetCacheItems.Count, $wingetSizeMB) -ForegroundColor Yellow -NoNewline
                    $clearWingetCacheResponse = Read-Host
                    if ($clearWingetCacheResponse -match '^[Yy]') {
                        Write-Host "  Clearing winget cache..." -ForegroundColor Cyan
                        try {
                            Remove-Item "$wingetCachePath\*" -Recurse -Force -ErrorAction Stop
                            Write-Host "  ✅ winget cache cleared" -ForegroundColor Green
                        } catch {
                            Write-Host "  ⚠️  Error clearing cache: $_" -ForegroundColor Red
                        }
                    } else {
                        Write-Host "  Skipping cache clear" -ForegroundColor Gray
                    }
                } else {
                    Write-Host "  ✅ winget cache is empty" -ForegroundColor Green
                }
            } else {
                Write-Host "  ✅ winget cache path not found (nothing to clear)" -ForegroundColor Green
            }
        } else {
            Write-Host "  ⚠️  winget not found" -ForegroundColor Red
        }
    } catch {
        Write-Host "  ⚠️  Error during winget cleanup: $_" -ForegroundColor Red
    }
    Write-Host ""

    Write-Host "╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  CLEANUP COMPLETE                          ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan
}

function Show-PackageManagerMenu {
    # Define default menu
    $defaultMenu = @(
        (New-MenuAction "Manage Updates" {
            Select-PackagesToUpdate
            Invoke-StandardPause
        }),
        (New-MenuAction "List Installed Packages" {
            Get-InstalledPackages
            Invoke-StandardPause
        }),
        (New-MenuAction "Search Packages" {
            Search-Packages
            Invoke-StandardPause
        }),
        (New-MenuAction "Package Manager Cleanup" {
            Invoke-PackageManagerCleanup
            Invoke-StandardPause
        })
    )

    # Load menu from config (or use default if not customized)
    $packageMenuItems = Get-MenuFromConfig -MenuTitle "Package Manager" -DefaultMenuItems $defaultMenu

    do {
        $choice = Show-ArrowMenu -MenuItems $packageMenuItems -Title "Package Manager"

        if ($choice -eq -1) {
            Write-Host "Returning to Main Menu..." -ForegroundColor Cyan
            return
        }

        # Execute the selected action
        $selectedAction = $packageMenuItems[$choice]
        & $selectedAction.Action

    } while ($true)
}

# ==========================================
# MENU HELPER FUNCTIONS
# ==========================================

function New-MenuAction {
    param(
        [string]$Text,
        [scriptblock]$Action
    )
    return @{
        Text = $Text
        Action = $Action
    }
}

function Resolve-CursorEditor {
    <#
    .SYNOPSIS
        Resolves the Cursor launcher used to open files in the desktop IDE.

    .DESCRIPTION
        Prefers the `cursor` CLI on PATH (the form that opens the dedicated IDE
        with `<file> --classic`). Falls back to Cursor.exe under Scoop,
        LocalAppData, or Program Files. Does not use VS Code's `code`.

    .OUTPUTS
        String path to cursor.cmd / Cursor.exe, or $null if not found.
    #>

    $pathCmd = Get-Command cursor -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandType -eq 'Application' } |
        Select-Object -First 1
    if ($pathCmd -and $pathCmd.Source -and (Test-Path -LiteralPath $pathCmd.Source)) {
        return $pathCmd.Source
    }

    $candidates = @()
    if ($env:SCOOP) {
        $candidates += (Join-Path $env:SCOOP 'apps\cursor\current\Cursor.exe')
    }
    $candidates += @(
        'C:\AppInstall\scoop\apps\cursor\current\Cursor.exe',
        (Join-Path $env:USERPROFILE 'scoop\apps\cursor\current\Cursor.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\cursor\Cursor.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Cursor\Cursor.exe'),
        (Join-Path $env:LOCALAPPDATA 'cursor\Cursor.exe'),
        (Join-Path $env:ProgramFiles 'Cursor\Cursor.exe')
    )
    $programFilesX86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
    if ($programFilesX86) {
        $candidates += (Join-Path $programFilesX86 'Cursor\Cursor.exe')
    }

    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate)) {
            return $candidate
        }
    }

    return $null
}

function Open-ConfigInEditor {
    <#
    .SYNOPSIS
        Opens a file in the Cursor desktop IDE.

    .DESCRIPTION
        Shared launcher for Edit Configs, backup logs, and report files.
        Matches the working CLI: `cursor <file> --classic` (file first, then
        --classic; no -r). Fire-and-forget by default. Stdout/stderr are
        redirected so Node deprecation warnings do not leak into the console.
        Start failures are still reported. Does not write a boolean to the
        host unless -PassThru is set.

    .PARAMETER Path
        File to open.

    .PARAMETER Wait
        If set, wait for the Cursor process to exit. Default is not to wait.

    .PARAMETER PassThru
        If set, return $true/$false so callers can branch. Default is no output.

    .OUTPUTS
        None, or Boolean when -PassThru is set.
    #>
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [switch]$Wait,
        [switch]$PassThru
    )

    $cursorCmd = Resolve-CursorEditor
    if (-not $cursorCmd) {
        Write-Host "Cursor was not found. Install Cursor and ensure the 'cursor' CLI is on PATH" -ForegroundColor Red
        Write-Host "(or Cursor.exe under Scoop, AppData\\Programs\\cursor, or Program Files)." -ForegroundColor Red
        Write-Host "VS Code's 'code' command is not used as a fallback." -ForegroundColor Yellow
        Write-Host "File was not opened: $Path" -ForegroundColor Yellow
        if ($PassThru) { return $false }
        return
    }

    # Working CLI form: cursor <file> --classic (no -r; -r reuses the Agents window)
    $argumentList = "`"$Path`" --classic"

    $tempOut = [System.IO.Path]::GetTempFileName()
    $tempErr = [System.IO.Path]::GetTempFileName()
    $launched = $false
    try {
        $proc = Start-Process -FilePath $cursorCmd -ArgumentList $argumentList `
            -RedirectStandardOutput $tempOut `
            -RedirectStandardError $tempErr `
            -PassThru
        if (-not $proc) {
            throw "Start-Process did not start Cursor"
        }
        if ($Wait) {
            $proc.WaitForExit()
            if ($proc.ExitCode -ne 0) {
                Write-Host "Cursor exited with code $($proc.ExitCode)." -ForegroundColor Red
                Write-Host "File was not opened: $Path" -ForegroundColor Yellow
                $realErrors = Get-Content -LiteralPath $tempErr -ErrorAction SilentlyContinue |
                    Where-Object {
                        $_ -and $_ -notmatch 'DeprecationWarning|punycode|trace-deprecation'
                    }
                foreach ($line in $realErrors) {
                    Write-Host $line -ForegroundColor Red
                }
            } else {
                $launched = $true
            }
        } else {
            $launched = $true
        }
    } catch {
        Write-Host "Failed to open Cursor: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "File was not opened: $Path" -ForegroundColor Yellow
    } finally {
        if ($Wait) {
            Remove-Item -LiteralPath $tempOut, $tempErr -Force -ErrorAction SilentlyContinue
        }
    }

    if ($PassThru) {
        return $launched
    }
}

function Start-InteractivePing {
    param(
        [string]$Target = "google.com"
    )

    Write-Host "Starting continuous ping to $Target..." -ForegroundColor Green
    Write-Host "Press 'Q' or 'Esc' to quit and return to menu" -ForegroundColor DarkYellow
    Write-Host ""

    $pingCount = 0

    while ($true) {
        # Check if Q or Esc key was pressed
        if ([Console]::KeyAvailable) {
            $key = [Console]::ReadKey($true)
            if ($key.KeyChar -eq 'q' -or $key.KeyChar -eq 'Q' -or $key.Key -eq 'Escape') {
                Write-Host ""
                Write-Host "Ping stopped by user." -ForegroundColor Cyan
                break
            }
        }

        try {
            $pingResult = Test-Connection -ComputerName $Target -Count 1 -ErrorAction Stop
            $pingCount++

            $timestamp = Get-Date -Format "HH:mm:ss"
            $ipAddress = $pingResult.Address
            $responseTime = $pingResult.Latency
            $ttl = $pingResult.Reply.Options.Ttl
            Write-Host "[$timestamp] Reply from ${ipAddress}: bytes=32 time=${responseTime}ms TTL=$ttl" -ForegroundColor Green
        }
        catch {
            $timestamp = Get-Date -Format "HH:mm:ss"
            Write-Host "[$timestamp] Request timed out or failed: $($_.Exception.Message)" -ForegroundColor Red
        }

        Start-Sleep -Seconds 1
    }

    Write-Host ""
    Write-Host "Ping completed. Total pings sent: $pingCount" -ForegroundColor Cyan
}

function Show-NetworkConfiguration {
    [CmdletBinding()]
    param()

    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  NETWORK CONFIGURATION                     ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

    try {
        # Show progress spinner while gathering information
        Write-Host "Gathering network information" -NoNewline -ForegroundColor Yellow

        # Get all network adapters (including hidden ones)
        # Only get adapters that are physical or virtual (exclude WAN Miniport, etc.)
        $allAdapters = Get-NetAdapter -IncludeHidden | Where-Object {
            $_.InterfaceDescription -notmatch 'WAN Miniport|Kernel Debug|Microsoft Kernel Debug'
        }

        if (-not $allAdapters) {
            Write-Host "`r                                        `r" -NoNewline  # Clear spinner line
            Write-Host "No network adapters found." -ForegroundColor Yellow
            return
        }

        # Build table data with progress spinner
        $tableData = @()
        $spinnerChars = @('|', '/', '-', '\')
        $spinnerIndex = 0
        $adapterCount = $allAdapters.Count
        $currentAdapter = 0

        foreach ($netAdapter in $allAdapters) {
            $currentAdapter++

            # Update spinner
            $spinner = $spinnerChars[$spinnerIndex % 4]
            Write-Host "`r$spinner Gathering network information ($currentAdapter/$adapterCount)..." -NoNewline -ForegroundColor Yellow
            $spinnerIndex++
            # Try to get IP configuration for this adapter
            # Use a scriptblock with redirection to suppress all output streams
            $ipConfig = $null
            $ipConfig = & {
                $ErrorActionPreference = 'SilentlyContinue'
                Get-NetIPConfiguration -InterfaceIndex $netAdapter.InterfaceIndex
            } 2>&1 | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }

            # Get IP information
            $ipv4 = if ($ipConfig -and $ipConfig.IPv4Address) {
                $ipConfig.IPv4Address[0].IPAddress
            } else {
                "N/A"
            }

            $subnet = if ($ipConfig -and $ipConfig.IPv4Address) {
                $prefixLength = $ipConfig.IPv4Address[0].PrefixLength
                "$(Convert-PrefixToSubnetMask -PrefixLength $prefixLength) (/$prefixLength)"
            } else {
                "N/A"
            }

            $gateway = if ($ipConfig -and $ipConfig.IPv4DefaultGateway) {
                $ipConfig.IPv4DefaultGateway[0].NextHop
            } else {
                "N/A"
            }

            $dns = if ($ipConfig -and $ipConfig.DNSServer) {
                ($ipConfig.DNSServer.ServerAddresses | Select-Object -First 2) -join ", "
            } else {
                "N/A"
            }

            $dhcp = if ($ipConfig -and $ipConfig.NetIPv4Interface.Dhcp -eq "Enabled") {
                "Yes"
            } else {
                "No"
            }

            # Determine IP type for sorting (routable, link-local, or none)
            $ipType = if ($ipv4 -eq "N/A") {
                3  # No IP - lowest priority
            } elseif ($ipv4 -like "169.254.*") {
                2  # Link-local (APIPA) - medium priority
            } else {
                1  # Routable IP - highest priority
            }

            # Status priority (Up = 1, anything else = 2)
            $statusPriority = if ($netAdapter.Status -eq "Up") { 1 } else { 2 }

            $tableData += [PSCustomObject]@{
                Adapter         = $netAdapter.InterfaceAlias
                Status          = $netAdapter.Status
                IPAddress       = $ipv4
                SubnetMask      = $subnet
                Gateway         = $gateway
                DNS             = $dns
                DHCP            = $dhcp
                MAC             = $netAdapter.MacAddress
                LinkSpeed       = $netAdapter.LinkSpeed
                StatusPriority  = $statusPriority
                IPTypePriority  = $ipType
            }
        }

        # Clear spinner line
        Write-Host "`r                                                                `r" -NoNewline

        # Sort by status (Up first), then by IP type (routable first), then by adapter name
        $tableData = $tableData | Sort-Object StatusPriority, IPTypePriority, Adapter

        # Display table with colors
        Write-Host "Network Adapters:" -ForegroundColor Yellow
        Write-Host ""

        # Custom table rendering with colors
        $headers = @("Adapter", "Status", "IP Address", "Subnet Mask", "Gateway", "DNS Servers", "DHCP", "MAC", "Speed")

        # Calculate column widths dynamically based on content
        $colWidths = @{
            Adapter    = [Math]::Max(($tableData.Adapter | Measure-Object -Maximum -Property Length).Maximum, $headers[0].Length)
            Status     = [Math]::Max(($tableData.Status | Measure-Object -Maximum -Property Length).Maximum, $headers[1].Length)
            IPAddress  = [Math]::Max(($tableData.IPAddress | Measure-Object -Maximum -Property Length).Maximum, $headers[2].Length)
            SubnetMask = [Math]::Max(($tableData.SubnetMask | Measure-Object -Maximum -Property Length).Maximum, $headers[3].Length)
            Gateway    = [Math]::Max(($tableData.Gateway | Measure-Object -Maximum -Property Length).Maximum, $headers[4].Length)
            DNS        = [Math]::Max([Math]::Min(($tableData.DNS | Measure-Object -Maximum -Property Length).Maximum, 35), $headers[5].Length)
            DHCP       = [Math]::Max(($tableData.DHCP | Measure-Object -Maximum -Property Length).Maximum, $headers[6].Length)
            MAC        = [Math]::Max(($tableData.MAC | Measure-Object -Maximum -Property Length).Maximum, $headers[7].Length)
            LinkSpeed  = [Math]::Max(($tableData.LinkSpeed | Measure-Object -Maximum -Property Length).Maximum, $headers[8].Length)
        }

        # Calculate total table width
        $totalWidth = $colWidths.Values | Measure-Object -Sum | Select-Object -ExpandProperty Sum
        $totalWidth += ($colWidths.Count - 1) * 1  # Add spaces between columns

        # Header row
        Write-Host ("─" * $totalWidth) -ForegroundColor Cyan
        Write-Host ("{0,-$($colWidths.Adapter)} {1,-$($colWidths.Status)} {2,-$($colWidths.IPAddress)} {3,-$($colWidths.SubnetMask)} {4,-$($colWidths.Gateway)} {5,-$($colWidths.DNS)} {6,-$($colWidths.DHCP)} {7,-$($colWidths.MAC)} {8,-$($colWidths.LinkSpeed)}" -f `
            $headers[0], $headers[1], $headers[2], $headers[3], $headers[4], $headers[5], $headers[6], $headers[7], $headers[8]) -ForegroundColor Yellow
        Write-Host ("─" * $totalWidth) -ForegroundColor Cyan

        # Data rows
        foreach ($row in $tableData) {
            # Adapter name
            Write-Host ("{0,-$($colWidths.Adapter)} " -f $row.Adapter) -NoNewline -ForegroundColor White

            # Status with color
            if ($row.Status -eq "Up") {
                Write-Host ("{0,-$($colWidths.Status)} " -f $row.Status) -NoNewline -ForegroundColor Green
            } else {
                Write-Host ("{0,-$($colWidths.Status)} " -f $row.Status) -NoNewline -ForegroundColor Red
            }

            # IP Address
            Write-Host ("{0,-$($colWidths.IPAddress)} " -f $row.IPAddress) -NoNewline -ForegroundColor Cyan

            # Subnet Mask
            Write-Host ("{0,-$($colWidths.SubnetMask)} " -f $row.SubnetMask) -NoNewline -ForegroundColor White

            # Gateway
            Write-Host ("{0,-$($colWidths.Gateway)} " -f $row.Gateway) -NoNewline -ForegroundColor Cyan

            # DNS (truncate if too long)
            $dnsDisplay = if ($row.DNS.Length -gt $colWidths.DNS) { $row.DNS.Substring(0, $colWidths.DNS - 3) + "..." } else { $row.DNS }
            Write-Host ("{0,-$($colWidths.DNS)} " -f $dnsDisplay) -NoNewline -ForegroundColor Cyan

            # DHCP with color
            if ($row.DHCP -eq "Yes") {
                Write-Host ("{0,-$($colWidths.DHCP)} " -f $row.DHCP) -NoNewline -ForegroundColor Green
            } else {
                Write-Host ("{0,-$($colWidths.DHCP)} " -f $row.DHCP) -NoNewline -ForegroundColor Yellow
            }

            # MAC Address
            Write-Host ("{0,-$($colWidths.MAC)} " -f $row.MAC) -NoNewline -ForegroundColor Gray

            # Link Speed
            Write-Host ("{0,-$($colWidths.LinkSpeed)}" -f $row.LinkSpeed) -ForegroundColor White
        }

        Write-Host ("─" * $totalWidth) -ForegroundColor Cyan
        Write-Host ""

        # System Information
        Write-Host "System Information:" -ForegroundColor Yellow
        Write-Host "  Computer Name: " -NoNewline -ForegroundColor Gray
        Write-Host "$env:COMPUTERNAME" -ForegroundColor White
        Write-Host "  DNS Domain:    " -NoNewline -ForegroundColor Gray
        $dnsDomain = (Get-WmiObject Win32_ComputerSystem).Domain
        Write-Host "$dnsDomain" -ForegroundColor White
        Write-Host ""
    }
    catch {
        Write-Host "Error retrieving network configuration: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Convert-PrefixToSubnetMask {
    param([int]$PrefixLength)

    $mask = ([Math]::Pow(2, 32) - [Math]::Pow(2, (32 - $PrefixLength)))
    $bytes = [BitConverter]::GetBytes([UInt32]$mask)
    [Array]::Reverse($bytes)
    return ($bytes -join '.')
}

function Invoke-StandardPause {
    <#
    .SYNOPSIS
        Standardized pause function with consistent key handling across the console.

    .DESCRIPTION
        Provides a unified pause experience that responds to Enter, Esc, and optionally Q.
        Replaces inconsistent pause patterns throughout the codebase.

    .PARAMETER Message
        Custom message to display (default: "Press Enter to continue...")

    .PARAMETER AllowQuit
        If $true, also accepts 'Q' to quit and returns $false (default: $true)

    .PARAMETER AllowEscape
        If $true, also accepts 'Esc' to quit and returns $false (default: $true)

    .EXAMPLE
        Invoke-StandardPause
        # Shows: "Press Enter to continue..."
        # Responds to: Enter, Esc, Q

    .EXAMPLE
        Invoke-StandardPause -Message "Custom message..." -AllowQuit $false
        # Shows custom message
        # Responds to: Enter, Esc only (Q disabled)
        # Returns $true if Enter, $false if Esc

    .OUTPUTS
        Boolean - $true if user pressed Enter, $false if user pressed Q/Esc to quit
    #>
    param(
        [string]$Message = "Press Enter to continue...",
        [bool]$AllowQuit = $true,
        [bool]$AllowEscape = $true
    )

    Write-Host $Message -ForegroundColor Gray -NoNewline

    # Clear any lingering keyboard buffer before reading
    while ([Console]::KeyAvailable) {
        [Console]::ReadKey($true) | Out-Null
    }

    while ($true) {
        $key = [Console]::ReadKey($true)

        # Always accept Enter
        if ($key.Key -eq 'Enter') {
            Write-Host ""  # New line after key press
            return $true
        }

        # Accept Esc if enabled
        if ($AllowEscape -and $key.Key -eq 'Escape') {
            Write-Host ""  # New line after key press
            return $false
        }

        # Accept Q if enabled
        if ($AllowQuit -and ($key.Key -eq 'Q' -or $key.KeyChar -eq 'q')) {
            Write-Host ""  # New line after key press
            return $false
        }
    }
}

function Invoke-TimedPause {
    <#
    .SYNOPSIS
        Pauses execution with an auto-continue timer and option to press Enter to continue immediately.

    .PARAMETER TimeoutSeconds
        Number of seconds to wait before auto-continuing (default: 30)

    .PARAMETER Message
        Custom message to display (default: "Returning to menu")

    .EXAMPLE
        Invoke-TimedPause -TimeoutSeconds 30 -Message "Returning to menu"
    #>
    param(
        [int]$TimeoutSeconds = 30,
        [string]$Message = "Returning to menu"
    )

    Write-Host ""
    $elapsed = 0
    $lastRemaining = $TimeoutSeconds

    # Display initial countdown
    Write-Host "$Message in $TimeoutSeconds seconds (or press Enter to continue now)..." -NoNewline -ForegroundColor Yellow

    while ($elapsed -lt $TimeoutSeconds) {
        if ([Console]::KeyAvailable) {
            $key = [Console]::ReadKey($true)
            if ($key.Key -eq 'Enter') {
                Write-Host "`r$(' ' * 100)`r$Message..." -ForegroundColor Green
                return
            }
        }
        Start-Sleep -Milliseconds 100
        $elapsed += 0.1

        # Update countdown every second
        $remaining = [Math]::Ceiling($TimeoutSeconds - $elapsed)
        if ($remaining -ne $lastRemaining) {
            $lastRemaining = $remaining
            # Clear line and rewrite
            Write-Host "`r$(' ' * 100)`r$Message in $remaining seconds (or press Enter to continue now)..." -NoNewline -ForegroundColor Yellow
        }
    }

    Write-Host "`r$(' ' * 100)`r$Message..." -ForegroundColor Cyan
}

# ==========================================
# MENU POSITION MEMORY FUNCTIONS
# ==========================================

function Get-SavedMenuPosition {
    <#
    .SYNOPSIS
        Retrieves the last saved menu position for a given menu title.

    .DESCRIPTION
        Returns the last selected index for the specified menu, or 0 if no position is saved.
        This function is designed to be easily expandable to Option 3 (timeout-based memory).

    .PARAMETER Title
        The menu title used as the key for position storage.

    .EXAMPLE
        $position = Get-SavedMenuPosition -Title "Main Menu"
    #>
    param([string]$Title)

    if ($global:MenuPositionMemory.ContainsKey($Title)) {
        return $global:MenuPositionMemory[$Title]
    }
    return 0
}

function Save-MenuPosition {
    <#
    .SYNOPSIS
        Saves the current menu position for a given menu title.

    .DESCRIPTION
        Stores the selected index for the specified menu to remember user's position.
        This function is designed to be easily expandable to Option 3 (timeout-based memory).

    .PARAMETER Title
        The menu title used as the key for position storage.

    .PARAMETER Position
        The index position to save.

    .EXAMPLE
        Save-MenuPosition -Title "Main Menu" -Position 2
    #>
    param(
        [string]$Title,
        [int]$Position
    )

    $global:MenuPositionMemory[$Title] = $Position
}

function Show-ArrowMenu {
    param(
        $MenuItems,  # Can be string[] or object[] with Text property
        [string]$Title = "Please select an option",
        [string[]]$HeaderLines = @()  # Optional header lines to display above menu
    )

    # Restore last position for this menu, or default to 0
    $selectedIndex = Get-SavedMenuPosition -Title $Title
    $key = $null

    do {
        Reset-ConsoleForMenu

        # Display optional header lines before the menu
        if ($HeaderLines.Count -gt 0) {
            foreach ($line in $HeaderLines) {
                Write-Host $line
            }
            Write-Host ""
        }

        Write-Host $Title -ForegroundColor Yellow
        Write-Host ('=' * $Title.Length) -ForegroundColor Yellow
        Write-Host ""

        for ($i = 0; $i -lt $MenuItems.Length; $i++) {
            $menuItem = $MenuItems[$i]

            # Handle both string and object menu items
            if ($menuItem -is [string]) {
                $text = $menuItem
            } else {
                $text = $menuItem.Text
            }

            if ($i -eq $selectedIndex) {
                Write-Host "> $text" -ForegroundColor Green
            } else {
                Write-Host "  $text" -ForegroundColor White
            }
        }

        Write-Host ""
        Write-Host "↑↓ navigate | ⏎ select | ⎋ back | ⌃x exit | ⌃␣ move | ⌃r rename" -ForegroundColor Gray

        $key = [Console]::ReadKey($true)

        switch ($key.Key) {
            'UpArrow' {
                $selectedIndex = ($selectedIndex - 1 + $MenuItems.Length) % $MenuItems.Length
            }
            'DownArrow' {
                $selectedIndex = ($selectedIndex + 1) % $MenuItems.Length
            }
            'Enter' {
                # Save position before returning
                Save-MenuPosition -Title $Title -Position $selectedIndex
                return $selectedIndex
            }
            'Escape' {
                # Don't save position when going back
                return -1
            }
            'Q' {
                # Don't save position when going back
                return -1
            }
            'X' {
                # Check if Ctrl is pressed
                if ($key.Modifiers -band [ConsoleModifiers]::Control) {
                    Write-Host "`nExiting script. Goodbye!" -ForegroundColor Cyan
                    Start-Sleep -Seconds 1
                    Restore-ConsoleState
                    exit
                }
            }
            'Spacebar' {
                # Check if Ctrl is pressed for move mode
                if ($key.Modifiers -band [ConsoleModifiers]::Control) {
                    # Enter move mode
                    $moveMode = $true
                    $moveIndex = $selectedIndex

                    while ($moveMode) {
                        Clear-Host

                        # Display optional header lines
                        if ($HeaderLines.Count -gt 0) {
                            foreach ($line in $HeaderLines) {
                                Write-Host $line
                            }
                            Write-Host ""
                        }

                        Write-Host "$Title - MOVE MODE" -ForegroundColor Magenta
                        Write-Host ('=' * "$Title - MOVE MODE".Length) -ForegroundColor Magenta
                        Write-Host ""

                        for ($i = 0; $i -lt $MenuItems.Length; $i++) {
                            $menuItem = $MenuItems[$i]
                            $text = if ($menuItem -is [string]) { $menuItem } else { $menuItem.Text }

                            if ($i -eq $moveIndex) {
                                Write-Host "→ $text ←" -ForegroundColor Magenta
                            } else {
                                Write-Host "  $text" -ForegroundColor DarkGray
                            }
                        }

                        Write-Host ""
                        Write-Host "⬆️⬇️move position | ⏎ confirm | ⎋ cancel" -ForegroundColor Yellow

                        $moveKey = [Console]::ReadKey($true)

                        switch ($moveKey.Key) {
                            'UpArrow' {
                                if ($moveIndex -gt 0) {
                                    # Swap items
                                    $temp = $MenuItems[$moveIndex]
                                    $MenuItems[$moveIndex] = $MenuItems[$moveIndex - 1]
                                    $MenuItems[$moveIndex - 1] = $temp
                                    $moveIndex--
                                    $selectedIndex = $moveIndex
                                }
                            }
                            'DownArrow' {
                                if ($moveIndex -lt ($MenuItems.Length - 1)) {
                                    # Swap items
                                    $temp = $MenuItems[$moveIndex]
                                    $MenuItems[$moveIndex] = $MenuItems[$moveIndex + 1]
                                    $MenuItems[$moveIndex + 1] = $temp
                                    $moveIndex++
                                    $selectedIndex = $moveIndex
                                }
                            }
                            'Enter' {
                                $moveMode = $false
                                # Save menu after move
                                if ($Title -eq "Select AWS Account/Environment") {
                                    Save-AwsAccountMenuOrder -MenuItems $MenuItems
                                } else {
                                    Save-Menu -MenuTitle $Title -MenuItems $MenuItems
                                }
                            }
                            'Escape' {
                                $moveMode = $false
                            }
                        }
                    }
                }
            }
            'R' {
                # Check if Ctrl is pressed for rename
                if ($key.Modifiers -band [ConsoleModifiers]::Control) {
                    Clear-Host

                    $currentText = if ($MenuItems[$selectedIndex] -is [string]) {
                        $MenuItems[$selectedIndex]
                    } else {
                        $MenuItems[$selectedIndex].Text
                    }

                    Write-Host "╔════════════════════════════════════════════╗" -ForegroundColor Cyan
                    Write-Host "║  RENAME MENU ITEM                          ║" -ForegroundColor Cyan
                    Write-Host "╚════════════════════════════════════════════╝" -ForegroundColor Cyan
                    Write-Host ""
                    Write-Host "Current name: $currentText" -ForegroundColor Yellow
                    Write-Host ""
                    $newName = Read-Host "Enter new name (or press Enter to cancel)"

                    if (-not [string]::IsNullOrWhiteSpace($newName)) {
                        if ($MenuItems[$selectedIndex] -is [string]) {
                            $MenuItems[$selectedIndex] = $newName
                        } else {
                            $MenuItems[$selectedIndex].Text = $newName
                        }

                        # Save menu after rename
                        if ($Title -eq "Select AWS Account/Environment") {
                            # For AWS Account menu, save custom name to environment
                            $item = $MenuItems[$selectedIndex]
                            Save-AwsAccountCustomName -Environment $item.Environment -Role $item.Role -CustomName $newName
                        } else {
                            Save-Menu -MenuTitle $Title -MenuItems $MenuItems
                        }
                    }
                }
            }
        }
    } while ($true)
}

function Start-MerakiBackup {
    Write-Host "Meraki Backup" -ForegroundColor Cyan
    Write-Host "=============" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "This will launch the interactive Meraki backup tool." -ForegroundColor Yellow
    Write-Host ""

    # Read devRoot from config.json (same as count-lines.py does)
    # meraki-api is a separate project at the same level as powershell-console
    if ($script:Config.paths.devRoot) {
        $devRoot = $script:Config.paths.devRoot
    } else {
        # Fallback to parent directory if devRoot not configured
        $devRoot = Split-Path $PSScriptRoot -Parent
    }
    $merakiPath = Join-Path $devRoot "meraki-api"

    if (Test-Path $merakiPath) {
        try {
            Push-Location $merakiPath

            # Check if Python is available
            $pythonCmd = Get-Command python -ErrorAction SilentlyContinue
            if (-not $pythonCmd) {
                Write-Host "Python not found in PATH. Please ensure Python is installed." -ForegroundColor Red
                Invoke-StandardPause
                return
            }

            # Check if backup.py exists
            if (-not (Test-Path "backup.py")) {
                Write-Host "backup.py not found in meraki-api directory." -ForegroundColor Red
                Invoke-StandardPause
                return
            }

            # Check if .env file exists
            if (-not (Test-Path ".env")) {
                Write-Host "Warning: .env file not found. Make sure MERAKI_API_KEY is set in environment." -ForegroundColor Yellow
            }

            Write-Host "Executing: python backup.py -i" -ForegroundColor Cyan
            Write-Host ""

            # Run the backup script in interactive mode
            # -i flag allows user to select specific orgs/networks instead of backing up everything
            python backup.py -i

            Write-Host ""
            Write-Host "Meraki backup completed." -ForegroundColor Green
        }
        catch {
            Write-Host "Error running Meraki backup: $($_.Exception.Message)" -ForegroundColor Red
        }
        finally {
            Pop-Location
        }
    }
    else {
        Write-Host "Meraki API directory not found at: $merakiPath" -ForegroundColor Red
        Write-Host "Please ensure the meraki-api folder exists in the dev directory (same level as powershell-console)." -ForegroundColor Yellow
    }

    Invoke-StandardPause
}

function Start-ExcelTools {
    $excelToolsScript = Join-Path $PSScriptRoot "modules\excel-tools\excel-tools.py"
    $excelToolsDir    = Join-Path $PSScriptRoot "modules\excel-tools"

    # Check if Python is available
    $pythonCmd = Get-Command python -ErrorAction SilentlyContinue
    if (-not $pythonCmd) {
        Write-Host "`nPython not found in PATH. Please ensure Python is installed." -ForegroundColor Red
        Invoke-StandardPause
        return
    }

    # Check if excel-tools.py exists
    if (-not (Test-Path $excelToolsScript)) {
        Write-Host "`nexcel-tools.py not found at: $excelToolsScript" -ForegroundColor Red
        Invoke-StandardPause
        return
    }

    # Run from the module directory so excel-tools.json is found by relative path
    Push-Location $excelToolsDir
    try {
        python $excelToolsScript
    }
    finally {
        Pop-Location
    }

    Invoke-StandardPause
}

function Start-CodeCount {
    # Use $PSScriptRoot to get the actual script directory
    $countScriptPath = Join-Path $PSScriptRoot "modules\line-counter\count-lines.py"
    $configPath = Join-Path $PSScriptRoot "config.json"

    # Check if Python is available
    $pythonCmd = Get-Command python -ErrorAction SilentlyContinue
    if (-not $pythonCmd) {
        Write-Host "`nPython not found in PATH. Please ensure Python is installed." -ForegroundColor Red
        Invoke-StandardPause
        return  # This is a hard error, exit to main menu
    }

    # Check if count-lines.py exists
    if (-not (Test-Path $countScriptPath)) {
        Write-Host "`ncount-lines.py not found at: $countScriptPath" -ForegroundColor Red
        Invoke-StandardPause
        return  # This is a hard error, exit to main menu
    }

    # Initialize navigation state
    # Read devRoot from config.json (same as count-lines.py does)
    if ($script:Config.paths.devRoot) {
        $devRoot = $script:Config.paths.devRoot
    } else {
        # Fallback to parent directory if devRoot not configured
        Write-Host "`nWarning: paths.devRoot not found in config.json, using parent directory" -ForegroundColor Yellow
        $devRoot = Split-Path $PSScriptRoot -Parent
    }
    $currentPath = $devRoot
    $pathStack = @()
    $selections = @{}  # Track selections by full path
    $done = $false

    while (-not $done) {
        # Build menu for current directory
        $menuOptions = @()

        # Add "All Projects" at root level only
        if ($currentPath -eq $devRoot) {
            $menuOptions += [PSCustomObject]@{
                Name = "All Projects"
                Path = $null
                Type = "Special"
            }
        }

        # Add parent directory option if not at root
        if ($currentPath -ne $devRoot) {
            $menuOptions += [PSCustomObject]@{
                Name = ".. (Parent Directory)"
                Path = Split-Path $currentPath -Parent
                Type = "Parent"
            }
        }

        # Add subdirectories
        Get-ChildItem $currentPath -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike ".*" } | Sort-Object Name | ForEach-Object {
            $menuOptions += [PSCustomObject]@{
                Name = "📁 $($_.Name)"
                Path = $_.FullName
                Type = "Directory"
            }
        }

        # Add files (excluding common binary/excluded types that shouldn't be counted)
        $excludedExtensions = @('.vhdx', '.avhdx', '.vsix', '.zip', '.csv', '.log', '.exe', '.dll', '.bin', '.iso')
        Get-ChildItem $currentPath -File -ErrorAction SilentlyContinue | Where-Object {
            $_.Name -notlike ".*" -and $excludedExtensions -notcontains $_.Extension.ToLower()
        } | Sort-Object Name | ForEach-Object {
            $menuOptions += [PSCustomObject]@{
                Name = "📄 $($_.Name)"
                Path = $_.FullName
                Type = "File"
            }
        }

        if ($menuOptions.Count -eq 0) {
            Invoke-StandardPause -Message "Empty directory. Press Enter to go back..."
            if ($pathStack.Count -gt 0) {
                $currentPath = $pathStack[-1]
                $pathStack = $pathStack[0..($pathStack.Count - 2)]
            }
            continue
        }

        # Initialize selections for new items
        $selectedIndexes = New-Object bool[] $menuOptions.Count
        for ($i = 0; $i -lt $menuOptions.Count; $i++) {
            if ($menuOptions[$i].Path -and $selections.ContainsKey($menuOptions[$i].Path)) {
                $selectedIndexes[$i] = $selections[$menuOptions[$i].Path]
            }
        }

        $currentIndex = 0

        # Menu loop
        $menuDone = $false
        while (-not $menuDone) {
            Clear-Host
            Write-Host "╔════════════════════════════════════════════╗" -ForegroundColor Cyan
            Write-Host "║  CODE LINE COUNTER                         ║" -ForegroundColor Cyan
            Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

            # Show current path
            $relativePath = $currentPath.Replace($devRoot, "~")
            if ($relativePath -eq "") { $relativePath = "~" }
            Write-Host "Current: $relativePath" -ForegroundColor Yellow
            Write-Host ""

            Write-Host "↑↓ navigate | → enter dir | ← parent | Space select | Enter count | A all | N none | Q cancel`n" -ForegroundColor Gray

            for ($i = 0; $i -lt $menuOptions.Count; $i++) {
                $option = $menuOptions[$i]
                $checkbox = if ($selectedIndexes[$i]) { "[x]" } else { "[ ]" }
                $arrow = if ($i -eq $currentIndex) { ">" } else { " " }
                $color = if ($i -eq $currentIndex) { "Green" } else { "White" }

                # Don't show checkbox for parent directory
                if ($option.Type -eq "Parent") {
                    Write-Host "$arrow     $($option.Name)" -ForegroundColor $color
                } else {
                    Write-Host "$arrow $checkbox $($option.Name)" -ForegroundColor $color
                }
            }

            $key = [Console]::ReadKey($true)

            switch ($key.Key) {
                'UpArrow' {
                    $currentIndex = ($currentIndex - 1 + $menuOptions.Count) % $menuOptions.Count
                }
                'DownArrow' {
                    $currentIndex = ($currentIndex + 1) % $menuOptions.Count
                }
                'RightArrow' {
                    # Navigate into directory
                    if ($menuOptions[$currentIndex].Type -eq "Directory") {
                        $pathStack += $currentPath
                        $currentPath = $menuOptions[$currentIndex].Path
                        $menuDone = $true
                    }
                }
                'LeftArrow' {
                    # Navigate to parent
                    if ($currentPath -ne $devRoot) {
                        if ($pathStack.Count -gt 0) {
                            $currentPath = $pathStack[-1]
                            $pathStack = $pathStack[0..($pathStack.Count - 2)]
                        } else {
                            $currentPath = $devRoot
                        }
                        $menuDone = $true
                    }
                }
                'Spacebar' {
                    # Toggle selection (except for parent directory)
                    if ($menuOptions[$currentIndex].Type -ne "Parent") {
                        $selectedIndexes[$currentIndex] = -not $selectedIndexes[$currentIndex]
                        if ($menuOptions[$currentIndex].Path) {
                            $selections[$menuOptions[$currentIndex].Path] = $selectedIndexes[$currentIndex]
                        }
                    } else {
                        # Parent directory navigation
                        if ($pathStack.Count -gt 0) {
                            $currentPath = $pathStack[-1]
                            $pathStack = $pathStack[0..($pathStack.Count - 2)]
                        } else {
                            $currentPath = Split-Path $currentPath -Parent
                        }
                        $menuDone = $true
                    }
                }
                'A' {
                    for ($i = 0; $i -lt $selectedIndexes.Count; $i++) {
                        if ($menuOptions[$i].Type -ne "Parent") {
                            $selectedIndexes[$i] = $true
                            if ($menuOptions[$i].Path) {
                                $selections[$menuOptions[$i].Path] = $true
                            }
                        }
                    }
                }
                'N' {
                    for ($i = 0; $i -lt $selectedIndexes.Count; $i++) {
                        if ($menuOptions[$i].Type -ne "Parent") {
                            $selectedIndexes[$i] = $false
                            if ($menuOptions[$i].Path) {
                                $selections[$menuOptions[$i].Path] = $false
                            }
                        }
                    }
                }
                'Enter' {
                    $done = $true
                    $menuDone = $true
                }
                'Q' {
                    Write-Host "`nCancelled." -ForegroundColor Yellow
                    return  # User cancelled, exit to main menu
                }
            }
        }
    }

    # Get all selected items
    $selectedItems = @()
    foreach ($path in $selections.Keys) {
        if ($selections[$path]) {
            $selectedItems += $path
        }
    }

    # Check for "All Projects"
    $countAll = $false
    for ($i = 0; $i -lt $menuOptions.Count; $i++) {
        if ($selectedIndexes[$i] -and $menuOptions[$i].Name -eq "All Projects") {
            $countAll = $true
            break
        }
    }

    if ($selectedItems.Count -eq 0 -and -not $countAll) {
        Write-Host "`nNo items selected." -ForegroundColor Yellow
        Invoke-StandardPause
        Start-CodeCount
        return
    }

    Clear-Host
    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  CODE LINE COUNTER - RESULTS               ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

    # Count all projects if selected
    if ($countAll) {
        Write-Host "Counting: All Projects" -ForegroundColor Yellow
        Write-Host "Executing: python $countScriptPath --config `"$configPath`" `"$devRoot`"" -ForegroundColor Gray
        Write-Host ""
        python $countScriptPath --config "$configPath" "$devRoot"
        Write-Host ""

        # If there are also individual items selected, pause before showing them
        if ($selectedItems.Count -gt 0) {
            Invoke-StandardPause -Message "Press Enter to view individual project counts..."
        }
    }

    # Count each selected item with pagination
    $itemCount = $selectedItems.Count
    $currentItem = 0
    foreach ($itemPath in $selectedItems) {
        $currentItem++
        $relativePath = $itemPath.Replace($devRoot + "\", "")

        Write-Host "───────────────────────────────────────────────" -ForegroundColor DarkGray
        Write-Host "Project $currentItem of $itemCount" -ForegroundColor Gray
        Write-Host "───────────────────────────────────────────────" -ForegroundColor DarkGray
        Write-Host ""

        Write-Host "Counting: $relativePath" -ForegroundColor Yellow
        Write-Host "Executing: python $countScriptPath --config `"$configPath`" `"$itemPath`"" -ForegroundColor Gray
        Write-Host ""
        python $countScriptPath --config "$configPath" "$itemPath"
        Write-Host ""

        # Pause between items (but not after the last one)
        if ($currentItem -lt $itemCount) {
            $continue = Invoke-StandardPause -Message "Press Enter to continue (or Q/Esc to quit viewing more)..."
            if (-not $continue) {
                Write-Host "`nSkipping remaining projects..." -ForegroundColor Yellow
                break
            }
        }
    }

    Invoke-StandardPause
    Start-CodeCount
}

# Helper function to get OneDrive executable path
function Get-OneDrivePath {
    # Try multiple possible OneDrive locations
    $possiblePaths = @(
        "$env:LOCALAPPDATA\Microsoft\OneDrive\OneDrive.exe",           # Personal install
        "${env:ProgramFiles}\Microsoft OneDrive\OneDrive.exe",          # System-wide install
        "${env:ProgramFiles(x86)}\Microsoft OneDrive\OneDrive.exe"      # 32-bit install on 64-bit system
    )

    foreach ($path in $possiblePaths) {
        if (Test-Path $path) {
            return $path
        }
    }
    return $null
}

# Helper function to pause OneDrive sync
function Suspend-OneDriveSync {
    <#
    .SYNOPSIS
    Shuts down OneDrive temporarily to pause sync

    .DESCRIPTION
    Uses OneDrive.exe /shutdown to stop OneDrive completely.
    Returns $true if successful, $false otherwise.

    .EXAMPLE
    if (Suspend-OneDriveSync) {
        # Do work that benefits from paused sync
        Resume-OneDriveSync
    }
    #>

    try {
        $oneDrivePath = Get-OneDrivePath

        if (-not $oneDrivePath) {
            Write-Host "  ⚠️  OneDrive not found in any standard location" -ForegroundColor Yellow
            return $false
        }

        # Shutdown OneDrive completely
        & $oneDrivePath /shutdown
        Start-Sleep -Milliseconds 500  # Brief pause to let it shut down

        Write-Host "  ⏸️  OneDrive sync paused" -ForegroundColor Cyan
        return $true
    }
    catch {
        Write-Host "  ⚠️  Error pausing OneDrive: $($_.Exception.Message)" -ForegroundColor Yellow
        return $false
    }
}

# Helper function to resume OneDrive sync
function Resume-OneDriveSync {
    <#
    .SYNOPSIS
    Resumes OneDrive sync after being shut down

    .DESCRIPTION
    Starts OneDrive.exe with /background flag to resume sync.
    Returns $true if successful, $false otherwise.

    .EXAMPLE
    Resume-OneDriveSync
    #>

    try {
        $oneDrivePath = Get-OneDrivePath

        if (-not $oneDrivePath) {
            Write-Host "  ⚠️  OneDrive not found in any standard location" -ForegroundColor Yellow
            return $false
        }

        # Start OneDrive in background mode without elevation
        # Use runas /trustlevel:0x20000 to launch without inheriting admin privileges
        # This avoids the "OneDrive can't be run using full administrator rights" error
        Start-Process "runas.exe" -ArgumentList "/trustlevel:0x20000 `"$oneDrivePath /background`"" -WindowStyle Hidden

        Write-Host "  ▶️  OneDrive sync resumed" -ForegroundColor Green
        return $true
    }
    catch {
        Write-Host "  ⚠️  Error resuming OneDrive: $($_.Exception.Message)" -ForegroundColor Yellow
        return $false
    }
}

# Helper function to get backup script path
function Get-BackupScriptPath {
    # Use $PSScriptRoot to get the actual script directory (handles project renames automatically)
    $backupScriptPath = Join-Path $PSScriptRoot "modules\backup-dev\backup-dev.ps1"

    if (-not (Test-Path $backupScriptPath)) {
        Write-Host "backup-dev.ps1 not found at: $backupScriptPath" -ForegroundColor Red
    Invoke-StandardPause
        return $null
    }

    return $backupScriptPath
}

# Helper function to execute backup with parameters
function Get-LastBackupTimestamp {
    # Read from backup-history.log which maintains history of last 10 backups (newest first)
    $backupHistoryPath = Join-Path $PSScriptRoot "modules\backup-dev\backup-history.log"
    if (Test-Path $backupHistoryPath) {
        try {
            # Read the file and find the most recent FULL backup timestamp
            # Format: === Backup: 2025-12-23 12:44:34 | Mode: FULL ===
            # Note: File is ordered newest first, so we want the FIRST match
            $content = Get-Content $backupHistoryPath -Raw

            # Find all FULL backup timestamps (newest first in file)
            $timestamps = [regex]::Matches($content, '=== Backup: (.+?) \| Mode: FULL ===')

            if ($timestamps.Count -gt 0) {
                # Get the most recent FULL backup timestamp (first match, since newest is at top)
                $lastTimestamp = $timestamps[0].Groups[1].Value
                return [DateTime]::Parse($lastTimestamp)
            }
        }
        catch {
            return $null
        }
    }
    return $null
}

function Invoke-BackupScript {
    param(
        [string[]]$Arguments = @(),
        [string]$Description = "backup"
    )

    $backupScriptPath = Get-BackupScriptPath
    if (-not $backupScriptPath) { return }

    Write-Host ""
    if ($Arguments.Count -gt 0) {
        Write-Host "Executing: $backupScriptPath $($Arguments -join ' ')" -ForegroundColor Gray
    } else {
        Write-Host "Executing: $backupScriptPath" -ForegroundColor Gray
    }
    Write-Host ""

    try {
        if ($Arguments.Count -gt 0) {
            & $backupScriptPath @Arguments
        } else {
            & $backupScriptPath
        }
        $exitCode = $LASTEXITCODE
        Write-Host ""
        switch ($exitCode) {
            0 { Write-Host "✅ $Description completed successfully!" -ForegroundColor Green }
            2 {
                Write-Host "⚠️ $Description finished with problems (exit $exitCode)." -ForegroundColor Red
                Write-Host "   See modules\backup-dev\backup-dev.log and backup-history.log." -ForegroundColor Gray
            }
            default {
                Write-Host "❌ $Description failed (exit $exitCode)." -ForegroundColor Red
            }
        }
    }
    catch {
        Write-Host ""
        Write-Host "❌ Error during $Description : $($_.Exception.Message)" -ForegroundColor Red
    }

    Write-Host ""
    Invoke-StandardPause
}

function Start-CodeCountBrowser {
    # Renamed from Start-CodeCount - this is the interactive file browser
    Start-CodeCount
}

function Show-EditConfigsMenu {
    # Define edit configs submenu
    $defaultMenu = @(
        (New-MenuAction "PowerShell Profile" {
            Open-ConfigInEditor -Path $script:Config.paths.profilePath
            Invoke-StandardPause
        }),
        (New-MenuAction "Okta YAML" {
            Open-ConfigInEditor -Path $script:Config.paths.oktaYamlPath
            Invoke-StandardPause
        }),
        (New-MenuAction "VS Code Settings" {
            # VS Code settings path (Scoop installation) — still edit that file, but in Cursor
            $vscodeSettingsPath = "C:\AppInstall\scoop\persist\vscode\data\user-data\User\settings.json"
            if (Test-Path $vscodeSettingsPath) {
                Open-ConfigInEditor -Path $vscodeSettingsPath
            } else {
                Write-Host "VS Code settings not found at: $vscodeSettingsPath" -ForegroundColor Yellow
            }
            Invoke-StandardPause
        })
    )

    # Load menu from config (or use default if not customized)
    $editConfigsMenuItems = Get-MenuFromConfig -MenuTitle "Edit Configs" -DefaultMenuItems $defaultMenu

    do {
        $choice = Show-ArrowMenu -MenuItems $editConfigsMenuItems -Title "Edit Configs"

        if ($choice -eq -1) {
            Write-Host "Returning to Main Menu..." -ForegroundColor Cyan
            return
        }

        # Execute the selected action
        $selectedAction = $editConfigsMenuItems[$choice]
        & $selectedAction.Action
    } while ($true)
}

function Show-CodeCountMenu {
    # Define code count submenu
    $defaultMenu = @(
        (New-MenuAction "Count Lines (Browser)" {
            Start-CodeCountBrowser
        }),
        (New-MenuAction "Manage Exclusions" {
            Edit-LineCounterExclusions
        })
    )

    # Load menu from config (or use default if not customized)
    $codeCountMenuItems = Get-MenuFromConfig -MenuTitle "Code Count" -DefaultMenuItems $defaultMenu

    do {
        $choice = Show-ArrowMenu -MenuItems $codeCountMenuItems -Title "Code Count"

        if ($choice -eq -1) {
            Write-Host "Returning to Main Menu..." -ForegroundColor Cyan
            return
        }

        # Execute the selected action
        $selectedAction = $codeCountMenuItems[$choice]
        & $selectedAction.Action
    } while ($true)
}


function Start-BackupDryRun {
    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  BACKUP - DRY RUN                          ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

    Write-Host "Lists what the allowlist would copy or delete. Nothing is written." -ForegroundColor Yellow
    Write-Host ""

    Invoke-BackupScript -Arguments @("--dry-run") -Description "Dry run"
}

function Start-RestorePreview {
    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  RESTORE - PREVIEW (WhatIf)                ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

    $restoreScript = Join-Path $PSScriptRoot "modules\backup-dev\restore-dev.ps1"
    if (-not (Test-Path $restoreScript)) {
        Write-Host "restore-dev.ps1 not found at: $restoreScript" -ForegroundColor Red
        Invoke-StandardPause
        return
    }

    # Backup destination may be absolute or relative to the user profile
    $dest = [string]$script:Config.paths.backupDestination
    if (-not [System.IO.Path]::IsPathRooted($dest)) { $dest = Join-Path $env:USERPROFILE $dest }

    Write-Host "Shows every restore step against the current backup. Nothing is changed." -ForegroundColor Yellow
    Write-Host "  Backup: $dest" -ForegroundColor Gray
    Write-Host ""

    try {
        & $restoreScript -BackupPath $dest -DevRoot $script:Config.paths.devRoot -WhatIf
    }
    catch {
        Write-Host "❌ Restore preview failed: $($_.Exception.Message)" -ForegroundColor Red
    }
    Write-Host ""
    Invoke-StandardPause
}

function Start-BackupCountMode {
    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  BACKUP - COUNT MODE                       ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

    Write-Host "Shows the inventory of everything the allowlist covers, then exits." -ForegroundColor Yellow
    Write-Host ""

    Invoke-BackupScript -Arguments @("--count") -Description "Count"
}

function Start-BackupDevEnvironment {
    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  BACKUP - FULL BACKUP                      ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

    $backupScriptPath = Get-BackupScriptPath
    if (-not $backupScriptPath) { return }

    Write-Host "This mirrors the allowlisted paths (backup-includes.txt) to the backup destination," -ForegroundColor Yellow
    Write-Host "refreshes the package manifests, and makes a weekly zip when one is due." -ForegroundColor Yellow
    Write-Host "Folders are mirrored: deletions in the source are removed from the mirror." -ForegroundColor Gray
    Write-Host ""

    $confirm = Read-Host "Continue with full backup? (Y/n)"

    if ($confirm.ToLower() -eq "n") {
        Write-Host "Backup cancelled." -ForegroundColor Yellow
    Invoke-StandardPause
        return
    }

    Invoke-BackupScript -Description "Full backup"
}

function Open-BackupDetailedLog {
    $backupScriptPath = Get-BackupScriptPath
    if (-not $backupScriptPath) { return }

    $scriptDir = Split-Path -Parent $backupScriptPath
    $detailedLog = Join-Path $scriptDir "backup-dev.log"

    if (Test-Path $detailedLog) {
        Open-ConfigInEditor -Path $detailedLog
    } else {
        Write-Host "No detailed log found at: $detailedLog" -ForegroundColor Yellow
    }
    Invoke-StandardPause
}

function Open-BackupHistoryLog {
    $backupScriptPath = Get-BackupScriptPath
    if (-not $backupScriptPath) { return }

    $scriptDir = Split-Path -Parent $backupScriptPath
    $historyLog = Join-Path $scriptDir "backup-history.log"

    if (Test-Path $historyLog) {
        Open-ConfigInEditor -Path $historyLog
    } else {
        Write-Host "No history log found at: $historyLog" -ForegroundColor Yellow
    }
    Invoke-StandardPause
}

function Get-ExecAdminRepoRoot {
    if ($script:Config.paths.devRoot) {
        $devRoot = $script:Config.paths.devRoot
    }
    else {
        $devRoot = Split-Path $PSScriptRoot -Parent
    }
    return Join-Path $devRoot 'exec-admin'
}

function Invoke-ExecAdminPwshScript {
    param(
        [Parameter(Mandatory)]
        [string]$RelativeScriptPath,
        [string[]]$ScriptArguments = @(),
        [string]$Description = 'exec-admin script'
    )

    $repo = Get-ExecAdminRepoRoot
    $scriptPath = Join-Path $repo $RelativeScriptPath
    if (-not (Test-Path -LiteralPath $scriptPath)) {
        Write-Host "Script not found: $scriptPath" -ForegroundColor Red
        Invoke-StandardPause
        return
    }

    $pwshPath = (Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
    if (-not $pwshPath) {
        Write-Host 'pwsh (PowerShell 7) is required for exec-admin.' -ForegroundColor Red
        Invoke-StandardPause
        return
    }

    $argList = @('-NoProfile', '-File', $scriptPath) + $ScriptArguments
    Write-Host "Running: pwsh $($argList -join ' ')" -ForegroundColor DarkGray
    Write-Host ''
    Push-Location $repo
    try {
        & $pwshPath @argList
    }
    finally {
        Pop-Location
    }
    Write-Host ''
    Invoke-StandardPause
}

function Start-ExecAdminImportManualPastes {
    Invoke-ExecAdminPwshScript -RelativeScriptPath 'scripts\Import-ManualMeetingPastes.ps1' -Description 'Import manual meeting transcripts'
}

function Start-ExecAdminListManualPaste {
    Invoke-ExecAdminPwshScript -RelativeScriptPath 'scripts\List-TranscriptManualPasteNeeded.ps1' -ScriptArguments @('-Interactive') -Description 'List manual transcript follow-ups (interactive dismiss)'
}

function Start-ExecAdminOpenPasteFolder {
    $repo = Get-ExecAdminRepoRoot
    if (-not (Test-Path -LiteralPath $repo)) {
        Write-Host "exec-admin repo not found: $repo" -ForegroundColor Red
        Invoke-StandardPause
        return
    }
    $pasteDir = Join-Path $repo 'raw\meetings\_paste'
    New-Item -ItemType Directory -Force -Path $pasteDir | Out-Null
    Start-Process -FilePath 'explorer.exe' -ArgumentList $pasteDir
    Write-Host "Opened: $pasteDir" -ForegroundColor Green
    Invoke-StandardPause
}

function Start-ExecAdminDismissManualPaste {
    Write-Host 'Dismiss a manual-paste probe (no Teams transcript, or captured elsewhere).' -ForegroundColor Cyan
    $eventId = Read-Host 'EventId (from list output)'
    if ([string]::IsNullOrWhiteSpace($eventId)) {
        Write-Host 'Cancelled.' -ForegroundColor Yellow
        Invoke-StandardPause
        return
    }
    $occurrence = Read-Host 'OccurrenceUtc (optional, e.g. 2026-11-18T13:00:00Z)'
    Write-Host 'Reason: 1=no-transcription  2=captured-elsewhere  3=not-actionable'
    $reasonPick = Read-Host 'Pick (default 1)'
    $reason = switch ($reasonPick) {
        '2' { 'captured-elsewhere' }
        '3' { 'not-actionable' }
        default { 'no-transcription' }
    }
    $note = Read-Host 'Note (optional)'
    $args = @('-EventId', $eventId.Trim(), '-Reason', $reason)
    if (-not [string]::IsNullOrWhiteSpace($occurrence)) { $args += @('-OccurrenceUtc', $occurrence.Trim()) }
    if (-not [string]::IsNullOrWhiteSpace($note)) { $args += @('-Note', $note.Trim()) }
    Invoke-ExecAdminPwshScript -RelativeScriptPath 'scripts\Dismiss-TranscriptManualPaste.ps1' -ScriptArguments $args -Description 'Dismiss manual-paste probe'
}

function Start-ExecAdminCapture {
    [CmdletBinding()]
    param(
        [switch]$DryRun,
        [switch]$TeamsRediscover,
        [switch]$SkipFireflies,
        [switch]$ContinueOnError,
        [switch]$InvokeClaude,
        [switch]$ClaudeTeams,
        [switch]$ClaudeTranscripts,
        [switch]$LoopTeamsCapture,
        [switch]$LoopTranscriptCapture
    )

    $repo = Get-ExecAdminRepoRoot
    $captureScript = Join-Path $repo 'Invoke-ExecAdminDailyCapture.ps1'

    if (-not (Test-Path -LiteralPath $captureScript)) {
        Write-Host "exec-admin capture script not found: $captureScript" -ForegroundColor Red
        Write-Host "Expected repo at: $repo" -ForegroundColor Yellow
        Invoke-StandardPause
        return
    }

    $pwshPath = (Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
    if (-not $pwshPath) {
        Write-Host 'pwsh (PowerShell 7) is required for exec-admin capture.' -ForegroundColor Red
        Invoke-StandardPause
        return
    }

    $argList = @('-NoProfile', '-File', $captureScript, '-Root', $repo)
    if ($DryRun) { $argList += '-DryRun' }
    if ($TeamsRediscover) { $argList += '-TeamsRediscover' }
    if ($SkipFireflies) { $argList += '-SkipFireflies' }
    if ($ContinueOnError) { $argList += '-ContinueOnError' }
    if ($InvokeClaude) { $argList += '-InvokeClaude' }
    if ($ClaudeTeams) { $argList += '-ClaudeTeams' }
    if ($ClaudeTranscripts) { $argList += '-ClaudeTranscripts' }
    if ($LoopTeamsCapture) { $argList += '-LoopTeamsCapture' }
    if ($LoopTranscriptCapture) { $argList += '-LoopTranscriptCapture' }

    Write-Host 'exec-admin — terminal capture (see repo Invoke-ExecAdminDailyCapture.ps1)' -ForegroundColor Cyan
    Write-Host "Running: pwsh $($argList -join ' ')" -ForegroundColor DarkGray
    Write-Host ''

    Push-Location $repo
    try {
        & $pwshPath @argList
    }
    finally {
        Pop-Location
    }

    Invoke-StandardPause
}

function Get-ExecAdminSubmenuTitle {
    param(
        [string]$PreferredTitle,
        [string]$LegacyTitle
    )
    if ($script:Config.PSObject.Properties['menus'] -and
        $script:Config.menus.PSObject.Properties[$PreferredTitle]) {
        return $PreferredTitle
    }
    if ($script:Config.PSObject.Properties['menus'] -and
        $script:Config.menus.PSObject.Properties[$LegacyTitle]) {
        return $LegacyTitle
    }
    return $PreferredTitle
}

function Show-ExecAdminTranscriptsMenu {
    $defaultMenu = @(
        (New-MenuAction 'List manual paste follow-ups' {
            Start-ExecAdminListManualPaste
        }),
        (New-MenuAction 'Import pasted transcripts' {
            Start-ExecAdminImportManualPastes
        }),
        (New-MenuAction 'Open paste folder (_paste)' {
            Start-ExecAdminOpenPasteFolder
        }),
        (New-MenuAction 'Dismiss manual-paste probe…' {
            Start-ExecAdminDismissManualPaste
        })
    )

    $menuItems = Get-MenuFromConfig -MenuTitle 'Exec Admin Transcripts' -DefaultMenuItems $defaultMenu

    do {
        $choice = Show-ArrowMenu -MenuItems $menuItems -Title 'Exec Admin — Transcripts'

        if ($choice -eq -1) {
            return
        }

        $selectedAction = $menuItems[$choice]
        & $selectedAction.Action
    } while ($true)
}

function Show-ExecAdminTroubleshootingMenu {
    $defaultMenu = @(
        (New-MenuAction 'Capture only (no Claude)' {
            Start-ExecAdminCapture
        }),
        (New-MenuAction 'Weekly capture (+ Teams catalog rediscover)' {
            Start-ExecAdminCapture -TeamsRediscover
        }),
        (New-MenuAction 'Weekly full pipeline (+ rediscover + Claude)' {
            Start-ExecAdminCapture -TeamsRediscover -InvokeClaude
        }),
        (New-MenuAction 'Claude Teams only (Prompt G)' {
            Start-ExecAdminCapture -ClaudeTeams
        }),
        (New-MenuAction 'Claude transcripts only' {
            Start-ExecAdminCapture -ClaudeTranscripts
        }),
        (New-MenuAction 'Daily capture (skip Fireflies)' {
            Start-ExecAdminCapture -SkipFireflies
        }),
        (New-MenuAction 'Pipeline health only (dry run)' {
            Start-ExecAdminCapture -DryRun
        })
    )

    $menuTitle = Get-ExecAdminSubmenuTitle -PreferredTitle 'Exec Admin Troubleshooting' -LegacyTitle 'Exec Admin More'
    $menuItems = Get-MenuFromConfig -MenuTitle $menuTitle -DefaultMenuItems $defaultMenu

    do {
        $choice = Show-ArrowMenu -MenuItems $menuItems -Title 'Exec Admin — Troubleshooting'

        if ($choice -eq -1) {
            return
        }

        $selectedAction = $menuItems[$choice]
        & $selectedAction.Action
    } while ($true)
}

function Show-ExecAdminMoreMenu {
    Show-ExecAdminTroubleshootingMenu
}

function Show-ExecAdminMenu {
    $defaultMenu = @(
        (New-MenuAction 'Run full daily pipeline (capture + Claude)' {
            Start-ExecAdminCapture -InvokeClaude -LoopTeamsCapture -LoopTranscriptCapture
        }),
        (New-MenuAction 'Import manual transcripts' {
            Start-ExecAdminImportManualPastes
        }),
        (New-MenuAction 'Transcripts…' {
            Show-ExecAdminTranscriptsMenu
        }),
        (New-MenuAction 'Troubleshooting…' {
            Show-ExecAdminTroubleshootingMenu
        })
    )

    $menuItems = Get-MenuFromConfig -MenuTitle 'Exec Admin' -DefaultMenuItems $defaultMenu

    do {
        $choice = Show-ArrowMenu -MenuItems $menuItems -Title 'Exec Admin'

        if ($choice -eq -1) {
            Write-Host 'Returning to Main Menu...' -ForegroundColor Cyan
            return
        }

        $selectedAction = $menuItems[$choice]
        & $selectedAction.Action
    } while ($true)
}

function Show-BackupDevMenu {
    # Define backup submenu
    $defaultMenu = @(
        (New-MenuAction "Dry Run (Simulate Backup)" {
            Start-BackupDryRun
        }),
        (New-MenuAction "Count Mode (Quantify Source)" {
            Start-BackupCountMode
        }),
        (New-MenuAction "Full Backup" {
            Start-BackupDevEnvironment
        }),
        (New-MenuAction "Refresh Package Manifests Only" {
            Invoke-BackupScript -Arguments @("--manifests-only") -Description "Package manifest refresh"
        }),
        (New-MenuAction "Restore Preview (WhatIf)" {
            Start-RestorePreview
        }),
        (New-MenuAction "View Detailed Log" {
            Open-BackupDetailedLog
        }),
        (New-MenuAction "View Backup History" {
            Open-BackupHistoryLog
        })
    )

    # Load menu from config (or use default if not customized)
    $backupMenuItems = Get-MenuFromConfig -MenuTitle "Backup Dev Environment" -DefaultMenuItems $defaultMenu

    do {
        # Get last backup timestamp for header
        $lastBackup = Get-LastBackupTimestamp
        $headerLines = @()
        if ($lastBackup) {
            $timeAgo = (Get-Date) - $lastBackup
            if ($timeAgo.Days -gt 0) {
                $timeAgoStr = "$($timeAgo.Days) day(s) ago"
            } elseif ($timeAgo.Hours -gt 0) {
                $timeAgoStr = "$($timeAgo.Hours) hour(s) ago"
            } else {
                $timeAgoStr = "$($timeAgo.Minutes) minute(s) ago"
            }
            $headerLines = @(
                "Last full backup: $($lastBackup.ToString('yyyy-MM-dd HH:mm:ss')) ($timeAgoStr)"
            )
        } else {
            $headerLines = @("Last full backup: Never")
        }

        $choice = Show-ArrowMenu -MenuItems $backupMenuItems -Title "Backup Dev Environment" -HeaderLines $headerLines

        if ($choice -eq -1) {
            Write-Host "Returning to Main Menu..." -ForegroundColor Cyan
            return
        }

        # Execute the selected action
        $selectedAction = $backupMenuItems[$choice]
        & $selectedAction.Action

    } while ($true)
}

function Show-MainMenu {
    # Initialize default connection settings
    $global:awsInstance = $script:Config.defaultConnection.instance
    $global:remoteIP = $script:Config.defaultConnection.remoteIP
    $global:localPort = $script:Config.defaultConnection.localPort
    $global:remotePort = $script:Config.defaultConnection.remotePort

    # Define default menu
    $defaultMenu = @(
        (New-MenuAction "Ping Google" {
            Start-InteractivePing -Target "google.com"
    Invoke-StandardPause
        }),
        (New-MenuAction "IP Config" {
            Show-NetworkConfiguration
    Invoke-StandardPause
        }),
        (New-MenuAction "AWS Login" {
            Start-AwsWorkflow
        }),
        (New-MenuAction "Edit Configs" {
            Show-EditConfigsMenu
        }),
        (New-MenuAction "Whitelist Links Folder" {
            Invoke-Expression "icacls '$($script:Config.paths.linksPath)' /t /setintegritylevel m"
    Invoke-StandardPause
        }),
        (New-MenuAction "Excel Tools" {
            Start-ExcelTools
        }),
        (New-MenuAction "Code Count" {
            Show-CodeCountMenu
        }),
        (New-MenuAction "Backup Dev Environment" {
            Show-BackupDevMenu
        }),
        (New-MenuAction "Exec Admin" {
            Show-ExecAdminMenu
        }),
        (New-MenuAction "Package Manager" {
            Show-PackageManagerMenu
        })
    )

    # Load menu from config (or use default if not customized)
    $menuItems = Get-MenuFromConfig -MenuTitle "Main Menu" -DefaultMenuItems $defaultMenu

    do {
        $choice = Show-ArrowMenu -MenuItems $menuItems -Title "Main Menu"

        if ($choice -eq -1) {
            Write-Host "Exiting script. Goodbye!" -ForegroundColor Cyan
            Start-Sleep -Seconds 1
            Restore-ConsoleState
            break
        }

        # Execute the selected action
        $selectedAction = $menuItems[$choice]
        & $selectedAction.Action

    } while ($true)
}

function Start-AwsWorkflow {
    # Step 1: Choose AWS Account/Environment
    Show-AwsAccountMenu
}

function Invoke-OktaAwsCliCommand {
    param([string]$OktaCommand)

    # Prefer native invocation so $LASTEXITCODE reflects okta-aws-cli failures
    if ($OktaCommand -match '^okta-aws-cli\s+web(?:\s+--profile\s+(\S+))?(?:\s+--aws-session-duration\s+(\S+))?\s*$') {
        $cliArgs = @('web')
        if ($Matches[1]) {
            $cliArgs += '--profile', $Matches[1]
        }
        if ($Matches[2]) {
            $cliArgs += '--aws-session-duration', $Matches[2]
        }
        return & okta-aws-cli @cliArgs 2>&1
    }

    return Invoke-Expression "$OktaCommand 2>&1"
}

function Invoke-AwsAuthentication {
    param(
        [string]$Environment,
        [string]$Region,
        [string]$OktaCommand,
        [string]$ProfileName = $null
    )

    try {
        # Set AWS region for this session
        $env:AWS_DEFAULT_REGION = $Region

        Write-Host "Executing: $OktaCommand" -ForegroundColor Gray

        # Validate command is not empty
        if ([string]::IsNullOrWhiteSpace($OktaCommand)) {
            throw "Okta command is empty or null"
        }

        $oktaOutput = @(Invoke-OktaAwsCliCommand -OktaCommand $OktaCommand) | Out-String
        if (-not [string]::IsNullOrWhiteSpace($oktaOutput)) {
            Write-Host $oktaOutput.TrimEnd()
        }

        if ($LASTEXITCODE -ne 0) {
            throw "okta-aws-cli failed (exit code $LASTEXITCODE). Check SAML/Okta role assignment messages above."
        }

        if ($ProfileName -and $Environment -ne "manual") {
            $stsCheck = aws sts get-caller-identity --profile $ProfileName 2>&1 | Out-String
            if ($LASTEXITCODE -ne 0) {
                throw "Could not verify credentials for profile '$ProfileName'. $stsCheck"
            }
        }

        Write-Host "Authentication completed successfully!" -ForegroundColor Green
        Write-Host "Current AWS Region: $Region" -ForegroundColor Cyan

        # Store current environment context and AWS profile name
        $global:currentAwsEnvironment = $Environment
        $global:currentAwsRegion = $Region
        $global:currentAwsProfile = if ($ProfileName) { $ProfileName } else { $Environment }

        # okta-aws-cli --profile writes a named section, not [default]. CLI and
        # OpenTofu use [default] unless AWS_PROFILE is set, so copy the fresh keys.
        if ($global:currentAwsProfile -and $global:currentAwsProfile -ne "manual") {
            try {
                if (Get-Command Sync-AwsDefaultProfileFrom -ErrorAction SilentlyContinue) {
                    Sync-AwsDefaultProfileFrom -SourceProfile $global:currentAwsProfile | Out-Null
                }
                $env:AWS_PROFILE = $global:currentAwsProfile
            }
            catch {
                Write-Host "Warning: Could not sync [$($global:currentAwsProfile)] to [default]: $($_.Exception.Message)" -ForegroundColor Yellow
                Write-Host "Console commands will still use --profile. For CLI/OpenTofu run:" -ForegroundColor Yellow
                Write-Host "  `$env:AWS_PROFILE = '$($global:currentAwsProfile)'" -ForegroundColor Gray
            }
        }

        # For manual login, try to get account info
        if ($Environment -eq "manual") {
            try {
                $accountInfo = aws sts get-caller-identity --query "Account" --output text 2>$null
                if ($accountInfo) {
                    Write-Host "Connected to AWS Account: $accountInfo" -ForegroundColor Cyan
                }
            }
            catch {
                # Ignore if we can't get account info
            }
        }

        # Pause to allow user to see any authentication messages/errors
        Write-Host ""
        Write-Host "Continuing to Instance Management (press any key to continue immediately)..." -ForegroundColor Yellow
        Write-Host ""

        # Wait for 5 seconds with spinner and countdown
        $timeout = 5
        $spinnerChars = @('|', '/', '-', '\')
        $spinnerIndex = 0
        $timer = [Diagnostics.Stopwatch]::StartNew()

        while ($timer.Elapsed.TotalSeconds -lt $timeout) {
            if ([Console]::KeyAvailable) {
                $null = [Console]::ReadKey($true)
                break
            }

            # Calculate remaining time
            $remaining = [math]::Ceiling($timeout - $timer.Elapsed.TotalSeconds)

            # Display spinner and countdown
            $spinner = $spinnerChars[$spinnerIndex % 4]
            Write-Host "`r$spinner Continuing in $remaining seconds... " -NoNewline -ForegroundColor Cyan

            $spinnerIndex++
            Start-Sleep -Milliseconds 100
        }
        $timer.Stop()

        # Clear the countdown line
        Write-Host "`r                                        " -NoNewline
        Write-Host "`r" -NoNewline

        # Go directly to Instance Management (AWS Actions menu deprecated)
        Show-InstanceManagementMenu

        # After returning from Instance Management, return to account menu
        return
    }
    catch {
        Write-Host "Authentication failed: $($_.Exception.Message)" -ForegroundColor Red
    Invoke-StandardPause
        return
    }
}

function Select-AwsRole {
    param(
        [string]$Environment,
        [array]$AvailableRoles,
        [string]$PreferredRole
    )

    Write-Host ""
    Write-Host "Multiple roles available for $Environment" -ForegroundColor Yellow
    Write-Host ""

    # Create menu items for each role
    $roleMenuItems = @()
    foreach ($role in $AvailableRoles) {
        $displayText = if ($role -eq $PreferredRole) {
            "$role (Current Preference)"
        } else {
            $role
        }
        $roleMenuItems += New-MenuAction $displayText { $role }.GetNewClosure()
    }

    $choice = Show-ArrowMenu -MenuItems $roleMenuItems -Title "Select AWS Role"

    if ($choice -eq -1) {
        return $null
    }

    return $AvailableRoles[$choice]
}

function Set-PreferredRole {
    param(
        [string]$Environment,
        [string]$Role
    )

    # Store the selected role preference in config.json
    $configPath = Join-Path $PSScriptRoot "config.json"
    $config = Get-Content $configPath -Raw | ConvertFrom-Json

    if ($config.environments.$Environment.PSObject.Properties['preferredRole']) {
        $config.environments.$Environment.preferredRole = $Role
    } else {
        $config.environments.$Environment | Add-Member -NotePropertyName 'preferredRole' -NotePropertyValue $Role -Force
    }

    # Save back to config.json
    $config | ConvertTo-Json -Depth 10 | Set-Content $configPath -Encoding UTF8
}

function Get-AwsEnvironmentDefaultRegion {
    param([string]$Environment)

    if ($Environment -eq "manual") {
        if ($script:Config.aws.PSObject.Properties['defaultRegion'] -and $script:Config.aws.defaultRegion) {
            return $script:Config.aws.defaultRegion
        }
        return "us-east-1"
    }

    $envConfig = $script:Config.environments.$Environment
    if (-not $envConfig) {
        if ($script:Config.aws.PSObject.Properties['defaultRegion'] -and $script:Config.aws.defaultRegion) {
            return $script:Config.aws.defaultRegion
        }
        return "us-east-1"
    }

    if ($envConfig.PSObject.Properties['region'] -and $envConfig.region) {
        return $envConfig.region
    }

    if ($script:Config.aws.PSObject.Properties['defaultRegion'] -and $script:Config.aws.defaultRegion) {
        return $script:Config.aws.defaultRegion
    }

    return "us-east-1"
}

function Get-AwsRegionChoices {
    param([string]$Environment)

    $choices = [System.Collections.Generic.List[string]]::new()

    if ($Environment -eq "manual") {
        if ($script:Config.aws.PSObject.Properties['defaultRegion'] -and $script:Config.aws.defaultRegion) {
            [void]$choices.Add($script:Config.aws.defaultRegion)
        }
        if ($script:Config.aws.PSObject.Properties['commonRegions'] -and $script:Config.aws.commonRegions) {
            foreach ($r in @($script:Config.aws.commonRegions)) {
                if ($r -and $choices -notcontains $r) {
                    [void]$choices.Add($r)
                }
            }
        }
        if ($choices.Count -eq 0) {
            [void]$choices.Add("us-east-1")
        }
        return , @($choices)
    }

    $envConfig = $script:Config.environments.$Environment
    if (-not $envConfig) {
        return , @(Get-AwsEnvironmentDefaultRegion -Environment $Environment)
    }

    if ($envConfig.PSObject.Properties['regions'] -and $envConfig.regions) {
        foreach ($r in @($envConfig.regions)) {
            if ($r -and $choices -notcontains $r) {
                [void]$choices.Add($r)
            }
        }
    }

    $defaultRegion = Get-AwsEnvironmentDefaultRegion -Environment $Environment
    if ($defaultRegion -and $choices -notcontains $defaultRegion) {
        $choices.Insert(0, $defaultRegion)
    }

    if ($choices.Count -eq 0) {
        [void]$choices.Add($defaultRegion)
    }

    return , @($choices)
}

function Select-AwsRegion {
    param(
        [string]$Environment,
        [array]$RegionChoices,
        [string]$DefaultRegion,
        [switch]$AllowCustomRegion
    )

    if (-not $RegionChoices -or $RegionChoices.Count -eq 0) {
        $RegionChoices = @(Get-AwsRegionChoices -Environment $Environment)
    }

    if (-not $DefaultRegion) {
        $DefaultRegion = Get-AwsEnvironmentDefaultRegion -Environment $Environment
    }

    Write-Host ""
    Write-Host "Select AWS region for $Environment" -ForegroundColor Yellow
    Write-Host ""

    $regionMenuItems = @()
    foreach ($region in $RegionChoices) {
        $displayText = if ($region -eq $DefaultRegion) {
            "$region (default)"
        } else {
            $region
        }
        $regionMenuItems += New-MenuAction $displayText { $region }.GetNewClosure()
    }

    if ($AllowCustomRegion) {
        $regionMenuItems += New-MenuAction "Enter custom region..." { }
    }

    $choice = Show-ArrowMenu -MenuItems $regionMenuItems -Title "Select AWS Region"

    if ($choice -eq -1) {
        return $null
    }

    if ($AllowCustomRegion -and $choice -eq $RegionChoices.Count) {
        $customRegion = (Read-Host "AWS region (e.g. us-east-1)").Trim()
        if ([string]::IsNullOrWhiteSpace($customRegion)) {
            Write-Host "No region entered. Selection cancelled." -ForegroundColor Yellow
            return $null
        }
        return $customRegion
    }

    return $RegionChoices[$choice]
}

function Set-AwsEnvironmentRegion {
    param(
        [string]$Environment,
        [string]$Region
    )

    if ($Environment -eq "manual") {
        return
    }

    $configPath = Join-Path $PSScriptRoot "config.json"
    $config = Get-Content $configPath -Raw | ConvertFrom-Json

    if (-not $config.environments.$Environment) {
        Write-Host "Environment '$Environment' not found in config." -ForegroundColor Red
        return
    }

    if ($config.environments.$Environment.PSObject.Properties['region']) {
        $config.environments.$Environment.region = $Region
    } else {
        $config.environments.$Environment | Add-Member -NotePropertyName 'region' -NotePropertyValue $Region -Force
    }

    $config | ConvertTo-Json -Depth 10 | Set-Content $configPath -Encoding UTF8
    Update-ScriptConfiguration
}

function Set-AwsSessionRegion {
    param([string]$Region)

    if ([string]::IsNullOrWhiteSpace($Region)) {
        return
    }

    $env:AWS_DEFAULT_REGION = $Region
    $global:currentAwsRegion = $Region
    Write-Host "Session AWS region set to: $Region" -ForegroundColor Green
}

function Invoke-ChangeAwsRegion {
    if (-not $global:currentAwsEnvironment) {
        Write-Host "No active AWS session. Log in first via AWS Login." -ForegroundColor Yellow
        Invoke-StandardPause
        return
    }

    $regionChoices = @(Get-AwsRegionChoices -Environment $global:currentAwsEnvironment)
    $defaultRegion = if ($global:currentAwsRegion) {
        $global:currentAwsRegion
    } else {
        Get-AwsEnvironmentDefaultRegion -Environment $global:currentAwsEnvironment
    }

    if ($defaultRegion -and $regionChoices -notcontains $defaultRegion) {
        $regionChoices = @($defaultRegion) + $regionChoices
    }

    $selectedRegion = Select-AwsRegion -Environment $global:currentAwsEnvironment `
        -RegionChoices $regionChoices `
        -DefaultRegion $defaultRegion `
        -AllowCustomRegion

    if (-not $selectedRegion) {
        Write-Host "Region change cancelled." -ForegroundColor Yellow
        Invoke-StandardPause
        return
    }

    Set-AwsSessionRegion -Region $selectedRegion

    if ($global:currentAwsEnvironment -ne "manual") {
        $save = Read-Host "Save '$selectedRegion' as the default region for '$($global:currentAwsEnvironment)' in config.json? (y/N)"
        if ($save -match '^[yY]') {
            Set-AwsEnvironmentRegion -Environment $global:currentAwsEnvironment -Region $selectedRegion
            Write-Host "✓ Default region saved to config.json" -ForegroundColor Green
        }
    }

    Invoke-StandardPause
}

function Start-AwsLoginForAccount {
    param(
        [string]$Environment,
        [string]$Region,
        [string]$PreselectedRole = $null
    )

    $regionChoices = @(Get-AwsRegionChoices -Environment $Environment)
    $defaultRegion = if ($Region) { $Region } else { Get-AwsEnvironmentDefaultRegion -Environment $Environment }

    if ($regionChoices.Count -gt 1) {
        $pickedRegion = Select-AwsRegion -Environment $Environment -RegionChoices $regionChoices -DefaultRegion $defaultRegion -AllowCustomRegion
        if (-not $pickedRegion) {
            Write-Host "Region selection cancelled. Returning to menu." -ForegroundColor Yellow
            return
        }
        $Region = $pickedRegion
    } elseif (-not $Region) {
        $Region = $defaultRegion
    }

    Write-Host "Authenticating with AWS Account: $Environment ($Region)" -ForegroundColor Cyan

    # Check if this account has multiple roles configured
    $envConfig = $script:Config.environments.$Environment
    $selectedRole = $PreselectedRole

    # If no role was preselected and account has multiple roles, prompt user
    if (-not $selectedRole -and $envConfig.PSObject.Properties['availableRoles'] -and $envConfig.availableRoles.Count -gt 1) {
        # Multiple roles available - prompt user to select
        $preferredRole = if ($envConfig.PSObject.Properties['preferredRole']) { $envConfig.preferredRole } else { $envConfig.availableRoles[0] }

        $selectedRole = Select-AwsRole -Environment $Environment -AvailableRoles $envConfig.availableRoles -PreferredRole $preferredRole

        if (-not $selectedRole) {
            Write-Host "Role selection cancelled. Returning to menu." -ForegroundColor Yellow
            return
        }

        # If user selected a different role than the current preference, update it
        if ($selectedRole -ne $preferredRole) {
            Set-PreferredRole -Environment $Environment -Role $selectedRole
            Write-Host "✓ Updated preferred role to: $selectedRole" -ForegroundColor Green
        }

        Write-Host "Using role: $selectedRole" -ForegroundColor Cyan
    }
    elseif ($selectedRole) {
        Write-Host "Using role: $selectedRole" -ForegroundColor Cyan
    }

    # Build okta command using the appropriate profile
    $oktaProfile = $null
    if ($selectedRole -and $envConfig.PSObject.Properties['oktaProfileMap']) {
        # Use the role-specific profile from the mapping
        $oktaProfile = $envConfig.oktaProfileMap.$selectedRole
        if ($oktaProfile) {
            Write-Host "Using Okta profile: $oktaProfile" -ForegroundColor Gray
            $oktaCommand = "okta-aws-cli web --profile $oktaProfile"
        } else {
            Write-Host "Warning: No profile mapping found for role $selectedRole, using default profile" -ForegroundColor Yellow
            $oktaCommand = "okta-aws-cli web --profile $Environment"
            $oktaProfile = $Environment
        }
    } else {
        $oktaCommand = "okta-aws-cli web --profile $Environment"
        $oktaProfile = $Environment
    }

    # Add session duration if configured
    if ($envConfig.PSObject.Properties['sessionDuration']) {
        $oktaCommand += " --aws-session-duration $($envConfig.sessionDuration)"
        Write-Host "Using session duration: $($envConfig.sessionDuration)" -ForegroundColor Gray
    }

    Invoke-AwsAuthentication -Environment $Environment -Region $Region -OktaCommand $oktaCommand -ProfileName $oktaProfile
}

function Start-ManualAwsLogin {
    Write-Host "Manual AWS Login - You will select account in browser" -ForegroundColor Cyan

    $regionChoices = @(Get-AwsRegionChoices -Environment "manual")
    $defaultRegion = Get-AwsEnvironmentDefaultRegion -Environment "manual"
    $Region = Select-AwsRegion -Environment "manual" -RegionChoices $regionChoices -DefaultRegion $defaultRegion -AllowCustomRegion
    if (-not $Region) {
        Write-Host "Region selection cancelled. Returning to menu." -ForegroundColor Yellow
        return
    }

    $oktaCommand = "okta-aws-cli web"
    Invoke-AwsAuthentication -Environment "manual" -Region $Region -OktaCommand $oktaCommand
}

function Backup-ConfigFile {
    param([string]$FilePath)

    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $backupPath = "$FilePath.backup-$timestamp"

    try {
        Copy-Item -Path $FilePath -Destination $backupPath -Force
        return $backupPath
    }
    catch {
        Write-Host "Warning: Could not create backup of $FilePath" -ForegroundColor Yellow
        return $null
    }
}

function Parse-AwsCredentialsFile {
    $credsPath = Join-Path $env:USERPROFILE ".aws\credentials"

    if (-not (Test-Path $credsPath)) {
        Write-Host "AWS credentials file not found at: $credsPath" -ForegroundColor Red
        return @()
    }

    $content = Get-Content $credsPath -Raw
    $profiles = @()

    # Parse profiles from credentials file
    $profileMatches = [regex]::Matches($content, '\[([^\]]+)\]')

    foreach ($match in $profileMatches) {
        $profileName = $match.Groups[1].Value
        $profiles += $profileName
    }

    return $profiles
}

function Get-OktaIdpMapping {
    $oktaYamlPath = $script:Config.paths.oktaYamlPath

    if (-not (Test-Path $oktaYamlPath)) {
        Write-Host "Okta YAML file not found at: $oktaYamlPath" -ForegroundColor Red
        return @{}
    }

    $content = Get-Content $oktaYamlPath -Raw
    $idpMap = @{}

    # Parse IDP mappings: "arn:aws:iam::123456789012:saml-provider/CFA-OKTA-PROD": "friendlyname"
    $idpMatches = [regex]::Matches($content, '"arn:aws:iam::(\d+):saml-provider/[^"]+"\s*:\s*"([^"]+)"')

    foreach ($match in $idpMatches) {
        $accountId = $match.Groups[1].Value
        $friendlyName = $match.Groups[2].Value
        $idpMap[$accountId] = $friendlyName
    }

    return $idpMap
}

function Get-AccountRolesFromProfile {
    param([string]$ProfileName)

    # Try to get account ID and role from the profile by doing a quick STS call
    try {
        $identity = aws sts get-caller-identity --profile $ProfileName --output json 2>$null | ConvertFrom-Json
        if ($identity -and $identity.Arn) {
            # Parse ARN: arn:aws:sts::123456789012:assumed-role/RoleName/session
            if ($identity.Arn -match 'arn:aws:sts::(\d+):assumed-role/([^/]+)/') {
                return @{
                    AccountId = $matches[1]
                    Role = $matches[2]
                    Valid = $true
                }
            }
        }
    }
    catch {
        # Profile might be expired or invalid
    }

    return @{ Valid = $false }
}

function Get-IamMaxSessionDurationTargetSeconds {
    $defaultSeconds = 43200
    if ($script:Config.aws.PSObject.Properties['iamMaxSessionDurationSeconds']) {
        $parsed = 0
        if ([int]::TryParse([string]$script:Config.aws.iamMaxSessionDurationSeconds, [ref]$parsed) -and $parsed -gt 0) {
            return $parsed
        }
    }
    return $defaultSeconds
}

function Format-AwsSessionDurationLabel {
    param([int]$Seconds)

    if ($Seconds -ge 3600 -and ($Seconds % 3600) -eq 0) {
        $hours = $Seconds / 3600
        return "${hours}h"
    }

    return "${Seconds}s"
}

function Add-OktaYamlProfileSessionCandidate {
    param(
        $Results,
        [string]$ProfileName,
        [int]$DurationSeconds,
        [string]$AccountId,
        [string]$RoleName,
        [int]$TargetSeconds
    )

    if ([string]::IsNullOrWhiteSpace($ProfileName) -or $DurationSeconds -le 0) {
        return
    }

    if ($DurationSeconds -ge $TargetSeconds) {
        return
    }

    if ([string]::IsNullOrWhiteSpace($RoleName)) {
        if ($ProfileName -match '-CFA-OKTA-PROD-(.+)$') {
            $RoleName = $Matches[1]
        }
    }

    if ([string]::IsNullOrWhiteSpace($RoleName)) {
        return
    }

    [void]$Results.Add([PSCustomObject]@{
        ProfileName        = $ProfileName
        RoleName           = $RoleName
        AccountId          = $AccountId
        CurrentYamlSeconds = $DurationSeconds
    })
}

function Get-OktaYamlProfilesBelowSessionDuration {
    param(
        [string]$YamlContent,
        [int]$TargetSeconds
    )

    $results = [System.Collections.Generic.List[object]]::new()
    $inProfiles = $false
    $currentProfile = $null
    $currentDuration = 0
    $currentAccountId = $null
    $currentRoleName = $null

    foreach ($line in ($YamlContent -split '\r?\n')) {
        if ($line -match '^\s{2}profiles:\s*$') {
            if ($currentProfile) {
                Add-OktaYamlProfileSessionCandidate -Results $results `
                    -ProfileName ([string]$currentProfile) `
                    -DurationSeconds ([int]$currentDuration) `
                    -AccountId ([string]$currentAccountId) `
                    -RoleName ([string]$currentRoleName) `
                    -TargetSeconds $TargetSeconds
            }
            $currentProfile = $null
            $currentDuration = 0
            $currentAccountId = $null
            $currentRoleName = $null
            $inProfiles = $true
            continue
        }

        if (-not $inProfiles) {
            continue
        }

        # End of profiles section (another awscli subsection at 2-space indent)
        if ($line -match '^\s{2}\S') {
            if ($currentProfile) {
                Add-OktaYamlProfileSessionCandidate -Results $results `
                    -ProfileName ([string]$currentProfile) `
                    -DurationSeconds ([int]$currentDuration) `
                    -AccountId ([string]$currentAccountId) `
                    -RoleName ([string]$currentRoleName) `
                    -TargetSeconds $TargetSeconds
            }
            $inProfiles = $false
            continue
        }

        if ($line -match '^\s{4}(\S+):\s*$') {
            if ($currentProfile) {
                Add-OktaYamlProfileSessionCandidate -Results $results `
                    -ProfileName ([string]$currentProfile) `
                    -DurationSeconds ([int]$currentDuration) `
                    -AccountId ([string]$currentAccountId) `
                    -RoleName ([string]$currentRoleName) `
                    -TargetSeconds $TargetSeconds
            }
            $currentProfile = [string]$Matches[1]
            $currentDuration = 0
            $currentAccountId = $null
            $currentRoleName = $null
            continue
        }

        if ($line -match '^\s{6}aws-session-duration:\s*(\d+)\s*$') {
            $currentDuration = [int]$Matches[1]
            continue
        }

        if ($line -match '^\s{6}aws-iam-role:\s*"arn:aws:iam::(\d+):role/([^"]+)"\s*$') {
            $currentAccountId = [string]$Matches[1]
            $currentRoleName = [string]$Matches[2]
        }
    }

    if ($currentProfile) {
        Add-OktaYamlProfileSessionCandidate -Results $results `
            -ProfileName ([string]$currentProfile) `
            -DurationSeconds ([int]$currentDuration) `
            -AccountId ([string]$currentAccountId) `
            -RoleName ([string]$currentRoleName) `
            -TargetSeconds $TargetSeconds
    }

    if ($results.Count -eq 0) {
        return @()
    }

    return ,@($results.ToArray())
}

function Set-OktaYamlProfileSessionDurationInFile {
    param(
        [string]$YamlContent,
        [string]$ProfileName,
        [int]$DurationSeconds
    )

    $escapedProfile = [regex]::Escape($ProfileName)
    $profilePattern = "(?m)(^\s{4}${escapedProfile}:\s*(?:\r?\n\s{6}[^\r\n]+\s*)*?\s{6}aws-session-duration:\s*)(\d+)"

    if ($YamlContent -match $profilePattern) {
        $currentDuration = [int]$Matches[2]
        if ($currentDuration -ne $DurationSeconds) {
            $updated = $YamlContent -replace $profilePattern, "`${1}$DurationSeconds"
            return @{ Content = $updated; Changed = $true }
        }
    }

    return @{ Content = $YamlContent; Changed = $false }
}

function Invoke-UpdateIamRoleMaxSessionDurations {
    $targetSeconds = Get-IamMaxSessionDurationTargetSeconds
    $targetLabel = Format-AwsSessionDurationLabel -Seconds $targetSeconds
    $oktaYamlPath = $script:Config.paths.oktaYamlPath

    Write-Host ""
    Write-Host "Raise IAM role MaxSessionDuration to $targetLabel ($targetSeconds seconds)" -ForegroundColor Cyan
    Write-Host "Uses aws-session-duration from okta.yaml (written during Sync step 3.5)." -ForegroundColor Gray
    Write-Host "Profiles below $targetSeconds get aws iam update-role (requires iam:UpdateRole)." -ForegroundColor Gray
    Write-Host ""

    if (-not $oktaYamlPath -or -not (Test-Path -LiteralPath $oktaYamlPath)) {
        Write-Host "Okta YAML not found at: $oktaYamlPath" -ForegroundColor Red
        Invoke-StandardPause
        return
    }

    $yamlContent = Get-Content -LiteralPath $oktaYamlPath -Raw
    $candidates = @(Get-OktaYamlProfilesBelowSessionDuration -YamlContent $yamlContent -TargetSeconds $targetSeconds)

    if ($candidates.Count -eq 0) {
        Write-Host "All okta.yaml profiles are already at $targetLabel or higher." -ForegroundColor Green
        Write-Host "Run Sync first if the file may be out of date." -ForegroundColor DarkGray
        Invoke-StandardPause
        return
    }

    Write-Host "Profiles below $targetLabel ($($candidates.Count)):" -ForegroundColor Yellow
    foreach ($item in ($candidates | Sort-Object ProfileName)) {
        $currentLabel = Format-AwsSessionDurationLabel -Seconds ([int]$item.CurrentYamlSeconds)
        $accountLabel = if ($item.AccountId) { $item.AccountId } else { "?" }
        Write-Host "  $($item.ProfileName)" -ForegroundColor White
        Write-Host "    Role: $($item.RoleName) | Account: $accountLabel | YAML: $currentLabel -> $targetLabel" -ForegroundColor Gray
    }
    Write-Host ""
    Write-Host "Command: aws iam update-role --role-name <role> --max-session-duration $targetSeconds --profile <profile>" -ForegroundColor DarkGray
    Write-Host ""

    $confirm = Read-Host "Apply IAM updates? (Y/n)"
    if ($confirm -match '^[nN]') {
        Write-Host "Cancelled." -ForegroundColor Yellow
        Invoke-StandardPause
        return
    }

    $yamlBackup = Backup-ConfigFile -FilePath $oktaYamlPath
    if ($yamlBackup) {
        Write-Host "Okta YAML backup: $yamlBackup" -ForegroundColor Gray
    }

    $successCount = 0
    $failCount = 0
    $yamlChanged = $false

    foreach ($item in ($candidates | Sort-Object ProfileName)) {
        Write-Host "Updating $($item.RoleName) ($($item.ProfileName))..." -ForegroundColor Cyan
        $updateOutput = aws iam update-role `
            --role-name $item.RoleName `
            --max-session-duration $targetSeconds `
            --profile $item.ProfileName 2>&1 | Out-String

        if ($LASTEXITCODE -eq 0) {
            Write-Host "  ✓ IAM MaxSessionDuration -> $targetSeconds" -ForegroundColor Green
            $successCount++

            $yamlResult = Set-OktaYamlProfileSessionDurationInFile `
                -YamlContent $yamlContent `
                -ProfileName $item.ProfileName `
                -DurationSeconds $targetSeconds
            if ($yamlResult.Changed) {
                $yamlContent = $yamlResult.Content
                $yamlChanged = $true
            }
        }
        else {
            Write-Host "  ✗ Failed: $updateOutput" -ForegroundColor Red
            $failCount++
        }
    }

    if ($yamlChanged) {
        Set-Content -LiteralPath $oktaYamlPath -Value $yamlContent -Encoding UTF8
        Write-Host "Updated okta.yaml aws-session-duration for successful role(s)." -ForegroundColor Green
    }

    Write-Host ""
    Write-Host "Complete: $successCount succeeded, $failCount failed." -ForegroundColor $(if ($failCount -eq 0) { 'Green' } else { 'Yellow' })
    if ($successCount -gt 0) {
        Write-Host "Run Sync to refresh config.json sessionDuration fields, then re-login." -ForegroundColor Yellow
    }
    Write-Host ""
    Invoke-StandardPause
}

function Test-AwsEnvironmentExcludedFromAccountMenu {
    param(
        [string]$EnvKey,
        $EnvConfig = $null
    )

    if ($EnvKey -eq "exampleaccount") {
        return $true
    }

    if ($EnvConfig) {
        if ($EnvConfig.PSObject.Properties['isExample'] -and $EnvConfig.isExample) {
            return $true
        }
        if ($EnvConfig.PSObject.Properties['accountId'] -and $EnvConfig.accountId -eq "123456789012") {
            return $true
        }
    }

    if ($EnvKey -eq "manual") {
        if ($script:Config.aws.PSObject.Properties['includeManualAccountMenuItem']) {
            return -not [bool]$script:Config.aws.includeManualAccountMenuItem
        }
        return $true
    }

    return $false
}

function Find-TerraformPathsForEnvironmentKey {
    param(
        [string]$DevRoot,
        [string]$EnvKey,
        [int]$MaxDepth = 4
    )

    if ([string]::IsNullOrWhiteSpace($DevRoot) -or -not (Test-Path -LiteralPath $DevRoot)) {
        return @()
    }

    $found = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

    function Search-DevTreeForTerraformEnv {
        param(
            [string]$Path,
            [int]$Depth
        )

        if ($Depth -gt $MaxDepth) {
            return
        }

        $terraformPath = Join-Path $Path "terraform"
        if (Test-Path -LiteralPath $terraformPath) {
            $envPath = Join-Path $terraformPath $EnvKey
            if (Test-Path -LiteralPath $envPath) {
                [void]$found.Add((Resolve-Path -LiteralPath $envPath).Path)
            }
        }

        if ($Depth -lt $MaxDepth) {
            Get-ChildItem -LiteralPath $Path -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                Search-DevTreeForTerraformEnv -Path $_.FullName -Depth ($Depth + 1)
            }
        }
    }

    Search-DevTreeForTerraformEnv -Path $DevRoot -Depth 0
    return , @($found)
}

function Update-AwsPromptDirectoryMappingsFromDevTree {
    param(
        [Parameter(Mandatory = $true)]
        $ConfigObject
    )

    $syncEnabled = $true
    if ($ConfigObject.aws.PSObject.Properties['syncDiscoverTerraformDirectoryMappings']) {
        $syncEnabled = [bool]$ConfigObject.aws.syncDiscoverTerraformDirectoryMappings
    }
    if (-not $syncEnabled) {
        return @()
    }

    $devRoot = $null
    if ($ConfigObject.paths.PSObject.Properties['devRoot']) {
        $devRoot = $ConfigObject.paths.devRoot
    }
    if ([string]::IsNullOrWhiteSpace($devRoot)) {
        Write-Host "  Skipping terraform directory discovery (paths.devRoot not set)" -ForegroundColor DarkGray
        return @()
    }

    if (-not $ConfigObject.awsPromptIndicator) {
        $ConfigObject | Add-Member -NotePropertyName 'awsPromptIndicator' -NotePropertyValue ([pscustomobject]@{}) -Force
    }
    if (-not $ConfigObject.awsPromptIndicator.PSObject.Properties['directoryMappings']) {
        $ConfigObject.awsPromptIndicator | Add-Member -NotePropertyName 'directoryMappings' -NotePropertyValue ([pscustomobject]@{}) -Force
    }

    $mappings = $ConfigObject.awsPromptIndicator.directoryMappings
    $addedOrUpdated = @()

    foreach ($envProp in $ConfigObject.environments.PSObject.Properties) {
        $envKey = $envProp.Name
        $envConfig = $envProp.Value

        if (Test-AwsEnvironmentExcludedFromAccountMenu -EnvKey $envKey -EnvConfig $envConfig) {
            continue
        }

        if (-not $envConfig.PSObject.Properties['accountId'] -or -not $envConfig.accountId) {
            continue
        }

        $accountId = $envConfig.accountId
        $terraformPaths = Find-TerraformPathsForEnvironmentKey -DevRoot $devRoot -EnvKey $envKey

        foreach ($dirPath in $terraformPaths) {
            $mappingKey = $dirPath.Replace('/', '\')
            $existingValue = $null
            $hasMapping = $false

            foreach ($mappingProp in $mappings.PSObject.Properties) {
                if ($mappingProp.Name -eq $mappingKey) {
                    $hasMapping = $true
                    $existingValue = $mappingProp.Value
                    break
                }
            }

            if (-not $hasMapping) {
                $mappings | Add-Member -NotePropertyName $mappingKey -NotePropertyValue $accountId -Force
                Write-Host "  ✓ Added prompt directory mapping: $mappingKey -> $accountId" -ForegroundColor Green
                $addedOrUpdated += $mappingKey
            }
            elseif ($existingValue -ne $accountId) {
                $mappings.$mappingKey = $accountId
                Write-Host "  Updated prompt directory mapping: $mappingKey ($existingValue -> $accountId)" -ForegroundColor Yellow
                $addedOrUpdated += $mappingKey
            }
        }
    }

    return $addedOrUpdated
}

function Get-StaleAwsConfigEnvironments {
    param(
        $ConfigObject,
        [System.Collections.Generic.HashSet[string]]$DiscoveredAccountIds
    )

    $stale = @()
    foreach ($envKey in $ConfigObject.environments.PSObject.Properties.Name) {
        $env = $ConfigObject.environments.$envKey
        if (Test-AwsEnvironmentExcludedFromAccountMenu -EnvKey $envKey -EnvConfig $env) {
            continue
        }
        if (-not $env.PSObject.Properties['accountId'] -or -not $env.accountId) {
            continue
        }
        if (-not $DiscoveredAccountIds.Contains($env.accountId)) {
            $stale += [PSCustomObject]@{
                Environment = $envKey
                AccountId   = $env.accountId
                DisplayName = if ($env.PSObject.Properties['displayName'] -and $env.displayName) { $env.displayName } else { $envKey }
            }
        }
    }
    return $stale
}

function Remove-AwsPromptDirectoryMappingsForAccountId {
    param(
        $ConfigObject,
        [string]$AccountId
    )

    if (-not $ConfigObject.awsPromptIndicator.PSObject.Properties['directoryMappings']) {
        return 0
    }

    $removed = 0
    $toRemove = @()
    foreach ($prop in $ConfigObject.awsPromptIndicator.directoryMappings.PSObject.Properties) {
        if ([string]$prop.Value -eq $AccountId) {
            $toRemove += $prop.Name
        }
    }
    foreach ($key in $toRemove) {
        $ConfigObject.awsPromptIndicator.directoryMappings.PSObject.Properties.Remove($key)
        $removed++
    }
    return $removed
}

function Remove-AwsAccountMenuOrderEntriesForEnvironment {
    param(
        $ConfigObject,
        [string]$EnvironmentKey
    )

    if (-not $ConfigObject.PSObject.Properties['awsAccountMenuOrder'] -or -not $ConfigObject.awsAccountMenuOrder) {
        return
    }

    $prefix = "${EnvironmentKey}:"
    $ConfigObject.awsAccountMenuOrder = @(
        $ConfigObject.awsAccountMenuOrder | Where-Object {
            $_ -ne $EnvironmentKey -and $_ -notlike "${prefix}*"
        }
    )
}

function Remove-OktaYamlDataForAccountId {
    param(
        [string]$YamlContent,
        [string]$AccountId
    )

    $acctPattern = [regex]::Escape("arn:aws:iam::${AccountId}:")
    $output = [System.Collections.Generic.List[string]]::new()
    $inProfiles = $false
    $profileBlock = $null

    function Complete-OktaYamlProfileBlock {
        param($BlockLines)

        if (-not $BlockLines -or $BlockLines.Count -eq 0) {
            return
        }

        $blockText = $BlockLines -join "`n"
        if ($blockText -match $acctPattern) {
            return
        }

        foreach ($blockLine in $BlockLines) {
            [void]$output.Add($blockLine)
        }
    }

    foreach ($line in ($YamlContent -split '\r?\n')) {
        if ($line -match '^\s{2}profiles:\s*$') {
            Complete-OktaYamlProfileBlock -BlockLines $profileBlock
            $profileBlock = $null
            $inProfiles = $true
            [void]$output.Add($line)
            continue
        }

        if ($inProfiles -and $line -match '^\s{2}\S') {
            Complete-OktaYamlProfileBlock -BlockLines $profileBlock
            $profileBlock = $null
            $inProfiles = $false
        }

        if ($inProfiles) {
            if ($line -match '^\s{4}(\S+):\s*$') {
                Complete-OktaYamlProfileBlock -BlockLines $profileBlock
                $profileBlock = @($line)
            }
            elseif ($profileBlock) {
                $profileBlock += $line
            }
            else {
                [void]$output.Add($line)
            }
            continue
        }

        if ($line -match $acctPattern) {
            continue
        }
        [void]$output.Add($line)
    }

    Complete-OktaYamlProfileBlock -BlockLines $profileBlock
    return (($output -join "`n").TrimEnd() + "`n")
}

function Sync-AwsAccountsFromOkta {
    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Magenta
    Write-Host "║  SYNC AWS ACCOUNTS FROM OKTA               ║" -ForegroundColor Magenta
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Magenta

    Write-Host "This will:" -ForegroundColor Yellow
    Write-Host "  1. Authenticate to Okta and collect all available AWS profiles" -ForegroundColor White
    Write-Host "  2. Parse your AWS credentials to discover accounts and roles" -ForegroundColor White
    Write-Host "  3. Compare with your current config.json" -ForegroundColor White
    Write-Host "  4. Show you what will change" -ForegroundColor White
    Write-Host "  5. Update config.json and okta.yaml (after confirmation)" -ForegroundColor White
    Write-Host "  6. Remove environments no longer returned by Okta (optional confirmation)" -ForegroundColor White
    Write-Host "  7. Scan paths.devRoot for terraform\<account> folders and add AWS prompt mappings" -ForegroundColor White
    Write-Host ""

    $confirm = Read-Host "Continue with sync? (Y/n)"
    if ($confirm.ToLower() -eq "n") {
        Write-Host "Sync cancelled." -ForegroundColor Yellow
    Invoke-StandardPause
        return
    }

    # Step 1: Backup current config files
    Write-Host "`n══ Step 1: Backing up configuration files ══" -ForegroundColor Cyan
    $configPath = Join-Path $PSScriptRoot "config.json"
    $oktaYamlPath = $script:Config.paths.oktaYamlPath

    $configBackup = Backup-ConfigFile -FilePath $configPath
    $oktaBackup = Backup-ConfigFile -FilePath $oktaYamlPath

    if ($configBackup) {
        Write-Host "✓ Config backup: $configBackup" -ForegroundColor Green
    }
    if ($oktaBackup) {
        Write-Host "✓ Okta YAML backup: $oktaBackup" -ForegroundColor Green
    }

    # Step 2: Run okta-aws-cli to collect all profiles
    Write-Host "`n══ Step 2: Authenticating to Okta ══" -ForegroundColor Cyan
    Write-Host "Running: okta-aws-cli web --all-profiles --aws-session-duration 3600" -ForegroundColor Gray
    Write-Host "This will open your browser for authentication..." -ForegroundColor Yellow
    Write-Host ""

    # Always use 1-hour session duration to avoid re-authentication
    $oktaOutput = okta-aws-cli web --all-profiles --aws-session-duration 3600 2>&1 | Out-String
    Write-Host $oktaOutput

    if ($LASTEXITCODE -ne 0) {
        Write-Host "Error: okta-aws-cli failed with exit code $LASTEXITCODE" -ForegroundColor Red
    Invoke-StandardPause
        return
    }

    # Step 3: Parse okta-aws-cli output to discover accounts
    Write-Host "`n══ Step 3: Parsing Okta output for discovered accounts ══" -ForegroundColor Cyan

    # Get IDP mappings from okta.yaml
    $idpMap = Get-OktaIdpMapping

    # Parse "Updated profile" lines from okta output
    # Example: Updated profile "exampleaccount-CFA-OKTA-PROD-Admin" in credentials file
    $discoveredAccounts = @{}
    $profileMatches = [regex]::Matches($oktaOutput, 'Updated profile "([^"]+)"')

    Write-Host "Found $($profileMatches.Count) profile(s) from Okta" -ForegroundColor Green
    Write-Host ""

    foreach ($match in $profileMatches) {
        $profileName = $match.Groups[1].Value

        # Parse profile name format: friendlyname-CFA-OKTA-PROD-RoleName
        # or: friendlyname-CFA-OKTA-PROD-RoleName
        if ($profileName -match '^(.+?)-CFA-OKTA-PROD-(.+)$') {
            $friendlyName = $matches[1]
            $roleName = $matches[2]

            # Try to find account ID from okta.yaml idps section (reverse lookup with normalization)
            # $idpMap is @{ accountId => friendlyName }, so we need to find the key by value
            # Normalize both sides by removing hyphens/underscores and lowercasing
            $accountId = $null
            $normalizedFriendly = ($friendlyName -replace '-', '' -replace '_', '').ToLower()

            foreach ($acctId in $idpMap.Keys) {
                $normalizedMapName = ($idpMap[$acctId] -replace '-', '' -replace '_', '').ToLower()
                if ($normalizedMapName -eq $normalizedFriendly) {
                    $accountId = $acctId
                    # Use the friendly name from okta.yaml (preferred naming)
                    $friendlyName = $idpMap[$acctId]
                    break
                }
            }

            if (-not $accountId) {
                # Try to get account ID from AWS credentials file
                try {
                    $identity = aws sts get-caller-identity --profile $profileName --output json 2>$null | ConvertFrom-Json
                    if ($identity -and $identity.Account) {
                        $accountId = $identity.Account
                        Write-Host "  Discovered account ID from credentials: $friendlyName ($accountId) - Role: $roleName" -ForegroundColor Cyan

                        # Add to IDP map for future use
                        $idpMap[$accountId] = $friendlyName
                    } else {
                        Write-Host "  Warning: Could not determine account ID for profile: $profileName" -ForegroundColor Yellow
                        continue
                    }
                } catch {
                    Write-Host "  Warning: Could not determine account ID for profile: $profileName" -ForegroundColor Yellow
                    continue
                }
            }

            if (-not $discoveredAccounts.ContainsKey($accountId)) {
                $discoveredAccounts[$accountId] = @{
                    FriendlyName = $friendlyName
                    Profiles = @()
                    Roles = @()
                    RoleMaxDurations = @{}
                }
            }

            $discoveredAccounts[$accountId].Profiles += $profileName
            if ($discoveredAccounts[$accountId].Roles -notcontains $roleName) {
                $discoveredAccounts[$accountId].Roles += $roleName
            }

            Write-Host "  Discovered: $friendlyName ($accountId) - Role: $roleName" -ForegroundColor Green
        }
    }

    # Step 3.5: Discover role max session durations
    Write-Host "`n══ Step 3.5: Discovering role session durations ══" -ForegroundColor Cyan
    Write-Host ""

    foreach ($accountId in $discoveredAccounts.Keys) {
        $info = $discoveredAccounts[$accountId]

        foreach ($roleName in $info.Roles) {
            # Find a profile that uses this role
            $sampleProfile = $info.Profiles | Where-Object { $_ -match "-${roleName}$" } | Select-Object -First 1

            if ($sampleProfile) {
                try {
                    Write-Host "  Querying role: $roleName in $($info.FriendlyName)..." -ForegroundColor Gray -NoNewline

                    $roleInfo = aws iam get-role --role-name $roleName --profile $sampleProfile --output json 2>$null | ConvertFrom-Json

                    if ($roleInfo -and $roleInfo.Role.MaxSessionDuration) {
                        $maxDuration = $roleInfo.Role.MaxSessionDuration
                        $info.RoleMaxDurations[$roleName] = $maxDuration

                        $hours = [math]::Floor($maxDuration / 3600)
                        $minutes = [math]::Floor(($maxDuration % 3600) / 60)

                        if ($minutes -gt 0) {
                            Write-Host " ${hours}h ${minutes}m ($maxDuration seconds)" -ForegroundColor Green
                        } else {
                            Write-Host " ${hours}h ($maxDuration seconds)" -ForegroundColor Green
                        }
                    } else {
                        Write-Host " using default 1h (3600 seconds)" -ForegroundColor Yellow
                        $info.RoleMaxDurations[$roleName] = 3600
                    }
                } catch {
                    Write-Host " error, using default 1h" -ForegroundColor Yellow
                    $info.RoleMaxDurations[$roleName] = 3600
                }
            } else {
                # No profile found for this role (shouldn't happen, but fallback)
                $info.RoleMaxDurations[$roleName] = 3600
            }
        }
    }

    # Step 4: Show discovered accounts summary
    Write-Host "`n══ Step 4: Discovered Accounts Summary ══" -ForegroundColor Cyan
    Write-Host ""

    foreach ($accountId in $discoveredAccounts.Keys) {
        $info = $discoveredAccounts[$accountId]
        Write-Host "Account $accountId ($($info.FriendlyName))`:" -ForegroundColor Yellow
        Write-Host "  Roles: $($info.Roles -join ', ')" -ForegroundColor White
        Write-Host "  Profiles: $($info.Profiles -join ', ')" -ForegroundColor Gray
        Write-Host ""
    }

    # Step 5: Compare with existing config and update
    Write-Host "`n══ Step 5: Updating configuration files ══" -ForegroundColor Cyan
    Write-Host ""

    # Load current config (IDP mappings already loaded earlier)
    $config = Get-Content $configPath -Raw | ConvertFrom-Json

    # Track changes
    $newAccounts = @()
    $updatedAccounts = @()

    # Process each discovered account
    foreach ($accountId in $discoveredAccounts.Keys) {
        $info = $discoveredAccounts[$accountId]

        # Use friendly name from discovered accounts
        $friendlyName = $info.FriendlyName

        # Try to find existing environment for this account
        $existingEnv = $null
        $wrongKeyEnv = $null
        $matchByName = $null

        foreach ($envKey in $config.environments.PSObject.Properties.Name) {
            $env = $config.environments.$envKey
            if (Test-AwsEnvironmentExcludedFromAccountMenu -EnvKey $envKey -EnvConfig $env) {
                continue
            }
            if ($env.PSObject.Properties['accountId'] -and $env.accountId -eq $accountId) {
                $existingEnv = $envKey
                # Check if the key name needs to be updated to match Okta friendly name
                if ($envKey -ne $friendlyName) {
                    $wrongKeyEnv = $envKey
                }
                break
            }
        }

        # If not found by accountId, try to find by matching the friendly name pattern
        # (handles cases where old entry exists without accountId)
        if (-not $existingEnv) {
            foreach ($envKey in $config.environments.PSObject.Properties.Name) {
                $env = $config.environments.$envKey
                if (Test-AwsEnvironmentExcludedFromAccountMenu -EnvKey $envKey -EnvConfig $env) {
                    continue
                }
                # Check if the key is similar to friendly name (case-insensitive, ignore hyphens)
                $normalizedKey = ($envKey -replace '-', '' -replace '_', '').ToLower()
                $normalizedFriendly = ($friendlyName -replace '-', '' -replace '_', '').ToLower()

                if ($normalizedKey -eq $normalizedFriendly) {
                    $matchByName = $envKey
                    break
                }
            }
        }

        # Check for duplicate entries - ALWAYS check for normalized name matches
        $duplicateEntry = $null
        $normalizedFriendly = ($friendlyName -replace '-', '' -replace '_', '').ToLower()

        foreach ($envKey in $config.environments.PSObject.Properties.Name) {
            # Skip the entry we already found (if any)
            if ($existingEnv -and $envKey -eq $existingEnv) {
                continue
            }

            $env = $config.environments.$envKey
            if (Test-AwsEnvironmentExcludedFromAccountMenu -EnvKey $envKey -EnvConfig $env) {
                continue
            }

            # Check for normalized name match
            $normalizedKey = ($envKey -replace '-', '' -replace '_', '').ToLower()
            if ($normalizedKey -eq $normalizedFriendly) {
                $duplicateEntry = $envKey
                break
            }
        }

        # If we found an account with wrong key name, rename it
        if ($wrongKeyEnv) {
            Write-Host "  Renaming account $accountId from '$wrongKeyEnv' to '$friendlyName'" -ForegroundColor Yellow

            # Check if target name already exists (might be a duplicate without accountId)
            $targetExists = $config.environments.PSObject.Properties[$friendlyName]

            if ($targetExists) {
                # Merge: Keep the one with more data, add accountId and roles to it
                Write-Host "    Merging with existing '$friendlyName' entry" -ForegroundColor Gray

                # Add accountId if missing
                if (-not $config.environments.$friendlyName.PSObject.Properties['accountId']) {
                    $config.environments.$friendlyName | Add-Member -NotePropertyName 'accountId' -NotePropertyValue $accountId -Force
                }

                # Add roles if missing
                if (-not $config.environments.$friendlyName.PSObject.Properties['availableRoles']) {
                    $config.environments.$friendlyName | Add-Member -NotePropertyName 'availableRoles' -NotePropertyValue $info.Roles -Force
                    $config.environments.$friendlyName | Add-Member -NotePropertyName 'preferredRole' -NotePropertyValue $info.Roles[0] -Force
                }

                # Add profile map if missing
                if (-not $config.environments.$friendlyName.PSObject.Properties['oktaProfileMap']) {
                    $config.environments.$friendlyName | Add-Member -NotePropertyName 'oktaProfileMap' -NotePropertyValue @{} -Force
                }

                foreach ($role in $info.Roles) {
                    $profileName = $info.Profiles | Where-Object { $_ -match $role } | Select-Object -First 1
                    if ($profileName) {
                        $config.environments.$friendlyName.oktaProfileMap[$role] = $profileName
                    }
                }

                # Remove the old wrong-key entry
                $config.environments.PSObject.Properties.Remove($wrongKeyEnv)
                $updatedAccounts += $friendlyName
            }
            else {
                # Rename: Just change the key name
                $oldEnv = $config.environments.$wrongKeyEnv
                $config.environments | Add-Member -NotePropertyName $friendlyName -NotePropertyValue $oldEnv -Force
                $config.environments.PSObject.Properties.Remove($wrongKeyEnv)

                # Update display name
                $displayName = $friendlyName -creplace '([a-z])([A-Z])', '$1 $2' `
                    -replace '-', ' ' `
                    -replace '\b\w', { $_.Value.ToUpper() }
                $config.environments.$friendlyName.displayName = $displayName

                $updatedAccounts += $friendlyName
            }

            $existingEnv = $friendlyName
        }
        # If we found a duplicate (same account ID exists with different key), merge them
        elseif ($duplicateEntry) {
            Write-Host "  Merging duplicate entries for account $accountId" -ForegroundColor Yellow

            # Always prefer the entry that matches the Okta friendly name
            $keepEntry = $null
            $removeEntry = $null

            if ($existingEnv -eq $friendlyName) {
                # existingEnv matches Okta name - keep it
                $keepEntry = $existingEnv
                $removeEntry = $duplicateEntry
            }
            elseif ($duplicateEntry -eq $friendlyName) {
                # duplicateEntry matches Okta name - keep it
                $keepEntry = $duplicateEntry
                $removeEntry = $existingEnv
            }
            else {
                # Neither matches exactly, keep the one closer to friendlyName
                $keepEntry = $existingEnv
                $removeEntry = $duplicateEntry
            }

            Write-Host "    Keeping '$keepEntry' (matches Okta name) and removing '$removeEntry'" -ForegroundColor Gray

            # Merge configuration from removeEntry into keepEntry
            $keep = $config.environments.$keepEntry
            $remove = $config.environments.$removeEntry

            # Preserve better display name, boxes, instances from either entry
            if (-not $keep.displayName -or $keep.displayName -like "*$accountId*") {
                if ($remove.displayName -and $remove.displayName -notlike "*$accountId*") {
                    $keep.displayName = $remove.displayName
                }
            }

            # Merge boxes if the one being removed has more
            if ($remove.boxes.Count -gt $keep.boxes.Count) {
                $keep.boxes = $remove.boxes
            }

            # Merge instances - take any that aren't empty
            if ($remove.PSObject.Properties['instances']) {
                foreach ($instKey in $remove.instances.PSObject.Properties.Name) {
                    $removeValue = $remove.instances.$instKey
                    $keepValue = if ($keep.instances.PSObject.Properties[$instKey]) { $keep.instances.$instKey } else { $null }

                    if ($removeValue -and -not $keepValue) {
                        # Add the property if it doesn't exist
                        if (-not $keep.instances.PSObject.Properties[$instKey]) {
                            $keep.instances | Add-Member -NotePropertyName $instKey -NotePropertyValue $removeValue -Force
                        } else {
                            $keep.instances.$instKey = $removeValue
                        }
                    }
                }
            }

            # Merge actions if the one being removed has more
            if ($remove.actions.Count -gt $keep.actions.Count) {
                $keep.actions = $remove.actions
            }

            # Remove the duplicate entry
            $config.environments.PSObject.Properties.Remove($removeEntry)
            $updatedAccounts += $keepEntry
            $existingEnv = $keepEntry
        }
        # If we found a match by name (without accountId), update it
        elseif ($matchByName) {
            Write-Host "  Updating account $accountId - adding accountId to existing '$matchByName' entry" -ForegroundColor Yellow

            # Add accountId
            $config.environments.$matchByName | Add-Member -NotePropertyName 'accountId' -NotePropertyValue $accountId -Force

            # Add roles if missing
            if (-not $config.environments.$matchByName.PSObject.Properties['availableRoles']) {
                $config.environments.$matchByName | Add-Member -NotePropertyName 'availableRoles' -NotePropertyValue $info.Roles -Force
                $config.environments.$matchByName | Add-Member -NotePropertyName 'preferredRole' -NotePropertyValue $info.Roles[0] -Force
            }

            # Set session duration based on preferred role's max duration
            $preferredRole = $config.environments.$matchByName.preferredRole
            $sessionDuration = "3600"  # Default
            if ($info.RoleMaxDurations.ContainsKey($preferredRole)) {
                $sessionDuration = $info.RoleMaxDurations[$preferredRole].ToString()
            }
            if (-not $config.environments.$matchByName.PSObject.Properties['sessionDuration']) {
                $config.environments.$matchByName | Add-Member -NotePropertyName 'sessionDuration' -NotePropertyValue $sessionDuration -Force
            } else {
                $config.environments.$matchByName.sessionDuration = $sessionDuration
            }

            # Add profile map if missing
            if (-not $config.environments.$matchByName.PSObject.Properties['oktaProfileMap']) {
                $config.environments.$matchByName | Add-Member -NotePropertyName 'oktaProfileMap' -NotePropertyValue @{} -Force
            }

            foreach ($role in $info.Roles) {
                $profileName = $info.Profiles | Where-Object { $_ -match $role } | Select-Object -First 1
                if ($profileName) {
                    $config.environments.$matchByName.oktaProfileMap[$role] = $profileName
                }
            }

            $updatedAccounts += $matchByName
            $existingEnv = $matchByName
        }

        if ($existingEnv -and -not $wrongKeyEnv -and -not $matchByName) {
            # Account exists - check if it needs updating
            $needsUpdate = $false

            # Check for role updates
            $currentRoles = if ($config.environments.$existingEnv.PSObject.Properties['availableRoles']) {
                $config.environments.$existingEnv.availableRoles
            } else {
                @()
            }

            $newRoles = $info.Roles | Where-Object { $_ -notin $currentRoles }

            $removedRoles = @($currentRoles | Where-Object { $_ -notin $info.Roles })
            if ($removedRoles.Count -gt 0) {
                Write-Host "  Updating account $accountId ($existingEnv) - removing roles no longer in Okta: $($removedRoles -join ', ')" -ForegroundColor Yellow
                $needsUpdate = $true
                foreach ($staleRole in $removedRoles) {
                    if ($config.environments.$existingEnv.oktaProfileMap.PSObject.Properties[$staleRole]) {
                        $config.environments.$existingEnv.oktaProfileMap.PSObject.Properties.Remove($staleRole)
                    }
                }
            }

            if ($newRoles.Count -gt 0) {
                Write-Host "  Updating account $accountId ($existingEnv) - adding roles: $($newRoles -join ', ')" -ForegroundColor Yellow
                $needsUpdate = $true
            }

            $allRoles = @($info.Roles | Sort-Object -Unique)
            if (@($currentRoles | Sort-Object -Unique) -join ',' -ne ($allRoles -join ',')) {
                $config.environments.$existingEnv.availableRoles = $allRoles
                $needsUpdate = $true
            }

            if ($config.environments.$existingEnv.preferredRole -notin $allRoles -and $allRoles.Count -gt 0) {
                $config.environments.$existingEnv.preferredRole = $allRoles[0]
                $needsUpdate = $true
            }

            # Always ensure oktaProfileMap exists and has entries for ALL roles
            if (-not $config.environments.$existingEnv.PSObject.Properties['oktaProfileMap']) {
                $config.environments.$existingEnv | Add-Member -NotePropertyName 'oktaProfileMap' -NotePropertyValue @{} -Force
            }

            # Check for missing profile mappings
            $missingMappings = @()
            foreach ($role in $allRoles) {
                $hasMapping = $config.environments.$existingEnv.oktaProfileMap.PSObject.Properties[$role]
                if (-not $hasMapping) {
                    $profileName = $info.Profiles | Where-Object { $_ -match $role } | Select-Object -First 1
                    if ($profileName) {
                        $config.environments.$existingEnv.oktaProfileMap | Add-Member -NotePropertyName $role -NotePropertyValue $profileName -Force
                        $missingMappings += $role
                        $needsUpdate = $true
                    }
                }
            }

            if ($missingMappings.Count -gt 0) {
                Write-Host "  Added missing profile mappings for roles: $($missingMappings -join ', ')" -ForegroundColor Yellow
            }

            # Update display name from Okta friendly name if needed
            $oktaDisplayName = $friendlyName -creplace '([a-z])([A-Z])', '$1 $2' `
                -replace '-', ' ' `
                -replace '\b\w', { $_.Value.ToUpper() }

            $currentDisplayName = if ($config.environments.$existingEnv.PSObject.Properties['displayName']) {
                $config.environments.$existingEnv.displayName
            } else {
                ""
            }

            if ($currentDisplayName -ne $oktaDisplayName) {
                Write-Host "  Updating display name for $existingEnv from '$currentDisplayName' to '$oktaDisplayName'" -ForegroundColor Yellow
                $config.environments.$existingEnv.displayName = $oktaDisplayName
                $needsUpdate = $true
            }

            # Set session duration based on preferred role's max duration
            $preferredRole = $config.environments.$existingEnv.preferredRole
            $sessionDuration = "3600"  # Default
            if ($info.RoleMaxDurations.ContainsKey($preferredRole)) {
                $sessionDuration = $info.RoleMaxDurations[$preferredRole].ToString()
            }

            if (-not $config.environments.$existingEnv.PSObject.Properties['sessionDuration'] -or
                $config.environments.$existingEnv.sessionDuration -ne $sessionDuration) {
                if (-not $config.environments.$existingEnv.PSObject.Properties['sessionDuration']) {
                    $config.environments.$existingEnv | Add-Member -NotePropertyName 'sessionDuration' -NotePropertyValue $sessionDuration -Force
                } else {
                    $config.environments.$existingEnv.sessionDuration = $sessionDuration
                }
                $needsUpdate = $true
            }

            if ($needsUpdate) {
                $updatedAccounts += $existingEnv
            }
            else {
                Write-Host "  Account $accountId ($existingEnv) - already up to date" -ForegroundColor Green
            }
        }
        else {
            # New account - create entry with friendly name
            $envName = $friendlyName
            Write-Host "  New account discovered: $accountId - '$friendlyName' (creating as $envName)" -ForegroundColor Cyan

            # Convert friendly name to display name (capitalize words, add spaces)
            $displayName = $friendlyName -creplace '([a-z])([A-Z])', '$1 $2' `
                -replace '-', ' ' `
                -replace '\b\w', { $_.Value.ToUpper() }

            # Create basic environment entry
            $newEnv = @{
                displayName = $displayName
                region = "us-east-1"
                accountId = $accountId
                availableRoles = $info.Roles
                preferredRole = $info.Roles[0]
                oktaProfileMap = @{}
                defaultRemoteIP = ""
                defaultRemotePort = ""
                defaultLocalPort = ""
                instances = @{
                    "jump-box" = ""
                }
                boxes = @()
                actions = @("instanceManagement")
            }

            # Set session duration based on preferred role's max duration
            $preferredRole = $newEnv.preferredRole
            $sessionDuration = "3600"  # Default
            if ($info.RoleMaxDurations.ContainsKey($preferredRole)) {
                $sessionDuration = $info.RoleMaxDurations[$preferredRole].ToString()
            }
            $newEnv.sessionDuration = $sessionDuration

            # Create profile map
            foreach ($role in $info.Roles) {
                $profileName = $info.Profiles | Where-Object { $_ -match $role } | Select-Object -First 1
                if ($profileName) {
                    $newEnv.oktaProfileMap[$role] = $profileName
                }
            }

            # Add to config
            $config.environments | Add-Member -NotePropertyName $envName -NotePropertyValue $newEnv -Force
            $newAccounts += @{
                Name = $envName
                DisplayName = $displayName
            }
        }
    }

    $discoveredAccountIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($discoveredId in $discoveredAccounts.Keys) {
        [void]$discoveredAccountIds.Add([string]$discoveredId)
    }

    Write-Host ""
    Write-Host "══ Step 5.5: Accounts no longer in Okta sync ══" -ForegroundColor Cyan
    $removedEnvironments = @(Get-StaleAwsConfigEnvironments -ConfigObject $config -DiscoveredAccountIds $discoveredAccountIds)
    $removedEnvironmentNames = @()

    if ($removedEnvironments.Count -eq 0) {
        Write-Host "  No stale account environments in config.json" -ForegroundColor Green
    }
    else {
        Write-Host "  These environments are in config.json but were not returned by Okta:" -ForegroundColor Yellow
        foreach ($stale in $removedEnvironments) {
            Write-Host "    - $($stale.Environment) ($($stale.AccountId)) — $($stale.DisplayName)" -ForegroundColor White
        }
        Write-Host ""
        $removeConfirm = Read-Host "Remove them from config.json and clean okta.yaml references? (Y/n)"
        if ($removeConfirm -notmatch '^[nN]') {
            foreach ($stale in $removedEnvironments) {
                if ($config.environments.PSObject.Properties[$stale.Environment]) {
                    $config.environments.PSObject.Properties.Remove($stale.Environment)
                    Remove-AwsAccountMenuOrderEntriesForEnvironment -ConfigObject $config -EnvironmentKey $stale.Environment
                    $mappingCount = Remove-AwsPromptDirectoryMappingsForAccountId -ConfigObject $config -AccountId $stale.AccountId
                    Write-Host "  ✓ Removed environment: $($stale.Environment) (account $($stale.AccountId), $mappingCount mapping(s))" -ForegroundColor Green
                    $removedEnvironmentNames += $stale.Environment
                    $updatedAccounts += $stale.Environment
                }
            }
        }
        else {
            Write-Host "  Keeping stale environments in config.json" -ForegroundColor Gray
        }
    }

    # Update okta.yaml (idps, roles, and profiles) to match discovered accounts
    Write-Host "`n══ Step 6: Updating okta.yaml ══" -ForegroundColor Cyan
    Write-Host ""

    $oktaYamlContent = Get-Content $oktaYamlPath -Raw

    if ($removedEnvironmentNames.Count -gt 0) {
        Write-Host "Pruning okta.yaml for removed account(s)..." -ForegroundColor Gray
        foreach ($stale in $removedEnvironments) {
            if ($removedEnvironmentNames -contains $stale.Environment) {
                $oktaYamlContent = Remove-OktaYamlDataForAccountId -YamlContent $oktaYamlContent -AccountId $stale.AccountId
                Write-Host "  ✓ Removed okta.yaml entries for account $($stale.AccountId)" -ForegroundColor Green
            }
        }
    }
    $idpsAdded = @()
    $rolesAdded = @()
    $profilesAdded = @()

    # Step 6a: Update IDP section
    Write-Host "Checking IDP section..." -ForegroundColor Gray
    foreach ($accountId in $discoveredAccounts.Keys) {
        $friendlyName = $discoveredAccounts[$accountId].FriendlyName
        $idpArn = "arn:aws:iam::${accountId}:saml-provider/CFA-OKTA-PROD"

        # Check if IDP entry exists
        if ($oktaYamlContent -notmatch [regex]::Escape("`"$idpArn`"")) {
            # Find the idps section and add the entry
            $idpEntry = "`n    `"$idpArn`": `"$friendlyName`""

            # Insert before the roles section
            if ($oktaYamlContent -match '(?s)(  idps:.*?)(  roles:)') {
                $oktaYamlContent = $oktaYamlContent -replace '(  idps:.*?)(  roles:)', "`$1$idpEntry`n`n`$2"
                $idpsAdded += $friendlyName
                Write-Host "  ✓ Added IDP: $friendlyName (account $accountId)" -ForegroundColor Green
            }
        }
    }

    # Step 6b: Update roles section
    Write-Host "Checking roles section..." -ForegroundColor Gray
    foreach ($accountId in $discoveredAccounts.Keys) {
        foreach ($roleName in $discoveredAccounts[$accountId].Roles) {
            $roleArn = "arn:aws:iam::${accountId}:role/${roleName}"

            # Check if role entry exists
            if ($oktaYamlContent -notmatch [regex]::Escape("`"$roleArn`"")) {
                # Normalize role display name
                $displayName = $roleName
                if ($roleName -match '^(admin|Admin)$') {
                    $displayName = "Admin"
                } elseif ($roleName -match '^(devops|DevOps|Devops)$') {
                    $displayName = "devops"
                }

                $roleEntry = "`n    `"$roleArn`": `"$displayName`""

                # Insert before the profiles section
                if ($oktaYamlContent -match '(?s)(  roles:.*?)(  profiles:)') {
                    $oktaYamlContent = $oktaYamlContent -replace '(  roles:.*?)(  profiles:)', "`$1$roleEntry`n`n`$2"
                    $rolesAdded += "$roleName (account $accountId)"
                    Write-Host "  ✓ Added role: $displayName for account $accountId" -ForegroundColor Green
                }
            }
        }
    }

    # Step 6c: Update profiles section
    Write-Host "Checking profiles section..." -ForegroundColor Gray
    $profilesUpdated = @()

    foreach ($accountId in $discoveredAccounts.Keys) {
        $info = $discoveredAccounts[$accountId]
        $friendlyName = $info.FriendlyName

        foreach ($profileName in $info.Profiles) {
            # Extract role from profile name: friendlyname-CFA-OKTA-PROD-RoleName
            if ($profileName -match '-CFA-OKTA-PROD-(.+)$') {
                $roleName = $matches[1]

                # Get max session duration for this role (discovered in Step 3.5)
                $maxDuration = 3600  # Default to 1 hour
                if ($info.RoleMaxDurations.ContainsKey($roleName)) {
                    $maxDuration = $info.RoleMaxDurations[$roleName]
                }

                # Check if profile already exists
                if ($oktaYamlContent -match "(?m)^\s+${profileName}:") {
                    # Profile exists - check if session duration needs updating
                    $profilePattern = "(?ms)(^\s+${profileName}:.*?aws-session-duration:\s*)(\d+)"
                    if ($oktaYamlContent -match $profilePattern) {
                        $currentDuration = $matches[2]
                        if ($currentDuration -ne $maxDuration.ToString()) {
                            # Update session duration
                            $oktaYamlContent = $oktaYamlContent -replace $profilePattern, "`${1}$maxDuration"
                            $profilesUpdated += "$profileName (${currentDuration}s → ${maxDuration}s)"
                            Write-Host "  ✓ Updated profile: $profileName session duration: ${currentDuration}s → ${maxDuration}s" -ForegroundColor Cyan
                        }
                    }
                } else {
                    # Profile doesn't exist - add it
                    # Create profile entry
                    $profileEntry = @"

    ${profileName}:
      aws-iam-idp: "arn:aws:iam::${accountId}:saml-provider/CFA-OKTA-PROD"
      aws-iam-role: "arn:aws:iam::${accountId}:role/${roleName}"
      aws-session-duration: $maxDuration
"@
                    $oktaYamlContent = $oktaYamlContent.TrimEnd() + $profileEntry + "`n"
                    $profilesAdded += $profileName
                    Write-Host "  ✓ Added profile: $profileName (${maxDuration}s session)" -ForegroundColor Green
                }
            }
        }
    }

    # Save changes if any were made
    $totalChanges = $idpsAdded.Count + $rolesAdded.Count + $profilesAdded.Count + $profilesUpdated.Count + $removedEnvironmentNames.Count
    if ($totalChanges -gt 0) {
        Write-Host ""
        Write-Host "Saving changes to okta.yaml..." -ForegroundColor Yellow
        Set-Content -Path $oktaYamlPath -Value $oktaYamlContent -Encoding UTF8
        Write-Host "✓ Okta.yaml updated:" -ForegroundColor Green
        if ($idpsAdded.Count -gt 0) {
            Write-Host "  - Added $($idpsAdded.Count) IDP mapping(s)" -ForegroundColor Cyan
        }
        if ($rolesAdded.Count -gt 0) {
            Write-Host "  - Added $($rolesAdded.Count) role(s)" -ForegroundColor Cyan
        }
        if ($profilesAdded.Count -gt 0) {
            Write-Host "  - Added $($profilesAdded.Count) profile(s)" -ForegroundColor Cyan
        }
        if ($profilesUpdated.Count -gt 0) {
            Write-Host "  - Updated $($profilesUpdated.Count) profile(s) with new session durations" -ForegroundColor Cyan
        }
    } else {
        Write-Host "  No changes needed in okta.yaml - all sections are up to date" -ForegroundColor Green
    }

    Write-Host ""
    Write-Host "══ Step 7: Discovering terraform directories (AWS prompt mappings) ══" -ForegroundColor Cyan
    $terraformMappingUpdates = Update-AwsPromptDirectoryMappingsFromDevTree -ConfigObject $config
    if ($terraformMappingUpdates.Count -eq 0) {
        Write-Host "  No new terraform directory mappings found under paths.devRoot" -ForegroundColor Green
    }

    # Save updated config.json
    if ($newAccounts.Count -gt 0 -or $updatedAccounts.Count -gt 0 -or $terraformMappingUpdates.Count -gt 0 -or $removedEnvironmentNames.Count -gt 0) {
        Write-Host ""
        Write-Host "Saving changes to config.json..." -ForegroundColor Yellow

        # Remove the old menu-based persistence for AWS accounts (no longer used)
        if ($config.PSObject.Properties['menus'] -and
            $config.menus.PSObject.Properties['Select AWS Account/Environment']) {
            $config.menus.PSObject.Properties.Remove('Select AWS Account/Environment')
            Write-Host "  - Removed deprecated AWS account menu data" -ForegroundColor Gray
        }

        $config | ConvertTo-Json -Depth 10 | Set-Content $configPath -Encoding UTF8
        Write-Host "✓ Config.json updated" -ForegroundColor Green

        Write-Host ""
        Write-Host "═══════════════════════════════════════════" -ForegroundColor Green
        Write-Host "Summary of Changes:" -ForegroundColor Yellow
        if ($newAccounts.Count -gt 0) {
            Write-Host "  New Accounts Added: $($newAccounts.Count)" -ForegroundColor Cyan
            foreach ($acc in $newAccounts) {
                Write-Host "    - $($acc.DisplayName) ($($acc.Name))" -ForegroundColor White
            }
        }
        if ($updatedAccounts.Count -gt 0) {
            Write-Host "  Accounts Updated: $($updatedAccounts.Count)" -ForegroundColor Cyan
            foreach ($acc in $updatedAccounts) {
                Write-Host "    - $acc" -ForegroundColor White
            }
        }
        if ($removedEnvironmentNames.Count -gt 0) {
            Write-Host "  Environments Removed: $($removedEnvironmentNames.Count)" -ForegroundColor Cyan
            foreach ($acc in $removedEnvironmentNames) {
                Write-Host "    - $acc" -ForegroundColor White
            }
        }
        if ($terraformMappingUpdates.Count -gt 0) {
            Write-Host "  Prompt directory mappings added/updated: $($terraformMappingUpdates.Count)" -ForegroundColor Cyan
            foreach ($path in $terraformMappingUpdates) {
                Write-Host "    - $path" -ForegroundColor White
            }
        }
        Write-Host "═══════════════════════════════════════════" -ForegroundColor Green
        Write-Host ""

        # Reload configuration
        Update-ScriptConfiguration

        Write-Host "✓ Account list has been updated and reloaded!" -ForegroundColor Green
        Write-Host ""
    }
    else {
        if ($terraformMappingUpdates.Count -gt 0) {
            Write-Host "Account definitions were already up to date; prompt directory mappings were updated." -ForegroundColor Green
        } else {
            Write-Host "No changes needed - all accounts are up to date." -ForegroundColor Green
        }
        Write-Host ""
    }

    Invoke-StandardPause
}

function Get-AwsAccountMenuItems {
    <#
    .SYNOPSIS
    Builds the menu items for the "Select AWS Account/Environment" menu from $script:Config.

    .DESCRIPTION
    Reads the current $script:Config.environments, applies saved ordering and custom names,
    and appends the manual-login and Okta sync entries. Called each time the menu is shown
    so that config changes (e.g. after an Okta sync) appear without restarting the app.
    #>
    # Helper function to create a menu item for an environment+role
    function New-AwsAccountMenuItem {
        param($envKey, $env, $role = $null)

        $friendlyName = $envKey
        $accountId = if ($env.PSObject.Properties['accountId']) { $env.accountId } else { "" }

        # Check for custom display name first
        $customName = Get-AwsAccountCustomName -Environment $envKey -Role $role

        if ($customName) {
            # Use custom name as-is
            $displayText = $customName
        } else {
            # Build default display text
            if ($role) {
                $displayText = if ($accountId) {
                    "$friendlyName ($accountId) - Role: $role"
                } else {
                    "$friendlyName - Role: $role"
                }
            } else {
                $displayText = if ($accountId) {
                    "$friendlyName ($accountId)"
                } else {
                    $env.displayName
                }
            }
        }

        return @{
            Text = $displayText
            HighlightPos = 0
            HighlightChar = $friendlyName[0]
            Environment = $envKey
            Region = $env.region
            Role = $role
        }
    }

    # Build a hashtable for quick lookup of all items by env:role key
    $allItemsLookup = @{}
    $specialItems = @()

    foreach ($envKey in $script:Config.environments.PSObject.Properties.Name) {
        $env = $script:Config.environments.$envKey

        if (Test-AwsEnvironmentExcludedFromAccountMenu -EnvKey $envKey -EnvConfig $env) {
            if ($envKey -eq "manual" -and $script:Config.aws.PSObject.Properties['includeManualAccountMenuItem'] -and $script:Config.aws.includeManualAccountMenuItem) {
                $customName = Get-AwsAccountCustomName -Environment $envKey -Role $null
                $specialItems += @{
                    Text = if ($customName) { $customName } else { $env.displayName }
                    HighlightPos = $env.highlightPos
                    HighlightChar = $env.highlightChar
                    Environment = $envKey
                    Region = $env.region
                    Role = $null
                }
            }
            continue
        }

        # Check if account has multiple roles
        if ($env.PSObject.Properties['availableRoles'] -and $env.availableRoles.Count -gt 0) {
            # Create a menu item for each role
            foreach ($role in $env.availableRoles) {
                $item = New-AwsAccountMenuItem -envKey $envKey -env $env -role $role
                $lookupKey = "${envKey}:${role}"
                $allItemsLookup[$lookupKey] = $item
            }
        } else {
            # No roles defined - create single item with account name
            $item = New-AwsAccountMenuItem -envKey $envKey -env $env
            $lookupKey = $envKey
            $allItemsLookup[$lookupKey] = $item
        }
    }

    # Build the final menu in the correct order
    $accountItems = @()
    $savedOrder = Get-AwsAccountMenuOrder

    if ($savedOrder) {
        # Use saved order
        foreach ($key in $savedOrder) {
            if ($allItemsLookup.ContainsKey($key)) {
                $accountItems += $allItemsLookup[$key]
                # Remove from lookup so we can add any new items at the end
                $allItemsLookup.Remove($key)
            }
        }

        # Add any new items that weren't in the saved order (sorted alphabetically)
        if ($allItemsLookup.Count -gt 0) {
            $newItems = $allItemsLookup.Values | Sort-Object -Property { $_['Text'] }
            $accountItems += $newItems
        }
    } else {
        # No saved order - use default alphabetical sort
        $accountItems = $allItemsLookup.Values | Sort-Object -Property { $_['Text'] }
    }

    # Add special items at the end
    $accountItems += $specialItems

    $iamMaxSessionLabel = Format-AwsSessionDurationLabel -Seconds (Get-IamMaxSessionDurationTargetSeconds)

    # Add sync option at the very end
    $accountItems += @{
        Text = "═══ Sync AWS Accounts from Okta ═══"
        HighlightPos = 0
        HighlightChar = "S"
        Environment = "sync"
        Region = ""
        Role = $null
    }
    $accountItems += @{
        Text = "═══ Raise IAM role max session ($iamMaxSessionLabel) ═══"
        HighlightPos = 0
        HighlightChar = "R"
        Environment = "iamMaxSessionDuration"
        Region = ""
        Role = $null
    }

    # Comma operator preserves the array when it has a single element
    return , @($accountItems)
}

function Show-AwsAccountMenu {
    do {
        # Rebuild items every iteration so config changes made by the Okta sync
        # (or any other edit) are reflected without restarting the app
        $accountItems = Get-AwsAccountMenuItems

        $choice = Show-ArrowMenu -MenuItems $accountItems -Title "Select AWS Account/Environment"

        if ($choice -eq -1) {
            Write-Host "Returning to Main Menu..." -ForegroundColor Cyan
            return
        }

        $selectedAccount = $accountItems[$choice]

        if ($selectedAccount.Environment -eq "sync") {
            Sync-AwsAccountsFromOkta
            # Continue loop to return to AWS menu after sync
            continue
        }
        elseif ($selectedAccount.Environment -eq "iamMaxSessionDuration") {
            Invoke-UpdateIamRoleMaxSessionDurations
            continue
        }
        elseif ($selectedAccount.Environment -eq "manual") {
            Start-ManualAwsLogin
            # Continue loop to return to AWS menu after manual login
            continue
        }
        else {
            # Pass the role to the login function
            Start-AwsLoginForAccount -Environment $selectedAccount.Environment -Region $selectedAccount.Region -PreselectedRole $selectedAccount.Role
            # Continue loop to return to AWS menu after authentication/actions
            continue
        }
    } while ($true)
}

function Start-CommandPrompt {
    Write-Host "Dropping to command prompt. Type 'exit' to return." -ForegroundColor Yellow
    Invoke-Expression "pwsh -noe -wd '$PSScriptRoot'"
}

function Get-CurrentInstanceId {
    param([string]$InstanceType = "jump-box")

    # Check if there's a per-account override set
    if ($global:currentAwsEnvironment -and $global:accountDefaultInstances.ContainsKey($global:currentAwsEnvironment)) {
        $accountDefault = $global:accountDefaultInstances[$global:currentAwsEnvironment]
        if ($accountDefault.ContainsKey($InstanceType)) {
            return $accountDefault[$InstanceType]
        }
    }

    # Otherwise fall back to configuration - build configs inline
    $configs = @{}

    # Build configurations from JSON config
    foreach ($envKey in $script:Config.environments.PSObject.Properties.Name) {
        $env = $script:Config.environments.$envKey
        $configs[$envKey] = @{}

        foreach ($instanceKey in $env.instances.PSObject.Properties.Name) {
            $configs[$envKey][$instanceKey] = $env.instances.$instanceKey
        }
    }

    # Add default fallback
    $configs["default"] = @{
        "jump-box" = $script:Config.defaultConnection.instance
    }

    # Use the built configs
    if ($global:currentAwsEnvironment -and $configs.ContainsKey($global:currentAwsEnvironment)) {
        $envConfig = $configs[$global:currentAwsEnvironment]
        if ($envConfig.ContainsKey($InstanceType)) {
            return $envConfig[$InstanceType]
        } else {
            # Default to first available instance in environment
            return $envConfig.Values | Select-Object -First 1
        }
    } else {
        return $configs["default"]["jump-box"]
    }
}

function Get-CurrentDefaultRemoteIP {
    # Get the default RemoteIP from the current environment's config
    if ($global:currentAwsEnvironment -and $script:Config.environments.PSObject.Properties[$global:currentAwsEnvironment]) {
        $envConfig = $script:Config.environments.$global:currentAwsEnvironment
        if ($envConfig.defaultRemoteIP) {
            return $envConfig.defaultRemoteIP
        }
    }
    return $null
}

function Start-AlohaRemoteAccess {
    Write-Host "`n╔════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  ALOHA REMOTE ACCESS                       ║" -ForegroundColor Cyan
    Write-Host "╚════════════════════════════════════════════╝`n" -ForegroundColor Cyan

    # Display current instance settings using the shared function (without pause)
    Write-Host "Current Instance Settings:" -ForegroundColor Cyan
    Write-Host "  Environment: $global:currentAwsEnvironment" -ForegroundColor White
    Write-Host "  Region: $global:currentAwsRegion" -ForegroundColor White

    # Get default instance ID and name
    $defaultInstanceId = Get-CurrentInstanceId
    if ($defaultInstanceId) {
        $defaultInstanceName = Get-InstanceNameById -InstanceId $defaultInstanceId
        if ($defaultInstanceName) {
            Write-Host "  Instance ID: $defaultInstanceId ($defaultInstanceName)" -ForegroundColor White
        } else {
            Write-Host "  Instance ID: $defaultInstanceId" -ForegroundColor White
        }
    } else {
        Write-Host "  Instance ID: (not configured)" -ForegroundColor DarkGray
    }

    # Get current configuration
    $envConfig = $script:Config.environments.$global:currentAwsEnvironment

    # Display remote host configuration if available
    Write-Host ""
    Write-Host "Default Remote Host Info:" -ForegroundColor Cyan

    # Get remote host instance ID
    $remoteHostInstanceId = ""
    if ($envConfig.instances.PSObject.Properties['remote-host']) {
        $remoteHostInstanceId = $envConfig.instances.'remote-host'
    }

    $hasConfig = $false
    if ($remoteHostInstanceId) {
        $remoteHostInstanceName = Get-InstanceNameById -InstanceId $remoteHostInstanceId
        if ($remoteHostInstanceName) {
            Write-Host "  Remote Host Instance ID: $remoteHostInstanceId ($remoteHostInstanceName)" -ForegroundColor White
        } else {
            Write-Host "  Remote Host Instance ID: $remoteHostInstanceId" -ForegroundColor White
        }
        $hasConfig = $true
    } else {
        Write-Host "  Remote Host Instance ID: (not configured)" -ForegroundColor DarkGray
    }

    $remoteIP = if ($envConfig.PSObject.Properties['defaultRemoteIP']) { $envConfig.defaultRemoteIP } else { "" }
    $remotePort = if ($envConfig.PSObject.Properties['defaultRemotePort']) { $envConfig.defaultRemotePort } else { "" }
    $localPort = if ($envConfig.PSObject.Properties['defaultLocalPort']) { $envConfig.defaultLocalPort } else { "" }

    if ($remoteIP) {
        Write-Host "  Remote IP: $remoteIP" -ForegroundColor White
    } else {
        Write-Host "  Remote IP: (not configured)" -ForegroundColor DarkGray
    }

    if ($remotePort) {
        Write-Host "  Remote Port: $remotePort" -ForegroundColor White
    } else {
        Write-Host "  Remote Port: (not configured)" -ForegroundColor DarkGray
    }

    if ($localPort) {
        Write-Host "  Local Port: $localPort" -ForegroundColor White
    } else {
        Write-Host "  Local Port: (not configured)" -ForegroundColor DarkGray
    }

    Write-Host ""

    # Check if configuration exists
    if (-not $hasConfig -or -not $remoteIP -or -not $remotePort -or -not $localPort) {
        Write-Host "Remote host configuration is incomplete." -ForegroundColor Yellow
        Write-Host "You need to set the default remote host info first." -ForegroundColor Yellow
        Write-Host ""
        $configure = Read-Host "Configure remote host settings now? (Y/n)"
        if ($configure.ToLower() -ne "n") {
            Set-DefaultRemoteHostInfo
            # Restart this function to show updated settings
            Start-AlohaRemoteAccess
            return
        } else {
            Write-Host "Cannot proceed without remote host configuration." -ForegroundColor Red
    Invoke-StandardPause
            return
        }
    }

    # Prompt to use current settings or modify
    $useSettings = Read-Host "Use these settings? (Y/n/m to modify)"

    if ($useSettings.ToLower() -eq "n") {
        Write-Host "Aloha remote access cancelled." -ForegroundColor Yellow
    Invoke-StandardPause
        return
    }

    if ($useSettings.ToLower() -eq "m") {
        Write-Host ""
        Set-DefaultRemoteHostInfo
        # Restart this function to show updated settings
        Start-AlohaRemoteAccess
        return
    }

    # Set global variables for aloha connection
    # Use the default instance ID for SSM connection, and remote IP for port forwarding target
    $global:awsInstance = $defaultInstanceId
    $global:remoteIP = $remoteIP
    $global:remotePort = $remotePort
    $global:localPort = $localPort

    # Ask if this is an RDP connection (default to Yes)
    Write-Host ""
    $isRdp = Read-Host "Is this an RDP connection? (Y/n)"
    $isRdpBool = $isRdp.ToLower() -ne "n"

    # Start the Aloha connection
    Start-AlohaConnection -IsRdp $isRdpBool
}

function Show-InstanceManagementMenu {
    # Define default menu
    $defaultMenu = @(
        (New-MenuAction "List Running Instances" { Get-RunningInstances }),
        (New-MenuAction "Change AWS Region" { Invoke-ChangeAwsRegion }),
        (New-MenuAction "Set Default Instance ID" { Set-DefaultInstanceId }),
        (New-MenuAction "Set Default Remote Host Info" { Set-DefaultRemoteHostInfo }),
        (New-MenuAction "View Current Instance Settings" { Show-CurrentInstanceSettings }),
        (New-MenuAction "Test Instance Connectivity" { Test-InstanceConnectivity }),
        (New-MenuAction "Get VPN Connections" { Get-VpnConnections }),
        (New-MenuAction "Aloha Remote Access" { Start-AlohaRemoteAccess })
    )

    # Load menu from config (or use default if not customized)
    $instanceItems = Get-MenuFromConfig -MenuTitle "Instance Management" -DefaultMenuItems $defaultMenu

    do {
        # Build AWS context header
        $headerLines = @()
        if ($global:currentAwsEnvironment -and $global:currentAwsRegion) {
            $accountInfo = ""

            # Try to get account ID from config
            if ($script:Config.environments.$global:currentAwsEnvironment.PSObject.Properties['accountId']) {
                $accountId = $script:Config.environments.$global:currentAwsEnvironment.accountId
                $accountInfo = "$global:currentAwsEnvironment (Account: $accountId) - Region: $global:currentAwsRegion"
            } else {
                $accountInfo = "$global:currentAwsEnvironment - Region: $global:currentAwsRegion"
            }

            # Use ANSI color codes for header (yellow text)
            $headerLines += "`e[33mAWS Context: $accountInfo`e[0m"
            $headerLines += ""  # Blank line for spacing
        }

        $choice = Show-ArrowMenu -MenuItems $instanceItems -Title "Instance Management" -HeaderLines $headerLines

        if ($choice -eq -1) {
            return
        }

        # Execute the selected action
        $selectedAction = $instanceItems[$choice]
        & $selectedAction.Action

    } while ($true)
}

function Get-Ec2InstanceInfo {
    param(
        [string]$InstanceId = $null,
        [string]$State = "running",
        [string]$Title = "EC2 Instances"
    )

    Write-Host "Getting $Title..." -ForegroundColor Cyan
    Write-Host ""

    # Build profile parameter using the stored AWS profile name
    $profileParam = if ($global:currentAwsProfile) {
        "--profile $global:currentAwsProfile"
    } else {
        ""
    }

    # Check if credentials are still valid using the correct profile
    try {
        $credCheckCmd = "aws sts get-caller-identity $profileParam 2>&1"
        $null = Invoke-Expression $credCheckCmd
        if ($LASTEXITCODE -ne 0) {
            Write-Host "AWS credentials have expired or are invalid." -ForegroundColor Red
            Write-Host "Please re-authenticate using 'Change AWS Account' option." -ForegroundColor Yellow
    Invoke-StandardPause
            return
        }
    }
    catch {
        Write-Host "Unable to verify AWS credentials." -ForegroundColor Red
    Invoke-StandardPause
        return
    }

    try {
        Write-Host "$Title`:" -ForegroundColor Green

        # Display current AWS account context
        if ($global:currentAwsEnvironment -and $global:currentAwsRegion) {
            $accountInfo = ""

            # Try to get account ID from config
            if ($script:Config.environments.$global:currentAwsEnvironment.PSObject.Properties['accountId']) {
                $accountId = $script:Config.environments.$global:currentAwsEnvironment.accountId
                $accountInfo = "$global:currentAwsEnvironment (Account: $accountId) - Region: $global:currentAwsRegion"
            } else {
                $accountInfo = "$global:currentAwsEnvironment - Region: $global:currentAwsRegion"
            }

            Write-Host "AWS Context: $accountInfo" -ForegroundColor Yellow
        }

        # Get the default instance ID for highlighting
        $defaultInstanceId = Get-CurrentInstanceId

        # Capture AWS output
        $awsOutput = if ($InstanceId) {
            # Get specific instance
            Invoke-Expression "aws ec2 describe-instances $profileParam --instance-ids $InstanceId --query 'Reservations[0].Instances[0].[InstanceId,State.Name,Tags[?Key==``Name``].Value|[0],PrivateIpAddress,InstanceType]' --output table" 2>&1 | Out-String
        } else {
            # Get all instances with optional state filter
            if ($State -eq "all") {
                Invoke-Expression "aws ec2 describe-instances $profileParam --query 'Reservations[].Instances[].[InstanceId,Tags[?Key==``Name``].Value|[0],State.Name,PrivateIpAddress,InstanceType]' --output table" 2>&1 | Out-String
            } else {
                Invoke-Expression "aws ec2 describe-instances $profileParam --filters 'Name=instance-state-name,Values=$State' --query 'Reservations[].Instances[].[InstanceId,Tags[?Key==``Name``].Value|[0],State.Name,PrivateIpAddress,InstanceType]' --output table" 2>&1 | Out-String
            }
        }

        if ($LASTEXITCODE -ne 0) {
            # Show the output (likely contains error message)
            Write-Host $awsOutput
            if ($InstanceId) {
                Write-Host "Instance not found or not accessible." -ForegroundColor Red
            } else {
                Write-Host "No instances found or unable to retrieve instances." -ForegroundColor Yellow
            }
        } else {
            # Parse and display the output with highlighting and markers
            $defaultRemoteIP = Get-CurrentDefaultRemoteIP
            $lines = $awsOutput -split "`n"
            foreach ($line in $lines) {
                # Skip empty lines
                if ([string]::IsNullOrWhiteSpace($line)) { continue }

                # Check if this line contains the default instance ID or remote IP
                $hasDefaultInstance = $line -match $defaultInstanceId
                $hasDefaultHost = $defaultRemoteIP -and $line -match [regex]::Escape($defaultRemoteIP)

                # Add markers
                if ($hasDefaultInstance -and $hasDefaultHost) {
                    Write-Host "*+ $line" -ForegroundColor Yellow
                } elseif ($hasDefaultInstance) {
                    Write-Host "*  $line" -ForegroundColor Yellow
                } elseif ($hasDefaultHost) {
                    Write-Host "+  $line" -ForegroundColor Cyan
                } else {
                    Write-Host "   $line"
                }
            }
            # Add legend closer to the table
            Write-Host "   Legend: * = Default Instance | + = Default Host | *+ = Both" -ForegroundColor DarkGray
        }
    }
    catch {
        Write-Host "Error retrieving instances: $($_.Exception.Message)" -ForegroundColor Red
    }

    Write-Host ""
    Invoke-StandardPause
}

function Get-RunningInstances {
    Get-Ec2InstanceInfo -State "running" -Title "Running EC2 Instances"
}

function Get-Ec2InstancesData {
    param(
        [string]$State = "running"
    )

    # Build profile parameter using the stored AWS profile name
    $profileParam = if ($global:currentAwsProfile) {
        "--profile $global:currentAwsProfile"
    } else {
        ""
    }

    # Check if credentials are still valid using the correct profile
    try {
        $credCheckCmd = "aws sts get-caller-identity $profileParam 2>&1"
        $null = Invoke-Expression $credCheckCmd
        if ($LASTEXITCODE -ne 0) {
            Write-Host "AWS credentials have expired or are invalid." -ForegroundColor Red
            Write-Host "Please re-authenticate using 'Change AWS Account' option." -ForegroundColor Yellow
            return @()
        }
    }
    catch {
        Write-Host "Unable to verify AWS credentials." -ForegroundColor Red
        return @()
    }

    try {
        # Get instances as JSON for parsing
        $jsonOutput = if ($State -eq "all") {
            Invoke-Expression "aws ec2 describe-instances $profileParam --query 'Reservations[].Instances[].[InstanceId,Tags[?Key==``Name``].Value|[0],State.Name,PrivateIpAddress,InstanceType]' --output json" 2>&1
        } else {
            Invoke-Expression "aws ec2 describe-instances $profileParam --filters 'Name=instance-state-name,Values=$State' --query 'Reservations[].Instances[].[InstanceId,Tags[?Key==``Name``].Value|[0],State.Name,PrivateIpAddress,InstanceType]' --output json" 2>&1
        }

        if ($LASTEXITCODE -ne 0) {
            Write-Host "Error retrieving instances from AWS." -ForegroundColor Red
            return @()
        }

        # Parse JSON and convert to objects
        $rawData = $jsonOutput | ConvertFrom-Json
        $instances = @()

        # Handle case where there's only one instance (rawData is a single array, not array of arrays)
        if ($rawData -and $rawData[0] -is [string]) {
            # Single instance - $rawData is the instance array itself
            $instances += [PSCustomObject]@{
                InstanceId = $rawData[0]
                Name = if ($rawData[1]) { $rawData[1] } else { "(no name)" }
                State = $rawData[2]
                PrivateIpAddress = $rawData[3]
                InstanceType = $rawData[4]
            }
        } else {
            # Multiple instances - iterate over array of arrays
            foreach ($item in $rawData) {
                $instances += [PSCustomObject]@{
                    InstanceId = $item[0]
                    Name = if ($item[1]) { $item[1] } else { "(no name)" }
                    State = $item[2]
                    PrivateIpAddress = $item[3]
                    InstanceType = $item[4]
                }
            }
        }

        return $instances
    }
    catch {
        Write-Host "Error parsing instance data: $($_.Exception.Message)" -ForegroundColor Red
        return @()
    }
}

function Select-Ec2Instance {
    param(
        [string]$State = "running",
        [string]$Title = "Select EC2 Instance"
    )

    Write-Host "Getting instances..." -ForegroundColor Cyan
    $instances = Get-Ec2InstancesData -State $State

    if ($instances.Count -eq 0) {
        Write-Host "No instances found." -ForegroundColor Yellow
    Invoke-StandardPause
        return $null
    }

    # Build header lines for display in menu
    $headerLines = @()

    # Add AWS account context to header
    if ($global:currentAwsEnvironment -and $global:currentAwsRegion) {
        $accountInfo = ""

        # Try to get account ID from config
        if ($script:Config.environments.$global:currentAwsEnvironment.PSObject.Properties['accountId']) {
            $accountId = $script:Config.environments.$global:currentAwsEnvironment.accountId
            $accountInfo = "$global:currentAwsEnvironment (Account: $accountId) - Region: $global:currentAwsRegion"
        } else {
            $accountInfo = "$global:currentAwsEnvironment - Region: $global:currentAwsRegion"
        }

        # Use ANSI color codes for yellow text
        $yellowCode = "`e[93m"
        $resetCode = "`e[0m"
        $headerLines += "${yellowCode}AWS Context: $accountInfo${resetCode}"
    }

    # Add legend to header
    $grayCode = "`e[90m"
    $resetCode = "`e[0m"
    $headerLines += "${grayCode}   Legend: * = Default Instance | + = Default Host | *+ = Both${resetCode}"

    # Get defaults for highlighting
    $defaultInstanceId = Get-CurrentInstanceId
    $defaultRemoteIP = Get-CurrentDefaultRemoteIP

    # Create menu items from instances - using simple strings for Show-ArrowMenu
    $menuItems = @()
    foreach ($instance in $instances) {
        $displayText = "$($instance.InstanceId) | $($instance.Name) | $($instance.PrivateIpAddress) | $($instance.State) | $($instance.InstanceType)"

        # Determine if this is a default (for visual indicator)
        $isDefaultInstance = $instance.InstanceId -eq $defaultInstanceId
        $isDefaultIP = $defaultRemoteIP -and $instance.PrivateIpAddress -eq $defaultRemoteIP

        if ($isDefaultInstance -and $isDefaultIP) {
            $displayText = "*+ $displayText"
        } elseif ($isDefaultInstance) {
            $displayText = "*  $displayText"
        } elseif ($isDefaultIP) {
            $displayText = "+  $displayText"
        } else {
            $displayText = "   $displayText"
        }

        $menuItems += $displayText
    }

    # Add "None" option at the end
    $menuItems += "<None - No Instance Configured>"

    $choice = Show-ArrowMenu -MenuItems $menuItems -Title $Title -HeaderLines $headerLines

    if ($choice -eq -1) {
        # User pressed Q - return a special marker to indicate cancellation
        return @{ Cancelled = $true }
    }

    # If user selected "None" (last item), return null
    if ($choice -eq $menuItems.Count - 1) {
        return $null
    }

    return $instances[$choice]
}

function Set-DefaultInstanceId {
    $currentDefault = Get-CurrentInstanceId
    Write-Host "Current default instance for $global:currentAwsEnvironment`: $currentDefault" -ForegroundColor Cyan
    Write-Host ""

    # Use interactive selection
    $selectedInstance = Select-Ec2Instance -State "running" -Title "Select Default Instance"

    # Check if user cancelled (pressed Q)
    if ($selectedInstance -is [hashtable] -and $selectedInstance.Cancelled) {
        Write-Host "Selection cancelled - no changes made." -ForegroundColor Yellow
    Invoke-StandardPause
        return
    }

    if (-not $selectedInstance) {
        Write-Host "Selected: None" -ForegroundColor Yellow
        $newInstanceId = $null
    } else {
        $newInstanceId = $selectedInstance.InstanceId
        Write-Host ""
        Write-Host "Selected: $newInstanceId ($($selectedInstance.Name) - $($selectedInstance.PrivateIpAddress))" -ForegroundColor Cyan
    }

    Write-Host ""

    # Store per-account default instance in config
    $configPath = Join-Path $PSScriptRoot "config.json"
    $config = Get-Content $configPath -Raw | ConvertFrom-Json

    # Ensure the environment exists in config
    if (-not $config.environments.$global:currentAwsEnvironment) {
        Write-Host "Error: Environment '$global:currentAwsEnvironment' not found in config." -ForegroundColor Red
    Invoke-StandardPause
        return
    }

    # Update the instances.jump-box value (set to null or empty if none selected)
    if ($newInstanceId) {
        $config.environments.$global:currentAwsEnvironment.instances.'jump-box' = $newInstanceId
    } else {
        $config.environments.$global:currentAwsEnvironment.instances.'jump-box' = ""
    }

    # Save back to config.json with proper formatting
    $config | ConvertTo-Json -Depth 10 | Set-Content $configPath -Encoding UTF8

    # Reload configuration to pick up changes
    Update-ScriptConfiguration

    # Also update the in-memory cache for immediate effect
    if (-not $global:accountDefaultInstances.ContainsKey($global:currentAwsEnvironment)) {
        $global:accountDefaultInstances[$global:currentAwsEnvironment] = @{}
    }

    if ($newInstanceId) {
        $global:accountDefaultInstances[$global:currentAwsEnvironment]["jump-box"] = $newInstanceId
        Write-Host "✓ Updated default instance for account '$global:currentAwsEnvironment' to: $newInstanceId" -ForegroundColor Green
    } else {
        $global:accountDefaultInstances[$global:currentAwsEnvironment]["jump-box"] = ""
        Write-Host "✓ Cleared default instance for account '$global:currentAwsEnvironment'" -ForegroundColor Green
    }

    Write-Host "✓ Changes saved to config.json" -ForegroundColor Green
    Write-Host ""

    Invoke-StandardPause
}

function Set-DefaultRemoteHostInfo {
    Write-Host "Set Default Remote Host Information for $global:currentAwsEnvironment" -ForegroundColor Cyan
    Write-Host ""

    # Step 1: Select an EC2 instance
    Write-Host "Step 1: Select the EC2 instance to connect through" -ForegroundColor Yellow
    $selectedInstance = Select-Ec2Instance -State "running" -Title "Select Instance for Remote Connection"

    # Check if user cancelled (pressed Q)
    if ($selectedInstance -is [hashtable] -and $selectedInstance.Cancelled) {
        Write-Host "Selection cancelled - no changes made." -ForegroundColor Yellow
    Invoke-StandardPause
        return
    }

    if (-not $selectedInstance) {
        Write-Host "Selected: None - Clearing remote host configuration" -ForegroundColor Yellow
        $newInstanceId = ""
        $newRemoteIP = ""
        $newRemotePort = ""
        $newLocalPort = ""

        Write-Host ""
        $confirm = Read-Host "Clear all remote host settings for this account? (y/N)"
        if ($confirm.ToLower() -ne "y") {
            Write-Host "Configuration not changed." -ForegroundColor Yellow
    Invoke-StandardPause
            return
        }
    } else {
        $newInstanceId = $selectedInstance.InstanceId
        $newRemoteIP = $selectedInstance.PrivateIpAddress

        Write-Host ""
        Write-Host "Selected Instance: $newInstanceId ($($selectedInstance.Name))" -ForegroundColor Green
        Write-Host "Using Instance IP: $newRemoteIP" -ForegroundColor Cyan
        Write-Host ""

        # Step 2: Prompt for Remote Port
        Write-Host "Step 2: Enter Remote Port" -ForegroundColor Yellow

        # Get current remote port from config
        $envConfig = $script:Config.environments.$global:currentAwsEnvironment
        $currentRemotePort = if ($envConfig.PSObject.Properties['defaultRemotePort']) { $envConfig.defaultRemotePort } else { "" }

        if ($currentRemotePort) {
            $newRemotePort = Read-Host "Enter Remote Port [$currentRemotePort]"
        } else {
            $newRemotePort = Read-Host "Enter Remote Port"
        }
        if ([string]::IsNullOrWhiteSpace($newRemotePort)) {
            $newRemotePort = if ($currentRemotePort) { $currentRemotePort } else { "3389" }
        }

        # Step 3: Prompt for Local Port
        Write-Host ""
        Write-Host "Step 3: Enter Local Port" -ForegroundColor Yellow

        # Get current local port from config
        $currentLocalPort = if ($envConfig.PSObject.Properties['defaultLocalPort']) { $envConfig.defaultLocalPort } else { "" }

        if ($currentLocalPort) {
            $newLocalPort = Read-Host "Enter Local Port [$currentLocalPort]"
        } else {
            $newLocalPort = Read-Host "Enter Local Port"
        }
        if ([string]::IsNullOrWhiteSpace($newLocalPort)) {
            $newLocalPort = if ($currentLocalPort) { $currentLocalPort } else { "8388" }
        }

        # Summary
        Write-Host ""
        Write-Host "═══════════════════════════════════════════" -ForegroundColor Cyan
        Write-Host "Configuration Summary:" -ForegroundColor Yellow
        Write-Host "  Environment: $global:currentAwsEnvironment" -ForegroundColor White
        Write-Host "  Instance ID: $newInstanceId" -ForegroundColor White
        Write-Host "  Instance Name: $($selectedInstance.Name)" -ForegroundColor White
        Write-Host "  Remote IP: $newRemoteIP" -ForegroundColor White
        Write-Host "  Remote Port: $newRemotePort" -ForegroundColor White
        Write-Host "  Local Port: $newLocalPort" -ForegroundColor White
        Write-Host "═══════════════════════════════════════════" -ForegroundColor Cyan
        Write-Host ""

        $confirm = Read-Host "Save this configuration? (Y/n)"
        if ($confirm.ToLower() -eq "n") {
            Write-Host "Configuration not saved." -ForegroundColor Yellow
    Invoke-StandardPause
            return
        }
    }

    # Store configuration in config.json
    $configPath = Join-Path $PSScriptRoot "config.json"
    $config = Get-Content $configPath -Raw | ConvertFrom-Json

    # Ensure the environment exists in config
    if (-not $config.environments.$global:currentAwsEnvironment) {
        Write-Host "Error: Environment '$global:currentAwsEnvironment' not found in config." -ForegroundColor Red
    Invoke-StandardPause
        return
    }

    # Update the configuration values - use separate field for remote host instance
    if ($config.environments.$global:currentAwsEnvironment.instances.PSObject.Properties['remote-host']) {
        $config.environments.$global:currentAwsEnvironment.instances.'remote-host' = $newInstanceId
    } else {
        $config.environments.$global:currentAwsEnvironment.instances | Add-Member -NotePropertyName 'remote-host' -NotePropertyValue $newInstanceId -Force
    }
    $config.environments.$global:currentAwsEnvironment.defaultRemoteIP = $newRemoteIP

    # Update default connection settings if they exist
    if ($config.environments.$global:currentAwsEnvironment.PSObject.Properties['defaultRemotePort']) {
        $config.environments.$global:currentAwsEnvironment.defaultRemotePort = $newRemotePort
    } else {
        $config.environments.$global:currentAwsEnvironment | Add-Member -NotePropertyName 'defaultRemotePort' -NotePropertyValue $newRemotePort -Force
    }

    if ($config.environments.$global:currentAwsEnvironment.PSObject.Properties['defaultLocalPort']) {
        $config.environments.$global:currentAwsEnvironment.defaultLocalPort = $newLocalPort
    } else {
        $config.environments.$global:currentAwsEnvironment | Add-Member -NotePropertyName 'defaultLocalPort' -NotePropertyValue $newLocalPort -Force
    }

    # Save back to config.json with proper formatting
    $config | ConvertTo-Json -Depth 10 | Set-Content $configPath -Encoding UTF8

    # Reload configuration to pick up changes
    Update-ScriptConfiguration

    # Also update the in-memory cache for immediate effect
    if (-not $global:accountDefaultInstances.ContainsKey($global:currentAwsEnvironment)) {
        $global:accountDefaultInstances[$global:currentAwsEnvironment] = @{}
    }
    $global:accountDefaultInstances[$global:currentAwsEnvironment]["remote-host"] = $newInstanceId

    Write-Host ""
    if ($newInstanceId) {
        Write-Host "✓ Configuration saved successfully!" -ForegroundColor Green
        Write-Host "✓ Instance ID: $newInstanceId" -ForegroundColor Green
        Write-Host "✓ Remote Host: ${newRemoteIP}:${newRemotePort}" -ForegroundColor Green
        Write-Host "✓ Local Port: $newLocalPort" -ForegroundColor Green
    } else {
        Write-Host "✓ Remote host configuration cleared for account '$global:currentAwsEnvironment'" -ForegroundColor Green
    }
    Write-Host "✓ Changes saved to config.json" -ForegroundColor Green
    Write-Host ""

    Invoke-StandardPause
}

function Get-InstanceNameById {
    param(
        [string]$InstanceId
    )

    if (-not $InstanceId) {
        return $null
    }

    # Build profile parameter using the stored AWS profile name
    $profileParam = if ($global:currentAwsProfile) {
        "--profile $global:currentAwsProfile"
    } else {
        ""
    }

    try {
        # Query AWS for the instance name tag
        $nameTag = Invoke-Expression "aws ec2 describe-instances $profileParam --instance-ids $InstanceId --query 'Reservations[0].Instances[0].Tags[?Key==``Name``].Value' --output text 2>&1"

        if ($LASTEXITCODE -eq 0 -and $nameTag -and $nameTag -ne "None") {
            return $nameTag
        }
    }
    catch {
        # Silently fail if we can't get the name
    }

    return $null
}

function Show-CurrentInstanceSettings {
    Write-Host "Current Instance Settings:" -ForegroundColor Cyan
    Write-Host "  Environment: $global:currentAwsEnvironment" -ForegroundColor White
    Write-Host "  Region: $global:currentAwsRegion" -ForegroundColor White

    # Get default instance ID and name
    $defaultInstanceId = Get-CurrentInstanceId
    if ($defaultInstanceId) {
        $defaultInstanceName = Get-InstanceNameById -InstanceId $defaultInstanceId
        if ($defaultInstanceName) {
            Write-Host "  Instance ID: $defaultInstanceId ($defaultInstanceName)" -ForegroundColor White
        } else {
            Write-Host "  Instance ID: $defaultInstanceId" -ForegroundColor White
        }
    } else {
        Write-Host "  Instance ID: (not configured)" -ForegroundColor DarkGray
    }

    # Display remote host configuration if available
    if ($global:currentAwsEnvironment -and $script:Config.environments.PSObject.Properties[$global:currentAwsEnvironment]) {
        $envConfig = $script:Config.environments.$global:currentAwsEnvironment

        Write-Host ""
        Write-Host "Default Remote Host Info:" -ForegroundColor Cyan

        # Get remote host instance ID
        $remoteHostInstanceId = ""
        if ($envConfig.instances.PSObject.Properties['remote-host']) {
            $remoteHostInstanceId = $envConfig.instances.'remote-host'
        }

        if ($remoteHostInstanceId) {
            $remoteHostInstanceName = Get-InstanceNameById -InstanceId $remoteHostInstanceId
            if ($remoteHostInstanceName) {
                Write-Host "  Remote Host Instance ID: $remoteHostInstanceId ($remoteHostInstanceName)" -ForegroundColor White
            } else {
                Write-Host "  Remote Host Instance ID: $remoteHostInstanceId" -ForegroundColor White
            }
        } else {
            Write-Host "  Remote Host Instance ID: (not configured)" -ForegroundColor DarkGray
        }

        $remoteIP = if ($envConfig.PSObject.Properties['defaultRemoteIP']) { $envConfig.defaultRemoteIP } else { "" }
        $remotePort = if ($envConfig.PSObject.Properties['defaultRemotePort']) { $envConfig.defaultRemotePort } else { "" }
        $localPort = if ($envConfig.PSObject.Properties['defaultLocalPort']) { $envConfig.defaultLocalPort } else { "" }

        if ($remoteIP) {
            Write-Host "  Remote IP: $remoteIP" -ForegroundColor White
        } else {
            Write-Host "  Remote IP: (not configured)" -ForegroundColor DarkGray
        }

        if ($remotePort) {
            Write-Host "  Remote Port: $remotePort" -ForegroundColor White
        } else {
            Write-Host "  Remote Port: (not configured)" -ForegroundColor DarkGray
        }

        if ($localPort) {
            Write-Host "  Local Port: $localPort" -ForegroundColor White
        } else {
            Write-Host "  Local Port: (not configured)" -ForegroundColor DarkGray
        }
    }

    Invoke-StandardPause
}

function Test-InstanceConnectivity {
    $instanceId = Get-CurrentInstanceId
    Get-Ec2InstanceInfo -InstanceId $instanceId -Title "Instance Connectivity Test"
}

function New-AlohaWrapperScript {
    <#
    .SYNOPSIS
    Creates a wrapper script for Aloha connections that displays instructions and handles errors.

    .PARAMETER Command
    The Aloha command to execute

    .PARAMETER AdditionalMessage
    Optional additional message to display in the banner (e.g., browser URL for non-RDP)

    .OUTPUTS
    Returns the path to the created wrapper script file
    #>
    param(
        [Parameter(Mandatory=$true)]
        [string]$Command,

        [Parameter(Mandatory=$false)]
        [string]$AdditionalMessage = ""
    )

    # Build the wrapper script content
    $wrapperScript = @"
`$ErrorActionPreference = 'Continue'
Write-Host ''
Write-Host '═══════════════════════════════════════════════════════════' -ForegroundColor Cyan
Write-Host '  ALOHA CONNECTION - IMPORTANT INSTRUCTIONS' -ForegroundColor Yellow
Write-Host '═══════════════════════════════════════════════════════════' -ForegroundColor Cyan
Write-Host ''
Write-Host '  When Aloha asks: Would you like to quit? (y/N)' -ForegroundColor White
Write-Host '  → Press ENTER or type N to keep connection alive' -ForegroundColor Green
Write-Host '  → DO NOT type Y or close this window!' -ForegroundColor Red
Write-Host ''
"@

    # Add additional message if provided (e.g., browser URL for non-RDP connections)
    if ($AdditionalMessage) {
        $wrapperScript += @"

Write-Host '  $AdditionalMessage' -ForegroundColor Cyan
"@
    }

    # Add command display and execution logic
    $wrapperScript += @"

Write-Host '  Command: $Command' -ForegroundColor Gray
Write-Host ''
Write-Host '═══════════════════════════════════════════════════════════' -ForegroundColor Cyan
Write-Host ''

try {
    # Run Aloha command - run directly to allow interactive prompts
    Invoke-Expression "$Command"
} catch {
    Write-Host ''
    Write-Host 'Error running Aloha: `$(`$_.Exception.Message)' -ForegroundColor Red
}
"@

    # Save wrapper script to temp file
    $tempScript = Join-Path $env:TEMP "aloha_wrapper_$(Get-Date -Format 'yyyyMMddHHmmss').ps1"
    $wrapperScript | Out-File -FilePath $tempScript -Encoding UTF8

    return $tempScript
}

function Start-AlohaConnection {
    param([bool]$IsRdp = $false)

    Write-Host "Connecting to $global:remoteIP via Aloha..." -ForegroundColor Green

    # Build base aloha command with -y flag to auto-answer continue prompt
    # Don't use --rdp flag as Aloha's RDP launcher uses deprecated /console flag
    # Include AWS profile if available
    if ($global:currentAwsProfile -and $global:currentAwsProfile -ne "manual") {
        $Command = "aloha -i $global:awsInstance --localPort $global:localPort -f -r $global:remoteIP --remotePort $global:remotePort -y --profile $global:currentAwsProfile"
    } else {
        $Command = "aloha -i $global:awsInstance --localPort $global:localPort -f -r $global:remoteIP --remotePort $global:remotePort -y"
    }
    if ($IsRdp) {
        # Ask about RDP Manager for RDP connections
        $rdpChoice = Read-Host "Launch RDP Manager after connection? (Y/n)"

        Write-Host "Launching Aloha in new window: $Command" -ForegroundColor Green

        # Create wrapper script using helper function
        $tempScript = New-AlohaWrapperScript -Command $Command

        # Launch in new PowerShell window with custom title and no profile to avoid Oh-My-Posh conflicts
        $windowTitle = "Aloha Connection - $global:remoteIP"
        Start-Process -FilePath "pwsh" -ArgumentList "-NoProfile", "-Command", "`$Host.UI.RawUI.WindowTitle = '$windowTitle'; & '$tempScript'" -WindowStyle Normal

        if ($rdpChoice -eq "" -or $rdpChoice.ToLower() -eq "y") {
            # Monitor Aloha output and launch RDP Manager when connection is ready
            Write-Host "Monitoring Aloha connection..." -ForegroundColor Cyan

            # Create a background job to monitor for port availability
            $monitorScript = @"
`$rdcManagerPath = '$($script:Config.paths.rdcManagerPath)'
`$localPort = $global:localPort

# Wait up to 30 seconds for the local port to become available
`$timeout = 30
`$elapsed = 0
`$connected = `$false

Write-Host 'Waiting for Aloha tunnel to establish on port '`$localPort'...' -ForegroundColor Gray

while (`$elapsed -lt `$timeout -and -not `$connected) {
    Start-Sleep -Seconds 1
    `$elapsed++

    # Check if the local port is listening
    try {
        `$listener = Get-NetTCPConnection -LocalPort `$localPort -State Listen -ErrorAction SilentlyContinue
        if (`$listener) {
            `$connected = `$true
            Write-Host 'Connection established! Launching RDP Manager...' -ForegroundColor Green
        }
    } catch {
        # Port not available yet, continue waiting
    }
}

if (`$connected) {
    Start-Sleep -Milliseconds 500
    Start-Process "`$rdcManagerPath"
} else {
    Write-Host 'Timeout waiting for connection. Port '`$localPort' did not become available.' -ForegroundColor Yellow
}
"@

            # Save monitor script
            $monitorScriptPath = Join-Path $env:TEMP "aloha_monitor_$(Get-Date -Format 'yyyyMMddHHmmss').ps1"
            $monitorScript | Out-File -FilePath $monitorScriptPath -Encoding UTF8

            # Start monitoring job in background with minimized window
            Start-Process -FilePath "pwsh" -ArgumentList "-Command", "`$Host.UI.RawUI.WindowTitle = 'RDP Manager Launcher'; & '$monitorScriptPath'" -WindowStyle Minimized
        }
    }
    else {
        # For web interfaces (SSH, HTTPS, etc.), launch tunnel in new window
        Write-Host "Launching Aloha in new window: $Command" -ForegroundColor Green
        Write-Host "Tunnel will be established. Connect via browser to: https://localhost:$global:localPort" -ForegroundColor Cyan

        # Create wrapper script using helper function with browser URL message
        $browserUrl = "Connect via browser to: https://localhost:$global:localPort"
        $tempScript = New-AlohaWrapperScript -Command $Command -AdditionalMessage $browserUrl

        # Launch in new PowerShell window with custom title and no profile to avoid Oh-My-Posh conflicts
        $windowTitle = "Aloha Connection - $global:remoteIP"
        Start-Process -FilePath "pwsh" -ArgumentList "-NoProfile", "-Command", "`$Host.UI.RawUI.WindowTitle = '$windowTitle'; & '$tempScript'" -WindowStyle Normal
    }

    # Auto-continue timer with option to press Enter
    Invoke-TimedPause -TimeoutSeconds 30 -Message "Returning to menu"
}

function Get-VpnConnections {
    Write-Host "Getting VPN connections..." -ForegroundColor Cyan
    Write-Host ""

    # Build profile parameter using the stored AWS profile name
    $profileParam = if ($global:currentAwsProfile) {
        "--profile $global:currentAwsProfile"
    } else {
        ""
    }

    # Check if credentials are still valid using the correct profile
    try {
        $credCheckCmd = "aws sts get-caller-identity $profileParam 2>&1"
        $null = Invoke-Expression $credCheckCmd
        if ($LASTEXITCODE -ne 0) {
            Write-Host "AWS credentials have expired or are invalid." -ForegroundColor Red
            Write-Host "Please re-authenticate using 'Change AWS Account' option." -ForegroundColor Yellow
    Invoke-StandardPause
            return
        }
    }
    catch {
        Write-Host "Unable to verify AWS credentials." -ForegroundColor Red
    Invoke-StandardPause
        return
    }

    $searchString = Read-Host "Enter search string for VPN connections"

    if ([string]::IsNullOrWhiteSpace($searchString)) {
        Write-Host "No search string provided. Returning to menu." -ForegroundColor Yellow
        return
    }

    Write-Host "Searching for VPN connections containing: '$searchString'" -ForegroundColor Green
    Write-Host ""

    try {
        # Execute AWS CLI command to get VPN connections with profile parameter
        $vpnCmd = "aws ec2 describe-vpn-connections $profileParam --query 'VpnConnections[].{Name:Tags[?Key==``Name``].Value | [0],VpnConnectionId:VpnConnectionId}' --output text"
        $allVpnOutput = Invoke-Expression $vpnCmd

        # Filter results by search string
        $vpnOutput = $allVpnOutput -split "`n" | Where-Object { $_ -match $searchString }

        if ($vpnOutput) {
            Write-Host "VPN Connection Results:" -ForegroundColor Green
            Write-Host ""

            # Display header
            Write-Host ("{0,-40} {1}" -f "NAME", "VPN CONNECTION ID") -ForegroundColor Cyan
            Write-Host ("{0,-40} {1}" -f "----", "-----------------") -ForegroundColor Cyan

            # Parse and display VPN connections
            $vpnConnections = @()
            foreach ($line in $vpnOutput) {
                if ($line.Trim()) {
                    $parts = $line.Trim() -split "`t"
                    if ($parts.Length -ge 2) {
                        $name = $parts[0]
                        $id = $parts[1]

                        # Display formatted row
                        Write-Host ("{0,-40} {1}" -f $name, $id) -ForegroundColor White

                        # Store for later processing
                        $vpnConnections += @{
                            Name = $name
                            Id = $id
                        }
                    }
                }
            }

            Write-Host ""
            Write-Host "Total VPN connections found: $($vpnConnections.Count)" -ForegroundColor Green
            Write-Host ""

            # Ask about FortiGate configs
            if ($vpnConnections.Count -gt 0) {
                $configChoice = Read-Host "Pull FortiGate configurations for $($vpnConnections.Count) VPN connection(s)? (Y/n)"
                if ($configChoice -eq "" -or $configChoice.ToLower() -eq "y") {
                    Get-FortiGateConfigs -VpnConnections $vpnConnections
                }
            }
        }
        else {
            Write-Host "No VPN connections found matching '$searchString'" -ForegroundColor Yellow
        }
    }
    catch {
        Write-Host "Error retrieving VPN connections: $($_.Exception.Message)" -ForegroundColor Red
    }

    # Pause before returning to Instance Management menu
    Write-Host ""
    Invoke-StandardPause
}

function Get-FortiGateConfigs {
    param([array]$VpnConnections)

    Write-Host "Downloading FortiGate configurations for $($VpnConnections.Count) VPN connection(s)..." -ForegroundColor Cyan
    Write-Host ""

    # Build profile parameter using the stored AWS profile name
    $profileParam = if ($global:currentAwsProfile) {
        "--profile $global:currentAwsProfile"
    } else {
        ""
    }

    # Create output directory for configs
    # Use configured path if available, otherwise fall back to script directory
    if ($script:Config.paths.PSObject.Properties.Name -contains "vpnOutputPath" -and $script:Config.paths.vpnOutputPath) {
        $configOutputDir = $script:Config.paths.vpnOutputPath
    } else {
        # Fallback to script directory for backward compatibility
        $configOutputDir = Join-Path $PSScriptRoot "vpn_output"
    }

    if (-not (Test-Path $configOutputDir)) {
        New-Item -ItemType Directory -Path $configOutputDir -Force | Out-Null
    }

    $successCount = 0
    $failCount = 0

    foreach ($vpn in $VpnConnections) {
        $vpnId = $vpn.Id
        $vpnName = $vpn.Name

        Write-Host "Downloading config for: $vpnName ($vpnId)..." -ForegroundColor White

        try {
            # Download FortiGate-specific VPN configuration using AWS CLI
            $configFile = Join-Path $configOutputDir "$vpnName.txt"

            # Get the FortiGate device sample configuration from AWS
            # Device type ID 7125681a is for FortiGate
            $awsCommand = "aws ec2 get-vpn-connection-device-sample-configuration $profileParam --no-paginate --vpn-connection-id `"$vpnId`" --vpn-connection-device-type-id `"7125681a`" --internet-key-exchange-version `"ikev1`" --output text"
            $config = Invoke-Expression $awsCommand

            if ($config -and $config -ne "None" -and $LASTEXITCODE -eq 0) {
                # Save configuration to file
                $config | Out-File -FilePath $configFile -Encoding UTF8
                Write-Host "  Success - Saved to: $configFile" -ForegroundColor Green
                $successCount++
            }
            else {
                Write-Host "  Failed - No configuration available for $vpnName" -ForegroundColor Yellow
                $failCount++
            }
        }
        catch {
            Write-Host "  Failed - Error downloading config: $($_.Exception.Message)" -ForegroundColor Red
            $failCount++
        }

        Write-Host ""
    }

    # Summary
    Write-Host "Download Summary:" -ForegroundColor Cyan
    Write-Host "  Success: $successCount" -ForegroundColor Green
    Write-Host "  Failed: $failCount" -ForegroundColor $(if ($failCount -gt 0) { "Yellow" } else { "Green" })
    Write-Host "  Output directory: $configOutputDir" -ForegroundColor Cyan
    Write-Host ""
}

# ==========================================
# ABOUT MENU
# ==========================================

function Show-AboutMenu {
    Clear-Host
    Write-Host ""
    Write-Host "===========================================" -ForegroundColor Cyan
    Write-Host "  About PowerShell Console" -ForegroundColor Cyan
    Write-Host "===========================================" -ForegroundColor Cyan
    Write-Host ""

    # Version Information
    Write-Host "Version Information:" -ForegroundColor Yellow
    Write-Host "  Console Version:  " -ForegroundColor Gray -NoNewline
    Write-Host $script:ConsoleVersion -ForegroundColor White

    # Get config version
    $configPath = Join-Path $PSScriptRoot "config.json"
    $configVersion = "unknown"
    if (Test-Path $configPath) {
        try {
            $config = Get-Content $configPath -Raw | ConvertFrom-Json
            $configVersion = $config.configVersion
        } catch {
            $configVersion = "error"
        }
    }
    Write-Host "  Config Version:   " -ForegroundColor Gray -NoNewline
    Write-Host $configVersion -ForegroundColor White

    if ($script:Environment) {
        Write-Host "  Environment:      " -ForegroundColor Gray -NoNewline
        Write-Host "[$script:Environment]" -ForegroundColor $script:EnvColor
    }
    Write-Host ""

    # Links
    Write-Host "Links:" -ForegroundColor Yellow
    Write-Host "  Repository:       " -ForegroundColor Gray -NoNewline
    Write-Host "https://github.com/Gronsten/powershell-console" -ForegroundColor Blue
    Write-Host "  Sponsor:          " -ForegroundColor Gray -NoNewline
    Write-Host "https://github.com/sponsors/Gronsten" -ForegroundColor Magenta
    Write-Host ""

    # Quick Help
    Write-Host "Command-line Options:" -ForegroundColor Yellow
    Write-Host "  .\console.ps1 --version    Display version information" -ForegroundColor Gray
    Write-Host "  .\console.ps1 --help       Display command-line help" -ForegroundColor Gray
    Write-Host ""

    Write-Host "===========================================" -ForegroundColor Cyan
    Write-Host ""
    Invoke-StandardPause
}

# --- Script Execution Start ---
# Only run main menu if script is executed directly (not sourced)
if ($MyInvocation.InvocationName -ne '.') {
    Show-MainMenu
}

