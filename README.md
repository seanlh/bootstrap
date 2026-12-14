# bootstrap

Thin, secret-free bootstrap scripts for setting up a freshly installed machine and handing off to the private `seanlh/dotfiles` engine.

## Windows 11

Open a normal (non-admin) PowerShell window and run:

```powershell
irm https://raw.githubusercontent.com/seanlh/bootstrap/main/windows.ps1 | iex
```

What it does:
1. Confirms a non-admin shell and enables Windows Developer Mode (via a one-time UAC prompt if off).
2. Installs `Git.Git`, `GitHub.cli`, `Rustlang.Rustup`, and `Microsoft.PowerShell` via `winget`, and refreshes `PATH`.
3. Installs and selects the `stable-x86_64-pc-windows-gnu` Rust toolchain.
4. Authenticates GitHub CLI (`gh auth login`), clones `seanlh/dotfiles` to `~/code/dotfiles` with `core.autocrlf=false`, and seeds `github.com` into `~/.ssh/known_hosts`.
5. Runs `dotfiles plan`, asks to proceed, and runs `dotfiles apply`.
6. Optionally installs and enables Windows OpenSSH Server (`sshd`), opens TCP port 22, configures `C:\ProgramData\ssh\administrators_authorized_keys` from `~/.ssh/personal_github.pub` with strict ACLs, and sets PowerShell as the SSH default shell (for `ssh pc` / `herdr machine add pc`).

## macOS

*(Coming next: `mac.sh`)*
