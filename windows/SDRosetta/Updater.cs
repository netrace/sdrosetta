using System.Diagnostics;
using System.Net.Http;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using static SDRosetta.Hub;

namespace SDRosetta;

/// Updates from the GitHub releases whose tag is `windows-X.Y`. Looking asks only for the list of versions and sends nothing about the user;
/// installing happens only on a click, and only if the installer carries the author's signature (the same as for the Mac, `scripts/sign.swift`).
sealed class Updater
{
    const string Key = "A3+b2FGm/5OgDDALBiyaJXTYdqnprNxImzIQ0FCJJr4=", Releases = "https://api.github.com/repos/netrace/sdrosetta/releases?per_page=30", Tag = "windows-"; const int Largest = 400_000_000;
    public static readonly Version Mine = typeof(Updater).Assembly.GetName().Version is { } v ? new(v.Major, v.Minor) : new(0, 0);
    sealed record Release(Version Version, string Page, string? File, string? Signature);
    enum State { Idle, Checking, Found, Loading, Installing, Failed }

    /// Trials ask only this computer, and only if told to.
    static readonly string? Test = Program.Trial && Program.Option("--update-feed") is { } f && Uri.TryCreate(f, UriKind.Absolute, out var u) && u.Host == "127.0.0.1" ? f : null;
    static readonly string? Feed = Program.Trial ? Test : Releases; static string TrueKey => Test != null && Program.Option("--update-key") is { } k ? k : Key;
    static readonly string Kept = Path.Combine(Path.GetDirectoryName(Speech.Folder)!, "update.json"), Place = Path.Combine(Path.GetDirectoryName(Speech.Folder)!, "Update");

    public readonly Border View; readonly TextBlock say = Ui.Text(); readonly ProgressBar bar = new() { Width = 180, Maximum = 1, VerticalAlignment = VerticalAlignment.Center }; readonly Button news, install, skip; readonly HttpClient web = new() { Timeout = TimeSpan.FromMinutes(30) }; readonly JsonObject kept = []; readonly Action close;
    State state; Release? release; string why = "";
    public event Action? Changed;
    public bool Busy => state is State.Checking or State.Loading or State.Installing;
    public bool Auto { get => kept["auto"] == null || B(kept["auto"]); set { kept["auto"] = value; Keep(); } }

    public Updater(Action quit)
    {
        close = quit; web.DefaultRequestHeaders.UserAgent.ParseAdd("SDRosetta"); web.DefaultRequestHeaders.Accept.ParseAdd("application/vnd.github+json"); web.DefaultRequestHeaders.Accept.ParseAdd("*/*");
        if (!Program.Trial) try { if (JsonNode.Parse(File.ReadAllText(Kept)) is JsonObject o) foreach (var (k, v) in o) kept[k] = v?.DeepClone(); } catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { }
        news = Ui.Button("updNews", News); install = Ui.Button("updInstall", () => _ = Install(), accent: true); skip = Ui.Flat("\uE711", Skip, 12); Ui.SayTip(skip, "updSkip");
        View = new Border { Visibility = Visibility.Collapsed, Background = Ui.Ink(56, 150, 240, 36), Child = Ui.Cells("40", "a * a", (0, 0, Ui.Icon("\uE896").With(i => i.Margin = new(14, 0, 10, 0))), (0, 1, say), (0, 2, Ui.Row(8, bar, news, install, skip).With(r => r.Margin = new(8, 0, 10, 0)))) };
        Say(Show); On("state", _ => Show()); try { if (Directory.Exists(Place)) Directory.Delete(Place, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
    void Keep() { if (Program.Trial) return; try { Directory.CreateDirectory(Path.GetDirectoryName(Kept)!); File.WriteAllText(Kept, kept.ToJsonString()); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } }
    void Turn(State s, string reason = "")
    {
        state = s; why = reason; Show(); Changed?.Invoke(); if (Test != null) try { File.AppendAllText(Path.Combine(Path.GetTempPath(), "SDRosetta-update.txt"), $"{s} {reason}\n"); } catch (IOException) { }
    }
    void Show()
    {
        if (!View.Seen(release != null) || release is not { } r) return; var busy = state is State.Loading or State.Installing; var recording = Last("state")?["recording"] != null;
        say.Text = state switch { State.Loading => T("updLoading", r.Version), State.Installing => T("updInstalling"), State.Failed => why, _ => T("updFound", r.Version, Mine) }; say.Style = Ui.Look(state == State.Failed ? "Warn" : "Plain"); Ui.Tip(say, say.Text);
        bar.Seen(busy); bar.IsIndeterminate = state == State.Installing; foreach (var b in new[] { news, install, skip }) b.Seen(!busy); install.IsEnabled = !recording; Ui.Tip(install, T(recording ? "updRecording" : "updInstallHelp"));
    }

    // MARK: looking
    /// By itself once a day, also when the program stays open for days: called every now and then.
    public void Daily()
    {
        if (Feed == null || !Auto || state != State.Idle) return; var last = D(kept["last"]) ?? 0; if (Math.Abs(DateTimeOffset.UtcNow.ToUnixTimeSeconds() - last) > 86400) _ = Look(false);
    }
    /// `asked`: the user wants an answer even if there is nothing new.
    public async Task Look(bool asked)
    {
        if (Busy || Feed == null) return; Turn(State.Checking); Release? r = null; var answered = false;
        try { using var stop = new CancellationTokenSource(TimeSpan.FromSeconds(20)); r = Newest(await web.GetStringAsync(Feed, stop.Token)); answered = true; } catch (Exception e) when (e is HttpRequestException or OperationCanceledException or JsonException or InvalidOperationException) { }
        if (!answered) { Turn(release == null ? State.Idle : State.Found); if (asked) await StationsPanel.Tell(T("updNoAnswer"), T("updNoAnswerText")); return; }
        kept["last"] = DateTimeOffset.UtcNow.ToUnixTimeSeconds(); Keep();
        if (r == null || r.Version <= Mine) { release = null; Turn(State.Idle); if (asked) await StationsPanel.Tell(T("updNone"), T("updNoneText", Mine)); return; }
        if (!asked && S(kept["skipped"]) == r.Version.ToString()) { Turn(State.Idle); return; }
        release = r; Turn(State.Found); if (Test != null && Environment.GetCommandLineArgs().Contains("--update-now")) await Install();
    }
    /// The Mac's releases are in the same list, with other tags.
    static Release? Newest(string s)
    {
        Release? best = null;
        foreach (var x in L(JsonNode.Parse(s)))
        {
            var t = S(x["tag_name"]); if (B(x["draft"]) || !t.StartsWith(Tag) || !Version.TryParse(t[Tag.Length..], out var v) || t != Tag + v || best != null && v <= best.Version) continue; var name = $"SDRosetta-{v}-Windows.exe";
            string? file(string n) => L(x["assets"]).Where(a => S(a["name"]) == n).Select(a => S(a["browser_download_url"])).FirstOrDefault(a => a.StartsWith("https://") || Test != null && a.StartsWith("http://127.0.0.1:"));
            best = new(v, $"https://github.com/netrace/sdrosetta/releases/tag/{t}", file(name), file(name + ".sig"));
        }
        return best;
    }
    /// Not now: silent until the next version.
    void Skip() { if (release is { } r) { kept["skipped"] = r.Version.ToString(); Keep(); } release = null; Turn(State.Idle); }
    void News() { if (release is { } r) _ = Windows.System.Launcher.LaunchUriAsync(new(r.Page)); }

    // MARK: installing
    sealed class Refused(string s) : Exception(s);
    async Task Install()
    {
        if (release is not { } r || state is not (State.Found or State.Failed)) return;
        // only a copy put there by the installer can be replaced by it
        if (r.File == null || r.Signature == null || !File.Exists(Path.Combine(AppContext.BaseDirectory, "unins000.exe"))) { News(); return; }
        bar.Value = 0; Turn(State.Loading);
        try
        {
            var bytes = await Load(r.File); var sign = (await web.GetStringAsync(r.Signature)).Trim(); Turn(State.Installing); var path = Path.Combine(Place, $"SDRosetta-{r.Version}-Windows.exe");
            // what was checked is what gets opened: from here on nobody else can write in the file
            var held = await Task.Run(() =>
            {
                byte[] s; try { s = Convert.FromBase64String(sign); } catch (FormatException) { throw new Refused(T("updBad")); }
                if (!Signature.Good(Convert.FromBase64String(TrueKey), s, bytes)) throw new Refused(T("updBad"));
                Directory.CreateDirectory(Place); using (var w = File.Create(path)) w.Write(bytes); var h = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
                // an old installer, signed too, must not pass for a new one
                if (h.Length != bytes.Length || !System.Security.Cryptography.SHA256.HashData(h).AsSpan().SequenceEqual(System.Security.Cryptography.SHA256.HashData(bytes)) || !Version.TryParse(FileVersionInfo.GetVersionInfo(path).ProductVersion?.Trim(), out var v) || v != r.Version) { h.Dispose(); throw new Refused(T("updBad")); }
                return h;
            });
            // the installer waits for this program to end (`Running`), then opens the new one
            Process.Start(new ProcessStartInfo(path, "/SILENT /SUPPRESSMSGBOXES /NORESTART /RELAUNCH=1") { UseShellExecute = false }); GC.KeepAlive(held); Turn(State.Installing, "started"); close();
        }
        catch (Refused e) { Turn(State.Failed, e.Message); }
        catch (Exception e) when (e is HttpRequestException or OperationCanceledException) { Turn(State.Failed, T("updNoLoad")); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.ComponentModel.Win32Exception) { Turn(State.Failed, e.Message); }
    }
    async Task<byte[]> Load(string url)
    {
        using var a = await web.GetAsync(url, HttpCompletionOption.ResponseHeadersRead); a.EnsureSuccessStatusCode(); var size = a.Content.Headers.ContentLength ?? 0; if (size > Largest) throw new Refused(T("updBad"));
        using var from = await a.Content.ReadAsStreamAsync(); var to = new MemoryStream((int)size); var b = new byte[1 << 17]; int k;
        while ((k = await from.ReadAsync(b)) > 0) { to.Write(b, 0, k); if (to.Length > Largest) throw new Refused(T("updBad")); if (size > 0) bar.Value = (double)to.Length / size; }
        return to.ToArray();
    }
    /// The installer looks for this name to know whether the program is still open.
    public static readonly Mutex Running = new(false, "SDRosetta-running");
}
