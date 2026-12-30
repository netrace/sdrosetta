using System.Numerics;
using System.Security.Cryptography;

namespace SDRosetta;

/// Checks an Ed25519 signature (RFC 8032): .NET has none of its own. Only public data goes through here, so the time it takes tells nothing.
static class Signature
{
    static readonly BigInteger P = BigInteger.Pow(2, 255) - 19, L = BigInteger.Pow(2, 252) + BigInteger.Parse("27742317777372353535851937790883648493"), D = Mod(-121665 * Inverse(121666)), Root = BigInteger.ModPow(2, (P - 1) / 4, P);
    /// A point in extended coordinates.
    readonly record struct Point(BigInteger X, BigInteger Y, BigInteger Z, BigInteger T);
    static readonly Point Base = Read(Convert.FromHexString("5866666666666666666666666666666666666666666666666666666666666666"))!.Value, Zero = new(0, 1, 1, 0);

    static BigInteger Mod(BigInteger x) { var r = x % P; return r.Sign < 0 ? r + P : r; }
    static BigInteger Inverse(BigInteger x) => BigInteger.ModPow(x, P - 2, P);
    static BigInteger Number(ReadOnlySpan<byte> b) => new(b, isUnsigned: true);
    static Point Add(Point a, Point b)
    {
        var p = Mod((a.Y - a.X) * (b.Y - b.X)); var q = Mod((a.Y + a.X) * (b.Y + b.X)); var c = Mod(2 * a.T * b.T % P * D); var d = Mod(2 * a.Z * b.Z);
        BigInteger e = q - p, f = d - c, g = d + c, h = q + p; return new(Mod(e * f), Mod(g * h), Mod(f * g), Mod(e * h));
    }
    static Point Times(BigInteger k, Point p) { var r = Zero; for (; !k.IsZero; k >>= 1) { if (!k.IsEven) r = Add(r, p); p = Add(p, p); } return r; }
    /// None if the bytes are not a point of the curve, written in the only way allowed.
    static Point? Read(ReadOnlySpan<byte> b)
    {
        var c = b.ToArray(); var odd = c[31] >> 7; c[31] &= 127; var y = Number(c); if (y >= P) return null;
        var u = Mod(y * y - 1); var v = Mod(D * y % P * y + 1); var x = Mod(u * BigInteger.ModPow(v, 3, P) % P * BigInteger.ModPow(u * BigInteger.ModPow(v, 7, P) % P, (P - 5) / 8, P));
        var w = Mod(v * x % P * x); if (w != u) { if (w != Mod(-u)) return null; x = Mod(x * Root); }
        if (x.IsZero && odd == 1) return null; if ((int)(x % 2) != odd) x = P - x; return new(x, y, 1, Mod(x * y));
    }
    static byte[] Write(Point p) { var z = Inverse(p.Z); BigInteger x = Mod(p.X * z), y = Mod(p.Y * z); var b = new byte[32]; y.TryWriteBytes(b, out _, isUnsigned: true); if (!x.IsEven) b[31] |= 128; return b; }

    public static bool Good(byte[] key, byte[] signature, byte[] text)
    {
        if (key.Length != 32 || signature.Length != 64 || Read(key) is not { } a) return false; var s = Number(signature.AsSpan(32)); if (s >= L) return false;
        using var h = IncrementalHash.CreateHash(HashAlgorithmName.SHA512); h.AppendData(signature, 0, 32); h.AppendData(key); h.AppendData(text); var k = Number(h.GetHashAndReset()) % L;
        return CryptographicOperations.FixedTimeEquals(Write(Add(Times(s, Base), Times(k, a with { X = Mod(-a.X), T = Mod(-a.T) }))), signature.AsSpan(0, 32));
    }
}
