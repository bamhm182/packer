# configure.ps1 - Windows configuration script
# Enable RDP and configure basic settings

$ErrorActionPreference = "Stop"

# ============================================================================
# Install QEMU Guest Agent
# ============================================================================

Write-Host "Installing QEMU Guest Agent and VirtIO-FS..."

# Find the VirtIO CD-ROM drive (contains virtio drivers and guest agent)
$virtioDrive = $null
foreach ($drive in [System.IO.DriveInfo]::GetDrives()) {
    if ($drive.DriveType -eq 'CDRom' -and $drive.IsReady) {
        $testPath = Join-Path $drive.Name "guest-agent\qemu-ga-x86_64.msi"
        if (Test-Path $testPath) {
            $virtioDrive = $drive.Name
            break
        }
    }
}

if ($virtioDrive) {
    Write-Host "Found VirtIO CD-ROM at: $virtioDrive"

    # Install QEMU Guest Agent
    $guestAgentPath = Join-Path $virtioDrive "guest-agent\qemu-ga-x86_64.msi"
    if (Test-Path $guestAgentPath) {
        Write-Host "Installing QEMU Guest Agent from: $guestAgentPath"
        Start-Process msiexec.exe -ArgumentList "/i `"$guestAgentPath`" /qn /norestart" -Wait -NoNewWindow
        Write-Host "QEMU Guest Agent installed successfully."

        # Ensure the QEMU Guest Agent service is enabled and running
        $service = Get-Service -Name "QEMU-GA" -ErrorAction Continue
        if ($service) {
            Set-Service -Name "QEMU-GA" -StartupType Automatic
            Start-Service -Name "QEMU-GA" -ErrorAction Continue
            Write-Host "QEMU Guest Agent service started and set to automatic."
        }
    }

    # Install VirtIO-FS driver
    $viofsDriverPath = Join-Path $virtioDrive "viofs\2k25\amd64"
    if (Test-Path $viofsDriverPath) {
        Write-Host "Installing VirtIO-FS driver from: $viofsDriverPath"
        $infFiles = Get-ChildItem -Path $viofsDriverPath -Filter "*.inf"
        foreach ($inf in $infFiles) {
            Write-Host "Installing driver: $($inf.Name)"
            pnputil /add-driver $inf.FullName /install
        }
        Write-Host "VirtIO-FS driver installed successfully."
    } else {
        Write-Host "WARNING: VirtIO-FS driver not found at: $viofsDriverPath"
    }
} else {
    Write-Host "WARNING: VirtIO CD-ROM not found. Skipping installations."
}

# Server Core (the headless variant) has no desktop, so it gets no RDP and no Server Manager
$serverCore = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').InstallationType -eq 'Server Core'

# ============================================================================
# Enable Remote Desktop
# ============================================================================

if ($serverCore) {
    Write-Host "Server Core: skipping Remote Desktop."
} else {
    Write-Host "Enabling Remote Desktop..."

    # Enable Remote Desktop
    Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name "fDenyTSConnections" -Value 0

    # Allow RDP through Windows Firewall
    Enable-NetFirewallRule -DisplayGroup "Remote Desktop"

    # Allow connections from computers running any version of Remote Desktop
    Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -Name "UserAuthentication" -Value 0

    # Add all authenticated users to Remote Desktop Users group
    Add-LocalGroupMember -Group "Remote Desktop Users" -Member "NT AUTHORITY\Authenticated Users" -ErrorAction Continue

    Write-Host "Remote Desktop has been enabled for all users."
}

# ============================================================================
# Configure System Settings
# ============================================================================

# Disable Windows Update auto-restart
Write-Host "Configuring Windows Update settings..."
$WUPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
if (!(Test-Path $WUPath)) {
    New-Item -Path $WUPath -Force | Out-Null
}
Set-ItemProperty -Path $WUPath -Name "NoAutoRebootWithLoggedOnUsers" -Value 1 -Type DWord

# Disable hibernation to save disk space
Write-Host "Disabling hibernation..."
powercfg /h off

# Stop Server Manager opening at every logon
if (-not $serverCore) {
    Write-Host "Disabling Server Manager at logon..."
    Disable-ScheduledTask -TaskPath "\Microsoft\Windows\Server Manager\" -TaskName "ServerManager" | Out-Null
}

# Set power plan to High Performance
Write-Host "Setting power plan to High Performance..."
powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c

# Set PowerShell as default SSH shell
# WARNING: Do not do this as it breaks remote-exec provisioner. https://github.com/opentofu/opentofu/issues/3745
#Write-Host "Setting PowerShell as default SSH shell..."
#New-ItemProperty -Path 'HKLM:\SOFTWARE\OpenSSH' -Name DefaultShell -Value 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -PropertyType String -Force

Write-Host "Configuration complete."
