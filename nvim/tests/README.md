# Neovim regression checks

From the repository root, run `nvim -l nvim/tests/verify.lua --core` on the staged configuration and `nvim -l nvim/tests/verify.lua` with installed dependencies. See the [repository README](../../README.md#verification) for prerequisites. Use synthetic data for the checks.

| Boundary | Regression check and observable outcome |
| --- | --- |
| Plugin versions | `nvim -l nvim/tests/lock.lua` simulates multiple mismatches offline. The full verifier must report each plugin's locked commit and installed HEAD before integration tests run. |
| Clipboard ownership | `privacy.lua` yanks after the first `:write .env`, background reloads, renames and temporary window switches. It checks scripted yanks before input, typed keys and `SafeState`. `smoke.lua` opens nvim-tree without taking focus. |
| Directory buffers | `directory.lua` starts in a directory and uses `:NvimTreeToggle` for the first time. `smoke.lua` opens another directory after the tree has loaded. The native read-only listing keeps its owner. On Neovim 0.12 the tree follows the selected directory. Both checks look for a file unique to the target directory. |
| Buffer history | `privacy.lua` checks swap before reading a reopened file. After `:saveas`, it checks swap, undo files and Copilot eligibility for both a name-only placeholder and a buffer with sensitive history. |
| Manual translation | `translation.lua` uses a stub provider and a real popup. The shortcuts and `:CommentTranslateHover` preserve the popup and pending requests across background splits, an unfocused tree and the F9 debugger layout. Replies received during a background command wait for focus to return. Scrolling keeps the popup clear of the cursor. Resizing restores the text width up to 80% of the editor width. Closing the popup, leaving the source or reloading it cancels stale replies. The tests also cover a new request in another split, terminal focus and settings reloads. Idle events and protected shortcuts send no request. Movement without a popup skips parsing. |
| Formatting | `core.lua` reverses client order. `smoke.lua` presses Alt-f before and after none-ls loads and with StyLua disabled or missing. One capable client receives the request and the expected edit appears. |
| Prettier configuration | `trust.lua` presses Alt-f with Mason and a project-local Prettier wrapper. In each directory, a top-level `prettier` setting in `package.json` takes precedence over one in `package.yaml`, followed by `.prettierrc`. Discovery skips unrelated manifests and stays within the trusted root, including symlink targets. Untrusted files use `--no-config`. If the YAML check fails, Neovim reports the error and leaves the buffer unchanged. The next attempt can retry. |
| PHP input and output | `php.lua` formats LF and CRLF templates and compares bytes after writing. A pass-through preserves trailing blank lines with either value of `fixeol` and with `noeol nofixeol`. The test inspects stdin for a missing terminator. Errors and changes through the first valid `<?php` or `<?=` tag must leave the buffer unmodified, even with an XML declaration or a lookalike tag. |
| Debugger windows | `smoke.lua` checks that F1, F2, F3 and canceling the F10 PHP picker preserve the DAP UI and a standalone REPL while idle. With simulated PHP listeners, the windows stay open across session switches and close when the last listener stops without an exit or termination event. |
| Git contents | `verify.lua` exports the index and requires a completion message from each suite. `core.lua` checks literal imports of local settings and DAP modules, including lazy callbacks. Include new integration fixtures in its offline presence check. |

One scripted sequence has a narrower guarantee. If a script deletes a hidden buffer and immediately calls `bufload()`, Neovim can create a swap header before the next event. `BufReadPre` removes it before reading the file contents. The test checks that no swap remains.

## Restore locked plugins

If the full verifier reports mismatches, review the listed commits first. Open Neovim with this checkout's configuration and run `:Lazy restore` to return to the locked versions. Confirm that `git diff -- nvim/lazy-lock.json` is empty. Rerun `nvim -l nvim/tests/verify.lua` and check for the core, privacy, smoke, and directory success messages.
