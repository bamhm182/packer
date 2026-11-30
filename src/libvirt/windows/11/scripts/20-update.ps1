# update.ps1 - Install Windows Updates (one pass)
$ErrorActionPreference = "Stop"

$pass = if (Test-Path C:\Windows\Temp\wu-pass.txt) {
    [int](Get-Content C:\Windows\Temp\wu-pass.txt) + 1
} else { 1 }
Set-Content -Path C:\Windows\Temp\wu-pass.txt -Value $pass

Write-Host "=== Windows Update Pass $pass ==="

# Install PSWindowsUpdate module (idempotent)
if (-not (Get-Module -ListAvailable -Name PSWindowsUpdate)) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force | Out-Null
    Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
    Install-Module -Name PSWindowsUpdate -Force
}
Import-Module PSWindowsUpdate

# Use Invoke-WUJob to run updates as SYSTEM (avoids SSH UAC issues)
Write-Host "Scheduling Windows Update installation..."
Invoke-WUJob -RunNow -Script {
    Import-Module PSWindowsUpdate
    Install-WindowsUpdate -AcceptAll -IgnoreReboot -Confirm:$false | Out-File C:\Windows\Temp\wu-log.txt
} -Confirm:$false

# Wait for the scheduled task to finish
Write-Host "Waiting for updates to install..."
do {
    Start-Sleep -Seconds 30
    $task = Get-ScheduledTask -TaskName "PSWindowsUpdate" -ErrorAction SilentlyContinue
    if ($task) { Write-Host "  Task state: $($task.State)" }
} while ($task -and $task.State -eq "Running")

# Show results
if (Test-Path C:\Windows\Temp\wu-log.txt) {
    Get-Content C:\Windows\Temp\wu-log.txt
    Remove-Item C:\Windows\Temp\wu-log.txt -Force
}

# Cancel any pending shutdown/restart scheduled by Windows Update
# so that Packer's windows-restart provisioner can do a clean reboot
Start-Process -FilePath "shutdown.exe" -ArgumentList "/a" -NoNewWindow -Wait -ErrorAction SilentlyContinue

Write-Host "Windows Update pass $pass complete."
