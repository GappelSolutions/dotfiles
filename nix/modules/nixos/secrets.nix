{
  age.identityPaths = [
    "/home/cgpp/.age/master.key"
  ];

  age.secrets = {
    azure-devops-pat = {
      file = ../../secrets/azure-devops-pat.age;
      path = "/home/cgpp/.azure-devops-pat";
      owner = "cgpp";
      mode = "600";
    };
    pgpass = {
      file = ../../secrets/pgpass.age;
      path = "/home/cgpp/.pgpass";
      owner = "cgpp";
      mode = "600";
    };
    # The paths ~/.claude/ensor.md documents
    ensor-dns-admin = {
      file = ../../secrets/ensor-dns-admin.age;
      path = "/home/cgpp/.secrets/ensor/dns-admin";
      owner = "cgpp";
      mode = "600";
    };
    hitch-one-api-key = {
      file = ../../secrets/hitch-one-api-key.age;
      path = "/home/cgpp/.secrets/ensor/hitch-one-api-key";
      owner = "cgpp";
      mode = "600";
    };
    ensor-pve-root = {
      file = ../../secrets/pve-root-password.age;
      path = "/home/cgpp/.secrets/ensor/pve-root";
      owner = "cgpp";
      mode = "600";
    };
    ensor-gap-env = {
      file = ../../secrets/ensor-gap-env.age;
      path = "/home/cgpp/.secrets/ensor/gap.env";
      owner = "cgpp";
      mode = "600";
    };
    ensor-dashboard-env = {
      file = ../../secrets/ensor-dashboard-env.age;
      path = "/home/cgpp/.secrets/ensor/dashboard.env";
      owner = "cgpp";
      mode = "600";
    };
    # Work config, kept out of this public repo
    claude-ensor = {
      file = ../../secrets/claude-ensor.age;
      path = "/home/cgpp/.claude/ensor.md";
      owner = "cgpp";
      mode = "600";
    };
    work-zsh = {
      file = ../../secrets/work-zsh.age;
      path = "/home/cgpp/.work.zsh";
      owner = "cgpp";
    };
    openbao-tokens = {
      file = ../../secrets/openbao-tokens.age;
      owner = "cgpp";
      mode = "400";
    };
    lazyops-config = {
      file = ../../secrets/lazyops-config.age;
      path = "/home/cgpp/.config/lazyops/config.toml";
      owner = "cgpp";
    };
    # civrev-like Android release signing (run-windows --export reads these paths by default)
    civrev-android-release-p12 = {
      file = ../../secrets/civrev-android-release-p12.age;
      path = "/home/cgpp/.secrets/civrev-like/android-release.p12";
      owner = "cgpp";
      mode = "600";
    };
    civrev-android-release-pass = {
      file = ../../secrets/civrev-android-release-pass.age;
      path = "/home/cgpp/.secrets/civrev-like/android-release.pass";
      owner = "cgpp";
      mode = "600";
    };
  };
}
