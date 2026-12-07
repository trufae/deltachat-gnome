#!/bin/bash
set -euo pipefail
umask 077

vault=/var/lib/parla/vault
cipher=$vault/ciphertext
session=/run/parla
home=$session/home
uid=${PARLA_UID:-65532}
gid=${PARLA_GID:-65532}
[[ $uid != 0 ]] || uid=65532
[[ $gid != 0 ]] || gid=65532
unset APPDIR

die() {
    printf 'parla-vault: %s\n' "$*" >&2
    exit 1
}

[[ $# -le 1 ]] || die 'Expected run, repl, init, or reset.'
mode=${1:-run}
case "$mode" in
    run|repl|init)
        [[ -t 0 && -t 1 && -t 2 ]] || die 'An interactive terminal is required (docker run -ti).'
        [[ $uid =~ ^[1-9][0-9]*$ && $gid =~ ^[1-9][0-9]*$ ]] || die 'Invalid session UID or GID.'
        ;;
    reset) ;;
    *) die 'Expected run, repl, init, or reset.' ;;
esac

mountpoint -q "$vault" || die 'Bind-mount the host vault directory before starting.'
# Keep the directory inode locked for the whole session, including unmount.
exec 9< "$vault"
flock -n -x 9 || die 'This vault is already in use or its filesystem does not support locking.'
[[ ! -L $cipher ]] || die 'The ciphertext directory cannot be a symbolic link.'

if [[ $mode == reset ]]; then
    rm -rf --one-file-system -- "$cipher"
    exit 0
fi

if [[ $mode != init ]]; then
    [[ $(findmnt -n -o FSTYPE --mountpoint "$session") == tmpfs &&
       $(findmnt -n -o FSTYPE --mountpoint /tmp) == tmpfs ]] || die 'Mount tmpfs at /run/parla and /tmp before starting.'
    [[ -c /dev/fuse ]] || die 'The Docker engine must expose /dev/fuse.'
fi

if [[ ! -e $cipher ]]; then
    install -d -m 0700 -o "$uid" -g "$gid" "$cipher"
fi
if [[ ! -f $cipher/gocryptfs.conf ]]; then
    printf '%s\n' 'Create a password for the Parla vault.'
    gocryptfs -q -init "$cipher" 9<&-
    chown "$uid:$gid" "$cipher/gocryptfs.conf" "$cipher/gocryptfs.diriv"
elif [[ $mode == init ]]; then
    die 'This vault already exists.'
fi
[[ $mode != init ]] || exit 0

mkdir -m 0700 "$home"
printf '%s\n' 'Unlock the Parla vault.'
gocryptfs -q -noexec -force_owner "$uid:$gid" "$cipher" "$home" 9<&-
[[ $(findmnt -n -o FSTYPE --mountpoint "$home") == fuse.gocryptfs ]] || die 'The encrypted home did not mount.'

export HOME=$home
export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share
export XDG_STATE_HOME=$HOME/.local/state XDG_CACHE_HOME=$HOME/.cache
export DC_ACCOUNTS_PATH=$XDG_DATA_HOME/parla/accounts
export TMPDIR=/tmp XDG_RUNTIME_DIR=$session/runtime

cleanup() {
    for delay in 0 0.1 0.2 0.5; do
        sleep "$delay"
        if umount "$home" 2>/dev/null; then
            return 0
        fi
    done
    printf '%s\n' 'parla-vault: Could not unmount the encrypted home cleanly.' >&2
    return 1
}

# Keep the mount owner alive until Parla and its RPC server have closed.
# An attached TTY delivers Ctrl-C directly to the foreground process group.
child=
trap 'if [[ -n $child ]]; then kill -TERM "$child" 2>/dev/null || true; fi' TERM HUP
trap ':' INT
args=()
[[ $mode != repl ]] || args+=(--repl)
status=0
if install -d -m 0700 -o "$uid" -g "$gid" "$XDG_RUNTIME_DIR"; then
    (
        cd "$HOME"
        exec setpriv --reuid "$uid" --regid "$gid" --clear-groups /usr/local/bin/parla-cli "${args[@]}"
    ) <&0 9<&- &
    child=$!
    wait "$child" || status=$?
    while kill -0 "$child" 2>/dev/null; do
        status=0
        wait "$child" || status=$?
    done
else
    status=1
fi
cleanup || status=1
exit "$status"
