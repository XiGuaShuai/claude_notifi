[Console]::InputEncoding = [System.Text.Encoding]::UTF8
$raw = [Console]::In.ReadToEnd()
$json = $raw | ConvertFrom-Json

$cwd = if ($json.cwd) { Split-Path $json.cwd -Leaf } else { 'unknown' }
$msg = if ($json.last_assistant_message) {
    $json.last_assistant_message.Substring(0, [Math]::Min(100, $json.last_assistant_message.Length))
} else { 'Task completed' }

if ($json.cwd -like '*agentFuke*') {
    $title = "Agent [$cwd]"
    $iconChar = 'A'
    $iconColor = '#1E88E5'
} else {
    $title = "Claude Code [$cwd]"
    $iconChar = 'C'
    $iconColor = '#6C63FF'
}

$tempBase = [System.IO.Path]::GetTempPath()
$queueDir = Join-Path $tempBase 'claude-notify-queue'
if (-not (Test-Path $queueDir)) { New-Item -ItemType Directory -Path $queueDir -Force | Out-Null }

$msgFile = Join-Path $queueDir ("$(Get-Date -Format 'HHmmss-fff')-$(Get-Random -Maximum 9999).json")
@{ title = $title; message = $msg; iconChar = $iconChar; iconColor = $iconColor } |
    ConvertTo-Json -Compress | Out-File $msgFile -Encoding UTF8

$pidFile = Join-Path $tempBase 'claude-notify-daemon.pid'
$daemonRunning = $false
if (Test-Path $pidFile) {
    $daemonPid = Get-Content $pidFile -Raw -ErrorAction SilentlyContinue
    if ($daemonPid) {
        $daemonPid = $daemonPid.Trim()
        $proc = Get-Process -Id $daemonPid -ErrorAction SilentlyContinue
        if ($proc -and $proc.ProcessName -like '*powershell*') { $daemonRunning = $true }
    }
}

if (-not $daemonRunning) {
    $daemonScript = Join-Path $PSScriptRoot 'notify-daemon.ps1'
    Start-Process powershell -ArgumentList "-NoProfile -STA -WindowStyle Hidden -File `"$daemonScript`"" -WindowStyle Hidden
}
