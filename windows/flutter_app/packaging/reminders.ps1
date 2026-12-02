param(
  [ValidateSet('Schedule','Deliver','Remove')][string]$Mode = 'Schedule',
  [string]$DataDirectory = (Join-Path $env:LOCALAPPDATA 'Planora\Data')
)
$ErrorActionPreference = 'Stop'
$data = [IO.Path]::GetFullPath($DataDirectory)
if ($data.Contains('"')) { throw 'Invalid reminder workspace.' }
$user = [Security.Principal.WindowsIdentity]::GetCurrent()
$default = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'Planora\Data'))
$suffix = ''
if ($data -ne $default) {
  $sha = [Security.Cryptography.SHA256]::Create()
  try { $suffix = '-' + ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($data))).Replace('-','').Substring(0,12)) }
  finally { $sha.Dispose() }
}
$name = 'Planora.Reminders.' + $user.User.Value + $suffix
$mutex = New-Object Threading.Mutex($false, ('Local\' + $name))
try {
  try { $locked = $mutex.WaitOne(10000) } catch [Threading.AbandonedMutexException] { $locked = $true }
  if (!$locked) { throw 'Reminder schedule is busy.' }
  $existing = Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
  $queue = Join-Path $data 'reminder-queue.json'
  if ($Mode -eq 'Remove' -or !(Test-Path -LiteralPath $queue)) {
    if ($existing) { Unregister-ScheduledTask -TaskName $name -Confirm:$false }
    return
  }
  $payload = Get-Content -LiteralPath $queue -Raw -Encoding UTF8 | ConvertFrom-Json
  $now = [DateTimeOffset]::UtcNow
  $historyFile = Join-Path $data 'reminder-history.json'
  $delivered = @{}
  if (Test-Path -LiteralPath $historyFile) {
    foreach ($item in @(Get-Content -LiteralPath $historyFile -Raw | ConvertFrom-Json)) {
      if ($item -and [DateTimeOffset]::Parse($item.at) -ge $now.AddDays(-7)) { $delivered[$item.id] = $item }
    }
  }
  $pending = @(
    foreach ($entry in $payload.reminders) {
      $at = [DateTimeOffset]::Parse($entry.at, [Globalization.CultureInfo]::InvariantCulture)
      if (!$delivered.ContainsKey($entry.id) -and $at -ge $now.AddHours(-24)) {
        @{at=$at; id=$entry.id; title=$entry.title}
      }
    }
  )
  if ($Mode -eq 'Deliver') {
    $due = @($pending | Where-Object { $_.at -le $now.AddSeconds(2) })
    if ($due.Count) {
      [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
      [void][Windows.UI.Notifications.ToastNotification, Windows.UI.Notifications, ContentType = WindowsRuntime]
      [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
      $zh = ($payload.language -eq 'zh') -or ($payload.language -eq 'system' -and $PSUICulture -like 'zh*')
      $heading = if ($zh) { -join [char[]](0x4efb,0x52a1,0x63d0,0x9192) } else { 'Task reminder' }
      $body = (@($due | Select-Object -First 4 | ForEach-Object { $_.title }) -join ' / ')
      if ($due.Count -gt 4) { $body += ' (+' + ($due.Count - 4) + ')' }
      $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
      $xml.LoadXml('<toast><visual><binding template="ToastGeneric"><text></text><text></text></binding></visual></toast>')
      $nodes = $xml.GetElementsByTagName('text')
      [void]$nodes.Item(0).AppendChild($xml.CreateTextNode($heading))
      [void]$nodes.Item(1).AppendChild($xml.CreateTextNode($body))
      $toast = [Windows.UI.Notifications.ToastNotification]::new($xml)
      [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('Planora.Desktop').Show($toast)
      foreach ($item in $due) { $delivered[$item.id] = @{id=$item.id; at=$item.at.ToString('o')} }
      ConvertTo-Json -InputObject @($delivered.Values) -Compress |
        Set-Content -LiteralPath $historyFile -Encoding UTF8
      $pending = @($pending | Where-Object { !$delivered.ContainsKey($_.id) })
    }
  }
  $next = $pending | Sort-Object -Property { $_.at } | Select-Object -First 1
  if (!$next) {
    if ($existing) { Unregister-ScheduledTask -TaskName $name -Confirm:$false }
    return
  }
  $runAt = $next.at.LocalDateTime
  if ($runAt -lt (Get-Date).AddSeconds(10)) { $runAt = (Get-Date).AddSeconds(10) }
  $binary = Join-Path $PSHOME 'powershell.exe'
  $arguments = '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "' +
    $PSCommandPath + '" -Mode Deliver -DataDirectory "' + $data + '"'
  $action = New-ScheduledTaskAction -Execute $binary -Argument $arguments
  $trigger = New-ScheduledTaskTrigger -Once -At $runAt
  $principal = New-ScheduledTaskPrincipal -UserId $user.Name -LogonType Interactive
  $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
  Register-ScheduledTask -TaskName $name -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
} finally {
  if ($locked) { $mutex.ReleaseMutex() }
  $mutex.Dispose()
}
