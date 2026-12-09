# QA Skills

[Agent Skills](https://agentskills.io) for writing and maintaining tests in **any** web / HTTP-API
project. The core skill **qa-pipeline** looks at the git diff, figures out what changed, and
drives the whole process step by step: project analysis → coverage matrix → test cases →
review → autotests on the project's own stack → review → run → docs.

Nothing is tied to a specific project, stack or domain: the language, test runner, commands,
layout and environment are detected automatically into a **project profile**
(`skills/project-analyzer`). If something cannot be detected, the agent asks.

## Install

Any agent that supports the Agent Skills standard (Claude Code, Cursor, Codex, Copilot,
Gemini CLI, OpenCode, …) via the [skills CLI](https://skills.sh):

```bash
npx skills add mirovaev/qa_skills            # into the current project
npx skills add mirovaev/qa_skills -g         # globally, for every project
```

Claude Code plugin marketplace (also installs the hooks below):

```
/plugin marketplace add mirovaev/qa_skills
/plugin install qa-pipeline@qa-skills
```

Manual: copy the folders from `skills/` into `.claude/skills/` (project) or `~/.claude/skills/`
(user), or the equivalent directory of your agent. Keep all skills side by side: they reference
each other by relative path (`../<skill>/...`).

## Use

In the target repository, ask the agent, for example:

> Write tests for my changes.

> Cover the diff since `<sha>` with test cases and autotests.

`qa-pipeline` agrees each step with you before moving on.

## Skills

| Skill | Role |
|---|---|
| `qa-pipeline` | Orchestrator — runs the whole process |
| `project-analyzer` | Detects stack, runner, layout, commands → project profile |
| `coverage-matrix` | Positive / Boundary / Negative coverage matrix |
| `manual-qa`, `manual-qa-api` | UI / API test cases (markdown) |
| `test-case-review` | Reviews test cases against the real project |
| `web-testing`, `api-testing` | UI / API autotests on the project's stack |
| `autotest-review` | Reviews autotests against test cases |
| `generate-docs` | Project-specific guides for the writer skills |
| `qa-shared` | Shared reference: runner adapters, file-discovery rules (not invoked directly) |

Supported runners (adapters in `skills/qa-shared/runner-adapters/`): `playwright-ts`, `pytest`,
`bun-test`, `django-playwright`. A new runner = a new adapter file + a row in `project-analyzer`.

**Scope:** web UI and HTTP APIs. Mobile apps, chat bots, CLI tools, background workers, desktop
apps and libraries without an HTTP surface are out of scope — the pipeline says so instead of
inventing tests.

## Hooks (Claude Code plugin only)

- `route-qa-pipeline.sh` (UserPromptSubmit) — on "write / add / automate tests" reminds the agent
  to enter `qa-pipeline` first.
- `remind-update-tests.sh` (PostToolUse on Bash) — after a commit with source code reminds the
  agent to update autotests through `qa-pipeline`.

The plugin wires them via `hooks/hooks.json`. With `npx skills` or a manual copy the skills work
without hooks; to enable them, copy `hooks/*.sh` into `.claude/hooks/` and merge `settings.json`
into `.claude/settings.json`.

Requirements for the hooks: `bash`, `git`, `python3`.
