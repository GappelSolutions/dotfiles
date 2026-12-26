---
name: hitch-clerk
description: Azure DevOps conventions and commands for the hitch workflow (hitch-duck, hitch-tower). Covers the shape of User Stories and their Tasks (one slice = one PR each, or one commit of a feature PR), blocking links and PRs, states, and when a Task is ready. Load it before writing anything to Azure DevOps (work items, PRs, annotations, PR comments), inside or outside the hitch skills. /hitch-clerk publishes the user's own branch as a hitch PR.
argument-hint: "[task-id | story-id] [branch]"
---

# hitch-clerk

Invoked by the user as `/hitch-clerk` (input: `$ARGUMENTS`): read `~/.claude/skills/hitch-clerk/PUBLISH.md` and follow it, with this file as the reference. Loaded by another skill: reference only.

Org and project are the `az devops configure` defaults. Auth is `$AZURE_DEVOPS_EXT_PAT`. Process: Agile.

```bash
org=$(az devops configure -l | sed -n 's/^organization = //p')   # https://dev.azure.com/<org>
project=$(az devops configure -l | sed -n 's/^project = //p')
```

## Convention

- **Feature**: the PO's. Context only: hitch reads it and never writes to it, not even its state.
- **User Story**: the unit that gets grilled. Its description keeps the original text and gets a `## Design` section appended. Its parent is a Feature, if there is one. A new Story only if the PO could ship or drop it on its own (another role or benefit). It gets its own Design, with no refs to another Story's.
- **Task** = one slice = one PR, or one commit on a feature branch (tower's Feature mode). Its parent is the Story. It carries no decisions: the Design lives on the Story, once.
- **Blocking**: if Task B is blocked by A, B gets a `Predecessor` link to A.
- **PR**: links to its Task and its Story (`az repos pr create --work-items <task-id> <story-id>`), never to a Feature. Tower completes it with `--transition-work-items false`, so a merge never closes the Story.
- **Feature PR** (tower's Feature mode): one PR from the feature branch, linked to every Story and Task it carries, never to the Feature. Title `#<feature-id>: <feature title>`. Description: the overview below for the whole Feature, then **Changes** grouped per Task (`#<task-id> <title>`, one line each). Annotations as for any PR, over all its commits.
- Area: copy it from the parent or siblings.
- Iteration: every item hitch creates goes into the current sprint of the team owning its area (`az boards iteration team list --team <team> --timeframe current`), never the backlog, unless the user names another sprint. No current sprint: ask.
- Tags: one component tag, reused from the siblings. Never invent one.
- Assignee: every Story and Task hitch creates, starts or publishes gets the user if it's unassigned. Someone else holds it: ask, never reassign.
- State: new items start as `New`. Never delete. Close obsolete items (`Removed`) only with the user's OK.
- Lifecycle, set by hitch-tower. Nothing moves on its own: completing a PR doesn't change any state. `Resolved` isn't used.

  | when | Story | Task |
  |---|---|---|
  | tower starts a Task (worktree) | `Active` if `New`, assigned to the user | `Active`, assigned to the user |
  | its PR is published | | to the taskboard's review column (state stays `Active`) |
  | its PR completes and the after-merge check passes | | `Closed` |
  | every Task `Closed` | `Closed` | |
  | Task dropped | | back to `New`, unassigned, only on the user's OK |

  ```bash
  me=$(curl -s -u ":$AZURE_DEVOPS_EXT_PAT" "<org>/_apis/connectionData" | jq -r '.authenticatedUser.properties.Account["$value"]')
  az boards work-item update --id <id> --state Active --assigned-to "$me"
  az boards work-item update --id <id> --state Closed
  ```
- Taskboard column: separate from the state, and only for a Task in a sprint. Every team keeps its own taskboard, with its own columns and its own column per Task, so set it on **every** team whose area paths cover the Task's area (equal, or a parent with `includeChildren`), not just one: a parent team (e.g. the project's default team) and the team that owns the area both show the Task. Column per team: the one whose name contains "review" (e.g. `Code Review`, `In Review`). Then read each board back: a Task not in that column is a failure to report, not a "please check". Task without a sprint, or no team with such a column: skip and say so.

  ```bash
  a=(-s -u ":$AZURE_DEVOPS_EXT_PAT")
  curl "${a[@]}" "$org/_apis/projects/$project/teams?api-version=7.1"                             # every team
  curl "${a[@]}" "$org/$project/$team/_apis/work/teamsettings/teamfieldvalues?api-version=7.1"     # its area paths
  curl "${a[@]}" "$org/$project/$team/_apis/work/taskboardcolumns?api-version=7.1-preview.1"       # its columns
  curl "${a[@]}" "$org/$project/$team/_apis/work/teamsettings/iterations?api-version=7.1"          # ID of the Task's IterationPath
  curl "${a[@]}" -H 'Content-Type: application/json' -X PATCH -d '{"newColumn": "<column>"}' \
    "$org/$project/$team/_apis/work/taskboardworkitems/<iteration-id>/<task-id>?api-version=7.1-preview.1"
  curl "${a[@]}" "$org/$project/$team/_apis/work/taskboardworkitems/<iteration-id>?api-version=7.1-preview.1"  # read back
  ```
- Colleagues read these items, so write plain work items: no agent scaffolding, no bloat. Nothing they can't open: no refs to local ADRs or `~/.hitch/` files, in work items, PRs or annotations.

## Shapes

A Story:
- Title: the outcome, verb first.
- Description: the story line, then the Design. An existing Story keeps its text and gets the Design appended. If it has no story line, propose one at the gate.
  ````
  As a <role>, I want <capability>, so that <benefit>.

  ## Design (YYYY-MM-DD)
  **Scope**: …
  **Out**: …
  **Spec**: <link or attachment> · departs: <what>: <why>, … | none   (only with a source spec)
  **Decisions**
  *System*
  - D1 …: why
  *Program*
  - D4 …: why
  **Sketches**
  ```sql
  …
  ```
  ````
  The role is someone who uses or runs the system (an operator, a meter admin), never "developer". A bug: repro → expected vs actual instead of the story line.
- **Plan** (more than one Task): a `## Plan` section after the Design with the split as a rendered diagram. hitch-tower redraws it on every Task state change. Azure renders Mermaid only in wikis, so render it locally and attach the PNG. Source and PNG per step in `~/.hitch/<repo>/plan/<story-id>/<NN>.{mmd,png}`, `NN` counting up, never committed.
  ```mermaid
  ---
  config:
    layout: elk
    theme: base
    flowchart:
      wrappingWidth: 260
    themeVariables:
      lineColor: '#868e96'
      clusterBkg: 'rgba(134,142,150,0.08)'
      clusterBorder: '#868e96'
      titleColor: '#868e96'
      primaryTextColor: '#212529'
  ---
  graph LR
    subgraph S["#101 Import meter reads"]
      T201["#201 Add reads table<br/>PR 2301"]:::done --> T202["#202 Ingest reads<br/>PR 2310"]:::review
      T201 --> T203["#203 Reads endpoint"]:::build
      T202 & T203 --> T204["#204 Reads tile"]:::todo
    end
    classDef done fill:#d3f9d8,stroke:#2b8a3e,color:#212529
    classDef review fill:#fff3bf,stroke:#e67700,color:#212529
    classDef build fill:#d0ebff,stroke:#1971c2,color:#212529
    classDef todo fill:#f1f3f5,stroke:#868e96,color:#212529
    classDef here stroke:#c2255c,stroke-width:5px
  ```
  Arrow: blocks, direct ones only. Label: the Task's full title and its PRs (`merged` while the Task is still open). A Task of another Story at either end: in its own box, labelled only `#<story-id>`. `done` closed · `review` PR in review · `build` in progress · `todo` not started. `here`: only in a PR's copy (**PR**), never on the Story.
  Shape: wider than tall, at most 5:1 (the PNG's width/height). Outside that: change `wrappingWidth` (lower = narrower) and render again. Transparent and grey lines: readable on Azure's light and dark theme.
  ```bash
  mmdc -i <NN>.mmd -o <NN>.png -w 1400 -s 2 -b transparent
  curl -s -u ":$AZURE_DEVOPS_EXT_PAT" -H 'Content-Type: application/octet-stream' --data-binary @<NN>.png \
    "$org/$project/_apis/wit/attachments?fileName=plan-<NN>.png&api-version=7.1" | jq -r .url
  ```
  Then PATCH the Story: `![Plan](<url>)` as the `## Plan` section, an `AttachedFile` relation to that URL, and remove the previous Plan's relation. Open PRs swap their image the same way, as a PR attachment (**PR**), each its own copy `<NN>-<task-id>.{mmd,png}` marking that PR's Task: `class T<task-id> here` after its state class (thick magenta border, state fill kept).
- `Acceptance Criteria` field: bullets of observable behavior. Tasks have no such field.

A Task:
- Title: the slice's outcome, verb first, ≤60 chars, no IDs. On the taskboard it's all anyone reads.
- Description:
  ```
  <1–2 lines: what works after this PR>
  - auto: `<command>`
  - dev: <input to send> → <what to read back> · cleanup: <what the check leaves behind>
  - after: <what must happen once it's merged, e.g. run a job, set a flag, tell a team>   (only if any)
  ```
  No steps: the mechanic plans its own commits. The dev check runs against any deployed environment as is: it sends input and reads results, and never deploys or configures anything. A prefactor without behavior change: `dev: none, no behavior change`.

**Ready** means (checked by `hitch-bouncer`, per Task):
- Story: an "As a … I want … so that …" line with a real role (or a bug's repro), acceptance criteria, a `## Design`. A mini Story (exactly one Task) needs no Design.
- Task: the scope line, checks, every Predecessor `Closed`.

## Read

```bash
az boards work-item show --id <id> --expand all -o json   # fields + relations
az boards query --wiql "SELECT [System.Id] FROM WorkItems WHERE [System.Parent] = <id>" -o json
```

Relations: `System.LinkTypes.Hierarchy-Forward` = child, `-Reverse` = parent, `System.LinkTypes.Dependency-Reverse` = predecessor, `ArtifactLink` named `Pull Request` = its PR (the ID is the last segment of `vstfs:///Git/PullRequestId/…%2F<pr-id>`).

## Write (only after the user's "go")

Order: Story (if new) → Tasks in dependency order → Predecessor links.

Create or update through REST so the descriptions are Markdown (existing items are HTML):

```bash
# create: POST .../workitems/$<type>   update: PATCH .../workitems/<id> ("replace" ops)
curl -s -u ":$AZURE_DEVOPS_EXT_PAT" -H 'Content-Type: application/json-patch+json' \
  -X POST "$org/$project/_apis/wit/workitems/\$User%20Story?api-version=7.1" -d @patch.json
```

```json
[
  {"op": "add", "path": "/fields/System.Title", "value": "…"},
  {"op": "add", "path": "/fields/System.Description", "value": "…markdown…"},
  {"op": "add", "path": "/multilineFieldsFormat/System.Description", "value": "markdown"},
  {"op": "add", "path": "/fields/Microsoft.VSTS.Common.AcceptanceCriteria", "value": "…markdown…"},
  {"op": "add", "path": "/multilineFieldsFormat/Microsoft.VSTS.Common.AcceptanceCriteria", "value": "markdown"},
  {"op": "add", "path": "/fields/System.AreaPath", "value": "<area of the parent>"},
  {"op": "add", "path": "/fields/System.Tags", "value": "<sibling tag>"},
  {"op": "add", "path": "/relations/-", "value": {"rel": "System.LinkTypes.Hierarchy-Reverse", "url": "<org>/_apis/wit/workItems/<parent-id>"}}
]
```

A Task: `$Task`, without the two `AcceptanceCriteria` ops.

After the first write, read the item back and check its `multilineFieldsFormat`. If Markdown was rejected, fall back to minimal HTML.

```bash
az boards work-item relation add --id <B> --relation-type predecessor --target-id <A>
```

## PR

Conventions come from the repo's last completed PRs, never from its PR template:

```bash
az repos pr list --status completed --top 20 --query "[?!contains(createdBy.displayName, 'Build Service')] | [:5].[title, completionOptions.deleteSourceBranch]" -o tsv
```

Bot PRs (Renovate, `Build Service`) are left out: they follow their own conventions.
- Merge strategy: always a merge commit (`--squash false`, `noFastForward`), never squash, whatever the recent PRs show.

- Title: their pattern, with the Task's ID and title (e.g. `#<task-id>: <task title>`).
- Description: the same short overview on every PR, whatever the repo's PRs do. Plain Markdown for a colleague, readable like the tickets. No template checklist, no checks, no agent scaffolding:
  ````
  <one line: what works after this PR>

  ![Plan](<attachment url>)   <the Story's current Plan with this PR's Task marked (**Plan**), uploaded to the PR as plan-<NN>-<task-id>.png; only if the Story has one>

  ```text
  <sketch, only if the change spans components: call tree, file tree or data flow, `diff` block if the shape exists; only what matters; a rendered diagram instead when the text would get ugly, see below. Call tree: cut from `calldiff diff <base> HEAD` in the worktree, never written from memory>
  ```

  **Changes**
  - <what>: <why, if not obvious>

  **Merge danger**: <one-way|two-way> door · blast radius: <who or what breaks if it's wrong>

  <url on the PR's dev namespace: the page that shows the change, else the frontend>

  ![<what it shows>](<attachment url>)
  ````
  One-way: hard to walk back, e.g. a migration, deleted data, a published contract. Blast radius: a few words, e.g. `consumers of <topic>`, `none outside <component>`.
  Sketch as a diagram: when the text version needs drawn boxes, long arrow runs or side columns of notes (a flow with branches, a message sequence, a state machine), draw it in Mermaid instead (`flowchart`, `sequenceDiagram`, `stateDiagram-v2`), with the Plan's front matter and `mmdc` line, uploaded like the screenshot and embedded in place of the text block. One or two per PR or Design, never for what a few plain lines show. Source and PNG in `~/.hitch/<repo>/plan/<story-id>/<task-id>-<name>.{mmd,png}`, never committed. A Design's diagram is a work-item attachment, like the Plan.
  URL: on every PR whose branch runs on a dev namespace, bare. Screenshot: only for a change a user sees in the UI. It is a PR attachment, so it's uploaded after the PR exists, then the description is updated.
- Annotations: only a line-local why that a reviewer would otherwise ask about or flag as a bug: a deviation, a trade-off, a non-obvious constraint.
  - Never: what the diff shows, anything the description says, following an existing pattern (`like <other slice>` is the default, only a deviation is news), config/docs/Dockerfile/pipeline/test plumbing. Tests: only one that pins surprising behaviour.
  - A fragment, ≤ 15 words, the why only: `<choice>: <reason>`, e.g. `raw JSON, not typed: the backend owns type/range validation`. No lead-in restating the change.
  - Repeated across files: one, on its first hunk (`same in <n> files`). Generated files: one `Generated: <paths>` line in **Changes**, no annotation.
  - Usually 0–10, cap 15. More: a cross-cutting why belongs in the description, or the PR is too wide (say so).
  - They stay open: the author never resolves their own annotations.

```bash
az repos pr create --draft --repository <repo> --source-branch <branch> --target-branch <default> \
  --work-items <task-id> <story-id> --title "<title>" --description "$(cat pr.md)"
~/.claude/skills/hitch-tower/hitch-pr annotate <pr> annotations.tsv   # <path>:<line><TAB><text>
curl -s -u ":$AZURE_DEVOPS_EXT_PAT" -H 'Content-Type: application/octet-stream' --data-binary @<png> \
  "$(az repos pr show --id <pr> --query repository.url -o tsv)/pullRequests/<pr>/attachments/<task-id>.png?api-version=7.1" | jq -r .url   # screenshot
az repos pr update --id <pr> --description "$(cat pr.md)"             # keep it true after every push
az repos pr update --id <pr> --draft false                            # publish
az repos pr update --id <pr> --status completed --squash false --delete-source-branch <bool> --transition-work-items false   # merge commit, never squash
```

### Approval

A PR completes only with its policies met, never with `--bypass-policy`. The user may approve their own PRs (branch policy allows it). By default, wait for a reviewer's approval. Only the user's word changes this:
- "self approve" or "merge it" (that PR), "merge all" (every open PR of theirs you listed in this thread): vote approve as the user, then complete once the gate is READY. The OK holds until the merge: ask again only if a later push changes a decision.
- "wait for <name>": add them as reviewers and wait for their vote.

```bash
az repos pr set-vote --id <pr> --vote approve                          # self approve: the PAT is the user's
az repos pr reviewer add --id <pr> --reviewers <email> [--required]    # wait for <name>
```

Threads, via REST. The base is the PR's own repository URL: its repo may sit in another project.

```bash
t="$(az repos pr show --id <pr> --query repository.url -o tsv)/pullRequests/<pr>/threads"
curl -s -u ":$AZURE_DEVOPS_EXT_PAT" "$t?api-version=7.1"                           # read; humans: commentType "text"
curl -s -u ":$AZURE_DEVOPS_EXT_PAT" -H 'Content-Type: application/json' -X POST \
  "$t/<thread>/comments?api-version=7.1" -d '{"content": "…", "parentCommentId": 1}' # reply
curl -s -u ":$AZURE_DEVOPS_EXT_PAT" -H 'Content-Type: application/json' -X PATCH \
  "$t/<thread>/comments/1?api-version=7.1" -d '{"content": "…"}'                     # edit an annotation
curl -s -u ":$AZURE_DEVOPS_EXT_PAT" -X DELETE "$t/<thread>/comments/1?api-version=7.1"  # drop an annotation
curl -s -u ":$AZURE_DEVOPS_EXT_PAT" -H 'Content-Type: application/json' -X PATCH \
  "$t/<thread>?api-version=7.1" -d '{"status": "fixed"}'                           # or "wontFix"
```

Syncing annotations after a push: edit the ones whose text no longer holds, delete those whose code is gone, and annotate new hunks. Only the author's own annotation threads, never anyone else's. Replies to colleagues only with the user's OK.

A thread with a colleague's comment is resolved only when the code shows it:
- `fixed`: the fix is pushed, and the reply names the commit.
- `wontFix`: the reply explains why not.
- A reply that only answers or asks leaves it `active`. The colleague resolves it, or asks for a change.

## Before merge

Before completing: what does the diff need on the shared dev environment that no pipeline delivers (config, secrets, data, a manual migration)? Check read-only that it's there. Missing: hold the merge and give the user the exact step.

## After merge

A PR is done when what it merged works, not when it's completed. Steps 1–2 go to a `hitch-gofer` (merge commit, dev check, `<default>`); you do step 3. Report one line each:
1. **Pipelines**: every pipeline whose trigger paths the PR touched, until its run finishes. The merge commit is `lastMergeCommit` in `az repos pr show`. CI may batch merges, so the run that covers it can be of a later commit: one whose sha has the merge commit as ancestor (`git merge-base --is-ancestor <merge-sha> <run-sha>`). A run that's `notStarted` is waiting for an agent: wait for it. A failed run: its failing step and log tail, and if the failing test isn't one the PR touched, say it looks flaky. Find the runs through the builds REST API: `az pipelines runs list` hides queued and running runs for 20+ minutes.
   ```bash
   az devops invoke --area build --resource builds --route-parameters project=<project> \
     --query-parameters branchName=refs/heads/<default> statusFilter=all '$top=50' --api-version 7.1 -o json
   az pipelines runs show --id <run>
   ```
   Never queue (`az pipelines run`), retry or cancel a run yourself: runners are scarce. No run after the wait, or a failure: report it, the user decides.
   One exception, without asking: the log shows the agent or infrastructure failed (agent lost, disk full, registry or network timeout), not a build or test step. Rerun its failed jobs, once per run, and say so:
   ```bash
   curl -sf -u ":$AZURE_DEVOPS_EXT_PAT" -H 'Content-Type: application/json' -X PATCH -d '{}' \
     "$(az pipelines runs show --id <run> --query url -o tsv | sed 's/?.*//')?retry=true&api-version=7.1"
   ```
2. **Dev check** against the shared dev environment the default branch deploys to: send the input, read the result, clean up. Deploy, configure and fix nothing: a check that needs any of that is something the PR forgot.
3. **After items** from the Task: do what's read-only or the user already approved, list the rest for the user.

Fail: report it, the user decides (follow-up Task or revert). The Task stays open.

Votes: 10 approved, 5 approved with suggestions, 0 none, -5 waiting for author, -10 rejected.
