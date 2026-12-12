{
  inputs,
  chimera,
  ...
}: {
  chimera.multiplexer = {
    base.homeManager = {pkgs, ...}: {
      home.packages = with pkgs; [tuios];

      # TODO: add a pre=configured tuios config
    };

    machina-mori = {
      includes = [chimera.herdr.base];
    };
  };
}
