{ pkgs, ... }:

# `rex` for WSL: Rex's server and CLI run on Windows (the Rex app), this hands commands to its
# rex.com and opens local terminals in WSL (scripts/rex-wsl). Agents use it through the rex skill.
{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "rex";
      runtimeInputs = [ pkgs.coreutils ];
      text = builtins.readFile ../../scripts/rex-wsl;
    })
  ];
}
