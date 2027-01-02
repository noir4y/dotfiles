# Neovim regression checks

From the repository root, run `nvim -l nvim/tests/verify.lua --core` on the staged configuration and `nvim -l nvim/tests/verify.lua` with installed dependencies. See the [repository README](../../README.md#verification) for prerequisites. Use synthetic data for the checks.

| Boundary | Regression check and observable outcome |
| --- | --- |
| Scheduled CI | In a trusted checkout, `ruby nvim/tests/workflow.rb` checks that both releases require the full verifier. It runs the release selection in a temporary directory with a stub `gh` and checks both API paths offline. |
| Plugin versions | `nvim -l nvim/tests/lock.lua` simulates multiple mismatches offline. The full verifier must report each plugin's locked commit and installed HEAD before integration tests run. |
| Clipboard ownership | `privacy.lua` yanks after the first `:write .env`, background reloads, renames and temporary window switches. It checks scripted yanks before input, typed keys and `SafeState`. `smoke.lua` opens nvim-tree without taking focus. |
| ShaDa registers | `verify.lua --core` starts separate processes with ShaDa enabled. After a protected yank, register 0 restores the previous ordinary yank on restart, even after a buffer switch. Explicit `-i` and `'shada'` settings still control persistence. |
| Directory buffers | `directory.lua` checks the startup listing and a relative edit before the first toggle. It also checks new files after `:cd` and `:lcd` across tabs, and an explicit root passed to `:NvimTreeToggle .`. On 0.12 a background split and a new file in the selected subtree preserve its bookmark. An implicit toggle and the visible tree follow a foreground file outside that subtree. `smoke.lua` opens another directory after the tree has loaded. The native read-only listing keeps its owner. On Neovim 0.12 the tree follows the selected directory. Both checks look for a file unique to the target directory. |
| Directory switches | Separate sessions of `directory.lua` cover `:next`, `:previous`, `:edit ../two`, `-O`, `-p` and `-O old.txt one`. Each directory has a unique entry and a different `demo.txt`. The test checks the listings, working directories and layout, then verifies the path and contents of `:edit demo.txt`. It returns to the first split or tab. With `-O one one`, both windows share a listing and each needs its own working directory. |
| Neovim 0.12 directory handling | `directory.lua` checks both visible listings before the first switch. It exercises background splits in the same tab and across tabs, including a later `:cd`. An explicit `:lcd` survives netrw navigation, window switches and new splits. The tree follows the selected listing and retains bookmarks after `:edit .`. A separate `+NvimTreeToggle` session checks startup before `VimEnter`. |
| Closing the only tree | On 0.12, `directory.lua` closes the tree with `<leader>n`, `q`, `:NvimTreeClose` or `:NvimTreeFindFileToggle`. It checks both working directories, an explicit `:lcd`, relative edits and argument navigation. The temporary directory stays out of the jump list and alternate buffer. Repeated closes preserve drafts and redo history. With two or three directory arguments, closing the tree returns to the file even when another directory remains or the close is chained to `:next`. |
| Tree selection | On 0.12, `directory.lua` checks the listing after a directory edit followed by a split. It presses Enter on a file selected by `:NvimTreeFindFile` below the end of the previous listing. When updating nvim-tree, check whether the old explorer can still draw after `BufUnload`. A separate check opens a tree at a requested root after `:tab split`. |
| Background splits | `translation.lua` opens an existing file in a background split and checks that the reopened tree shows the foreground file's directory. Before restoring the working directory, `smoke.lua` checks that the original window and Neovim's global working directory still point to the starting directory. |
| File search and window navigation | `core.lua` rejects Normal mode mappings that extend `<leader>f` or `<leader>h`. With Gitsigns attached, `smoke.lua` presses `r` or `R` after `<leader>h` and cancels the edit. Focus moves to the left split and both hunks stay intact. |
| Buffer history | `privacy.lua` checks swap before reading a reopened file. After `:saveas`, it checks that a name-only placeholder regains its original swap and persistent undo settings while a buffer with sensitive history keeps both disabled. |
| Manual translation | `translation.lua` uses a stub provider and a real popup. The shortcuts and `:CommentTranslateHover` preserve the popup and pending requests across background splits, an unfocused tree and the F9 debugger layout. Replies received during a background command wait for focus to return. Scrolling keeps the popup clear of the cursor. Resizing restores the text width up to 80% of the editor width. Closing the popup, leaving the source or reloading it cancels stale replies. The tests also cover a new request in another split, terminal focus and settings reloads. Before and after `:CommentTranslateSetup`, hover and replacement shortcuts and commands translate ordinary text but leave protected text unchanged and send no requests for it. Idle events send no requests. Movement without a popup skips parsing. |
| Immersive translation | `translation.lua` runs `:CommentTranslateToggle` in a protected file. Only the ordinary file visited next requests a translation. Starting in an ordinary file with the command or `<leader>tt` also skips protected files on entry, save and `:CommentTranslateUpdate`. |
| LSP shortcuts | `core.lua` checks that `gn`, `ga`, and `ge` stay unmapped as two clients attach and detach. Only supported shortcuts appear. The last detach removes `gh` and preserves a replacement for `Ctrl-]`. `smoke.lua` checks the three built-in keys with `ts_ls` and verifies that the replacement survives a configuration reload and detach. |
| Insert completion | `smoke.lua` opens completion with Ctrl-a and sends keys together or waits for `SafeState` between keys. Enter starts one indented line with no selection and keeps a single copy of the preview after Tab, Down, Ctrl-n or Ctrl-p. Down then Tab and Up then Shift-Tab cycle past a single candidate. With one or two candidates, Ctrl-e restores the original prefix and indentation, including `  appl`. The menu closes and Insert mode stays active. Only Ctrl-y confirms the item and applies its additional edit. A character sent with Ctrl-y replaces the first snippet placeholder. Confirmation and cancellation preserve text before a preview that contains consecutive spaces. |
| Gitsigns | `smoke.lua` stages two hunks in both orders in a temporary repository. With the cursor back on the first hunk staged, `<leader>Hu` leaves only that hunk in the index. `<leader>Hs` then unstages it. Inline deletions survive cursor movement and clear on toggle or when the file leaves its only window. |
| Formatting | `core.lua` reverses client order and checks cancellation on retry. Late replies cannot change the buffer after edits, a filetype change or `nomodifiable`. Renaming a buffer cancels the request even if the original name returns. `smoke.lua` presses Alt-f before and after none-ls loads and with StyLua disabled or missing. One capable client receives the request and the expected edit appears. |
| Slow formatters | `trust.lua` holds YAML discovery, Prettier or StyLua until Neovim processes another key. Cursor movement allows the result. On Unix, a retry stops the previous wrapper and its child process. Editing during discovery stops the search before the next manifest. Switching trusted projects during discovery or formatting discards the result. Closing the source releases both temporary buffers. |
| Formatter failures | `trust.lua` checks that a synchronous wait cannot extend another command's deadline. If either Prettier command fails or times out with partial output, the buffer stays intact and the next request succeeds. The timeout also stops a child that keeps the output pipe open after its parent exits. |
| Formatter defaults | `trust.lua` checks string and JSX quotes independently. Switching trust to another directory restores single quotes and two spaces. |
| StyLua configuration | `trust.lua` checks that a nested link outside the project cannot hide the root TOML, even if the target contains invalid TOML. A link inside the project can override four spaces with tabs. Without an eligible TOML, the two-space default and project EditorConfig rules still apply. |
| StyLua fallback | `trust.lua` checks nested EditorConfig rules and literal `$` characters in directory and file names. If a temporary link fails, the buffer stays unchanged and the next request can retry. |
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
| No | None | 87.9 (86.4 to 89.1) | 2.6 (2.3 to 3.8) | 87.1 (85.9 to 88.4) | 85.6 (85.1 to 88.9) |
| Yes | None | 153.1 (150.6 to 159.1) | 7.0 (6.0 to 7.3) | 152.4 (150.0 to 158.5) | 154.6 (145.7 to 156.1) |
| No | Lookup | 85.4 (75.6 to 87.5) | 2.3 (2.2 to 2.8) | 84.8 (75.2 to 86.9) | 85.6 (79.3 to 87.0) |
| Yes | Lookup | 688.4 (680.3 to 691.6) | 7.0 (6.8 to 7.3) | 687.8 (679.8 to 691.0) | 687.8 (682.9 to 691.4) |
| No | Formatter | 617.6 (616.5 to 625.5) | 2.4 (2.3 to 2.5) | 617.1 (615.8 to 624.9) | 620.2 (591.9 to 623.6) |
| Yes | Formatter | 693.6 (691.3 to 697.5) | 7.1 (6.1 to 8.4) | 693.0 (690.6 to 696.8) | 697.5 (661.9 to 701.0) |

All 84 trials displayed `const x = { n: 1 };` with one formatter call and zero failures. Separate tests forced each command to exit with status 2 or time out after it printed `partial`. Previously, a failed formatter could replace the buffer with `partial`. All four cases now retain the input and allow a successful retry.

## Check the integration workflow

The [integration workflow](../../.github/workflows/nvim-integration.yml) also runs on pushes to this repository that change the workflow, Lua tests or dependency setup. It prepares the locked Git checkouts, waits for the configured Tree-sitter parsers and installs seven tools from a pinned Mason registry. It uses a disposable home directory. The verifier runs in a separate step with synthetic files and a stub translation provider.

1. Push a setup change on a trusted test branch to start with an empty cache. Check the Neovim version and the core, privacy, ShaDa, smoke and directory messages in each job.
2. Rerun the same commit and confirm a cache hit with the same versions and results.
3. Temporarily add `assert(false, "forced smoke failure")` at the start of `run()` in `smoke.lua`. Push the change and confirm that the verification step fails. Remove the assertion.

## Restore locked plugins

If the full verifier reports mismatches, review the listed commits first. Open Neovim with this checkout's configuration and run `:Lazy restore` to return to the locked versions. Confirm that `git diff -- nvim/lazy-lock.json` is empty. Rerun `nvim -l nvim/tests/verify.lua` and check for the core, privacy, smoke, and directory success messages.

## Translation and Gitsigns updates

For [issue #34](https://github.com/noir4y/dotfiles/issues/34), we kept both plugins at their locked versions. On Neovim 0.12.0 and 0.13.0, the `vim.validate` warning started at `comment-translate/config.lua:158` in the locked [v1.0.14](https://github.com/noir4y/comment-translate.nvim/blob/c41269842d83f97815f773472f3d399f2e03c53d/lua/comment-translate/config.lua#L158) and the candidate [v1.0.18](https://github.com/noir4y/comment-translate.nvim/blob/5e73541648bc6000ad7f1532d7c9a62c3b474722/lua/comment-translate/config.lua#L158). The plugin must replace the table form of `vim.validate` in `validate_options`.

At the next update, compare the locked and candidate versions on the minimum and latest stable Neovim releases. For each combination, open a shell script with a synthetic comment in a fresh session. Run `:checkhealth vim.deprecated` and check whether the warning still points to the plugin.

[Gitsigns `af9d944`](https://github.com/lewis6991/gitsigns.nvim/blob/af9d944f1975414b5642cc189fb80af65f04d547/lua/gitsigns/actions.lua#L446-L486) provides no other public API to undo the last stage in a buffer. We kept the deprecated `undo_stage_hunk` because `stage_hunk` acts on the hunk under the cursor or a selected range. Check any replacement against both orders in `smoke.lua`.

## Mason v2 compatibility

Use Mason 2.3.1 and mason-lspconfig 2.3.0 with the existing mason-null-ls (`8e7806ac`) and none-ls (`838f6f9d`). The comparison used separate Linux config and data directories with the locked plugins. Neovim 0.12.0 remains the minimum.

On 0.12.0, Mason 1.11.0 and mason-lspconfig 1.32.0 started only the selected servers. With the v2 defaults, an installed `eslint-lsp` also attached to TypeScript in a project with `eslint.config.js`. StyLua attached to Lua as another server. Setting `automatic_enable = false` keeps installation independent of `vim.lsp.enable`. The smoke test supplies both registry entries before `VimEnter` because the verifier omits the registry and suppresses downloads.

The following checks passed on Neovim 0.12.0 and 0.13.0 with v2.

- **First install.** With an empty Mason directory, open a TypeScript file in the terminal. Neovim warns while `tsserver` is missing. Mason installs LuaLS, typescript-language-server, Intelephense, StyLua, Prettier and PHPCBF. Restart Neovim after installation.
- **Installed tools.** With ESLint installed, Lua, TypeScript and PHP each attached only their selected server and none-ls. This also worked with tools installed by v1 on 0.12.0. In a project with local TypeScript and typescript-language-server, `:TrustProject .` left the running client on Mason. After `:lsp restart ts_ls`, both the executable and `tsserver.js` came from the project.
- **Alt-f.** Each language sent one request to none-ls. With the formatter path unavailable, Lua and TypeScript sent one request to their language server. PHP sent none and kept the buffer unchanged.
- **Regression checks.** Both verifier commands above passed. The full run also requires `:MasonInstall php-debug-adapter`.

macOS and Windows were not tested. To roll back, revert the Mason version constraints, LSP setup and lockfile together, then run `:Lazy restore`.
