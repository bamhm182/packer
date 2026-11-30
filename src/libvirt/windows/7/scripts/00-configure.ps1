# configure.ps1 - Windows 7 configuration script
# Install VirtIO drivers, enable RDP and configure basic settings
# Windows 7 ships PowerShell 2.0: no *-NetFirewallRule, *-LocalGroupMember,
# Invoke-WebRequest or ScheduledTasks cmdlets

$ErrorActionPreference = "Stop"

# Run a native command through cmd so its stderr cannot become a terminating
# PowerShell error under PowerShell 2.0
function Invoke-Native($command) {
    cmd /c "$command 2>&1" | Write-Host
}

# ============================================================================
# Install VirtIO Drivers and QEMU Guest Agent
# ============================================================================

Write-Host "Installing VirtIO drivers and QEMU Guest Agent..."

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

    # Windows 7 takes a restore point before staging each driver package; over
    # WinRM that fails (0xFF, "extended attributes are inconsistent") or hangs
    Write-Host "Disabling System Restore..."
    Disable-ComputerRestore -Drive "C:\"

    # Trust the driver publisher so pnputil installs without a confirmation dialog
    $catalog = Get-ChildItem -Path (Join-Path $virtioDrive "vioscsi\w7\amd64") -Filter "*.cat" | Select-Object -First 1
    $cert = (Get-AuthenticodeSignature $catalog.FullName).SignerCertificate
    $store = New-Object System.Security.Cryptography.X509Certificates.X509Store("TrustedPublisher", "LocalMachine")
    $store.Open("ReadWrite")
    $store.Add($cert)
    $store.Close()
    Write-Host "Trusted driver publisher: $($cert.Subject)"

    # vioscsi binds to the virtio-scsi controller attached for the build, which
    # makes it boot-start; the rest are staged for devices consumers attach.
    # qemupciserial is left out: its catalog is SHA-256 signed only, which
    # Windows 7 cannot verify without updates
    $drivers = @("vioscsi", "viostor", "NetKVM", "Balloon", "vioserial", "viorng", "vioinput", "pvpanic", "qxl")
    foreach ($driver in $drivers) {
        $driverPath = Join-Path $virtioDrive "$driver\w7\amd64"
        if (Test-Path $driverPath) {
            foreach ($inf in Get-ChildItem -Path $driverPath -Filter "*.inf") {
                Write-Host "Installing driver: $($inf.Name)"
                Invoke-Native "pnputil -i -a `"$($inf.FullName)`""
            }
        } else {
            Write-Host "WARNING: Driver not found at: $driverPath"
        }
    }

    # Install QEMU Guest Agent
    $guestAgentPath = Join-Path $virtioDrive "guest-agent\qemu-ga-x86_64.msi"
    Write-Host "Installing QEMU Guest Agent from: $guestAgentPath"
    Start-Process msiexec.exe -ArgumentList "/i `"$guestAgentPath`" /qn /norestart" -Wait -NoNewWindow
    Set-Service -Name "QEMU-GA" -StartupType Automatic -ErrorAction Continue
    Write-Host "QEMU Guest Agent installed successfully."

    # virtio-win has no VirtIO-FS driver for Windows 7, so no host directory can be shared into the guest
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
Invoke-Native 'netsh advfirewall firewall set rule group="Remote Desktop" new enable=Yes'

# Allow connections from computers running any version of Remote Desktop
Set-ItemProperty -Path 'HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -Name "UserAuthentication" -Value 0

# Add all authenticated users to Remote Desktop Users group
Invoke-Native 'net localgroup "Remote Desktop Users" "NT AUTHORITY\Authenticated Users" /add'

Write-Host "Remote Desktop has been enabled for all users."

# ============================================================================
# Configure System Settings
# ============================================================================

# Disable Windows Update: the image is deliberately left at SP1 RTM
Write-Host "Disabling Windows Update..."
$WUPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
if (!(Test-Path $WUPath)) {
    New-Item -Path $WUPath -Force | Out-Null
}
Set-ItemProperty -Path $WUPath -Name "NoAutoUpdate" -Value 1 -Type DWord

# Disable hibernation to save disk space
Write-Host "Disabling hibernation..."
Invoke-Native "powercfg /h off"

# Set power plan to High Performance
Write-Host "Setting power plan to High Performance..."
Invoke-Native "powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c"

Write-Host "Configuration complete."

# Packer's PowerShell 2.0 wrapper exits with $LastExitCode, which pnputil
# leaves non-zero when a staged driver matches no present device
exit 0
