# configure.ps1 - Windows configuration script
# Enable RDP and configure basic settings

$ErrorActionPreference = "Stop"

# ============================================================================
# Install QEMU Guest Agent
# ============================================================================

Write-Host "Installing QEMU Guest Agent and VirtIO drivers..."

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

    # Install VirtIO drivers. Windows 11 stages these from autounattend.xml; the 8.1
    # answer file leaves them out, so they go in here. No VirtIO-FS: virtio-win
    # 0.1.173 predates it, and later releases ship only test-signed w8.1 drivers.
    # vioscsi binds to the virtio-scsi controller attached for the build, which
    # makes it boot-start; without it a virtio-scsi root disk fails with
    # INACCESSIBLE_BOOT_DEVICE. The rest are staged for devices consumers attach.
    $publishers = New-Object System.Security.Cryptography.X509Certificates.X509Store("TrustedPublisher", "LocalMachine")
    $publishers.Open("ReadWrite")
    foreach ($driver in @("vioscsi", "viostor", "NetKVM", "Balloon", "qxldod", "vioserial", "viorng", "vioinput")) {
        $driverPath = Join-Path $virtioDrive "$driver\w8.1\amd64"
        if (Test-Path $driverPath) {
            # pnputil cannot answer the "trust this publisher?" prompt, so trust the signer up front
            foreach ($cat in Get-ChildItem -Path $driverPath -Filter "*.cat") {
                $publishers.Add((Get-AuthenticodeSignature -FilePath $cat.FullName).SignerCertificate)
            }
            $infFiles = Get-ChildItem -Path $driverPath -Filter "*.inf"
            foreach ($inf in $infFiles) {
                Write-Host "Installing driver: $driver\$($inf.Name)"
                # Windows 8.1 pnputil predates the /add-driver syntax
                pnputil -i -a $inf.FullName
            }
        } else {
            Write-Host "WARNING: $driver driver not found at: $driverPath"
        }
    }
    $publishers.Close()
} else {
    Write-Host "WARNING: VirtIO CD-ROM not found. Skipping installations."
}

# ============================================================================
# Enable Remote Desktop
# ============================================================================

Write-Host "Enabling Remote Desktop..."

# Enable Remote Desktop
Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name "fDenyTSConnections" -Value 0

# Allow RDP through Windows Firewall
Enable-NetFirewallRule -DisplayGroup "Remote Desktop"

# Allow connections from computers running any version of Remote Desktop
Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -Name "UserAuthentication" -Value 0

# Add all authenticated users to Remote Desktop Users group
# (PowerShell 4 has no Add-LocalGroupMember)
net localgroup "Remote Desktop Users" "NT AUTHORITY\Authenticated Users" /add

Write-Host "Remote Desktop has been enabled for all users."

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

# Set power plan to High Performance
Write-Host "Setting power plan to High Performance..."
powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c

Write-Host "Configuration complete."
