# The installed program updates itself from a pretended GitHub on this computer: windows/update.ps1 INSTALLED_FOLDER INSTALLER_9.0 FOLDER_FOR_PICTURES
param($place, $next, $folder)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing; New-Item -ItemType Directory $folder, feed -Force | Out-Null; $script:bad = 0; $log = "$env:TEMP\SDRosetta-update.txt"; $ssl = 'C:\Program Files\Git\usr\bin\openssl.exe'
function Shot($name) { $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $m = New-Object Drawing.Bitmap $b.Width, $b.Height; $g = [Drawing.Graphics]::FromImage($m); $g.CopyFromScreen(0, 0, 0, 0, $m.Size); $m.Save("$folder\$name.png"); $g.Dispose(); $m.Dispose() }
# a key made now: the author's is never here
& $ssl genpkey -algorithm ed25519 -out key.pem; & $ssl pkey -in key.pem -pubout -outform DER -out key.der; $der = [IO.File]::ReadAllBytes("$PWD\key.der"); $key = [Convert]::ToBase64String($der[($der.Length - 32)..($der.Length - 1)])
function Sign($file, $to) { & $ssl pkeyutl -sign -inkey key.pem -rawin -in $file -out sig.bin; [IO.File]::WriteAllText("$PWD\$to", [Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\sig.bin"))) }
function Offer($version) { Copy-Item $next "feed\SDRosetta-$version-Windows.exe"; Sign $next "feed\SDRosetta-$version-Windows.exe.sig"
  $a = foreach ($n in "SDRosetta-$version-Windows.exe", "SDRosetta-$version-Windows.exe.sig") { '{"name":"' + $n + '","browser_download_url":"http://127.0.0.1:8123/' + $n + '"}' }
  [IO.File]::WriteAllText("$PWD\feed\list.json", '[{"tag_name":"v99.0","draft":false,"assets":[{"name":"SDRosetta-99.0.dmg","browser_download_url":"http://127.0.0.1:8123/no"}]},{"tag_name":"windows-98.0","draft":false,"assets":[]},{"tag_name":"v' + $version + '","draft":false,"assets":[' + ($a -join ',') + ']},{"tag_name":"v0.1","draft":false,"assets":[]}]') }
$web = Start-Process python -ArgumentList '-m', 'http.server', '8123', '--bind', '127.0.0.1', '-d', 'feed' -PassThru -WindowStyle Hidden
# the server can be slow to start: until it answers, a program that finds nothing is right
$t = Get-Date; $up = $false; while (-not $up -and ((Get-Date) - $t).TotalSeconds -lt 60) { try { $up = (Invoke-WebRequest 'http://127.0.0.1:8123/' -UseBasicParsing -TimeoutSec 5).StatusCode -eq 200 } catch { Start-Sleep -Milliseconds 300 } }; "pretended GitHub answers: $up, after {0:0.0} s" -f ((Get-Date) - $t).TotalSeconds
function Seen($want) { (Test-Path $log) -and ((Get-Content $log -Raw) -match "(?m)$want") }
function Try-It($what, $want, [switch]$now, [switch]$silent) {
  Remove-Item $log -ErrorAction SilentlyContinue; $a = '--trial', '--language', 'en', '--look', 'dark', '--update-feed', 'http://127.0.0.1:8123/list.json', '--update-key', $key; if ($now) { $a += '--update-now' }; if ($silent) { $a += '--update-silent' }
  $t = Get-Date; $script:p = Start-Process "$place\SDRosetta.exe" -ArgumentList $a -PassThru; while (((Get-Date) - $t).TotalSeconds -lt 40 -and -not (Seen $want)) { Start-Sleep -Milliseconds 500 }
  if (Seen $want) { Write-Host ("as expected: {0}, after {1:0} s" -f $what, ((Get-Date) - $t).TotalSeconds) } else { Write-Host "WRONG: $what"; if (Test-Path $log) { Get-Content $log | Out-Host }; $script:bad++ }
}
function Stop-It { if (-not $p.HasExited) { $p.Kill() }; Start-Sleep 1; Get-Process engine -ErrorAction SilentlyContinue | Stop-Process -Force }
Offer '9.0'; Try-It 'a new version is offered' '^Found'; Start-Sleep 1; Shot 'offered'; Stop-It
$f = "$PWD\feed\SDRosetta-9.0-Windows.exe"; $b = [IO.File]::ReadAllBytes($f); $b[$b.Length - 100] = $b[$b.Length - 100] -bxor 1; [IO.File]::WriteAllBytes($f, $b); Try-It 'one byte changed: refused' '^Failed The downloaded file is not valid' -now; Start-Sleep 1; Shot 'refused'; Stop-It
Offer '9.1'; Try-It 'another version with that name: refused' '^Failed The downloaded file is not valid' -now; Stop-It
Offer '9.0'; Try-It 'the right one is installed' '^Installing started' -now
if ($p.WaitForExit(20000)) { 'the old one has closed' } else { 'WRONG: the old one is still open'; $script:bad++ }
foreach ($i in 1..60) { Start-Sleep 1; $n = Get-Process SDRosetta -ErrorAction SilentlyContinue; if ($n) { break } }; Start-Sleep 4; Shot 'updated'
if ($n -and -not $n.HasExited) { 'the new one is open' } else { 'WRONG: not opened again'; $script:bad++ }
$v = (Get-ChildItem HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall | Get-ItemProperty | Where-Object DisplayName -like 'SDRosetta*').DisplayVersion; if ($v -eq '9.0') { "installed: $v" } else { "WRONG: installed $v"; $script:bad++ }
Get-Process SDRosetta, engine -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 1
# by itself: fetched without a word, installed when the window closes. The first time the user opens it again at once, the second time not
$entry = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{6B0C2C7E-5B0E-4E0B-9B53-7B2F6E0C5D11}_is1'
foreach ($again in $true, $false) {
  Set-ItemProperty $entry DisplayVersion 0.0; Try-It "ready by itself (opened again: $again)" '^Ready' -silent; Start-Sleep 1; if ($again) { Shot 'ready' }
  $p.CloseMainWindow() | Out-Null; if (-not $p.WaitForExit(20000)) { 'WRONG: does not close'; $script:bad++ }
  if ($again) { foreach ($i in 1..40) { if (Get-Process 'SDRosetta-9.0-Windows' -ErrorAction SilentlyContinue) { break }; Start-Sleep -Milliseconds 100 }; Start-Sleep 1; $q = Start-Process "$place\SDRosetta.exe" -PassThru; if ($q.WaitForExit(8000)) { 'as expected: it steps aside while the installer works' } else { 'WRONG: opened in the middle of the installation'; $script:bad++ } }
  foreach ($i in 1..90) { Start-Sleep 1; $v = (Get-ItemProperty $entry).DisplayVersion; if ($v -eq '9.0' -and -not (Get-Process 'SDRosetta-9.0-Windows*' -ErrorAction SilentlyContinue)) { break } }; Start-Sleep 5; $n = @(Get-Process SDRosetta -ErrorAction SilentlyContinue).Count
  if ($v -eq '9.0' -and ($n -gt 0) -eq $again) { "as expected: installed after closing, open: $n" } else { "WRONG: version $v, open: $n, wanted open: $again"; $script:bad++ }; if ($again) { Shot 'opened again' }
  Get-Process SDRosetta, engine -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 1
}
$web.Kill(); Remove-Item key.pem; Get-Content "$env:TEMP\SDRosetta-error.txt" -ErrorAction SilentlyContinue; "update problems: $script:bad"; exit [Math]::Min(1, $script:bad)
