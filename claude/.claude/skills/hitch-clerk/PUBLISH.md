# /hitch-clerk: publish

Publish a branch the user built themselves as a PR, the hitch way: the description, annotations and work-item links from `SKILL.md`. No dev deploy. The review is `hitch-jury`'s, every time.

Input: `[task-id | story-id | ghost] [branch]`, all optional. `ghost` (or a `/hitch-duck ghost` earlier in this session): no work item, don't ask.

## Output rules

- No bloat: keywords, bullets, one line per fact.
- Description and annotations are read by colleagues: raw info a reviewer needs, readable like the tickets.

## Steps

1. **Branch**: the input, else the current branch of the repo in the working directory. `<default>`: `git symbolic-ref --short refs/remotes/origin/HEAD`. Stop if the branch is `<default>`. Uncommitted changes: list them and ask (commit, stash or ignore). Never commit on your own.
2. **Work item**: the input, else the ID in the branch name (e.g. `_T<id>_`, `_U<id>_`), else the one in the last commit messages, else ask. Load it as in **Read**. A Task: link it and its parent Story, its scope line is the description's first line. A Story alone: link it, the first line comes from its description and ACs. The user says none: no work-item link.
3. **Existing PR**: `az repos pr list --source-branch <branch> --status active -o json`. Found: sync mode, go to step 6.
4. **Write**: `git fetch origin`, then read `git diff origin/<default>...<branch>` in full.
   - Title and description as in **PR**. The overview is about the diff, not the commit messages.
   - Annotations as in **PR**: `<path>:<line><TAB><text>`, the line in the branch's version of the file.
   - Ask whether the branch runs on a dev namespace, and its URL as in **PR**. A UI change: also a screenshot (path, or on the user's go a `hitch-gofer` takes one). None: leave them out. Upload after create, as in **PR**.
5. **Show** in chat: title, description, annotations as `path:line: text`. Wait for the user's OK. They may edit, drop or add. Then:
   ```bash
   git push -u origin <branch>                    # never force; rejected: report and ask
   az repos pr create --draft ...                 # as in PR, --work-items <task-id> <story-id>
   ~/.claude/skills/hitch-tower/hitch-pr annotate <pr> annotations.tsv
   ```
   Then `hitch-jury <pr>`, at the tier it picks, with no other review agents: your own PR, so it applies every fix, pushes and syncs the description and annotations. Its Open items: ask before publishing. Then `~/.claude/skills/hitch-inspector/comments <pr>`: over budget, cut the comments that fail the test in `hitch-tower/CODE.md`, push, sync. Then `az repos pr update --id <pr> --draft false` (reviewers get notified here). The user says `draft`: skip that.
6. **Sync** (the PR exists, e.g. after a push): push unpushed commits (never force). Re-read the diff, then propose in one block: the new description, and the annotations to edit, delete and add, as in **PR**. Only your own annotation threads. Apply on the user's OK.
7. **States**, as in the lifecycle table, and only if they aren't there yet: Task and Story `New` → `Active`, assigned to the user (someone else holds it: ask). Published: the Task to the taskboard's review column. No Task: the Story alone, no column.
8. **Report**:
   ```
   **#<id> <title>** → <pr-url>
   - <draft | published> · <n> annotations · work items: <task-id> <story-id> | none
   ```
9. **Watch** (published): `~/.claude/skills/hitch-tower/hitch-pr wait <pr>` in the background, handled as hitch-tower's Wait step: comments → proposed reply or fix, gate READY → complete, `completed` → **After merge**, then close the Task (and the Story if it was the last one). The user says stop: stop.
