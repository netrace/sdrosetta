using System.Collections.ObjectModel;
using System.Runtime.InteropServices.WindowsRuntime;
using Microsoft.UI;
using Microsoft.UI.Input;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Markup;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.ApplicationModel.DataTransfer;
using Windows.Foundation;
using Windows.UI;

namespace SDRosetta;

sealed record Choice(string Id, string Name) { public override string ToString() => Name; }

/// The pieces every page is made of. Colours come from styles, so that they follow the light and the dark look.
static class Ui
{
    const string Ns = "xmlns=\"http://schemas.microsoft.com/winfx/2006/xaml/presentation\" xmlns:x=\"http://schemas.microsoft.com/winfx/2006/xaml\"";
    public static ResourceDictionary Styles()
    {
        // colours readable on both looks, the same as on the Mac
        static string Pair(string good, string warn, string blue) => $"<SolidColorBrush x:Key=\"GoodBrush\" Color=\"{good}\"/><SolidColorBrush x:Key=\"WarnBrush\" Color=\"{warn}\"/><SolidColorBrush x:Key=\"MineBrush\" Color=\"{blue}\"/>";
        static string Ink(string key, string brush) => $"<Style x:Key=\"{key}\" TargetType=\"TextBlock\"><Setter Property=\"Foreground\" Value=\"{{ThemeResource {brush}}}\"/></Style>";
        static string Back(string key, string brush) => $"<Style x:Key=\"{key}\" TargetType=\"Border\"><Setter Property=\"Background\" Value=\"{{ThemeResource {brush}}}\"/></Style>";
        return (ResourceDictionary)XamlReader.Load($"<ResourceDictionary {Ns}><ResourceDictionary.ThemeDictionaries>"
            + $"<ResourceDictionary x:Key=\"Light\">{Pair("#FF0D7329", "#FFA85400", "#380078D4")}</ResourceDictionary><ResourceDictionary x:Key=\"Default\">{Pair("#FF59D973", "#FFFFAB40", "#3860CDFF")}</ResourceDictionary></ResourceDictionary.ThemeDictionaries>"
            + Ink("Soft", "TextFillColorSecondaryBrush") + Ink("Dim", "TextFillColorTertiaryBrush") + Ink("Good", "GoodBrush") + Ink("Warn", "WarnBrush") + Ink("Accent", "AccentTextFillColorPrimaryBrush") + Ink("Plain", "TextFillColorPrimaryBrush")
            + Back("Line", "DividerStrokeColorDefaultBrush") + Back("Paper", "LayerFillColorDefaultBrush") + Back("Chip", "ControlFillColorDefaultBrush") + Back("ChipDim", "ControlFillColorDisabledBrush") + Back("ChipOn", "AccentFillColorDefaultBrush") + Back("Mine", "MineBrush")
            + "<Style x:Key=\"Card\" TargetType=\"Border\"><Setter Property=\"Background\" Value=\"{ThemeResource CardBackgroundFillColorDefaultBrush}\"/><Setter Property=\"BorderBrush\" Value=\"{ThemeResource CardStrokeColorDefaultBrush}\"/><Setter Property=\"BorderThickness\" Value=\"1\"/><Setter Property=\"CornerRadius\" Value=\"6\"/></Style>"
            + "<Style x:Key=\"Row\" TargetType=\"ListViewItem\" BasedOn=\"{StaticResource DefaultListViewItemStyle}\"><Setter Property=\"HorizontalContentAlignment\" Value=\"Stretch\"/><Setter Property=\"MinHeight\" Value=\"0\"/><Setter Property=\"Padding\" Value=\"0\"/></Style>"
            + "</ResourceDictionary>");
    }
    public static Style Look(string key) => (Style)Application.Current.Resources[key];
    public static readonly FontFamily Mono = new("Cascadia Mono, Consolas");

    // MARK: text
    public static TextBlock Text(string s = "", double size = 14, string? ink = null, bool bold = false, bool mono = false)
    {
        var t = new TextBlock { Text = s, FontSize = size, VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis }; if (ink != null) t.Style = Look(ink); if (bold) t.FontWeight = FontWeights.SemiBold; if (mono) t.FontFamily = Mono; return t;
    }
    /// A label in the language in use.
    public static TextBlock Label(string key, double size = 14, string? ink = null, bool bold = false) { var t = Text("", size, ink, bold); Hub.Say(key, s => t.Text = s); return t; }
    public static TextBlock Note(string key, double size = 12) { var t = Label(key, size, "Soft"); t.TextWrapping = TextWrapping.Wrap; t.TextTrimming = TextTrimming.None; return t; }
    public static FontIcon Icon(string glyph, double size = 16) => new() { Glyph = glyph, FontSize = size };
    public static void Tip(FrameworkElement e, string s) { ToolTipService.SetToolTip(e, s.Length > 0 ? s : null); }
    public static void SayTip(FrameworkElement e, string key) => Hub.Say(key, s => { Tip(e, s); AutomationProperties.SetName(e, s); });
    public static bool Seen(this UIElement e, bool on) { var v = on ? Visibility.Visible : Visibility.Collapsed; if (e.Visibility != v) e.Visibility = v; return on; }

    // MARK: buttons
    public static Button Flat(string glyph, Action f, double size = 16)
    {
        var b = new Button { Content = Icon(glyph, size), Background = new SolidColorBrush(Colors.Transparent), BorderThickness = new(0), Padding = new(8, 6, 8, 6), VerticalAlignment = VerticalAlignment.Center }; b.Click += (_, _) => f(); return b;
    }
    /// Icon and words, or words only.
    public static Button Button(string key, Action f, string? glyph = null, bool accent = false)
    {
        var t = new TextBlock(); Hub.Say(key, s => t.Text = s); var b = new Button { VerticalAlignment = VerticalAlignment.Center }; if (accent) b.Style = Look("AccentButtonStyle");
        b.Content = glyph == null ? t : Row(6, Icon(glyph, 12), t); b.Click += (_, _) => f(); Hub.Say(key, s => AutomationProperties.SetName(b, s)); return b;
    }
    public static CheckBox Check(string key, Action<bool> f) { var c = new CheckBox { MinWidth = 0, VerticalAlignment = VerticalAlignment.Center }; Hub.Say(key, s => c.Content = s); c.Click += (_, _) => f(c.IsChecked == true); return c; }
    public static ToggleSwitch Switch(Action<bool> f) { var t = new ToggleSwitch { OnContent = "", OffContent = "", MinWidth = 0, Margin = new(0, 0, -12, 0), VerticalAlignment = VerticalAlignment.Center }; t.Toggled += (_, _) => { if (!Hub.Filling) f(t.IsOn); }; return t; }
    public static ComboBox Combo(Action<string> f, double width = double.NaN) { var c = new ComboBox { Width = width, VerticalAlignment = VerticalAlignment.Center }; c.SelectionChanged += (_, _) => { if (!Hub.Filling && c.SelectedItem is Choice x) f(x.Id); }; return c; }
    /// Rewrites the list only if it has changed: an open one would close.
    public static void Pick(this ComboBox c, IEnumerable<Choice> l, string id)
    {
        var a = l.ToList(); if (c.Tag is not List<Choice> old || !old.SequenceEqual(a)) { c.Tag = a; c.Items.Clear(); foreach (var x in a) c.Items.Add(x); }
        var k = a.FindIndex(x => x.Id == id); if (c.SelectedIndex != k) c.SelectedIndex = k;
    }
    public static TextBox Field(double width, Action<string>? done = null)
    {
        var t = new TextBox { Width = width, VerticalAlignment = VerticalAlignment.Center, IsSpellCheckEnabled = false };
        if (done != null) { t.LostFocus += (_, _) => done(t.Text); t.KeyDown += (_, e) => { if (e.Key == Windows.System.VirtualKey.Enter) { done(t.Text); t.SelectAll(); e.Handled = true; } }; } return t;
    }
    /// Not while the user is writing in it.
    public static void Put(this TextBox t, string s) { if (t.FocusState == FocusState.Unfocused && t.Text != s) t.Text = s; }
    public static MenuFlyoutItem Item(string text, Action f, string? glyph = null) { var i = new MenuFlyoutItem { Text = text }; if (glyph != null) i.Icon = Icon(glyph); i.Click += (_, _) => f(); return i; }

    // MARK: layout
    public static StackPanel Row(double gap, params UIElement[] l) { var p = new StackPanel { Orientation = Orientation.Horizontal, Spacing = gap, VerticalAlignment = VerticalAlignment.Center }; foreach (var e in l) p.Children.Add(e); return p; }
    public static StackPanel Column(double gap, params UIElement[] l) { var p = new StackPanel { Spacing = gap }; foreach (var e in l) p.Children.Add(e); return p; }
    /// "a" automatic, "*" what is left, a number for points; e.g. Grid(columns: "a * 80").
    public static Grid Cells(string rows, string columns, params (int row, int column, FrameworkElement e)[] l)
    {
        static GridLength Size(string s) => s == "a" ? GridLength.Auto : s == "*" ? new(1, GridUnitType.Star) : new(double.Parse(s, System.Globalization.CultureInfo.InvariantCulture));
        var g = new Grid(); foreach (var r in rows.Split(' ', StringSplitOptions.RemoveEmptyEntries)) g.RowDefinitions.Add(new() { Height = Size(r) }); foreach (var c in columns.Split(' ', StringSplitOptions.RemoveEmptyEntries)) g.ColumnDefinitions.Add(new() { Width = Size(c) });
        foreach (var (r, c, e) in l) g.Put(e, r, c); return g;
    }
    public static void Put(this Grid g, FrameworkElement e, int row, int column, int columns = 1) { Grid.SetRow(e, row); Grid.SetColumn(e, column); Grid.SetColumnSpan(e, columns); g.Children.Add(e); }
    public static Border Line(bool upright = false) => new() { Style = Look("Line"), Height = upright ? double.NaN : 1, Width = upright ? 1 : double.NaN };
    public static T With<T>(this T e, Action<T> f) { f(e); return e; }
    /// Title of a page with its controls on the right.
    public static Grid Head(string key, TextBlock note, params UIElement[] controls)
    {
        var g = Cells("40", "a * a", (0, 0, Label(key, 15, bold: true)), (0, 1, note.With(n => n.Margin = new(10, 0, 10, 0))), (0, 2, Row(8, controls))); g.Padding = new(14, 0, 10, 0); return g;
    }
    public static T? Inside<T>(DependencyObject o) where T : DependencyObject
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++) { var c = VisualTreeHelper.GetChild(o, i); if (c is T t) return t; if (Inside<T>(c) is { } d) return d; } return null;
    }
    public static bool AtEnd(ScrollViewer? v) => v == null || v.VerticalOffset >= v.ScrollableHeight - 8;

    // MARK: pictures and clipboard
    /// Red, green, blue as the engine sends them, into the order Windows wants.
    public static void Pour(ref WriteableBitmap? m, int w, int h, byte[] px)
    {
        for (var i = 0; i + 3 < px.Length; i += 4) { (px[i], px[i + 2]) = (px[i + 2], px[i]); px[i + 3] = 255; }
        if (m == null || m.PixelWidth != w || m.PixelHeight != h) m = new WriteableBitmap(w, h); using (var s = m.PixelBuffer.AsStream()) s.Write(px, 0, Math.Min(px.Length, w * h * 4)); m.Invalidate();
    }
    /// The drawing of Feld Hell, which is read by eye.
    public static WriteableBitmap? Hell(System.Text.Json.Nodes.JsonNode? g)
    {
        if (g == null) return null; int w = Hub.I(g["width"]), h = Hub.I(g["height"]); var a = Convert.FromBase64String(Hub.S(g["pixels"])); if (w < 1 || h < 1 || a.Length < w * h) return null;
        var px = new byte[w * h * 4]; for (var i = 0; i < w * h; i++) px[4 * i] = px[4 * i + 1] = px[4 * i + 2] = a[i]; WriteableBitmap? m = null; Pour(ref m, w, h, px); return m;
    }
    public static void Copy(string s) { var d = new DataPackage(); d.SetText(s); try { Clipboard.SetContent(d); } catch (System.Runtime.InteropServices.COMException) { } }
    public static Color Rgb(int r, int g, int b, int a = 255) => Color.FromArgb((byte)a, (byte)r, (byte)g, (byte)b);
    public static SolidColorBrush Ink(int r, int g, int b, int a = 255) => new(Rgb(r, g, b, a));
    static readonly string[] SureInks = ["Soft", "Warn", "Good"];
    public static void Sure(TextBlock t, int sure) { t.FontFamily = (FontFamily)Application.Current.Resources["SymbolThemeFontFamily"]; t.Text = sure == 2 ? "\uEC61" : sure == 1 ? "\uF16B" : "\uE9CE"; t.Style = Look(SureInks[Math.Clamp(sure, 0, 2)]); }
}

/// Page still empty: says what will arrive there.
sealed class Blank
{
    readonly TextBlock title = Ui.Text("", 15, "Soft", true), text = Ui.Text("", 13, "Soft"); public readonly StackPanel View;
    public Blank(string glyph, params UIElement[] more)
    {
        text.TextWrapping = TextWrapping.Wrap; text.TextAlignment = TextAlignment.Center; text.TextTrimming = TextTrimming.None; title.HorizontalAlignment = HorizontalAlignment.Center;
        View = Ui.Column(6, Ui.Icon(glyph, 28).With(i => i.Opacity = 0.4), title, text); foreach (var e in more) View.Children.Add(e); View.MaxWidth = 380; View.Margin = new(16); View.VerticalAlignment = VerticalAlignment.Center; View.HorizontalAlignment = HorizontalAlignment.Center;
    }
    public void Say(string a, string b) { title.Text = a; text.Text = b; }
}

/// A list that changes a little at a time: only the rows that are different are written again, so that place and selection stay.
sealed class Rows<T> where T : class
{
    public readonly ListView View; readonly ObservableCollection<object> all = []; readonly Func<T, string> key; bool changing;
    public event Action<T>? Chosen, Opened;
    public Rows(Func<T, string> k, Func<FrameworkElement> make, Action<FrameworkElement, T> fill, Action<SelectorItem, T>? dress = null)
    {
        key = k; View = new ListView { ItemsSource = all, ItemContainerStyle = Ui.Look("Row"), SelectionMode = ListViewSelectionMode.Single, Padding = new(0) };
        View.ItemTemplate = (DataTemplate)XamlReader.Load("<DataTemplate xmlns=\"http://schemas.microsoft.com/winfx/2006/xaml/presentation\"><Grid/></DataTemplate>");
        View.ContainerContentChanging += (_, a) =>
        {
            if (a.InRecycleQueue || a.ItemContainer.ContentTemplateRoot is not Grid g) return; if (g.Children.Count == 0) g.Children.Add(make());
            fill((FrameworkElement)g.Children[0], (T)a.Item); dress?.Invoke(a.ItemContainer, (T)a.Item); AutomationProperties.SetName(a.ItemContainer, string.Join(", ", Words(g).Where(s => s.Length > 0 && (s[0] < '\uE000' || s[0] > '\uF8FF')))); a.Handled = true;
        };
        View.SelectionChanged += (_, _) => { if (!changing && View.SelectedItem is T t) Chosen?.Invoke(t); };
        View.DoubleTapped += (_, _) => { if (View.SelectedItem is T t) Opened?.Invoke(t); };
    }
    /// What a screen reader says of a row: the words in it, without the drawings.
    static IEnumerable<string> Words(UIElement e) => e.Visibility != Visibility.Visible ? [] : e switch { TextBlock t => [t.Text], Panel p => p.Children.SelectMany(Words), _ => [] };
    public T? Selected => View.SelectedItem as T;
    public IEnumerable<T> Items => all.OfType<T>();
    public int Count => all.Count;
    public void Select(string? k) { changing = true; View.SelectedItem = k == null ? null : all.OfType<T>().FirstOrDefault(x => key(x) == k); changing = false; }
    /// What the row under the pointer holds.
    public static T? Under(RoutedEventArgs e, ListView v) { var d = e.OriginalSource as DependencyObject; while (d != null && d is not SelectorItem) d = VisualTreeHelper.GetParent(d); return d is SelectorItem i ? v.ItemFromContainer(i) as T : null; }
    /// `follow`: it stays at its end if that is where it was.
    public void Show(IReadOnlyList<T> l, bool follow = false)
    {
        changing = true; var chosen = Selected is { } c ? key(c) : null; var end = follow && Ui.AtEnd(Ui.Inside<ScrollViewer>(View)); var grown = all.Count != l.Count;
        var want = l.Select(key).ToHashSet(); for (var i = all.Count - 1; i >= 0; i--) if (!want.Contains(key((T)all[i]))) all.RemoveAt(i);
        for (var i = 0; i < l.Count; i++)
        {
            if (i < all.Count && key((T)all[i]) == key(l[i])) { if (!all[i].Equals(l[i])) all[i] = l[i]; }
            else { for (var j = i + 1; j < all.Count; j++) if (key((T)all[j]) == key(l[i])) { all.RemoveAt(j); break; } all.Insert(i, l[i]); }
        }
        if (chosen != null && (Selected is not { } s || key(s) != chosen)) View.SelectedItem = all.OfType<T>().FirstOrDefault(x => key(x) == chosen);
        changing = false; if (end && grown && all.Count > 0) View.DispatcherQueue.TryEnqueue(() => { if (all.Count > 0) View.ScrollIntoView(all[^1]); });
    }
}

/// A few choices side by side, one of them pressed.
sealed class Segments
{
    public readonly StackPanel View = new() { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center }; string[] names = [];
    public event Action<string>? Chosen;
    public void Show(string[] l, string on)
    {
        if (!l.SequenceEqual(names))
        {
            names = l; View.Children.Clear();
            for (var i = 0; i < l.Length; i++)
            {
                var n = l[i]; var b = new Microsoft.UI.Xaml.Controls.Primitives.ToggleButton { Content = n, Padding = new(10, 5, 10, 6), Margin = new(i == 0 ? 0 : -1, 0, 0, 0), CornerRadius = new(i == 0 ? 4 : 0, i == l.Length - 1 ? 4 : 0, i == l.Length - 1 ? 4 : 0, i == 0 ? 4 : 0) };
                b.Click += (_, _) => { Mark(n); Chosen?.Invoke(n); }; View.Children.Add(b);
            }
        }
        Mark(on);
    }
    void Mark(string on) { foreach (var b in View.Children.OfType<Microsoft.UI.Xaml.Controls.Primitives.ToggleButton>()) b.IsChecked = (string)b.Content == on; }
}

/// Lines up its contents and wraps when the line is full.
sealed partial class Wrap : Panel
{
    public double Gap = 5;
    (Size, List<Rect>) Place(double width)
    {
        double x = 0, y = 0, tall = 0, wide = 0; var at = new List<Rect>();
        foreach (var c in Children) { var s = c.DesiredSize; if (x > 0 && x + s.Width > width) { x = 0; y += tall + Gap; tall = 0; } at.Add(new Rect(x, y, s.Width, s.Height)); x += s.Width + Gap; tall = Math.Max(tall, s.Height); wide = Math.Max(wide, x - Gap); }
        return (new Size(wide, y + tall), at);
    }
    protected override Size MeasureOverride(Size a) { foreach (var c in Children) c.Measure(new Size(a.Width, double.PositiveInfinity)); return Place(a.Width).Item1; }
    protected override Size ArrangeOverride(Size a) { var l = Place(a.Width).Item2; for (var i = 0; i < l.Count; i++) Children[i].Arrange(l[i]); return a; }
}

/// Draggable divider between two parts of the window.
sealed partial class Grip : Grid
{
    readonly bool upright; double from, start; bool live;
    public Func<double> Value = () => 0; public Action<double> Set = _ => { }; public Action Done = () => { }; public double Sign = 1;
    public Grip(bool upright)
    {
        this.upright = upright; Background = new SolidColorBrush(Colors.Transparent); if (upright) Width = 7; else Height = 7; var l = Ui.Line(upright); if (upright) l.HorizontalAlignment = HorizontalAlignment.Center; else l.VerticalAlignment = VerticalAlignment.Center; Children.Add(l);
        ProtectedCursor = InputSystemCursor.Create(upright ? InputSystemCursorShape.SizeWestEast : InputSystemCursorShape.SizeNorthSouth);
        PointerPressed += (_, e) => { live = CapturePointer(e.Pointer); from = At(e); start = Value(); };
        PointerMoved += (_, e) => { if (live) Set(start + Sign * (At(e) - from)); };
        PointerReleased += (_, e) => { if (live) { live = false; ReleasePointerCapture(e.Pointer); Done(); } }; PointerCaptureLost += (_, _) => live = false;
    }
    double At(PointerRoutedEventArgs e) { var p = e.GetCurrentPoint(null).Position; return upright ? p.X : p.Y; }
}
