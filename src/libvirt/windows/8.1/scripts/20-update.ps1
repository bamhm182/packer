# update.ps1 - Install Windows Updates (one pass)
# Windows 8.1 ships PowerShell 4, which has no PowerShellGet to install PSWindowsUpdate,
# so this drives the Windows Update Agent COM API directly. The API refuses to install
# from an SSH (network) logon, so the work runs as SYSTEM from a scheduled task.
$ErrorActionPreference = "Stop"

$pass = if (Test-Path C:\Windows\Temp\wu-pass.txt) {
    [int](Get-Content C:\Windows\Temp\wu-pass.txt) + 1
} else { 1 }
Set-Content -Path C:\Windows\Temp\wu-pass.txt -Value $pass

Write-Host "=== Windows Update Pass $pass ==="

$jobScript = @'
$log = "C:\Windows\Temp\wu-log.txt"
try {
    $session = New-Object -ComObject Microsoft.Update.Session
    "Searching for updates..." | Out-File $log
    $result = $session.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
    "Found $($result.Updates.Count) update(s)" | Out-File $log -Append

    if ($result.Updates.Count -gt 0) {
        $updates = New-Object -ComObject Microsoft.Update.UpdateColl
        foreach ($update in $result.Updates) {
            if (-not $update.EulaAccepted) { $update.AcceptEula() }
            "  $($update.Title)" | Out-File $log -Append
            [void]$updates.Add($update)
        }

        $downloader = $session.CreateUpdateDownloader()
        $downloader.Updates = $updates
        [void]$downloader.Download()

        $installer = $session.CreateUpdateInstaller()
        $installer.Updates = $updates
        $install = $installer.Install()
        "Result code: $($install.ResultCode), reboot required: $($install.RebootRequired)" | Out-File $log -Append
    }
} catch {
    "ERROR: $_" | Out-File $log -Append
}
'@
Set-Content -Path C:\Windows\Temp\wu-job.ps1 -Value $jobScript

Write-Host "Scheduling Windows Update installation..."
$action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -File C:\Windows\Temp\wu-job.ps1"
Register-ScheduledTask -TaskName "WindowsUpdatePass" -Action $action -User "SYSTEM" -RunLevel Highest -Force | Out-Null
Start-ScheduledTask -TaskName "WindowsUpdatePass"

# Wait for the scheduled task to finish
Write-Host "Waiting for updates to install..."
do {
    Start-Sleep -Seconds 30
    $task = Get-ScheduledTask -TaskName "WindowsUpdatePass" -ErrorAction SilentlyContinue
    if ($task) { Write-Host "  Task state: $($task.State)" }
} while ($task -and $task.State -eq "Running")

Unregister-ScheduledTask -TaskName "WindowsUpdatePass" -Confirm:$false
Remove-Item C:\Windows\Temp\wu-job.ps1 -Force

# Show results
if (Test-Path C:\Windows\Temp\wu-log.txt) {
    Get-Content C:\Windows\Temp\wu-log.txt
    Remove-Item C:\Windows\Temp\wu-log.txt -Force
}

# Cancel any pending shutdown/restart scheduled by Windows Update
# so that Packer's windows-restart provisioner can do a clean reboot
Start-Process -FilePath "shutdown.exe" -ArgumentList "/a" -NoNewWindow -Wait -ErrorAction SilentlyContinue

Write-Host "Windows Update pass $pass complete."
