# Photographs the window on screens of other sizes, with everything enlarged as Windows does on most computers: windows/scales.ps1 PROGRAM FILE.wav FOLDER
param($program, $file, $folder)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Screens {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct Mode { [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Name; public short Spec, Driver, Size, Extra; public int Fields, X, Y, Turn, Fixed; public short Colour, Duplex, YRes, TT, Collate; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Form; public short Log; public int Bits, Width, Height, Flags, Hertz, A, B, C, D, E, F, G, H; }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string d, int n, ref Mode m);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettings(ref Mode m, int f);
  [DllImport("user32.dll")] static extern bool SystemParametersInfo(uint a, int p, IntPtr v, uint f);
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr c);
  [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(long p, uint f);
  [DllImport("shcore.dll")] static extern int GetDpiForMonitor(IntPtr m, int k, out uint x, out uint y);
  public static int Size(int w, int h) { var m = new Mode(); m.Size = (short)Marshal.SizeOf(typeof(Mode)); EnumDisplaySettings(null, -1, ref m); m.Width = w; m.Height = h; m.Fields = 0x180000; return ChangeDisplaySettings(ref m, 0); }
  public static bool Enlarge(int steps) { return SystemParametersInfo(0x9F, steps, IntPtr.Zero, 1); }
  public static uint Dpi() { uint x, y; GetDpiForMonitor(MonitorFromPoint(0, 1), 0, out x, out y); return x; }
}
'@
[Screens]::SetProcessDpiAwarenessContext([IntPtr](-4)) | Out-Null; $bad = 0
foreach ($s in @(@(1920, 1080, 2, 144, 'it', 'light'), @(1366, 768, 1, 120, 'en', 'dark'))) {
  $size = [Screens]::Size($s[0], $s[1]); $grown = [Screens]::Enlarge($s[2]); Start-Sleep 3; $dpi = [Screens]::Dpi(); $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
  "wanted $($s[0])x$($s[1]) at $($s[3]) dpi: size $size, enlarged $grown, now $($b.Width)x$($b.Height) at $dpi dpi"; if ($dpi -ne $s[3]) { 'WRONG: not enlarged'; $bad++ }
  $f = "$folder\$($s[0]) at $($s[3])"; New-Item -ItemType Directory $f -Force | Out-Null
  $p = Start-Process $program -ArgumentList '--trial', '--file', $file, '--photos', "`"$f`"", '--when', '25', '--language', $s[4], '--look', $s[5] -PassThru; Start-Sleep 22
  $m = New-Object Drawing.Bitmap $s[0], $s[1]; $g = [Drawing.Graphics]::FromImage($m); $g.CopyFromScreen(0, 0, 0, 0, $m.Size); $m.Save("$f\screen.png"); $g.Dispose(); $m.Dispose()
  if (-not $p.WaitForExit(90000)) { 'still open'; $p.Kill(); $bad++ }; if (Test-Path "$f\error.txt") { Get-Content "$f\error.txt"; $bad++ }; "photos: $((Get-ChildItem $f -Filter *.png).Count)"
}
"scale problems: $bad"; exit $bad
