[![ci](https://github.com/detwiler/envconf/workflows/ci/badge.svg)](https://github.com/detwiler/envconf/actions)

# envconf

Environment Configuration

## Windows and WSL

The Windows setup in [`data/wsl`](data/wsl) uses WinGet Configuration to
install Git, VS Code, Gpg4win, npiperelay, Docker Desktop, and PowerShell.
It enables WSL 2's Windows features and installs FedoraLinux-45 and Ubuntu
if they are not already registered. It does not configure Docker Desktop's
WSL integration.

Review the scripts and WinGet configuration before running them. WinGet
requires App Installer and downloads the Microsoft.WinGet.DSC PowerShell
module. If WinGet reports that configuration features are not enabled, run
`winget configure --enable` first; this requires Microsoft Store access.
Run the setup in an **elevated Windows PowerShell** session belonging to the
Windows user who will use WSL. The script disables the Windows
OpenSSH Authentication Agent service so Gpg4win can use its named pipe.

First import or otherwise make your GPG secret key available to Gpg4win.
For a smartcard, import its public key and initialize the card with
`gpg --card-status`. Find the full fingerprint or keygrip of the
authentication **subkey** with:

```powershell
& "${env:ProgramFiles(x86)}\GnuPG\bin\gpg.exe" --list-secret-keys --with-subkey-fingerprint --with-keygrip
```

From the repository root, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\data\wsl\setup.ps1 -AuthSubkey YOUR_SUBKEY_FINGERPRINT_OR_KEYGRIP
```

Replace the placeholder with the full fingerprint or keygrip. If the Windows
features need enabling, restart Windows and rerun. Newly installed
distributions must be launched individually with `wsl -d FedoraLinux-45` and
`wsl -d Ubuntu` to create their default users; then rerun the setup. It never
reboots automatically. FedoraLinux-45 must be available in the WSL catalog;
check `wsl --list --online` if installation fails. The script uses exact
distribution names: use `wsl --list --quiet` to check existing names and pass
`-Distributions` to avoid installing duplicates, for example:

```powershell
.\data\wsl\setup.ps1 -AuthSubkey YOUR_SUBKEY_FINGERPRINT_OR_KEYGRIP -Distributions 'FedoraLinux-45','Ubuntu'
```

The setup adds `enable-win32-openssh-support` to the GnuPG home directory's
`gpg-agent.conf` and adds the selected keygrip to `sshcontrol`, preserving
other entries. Other keys, including smartcard keys, may still be offered by
the agent. No secret key material is stored in this repository. The WinGet
copy of npiperelay is copied to
`%LOCALAPPDATA%\Programs\npiperelay\npiperelay.exe`; rerun the setup to
refresh that copy after upgrading npiperelay.

Each distribution needs a non-root default user, systemd and Windows interop
enabled, and `ssh-add` installed. In each distribution, bootstrap envconf if
necessary, then configure, build and install it:

```sh
./xdg-configure
make
make install
systemctl --user daemon-reload
systemctl --user enable --now wsl-ssh-agent.socket
```

To use Gpg4win from WSL, ensure `gpg.exe` is on `PATH` and configure with
`./xdg-configure -- GPG=gpg.exe`. This selects it for the Bash `gpg` alias
and Git's GPG program. If a customized `gpg2.sh` remains in the Bash
configuration directory, remove it if it overrides the new alias.

On WSL, configure locates npiperelay in the Windows setup location or on
`PATH`; alternatively, pass its absolute Linux path as
`./xdg-configure -- NPIPERELAY=/path/to/npiperelay.exe`. The default
`xdg-configure` settings install the user units under
`~/.config/systemd/user` and `ssh-agent.conf` under
`~/.config/environment.d`. With a custom `--sysconfdir`, ensure that
directory is used as the systemd user configuration directory.

The environment file is read by the systemd user manager. Envconf's login
profile also selects the WSL socket, replacing any existing `SSH_AUTH_SOCK`,
including a forwarded agent. Open a new login shell after installation, or
set the variable in the current shell with
`export SSH_AUTH_SOCK="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/wsl-ssh-agent.sock"`.
Non-login shells inherit this setting from their parent; otherwise, set it
manually.
Run `ssh-add -L` in WSL to check the bridge and compare the offered key with
the selected GPG authentication subkey. If systemd is unavailable, enable it
in the distribution's `/etc/wsl.conf`, run `wsl --shutdown`, and retry.
For bridge errors, check `systemctl --user status wsl-ssh-agent.socket` and
`journalctl --user -u 'wsl-ssh-agent@*'`.

The configuration is rerunnable; package versions are not pinned, and
reapplying it does not automatically upgrade already-installed packages. It
does not remove packages, distributions, existing GnuPG settings, or other SSH
keys. To undo the SSH integration, disable `wsl-ssh-agent.socket`, run
`make uninstall` in each distribution, remove the lines added to GnuPG's
configuration as desired, restart gpg-agent, and restore the Windows
`ssh-agent` service's previous startup type if needed.

[comment]: # ( vim: set autoindent syntax=markdown textwidth=78: )
