using System.Globalization;
using System.Text.Json.Nodes;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace SDRosetta;

/// The waterfall, with the signals found and the hand-picked band on top. Click on a signal: it is chosen; drag: a band is picked.
sealed class Fall : FrameworkElement
{
    const double Top = 40;       // room for the names and the scale
    static readonly Brush Back = Solid(8, 8, 16), Ink = Solid(225, 230, 240), Dim = Solid(130, 140, 160), Sure = Solid(90, 220, 120), Maybe = Solid(250, 200, 80), Pick = new SolidColorBrush(Color.FromArgb(60, 90, 170, 255));
    static Brush Solid(byte r, byte g, byte b) { var s = new SolidColorBrush(Color.FromRgb(r, g, b)); s.Freeze(); return s; }
    public double Lo = 200, Hi = 3300; public JsonArray Signals = []; public int? Watched; public (double lo, double hi)? Band; public double? CarrierKHz; public bool Lower;
    public event Action<int?>? Chosen; public event Action<double, double>? Picked; public event Action<int>? Steps;
    WriteableBitmap? map; double? from; double to;

    public Fall() { ClipToBounds = true; Cursor = Cursors.Cross; MinHeight = 140; RenderOptions.SetBitmapScalingMode(this, BitmapScalingMode.Linear); }
    public void Show(int w, int h, byte[] px)
    {
        if (map == null || map.PixelWidth != w || map.PixelHeight != h) map = new WriteableBitmap(w, h, 96, 96, PixelFormats.Bgr32, null);
        for (var i = 0; i + 3 < px.Length; i += 4) (px[i], px[i + 2]) = (px[i + 2], px[i]);
        map.WritePixels(new Int32Rect(0, 0, w, h), px, w * 4, 0); InvalidateVisual();
    }
    double X(double hz) => (hz - Lo) / (Hi - Lo) * ActualWidth;
    double Hz(double x) => Math.Clamp(Lo + x / Math.Max(1, ActualWidth) * (Hi - Lo), Lo, Hi);
    FormattedText Text(string s, double size, Brush b, bool bold = false) => new(s, CultureInfo.InvariantCulture, FlowDirection.LeftToRight, new Typeface(new FontFamily("Segoe UI"), FontStyles.Normal, bold ? FontWeights.SemiBold : FontWeights.Normal, FontStretches.Normal), size, b, VisualTreeHelper.GetDpi(this).PixelsPerDip);

    protected override void OnRender(DrawingContext d)
    {
        double w = ActualWidth, h = ActualHeight; d.DrawRectangle(Back, null, new Rect(0, 0, w, h));
        if (map != null && h > Top) d.DrawImage(map, new Rect(0, Top, w, h - Top));
        for (var f = Math.Ceiling(Lo / 500) * 500; f <= Hi; f += 500)
        {
            var t = Text(CarrierKHz is { } k ? (k + (Lower ? -f : f) / 1000).ToString("0.0") : $"{f:0} Hz", 10, Dim); d.DrawText(t, new Point(Math.Min(w - t.Width - 2, Math.Max(2, X(f) - t.Width / 2)), Top - 14)); d.DrawRectangle(Dim, null, new Rect(X(f), Top - 2, 1, 4));
        }
        var end = -1.0;
        foreach (var s in Signals.OfType<JsonObject>().OrderBy(s => (double)s["center"]!))
        {
            var on = (bool)s["on"]!; if (!on && (int)s["id"]! != Watched) continue;
            double a = X((double)s["lo"]!), b = X((double)s["hi"]!); var ink = (int)s["sure"]! == 2 ? Sure : (int)s["sure"]! == 1 ? Maybe : Dim; var mine = (int)s["id"]! == Watched;
            d.DrawRectangle(ink, null, new Rect(a, Top - 1, Math.Max(3, b - a), mine ? 4 : 2));
            if (mine) d.DrawRectangle(null, new Pen(ink, 1), new Rect(a, Top, Math.Max(3, b - a), Math.Max(0, h - Top)));
            var t = Text((string)s["mode"]!, 11.5, ink, mine); var x = Math.Clamp((a + b) / 2 - t.Width / 2, 2, Math.Max(2, w - t.Width - 2)); if (x < end) continue;      // no room: the list has them all
            d.DrawText(t, new Point(x, 5)); end = x + t.Width + 6;
        }
        var p = from is { } f0 ? (Math.Min(f0, to), Math.Max(f0, to)) : Band;
        if (p is { } q) d.DrawRectangle(Pick, new Pen(Ink, 1), new Rect(X(q.Item1), Top, Math.Max(1, X(q.Item2) - X(q.Item1)), Math.Max(0, h - Top)));
    }
    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e) { from = to = Hz(e.GetPosition(this).X); CaptureMouse(); }
    protected override void OnMouseMove(MouseEventArgs e) { if (from != null) { to = Hz(e.GetPosition(this).X); InvalidateVisual(); } }
    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e)
    {
        if (from is not { } a) return; from = null; ReleaseMouseCapture(); InvalidateVisual();
        if (Math.Abs(to - a) >= 20) { Picked?.Invoke(Math.Min(a, to), Math.Max(a, to)); return; }
        var near = Signals.OfType<JsonObject>().Where(s => (bool)s["on"]! && to >= (double)s["lo"]! - 25 && to <= (double)s["hi"]! + 25).OrderBy(s => Math.Abs((double)s["center"]! - to)).FirstOrDefault();
        Chosen?.Invoke((int?)near?["id"]);
    }
    protected override void OnLostMouseCapture(MouseEventArgs e) { from = null; InvalidateVisual(); }
    protected override void OnMouseWheel(MouseWheelEventArgs e) { Steps?.Invoke(Math.Sign(e.Delta)); e.Handled = true; }
}
