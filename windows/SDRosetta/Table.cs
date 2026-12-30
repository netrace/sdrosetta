using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Media;

namespace SDRosetta;

/// A list with columns. Made here because the Windows 11 look does not draw the columns of WPF's own ListView. The last column takes the room that is left.
sealed class Table : ListBox
{
    readonly Grid head = new() { Margin = new(10, 4, 10, 4) }; readonly FrameworkElementFactory row = new(typeof(Grid)); int count;
    /// What goes into the window: the titles and, below, the rows.
    public DockPanel Whole { get; } = new();
    public Table()
    {
        BorderThickness = new(0); Background = Brushes.Transparent; HorizontalContentAlignment = HorizontalAlignment.Stretch; Padding = new(0);
        ScrollViewer.SetHorizontalScrollBarVisibility(this, ScrollBarVisibility.Disabled); VirtualizingPanel.SetVirtualizationMode(this, VirtualizationMode.Recycling);
        ItemTemplate = new DataTemplate { VisualTree = row }; DockPanel.SetDock(head, Dock.Top); Whole.Children.Add(head); Whole.Children.Add(this);
        var box = new FrameworkElementFactory(typeof(Border), "box"); box.SetValue(Border.PaddingProperty, new Thickness(10, 3, 10, 3)); box.SetValue(Border.CornerRadiusProperty, new CornerRadius(4)); box.SetValue(Border.BackgroundProperty, Brushes.Transparent);
        box.AppendChild(new FrameworkElementFactory(typeof(ContentPresenter)));
        var t = new ControlTemplate(typeof(ListBoxItem)) { VisualTree = box };
        t.Triggers.Add(new Trigger { Property = IsMouseOverProperty, Value = true, Setters = { new Setter(Border.BackgroundProperty, Shade(40, 128, 128, 128), "box") } });
        t.Triggers.Add(new Trigger { Property = ListBoxItem.IsSelectedProperty, Value = true, Setters = { new Setter(Border.BackgroundProperty, Shade(90, 0, 120, 212), "box") } });
        var s = new Style(typeof(ListBoxItem)); s.Setters.Add(new Setter(TemplateProperty, t)); s.Setters.Add(new Setter(ForegroundProperty, new DynamicResourceExtension("TextFillColorPrimaryBrush"))); s.Setters.Add(new Setter(HorizontalContentAlignmentProperty, HorizontalAlignment.Stretch)); s.Setters.Add(new Setter(FocusVisualStyleProperty, null)); ItemContainerStyle = s;
    }
    static Brush Shade(byte a, byte r, byte g, byte b) { var x = new SolidColorBrush(Color.FromArgb(a, r, g, b)); x.Freeze(); return x; }
    /// Before the first rows are shown. Width 0: what is left. Returns the title, to be written.
    public TextBlock Column(string path, double width, bool bold = false, bool right = false, string? weight = null, string? shade = null)
    {
        var t = new FrameworkElementFactory(typeof(TextBlock)); t.SetBinding(TextBlock.TextProperty, new Binding(path)); t.SetValue(TextBlock.TextTrimmingProperty, TextTrimming.CharacterEllipsis);
        if (bold) t.SetValue(TextBlock.FontWeightProperty, FontWeights.SemiBold); if (weight != null) t.SetBinding(TextBlock.FontWeightProperty, new Binding(weight)); if (shade != null) t.SetBinding(OpacityProperty, new Binding(shade));
        if (right) t.SetValue(TextBlock.TextAlignmentProperty, TextAlignment.Right);
        return Column(t, width, right);
    }
    public TextBlock Column(FrameworkElementFactory cell, double width, bool right = false)
    {
        var w = width > 0 ? new GridLength(width) : new GridLength(1, GridUnitType.Star); var gap = new Thickness(0, 0, 12, 0);
        var c = new FrameworkElementFactory(typeof(ColumnDefinition)); c.SetValue(ColumnDefinition.WidthProperty, w); row.AppendChild(c);
        cell.SetValue(Grid.ColumnProperty, count); cell.SetValue(MarginProperty, gap); cell.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center); row.AppendChild(cell);
        var t = new TextBlock { Margin = gap, Opacity = 0.65, FontSize = 12, FontFamily = new("Segoe UI"), TextTrimming = TextTrimming.CharacterEllipsis, TextAlignment = right ? TextAlignment.Right : TextAlignment.Left };
        head.ColumnDefinitions.Add(new() { Width = w }); Grid.SetColumn(t, count++); head.Children.Add(t); return t;
    }
}
