using System.Globalization;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace SDRosetta;

/// Between the engine and what is on the screen: each part says which sections it shows, which words it writes, and what the user has done.
static class Hub
{
    public static readonly Engine Core = new();
    /// True while the engine's values are being written: what changes then was not done by the user.
    public static bool Filling { get; private set; }
    public static CultureInfo Culture = CultureInfo.InvariantCulture;

    /// What a window has asked for: it goes away with it.
    public sealed class Group { public readonly List<Action> Say = []; public readonly List<(string section, Action<JsonNode> show)> On = []; }
    static readonly List<Group> groups = [new()]; static Group now = groups[0];
    static readonly Dictionary<string, string> words = []; static readonly Dictionary<string, JsonNode> last = [];
    public static Group Open() { groups.Add(now = new()); return now; }
    public static void Built() => now = groups[0];
    public static void Drop(Group g) => groups.Remove(g);

    // MARK: words
    public static string T(string k) => words.GetValueOrDefault(k, k);
    /// The places marked in the text, filled in order.
    public static string T(string k, params object?[] v) { var i = 0; return Regex.Replace(T(k), "%@", _ => i < v.Length ? Convert.ToString(v[i++], Culture) ?? "" : ""); }
    /// Writes a text now and whenever the language changes.
    public static void Say(string k, Action<string> put) => Say(() => put(T(k)));
    public static void Say(Action f) { now.Say.Add(f); if (words.Count > 0) f(); }

    // MARK: sections
    public static void On(string section, Action<JsonNode> show) { now.On.Add((section, show)); if (last.TryGetValue(section, out var d)) Fill(() => show(d)); }
    public static JsonNode? Last(string section) => last.GetValueOrDefault(section);
    static void Fill(Action f) { var was = Filling; Filling = true; try { f(); } finally { Filling = was; } }
    public static void Take(string section, JsonNode? d)
    {
        if (d == null) return; last[section] = d;
        if (section == "labels")
        {
            words.Clear(); foreach (var (k, v) in d["text"]!.AsObject()) words[k] = Regex.Replace(S(v), @"\bMac\b", "computer");      // some texts were written for the Mac
            try { Culture = CultureInfo.GetCultureInfo(S(d["language"])); } catch (CultureNotFoundException) { }
            Fill(() => { foreach (var g in groups.ToList()) foreach (var f in g.Say.ToList()) f(); foreach (var (k, v) in last.ToList()) Show(k, v); });
        }
        else Fill(() => Show(section, d));
    }
    static void Show(string section, JsonNode d) { foreach (var g in groups.ToList()) foreach (var (s, f) in g.On.ToList()) if (s == section) f(d); }

    // MARK: what the user does
    public static void Do(string what, JsonObject? with = null) { if (!Filling) Core.Do(what, with); }
    public static void Do(string what, string text) => Do(what, new JsonObject { ["text"] = text });
    public static void Do(string what, bool on) => Do(what, new JsonObject { ["on"] = on });
    public static void Do(string what, double value) => Do(what, new JsonObject { ["value"] = value });

    // MARK: reading
    public static string S(JsonNode? n) => n?.ToString() ?? "";
    public static bool B(JsonNode? n) => n is JsonValue v && v.TryGetValue<bool>(out var b) && b;
    public static double? D(JsonNode? n) => n is JsonValue v && v.TryGetValue<double>(out var d) ? d : null;
    public static int I(JsonNode? n) => (int)(D(n) ?? 0);
    public static IEnumerable<JsonNode> L(JsonNode? n) => (n as JsonArray)?.OfType<JsonNode>() ?? [];
    public static string Num(double? v, int digits = 0) => v is { } d ? d.ToString("F" + digits, Culture) : "";
}
