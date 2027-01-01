-- Bash language server configuration
return {
  -- Explicit cmd: no lspconfig defaults merge into this setup.
  cmd = { "bash-language-server", "start" },
  filetypes = { "sh", "bash", "zsh" },
}
