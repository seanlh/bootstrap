# Bootstrap a fresh Windows 11 machine for seanlh/dotfiles.
# Run in a normal (non-admin) PowerShell window:
#   irm https://raw.githubusercontent.com/seanlh/bootstrap/main/windows.ps1 | iex

$ErrorActionPreference = 'Stop'

function Write-Step([string]$Msg) {
    Write-Host ""
    Write-Host "==> $Msg" -ForegroundColor Cyan
}

function Refresh-Path {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $cargoBin = Join-Path $env:USERPROFILE '.cargo\bin'
    $parts = @($machine, $user, $cargoBin) | Where-Object { $_ -and $_.Trim() -ne '' }
    $env:Path = ($parts -join ';')
}

function Ensure-WingetPackage([string]$Id, [string]$Label) {
    $ErrorActionPreference = 'Continue'
    & winget list --id $Id -e --accept-source-agreements 2>&1 | Out-Null
    $installed = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = 'Stop'
    if ($installed) {
        Write-Host "  ok: $Label ($Id) already installed" -ForegroundColor DarkGray
        return
    }
    Write-Host "  installing $Label ($Id)..."
    & winget install --id $Id -e --accept-package-agreements --accept-source-agreements
    if ($LASTEXITCODE -ne 0) {
        throw "winget install $Id failed with exit code $LASTEXITCODE"
    }
}

# 1. Must run in a normal (non-admin) shell so winget user-scope packages succeed
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)
if ($isAdmin) {
    Write-Host "ERROR: Run this script in a normal (non-admin) PowerShell window." -ForegroundColor Red
    Write-Host "WinGet refuses to install user-scope packages from an elevated shell." -ForegroundColor Yellow
    return
}

# 2. Check Developer Mode (required for unprivileged symlinks)
Write-Step "Checking Windows Developer Mode"
$devKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
$devMode = $null
try {
    $devMode = (Get-ItemProperty -Path $devKey -Name AllowDevelopmentWithoutDevLicense -ErrorAction Stop).AllowDevelopmentWithoutDevLicense
} catch {
    $devMode = 0
}
if ($devMode -ne 1) {
    Write-Host "Developer Mode is OFF (required for symlinks without Admin)." -ForegroundColor Yellow
    $ans = Read-Host "Enable Developer Mode now via a one-time UAC prompt? [Y/n]"
    if ($ans -eq '' -or $ans -match '^[Yy]') {
        $cmd = "New-Item -Path '$devKey' -Force | Out-Null; Set-ItemProperty -Path '$devKey' -Name AllowDevelopmentWithoutDevLicense -Value 1 -Type DWord"
        Start-Process powershell -Verb RunAs -Wait -ArgumentList @('-NoProfile', '-Command', $cmd)
        $devMode = (Get-ItemProperty -Path $devKey -Name AllowDevelopmentWithoutDevLicense -ErrorAction SilentlyContinue).AllowDevelopmentWithoutDevLicense
        if ($devMode -ne 1) {
            Write-Host "ERROR: Developer Mode is still not enabled. Enable it in Settings > System > For developers and re-run." -ForegroundColor Red
            return
        }
        Write-Host "  ok: Developer Mode enabled" -ForegroundColor Green
    } else {
        Write-Host "Enable Developer Mode in Settings > System > For developers, then re-run." -ForegroundColor Yellow
        return
    }
} else {
    Write-Host "  ok: Developer Mode is enabled" -ForegroundColor Green
}

# 3. Optional quality-of-life check on hostname
Write-Step "Checking computer name ($env:COMPUTERNAME)"
if ($env:COMPUTERNAME -notin @('Seans-PC', 'SEAN-PC')) {
    Write-Host "Current hostname is '$env:COMPUTERNAME'." -ForegroundColor Yellow
    Write-Host "Make sure this hostname is mapped in data/roles.json (or rename to 'Seans-PC' and reboot first)." -ForegroundColor Yellow
    $cont = Read-Host "Continue with '$env:COMPUTERNAME'? [y/N]"
    if ($cont -notmatch '^[Yy]') {
        return
    }
}

# 4. Install bootstrap prerequisites via winget
Write-Step "Installing prerequisites (Git, GitHub CLI, Rustup, PowerShell 7)"
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw "winget is not available. Update App Installer from the Microsoft Store first."
}
Ensure-WingetPackage 'Git.Git' 'Git'
Ensure-WingetPackage 'GitHub.cli' 'GitHub CLI'
Ensure-WingetPackage 'Rustlang.Rustup' 'Rustup'
Ensure-WingetPackage 'Microsoft.PowerShell' 'PowerShell 7'
Refresh-Path

# 5. Configure Rust GNU toolchain (builds dotfiles without Visual Studio Build Tools)
Write-Step "Configuring Rust GNU toolchain (stable-x86_64-pc-windows-gnu)"
& rustup toolchain install stable-x86_64-pc-windows-gnu --profile minimal
if ($LASTEXITCODE -ne 0) { throw "rustup toolchain install failed" }
& rustup default stable-x86_64-pc-windows-gnu
if ($LASTEXITCODE -ne 0) { throw "rustup default failed" }

# 6. Authenticate GitHub CLI for cloning private seanlh/dotfiles
Write-Step "Checking GitHub CLI authentication"
$ErrorActionPreference = 'Continue'
& gh auth status 2>&1 | Out-Null
$ghAuthed = ($LASTEXITCODE -eq 0)
$ErrorActionPreference = 'Stop'
if (-not $ghAuthed) {
    Write-Host "Launching 'gh auth login'..."
    & gh auth login -p https -w
    if ($LASTEXITCODE -ne 0) { throw "gh auth login failed" }
}
& gh auth setup-git

# 7. Clone seanlh/dotfiles to ~/code/dotfiles with LF line endings
$codeDir = Join-Path $env:USERPROFILE 'code'
$dotfilesDir = Join-Path $codeDir 'dotfiles'
Write-Step "Preparing $dotfilesDir"
if (-not (Test-Path -LiteralPath $dotfilesDir)) {
    New-Item -ItemType Directory -Force -Path $codeDir | Out-Null
    & git clone -c core.autocrlf=false https://github.com/seanlh/dotfiles.git $dotfilesDir
    if ($LASTEXITCODE -ne 0) { throw "git clone failed" }
} else {
    Write-Host "  ok: $dotfilesDir already exists; skipping clone" -ForegroundColor DarkGray
}

# 8. Seed github.com ed25519 host key into ~/.ssh/known_hosts
Write-Step "Seeding github.com SSH host key"
$sshDir = Join-Path $env:USERPROFILE '.ssh'
$knownHosts = Join-Path $sshDir 'known_hosts'
New-Item -ItemType Directory -Force -Path $sshDir | Out-Null
$hasGithubKey = (Test-Path -LiteralPath $knownHosts) -and (Select-String -Path $knownHosts -Pattern '^github\.com ssh-ed25519 ' -Quiet)
if (-not $hasGithubKey) {
    $gitKeyscan = 'C:\Program Files\Git\usr\bin\ssh-keyscan.exe'
    $keyscan = if (Test-Path -LiteralPath $gitKeyscan) { $gitKeyscan } else { 'ssh-keyscan' }
    $ErrorActionPreference = 'Continue'
    $scanOut = & $keyscan -t ed25519 github.com 2>$null
    $ErrorActionPreference = 'Stop'
    if ($scanOut) {
        $scanOut | Add-Content -Path $knownHosts -Encoding ascii
        Write-Host "  ok: added github.com ed25519 key to $knownHosts" -ForegroundColor Green
    } else {
        Write-Host "  warn: could not scan github.com host key; add it manually later" -ForegroundColor Yellow
    }
} else {
    Write-Host "  ok: github.com already in $knownHosts" -ForegroundColor DarkGray
}

# 9. Run dotfiles plan, confirm, then apply
$launcher = Join-Path $dotfilesDir 'bin\dotfiles.ps1'
Write-Step "Running dotfiles plan"
$ErrorActionPreference = 'Continue'
& pwsh -NoProfile -File $launcher plan
$planCode = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($planCode -eq 2) {
    throw "dotfiles plan was refused (exit 2). Review output above."
}

$go = Read-Host "`nProceed with dotfiles apply? (accept any UAC prompts that appear) [Y/n]"
if ($go -eq '' -or $go -match '^[Yy]') {
    Write-Step "Running dotfiles apply"
    $ErrorActionPreference = 'Continue'
    & pwsh -NoProfile -File $launcher apply
    $applyCode = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    Write-Host "`ndotfiles apply finished with exit code $applyCode" -ForegroundColor $(if ($applyCode -eq 0) { 'Green' } else { 'Yellow' })
}

# 10. Optional: install & configure Windows OpenSSH Server (for `ssh pc` / `herdr machine add pc`)
Write-Step "Configuring Windows OpenSSH Server (sshd)"
$pubKeyPath = Join-Path $env:USERPROFILE '.ssh\personal_github.pub'
$sshdSvc = Get-Service sshd -ErrorAction SilentlyContinue
$sshReady = ($sshdSvc -and $sshdSvc.Status -eq 'Running' -and (Test-Path 'C:\ProgramData\ssh\administrators_authorized_keys'))
if ($sshReady) {
    Write-Host "  ok: OpenSSH Server (sshd) is already running and authorized keys exist" -ForegroundColor DarkGray
} else {
    $ansSsh = Read-Host "Install & enable OpenSSH Server (for remote SSH / Herdr) via a one-time UAC prompt? [Y/n]"
    if ($ansSsh -eq '' -or $ansSsh -match '^[Yy]') {
        $tmpScript = Join-Path $env:TEMP "bootstrap-openssh-$PID.ps1"
        $elevatedBody = @"
`$ErrorActionPreference = 'Stop'
`$cap = Get-WindowsCapability -Online | Where-Object Name -like 'OpenSSH.Server*' | Select-Object -First 1
if (`$cap -and `$cap.State -ne 'Installed') {
    Add-WindowsCapability -Online -Name `$cap.Name | Out-Null
}
Set-Service -Name sshd -StartupType Automatic
Start-Service -Name sshd
`$rule = Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue
if (-not `$rule) {
    New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server (sshd)' -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 | Out-Null
} else {
    Enable-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' | Out-Null
}
if (Test-Path -LiteralPath '$pubKeyPath') {
    `$sshData = 'C:\ProgramData\ssh'
    New-Item -ItemType Directory -Force -Path `$sshData | Out-Null
    `$authFile = Join-Path `$sshData 'administrators_authorized_keys'
    `$pubKey = (Get-Content -Raw -LiteralPath '$pubKeyPath').Trim()
    `$existing = if (Test-Path -LiteralPath `$authFile) { Get-Content -Raw -LiteralPath `$authFile } else { '' }
    if (`$existing -notmatch [regex]::Escape(`$pubKey)) {
        Add-Content -Path `$authFile -Value `$pubKey -Encoding ascii
    }
    & icacls.exe `$authFile /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null
}
`$shell = if (Test-Path 'C:\Program Files\PowerShell\7\pwsh.exe') {
    'C:\Program Files\PowerShell\7\pwsh.exe'
} else {
    'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
}
New-Item -Path 'HKLM:\SOFTWARE\OpenSSH' -Force | Out-Null
New-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell -Value `$shell -PropertyType String -Force | Out-Null
Restart-Service -Name sshd
"@
        try {
            [IO.File]::WriteAllText($tmpScript, $elevatedBody, [Text.UTF8Encoding]::new($false))
            Start-Process powershell -Verb RunAs -Wait -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $tmpScript)
            $sshdNow = Get-Service sshd -ErrorAction SilentlyContinue
            if ($sshdNow -and $sshdNow.Status -eq 'Running') {
                Write-Host "  ok: OpenSSH Server (sshd) is installed and running" -ForegroundColor Green
            } else {
                Write-Host "  warn: OpenSSH Server did not start cleanly; check 'Get-Service sshd'" -ForegroundColor Yellow
            }
        } finally {
            Remove-Item -LiteralPath $tmpScript -Force -ErrorAction SilentlyContinue
        }
    }
}

Write-Step "Final manual steps"
Write-Host "  1. Open 1Password, sign in, and enable: Settings -> Developer -> Use the SSH agent"
Write-Host "  2. Close and reopen Windows Terminal so it picks up JetBrainsMono NF and PowerShell 7"
Write-Host "  3. Verify live checks: pwsh -NoProfile -File ~/code/dotfiles/bin/dotfiles.ps1 check --live"
Write-Host "  4. From your Mac (same network): herdr machine add pc --label pc"
