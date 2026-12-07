# Parla CLI in Docker

Run these commands from the repository root in an interactive terminal.

```sh
make -C dist/docker build
make -C dist/docker run
```

The image includes `parla-cli` and the same pinned Chatmail Core release as the
Flatpak. On the first run, enter a new vault password twice, then enter it once
to unlock. Subsequent runs ask only for the unlock password. Use `/quit` to end
the session.

| Target | Action |
| --- | --- |
| `build` | Build or rebuild the image. |
| `run` / `start` | Start a foreground `docker run -ti` session. Docker removes the container after it exits. |
| `repl` | Open the line-oriented CLI over the same password-protected terminal. |
| `stop` | Stop the running session from another terminal. |
| `delete` | Remove the image and retain the host vault. |
| `init` | Create the encrypted vault without opening Parla. |
| `reset RESET=1` | Permanently delete the encrypted vault. The next run creates a new one. |

The default host directory is `$HOME/.local/share/parla-docker/vault`. Set
`STORE_DIR=/absolute/path` to use a different vault. Use the same `STORE_DIR`
for `init`, `run`, and `reset`. One session can open a given vault at a time.
`CONTAINER` sets the container name when using multiple vaults, and `IMAGE`
sets the image tag.

## Set up a Chatmail profile

A fresh vault starts with no profiles. To create one using a relay's account
setup link, start `make -C dist/docker repl` and enter these commands at the
`parla>` prompt. Substitute the account ID returned by `add_account` and the
contents of your relay's account setup QR code.

```text
rpc add_account []
rpc add_transport_from_qr [1,"DCACCOUNT:https://relay.example/new"]
quit
```

Open `make -C dist/docker run` to use the configured profile in the TUI.
[Chatmail Core RPC methods](https://github.com/chatmail/core/blob/v2.69.0/deltachat-jsonrpc/src/api.rs)

## Storage and access

The host directory contains the gocryptfs ciphertext, including encrypted
file names. The container mounts the decrypted view as its home and sets
Chatmail's `DC_ACCOUNTS_PATH` inside it. Account and settings writes are
encrypted as they happen. Back up the entire `ciphertext` directory with Parla
stopped. The regular Parla home is separate. [gocryptfs documentation](https://nuetzlich.net/gocryptfs/)

The container uses a read-only root filesystem and temporary memory filesystems
for `/tmp` and its runtime files. It requests zero container swap and disables
core dumps. Keep host and VM swap disabled or encrypted if plaintext must stay
off disk. Desktop OS terminal history or recording is controlled by the host.
[Docker tmpfs documentation](https://docs.docker.com/engine/storage/tmpfs/)

The session publishes no ports and Docker discards its logs. The Make target
stops its container when the attached Docker client exits, including on detach.
Outbound network access lets Chatmail sync. Access to the Docker daemon is
administrative and allows someone to attach to the terminal or inspect the
running session. An image copy contains the programs and can be inspected
independently of the vault.

The Docker Linux engine must expose `/dev/fuse` and permit FUSE mounts. On an
AppArmor host that denies the mount, set `APPARMOR_PROFILE` to a profile that
allows FUSE. `APPARMOR_PROFILE=unconfined` also permits it by disabling AppArmor
for this container. [Docker FUSE and mount permissions](https://docs.docker.com/engine/containers/run/)
