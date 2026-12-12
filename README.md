# vox

*vox* (Latin: "voice") is the name for my AI agents, whatever model, harness or system is running them. This repo sets up the hosts they run on and records how they are allowed to act.

Agents work as the GitHub machine account [`dotsdl-vox`](https://github.com/dotsdl-vox), separate from my own account [`dotsdl`](https://github.com/dotsdl). The agent writes code and opens pull requests; I review, approve and merge.

## How it works

Three layers keep agent activity separate from mine:

| Layer | Mechanism | What it limits |
|---|---|---|
| **GitHub identity** | Machine account `dotsdl-vox`, added as a write collaborator one repo at a time | Which repos agents can touch at all, and who can merge (branch protection) |
| **Credentials** | One fine-grained token per setup, HTTPS only, no SSH key for pushing | Which repos and actions a given agent setup can use, and for how long |
| **Host** | A dedicated, unprivileged Unix user `vox` | What agents can read on the machine: my files, my keys, my tokens |

The Unix user is the part that makes the others reliable. Running as its own user, an agent can't read my `~/.ssh`, my `gh` login or my git config, so it can't act as `dotsdl` even by mistake.

## Quick start

On a new host:

```bash
git clone https://github.com/dotsdl/vox.git
cd vox
sudo ./bootstrap.sh --operator "$USER" --signing --install-deps
```

Then, as the agent user:

```bash
sudo -iu vox
vox-token add alchemiscale      # paste a fine-grained token (input hidden)
vox-token check alchemiscale    # shows the account and expiry date
claude auth login               # log in with my Claude Max account (see below)
cd ~/repos && git clone https://github.com/<org>/<repo>.git
vox-claude alchemiscale         # start Claude Code with that token
```

`bootstrap.sh` is safe to re-run. It converges the host to the same state and never touches stored tokens. Run `./bootstrap.sh --help` for options.

## What `bootstrap.sh` does

- Creates the `vox` user with no password and no admin rights. Warns if it is in a group that grants root or broad access (`wheel`, `sudo`, `docker`, ...).
- Checks every human home directory on the host and warns if `vox` could enter any of them.
- With `--operator NAME`, lets that user read `~vox/repos` (one way: `vox` still can't read the operator's files). Tokens stay private to `vox` regardless.
- Sets git to commit as `dotsdl-vox` with its noreply email, authenticate through `gh`, and rewrite `git@github.com:` remotes to HTTPS so no SSH key is ever used. This lives in `~/.config/vox/gitconfig`, included from `~/.gitconfig`, so hand edits survive re-runs.
- Installs the commands in [`bin/`](bin/) into `~vox/.local/bin`.
- Installs Claude Code for `vox` with the official installer.
- With `--signing`, creates a signing-only SSH key (it can sign commits, not push) and prints it for adding to `dotsdl-vox`.

## Commands

- **`vox-token add|list|check|rm NAME`**: manage per-setup GitHub tokens in `~/.config/vox/tokens/`.
- **`vox-claude NAME [claude args]`**: start Claude Code with GitHub token `NAME`. Refuses to start if the token is expired, revoked or belongs to any account other than `dotsdl-vox`, or if the stored Claude token has expired.
- **`vox-claude-token set|status|check|rm`**: manage the long-lived Claude token for [unattended hosts](#unattended-hosts).

## Claude account

When agents run Claude Code, they use **my own Claude Max subscription**, not a separate account or API billing. The GitHub identity is separate; the Claude account is shared.

- **Logging in.** As `vox`, run `claude auth login` and sign in with my claude.ai account. On a headless host, press `c` to copy the login URL, open it in a browser anywhere, and paste the code back. The login is stored in `~vox/.claude/.credentials.json` (mode `0600`), separate from my own login and unreadable by other users.
- **Unattended runs.** A browser login eventually expires, so hosts that run agents without me use a one-year token instead. See [Unattended hosts](#unattended-hosts).
- **No API keys.** Claude Code prefers `ANTHROPIC_API_KEY` or `ANTHROPIC_AUTH_TOKEN` over a subscription login. `vox` shells and `vox-claude` unset both, so usage always goes to the subscription.
- **Checking.** `/status` inside Claude Code shows which login is in use. `claude auth status --text` shows when a browser login ends.
- **Shared limits.** Agent usage counts against the same Max limits as my own use of Claude.

## Unattended hosts

Hosts that run agents without me, such as datryllic-flow executors, use a long-lived token from `claude setup-token` instead of a browser login. It lasts one year and bills to my Max subscription.

**Setting it up** (as `vox`):

```bash
claude setup-token          # approve in a browser; prints the token
vox-claude-token set        # paste it (hidden); records today as the creation date
vox-claude-token check      # confirms it works with a live call to Claude
```

`vox-claude` loads the token automatically. It warns when the token is within 30 days of expiring and refuses to start once it has expired.

**Tracking expiry.** `claude auth status` doesn't report an end date for these tokens, so `vox-claude-token` records the creation date and estimates expiry as one year later. For a token made earlier, pass its date: `vox-claude-token set --created 2026-12-01`.

| Command | What it does |
|---|---|
| `vox-claude-token status [--json]` | Days remaining, from the recorded date. No network. |
| `vox-claude-token check [--json]` | Same, plus a one-turn `claude -p` call. Also catches Claude Code's own "this sign-in" expiry warning. |
| `vox-claude-token rm` | Delete the stored token. |

Exit codes: `0` ok, `1` expiring within `VOX_CLAUDE_WARN_DAYS` (default 30), `2` expired, missing or the live check failed.

**For schedulers.** Before handing out work, run `vox-claude-token status --json` (cheap) or `check --json` (spends one small request). A non-zero exit means: stop assigning work to this host and open an issue for me. The JSON includes the host name:

```json
{"state":"warn","created":"2026-01-06","expires":"2027-01-06","days_left":25,"live":"skipped","host":"flow-01"}
```

**Limits of these tokens.** They can't use claude.ai connectors or Remote Control (locally configured MCP servers still work), and Claude Code ignores them in `--bare` mode.

**One token per host.** Give each unattended host its own token, so renewing or revoking one doesn't affect the others.

## Conventions

- **Provenance.** Delegated or autonomous work goes through `dotsdl-vox`. Interactive work where I review every line before committing goes under `dotsdl`, with the `Co-Authored-By` trailer naming the model.
- **Disclosure.** The `dotsdl-vox` profile says it is a machine account for AI agents operated by `@dotsdl`. Agents don't contribute to projects that don't accept AI contributions.
- **Merging.** Only `dotsdl` approves and merges. The default branch is protected on every repo `dotsdl-vox` can push to.

Setting up the GitHub side (account, email, tokens, branch protection): [docs/github-account.md](docs/github-account.md).

Patterns under consideration for other kinds of agent (reconciler and executor users, agents with their own service identities): [docs/agent-roles.md](docs/agent-roles.md).

## License

MIT
