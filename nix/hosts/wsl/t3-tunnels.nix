# T3 Code servers on other machines, linked to this one's T3 through SSH: T3 links only https or
# loopback addresses, and this way the servers open no port. Linked once with `t3 environment link`.
{ lib, pkgs, ... }:

let
  servers = {
    # civrev-like only, never work
    compute = { port = 47331; target = "cgpp@192.168.178.55"; };
    # work, needs the VPN
    vm-agents = { port = 47332; target = "cgpp@172.25.65.33"; };
  };
in
{
  systemd.user.services = lib.mapAttrs' (name: s: lib.nameValuePair "t3-tunnel-${name}" {
    Unit.Description = "SSH tunnel to T3 Code on ${name}";
    Service = {
      ExecStart = "${pkgs.openssh}/bin/ssh -N -o BatchMode=yes -o ExitOnForwardFailure=yes -o ConnectTimeout=10 -o ServerAliveInterval=15 -L 127.0.0.1:${toString s.port}:127.0.0.1:3773 ${s.target}";
      Restart = "always";
      # Off the VPN or away from home it just keeps trying; slow enough not to trip sshd's penalties.
      RestartSec = 30;
    };
    Install.WantedBy = [ "default.target" ];
  }) servers;
}
