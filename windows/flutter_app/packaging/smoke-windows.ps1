param(
  [Parameter(Mandatory=$true)][string]$Installer,
  [string]$Screenshots,
  [switch]$CaptureAssistant,
  [switch]$VerifyCustomCaption,
  [ValidateSet('dark','light')][string]$Theme = 'dark'
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing,UIAutomationClient,UIAutomationTypes
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class WindowProbe {
  [StructLayout(LayoutKind.Sequential)] public struct Bounds { public int L,T,R,B; }
  [StructLayout(LayoutKind.Sequential)] public struct Point { public int X,Y; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr w, out Bounds b);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr w, out Bounds b);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr w);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr w);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr w, int command);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr w, IntPtr after, int x, int y, int width, int height, uint flags);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr w);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr context);
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr w);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr w, ref Point p);
  [DllImport("user32.dll")] public static extern bool GetCursorPos(out Point p);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint x, uint y, uint data, UIntPtr extra);
}
'@ -PassThru | Out-Null
[void][WindowProbe]::SetProcessDpiAwarenessContext([IntPtr](-4))
$key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Planora.Flutter.Windows_is1"
if (Test-Path $key) { throw "Existing Flutter installation found; do not overwrite it in a smoke test." }
$root = Join-Path $env:TEMP ("Planora-Flutter-QA-" + [guid]::NewGuid().ToString("N"))
$install = Join-Path $root "installed"
$env:PLANORA_QA_DATA = Join-Path $root "data"
New-Item -ItemType Directory -Path $env:PLANORA_QA_DATA -Force | Out-Null
$now = Get-Date
$tasks = @(0,1,2 | ForEach-Object {
  $i=$_
  @{
    id=[guid]::NewGuid().ToString(); title=@('Physics revision','Mathematics practice','English presentation')[$i];
    subject=@('Physics','Mathematics','English')[$i]; typeRawValue='assignment';
    createdDate=$now.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ");
    deadlineDayIdentifier=$now.AddDays($i).ToString("yyyy-MM-dd");
    deadline=$now.AddDays($i).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ");
    hasDeadline=$true; isCompleted=$false; tracksProgress=$true; percentageProgress=@(.35,.2,0)[$i];
    detail='Synthetic task details'; remoteInstructions='Synthetic teacher instructions'; notes=''; importance=1
  }
})
@{version=9;exportedAt=$now.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ");tasks=$tasks;courses=@();units=@();topics=@();assessments=@()} |
  ConvertTo-Json -Depth 7 | Set-Content -Encoding UTF8 (Join-Path $env:PLANORA_QA_DATA "workspace.json")
@{name='Planora QA';language='system';theme=$Theme} | ConvertTo-Json -Compress |
  Set-Content -Encoding UTF8 (Join-Path $env:PLANORA_QA_DATA "preferences.json")
$history = @{
  conversations = @(@{
    id = [guid]::NewGuid().ToString()
    title = 'Physics revision'
    messages = @(
      @{role='user';content='What is the most important revision topic?'}
      @{role='assistant';content=('## Physics revision' + "`n`n" + (('Review the work-energy theorem and compare the graphs of kinetic and potential energy. ' * 6 + "`n`n") * 8))}
    )
  })
}
$history | ConvertTo-Json -Depth 6 | Set-Content -Encoding UTF8 (Join-Path $env:PLANORA_QA_DATA "history.json")
function Save-Screenshot([IntPtr]$Window, [string]$Name) {
  $bounds = New-Object WindowProbe+Bounds
  if (![WindowProbe]::GetWindowRect($Window,[ref]$bounds)) { throw "Window capture bounds unavailable." }
  $image = New-Object Drawing.Bitmap(($bounds.R-$bounds.L),($bounds.B-$bounds.T))
  $drawing = [Drawing.Graphics]::FromImage($image)
  try {
    $drawing.CopyFromScreen($bounds.L,$bounds.T,0,0,$image.Size)
    $image.Save((Join-Path $Screenshots $Name), [Drawing.Imaging.ImageFormat]::Png)
  } finally { $drawing.Dispose(); $image.Dispose() }
}
function Send-TestClick([IntPtr]$Window, [int]$X, [int]$Y) {
  if ([WindowProbe]::GetForegroundWindow() -ne $Window) { throw "The isolated test window is no longer active." }
  $scale = [WindowProbe]::GetDpiForWindow($Window) / 96.0
  $cursor = New-Object WindowProbe+Point
  [void][WindowProbe]::GetCursorPos([ref]$cursor)
  $point = New-Object WindowProbe+Point
  $point.X = [int]($X * $scale)
  $point.Y = [int]($Y * $scale)
  [void][WindowProbe]::ClientToScreen($Window, [ref]$point)
  [void][WindowProbe]::SetCursorPos($point.X, $point.Y)
  try {
    [WindowProbe]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
    [WindowProbe]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 160
  } finally { [void][WindowProbe]::SetCursorPos($cursor.X, $cursor.Y) }
}
function Send-TestDrag([IntPtr]$Window, [int]$X, [int]$Y, [int]$DX, [int]$DY) {
  if ([WindowProbe]::GetForegroundWindow() -ne $Window) { throw 'Test window is not active.' }
  [void][WindowProbe]::SetCursorPos($X, $Y)
  [WindowProbe]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
  try {
    foreach ($step in 1..8) {
      [void][WindowProbe]::SetCursorPos(($X + [int]($DX*$step/8)), ($Y + [int]($DY*$step/8)))
      Start-Sleep -Milliseconds 65
    }
  } finally { [WindowProbe]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero) }
  Start-Sleep -Milliseconds 200
}
$local = Join-Path $root "Planora-Setup.exe"
Copy-Item -LiteralPath $Installer -Destination $local
$run = $null
try {
  $setup = Start-Process $local -ArgumentList ('/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /DIR="'+$install+'"') -Wait -PassThru
  if ($setup.ExitCode -ne 0) { throw ("Installer failed: " + $setup.ExitCode) }
  $exe = Join-Path $install "planora.exe"
  if (!(Test-Path $exe) -or !(Test-Path $key)) { throw "Application or uninstall registration missing." }
  $run = Start-Process $exe -PassThru
  $window = [IntPtr]::Zero
  for($i=0;$i -lt 70;$i++) {
    Start-Sleep -Milliseconds 200
    $run.Refresh()
    if ($run.HasExited) { throw ("Application exited before showing a window: " + $run.ExitCode) }
    $window = $run.MainWindowHandle
    if ($window -ne [IntPtr]::Zero) { break }
  }
  if ($window -eq [IntPtr]::Zero) { throw "No native application window appeared." }
  $modules=@($run.Modules | ForEach-Object {$_.ModuleName.ToLowerInvariant()})
  if ($modules -notcontains 'flutter_windows.dll' -or
      $modules -notcontains 'flutter_inappwebview_windows_plugin.dll' -or
      $modules -contains 'chrome.dll') { throw "Unexpected runtime modules." }
  Start-Sleep -Milliseconds 500
  $uia=[Windows.Automation.AutomationElement]::FromHandle($window)
  $elements=$uia.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition)
  $labels=@($elements | ForEach-Object {$_.Current.Name} | Where-Object {$_})
  Write-Output ("Window: " + $run.MainWindowTitle + "; runtime: Flutter; host language: " + [Globalization.CultureInfo]::CurrentUICulture.Name)
  Write-Output ("Accessible labels observed: " + $labels.Count)
  if ($VerifyCustomCaption) {
    $dpiScale = [WindowProbe]::GetDpiForWindow($window) / 96.0
    [void][WindowProbe]::SetWindowPos($window, [IntPtr]::Zero, [int](80*$dpiScale), [int](75*$dpiScale), [int](1000*$dpiScale), [int](675*$dpiScale), 4)
    [void][WindowProbe]::SetForegroundWindow($window)
    Start-Sleep -Milliseconds 250
    $outer = New-Object WindowProbe+Bounds
    $origin = New-Object WindowProbe+Point
    [void][WindowProbe]::GetWindowRect($window,[ref]$outer)
    [void][WindowProbe]::ClientToScreen($window,[ref]$origin)
    $scale = [WindowProbe]::GetDpiForWindow($window) / 96.0
    $topInset = ($origin.Y-$outer.T) / $scale
    if ($topInset -gt 16) { throw "Stock Windows caption is still visible (top inset: $topInset)." }
    $client = New-Object WindowProbe+Bounds
    [void][WindowProbe]::GetClientRect($window,[ref]$client)
    $width = [int]($client.R / $scale)
    Send-TestClick $window ($width - 105) 18
    if (![WindowProbe]::IsIconic($window)) { throw 'Custom minimize did not minimize.' }
    [void][WindowProbe]::ShowWindow($window,9)
    [void][WindowProbe]::SetForegroundWindow($window)
    Start-Sleep -Milliseconds 300
    Send-TestClick $window ($width - 63) 18
    if (![WindowProbe]::IsZoomed($window)) { throw 'Custom maximize did not maximize.' }
    [void][WindowProbe]::GetClientRect($window,[ref]$client)
    Send-TestClick $window ([int]($client.R / $scale) - 63) 18
    if ([WindowProbe]::IsZoomed($window)) { throw 'Custom restore did not restore.' }
    Write-Output 'Custom caption verified: stock caption hidden, minimize, maximize, restore.'
  }
  if ($Screenshots) {
    New-Item -ItemType Directory -Path $Screenshots -Force | Out-Null
    [void][WindowProbe]::SetForegroundWindow($window)
    Start-Sleep -Milliseconds 450
    $suffix = if ($Theme -eq 'light') { '-light' } else { '' }
    Save-Screenshot $window "windows-flutter-home$suffix.png"
    if ($CaptureAssistant) {
      Send-TestClick $window 85 456
      Start-Sleep -Milliseconds 600
      Send-TestClick $window 292 248
      Start-Sleep -Milliseconds 350
      Save-Screenshot $window "windows-flutter-assistant$suffix.png"
    }
  }
  if ($VerifyCustomCaption) {
    $bounds = New-Object WindowProbe+Bounds
    [void][WindowProbe]::GetWindowRect($window,[ref]$bounds)
    $startWidth = $bounds.R - $bounds.L
    $edge = New-Object WindowProbe+Point
    [void][WindowProbe]::GetClientRect($window,[ref]$client)
    $edge.X = $client.R + 2
    $edge.Y = 250
    [void][WindowProbe]::ClientToScreen($window,[ref]$edge)
    Send-TestDrag $window $edge.X $edge.Y -100 0
    [void][WindowProbe]::GetWindowRect($window,[ref]$bounds)
    if ($startWidth - ($bounds.R - $bounds.L) -lt 40) { throw 'Window edge did not resize.' }
    $startX = $bounds.L
    Send-TestDrag $window ($bounds.L + 320) ($bounds.T + [int](($topInset + 18)*$scale)) 75 45
    [void][WindowProbe]::GetWindowRect($window,[ref]$bounds)
    if ($bounds.L - $startX -lt 20) { throw 'Custom caption did not drag.' }
    [void][WindowProbe]::GetClientRect($window,[ref]$client)
    $width = [int]($client.R / $scale)
    Write-Output 'Window edge resize and custom caption drag verified.'
    Send-TestClick $window ($width - 21) 18
    if (!$run.WaitForExit(3500)) { throw 'Custom close did not exit.' }
    Write-Output 'Custom close verified.'
  }
} catch {
  Write-Output "Launch or interaction check failed: $_"
  throw
} finally {
  if($run) {
    $run.Refresh()
    if (!$run.HasExited) { $run.Kill(); $run.WaitForExit() }
  }
  $cleanup=Join-Path $install "unins000.exe"
  if(Test-Path $cleanup) {
    $log = Join-Path $root 'uninstall.log'
    $remove=Start-Process $cleanup -ArgumentList ('/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG="'+$log+'"') -PassThru -Wait
    $appPath = Join-Path $install 'planora.exe'
    for ($i=0; $i -lt 20 -and ((Test-Path $key) -or (Test-Path $appPath)); $i++) {
      Start-Sleep -Milliseconds 200
    }
    if($remove.ExitCode -ne 0 -or (Test-Path $key) -or (Test-Path $appPath)) {
      throw "Installer cleanup failed: exit=$($remove.ExitCode), registered=$(Test-Path $key), executable=$(Test-Path $appPath), log=$log."
    }
  }
}
if(!(Test-Path (Join-Path $env:PLANORA_QA_DATA "workspace.json"))) {throw "Test data was unexpectedly removed."}
Write-Output "Installation, native launch, and uninstall verified with isolated data."
