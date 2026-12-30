using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Text.Json.Nodes;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;

namespace SDRosetta;

sealed record SignalRow(int Id, string Mode, string Hz, string KHz, string Sure, string Note, string Heard);
sealed record MessageRow(string Id, string When, string Snr, string Hz, string Mode, string Text, FontWeight Weight);
sealed record StationRow(string Id, bool Logged, string Call, string Mode, string KHz, int Times);
sealed record KnownRow(string Id, string Title, string KHz, string Mode, string Group, double Shade);
sealed record ReceiverRow(string Url, string Name, string Note);
sealed record Choice(string Id, string Name) { public override string ToString() => Name; }

/// The window only shows what the engine says and tells it what the user does: it decides nothing by itself.
sealed class MainWindow : Window
{
    const string Network = "kiwisdr";
    readonly Engine engine = new(); readonly Sound sound = new(); readonly Fall fall = new(); readonly Speech speech;
    readonly Dictionary<string, string> words = []; readonly List<Action> say = [];       // what to write again when the language changes
    JsonObject state = [], tuning = []; bool filling; string known = ""; readonly DispatcherTimer watch = new() { Interval = TimeSpan.FromSeconds(3) };

    readonly Button listen = new() { MinWidth = 96, FontWeight = FontWeights.SemiBold }, receiver = new(), down = new() { Content = "−" }, up = new() { Content = "+" }, record = new();
    readonly ComboBox input = new() { Width = 260 }, mode = new() { Width = 84 }; readonly TextBox frequency = new() { Width = 120, FontFamily = new("Consolas"), FontSize = 16 };
    readonly TextBlock kHz = Plain("kHz"), status = Plain(""), meterText = Plain(""); readonly ToggleButton hear = new() { Content = "🔊" }; readonly Slider volume = new() { Width = 100, Maximum = 1 }; readonly ProgressBar meter = new() { Width = 110, Height = 8, Minimum = -100, Maximum = 0 };
    readonly ListBox tabs = new() { BorderThickness = new(0), Background = Brushes.Transparent, Margin = new(0, 0, 0, 4) }; readonly Grid pages = new(); readonly Table signals = new(), messages = new() { SelectionMode = SelectionMode.Extended }, stations = new(); readonly StackPanel texts = new(); readonly TextBox planes = Mono(); readonly ListBox pictures = new() { Width = 170 }; readonly Image picture = new() { Stretch = Stretch.Uniform };
    readonly Dictionary<int, WriteableBitmap> images = []; readonly Dictionary<int, (TextBlock head, TextBox body)> blocks = [];
    readonly Border bandBar = new() { Padding = new(8), Visibility = Visibility.Collapsed }; readonly TextBlock bandWhere = Plain(""), bandState = Plain(""); readonly ComboBox bandMode = new() { Width = 170 }; readonly Button bandGo = new(), bandClose = new() { Content = "✕" }; readonly TextBox bandText = Mono();
    readonly CheckBox onlyCQ = new(), unknown = new(), clips = new(), report = new(), digital = new(); readonly TextBox call = new() { Width = 140 }, grid = new() { Width = 140 }; readonly ComboBox language = new() { Width = 160 }, look = new() { Width = 160 }; readonly TextBlock bookTitle = new() { FontWeight = FontWeights.SemiBold, Margin = new(10, 4, 0, 4) }; readonly Dictionary<string, JsonNode> last = [];      // what was said last, to be shown again in another language
    readonly TextBox voice = Mono(); readonly ComboBox speechUse = new() { Width = 200 }; readonly Button speechGet = new() { HorizontalAlignment = HorizontalAlignment.Left }; readonly TextBlock speechNote = new() { TextWrapping = TextWrapping.Wrap, Opacity = 0.7, Margin = new(0, 8, 0, 0) };
    Receivers? receivers;

    static TextBlock Plain(string s) => new() { Text = s, VerticalAlignment = VerticalAlignment.Center };
    static TextBox Mono() => new() { IsReadOnly = true, FontFamily = new("Consolas"), FontSize = 13, TextWrapping = TextWrapping.Wrap, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, BorderThickness = new(0) };
    public string T(string k) => words.GetValueOrDefault(k, k);
    /// Writes a text now and whenever the language changes.
    public void Say(string k, Action<string> put) { void f() => put(T(k)); say.Add(f); f(); }

    public MainWindow()
    {
        Title = "SDRosetta"; Width = 1280; Height = 820; MinWidth = 900; MinHeight = 560; speech = new Speech(engine); Content = Build(); Wire();
        engine.Section += (s, d) => Dispatcher.BeginInvoke(() => Take(s, d));
        engine.Fall += (w, h, p) => Dispatcher.BeginInvoke(() => fall.Show(w, h, p));
        engine.Picture += (id, w, h, rows, p) => Dispatcher.BeginInvoke(() => Paint(id, w, h, p));
        engine.Sound += sound.Play;
        engine.Died += again => Dispatcher.BeginInvoke(() => { sound.Stop(); known = ""; if (again) { Devices(); speech.Offer(); } else status.Text = "engine.exe ✕"; });
        sound.Heard += (r, c, x) => engine.Heard(r, c, x); sound.Fault += t => engine.Do("fault", t);
        try { engine.Start(Program.Trial ? "--trial" : ""); } catch (System.ComponentModel.Win32Exception e) { MessageBox.Show("engine.exe: " + e.Message, "SDRosetta"); Environment.Exit(1); }
        speech.Offer(); Devices(); watch.Tick += (_, _) => Devices(); watch.Start();
        if (Program.Option("--language") is { } l) engine.Do("language", l);
        if (Program.Option("--look") is { } k) engine.Do("look", k);
        if (Program.Option("--file") is { } f && Program.Option("--model") == null) engine.Do("open", new JsonObject { ["path"] = Path.GetFullPath(f) });
        if (Program.Option("--photos") is { } p) Loaded += (_, _) => Photos(p);       // not before: only then what follows a wait comes back to this thread
        Closed += (_, _) => { watch.Stop(); sound.Dispose(); engine.Close(); };
    }
    /// The sound cards, told to the engine when they change.
    void Devices()
    {
        var (l, usual) = sound.Inputs(); var now = string.Join("|", l.Select(d => d.id)) + "#" + usual; if (now == known) return; known = now;
        engine.Do("inputs", new JsonObject { ["usual"] = usual, ["list"] = new JsonArray(l.Select(d => (JsonNode)new JsonObject { ["id"] = d.id, ["name"] = d.name }).ToArray()) });
    }

    // MARK: layout
    static StackPanel Row(params UIElement[] l) { var p = new StackPanel { Orientation = Orientation.Horizontal }; foreach (var e in l) { if (e is FrameworkElement f) { f.Margin = new(0, 0, 8, 0); f.VerticalAlignment = VerticalAlignment.Center; } p.Children.Add(e); } return p; }
    static DockPanel Dock(UIElement top, UIElement rest) { var p = new DockPanel(); DockPanel.SetDock(top, System.Windows.Controls.Dock.Top); p.Children.Add(top); p.Children.Add(rest); return p; }
    void Column(Table v, string key, string path, double w, bool bold = false, bool right = false, string? weight = null, string? shade = null) { var c = v.Column(path, w, bold, right, weight, shade); if (key != "") Say(key, s => c.Text = s); }
    /// A page and its name in the row above; `empty`: what is said while there is nothing to show.
    void Page(string key, UIElement e, string? empty = null)
    {
        var name = new TextBlock(); Say(key, s => name.Text = s); var t = new ListBoxItem { Content = name, Name = key, Padding = new(12, 6, 12, 6) }; var g = new Grid { Visibility = Visibility.Collapsed }; g.Children.Add(e); t.Tag = g; pages.Children.Add(g); tabs.Items.Add(t);
        if (empty == null) return;
        var a = new TextBlock { FontWeight = FontWeights.SemiBold, FontSize = 16, HorizontalAlignment = HorizontalAlignment.Center }; var b = new TextBlock { TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center, Opacity = 0.7, Margin = new(0, 6, 0, 0) };
        Say(empty, s => a.Text = s); Say(empty + "Text", s => b.Text = s); var hint = new StackPanel { MaxWidth = 460, Margin = new(20), VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center, IsHitTestVisible = false }; hint.Children.Add(a); hint.Children.Add(b); g.Children.Add(hint); hints[key] = hint;
    }
    readonly Dictionary<string, UIElement> hints = [];
    void Hint(string page, bool on) => hints[page].Visibility = on ? Visibility.Visible : Visibility.Collapsed;

    UIElement Build()
    {
        var bar = new WrapPanel { Margin = new(10, 10, 10, 6) };
        foreach (var r in new[] { Row(listen, input, receiver), Row(frequency, kHz, mode, down, up), Row(hear, volume, meter, meterText, record) }) { r.Margin = new(0, 0, 14, 4); bar.Children.Add(r); }
        Say("chooseReceiver", s => receiver.Content = s); Say("stepDown", s => down.ToolTip = s); Say("stepUp", s => up.ToolTip = s); Say("frequency", s => frequency.ToolTip = s); Say("recordHelp", s => record.ToolTip = s); Say("volume", s => volume.ToolTip = s); Say("monitorHelp", s => hear.ToolTip = s); Say("levelHelp", s => meter.ToolTip = s);

        Say("bandClose", s => bandClose.ToolTip = s); bandText.MaxHeight = 90;
        bandBar.Child = Dock(Row(bandWhere, bandMode, bandGo, bandClose, bandState), bandText);

        Column(signals, "mode", "Mode", 140, true); Column(signals, "center", "Hz", 60, right: true); Column(signals, "frequency", "KHz", 80, right: true); Column(signals, "sureColumn", "Sure", 84); Column(signals, "lastHeard", "Heard", 90); Column(signals, "message", "Note", 0);
        Column(messages, "utc", "When", 76); Column(messages, "snr", "Snr", 40, right: true); Column(messages, "hz", "Hz", 50, right: true); Column(messages, "mode", "Mode", 90); Column(messages, "message", "Text", 0, weight: "Weight"); messages.FontFamily = new("Consolas");
        Say("onlyCQ", s => onlyCQ.Content = s); onlyCQ.Margin = new(8);
        Say("showUnknown", s => unknown.Content = s); unknown.Margin = new(8);
        Page("signals", Dock(unknown, signals.Whole)); Page("messages", Dock(onlyCQ, messages.Whole), "noMessages");
        texts.Margin = new(10); Page("texts", new ScrollViewer { Content = texts, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }, "noTexts");
        var vt = new StackPanel { Margin = new(8) }; vt.Children.Add(speechUse); speechUse.HorizontalAlignment = HorizontalAlignment.Left; vt.Children.Add(speechGet); vt.Children.Add(speechNote); Page("voice", Dock(vt, voice)); speechGet.Click += (_, _) => GetSpeech(); say.Add(SpeechState);
        speechUse.SelectionChanged += (_, _) => { if (!filling && speechUse.SelectedItem is Choice c) engine.Do("speechUse", c.Id); };
        Page("planes", planes);
        var save = new Button { HorizontalAlignment = HorizontalAlignment.Left, Margin = new(8) }; Say("saveImage", s => save.Content = s); save.Click += (_, _) => SavePicture();
        var im = new DockPanel(); DockPanel.SetDock(pictures, System.Windows.Controls.Dock.Left); im.Children.Add(pictures); im.Children.Add(Dock(save, picture)); Page("images", im, "noImages");
        Page("known", Known()); Page("tabRig", Rig()); Page("setup", Setup());
        var across = new FrameworkElementFactory(typeof(WrapPanel)); tabs.ItemsPanel = new ItemsPanelTemplate(across); ScrollViewer.SetHorizontalScrollBarVisibility(tabs, ScrollBarVisibility.Disabled); ScrollViewer.SetVerticalScrollBarVisibility(tabs, ScrollBarVisibility.Disabled);
        tabs.SelectionChanged += (_, _) => { foreach (ListBoxItem t in tabs.Items) ((UIElement)t.Tag).Visibility = t.IsSelected ? Visibility.Visible : Visibility.Collapsed; }; tabs.SelectedIndex = 0;

        var tick = new FrameworkElementFactory(typeof(CheckBox)); tick.SetBinding(ToggleButton.IsCheckedProperty, new Binding("Logged") { Mode = BindingMode.OneWay }); tick.SetValue(MinWidthProperty, 0.0);
        tick.AddHandler(ButtonBase.ClickEvent, new RoutedEventHandler((o, _) => { if (o is CheckBox { DataContext: StationRow r } c) engine.Do("logged", new JsonObject { ["id"] = r.Id, ["on"] = c.IsChecked == true }); }));
        stations.Column(tick, 28).Text = "✓";
        Column(stations, "callsign", "Call", 88, true); Column(stations, "mode", "Mode", 62); Column(stations, "frequency", "KHz", 70, right: true); Column(stations, "times", "Times", 0, right: true);
        var adif = new Button { Margin = new(0, 6, 8, 0) }; Say("exportShort", s => adif.Content = s); Say("exportHelp", s => adif.ToolTip = s); adif.Click += (_, _) => Export("adif", "Log.adi", "ADIF|*.adi");
        var drop = new Button { Margin = new(0, 6, 8, 0) }; Say("remove", s => drop.Content = s); drop.Click += (_, _) => { if (stations.SelectedItem is StationRow r) engine.Do("forget", new JsonObject { ["id"] = r.Id }); };
        var side = new DockPanel { Margin = new(6) }; var feet = Row(adif, drop); DockPanel.SetDock(feet, System.Windows.Controls.Dock.Bottom); DockPanel.SetDock(bookTitle, System.Windows.Controls.Dock.Top); side.Children.Add(bookTitle); side.Children.Add(feet); side.Children.Add(stations.Whole); Say("stations", s => bookTitle.Text = s);

        var g = new Grid { Margin = new(10, 0, 10, 0) };
        g.RowDefinitions.Add(new() { Height = new(2, GridUnitType.Star), MinHeight = 140 }); g.RowDefinitions.Add(new() { Height = GridLength.Auto }); g.RowDefinitions.Add(new() { Height = GridLength.Auto }); g.RowDefinitions.Add(new() { Height = new(3, GridUnitType.Star), MinHeight = 160 }); g.RowDefinitions.Insert(3, new() { Height = GridLength.Auto });
        g.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) }); g.ColumnDefinitions.Add(new() { Width = GridLength.Auto }); g.ColumnDefinitions.Add(new() { Width = new(360), MinWidth = 200 });
        void Put(UIElement e, int r, int c, int span = 1) { Grid.SetRow(e, r); Grid.SetColumn(e, c); Grid.SetColumnSpan(e, span); g.Children.Add(e); }
        Put(fall, 0, 0, 3); Put(bandBar, 1, 0, 3); Put(new GridSplitter { Height = 6, HorizontalAlignment = HorizontalAlignment.Stretch, VerticalAlignment = VerticalAlignment.Center, Background = Brushes.Transparent, ResizeBehavior = GridResizeBehavior.PreviousAndNext }, 2, 0, 3);
        Put(tabs, 3, 0, 3); Put(pages, 4, 0); Put(new GridSplitter { Width = 6, HorizontalAlignment = HorizontalAlignment.Center, Background = Brushes.Transparent }, 4, 1); Put(side, 4, 2);
        var foot = new Border { Padding = new(12, 6, 12, 8), Child = status }; var all = new DockPanel(); DockPanel.SetDock(bar, System.Windows.Controls.Dock.Top); DockPanel.SetDock(foot, System.Windows.Controls.Dock.Bottom); all.Children.Add(bar); all.Children.Add(foot); all.Children.Add(g); return all;
    }
    UIElement Setup()
    {
        var p = new StackPanel { Margin = new(14) };
        void Line(string key, UIElement e) { var t = new TextBlock { Width = 190, VerticalAlignment = VerticalAlignment.Center }; Say(key, s => t.Text = s); var r = Row(t, e); r.Margin = new(0, 0, 0, 10); p.Children.Add(r); }
        Line("callsign", call); Line("locator", grid); Line("language", language); Line("look", look);
        Say("spotOn", s => report.Content = s); Say("saveClips", s => clips.Content = s); Say("digitalVoice", s => digital.Content = s);
        foreach (var c in new[] { report, clips, digital }) { c.Margin = new(0, 0, 0, 8); p.Children.Add(c); }
        var open = new Button(); Say("menuOpen", s => open.Content = s); open.Click += (_, _) => { var d = new OpenFileDialog { Filter = "WAV|*.wav" }; if (d.ShowDialog(this) == true) engine.Do("open", new JsonObject { ["path"] = d.FileName }); };
        var save = new Button(); Say("menuSave", s => save.Content = s); save.Click += (_, _) => Export("export", T("signals") + ".txt", "TXT|*.txt");
        var clear = new Button(); Say("menuClear", s => clear.Content = s); clear.Click += (_, _) => engine.Do("clear");
        var records = new Button(); Say("menuRecords", s => records.Content = s); records.Click += (_, _) => engine.Do("records");
        var r2 = new WrapPanel { Margin = new(0, 10, 0, 14) }; foreach (var b in new[] { open, save, clear, records }) { b.Margin = new(0, 0, 8, 8); r2.Children.Add(b); } p.Children.Add(r2);
        var by = new TextBlock { TextWrapping = TextWrapping.Wrap, Opacity = 0.7 }; Say("freeSoftware", s => by.Text = "SDRosetta · IU2VTP\n" + s); p.Children.Add(by);
        return new ScrollViewer { Content = p, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
    }

    void SpeechState()
    {
        speechGet.Content = T("speechGet"); speechGet.Visibility = speech.Ready ? Visibility.Collapsed : Visibility.Visible; speechUse.Visibility = speech.Ready ? Visibility.Visible : Visibility.Collapsed; if (speechGet.IsEnabled) speechNote.Text = T("speechGetNote");
    }
    async void GetSpeech()
    {
        speechGet.IsEnabled = false; string? wrong = null;
        try { await speech.Fetch(n => Dispatcher.BeginInvoke(() => { if (!speechGet.IsEnabled) speechNote.Text = T("speechGetting").Replace("%@", n.ToString()); })); }
        catch (Exception e) when (e is IOException or HttpRequestException or TaskCanceledException or UnauthorizedAccessException) { wrong = e.Message; }
        speechGet.IsEnabled = true; SpeechState(); if (wrong != null) speechNote.Text = T("speechGetFailed").Replace("%@", wrong);
    }
    readonly Table knownList = new(); readonly TextBox knownFind = new() { Width = 220 }; readonly ComboBox knownGroup = new() { Width = 190 }; readonly CheckBox knownNow = new(); readonly TextBlock knownCount = Plain("");
    UIElement Known()
    {
        Column(knownList, "", "Title", 0, true, shade: "Shade"); Column(knownList, "frequency", "KHz", 90, right: true, shade: "Shade"); Column(knownList, "mode", "Mode", 60, shade: "Shade"); Column(knownList, "", "Group", 150, shade: "Shade");
        Say("knownSearch", s => knownFind.ToolTip = s); Say("knownNow", s => knownNow.Content = s); Say("knownNowHelp", s => knownNow.ToolTip = s);
        var tune = new Button(); void label() { var k = knownList.SelectedItem as KnownRow; tune.IsEnabled = k != null; var w = T("knownTune").Split("%@"); tune.Content = k != null && w.Length == 3 ? w[0] + k.KHz + w[1] + k.Mode + w[2] : w[0].Trim(); }
        say.Add(label); label(); knownList.SelectionChanged += (_, _) => label(); void go() { if (knownList.SelectedItem is KnownRow r) engine.Do("knownGo", r.Id); }
        void ask() { if (!filling) engine.Do("known", new JsonObject { ["text"] = knownFind.Text, ["group"] = (knownGroup.SelectedItem as Choice)?.Id, ["on"] = knownNow.IsChecked == true }); }
        tune.Click += (_, _) => go(); knownList.MouseDoubleClick += (_, _) => go(); knownFind.TextChanged += (_, _) => ask(); knownGroup.SelectionChanged += (_, _) => ask(); knownNow.Click += (_, _) => ask();
        var top = new WrapPanel { Margin = new(8, 4, 8, 4) }; foreach (var e in new FrameworkElement[] { knownFind, knownGroup, tune, knownNow, knownCount }) { e.Margin = new(0, 0, 8, 4); e.VerticalAlignment = VerticalAlignment.Center; top.Children.Add(e); } return Dock(top, knownList.Whole);
    }
    readonly CheckBox catOn = new(), catLines = new(), catStops = new() { Content = "2 stop" }; readonly ComboBox catModel = new() { Width = 260 }, catPort = new() { Width = 160 }, catBaud = new() { Width = 160 }; readonly TextBox catHost = new() { Width = 200 }, catCiv = new() { Width = 90 }; readonly TextBlock catWord = Plain(""); readonly StackPanel catSerial = new(), catNet = new();
    UIElement Rig()
    {
        var p = new StackPanel { Margin = new(14), MaxWidth = 700, HorizontalAlignment = HorizontalAlignment.Left };
        void Line(StackPanel to, string key, UIElement e) { var t = new TextBlock { Width = 170, VerticalAlignment = VerticalAlignment.Center }; Say(key, s => t.Text = s); var r = Row(t, e); r.Margin = new(0, 0, 0, 10); to.Children.Add(r); }
        TextBlock Note(string key) { var t = new TextBlock { TextWrapping = TextWrapping.Wrap, Opacity = 0.7, Margin = new(0, 0, 0, 12) }; Say(key, s => t.Text = s); return t; }
        Say("catOn", s => catOn.Content = s); catOn.Margin = new(0, 0, 0, 10); p.Children.Add(catOn); Line(p, "catState", catWord); Line(p, "catModel", catModel);
        var add = new Button { Margin = new(0, 0, 0, 12) }; Say("catAdd", s => add.Content = s); p.Children.Add(add); p.Children.Add(Note("catNote"));
        Line(catSerial, "catPort", catPort); Line(catSerial, "catSpeed", catBaud); Line(catSerial, "catCiv", catCiv); Say("catLines", s => catLines.Content = s); catSerial.Children.Add(catStops); catSerial.Children.Add(catLines); catSerial.Children.Add(Note("catLinesNote")); p.Children.Add(catSerial);
        Line(catNet, "catHost", catHost); catNet.Children.Add(Note("catNet")); p.Children.Add(catNet);
        void Set(string k, JsonNode? v) { if (!filling) engine.Do("cat", new JsonObject { [k] = v }); }
        catOn.Click += (_, _) => engine.Do("catOn", catOn.IsChecked == true); catModel.SelectionChanged += (_, _) => { if (catModel.SelectedItem is Choice c) Set("model", c.Id); }; catPort.SelectionChanged += (_, _) => { if (catPort.SelectedItem is Choice c) Set("port", c.Id); };
        catPort.DropDownOpened += (_, _) => engine.Do("catLook"); catBaud.SelectionChanged += (_, _) => { if (catBaud.SelectedItem is Choice c) Set("baud", int.Parse(c.Id)); }; catLines.Click += (_, _) => Set("lines", catLines.IsChecked == true); catStops.Click += (_, _) => Set("twoStops", catStops.IsChecked == true);
        catHost.LostKeyboardFocus += (_, _) => Set("host", catHost.Text); catCiv.LostKeyboardFocus += (_, _) => { if (int.TryParse(catCiv.Text, System.Globalization.NumberStyles.HexNumber, null, out var n)) Set("address", n); };
        add.Click += (_, _) => { var d = new OpenFileDialog { Filter = "OmniRig|*.ini" }; if (d.ShowDialog(this) == true) engine.Do("catAdd", new JsonObject { ["path"] = d.FileName }); };
        return new ScrollViewer { Content = p, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
    }
    void ShowRig(JsonNode d)
    {
        catOn.IsChecked = B(d["on"]); catWord.Text = S(d["fault"]) is { Length: > 0 } f ? f : S(d["word"]); var net = S(d["kind"]) == "net"; catNet.Visibility = net ? Visibility.Visible : Visibility.Collapsed; catSerial.Visibility = net ? Visibility.Collapsed : Visibility.Visible;
        Pick(catModel, d["models"]!.AsArray().Select(m => new Choice(S(m!["id"]), S(m["name"]).StartsWith(S(m["maker"])) ? S(m["name"]) : $"{S(m["maker"])} {S(m["name"])}")).Prepend(new Choice("", T("choose"))), S(d["model"]));
        var ports = d["ports"]!.AsArray().Select(x => new Choice(S(x), S(x))).ToList(); if (S(d["port"]) is { Length: > 0 } q && ports.All(c => c.Id != q)) ports.Add(new(q, q)); Pick(catPort, ports, S(d["port"]));
        var usual = d["models"]!.AsArray().FirstOrDefault(m => S(m!["id"]) == S(d["model"]))?["baud"]; Pick(catBaud, new[] { 1200, 2400, 4800, 9600, 19200, 38400, 57600, 115200 }.Select(b => new Choice(b.ToString(), b.ToString())).Prepend(new Choice("0", T("catUsual").Replace("%@", S(usual)))), S(d["baud"]));
        catLines.IsChecked = B(d["lines"]); catStops.IsChecked = B(d["twoStops"]); if (!catHost.IsKeyboardFocused) catHost.Text = S(d["host"]); if (!catCiv.IsKeyboardFocused) catCiv.Text = ((int?)d["address"] is { } a && a != 0 ? a : (int?)d["factory"] ?? 0).ToString("X2");
    }

    // MARK: what the user does
    void Wire()
    {
        listen.Click += (_, _) => engine.Do((bool?)state["active"] == true ? "stop" : "listen");
        input.SelectionChanged += (_, _) => { if (!filling && input.SelectedItem is Choice c) engine.Do("input", c.Id); };
        receiver.Click += (_, _) => { receivers ??= new Receivers(this, engine) { Owner = this }; receivers.Closed += (_, _) => receivers = null; receivers.Show(); receivers.Activate(); };
        frequency.KeyDown += (_, e) => { if (e.Key == Key.Enter) { engine.Do("frequency", frequency.Text); frequency.SelectAll(); e.Handled = true; } };
        frequency.LostKeyboardFocus += (_, _) => Dial(); frequency.MouseWheel += (_, e) => Step(Math.Sign(e.Delta)); fall.Steps += Step;
        mode.SelectionChanged += (_, _) => { if (!filling && mode.SelectedItem is string s) engine.Do("mode", new JsonObject { ["mode"] = s }); };
        down.Click += (_, _) => Step(-1); up.Click += (_, _) => Step(1); record.Click += (_, _) => engine.Do("record");
        hear.Click += (_, _) => engine.Do("sound", hear.IsChecked == true); volume.ValueChanged += (_, _) => { if (!filling) engine.Do("volume", new JsonObject { ["value"] = volume.Value }); };
        fall.Chosen += id => engine.Do("choose", new JsonObject { ["id"] = id }); fall.Picked += (a, b) => engine.Do("band", new JsonObject { ["lo"] = a, ["hi"] = b });
        signals.SelectionChanged += (_, _) => { if (!filling && signals.SelectedItem is SignalRow r) engine.Do("choose", new JsonObject { ["id"] = r.Id }); };
        signals.MouseDoubleClick += (_, _) => { if (signals.SelectedItem is SignalRow r) engine.Do("band", new JsonObject { ["id"] = r.Id }); };
        bandGo.Click += (_, _) => engine.Do(bandGo.Tag is true ? "bandStop" : "bandGo"); bandClose.Click += (_, _) => engine.Do("bandClose");
        bandMode.SelectionChanged += (_, _) => { if (!filling && bandMode.SelectedItem is Choice c) engine.Do("bandMode", c.Id); };
        onlyCQ.Click += (_, _) => engine.Do("onlyCQ", onlyCQ.IsChecked == true); unknown.Click += (_, _) => engine.Do("unknown", unknown.IsChecked == true); clips.Click += (_, _) => engine.Do("clips", clips.IsChecked == true);
        report.Click += (_, _) => engine.Do("report", report.IsChecked == true); digital.Click += (_, _) => engine.Do("digital", digital.IsChecked == true);
        call.LostKeyboardFocus += (_, _) => engine.Do("call", call.Text); grid.LostKeyboardFocus += (_, _) => engine.Do("grid", grid.Text);
        language.SelectionChanged += (_, _) => { if (!filling && language.SelectedItem is Choice c) engine.Do("language", c.Id); }; look.SelectionChanged += (_, _) => { if (!filling && look.SelectedItem is Choice c) engine.Do("look", c.Id); };
        pictures.SelectionChanged += (_, _) => { if (pictures.SelectedItem is Choice c) picture.Source = images.GetValueOrDefault(int.Parse(c.Id)); };
        messages.CommandBindings.Add(new(ApplicationCommands.Copy, (_, _) => Clipboard.SetText(string.Join("\r\n", messages.SelectedItems.OfType<MessageRow>().Select(r => $"{r.When}  {r.Snr,4}  {r.Hz,5}  {r.Mode}  {r.Text}")))));
    }
    void Step(int n) => engine.Do("step", new JsonObject { ["value"] = n });
    void Export(string what, string name, string filter) { var d = new SaveFileDialog { FileName = name, Filter = filter }; if (d.ShowDialog(this) == true) engine.Do(what, new JsonObject { ["path"] = d.FileName }); }
    void SavePicture() { if (picture.Source is not BitmapSource s) return; var d = new SaveFileDialog { FileName = "SDRosetta.png", Filter = "PNG|*.png" }; if (d.ShowDialog(this) == true) Png(s, d.FileName); }
    static void Png(BitmapSource s, string to) { var e = new PngBitmapEncoder(); e.Frames.Add(BitmapFrame.Create(s)); using var f = File.Create(to); e.Save(f); }

    // MARK: what the engine says
    static string S(JsonNode? n) => n?.ToString() ?? "";
    static bool B(JsonNode? n) => (bool?)n == true;
    static string Number(JsonNode? n, string f = "0") => n == null ? "" : ((double)n).ToString(f);
    void Fill(Action f) { filling = true; try { f(); } finally { filling = false; } }
    void Pick(ComboBox c, IEnumerable<Choice> l, string id) { var a = l.ToList(); if (c.ItemsSource is not List<Choice> old || !old.SequenceEqual(a)) c.ItemsSource = a; c.SelectedItem = a.FirstOrDefault(x => x.Id == id); }

    void Take(string section, JsonNode? d)
    {
        if (section == "capture") { if (S(d!["id"]) is { Length: > 0 } id) sound.Start(id); else sound.Stop(); return; }
        if (section == "servers") { receivers?.Take(d!.AsObject()); return; }
        if (d == null) return; Fill(() => Show(section, d));
        if (section is "known" or "cat" or "voice" or "look" or "band" or "stations" or "signals" or "texts") last[section] = d; else if (section == "labels") foreach (var (k, v) in last.ToList()) Fill(() => Show(k, v));      // written again with the new words
    }
    void Show(string section, JsonNode d)
    {
        switch (section)
        {
            case "labels":
                words.Clear(); foreach (var (k, v) in d["text"]!.AsObject()) words[k] = System.Text.RegularExpressions.Regex.Replace(S(v), @"\bMac\b", "computer");      // some texts were written for the Mac
                words["snr"] = "dB"; words["hz"] = "Hz"; words["times"] = "×"; words["sureColumn"] = "";
                say.ForEach(f => f()); Pick(language, d["languages"]!.AsArray().Select(x => new Choice(S(x!["id"]), S(x["name"]))), S(d["language"])); State(); break;
            case "state": state = d.AsObject(); State(); break;
            case "tuning": tuning = d.AsObject(); if (mode.ItemsSource == null) mode.ItemsSource = d["modes"]!.AsArray().Select(S).ToList(); if (!frequency.IsKeyboardFocused) Dial(); mode.SelectedItem = S(Now?["mode"]); break;
            case "meter": meter.Value = (double?)d["level"] ?? -100; meterText.Text = B(state["network"]) && B(state["linked"]) && d["smeter"] is { } sm ? $"{Number(sm)} dBm" : ""; break;
            case "signals": Signals(d.AsArray()); break;
            case "messages":
                var end = Scroll(messages); messages.ItemsSource = d["rows"]!.AsArray().Select(r => new MessageRow(S(r!["id"]), S(r["when"]), r["snr"] == null ? "" : ((int)r["snr"]!).ToString("+0;-0;+0"), (double)r["hz"]! == 0 ? "" : Number(r["hz"]), S(r["mode"]), S(r["text"]), B(r["cq"]) || B(r["me"]) ? FontWeights.Bold : FontWeights.Normal)).ToList();
                onlyCQ.IsChecked = B(d["onlyCQ"]); Hint("messages", messages.Items.Count == 0); if (end && messages.Items.Count > 0) messages.ScrollIntoView(messages.Items[^1]); break;
            case "texts": Texts(d.AsArray()); Hint("texts", blocks.Count == 0); break;
            case "planes": planes.Text = string.Join("\r\n\r\n", d["text"]!.AsArray().Select(S)); planes.ScrollToEnd(); break;
            case "images":
                var chosen = (pictures.SelectedItem as Choice)?.Id; var l = d.AsArray().Select(x => new Choice(S(x!["id"]), $"{S(x["when"])}\n{S(x["mode"])}")).ToList();
                foreach (var gone in images.Keys.Where(k => l.All(c => c.Id != k.ToString())).ToList()) images.Remove(gone);
                pictures.ItemsSource = l; pictures.SelectedItem = l.FirstOrDefault(c => c.Id == chosen) ?? l.LastOrDefault(); if (l.Count == 0) picture.Source = null; Hint("images", l.Count == 0); break;
            case "stations":
                var was = (stations.SelectedItem as StationRow)?.Id; var rows = d["rows"]!.AsArray().Select(r => new StationRow(S(r!["id"]), B(r["logged"]), S(r["call"]), S(r["mode"]), Number(r["kHz"], "0.0"), (int)r["times"]!)).ToList();
                stations.ItemsSource = rows; stations.SelectedItem = rows.FirstOrDefault(r => r.Id == was); bookTitle.Text = $"{T("stations")} · {d["total"]}"; break;
            case "voice":
                voice.Text = string.Join("\r\n", d["lines"]!.AsArray().Select(x => $"{S(x!["when"])}  {S(x["text"])}")); voice.ScrollToEnd();
                Pick(speechUse, d["languages"]!.AsArray().Select(x => new Choice(S(x!["id"]), S(x["name"]))).Prepend(new Choice("off", T("speechNone"))).Prepend(new Choice("auto", T("speechAuto"))), S(d["speech"])); break;
            case "band": Band(d); break;
            case "cat": ShowRig(d); break;
            case "known":
                Pick(knownGroup, d["groups"]!.AsArray().Select(x => new Choice(S(x!["id"]), S(x["name"]))).Prepend(new Choice("", T("knownAll"))), S(d["group"])); var kid = (knownList.SelectedItem as KnownRow)?.Id;
                var kl = d["list"]!.AsArray().Select(x => new KnownRow(S(x!["id"]), string.Join(" · ", new[] { S(x["title"]), S(x["place"]), S(x["label"]) }.Where(s => s != "")), S(x["kHz"]), S(x["mode"]), S(x["group"]), B(x["silent"]) ? 0.5 : 1)).ToList();
                knownList.ItemsSource = kl; knownList.SelectedItem = kl.FirstOrDefault(r => r.Id == kid); knownCount.Text = S(d["total"]); break;
            case "setup":
                if (!call.IsKeyboardFocused) call.Text = S(d["call"]); if (!grid.IsKeyboardFocused) grid.Text = S(d["grid"]); report.IsChecked = B(d["spotOn"]); clips.IsChecked = B(d["saveClips"]); Look(S(d["look"])); break;
            case "look": Look(S(d["look"])); break;
            case "show": try { Process.Start("explorer.exe", B(d["file"]) ? $"/select,\"{d["path"]}\"" : $"\"{d["path"]}\""); } catch (System.ComponentModel.Win32Exception) { } break;
            case "raise": Activate(); break;
            case "awake": SetThreadExecutionState(B(d["on"]) ? 0x80000001 : 0x80000000); break;
        }
    }
    [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint f);
    void Look(string l)
    {
        Pick(look, new[] { ("auto", "lookAuto"), ("light", "lookLight"), ("dark", "lookDark") }.Select(x => new Choice(x.Item1, T(x.Item2))), l);
        var t = l == "dark" ? ThemeMode.Dark : l == "light" ? ThemeMode.Light : ThemeMode.System; if (Application.Current.ThemeMode != t) Application.Current.ThemeMode = t;
    }
    JsonNode? Now => tuning[B(state["network"]) ? "network" : "radio"];
    void Dial() { if (Now is { } n) { frequency.Text = S(n["text"]); frequency.Foreground = B(n["bad"]) ? Brushes.IndianRed : SystemColors.ControlTextBrush; if (!B(n["bad"])) frequency.ClearValue(ForegroundProperty); } }
    void State()
    {
        var net = B(state["network"]); var active = B(state["active"]);
        listen.Content = T(active ? "stop" : "listen"); record.Content = "● " + T(B(state["recording"]) ? "recordStop" : "record"); record.IsEnabled = active;
        var l = (state["inputs"]?.AsArray() ?? []).Select(x => new Choice(S(x!["id"]), S(x["name"]))).Append(new Choice(Network, T("kiwiInput"))); Pick(input, l, S(state["input"]));
        receiver.Visibility = net ? Visibility.Visible : Visibility.Collapsed; if (net && S(tuning["network"]?["name"]) is { Length: > 0 } n) receiver.Content = n.Length > 40 ? n[..40] + "…" : n;
        hear.IsChecked = B(state["sound"]); digital.IsChecked = B(state["digital"]); unknown.IsChecked = B(state["showUnknown"]); if (!volume.IsMouseCaptureWithin) volume.Value = (double?)state["volume"] ?? 0.5;
        fall.Lo = (double?)state["lo"] ?? 200; fall.Hi = (double?)state["hi"] ?? 3300; fall.Watched = (int?)state["watched"]; var t = state["tuned"]; fall.CarrierKHz = (double?)t?["kHz"]; fall.Lower = S(t?["mode"]) == "LSB"; fall.InvalidateVisual();
        status.Text = S(state["message"]) is { Length: > 0 } m ? m : S(state["file"]) is { Length: > 0 } f ? T("readingFile").Replace("%@", f) : !active ? T("stopped") : net && !B(state["linked"]) ? T("connecting") : $"{T("listening")}{(t == null ? "" : " · " + S(t["label"]))}";
        Dial(); mode.SelectedItem = S(Now?["mode"]);
    }
    void Signals(JsonArray a)
    {
        fall.Signals = a; fall.InvalidateVisual(); var id = (int?)state["watched"];
        var rows = a.OfType<JsonObject>().Select(s => new SignalRow((int)s["id"]!, S(s["name"]) is { Length: > 0 } n ? n : S(s["mode"]) + ((int)s["count"]! > 1 ? $" ×{s["count"]}" : ""), Number(s["center"]), Number(s["kHz"], "0.00"), S(s["label"]), S(s["text"]) is { Length: > 0 } x ? x.ReplaceLineEndings(" ")[^Math.Min(x.ReplaceLineEndings(" ").Length, 90)..] : S(s["detail"]), B(s["on"]) ? T("onAir") : S(s["ago"]))).ToList();
        signals.ItemsSource = rows; signals.SelectedItem = rows.FirstOrDefault(r => r.Id == id);
    }
    void Texts(JsonArray a)
    {
        foreach (var gone in blocks.Keys.Where(k => a.All(t => (int)t!["id"]! != k)).ToList()) { texts.Children.Remove(blocks[gone].head); texts.Children.Remove(blocks[gone].body); blocks.Remove(gone); }
        foreach (var t in a.OfType<JsonObject>())
        {
            var id = (int)t["id"]!;
            if (!blocks.TryGetValue(id, out var b)) { b = (new TextBlock { FontWeight = FontWeights.SemiBold, Margin = new(0, 8, 0, 2) }, Mono()); b.body.MaxHeight = 220; blocks[id] = b; texts.Children.Add(b.head); texts.Children.Add(b.body); }
            b.head.Text = $"{t["mode"]}   {(t["kHz"] == null ? Number(t["hz"]) + " Hz" : Number(t["kHz"], "0.00") + " kHz")}   {t["first"]}{(B(t["sure"]) ? "" : "   · " + T("uncertain"))}";
            var s = S(t["text"]); if (b.body.Text != s) { b.body.Text = s; b.body.ScrollToEnd(); }
        }
    }
    void Band(JsonNode d)
    {
        var b = d["band"]; fall.Band = b == null ? null : ((double)b["lo"]!, (double)b["hi"]!); fall.InvalidateVisual(); bandBar.Visibility = b == null ? Visibility.Collapsed : Visibility.Visible; if (b == null) return;
        var on = B(d["on"]); bandWhere.Text = $"{T("bandLabel")}  {Number(b["lo"])}–{Number(b["hi"])} Hz"; bandGo.Tag = on; bandGo.Content = T(on ? "bandStop" : "bandStart");
        var l = d["likely"]!.AsArray().Select(x => new Choice(S(x!["mode"]), S(x["name"]))).Prepend(new Choice("", T("bandAuto"))).ToList(); if (S(d["mode"]) is { Length: > 0 } m && l.All(c => c.Id != m)) l.Add(new(m, m)); Pick(bandMode, l, S(d["mode"]));
        bandState.Text = !on ? "" : S(d["state"]) == "reading" ? S(d["found"]) : "…"; bandText.Text = S(d["text"]); bandText.Visibility = bandText.Text == "" ? Visibility.Collapsed : Visibility.Visible; bandText.ScrollToEnd();
    }
    void Paint(int id, int w, int h, byte[] px)
    {
        for (var i = 0; i + 3 < px.Length; i += 4) (px[i], px[i + 2]) = (px[i + 2], px[i]);
        if (!images.TryGetValue(id, out var m) || m.PixelWidth != w || m.PixelHeight != h) images[id] = m = new WriteableBitmap(w, h, 96, 96, PixelFormats.Bgr32, null);
        m.WritePixels(new Int32Rect(0, 0, w, h), px, w * 4, 0); if (pictures.SelectedItem is Choice c && c.Id == id.ToString()) picture.Source = m;
    }
    /// True if the list is scrolled to its end: only then it follows what arrives.
    static bool Scroll(DependencyObject o)
    {
        if (o is ScrollViewer v) return v.VerticalOffset >= v.ScrollableHeight - 2;
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++) { var c = VisualTreeHelper.GetChild(o, i); if (c is ScrollViewer || VisualTreeHelper.GetChildrenCount(c) > 0) return Scroll(c); }
        return true;
    }

    // MARK: trials
    async void Photos(string folder)
    {
        Directory.CreateDirectory(folder); if (Program.Option("--model") != null && !speech.Ready) { await speech.Fetch(_ => { }); SpeechState(); } if (Program.Option("--file") is { } f && Program.Option("--model") != null) engine.Do("open", new JsonObject { ["path"] = Path.GetFullPath(f) }); await Task.Delay(TimeSpan.FromSeconds(double.Parse(Program.Option("--when") ?? "30")));
        if (fall.Signals.OfType<JsonObject>().FirstOrDefault(s => (int)s["sure"]! == 2) is { } first) { engine.Do("choose", new JsonObject { ["id"] = (int)first["id"]! }); engine.Do("band", new JsonObject { ["id"] = (int)first["id"]! }); engine.Do("bandGo"); }
        if (knownList.Items.Count > 3) knownList.SelectedIndex = 3; foreach (ListBoxItem t in tabs.Items) { tabs.SelectedItem = t; await Task.Delay(1500); Photo((FrameworkElement)Content, Path.Combine(folder, t.Name + ".png")); }
        if (Program.Option("--model") != null) File.WriteAllText(Path.Combine(folder, "voice.txt"), voice.Text + "\n" + string.Join("\n", ((IEnumerable<StationRow>?)stations.ItemsSource ?? []).Select(r => r.Call)));
        receiver.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent)); await Task.Delay(8000); if (receivers != null) Photo((FrameworkElement)receivers.Content, Path.Combine(folder, "receivers.png")); Close();
    }
    void Photo(FrameworkElement e, string to)
    {
        var b = new RenderTargetBitmap((int)e.ActualWidth, (int)e.ActualHeight, 96, 96, PixelFormats.Pbgra32); var v = new DrawingVisual();
        using (var d = v.RenderOpen()) { d.DrawRectangle(Program.Option("--look") == "dark" ? new SolidColorBrush(Color.FromRgb(32, 32, 32)) : Brushes.WhiteSmoke, null, new Rect(0, 0, b.PixelWidth, b.PixelHeight)); d.DrawRectangle(new VisualBrush(e) { ViewboxUnits = BrushMappingMode.Absolute, Viewbox = new Rect(0, 0, b.PixelWidth, b.PixelHeight) }, null, new Rect(0, 0, b.PixelWidth, b.PixelHeight)); }
        b.Render(v); Png(b, to);
    }
}

/// Internet receivers and sticks: search, choose, or type an address.
sealed class Receivers : Window
{
    readonly Engine engine; readonly MainWindow main; readonly ComboBox kind = new() { Width = 130 }; readonly TextBox search = new() { Width = 260 }; readonly Table list = new(); readonly TextBlock note = new() { TextWrapping = TextWrapping.Wrap, Margin = new(0, 8, 0, 0) }; bool filling; string? typed;
    public Receivers(MainWindow m, Engine e)
    {
        main = m; engine = e; Title = m.T("chooseReceiver"); Width = 720; Height = 520;
        kind.ItemsSource = new[] { "KiwiSDR", "OpenWebRX", "RTL-SDR" }; kind.SelectedIndex = 0; search.ToolTip = m.T("searchReceiver");
        var use = new Button { Content = m.T("choose").Trim('—', ' ') is { Length: > 1 } c ? char.ToUpper(c[0]) + c[1..] : "OK", Margin = new(8, 0, 0, 0) }; var top = new StackPanel { Orientation = Orientation.Horizontal, Margin = new(0, 0, 0, 8) }; search.Margin = new(8, 0, 0, 0); top.Children.Add(kind); top.Children.Add(search); top.Children.Add(use);
        list.Column("Name", 0).Text = m.T("receiver"); list.Column("Note", 90, right: true);
        var p = new DockPanel { Margin = new(12) }; DockPanel.SetDock(top, Dock.Top); DockPanel.SetDock(note, Dock.Bottom); p.Children.Add(top); p.Children.Add(note); p.Children.Add(list.Whole); Content = p; note.Text = m.T("receiversNote");
        kind.SelectionChanged += (_, _) => { if (!filling) engine.Do("servers", (string)kind.SelectedItem); }; search.TextChanged += (_, _) => { if (!filling) engine.Do("search", search.Text); };
        list.MouseDoubleClick += (_, _) => Use(); use.Click += (_, _) => Use(); search.KeyDown += (_, a) => { if (a.Key == Key.Enter) Use(); }; Loaded += (_, _) => { engine.Do("search", ""); engine.Do("servers", "KiwiSDR"); };
    }
    void Use()
    {
        if (list.SelectedItem is ReceiverRow r) engine.Do("server", new JsonObject { ["text"] = r.Url, ["name"] = r.Name }); else if (typed is { } u) engine.Do("server", new JsonObject { ["text"] = u, ["name"] = u }); else return;
        Close();
    }
    public void Take(JsonObject d)
    {
        filling = true; typed = (string?)d["typed"];
        list.ItemsSource = d["list"]!.AsArray().Select(x => new ReceiverRow((string)x!["url"]!, string.Join(" · ", new[] { (string?)x["place"], (string?)x["name"] }.Where(s => !string.IsNullOrEmpty(s))), x["max"] != null ? $"{x["free"]}/{x["max"]}" : x["km"] is { } k ? $"{k} km" : "")).ToList();
        note.Text = (string?)d["error"] ?? ((bool)d["loading"]! ? main.T("loadingList") : typed != null ? $"{main.T("useAddress")} {typed}" : (string?)d["kind"] == "RTL-SDR" ? main.T("stickDriver") : main.T("receiversNote")); filling = false;
    }
}
