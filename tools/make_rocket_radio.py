#!/usr/bin/env python3
"""Makes mission control's radio calls for MadMerick's EF-4 test rocket (earthFreightRocket/radio.lua): a computer voice,
no recordings.

    pip install kokoro-onnx soundfile
    python tools/make_rocket_radio.py MODEL_DIR [out_dir]

MODEL_DIR holds kokoro-v1.0.onnx and voices-v1.0.bin, from the model-files-v1.0 release of github.com/thewh1teagle/kokoro-onnx.
Kokoro-82M is Apache 2.0, so the calls can ship in the mod. The words come from LINES in radio.lua. Kokoro has no Australian
voice, so it uses the British bm_george with the vowels moved towards Australian ones, then puts it through a narrow radio
with loud hiss and rumble (matched to a sample MadMerick liked; none of the sample is used). Needs ffmpeg. Prints each
call's length, for LINES.
"""
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RADIO_LUA = ROOT / 'mod' / 'earth_freight' / 'lua' / 'vehicle' / 'earthFreightRocket' / 'radio.lua'
OUT = ROOT / 'mod' / 'earth_freight' / 'vehicles' / 'ef_rocket' / 'sounds' / 'radio'
VOICE = 'bm_george'
# The radio: band-limited and tinny round 1.6 kHz, squashed and a little crunchy, with hiss and rumble only about 6 dB under
# the voice, and a moment of hiss before and after the words, like a mic being keyed. Loud (about -12 LUFS), to carry over
# the engines.
RADIO = ("[0:a]aresample=44100,aformat=fltp:44100:mono,highpass=f=450:poles=2,highpass=f=450:poles=2,"
    "equalizer=f=1600:t=q:w=1.2:g=15,equalizer=f=550:t=q:w=1:g=-9,lowpass=f=2700:poles=2,lowpass=f=2700:poles=2,lowpass=f=3000,"
    "acompressor=threshold=0.05:ratio=10:attack=2:release=60:makeup=6,asoftclip=type=hard:threshold=0.6,"
    "acrusher=bits=8:mix=0.25:mode=log,lowpass=f=3000:poles=2,lowpass=f=3200:poles=2,volume=0.8,adelay=350,apad=pad_dur=0.35[v];"
    "anoisesrc=r=44100:c=pink:a=0.5,highpass=f=200,lowpass=f=2800:poles=2,lowpass=f=3200,volume=0.3[h];"
    "anoisesrc=r=44100:c=brown:a=0.9:seed=7,lowpass=f=120,lowpass=f=150,volume=0.9[r];"
    "[v][h][r]amix=inputs=3:duration=first:normalize=0,afade=t=in:d=0.04,areverse,afade=t=in:d=0.04,areverse,"
    "acompressor=threshold=0.25:ratio=4:attack=5:release=80:makeup=2,loudnorm=I=-14:TP=-1:LRA=5,volume=5dB,alimiter=limit=0.84:attack=2:release=60:level=false[o]")


def lines():
    text = RADIO_LUA.read_text(encoding='utf-8')
    body = text[text.index('M.LINES = {'):text.index('\n}\n', text.index('M.LINES = {'))]
    return [(m.group(1), m.group(2).replace("\\'", "'")) for m in re.finditer(r"^  (\w+) = \{ '((?:[^'\\]|\\.)*)'", body, re.M)]


def aussie(phonemes):
    """Rapide said ra-PEED, and the vowels of day, go, my and see moved towards Australian."""
    p = phonemes.replace('ɹˈapaɪd', 'ɹəpˈIID').replace('ɹapaɪd', 'ɹəpˈIID')
    p = p.replace('eɪ', 'æɪ').replace('əʊ', 'ʌʊ').replace('aɪ', 'ɒɪ').replace('iː', 'əi')
    return p.replace('IID', 'iːd')


def main():
    import soundfile
    from kokoro_onnx import Kokoro
    models = Path(sys.argv[1])
    out = Path(sys.argv[2]) if len(sys.argv) > 2 else OUT
    out.mkdir(parents=True, exist_ok=True)
    kokoro = Kokoro(str(models / 'kokoro-v1.0.onnx'), str(models / 'voices-v1.0.bin'))
    with tempfile.TemporaryDirectory() as tmp:
        for name, words in lines():
            samples, rate = kokoro.create(aussie(kokoro.tokenizer.phonemize(words, 'en-gb')), voice=VOICE, is_phonemes=True)
            raw = Path(tmp) / (name + '.wav')
            soundfile.write(raw, samples, rate)
            dest = out / (name + '.ogg')
            subprocess.run(['ffmpeg', '-nostdin', '-v', 'error', '-y', '-i', str(raw), '-filter_complex', RADIO, '-map', '[o]',
                            '-ar', '44100', '-ac', '1', '-c:a', 'libvorbis', '-q:a', '4', '-map_metadata', '-1',
                            '-fflags', '+bitexact', '-flags:a', '+bitexact', str(dest)], check=True)
            seconds = float(subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0',
                                            str(dest)], capture_output=True, text=True, check=True).stdout)
            print(f'{name}: {seconds:.1f} s  "{words}"')


if __name__ == '__main__':
    main()
