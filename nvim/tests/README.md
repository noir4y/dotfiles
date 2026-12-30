# Neovim regression checks

From the repository root, run `nvim -l nvim/tests/verify.lua --core` on the staged configuration and `nvim -l nvim/tests/verify.lua` with installed dependencies. See the [repository README](../../README.md#verification) for prerequisites. Use synthetic data for the checks.

| Boundary | Regression check and observable outcome |
| --- | --- |
| Plugin versions | `nvim -l nvim/tests/lock.lua` simulates multiple mismatches offline. The full verifier must report each plugin's locked commit and installed HEAD before integration tests run. |
| Clipboard ownership | `privacy.lua` yanks after the first `:write .env`, background reloads, renames and temporary window switches. It checks scripted yanks before input, typed keys and `SafeState`. `smoke.lua` opens nvim-tree without taking focus. |
| ShaDa registers | `verify.lua --core` starts separate processes with ShaDa enabled. After a protected yank, register 0 restores the previous ordinary yank on restart, even after a buffer switch. Explicit `-i` and `'shada'` settings still control persistence. |
| Directory buffers | `directory.lua` checks the first toggle after directory startup, new files after `:cd` and `:lcd` across tabs, and an explicit root passed to `:NvimTreeToggle .`. On 0.12 a background split and a new file in the selected subtree preserve its bookmark. An implicit toggle and the visible tree follow a foreground file outside that subtree. `smoke.lua` opens another directory after the tree has loaded. The native read-only listing keeps its owner. On Neovim 0.12 the tree follows the selected directory. Both checks look for a file unique to the target directory. |
| Background splits | `translation.lua` opens an existing file in a background split and checks that the reopened tree shows the foreground file's directory. Before restoring the working directory, `smoke.lua` checks that the original window and Neovim's global working directory still point to the starting directory. |
| Buffer history | `privacy.lua` checks swap before reading a reopened file. After `:saveas`, it checks swap, undo files and Copilot eligibility for both a name-only placeholder and a buffer with sensitive history. |
| Manual translation | `translation.lua` uses a stub provider and a real popup. The shortcuts and `:CommentTranslateHover` preserve the popup and pending requests across background splits, an unfocused tree and the F9 debugger layout. Replies received during a background command wait for focus to return. Scrolling keeps the popup clear of the cursor. Resizing restores the text width up to 80% of the editor width. Closing the popup, leaving the source or reloading it cancels stale replies. The tests also cover a new request in another split, terminal focus and settings reloads. Before and after `:CommentTranslateSetup`, hover and replacement shortcuts and commands translate ordinary text but leave protected text unchanged and send no requests for it. Idle events send no requests. Movement without a popup skips parsing. |
| Immersive translation | `translation.lua` runs `:CommentTranslateToggle` in a protected file. Only the ordinary file visited next requests a translation. Starting in an ordinary file with the command or `<leader>tt` also skips protected files on entry, save and `:CommentTranslateUpdate`. |
| LSP shortcuts | `core.lua` attaches two hover clients. Only supported shortcuts appear. Detaching the last client removes the hover shortcut and preserves a replacement mapping. |
| Gitsigns | `smoke.lua` stages two hunks in a temporary repository and checks the index after undoing the latest stage and unstaging the current hunk. Inline deletions survive cursor movement and clear on toggle or when the file leaves its only window. |
| Formatting | `core.lua` reverses client order and delivers late replies after a second request or an edit. `smoke.lua` presses Alt-f before and after none-ls loads and with StyLua disabled or missing. One capable client receives the request and the expected edit appears. |
| Slow formatters | `trust.lua` holds YAML discovery or Prettier until Neovim processes another key. Cursor movement allows the result. An edit or a change of trusted project during discovery prevents stale output. Both commands can fail or time out with partial output. The buffer stays intact and the next request succeeds. |
| Formatter defaults | `trust.lua` checks string and JSX quotes independently, four-space Lua indentation and a nested tab override. Switching trust to another directory restores single quotes and two spaces. |
| Prettier configuration | `trust.lua` presses Alt-f with Mason and a project-local Prettier wrapper. In each directory, a top-level `prettier` setting in `package.json` takes precedence over one in `package.yaml`, followed by `.prettierrc`. Discovery skips unrelated manifests and stays within the trusted root, including symlink targets. Untrusted files use `--no-config`. If the YAML check fails, Neovim reports the error and leaves the buffer unchanged. The next attempt can retry. |
| PHP input and output | `php.lua` formats LF and CRLF templates and compares bytes after writing. A pass-through preserves trailing blank lines with either value of `fixeol` and with `noeol nofixeol`. The test inspects stdin for a missing terminator. Errors and changes through the first valid `<?php` or `<?=` tag must leave the buffer unmodified, even with an XML declaration or a lookalike tag. |
| Debugger windows | `smoke.lua` checks that F1, F2, F3 and canceling the F10 PHP picker preserve the DAP UI and a standalone REPL while idle. With simulated PHP listeners, the windows stay open across session switches and close when the last listener stops without an exit or termination event. |
| Git contents | `verify.lua` exports the index and requires a completion message from each suite. `core.lua` checks literal imports of local settings and DAP modules, including lazy callbacks. Include new integration fixtures in its offline presence check. |

One scripted sequence has a narrower guarantee. If a script deletes a hidden buffer and immediately calls `bufload()`, Neovim can create a swap header before the next event. `BufReadPre` removes it before reading the file contents. The test checks that no swap remains.

## Alt-f responsiveness

On [the previous configuration](https://github.com/noir4y/dotfiles/tree/d8155cf/nvim), a trace showed that `CursorMoved` followed the synchronous LSP response. The request also waited for each YAML lookup. A cache would still block on the first lookup and every formatter run. Both waits now yield to input. The time to apply edits showed no consistent improvement.

For [issue #33](https://github.com/noir4y/dotfiles/issues/33), two Neovim 0.13.0 terminals on macOS arm64 used the locked plugins, Node.js 26.15.1 and Prettier 3.10.3. Both opened the same `input.ts` in a trusted temporary project. Each trial reset the buffer to `const x={n:1}` and the cursor to column one. The project wrapper ran Mason's Prettier. It added 500 ms only to the selected command. With no `package.yaml`, the wrapper saw no `--find-config-path` call. With `name: sample` in the file, it saw exactly one.

After one warmup per terminal, the driver alternated the two versions and rotated the six conditions. It sent `Alt-f` and `l` together. A monotonic clock measured the time to column two on the terminal status line and to the formatted text in `nvim_buf_attach`'s `on_lines` callback. Each cell gives the median and range in milliseconds over seven trials.

| YAML | Delay | Cursor before | Cursor after | Edits before | Edits after |
| --- | --- | ---: | ---: | ---: | ---: |
| No | None | 83.6 (78.3 to 89.5) | 2.2 (1.9 to 2.7) | 82.5 (77.8 to 88.8) | 85.3 (76.1 to 88.4) |
| Yes | None | 153.4 (151.8 to 154.8) | 7.1 (5.8 to 7.7) | 152.8 (151.1 to 154.2) | 153.6 (143.7 to 157.4) |
| No | Lookup | 85.7 (79.6 to 86.5) | 2.4 (1.9 to 2.5) | 85.2 (79.1 to 86.0) | 85.3 (82.9 to 88.4) |
| Yes | Lookup | 687.3 (668.6 to 696.9) | 7.0 (6.0 to 7.4) | 686.5 (668.0 to 696.2) | 683.3 (651.2 to 694.2) |
| No | Formatter | 621.8 (618.8 to 624.5) | 2.1 (1.9 to 2.6) | 621.2 (618.3 to 623.7) | 607.2 (584.3 to 622.8) |
| Yes | Formatter | 667.7 (661.5 to 697.8) | 6.9 (5.9 to 7.3) | 666.6 (661.0 to 697.2) | 688.0 (670.6 to 702.0) |

All 84 trials displayed `const x = { n: 1 };` with one formatter call and zero failures. Separate tests forced each command to exit with status 2 or time out after it printed `partial`. Previously, a failed formatter could replace the buffer with `partial`. All four cases now retain the input and allow a successful retry.

## Restore locked plugins

If the full verifier reports mismatches, review the listed commits first. Open Neovim with this checkout's configuration and run `:Lazy restore` to return to the locked versions. Confirm that `git diff -- nvim/lazy-lock.json` is empty. Rerun `nvim -l nvim/tests/verify.lua` and check for the core, privacy, smoke, and directory success messages.

## Mason v2 compatibility

Use Mason 2.3.1 and mason-lspconfig 2.3.0 with the existing mason-null-ls (`8e7806ac`) and none-ls (`838f6f9d`). The comparison used separate Linux config and data directories with the locked plugins. Neovim 0.12.0 remains the minimum.

On 0.12.0, Mason 1.11.0 and mason-lspconfig 1.32.0 started only the selected servers. With the v2 defaults, an installed `eslint-lsp` also attached to TypeScript in a project with `eslint.config.js`. StyLua attached to Lua as another server. Setting `automatic_enable = false` keeps installation independent of `vim.lsp.enable`. The smoke test supplies both registry entries before `VimEnter` because the verifier omits the registry and suppresses downloads.

The following checks passed on Neovim 0.12.0 and 0.13.0 with v2.

- **First install.** With an empty Mason directory, open a TypeScript file in the terminal. Neovim warns while `tsserver` is missing. Mason installs LuaLS, typescript-language-server, Intelephense, StyLua, Prettier and PHPCBF. Restart Neovim after installation.
- **Installed tools.** With ESLint installed, Lua, TypeScript and PHP each attached only their selected server and none-ls. This also worked with tools installed by v1 on 0.12.0. In a project with local TypeScript and typescript-language-server, `:TrustProject .` left the running client on Mason. After `:lsp restart ts_ls`, both the executable and `tsserver.js` came from the project.
- **Alt-f.** Each language sent one request to none-ls. With the formatter path unavailable, Lua and TypeScript sent one request to their language server. PHP sent none and kept the buffer unchanged.
- **Regression checks.** Both verifier commands above passed. The full run also requires `:MasonInstall php-debug-adapter`.

macOS and Windows were not tested. To roll back, revert the Mason version constraints, LSP setup and lockfile together, then run `:Lazy restore`.
