using System.Diagnostics;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using static SDRosetta.Hub;

namespace SDRosetta;

/// The settings, in the same six groups as on the Mac.
sealed class SettingsPanel
{
    public static readonly string[] Names = ["tabGeneral", "tabStation", "tabRig", "tabListen", "tabClips", "tabSpots"];
    public readonly Grid View; readonly SelectorBar tabs = new(); readonly List<ScrollViewer> pages = []; readonly Func<string, Task<string?>> pick; readonly Action receiver; readonly Speech speech; readonly Updater updater;
    public SettingsPanel(Speech s, Updater up, Func<string, Task<string?>> open, Action chooseReceiver)
    {
        speech = s; updater = up; pick = open; receiver = chooseReceiver; var room = new Grid(); foreach (var (n, p) in Names.Zip(new[] { General(), Station(), Rig(), Listen(), Clips(), Spots() })) { var i = new SelectorBarItem(); Say(n, x => i.Text = x); tabs.Items.Add(i); var v = new ScrollViewer { Content = p, Visibility = Visibility.Collapsed }; v.SizeChanged += (_, e) => p.Width = Math.Min(720, e.NewSize.Width); pages.Add(v); room.Children.Add(v); }
        tabs.SelectionChanged += (_, _) => { var k = tabs.Items.IndexOf(tabs.SelectedItem); for (var i = 0; i < pages.Count; i++) pages[i].Seen(i == k); if (k == 2) Do("catLook"); }; tabs.HorizontalAlignment = HorizontalAlignment.Center; View = Ui.Cells("a a *", "*", (0, 0, tabs), (1, 0, Ui.Line()), (2, 0, room)); Turn("tabGeneral");
    }
    public void Turn(string n) => tabs.SelectedItem = tabs.Items[Math.Max(0, Array.IndexOf(Names, n))];

    // MARK: pieces
    static StackPanel Page(params UIElement[] l) => Ui.Column(8, l).With(p => { p.Padding = new(24, 16, 24, 24); });
    /// Lines on one card, each with its name on the left.
    static Border Card(params FrameworkElement[] l) { var c = new StackPanel(); foreach (var e in l) { if (c.Children.Count > 0) c.Children.Add(Ui.Line()); e.Margin = new(16, 9, 16, 9); c.Children.Add(e); } return new Border { Style = Ui.Look("Card"), Child = c }; }
    static Grid Line(string key, FrameworkElement e) { e.HorizontalAlignment = HorizontalAlignment.Right; return Ui.Cells("a", "* a", (0, 0, Ui.Label(key).With(t => { t.TextWrapping = TextWrapping.Wrap; t.Margin = new(0, 0, 12, 0); })), (0, 1, e)).With(g => g.MinHeight = 32); }
    static TextBlock Title(string key) => Ui.Label(key, 14, bold: true).With(t => t.Margin = new(0, 12, 0, 0));
    static void Put(ToggleSwitch t, bool on) { if (t.IsOn != on) t.IsOn = on; }

    StackPanel General()
    {
        var language = Ui.Combo(s => Do("language", s), 200); var look = Ui.Combo(s => Do("look", s), 200); var unknown = Ui.Switch(v => Do("unknown", v));
        On("labels", d => language.Pick(L(d["languages"]).Select(x => new Choice(S(x["id"]), S(x["name"]))), S(d["language"]))); On("setup", d => look.Pick(new[] { ("auto", "lookAuto"), ("light", "lookLight"), ("dark", "lookDark") }.Select(x => new Choice(x.Item1, T(x.Item2))), S(d["look"]))); On("state", d => Put(unknown, B(d["showUnknown"])));
        static void show(string f) { try { Process.Start(new ProcessStartInfo(Path.Combine(AppContext.BaseDirectory, "Licences", f)) { UseShellExecute = true }); } catch (Exception e) when (e is System.ComponentModel.Win32Exception or FileNotFoundException) { } }
        var by = Ui.Text(); var v = typeof(SettingsPanel).Assembly.GetName().Version; Say("madeBy", s => by.Text = $"SDRosetta {v?.Major}.{v?.Minor}, {s}");
        var daily = Ui.Switch(v => updater.Auto = v); daily.IsOn = updater.Auto; var alone = Ui.Switch(v => updater.Silent = v); alone.IsOn = updater.Silent; alone.IsEnabled = updater.Auto; daily.Toggled += (_, _) => alone.IsEnabled = daily.IsOn; var have = Ui.Text(); Say("updHave", _ => have.Text = T("updHave", Updater.Mine)); var look1 = Ui.Button("updLook", () => _ = updater.Look(true));
        return Page(Card(Line("language", language), Line("look", look)), Card(Line("showUnknown", unknown)), Card(Line("updAuto", daily), Line("updQuiet", alone), Ui.Cells("a", "* a", (0, 0, have), (0, 1, look1))), Ui.Note("updNote"), Card(Ui.Cells("a", "* a", (0, 0, by), (0, 1, Ui.Row(8, Ui.Button("creditsButton", () => show("Credits.txt")), Ui.Button("licenseButton", () => show("SDRosetta (GPL 3).txt")))))), Ui.Note("freeSoftware"));
    }
    StackPanel Station()
    {
        TextBox call = Ui.Field(220, s => Do("call", s)), grid = Ui.Field(220, s => Do("grid", s)), rig = Ui.Field(220, s => Do("rig", s)), antenna = Ui.Field(220, s => Do("antenna", s)); call.PlaceholderText = "IK1ABC"; grid.PlaceholderText = "JN45ab"; rig.PlaceholderText = "IC-7300"; Say("antennaHint", s => antenna.PlaceholderText = s);
        TextBlock callIcon = Ui.Text("", 13), callNote = Ui.Text("", 13), gridIcon = Ui.Text("", 13), gridNote = Ui.Text("", 13); static void tell(TextBlock i, TextBlock t, string check, string s) { Ui.Sure(i, check == "good" ? 2 : 0); if (check == "bad") i.Text = "\uE7BA"; i.Seen(check is "good" or "bad"); t.Text = s; i.Style = t.Style = Ui.Look(check == "good" ? "Good" : check == "bad" ? "Warn" : "Soft"); }
        On("setup", d => { call.Put(S(d["call"])); grid.Put(S(d["grid"])); rig.Put(S(d["rig"])); antenna.Put(S(d["antenna"])); tell(callIcon, callNote, S(d["callCheck"]), S(d["callNote"])); tell(gridIcon, gridNote, S(d["gridCheck"]), S(d["gridNote"])); });
        foreach (var (f, k) in new[] { (call, "call"), (grid, "grid") }) f.TextChanged += (_, _) => { if (f.FocusState != FocusState.Unfocused) Do(k, f.Text); };       // checked while typing
        static StackPanel both(TextBox f, TextBlock i, TextBlock t) => Ui.Column(4, f.With(x => x.HorizontalAlignment = HorizontalAlignment.Right), Ui.Row(4, i, t).With(r => r.HorizontalAlignment = HorizontalAlignment.Right));
        return Page(Card(Line("callsign", both(call, callIcon, callNote)), Line("locator", both(grid, gridIcon, gridNote))), Ui.Note("stationNote"), Card(Line("rig", rig), Line("antenna", antenna)));
    }
    StackPanel Rig()
    {
        void Set(string k, JsonNode? v) => Do("cat", new JsonObject { [k] = v }); var on = Ui.Switch(v => Do("catOn", v)); var model = Ui.Combo(s => Set("model", s), 300); var add = Ui.Button("catAdd", async () => { if (await pick(".ini") is { } p) Do("catAdd", new JsonObject { ["path"] = p }); }); var fault = Ui.Text("", 13, "Warn"); fault.TextWrapping = TextWrapping.Wrap;
        var port = Ui.Combo(s => Set("port", s), 220); port.DropDownOpened += (_, _) => Do("catLook"); var baud = Ui.Combo(s => Set("baud", int.Parse(s)), 220); var civ = Ui.Combo(s => Set("address", int.Parse(s)), 220); var stops = Ui.Combo(s => Set("twoStops", s == "2"), 220); var lines = Ui.Switch(v => Set("lines", v)); var host = Ui.Field(220, s => Set("host", s)); host.PlaceholderText = "127.0.0.1:4532"; var icon = Ui.Text("", 14); var word = Ui.Text(); word.TextWrapping = TextWrapping.Wrap;
        var address = Line("catCiv", civ); var serial = Card(Line("catPort", port), Line("catSpeed", baud), address, Line("catStops", stops), Line("catLines", lines)); var serialNote = Ui.Note("catLinesNote"); var net = Card(Line("catHost", host)); var netNote = Ui.Note("catNet"); var state = Card(Line("catState", Ui.Row(6, icon, word)));
        On("cat", d =>
        {
            Put(on, B(d["on"])); var m = S(d["model"]); var kind = S(d["kind"]); if (fault.Seen(S(d["fault"]) != "")) fault.Text = S(d["fault"]); var all = L(d["models"]).ToList();
            model.Pick(all.Select(x => new Choice(S(x["id"]), S(x["name"]).StartsWith(S(x["maker"])) ? S(x["name"]) : $"{S(x["maker"])} {S(x["name"])}")).Prepend(new Choice("", T("choose"))), m); foreach (var e in new UIElement[] { serial, serialNote }) e.Seen(kind == "serial"); foreach (var e in new UIElement[] { net, netNote }) e.Seen(kind == "net"); state.Seen(kind != "" && B(d["on"]));
            var ports = L(d["ports"]).Select(x => new Choice(S(x), S(x))).ToList(); if (S(d["port"]) is { Length: > 0 } q && ports.All(c => c.Id != q)) ports.Add(new(q, q)); port.Pick(ports.Prepend(new Choice("", T("choose"))), S(d["port"]));
            baud.Pick(new[] { 1200, 2400, 4800, 9600, 19200, 38400, 57600, 115200 }.Select(b => new Choice($"{b}", $"{b}")).Prepend(new Choice("0", T("catUsual", I(all.FirstOrDefault(x => S(x["id"]) == m)?["baud"])))), $"{I(d["baud"])}"); if (address.Seen(d["factory"] != null)) civ.Pick(Enumerable.Range(1, 0xDF).Select(a => new Choice($"{a}", a.ToString("X2"))).Prepend(new Choice("0", T("catFactory", I(d["factory"]).ToString("X2")))), $"{I(d["address"])}");
            stops.Pick([new("1", "1"), new("2", "2")], B(d["twoStops"]) ? "2" : "1"); Put(lines, B(d["lines"])); host.Put(S(d["host"])); Ui.Sure(icon, B(d["live"]) ? 2 : 1); if (B(d["failed"])) icon.Text = "\uE7BA"; word.Text = S(d["word"]);
        });
        return Page(Card(Line("catOn", on), Line("catModel", model), Line("catOther", add)), fault, Ui.Note("catNote"), state, serial, serialNote, net, netNote);
    }
    StackPanel Listen()
    {
        var input = Ui.Combo(s => Do("input", s), 300); var channel = Ui.Combo(s => Do("channel", s), 300); ToggleSwitch play = Ui.Switch(v => Do("play", v)), monitor = Ui.Switch(v => Do("monitor", v)), digital = Ui.Switch(v => Do("digital", v)); var volume = new Slider { Minimum = 0, Maximum = 1, StepFrequency = 0.01, Width = 200, IsThumbToolTipEnabled = false }; volume.ValueChanged += (_, e) => Do("volume", e.NewValue); var name = Ui.Text("", 14, "Soft"); name.MaxWidth = 260; var words = Ui.Combo(s => Do("speechUse", s), 220); var help = Ui.Text("", 12, "Soft"); help.TextWrapping = TextWrapping.Wrap; var spoken = Card(Line("speechLanguage", words));
        On("state", d => { var cards = L(d["inputs"]).Select(x => new Choice(S(x["id"]), S(x["name"]))).ToList(); if (cards.All(c => c.Id != S(d["input"]))) cards.Insert(0, new(S(d["input"]), T("choose"))); input.Pick(cards, S(d["input"])); channel.IsEnabled = !B(d["network"]); Put(play, B(d["play"])); Put(monitor, B(d["monitor"])); Put(digital, B(d["digital"])); volume.Value = D(d["volume"]) ?? 0.5; channel.Pick(new[] { "Mix", "Left", "Right" }.Zip(Channels).Select(x => new Choice(x.Second, T("channel" + x.First))), S(d["channel"])); });
        On("tuning", d => { var n = d["network"]!; name.Text = S(n["url"]) == "" ? T("noneChosen") : $"{S(n["name"])} · {S(n["text"])} kHz {S(n["mode"])}"; });
        On("voice", d => { spoken.Seen(speech.Ready); help.Text = T(speech.Ready ? "speechHelp" : "speechGetNote"); words.Pick(L(d["languages"]).Select(x => new Choice(S(x["id"]), S(x["name"]))).Prepend(new Choice("auto", T("speechAuto"))).Append(new Choice("off", T("speechNone"))), S(d["speech"])); });
        Say("monitorHelp", s => { Ui.Tip(play, s); Ui.Tip(monitor, s); }); Say("digitalVoiceHelp", s => Ui.Tip(digital, s));
        return Page(Title("soundCard"), Card(Line("input", input), Line("channel", channel), Line("monitor", play)), Title("kiwiInput"), Card(Line("receiver", Ui.Row(8, name, Ui.Button("chooseReceiver", receiver))), Line("monitor", monitor), Line("digitalVoice", digital), Line("volume", volume)), spoken, help);
    }
    /// As the engine names them: the raw values of `ChannelChoice`.
    static readonly string[] Channels = ["Mix", "Sinistro", "Destro"];
    StackPanel Clips()
    {
        var save = Ui.Switch(v => Do("clips", v)); var most = Ui.Combo(s => Do("clipsMax", double.Parse(s)), 160); var held = Ui.Text("", 14, "Soft");
        On("setup", d => { Put(save, B(d["saveClips"])); most.IsEnabled = B(d["saveClips"]); most.Pick(new[] { 250, 500, 1000, 2000, 5000 }.Select(n => new Choice($"{n}", n < 1000 ? $"{n} MB" : $"{n / 1000} GB")), $"{I(d["clipsMax"])}"); }); On("state", d => held.Text = S(d["clips"]) is { Length: > 0 } c ? c : T("none"));
        return Page(Card(Line("saveClips", save), Line("clipsMax", most)), Ui.Note("clipsNote"), Card(Line("clipsNow", Ui.Row(8, held, Ui.Button("openFolder", () => Do("openClips"))))));
    }
    StackPanel Spots()
    {
        ToggleSwitch on = Ui.Switch(v => Do("report", v)), psk = Ui.Switch(v => Do("reportPsk", v)), wspr = Ui.Switch(v => Do("reportWspr", v)); var missing = Card(Ui.Cells("a", "* a", (0, 0, Ui.Label("spotMissing", 14, "Warn").With(t => t.TextWrapping = TextWrapping.Wrap)), (0, 1, Ui.Button("goStation", () => Turn("tabStation"))))); var noSite = Ui.Label("spotNoSite", 13, "Warn");
        static Grid two(string name, string key, FrameworkElement e) => Ui.Cells("a", "* a", (0, 0, Ui.Column(2, Ui.Text(name), Ui.Note(key))), (0, 1, e)); TextBlock warn = Ui.Text("", 13), a = Ui.Text("", 14), b = Ui.Text("", 14); foreach (var t in new[] { warn, a, b }) t.TextWrapping = TextWrapping.Wrap; Grid pskLine = Ui.Cells("a", "* a", (0, 0, Ui.Text("PSK Reporter")), (0, 1, a)), wsprLine = Ui.Cells("a", "* a", (0, 0, Ui.Text("WSPRnet")), (0, 1, b)); var state = Ui.Column(8, Title("spotState"), Card(warn, pskLine, wsprLine));
        On("setup", d =>
        {
            var o = B(d["spotOn"]); Put(on, o); Put(psk, B(d["spotPsk"])); Put(wspr, B(d["spotWspr"])); psk.IsEnabled = wspr.IsEnabled = o; missing.Seen(o && (S(d["callCheck"]) != "good" || S(d["gridCheck"]) != "good")); noSite.Seen(o && !B(d["spotPsk"]) && !B(d["spotWspr"])); state.Seen(B(d["psk"]?["active"]) || B(d["wspr"]?["active"]));
            var net = B(Last("state")?["network"]); if (warn.Seen(net || !B(d["dial"]))) { warn.Text = T(net ? "spotKiwi" : "spotNoDial"); warn.Style = Ui.Look(net ? "Soft" : "Warn"); } foreach (var (l, t, x) in new[] { (pskLine, a, d["psk"]), (wsprLine, b, d["wspr"]) }) { l.Seen(B(x?["active"])); t.Text = S(x?["text"]) + (S(x?["problem"]) is { Length: > 0 } p ? "\n" + p : ""); }
        });
        return Page(Card(Line("spotOn", on)), noSite, missing, Ui.Note("spotNote"), Title("sites"), Card(two("PSK Reporter", "pskNote", psk), two("WSPRnet", "wsprNote", wspr)), state);
    }
}
