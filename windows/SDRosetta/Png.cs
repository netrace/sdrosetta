using System.Runtime.InteropServices.WindowsRuntime;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.ApplicationModel.DataTransfer;
using Windows.Graphics.Imaging;
using Windows.Storage.Streams;

namespace SDRosetta;

static class Png
{
    static async Task<IRandomAccessStream> Make(byte[] px, int w, int h)
    {
        var s = new InMemoryRandomAccessStream(); var e = await BitmapEncoder.CreateAsync(BitmapEncoder.PngEncoderId, s); e.SetPixelData(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Ignore, (uint)w, (uint)h, 96, 96, px); await e.FlushAsync(); s.Seek(0); return s;
    }
    static async Task Write(byte[] px, int w, int h, string to) { using var s = await Make(px, w, h); using var f = File.Create(to); await s.AsStreamForRead().CopyToAsync(f); }
    static byte[] Bytes(WriteableBitmap m) => m.PixelBuffer.ToArray();
    public static Task Save(WriteableBitmap m, string to) => Write(Bytes(m), m.PixelWidth, m.PixelHeight, to);
    public static async Task Copy(WriteableBitmap m) { var d = new DataPackage(); d.SetBitmap(RandomAccessStreamReference.CreateFromStream(await Make(Bytes(m), m.PixelWidth, m.PixelHeight))); Clipboard.SetContent(d); Clipboard.Flush(); }
    /// A picture of a part of the window, on the background the window would have.
    public static async Task Photo(UIElement e, string to, bool dark)
    {
        var r = new RenderTargetBitmap(); await r.RenderAsync(e); var px = (await r.GetPixelsAsync()).ToArray(); var b = dark ? 32 : 243;
        for (var i = 0; i + 3 < px.Length; i += 4) { var a = 255 - px[i + 3]; for (var c = 0; c < 3; c++) px[i + c] = (byte)Math.Min(255, px[i + c] + b * a / 255); px[i + 3] = 255; }
        await Write(px, r.PixelWidth, r.PixelHeight, to);
    }
}
