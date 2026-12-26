# dotfiles

These dotfiles are built for day-to-day development, centered around Neovim, Herdr, and zsh.
The setup is designed to balance visual polish with practical speed, while staying easy to reproduce with minimal steps.

![Neovim dashboard demo](assets/dashboard.gif)

## Preview

- Shell: `zsh` + `oh-my-zsh` + `powerlevel10k`
- Editor: `neovim` + `lazy.nvim` + LSP + DAP
- Terminal workspace manager: `herdr`
- Dashboard animation: `terminaltexteffects (tte)` + `logo.txt`

```text
dashboard preview source: ./logo.txt
```

## Why This Repo

- A complete Neovim setup including LSP, completion, and DAP
- Startup UX with `dashboard.nvim`, including animated preview effects
- Git workflow powered by `lazygit` + `delta`
- Dependencies split into Required and Optional groups for gradual adoption

## Requirements

### Required

- [git](https://git-scm.com/)
- [iTerm2](https://iterm2.com/) (manual install)
- [neovim](https://neovim.io/) 0.12 or newer
- [Tree-sitter CLI](https://github.com/tree-sitter/tree-sitter) 0.26.1 or newer, a C compiler, curl and tar for parser installation
- [fd](https://github.com/sharkdp/fd) for file search
- [Node.js](https://nodejs.org/) (`nvim-dap` php adapter / `copilot.lua`)
- [oh-my-zsh](https://ohmyz.sh/)
- [ripgrep](https://github.com/BurntSushi/ripgrep) (`fzf-lua` `live_grep`)
- [fzf](https://github.com/junegunn/fzf)
- [lazygit](https://github.com/jesseduffield/lazygit)
- [delta](https://github.com/dandavison/delta)
- [Herdr](https://herdr.dev/)
- [zsh](https://www.zsh.org/)

### Optional (Shell / Git UX)

- [docker](https://www.docker.com/) (manual install)
- [powerlevel10k](https://github.com/romkatv/powerlevel10k) (manual install)

### Optional (Neovim Feature Dependencies)

- PHP CLI for PHPCBF and Xdebug for PHP debugging
- [terminaltexteffects (tte)](https://github.com/ChrisBuilds/terminaltexteffects) (`dashboard.nvim` preview)

## Install

This guide uses `$HOME/dotfiles` as an example path (the installer works from any clone location).

```zsh
git clone https://github.com/noir4y/dotfiles.git
cd ~/dotfiles
./install.sh
```

To install required dependencies at the same time (macOS + Homebrew):

```zsh
./install.sh --deps
```

Packages installed with `--deps`: `git`, `neovim`, `herdr`, `zsh`, `ripgrep`, `fd`, `tree-sitter-cli`, `node`, `fzf`, `lazygit`, `delta`
(`iTerm2` is required but must be installed manually)

To include optional dependencies as well:

```zsh
./install.sh --optional
```

Additional packages installed with `--optional`: none (only manual-install tools remain optional)
(`docker` / `powerlevel10k` must be installed manually)

`install.sh` creates links for:

- `~/.zshrc`
- `~/.p10k.zsh`
- `~/.config/herdr/config.toml`
- `~/.config/nvim`

Existing files are backed up by default. You can also run the linking commands manually if needed.

```zsh
BACKUP_DIR="$HOME/.dotfiles_backup_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BACKUP_DIR" "$HOME/.config"

[ -e "$HOME/.zshrc" ] || [ -L "$HOME/.zshrc" ] && mv "$HOME/.zshrc" "$BACKUP_DIR/.zshrc"
[ -e "$HOME/.p10k.zsh" ] || [ -L "$HOME/.p10k.zsh" ] && mv "$HOME/.p10k.zsh" "$BACKUP_DIR/.p10k.zsh"
[ -e "$HOME/.config/herdr/config.toml" ] || [ -L "$HOME/.config/herdr/config.toml" ] && mv "$HOME/.config/herdr/config.toml" "$BACKUP_DIR/herdr.toml"
[ -e "$HOME/.config/nvim" ] || [ -L "$HOME/.config/nvim" ] && mv "$HOME/.config/nvim" "$BACKUP_DIR/nvim"

ln -sfn ~/dotfiles/zshrc ~/.zshrc
ln -sfn ~/dotfiles/p10k.zsh ~/.p10k.zsh
mkdir -p ~/.config/herdr
ln -sfn ~/dotfiles/herdr.toml ~/.config/herdr/config.toml
ln -sfn ~/dotfiles/nvim ~/.config/nvim
```

Options:

- `./install.sh --dry-run` (preview changes)
- `./install.sh --force` (replace without backup)
- `./install.sh --deps` (install required dependencies via Homebrew)
- `./install.sh --optional` (install optional dependencies via Homebrew)

## First Launch

1. Import `~/dotfiles/iterm.json` in iTerm2 (`Settings > Profiles > Other Actions... > Import JSON Profiles...`).
2. (Optional) Install `terminaltexteffects (tte)` if you want animated dashboard logo output.
3. Launch `nvim` to trigger automatic plugin installation.
4. Open a source file and let Mason and Tree-sitter finish installing tools and parsers. Run `:MasonInstall php-debug-adapter` for PHP debugging. Restart Neovim after the initial installation.
5. Start `herdr` and confirm keybindings.
6. Launch `lazygit` and check `delta` integration output.

## Key Workflows

- Files: `<leader>f`
- Grep: `<leader>g`
- Buffers: `<leader>b`
- Git status picker: `<leader>e`
- File tree toggle: `<leader>ft`
- Window resize mode: `<leader>w`
- DAP: `<F1>`..`<F5>`, `<F9>`, `<F10>`

## Neovim

- Use `Alt-f` to format with a single provider. Neovim prefers StyLua, Prettier or PHPCBF and falls back to a language server when available. EditorConfig controls whitespace on save.
- Use native `gcc` and `gc` for comments, `gO` for document symbols and insert-mode `Ctrl-s` for signature help. LSP shortcuts such as `gh` and `gn` are buffer-local.
- Xdebug listens on `127.0.0.1:9003` while debugging. For containers, set `NVIM_XDEBUG_HOST` to a specific host interface reachable from the container.

### Project tools and privacy

Neovim uses Mason by default. To use a reviewed project's TypeScript, Prettier and PHPCBF executables and configuration, open its root and run `:TrustProject .`. Only one directory tree is selected per session. After switching, restart running TypeScript clients with `:lsp restart ts_ls` on Neovim 0.13, or start a new session with `NVIM_TRUSTED_PROJECT="$PWD" nvim`. Trust applies to tool selection. Tools and their imports run with your user permissions. Use `nvim --clean` to inspect unfamiliar projects.

Translation sends text to Google on request. Use `<leader>th` or `<leader>tc` at the cursor and `<leader>tr` on a selection. Explicit plugin commands can enable automatic translation across buffers.

Common secret filenames listed in `nvim/lua/sensitive.lua` opt out of write backups, automatic clipboard sharing and translation shortcuts. Swap, persistent undo and automatic Copilot attachment stay disabled for the life of a buffer that held such a file, even after a rename. Detection depends on filenames. Existing history is left intact.

### Verification

Run `:checkhealth` in the terminal. From the repository root, run the privacy checks and the integration suite below. The integration suite requires the linked configuration, installed plugins and parsers, Mason tools, PHP CLI and the PHP debug adapter. It uses temporary fixtures and includes the project trust checks.

```sh
nvim --headless -u NONE -i NONE -c 'luafile nvim/tests/privacy.lua'
nvim --headless -i NONE -c 'luafile nvim/tests/smoke.lua'
```

## Repository Layout

- `zshrc`: zsh / oh-my-zsh / alias / fzf
- `herdr.toml`: Herdr theme, keybind, and pane behavior
- `lazygit.yml`: lazygit + delta settings
- `nvim/`: Neovim config (plugins, keymaps, LSP, DAP, dashboard)
- `logo.txt`: dashboard preview source for `tte`

## License

[MIT](./LICENSE)
