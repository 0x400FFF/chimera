{
  inputs,
  chimera,
  ...
}: {
  chimera.multiplexer = {
    base.homeManager = {
      pkgs,
      lib,
      ...
    }: {
      home.packages = with pkgs; [tuios];

      systemd.user.services.tuios-daemon = {
        Unit.Description = "TUIOS daemon (tuios-daemon)";
        Service = {
          Type = "simple";
          ExecStart = "${lib.getExe pkgs.tuios} daemon --service";
          WorkingDirectory = "%h";
          UnsetEnvironment = ["DISPLAY" "WAYLAND_DISPLAY" "XAUTHORITY"];
          KillMode = "process";
          Restart = "on-failure";
          RestartSec = "2";
        };
        Install.WantedBy = ["default.target"];
      };
    };

    machina-mori = {
      includes = [chimera.multiplexer.base];
    };
  };
}
