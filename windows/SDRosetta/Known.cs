using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using static SDRosetta.Hub;

namespace SDRosetta;

/// The known frequencies: a search, a family, and what is on the air now. One click tunes.
sealed class KnownPanel
{
    sealed record Line(string Id, string Group, JsonNode? Row, string Key);
    public readonly Grid View; readonly TextBox find = Ui.Field(double.NaN); readonly ComboBox group; readonly CheckBox now; readonly TextBlock note = Ui.Text("", 12, "Soft"); readonly Rows<Line> rows; readonly Blank blank = new("\uE721"); double? here; string mode = ""; double least, most; bool mine;
    public KnownPanel()
    {
        Say("knownSearch", s => find.PlaceholderText = s); find.HorizontalAlignment = HorizontalAlignment.Stretch; find.TextChanged += (_, _) => Ask(); group = Ui.Combo(_ => Ask(), 210); Ui.SayTip(group, "knownGroup"); now = Ui.Check("knownNow", _ => Ask()); Ui.SayTip(now, "knownNowHelp"); note.TextWrapping = TextWrapping.Wrap;
        rows = new(l => l.Id, () => Ui.Column(5), (e, l) => Fill((StackPanel)e, l)); rows.View.SelectionMode = ListViewSelectionMode.None;
        View = Ui.Cells("a a * a", "*", (0, 0, Ui.Cells("a", "* a", (0, 0, find), (0, 1, group)).With(g => g.ColumnSpacing = 8)), (1, 0, now), (2, 0, rows.View), (2, 0, blank.View), (3, 0, note)); View.RowSpacing = 8; View.Padding = new(16); Say(() => blank.Say(T("knownNone"), T("knownNoneText")));
        On("known", Show); On("tuning", d => { mine = !B(Last("state")?["network"]) && B(d["radio"]?["live"]); var t = d[mine ? "radio" : "network"]!; var k = mine || B(Last("state")?["network"]) ? D(t["kHz"]) : null; var m = S(t["mode"]); var a = D(d["network"]?["least"]) ?? 0; var b = D(d["network"]?["most"]) ?? 1e9; if (k == here && m == mode && a == least && b == most) return; here = k; mode = m; least = a; most = b; if (Last("known") is { } x) Show(x); });
    }
    void Ask() => Do("known", new JsonObject { ["text"] = find.Text, ["group"] = group.SelectedItem is Choice { Id.Length: > 0 } c ? c.Id : null, ["on"] = now.IsChecked == true });
    void Show(JsonNode d)
    {
        group.Pick(L(d["groups"]).Select(x => new Choice(S(x["id"]), S(x["name"]))).Prepend(new Choice("", T("knownAll"))), S(d["group"])); now.IsChecked = B(d["nowOnly"]); now.Seen(B(d["timed"])); note.Text = S(d["note"]); find.Put(S(d["search"]));
        var l = new List<Line>(); var g = ""; foreach (var r in L(d["list"])) { var x = S(r["group"]); if (x != g) { g = x; l.Add(new("group " + x, x, null, "")); } l.Add(new(S(r["id"]), x, r, $"{here}{mode}{least}{r.ToJsonString()}")); } rows.Show(l.DistinctBy(x => x.Id).ToList()); blank.View.Seen(l.Count == 0);
    }
    void Fill(StackPanel p, Line l)
    {
        p.Children.Clear(); p.Padding = new(4, 6, 8, 6); if (l.Row is not { } r) { p.Children.Add(Ui.Text(l.Group, 15, bold: true).With(t => t.Margin = new(0, 8, 0, 0))); return; }
        p.Children.Add(Ui.Cells("a", "a * a", (0, 0, Ui.Text(S(r["title"]))), (0, 1, Ui.Text(S(r["place"]), 12, "Soft").With(t => t.Margin = new(6, 0, 6, 0))), (0, 2, Ui.Text(S(r["mode"]), 12, "Soft")))); var w = new Wrap();
        foreach (var f in L(r["list"]))
        {
            double k = D(f["kHz"]) ?? 0, dial = D(f["dial"]) ?? 0; var m = S(f["mode"]); var on = here == dial && mode == m; var silent = B(f["silent"]); var far = !mine && (dial < least || dial > most); var id = S(f["id"]);
            var number = Num(k, k == Math.Round(k) ? 0 : k * 10 == Math.Round(k * 10) ? 1 : 2); var t = new TextBlock { FontSize = 13 }; t.Inlines.Add(new Microsoft.UI.Xaml.Documents.Run { Text = number }); if (S(f["label"]) is { Length: > 0 } s) t.Inlines.Add(new Microsoft.UI.Xaml.Documents.Run { Text = "  " + s, FontSize = 11.5 });
            var b = new Button { Content = t, Padding = new(8, 2, 8, 4), Opacity = silent ? 0.55 : 1, IsEnabled = !far }; if (on) b.Style = Ui.Look("AccentButtonStyle"); b.Click += (_, _) => Do("knownGo", id);
            Ui.Tip(b, string.Join("\n", new[] { T("knownTune", Num(dial, 2), m), silent ? T("knownSilent") : "", far ? T("knownFar") : "" }.Where(x => x != ""))); w.Children.Add(b);
        }
        if (I(r["more"]) > 0) { var id = S(r["id"]); var b = new HyperlinkButton { Content = T("knownMore", I(r["more"])), Padding = new(6, 2, 6, 4) }; b.Click += (_, _) => Do("knownMore", id); w.Children.Add(b); } p.Children.Add(w);
    }
    public void Look(string s) { find.Text = s; Ask(); }
}
