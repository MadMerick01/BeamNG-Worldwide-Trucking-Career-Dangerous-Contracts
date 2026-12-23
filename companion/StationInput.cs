using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using LibVLCSharp.Shared;

namespace CabRadio;

// VLC reads bytes, never a directory-supplied URL. Check the actual destination
// on every connection, including redirects. Cancel reads before stopping VLC.
internal sealed class StationInput(Uri url) : MediaInput
{
    internal static bool Public(IPAddress address)
    {
        if (address.IsIPv4MappedToIPv6) address = address.MapToIPv4();
        var b = address.GetAddressBytes();
        if (b.Length == 16) return b[0] is >= 32 and <= 63 && !(b[0] == 32 && b[1] is 0 or 2);
        return b[0] is not (0 or 10 or 127 or >= 224)
            && !(b[0] == 100 && b[1] is >= 64 and <= 127)
            && !(b[0] == 169 && b[1] == 254)
            && !(b[0] == 172 && b[1] is >= 16 and <= 31)
            && !(b[0] == 192 && b[1] is 0 or 168)
            && !(b[0] == 198 && b[1] is 18 or 19);
    }

    private static readonly HttpClient Client = new(new SocketsHttpHandler
    {
        UseProxy = false, UseCookies = false, MaxAutomaticRedirections = 4,
        ConnectTimeout = TimeSpan.FromSeconds(6),
        ConnectCallback = async (ctx, token) =>
        {
            var ep = ctx.DnsEndPoint;
            var addresses = await Dns.GetHostAddressesAsync(ep.Host, token);
            var allowed = addresses.Where(Public).ToArray();
            if (allowed.Length == 0) throw new IOException("No public station endpoint");
            var socket = new Socket(SocketType.Stream, ProtocolType.Tcp);
            try
            {
                await socket.ConnectAsync(allowed, ep.Port, token);
                return new NetworkStream(socket, ownsSocket: true);
            }
            catch { socket.Dispose(); throw; }
        }
    }) { Timeout = TimeSpan.FromSeconds(12) };

    private readonly CancellationTokenSource stop = new();
    private readonly byte[] buffer = new byte[32768];
    private Stream? stream;
    public void Cancel() => stop.Cancel();

    public override bool Open(out ulong size)
    {
        size = ulong.MaxValue;
        try { stream = Client.GetStreamAsync(url, stop.Token).GetAwaiter().GetResult(); return true; }
        catch (Exception) { return false; }
    }

    public override int Read(IntPtr destination, uint length)
    {
        try
        {
            stop.CancelAfter(TimeSpan.FromSeconds(15));
            int n = stream!.ReadAsync(buffer.AsMemory(0, (int)Math.Min(length, buffer.Length)), stop.Token)
                .AsTask().GetAwaiter().GetResult();
            stop.CancelAfter(Timeout.Infinite);
            Marshal.Copy(buffer, 0, destination, n);
            return n;
        }
        catch (Exception) { return -1; }
    }

    public override bool Seek(ulong offset) => false;
    public override void Close() => stream?.Dispose();
    protected override void Dispose(bool disposing)
    {
        if (disposing) { Close(); stop.Dispose(); }
        base.Dispose(disposing);
    }
}
