local map = vim.keymap.set
local opt = { noremap = true, silent = true }

-- Remap space as leader key
vim.g.mapleader = " "

-- Move cursor
map("n", "j", "gj", opt)
map("n", "k", "gk", opt)
map("n", "J", "^", opt)
map("n", "K", "$", opt)

if vim.g.vscode then
  map("n", "<leader>f", "<cmd>call VSCodeNotify('workbench.action.quickOpen')<CR>", opt)
  map("n", "<leader>o", "<cmd>call VSCodeNotify('workbench.action.files.openLocalFileFolder')<CR>", opt)
  map("n", "<leader>l", "<cmd>call VSCodeNotify('workbench.action.focusRightGroup')<CR>", opt)
  map("n", "<leader>h", "<cmd>call VSCodeNotify('workbench.action.focusLeftGroup')<CR>", opt)
  map("n", "<leader>v", "<cmd>call VSCodeNotify('workbench.action.splitEditorRight')<CR>", opt)
  map("n", "<leader>s", "<cmd>call VSCodeNotify('workbench.action.splitEditorDown')<CR>", opt)
else
  -- ESC
  map("i", "jj", "<ESC>", opt)
  map("n", "<Esc><Esc>", ":<C-u>nohl<CR>", opt)

  -- Split window
  map("n", "<leader>v", "<cmd>vs<CR>", opt)
  map("n", "<leader>s", "<cmd>sp<CR>", opt)

  -- Better window navigation
  map("n", "<leader>h", "<C-w>h", opt)
  map("n", "<leader>j", "<C-w>j", opt)
  map("n", "<leader>k", "<C-w>k", opt)
  map("n", "<leader>l", "<C-w>l", opt)

  -- Private callbacks let us remove only our own bindings on detach.
  local function binding(action, method)
    return {
      method = method and "textDocument/" .. method,
      callback = function()
        action()
      end,
    }
  end
  local lsp_keys = {
    gh = binding(vim.lsp.buf.hover, "hover"),
    ["<C-]>"] = binding(vim.lsp.buf.definition, "definition"),
    gn = binding(vim.lsp.buf.rename, "rename"),
    ga = binding(vim.lsp.buf.code_action, "codeAction"),
    ge = binding(vim.diagnostic.open_float),
  }
  vim.api.nvim_create_autocmd({ "LspAttach", "LspDetach" }, {
    callback = function(event)
      -- LspDetach fires while the departing client is still attached.
      local clients = vim.tbl_filter(function(client)
        return client.name ~= "null-ls"
          and client.name ~= "copilot"
          and not (event.event == "LspDetach" and client.id == event.data.client_id)
      end, vim.lsp.get_clients({ bufnr = event.buf }))
      local current = {}
      for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(event.buf, "n")) do
        current[mapping.lhs] = mapping
      end
      for key, spec in pairs(lsp_keys) do
        local available = vim.iter(clients):any(function(client)
          return not spec.method or client:supports_method(spec.method, event.buf)
        end)
        if available and not current[key] then
          map("n", key, spec.callback, { buffer = event.buf, silent = true })
        elseif not available and current[key] and current[key].callback == spec.callback then
          vim.keymap.del("n", key, { buffer = event.buf })
        end
      end
    end,
  })
  map("n", "<A-f>", function()
    -- The plugin loads this module on BufReadPre or BufNewFile.
    local provider = package.loaded["settings.null-ls"]
    if type(provider) == "table" then
      return provider.format()
    end
    vim.notify("No formatter available for this buffer", vim.log.levels.WARN)
  end, opt)

  -- fzf
  vim.cmd([[
    highlight FzfLuaNormal guibg=#383850
    highlight FzfLuaBorder guibg=#383850
  ]])

  map("n", "<leader>f", '<cmd>lua require("fzf-lua").files()<CR>', opt)
  map("n", "<leader>g", '<cmd>lua require("fzf-lua").live_grep()<CR>', opt)
  map("n", "<leader>b", '<cmd>lua require("fzf-lua").buffers()<CR>', opt)
  map("n", "<leader>e", '<cmd>lua require("fzf-lua").git_status()<CR>', opt)

  -- Airline
  map("n", "<C-p>", "<cmd>bprevious<CR>", opt)
  map("n", "<C-n>", "<cmd>bnext<CR>", opt)

  -- Filetree
  map("n", "<leader>ft", "<cmd>NvimTreeToggle<CR>", opt)

  -- WindowResize
  vim.g["winresizer_start_key"] = "<Leader>w"
  map("n", "<leader>w", "<cmd>WinResizerStartResize<CR>", opt)
end
