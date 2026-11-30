# install-cloudbase-init.ps1 - Install and configure Cloudbase-init
# Cloudbase-init is the Windows equivalent of cloud-init

$ErrorActionPreference = "Stop"

Write-Host "Installing Cloudbase-init..."

# Download Cloudbase-init
$cloudbaseUrl = "https://cloudbase.it/downloads/CloudbaseInitSetup_Stable_x64.msi"
$installerPath = "C:\Windows\Temp\CloudbaseInitSetup.msi"

Write-Host "Downloading Cloudbase-init from: $cloudbaseUrl"
# Windows PowerShell's progress bar slows large downloads to a crawl, and
# Invoke-WebRequest never times out on its own, so a stalled transfer hangs the build
$ProgressPreference = "SilentlyContinue"
for ($attempt = 1; ; $attempt++) {
    try {
        Invoke-WebRequest -Uri $cloudbaseUrl -OutFile $installerPath -UseBasicParsing -TimeoutSec 300
        break
    } catch {
        if ($attempt -ge 3) { throw }
        Write-Host "Download attempt $attempt failed: $($_.Exception.Message); retrying..."
        Start-Sleep -Seconds 15
    }
}

# Install Cloudbase-init
Write-Host "Installing Cloudbase-init..."
$installArgs = @(
    "/i"
    "`"$installerPath`""
    "/qn"
    "/norestart"
    "RUN_SERVICE_AS_LOCAL_SYSTEM=1"
)

$msiexec = Start-Process msiexec.exe -ArgumentList $installArgs -Wait -NoNewWindow -PassThru
if ($msiexec.ExitCode -ne 0) {
    throw "Cloudbase-init installation failed (msiexec exit code $($msiexec.ExitCode))"
}

Write-Host "Cloudbase-init installed successfully."

# Configure Cloudbase-init
Write-Host "Configuring Cloudbase-init..."

$cloudbaseConfPath = "C:\Program Files\Cloudbase Solutions\Cloudbase-Init\conf\cloudbase-init.conf"

# Create configuration that works with NoCloud datasource
$config = @"
[DEFAULT]
username=Administrator
groups=Administrators
inject_user_password=true
config_drive_raw_hhd=true
config_drive_cdrom=true
config_drive_vfat=true
config_drive_types=vfat,iso
bsdtar_path=C:\Program Files\Cloudbase Solutions\Cloudbase-Init\bin\bsdtar.exe
mtools_path=C:\Program Files\Cloudbase Solutions\Cloudbase-Init\bin\
verbose=true
debug=true
logdir=C:\Program Files\Cloudbase Solutions\Cloudbase-Init\log\
logfile=cloudbase-init.log
default_log_levels=comtypes=INFO,suds=INFO,iso8601=WARN,requests=WARN
logging_serial_port_settings=
mtu_use_dhcp_config=true
ntp_use_dhcp_config=true
local_scripts_path=C:\Program Files\Cloudbase Solutions\Cloudbase-Init\LocalScripts\
metadata_services=cloudbaseinit.metadata.services.nocloudservice.NoCloudConfigDriveService
plugins=cloudbaseinit.plugins.common.mtu.MTUPlugin,
        cloudbaseinit.plugins.common.sethostname.SetHostNamePlugin,
        cloudbaseinit.plugins.windows.createuser.CreateUserPlugin,
        cloudbaseinit.plugins.windows.extendvolumes.ExtendVolumesPlugin,
        cloudbaseinit.plugins.common.userdata.UserDataPlugin,
        cloudbaseinit.plugins.common.localscripts.LocalScriptsPlugin
allow_reboot=false
stop_service_on_exit=false
check_latest_version=false
"@

Set-Content -Path $cloudbaseConfPath -Value $config -Force

Write-Host "Cloudbase-init configuration updated."

# Create unattend XML for cloudbase-init sysprep integration
$unattendPath = "C:\Program Files\Cloudbase Solutions\Cloudbase-Init\conf\Unattend.xml"

$unattendXml = @"
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
    <settings pass="specialize">
        <component name="Microsoft-Windows-Deployment" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
            <RunSynchronous>
                <RunSynchronousCommand wcm:action="add">
                    <Order>1</Order>
                    <Path>powershell.exe -ExecutionPolicy Bypass -File "C:\Program Files\Cloudbase Solutions\Cloudbase-Init\Python\Scripts\cloudbase-init.exe" --config-file "C:\Program Files\Cloudbase Solutions\Cloudbase-Init\conf\cloudbase-init.conf"</Path>
                    <Description>Run Cloudbase-Init</Description>
                </RunSynchronousCommand>
            </RunSynchronous>
        </component>
    </settings>
</unattend>
"@

Set-Content -Path $unattendPath -Value $unattendXml -Force

Write-Host "Cloudbase-init unattend.xml created."

# Clean up installer
Remove-Item -Path $installerPath -Force -ErrorAction SilentlyContinue

Write-Host "Cloudbase-init installation complete."
