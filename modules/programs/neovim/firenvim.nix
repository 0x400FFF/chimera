# chimera.nvf.firenvim Neovim side of the browser extension (host lives in browsers/librewolf.nix).
{...}: {
  chimera.nvf.firenvim = {
    homeManager = {pkgs, ...}: {
      programs.nvf.settings.vim = {
        startPlugins = [pkgs.vimPlugins.firenvim];
        luaConfigRC.firenvim = ''
          vim.g.firenvim_config = {
            globalSettings = { alt = "all" },
            localSettings = {
              [".*"] = {
                takeover = "always",
                priority = 0,
                selector = "textarea:not([readonly], [aria-readonly]), div[role=textbox], input[type=text], [contenteditable]:not([contenteditable=false]), .CodeMirror, .cm-content, .monaco-editor, .ace_editor",
              },
            },
          }
        '';
      };
    };
  };
}
