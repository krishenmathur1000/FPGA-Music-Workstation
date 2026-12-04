"""Analyze RTL output samples (not the accelerated testbench clock)."""
import argparse
from pathlib import Path
import numpy as np
import matplotlib.pyplot as plt

FS = 50_000
WEIGHTS = np.array([15000, 8000, 4000, 2200, 1200, 700])
NOTES = {"A0": 27.5, "A4": 440.0, "C8": 4186.009}


def analyze(path, note, fundamental):
    x = np.loadtxt(path, ndmin=1) / 32768.0
    if x.size < 2 or not np.all(np.isfinite(x)):
        raise ValueError(f"Invalid capture: {path}")
    window = np.blackman(x.size)
    # Zero padding makes spectral peaks easier to read, not higher resolution.
    nfft = 1 << (int(x.size * 8) - 1).bit_length()
    amplitude = 2 * np.abs(np.fft.rfft((x - x.mean()) * window, nfft)) / window.sum()
    f = np.fft.rfftfreq(nfft, 1 / FS)
    db = 20 * np.log10(np.maximum(amplitude, 1e-10))
    print(f"\n{note}: {len(x)} samples, peak {np.max(np.abs(x)):.4f} FS")
    print("Harmonic    Frequency (Hz)    Measured dBFS    Expected dBFS")
    for h, w in enumerate(WEIGHTS, start=1):
        target = h * fundamental
        if target >= 0.45 * FS:
            alias = abs((target + FS / 2) % FS - FS / 2)
            mask = abs(f - alias) <= 2 * FS / len(x)
            print(f"H{h}          {target:10.1f}       blocked; alias region {db[mask].max():.1f} dBFS")
            continue
        mask = abs(f - target) <= 2 * FS / len(x)
        print(f"H{h}          {target:10.1f}       {db[mask].max():10.2f}       {20*np.log10(w/32768):10.2f}")
    fig, ax = plt.subplots(figsize=(10, 4.5))
    ax.plot(f, db, linewidth=0.9)
    for h in range(1, 7):
        target = h * fundamental
        if target < 0.45 * FS:
            ax.axvline(target, linestyle=":", alpha=0.6)
    ax.set(xlabel="Frequency (Hz)", ylabel="Amplitude (dBFS)",
           title=f"Piano oscillator: {note} (Blackman window)",
           xlim=(0, min(FS/2, max(250, 7*fundamental))), ylim=(-110, 0))
    ax.grid(alpha=0.25)
    fig.tight_layout()
    fig.savefig(path.parent / f"piano_{note}_fft.png", dpi=160)
    plt.close(fig)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("capture_dir", nargs="?", default=".", type=Path)
    args = parser.parse_args()
    for note, freq in NOTES.items():
        analyze(args.capture_dir / f"piano_{note}.txt", note, freq)
