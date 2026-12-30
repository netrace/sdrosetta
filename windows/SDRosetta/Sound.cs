using System.Runtime.InteropServices;
using NAudio.CoreAudioApi;
using NAudio.Wave;

namespace SDRosetta;

/// Sound cards: capture for the engine and playback of what it sends. The outputs are listed too: what another program is playing can be read.
sealed class Sound : IDisposable
{
    const string Loop = "loop:";
    public event Action<int, int, float[]>? Heard;       // rate, channels, interleaved; on the capture thread
    public event Action<string>? Fault;
    readonly MMDeviceEnumerator all = new(); WasapiCapture? capture; WasapiOut? output; BufferedWaveProvider? store; DateTime notBefore;

    public (List<(string id, string name)> list, string? usual) Inputs()
    {
        var l = new List<(string, string)>(); string? usual = null;
        try
        {
            foreach (var d in all.EnumerateAudioEndPoints(DataFlow.Capture, DeviceState.Active)) l.Add((d.ID, d.FriendlyName));
            foreach (var d in all.EnumerateAudioEndPoints(DataFlow.Render, DeviceState.Active)) l.Add((Loop + d.ID, d.FriendlyName + " (loopback)"));
            if (all.HasDefaultAudioEndpoint(DataFlow.Capture, Role.Console)) usual = all.GetDefaultAudioEndpoint(DataFlow.Capture, Role.Console).ID;
        }
        catch (COMException) { }        // no audio service: no inputs
        return (l, usual);
    }
    public void Start(string id)
    {
        Stop();
        try
        {
            var loop = id.StartsWith(Loop); var d = all.GetDevice(loop ? id[Loop.Length..] : id);
            var c = loop ? new WasapiLoopbackCapture(d) : new WasapiCapture(d); var f = c.WaveFormat;
            c.DataAvailable += (_, e) => { if (Floats(e.Buffer, e.BytesRecorded, f) is { Length: > 0 } x) Heard?.Invoke(f.SampleRate, f.Channels, x); };
            c.RecordingStopped += (_, e) => { if (e.Exception is { } x && capture == c) Fault?.Invoke(x.Message); };
            capture = c; c.StartRecording();
        }
        catch (Exception e) when (e is COMException or ArgumentException or InvalidOperationException or UnauthorizedAccessException) { Fault?.Invoke(e.Message); }
    }
    static float[] Floats(byte[] b, int n, WaveFormat f)
    {
        switch (f.BitsPerSample)
        {
            case 32 when f.Encoding != WaveFormatEncoding.Pcm: return MemoryMarshal.Cast<byte, float>(b.AsSpan(0, n)).ToArray();       // the shared format of Windows
            case 16: { var s = MemoryMarshal.Cast<byte, short>(b.AsSpan(0, n)); var x = new float[s.Length]; for (var i = 0; i < x.Length; i++) x[i] = s[i] / 32768f; return x; }
            case 24: { var x = new float[n / 3]; for (var i = 0; i < x.Length; i++) x[i] = (b[3 * i] << 8 | b[3 * i + 1] << 16 | b[3 * i + 2] << 24) / 2147483648f; return x; }
            default: return [];
        }
    }
    public void Stop() { var c = capture; capture = null; if (c == null) return; try { c.StopRecording(); } catch (COMException) { } c.Dispose(); }

    public void Play(int rate, int channels, byte[] x)
    {
        if (DateTime.Now < notBefore) return;
        try
        {
            if (store == null || store.WaveFormat.SampleRate != rate || store.WaveFormat.Channels != channels)
            {
                output?.Dispose(); store = new BufferedWaveProvider(WaveFormat.CreateIeeeFloatWaveFormat(rate, channels)) { BufferDuration = TimeSpan.FromSeconds(1.5), DiscardOnBufferOverflow = true };
                output = new WasapiOut(AudioClientShareMode.Shared, 200); output.Init(store); output.Play();
            }
            store.AddSamples(x, 0, x.Length);
        }
        catch (Exception e) when (e is COMException or InvalidOperationException or ArgumentException) { output?.Dispose(); output = null; store = null; notBefore = DateTime.Now.AddSeconds(5); }
    }
    public void Dispose() { Stop(); output?.Dispose(); all.Dispose(); }
}
