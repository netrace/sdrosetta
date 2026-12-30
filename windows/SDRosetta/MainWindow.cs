using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.Json.Nodes;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.Windows.Storage.Pickers;
using Windows.System;
using DispatcherQueueTimer = Microsoft.UI.Dispatching.DispatcherQueueTimer;
using static SDRosetta.Hub;

namespace SDRosetta;

/// The window only shows what the engine says and tells it what the user does: it decides nothing by itself. Same places and same names as on the Mac.
sealed partial class MainWindow : Window
{
    const string Network = "kiwisdr", Stick = "stick ";
    static readonly (string id, string title, string icon)[] Pages = [("messages", "messages", "\uE8FD"), ("texts", "texts", "\uE8E4"), ("voice", "voice", "\uE90A"), ("air", "planes", "\uE709"), ("images", "images", "\uE8B9")];
    sealed record Side(string Key, string Kind, string Icon, int Sure, string Title, string Under, string Count, bool Fresh, bool Faint, string Tip);

    readonly Sound sound = new(); readonly Speech speech = new(Core); readonly Updater updater; readonly Fall fall = new(); readonly Grid root, center = new(), work; readonly Rows<Side> side; readonly Dictionary<string, FrameworkElement> pages = [];
    readonly MessagesPage messages = new(); readonly TextsPage texts = new(); readonly VoicePage voice; readonly PlanesPage planes; readonly ImagesPage images; readonly SignalPage signal; readonly StationsPanel stations; readonly BandBar band; readonly TuneBar tune; readonly ReceiverPanel receivers; readonly Flyout receiversOut;
    readonly ComboBox input; readonly Button receiver, listen, stop, record, more; readonly ToggleButton hear, book; readonly TextBlock receiverName = new(), level = Ui.Text("– dB", 11, "Soft"), smeter = Ui.Text("", 13, "Soft"), clock = Ui.Text("", 13), status = Ui.Text("", 13, "Soft"), statusIcon = Ui.Text("", 14, "Soft"); readonly Border bar = new() { Height = 5, CornerRadius = new(2.5), HorizontalAlignment = HorizontalAlignment.Left }; readonly FontIcon dot = Ui.Icon("\uE7C8"); readonly HyperlinkButton ear, recorded; readonly Button clips; readonly Grid title; readonly StackPanel tools, bars; readonly Grip bookGrip;
    readonly DispatcherQueueTimer watch, beat, minute, first; string known = "", page = "messages"; int? chosen; readonly Dictionary<string, int> seen = []; double fallHeight = 200, sideWidth = 210, bookWidth = 270; bool showBook = true, laid; Window? settings, frequencies; SettingsPanel? settingsPanel;

    public MainWindow()
    {
        GC.KeepAlive(Updater.Running); updater = new(Close); Title = "SDRosetta"; ExtendsContentIntoTitleBar = true; AppWindow.TitleBar.PreferredHeightOption = TitleBarHeightOption.Tall; if (MicaKind()) SystemBackdrop = new MicaBackdrop(); var icon = Path.Combine(AppContext.BaseDirectory, "SDRosetta.ico"); if (File.Exists(icon)) AppWindow.SetIcon(icon);
        voice = new(speech); planes = new(Save); images = new(Save); signal = new(p => Go(p)); stations = new(Save); band = new(p => Go(p)); tune = new(Frequencies, () => Settings("tabRig")); fall.Chosen += id => { if (id is { } i) Go(null, i); else if (chosen != null) Go(page); }; Fall.Naming = Name; fall.Radio = () => Receivers(); fall.File = OpenFile;
        // the bar of the title holds the tools: what is between them moves the window
        input = Ui.Combo(Input, 250); Ui.SayTip(input, "input"); receiverName.MaxWidth = 220; receiverName.TextTrimming = TextTrimming.CharacterEllipsis; receiver = new Button { Content = Ui.Row(8, Ui.Icon("\uE774", 14), receiverName), VerticalAlignment = VerticalAlignment.Center }; Ui.SayTip(receiver, "tuneHelp"); receiver.Click += (_, _) => Receivers();
        receiversOut = new Flyout { Placement = FlyoutPlacementMode.BottomEdgeAlignedLeft }; var wide = new Style(typeof(FlyoutPresenter)); wide.Setters.Add(new Setter(FrameworkElement.MaxWidthProperty, 640.0)); wide.Setters.Add(new Setter(FrameworkElement.MaxHeightProperty, 640.0)); receiversOut.FlyoutPresenterStyle = wide; receivers = new(receiversOut.Hide); receiversOut.Content = receivers.View; receiversOut.Opened += (_, _) => receivers.Opened();
        var meter = Ui.Column(3, new Grid { Width = 60, Height = 5, CornerRadius = new(2.5), Background = Ui.Ink(128, 128, 128, 80) }.With(g => g.Children.Add(bar)), level.With(t => t.HorizontalAlignment = HorizontalAlignment.Right)); meter.VerticalAlignment = VerticalAlignment.Center; Say("levelHelp", s => Ui.Tip(meter, s)); Say("smeterHelp", s => Ui.Tip(smeter, s));
        hear = new ToggleButton { Content = Ui.Icon("\uE74F"), Padding = new(8, 6, 8, 6), VerticalAlignment = VerticalAlignment.Center }; hear.Click += (_, _) => Do("sound", hear.IsChecked == true); Ui.SayTip(hear, "monitorHelp"); record = new Button { Content = Ui.Row(6, dot, clock), Padding = new(8, 6, 8, 6), VerticalAlignment = VerticalAlignment.Center }; record.Click += (_, _) => Do("record"); clock.Seen(false);
        book = new ToggleButton { Content = Ui.Icon("\uE90D"), Padding = new(8, 6, 8, 6), VerticalAlignment = VerticalAlignment.Center }; book.Click += (_, _) => { showBook = book.IsChecked == true; Do("layout", new JsonObject { ["showBook"] = showBook }); Lay(); }; listen = Ui.Button("listen", () => Do("listen"), "\uE768", true); Ui.SayTip(listen, "listenHelp"); stop = Ui.Button("stop", () => Do("stop"), "\uE71A"); Ui.SayTip(stop, "stopHelp");
        foreach (var k in new[] { "", "PointerOver", "Pressed" }) { foreach (var b in new[] { hear, book }) { b.Resources["ToggleButtonBackgroundChecked" + k] = Ui.Ink(128, 128, 128, (byte)(k == "" ? 70 : 100)); b.Resources["ToggleButtonForegroundChecked" + k] = Ui.Ink(56, 150, 240); } stop.Resources["ButtonBackground" + k] = Ui.Ink(k == "" ? 214 : 190, 48, 42); stop.Resources["ButtonForeground" + k] = Ui.Ink(255, 255, 255); } more = Ui.Flat("\uE712", () => More().ShowAt(more!)); Ui.SayTip(more, "setup");
        var hold = new Border { Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), MinWidth = 24 }; tools = Ui.Row(8, smeter, meter, hear, record, book, listen, stop, more).With(r => r.Margin = new(0, 0, 8, 0)); title = Ui.Cells("48", "a * a a", (0, 0, Ui.Row(8, input, receiver).With(r => r.Margin = new(12, 0, 0, 0))), (0, 1, hold), (0, 2, tools)); tools.SizeChanged += (_, _) => Share(); SetTitleBar(hold);

        side = new(s => s.Key, () => Ui.Cells("a", "26 * a a", (0, 0, Ui.Text("", 15)), (0, 1, Ui.Column(0, Ui.Text("", 14), Ui.Text("", 12, "Soft"))), (0, 2, new Border { Width = 7, Height = 7, CornerRadius = new(3.5), Style = Ui.Look("ChipOn"), Margin = new(4, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center }), (0, 3, Ui.Text("", 12, "Soft").With(t => t.Margin = new(6, 0, 0, 0)))), (e, s) =>
        {
            var g = (Grid)e; var i = (TextBlock)g.Children[0]; var c = (StackPanel)g.Children[1]; var a = (TextBlock)c.Children[0]; var b = (TextBlock)c.Children[1]; var n = (TextBlock)g.Children[3]; g.Padding = s.Kind == "head" ? new(4, 12, 8, 4) : new(8, 6, 10, 7); g.ColumnDefinitions[0].Width = new(s.Kind is "head" or "hint" ? 4 : 26);
            if (s.Kind == "signal") Ui.Sure(i, s.Sure); else { i.FontFamily = (FontFamily)Application.Current.Resources["SymbolThemeFontFamily"]; i.Text = s.Icon; i.Style = Ui.Look("Plain"); } a.Text = s.Title; a.FontSize = s.Kind is "head" or "hint" ? 13 : 14; a.Style = Ui.Look(s.Kind is "head" or "hint" ? "Soft" : "Plain"); a.FontWeight = s.Kind == "head" ? Microsoft.UI.Text.FontWeights.SemiBold : Microsoft.UI.Text.FontWeights.Normal; a.TextWrapping = s.Kind == "hint" ? TextWrapping.Wrap : TextWrapping.NoWrap;
            b.Text = s.Under; b.Seen(s.Under != ""); g.Children[2].Seen(s.Fresh); n.Text = s.Count; g.Opacity = s.Faint ? 0.6 : 1; Ui.Tip(g, s.Tip);
        }, (c, s) => c.IsHitTestVisible = c.IsTabStop = s.Kind is "page" or "signal");
        side.Chosen += s => { if (s.Kind == "page") Go(s.Key); else if (s.Kind == "signal") Go(null, int.Parse(s.Key[1..])); }; side.View.Padding = new(4, 0, 4, 8);
        side.View.RightTapped += (_, e) => { if (Rows<Side>.Under(e, side.View) is { Kind: "signal" } s && L(Last("signals")).FirstOrDefault(x => "s" + S(x["id"]) == s.Key) is { } x) Fall.Menu(x).ShowAt(side.View, e.GetPosition(side.View)); };

        foreach (var (k, v) in new (string, FrameworkElement)[] { ("messages", messages.View), ("texts", texts.View), ("voice", voice.View), ("air", planes.View), ("images", images.View), ("signal", signal.View) }) { pages[k] = v; v.Seen(false); center.Children.Add(v); } var paper = new Border { Style = Ui.Look("Paper"), Child = center };
        Grip g1 = new(false) { Value = () => fallHeight, Set = v => { fallHeight = Math.Clamp(v, 90, 500); Lay(); }, Done = Keep }, g2 = new(true) { Value = () => sideWidth, Set = v => { sideWidth = Math.Clamp(v, 170, 320); Lay(); }, Done = Keep }; bookGrip = new(true) { Sign = -1, Value = () => bookWidth, Set = v => { bookWidth = Math.Clamp(v, 220, 460); Lay(); }, Done = Keep }; Say("gripFall", s => Ui.Tip(g1, s)); Say("gripSide", s => Ui.Tip(g2, s)); Say("gripBook", s => Ui.Tip(bookGrip, s));
        work = Ui.Cells("*", "210 a * a 270", (0, 0, side.View), (0, 1, g2), (0, 2, paper), (0, 3, bookGrip), (0, 4, stations.View));
        ear = new HyperlinkButton { Padding = new(6, 2, 6, 2) }; ear.Click += (_, _) => { if (B(Last("state")?["sound"])) Do("everything"); else Do("sound", true); }; recorded = new HyperlinkButton { Padding = new(6, 2, 6, 2) }; recorded.Click += (_, _) => Do("records"); Say("recordDone", s => recorded.Content = s); clips = new Button { Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), BorderThickness = new(0), Padding = new(6, 2, 6, 2), Content = Ui.Text("", 13, "Soft") }; clips.Click += (_, _) => Do("openClips"); Ui.SayTip(clips, "openClips");
        var foot = Ui.Cells("32", "a * a", (0, 0, statusIcon.With(i => i.Margin = new(14, 0, 8, 0))), (0, 1, status), (0, 2, Ui.Row(6, ear, recorded, clips).With(r => r.Margin = new(0, 0, 8, 0))));
        root = Ui.Cells("a a 200 a a * a a", "*", (0, 0, title), (1, 0, bars = Ui.Column(0, updater.View, tune.View)), (2, 0, fall), (3, 0, band.View), (4, 0, g1), (5, 0, work), (6, 0, Ui.Line()), (7, 0, foot)); Content = root; StationsPanel.Root = root; root.SizeChanged += (_, _) => Lay(); bars.SizeChanged += (_, _) => Lay(); band.View.SizeChanged += (_, _) => Lay(); band.View.RegisterPropertyChangedCallback(UIElement.VisibilityProperty, (_, _) => DispatcherQueue.TryEnqueue(Lay)); root.ActualThemeChanged += (_, _) => Caption(); Caption();
        void key(VirtualKey k, Action f, VirtualKeyModifiers m = VirtualKeyModifiers.Control) { var a = new KeyboardAccelerator { Key = k, Modifiers = m }; a.Invoked += (_, e) => { e.Handled = true; f(); }; root.KeyboardAccelerators.Add(a); } root.KeyboardAcceleratorPlacementMode = KeyboardAcceleratorPlacementMode.Hidden;
        key(VirtualKey.O, OpenFile); key(VirtualKey.K, Frequencies); key((VirtualKey)188, () => Settings("tabGeneral")); key(VirtualKey.L, () => Do(B(Last("state")?["active"]) ? "stop" : "listen")); key(VirtualKey.Enter, () => Do("bandGo"));

        On("state", State); On("meter", Meter); On("setup", d => { if (!laid) { laid = true; fallHeight = D(d["fall"]) ?? 200; sideWidth = D(d["side"]) ?? 210; bookWidth = D(d["book"]) ?? 270; showBook = B(d["showBook"]); Lay(); } Dress(S(d["look"])); }); On("tuning", _ => { if (Last("state") is { } s) Inputs(s); });
        foreach (var k in new[] { "signals", "messages", "texts", "voice", "planes", "images" }) On(k, _ => Sidebar()); Say(Sidebar); Say("record", _ => Record());
        var q = DispatcherQueue; Core.Section += (s, d) => q.TryEnqueue(() => Take(s, d)); Core.Fall += (w, h, p) => q.TryEnqueue(() => fall.Show(w, h, p)); Core.Picture += (id, w, h, rows, p) => q.TryEnqueue(() => images.Paint(id, w, h, p)); Core.Sound += sound.Play;
        Core.Died += again => q.TryEnqueue(() => { sound.Stop(); known = ""; if (again) { Devices(); speech.Offer(); } else status.Text = "engine.exe ✕"; }); sound.Heard += (r, c, x) => Core.Heard(r, c, x); sound.Fault += t => Core.Do("fault", t);
        Core.Start(Program.Trial ? "--trial" : ""); speech.Offer(); Devices();
        watch = Every(3, Devices); beat = Every(0.5, Clock); first = DispatcherQueue.CreateTimer(); first.Interval = TimeSpan.FromSeconds(5); first.IsRepeating = false; first.Tick += (_, _) => updater.Daily(); first.Start(); minute = Every(60, () => { updater.Daily(); if (frequencies != null) Do("knownLook"); });
        if (Program.Option("--language") is { } l) Core.Do("language", l); if (Program.Option("--look") is { } o) Core.Do("look", o); if (Program.Option("--file") is { } f && Program.Option("--model") == null) Core.Do("open", new JsonObject { ["path"] = Path.GetFullPath(f) });
        Place(this, 1280, 840); Again(); Least(); root.Loaded += (_, _) => root.XamlRoot.Changed += (_, _) => { if (scaled != root.XamlRoot.RasterizationScale) { Least(); Lay(); } }; if (Program.Option("--photos") is { } to) { var once = false; root.Loaded += (_, _) => { if (!once) { once = true; Photos(to); } }; }
        Closed += (_, _) => { Remember(); watch.Stop(); beat.Stop(); minute.Stop(); first.Stop(); settings?.Close(); frequencies?.Close(); sound.Dispose(); Core.Close(); updater.Closed(); }; Go("messages");
    }
    [DllImport("user32.dll")] static extern uint GetDpiForWindow(nint w);
    [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint f);
    /// In the middle of the screen where the program is, and never larger than it.
    void Place(Window w, int width, int height)
    {
        var s = GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(this)) / 96.0; var a = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Nearest).WorkArea; int x = Math.Min((int)(width * s), a.Width), y = Math.Min((int)(height * s), a.Height); w.AppWindow.MoveAndResize(new(a.X + (a.Width - x) / 2, a.Y + (a.Height - y) / 2, x, y));
    }
    double scaled;
    /// The narrowest window where everything still fits. Windows wants it in points of the screen, which are smaller when the user enlarges texts and apps (125%, 150%…).
    void Least()
    {
        if (AppWindow.Presenter is not OverlappedPresenter p) return; var s = scaled = GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(this)) / 96.0; var a = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Nearest).WorkArea;
        p.PreferredMinimumWidth = Math.Min((int)(900 * s), a.Width); p.PreferredMinimumHeight = Math.Min((int)(600 * s), a.Height);
    }
    /// The bar of the title: the source and the receiver share what the buttons leave, so that no button ever goes under the edge.
    void Share()
    {
        if (root.ActualWidth == 0) return; tools.Measure(new(double.PositiveInfinity, 48)); var free = root.ActualWidth - tools.DesiredSize.Width - title.ColumnDefinitions[3].Width.Value - 36; var two = receiver.Visibility == Visibility.Visible;
        input.Width = Math.Clamp(two ? free - 190 : free, 130, 300); receiverName.MaxWidth = Math.Clamp(free - input.Width - 56, 40, 260);
    }
    static readonly string Frame = Path.Combine(Path.GetDirectoryName(Speech.Folder)!, "window.txt");
    void Remember()
    {
        if (Program.Trial || AppWindow.Presenter is not OverlappedPresenter p || p.State == OverlappedPresenterState.Minimized) return; var big = p.State == OverlappedPresenterState.Maximized; var (at, size) = (AppWindow.Position, AppWindow.Size);
        try { Directory.CreateDirectory(Path.GetDirectoryName(Frame)!); File.WriteAllText(Frame, big ? "big" : $"{at.X} {at.Y} {size.Width} {size.Height}"); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
    /// Where it was the last time, if that place still exists.
    void Again()
    {
        if (Program.Trial || !File.Exists(Frame)) return; string t; try { t = File.ReadAllText(Frame); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return; }
        if (t == "big") { (AppWindow.Presenter as OverlappedPresenter)?.Maximize(); return; } var n = t.Split(' ').Select(x => int.TryParse(x, out var v) ? v : 0).ToArray(); if (n.Length != 4 || n[2] < 400 || n[3] < 300) return;
        var a = DisplayArea.GetFromPoint(new(n[0] + n[2] / 2, n[1] + 20), DisplayAreaFallback.None); if (a != null) AppWindow.MoveAndResize(new(n[0], n[1], Math.Min(n[2], a.WorkArea.Width), Math.Min(n[3], a.WorkArea.Height)));
    }
    static bool MicaKind() => Microsoft.UI.Composition.SystemBackdrops.MicaController.IsSupported();
    DispatcherQueueTimer Every(double s, Action f) { var t = DispatcherQueue.CreateTimer(); t.Interval = TimeSpan.FromSeconds(s); t.Tick += (_, _) => f(); t.Start(); return t; }
    /// The sound cards, told to the engine when they change.
    void Devices()
    {
        var (l, usual) = sound.Inputs(); var now = string.Join("|", l.Select(d => d.id)) + "#" + usual; if (now == known) return; known = now;
        Core.Do("inputs", new JsonObject { ["usual"] = usual, ["list"] = new JsonArray(l.Select(d => (JsonNode)new JsonObject { ["id"] = d.id, ["name"] = d.name }).ToArray()) });
    }

    // MARK: look
    /// Sizes of the parts, as the user has dragged them, within what the window allows.
    void Lay()
    {
        var air = chosen == null && page == "air"; var on = showBook && !air; root.RowDefinitions[2].Height = new(Math.Min(fallHeight, Math.Max(90, root.ActualHeight - 48 - bars.ActualHeight - band.View.ActualHeight - 300))); work.ColumnDefinitions[0].Width = new(sideWidth); work.ColumnDefinitions[4].Width = new(on ? Math.Min(bookWidth, Math.Max(220, root.ActualWidth - sideWidth - 380)) : 0);
        stations.View.Seen(on); bookGrip.Seen(on); book.IsChecked = showBook; book.IsEnabled = !air; Ui.Tip(book, T(showBook ? "hideStations" : "showStations")); var scale = root.XamlRoot?.RasterizationScale ?? 1; title.ColumnDefinitions[3].Width = new(Math.Max(0, AppWindow.TitleBar.RightInset / scale)); Share();
    }
    void Keep() => Do("layout", new JsonObject { ["fall"] = fallHeight, ["side"] = sideWidth, ["book"] = bookWidth });
    void Dress(string l) { var t = l == "dark" ? ElementTheme.Dark : l == "light" ? ElementTheme.Light : ElementTheme.Default; foreach (var w in new[] { this, settings, frequencies }) if (w?.Content is FrameworkElement e && e.RequestedTheme != t) e.RequestedTheme = t; }
    void Caption() => Caption(this, root);
    static void Caption(Window w, FrameworkElement e) { var b = w.AppWindow.TitleBar; var dark = e.ActualTheme == ElementTheme.Dark; b.ButtonBackgroundColor = b.ButtonInactiveBackgroundColor = Microsoft.UI.Colors.Transparent; b.ButtonForegroundColor = b.ButtonHoverForegroundColor = dark ? Microsoft.UI.Colors.White : Microsoft.UI.Colors.Black; b.ButtonHoverBackgroundColor = dark ? Ui.Rgb(255, 255, 255, 30) : Ui.Rgb(0, 0, 0, 20); }

    // MARK: pages
    /// Only the user changes the page: what is new elsewhere is flagged with a dot.
    void Go(string? p, int? id = null)
    {
        if (p != null) page = p; chosen = p != null ? null : id; foreach (var (k, v) in pages) v.Seen(k == (chosen == null ? page : "signal")); if (chosen != null) signal.Show(chosen);
        int? watched = Last("state")?["watched"] is { } w ? I(w) : null; if (watched != chosen) Core.Do("choose", new JsonObject { ["id"] = chosen }); Sidebar(); Lay();
    }
    int Count(string p) => p switch { "messages" => I(Last("messages")?["total"]), "texts" => L(Last("texts")).Count(), "voice" => I(Last("voice")?["total"]), "air" => I(Last("planes")?["total"]), _ => I(Last("images")?["total"]) };
    void Sidebar()
    {
        if (chosen == null) seen[page] = Count(page); var l = new List<Side> { new("h1", "head", "", 0, T("contents"), "", "", false, false, "") };
        foreach (var (id, t, i) in Pages) { var n = Count(id); l.Add(new(id, "page", i, 0, T(t), "", n > 0 ? $"{n}" : "", n > 0 && (chosen != null || page != id) && n != seen.GetValueOrDefault(id), false, "")); }
        l.Add(new("h2", "head", "", 0, T("signals"), "", "", false, false, "")); var all = L(Last("signals")).ToList(); if (all.Count == 0) l.Add(new("hint", "hint", "", 0, S(Last("state")?["hint"]), "", "", false, false, ""));
        foreach (var s in all)
        {
            var on = B(s["on"]); var what = I(s["count"]) > 1 ? T("nStations", I(s["count"])) : Num(D(s["center"])) + " Hz" + (D(s["snr"]) is { } r ? $" · {r:+0;-0;+0} dB" : "");
            l.Add(new("s" + S(s["id"]), "signal", "", I(s["sure"]), S(s["name"]) is { Length: > 0 } n ? n : S(s["mode"]), on ? what : S(s["ago"]), "", false, !on, string.Join(" · ", new[] { S(s["label"]), S(s["detail"]) }.Where(x => x != ""))));
        }
        side.Show(l); side.Select(chosen is { } c ? "s" + c : page);
    }

    // MARK: what the engine says
    void State(JsonNode d)
    {
        Inputs(d); var active = B(d["active"]); listen.Seen(!active); stop.Seen(active); hear.IsChecked = B(d["sound"]); ((FontIcon)hear.Content).Glyph = B(d["sound"]) ? "\uE767" : "\uE74F"; Record(); Sidebar(); if (Last("meter") is { } m) Meter(m);
        var warn = B(d["warning"]); status.Text = S(d["status"]); Ui.Tip(status, status.Text); status.Style = statusIcon.Style = Ui.Look(warn ? "Warn" : "Soft"); statusIcon.FontFamily = (FontFamily)Application.Current.Resources["SymbolThemeFontFamily"]; statusIcon.Text = S(d["kind"]) switch { "fault" or "clips" => "\uE7BA", "narrow" => "\uE71C", "file" => "\uE9D9", "listening" => "\uE7F6", _ => "\uE769" };
        if (ear.Seen(active && d["ear"] != null)) { var span = $"{Num(D(d["ear"]!["lo"]))}–{Num(D(d["ear"]!["hi"]))} Hz"; ear.Content = T(B(d["sound"]) ? "earOnly" : "earPlay", span); Ui.Tip(ear, T(B(d["sound"]) ? "earAll" : "monitorHelp")); } recorded.Seen(B(d["recorded"]));
        ((TextBlock)clips.Content).Text = !B(d["saveClips"]) ? T("clipsOff") : S(d["clips"]) is { Length: > 0 } c ? T("clipsKept", c) : T("noClips");
    }
    void Inputs(JsonNode d)
    {
        var net = B(d["network"]); var l = L(d["inputs"]).Select(x => new Choice(S(x["id"]), S(x["name"]))).ToList(); var now = net ? S(d["stick"]) is { Length: > 0 } k ? Stick + k : Network : S(d["input"]); l.AddRange(L(d["sticks"]).Select(x => new Choice(Stick + S(x["id"]), T("stickInput", S(x["name"]))))); l.Add(new(Network, T("kiwiShort"))); if (l.All(c => c.Id != now)) l.Insert(0, new(now, T("choose"))); input.Pick(l, now);
        receiver.Seen(net); var n = Last("tuning")?["network"]; receiverName.Text = S(n?["url"]) == "" ? T("chooseReceiver") : S(n?["name"]); Share();
    }
    void Input(string id)
    {
        if (id.StartsWith(Stick)) { Do("stick", id[Stick.Length..]); return; }
        if (id != Network) { Do("input", id); return; }
        var stick = S(Last("state")?["stick"]) != ""; Do("input", id); if (stick) Do("servers", "KiwiSDR"); if (stick || !B(Last("tuning")?["network"]?["ready"])) Receivers();
    }
    void Meter(JsonNode d)
    {
        // -60 to 0 dB: a glance tells whether the radio's audio arrives
        var s = Last("state"); var active = B(s?["active"]); var v = D(d["level"]) ?? -120; var hot = active && v > -1; bar.Width = active ? 60 * Math.Clamp((v + 60) / 60, 0, 1) : 0; bar.Background = hot ? Ui.Ink(232, 60, 50) : v < -45 ? Ui.Ink(255, 159, 10) : Ui.Ink(70, 200, 95); level.Text = active ? $"{v:0} dB" : "– dB";
        var kind = S(s?["tuned"]?["kind"]); if (smeter.Seen(B(s?["network"]) && B(s?["linked"]) && kind != "WebSDR")) smeter.Text = Num(D(d["smeter"])) + (kind == "RTL-SDR" ? " dBFS" : " dBm");
    }
    void Record() { var s = Last("state"); record.IsEnabled = B(s?["active"]); var on = s?["recording"] != null; Ui.Tip(record, T(on ? "recordStop" : "recordHelp")); clock.Seen(on); if (on) dot.Foreground = Ui.Ink(232, 60, 50); else dot.ClearValue(IconElement.ForegroundProperty); Clock(); }
    void Clock() { if (D(Last("state")?["recording"]) is { } t) { var x = TimeSpan.FromSeconds(Math.Max(0, DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0 - t)); clock.Text = $"{(int)x.TotalMinutes}:{x.Seconds:00}"; } }
    /// Most of what arrives is shown by somebody; the rest is for the window itself.
    void Take(string section, JsonNode? d)
    {
        switch (section)
        {
            case "capture": if (S(d!["id"]) is { Length: > 0 } id) sound.Start(id); else sound.Stop(); break;
            case "show": try { Process.Start("explorer.exe", B(d!["file"]) ? $"/select,\"{d["path"]}\"" : $"\"{d["path"]}\""); } catch (System.ComponentModel.Win32Exception) { } break;
            case "raise": Activate(); break;
            case "awake": _ = SetThreadExecutionState(B(d!["on"]) ? 0x80000001 : 0x80000000); break;
            case "look": Dress(S(d!["look"])); break;
            default: Hub.Take(section, d); break;
        }
    }

    // MARK: other windows and dialogs
    MenuFlyout More()
    {
        var m = new MenuFlyout(); var active = B(Last("state")?["active"]); m.Items.Add(Ui.Item(T("menuOpen"), OpenFile, "\uE8E5")); m.Items.Add(Ui.Item(T("menuSave"), async () => { if (await Save(T("signals"), ".txt") is { } p) Do("export", new JsonObject { ["path"] = p }); }, "\uE74E")); m.Items.Add(Ui.Item(T("menuClear"), () => Do("clear"), "\uE894")); m.Items.Add(new MenuFlyoutSeparator());
        m.Items.Add(Ui.Item(T("knownOpen"), Frequencies, "\uE721")); m.Items.Add(Ui.Item(T("menuRecords"), () => Do("records"), "\uE7C8")); m.Items.Add(Ui.Item(T("menuClips"), () => Do("openClips"), "\uE838")); m.Items.Add(new MenuFlyoutSeparator()); m.Items.Add(Ui.Item(T("setup"), () => Settings("tabGeneral"), "\uE713")); m.Items.Add(Ui.Item(T("updLook"), () => _ = updater.Look(true), "\uE896").With(i => i.IsEnabled = !updater.Busy)); m.Items.Add(Ui.Item(T("helpGuide"), () => _ = Launcher.LaunchUriAsync(new("https://github.com/netrace/sdrosetta/blob/main/docs/WINDOWS.md")), "\uE897")); return m;
    }
    void Receivers() { if (!receiver.Seen(true)) return; if (!B(Last("state")?["network"])) Do("input", Network); receivers.View.Height = Math.Clamp(root.ActualHeight - 100, 380, 560); DispatcherQueue.TryEnqueue(() => receiversOut.ShowAt(receiver)); }
    async void Name(JsonNode s) { if (await StationsPanel.Ask(T("whichMode"), T("whichModeText"), T("whichModeHint"), S(s["name"])) is { } n) Do("rename", new JsonObject { ["id"] = I(s["id"]), ["text"] = n }); }
    async void OpenFile() { if (await Open(".wav") is { } p) Do("open", new JsonObject { ["path"] = p }); }
    async Task<string?> Open(string kind) { var p = new FileOpenPicker(AppWindow.Id); p.FileTypeFilter.Add(kind); return (await p.PickSingleFileAsync())?.Path; }
    async Task<string?> Save(string name, string kind) { var p = new FileSavePicker(AppWindow.Id) { SuggestedFileName = name, DefaultFileExtension = kind }; p.FileTypeChoices.Add(kind[1..].ToUpperInvariant(), [kind]); return (await p.PickSaveFileAsync())?.Path; }
    /// Another window of the program, with the same look; its words go away with it.
    Window Another(string key, int width, int height, Func<FrameworkElement> make, Action gone)
    {
        var g = Hub.Open(); var w = new Window(); if (MicaKind()) w.SystemBackdrop = new MicaBackdrop(); var name = Ui.Text("", 13); Say(key, s => w.Title = name.Text = s); w.ExtendsContentIntoTitleBar = true; name.Margin = new(16, 0, 0, 0); var all = Ui.Cells("40 *", "*", (0, 0, name), (1, 0, make())); Hub.Built(); all.RequestedTheme = root.RequestedTheme; w.Content = all; w.SetTitleBar(name); all.ActualThemeChanged += (_, _) => Caption(w, all); Caption(w, all);
        Place(w, width, height); w.Closed += (_, _) => { Drop(g); gone(); }; return w;
    }
    void Settings(string tab) { settings ??= Another("setup", 760, 700, () => (settingsPanel = new SettingsPanel(speech, updater, Open, () => { Activate(); Receivers(); })).View, () => { settings = null; settingsPanel = null; }); settingsPanel!.Turn(tab); settings.Activate(); }
    KnownPanel? knownPanel;
    void Frequencies() { frequencies ??= Another("known", 700, 720, () => (knownPanel = new KnownPanel()).View, () => { frequencies = null; knownPanel = null; }); frequencies.Activate(); Do("knownLook"); }

    // MARK: trials
    async void Photos(string folder)
    {
        try
        {
            Directory.CreateDirectory(folder); var dark = Program.Option("--look") == "dark"; Task photo(UIElement e, string n) => Png.Photo(e, Path.Combine(folder, n + ".png"), dark); Task wait(double s) => Task.Delay(TimeSpan.FromSeconds(s));
            if (Program.Option("--model") != null) { if (!speech.Ready) await speech.Fetch(_ => { }); if (Program.Option("--file") is { } f) Core.Do("open", new JsonObject { ["path"] = Path.GetFullPath(f) }); } await wait(2); await photo(root, "start");
            await wait(double.Parse(Program.Option("--when") ?? "30")); foreach (var (id, _, _) in Pages) { Go(id); await wait(0.8); await photo(root, id); }
            if (L(Last("signals")).FirstOrDefault(s => I(s["sure"]) == 2) is { } first) { var id = I(first["id"]); Go(null, id); Do("band", new JsonObject { ["id"] = id }); await wait(0.5); Do("bandGo"); fall.Point(400); await wait(6); await photo(root, "signal"); Do("bandClose"); }
            if (Program.Option("--model") != null) File.WriteAllText(Path.Combine(folder, "voice.txt"), voice.Text + "\n" + string.Join("\n", stations.Calls));
            foreach (var n in SettingsPanel.Names) { Settings(n); await wait(0.8); await photo(settings!.Content, n); } Frequencies(); await wait(1.5); await photo(frequencies!.Content, "known");
            Go("messages"); Receivers(); await wait(8); await photo(receivers.View, "receivers"); receiversOut.Hide(); await wait(0.5); await photo(root, "network");
            // the narrowest window, with a receiver of long name
            Do("server", new JsonObject { ["text"] = "http://127.0.0.1:9", ["name"] = "A receiver with quite a long name, 80/40/20 m dipole" }); if (AppWindow.Presenter is OverlappedPresenter o) AppWindow.Resize(new(o.PreferredMinimumWidth ?? 900, o.PreferredMinimumHeight ?? 600)); await wait(1.5); foreach (var id in new[] { "messages", "texts", "air" }) { Go(id); await wait(0.8); await photo(root, "narrow " + id); } Close();
        }
        catch (Exception e) { Program.Told(e); }
    }
}
