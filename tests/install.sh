#!/usr/bin/env bash
set -euo pipefail

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" PATH="$tmp/bin:$PATH"
export HOMEBREW_CASK_OPTS="--appdir='$HOME/My Apps'"
mkdir -p "$tmp/bin" "$HOME/My Apps/Docker.app" "$HOME/My Apps/TablePlus.app" "$HOME/Library/Fonts"
echo original > "$HOME/.zshrc"
printf 'HOMEBREW_CASK_OPTS: ["--appdir=%s/My Apps"]\n' "$HOME" > "$HOME/brew-config"

printf '#!/bin/sh\necho Darwin\n' > "$tmp/bin/uname"
cat > "$tmp/bin/git" <<'STUB'
#!/bin/bash
echo "$*" >> "$HOME/git.log"
mkdir "$HOME/.oh-my-zsh"
touch "$HOME/.oh-my-zsh/oh-my-zsh.sh"
STUB
cat > "$tmp/bin/brew" <<'STUB'
#!/bin/bash
echo "$*" >> "$HOME/brew.log"
case "$*" in
  config)
    echo "config-sentinel"
    echo "config-sentinel" >&2
    cat "$HOME/brew-config"
    exit "${CONFIG_STATUS:-0}" ;;
  "info --json=v2 --cask "*)
    if [ -n "$INFO_STATUS" ]; then exit "$INFO_STATUS"; fi
    cat <<JSON
{"casks":[
  {"token":"tableplus","installed":"1.0","artifacts":[{"app":["TablePlus.app"],"target":"$HOME/My Apps/TablePlus.app"}]},
  {"token":"docker-desktop","installed":null,"artifacts":[{"app":["Docker.app"],"target":"$HOME/My Apps/Docker.app"}]},
  {"token":"postman","installed":null,"artifacts":[{"app":["Postman.app"],"target":"$HOME/My Apps/Postman.app"}]},
  {"token":"google-chrome","installed":null,"artifacts":[{"app":["Google Chrome.app"],"target":"$HOME/My Apps/Google Chrome.app"}]},
  {"token":"font-meslo-lg-nerd-font","installed":${FONT_VERSION:-null},"artifacts":[{"font":["Meslo.ttf"]}]},
  {"token":"font-meslo-for-powerlevel10k","installed":${FONT_VERSION:-null},"artifacts":[{"font":["MesloLGS NF Bold.ttf"]},{"font":["MesloLGS NF Regular.ttf"]}]}
]}
JSON
    ;;
  "install --cask docker-desktop")
    echo "An app already exists at $HOME/My Apps/Docker.app" >&2
    exit 42 ;;
  "install --cask postman") exit "${POSTMAN_STATUS:-0}" ;;
esac
STUB
chmod +x "$tmp/bin/"*

./install.sh --optional --dry-run > "$tmp/preview"
test ! -e "$HOME/brew.log"
test ! -e "$HOME/git.log"
./install.sh --optional > "$tmp/install"
diff -u - <(grep '^install --cask ' "$HOME/brew.log") <<'EXPECTED'
install --cask tableplus
install --cask postman
install --cask google-chrome
install --cask font-meslo-lg-nerd-font
install --cask font-meslo-for-powerlevel10k
EXPECTED
test "$(grep -c 'brew install --cask' "$tmp/preview")" = 6
test -d "$HOME/My Apps/Docker.app"
test "$(cat "$HOME"/.dotfiles_backup_*/.zshrc)" = original
test "$(readlink "$HOME/.zshrc")" = "$PWD/zshrc"
test "$(readlink "$HOME/.p10k.zsh")" = "$PWD/p10k.zsh"
test "$(readlink "$HOME/.config/herdr/config.toml")" = "$PWD/herdr.toml"
test "$(readlink "$HOME/.config/nvim")" = "$PWD/nvim"

echo manual > "$HOME/Library/Fonts/MesloLGS NF Bold.ttf"
./install.sh --optional > "$tmp/rerun" 2>&1
grep -i 'incomplete.*font-meslo-for-powerlevel10k' "$tmp/rerun"
test "$(grep -c '^Already linked:' "$tmp/rerun")" = 4
test "$(grep -c '^install --cask font-meslo-for-powerlevel10k$' "$HOME/brew.log")" = 1
test "$(cat "$HOME/Library/Fonts/MesloLGS NF Bold.ttf")" = manual

status=0
INFO_STATUS=21 ./install.sh --optional > "$tmp/failure" || status=$?
test "$status" = 21
POSTMAN_STATUS=23 ./install.sh --optional > "$tmp/failure" 2>&1 || status=$?
test "$status" = 23

mkdir "$HOME/My Fonts"
echo manual > "$HOME/My Fonts/Meslo.ttf"
expect_unknown_destination() {
  : > "$HOME/brew.log"
  if ./install.sh --optional > "$tmp/failure" 2>&1; then
    echo "Expected an unknown Cask destination to stop installation." >&2
    exit 1
  fi
  grep -Fq 'brew update' "$tmp/failure"
  grep -Fq '5.1.13' "$tmp/failure"
  test "$(grep -c 'config-sentinel' "$tmp/failure")" = 0
  test "$(grep -c '^install --cask' "$HOME/brew.log")" = 0
}

printf 'HOMEBREW_CASK_OPTS: ["--no-quarantine", "--fontdir=%s/My Fonts"]\n' "$HOME" > "$HOME/brew-config"
HOMEBREW_CASK_OPTS="--no-quarantine --fontdir='$HOME/My Fonts'" expect_unknown_destination
unset HOMEBREW_CASK_OPTS
expect_unknown_destination
printf 'HOMEBREW_CASK_OPTS: ["fontdir=%s/My Fonts"]\n' "$HOME" > "$HOME/brew-config"
expect_unknown_destination
echo 'HOMEBREW_CASK_OPTS: [false]' > "$HOME/brew-config"
expect_unknown_destination
: > "$HOME/brew-config"
expect_unknown_destination
echo 'HOMEBREW_CASK_OPTS: []' > "$HOME/brew-config"
CONFIG_STATUS=24 expect_unknown_destination

: > "$HOME/brew.log"
./install.sh --optional > "$tmp/default" 2>&1
test "$(grep -c '^config$' "$HOME/brew.log")" = 1
test "$(grep -c 'config-sentinel' "$tmp/default")" = 0
: > "$HOME/brew.log"
FONT_VERSION='"1.0"' ./install.sh --optional > "$tmp/managed"
test "$(grep -c '^config$' "$HOME/brew.log")" = 0

ln -s "$tmp/missing" "$HOME/My Apps/Postman.app"
: > "$HOME/brew.log"
if ./install.sh --optional > "$tmp/failure" 2>&1; then
  echo "Expected a broken Postman.app symlink to stop installation." >&2
  exit 1
fi
grep -F 'Postman.app' "$tmp/failure"
test -L "$HOME/My Apps/Postman.app"
test "$(grep -c '^install --cask' "$HOME/brew.log")" = 0
echo "Installer checks passed."
