{ pkgs, ... }:

{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "okd-run";
      # oc comes from the user profile.
      runtimeInputs = with pkgs; [ coreutils findutils gawk git gnugrep gnused gnutar gzip jq ];
      text = builtins.readFile ../../scripts/okd-run;
    })
  ];
}
