---
name: hitch-barman
description: Catches the user up on an old thread from a T3 side chat, so the main thread never sees it. Checks the thread's work (PRs, Stories and Tasks, branches, open asks) against live Azure DevOps or GitHub and the default branch, then per unit says DROP (and cleans up on the user's OK) or CONTINUE (where it stands, what's left, the next step). Use when the user says "catch up", "catch me up" or "where were we", or types /hitch-barman.
---

The user comes back to a thread after days or weeks. Pour them the state in 15 seconds, without a word in the main thread.

## 0. Side chat only

A T3 side chat (`/btw`, `/side`) is a fork of the main thread: full history, and a note starting "You are in a side chat beside the main thread" with "Use t3_thread_read on thread `<id>`". That `<id>` is the **main thread**.

No such note: reply only `Run me as /btw catch up, so this thread stays clean.` No tools, stop.

The main thread may be running in the same worktree. Never change it: no checkout, switch, stash, rebase, commit, push or edit there. `git fetch` (refs only) is fine. Never `t3_thread_send` to the main thread.

## 1. Units

Read what this thread was about: the forked history, its scratchpad file (open asks), and `t3_thread_read <main id>` for anything since the fork. List the units:
- each PR (Azure DevOps or GitHub) and branch/worktree the thread made
- each Story/Task it worked on (tower threads carry several)
- each open ask that's neither

## 2. Live state

The history says what was intended; only tools say what is. Per unit, after `git fetch origin`:
- **PR**: Azure `~/.claude/skills/hitch-tower/hitch-pr status <id>` (state, checks, votes), unresolved colleague threads (hitch-clerk § PR, Threads). GitHub `gh pr view <n> --json state,reviewDecision,statusCheckRollup,mergeable`.
- **Work items**: `az boards work-item show --id <id>`: state, assignee, the Story's other Tasks.
- **Drift**: what landed on `origin/<default>` since the merge base, in the files and APIs the branch touches (`git log <base>..origin/<default> -- <paths>`, then read the relevant hunks). Conflicts without touching the worktree: `git merge-tree --write-tree origin/<default> <branch>`. A clean merge doesn't prove the change still fits: check changed signatures, invariants, moved or deleted paths.
- **Someone else**: PRs by others, active or completed since the divergence, on the same work item or the same files.
- **Local**: dirty worktree (`git -C <wt> status --porcelain`), unpushed commits, processes the thread started (Rex tabs, port-forwards, background tasks), identified by recorded handle only.

## 3. Verdict

DROP only when the evidence is clear: merged or abandoned, fixed or removed on the default branch, superseded by a colleague's merged or further-along PR, or no longer relevant. Borderline: CONTINUE.

## 4. Report

Per unit, plain words, no commit logs or diff play-by-play:

**<PR/Story link or name>**: CONTINUE | DROP
- **What**: the problem and why it (still) matters, one sentence.
- **At**: PR state, checks, votes, unresolved comments, drift ("merges clean" or what conflicts or no longer fits).
- **Left**: 1–3 bullets, real blockers only.
- **Next**: one action or one decision, recommendation first.

Then a **Leftovers** line: dirty worktrees, unpushed commits, running processes.

For CONTINUE units, end with one code block: the message for the main thread to pick up from (rework to do, files that moved, comments to answer). The user hands it over with T3's side chat merge-back or pastes it. The main thread does all rebasing and code changes.

## 5. DROP, on the user's OK here

Ask once, for the DROP units together. On OK, per unit:
1. **Close**: Azure: load hitch-clerk, abandon the PR (`az repos pr update --id <id> --status abandoned`) with a one-line reason comment. Dropped Task back to `New`, unassigned; obsolete items `Removed` only if the user says so. Never a Feature. GitHub: `gh pr close <n> --comment "<reason>"`.
2. **Notify**: superseded by a colleague's open PR: comment there that ours (link) was closed in its favor; ask them to tell the user if theirs won't merge.
3. **Clean up**: stop the thread's processes by recorded handle (never by port or name pattern). Worktrees and branches: run `hitch-janitor <story-id>`. Leave dirty user files alone and list them.
4. **Settle**: all of it succeeded and no CONTINUE unit is left: `t3_thread_organize` with `action: settle`, `threadId: <main id>`. Any failure: report it, leave the main thread unsettled.
