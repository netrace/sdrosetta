using System.Text.Json.Nodes;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;
using static SDRosetta.Hub;

namespace SDRosetta;

/// The aircraft log, in the style and language of a cockpit printer: white titles, cyan labels, green data, magenta position, amber warnings.
sealed class PlanesPage
{
    static readonly SolidColorBrush Back = Ui.Ink(5, 8, 8), Dim = Ui.Ink(148, 148, 148), White = Ui.Ink(242, 242, 242), Cyan = Ui.Ink(89, 224, 242), Green = Ui.Ink(82, 237, 107), Magenta = Ui.Ink(250, 133, 250), Amber = Ui.Ink(255, 184, 41);
    static readonly string[] Caution = ["LOGOFF", "LOGON DENIED", "MSG ", "NOTICE", "REPORT TOO", "LAST FREQ"];
    sealed record Entry(string Id, string Top, string Head, string Body);
    sealed record Plane(string Id, string Name, string Flight, string Reg, string Place, string Company, string Age, bool Spoke, bool Only, string Tip);
    public readonly Grid View; readonly TextBlock count = Mono("", Dim), problem = Mono("", Amber); readonly Button only, traffic, ground, clear; readonly Rows<Entry> log; readonly Rows<Plane> fleet; readonly StackPanel stations = Ui.Column(7), none; readonly Grid halves = new(), left, right, planes, towers; readonly Border divider = new() { Background = Dim, Opacity = 0.5 }; double? tuned; bool net; int serial;
    public int Total => serial;

    static TextBlock Mono(string s, Brush ink, bool bold = false) => new() { Text = s, FontFamily = Ui.Mono, FontSize = 12.5, Foreground = ink, FontWeight = bold ? FontWeights.Bold : FontWeights.Normal };
    static Button Key(string s, Brush ink, Action f) { var b = new Button { Content = Mono(s, ink, true), Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), BorderThickness = new(0), Padding = new(4, 2, 4, 2) }; b.Click += (_, _) => f(); return b; }
    static void Name(Button b, string s, Brush ink) { var t = (TextBlock)b.Content; t.Text = s; t.Foreground = ink; }
    public PlanesPage(Func<string, string, Task<string?>> ask)
    {
        only = Key("", Amber, () => Do("airOnly")); traffic = Key("TRAFFIC", White, () => Turn(true)); ground = Key("GND FREQ", Dim, () => Turn(false)); clear = Ui.Button("clearPlanes", () => Do("clearPlanes"));
        var copy = Key("COPY", Cyan, () => Ui.Copy(string.Join("\r\n\r\n", log!.Items.Select(e => $"{e.Top}\r\n{e.Head}\r\n{e.Body.ReplaceLineEndings("\r\n")}\r\nNNNN")))); var save = Key("SAVE", Cyan, async () => { if (await ask("HFDL LOG", ".txt") is { } p) Do("saveAir", new JsonObject { ["path"] = p }); });
        var bar = Ui.Cells("a", "a * a", (0, 0, Ui.Row(14, Mono("HFDL DATALINK", White, true), count, problem)), (0, 2, Ui.Row(8, only, copy, save))); bar.Padding = new(12, 5, 12, 5);
        log = new(e => e.Id, () => new TextBlock { FontFamily = Ui.Mono, FontSize = 12.5, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true, Margin = new(12, 5, 12, 5) }, (e, x) => Print((TextBlock)e, x)); log.View.SelectionMode = ListViewSelectionMode.None;
        none = Ui.Column(4, Mono("NO TRAFFIC", Amber, true), Mono("", Dim), Key("SHOW GND FREQ", Cyan, () => Turn(false))); none.VerticalAlignment = VerticalAlignment.Center; foreach (var c in none.Children.OfType<FrameworkElement>()) c.HorizontalAlignment = HorizontalAlignment.Center;
        fleet = new(p => p.Id, () => new TextBlock { FontFamily = Ui.Mono, FontSize = 12.5 }, (e, p) =>
        {
            var t = (TextBlock)e; t.Inlines.Clear(); void put(string s, int n, Brush b) => t.Inlines.Add(new Run { Text = Cell(s, n), Foreground = b });
            put(p.Flight, 9, p.Spoke ? Green : Dim); put(p.Reg, 9, White); put(p.Place, 13, p.Place == "-----" ? Dim : Magenta); put(p.Company, 15, Green); put(p.Age, 5, Dim); Ui.Tip(t, p.Tip);
        }, (c, p) => c.Background = p.Only ? Ui.Ink(255, 255, 255, 40) : null); fleet.View.SelectionMode = ListViewSelectionMode.None; fleet.View.IsItemClickEnabled = true; fleet.View.ItemClick += (_, e) => { var p = (Plane)e.ClickedItem; Do("airOnly", new JsonObject { ["id"] = p.Only ? null : int.Parse(p.Id) }); };
        planes = Ui.Cells("a *", "*", (0, 0, Mono(Cell("FLIGHT", 9) + Cell("REG", 9) + Cell("PSN", 13) + Cell("OPERATOR", 15) + "SEEN", Cyan)), (1, 0, fleet.View));
        var key = new TextBlock { FontFamily = Ui.Mono, FontSize = 12.5 }; foreach (var (s, b) in new[] { ("ACTIVE", Green), ("  OTHER  ", Dim), ("×N RCVD BY ACFT", Magenta) }) key.Inlines.Add(new Run { Text = s, Foreground = b }); towers = Ui.Cells("a *", "*", (0, 0, key), (1, 0, new ScrollViewer { Content = stations, Margin = new(0, 4, 0, 0) })); towers.Seen(false);
        left = Ui.Cells("*", "*", (0, 0, log.View), (0, 0, none)); right = Ui.Cells("a *", "*", (0, 0, Ui.Row(8, traffic, ground)), (1, 0, planes), (1, 0, towers)); right.RowSpacing = 4; right.Padding = new(10, 6, 0, 0); halves.SizeChanged += (_, _) => Halve(); halves.Children.Add(left); halves.Children.Add(divider); halves.Children.Add(right);
        var panel = Ui.Cells("a a *", "*", (0, 0, bar), (1, 0, new Border { Height = 1, Background = Dim, Opacity = 0.5 }), (2, 0, halves)); panel.Background = Back; panel.RequestedTheme = ElementTheme.Dark;
        View = Ui.Cells("a *", "*", (0, 0, Ui.Head("planes", Ui.Label("planesNote", 13, "Soft"), clear)), (1, 0, panel));
        On("state", d => { net = B(d["network"]); tuned = D(d["tuned"]?["kHz"]); ((TextBlock)none.Children[1]).Text = net ? "SELECT A FREQ IN THE GND FREQ PAGE" : "TUNE THE RADIO TO AN HFDL FREQ, USB"; Towers(); }); On("planes", Show);
    }
    static string Cell(string s, int n) => s.Length >= n ? s[..(n - 1)] + " " : s.PadRight(n);
    static string Age(JsonNode? t) { if (D(t) is not { } v) return ""; var d = Math.Max(0, (long)(DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0 - v)); return d < 60 ? $"{d}S" : d < 3600 ? $"{d / 60}M" : $"{d / 3600}H"; }
    void Turn(bool t) { planes.Seen(t); towers.Seen(!t); Name(traffic, "TRAFFIC", t ? White : Dim); Name(ground, "GND FREQ", t ? Dim : White); }
    /// Side by side, or one above the other in a narrow window.
    void Halve()
    {
        var side = halves.ActualWidth >= 720; if (halves.Tag is bool b && b == side) return; halves.Tag = side; halves.RowDefinitions.Clear(); halves.ColumnDefinitions.Clear();
        for (var i = 0; i < 3; i++) { var z = i == 1 ? new GridLength(1) : i == 2 && side ? new GridLength(390) : new GridLength(i == 0 ? 58 : 42, GridUnitType.Star); if (side) halves.ColumnDefinitions.Add(new() { Width = z }); else halves.RowDefinitions.Add(new() { Height = z }); }
        foreach (var (e, i) in new (FrameworkElement, int)[] { (left, 0), (divider, 1), (right, 2) }) { Grid.SetColumn(e, side ? i : 0); Grid.SetRow(e, side ? 0 : i); }
    }
    static void Print(TextBlock t, Entry e)
    {
        t.Inlines.Clear(); void put(string s, Brush b, bool bold = false) => t.Inlines.Add(new Run { Text = s, Foreground = b, FontWeight = bold ? FontWeights.Bold : FontWeights.Normal }); put(e.Top + "\n", Dim); put(e.Head + "\n", White, true);
        foreach (var s in e.Body.Split('\n'))
        {
            // the first word is the label, set apart from the data by two spaces
            var x = s.Trim(); var pad = s[..(s.Length - s.TrimStart().Length)]; var i = x.IndexOf("  ", StringComparison.Ordinal);
            if (Caution.Any(c => x.StartsWith(c) || x.Contains("  " + c))) put(s, Amber); else if (i < 0) put(s, Green); else { put(pad + x[..i], Cyan); put(x[i..], x.StartsWith("PSN") ? Magenta : Green); } put("\n", Green);
        }
        put("NNNN", Dim);
    }
    void Show(JsonNode d)
    {
        serial = I(d["total"]); count.Text = $"{d["messages"]} MSG  {d["planes"]} ACFT  {d["stations"]} GND STN"; problem.Text = S(d["problem"]); clear.IsEnabled = serial > 0; var o = S(d["only"]); var l = L(d["fleet"]).ToList();
        if (only.Seen(o != "")) Name(only, $"ONLY {S(l.FirstOrDefault(f => S(f["id"]) == o)?["name"])}  ×", Amber);
        log.Show(L(d["log"]).Select(e => new Entry(S(e["id"]), S(e["top"]), S(e["head"]), string.Join("\n", L(e["body"]).Select(S)))).ToList(), true); none.Seen(log.Count == 0);
        static string or(string s) => s == "" ? "-----" : s;
        fleet.Show(l.Select(f => new Plane(S(f["id"]), S(f["name"]), or(S(f["flight"])), or(S(f["reg"])), or(S(f["place"])), or(S(f["company"])), Age(f["last"]), I(f["count"]) > 0, S(f["id"]) == o,
            string.Join("\n", new[] { S(f["icao"]) is { Length: > 0 } a ? "ICAO " + a : "", S(f["country"]), S(f["fix"]) is { Length: > 0 } x ? "PSN AT " + x : "", I(f["count"]) > 0 ? $"{f["count"]} DOWNLINK MSG" : "ONLY ADDRESSED BY GND STN", "CLICK TO SHOW ITS MESSAGES" }.Where(s => s != "")))).ToList());
        Towers();
    }
    string shown = "";
    /// The whole network. A click on a frequency tunes the receiver.
    void Towers()
    {
        var g = Last("planes")?["ground"]; var k = $"{net}{tuned}{g?.ToJsonString()}"; if (k == shown) return; shown = k; stations.Children.Clear();
        foreach (var s in L(g))
        {
            var w = new Wrap { Gap = 2 }; var heard = s["last"] != null;
            foreach (var f in L(s["kHz"]))
            {
                var v = I(f["k"]); var t = new TextBlock { FontFamily = Ui.Mono, FontSize = 12.5, Width = 70 }; t.Inlines.Add(new Run { Text = $"{v}", Foreground = B(f["on"]) ? Green : Dim, TextDecorations = tuned == v ? Windows.UI.Text.TextDecorations.Underline : Windows.UI.Text.TextDecorations.None }); if (I(f["n"]) > 0) t.Inlines.Add(new Run { Text = $"×{f["n"]}", Foreground = Magenta });
                t.Tapped += (_, _) => { if (net) Do("airTune", v); }; Ui.Tip(t, net ? $"TUNE {v} KHZ USB" : "SELECT KIWISDR INPUT TO TUNE"); w.Children.Add(t);
            }
            stations.Children.Add(Ui.Column(1, Mono(Cell(S(s["name"]), 45) + Age(s["last"]), heard ? White : Dim), w));
        }
    }
}
