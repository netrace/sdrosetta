# Uses the window as a person would, with a real mouse and keyboard, and photographs the screen: windows/use.ps1 PROGRAM FILE.wav FOLDER
param($program, $file, $folder)
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
Add-Type 'using System; using System.Runtime.InteropServices; public static class Hand { [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y); [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, int d, IntPtr e); }'
[Hand]::SetProcessDPIAware() | Out-Null; New-Item -ItemType Directory $folder -Force | Out-Null; $script:bad = 0; $script:n = 0
$A = [Windows.Automation.AutomationElement]; $T = [Windows.Automation.TreeScope]
# every window on the screen: number, program, when it started, who started it, title
function Windows { foreach ($e in $A::RootElement.FindAll($T::Children, [Windows.Automation.Condition]::TrueCondition)) { $c = $e.Current; $q = Get-CimInstance Win32_Process -Filter "ProcessId=$($c.ProcessId)"; $o = @(); $k = $q; while ($k -and $o.Count -lt 8) { $k = Get-CimInstance Win32_Process -Filter "ProcessId=$($k.ParentProcessId)"; if ($k) { $o += $k.Name } }
  [pscustomobject]@{ Id = $c.NativeWindowHandle; Program = $q.Name; Number = $c.ProcessId; Class = $c.ClassName; Started = $q.CreationDate; By = $o -join ' < '; Title = $c.Name; Hidden = $c.IsOffscreen } } }
$before = @(Windows)
$p = Start-Process $program -ArgumentList '--trial', '--file', $file, '--language', 'en', '--look', 'dark' -PassThru; Start-Sleep 18
$mine = New-Object Windows.Automation.PropertyCondition($A::ProcessIdProperty, $p.Id)
function Find($name, $kind) {
  $c = @((New-Object Windows.Automation.PropertyCondition($A::NameProperty, $name))); if ($kind) { $c += New-Object Windows.Automation.PropertyCondition($A::ControlTypeProperty, [Windows.Automation.ControlType]::$kind) }
  $c = if ($c.Count -gt 1) { New-Object Windows.Automation.AndCondition($c) } else { $c[0] }
  foreach ($i in 1..12) { foreach ($w in $A::RootElement.FindAll($T::Children, $mine)) { foreach ($e in $w.FindAll($T::Descendants, $c)) { if (-not $e.Current.IsOffscreen) { return $e } } }; Start-Sleep -Milliseconds 400 }
}
function Mouse($x, $y, $f) { $s = [Windows.Forms.Screen]::PrimaryScreen.Bounds; [Hand]::mouse_event(0x8001, [int](($x + 0.5) * 65536 / $s.Width), [int](($y + 0.5) * 65536 / $s.Height), 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 120; if ($f) { [Hand]::mouse_event($f, 0, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 60 } }
function Click($name, $kind, [switch]$right) {
  if ($p.HasExited) { "the program has closed: $($p.ExitCode)"; $script:bad++; return }
  $e = Find $name $kind; if (-not $e) { "not found: $name"; $script:bad++; return }
  $r = $e.Current.BoundingRectangle; $x = [int]($r.X + $r.Width / 2); $y = [int]($r.Y + $r.Height / 2); if ($right) { Mouse $x $y 8; Mouse $x $y 16 } else { Mouse $x $y 2; Mouse $x $y 4 }; "clicked $name"; Start-Sleep -Milliseconds 900
}
function Keys($k) { [Windows.Forms.SendKeys]::SendWait($k); Start-Sleep -Milliseconds 700 }
function Shot($name) { $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $m = New-Object Drawing.Bitmap $b.Width, $b.Height; $g = [Drawing.Graphics]::FromImage($m); $g.CopyFromScreen(0, 0, 0, 0, $m.Size); $script:n++; $m.Save(("{0}\{1:00} {2}.png" -f $folder, $script:n, $name)); $g.Dispose(); $m.Dispose() }
function Need($name) { if (Find $name) { "seen: $name" } else { "missing: $name"; $script:bad++ } }
$w = $A::RootElement.FindFirst($T::Children, $mine); if (-not $w) { 'no window'; exit 1 }; Shot 'opened'
Click 'Texts'; Shot 'texts'; Click 'PSK31'; Need 'Adjust band and mode…'; Shot 'signal'
Click 'PSK31' -right; Shot 'menu of the signal'; Keys '{ESC}'
# a band drawn by hand on the waterfall
$r = $w.Current.BoundingRectangle; $y = [int]($r.Y + 190); $x = [int]($r.X + $r.Width * 0.7); Mouse $x $y 2; foreach ($i in 1..10) { Mouse ($x + 12 * $i) $y }; Shot 'dragging'; Mouse ($x + 120) $y 4; Start-Sleep 1; Shot 'band'; Need 'Remove the band'; Click 'Remove the band'
Click 'USB'; Click 'FT8' 'Button'; Shot 'presets'; Keys '{ESC}'; Click 'Messages'; Click 'CQ only'; Click 'Settings' 'Button'; Shot 'more'; Keys '{ESC}'
Keys '^k'; Start-Sleep 1; Keys 'shannon'; Start-Sleep 1; Shot 'known'; Keys '%{F4}'
Keys '^,'; Start-Sleep 1; Click 'Station'; Shot 'station'; Click 'CAT'; Shot 'rig'; Click 'General'; Shot 'general'; Keys '%{F4}'
Click 'Stop'; Need 'Listen'; Click 'Input' 'ComboBox'; Keys '{END}{ENTER}'; Start-Sleep 7; Shot 'receivers'; Click 'OpenWebRX'; Start-Sleep 4; Shot 'open'; Keys '{ESC}'; Click 'CW'; Shot 'network'
# what is behind: our window goes down to the taskbar and comes back. No other window may have been opened by the program, a terminal least of all
if (-not $p.HasExited) {
  $v = $w.GetCurrentPattern([Windows.Automation.WindowPattern]::Pattern); $v.SetWindowVisualState('Minimized'); Start-Sleep 2; Shot 'behind'; $now = @(Windows)
  "SDRosetta is number $($p.Id), started $($p.StartTime)"; $now | ForEach-Object { "window: $($_.Program) $($_.Number) [$($_.Class)] started $($_.Started) by $($_.By) - $($_.Title)" }
  Get-CimInstance Win32_Process | Where-Object { $_.Name -match 'conhost|OpenConsole|WindowsTerminal|engine|SDRosetta' } | ForEach-Object { $m = $_.ParentProcessId; "process: $($_.Name) $($_.ProcessId) started $($_.CreationDate) by $((Get-CimInstance Win32_Process -Filter "ProcessId=$m").Name) $m" }
  $new = @($now | Where-Object { $_.Id -notin $before.Id -and $_.Number -ne $p.Id -and ($_.Class -match 'Console|CASCADIA' -or $_.By -match 'SDRosetta') }); foreach ($e in $new) { "opened by the program: $($e.Program) - $($e.Title)"; $script:bad++ }
  $v.SetWindowVisualState('Normal'); Start-Sleep 2
}
if ($p.HasExited) { "the program has closed: $($p.ExitCode)"; exit 1 }; $r = $w.Current.BoundingRectangle; $x = [int]($r.Right - 30); $y = [int]($r.Y + 22); Mouse $x $y 2; Mouse $x $y 4; if (-not $p.WaitForExit(10000)) { 'does not close'; $p.Kill(); $script:bad++ }
Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = '.NET Runtime', 'Application Error' } -MaxEvents 3 -ErrorAction SilentlyContinue | ForEach-Object { $_.Message.Substring(0, [Math]::Min(1200, $_.Message.Length)) }
Get-Content "$env:TEMP\SDRosetta-error.txt" -ErrorAction SilentlyContinue; "problems: $script:bad"; exit [Math]::Min(1, $script:bad)
