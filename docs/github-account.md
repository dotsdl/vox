# GitHub setup for `dotsdl-vox`

## The account

- **Type.** A machine account. GitHub's terms allow one free machine account alongside a personal account, used only for automated tasks. Don't use it by hand except for setup.
- **Email.** An alias on my own mail account, filtered to its own label. GitHub needs an address no other account uses, and an alias keeps password resets and security notices private to me.
- **Security.** 2FA on; password and recovery codes in the password manager.
- **Profile.**
  - Bio: "Machine account for AI agents operated by @dotsdl."
  - A distinct avatar, so it's easy to tell apart from `dotsdl` in PR lists.
  - "Keep my email addresses private" on, so commits use the noreply address.
- **SSH keys.** None for authentication. Optionally one **signing key** (from `bootstrap.sh --signing`) so commits show "Verified".

## Giving it access

- **Repos.** Add `dotsdl-vox` as a collaborator with **write** access, one repo at a time; never admin. For repos in an organization, add it as an outside collaborator, not a member.
- **Branch protection** on the default branch: require a pull request with one approving review. Don't exempt admins if the rule should bind me too.

## Tokens

Create these while signed in as `dotsdl-vox`. Make one fine-grained token per setup (for example, one per repo or per agent system), store it with `vox-token add NAME` on the host, and let it expire.

**General settings**
- **Repository access:** "Only select repositories".
- **Account permissions:** none.
- **Expiration:** 90 days.

**Repository permissions (starter set)**

| Permission | Access | Why |
|---|---|---|
| Metadata | Read | Required, set automatically |
| Contents | Read and write | Clone, push branches |
| Pull requests | Read and write | Open PRs, reply to review comments |
| Issues | Read and write | Read tasks, comment. Read-only if tasks come from Linear |
| Actions | Read | Read CI logs to fix its own failures |
| Commit statuses | Read | See whether checks passed |
| Everything else | No access | |

**Deliberately left out**
- **Workflows.** Without it, the agent can't change `.github/workflows/`, which is the main way to steal CI secrets. I make workflow changes myself.
- **Secrets, Variables, Environments, Deployments, Administration, Webhooks, Pages.**

**Variants**
- **Review-only agent:** Contents read, Pull requests read and write, Actions read.
- **Triage or Linear-sync agent:** Issues read and write, Pull requests read.

**Fallback.** Fine-grained tokens have had trouble reaching repos where the account is only a collaborator on someone else's *personal* account. Where one doesn't work, use a classic token with only the `repo` scope (not `workflow`) and a 90-day expiry.

## Checking a new setup

After the first PR from a new host or token:
- The commit author and the PR opener are both `dotsdl-vox`.
- Commits show "Verified" if signing is on.
- `vox-token check NAME` shows the expected expiry.
