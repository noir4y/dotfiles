local dap = require("dap")
vim.fn.sign_define("DapBreakpoint", { text = "⊚", texthl = "DiagnosticError" })

local php = require("dap.php")
dap.adapters.php = php.adapters
dap.configurations.php = php.configurations

local map = vim.keymap.set
map("n", "<F1>", "<cmd>lua require('dap').step_over()<CR>")
map("n", "<F2>", "<cmd>lua require('dap').step_into()<CR>")
map("n", "<F3>", "<cmd>lua require('dap').step_out()<CR>")
map("n", "<F4>", "<cmd>lua require('dap').restart()<CR>")
map("n", "<F5>", "<cmd>lua require('dap').toggle_breakpoint()<CR>")
map("n", "<F9>", "<cmd>lua require('dapui').toggle()<CR>")
map("n", "<F10>", "<cmd>lua require('dap').continue()<CR>")
