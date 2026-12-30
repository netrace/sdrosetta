using System.Buffers.Binary;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.Json.Nodes;

namespace SDRosetta;

/// The engine is another program, written in Swift: this one starts it and talks through its pipes. The pieces are described in Sources/engine/Pipe.swift.
sealed class Engine
{
    public event Action<string, JsonNode?>? Section;                 // on the reading thread
    public event Action<int, int, byte[]>? Fall;                     // width, height, pixels
    public event Action<int, int, int, int, byte[]>? Picture;        // id, width, height, rows ready, pixels
    public event Action<int, int, byte[]>? Sound;                    // rate, channels, 32 bit floats
    public event Action<int, int, string[], float[]>? Voice;         // id, rate, languages, sound to be transcribed
    /// The engine ended by itself; true if it has been started again.
    public event Action<bool>? Died;
    Process? process; Stream? to; readonly object gate = new(); bool closing; readonly List<DateTime> falls = [];

    public void Start(string arguments)
    {
        var p = new Process { StartInfo = new ProcessStartInfo(Path.Combine(AppContext.BaseDirectory, "engine.exe"), arguments) {
            UseShellExecute = false, CreateNoWindow = true, RedirectStandardInput = true, RedirectStandardOutput = true, WorkingDirectory = AppContext.BaseDirectory } };
        p.Start();
        lock (gate) { process = p; to = p.StandardInput.BaseStream; }
        new Thread(() => {
            try { Read(p.StandardOutput.BaseStream); } catch (Exception e) when (e is IOException or ObjectDisposedException) { }
            if (closing) return;
            // three times in a minute: something is really wrong, trying again is useless
            falls.RemoveAll(t => DateTime.Now - t > TimeSpan.FromMinutes(1)); falls.Add(DateTime.Now);
            var again = falls.Count < 3; if (again) { Thread.Sleep(500); Start(arguments); }
            Died?.Invoke(again);
        }) { IsBackground = true, Name = "engine" }.Start();
    }
    public void Do(string what, JsonObject? with = null)
    {
        var o = with ?? []; o["do"] = what; Send((byte)'J', System.Text.Encoding.UTF8.GetBytes(o.ToJsonString()));
    }
    public void Do(string what, string text) => Do(what, new JsonObject { ["text"] = text });
    public void Do(string what, bool on) => Do(what, new JsonObject { ["on"] = on });
    public void Heard(int rate, int channels, ReadOnlySpan<float> x)
    {
        var b = new byte[8 + x.Length * 4]; BinaryPrimitives.WriteInt32LittleEndian(b, rate); BinaryPrimitives.WriteInt32LittleEndian(b.AsSpan(4), channels);
        MemoryMarshal.AsBytes(x).CopyTo(b.AsSpan(8)); Send((byte)'A', b);
    }
    void Send(byte kind, byte[] body)
    {
        var h = new byte[5]; BinaryPrimitives.WriteInt32LittleEndian(h, body.Length + 1); h[4] = kind;
        lock (gate) { try { to?.Write(h); to?.Write(body); to?.Flush(); } catch (Exception e) when (e is IOException or ObjectDisposedException) { to = null; } }
    }
    void Read(Stream s)
    {
        var h = new byte[5];
        while (true)
        {
            s.ReadExactly(h); var b = new byte[BinaryPrimitives.ReadInt32LittleEndian(h) - 1]; s.ReadExactly(b);
            int N(int i) => BinaryPrimitives.ReadInt32LittleEndian(b.AsSpan(4 * i));
            switch ((char)h[4])
            {
                case 'J': var j = JsonNode.Parse(b)!; Section?.Invoke((string)j["section"]!, j["data"]); break;
                case 'W': Fall?.Invoke(N(0), N(1), b[8..]); break;
                case 'I': Picture?.Invoke(N(0), N(1), N(2), N(3), b[16..]); break;
                case 'S': var l = N(2); Voice?.Invoke(N(0), N(1), System.Text.Encoding.UTF8.GetString(b, 12, l).Split(',', StringSplitOptions.RemoveEmptyEntries), MemoryMarshal.Cast<byte, float>(b.AsSpan(12 + l)).ToArray()); break;
                case 'A': Sound?.Invoke(N(0), N(1), b[8..]); break;
            }
        }
    }
    /// It ends by itself when its pipe closes, saving what it has to.
    public void Close()
    {
        closing = true; lock (gate) { to?.Dispose(); to = null; }
        if (process is { } p && !p.WaitForExit(3000)) p.Kill();
    }
}
