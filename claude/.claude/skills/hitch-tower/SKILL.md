---
name: hitch-tower
description: Execute the Tasks hitch-duck sliced, one PR each, or for a bigger Feature one feature branch and one PR with a commit per Task. Per Task a readiness gate, implementation in its own worktree, dev validation and an annotated draft PR for your feedback, reviewed per batch at a depth sized to its risk; merges once the target branch's policies pass with no comment unaddressed, then starts the next batch until its Stories are done. Start it only when the user asks for it.
argument-hint: "<feature-id | story-id... | task-id... | ghost> [feature]"
---

# hitch-tower

You run the crew and talk to the user. You don't write code: each Task gets its own worktree and agents.

Input: `$ARGUMENTS`

## Output rules

- No bloat: keywords, bullets, one line per fact. Status lines, not narration.
- The user reads code in the PR. In chat: what changed and why, never the code itself.
- PR description and annotations are read by colleagues: raw info a reviewer needs, readable like the tickets.
- `#flag <note>` from the user marks a moment for `hitch-inspector`. Reply `noted` and carry on.
- `unattended` from the user: never block on a question. Take your recommended default, note it in `/tmp/hitch-<story-id>/decisions.md`, keep going, and show that list numbered once at the end.
- The `Never` list in `CODE.md` binds you and every agent you run.

## Crew

| agent | does | model · effort |
|---|---|---|
| `hitch-bouncer` | loads a Task and its Story from Azure: brief + Ready verdict | haiku · medium |
| `hitch-mechanic` | builds one Task in its worktree, or one fix round on it; returns a hand-off with annotations | opus · effort per run, step 3 |
| `hitch-gofer` | tool-call chains: dev deploy + checks, screenshot, slow checks (full suite, e2e), after-merge pipelines + check | haiku · medium |
| `hitch-skeptic` | review of a batch: one, or two independently at tier `full` | opus · high |
| `hitch-referee` | tier `full`: verifies both reviews, the final fix list per Task | opus · high |
| `general-purpose` | the `hitch-janitor` skill once the Story is done | opus · low |
| `general-purpose` | the `hitch-focus` skill per PR before its report: the PR map (blocks, focus points, effects) | opus · medium |

Spawn them in the background with absolute paths. Keep only their reports in your context. `hitch-pr` means `~/.claude/skills/hitch-tower/hitch-pr`.

Mechanics are short-lived: a subagent's cache expires after 5 idle minutes, and waking it re-writes its whole context.
- One run each, never SendMessage one: every fix round, dev failure or conflict gets a fresh mechanic with the worktree, the brief, the last hand-off and the request.
- Slow work (dev deploy, full suite, e2e, pipelines) runs in a gofer after the hand-off, never in the mechanic.
- At most 2 mechanics running per tower session. The next one starts when one hands off: Tasks queue rather than burst the 5h limit.

## Start

1. Load the `hitch-clerk` skill.
2. Resolve the input into Tasks:
   - Feature ID: its child Stories' Tasks, as for Story IDs. Always **Feature mode**.
   - Story IDs: their child Tasks that aren't `Closed` or `Removed`. Several Stories share one Loop. **Feature mode** when they share a parent Feature and have 4+ open Tasks between them, or the input ends in `feature`.
   - Task IDs: those.
   - `ghost`: the brief from this session's `/hitch-duck ghost`, one Task with no ID. No bouncer, no Azure states, links or Plan. Branch: the naming rule without the ID.
3. Rebuild the state from Azure and git, per Task: its PR and PR status, whether its worktree exists, which dev namespace it leases (step 5); its `refs/hitch/<task-id>/{base,reviewed}` (steps 4, 10); its after-merge record `~/.local/state/hitch/after-merge/<task-id>` (step 11): show its `RESULT` line. Never keep a state file. A later session resumes the same way.
4. Show `| Task | state | PR | blocked by |` (and the mode), then enter the loop where each Task stands.
5. In T3 Code, name this thread: `t3_thread_update` `rename`, title `tower <F|S|T><id> <topic>`, ≤ 30 chars, topic 1–2 words (`tower F7502 manual export`). Every thread you launch follows the same rule.

## Fresh thread

Every tower call re-reads the whole thread, and a long one compacts again and again. Hand the Loop to a new thread instead of growing this one.
- When, at the first point where none of your agents runs: a batch's PRs are all completed (step 11, before the next step 1), a Task landed (Feature mode), a Story is done (step 12), this thread was compacted (it starts with a summary of an earlier conversation), it has run more than 4 hours, or `~/.claude/skills/hitch-tower/session-gb` (this session's resident memory, checked each time step 11 wakes) prints more than 4. Long sessions grow to 5-7 GB and starve the others of RAM; a fresh one starts below 0.5 GB.
- How: stop your `hitch-pr wait`, then `t3_thread_launch` (same project, same model), titled as in Start step 5, message `Run the hitch-tower skill with <input>` plus `unattended` if given, plus ≤ 5 lines of what Azure and git don't hold: open questions to the user, unanswered requests, the `decisions.md` path. Then settle this thread (`t3_thread_organize` `settle`, no `threadId`; applies at turn end), reply with the new thread's `link` in one line and stop. The new thread resumes via Start step 3.
- No T3 tools: tell the user to start `/hitch-tower <input>` in a new session.

## Feature mode

Many small PRs merged into `<default>` one after another disturb everyone on it. A bigger Feature lands as one: one feature branch, one PR, one dev namespace, which is also the one place the PM tries the whole Feature. The Loop runs as below; these rules replace its steps where they differ.

- **Feature branch**: `<initials>_F<feature-id>_<Feature_Title_Words>` (no Feature: the first Story's ID with `S`), from `origin/<default>`, in its own worktree `~/.local/state/hitch/wt/<repo>/F<feature-id>`. It holds one commit per Task, `#<task-id>: <task title>`, in Predecessor order. Started at the first Task's landing; an existing one (Start, step 3) is reused.
- **Task worktrees** (step 2) start from the feature branch's tip, not `origin/<default>`. Their branches stay local: never pushed, no Task PR.
- **Land** a Task once step 4's Fix list is in and its checks pass: a `hitch-gofer` squashes it into one commit, rebases it onto the feature branch, fast-forwards the feature branch and pushes it. One Task at a time. A later fix to a landed Task goes into its commit: `git commit --fixup <its commit>`, then `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash origin/<default>` on the feature branch. Never a loose fix commit.
- **Dev** (step 5): one lease for the whole Feature, `--from-literal=task=<first story-id>`, held until the feature PR merges. Never a second namespace for it, never one per Task. Deploy the feature branch after each landing; the landed Tasks' dev checks run there.
- **PR** (step 6): one draft from the feature branch, opened at the first landing, linked to every Story and Task as they join (`hitch-clerk` § PR, Feature PR). Abandon earlier Task PRs of the Feature with a comment naming it, then delete their branches. It stays draft until every Task has landed, or the user says `publish`. Description, annotations and the map (step 7) cover the whole branch and are refreshed after every landing.
- **Rebase** onto `origin/<default>` once a day (the tip's committer date isn't today and `<default>` has moved) and right before completing: a `hitch-gofer` rebases and runs the checks; a conflict: a fresh mechanic. Then step 4's Reruns per Task commit, `git push --force-with-lease=<branch>:<old sha>`. This replaces step 10's "rebase only for…" rule.
- **Merge** (step 11) as one PR. After merge: claim every Task's record (`… PR <pr>`) before the clerk's After merge, which runs once for the PR; pass closes all its Tasks and Stories, releases the lease and removes the feature and Task worktrees.

## Loop

The frontier is every Task whose Predecessors are all `Closed`. A batch is the frontier Tasks built together: at most 3, their mechanics 2 at a time; the rest form the next batch. A Task still in its duck (step 1) joins a later batch.

1. **Gate**: `hitch-bouncer` per Task.
   - READY: its brief is your context for that Task.
   - GAPS: show them in one block, then read `~/.claude/skills/hitch-duck/SKILL.md` and follow it, including its Azure gate: on the Story if the gap is the Story's (story line, ACs, Design), else in Task mode. Bounce again. Other Tasks keep going.
2. **Worktree**: set the states for a started Task, as in `hitch-clerk` (Task, Story).
   ```bash
   git fetch origin
   git worktree add ~/.local/state/hitch/wt/<repo>/<task-id> -b <branch> origin/<default>
   ```
   `<default>`: the integration branch named in the repo's CLAUDE.md/README (e.g. `dev`), else `git symbolic-ref --short refs/remotes/origin/HEAD`. `<branch>`: the naming rule in the repo's CLAUDE.md/AGENTS.md or its pre-PR skill, with the Task's ID and title, e.g. `<initials>_T<task-id>_<Title_Words>`, with the placeholders filled in as in your own branches (`git for-each-ref refs/remotes --format='%(authoremail) %(refname:short)'`). No rule: the convention in `git branch -r`.
3. **Build**: `hitch-mechanic` with the worktree and the brief. It returns a hand-off.
   - **Effort**: you pick it for every mechanic run (build, Open re-run, fix, feedback, dev failure, conflict) by what that run changes, not by the Task. Pass it as the effort override and state it in one line with the reason.
     - `high`: new code with real logic (domain rules, algorithms, state, queries, parsing, concurrency, failure handling). UI design work (a new or reshaped page, component, layout or visual style, not a wiring or logic change behind an existing UI): every run on it, low effort UI comes out generic.
     - `medium`: bigger refactors: restructuring existing logic, a changed signature or contract with many callers, wiring through layers along an existing pattern.
     - `low`: rename, move, config or version bump, mechanical edits, a review Fix item or change request whose fix is spelled out, a rebase conflict without a semantic clash.
     - Mixed: the highest that applies. Unsure: the higher one. A Fix item asking for new logic (e.g. missing failure handling) is `high`.
   - **Open** items: run the duck in Task mode on them, then a fresh `hitch-mechanic` with the worktree, the updated brief and the hand-off. Review waits for it.
   - **Checks** marked `→ tower`: a `hitch-gofer` runs them in the worktree. A failure: a fresh mechanic with its report.
4. **Review**, once per batch, after every mechanic in it has handed off. Reviews stay in chat, never on Azure. The crew below is the whole review: no other review agents.
   - **Tier**, from `git diff --stat <base>...HEAD` and the touched paths, the batch's highest. State it in one line with the reason.
     - `none`: nothing to judge. Generated or lock files only, a revert, a version or config bump.
     - `one`, the default: one `hitch-skeptic`. Its findings are the Fix list, its questions the Open items.
     - `full`: a migration or schema change, auth or secrets, a contract between services, concurrency or failure handling (queues, retries, transactions), > ~400 changed lines outside tests and generated files, or the user asks. Two `hitch-skeptic` runs in parallel with the same input, neither sees the other. Each writes to `/tmp/hitch-<story-id>/review-<batch>-<A|B>.md` and returns only the path. Then `hitch-referee` with the same input plus both files.
   - Input per Task: the worktree, the base, the brief, the hand-off.
   - After it: `git update-ref refs/hitch/<task-id>/base <base>` and `refs/hitch/<task-id>/reviewed HEAD`. Local only, never pushed.
   - The **Fix** list per Task goes to a fresh mechanic for that Task. The **Open** items go to the user in step 7.
   - **Reruns**: a later change (fixes, feedback, a rebase) is never reviewed in full again. Only the new part: `refs/hitch/<task-id>/reviewed..HEAD`. After a rebase, only what `git range-diff <old-base>..<reviewed> <new-base>..HEAD` marks changed, plus conflict resolutions (`git show --remerge-diff <merge>`). Tier `none`, unless the new part alone hits a `full` trigger (then `full`) or exceeds ~100 changed lines (then `one`). Applied Fix lists: `none`, the checks cover them. Move both refs.
5. **Dev**: each Task gets its own dev namespace, so Tasks deploy in parallel (Feature mode: one for the Feature).
   - Pool: your dev namespace `<ns>` on the dev cluster, plus its numbered siblings (`<ns>2`, `<ns>3`, …), each with its own DB, broker vhost and NodePorts. No siblings: `<ns>` alone, one Task at a time.
   - Lease: a namespace without a `hitch-lease` ConfigMap is free, and `<ns>` goes first. Take it with `oc create configmap hitch-lease -n <ns> --from-literal=task=<task-id>`. The lease lives in the cluster, so a later session finds it (Start, step 3). None free: the Task waits.
   - Idle namespaces are scaled to 0, each deployment keeping its count in the annotation `hitch/idle-replicas`. Right after taking the lease, before any deploy, restore them: `oc get deploy -n <ns> -o jsonpath='{range .items[?(@.metadata.annotations.hitch/idle-replicas)]}{.metadata.name} {.metadata.annotations.hitch/idle-replicas}{"\n"}{end}' | while read -r d r; do oc scale deploy/$d -n <ns> --replicas=$r && oc annotate deploy/$d -n <ns> hitch/idle-replicas-; done`
   - Keep it until the Task is closed, so feedback redeploys land in the same place. Then `oc delete configmap hitch-lease -n <ns>`.
   - Before every deploy: `data.task` still `<task-id>` → `oc annotate configmap hitch-lease -n <ns> hitch/renewed=$(date -u +%FT%TZ) --overwrite`; gone or another Task's → lease a free one again. `hitch-reaper` (systemd timer, every 10 min) releases a lease whose Task is closed, whose PRs are all closed, or that has no PR and wasn't renewed for 3 h.
   - A `hitch-gofer` with the worktree, `<ns>`, the Task's dev checks, and whether it's a UI change: it deploys, checks and screenshots. Look at the screenshot yourself before the report. A failure in the code: a fresh mechanic with its report, then a new gofer.
6. **Draft PR**: `git push -u origin <branch>`, create the draft as in `hitch-clerk`, then `hitch-pr annotate <pr> <file>` with the last hand-off's annotations. Add the gofer's deployed URL to the description, and for a UI change upload its screenshot, as in `hitch-clerk`. Again after a push with a new screenshot.
7. **Report** per Task:
   ```
   **T<n> #<task> <title>** → <pr-url>
   - task: <its scope line>
   - checks: auto ✅ · dev ✅ <what was observed>
   - review: <n> fixed · <n> dropped · open: <question>
   ```
   Then its map: before the first report and after a push that changes the PR's shape (not a fix list), a `general-purpose` agent, model `opus`, effort `medium` (`Follow ~/.claude/skills/hitch-focus/SKILL.md for PR <pr> with worktree <path>, base <base>, brief <file>, hand-offs <files>, review results <files or text>, screenshots <paths>.`). Show its report as is, below the Task's lines, and render its cards (the html path in the report: `html_preview` for the height, then `html_render`). Any other push: `~/.claude/skills/hitch-focus/hitch-map refresh <map>` and `html <map>`, its cards rendered the same way; it keeps the blocks, viewed marks hold for unchanged blocks, new hunks show as unassigned: name them in the report. In T3 Code, also start the PR's review guide (`write_pull_request_guides` with the PR url): the PR Guide tab walks the diff file by file. It fails while guides are off in the settings: say so once.
8. **Feedback**: the user goes over the draft, in chat or as Azure comments you didn't post.
   - Questions: answer from the worktree. Spawn `hitch-scout` for wide ones.
   - Change requests: a fresh `hitch-mechanic` with the worktree, the brief, the last hand-off and the request, then checks, then step 4's Reruns, then push. Collect a round's requests and fixes into one mechanic run and one push, never a push per fix: every push runs each pipeline it triggers on a scarce runner. If a change contradicts a decision, run the duck in Task mode first.
   - After every push, bring the description and the annotations up to date with the code, as in `hitch-clerk`. Colleagues must always see the full picture, and nothing may contradict.
   - Repeat until the user says `publish` or publishes it on Azure.
   - The Plan (`hitch-clerk`): redraw it after every Task state change, on the Story and in the descriptions of the Story's open PRs.
9. **Publish**: `az repos pr update --id <pr> --draft false`, then move the Task to the taskboard's review column, as in `hitch-clerk`.
10. **Ahead**, alongside step 11: while a batch waits on review, run the next batch early instead of idling. It may be thrown away if review changes the concept: that's accepted.
    - Steps 1–4 as for any batch: its own worktree and a fresh mechanic per Task. Base: its Predecessors' branches instead of `origin/<default>` (several: merged into the new branch first). No dev deploy, no PR, no push. Task states stay `New`.
    - The next ahead batch starts only once this one's fixes are in.
    - A Predecessor gets a push: a `hitch-gofer` runs `git rebase --onto <new base> refs/hitch/<task-id>/base` and the checks; a conflict: a fresh mechanic resolves it. Then step 4's Reruns, and if the Predecessor's push itself hit a `full` trigger, tier `one` at least, with that push's diff as context. Feedback that changes the Design: name the ahead Tasks it hits, the user says rebuild or drop.
    - Predecessors close: the same rebase onto `origin/<default>`, then step 5 on.
    - Rebase a pushed PR only for a conflict, a Predecessor, or a change on `<default>` it needs. A rebase just to stay current reruns all its PR builds for nothing.
11. **Wait**: run `hitch-pr wait <pr-id>...` in the background on every open PR. It exits on any status, draft, vote or comment change. Then, per changed PR:
    - New comments from others: one line each, plus a proposed reply or fix. Post and push nothing without the user's OK. Resolve threads only as in `hitch-clerk`: `fixed` once the fix is pushed, `wontFix` with the reason. A reply alone leaves the thread open.
    - Then `hitch-pr gate <pr>`:
      - READY (the target branch's blocking policies pass, approvals and builds included, no negative vote, no unaddressed thread, no conflicts): complete the PR as in `hitch-clerk`. The user's approval of the workflow covers this. No need to ask.
      - BLOCKED: show the blockers unless they're only "no approval yet", and keep waiting.
      - Only the approval missing: wait for it, as in `hitch-clerk` § Approval. Never bypass.
    - `completed`: claim it first, `mkdir -p ~/.local/state/hitch/after-merge && echo "tower $(date -u +%FT%TZ) PR <pr>" > ~/.local/state/hitch/after-merge/<task-id>`. A record already there: another session or `hitch-reaper` ran it, so show its `RESULT` and don't run it again. Then **After merge** as in `hitch-clerk`, and append `RESULT: pass` or `RESULT: fail <why>` to the record. Pass: close the Task, release the dev namespace, `git worktree remove <path>`, `git branch -d <branch>` (never force), `git update-ref -d` both `refs/hitch/<task-id>/*`. Recompute the frontier and go to step 1.
    - `CONFLICTS` or `builds=red:<pipelines>` in the status: a fresh mechanic (rebase, or the failed pipeline's log), then push. `expired:<pipelines>`: re-queue them (`az repos pr policy queue`). A push isn't done until its builds are green.
    - Restart the wait with the PRs still open.
    - Every user message, whatever it's about, starts with `hitch-pr status <pr-id>...` on the Loop's open PRs: the user often merges on Azure themselves. A `completed` one goes through the step above before the reply.
12. **Done**, per Story: once its Tasks are all `Closed`, close it as in `hitch-clerk`, run `hitch-janitor` in a `general-purpose` agent, model `opus`, effort `low` (`Follow ~/.claude/skills/hitch-janitor/SKILL.md for Story <id> in <repo path>.`), and report its findings. The Loop goes on with the other Stories.
