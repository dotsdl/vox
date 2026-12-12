#!/usr/bin/env bash
# bootstrap.sh: set up a dedicated, unprivileged Unix user for running coding
# agents (Claude Code, etc.) under a GitHub machine account.
#
# Safe to re-run: it converges the host to the same state and never touches tokens.
#
# Usage (as root):
#   sudo ./bootstrap.sh [options]
#
# Options:
#   --user NAME          Unix user to create            (default: vox)
#   --gh-login LOGIN     GitHub machine account         (default: dotsdl-vox)
#   --gh-id ID           Numeric GitHub user id; looked up from the API if omitted
#   --operator NAME      Human user who may READ vox's files (one-way; vox still
#                        cannot read the operator's files)
#   --signing            Create an SSH *signing-only* key so commits show "Verified"
#   --no-claude          Skip installing Claude Code for the vox user
#   --install-deps       Install missing git/gh/curl/ssh-keygen with the system
#                        package manager (pacman, apt or dnf)
#   -h, --help           Show this help
#
# After it runs:
#   sudo -iu vox
#   vox-token add alchemiscale        # paste a fine-grained PAT (input hidden)
#   vox-token check alchemiscale      # confirms login and expiry
#   claude                            # log in to Claude Code once
#   vox-claude alchemiscale           # start Claude Code with that token

set -euo pipefail

VOX_USER=vox
GH_LOGIN=dotsdl-vox
GH_ID=""
OPERATOR=""
SIGNING=0
INSTALL_CLAUDE=1
INSTALL_DEPS=0

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --user)         VOX_USER="$2"; shift 2 ;;
    --gh-login)     GH_LOGIN="$2"; shift 2 ;;
    --gh-id)        GH_ID="$2"; shift 2 ;;
    --operator)     OPERATOR="$2"; shift 2 ;;
    --signing)      SIGNING=1; shift ;;
    --no-claude)    INSTALL_CLAUDE=0; shift ;;
    --install-deps) INSTALL_DEPS=1; shift ;;
    -h|--help)      sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *)              die "unknown option: $1 (see --help)" ;;
  esac
done

[[ $EUID -eq 0 ]] || die "run as root (sudo $0 ...)"
[[ "$VOX_USER" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "invalid user name: $VOX_USER"
if [[ -n "$OPERATOR" ]]; then
  id "$OPERATOR" &>/dev/null || die "operator user '$OPERATOR' does not exist"
  [[ "$OPERATOR" != "$VOX_USER" ]] || die "operator must differ from the vox user"
fi

as_vox() { sudo -u "$VOX_USER" -H --login bash -c "$1"; }

# ---------------------------------------------------------------- dependencies
need=()
cmds=(git gh curl sudo); [[ $SIGNING -eq 1 ]] && cmds+=(ssh-keygen)
for cmd in "${cmds[@]}"; do
  command -v "$cmd" &>/dev/null || need+=("$cmd")
done
if [[ ${#need[@]} -gt 0 ]]; then
  if [[ $INSTALL_DEPS -eq 1 ]]; then
    log "installing missing tools: ${need[*]}"
    if   command -v pacman &>/dev/null; then pacman -S --needed --noconfirm git github-cli curl openssh
    elif command -v apt-get &>/dev/null; then apt-get update && apt-get install -y git gh curl openssh-client
    elif command -v dnf &>/dev/null;     then dnf install -y git gh curl openssh-clients
    else die "no supported package manager; install: ${need[*]}"
    fi
  else
    die "missing tools: ${need[*]} (install them, or re-run with --install-deps)"
  fi
fi

# ---------------------------------------------------------------- user
if id "$VOX_USER" &>/dev/null; then
  log "user '$VOX_USER' exists"
else
  log "creating user '$VOX_USER'"
  useradd --create-home --user-group --shell /bin/bash "$VOX_USER"
fi
passwd -l "$VOX_USER" >/dev/null 2>&1 || true   # no password login; reach it via sudo -iu
VOX_HOME=$(getent passwd "$VOX_USER" | cut -d: -f6)
[[ -d "$VOX_HOME" ]] || die "home directory $VOX_HOME missing"

# Groups that would hand vox root, or other users' data, defeat the point.
for g in wheel sudo admin docker libvirt lxd disk adm; do
  if id -nG "$VOX_USER" | tr ' ' '\n' | grep -qx "$g"; then
    warn "'$VOX_USER' is in group '$g' (root-equivalent or broad access); remove with: gpasswd -d $VOX_USER $g"
  fi
done

# ---------------------------------------------------------------- home permissions
if [[ -n "$OPERATOR" ]]; then
  log "granting '$OPERATOR' read access to $VOX_HOME (one-way)"
  usermod -aG "$VOX_USER" "$OPERATOR"
  chmod 750 "$VOX_HOME"
  VOX_UMASK=027
else
  chmod 700 "$VOX_HOME"
  VOX_UMASK=077
fi

# Every other human home on the box should be closed to vox.
while IFS=: read -r name _ uid _ _ home _; do
  [[ $uid -ge 1000 && $uid -lt 60000 && "$name" != "$VOX_USER" && -d "$home" ]] || continue
  mode=$(stat -c '%a' "$home")
  if (( 8#$mode & 8#007 )); then
    warn "$home (user $name) is mode $mode, which other users like '$VOX_USER' can enter; fix with: chmod 700 $home"
  fi
  if id -nG "$VOX_USER" | tr ' ' '\n' | grep -qx "$(id -gn "$name")" && (( 8#$mode & 8#070 )); then
    warn "'$VOX_USER' shares group with $name and $home is group-accessible (mode $mode)"
  fi
done < /etc/passwd

# ---------------------------------------------------------------- GitHub identity
if [[ -z "$GH_ID" ]]; then
  log "looking up GitHub id for $GH_LOGIN"
  GH_ID=$(curl -fsSL "https://api.github.com/users/$GH_LOGIN" \
          | sed -n 's/^  "id": \([0-9]*\),$/\1/p') || true
  [[ -n "$GH_ID" ]] || die "could not look up the id for $GH_LOGIN; pass --gh-id"
fi
NOREPLY="${GH_ID}+${GH_LOGIN}@users.noreply.github.com"

# ---------------------------------------------------------------- files (written as vox)
log "writing vox config"
as_vox "umask 077; mkdir -p ~/.config/vox/tokens ~/.local/bin ~/repos ~/.ssh; chmod 700 ~/.config/vox/tokens ~/.ssh"
if [[ -n "$OPERATOR" ]]; then
  chmod 750 "$VOX_HOME/repos" "$VOX_HOME/.config" "$VOX_HOME/.config/vox"
  chmod g+s "$VOX_HOME/repos"          # new clones stay in the vox group
fi

write_as_vox() {  # write_as_vox PATH MODE  (content on stdin)
  local path="$1" mode="$2" tmp
  tmp=$(mktemp)
  cat > "$tmp"
  install -o "$VOX_USER" -g "$VOX_USER" -m "$mode" "$tmp" "$path"
  rm -f "$tmp"
}

write_as_vox "$VOX_HOME/.config/vox/env" 644 <<EOF
# Managed by vox/bootstrap.sh
VOX_GH_LOGIN=$GH_LOGIN
EOF

SIGNING_BLOCK=""
if [[ $SIGNING -eq 1 ]]; then
  if [[ ! -f "$VOX_HOME/.ssh/signing_key" ]]; then
    log "creating signing-only SSH key"
    as_vox "ssh-keygen -q -t ed25519 -N '' -C '$GH_LOGIN signing' -f ~/.ssh/signing_key"
  fi
  SIGNING_BLOCK="
[gpg]
    format = ssh
[user]
    signingkey = $VOX_HOME/.ssh/signing_key.pub
[commit]
    gpgsign = true
[tag]
    gpgsign = true"
fi

# Managed git config lives in its own file, included from ~/.gitconfig, so
# re-running the script updates it without clobbering anything added by hand.
write_as_vox "$VOX_HOME/.config/vox/gitconfig" 644 <<EOF
# Managed by vox/bootstrap.sh; edit ~/.gitconfig for local additions.
[user]
    name = $GH_LOGIN
    email = $NOREPLY
[credential "https://github.com"]
    helper =
    helper = !gh auth git-credential
[url "https://github.com/"]
    insteadOf = git@github.com:
    insteadOf = ssh://git@github.com/
[init]
    defaultBranch = main$SIGNING_BLOCK
EOF
if ! as_vox "git config --global --get-all include.path" 2>/dev/null | grep -qx "$VOX_HOME/.config/vox/gitconfig"; then
  as_vox "git config --global --add include.path '$VOX_HOME/.config/vox/gitconfig'"
fi

# ---------------------------------------------------------------- helper commands
for f in "$SCRIPT_DIR"/bin/*; do
  install -o "$VOX_USER" -g "$VOX_USER" -m 755 "$f" "$VOX_HOME/.local/bin/$(basename "$f")"
done

# ---------------------------------------------------------------- shell profile
# Settings live in one managed file, hooked in at the TOP of .bashrc and
# .bash_profile, so they apply to every shell: login or not, interactive or not.
# (Distro .bashrc files often return early for non-interactive shells.)
write_as_vox "$VOX_HOME/.config/vox/profile.sh" 644 <<EOF
# Managed by vox/bootstrap.sh
umask $VOX_UMASK
case ":\$PATH:" in *":\$HOME/.local/bin:"*) ;; *) export PATH="\$HOME/.local/bin:\$PATH" ;; esac
unset SSH_AUTH_SOCK GITHUB_TOKEN GH_TOKEN ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN
[[ \$- == *i* ]] && PS1='\[\e[1;36m\]vox\[\e[0m\]:\w\\$ '
EOF
HOOK='[ -f ~/.config/vox/profile.sh ] && . ~/.config/vox/profile.sh  # vox'
for rc in "$VOX_HOME/.bashrc" "$VOX_HOME/.bash_profile"; do
  if [[ ! -s "$rc" ]]; then
    printf '%s\n' "$HOOK" > "$rc"
  elif ! grep -qF "$HOOK" "$rc"; then
    { printf '%s\n' "$HOOK"; cat "$rc"; } > "$rc.new" && mv "$rc.new" "$rc"
  fi
  chown "$VOX_USER:$VOX_USER" "$rc"
done
# Login shells (sudo -iu) read .bash_profile only; have it pull in .bashrc too.
grep -q '\.bashrc' "$VOX_HOME/.bash_profile" || echo '[ -f ~/.bashrc ] && . ~/.bashrc' >> "$VOX_HOME/.bash_profile"

# ---------------------------------------------------------------- Claude Code
if [[ $INSTALL_CLAUDE -eq 1 ]]; then
  if [[ -x "$VOX_HOME/.local/bin/claude" ]]; then
    log "Claude Code already installed for $VOX_USER"
  else
    log "installing Claude Code for $VOX_USER (native installer)"
    as_vox 'curl -fsSL https://claude.ai/install.sh | bash'
  fi
fi

# ---------------------------------------------------------------- summary
echo
log "done"
cat <<EOF
  user:        $VOX_USER ($VOX_HOME, mode $(stat -c '%a' "$VOX_HOME"))
  git author:  $GH_LOGIN <$NOREPLY>
  operator:    ${OPERATOR:-none (home is private to $VOX_USER)}

Next steps:
  sudo -iu $VOX_USER
  vox-token add <setup>        # fine-grained PAT created while signed in as $GH_LOGIN
  vox-token check <setup>
  claude                       # one-time Claude Code login
  cd ~/repos && git clone https://github.com/<org>/<repo>.git
  vox-claude <setup>
EOF
if [[ $SIGNING -eq 1 ]]; then
  echo
  echo "Add this on GitHub as $GH_LOGIN -> Settings -> SSH and GPG keys -> New SSH key -> type: Signing Key:"
  cat "$VOX_HOME/.ssh/signing_key.pub"
fi
