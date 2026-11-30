#!/bin/sh
set -eu

# Runs on the build host. Runs each of GUEST_SCRIPTS on the appliance as root
# over SSH, through the port install.sh forwarded, the way a communicator would.
#
# Env: OUTPUT_DIR, GUEST_SCRIPTS (space-separated paths), PRIVILEGED_PASSWORD

. "$OUTPUT_DIR/vm.env"

work="$(mktemp -d "$OUTPUT_DIR/ssh.XXXXXX")"
on_exit() {
  rc=$?
  rm -rf "$work"
  if [ "$rc" -ne 0 ]; then
    kill "$(cat "$OUTPUT_DIR/qemu.pid")" 2>/dev/null || true
  fi
}
trap on_exit EXIT

# Password login without sshpass: OpenSSH asks this script for the password
printf '#!/bin/sh\nprintf "%%s\\n" "$PRIVILEGED_PASSWORD"\n' > "$work/askpass"
chmod 700 "$work/askpass"
export PRIVILEGED_PASSWORD SSH_ASKPASS="$work/askpass" SSH_ASKPASS_REQUIRE=force

for script in $GUEST_SCRIPTS; do
  echo "Running $(basename "$script") on the appliance"
  ssh -p "$SSH_PORT" \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
    -o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive \
    root@127.0.0.1 'sh -s' < "$script"
done
