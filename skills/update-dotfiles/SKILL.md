---
name: update-dotfiles
description: Sync this machine with the three dotfiles repos (public dotfiles, private dotfiles-act and dotfiles-personal) - find drift and new configs, route each change to the right repo, leak-check, commit and push. Use when asked to update, sync, back up or check dotfiles, or when the shell shows a [dot] drift notice.
---

# update-dotfiles

The repos, the slot contract and where each kind of content belongs are in the public repo's `AGENTS.md`
(`. ~/.config/dotfiles/env; cat "$DOTFILES_PUBLIC/AGENTS.md"`). Read it first.

## 1. Pull, then map drift

```bash
dot pull           # skip if any repo has uncommitted work: commit that first
dot status
```

For each section of the report:

- **Repo uncommitted changes**: edits made through a symlink. Read `git -C <repo> diff`; they are already in the right repo.
- **chezmoi drift** (`M` rows): `chezmoi diff <path>`, where `-` is the machine and `+` is the repo. For `~/.zshrc` and
  `~/.zprofile` only the marked block is tracked: port a change inside it into `home/.chezmoitemplates/`. For a plain file the machine wins:
  `chezmoi add <path>`. For a template or `modify_` source (`chezmoi source-path <path>`), port the change into the template
  or the tracked JSON fragment it merges. For `~/.claude/settings.json`, decide which fragment owns the key: public
  `home/.chezmoitemplates/claude-settings.json`, or `dotfiles-act/claude/settings.json` for anything work-specific.
  Leave `sshConfigs` and other runtime keys untracked.
- **Private links** missing or replaced by a real file: a tool rewrote the file. Diff it against the repo copy, copy the newer
  content into the repo, then `dot link --force`.
- **New configs**: suggest tracking hand-written config, hooks and skills. Skip secrets and auth, runtime state, caches, logs,
  history, backups, and files a tool owns (headers like "managed by").
- **brew**: installed but not in a Brewfile → `brew bundle add <name> --file=<repo>/Brewfile` (work-only tools go to the act
  Brewfile), or suggest uninstalling.

## 2. Route every change

Public only if it would be fine on a public GitHub page. Anything naming Act, its tools, accounts, tenants, hosts or
colleagues goes to `dotfiles-act`; private projects, personal accounts and the personal Claude/Codex setup go to
`dotfiles-personal`. A file mixing both gets split along the slots (e.g. a new `~/.zshrc.d/` file per repo).

Files or lines that a tool installs or writes (Act `task local-setup`, dx, Iru/Kandji, IDE installers) are tracked
nowhere: leave them, including lines they append to `~/.zshrc` outside the managed block.

Anything work or private that is dangerous or non-compliant to keep in git goes to the local layer instead of a repo
(`dot adopt <path> act-local|personal-local`, stored in `~/.local/share/dotfiles-local/<name>/`): customer names or ids, cloud account ids, SSO URLs, internal hosts and buckets, security posture
(e.g. Claude `autoMode`), agent memory. Add a new identifier of that kind to that layer's `.leak-patterns`. The local layer never syncs to other machines. Secrets (passwords,
tokens, keys) go to no repo: 1Password.

New shared skills go to `~/.agents/skills/<name>` with a `~/.claude/skills/<name>` symlink to it. Work skills go to
`dotfiles-act` (`~/.claude/skills/<name>` only, folder listed in its `.dirlinks`), never `~/.agents/skills`, which the personal agents also read.

## 3. Propose, then wait

Show one table: path, repo, action (add / port into template / link / split / skip), and why. Wait for approval.

## 4. Apply and push

Run the approved `chezmoi add`, `dot adopt <path> <repo>`, template edits and `dot link`. Then:

```bash
dot status         # only intended leftovers remain
dot leaks          # gitleaks on every repo + private patterns on the public one
dot push -m "<what changed, by area>"
```

If `dot leaks` reports a hit, move the content to the private repo or local layer, or add an entry to the local layer's
`.public-leak-patterns` (a name) or `.leak-patterns` (an identifier) for a new
private name; never push over a hit. Report what moved where, the commit per repo, and anything skipped and why.
