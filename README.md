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
- [Node.js](https://nodejs.org/) (`nvim-dap` PHP adapter and `--optional` Cask checks)
- [oh-my-zsh](https://ohmyz.sh/)
- [ripgrep](https://github.com/BurntSushi/ripgrep) (`fzf-lua` `live_grep`)
- [fzf](https://github.com/junegunn/fzf)
- [lazygit](https://github.com/jesseduffield/lazygit)
- [delta](https://github.com/dandavison/delta)
- [Herdr](https://herdr.dev/)
- [zsh](https://www.zsh.org/)

### Optional (Development Applications)

- [Docker Desktop](https://www.docker.com/) (`docker-desktop`)
- TablePlus (`tableplus`)
- Postman (`postman`)
- Google Chrome (`google-chrome`)
- Meslo LG Nerd Font (`font-meslo-lg-nerd-font`) includes MesloLGS Nerd Font Mono for [the iTerm2 profile](iterm.json).

### Optional (Shell / Git UX)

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

`--deps` also clones [Oh My Zsh](https://github.com/ohmyzsh/ohmyzsh) into `~/.oh-my-zsh` if the path is missing. If the path already exists, the installer leaves it untouched and checks that `oh-my-zsh.sh` is readable before linking your dotfiles.
The installer leaves your login shell unchanged. The linked `.zshrc` loads Oh My Zsh the next time you start an interactive zsh session.

Use `--optional` to install everything in `--deps` plus [four development applications and Meslo LG Nerd Font](#optional-development-applications) via Homebrew Cask.

```zsh
./install.sh --optional
```

The installer skips apps and fonts installed outside Homebrew at the Cask destinations. If a manual font set is incomplete, install the missing fonts or move the existing files aside and rerun `./install.sh --optional`.

If `brew info` omits the destination for an unmanaged app or font, the installer reads `HOMEBREW_CASK_OPTS` from `brew config`. This includes options from `brew.env`. The installer stops before installing Casks if `--appdir` or `--fontdir` sets that destination or if it cannot read the options. Run `brew update` to get Homebrew 5.1.13 or later and retry.

Run `./install.sh --optional --dry-run` to preview all five Casks without running Homebrew or Git. To test the installer offline with a temporary home directory and stub commands, run `bash tests/install.sh` from the repository root.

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
- `./install.sh --deps` (install required Homebrew packages and Oh My Zsh)
- `./install.sh --optional` (install required dependencies, development applications and Meslo LG Nerd Font)

## First Launch

1. For a new iTerm2 profile, import `~/dotfiles/iterm.json` under **Settings > Profiles > Other Actions... > Import JSON Profiles...**.
   If you already imported the profile, select **MesloLGS Nerd Font Mono** (Regular, 13 pt) under **Settings > Profiles > Text > Font**. The installer leaves existing profiles unchanged.
2. (Optional) Install `terminaltexteffects (tte)` if you want animated dashboard logo output.
3. Launch `nvim` to trigger automatic plugin installation.
4. Open a source file and let Mason and Tree-sitter finish installing tools and parsers. Run `:MasonInstall php-debug-adapter` for PHP debugging. Restart Neovim after the initial installation.
5. Start `herdr` and confirm keybindings.
6. Follow the steps below to enable delta in LazyGit.

### Enable delta in LazyGit

After either installation method, run these commands from the repository root. LazyGit can migrate its configuration on startup, so give it a copy of `lazygit.yml`.

```zsh
if lazygit_dir="$(lazygit --print-config-dir)" &&
  [[ ! -e "$lazygit_dir/config.yml" && ! -L "$lazygit_dir/config.yml" ]]; then
  mkdir -p "$lazygit_dir" && cp -n lazygit.yml "$lazygit_dir/config.yml"
fi
```

This leaves an existing `config.yml` untouched. If you already have one, merge the delta command from `lazygit.yml` into your diff settings.

Launch `lazygit` in a repository with a modified file. Select the file and check that the diff shows line numbers and side-by-side changes.

## Key Workflows

- Files: `<leader>f`
- Grep: `<leader>g`
- Buffers: `<leader>b`
- Git status picker: `<leader>e`
- Window resize mode: `<leader>w`
- DAP: `<F1>`..`<F5>`, `<F9>`, `<F10>`

When Gitsigns attaches to a buffer, use `<leader>H` for Git actions.

- `<leader>Hs` stages or unstages the current hunk and `<leader>Hr` resets it. In Visual mode, both apply to the selected lines.
- `<leader>HS` stages the buffer and `<leader>HR` resets it.
- `<leader>Hu` undoes the last hunk you staged with Gitsigns in this buffer during the current session. We keep the deprecated `undo_stage_hunk` because `stage_hunk` acts at the cursor and cannot undo by history.
- `<leader>Hp` previews a hunk and `<leader>Hb` shows full blame for the current line.
- `<leader>Hd` compares the buffer with the index and `<leader>HD` compares it with `HEAD~`.
- `<leader>td` toggles deleted lines in the current window. They stay visible as you move the cursor. For unresolved conflicts, Gitsigns opens a three-way diff.

## Neovim

- In Insert mode, press `Ctrl-a` to open completion. Use Down or Tab to preview the next candidate and Up or Shift-Tab to preview the previous one. With no selection, Enter keeps your text and starts a new line. With a selection, Enter keeps the preview and closes the menu without a newline. Use `Ctrl-y` to confirm and apply any additional edits or `Ctrl-e` to restore what you typed.
- Use `Alt-f` to format with one provider. Neovim prefers StyLua, Prettier or PHPCBF and falls back to a language server that supports formatting, even in unnamed buffers.
- You can move the cursor while the formatter runs. Neovim discards the result if you edit the text, rename the buffer, change the filetype or switch trusted projects. Press `Alt-f` again to format your changes. Wait for the edits to appear before saving.
- PHP formatting requires PHP CLI and PHPCBF. Intelephense formatting is disabled. Templates use LF internally and keep the buffer's line endings on write. EditorConfig controls whitespace on save.
- `nvim subdir` shows the directory immediately. From that view, `:edit demo.lua` opens `subdir/demo.lua`. The global working directory stays where you started Neovim.
- Neovim 0.12 uses the bundled netrw for directory listings. Neovim 0.13 uses its built-in read-only listing. Use `:edit .` to list the working directory or `<leader>f` to search for files with fzf-lua.
- With `nvim -O one two` or `nvim -p one two`, each window keeps its own working directory. Use `:next` and `:previous` to switch between directory arguments.
- Use native `gcc` and `gc` for comments, `gO` for document symbols and insert-mode `Ctrl-s` for signature help.
- In Normal mode, `gn` selects the next search match, `ga` shows the character code, and `ge` moves to the end of the previous word. These commands stay the same when an LSP client attaches or detaches.
- Use `grn` to rename a symbol, `gra` for code actions, and `Ctrl-w d` to show diagnostics under the cursor. The shortcuts for hover (`gh`) and definition (`Ctrl-]`) are buffer-local when a client supports them.
- Xdebug listens on `127.0.0.1:9003` while debugging. For containers, set `NVIM_XDEBUG_HOST` to a specific host interface reachable from the container.

### Project tools and privacy

Neovim uses Mason by default. To use a reviewed project's TypeScript, Prettier and PHPCBF executables and configuration, open its root and run `:TrustProject .`. Only one directory tree is selected per session. After switching, restart running TypeScript clients with `:lsp restart ts_ls` on Neovim 0.13, or start a new session with `NVIM_TRUSTED_PROJECT="$PWD" nvim`. Trust applies to tool selection. Tools and their imports run with your user permissions. Use `nvim --clean` to inspect unfamiliar projects.

With `Alt-f`, Prettier defaults to single quotes for strings and JSX attributes. In a trusted project, Prettier honors `singleQuote` and `jsxSingleQuote` independently.

StyLua defaults to two spaces. In a trusted project, `Alt-f` uses the nearest `stylua.toml` or `.stylua.toml` and leaves omitted options to StyLua. The search skips symlinks that point outside the project and stops at the trusted root. If no TOML file qualifies, the project's EditorConfig settings can override the two-space default.

Translation sends text to Google. Use `<leader>th`, `<leader>tc` or `:CommentTranslateHover` at the cursor. Moving to code or switching buffers dismisses a manual popup.

To replace a Visual selection, press `<leader>tr`. To use `:CommentTranslateReplace`, press `:` in Visual mode, then `Ctrl-U` to clear the automatic `'<,'>` range. Type `CommentTranslateReplace` and press Enter. The command uses the last Visual selection and rejects line ranges with `E481` before sending any text.

In protected files, these shortcuts and commands leave the text unchanged and send no requests. `:CommentTranslateSetup` reapplies these protections and keeps automatic hover off.

Immersive translation starts off. Use `<leader>tt` in an ordinary file or run `:CommentTranslateToggle` to toggle it across buffers. It skips protected files on entry, on save and on `:CommentTranslateUpdate`.

Common secret filenames listed in `nvim/lua/sensitive.lua` opt out of write backups, automatic clipboard sharing and translation. Saving an unnamed buffer as `.env` stops automatic sharing immediately. When leaving a protected file for another window, sharing resumes on user input or when Neovim waits for input. Scripted yanks during the switch can stay local.

Swap and persistent undo stay disabled for the life of a buffer that held a sensitive file, even after a rename. A temporary buffer created only to exchange names during `:saveas` returns to its ordinary settings. Detection depends on filenames. Existing history and previously shared data are left intact.

With the default settings, run `nvim .env.local` as usual. A yank or deletion that triggers `TextYankPost` in a protected buffer stops ShaDa writes for the rest of the session. You can still paste across buffers. Even if you switch to an ordinary file, Neovim skips all new ShaDa history on exit. Previously saved registers and history remain intact.

Explicit `-i`, `'shada'` or `'shadafile'` settings take precedence and may save protected text. Scripts that call `setreg()` or suppress `TextYankPost` bypass this check. To skip ShaDa reads and writes from startup, use a separate session with `nvim -i NONE .env.local`.

### Verification

Run `:checkhealth` in the terminal. From the repository root, review and stage the intended changes to `nvim/` and `logo.txt` before verifying. The verifier rejects unstaged or untracked inputs and runs the Git index in a temporary configuration, including on a clean checkout. It checks for test completion as well as a successful exit.

```sh
nvim -l nvim/tests/verify.lua --core
nvim -l nvim/tests/verify.lua
```

The offline `--core` check needs Git and Neovim 0.12 or newer. It checks Lua syntax, literal imports under `settings.*` and `dap.*`, required test files, initialization before plugin loading, LSP selection and privacy with a simulated clipboard. For configuration changes, [offline CI](.github/workflows/nvim.yml) runs this check and `lock.lua` on Neovim 0.12.0.

The [integration workflow](.github/workflows/nvim-integration.yml) runs the full command weekly on Neovim 0.12.0 and the latest stable release. You can also run it manually from the Actions tab on a trusted branch.

The full command also starts Neovim with the locked plugins and runs `smoke.lua` for manual translation, PHP formatting and project trust. Separate sessions run `directory.lua` with single and multiple arguments, splits and tabs. It requires the matching local lazy.nvim plugin checkouts, installed Tree-sitter parsers, Mason tools, PHP CLI, Node.js and the PHP debug adapter. It exports the pinned plugin sources, reuses installed tools and simulates translation responses. It exercises the local toolchain, so run it only on a checkout you trust. See the [regression checks](nvim/tests/README.md) for the operations covered.

## Repository Layout

- `zshrc`: zsh / oh-my-zsh / alias / fzf
- `herdr.toml`: Herdr theme, keybind, and pane behavior
- `lazygit.yml`: lazygit + delta settings
- `nvim/`: Neovim config (plugins, keymaps, LSP, DAP, dashboard)
- `logo.txt`: dashboard preview source for `tte`

## License

[MIT](./LICENSE)
