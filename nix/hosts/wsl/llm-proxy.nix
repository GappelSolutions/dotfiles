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

  # T3 Code's Usage > Limits: the proxy's /usage in T3's "HTTP quota source" shape
  # ({version: 1, accounts: [{id, label, providerInstanceId?, windows: [...]}]}), on localhost
  # for T3's server in this WSL. Pool = mean over the Claude accounts, soonest reset (as yasb).
  usagePort = 47318;
  usageT3 = pkgs.writers.writePython3 "llm-usage-t3" { doCheck = false; } ''
    import base64, json, urllib.request
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    WINDOWS = [("five_hour", "session", "5h"), ("seven_day", "weekly", "Weekly")]

    def fetch():
        key = open("${keyFile}").read().strip()
        auth = base64.b64encode(f"laptop:{key}".encode()).decode()
        req = urllib.request.Request("${url}/usage", headers={"Authorization": f"Basic {auth}"})
        with urllib.request.urlopen(req, timeout=8) as r:
            return json.load(r)

    def windows(acc):
        return [{"id": w, "kind": kind, "label": label, "usedPercent": acc[w]["used"],
                 **({"resetsAt": acc[w]["resets_at"]} if acc[w].get("resets_at") else {})}
                for w, kind, label in WINDOWS if acc.get(w)]

    def t3(usage):
        ok = [a for a in usage["accounts"] if a["ok"]]
        claude = [a for a in ok if a["provider"] == "claude"]
        out = []
        if claude:
            pool = {}
            for w, _, _ in WINDOWS:
                vals = [a[w] for a in claude if a.get(w)]
                if vals:
                    resets = sorted(v["resets_at"] for v in vals if v.get("resets_at"))
                    pool[w] = {"used": round(sum(v["used"] for v in vals) / len(vals), 1),
                               "resets_at": resets[0] if resets else None}
            out.append({"id": "claude-pool", "label": f"Claude pool ({len(claude)})",
                        "providerInstanceId": "claudeAgent", "windows": windows(pool)})
        out += [{"id": f"{a['provider']}:{a['email']}", "label": f"{a['provider']} {a['email']}",
                 "windows": windows(a)} for a in ok]
        return {"version": 1, "accounts": out}

    class H(BaseHTTPRequestHandler):
        def do_GET(self):
            try:
                body, code = json.dumps(t3(fetch())).encode(), 200
            except Exception as e:
                body, code = json.dumps({"error": str(e)}).encode(), 502
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *a):
            pass

    ThreadingHTTPServer(("127.0.0.1", ${toString usagePort}), H).serve_forever()
  '';
in
{
  home.file.".claude/settings.json".source = lib.mkForce "${settings}/settings.json";

  # Registered in T3 by hand (Settings > Providers > usage sources): HTTP quota source,
  # http://127.0.0.1:47318/, no token.
  systemd.user.services.llm-usage-t3 = {
    Unit.Description = "llm-proxy usage for T3 Code's Limits page";
    Service = {
      ExecStart = "${usageT3}";
      Restart = "always";
      RestartSec = 10;
    };
    Install.WantedBy = [ "default.target" ];
  };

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
