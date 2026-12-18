# Claude Code on WSL and Windows through the company llm-proxy (NOVA/Infra
# docs/cloud-hetzner/llm-proxy.md). The key (client `laptop`) is the agenix
# secret ensor-llm-proxy-key (configuration.nix).
{ lib, pkgs, ... }:

let
  url = "https://dev.ensor.com/llm";
  keyFile = "/home/cgpp/.secrets/ensor/llm-proxy-key";

  # WSL: the shared settings plus the proxy; the key stays out of the store.
  # In its own directory, not at the store's top level: Claude Code watches the
  # settings file's parent directory (home-claude-config.nix).
  settings = pkgs.runCommand "claude-settings" { nativeBuildInputs = [ pkgs.jq ]; } ''
    mkdir $out
    jq --arg url ${url} --arg helper "cat ${keyFile}" \
      '.env = ((.env // {}) + {ANTHROPIC_BASE_URL: $url}) | .apiKeyHelper = $helper' \
      ${../../../claude/.claude/settings.json} > $out/settings.json
  '';
in
{
  home.file.".claude/settings.json".source = lib.mkForce "${settings}/settings.json";

  # Windows: its settings.json is Claude's own (not synced), so only the two env keys are merged in;
  # the key file also feeds yasb's llm-usage.ps1.
  home.activation.llmProxyWindows = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    win=$(/bin/wslpath -u "$(/mnt/c/Windows/System32/cmd.exe /c echo %USERPROFILE% 2>/dev/null | tr -d '\r')" 2>/dev/null || true)
    if [ -z "''${DRY_RUN:-}" ] && [ -r ${keyFile} ] && [ -d "$win/.claude" ]; then
      key=$(<${keyFile})
      printf '%s' "$key" > "$win/.claude/llm-proxy-key"
      s="$win/.claude/settings.json"
      [ -e "$s" ] || echo '{}' > "$s"
      ${pkgs.jq}/bin/jq --arg url ${url} --arg key "$key" \
        '.env = ((.env // {}) + {ANTHROPIC_BASE_URL: $url, ANTHROPIC_AUTH_TOKEN: $key})' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
    fi
  '';
}
