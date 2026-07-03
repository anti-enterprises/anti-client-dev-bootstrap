# anti-client-dev-bootstrap

Public, client-safe bootstrap scripts for preparing macOS and Windows machines to use Claude Code and Codex CLI for development work.

The repo deliberately stays small:

```txt
setup/
  mac.sh
  windows.ps1
  common/
    packages.json
    tool-versions.toml
  README.md
tests/
  mac-dry-run.bats
  windows-dry-run.Tests.ps1
```

## What It Installs

- Git, GitHub CLI, VS Code, Chrome, Docker Desktop
- Developer shell tools: `jq`, `ripgrep`, `fd`, `fzf`, `bat`, `zoxide`, `wget`, `curl`, `make`, OpenSSL
- Runtime tooling: `mise`, Node.js 22, Python 3.12, Corepack + `pnpm`, `uv`
- AI coding tools: Claude Code and Codex CLI

The scripts do not request or store secrets. Login stays manual after setup.

## macOS

Run from a cloned copy:

```bash
./setup/mac.sh
```

Preview without changing the machine:

```bash
./setup/mac.sh --dry-run
```

Only check the current machine state:

```bash
./setup/mac.sh --verify-only
```

Optional skips:

```bash
./setup/mac.sh --skip-docker
./setup/mac.sh --skip-ai-tools
```

## Windows

Run from an elevated or normal PowerShell prompt. Some packages, especially Docker Desktop and Visual Studio Build Tools, may trigger Windows installer elevation.

```powershell
.\setup\windows.ps1
```

Preview without changing the machine:

```powershell
.\setup\windows.ps1 -DryRun
```

Only check the current machine state:

```powershell
.\setup\windows.ps1 -VerifyOnly
```

Optional skips:

```powershell
.\setup\windows.ps1 -SkipDocker
.\setup\windows.ps1 -SkipAiTools
```

The Windows script detects WSL2 + Ubuntu and prints the exact manual install command when missing. It does not force WSL installation because that can require admin approval, a reboot, and client-specific policy decisions.

## After Setup

Open a new terminal, then run:

```bash
gh auth login
claude
codex
```

Start Docker Desktop once before running projects that need local containers.

## Docker Desktop Licensing

Docker Desktop is included in the default full baseline because many client projects use Docker Compose for Postgres, Redis, and local services. Review Docker's current licensing terms for the client organization before installing it on commercial machines. Use `--skip-docker` or `-SkipDocker` when the client requires a different container runtime.

## Official Installer References

Installer commands were rechecked against official sources on 2026-07-03:

- [Claude Code setup](https://code.claude.com/docs/en/setup)
- [OpenAI Codex CLI](https://developers.openai.com/codex/cli)
- [OpenAI Codex GitHub repo](https://github.com/openai/codex)
- [Homebrew](https://brew.sh/)
- [WinGet](https://learn.microsoft.com/en-us/windows/package-manager/winget/)
- [mise installation](https://mise.jdx.dev/installing-mise.html)
- [uv installation](https://docs.astral.sh/uv/getting-started/installation/)
- [pnpm installation](https://pnpm.io/installation)

## Out Of Scope For V1

ADOS, gstack, Claude plugins, Codex plugins, and project-specific skill packs are not installed by default. Add those after Claude Code and Codex CLI are working, because they sit above the machine bootstrap layer.
