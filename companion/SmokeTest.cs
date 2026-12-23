using System.Runtime.InteropServices;
using LibVLCSharp.Shared;
using System.Text;
using System.Text.Json;

namespace CabRadio;

internal static class SmokeTest
{
    // Test the published native decoder with a generated local WAV and an in-memory audio sink.
    internal static int Run(LibVLC vlc, MediaPlayer player)
    {
        TuningTest.Run();
        string file = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + ".wav");
        // The dummy backend has no volume control. Measure the resulting PCM
        // directly so the test exercises the decoder and gain without speakers.
        int peak = 0;
        player.SetAudioFormat("S16N", 44100, 1);
        player.SetAudioCallbacks((_, samples, count, _) =>
        {
            int max = 0;
            for (int i = 0; i < count; i++)
                max = Math.Max(max, Math.Abs((int)Marshal.ReadInt16(samples, 2 * i)));
            Volatile.Write(ref peak, max);
        }, null, null, null, null);
        var receiver = new Receiver(vlc, player);
        try
        {
            using (var w = new BinaryWriter(File.Create(file)))
            {
                const int samples = 44100 * 10;
                w.Write(Encoding.ASCII.GetBytes("RIFF"));
                w.Write(36 + samples * 2);
                w.Write(Encoding.ASCII.GetBytes("WAVEfmt "));
                w.Write(16); w.Write((short)1); w.Write((short)1);
                w.Write(44100); w.Write(88200); w.Write((short)2); w.Write((short)16);
                w.Write(Encoding.ASCII.GetBytes("data")); w.Write(samples * 2);
                for (int i = 0; i < samples; ++i) w.Write((short)(2000 * Math.Sin(i * 0.05)));
            }
            var source = new Uri(file);
            var play = JsonSerializer.Deserialize<Controls>("""{"version":1,"power":true,"volume":30}""", JsonSerializerOptions.Web)!;
            receiver.Apply(play, source);
            if (!SpinWait.SpinUntil(() => receiver.Status == "playing", 6000)) return 2;
            int Measure(int target)
            {
                receiver.Apply(play with { Volume = target }, source);
                Thread.Sleep(650);
                return Volatile.Read(ref peak);
            }
            int low = Measure(30), high = Measure(80), muted = Measure(0);
            if (low <= 0 || high <= low || muted > 3)
            {
                File.WriteAllText("test-error.txt", $"PCM levels {low}, {high}, {muted}. Volume {player.Volume}, state {player.State}");
                return 3;
            }
            receiver.Apply(play with { Power = false });
            if (receiver.Status != "off" || player.IsPlaying) return 4;
            receiver.Apply(play, source);
            if (!SpinWait.SpinUntil(() => receiver.Status == "playing", 6000)) return 5;
            receiver.Apply(null);
            if (player.IsPlaying || receiver.Status != "off") return 6;
            if (new Controls(1, true, 110).Valid || new Controls(1, null, 10).Valid) return 7;
            return 0;
        }
        finally
        {
            receiver.Apply(null);
            File.Delete(file);
        }
    }
}
