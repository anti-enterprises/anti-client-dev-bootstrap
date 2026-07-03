[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$VerifyOnly,
    [switch]$SkipDocker,
    [switch]$SkipAiTools
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Split-Path -Parent $ScriptDir
$PackagesJson = Join-Path $ScriptDir "common/packages.json"
$ToolsToml = Join-Path $ScriptDir "common/tool-versions.toml"

function Write-Info {
    param([string]$Message)
    Write-Host "[bootstrap] $Message" -ForegroundColor Blue
}

function Write-Ok {
    param([string]$Message)
    Write-Host "[bootstrap] $Message" -ForegroundColor Green
}

function Write-Warn {
    param([string]$Message)
    Write-Host "[bootstrap] $Message" -ForegroundColor Yellow
}

function Write-Fail {
    param([string]$Message)
    Write-Host "[bootstrap] $Message" -ForegroundColor Red
}

function Has-Command {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Invoke-Step {
    param(
        [string]$Description,
        [scriptblock]$Action
    )

    if ($DryRun) {
        Write-Info "[dry-run] $Description"
        return
    }

    Write-Info $Description
    & $Action
}

function Read-Packages {
    return Get-Content -Raw -Path $PackagesJson | ConvertFrom-Json
}

function Read-ToolVersion {
    param([string]$Name)

    $line = Get-Content -Path $ToolsToml | Where-Object { $_ -match "^\s*$Name\s*=" } | Select-Object -First 1
    if (-not $line) {
        throw "Missing $Name in $ToolsToml"
    }

    return (($line -split "=", 2)[1]).Trim().Trim('"')
}

function Expand-ManifestPath {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return ""
    }

    return [Environment]::ExpandEnvironmentVariables($Path)
}

function Test-WinGetPackageInstalled {
    param([string]$Id)

    if ($DryRun) {
        return $false
    }

    $null = winget list --id $Id -e --accept-source-agreements 2>$null
    return $LASTEXITCODE -eq 0
}

function Assert-WinGet {
    if (Has-Command "winget") {
        Write-Ok "WinGet already available"
        return
    }

    Write-Fail "WinGet is not available."
    Write-Warn "Install or repair Microsoft App Installer from the Microsoft Store, then rerun this script."
    Write-Warn "Microsoft docs: https://learn.microsoft.com/en-us/windows/package-manager/winget/"
    throw "WinGet is required for Windows package installation"
}

function Test-PackageAvailable {
    param([object]$Package)

    if ($Package.PSObject.Properties.Name -contains "command" -and -not [string]::IsNullOrWhiteSpace($Package.command)) {
        if (Has-Command $Package.command) {
            return $true
        }
    }

    if ($Package.PSObject.Properties.Name -contains "path" -and -not [string]::IsNullOrWhiteSpace($Package.path)) {
        $expandedPath = Expand-ManifestPath $Package.path
        if (Test-Path $expandedPath) {
            return $true
        }
    }

    return Test-WinGetPackageInstalled $Package.id
}

function Install-WinGetPackage {
    param([object]$Package)

    if (($Package.PSObject.Properties.Name -contains "group") -and $Package.group -eq "docker" -and $SkipDocker) {
        Write-Warn "Skipping Docker Desktop because -SkipDocker was provided"
        return
    }

    if (Test-PackageAvailable $Package) {
        Write-Ok "$($Package.name) already installed"
        return
    }

    Invoke-Step "Install $($Package.name) with WinGet ($($Package.id))" {
        winget install --id $Package.id -e --accept-package-agreements --accept-source-agreements
    }
}

function Install-WindowsPackages {
    $manifest = Read-Packages
    foreach ($package in $manifest.windows.winget) {
        Install-WinGetPackage $package
    }
}

function Install-MiseRuntimes {
    $nodeVersion = Read-ToolVersion "node"
    $pythonVersion = Read-ToolVersion "python"

    if (-not (Has-Command "mise")) {
        if ($DryRun) {
            Write-Info "[dry-run] Would install Node $nodeVersion and Python $pythonVersion with mise after mise is installed"
            return
        }
        throw "mise is not on PATH after package installation"
    }

    Invoke-Step "Install Node $nodeVersion and Python $pythonVersion with mise" {
        mise install "node@$nodeVersion" "python@$pythonVersion"
        mise use -g "node@$nodeVersion" "python@$pythonVersion"
    }

    Invoke-Step "Enable Corepack and activate pnpm@latest" {
        mise exec "node@$nodeVersion" -- corepack enable
        mise exec "node@$nodeVersion" -- corepack prepare pnpm@latest --activate
    }

    Write-Warn "If node, python, or pnpm are not available yet, open a new PowerShell session and rerun -VerifyOnly."
}

function Install-AiTools {
    if ($SkipAiTools) {
        Write-Warn "Skipping AI tool installation because -SkipAiTools was provided"
        return
    }

    if (Has-Command "claude") {
        Write-Ok "Claude Code already installed"
    } else {
        Invoke-Step "Install Claude Code" {
            Invoke-Expression (Invoke-RestMethod "https://claude.ai/install.ps1")
        }
    }

    if (Has-Command "codex") {
        Write-Ok "Codex CLI already installed"
    } else {
        Invoke-Step "Install Codex CLI" {
            Invoke-Expression (Invoke-RestMethod "https://chatgpt.com/codex/install.ps1")
        }
    }
}

function Test-CommandOrWarn {
    param([string]$CommandName)

    if (Has-Command $CommandName) {
        Write-Ok "Verified command: $CommandName"
        return $true
    }

    Write-Warn "Missing command: $CommandName"
    return $false
}

function Test-ExpectedCommands {
    $commands = @(
        "git",
        "gh",
        "code",
        "pwsh",
        "wt",
        "mise",
        "uv",
        "node",
        "pnpm",
        "python"
    )

    if (-not $SkipDocker) {
        $commands += "docker"
    }

    if (-not $SkipAiTools) {
        $commands += "claude"
        $commands += "codex"
    }

    $missing = 0
    foreach ($command in $commands) {
        if (-not (Test-CommandOrWarn $command)) {
            $missing += 1
        }
    }

    if ($missing -gt 0) {
        Write-Warn "$missing command(s) were missing. Restart PowerShell and rerun -VerifyOnly after PATH changes settle."
        return $false
    }

    Write-Ok "All expected commands are available"
    return $true
}

function Test-WslStatus {
    if (-not (Has-Command "wsl")) {
        Write-Warn "WSL command is not available. To install Ubuntu manually, run: wsl --install -d Ubuntu"
        return
    }

    $wslOutput = (& wsl -l -v 2>$null) -join "`n"
    if ($LASTEXITCODE -ne 0) {
        Write-Warn "WSL is not ready. To install Ubuntu manually, run: wsl --install -d Ubuntu"
        return
    }

    if ($wslOutput -match "Ubuntu") {
        Write-Ok "WSL Ubuntu detected"
    } else {
        Write-Warn "WSL is available, but Ubuntu was not detected. To install it manually, run: wsl --install -d Ubuntu"
    }
}

function Show-NextSteps {
    Write-Host ""
    Write-Host "Next steps:"
    Write-Host "  1. Open a new PowerShell session so PATH changes are loaded."
    Write-Host "  2. Run: gh auth login"
    Write-Host "  3. Run: claude"
    Write-Host "  4. Run: codex"
    Write-Host "  5. Start Docker Desktop before using Docker Compose projects."
    Write-Host ""
    Write-Host "This bootstrap does not store credentials or automate account login."
}

function Main {
    Write-Info "anti-client-dev-bootstrap Windows setup"
    Write-Info "Root: $RootDir"

    if ($VerifyOnly) {
        $ok = Test-ExpectedCommands
        Test-WslStatus
        Show-NextSteps
        if (-not $ok) {
            exit 1
        }
        return
    }

    if ($DryRun) {
        Write-Info "[dry-run] Would verify WinGet is available"
    } else {
        Assert-WinGet
    }

    Install-WindowsPackages
    Install-MiseRuntimes
    Install-AiTools

    if ($DryRun) {
        Write-Info "[dry-run] Would verify installed commands"
        Write-Info "[dry-run] Would detect WSL2 + Ubuntu and print manual install guidance if missing"
    } else {
        $ok = Test-ExpectedCommands
        Test-WslStatus
        if (-not $ok) {
            Write-Warn "Setup completed with verification warnings"
        }
    }

    Show-NextSteps
}

Main
