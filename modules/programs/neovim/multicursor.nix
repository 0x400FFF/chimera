# chimera.nvf.multicursor — native Neovim 0.13 multicursor binds.
# The pinned nightly ships Q/zq/q=/gQ/[C/]C/g<C-a> natively; these leader
# binds mirror them and add a clear key, because <C-l> is taken by window nav.
{...}: {
  chimera.nvf.multicursor = {
    homeManager = {...}: {
      programs.nvf.settings.vim = {
        binds.whichKey.setupOpts.spec = [
          {
            "@1" = "<leader>m";
            group = "multicursor";
            mode = ["n"];
          }
        ];

        keymaps = [
          {
            key = "<leader>mm";
            mode = "n";
            silent = true;
            lua = true;
            action = "function() vim.cmd.normal('Q') end";
            desc = "Multicursor: Toggle Cursor";
          }
          {
            key = "<leader>mc";
            mode = "n";
            silent = true;
            lua = true;
            action = "function() vim.api.nvim_buf_clear_namespace(0, vim.api.nvim_create_namespace('nvim.multicursor'), 0, -1) end";
            desc = "Multicursor: Clear";
          }
          {
            key = "<leader>mj";
            mode = "n";
            silent = true;
            lua = true;
            action = "function() vim.cmd.normal(']C') end";
            desc = "Multicursor: Next Cursor";
          }
          {
            key = "<leader>mk";
            mode = "n";
            silent = true;
            lua = true;
            action = "function() vim.cmd.normal('[C') end";
            desc = "Multicursor: Prev Cursor";
          }
          {
            key = "<leader>mf";
            mode = "n";
            silent = true;
            lua = true;
            action = "function() vim.cmd.normal('q=') end";
            desc = "Multicursor: Toggle Follow";
          }
          {
            key = "<leader>mR";
            mode = "n";
            silent = true;
            lua = true;
            action = "function() local ns = vim.api.nvim_create_namespace('nvim.multicursor'); if #vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {}) == 0 then vim.cmd.normal('gQ') end end";
            desc = "Multicursor: Restore Cursors";
          }
        ];
      };
    };
  };
}