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
claude                          # log in to Claude Code once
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
- **`vox-claude NAME [claude args]`**: start Claude Code with token `NAME`. Refuses to start if the token is expired, revoked or belongs to any account other than `dotsdl-vox`.

## Conventions

- **Provenance.** Delegated or autonomous work goes through `dotsdl-vox`. Interactive work where I review every line before committing goes under `dotsdl`, with the `Co-Authored-By` trailer naming the model.
- **Disclosure.** The `dotsdl-vox` profile says it is a machine account for AI agents operated by `@dotsdl`. Agents don't contribute to projects that don't accept AI contributions.
- **Merging.** Only `dotsdl` approves and merges. The default branch is protected on every repo `dotsdl-vox` can push to.

Setting up the GitHub side (account, email, tokens, branch protection): [docs/github-account.md](docs/github-account.md).

## License

MIT
