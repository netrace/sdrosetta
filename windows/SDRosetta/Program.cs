using System.IO;
using System.Windows;

namespace SDRosetta;

static class Program
{
    /// Trials: --trial (folder of its own, nothing reported) --file F.wav --photos FOLDER --when SECONDS --language en --look dark
    public static string? Option(string k) { var a = Environment.GetCommandLineArgs(); var i = Array.IndexOf(a, k); return i >= 0 && i + 1 < a.Length ? a[i + 1] : null; }
    public static bool Trial => Environment.GetCommandLineArgs().Contains("--trial");

    [STAThread]
    static int Main()
    {
        var app = new Application { ThemeMode = ThemeMode.System };
        app.DispatcherUnhandledException += (_, e) => { Told(e.Exception); e.Handled = true; };
        AppDomain.CurrentDomain.UnhandledException += (_, e) => { if (e.ExceptionObject is Exception x) Told(x); };
        MainWindow w; try { w = new MainWindow(); } catch (Exception e) { Told(e); return 1; }       // without a window there is nothing to go on with
        return app.Run(w);
    }
    /// In the trials the error goes beside the photographs and the program ends; otherwise the user reads it.
    static void Told(Exception e)
    {
        if (Option("--photos") is { } f) { File.WriteAllText(Path.Combine(f, "error.txt"), e.ToString()); Environment.Exit(2); }
        MessageBox.Show(e.Message, "SDRosetta", MessageBoxButton.OK, MessageBoxImage.Error);
    }
}
