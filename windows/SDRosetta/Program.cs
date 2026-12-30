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
        app.DispatcherUnhandledException += (_, e) => {
            if (Option("--photos") is { } f) { File.WriteAllText(Path.Combine(f, "error.txt"), e.Exception.ToString()); Environment.Exit(2); }
            MessageBox.Show(e.Exception.Message, "SDRosetta", MessageBoxButton.OK, MessageBoxImage.Error); e.Handled = true;
        };
        return app.Run(new MainWindow());
    }
}
