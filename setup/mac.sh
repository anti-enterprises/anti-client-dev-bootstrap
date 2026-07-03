#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
PACKAGES_JSON="$SCRIPT_DIR/common/packages.json"
TOOLS_TOML="$SCRIPT_DIR/common/tool-versions.toml"

DRY_RUN=false
VERIFY_ONLY=false
SKIP_DOCKER=false
SKIP_AI_TOOLS=false

usage() {
  cat <<'USAGE'
Usage: ./setup/mac.sh [--dry-run] [--verify-only] [--skip-docker] [--skip-ai-tools]

Options:
  --dry-run        Print actions without changing the machine
  --verify-only    Check installed commands without installing anything
  --skip-docker    Do not install or verify Docker Desktop
  --skip-ai-tools  Do not install or verify Claude Code or Codex CLI
  --help           Show this help
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=true ;;
    --verify-only) VERIFY_ONLY=true ;;
    --skip-docker) SKIP_DOCKER=true ;;
    --skip-ai-tools) SKIP_AI_TOOLS=true ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if [[ -t 1 ]]; then
  BLUE=$'\033[0;34m'
  GREEN=$'\033[0;32m'
  YELLOW=$'\033[0;33m'
  RED=$'\033[0;31m'
  NC=$'\033[0m'
else
  BLUE=''
  GREEN=''
  YELLOW=''
  RED=''
  NC=''
fi

info() { printf '%s[bootstrap]%s %s\n' "$BLUE" "$NC" "$*"; }
ok() { printf '%s[bootstrap]%s %s\n' "$GREEN" "$NC" "$*"; }
warn() { printf '%s[bootstrap]%s %s\n' "$YELLOW" "$NC" "$*"; }
err() { printf '%s[bootstrap]%s %s\n' "$RED" "$NC" "$*" >&2; }

command_exists() {
  command -v "$1" >/dev/null 2>&1
}

run_cmd() {
  if $DRY_RUN; then
    info "[dry-run] $*"
  else
    "$@"
  fi
}

run_shell() {
  local description="$1"
  local command_text="$2"

  if $DRY_RUN; then
    info "[dry-run] $description: $command_text"
  else
    info "$description"
    bash -c "$command_text"
  fi
}

require_macos() {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    err "This script only supports macOS. Use setup/windows.ps1 on Windows."
    exit 1
  fi
}

tool_version() {
  local key="$1"
  awk -F= -v expected="$key" '
    {
      name=$1
      gsub(/^[ \t]+|[ \t]+$/, "", name)
      if (name == expected) {
        value=$2
        gsub(/[ "]/, "", value)
        print value
        exit
      }
    }
  ' "$TOOLS_TOML"
}

manifest_entries() {
  local collection="$1"

  if command_exists jq; then
    jq -r ".macos.${collection}[] | [.id, (.command // \"\"), (.appPath // \"\"), (.group // \"\")] | @tsv" "$PACKAGES_JSON"
    return
  fi

  if command_exists plutil; then
    local index=0
    local id command app_path group
    while id="$(plutil -extract "macos.${collection}.${index}.id" raw -o - "$PACKAGES_JSON" 2>/dev/null)"; do
      command="$(plutil -extract "macos.${collection}.${index}.command" raw -o - "$PACKAGES_JSON" 2>/dev/null || true)"
      app_path="$(plutil -extract "macos.${collection}.${index}.appPath" raw -o - "$PACKAGES_JSON" 2>/dev/null || true)"
      group="$(plutil -extract "macos.${collection}.${index}.group" raw -o - "$PACKAGES_JSON" 2>/dev/null || true)"
      printf '%s\t%s\t%s\t%s\n' "$id" "$command" "$app_path" "$group"
      index=$((index + 1))
    done
    return
  fi

  err "Need jq or plutil to read $PACKAGES_JSON"
  exit 1
}

ensure_brew_path() {
  if command_exists brew; then
    return
  fi

  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
}

install_xcode_cli() {
  if xcode-select -p >/dev/null 2>&1; then
    ok "Xcode Command Line Tools already installed"
    return
  fi

  if $DRY_RUN; then
    info "[dry-run] Would start Xcode Command Line Tools installer"
    return
  fi

  warn "Xcode Command Line Tools are missing. Starting Apple's installer."
  xcode-select --install >/dev/null 2>&1 || true
  err "Complete the Xcode Command Line Tools prompt, then rerun ./setup/mac.sh"
  exit 1
}

install_homebrew() {
  ensure_brew_path
  if command_exists brew; then
    ok "Homebrew already available"
    return
  fi

  run_shell "Install Homebrew" '/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
  ensure_brew_path

  if ! $DRY_RUN && ! command_exists brew; then
    err "Homebrew installed but brew is not on PATH. Open a new terminal or add brew shellenv to your profile, then rerun."
    exit 1
  fi
}

install_brew_formula() {
  local formula="$1"

  if $DRY_RUN; then
    info "[dry-run] Would ensure Homebrew formula is installed: $formula"
    return
  fi

  if brew list --formula "$formula" >/dev/null 2>&1; then
    ok "Formula already installed: $formula"
    return
  fi

  run_cmd brew install "$formula"
}

install_brew_cask() {
  local cask="$1"
  local app_path="$2"

  if $DRY_RUN; then
    info "[dry-run] Would ensure Homebrew cask is installed: $cask"
    return
  fi

  if brew list --cask "$cask" >/dev/null 2>&1; then
    ok "Cask already installed: $cask"
    return
  fi

  if [[ -n "$app_path" && -e "$app_path" ]]; then
    ok "App already present outside Homebrew: $app_path"
    return
  fi

  run_cmd brew install --cask "$cask"
}

install_macos_packages() {
  local id command_name app_path group

  info "Installing Homebrew formulae"
  while IFS=$'\t' read -r id command_name app_path group; do
    [[ -z "${id:-}" ]] && continue
    install_brew_formula "$id"
  done < <(manifest_entries formulae)

  info "Installing Homebrew casks"
  while IFS=$'\t' read -r id command_name app_path group; do
    [[ -z "${id:-}" ]] && continue
    if [[ "$group" == "docker" && "$SKIP_DOCKER" == "true" ]]; then
      warn "Skipping Docker Desktop because --skip-docker was provided"
      continue
    fi
    install_brew_cask "$id" "$app_path"
  done < <(manifest_entries casks)
}

ensure_mise_shell_activation() {
  local shell_name="${SHELL##*/}"
  local profile=""
  local activation=""

  case "$shell_name" in
    zsh)
      profile="$HOME/.zshrc"
      activation='if command -v mise >/dev/null 2>&1; then eval "$(mise activate zsh)"; fi'
      ;;
    bash)
      profile="$HOME/.bashrc"
      activation='if command -v mise >/dev/null 2>&1; then eval "$(mise activate bash)"; fi'
      ;;
    *)
      warn "Add mise activation to your shell profile manually: https://mise.jdx.dev/getting-started.html"
      return
      ;;
  esac

  if [[ -f "$profile" ]] && grep -F "mise activate" "$profile" >/dev/null 2>&1; then
    ok "mise shell activation already configured in $profile"
    return
  fi

  if $DRY_RUN; then
    info "[dry-run] Would append mise activation to $profile"
  else
    {
      printf '\n# mise runtime manager\n'
      printf '%s\n' "$activation"
    } >> "$profile"
    ok "Added mise activation to $profile"
  fi
}

install_mise_runtimes() {
  local node_version python_version
  node_version="$(tool_version node)"
  python_version="$(tool_version python)"

  if [[ -z "$node_version" || -z "$python_version" ]]; then
    err "Missing node or python version in $TOOLS_TOML"
    exit 1
  fi

  if ! command_exists mise; then
    if $DRY_RUN; then
      info "[dry-run] Would install Node $node_version and Python $python_version with mise after mise is installed"
      return
    fi
    err "mise is not on PATH after package installation"
    exit 1
  fi

  run_cmd mise install "node@$node_version" "python@$python_version"
  run_cmd mise use -g "node@$node_version" "python@$python_version"
  ensure_mise_shell_activation

  if $DRY_RUN; then
    info "[dry-run] Would enable Corepack and activate pnpm@latest"
  else
    mise exec "node@$node_version" -- corepack enable
    mise exec "node@$node_version" -- corepack prepare pnpm@latest --activate
  fi
}

install_ai_tools() {
  if $SKIP_AI_TOOLS; then
    warn "Skipping AI tool installation because --skip-ai-tools was provided"
    return
  fi

  if command_exists claude; then
    ok "Claude Code already installed"
  else
    run_shell "Install Claude Code" "curl -fsSL https://claude.ai/install.sh | bash"
  fi

  if command_exists codex; then
    ok "Codex CLI already installed"
  else
    run_shell "Install Codex CLI" "curl -fsSL https://chatgpt.com/codex/install.sh | sh"
  fi
}

verify_one() {
  local command_name="$1"
  if command_exists "$command_name"; then
    ok "Verified command: $command_name"
    return 0
  fi
  warn "Missing command: $command_name"
  return 1
}

verify_commands() {
  local missing=0
  local commands=(
    git gh jq rg fd fzf bat zoxide wget curl make openssl mise uv code node pnpm python
  )

  if ! $SKIP_DOCKER; then
    commands+=(docker)
  fi

  if ! $SKIP_AI_TOOLS; then
    commands+=(claude codex)
  fi

  info "Verifying commands"
  for command_name in "${commands[@]}"; do
    if ! verify_one "$command_name"; then
      missing=$((missing + 1))
    fi
  done

  if [[ "$missing" -gt 0 ]]; then
    warn "$missing command(s) were missing. Open a new terminal and rerun --verify-only after PATH changes settle."
    return 1
  fi

  ok "All expected commands are available"
}

print_next_steps() {
  cat <<'NEXT'

Next steps:
  1. Open a new terminal so PATH and mise activation are loaded.
  2. Run: gh auth login
  3. Run: claude
  4. Run: codex
  5. Start Docker Desktop before using Docker Compose projects.

This bootstrap does not store credentials or automate account login.
NEXT
}

main() {
  require_macos
  info "anti-client-dev-bootstrap macOS setup"
  info "Root: $ROOT_DIR"

  if $VERIFY_ONLY; then
    verify_commands
    print_next_steps
    return
  fi

  install_xcode_cli
  install_homebrew

  if ! $DRY_RUN; then
    brew update
  else
    info "[dry-run] Would run brew update"
  fi

  install_macos_packages
  install_mise_runtimes
  install_ai_tools

  if $DRY_RUN; then
    info "[dry-run] Would verify installed commands"
  elif ! verify_commands; then
    warn "Setup completed with verification warnings"
  fi

  print_next_steps
}

main "$@"
