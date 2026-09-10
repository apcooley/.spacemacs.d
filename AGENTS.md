# AGENTS.md — ~/.spacemacs.d

Aaron's Spacemacs config (the `dotspacemacs` dotfile). Spacemacs loads this
directory in preference to `~/.spacemacs` when it exists. Tracked in git;
secrets and runtime state are excluded (see [Secrets](#secrets)).

## Layout

```
.spacemacs.d/
├── init.el                 Spacemacs dotfile (hand-edited). 5 defuns: /layers,
│                           /init, /user-env, /user-init, /user-config (loads
│                           user-config.el at :640), /emacs-custom-settings.
│                           Layer list :34-101. Add-on packages :112.
├── user-config.org         LITERATE SOURCE OF TRUTH. Tangles on save →
│                           user-config.el AND capture-templates.el.
├── user-config.el          TANGLED OUTPUT. Loaded by init.el. Do not hand-edit.
├── capture-templates.el    Tangled from a block in user-config.org (:669).
│                           org-capture-templates + org-roam-capture-templates
│                           + org-roam-dailies-capture-templates. Loaded inside
│                           (with-eval-after-load 'org) after org-directory is set.
├── .spacemacs.env          Env vars for the Emacs session, loaded by
│                           spacemacs/load-spacemacs-env in /user-env. Gitignored.
├── .gitignore              Ignores .spacemacs.env, *.elc, user-config.org.bak.
├── elisp/                  Hand-written org-babel backends, vendored locally.
│   ├── ob-duckdb/ob-duckdb.el   ob-duckdb: runs `duckdb` CLI, CSV→org-table.
│   └── ob-bigquery/ob-bigquery.el  ob-bigquery (Aaron's): runs `bq` CLI.
│                           Both wired in user-config.el:46-50, 361-368.
├── lisp/
│   └── org-babel-openai.el  Org-babel backend for openai.el. ORPHANED —
│                            lisp/ is NOT on load-path, file is never
│                            required. Wire in (add to load-path + register in
│                            org-babel-load-languages) or delete.
├── layers/
│   └── agent-shell/        Spacemacs layer wrapping the agent-shell package.
│       ├── packages.el     Declares agent-shell (:location ~/source/agent-shell)
│       │                   + deps shell-maker, acp. Binds SPC $ a … (:30-50) and
│       │                   major-mode SPC m … (:75-83). Sets preferred agent
│       │                   config to opencode here (not config.el) due to a
│       │                   load-order dependency (see config.el comment).
│       ├── config.el       Stub.
│       ├── funcs.el        Stub.
│       └── layers.el       Stub (no layer deps).
└── .agent-shell/           Runtime state (transcripts) written by agent-shell.
                            Excluded via .git/info/exclude (local-only), not in
                            .gitignore. Not config; leave alone.
```

## Boot / load order

1. Spacemacs core reads `init.el`.
2. `dotspacemacs/layers` → `dotspacemacs/init` → `dotspacemacs/user-env` (loads
   `.spacemacs.env`) → `dotspacemacs/user-init` (sets `default-directory` to
   `~/`, prefers homebrew `gls` for dired).
3. Layers install/configure (lazy: `'unused`).
4. `dotspacemacs/user-config` loads `~/.spacemacs.d/user-config.el` (init.el:640).
5. `user-config.el` runs top-level forms, then `(with-eval-after-load 'org …)`
   fires when Org finally loads (Spacemacs lazy-loads it). Capture templates
   are loaded at the tail of that block (user-config.el:332), after
   `org-directory` is set (user-config.el:300 → `~/.radar/workspace/`).

## The tangle contract (most important invariant)

`user-config.org` is the source. `user-config.el` and `capture-templates.el`
are generated. A buffer-local `after-save-hook` in every org buffer re-tangles
`user-config.org` on save (user-config.el:378-380). Blocks default to
`:tangle yes` (→ `user-config.el`); one block tangles to
`capture-templates.el` (user-config.org:669). Toggle a feature by removing
`:tangle yes` from its heading.

**Edit the `.org`, never the `.el`.** Both are committed in sync; if you edit
the `.el` by hand the next save of the `.org` will silently overwrite it.

## External dependencies (NOT in this repo)

These live outside `~/.spacemacs.d/` and are referenced by absolute path. If
absent the relevant feature is unavailable (some degrade gracefully, some
warn).

- `~/source/agent-shell/`     — agent-shell package (layers/agent-shell/packages.el:5).
- `~/source/org-live/`        — org-live preview (user-config.el:406).
- `~/source/cohere-css/`      — cohere theme for org-live (user-config.el:412).
- `~/.emacs.d/private/beancount-mode/` — beancount (user-config.el:453-455).
- `~/.radar/workspace/`      — `my/org-home`, the Org root / single source of
                                 truth for notes (user-config.el:153).

CLI tools invoked: `duckdb`, `bq`, `mmdc` (mermaid), `bb` (babashka clojure),
`gls` (homebrew coreutils).

## LLM / agent setup

- `llm-client` layer with gptel, model `gpt-5.1`, key from `$OPENAI_API_KEY`
  (init.el:62-65).
- gptel backends: Claude (`$ANTHROPIC_API_KEY`) and Gemini
  (`$GEMINI_API_KEY`) declared in user-config.el:435-441.
- `gptel-agent` installed via `:vc` (user-config.el:443-446).
- agent-shell preferred config = opencode (layers/agent-shell/packages.el:25-26).

## Secrets

`.spacemacs.env` is gitignored and holds env vars for the session. API keys
are read from the live environment via `(getenv …)` lambdas at use-time, never
stored in the repo. Never commit `.spacemacs.env`, `.agent-shell/`, or any
key. The local-only exclude for `.agent-shell/` lives in `.git/info/exclude`,
not `.gitignore` — keep it excluded if you touch that file.

## Conventions when editing

- **Adding an org-babel language:** drop a package dir in `elisp/`, then in
  `user-config.org` add `load-path` + `require`, and register it in
  `org-babel-load-languages` (see the duckdb/bigquery blocks, user-config.el:361-368).
- **Adding a Spacemacs layer:** create `layers/<name>/` with `packages.el`
  (required) and optionally `config.el`/`funcs.el`/`layers.el`; add the layer
  symbol to `dotspacemacs-configuration-layers` in `init.el`.
- **Leader keys:** global via `spacemacs/set-leader-keys`; major-mode via
  `spacemacs/set-leader-keys-for-major-mode`; always add a matching
  `which-key-add-*-replacement` (see agent-shell/packages.el for the pattern).
- **Org settings** must live inside `(with-eval-after-load 'org …)` — Spacemacs
  lazy-loads Org, so top-level `org-*` `setq` will fire too early.
- **Fonts:** Org faces are re-applied on theme load via
  `after-load-theme-hook` (user-config.el:285). Font candidates are probed
  with `x-list-fonts`; fall back through a list before warning.

## Gotchas

- `dotspacemacs-auto-resume-layouts` is `nil` (init.el:334) — intentionally;
  layouts are not restored on startup. Saved perspectives still live in
  `~/.emacs.d/.cache/layouts/`.
- `lisp/org-babel-openai.el` is dead code (see [Layout](#layout)).
- `agent-shell`'s `config.el`/`funcs.el`/`layers.el` are intentional stubs;
  the real init happens in `packages.el` because it depends on
  `agent-shell-opencode-make-agent-config` being defined first.
- `default-directory` is forced to `~/` at user-init (init.el:626) so
  `find-file` from a daemon frame doesn't inherit a weird cwd.
- `aaron-record.el` resolves `record.sh` through `aaron-record-script-dir` in
  order: radar-installed `~/.radar/core/scripts/record` (installer-owned),
  legacy `~/org/my-org/scripts`, then `my/org-home`-based scripts. Editing the
  defcustom default requires recompiling the stale `.elc` and reloading
  (`(load "aaron-record")`) in the live session.
- Server mode: `dotspacemacs-enable-server` and `dotspacemacs-persistent-server`
  are both `t` (init.el:512,523) — Emacs server survives `delete-frame`.

<!-- BEGIN BEADS INTEGRATION v:1 profile:minimal hash:970c3bf2 -->
## Beads Issue Tracker

This project uses **bd (beads)** for issue tracking. Run `bd prime` to see full workflow context and commands.

### Quick Reference

```bash
bd ready              # Find available work
bd show <id>          # View issue details
bd update <id> --claim  # Claim work
bd close <id>         # Complete work
```

### Rules

- Use `bd` for ALL task tracking — do NOT use TodoWrite, TaskCreate, or markdown TODO lists
- Run `bd prime` for detailed command reference and session close protocol
- Use `bd remember` for persistent knowledge — do NOT use MEMORY.md files

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/SYNC_CONCEPTS.md for details and anti-patterns.

## Agent Context Profiles

The managed Beads block is task-tracking guidance, not permission to override repository, user, or orchestrator instructions.

- **Conservative (default)**: Use `bd` for task tracking. Do not run git commits, git pushes, or Dolt remote sync unless explicitly asked. At handoff, report changed files, validation, and suggested next commands.
- **Minimal**: Keep tool instruction files as pointers to `bd prime`; use the same conservative git policy unless active instructions say otherwise.
- **Team-maintainer**: Only when the repository explicitly opts in, agents may close beads, run quality gates, commit, and push as part of session close. A current "do not commit" or "do not push" instruction still wins.

## Session Completion

This protocol applies when ending a Beads implementation workflow. It is subordinate to explicit user, repository, and orchestrator instructions.

1. **File issues for remaining work** - Create beads for anything that needs follow-up
2. **Run quality gates** (if code changed) - Tests, linters, builds
3. **Update issue status** - Close finished work, update in-progress items
4. **Handle git/sync by active profile**:
   ```bash
   # Conservative/minimal/default: report status and proposed commands; wait for approval.
   git status

   # Team-maintainer opt-in only, unless current instructions forbid it:
   git pull --rebase
   bd dolt push
   git push
   git status
   ```
5. **Hand off** - Summarize changes, validation, issue status, and any blocked sync/commit/push step

**Critical rules:**
- Explicit user or orchestrator instructions override this Beads block.
- Do not commit or push without clear authority from the active profile or the current user request.
- If a required sync or push is blocked, stop and report the exact command and error.
<!-- END BEADS INTEGRATION -->

<!-- BEGIN BEADS CODEX SETUP: generated by bd setup codex -->
## Beads Issue Tracker

Use Beads (`bd`) for durable task tracking in repositories that include it. Use the `beads` skill at `.agents/skills/beads/SKILL.md` (project install) or `~/.agents/skills/beads/SKILL.md` (global install) for Beads workflow guidance, then use the `bd` CLI for issue operations.

### Quick Reference

```bash
bd ready                # Find available work
bd show <id>            # View issue details
bd update <id> --claim  # Claim work
bd close <id>           # Complete work
bd prime                # Refresh Beads context
```

### Rules

- Use `bd` for all task tracking; do not create markdown TODO lists.
- Run `bd prime` when Beads context is missing or stale. Codex 0.129.0+ can load Beads context automatically through native hooks; use `/hooks` to inspect or toggle them.
- Keep persistent project memory in Beads via `bd remember`; do not create ad hoc memory files.

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/SYNC_CONCEPTS.md for details and anti-patterns.
<!-- END BEADS CODEX SETUP -->
