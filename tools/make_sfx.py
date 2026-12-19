"""Generates the default chiptune sound effects in assets/sfx/. Replace any of them freely.
Usage: python3 make_sfx.py <assets/sfx dir>
"""
import sys, os, struct
import numpy as np

SR = 22050
rng = np.random.default_rng(3)


def t(d):
    return np.arange(int(d * SR)) / SR


def sq(freq, d, duty=0.5):
    tt = t(d)
    f = np.broadcast_to(np.asarray(freq, dtype=float), tt.shape) if np.ndim(freq) else np.full(tt.shape, float(freq))
    ph = np.cumsum(f / SR)
    return np.where(ph % 1.0 < duty, 1.0, -1.0)


def tri(freq, d):
    tt = t(d)
    f = freq if np.ndim(freq) else np.full(tt.shape, float(freq))
    ph = np.cumsum(f / SR) % 1.0
    return 2 * np.abs(2 * ph - 1) - 1


def noise(d, hold=1):
    n = int(d * SR)
    x = rng.uniform(-1, 1, n // hold + 1)
    return np.repeat(x, hold)[:n]


def env(x, a=0.002, decay=8.0):
    tt = np.arange(len(x)) / SR
    e = np.minimum(1, tt / a) * np.exp(-tt * decay)
    return x * e


def seq(notes, d, duty=0.5, dec=10.0):
    return np.concatenate([env(sq(440 * 2 ** ((n - 69) / 12), d, duty), decay=dec) for n in notes])


def save(name, x, gain=0.8):
    x = np.asarray(x, dtype=float)
    x = x / max(1e-6, np.abs(x).max()) * gain
    pcm = (x * 32767).astype('<i2').tobytes()
    with open(os.path.join(OUT, name + '.wav'), 'wb') as f:
        f.write(b'RIFF' + struct.pack('<I', 36 + len(pcm)) + b'WAVE')
        f.write(b'fmt ' + struct.pack('<IHHIIHH', 16, 1, 1, SR, SR * 2, 2, 16))
        f.write(b'data' + struct.pack('<I', len(pcm)) + pcm)


OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)

d = 0.35
save('hit', env(noise(d, 3) * 0.8 + sq(np.linspace(300, 60, int(d * SR)), d, 0.5) * 0.6, decay=9))
save('graze', env(sq(np.linspace(1800, 2600, int(0.05 * SR)), 0.05, 0.25), decay=40), 0.5)
save('powerup', seq([72, 76, 79, 84], 0.06, 0.25, 12))
save('powerup_perfect', np.concatenate([seq([72, 76, 79, 84, 88], 0.055, 0.125, 10), env(sq(1318.5, 0.25, 0.25), decay=8)]))
save('miss', env(sq(np.linspace(220, 110, int(0.18 * SR)), 0.18, 0.5), decay=10), 0.5)
dd = 1.4
save('death', env(noise(dd, 6) * 0.9 + tri(np.linspace(180, 30, int(dd * SR)), dd) * 0.8, decay=2.5))
save('victory', np.concatenate([seq([67, 72, 76], 0.1, 0.25, 6), env(sq(523.25 * 2, 0.6, 0.25) + sq(659.25 * 2, 0.6, 0.25) * 0.6, decay=3)]))
save('countdown', env(sq(880, 0.09, 0.5), decay=25), 0.6)
save('countdown_go', env(sq(1760, 0.25, 0.25), decay=9), 0.7)
save('ui_move', env(sq(1200, 0.03, 0.5), decay=60), 0.4)
save('ui_select', seq([76, 83], 0.05, 0.25, 15), 0.6)
dc = 0.4
save('laser_charge', env(sq(np.linspace(200, 900, int(dc * SR)), dc, 0.125), a=0.2, decay=2) * 0.6, 0.4)
save('laser_burn', env(noise(0.12, 2) * 0.6 + sq(70, 0.12, 0.5) * 0.4, decay=15), 0.5)
save('shot_drum', env(noise(0.08, 4), decay=35), 0.35)
save('lane_tap', env(tri(660, 0.05), decay=40), 0.4)
print('ok', sorted(os.listdir(OUT)))

# --- weapon / minion / boss / specials
save('player_shot', env(sq(np.linspace(1400, 700, int(0.06 * SR)), 0.06, 0.125), decay=45), 0.35)
save('offbeat', env(sq(np.linspace(160, 120, int(0.08 * SR)), 0.08, 0.5) + noise(0.08, 3) * 0.3, decay=30), 0.35)
save('minion_hit', env(noise(0.05, 2) * 0.5 + sq(900, 0.05, 0.5) * 0.4, decay=50), 0.35)
save('minion_die', env(noise(0.3, 4) * 0.8 + sq(np.linspace(600, 90, int(0.3 * SR)), 0.3, 0.25) * 0.5, decay=10), 0.6)
save('boss_hit', env(tri(np.linspace(220, 160, int(0.06 * SR)), 0.06), decay=40), 0.4)
save('boss_stagger', np.concatenate([env(noise(0.5, 8) + tri(np.linspace(90, 40, int(0.5 * SR)), 0.5), decay=4), seq([60, 67, 72, 79], 0.07, 0.25, 9)]))
save('pickup_weapon', seq([79, 84, 91], 0.05, 0.125, 14), 0.7)
wv = np.concatenate([env(sq(660, 0.12, 0.5) * 0.8, decay=6), np.zeros(int(0.04 * SR)), env(sq(660, 0.12, 0.5) * 0.8, decay=6)])
save('special_warning', wv, 0.6)
print('extra sfx ok')

# --- lane lockout / combo phrases / overdrive
save('lane_lockout', np.concatenate([env(sq(196, 0.07, 0.5), decay=20), env(sq(147, 0.12, 0.5), decay=14)]), 0.45)
save('phrase_complete', seq([72, 76, 79, 84, 88, 91], 0.045, 0.25, 10), 0.75)
od = 0.7
save('overdrive', env(sq(np.linspace(220, 880, int(od * SR)), od, 0.25) * 0.6 + noise(od, 6) * 0.25, a=0.05, decay=3), 0.6)
print('overdrive sfx ok')

# --- power shot tier up
save('power_shot_up', np.concatenate([seq([79, 86], 0.04, 0.125, 18), env(sq(1568, 0.18, 0.125) + sq(2093, 0.18, 0.25) * 0.5, decay=10)]), 0.55)
print('power shot sfx ok')
