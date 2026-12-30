using System.Runtime.InteropServices;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Markup;
using Microsoft.UI.Xaml.XamlTypeInfo;

namespace SDRosetta;

static class Program
{
    /// Trials: --trial (folder of its own, nothing reported) --file F.wav --photos FOLDER --when SECONDS --language en --look dark
    public static string? Option(string k) { var a = Environment.GetCommandLineArgs(); var i = Array.IndexOf(a, k); return i >= 0 && i + 1 < a.Length ? a[i + 1] : null; }
    public static bool Trial => Environment.GetCommandLineArgs().Contains("--trial");

    [STAThread]
    static void Main()
    {
        AppDomain.CurrentDomain.UnhandledException += (_, e) => { if (e.ExceptionObject is Exception x) Told(x); };
        if (Updater.Wait()) return;
        WinRT.ComWrappersSupport.InitializeComWrappers();
        Application.Start(p => { SynchronizationContext.SetSynchronizationContext(new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread())); _ = new App(); });
    }
    /// In the trials the error goes beside the photographs and the program ends; otherwise the user reads it.
    public static void Told(Exception e)
    {
        if (Option("--photos") is { } f) { Directory.CreateDirectory(f); File.WriteAllText(Path.Combine(f, "error.txt"), e.ToString()); Environment.Exit(2); }
        if (Trial) { File.WriteAllText(Path.Combine(Path.GetTempPath(), "SDRosetta-error.txt"), e.ToString()); Environment.Exit(2); }
        MessageBox(0, e.Message, "SDRosetta", 0x10);
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "MessageBoxW")] static extern int MessageBox(nint owner, string text, string title, uint kind);
}

/// There are no XAML files: the types of the ready-made controls are asked of the library itself.
sealed partial class App : Application, IXamlMetadataProvider
{
    XamlControlsXamlMetaDataProvider? types; XamlControlsXamlMetaDataProvider Types => types ??= new();
    MainWindow? window;
    public App() { UnhandledException += (_, e) => { e.Handled = true; Program.Told(e.Exception); }; }
    protected override void OnLaunched(LaunchActivatedEventArgs a)
    {
        try { Resources.MergedDictionaries.Add(new XamlControlsResources()); Resources.MergedDictionaries.Add(Ui.Styles()); window = new MainWindow(); window.Activate(); }
        catch (Exception e) { Program.Told(e); Exit(); }        // without a window there is nothing to go on with
    }
    public IXamlType GetXamlType(Type t) => Types.GetXamlType(t);
    public IXamlType GetXamlType(string n) => Types.GetXamlType(n);
    public XmlnsDefinition[] GetXmlnsDefinitions() => Types.GetXmlnsDefinitions();
}
