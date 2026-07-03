Describe "anti-client-dev-bootstrap Windows setup" {
    BeforeAll {
        $repoRootCandidates = @($env:GITHUB_WORKSPACE, (Get-Location).Path)
        $script:RepoRoot = $repoRootCandidates |
            Where-Object { $_ -and (Test-Path (Join-Path $_ "setup/windows.ps1")) } |
            Select-Object -First 1

        if (-not $script:RepoRoot) {
            throw "Could not resolve repository root for Windows dry-run tests"
        }
    }

    It "manifest contains required Windows package IDs" {
        $manifest = Get-Content -Raw -Path (Join-Path $script:RepoRoot "setup/common/packages.json") | ConvertFrom-Json
        $ids = @($manifest.windows.winget | ForEach-Object { $_.id })

        $ids | Should -Contain "Git.Git"
        $ids | Should -Contain "GitHub.cli"
        $ids | Should -Contain "Microsoft.VisualStudioCode"
        $ids | Should -Contain "Docker.DockerDesktop"
        $ids | Should -Contain "jdx.mise"
        $ids | Should -Contain "astral-sh.uv"
        $ids | Should -Contain "Microsoft.VisualStudio.2022.BuildTools"
        $manifest.aiTools.claude.command | Should -Be "claude"
        $manifest.aiTools.codex.command | Should -Be "codex"
    }

    It "dry-run honors skip flags" {
        $script = Join-Path $script:RepoRoot "setup/windows.ps1"
        $output = & pwsh -NoProfile -File $script -DryRun -SkipDocker -SkipAiTools 2>&1 | Out-String

        $LASTEXITCODE | Should -Be 0
        $output | Should -Match "\[dry-run\]"
        $output | Should -Match "Skipping Docker Desktop"
        $output | Should -Match "Skipping AI tool installation"
    }

    It "dry-run can be repeated" {
        $script = Join-Path $script:RepoRoot "setup/windows.ps1"
        $first = & pwsh -NoProfile -File $script -DryRun -SkipDocker -SkipAiTools 2>&1 | Out-String
        $second = & pwsh -NoProfile -File $script -DryRun -SkipDocker -SkipAiTools 2>&1 | Out-String

        $LASTEXITCODE | Should -Be 0
        $first | Should -Match "anti-client-dev-bootstrap Windows setup"
        $second | Should -Match "anti-client-dev-bootstrap Windows setup"
        $second | Should -Match "Would verify installed commands"
    }

    It "verify-only can pass against a complete PATH" {
        $script = Join-Path $script:RepoRoot "setup/windows.ps1"
        $fakeBin = Join-Path $TestDrive "fake-bin"
        New-Item -ItemType Directory -Path $fakeBin | Out-Null

        foreach ($command in @("git", "gh", "code", "wt", "mise", "uv", "node", "pnpm", "python")) {
            Set-Content -Path (Join-Path $fakeBin "$command.cmd") -Value "@echo off`r`nexit /b 0`r`n"
        }

        $oldPath = $env:PATH
        try {
            $env:PATH = "$fakeBin;$oldPath"
            $output = & pwsh -NoProfile -File $script -VerifyOnly -SkipDocker -SkipAiTools 2>&1 | Out-String
            $LASTEXITCODE | Should -Be 0
            $output | Should -Match "Verified command: node"
            $output | Should -Match "All expected commands are available"
        } finally {
            $env:PATH = $oldPath
        }
    }
}
