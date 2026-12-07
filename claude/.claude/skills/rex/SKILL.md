---
name: rex
description: Run a process in a Rex terminal tab the user can see and take over, and read or type into it - for port-forwards, dev servers, REPLs (psql), TUIs (k9s), password or sudo prompts, long builds the user wants to watch - or in a persistent session on a remote Linux Rex server that survives SSH/VPN drops. Not for ordinary commands: those stay in Bash.
---

# Rex

Rex = the user's terminal + multiplexer (server holds sessions, clients attach). On WSL `rex` hands
commands to the Windows Rex app; terminals it opens run in WSL (`wsl.exe --cd $PWD -e zsh -lc CMD`).

## When

- Rex: the user should see it, use it too, or take it over; it prompts for a password; it's a TUI/REPL;
  it must outlive this agent (port-forward the user keeps).
- Bash: everything else, including background jobs only you read.
- `rex ls` fails (no Rex app, not WSL): fall back to Bash, say so once.

## Local (WSL)

```sh
# open: new tab in session wsl, not focused, stays after exit; keep the block ID
b=$(rex run --focus=false --keep-open --label 'pf gdm-core' --json -- 'oc --context gdm-dev -n cga port-forward svc/gdm-core 8080:80' | jq -r '.block_ids[0]')
# beside the user's pane only when asked: rex split -b <their block> --focus=false --json -- CMD
rex capture -b "$b" --trim | tail -n 40                # read
timeout 60 sh -c "until rex capture -b $b | grep -q 'Forwarding from'; do sleep 1; done"   # ready
rex send -b "$b" --submit 'select 1;'                   # type + Enter
rex send -b "$b" $'\003'                                # Ctrl-C
rex run --focus=false --wait -- 'make test'             # blocking, returns the exit status
rex block close -s wsl "$b"                             # close
```

- One arg after `--` = shell string (pipes ok); several = quoted word by word. `-c DIR` takes WSL paths.
- Session: `wsl` by default (`REX_AGENT_SESSION`); Rex refuses to guess between sessions.
- Close only block IDs you created. Leave ones the user still uses (port-forward) open and name them
  in the reply by label.
- Secrets: never in the command line, `--env` or `rex send` (Rex saves commands in plain text). A
  password prompt: tell the user which tab, wait (`grep` capture for the next output).

## Remote (`-S`)

`rex -S <host>` talks to a Linux Rex server over ssh; commands run there unchanged, sessions keep
running when the connection or VPN drops.

```sh
rex hosts add dev ssh://cgpp@dev        # once; rex hosts list
rex -S dev new deploy -- 'sudo nixos-rebuild switch --flake ~/dotfiles/nix#dev'
rex -S dev capture -s deploy --trim | tail -n 40
rex -S dev wait -s deploy --for 30m     # or poll capture
rex -S dev kill deploy                  # only sessions you made
```

Hosts with a Rex server: `dev` (`nix/hosts/dev/rex.nix`). Others: no `rex` there, use ssh.

## Never

- `rex skill setup`: writes into read-only `~/.claude` (home-manager); this skill replaces it.
- Focus-stealing (`--focus` default true) unless the user asked to look now.
- Closing or killing tabs/sessions you didn't open.
