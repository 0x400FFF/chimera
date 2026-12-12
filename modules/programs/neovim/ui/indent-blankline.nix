# chimera.nvf.ui.indent-blankline indent guide + scope line, using NVF's
# declarative highlights and setup options (no ibl hooks).
{...}: {
  chimera.nvf.ui = {
    homeManager = {lib, ...}: {
      programs.nvf.settings.vim = {
        visuals = {
          indent-blankline.enable = true;
          rainbow-delimiters.enable = true;
        };
      };
    };
  };
}
