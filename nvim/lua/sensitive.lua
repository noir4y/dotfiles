local M = {}

M.patterns = {
  ".env",
  ".env.*",
  "*.pem",
  "*.key",
  "*.p12",
  "*.pfx",
  "id_rsa",
  "id_dsa",
  "id_ecdsa",
  "id_ecdsa_sk",
  "id_ed25519",
  "id_ed25519_sk",
}

-- 'backupskip' also uses these globs and obeys 'fileignorecase'.
for i, glob in ipairs(M.patterns) do
  M.patterns[i] = glob:gsub("%l", function(letter)
    return "[" .. letter .. letter:upper() .. "]"
  end)
end

local pattern = vim.regex(vim.fn.glob2regpat("{" .. table.concat(M.patterns, ",") .. "}"))

local function matches_name(path)
  return pattern:match_str(vim.fs.basename(path)) ~= nil
end

function M.is_alias(path)
  local link = path ~= "" and vim.uv.fs_readlink(path)
  if not link then
    return false
  end
  -- Also cover a new file behind a dangling link.
  return matches_name(link) or matches_name(vim.uv.fs_realpath(path) or "")
end

function M.matches(path)
  return matches_name(path) or M.is_alias(path)
end

function M.protected(buf)
  return vim.b[buf].sensitive_history or M.matches(vim.api.nvim_buf_get_name(buf))
end

return M
