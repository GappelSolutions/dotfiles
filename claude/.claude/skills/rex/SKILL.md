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
b=$(rex run --focus=false --keep-open --label 'pf api' --json -- 'kubectl -n demo port-forward svc/api 8080:80' | jq -r '.block_ids[0]')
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

`rex -S ssh://<user>@<host>` talks to the Rex server on a Linux host over ssh; commands run there
unchanged, sessions keep running when the connection or VPN drops. On WSL this uses the Linux
client (WSL's ssh, keys and known_hosts), not the Windows app: give the full `ssh://` URL, not a
`rex hosts` name (those are the Windows app's).

```sh
h=ssh://<user>@<host>
b=$(rex -S "$h" new deploy --json -- sh -c 'make build 2>&1 | tee build.log' |
  jq -r '.initial_windows[0].block_ids[0]')   # session "deploy", its terminal block
rex -S "$h" capture -s deploy --trim | tail -n 40
rex -S "$h" wait "$b" --for 30m         # the command's exit status
rex -S "$h" kill deploy                 # only sessions you made: they outlive their command
```

Hosts with a Rex server for every admin: the NOVA/Infra machines (its `modules/rex`).
Remote `-- CMD`: one arg is a program name, not a shell line: words, or `sh -c '…'`.
`rex -S` says "rex was not found on …": no Rex there, use ssh.
`wait <session>` never returns: a session stays (empty) after its command exits. Wait on the block.

## Never

- `rex skill setup`: writes into read-only `~/.claude` (home-manager); this skill replaces it.
- Focus-stealing (`--focus` default true) unless the user asked to look now.
- Closing or killing tabs/sessions you didn't open.
