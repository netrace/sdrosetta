using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.System;
using static SDRosetta.Hub;

namespace SDRosetta;

/// Tuning, always in sight above the waterfall: the receiver's own controls, or the frequency read on the user's radio when the sound comes from a card.
sealed class TuneBar
{
    public readonly Grid View; readonly Dial far, near; readonly StackPanel left = Ui.Row(8); readonly ComboBox low, high, gain; readonly TextBlock dash = Ui.Text("–"), bad, word = Ui.Text("", 13, "Soft"), title, catIcon = Ui.Text("", 14), rigMode = Ui.Text("", 13, "Soft"); readonly Slider volume; readonly FontIcon centred = Ui.Icon("\uE946"); readonly Button cat; readonly Button known, connect;
    readonly List<DropDownButton> presets = []; readonly DropDownButton shortPresets; JsonNode? now; bool net;

    /// − frequency + kHz, step and mode: the same for a receiver and for a radio.
    sealed class Dial
    {
        public readonly Button Down, Up; public readonly TextBox Text = Ui.Field(130); public readonly TextBlock KHz = Ui.Text("kHz", 14, "Soft"); public readonly ComboBox Step, Mode; public readonly Segments Modes = new(); double rest;
        public Dial(Func<bool> live)
        {
            void move(int n) { if (live()) Do("step", n); }
            Down = Ui.Flat("\uE738", () => move(-1), 12); Up = Ui.Flat("\uE710", () => move(1), 12); Ui.SayTip(Down, "stepDown"); Ui.SayTip(Up, "stepUp"); Text.TextAlignment = TextAlignment.Right; Text.FontSize = 16; Text.FontWeight = Microsoft.UI.Text.FontWeights.SemiBold; Text.Padding = new(8, 3, 8, 4);
            Text.KeyDown += (_, e) => { if (e.Key == VirtualKey.Enter) { Do("frequency", Text.Text); Text.SelectAll(); e.Handled = true; } };
            Text.PreviewKeyDown += (_, e) => { if (e.Key is VirtualKey.Up or VirtualKey.Down) { move(e.Key == VirtualKey.Up ? 1 : -1); e.Handled = true; } };
            Text.AddHandler(UIElement.PointerWheelChangedEvent, new PointerEventHandler((_, e) => { rest += e.GetCurrentPoint(Text).Properties.MouseWheelDelta / 120.0; var n = (int)rest; if (n != 0) { rest -= n; move(Math.Clamp(n, -10, 10)); } e.Handled = true; }), true);
            Step = Ui.Combo(s => Do("stepSize", double.Parse(s, System.Globalization.CultureInfo.InvariantCulture)), 104); Ui.SayTip(Step, "stepHelp"); Mode = Ui.Combo(s => Do("mode", new JsonObject { ["mode"] = s })); Modes.Chosen += s => Do("mode", new JsonObject { ["mode"] = s });
        }
        public void Show(JsonNode d, IEnumerable<string> modes)
        {
            Text.Put(S(d["text"])); var m = S(d["mode"]); var l = modes.ToArray(); Modes.Show(l, m); Mode.Pick(l.Select(x => new Choice(x, x)), m);
            static string id(double v) => v.ToString(System.Globalization.CultureInfo.InvariantCulture); Step.Pick(L(d["steps"]).Select(x => D(x) ?? 1).Select(v => new Choice(id(v), v < 1 ? $"{Math.Round(v * 1000)} Hz" : v.ToString(Culture) + " kHz")), id(D(d["step"]) ?? 1));
        }
    }

    public TuneBar(Action openKnown, Action openRig)
    {
        far = new(() => true); near = new(() => B(now?["radio"]?["live"]));
        low = Ui.Combo(s => Do("low", double.Parse(s))); high = Ui.Combo(s => Do("high", double.Parse(s))); gain = Ui.Combo(s => Do("gain", s == "" ? new JsonObject() : new JsonObject { ["value"] = double.Parse(s, System.Globalization.CultureInfo.InvariantCulture) })); Ui.SayTip(low, "lowCut"); Ui.SayTip(high, "highCut"); Ui.SayTip(gain, "gainHelp");
        volume = new Slider { Minimum = 0, Maximum = 1, StepFrequency = 0.01, Width = 90, VerticalAlignment = VerticalAlignment.Center, IsThumbToolTipEnabled = false }; Ui.SayTip(volume, "volume"); volume.ValueChanged += (_, e) => Do("volume", e.NewValue);
        title = Ui.Label("dialTitle", 14, "Soft"); Say("dialHint", s => { near.Text.PlaceholderText = s; }); Say("freqHelp", s => Ui.Tip(far.Text, s)); Say("dialNote", s => Ui.Tip(near.Text, s)); bad = Ui.Label("dialBad", 13, "Warn");
        cat = new Button { Content = Ui.Row(5, catIcon, Ui.Text("CAT")) }; cat.Click += (_, _) => openRig(); known = Ui.Button("knownOpen", openKnown); connect = Ui.Button("catConnect", openRig); Ui.SayTip(connect, "catNote"); shortPresets = new DropDownButton(); Say("presets", s => shortPresets.Content = s); Say("catMode", s => Ui.Tip(rigMode, s));
        View = Ui.Cells("44", "* a", (0, 0, left), (0, 1, Ui.Row(0, known, connect))); View.Padding = new(12, 0, 12, 0); View.SizeChanged += (_, _) => Fit();
        On("tuning", Show); On("state", d => { net = B(d["network"]); volume.Value = D(d["volume"]) ?? 0.5; volume.IsEnabled = B(d["monitor"]); Fit(); });
    }
    void Show(JsonNode d)
    {
        now = d; var n = d["network"]!; var r = d["radio"]!; far.Show(n, L(d["modes"]).Select(S)); near.Show(r, L(d[B(r["cat"]) ? "modes" : "few"]).Select(S));
        static Choice hz(double v, string unit = "") => new($"{v:0}", $"{v:0}{unit}");
        low.Pick(new[] { 100.0, 200, 300, 500, 800, 1000 }.Select(v => hz(v)), $"{D(n["lo"]):0}"); high.Pick(new[] { 1200.0, 1800, 2400, 2700, 3000, 3200, 3400, 4500 }.Select(v => hz(v, " Hz")), $"{D(n["hi"]):0}");
        gain.Pick(Gains(), Gain(n)); if (L(n["centred"]).Select(S).ToArray() is { Length: 3 } c) Ui.Tip(centred, T("centred", c)); centred.Tag = n["centred"] != null;
        var live = B(r["live"]); Ui.Sure(catIcon, live ? 2 : 1); Ui.Tip(cat, S(r["word"])); word.Text = S(r["word"]); rigMode.Text = S(r["name"]); near.Text.IsEnabled = near.Step.IsEnabled = near.Down.IsEnabled = near.Up.IsEnabled = near.Mode.IsEnabled = !B(r["cat"]) || live; foreach (var b in near.Modes.View.Children.OfType<Control>()) b.IsEnabled = !B(r["cat"]) || live;
        if (presets.Count == 0)
        {
            var all = new MenuFlyout(); foreach (var p in L(d["presets"])) { var b = new DropDownButton { Content = S(p["name"]), Flyout = Preset(p) }; presets.Add(b); var sub = new MenuFlyoutSubItem { Text = S(p["name"]) }; foreach (var i in Preset(p).Items.ToList()) sub.Items.Add(Ui.Item(((MenuFlyoutItem)i).Text, () => Do("preset", (double)i.Tag))); all.Items.Add(sub); } shortPresets.Flyout = all;
        }
        foreach (var b in presets.Append(shortPresets)) b.IsEnabled = !B(r["cat"]) || live; Fit();
    }
    static MenuFlyout Preset(JsonNode p) { var m = new MenuFlyout(); foreach (var k in L(p["kHz"])) { var v = D(k) ?? 0; m.Items.Add(Ui.Item(Num(v, 1) + " kHz", () => Do("preset", v)).With(i => i.Tag = v)); } return m; }
    public static IEnumerable<Choice> Gains() => new[] { 0.9, 7.7, 14.4, 19.7, 25.4, 29.7, 33.8, 38.6, 42.1, 49.6 }.Select(v => new Choice(v.ToString(System.Globalization.CultureInfo.InvariantCulture), Num(v, 1) + " dB")).Prepend(new Choice("", T("gain") + ": " + T("gainAuto")));
    public static string Gain(JsonNode n) => D(n["gain"]) is { } g ? g.ToString(System.Globalization.CultureInfo.InvariantCulture) : "";

    string shape = "";
    /// The arrangement that fits the window: what is less needed goes away first.
    void Fit()
    {
        if (now == null) return; var n = now["network"]!; var r = now["radio"]!; var kind = S(n["kind"]); var m = S(n["mode"]); var rig = B(r["cat"]); var w = View.ActualWidth; var stick = kind == "RTL-SDR";
        var all = net ? stick ? 1240.0 : 1090 : rig ? 1230 : 930; var some = net ? stick ? 1140.0 : 990 : rig ? 950 : 820; var level = w >= all || w == 0; var wide = w >= some || w == 0;
        var filter = kind != "WebSDR" && m is not ("CW" or "NBFM"); List<UIElement> l;
        if (net) { l = [far.Down, far.Text, far.Up, far.KHz, far.Step, wide ? far.Modes.View : far.Mode]; if (filter) { if (m != "AM") { l.Add(low); l.Add(dash); } l.Add(high); } if (stick) l.Add(gain); if (level) l.Add(volume); if (centred.Tag is true) l.Add(centred); }
        else if (rig) { l = [cat, near.Down, near.Text, near.Up, near.KHz, near.Step, wide ? near.Modes.View : near.Mode]; if (rigMode.Text != "") l.Add(rigMode); if (level) l.AddRange(presets); else if (!B(r["live"])) l.Add(word); if (B(r["bad"])) l.Add(bad); }
        else { l = []; if (wide) l.Add(title); l.AddRange([near.Text, near.KHz, near.Modes.View]); if (level) l.AddRange(presets); else l.Add(shortPresets); if (B(r["bad"])) l.Add(bad); }
        connect.Seen(!net && !rig); known.Seen(net || rig); var s = string.Join(",", l.Select(e => e.GetHashCode())); if (s == shape) return; shape = s; left.Children.Clear(); foreach (var e in l) left.Children.Add(e);
    }
}
