using LibVLCSharp.Shared;
using System.Text;
using System.Text.Json;

namespace CabRadio;

internal static class SmokeTest
{
    // Test the published native decoder with a generated local WAV and dummy audio output.
    internal static int Run(LibVLC vlc, MediaPlayer player)
    {
        string file = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + ".wav");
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
            receiver.Apply(play with { Volume = 55 }, source);
            if (!SpinWait.SpinUntil(() => Math.Abs(player.Volume - 55) <= 1, 1500))
            {
                File.WriteAllText("test-error.txt", $"Dummy output volume {player.Volume}, playback {player.State}");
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
