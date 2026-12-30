using System.Text.Json.Nodes;
using Microsoft.UI.Input;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.UI.Xaml.Shapes;
using static SDRosetta.Hub;

namespace SDRosetta;

/// The waterfall, with the signals found and the hand-picked band on top. A click chooses a signal, two clicks take its band; dragging draws a band, or moves the one that is there.
sealed partial class Fall : Grid
{
    const double Strip = 18, Reach = 7, Least = 20;
    static readonly SolidColorBrush White = Ui.Ink(255, 255, 255), Dark = Ui.Ink(0, 0, 0, 204), Shade = Ui.Ink(0, 0, 0, 115);
    double lo = 200, hi = 3400; JsonNode? tuned; int? watched; double? spot; List<JsonNode> signals = []; (double lo, double hi)? band; bool active, seen;
    readonly Image picture = new() { Stretch = Stretch.Fill }; WriteableBitmap? map; readonly Canvas marks = new(), box = new(), names = new(), pointer = new(); readonly List<(double x, double y, double w, double h, JsonNode s)> labels = []; readonly StackPanel start;
    double? over; readonly TextBlock say = new() { FontSize = 11, Foreground = White }; readonly Border sayBox; readonly Rectangle sayLine = new() { Width = 1, Fill = Ui.Ink(255, 255, 255, 115) };
    enum Part { None, New, Lo, Hi, Body } Part part; bool pressed, dragged; double at, x0; (double lo, double hi) from;
    /// The signal clicked, or nothing.
    public event Action<int?>? Chosen; public Action Radio = () => { }, File = () => { };

    public Fall()
    {
        Background = Ui.Ink(8, 8, 20); Children.Add(picture); foreach (var c in new[] { marks, box, names, pointer }) { c.IsHitTestVisible = false; Children.Add(c); }
        sayBox = new Border { Background = Dark, CornerRadius = new(4), Padding = new(6, 2, 6, 3), Child = say }; pointer.Children.Add(sayLine); pointer.Children.Add(sayBox); pointer.Seen(false);
        var title = Ui.Label("startTitle").With(t => { t.Foreground = White; t.Opacity = 0.85; t.TextWrapping = TextWrapping.Wrap; t.TextAlignment = TextAlignment.Center; t.MaxWidth = 460; });
        start = Ui.Column(10, title, Ui.Row(8, Ui.Button("listen", () => Do("listen"), "\uE768", true), Ui.Button("startRadio", () => Radio(), "\uE774"), Ui.Button("startFile", () => File(), "\uE8E5")).With(r => r.HorizontalAlignment = HorizontalAlignment.Center));
        start.VerticalAlignment = VerticalAlignment.Center; start.HorizontalAlignment = HorizontalAlignment.Center; start.RequestedTheme = ElementTheme.Dark; Children.Add(start);
        Say("fallLabel", s => AutomationProperties.SetName(this, s));
        SizeChanged += (_, _) => { Clip = new RectangleGeometry { Rect = new(0, 0, ActualWidth, ActualHeight) }; Marks(); Box(); };
        On("state", d => { lo = D(d["lo"]) ?? 200; hi = D(d["hi"]) ?? 3400; tuned = d["tuned"]; active = B(d["active"]); watched = d["watched"] == null ? null : I(d["watched"]); Marks(); Start(); });
        On("signals", d => { signals = L(d).ToList(); Marks(); });
        On("band", d => { if (!dragged) { band = d["band"] is { } b ? (D(b["lo"]) ?? 0, D(b["hi"]) ?? 0) : null; Box(); Start(); } });
        PointerPressed += Down; PointerMoved += Move; PointerReleased += Up; PointerCaptureLost += (_, _) => { if (dragged) Drop(); pressed = false; };
        PointerExited += (_, _) => { over = null; Pointer(); };
        DoubleTapped += (_, e) => { if (Under(e.GetPosition(this)) is { } s) Do("band", new JsonObject { ["id"] = I(s["id"]) }); };
        RightTapped += (_, e) => { var p = e.GetPosition(this); if (Under(p) is { } s) Menu(s).ShowAt(this, p); };
    }
    /// The choices of the right button, here and in the list of signals.
    public static MenuFlyout Menu(JsonNode s)
    {
        var m = new MenuFlyout(); var id = I(s["id"]);
        if (L(s["likely"]).ToList() is { Count: > 0 } l) { var sub = new MenuFlyoutSubItem { Text = T("likelyMenu") }; foreach (var k in l) sub.Items.Add(Ui.Item(S(k["name"]), () => Do("attempt", new JsonObject { ["id"] = id, ["text"] = S(k["mode"]) }), B(k["heard"]) ? "\uE735" : "\uE734")); m.Items.Add(sub); }
        m.Items.Add(Ui.Item(T("bandFrom1"), () => Do("band", new JsonObject { ["id"] = id }))); m.Items.Add(Ui.Item(T("nameSignal"), () => Naming(s))); return m;
    }
    public static Action<JsonNode> Naming = _ => { };

    public void Show(int w, int h, byte[] px) { Ui.Pour(ref map, w, h, px); if (picture.Source != map) picture.Source = map; if (!seen) { seen = true; Start(); } }
    void Start() => start.Seen(!active && !seen && band == null);
    double X(double hz) => (hz - lo) / (hi - lo) * ActualWidth;
    double Hz(double x) => lo + x / Math.Max(1, ActualWidth) * (hi - lo);
    static void Add(Canvas c, FrameworkElement e, double x, double y) { Canvas.SetLeft(e, x); Canvas.SetTop(e, y); c.Children.Add(e); }
    static IEnumerable<double> Places(JsonNode s) => L(s["others"]).Select(o => D(o) ?? 0).DefaultIfEmpty(D(s["lo"]) ?? 0);
    static double Width(JsonNode s) => (D(s["hi"]) ?? 0) - (D(s["lo"]) ?? 0);

    void Marks()
    {
        double w = ActualWidth, h = ActualHeight; marks.Children.Clear(); names.Children.Clear(); labels.Clear(); if (w < 10 || h < 30) return;
        // the scale on a dark strip, readable over any signal
        Add(marks, new Rectangle { Width = w, Height = Strip, Fill = Ui.Ink(0, 0, 0, 158) }, 0, h - Strip);
        for (var f = Math.Ceiling(lo / 100) * 100; f <= hi - 50; f += 100)
        {
            var big = f % 500 == 0; Add(marks, new Rectangle { Width = 1, Height = big ? 5 : 3, Fill = Ui.Ink(255, 255, 255, 153) }, X(f), h - Strip);
            if (big) { var t = new TextBlock { Text = f == 500 ? "500 Hz" : $"{f:0}", FontSize = 11, Foreground = White }; t.Measure(new(200, 50)); Add(marks, t, X(f) - t.DesiredSize.Width / 2, h - 15); }
        }
        var ends = new List<double>();
        foreach (var s in signals.Where(s => B(s["on"]) && !B(s["carrier"])).OrderBy(s => D(s["lo"])))
        {
            var ink = I(s["sure"]) switch { 2 => Ui.Rgb(89, 217, 115), 1 => Ui.Rgb(255, 159, 10), _ => Ui.Rgb(166, 166, 166) }; var brush = new SolidColorBrush(ink); var mine = watched == I(s["id"]); var wide = Width(s); var places = Places(s).ToList();
            foreach (var f in places) Add(marks, new Rectangle { Width = Math.Max(3, X(f + wide) - X(f)), Height = Math.Max(0, h - 22), Stroke = brush, StrokeThickness = 1, Fill = new SolidColorBrush(Windows.UI.Color.FromArgb((byte)(mine && (spot == null || Math.Abs(spot.Value - f) < 20) ? 77 : 36), ink.R, ink.G, ink.B)) }, X(f), 0);
            // labels on several rows when the signals are close together
            var t = new Border { Background = Dark, BorderBrush = brush, BorderThickness = new(0, 2, 0, 0), Padding = new(5, 1, 5, 3), Child = new TextBlock { Text = S(s["mode"]), FontSize = 11, FontWeight = FontWeights.SemiBold, Foreground = White } };
            t.Measure(new(400, 50)); var size = t.DesiredSize; var a = X(D(s["lo"]) ?? 0); var k = ends.FindIndex(e => e < a); if (k < 0) { k = ends.Count; ends.Add(0); } ends[k] = Math.Max(a + size.Width + 2, X(D(s["hi"]) ?? 0));
            var x = Math.Max(0, Math.Min(X(places[0]), w - size.Width)); var y = 4 + k * 21; Add(names, t, x, y); labels.Add((x, y, size.Width, size.Height, s));
        }
    }
    void Box()
    {
        box.Children.Clear(); if (band is not { } b || ActualWidth < 10) return; double w = ActualWidth, h = ActualHeight, a = X(b.lo), z = Math.Max(a + 2, X(b.hi));
        Add(box, new Rectangle { Width = Math.Max(0, a), Height = h, Fill = Shade }, 0, 0); Add(box, new Rectangle { Width = Math.Max(0, w - z), Height = h, Fill = Shade }, z, 0);
        Add(box, new Rectangle { Width = z - a, Height = h, Stroke = White, StrokeThickness = 1.5 }, a, 0); var grip = Math.Min(34, h / 3);
        foreach (var e in new[] { a, z }) Add(box, new Rectangle { Width = 5, Height = grip, RadiusX = 2.5, RadiusY = 2.5, Fill = White }, e - 2.5, (h - grip) / 2);
    }
    /// What is under the pointer: the frequency heard, and the one on the air.
    void Pointer()
    {
        if (!pointer.Seen(over is { } q && q >= 0 && q <= ActualWidth && start.Visibility == Visibility.Collapsed)) return; var p = over!.Value; var hz = Hz(p);
        var air = D(tuned?["kHz"]) is { } k ? S(tuned!["mode"]) switch { "USB" => k + hz / 1000, "LSB" => k - hz / 1000, "CW" => k + (hz - 700) / 1000, _ => (double?)null } : null; say.Text = Num(hz) + " Hz" + (air is { } r ? " · " + Num(r, 2) + " kHz" : "");
        sayBox.Measure(new(400, 50)); var w = sayBox.DesiredSize.Width; sayLine.Height = ActualHeight; Canvas.SetLeft(sayLine, p); Canvas.SetLeft(sayBox, p + 8 + w > ActualWidth ? p - 8 - w : p + 8); Canvas.SetTop(sayBox, Math.Max(0, ActualHeight - 42));
    }
    public void Point(double x) { over = x; Pointer(); }

    Part Where(double x)
    {
        if (band is not { } b) return Part.New; double a = X(b.lo), z = X(b.hi);
        // on a very narrow band the edges are grabbed from outside, so a centre to move is left
        if (Math.Abs(x - a) <= Reach && x < (a + z) / 2) return Part.Lo; if (Math.Abs(x - z) <= Reach) return Part.Hi; return x > a && x < z ? Part.Body : Part.New;
    }
    JsonNode? Under(Windows.Foundation.Point p) { spotUnder = null; if (Label(p) is { } l) return l; var q = Hz(p.X); (JsonNode s, double f)? best = null; foreach (var s in signals.Where(s => B(s["on"]) && !B(s["carrier"]))) foreach (var f in Places(s)) if (q > f - 15 && q < f + Width(s) + 15 && (best == null || Width(s) < Width(best.Value.s))) best = (s, f); spotUnder = best?.f; return best?.s; }
    double? spotUnder;
    JsonNode? Label(Windows.Foundation.Point p) => labels.LastOrDefault(l => p.X >= l.x && p.X <= l.x + l.w && p.Y >= l.y && p.Y <= l.y + l.h).s;
    (double, double) Clamp(double a, double b) { var w = Math.Clamp(b - a, Least, hi - lo); a = Math.Clamp(a, lo, hi - w); return (Math.Round(a), Math.Round(a + w)); }

    void Down(object o, PointerRoutedEventArgs e) { var p = e.GetCurrentPoint(this); if (!p.Properties.IsLeftButtonPressed || start.Visibility == Visibility.Visible) return; pressed = CapturePointer(e.Pointer); dragged = false; x0 = p.Position.X; }
    void Move(object o, PointerRoutedEventArgs e)
    {
        var p = e.GetCurrentPoint(this).Position; over = p.X;
        if (!pressed) ProtectedCursor = InputSystemCursor.Create(Label(p) != null ? InputSystemCursorShape.Hand : Where(p.X) switch { Part.Lo or Part.Hi => InputSystemCursorShape.SizeWestEast, Part.Body => InputSystemCursorShape.SizeAll, _ => InputSystemCursorShape.Cross });
        else if (dragged || Math.Abs(p.X - x0) >= 3)
        {
            if (!dragged) { dragged = true; part = Where(x0); at = Hz(x0); from = band ?? (at, at); }
            var now = Hz(p.X); var d = now - at; band = part switch { Part.Lo => Clamp(Math.Min(from.lo + d, from.hi - Least), from.hi), Part.Hi => Clamp(from.lo, Math.Max(from.hi + d, from.lo + Least)), Part.Body => Clamp(from.lo + d, from.hi + d), _ => Clamp(Math.Min(at, now), Math.Max(at, now)) }; Box();
        }
        Pointer();
    }
    void Drop() { dragged = false; if (band is { } b) Do(part == Part.New ? "band" : "bandMove", new JsonObject { ["lo"] = b.lo, ["hi"] = b.hi }); }
    void Up(object o, PointerRoutedEventArgs e)
    {
        if (!pressed) return; Move(o, e); pressed = false; var p = e.GetCurrentPoint(this).Position; var moved = dragged; if (moved) Drop(); ReleasePointerCapture(e.Pointer); if (moved || Label(p) == null && Where(p.X) is Part.Lo or Part.Hi) return;
        var s = Under(p); spot = spotUnder; Do("choose", new JsonObject { ["id"] = s == null ? null : I(s["id"]), ["spot"] = spot }); Chosen?.Invoke(s == null ? null : I(s["id"]));
    }
}

/// Below the waterfall: limits, mode, start and what is being read.
sealed class BandBar
{
    public readonly Border View; readonly TextBox lo, hi; readonly TextBlock wide = Ui.Text("", 13, "Soft"), mode = new(), note = Ui.Text("", 13, "Soft"), text = Ui.Text("", 13, mono: true); readonly DropDownButton menu; readonly Button go, halt, open, close; JsonNode? now; JsonNode[] families = [];
    public BandBar(Action<string> show)
    {
        lo = Ui.Field(70, _ => Edge()); hi = Ui.Field(70, _ => Edge()); foreach (var f in new[] { lo, hi }) f.TextAlignment = TextAlignment.Right; Ui.SayTip(lo, "bandFrom"); Ui.SayTip(hi, "bandTo");
        menu = new DropDownButton { Content = mode, MaxWidth = 230 }; Ui.SayTip(menu, "bandMode"); mode.TextTrimming = TextTrimming.CharacterEllipsis; menu.Click += (_, _) => Menu().ShowAt(menu);
        go = Ui.Button("bandStart", () => Do("bandGo"), "\uE768"); halt = Ui.Button("bandStop", () => Do("bandStop"), "\uE71A"); open = Ui.Button("bandOpen", () => show(now == null ? "texts" : B(now["picture"]) ? "images" : B(now["voiced"]) ? "voice" : "texts")); close = Ui.Flat("\uE711", () => Do("bandClose"), 12); Ui.SayTip(close, "bandClose");
        var g = Ui.Cells("a a", "a * a", (0, 0, Ui.Row(8, lo, Ui.Text("–"), hi, wide, menu, go, halt)), (0, 1, note.With(n => n.Margin = new(10, 0, 10, 0))), (0, 2, Ui.Row(4, open, close))); text.TextWrapping = TextWrapping.Wrap; text.MaxHeight = 80; text.IsTextSelectionEnabled = true; text.Margin = new(0, 6, 0, 0); g.Put(text, 1, 0, 3);
        View = new Border { Padding = new(12, 6, 8, 6), Child = g, Visibility = Visibility.Collapsed };
        On("labels", d => families = L(d["modes"]).ToArray()); On("band", Show); On("state", d => go.IsEnabled = B(d["active"]));
    }
    void Edge() { if (now?["band"] is { } b && double.TryParse(lo.Text, out var x) && double.TryParse(hi.Text, out var y) && (x != D(b["lo"]) || y != D(b["hi"]))) Do("bandMove", new JsonObject { ["lo"] = x, ["hi"] = y }); }
    void Show(JsonNode d)
    {
        now = d; if (!View.Seen(d["band"] != null)) return; var b = d["band"]!; var on = B(d["on"]); lo.Put(Num(D(b["lo"]))); hi.Put(Num(D(b["hi"]))); wide.Text = $"Hz ({Num(D(b["hi"]) - D(b["lo"]))})"; mode.Text = S(d["name"]) is { Length: > 0 } n ? n : T("bandAuto");
        go.Seen(!on); halt.Seen(on); note.Text = S(d["note"]); Ui.Tip(note, note.Text); text.Text = S(d["text"]); text.Seen(text.Text != ""); open.Seen(on && (text.Text != "" || B(d["picture"])));
    }
    /// Every mode that can be imposed: the plausible ones at hand, the others one step further, by family.
    MenuFlyout Menu()
    {
        var m = new MenuFlyout(); var chosen = S(now?["mode"]);
        void Add(IList<MenuFlyoutItemBase> to, string id, string name, string? glyph = null) { var i = new ToggleMenuFlyoutItem { Text = name, IsChecked = id == chosen }; if (glyph != null) i.Icon = Ui.Icon(glyph); i.Click += (_, _) => { if (id != chosen) Do("bandMode", id); }; to.Add(i); }
        Add(m.Items, "", T("bandAuto")); foreach (var l in L(now?["likely"])) Add(m.Items, S(l["mode"]), S(l["name"]), B(l["heard"]) ? "\uE735" : "\uE734"); m.Items.Add(new MenuFlyoutSeparator());
        foreach (var f in families) { var sub = new MenuFlyoutSubItem { Text = S(f["group"]) }; foreach (var n in L(f["names"])) Add(sub.Items, S(n[0]), S(n[1])); m.Items.Add(sub); } return m;
    }
}
