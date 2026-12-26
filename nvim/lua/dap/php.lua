local hostname = vim.env.NVIM_XDEBUG_HOST
if not hostname or hostname == "" then
  hostname = "127.0.0.1"
end

return {
  adapters = {
    type = "executable",
    command = "php-debug-adapter",
  },

  configurations = {
    {
      name = "Listen for Xdebug",
      hostname = hostname,
      type = "php",
      request = "launch",
      port = 9003,
    },
    {
      name = "Listen for Address",
      hostname = hostname,
      type = "php",
      request = "launch",
      port = 9003,
      pathMappings = {
        ["/var/www/html"] = "${workspaceFolder}",
      },
    },
  },
}
