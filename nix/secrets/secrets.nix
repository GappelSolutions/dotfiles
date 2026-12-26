# Agenix secrets configuration
#
# This file declares which public keys can decrypt each secret.
# The master key is your age identity - keep the private key safe!
#
# To get your public key from your master.key:
#   age-keygen -y ~/.age/master.key
#
# Then replace the placeholder below with your actual public key.

let
  # Your age master public key (replace this after running bootstrap)
  masterKey = "age1g6lu0x2sgal3gzegdgmwz4rgcr6phg3kpm8mnrk7cwvs7kpfpp0qh75uvl";

  # You can add additional keys for other machines if needed
  # machine2 = "age1...";
in
{
  # SSH Keys
  "ssh-github-personal.age".publicKeys = [ masterKey ];
  "ssh-github-work.age".publicKeys = [ masterKey ];
  "ssh-azure.age".publicKeys = [ masterKey ];

  # Tokens
  "azure-devops-pat.age".publicKeys = [ masterKey ];

  # Proxmox root password, hw-pve-stage and hw-pve-dev
  "pve-root-password.age".publicKeys = [ masterKey ];

  # sudo password of ens-admin on the ensor DNS/DHCP host (hw-dns, 172.25.64.10)
  "ensor-dns-admin.age".publicKeys = [ masterKey ];

  # cgpp's token for the model API on hw-hitch-one, from Infra secrets/llama-api-keys.age; re-copy after rotating there
  "hitch-one-api-key.age".publicKeys = [ masterKey ];

  # Copies of Watcher_GDM server/secrets/{gap,dashboard}-env.age; re-copy after rotating there
  "ensor-gap-env.age".publicKeys = [ masterKey ];
  "ensor-dashboard-env.age".publicKeys = [ masterKey ];

  # Postgres logins, deployed as ~/.pgpass
  "pgpass.age".publicKeys = [ masterKey ];

  # Work config, kept out of this public repo
  # Work context for Claude, deployed as ~/.claude/ensor.md: only what the work repos don't document
  "claude-ensor.age".publicKeys = [ masterKey ];
  "work-zsh.age".publicKeys = [ masterKey ];
  # OpenBao root tokens per oc context (`<context>=<token>` lines), read by `kbao` in work-zsh
  "openbao-tokens.age".publicKeys = [ masterKey ];
  # OpenBao static seal key per cluster: base64 `data.key` of platform-secrets/openbao-static-seal-key, needed to open a raft snapshot
  "openbao-seal-key-gdm-dev.age".publicKeys = [ masterKey ];
  "lazyops-config.age".publicKeys = [ masterKey ];
  # Vaultwarden master password of christian.gappel@ensor.com (vault.ensor.test, org ensor)
  "vaultwarden-master-password.age".publicKeys = [ masterKey ];
  # GDM UI login `cga` (Christian Gappel), same password on the dev-cluster namespaces cga, cga2-cga5 and ersys
  "gdm-ui-cga-password.age".publicKeys = [ masterKey ];
  # hitch-agents login body {"user", "password"} (agents.hitch.ensor.test), used by the hitch-share skill
  "hitch-agents-login.age".publicKeys = [ masterKey ];
  # llm-proxy client key `laptop` (NOVA/Infra docs/cloud-hetzner/llm-proxy.md), bare; WSL + Windows Claude
  "ensor-llm-proxy-key.age".publicKeys = [ masterKey ];
  # civrev-like Android release keystore (PKCS12, alias civrev-like) and its store password; deployed to
  # ~/.secrets/civrev-like/ for run-windows --export. Lose it and no update installs over the release build.
  "civrev-android-release-p12.age".publicKeys = [ masterKey ];
  "civrev-android-release-pass.age".publicKeys = [ masterKey ];
}
