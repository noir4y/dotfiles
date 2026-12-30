# Neovim regression checks

From the repository root, run `nvim -l nvim/tests/verify.lua --core` on the staged configuration and `nvim -l nvim/tests/verify.lua` with installed dependencies. See the [repository README](../../README.md#verification) for prerequisites. Use synthetic data for the checks.

| Boundary | Regression check and observable outcome |
| --- | --- |
| Scheduled CI | In a trusted checkout, `ruby nvim/tests/workflow.rb` checks that both releases require the full verifier. It runs the release selection in a temporary directory with a stub `gh` and checks both API paths offline. |
| Plugin versions | `nvim -l nvim/tests/lock.lua` simulates multiple mismatches offline. The full verifier must report each plugin's locked commit and installed HEAD before integration tests run. |
| Clipboard ownership | `privacy.lua` yanks after the first `:write .env`, background reloads, renames and temporary window switches. It checks scripted yanks before input, typed keys and `SafeState`. `smoke.lua` opens nvim-tree without taking focus. |
| ShaDa registers | `verify.lua --core` starts separate processes with ShaDa enabled. After a protected yank, register 0 restores the previous ordinary yank on restart, even after a buffer switch. Explicit `-i` and `'shada'` settings still control persistence. |
| Directory buffers | `directory.lua` checks the first toggle after directory startup, new files after `:cd` and `:lcd` across tabs, and an explicit root passed to `:NvimTreeToggle .`. On 0.12 a background split and a new file in the selected subtree preserve its bookmark. An implicit toggle and the visible tree follow a foreground file outside that subtree. `smoke.lua` opens another directory after the tree has loaded. The native read-only listing keeps its owner. On Neovim 0.12 the tree follows the selected directory. Both checks look for a file unique to the target directory. |
| Background splits | `translation.lua` opens an existing file in a background split and checks that the reopened tree shows the foreground file's directory. Before restoring the working directory, `smoke.lua` checks that the original window and Neovim's global working directory still point to the starting directory. |
| Buffer history | `privacy.lua` checks swap before reading a reopened file. After `:saveas`, it checks swap, undo files and Copilot eligibility for both a name-only placeholder and a buffer with sensitive history. |
| Manual translation | `translation.lua` uses a stub provider and a real popup. The shortcuts and `:CommentTranslateHover` preserve the popup and pending requests across background splits, an unfocused tree and the F9 debugger layout. Replies received during a background command wait for focus to return. Scrolling keeps the popup clear of the cursor. Resizing restores the text width up to 80% of the editor width. Closing the popup, leaving the source or reloading it cancels stale replies. The tests also cover a new request in another split, terminal focus and settings reloads. Before and after `:CommentTranslateSetup`, hover and replacement shortcuts and commands translate ordinary text but leave protected text unchanged and send no requests for it. Idle events send no requests. Movement without a popup skips parsing. |
| Immersive translation | `translation.lua` runs `:CommentTranslateToggle` in a protected file. Only the ordinary file visited next requests a translation. Starting in an ordinary file with the command or `<leader>tt` also skips protected files on entry, save and `:CommentTranslateUpdate`. |
| LSP shortcuts | `core.lua` checks that `gn`, `ga`, and `ge` stay unmapped as two clients attach and detach. Only supported shortcuts appear. The last detach removes `gh` and preserves a replacement for `Ctrl-]`. `smoke.lua` checks the three built-in keys with `ts_ls` and verifies that the replacement survives a configuration reload and detach. |
| Insert completion | `smoke.lua` opens completion with Ctrl-a. With no selection, Enter closes the menu, keeps `ap` and starts one indented line. After Tab, Enter closes the menu and keeps `applefruit` on the same line. |
| Gitsigns | `smoke.lua` stages two hunks in a temporary repository and checks the index after undoing the latest stage and unstaging the current hunk. Inline deletions survive cursor movement and clear on toggle or when the file leaves its only window. |
| Formatting | `core.lua` reverses client order. `smoke.lua` presses Alt-f before and after none-ls loads and with StyLua disabled or missing. One capable client receives the request and the expected edit appears. |
| Formatter defaults | `trust.lua` checks string and JSX quotes independently, four-space Lua indentation and a nested tab override. Switching trust to another directory restores single quotes and two spaces. |
| Prettier configuration | `trust.lua` presses Alt-f with Mason and a project-local Prettier wrapper. In each directory, a top-level `prettier` setting in `package.json` takes precedence over one in `package.yaml`, followed by `.prettierrc`. Discovery skips unrelated manifests and stays within the trusted root, including symlink targets. Untrusted files use `--no-config`. If the YAML check fails, Neovim reports the error and leaves the buffer unchanged. The next attempt can retry. |
| PHP input and output | `php.lua` formats LF and CRLF templates and compares bytes after writing. A pass-through preserves trailing blank lines with either value of `fixeol` and with `noeol nofixeol`. The test inspects stdin for a missing terminator. Errors and changes through the first valid `<?php` or `<?=` tag must leave the buffer unmodified, even with an XML declaration or a lookalike tag. |
| Debugger windows | `smoke.lua` checks that F1, F2, F3 and canceling the F10 PHP picker preserve the DAP UI and a standalone REPL while idle. With simulated PHP listeners, the windows stay open across session switches and close when the last listener stops without an exit or termination event. |
| Git contents | `verify.lua` exports the index and requires a completion message from each suite. `core.lua` checks literal imports of local settings and DAP modules, including lazy callbacks. Include new integration fixtures in its offline presence check. |

One scripted sequence has a narrower guarantee. If a script deletes a hidden buffer and immediately calls `bufload()`, Neovim can create a swap header before the next event. `BufReadPre` removes it before reading the file contents. The test checks that no swap remains.

## Check the integration workflow

The [integration workflow](../../.github/workflows/nvim-integration.yml) also runs on pushes to this repository that change the workflow, Lua tests or dependency setup. It prepares the locked Git checkouts, waits for the configured Tree-sitter parsers and installs seven tools from a pinned Mason registry. It uses a disposable home directory. The verifier runs in a separate step with synthetic files and a stub translation provider.

1. Push a setup change on a trusted test branch to start with an empty cache. Check the Neovim version and the core, privacy, ShaDa, smoke and directory messages in each job.
2. Rerun the same commit and confirm a cache hit with the same versions and results.
3. Temporarily add `assert(false, "forced smoke failure")` at the start of `run()` in `smoke.lua`. Push the change and confirm that the verification step fails. Remove the assertion.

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
