# Encryption

`kreuzer encrypt` stores the data encrypted at rest with gocryptfs. The ciphertext is `~/Documents/kreuzer.enc` (`cipher_dir` in the config). While kreuzer runs it is mounted as plaintext at `$XDG_RUNTIME_DIR/kreuzer/data` and unmounted on exit. Only your user can read the mount.

| Command | Effect |
|---|---|
| `kreuzer encrypt` | Convert existing data. Keeps the old directory and a plain backup until you delete them. `--delete-plain` removes both right away (an ordinary delete, not a secure erase). |
| `kreuzer decrypt` | Convert back to plaintext, permanently. `--master-key` unlocks with the master key, `--remove-encrypted` deletes the ciphertext. |
| `kreuzer passwd` | Change the passphrase. |

Non-interactive use needs `--passfile FILE` (or `KREUZER_PASSFILE`), a file with the passphrase, mode 600. `backup` archives the ciphertext and needs no passphrase. `export` prints plain CSV after unlocking.

## What it protects, and what it does not
It protects data on a disk, a backup or a synced copy that someone else gets. It does not protect against other programs running as you while kreuzer is open, and it does not erase old plaintext: on SSDs and copy-on-write filesystems (such as btrfs), data deleted earlier can remain recoverable. For a stolen disk, full-disk encryption (LUKS) is stronger and can be used together with this.
A lost passphrase and master key means the data cannot be recovered. Write the master key down when it is shown.

## Details
Defaults of gocryptfs apply (AES-256-GCM, scrypt, encrypted file names). The lock lives outside the mount. A mount left by a crash is detected and cleared on the next start. Commands that read while the interface is open reuse its mount. Otherwise each command mounts and unmounts, which costs about a second, so keep the interface open or run commands one after another. Shell completion of names only works while the data is mounted.