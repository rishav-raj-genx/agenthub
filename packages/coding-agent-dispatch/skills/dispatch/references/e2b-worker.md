# E2B worker

Read when: a task is file-heavy or parallel and should run a coding agent in a sandbox instead of on this PC. E2B is the default lane for heavy work; Daytona is the fallback (macOS, iOS, GPU, what E2B cannot do); the PC is the last resort.

## Run an agent on a branch

```powershell
node <AgentHub>/scripts/e2b-agent.mjs --owner <project> --branch <name> --task "<prompt>" [--agent claude|codex|command --cmd "<shell>"] [--template <name>] [--out <dir>]
```

The agent runs in a sandbox on the branch. Its commits come back as a sha256-verified git bundle, fetched into a local branch. The PC pushes; the sandbox never does.

## Agent status

| Agent | Status |
| --- | --- |
| `command` | Proven. |
| `claude` | Discovery-required: needs the E2B secret `anthropic-api-key`, which the owner has not created. |
| `codex` | Discovery-required: needs the E2B secret `openai-api-key`, which the owner has not created. |

Proven template: `agenthub-work-v1` (4 vCPU, 8 GiB, node 24, python 3.12, ffmpeg, git, pwsh).

## When to use it

- File-heavy or parallel work, or anything that would push the PC past its guard rail.
- Devin bots stay the default for repo fixes.
- Codex in a sandbox is a reviewer. It never edits what it reviews.

## Rules

- Synthetic or public data only. No production credentials, no PHI.
- Every box carries `owner` and a `run` label, has a bounded lifetime, and is deleted when its work is collected.
- Cap 5 to 10 concurrent workers. One `run` label each. Never write outside your own `run` label.
- Verify the bundle sha256 and size before accepting it.
- Fan out independent units with `e2b-run.mjs --fanout jobs.json` rather than one long box.

## PC guard rail

At most two file-heavy local agents. Before starting one, check free RAM (6 GB or more) and the nonpaged pool (under 4 GB). Never `python -` or `node -` with stdin; write a file and run it by path.
