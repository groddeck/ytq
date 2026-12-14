#!/bin/bash
# Copy ytq from this machine onto the Mac Mini and install the always-on service.
# Requires Remote Login enabled on the Mini.
#   ./script/deploy-to-mac-mini.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${YTQ_MINI_HOST:-mac-mini}"
REMOTE_USER="${YTQ_MINI_USER:-joserivera}"
REMOTE_ROOT="${YTQ_MINI_ROOT:-/Users/$REMOTE_USER/dev/music-server/ytq}"
SSH_TARGET="${REMOTE_USER}@${HOST}"

ssh_opts=(-o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new)

echo "Checking SSH to $SSH_TARGET"
if ! ssh "${ssh_opts[@]}" "$SSH_TARGET" 'echo ok' >/dev/null; then
  cat >&2 <<EOF
Cannot SSH to $SSH_TARGET (port 22 refused or key rejected).

On the Mac Mini, enable Remote Login:
  System Settings → General → Sharing → Remote Login  (on)
  Allow access for this user.

Then re-run: $0
EOF
  exit 1
fi

echo "Syncing $ROOT -> $SSH_TARGET:$REMOTE_ROOT"
ssh "${ssh_opts[@]}" "$SSH_TARGET" "mkdir -p '$REMOTE_ROOT' ~/.ssh ~/Library/LaunchAgents ~/Library/Logs"
rsync -a --delete \
  --exclude 'media/*.mp3' \
  --exclude 'media/*.info.json' \
  --exclude 'vendor/bundle' \
  --exclude '.bundle' \
  --exclude 'bin/service-env.sh' \
  --exclude 'dump.rdb' \
  -e "ssh ${ssh_opts[*]}" \
  "$ROOT/" "$SSH_TARGET:$REMOTE_ROOT/"

if [[ -f "$ROOT/.env" ]]; then
  echo "Copying .env"
  rsync -a -e "ssh ${ssh_opts[*]}" "$ROOT/.env" "$SSH_TARGET:$REMOTE_ROOT/.env"
  ssh "${ssh_opts[@]}" "$SSH_TARGET" "python3 - <<'PY'
from pathlib import Path
p = Path('$REMOTE_ROOT') / '.env'
text = p.read_text()
home = Path.home()
text = text.replace('/Users/joserivera/.ssh/ec2', str(home / '.ssh' / 'ec2'))
p.write_text(text)
PY"
fi

if [[ -f "$HOME/.ssh/ec2" ]]; then
  echo "Copying Jellyfin SSH key"
  rsync -a -e "ssh ${ssh_opts[*]}" "$HOME/.ssh/ec2" "$SSH_TARGET:~/.ssh/ec2"
  ssh "${ssh_opts[@]}" "$SSH_TARGET" 'chmod 400 ~/.ssh/ec2'
fi

echo "Installing service on $HOST"
ssh "${ssh_opts[@]}" -t "$SSH_TARGET" "cd '$REMOTE_ROOT' && bash ./script/install-mac-service.sh"

echo
echo "Local check from this Mac over Tailscale:"
curl -sI --max-time 8 "http://mac-mini.tail478fbe.ts.net:5300/" | head -n 8 || true
curl -sI --max-time 8 "https://mac-mini.tail478fbe.ts.net/" | head -n 8 || true
