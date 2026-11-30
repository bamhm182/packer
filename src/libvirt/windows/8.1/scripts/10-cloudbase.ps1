# install-cloudbase-init.ps1 - Install and configure Cloudbase-init
# Cloudbase-init is the Windows equivalent of cloud-init

$ErrorActionPreference = "Stop"

Write-Host "Installing Cloudbase-init..."

# Pinned: 1.1.6 is the last release whose bundled Python (3.11) runs on
# Windows 8.1; 1.1.7+ bundle Python 3.13, which needs Windows 10
$cloudbaseUrl = "https://github.com/cloudbase/cloudbase-init/releases/download/1.1.6/CloudbaseInitSetup_1_1_6_x64.msi"
$installerPath = "C:\Windows\Temp\CloudbaseInitSetup.msi"

# PowerShell 4 defaults to SSL3/TLS 1.0
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# The bundled Python needs the Universal C Runtime (KB2999226), which RTM
# media lacks and Windows Update does not offer. wusa refuses to run from an
# SSH logon, so the update is unpacked and added with DISM.
if (-not (Test-Path "C:\Windows\System32\ucrtbase.dll")) {
    Write-Host "Installing the Universal C Runtime (KB2999226)..."
    $ucrtUrl = "https://download.microsoft.com/download/D/1/3/D13E3150-3BB2-4B22-9D8A-47EE2D609FFF/Windows8.1-KB2999226-x64.msu"
    $ucrtDir = "C:\Windows\Temp\KB2999226"
    New-Item -ItemType Directory -Path $ucrtDir -Force | Out-Null
    Invoke-WebRequest -Uri $ucrtUrl -OutFile "$ucrtDir\KB2999226.msu" -UseBasicParsing
    expand.exe -F:* "$ucrtDir\KB2999226.msu" $ucrtDir | Out-Null
    $cab = Get-ChildItem -Path $ucrtDir -Filter "Windows8.1-KB2999226*.cab" | Select-Object -First 1
    dism.exe /Online /Add-Package /PackagePath:$($cab.FullName) /Quiet /NoRestart
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 3010) {
        throw "KB2999226 installation failed (DISM exit code $LASTEXITCODE)"
    }
    Remove-Item -Path $ucrtDir -Recurse -Force
}

Write-Host "Downloading Cloudbase-init from: $cloudbaseUrl"
# Retried: a transient DNS or network failure here would otherwise fail the build
for ($i = 1; $i -le 5; $i++) {
    try {
        Invoke-WebRequest -Uri $cloudbaseUrl -OutFile $installerPath -UseBasicParsing
        break
    } catch {
        if ($i -eq 5) { throw }
        Write-Host "Download failed ($_), retrying in 30 seconds..."
        Start-Sleep -Seconds 30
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
