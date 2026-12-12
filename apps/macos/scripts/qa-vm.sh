#!/bin/sh
# QA macOS virtual machine (tart). GUI QA runs inside the VM window, so clicks and keys never reach the host
# keyboard or apps the user is working in.
set -eu

VM=${POKEAILDAY_QA_VM:-pokeailday-qa}
IMAGE=${POKEAILDAY_QA_IMAGE:-ghcr.io/cirruslabs/macos-sonoma-base:latest}
SHARE=${POKEAILDAY_QA_SHARE:-$HOME/Library/Caches/PokeAIlday-QA-VM}
GUEST_SHARE="/Volumes/My Shared Files/qa"
KEY=${POKEAILDAY_QA_SSH_KEY:-$HOME/.ssh/id_ed25519}

# The base image grants Accessibility and Apple Events to sshd, not to the tart guest agent, so GUI scripts go over SSH.
vssh() {
  ssh -i "$KEY" -o UserKnownHostsFile="$SHARE/known_hosts" -o StrictHostKeyChecking=accept-new -o BatchMode=yes \
    -o ConnectTimeout=5 "admin@$(tart ip "$VM")" "$@"
}

usage() {
  cat <<EOF
usage: $0 <command>
  setup            download the VM image ($IMAGE) as "$VM"
  start            open the VM window and wait until commands run inside it
  exec <cmd...>    run a command inside the VM
  osa <script>     run AppleScript inside the VM over SSH (System Events clicks and keys stay in the VM)
  shot [name]      save a VM screenshot to $SHARE/<name>.png
  stop             shut the VM down
Host folder $SHARE is "$GUEST_SHARE" inside the VM.
EOF
  exit 2
}

case "${1:-}" in
  setup) tart clone "$IMAGE" "$VM" ;;
  start)
    mkdir -p "$SHARE"
    nohup tart run "$VM" --no-audio --dir "qa:$SHARE" >"$SHARE/tart-run.log" 2>&1 &
    tries=0
    until tart exec "$VM" true >/dev/null 2>&1; do
      tries=$((tries + 1))
      [ "$tries" -lt 150 ] || { echo "VM did not answer within 5 minutes; see $SHARE/tart-run.log" >&2; exit 1; }
      sleep 2
    done
    key=$(cat "$KEY.pub")
    tart exec "$VM" sh -c "mkdir -p ~/.ssh && chmod 700 ~/.ssh && touch ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys && (grep -qxF '$key' ~/.ssh/authorized_keys || echo '$key' >> ~/.ssh/authorized_keys)"
    echo "VM ready. $SHARE = \"$GUEST_SHARE\""
    ;;
  exec) shift; tart exec "$VM" "$@" ;;
  osa) shift; printf '%s\n' "$*" | vssh osascript - ;;
  shot)
    name=${2:-screen}
    tart exec "$VM" screencapture -x "$GUEST_SHARE/$name.png"
    echo "$SHARE/$name.png"
    ;;
  stop) tart stop "$VM" ;;
  *) usage ;;
esac
