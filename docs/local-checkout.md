# Using a local checkout

Most people should use the [sync source](../README.md#using-the-sync-source).
A clone used as a `file://` source is for trying changes before they are
published, or for working on the ports.

## Setup

```sh
git clone https://github.com/eyebrowkang/ports.git /Users/Shared/ports
chmod -R a+rX /Users/Shared/ports
cd /Users/Shared/ports
portindex
```

Add the clone to `/opt/local/etc/macports/sources.conf` above the line tagged
`[default]`, with an absolute URL (no `~` or `$HOME`):

```text
file:///Users/Shared/ports
rsync://rsync.macports.org/macports/release/tarballs/ports.tar.gz [default]
```

If the sync source is also configured, put the clone first or remove the sync
line while you test: MacPorts uses the first source that has a port.

Unlike a tarball source, a `file://` source is not synced or indexed for you.
After every change (including `git pull`), run `portindex` in the clone, or
`port` keeps using the old index without any warning.

## Why /Users/Shared

`sudo port install` starts as root, but MacPorts drops privileges to its
`macports` user before it reads the Portfile. On macOS 14 and 15, home
directories are created with mode `0700`, so that user cannot enter
`/Users/<you>`, and the install fails like this:

```text
Error: Failed to open statefile for docker-sandboxes: Could not open file: /Users/<you>/ports/devel/docker-sandboxes/Portfile: Permission denied
```

`/Users/Shared` is readable by all users, so a clone there works without
opening up your home directory. Keep the tree world-readable after editing
(`chmod -R a+rX /Users/Shared/ports`). Tools that rewrite files can create them
with tighter permissions, and the same error comes back.

## Keeping the clone in your home directory

If it has to live in `~/ports`, grant the `macports` user access with ACLs,
which does not open your home directory to other users:

```sh
sudo chmod +a "macports allow search" "$HOME"
sudo chmod -R +a "macports allow read,execute,search" "$HOME/ports"
```

The POSIX alternative, `chmod o+x "$HOME" && chmod -R go+rX "$HOME/ports"`,
lets every local user traverse your home directory.
