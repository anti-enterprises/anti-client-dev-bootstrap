# Setup Scripts

`mac.sh` and `windows.ps1` share the same contract:

- idempotent installs
- dry-run mode
- verify-only mode
- Docker and AI-tool skip flags
- manual authentication after installation

`common/packages.json` is the package manifest. `common/tool-versions.toml` is the runtime version manifest used by the scripts.

## macOS

```bash
./setup/mac.sh [--dry-run] [--verify-only] [--skip-docker] [--skip-ai-tools]
```

The macOS script installs or verifies Xcode Command Line Tools, Homebrew, Homebrew formulae/casks, `mise` runtimes, Corepack + `pnpm`, Claude Code, and Codex CLI.

## Windows

```powershell
.\setup\windows.ps1 [-DryRun] [-VerifyOnly] [-SkipDocker] [-SkipAiTools]
```

The Windows script verifies WinGet, installs packages from the manifest, installs `mise` runtimes, enables Corepack + `pnpm`, installs Claude Code and Codex CLI, and reports WSL2/Ubuntu status.
