# Agent roles (exploratory)

> **Status: speculative.** These are patterns under consideration, not settled practice. Nothing here is implemented in `bootstrap.sh` beyond what the README describes. Expect this doc to change as the patterns get tried.

`vox` currently has one shape: a Unix user that holds a GitHub token and a Claude login, and does what it's asked. As more agent systems run on the same hosts, different kinds of agent need different access. This doc sketches those roles and how they might stay separate.

## Principles

- **One identity per role, except on GitHub.** Each role runs as its own Unix user and, where it touches an outside service, acts there under its own account. Never under mine. GitHub is the exception: see below.
- **On GitHub, every role is `dotsdl-vox`.** Executors, a research agent, any future role: all act on GitHub as the one machine account. Roles are told apart by their tokens instead. Each role gets its own fine-grained tokens, scoped to that role's repos and permissions and stored under its own Unix user.
- **Credentials live with the role.** A role's tokens sit in its own home directory, readable only by that user. A role that doesn't need a credential never holds it, even indirectly.
- **Least privilege by default.** Each token is scoped to the repos, projects or channels that role needs, and it expires.
- **Humans keep the approvals.** Merging, closing out work and changing plans stay with me, whatever the role.

## Executors (datryllic-flow)

Executors do a single task handed to them by the reconciler: write code, run tests, open a PR.

- **Hold:** a GitHub token for the task's repos, and the Claude token.
- **Don't hold:** any Linear credential. The reconciler is the only part of datryllic-flow that reads or writes Linear. An executor learns its task from what the reconciler passes it, and reports back through its PR and exit status.
- **Why:** a tricked or misbehaving executor can't change issues, assignments or plans, because it has no way to reach them. Giving executors their own Linear identity would add access with nothing gained.
- **Runs as:** `vox`.

## The reconciler

The reconciler polls Linear, decides what work is ready, and hands tasks to executors.

- **Holds:** the Linear credential, plus whatever it needs to start executors.
- **Runs as:** its own Unix user (say `flow`), **not** `vox`. If both ran as `vox` on the same host, any executor could read the reconciler's Linear token from its config. That is the same leak the `vox` user exists to prevent for my own files.

### Handing work from `flow` to `vox`

The reconciler needs to start executor jobs as `vox` without sharing a home directory or credentials. Candidate mechanisms:

| Mechanism | How | Trade-offs |
|---|---|---|
| **sudo rule for one command** | `flow ALL=(vox) NOPASSWD: /home/vox/.local/bin/vox-run-task` | Simple. The rule must name a single fixed command, and that command must validate its arguments. |
| **systemd template unit** | `vox-executor@.service` with `User=vox`; `flow` starts `vox-executor@<task-id>` through a polkit rule limited to that unit | Adds logs, resource limits and sandboxing (`ProtectHome`, `PrivateTmp`). More setup. |
| **Spool directory** | `flow` writes task files into a directory `vox` can read; a `vox` service picks them up | No privilege crossing at all. Needs care with file permissions and must check that task files haven't been tampered with. |

The systemd route looks like the best fit for an always-on host, because it brings sandboxing and per-task resource limits along with it.

## Agents with their own identities (e.g. a research agent)

Some agents work outside a reconciler: a research agent that reads papers, keeps notes and posts summaries; a triage agent; a monitoring agent. These act directly on outside services, so they need identities there.

- **Runs as:** its own Unix user, e.g. `bootstrap.sh --user vox-research`.
- **Holds:** its own account in each service it uses, with a scoped token for each. Examples: a Linear app or member, a Slack bot user, a read-only Google account for Drive. Stored under its own home like the GitHub tokens. On GitHub it is still `dotsdl-vox`, with its own tokens (for example, read-only access to the repos it studies).
- **Claude connectors don't apply.** Unattended agents use the long-lived Claude token, which can't fetch claude.ai connectors, and those connectors would act as me anyway. Services are configured as local MCP servers with the agent's own credentials (`claude mcp add --transport http ...`).
- **A Google Workspace user for the agent** (rather than an email alias) becomes worthwhile here: one login to sign the agent up for, and manage it in, every other service.

## Open questions

- **Telling roles apart on GitHub.** With every role acting as `dotsdl-vox`, GitHub's own record (commit author, PR opener) can't show which role did something. Candidates: a commit trailer such as `Vox-Role: research`, a branch prefix per role (`research/...`, `exec/...`), or a PR label. A trailer could be added automatically by a `prepare-commit-msg` hook that each role's git config points to (`core.hooksPath`), so it can't be forgotten.
- **Shared Claude limits.** Every role bills to the same Max subscription. At some point, separate roles may need separate budgets or a separate account.
- **Per-role naming.** Is `vox` the name for every agent, with roles as suffixes (`vox-flow`, `vox-research`), or is `vox` specifically the executor?
- **What `bootstrap.sh` should grow.** Some of this (a `flow` user, the systemd unit) may belong in the script once it's been tried by hand.
