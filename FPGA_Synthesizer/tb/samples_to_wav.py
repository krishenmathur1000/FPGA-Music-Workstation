"""Convert one signed 16-bit sample per line (text) into a mono .wav.

Usage: python3 samples_to_wav.py samples.txt out.wav [rate=50000]
"""
import struct
import sys
import wave

src, dst = sys.argv[1], sys.argv[2]
rate = int(sys.argv[3]) if len(sys.argv) > 3 else 50_000

with open(src) as f:
    samples = [max(-32768, min(32767, int(line))) for line in f if line.strip()]

with wave.open(dst, "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(rate)
    w.writeframes(struct.pack("<%dh" % len(samples), *samples))

peak = max(abs(s) for s in samples) if samples else 0
print(f"{dst}: {len(samples)} samples, {len(samples) / rate:.2f} s, peak {peak}")
