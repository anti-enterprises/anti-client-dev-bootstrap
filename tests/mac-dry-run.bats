#!/usr/bin/env bats

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

@test "packages manifest contains required macOS package IDs" {
  command -v jq >/dev/null 2>&1
  jq -e '
    ([.macos.formulae[].id] | index("git") and index("gh") and index("mise") and index("uv")) and
    ([.macos.casks[].id] | index("visual-studio-code") and index("docker") and index("google-chrome")) and
    (.aiTools.claude.command == "claude") and
    (.aiTools.codex.command == "codex")
  ' "$REPO_ROOT/setup/common/packages.json"
}

@test "macOS script parses help" {
  run bash "$REPO_ROOT/setup/mac.sh" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--dry-run"* ]]
  [[ "$output" == *"--verify-only"* ]]
}

@test "macOS dry-run honors skip flags" {
  run bash "$REPO_ROOT/setup/mac.sh" --dry-run --skip-docker --skip-ai-tools
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run]"* ]]
  [[ "$output" == *"Skipping Docker Desktop"* ]]
  [[ "$output" == *"Skipping AI tool installation"* ]]
}

@test "macOS dry-run can be repeated" {
  first="$(bash "$REPO_ROOT/setup/mac.sh" --dry-run --skip-docker --skip-ai-tools)"
  second="$(bash "$REPO_ROOT/setup/mac.sh" --dry-run --skip-docker --skip-ai-tools)"

  [[ "$first" == *"anti-client-dev-bootstrap macOS setup"* ]]
  [[ "$second" == *"anti-client-dev-bootstrap macOS setup"* ]]
  [[ "$second" == *"[dry-run] Would verify installed commands"* ]]
}

@test "macOS verify-only can pass against a complete PATH" {
  fake_bin="$BATS_TEST_TMPDIR/fake-bin"
  mkdir -p "$fake_bin"

  for command_name in git gh jq rg fd fzf bat zoxide wget curl make openssl mise uv code node pnpm python; do
    printf '#!/usr/bin/env sh\nexit 0\n' > "$fake_bin/$command_name"
    chmod +x "$fake_bin/$command_name"
  done

  run env PATH="$fake_bin:$PATH" bash "$REPO_ROOT/setup/mac.sh" --verify-only --skip-docker --skip-ai-tools
  [ "$status" -eq 0 ]
  [[ "$output" == *"Verified command: node"* ]]
  [[ "$output" == *"All expected commands are available"* ]]
}
