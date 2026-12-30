using System.Collections.Concurrent;
using System.IO;
using System.Text.Json.Nodes;
using NAudio.Dsp;
using Whisper.net;
using Whisper.net.Ggml;

namespace SDRosetta;

/// Transcription with Whisper, on this computer. One piece at a time, on a thread of its own with low priority: decoding comes first.
sealed class Speech
{
    static readonly Dictionary<string, string> Locales = new() { ["it"] = "it_IT", ["en"] = "en_GB", ["fr"] = "fr_FR", ["es"] = "es_ES", ["de"] = "de_DE" };
    public static readonly string Folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SDRosetta", "Models");
    static string Model => Program.Option("--model") ?? Path.Combine(Folder, "ggml-small-q5_1.bin");
    readonly Engine engine; readonly BlockingCollection<(int id, int rate, string[] langs, float[] x)> work = []; WhisperFactory? factory; int started;
    public bool Ready => File.Exists(Model);
    public Speech(Engine e) { engine = e; e.Voice += (id, rate, langs, x) => work.Add((id, rate, langs, x)); }

    /// Tells the engine what can be transcribed: nothing without a model.
    public void Offer()
    {
        engine.Do("speech", new JsonObject { ["languages"] = new JsonArray(Ready ? Locales.Values.Select(l => (JsonNode)l).ToArray() : []) });
        if (Ready && Interlocked.Exchange(ref started, 1) == 0) new Thread(Run) { IsBackground = true, Priority = ThreadPriority.BelowNormal, Name = "speech" }.Start();
    }
    void Run()
    {
        foreach (var (id, rate, langs, x) in work.GetConsumingEnumerable())
        {
            var o = new JsonObject { ["id"] = id }; Note($"piece {id}: {(double)x.Length / rate:0.0} s at {rate} Hz, {string.Join(",", langs)}, {DateTime.Now:HH:mm:ss}, waiting {work.Count}");
            try
            {
                factory ??= WhisperFactory.FromPath(Model); var y = To16k(x, rate); var allowed = langs.Select(l => l[..2]).ToArray();
                var (lang, words) = Read(y, allowed.Length == 1 ? allowed[0] : "auto");
                if (words.Count > 0 && !allowed.Contains(lang)) (lang, words) = Read(y, allowed[0]);      // it guessed a language that was not among those asked for
                o["language"] = Locales.GetValueOrDefault(lang, lang); o["words"] = new JsonArray(words.Select(w => (JsonNode)new JsonObject { ["text"] = w.text, ["sure"] = w.sure }).ToArray());
            }
            catch (Exception e) when (e is not OutOfMemoryException) { File.WriteAllText(Path.Combine(Path.GetTempPath(), "SDRosetta-speech.txt"), e.ToString()); }
            engine.Do("spoken", o);       // empty too: the engine is waiting
        }
    }
    (string, List<(string text, double sure)>) Read(float[] x, string lang)
    {
        using var p = factory!.CreateBuilder().WithLanguage(lang).WithProbabilities().WithNoContext().WithThreads(Math.Max(1, Environment.ProcessorCount / 2)).Build();
        var l = new List<(string, double)>(); var found = lang;
        var each = p.ProcessAsync(x).GetAsyncEnumerator();
        try
        {
            while (each.MoveNextAsync().AsTask().GetAwaiter().GetResult())
            {
                var s = each.Current; found = s.Language is { Length: >= 2 } k ? k[..2] : found; var t = s.Text.Trim();
                Note($"   {s.Start.TotalSeconds:0.0}-{s.End.TotalSeconds:0.0} s, {s.Language}, probability {s.Probability:0.00}, no speech {s.NoSpeechProbability:0.00}: {t}");
                // what it writes when there is no voice: notes between brackets, or anything at all with little confidence
                if (t.Length == 0 || s.NoSpeechProbability > 0.6 || s.Probability < 0.4 || "[(*♪".Contains(t[0])) continue;
                l.Add((t + " ", s.Probability));
            }
        }
        finally { each.DisposeAsync().AsTask().GetAwaiter().GetResult(); }
        return (found, l);
    }
    /// Only in the trials: what arrives and what is thrown away.
    static void Note(string s) { if (Program.Trial && Program.Option("--photos") is { } f) File.AppendAllText(Path.Combine(f, "speech.txt"), s + "\n"); }
    static float[] To16k(float[] x, int rate)
    {
        if (rate == 16000) return x;
        var r = new WdlResampler(); r.SetMode(true, 2, false); r.SetFilterParms(); r.SetFeedMode(true); r.SetRates(rate, 16000);
        var n = r.ResamplePrepare(x.Length, 1, out var b, out var at); Array.Copy(x, 0, b, at, Math.Min(n, x.Length)); var o = new float[(int)(x.Length * 16000L / rate) + 64];
        var k = r.ResampleOut(o, 0, Math.Min(n, x.Length), o.Length, 1); return o[..k];
    }
    /// Only when the user asks. `told`: megabytes so far.
    public async Task Fetch(Action<int> told)
    {
        Directory.CreateDirectory(Folder); var part = Model + ".part";
        using (var from = await WhisperGgmlDownloader.Default.GetGgmlModelAsync(GgmlType.Small, QuantizationType.Q5_1))
        using (var to = File.Create(part))
        {
            var b = new byte[1 << 17]; long n = 0; int k, last = -1;
            while ((k = await from.ReadAsync(b)) > 0) { await to.WriteAsync(b.AsMemory(0, k)); n += k; if ((int)(n >> 20) != last) told(last = (int)(n >> 20)); }
        }
        File.Move(part, Model, true); Offer();
    }
}
