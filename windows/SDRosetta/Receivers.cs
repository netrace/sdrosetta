using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Windows.System;
using static SDRosetta.Hub;

namespace SDRosetta;

sealed record Receiver(string Url, string Name, string Under, string Right, bool Full, string Note, bool On);

/// The receiver in use, and the lists where another can be chosen: over the Internet, or a stick.
sealed class ReceiverPanel
{
    static readonly string[] Kinds = ["KiwiSDR", "OpenWebRX", "RTL-SDR"];
    public readonly Grid View; readonly TextBlock name = Ui.Text("", 15, bold: true), state = Ui.Text("", 13, "Soft"), ppm = Ui.Text("", 13), span = Ui.Text("", 13, "Soft"), share = Ui.Text("", 12, "Soft"), foot = Ui.Text("", 12, "Soft"), none; readonly Button listen, stop, change, use, refresh, dial; readonly ToggleSwitch sound; readonly Slider volume = new() { Minimum = 0, Maximum = 1, StepFrequency = 0.01, Width = 130, VerticalAlignment = VerticalAlignment.Center, IsThumbToolTipEnabled = false }; readonly ComboBox bands, gain; readonly StackPanel stick, open; readonly Segments kind = new(); readonly TextBox find = Ui.Field(double.NaN); readonly Rows<Receiver> rows; readonly ProgressRing busy = new() { Width = 28, Height = 28, IsActive = false }; int error; string typed = "", better = "";
    public ReceiverPanel(Action close)
    {
        listen = Ui.Button("listen", () => { Do("listen"); close(); }, "\uE768", true); stop = Ui.Button("stop", () => Do("stop"), "\uE71A"); sound = Ui.Switch(v => Do("monitor", v)); Ui.SayTip(sound, "monitorHelp"); volume.ValueChanged += (_, e) => Do("volume", e.NewValue); Ui.SayTip(volume, "volume"); state.TextWrapping = share.TextWrapping = foot.TextWrapping = TextWrapping.Wrap;
        gain = Ui.Combo(s => Do("gain", s == "" ? new JsonObject() : new JsonObject { ["value"] = double.Parse(s, System.Globalization.CultureInfo.InvariantCulture) })); Ui.SayTip(gain, "gainHelp"); stick = Ui.Row(8, gain, Ui.Flat("\uE738", () => Do("ppm", error - 1), 12), ppm, Ui.Flat("\uE710", () => Do("ppm", error + 1), 12)); Say("crystalHelp", s => Ui.Tip(ppm, s));
        bands = Ui.Combo(s => Do("profile", s), 260); change = new Button(); change.Click += (_, _) => Do("profile", better); open = Ui.Column(6, Ui.Row(8, Ui.Label("band"), bands, span), change, share);
        kind.Chosen += k => Do("servers", k); refresh = Ui.Flat("\uE72C", () => Do("servers", new JsonObject { ["text"] = S(Last("servers")?["kind"]), ["on"] = true })); Ui.SayTip(refresh, "refreshList");
        find.HorizontalAlignment = HorizontalAlignment.Stretch; find.TextChanged += (_, _) => Do("search", find.Text); find.KeyDown += (_, e) => { if (e.Key == VirtualKey.Enter) Use(); }; use = new Button(); use.Click += (_, _) => Use(); dial = Ui.Button("dialUse", Use); none = Ui.Label("noStick", 14, "Soft");
        rows = new(r => r.Url, () => Ui.Cells("a", "26 * a", (0, 0, Ui.Text("", 16)), (0, 1, Ui.Column(0, Ui.Text("", 14), Ui.Text("", 12, "Soft"))), (0, 2, Ui.Column(0, Ui.Text("", 13).With(t => t.HorizontalAlignment = HorizontalAlignment.Right), Ui.Text("", 12, "Soft").With(t => t.HorizontalAlignment = HorizontalAlignment.Right)))).With(g => g.Padding = new(8, 5, 8, 6)), (e, r) =>
        {
            var g = (Grid)e; TextBlock t(int i, int j) => (TextBlock)((StackPanel)g.Children[i]).Children[j]; var i = (TextBlock)g.Children[0]; i.FontFamily = (Microsoft.UI.Xaml.Media.FontFamily)Application.Current.Resources["SymbolThemeFontFamily"]; i.Text = r.On ? "\uEC61" : "\uEA3A"; i.Style = Ui.Look(r.On ? "Accent" : "Dim");
            t(1, 0).Text = r.Name; t(1, 1).Text = r.Under; t(1, 1).Seen(r.Under != ""); t(2, 0).Text = r.Right; t(2, 0).Style = Ui.Look(r.Full ? "Warn" : "Plain"); t(2, 1).Text = r.Note; t(2, 1).Seen(r.Note != ""); Ui.Tip(g, r.Name);
        });
        rows.View.SelectionMode = ListViewSelectionMode.None; rows.View.IsItemClickEnabled = true; rows.View.ItemClick += (_, e) => { var r = (Receiver)e.ClickedItem; if (S(Last("servers")?["kind"]) == "RTL-SDR") Do("stick", r.Url); else Do("server", new JsonObject { ["text"] = r.Url, ["name"] = r.Name }); };
        var head = Ui.Cells("a", "* a", (0, 0, Ui.Column(2, name, state)), (0, 1, Ui.Row(0, listen, stop))); View = Ui.Cells("a a a a a a a a * a", "*", (0, 0, head), (1, 0, Ui.Row(12, sound.With(s => s.Margin = new(0)), Ui.Label("monitor"), volume)), (2, 0, open), (3, 0, stick), (4, 0, Ui.Line()), (5, 0, kind.View), (6, 0, Ui.Cells("a", "* a a", (0, 0, find), (0, 1, dial), (0, 2, refresh))), (7, 0, use), (8, 0, rows.View), (8, 0, busy), (8, 0, none), (9, 0, foot));
        View.RowSpacing = 10; View.Padding = new(4); View.Width = 560; View.Height = 560; none.VerticalAlignment = VerticalAlignment.Top;
        On("servers", List); On("tuning", d => Current(d["network"]!)); On("state", d => { sound.IsOn = B(d["monitor"]); volume.Value = D(d["volume"]) ?? 0.5; volume.IsEnabled = sound.IsOn; var on = B(d["listening"]) && B(d["network"]); stop.Seen(on); listen.Seen(!on); listen.IsEnabled = B(d["network"]) && B(Last("tuning")?["network"]?["ready"]); });
    }
    public void Opened() { var k = S(Last("tuning")?["network"]?["kind"]); Do("servers", Kinds.Contains(k) ? k : "KiwiSDR"); find.Focus(FocusState.Programmatic); }
    void Use() { if (typed == "") return; Do("server", new JsonObject { ["text"] = typed, ["name"] = Uri.TryCreate(typed, UriKind.Absolute, out var u) && u.Host != "" ? u.Host : typed }); }
    static string Mhz(JsonNode? k) => ((D(k) ?? 0) / 1000).ToString("0.###", Culture);
    void Current(JsonNode n)
    {
        var url = S(n["url"]); var k = S(n["kind"]); name.Text = url == "" ? T("chooseReceiver") : S(n["name"]); var s = S(n["now"]); var shut = s != "" && B(n["closed"]); state.Text = url == "" ? "" : shut ? char.ToUpper(s[0]) + s[1..] : s == "" ? k : k + " · " + s; state.Style = Ui.Look(shut ? "Warn" : "Soft"); listen.IsEnabled = B(n["ready"]) && B(Last("state")?["network"]);
        if (stick.Seen(k == "RTL-SDR")) { gain.Pick(TuneBar.Gains(), TuneBar.Gain(n)); error = I(n["ppm"]); ppm.Text = T("crystal", error); }
        if (!open.Seen(k == "OpenWebRX")) return; var b = n["band"]; bands.Seen(b != null); if (b == null) { span.Text = ""; change.Seen(false); share.Text = T("bandLater"); share.Style = Ui.Look("Soft"); return; }
        bands.Pick(L(b["profiles"]).Select(p => new Choice(S(p["id"]), (D(p["hi"]) ?? 0) > 0 ? $"{S(p["name"])} · {Mhz(p["lo"])}–{Mhz(p["hi"])} MHz" : S(p["name"]))), S(b["active"])); span.Text = $"{Mhz(b["lo"])}–{Mhz(b["hi"])} MHz"; span.Style = Ui.Look(B(b["holds"]) ? "Soft" : "Warn");
        better = S(b["better"]); if (change.Seen(better != "")) change.Content = T("bandSwitch", S(L(b["profiles"]).FirstOrDefault(p => S(p["id"]) == better)?["name"])); var others = I(b["clients"]) - 1; share.Text = others > 0 ? T("bandShared", others) : T("bandAlone"); share.Style = Ui.Look(others > 0 ? "Warn" : "Soft");
    }
    void List(JsonNode d)
    {
        var k = S(d["kind"]); kind.Show(Kinds, k); var st = k == "RTL-SDR"; find.PlaceholderText = T(st ? "tcpAddress" : "searchReceiver"); find.Put(S(d["search"])); typed = S(d["typed"]); dial.Seen(st); dial.IsEnabled = typed != ""; if (use.Seen(!st && typed != "")) use.Content = T("useAddress", typed);
        var load = B(d["loading"]); busy.IsActive = load; busy.Seen(load); rows.View.Seen(!load); refresh.IsEnabled = !load; rows.Show(L(d["list"]).Select(r => new Receiver(S(r["url"]), S(r["name"]), S(r["under"]), S(r["right"]), B(r["full"]), S(r["note"]), B(r["on"]))).ToList());
        var n = I(d["count"]); none.Seen(st && n == 0); foot.Text = S(d["error"]) is { Length: > 0 } e ? e : load ? T("loadingList") : st ? T("stickNote") + " " + T("stickDriver") : (n == 1 ? T("oneReceiver") : T("manyReceivers", n)) + " " + T(k == "KiwiSDR" ? "receiversNote" : "openNote"); foot.Style = Ui.Look(S(d["error"]) != "" ? "Warn" : "Soft");
    }
}
