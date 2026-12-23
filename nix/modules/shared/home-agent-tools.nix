{ config, pkgs, ... }:

let
  agentOfEmpiresSeed = pkgs.writeText "agent-of-empires-config.toml" ''
    default_profile = ""

    [theme]
    name = "deep-ocean"
    color_mode = "truecolor"
    idle_decay_minutes = 0

    [telemetry]
    enabled = false

    [session]
    default_tool = "claude"
    yolo_mode_default = true
    live_send_exit_chord = "C-q"
    live_send_leader = "C-b"
    new_session_attach_mode = "live_send"
    default_attach_mode = "live_send"
    click_action = "live_send"
    confirm_before_quit = false

    [session.custom_agents]
    claude = "claude --verbose"
    omp = "omp"

    [session.agent_detect_as]
    omp = "pi"

    [session.agent_acp_cmd]
    omp = "omp acp"

    [diff]
    split_view = true

    [app_state]
    has_seen_welcome = true
    has_responded_to_telemetry = true
  '';
in
{
  home.activation.bootstrapAgentOfEmpiresConfig =
    config.lib.dag.entryAfter [ "writeBoundary" ] ''
      config_dir="$HOME/.config/agent-of-empires"
      config_file="$config_dir/config.toml"

      if [ ! -e "$config_file" ]; then
        mkdir -p "$config_dir"
        install -m 0600 ${agentOfEmpiresSeed} "$config_file"
      fi
    '';

  # T3 Code shells out to opencode and lists its models. The allowlist hides opencode's own free ones.
  xdg.configFile."opencode/opencode.json".text = builtins.toJSON {
    "$schema" = "https://opencode.ai/config.json";
    enabled_providers = [ "nix-hitch-one" ];
    model = "nix-hitch-one/qwen4";
    provider.nix-hitch-one = {
      npm = "@ai-sdk/openai-compatible";
      name = "hitch";
      options = {
        # Plain LAN IP: the box has no DNS name.
        baseURL = "http://172.25.65.31:8080/v1";
        apiKey = "{file:${config.home.homeDirectory}/.secrets/ensor/hitch-one-api-key}";
      };
      models.qwen4 = {
        name = "Qwen4 35B-A3B";
        limit = { context = 262144; output = 32768; };
      };
    };
  };
}
