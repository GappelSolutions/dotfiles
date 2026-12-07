{ config, inputs, ... }:

# Personal Rex server (systemd user service) so the Windows Rex app and agents can attach over ssh
# (`rex hosts add dev ssh://cgpp@dev`, then `rex -S dev ...`); sessions keep running when the
# connection drops. Linger keeps it up while logged out. Not in home.nix: WSL imports that and has
# its own `rex` (hosts/wsl/rex.nix).
{
  users.users.cgpp.linger = true;

  # Rex terminals set TERM=xterm-rex; the guard sends xterm-256color to ssh hosts that lack it.
  # System-wide: home-manager doesn't manage ~/.ssh/config here, so programs.rex can't add it.
  programs.ssh.extraConfig = builtins.readFile
    "${config.home-manager.users.cgpp.programs.rex.package}/share/rex/ssh_config.d/50-rex.conf";

  home-manager.users.cgpp = {
    imports = [ inputs.rex.homeManagerModules.default ];
    programs.rex.enable = true;
    programs.rex.sshGuard = false;
    services.rex.enable = true;
  };
}
