# bootstrap-ssh.ps1 - Install OpenSSH Server so Packer can connect
# Windows 8.1 has no OpenSSH capability, so Win32-OpenSSH is fetched from GitHub.
# Run from FirstLogonCommands (floppy A:); everything else belongs in scripts/.

$ErrorActionPreference = "Stop"

# PowerShell 4 defaults to SSL3/TLS 1.0, which GitHub rejects
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$opensshUrl = "https://github.com/PowerShell/Win32-OpenSSH/releases/download/v9.5.0.0p1-Beta/OpenSSH-Win64.zip"
$zipPath = "C:\Windows\Temp\OpenSSH-Win64.zip"

# The network may take a moment to come up after first logon
for ($i = 1; $i -le 30; $i++) {
    try {
        (New-Object System.Net.WebClient).DownloadFile($opensshUrl, $zipPath)
        break
    } catch {
        if ($i -eq 30) { throw }
        Start-Sleep -Seconds 10
    }
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $env:ProgramFiles)
Remove-Item -Path $zipPath -Force

& "$env:ProgramFiles\OpenSSH-Win64\install-sshd.ps1"
Set-Service -Name sshd -StartupType Automatic
Start-Service sshd

New-NetFirewallRule -Name 'SSH' -DisplayName 'SSH' -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22

# Allow Administrator SSH with password auth
$sshd = Get-Content 'C:\ProgramData\ssh\sshd_config'
$sshd = $sshd -replace '^(Match Group administrators)', '# $1' -replace '^(\s+AuthorizedKeysFile __PROGRAMDATA__)', '# $1'
Set-Content 'C:\ProgramData\ssh\sshd_config' $sshd
Restart-Service sshd
