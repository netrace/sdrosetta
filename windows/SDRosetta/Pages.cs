using System.Text.Json.Nodes;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using static SDRosetta.Hub;

namespace SDRosetta;

sealed record Message(string Id, string When, string Snr, string Hz, string Mode, string Text, string From, bool Cq, bool Me, bool Sure, string Land, bool Many) { public string Line => $"{When}  {Snr,3}  {Hz,4}  {Text}"; }

/// FT8 and all the modes that give one message per row.
sealed class MessagesPage
{
    public readonly Grid View; readonly TextBlock modes = Ui.Text("", 13, "Soft"), clock = Ui.Text("", 12, "Soft"), modeName; readonly TextBox find = Ui.Field(140); readonly CheckBox only; readonly Button copy; readonly Rows<Message> rows; readonly Blank blank = new("\uE8FD"); readonly Grid names; bool wspr, any;
    static Grid Line() => Ui.Cells("a", "76 38 50 14 84 *  a").With(g => g.Padding = new(14, 1.5, 14, 1.5));
    public MessagesPage()
    {
        only = Ui.Check("onlyCQ", v => Do("onlyCQ", v)); copy = Ui.Flat("\uE8C8", () => Ui.Copy(string.Join("\r\n", rows!.Items.Select(r => r.Line)))); Ui.SayTip(copy, "copyShown"); Say("search", s => find.PlaceholderText = s); find.TextChanged += (_, _) => Do("find", find.Text);
        rows = new(m => m.Id, () =>
        {
            var g = Line(); for (var i = 0; i < 6; i++) { var t = Ui.Text("", 13, i == 4 ? "Plain" : "Soft", mono: i < 5); if (i is 1 or 2) t.HorizontalAlignment = HorizontalAlignment.Right; g.Put(t, 0, new[] { 0, 1, 2, 4, 5, 6 }[i]); } return g;
        }, (e, m) =>
        {
            var g = (Grid)e; TextBlock t(int i) => (TextBlock)g.Children[i]; t(0).Text = m.When; t(1).Text = m.Snr; t(2).Text = m.Hz; t(3).Text = m.Many ? m.Mode : ""; g.ColumnDefinitions[4].Width = new(m.Many ? 90 : 0);
            t(4).Text = m.Text + (m.Sure ? "" : "   · " + T("uncertain")); t(4).Style = Ui.Look(m.Cq ? "Good" : m.Sure ? "Plain" : "Soft"); t(4).FontWeight = m.Cq || m.Me ? FontWeights.SemiBold : FontWeights.Normal; t(5).Text = m.Land; t(5).FontSize = 12; g.Background = m.Me ? (Brush)Application.Current.Resources["MineBrush"] : null;
        });
        rows.View.RightTapped += (_, e) => { if (Rows<Message>.Under(e, rows.View) is not { } m) return; var f = new MenuFlyout(); f.Items.Add(Ui.Item(T("copyMessage"), () => Ui.Copy(m.Line))); if (m.From != "") f.Items.Add(Ui.Item(T("copyThis", m.From), () => Ui.Copy(m.From))); f.ShowAt(rows.View, e.GetPosition(rows.View)); };
        names = Line(); names.Padding = new(14, 0, 14, 4); modeName = Ui.Label("modeColumn", 12, "Soft"); names.Put(clock, 0, 0); names.Put(Ui.Text("dB", 12, "Soft").With(t => t.HorizontalAlignment = HorizontalAlignment.Right), 0, 1); names.Put(Ui.Text("Hz", 12, "Soft").With(t => t.HorizontalAlignment = HorizontalAlignment.Right), 0, 2); names.Put(modeName, 0, 4); names.Put(Ui.Label("message", 12, "Soft"), 0, 5);
        View = Ui.Cells("a a a *", "*", (0, 0, Ui.Head("messages", modes, find, only, copy)), (1, 0, names), (2, 0, Ui.Line()), (3, 0, rows.View), (3, 0, blank.View)); rows.View.Padding = new(0, 4, 0, 4);
        On("messages", Show); On("state", d => { wspr = B(d["onWspr"]); Empty(); });
    }
    void Empty() { blank.View.Seen(!any); names.Seen(any); copy.IsEnabled = any; blank.Say(T(wspr ? "waitWspr" : "noMessages"), T(wspr ? "waitWsprText" : "noMessagesText")); }
    void Show(JsonNode d)
    {
        any = I(d["total"]) > 0; modes.Text = S(d["modes"]); only.IsChecked = B(d["onlyCQ"]); clock.Text = T(B(d["clock"]) ? "utc" : "fileTime"); var l = L(d["rows"]).ToList(); var many = l.Select(r => S(r["mode"])).Distinct().Count() > 1; names.ColumnDefinitions[4].Width = new(many ? 90 : 0); modeName.Seen(many);
        rows.Show(l.Select(r => new Message(S(r["id"]), S(r["when"]), r["snr"] == null ? "" : I(r["snr"]).ToString("+0;-0;+0"), D(r["hz"]) is { } h && h != 0 ? $"{h:0}" : "", S(r["mode"]), S(r["text"]), S(r["from"]), B(r["cq"]), B(r["me"]), B(r["sure"]), S(r["land"]), many)).ToList(), true); Empty();
    }
}

/// Everything read as running text, the newest first.
sealed class TextsPage
{
    sealed class Block { public readonly TextBlock Mode = Ui.Text("", 14, bold: true), Where = Ui.Text("", 12, "Soft"), Live = Ui.Text("", 12, "Good"), Body = Ui.Text("", 14, mono: true); public readonly StackPanel Facts = Ui.Row(12); public readonly Image Hell = new() { Stretch = Stretch.Fill, HorizontalAlignment = HorizontalAlignment.Right }; public readonly ScrollViewer Paper; public readonly StackPanel View; public Block() { Body.TextWrapping = TextWrapping.Wrap; Body.TextTrimming = TextTrimming.None; Body.IsTextSelectionEnabled = true; var copy = Ui.Flat("\uE8C8", () => Ui.Copy(Body.Text), 13); Ui.Tip(copy, T("copyText")); Paper = Drawing(Hell); View = Ui.Column(5, Ui.Cells("a", "a a a * a", (0, 0, Mode), (0, 1, Where.With(w => w.Margin = new(8, 0, 8, 0))), (0, 2, Live), (0, 4, copy)), Facts, Paper, Body); View.Padding = new(14, 8, 14, 10); } }
    public readonly Grid View; readonly StackPanel list = new(); readonly Dictionary<int, Block> blocks = []; readonly Blank blank = new("\uE8E4"); readonly Button copy; readonly ScrollViewer scroll; bool navtex;
    public static ScrollViewer Drawing(Image i) => new() { HorizontalScrollBarVisibility = ScrollBarVisibility.Auto, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled, HorizontalScrollMode = ScrollMode.Enabled, Content = i, HorizontalAlignment = HorizontalAlignment.Left, Visibility = Visibility.Collapsed };
    /// Feld Hell is read by eye: the drawing is shown, with the latest part in view.
    public static void Draw(ScrollViewer v, Image i, JsonNode? g) { var m = Ui.Hell(g); if (!v.Seen(m != null)) return; i.Source = m; i.Width = m!.PixelWidth * 2; i.Height = m.PixelHeight * 1.1; Ui.Tip(v, T("hellHelp")); v.DispatcherQueue.TryEnqueue(() => v.ChangeView(v.ScrollableWidth, null, null, true)); }
    /// Data read from the text: guesses, the original text is right below.
    public static void Facts(StackPanel p, JsonNode? q) { p.Children.Clear(); foreach (var f in L(q)) p.Children.Add(Ui.Row(4, Ui.Text(S(f[0]), 13, "Soft"), Ui.Text(S(f[1]), 13, bold: true).With(t => t.IsTextSelectionEnabled = true))); p.Seen(p.Children.Count > 0); Ui.Tip(p, T("qsoHelp")); }
    public TextsPage()
    {
        copy = Ui.Flat("\uE8C8", () => Ui.Copy(string.Join("\r\n\r\n", L(Last("texts")).Select(t => $"{t["first"]}  {t["mode"]}  {Num(D(t["hz"]))} Hz\r\n{t["text"]}")))); Ui.SayTip(copy, "copyAll"); scroll = new ScrollViewer { Content = list };
        View = Ui.Cells("a a *", "*", (0, 0, Ui.Head("texts", Ui.Label("textsNote", 13, "Soft"), copy)), (1, 0, Ui.Line()), (2, 0, scroll), (2, 0, blank.View)); On("texts", Show); On("state", d => { navtex = B(d["onNavtex"]); Empty(); });
    }
    void Empty() { blank.View.Seen(blocks.Count == 0); copy.IsEnabled = blocks.Count > 0; blank.Say(T(navtex ? "waitNavtex" : "noTexts"), T(navtex ? "waitNavtexText" : "noTextsText")); }
    void Show(JsonNode d)
    {
        var all = L(d).ToList(); foreach (var gone in blocks.Keys.Where(k => all.All(t => I(t["id"]) != k)).ToList()) { list.Children.Remove(blocks[gone].View); blocks.Remove(gone); }
        var place = 0;
        foreach (var t in Enumerable.Reverse(all))
        {
            var id = I(t["id"]); if (!blocks.TryGetValue(id, out var b)) { blocks[id] = b = new(); b.View.Children.Add(Ui.Line().With(x => x.Margin = new(0, 6, 0, -8))); list.Children.Insert(place, b.View); } else if (list.Children.IndexOf(b.View) is var i && i != place) list.Children.Move((uint)i, (uint)place);
            place++; b.Mode.Text = S(t["mode"]); b.Where.Text = S(t["first"]) + " · " + (t["kHz"] == null ? Num(D(t["hz"])) + " Hz" : Num(D(t["kHz"]), 2) + " kHz") + (B(t["sure"]) ? "" : " · " + T("uncertain")); b.Live.Text = B(t["live"]) ? T("receiving") : ""; Facts(b.Facts, t["qso"]); Draw(b.Paper, b.Hell, t["hell"]); var s = S(t["text"]); if (b.Body.Text != s) b.Body.Text = s; b.Body.Seen(s != "");
        }
        Empty();
    }
}

/// What has been said, written by Whisper on this computer.
sealed class VoicePage
{
    public readonly Grid View; readonly Speech speech; readonly ComboBox use; readonly StackPanel list = Ui.Column(8); readonly ScrollViewer scroll; readonly Blank blank; readonly Button get, copy; readonly TextBlock state = Ui.Text("", 13, "Soft"); bool getting, hearing;
    public VoicePage(Speech s)
    {
        speech = s; use = Ui.Combo(l => Do("speechUse", l), 170); Ui.SayTip(use, "speechHelp"); copy = Ui.Flat("\uE8C8", () => Ui.Copy(Text)); Ui.SayTip(copy, "copyAll"); get = Ui.Button("speechGet", Get, "\uE896", true); get.HorizontalAlignment = HorizontalAlignment.Center; get.Margin = new(0, 8, 0, 0); state.TextWrapping = TextWrapping.Wrap; state.TextAlignment = TextAlignment.Center; blank = new("\uE90A", get, state);
        list.Padding = new(14, 10, 14, 10); scroll = new ScrollViewer { Content = list }; View = Ui.Cells("a a *", "*", (0, 0, Ui.Head("voice", Ui.Label("voiceNote", 13, "Soft"), use, copy)), (1, 0, Ui.Line()), (2, 0, scroll), (2, 0, blank.View));
        On("voice", Show); On("state", d => { hearing = B(d["hearing"]); Empty(); });
    }
    public string Text => string.Join("\r\n", L(Last("voice")?["lines"]).Select(x => $"{S(x["when"])}  {S(x["text"])}"));
    public void Empty()
    {
        var off = S(Last("voice")?["speech"]) == "off"; blank.View.Seen(list.Children.Count == 0); copy.IsEnabled = list.Children.Count > 0; use.Seen(speech.Ready); get.Seen(!speech.Ready); state.Seen(!speech.Ready && state.Text != "");
        if (!speech.Ready) blank.Say(T("noSpeech"), T("speechGetNote")); else blank.Say(T(off ? "speechOff" : hearing ? "hearing" : "noVoice"), T(off ? "speechOffText" : "noVoiceText"));
    }
    void Show(JsonNode d)
    {
        use.Pick(L(d["languages"]).Select(x => new Choice(S(x["id"]), S(x["name"]))).Prepend(new Choice("auto", T("speechAuto"))).Append(new Choice("off", T("speechNone"))), S(d["speech"])); var end = Ui.AtEnd(scroll); var l = L(d["lines"]).ToList(); var same = list.Children.Count <= l.Count;
        if (!same) list.Children.Clear();
        for (var i = 0; i < l.Count; i++)
        {
            var id = S(l[i]["id"]); if (i < list.Children.Count && (string)((Grid)list.Children[i]).Tag == id) continue; while (list.Children.Count > i) list.Children.RemoveAt(i);
            var t = Ui.Text(); t.TextWrapping = TextWrapping.Wrap; t.TextTrimming = TextTrimming.None; t.IsTextSelectionEnabled = true; foreach (var w in L(l[i]["words"])) { var r = new Run { Text = S(w[0]) }; if (S(w[1]) != "") r.Foreground = Ui.Ink(140, 140, 140); t.Inlines.Add(r); }
            list.Children.Add(Ui.Cells("a", "64 *", (0, 0, Ui.Text(S(l[i]["when"]), 12, "Soft").With(x => x.VerticalAlignment = VerticalAlignment.Top)), (0, 1, t)).With(g => g.Tag = id));
        }
        Empty(); if (end) scroll.DispatcherQueue.TryEnqueue(() => scroll.ChangeView(null, scroll.ScrollableHeight, null));
    }
    async void Get()
    {
        if (getting) return; getting = true; get.IsEnabled = false; string wrong = "";
        try { await speech.Fetch(n => View.DispatcherQueue.TryEnqueue(() => { if (getting) { state.Text = T("speechGetting", n); state.Seen(true); } })); } catch (Exception e) when (e is IOException or HttpRequestException or TaskCanceledException or UnauthorizedAccessException) { wrong = e.Message; }
        getting = false; get.IsEnabled = true; state.Text = wrong == "" ? "" : T("speechGetFailed", wrong); Empty();
    }
}

/// Pictures from SSTV, weather fax and satellites.
sealed class ImagesPage
{
    public readonly Grid View; readonly TextBlock note = Ui.Text("", 13, "Soft"), coming = Ui.Text("", 12, "Soft"); readonly Image big = new() { Stretch = Stretch.Uniform, Margin = new(12) }; readonly ProgressBar bar = new() { Minimum = 0 }; readonly StackPanel strip = Ui.Row(8), going; readonly ScrollViewer strips; readonly Blank blank = new("\uE8B9"); readonly Button copy, save; readonly Dictionary<int, WriteableBitmap?> all = []; int? picked;
    public ImagesPage(Func<string, string, Task<string?>> ask)
    {
        copy = Ui.Flat("\uE8C8", async () => { if (Current is { } m) await Png.Copy(m); }); Ui.SayTip(copy, "copyImage"); save = Ui.Button("saveImage", async () => { if (Current is { } m && await ask("SDRosetta", ".png") is { } f) await Png.Save(m, f); });
        going = Ui.Column(4, coming, bar); going.Margin = new(14, 0, 14, 8); strips = new ScrollViewer { Content = strip, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled, HorizontalScrollMode = ScrollMode.Enabled, Padding = new(8) };
        View = Ui.Cells("a a * a a", "*", (0, 0, Ui.Head("images", note, copy, save)), (1, 0, Ui.Line()), (2, 0, big), (2, 0, blank.View), (3, 0, going), (4, 0, strips)); On("images", _ => Show()); Say(() => blank.Say(T("noImages"), T("noImagesText")));
    }
    List<JsonNode> List => L(Last("images")?["list"]).ToList();
    JsonNode? Now => List is var l ? l.FirstOrDefault(x => I(x["id"]) == picked) ?? l.LastOrDefault() : null;
    WriteableBitmap? Current => Now is { } p ? all.GetValueOrDefault(I(p["id"])) : null;
    public void Paint(int id, int w, int h, byte[] px) { all.TryGetValue(id, out var m); var was = m; Ui.Pour(ref m, w, h, px); all[id] = m; if (was != m) Show(); }
    void Show()
    {
        var l = List; foreach (var gone in all.Keys.Where(k => l.All(x => I(x["id"]) != k)).ToList()) if (l.Count > 0 || Last("images") != null) all.Remove(gone); var p = Now; blank.View.Seen(p == null); copy.IsEnabled = save.IsEnabled = p != null; save.Seen(p != null); copy.Seen(p != null);
        note.Text = p == null ? "" : S(p["mode"]) + (p["kHz"] == null ? "" : " · " + Num(D(p["kHz"]), 1) + " kHz") + " · " + S(p["when"]); big.Source = Current; if (p != null) AutomationProperties.SetName(big, T("imageLabel", S(p["mode"]), S(p["when"])));
        if (going.Seen(p != null && !B(p["done"]))) { bar.Maximum = Math.Max(1, I(p!["height"])); bar.Value = Math.Min(I(p["rows"]), I(p["height"])); coming.Text = T("arriving", I(p["rows"]), I(p["height"])); }
        strip.Children.Clear(); if (strips.Seen(l.Count > 1)) foreach (var x in Enumerable.Reverse(l)) { var id = I(x["id"]); var b = new Button { Width = 92, Height = 66, Padding = new(2), BorderThickness = new(2), Content = new Image { Source = all.GetValueOrDefault(id), Stretch = Stretch.Uniform } }; if (id == I(p!["id"])) b.BorderBrush = (Brush)Application.Current.Resources["AccentFillColorDefaultBrush"]; b.Click += (_, _) => { picked = id == I(l[^1]["id"]) ? null : id; Show(); }; Ui.Tip(b, $"{x["mode"]} {x["when"]}"); strip.Children.Add(b); }
    }
}

/// One signal: how sure it is, where it stands, what else it could be.
sealed class SignalPage
{
    public readonly Grid View; readonly Grid head, facts = Ui.Cells("", "a *"); readonly TextBlock title = Ui.Text("", 15, bold: true), note = Ui.Text("", 13, "Soft"), sure = Ui.Text(), what = Ui.Text(), usually = Ui.Text("", 13, "Soft"), text = Ui.Text("", 14, mono: true), likelyNote; readonly StackPanel body, qso = Ui.Row(12), speak, likely; readonly ToggleSwitch digital; readonly Image hell = new() { Stretch = Stretch.Fill }; readonly ScrollViewer paper, scroll; readonly Button see; readonly Wrap chips = new() { Gap = 6 }; readonly Blank blank = new("\uE9D9"); readonly Expander more = new(); readonly StackPanel open; readonly TextBlock moreTitle; int? id; bool active; string home = "", chipKey = "";
    public SignalPage(Action<string> show)
    {
        var from = Ui.Button("bandFrom1", () => Do("band", new JsonObject { ["id"] = id }), "\uE8AB"); Ui.SayTip(from, "bandFromHelp"); var name = Ui.Button("nameSignal", () => { if (Now is { } s) Fall.Naming(s); }, "\uE8EC"); Ui.SayTip(name, "nameHelp");
        head = Ui.Cells("40", "a * a", (0, 0, title), (0, 1, note.With(n => n.Margin = new(10, 0, 10, 0))), (0, 2, Ui.Row(8, from, name))); head.Padding = new(14, 0, 10, 0); facts.ColumnSpacing = 18; facts.RowSpacing = 6;
        digital = Ui.Switch(v => Do("digital", v)); speak = Ui.Row(8, digital, Ui.Label("digitalVoice")); Say("digitalVoiceHelp", s => Ui.Tip(speak, s)); see = new Button(); see.Click += (_, _) => show(home); paper = TextsPage.Drawing(hell); foreach (var t in new[] { what, usually, text }) { t.TextWrapping = TextWrapping.Wrap; t.TextTrimming = TextTrimming.None; } text.IsTextSelectionEnabled = true; Say("usuallyHelp", s => Ui.Tip(usually, s));
        likelyNote = Ui.Note("likelyNote"); moreTitle = Ui.Label("likelyTitle", 14, "Soft"); open = Ui.Column(6, moreTitle); likely = Ui.Column(6, chips, likelyNote); Say("likelyTitle", s => more.Header = s); more.MaxWidth = 600; more.HorizontalAlignment = HorizontalAlignment.Left;
        body = Ui.Column(14, Ui.Row(8, sure, what), facts, speak, usually, qso, paper, text, see, open, more); body.Padding = new(14); scroll = new ScrollViewer { Content = body }; View = Ui.Cells("a a *", "*", (0, 0, head), (1, 0, Ui.Line()), (2, 0, scroll), (2, 0, blank.View)); Say(() => blank.Say(T("signalGone"), T("signalGoneText")));
        On("signals", _ => Show()); On("state", d => { active = B(d["active"]); digital.IsOn = B(d["digital"]); Show(); }); On("band", _ => Show());
    }
    JsonNode? Now => L(Last("signals")).FirstOrDefault(s => I(s["id"]) == id);
    public void Show(int? i) { if (id != i) { id = i; chipKey = ""; } Show(); }
    void Show()
    {
        if (id == null) return; var s = Now; blank.View.Seen(s == null); head.Seen(s != null); scroll.Seen(s != null); if (s == null) return;
        title.Text = S(s["mode"]); note.Text = S(s["name"]) is { Length: > 0 } n ? T("yourName", n) : ""; Ui.Sure(sure, I(s["sure"])); what.Text = string.Join(" · ", new[] { S(s["label"]), S(s["detail"]) }.Where(x => x != ""));
        facts.Children.Clear(); facts.RowDefinitions.Clear(); void fact(string k, string v) { facts.RowDefinitions.Add(new() { Height = GridLength.Auto }); facts.Put(Ui.Text(k, 14, "Soft"), facts.RowDefinitions.Count - 1, 0); facts.Put(Ui.Text(v).With(t => t.IsTextSelectionEnabled = true), facts.RowDefinitions.Count - 1, 1); }
        fact(T("center"), Num(D(s["center"])) + " Hz"); if (s["kHz"] != null) fact(T("onAir"), Num(D(s["kHz"]), 2) + " kHz"); fact(T("width"), Num(Math.Max(1, (D(s["hi"]) ?? 0) - (D(s["lo"]) ?? 0))) + " Hz"); if (D(s["snr"]) is { } r) fact("SNR", $"{r:+0;-0;+0} dB {T("in25k")}"); if (I(s["count"]) > 1) fact(T("stationsHeard"), S(s["count"])); fact(T("lastHeard"), B(s["on"]) ? T("now") : S(s["ago"]));
        speak.Seen(B(s["speaks"])); if (usually.Seen(S(s["usually"]) != "")) usually.Text = T("usually", S(s["usually"])); TextsPage.Facts(qso, s["qso"]); TextsPage.Draw(paper, hell, s["hell"]); var x = S(s["text"]); if (text.Text != x) text.Text = x; text.Seen(x != "");
        home = S(s["home"]); if (see.Seen(home != "")) see.Content = T(home switch { "messages" => "seeMessages", "texts" => "seeTexts", "voice" => "seeVoice", "images" => "seeImages", _ => "seePlanes" });
        // sure of the mode: the others stay at hand but out of the way
        var l = L(s["likely"]).ToList(); var certain = I(s["sure"]) == 2; if (likely.Parent is StackPanel o) o.Children.Remove(likely); else more.Content = null; if (certain) more.Content = likely; else open.Children.Add(likely); open.Seen(l.Count > 0 && !certain); more.Seen(l.Count > 0 && certain);
        var band = Last("band"); var on = B(band?["on"]) ? S(band?["mode"]) : ""; var key = $"{active}|{on}|{T("listen")}|" + string.Join(",", l.Select(k => S(k["mode"]) + B(k["heard"]))); if (key == chipKey) return; chipKey = key; chips.Children.Clear();
        foreach (var k in l) { var m = S(k["mode"]); var b = new Button { Content = Ui.Row(6, Ui.Icon(on == m ? "\uE71A" : B(k["heard"]) ? "\uE735" : "\uE734", 12), new TextBlock { Text = S(k["name"]) }), IsEnabled = active }; if (on == m) b.Style = Ui.Look("AccentButtonStyle"); b.Click += (_, _) => { if (on == m) Do("bandStop"); else Do("attempt", new JsonObject { ["id"] = id, ["text"] = m }); }; Ui.Tip(b, T(B(k["heard"]) ? "likelyHeard" : "likelyWidth")); chips.Children.Add(b); }
    }
}
