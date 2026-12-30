using System.Diagnostics;
using System.Net.Http;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using static SDRosetta.Hub;

namespace SDRosetta;

/// Updates from the GitHub releases, `vX.Y`, the same for Mac and Windows: those without an installer for Windows are passed over. Looking asks only for the list of versions and sends nothing about the user;
/// installing happens when the program is closed, or on a click, and only if the installer carries the author's signature (the same as for the Mac, `scripts/sign.swift`).
sealed class Updater
{
    const string Key = "A3+b2FGm/5OgDDALBiyaJXTYdqnprNxImzIQ0FCJJr4=", Releases = "https://api.github.com/repos/netrace/sdrosetta/releases?per_page=30", Tag = "v"; const int Largest = 400_000_000;
    public static readonly Version Mine = typeof(Updater).Assembly.GetName().Version is { } v ? new(v.Major, v.Minor) : new(0, 0);
    sealed record Release(Version Version, string Page, string? File, string? Signature);
    enum State { Idle, Checking, Found, Loading, Installing, Ready, Failed }

    /// Trials ask only this computer, and only if told to.
    static readonly string? Test = Program.Trial && Program.Option("--update-feed") is { } f && Uri.TryCreate(f, UriKind.Absolute, out var u) && u.Host == "127.0.0.1" ? f : null;
    static readonly string? Feed = Program.Trial ? Test : Releases; static string TrueKey => Test != null && Program.Option("--update-key") is { } k ? k : Key;
    static readonly string Kept = Path.Combine(Path.GetDirectoryName(Speech.Folder)!, "update.json"), Place = Path.Combine(Path.GetDirectoryName(Speech.Folder)!, "Update");

    public readonly Border View; readonly TextBlock say = Ui.Text(); readonly ProgressBar bar = new() { Width = 180, Maximum = 1, VerticalAlignment = VerticalAlignment.Center }; readonly Button news, install, skip; readonly HttpClient web = new() { Timeout = TimeSpan.FromMinutes(30) }; readonly JsonObject kept = []; readonly Action close;
    State state; Release? release; string why = ""; bool quiet; string? ready; FileStream? held;
    public event Action? Changed;
    public bool Busy => state is State.Checking or State.Loading or State.Installing;
    public bool Auto { get => kept["auto"] == null || B(kept["auto"]); set { kept["auto"] = value; Keep(); } }

    /// New versions are fetched by themselves and installed when the program is closed.
    public bool Silent { get => Test != null ? Environment.GetCommandLineArgs().Contains("--update-silent") : kept["silent"] == null || B(kept["silent"]); set { kept["silent"] = value; Keep(); if (value && state == State.Found) _ = Prepare(); else if (!value && state == State.Ready) { Drop(); Turn(State.Found); } } }

    public Updater(Action quit)
    {
        close = quit; web.DefaultRequestHeaders.UserAgent.ParseAdd("SDRosetta"); web.DefaultRequestHeaders.Accept.ParseAdd("application/vnd.github+json"); web.DefaultRequestHeaders.Accept.ParseAdd("*/*");
        if (!Program.Trial) try { if (JsonNode.Parse(File.ReadAllText(Kept)) is JsonObject o) foreach (var (k, v) in o) kept[k] = v?.DeepClone(); } catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { }
        news = Ui.Button("updNews", News); install = Ui.Button("updInstall", () => _ = Install(), accent: true); skip = Ui.Flat("\uE711", Skip, 12); Ui.SayTip(skip, "updSkip");
        View = new Border { Visibility = Visibility.Collapsed, Background = Ui.Ink(56, 150, 240, 36), Child = Ui.Cells("40", "a * a", (0, 0, Ui.Icon("\uE896").With(i => i.Margin = new(14, 0, 10, 0))), (0, 1, say), (0, 2, Ui.Row(8, bar, news, install, skip).With(r => r.Margin = new(8, 0, 10, 0)))) };
        Say(Show); On("state", _ => Show()); try { if (Directory.Exists(Place)) foreach (var f in Directory.GetFiles(Place)) if (Path.GetFileName(f).Split('-') is not [_, var n, _] || !Version.TryParse(n, out var v) || v <= Mine) File.Delete(f); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
    void Keep() { if (Program.Trial) return; try { Directory.CreateDirectory(Path.GetDirectoryName(Kept)!); File.WriteAllText(Kept, kept.ToJsonString()); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } }
    void Turn(State s, string reason = "")
    {
        state = s; why = reason; Show(); Changed?.Invoke(); if (Test != null) try { File.AppendAllText(Path.Combine(Path.GetTempPath(), "SDRosetta-update.txt"), $"{s} {reason}\n"); } catch (IOException) { }
    }
    void Show()
    {
        if (!View.Seen(release != null && !quiet) || release is not { } r) return; var busy = state is State.Loading or State.Installing; var recording = Last("state")?["recording"] != null;
        say.Text = state switch { State.Loading => T("updLoading", r.Version), State.Installing => T("updInstalling"), State.Failed => why, State.Ready => T("updReady", r.Version), _ => T("updFound", r.Version, Mine) }; say.Style = Ui.Look(state == State.Failed ? "Warn" : "Plain"); Ui.Tip(say, say.Text);
        bar.Seen(busy); bar.IsIndeterminate = state == State.Installing; foreach (var b in new[] { news, install, skip }) b.Seen(!busy); install.IsEnabled = !recording; Ui.Tip(install, T(recording ? "updRecording" : state == State.Ready ? "updReadyHelp" : "updInstallHelp"));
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
        if (Busy || Feed == null) return; if (state == State.Ready) return; Turn(State.Checking); Release? r = null; var answered = false;
        try { using var stop = new CancellationTokenSource(TimeSpan.FromSeconds(20)); r = Newest(await web.GetStringAsync(Feed, stop.Token)); answered = true; } catch (Exception e) when (e is HttpRequestException or OperationCanceledException or JsonException or InvalidOperationException) { }
        if (!answered) { Turn(release == null ? State.Idle : State.Found); if (asked) await StationsPanel.Tell(T("updNoAnswer"), T("updNoAnswerText")); return; }
        kept["last"] = DateTimeOffset.UtcNow.ToUnixTimeSeconds(); Keep();
        if (r == null || r.Version <= Mine) { release = null; Turn(State.Idle); if (asked) await StationsPanel.Tell(T("updNone"), T("updNoneText", Mine)); return; }
        if (!asked && S(kept["skipped"]) == r.Version.ToString()) { Turn(State.Idle); return; }
        release = r; Turn(State.Found); if (Silent) await Prepare(); if (Test != null && Environment.GetCommandLineArgs().Contains("--update-now")) await Install();
    }
    /// A release can be for the Mac alone: without the Windows installer it is not offered. Up to 0.5 the tags were `windows-X.Y`.
    static Release? Newest(string s)
    {
        Release? best = null;
        foreach (var x in L(JsonNode.Parse(s)))
        {
            var t = S(x["tag_name"]); if (B(x["draft"]) || !t.StartsWith(Tag) || !Version.TryParse(t[Tag.Length..], out var v) || t != Tag + v || best != null && v <= best.Version) continue; var name = $"SDRosetta-{v}-Windows.exe";
            string? file(string n) => L(x["assets"]).Where(a => S(a["name"]) == n).Select(a => S(a["browser_download_url"])).FirstOrDefault(a => a.StartsWith("https://") || Test != null && a.StartsWith("http://127.0.0.1:"));
            if (file(name) is { } exe) best = new(v, $"https://github.com/netrace/sdrosetta/releases/tag/{t}", exe, file(name + ".sig"));
        }
        return best;
    }
    /// Not now: silent until the next version.
    void Skip() { if (release is { } r) { kept["skipped"] = r.Version.ToString(); Keep(); var old = ready; Drop(); try { if (old != null) File.Delete(old); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } } release = null; Turn(State.Idle); }
    void News() { if (release is { } r) _ = Windows.System.Launcher.LaunchUriAsync(new(r.Page)); }

    // MARK: installing
    sealed class Refused(string s) : Exception(s);
    async Task Install()
    {
        if (release is not { } r || state is not (State.Found or State.Failed or State.Ready)) return;
        if (!Replaceable(r)) { News(); return; }
        try
        {
            if (state != State.Ready) await Fetch(r); Turn(State.Installing); Run("/SILENT /RELAUNCH=1"); Turn(State.Installing, "started"); close();
        }
        catch (Refused e) { Turn(State.Failed, e.Message); }
        catch (Exception e) when (e is HttpRequestException or OperationCanceledException) { Turn(State.Failed, T("updNoLoad")); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.ComponentModel.Win32Exception) { Turn(State.Failed, e.Message); }
    }
    /// Only a copy put there by the installer can be replaced by it.
    static bool Replaceable(Release r) => r.File != null && r.Signature != null && File.Exists(Path.Combine(AppContext.BaseDirectory, "unins000.exe"));
    /// Fetches and checks the new version without a word; whatever goes wrong, it is simply offered as before. One attempt at installing a version by itself: after that the user decides.
    async Task Prepare()
    {
        if (release is not { } r || state != State.Found || !Replaceable(r) || S(kept["tried"]) == r.Version.ToString() || Metered()) return; quiet = true;
        try { await Fetch(r); quiet = false; kept["last"] = 0; Keep(); Turn(State.Ready); if (!Silent) { Drop(); Turn(State.Found); } }
        catch (Exception e) when (e is Refused or HttpRequestException or OperationCanceledException or IOException or UnauthorizedAccessException) { quiet = false; Turn(State.Found, "not ready"); }
    }
    static bool Metered()
    {
        try { return Windows.Networking.Connectivity.NetworkInformation.GetInternetConnectionProfile()?.GetConnectionCost() is { } c && (c.Roaming || c.NetworkCostType is Windows.Networking.Connectivity.NetworkCostType.Fixed or Windows.Networking.Connectivity.NetworkCostType.Variable); } catch (Exception) { return false; }
    }
    /// The window has closed: not while Windows is shutting down, or the installation would be cut short. The file stays for the next time.
    public void Closed()
    {
        if (state != State.Ready || release is not { } r || !Silent || GetSystemMetrics(0x2000) != 0) return; kept["tried"] = r.Version.ToString(); Keep();
        try { Run("/VERYSILENT"); } catch (Exception e) when (e is IOException or System.ComponentModel.Win32Exception) { }
    }
    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern int GetSystemMetrics(int i);
    /// The installer waits for this program to end (`Running`); with RELAUNCH it then opens the new one.
    void Run(string how) { Process.Start(new ProcessStartInfo(ready!, how + " /SUPPRESSMSGBOXES /NORESTART") { UseShellExecute = false }); GC.KeepAlive(held); }
    void Drop() { held?.Dispose(); held = null; ready = null; }
    async Task Fetch(Release r)
    {
            Drop(); bar.Value = 0; Turn(State.Loading); var path = Path.Combine(Place, $"SDRosetta-{r.Version}-Windows.exe"); var sign = (await web.GetStringAsync(r.Signature)).Trim(); byte[]? bytes = null;
            // left from another time, when Windows was shutting down: it goes through the same checks, and if it does not pass it is fetched again
            if (File.Exists(path) && new FileInfo(path).Length <= Largest) { bytes = await File.ReadAllBytesAsync(path); try { if (!Signature.Good(Convert.FromBase64String(TrueKey), Convert.FromBase64String(sign), bytes)) bytes = null; } catch (FormatException) { bytes = null; } }
            bytes ??= await Load(r.File!); if (!quiet) Turn(State.Installing);
            // what was checked is what gets opened: from here on nobody else can write in the file
            held = await Task.Run(() =>
            {
                byte[] s; try { s = Convert.FromBase64String(sign); } catch (FormatException) { throw new Refused(T("updBad")); }
                if (!Signature.Good(Convert.FromBase64String(TrueKey), s, bytes)) throw new Refused(T("updBad"));
                Directory.CreateDirectory(Place); using (var w = File.Create(path)) w.Write(bytes); var h = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
                // an old installer, signed too, must not pass for a new one
                if (h.Length != bytes.Length || !System.Security.Cryptography.SHA256.HashData(h).AsSpan().SequenceEqual(System.Security.Cryptography.SHA256.HashData(bytes)) || !Version.TryParse(FileVersionInfo.GetVersionInfo(path).ProductVersion?.Trim(), out var v) || v != r.Version) { h.Dispose(); throw new Refused(T("updBad")); }
                return h;
            });
            ready = path;
    }
    async Task<byte[]> Load(string url)
    {
        using var a = await web.GetAsync(url, HttpCompletionOption.ResponseHeadersRead); a.EnsureSuccessStatusCode(); var size = a.Content.Headers.ContentLength ?? 0; if (size > Largest) throw new Refused(T("updBad"));
        using var from = await a.Content.ReadAsStreamAsync(); var to = new MemoryStream((int)size); var b = new byte[1 << 17]; int k;
        while ((k = await from.ReadAsync(b)) > 0) { to.Write(b, 0, k); if (to.Length > Largest) throw new Refused(T("updBad")); if (size > 0) bar.Value = (double)to.Length / size; }
        return to.ToArray();
    }
    /// Opened while the installer is at work: this copy steps aside at once, and the installer opens the new one when it has finished.
    public static bool Wait()
    {
        if (Environment.GetCommandLineArgs().Contains("--updated") || !Mutex.TryOpenExisting("SDRosetta-setup", out var m)) return false; m.Dispose();
        try { Directory.CreateDirectory(Place); File.WriteAllText(Path.Combine(Place, "open"), ""); return true; } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
    }
    /// The installer looks for this name to know whether the program is still open.
    public static readonly Mutex Running = new(false, "SDRosetta-running");
}
