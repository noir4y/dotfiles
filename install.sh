#!/usr/bin/env bash
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="${HOME}/.dotfiles_backup_$(date +%Y%m%d_%H%M%S)"
DRY_RUN=false
FORCE=false
INSTALL_DEPS=false
INSTALL_OPTIONAL_DEPS=false

usage() {
  cat <<USAGE
Usage: ./install.sh [options]

Options:
  -n, --dry-run   Print actions without changing files
  -f, --force     Replace existing files without creating backups
  -d, --deps      Install Homebrew packages and Oh My Zsh (macOS)
  -o, --optional  Install required tools, development apps and fonts (macOS)
  -h, --help      Show this help
USAGE
}

log() {
  printf '%s\n' "$*"
}

run() {
  if [ "$DRY_RUN" = true ]; then
    printf '[dry-run]'
    local arg
    for arg in "$@"; do
      printf ' %q' "$arg"
    done
    printf '\n'
  else
    "$@"
  fi
}

backup_if_needed() {
  local target="$1"
  if [ -e "$target" ] || [ -L "$target" ]; then
    if [ "$FORCE" = true ]; then
      run rm -rf "$target"
      return
    fi

    run mkdir -p "$BACKUP_DIR"
    local base
    base="$(basename "$target")"
    run mv "$target" "$BACKUP_DIR/$base"
    log "Backed up $target -> $BACKUP_DIR/$base"
  fi
}

link_file() {
  local src="$1"
  local dest="$2"

  if [ ! -e "$src" ]; then
    log "Skip: source not found: $src"
    return
  fi

  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
    log "Already linked: $dest"
    return
  fi

  backup_if_needed "$dest"
  run mkdir -p "$(dirname "$dest")"
  run ln -sfn "$src" "$dest"
  log "Linked: $dest -> $src"
}

install_oh_my_zsh() {
  local dir="$HOME/.oh-my-zsh"
  local init="$dir/oh-my-zsh.sh"

  if [ ! -e "$dir" ] && [ ! -L "$dir" ]; then
    run git clone --depth=1 https://github.com/ohmyzsh/ohmyzsh.git "$dir"
    if [ "$DRY_RUN" = true ]; then
      return
    fi
  fi

  if [ ! -f "$init" ] || [ ! -r "$init" ]; then
    log "Cannot read $init. Check the Oh My Zsh installation before retrying." >&2
    return 1
  fi
}

manual_casks() {
  local info
  info="$(brew info --json=v2 --cask "$@")" || return
  node -e '
    const { spawnSync } = require("child_process");
    const fs = require("fs");
    const path = require("path");
    let caskOptions;

    function readCaskOptions() {
      const { status, stdout } = spawnSync("brew", ["config"], { encoding: "utf8" });
      if (status !== 0) return null;
      const prefix = "HOMEBREW_CASK_OPTS:";
      const rows = stdout.split("\n").filter(line => line.startsWith(prefix));
      if (rows.length !== 1) return null;
      try {
        const options = JSON.parse(rows[0].slice(prefix.length));
        return Array.isArray(options) && options.every(arg => typeof arg === "string") ? options : null;
      } catch {
        return null;
      }
    }

    function exists({ app, font, target }) {
      const names = app || font;
      if (!Array.isArray(names) || typeof names[0] !== "string" || !names[0]) {
        throw new Error("Invalid app or font name from brew info.");
      }
      if (target === undefined) {
        caskOptions ??= readCaskOptions();
        const key = app ? "appdir" : "fontdir";
        if (!caskOptions || caskOptions.some(arg => arg.replace(/^--/, "").startsWith(`${key}=`))) {
          throw new Error(`Cannot verify the --${key} destination. Run brew update to get Homebrew 5.1.13 or later.`);
        }
        const base = app ? "/Applications" : path.join(process.env.HOME, "Library/Fonts");
        target = path.join(base, path.basename(names[0]));
      }
      if (!path.isAbsolute(target)) throw new Error(`Check the Homebrew target for ${names[0]}. Expected an absolute path.`);
      const stat = fs.statSync(target, { throwIfNoEntry: false });
      if (app ? stat?.isDirectory() : stat?.isFile()) return true;
      if (!stat && !fs.lstatSync(target, { throwIfNoEntry: false })) return false;
      throw new Error(`Check ${target}. Expected ${app ? "an app directory" : "a font file"} or a valid symlink.`);
    }

    try {
      const { casks } = JSON.parse(fs.readFileSync(0, "utf8"));
      for (const token of process.argv.slice(1)) {
        const matches = casks.filter(cask => cask.token === token);
        if (matches.length !== 1) throw new Error(`Expected one Homebrew cask for ${token}.`);
        const { installed, artifacts } = matches[0];
        if (typeof installed === "string" && installed) continue;
        const targets = artifacts.filter(item => item.app || item.font);
        if (installed !== null || !targets.length) throw new Error(`Invalid Homebrew metadata for ${token}.`);
        const present = targets.filter(exists);
        if (!present.length) continue;
        if (present.length < targets.length) {
          console.error(`Incomplete manual installation of ${token}.`,
            "Install the missing fonts or move the existing fonts aside and rerun ./install.sh --optional.");
        }
        console.log(token);
      }
    } catch (error) {
      console.error(error instanceof SyntaxError || error instanceof TypeError
        ? "Invalid output from brew info --json=v2 --cask. Check Homebrew and retry."
        : error.message);
      process.exitCode = 1;
    }
  ' "$@" <<< "$info"
}

install_deps() {
  if [ "$(uname -s)" != "Darwin" ]; then
    log "Skip dependency install (Homebrew flow is macOS only)"
    return
  fi

  if ! command -v brew >/dev/null 2>&1; then
    log "Homebrew not found. Install from https://brew.sh/ and rerun with --deps"
    exit 1
  fi

  local required_packages=(
    git
    neovim
    herdr
    zsh
    ripgrep
    fd
    tree-sitter-cli
    node
    fzf
    lazygit
    delta
  )

  local pkg
  for pkg in "${required_packages[@]}"; do
    run brew install "$pkg"
  done

  install_oh_my_zsh

  if [ "$INSTALL_OPTIONAL_DEPS" = true ]; then
    local optional_casks=(
      docker-desktop
      tableplus
      postman
      google-chrome
      font-meslo-lg-nerd-font
      font-meslo-for-powerlevel10k
    )
    local manual=""
    if [ "$DRY_RUN" = false ]; then
      manual="$(manual_casks "${optional_casks[@]}")"
    fi
    for pkg in "${optional_casks[@]}"; do
      if grep -Fxq "$pkg" <<< "$manual"; then
        log "Skip: $pkg already exists outside Homebrew."
        continue
      fi
      run brew install --cask "$pkg"
    done

    log "Dependency install step finished (required + optional)."
  else
    log "Dependency install step finished (required only)."
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    -n|--dry-run)
      DRY_RUN=true
      ;;
    -f|--force)
      FORCE=true
      ;;
    -d|--deps)
      INSTALL_DEPS=true
      ;;
    -o|--optional)
      INSTALL_OPTIONAL_DEPS=true
      INSTALL_DEPS=true
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      log "Unknown option: $1"
      usage
      exit 1
      ;;
  esac
  shift
done

log "Dotfiles directory: $DOTFILES_DIR"

if [ "$INSTALL_DEPS" = true ]; then
  install_deps
fi

link_file "$DOTFILES_DIR/zshrc" "$HOME/.zshrc"
link_file "$DOTFILES_DIR/p10k.zsh" "$HOME/.p10k.zsh"
link_file "$DOTFILES_DIR/herdr.toml" "$HOME/.config/herdr/config.toml"
link_file "$DOTFILES_DIR/nvim" "$HOME/.config/nvim"

if [ "$DRY_RUN" = true ]; then
  log "Dry-run completed."
elif [ "$FORCE" = true ]; then
  log "Install completed (force mode, no backups)."
else
  if [ -d "$BACKUP_DIR" ]; then
    log "Install completed. Backups: $BACKUP_DIR"
  else
    log "Install completed. No backups were needed."
  fi
fi
