{ inputs, pkgs, ... }:

# `rex` for WSL: Rex's server and CLI run on Windows (the Rex app), this hands commands to its
# rex.com and opens local terminals in WSL (scripts/rex-wsl). `rex -S` (remote servers) uses the
# Linux client instead, so it goes through WSL's ssh and keys. Agents use it through the rex skill.
{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "rex";
      runtimeInputs = [ pkgs.coreutils ];
      runtimeEnv.REX_REMOTE = "${inputs.rex.packages.${pkgs.stdenv.hostPlatform.system}.rex}/bin/rex";
      text = builtins.readFile ../../scripts/rex-wsl;
    })
  ];
}
