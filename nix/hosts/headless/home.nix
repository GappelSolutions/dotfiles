# Home for headless T3 Code servers whose system lives in another repo: standalone home-manager,
# `nix run .#homeConfigurations.headless.activationPackage` on the machine, or copied there.
{ lib, pkgs, ... }:

let
  # The shared shells alias docker to podman; these servers run Docker's daemon.
  dockerAliases = lib.mapAttrs (_: lib.mkForce) {
    docker = "docker";
    dcu = "docker compose up -d --build";
    dcd = "docker compose down";
  };
in
{
  imports = [
    ../dev/home.nix
    ../wsl/llm-proxy.nix
  ];

  home.packages = [ pkgs.claude-code pkgs.docker-client ];
  programs.zsh.shellAliases = dockerAliases;
  programs.bash.shellAliases = dockerAliases;

  # Azure DevOps over the PAT file, where a machine has one: there is no keyring or browser for GCM.
  programs.git.settings.credential."https://dev.azure.com".helper = [
    ""
    "!f() { test \"$1\" = get && test -r ~/.azure-devops-pat && printf 'username=pat\\npassword=%s\\n' \"$(cat ~/.azure-devops-pat)\"; }; f"
  ];
}
