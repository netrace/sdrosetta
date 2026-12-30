using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Windows.System;
using static SDRosetta.Hub;

namespace SDRosetta;

sealed record Station(string Id, string Call, string Place, string How, int Times, bool Sure, bool Logged);

/// Callsign column. Arrows to scroll, space bar for the tick, Delete to remove.
sealed class StationsPanel
{
    public readonly Grid View; readonly TextBlock count = Ui.Text("", 13, "Soft"), problem = Ui.Text("", 12, "Warn"); readonly Button export, empty; readonly TextBox find = Ui.Field(double.NaN); readonly Rows<Station> rows; readonly Blank blank = new("\uE716");
    public StationsPanel(Func<string, string, Task<string?>> ask)
    {
        export = Ui.Button("exportShort", async () => { if (await ask("Log", ".adi") is { } p) Do("adif", new JsonObject { ["path"] = p }); }); Ui.SayTip(export, "exportHelp"); empty = Ui.Flat("\uE74D", async () => { if (await Sure(T("emptyStationsAsk"), T("emptyStationsText"), T("empty"))) Do("forgetAll"); }); Ui.SayTip(empty, "emptyStations");
        Say("search", s => find.PlaceholderText = s); find.HorizontalAlignment = HorizontalAlignment.Stretch; find.TextChanged += (_, _) => Do("stationsFind", find.Text);
        rows = new(s => s.Id, () =>
        {
            var tick = new CheckBox { MinWidth = 0, Width = 28, Padding = new(0), VerticalAlignment = VerticalAlignment.Top }; tick.Click += (_, _) => { if (tick.Tag is Station s) Tick(s, tick.IsChecked == true); };
            var times = Ui.Text("", 12, "Soft"); Ui.Tip(times, T("timesHelp")); var check = Ui.Text("", 12, "Warn"); Ui.Tip(check, T("toCheckHelp"));
            var top = Ui.Cells("a", "a a a * a", (0, 0, Ui.Text("", 14, bold: true, mono: true)), (0, 1, Ui.Text("", 12, "Soft").With(t => t.Margin = new(6, 0, 0, 0))), (0, 2, check.With(t => t.Margin = new(6, 0, 0, 0))), (0, 4, times));
            return Ui.Cells("a", "32 *", (0, 0, tick), (0, 1, Ui.Column(0, top, Ui.Text("", 12, "Soft")))).With(g => g.Padding = new(12, 5, 12, 6));
        }, (e, s) =>
        {
            var g = (Grid)e; var tick = (CheckBox)g.Children[0]; tick.Tag = s; tick.IsChecked = s.Logged; Ui.Tip(tick, T("tickHelp")); AutomationProperties.SetName(tick, T("workedWith", s.Call)); var c = (StackPanel)g.Children[1]; var top = (Grid)c.Children[0]; TextBlock t(int i) => (TextBlock)top.Children[i];
            t(0).Text = s.Call; t(1).Text = s.Place; t(2).Text = s.Sure ? "" : T("toCheck"); t(3).Text = $"{s.Times}×"; ((TextBlock)c.Children[1]).Text = s.How; Ui.Tip(c, s.Place == "" ? s.How : s.Place + "\n" + s.How);
        });
        rows.View.KeyDown += async (_, e) => { if (rows.Selected is not { } s) return; if (e.Key == VirtualKey.Space) { e.Handled = true; Tick(s, !s.Logged); } else if (e.Key == VirtualKey.Delete) { e.Handled = true; await Remove(s); } };
        rows.View.RightTapped += (_, e) =>
        {
            if (Rows<Station>.Under(e, rows.View) is not { } s) return; var m = new MenuFlyout(); m.Items.Add(Ui.Item(T("copyCall"), () => Ui.Copy(s.Call), "\uE8C8")); m.Items.Add(Ui.Item(T("fix"), async () => { if (await Ask(T("fixCall"), "", T("callsign"), s.Call) is { } c) Do("stationFix", new JsonObject { ["id"] = s.Id, ["text"] = c }); }, "\uE70F"));
            m.Items.Add(new MenuFlyoutSeparator()); m.Items.Add(Ui.Item(T("removeStation"), async () => await Remove(s), "\uE74D")); m.ShowAt(rows.View, e.GetPosition(rows.View));
        };
        var head = Ui.Cells("40", "a * a", (0, 0, Ui.Label("stations", 15, bold: true)), (0, 1, count.With(c => c.Margin = new(6, 0, 0, 0))), (0, 2, Ui.Row(4, export, empty))); head.Padding = new(12, 0, 6, 0); find.Margin = new(12, 0, 12, 6); problem.Margin = new(12, 0, 12, 4);
        View = Ui.Cells("a a a *", "*", (0, 0, head), (1, 0, find), (2, 0, problem), (3, 0, rows.View), (3, 0, blank.View)); Say(() => blank.Say(T("noStations"), T("noStationsText"))); On("stations", Show);
    }
    static void Tick(Station s, bool on) => Do("logged", new JsonObject { ["id"] = s.Id, ["on"] = on });
    async Task Remove(Station s) { if (await Sure(T("removeAsk", s.Call), "", T("remove"))) Do("forget", new JsonObject { ["id"] = s.Id }); }
    public IEnumerable<string> Calls => rows.Items.Select(s => s.Call);
    void Show(JsonNode d)
    {
        var n = I(d["total"]); count.Text = $"{n}"; export.IsEnabled = B(d["ticked"]); empty.IsEnabled = n > 0; find.Seen(n > 8); if (problem.Seen(S(d["problem"]) != "")) problem.Text = S(d["problem"]); blank.View.Seen(n == 0);
        rows.Show(L(d["rows"]).Select(r => new Station(S(r["id"]), S(r["call"]), S(r["place"]), S(r["how"]), I(r["times"]), B(r["sure"]), B(r["logged"]))).ToList());
    }

    // MARK: questions, one at a time
    static ContentDialog Dialog(FrameworkElement root) => new() { XamlRoot = root.XamlRoot, RequestedTheme = root.ActualTheme, CloseButtonText = T("cancel"), DefaultButton = ContentDialogButton.Primary }; static bool asking;
    public static FrameworkElement? Root;
    static async Task<bool> Ask(ContentDialog d) { if (asking) return false; asking = true; try { return await d.ShowAsync() == ContentDialogResult.Primary; } finally { asking = false; } }
    /// Only something to read.
    public static Task Tell(string title, string text) { var d = Dialog(Root!); d.Title = title; d.Content = text; d.CloseButtonText = "OK"; d.DefaultButton = ContentDialogButton.Close; return Ask(d); }
    static Task<bool> Sure(string title, string text, string yes) { var d = Dialog(Root!); d.Title = title; d.Content = text; d.PrimaryButtonText = yes; return Ask(d); }
    public static async Task<string?> Ask(string title, string text, string hint, string value) { var f = Ui.Field(double.NaN); f.Text = value; f.PlaceholderText = hint; var d = Dialog(Root!); d.Title = title; d.PrimaryButtonText = T("save"); var c = Ui.Column(8, f); if (text != "") c.Children.Insert(0, Ui.Text(text, 14, "Soft").With(t => t.TextWrapping = TextWrapping.Wrap)); d.Content = c; return await Ask(d) ? f.Text : null; }
}
