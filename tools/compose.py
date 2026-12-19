"""Compose demo chiptune songs as MIDI, and render matching WAVs with a small chip synth.

Usage: python3 compose.py <out_dir>
"""
import sys, os, struct, math
import numpy as np

TPQ = 480          # ticks per quarter
SIXTEENTH = TPQ // 4

NOTE_BASE = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11}

def nn(name):
    """'C#5' / 'Eb4' -> midi number (C4 = 60)."""
    letter = name[0]
    i = 1
    acc = 0
    while i < len(name) and name[i] in '#b':
        acc += 1 if name[i] == '#' else -1
        i += 1
    octave = int(name[i:])
    return 12 * (octave + 1) + NOTE_BASE[letter] + acc

CHORDS = {
    # name -> (root, intervals)
    'm': (0, 3, 7), '': (0, 4, 7), 'dim': (0, 3, 6),
}

def chord(sym):
    """'Am' -> (root midi in octave 3, intervals)."""
    root = sym[0]
    rest = sym[1:]
    if rest[:1] in ('#', 'b'):
        root += rest[0]
        rest = rest[1:]
    quality = 'm' if rest == 'm' else ('dim' if rest == 'dim' else '')
    r = nn(root + '3')
    return r, CHORDS[quality]

def parse_line(s):
    """'A4:3 r:1 C5:2 ...' -> list of (pitch|None, dur16)"""
    out = []
    for tok in s.split():
        if tok == '|':
            continue
        n, d = tok.split(':')
        out.append((None if n == 'r' else nn(n), int(d)))
    return out


class Song:
    def __init__(self, title, bpm):
        self.title = title
        self.bpm = bpm
        self.notes = {k: [] for k in ('lead', 'arp', 'bass', 'drums')}  # (start16, dur16, pitch, vel)
        self.bar = 0
        self.crashes = []

    # --- writers per bar -------------------------------------------------
    def lead(self, bar, line, vel=100):
        t = bar * 16
        for p, d in parse_line(line):
            if p is not None:
                self.notes['lead'].append((t, d, p, vel))
            t += d

    def arp(self, bar, sym, step=2, pattern=(0, 1, 2, 3, 2, 1, 0, 1), octave=1, vel=70):
        r, iv = chord(sym)
        tones = [r + 12 * octave + i for i in iv] + [r + 12 * octave + 12]
        t = bar * 16
        k = 0
        while t < bar * 16 + 16:
            self.notes['arp'].append((t, step, tones[pattern[k % len(pattern)] % len(tones)], vel))
            t += step
            k += 1

    def bass(self, bar, sym, rhythm=(16,), octs=(0,), vel=105):
        r, iv = chord(sym)
        root = r - 12  # octave 2
        t = bar * 16
        for i, d in enumerate(rhythm):
            o = octs[i % len(octs)]
            p = root + (7 if o == 'f' else 12 * o)
            self.notes['bass'].append((t, d, p, vel))
            t += d

    def drums(self, bar, style='rock', crash=False, fill=False):
        t0 = bar * 16
        D = self.notes['drums']
        if crash:
            D.append((t0, 4, 49, 110))
        if fill:
            # first half groove, second half tom fill
            D.append((t0, 1, 36, 120)); D.append((t0 + 4, 1, 38, 110))
            for i, p in enumerate((50, 50, 47, 47, 45, 45, 41, 41)):
                D.append((t0 + 8 + i, 1, p, 90 + i * 3))
            return
        if style == 'rock':        # kick 1,3 (+ and of 2), snare 2,4
            for s in (0, 6, 8):
                D.append((t0 + s, 1, 36, 120))
            for s in (4, 12):
                D.append((t0 + s, 1, 38, 115))
            for s in range(0, 16, 2):
                D.append((t0 + s, 1, 42, 60))
        elif style == 'half':      # half-time
            D.append((t0, 1, 36, 120)); D.append((t0 + 10, 1, 36, 110))
            D.append((t0 + 8, 1, 38, 115))
            for s in range(0, 16, 2):
                D.append((t0 + s, 1, 42 if s % 4 else 46, 55))
        elif style == 'four':      # four on the floor
            for s in (0, 4, 8, 12):
                D.append((t0 + s, 1, 36, 120))
            for s in (4, 12):
                D.append((t0 + s, 1, 38, 115))
            for s in range(2, 16, 4):
                D.append((t0 + s, 1, 46, 65))
        elif style == 'sparse':
            D.append((t0, 1, 36, 110))
            for s in range(0, 16, 4):
                D.append((t0 + s, 1, 42, 45))
        elif style == 'none':
            pass

    def length16(self):
        m = 0
        for v in self.notes.values():
            for s, d, p, vel in v:
                m = max(m, s + d)
        return m


# ---------------------------------------------------------------------------
# MIDI writing
def vlq(n):
    b = [n & 0x7F]
    n >>= 7
    while n:
        b.append((n & 0x7F) | 0x80)
        n >>= 7
    return bytes(reversed(b))

def track_chunk(events):
    """events: list of (tick, bytes) -> MTrk chunk"""
    events = sorted(events, key=lambda e: (e[0], e[2] if len(e) > 2 else 0))
    data = b''
    last = 0
    for e in events:
        tick, msg = e[0], e[1]
        data += vlq(tick - last) + msg
        last = tick
    data += vlq(0) + b'\xFF\x2F\x00'
    return b'MTrk' + struct.pack('>I', len(data)) + data

def meta_name(name):
    nb = name.encode('utf-8')
    return b'\xFF\x03' + vlq(len(nb)) + nb

TRACK_DEFS = [
    # key, name, channel, program
    ('lead', 'Lead (Square)', 0, 80),
    ('arp', 'Arp (Pulse)', 1, 81),
    ('bass', 'Bass', 2, 38),
    ('drums', 'Drums', 9, 0),
]

def write_midi(song, path):
    tempo = int(60_000_000 / song.bpm)
    conductor = [
        (0, meta_name(song.title), 0),
        (0, b'\xFF\x51\x03' + tempo.to_bytes(3, 'big'), 0),
        (0, b'\xFF\x58\x04\x04\x02\x18\x08', 0),
    ]
    chunks = [track_chunk(conductor)]
    for key, name, ch, prog in TRACK_DEFS:
        ev = [(0, meta_name(name), 0)]
        if ch != 9:
            ev.append((0, bytes([0xC0 | ch, prog]), 0))
        for s, d, p, vel in song.notes[key]:
            on = s * SIXTEENTH
            off = (s + d) * SIXTEENTH - (10 if key != 'drums' else 0)
            if key == 'drums':
                off = on + SIXTEENTH // 2
            ev.append((on, bytes([0x90 | ch, p, vel]), 1))
            ev.append((off, bytes([0x80 | ch, p, 0]), 0))  # offs sort before ons at same tick
        chunks.append(track_chunk(ev))
    header = b'MThd' + struct.pack('>IHHH', 6, 1, len(chunks), TPQ)
    with open(path, 'wb') as f:
        f.write(header + b''.join(chunks))


# ---------------------------------------------------------------------------
# Chip synth render (numpy)
SR = 44100

def mtof(p):
    return 440.0 * 2 ** ((p - 69) / 12)

def env(n, a, d, s, r, gate_n):
    """simple ADSR, lengths in samples, gate_n = note-on length"""
    e = np.zeros(n, dtype=np.float32)
    t = np.arange(n)
    a = max(a, 1)
    att = t < a
    e[att] = t[att] / a
    dec = (t >= a) & (t < a + d)
    e[dec] = 1 - (1 - s) * (t[dec] - a) / max(d, 1)
    sus = (t >= a + d) & (t < gate_n)
    e[sus] = s
    rel = t >= gate_n
    level_at_gate = s if gate_n >= a + d else (e[min(gate_n, n - 1)] if gate_n < n else s)
    e[rel] = level_at_gate * np.maximum(0, 1 - (t[rel] - gate_n) / max(r, 1))
    return e

def pulse(freq, n, duty, vib=0.0, vib_rate=5.5, vib_delay=0.15):
    t = np.arange(n) / SR
    f = freq * (1 + vib * np.sin(2 * np.pi * vib_rate * t) * np.clip((t - vib_delay) * 4, 0, 1))
    ph = np.cumsum(f / SR)
    return np.where((ph % 1.0) < duty, 1.0, -1.0).astype(np.float32)

def triangle(freq, n):
    ph = (np.arange(n) * freq / SR) % 1.0
    # 4-bit stepped triangle like the NES
    tri = 2 * np.abs(2 * ph - 1) - 1
    return (np.round(tri * 7.5) / 7.5).astype(np.float32)

rng = np.random.default_rng(7)

def drum(p, vel):
    v = vel / 127
    if p in (35, 36):  # kick: pitch drop sine + click
        n = int(0.22 * SR)
        t = np.arange(n) / SR
        f = 55 + 140 * np.exp(-t * 35)
        x = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 14)
        x[:60] += rng.uniform(-1, 1, 60) * 0.5
        return x * 1.0 * v
    if p in (38, 40, 39):  # snare: noise + tone
        n = int(0.2 * SR)
        t = np.arange(n) / SR
        noise = rng.uniform(-1, 1, n)
        noise = np.repeat(noise[::2], 2)[:n]
        x = noise * np.exp(-t * 18) * 0.75 + np.sin(2 * np.pi * 190 * t) * np.exp(-t * 30) * 0.5
        return x * v
    if p in (42, 44):  # closed hat
        n = int(0.05 * SR)
        t = np.arange(n) / SR
        x = rng.uniform(-1, 1, n)
        x = x - np.concatenate(([0], x[:-1]))  # crude highpass
        return x * np.exp(-t * 80) * 0.25 * v
    if p == 46:
        n = int(0.18 * SR)
        t = np.arange(n) / SR
        x = rng.uniform(-1, 1, n)
        x = x - np.concatenate(([0], x[:-1]))
        return x * np.exp(-t * 18) * 0.22 * v
    if p in (49, 57, 51, 52, 55):  # crash
        n = int(1.2 * SR)
        t = np.arange(n) / SR
        x = rng.uniform(-1, 1, n)
        x = x - 0.6 * np.concatenate(([0], x[:-1]))
        return x * np.exp(-t * 3.5) * 0.35 * v
    # toms
    n = int(0.25 * SR)
    t = np.arange(n) / SR
    base = {41: 80, 43: 95, 45: 110, 47: 130, 48: 150, 50: 175}.get(p, 120)
    f = base * (1 + 0.8 * np.exp(-t * 25))
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 12)
    return x * 0.8 * v


def render(song, path):
    sec16 = 60.0 / song.bpm / 4
    total = int((song.length16() * sec16 + 2.0) * SR)
    L = np.zeros(total, dtype=np.float32)
    R = np.zeros(total, dtype=np.float32)

    def add(x, start, gain, pan=0.0):
        n = min(len(x), total - start)
        if n <= 0:
            return
        L[start:start + n] += x[:n] * gain * (1 - pan)
        R[start:start + n] += x[:n] * gain * (1 + pan)

    for s, d, p, vel in song.notes['lead']:
        gate = int(d * sec16 * SR)
        n = gate + int(0.12 * SR)
        x = pulse(mtof(p), n, 0.25, vib=0.006) * env(n, 30, int(0.08 * SR), 0.7, int(0.1 * SR), gate)
        st = int(s * sec16 * SR)
        add(x, st, 0.16 * vel / 127, -0.1)
        # echo
        add(x, st + int(sec16 * 3 * SR), 0.06 * vel / 127, 0.5)
    for s, d, p, vel in song.notes['arp']:
        gate = int(d * sec16 * SR * 0.8)
        n = gate + int(0.04 * SR)
        x = pulse(mtof(p), n, 0.125) * env(n, 10, int(0.05 * SR), 0.5, int(0.04 * SR), gate)
        add(x, int(s * sec16 * SR), 0.09 * vel / 127, 0.25)
    for s, d, p, vel in song.notes['bass']:
        gate = int(d * sec16 * SR) - 200
        n = gate + int(0.03 * SR)
        x = triangle(mtof(p), n) * env(n, 40, 2000, 0.9, int(0.03 * SR), gate)
        add(x, int(s * sec16 * SR), 0.42 * vel / 127)
    for s, d, p, vel in song.notes['drums']:
        x = drum(p, vel).astype(np.float32)
        pan = 0.0 if p in (35, 36, 38) else (-0.3 if p in (42, 44, 46) else 0.2)
        add(x, int(s * sec16 * SR), 0.55, pan)

    st = np.stack([L, R], axis=1)
    # gentle soft-clip + normalize
    st = np.tanh(st * 1.2)
    st = st / max(1e-6, np.abs(st).max()) * 0.89
    pcm = (st * 32767).astype('<i2')
    with open(path, 'wb') as f:
        data = pcm.tobytes()
        f.write(b'RIFF' + struct.pack('<I', 36 + len(data)) + b'WAVE')
        f.write(b'fmt ' + struct.pack('<IHHIIHH', 16, 1, 2, SR, SR * 4, 4, 16))
        f.write(b'data' + struct.pack('<I', len(data)) + data)


# ---------------------------------------------------------------------------
# The songs
def nebula_assault():
    s = Song('Nebula Assault', 150)
    prog_a = ['Am', 'F', 'G', 'Em', 'Am', 'F', 'G', 'E']
    prog_b = ['Dm', 'Am', 'F', 'G', 'Dm', 'Am', 'E', 'E']
    intro = ['Am', 'F', 'G', 'E']
    lead_a = [
        'A4:3 A4:1 C5:2 E5:4 D5:2 C5:2 B4:2',
        'C5:3 A4:1 F4:2 A4:4 C5:2 F5:4',
        'D5:3 B4:1 G4:2 B4:2 D5:2 G5:4 F5:2',
        'E5:6 D5:2 B4:4 G4:4',
        'A4:3 A4:1 C5:2 E5:4 A5:4 G5:2',
        'F5:3 E5:1 C5:2 A4:4 C5:2 F5:4',
        'G5:2 F5:2 E5:2 D5:2 B4:2 D5:2 G5:4',
        'G#5:8 E5:4 B4:4',
    ]
    lead_b = [
        'F5:6 E5:2 D5:4 A4:4',
        'E5:6 D5:2 C5:4 A4:4',
        'C5:2 D5:2 E5:2 F5:2 G5:4 A5:4',
        'B5:8 G5:4 D5:4',
        'F5:6 E5:2 D5:4 F5:4',
        'E5:6 C5:2 A4:4 C5:4',
        'B4:4 D5:4 E5:4 G#5:4',
        'B5:12 r:4',
    ]
    bar = 0
    # intro: arp + whole-note bass + sparse drums
    for i, c in enumerate(intro):
        s.arp(bar, c); s.bass(bar, c, (16,), (0,)); s.drums(bar, 'sparse' if i < 3 else 'rock', crash=(i == 0), fill=(i == 3)); bar += 1
    def section_a(lead_vel=100, arp_step=2):
        nonlocal bar
        for i, c in enumerate(prog_a):
            s.lead(bar, lead_a[i], lead_vel); s.arp(bar, c, arp_step)
            s.bass(bar, c, (6, 6, 4), (0, 0, 1)); s.drums(bar, 'rock', crash=(i == 0), fill=(i == 7)); bar += 1
    def section_b():
        nonlocal bar
        for i, c in enumerate(prog_b):
            s.lead(bar, lead_b[i]); s.arp(bar, c, 2, (0, 2, 1, 3))
            s.bass(bar, c, (8, 8), (0, 'f')); s.drums(bar, 'four', crash=(i in (0, 4)), fill=(i == 7)); bar += 1
    section_a(); section_b()
    for i, c in enumerate(intro):  # breakdown
        s.arp(bar, c, 4, (0, 1, 2, 3)); s.bass(bar, c, (16,), (0,)); s.drums(bar, 'half' if i < 3 else 'none', fill=(i == 3)); bar += 1
    section_a(110, 1)
    s.bass(bar, 'Am', (16,), (0,)); s.drums(bar, 'none', crash=True); s.lead(bar, 'A5:16'); bar += 1
    return s


def hive_core():
    s = Song('Hive Core', 132)
    prog_a = ['Dm', 'Eb', 'Dm', 'C', 'Dm', 'Eb', 'Dm', 'A']
    prog_b = ['Bb', 'C', 'Dm', 'Dm', 'Gm', 'A', 'Dm', 'A']
    intro = ['Dm', 'Eb', 'Dm', 'C']
    lead_a = [
        'D5:2 r:2 D5:2 F5:2 E5:2 D5:2 A4:4',
        'Eb5:2 r:2 Eb5:2 G5:2 F5:2 Eb5:2 Bb4:4',
        'D5:2 F5:2 A5:4 G5:2 F5:2 E5:2 D5:2',
        'E5:4 C5:4 G4:4 C5:4',
        'D5:2 r:2 D5:2 F5:2 E5:2 D5:2 A4:4',
        'G5:2 r:2 G5:2 Bb5:2 A5:2 G5:2 Eb5:4',
        'F5:2 E5:2 D5:2 A4:2 D5:2 E5:2 F5:2 A5:2',
        'C#6:8 A5:4 E5:4',
    ]
    lead_b = [
        'D6:6 C6:2 Bb5:4 F5:4',
        'E6:6 D6:2 C6:4 G5:4',
        'F6:8 E6:4 D6:4',
        'A5:4 F5:4 D5:4 A4:4',
        'Bb5:6 A5:2 G5:4 D5:4',
        'C#6:6 B5:2 A5:4 E5:4',
        'D6:4 A5:4 F5:4 D5:4',
        'E5:2 F5:2 G5:2 A5:2 C#6:8',
    ]
    bar = 0
    for i, c in enumerate(intro):
        s.arp(bar, c, 4, (0, 1, 2, 1)); s.bass(bar, c, (16,), (0,)); s.drums(bar, 'half' if i else 'sparse', crash=(i == 0), fill=(i == 3)); bar += 1
    def section_a():
        nonlocal bar
        for i, c in enumerate(prog_a):
            s.lead(bar, lead_a[i]); s.arp(bar, c, 2, (0, 1, 2, 1))
            s.bass(bar, c, (8, 4, 4), (0, 1, 'f')); s.drums(bar, 'half', crash=(i == 0), fill=(i == 7)); bar += 1
    def section_b():
        nonlocal bar
        for i, c in enumerate(prog_b):
            s.lead(bar, lead_b[i], 110); s.arp(bar, c, 2, (0, 2, 3, 1))
            s.bass(bar, c, (6, 6, 4), (0, 0, 1)); s.drums(bar, 'rock', crash=(i in (0, 4)), fill=(i == 7)); bar += 1
    section_a(); section_b()
    for i, c in enumerate(['Dm', 'Eb', 'Dm', 'A']):  # breakdown
        s.arp(bar, c, 4, (0, 2, 1, 3)); s.bass(bar, c, (16,), (0,)); s.drums(bar, 'sparse' if i < 3 else 'none', fill=(i == 3)); bar += 1
    section_a(); section_b()
    s.bass(bar, 'Dm', (16,), (0,)); s.drums(bar, 'none', crash=True); s.lead(bar, 'D6:16'); bar += 1
    return s


def event_horizon():
    s = Song('Event Horizon', 168)
    prog_a = ['Em', 'C', 'D', 'B', 'Em', 'C', 'Am', 'B']
    prog_b = ['C', 'D', 'Em', 'Em', 'C', 'D', 'B', 'B']
    intro = ['Em', 'C', 'D', 'B']
    lead_a = [
        'E5:2 G5:2 B5:2 E6:4 D6:2 B5:2 G5:2',
        'C6:4 B5:2 G5:2 E5:4 G5:4',
        'F#5:2 A5:2 D6:2 F#6:4 E6:2 D6:2 A5:2',
        'D#6:8 B5:4 F#5:4',
        'E5:2 G5:2 B5:2 E6:4 D6:2 B5:2 G5:2',
        'E6:4 D6:2 C6:2 G5:4 E5:4',
        'A5:2 C6:2 E6:4 D6:2 C6:2 B5:2 A5:2',
        'B5:4 A5:2 G5:2 F#5:8',
    ]
    lead_b = [
        'G5:8 E5:4 G5:4',
        'A5:8 F#5:4 A5:4',
        'B5:6 A5:2 G5:4 E5:4',
        'B5:2 C6:2 B5:2 A5:2 G5:4 E5:4',
        'C6:8 B5:4 G5:4',
        'D6:8 C6:4 A5:4',
        'B5:4 D#6:4 F#6:4 D#6:4',
        'B5:12 r:4',
    ]
    bar = 0
    for i, c in enumerate(intro):
        s.arp(bar, c, 2, (0, 1, 2, 3)); s.bass(bar, c, (16,), (0,)); s.drums(bar, 'sparse' if i < 2 else 'four', crash=(i == 0), fill=(i == 3)); bar += 1
    def section_a():
        nonlocal bar
        for i, c in enumerate(prog_a):
            s.lead(bar, lead_a[i]); s.arp(bar, c, 2, (0, 1, 2, 3, 2, 1))
            s.bass(bar, c, (4, 4, 4, 4), (0, 1, 0, 'f')); s.drums(bar, 'four', crash=(i == 0), fill=(i == 7)); bar += 1
    def section_b():
        nonlocal bar
        for i, c in enumerate(prog_b):
            s.lead(bar, lead_b[i], 112); s.arp(bar, c, 1, (0, 1, 2, 3))
            s.bass(bar, c, (8, 8), (0, 'f')); s.drums(bar, 'rock', crash=(i in (0, 4)), fill=(i == 7)); bar += 1
    section_a(); section_b()
    for i, c in enumerate(intro):
        s.arp(bar, c, 4, (0, 2, 1, 3)); s.bass(bar, c, (16,), (0,)); s.drums(bar, 'half' if i < 3 else 'none', fill=(i == 3)); bar += 1
    section_a(); section_b()
    s.bass(bar, 'Em', (16,), (0,)); s.drums(bar, 'none', crash=True); s.lead(bar, 'E6:16'); bar += 1
    return s


if __name__ == '__main__':
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for fn, maker in (('01_nebula_assault', nebula_assault), ('02_hive_core', hive_core), ('03_event_horizon', event_horizon)):
        song = maker()
        write_midi(song, os.path.join(out, fn + '.mid'))
        render(song, os.path.join(out, fn + '.wav'))
        secs = song.length16() * 60 / song.bpm / 4
        print(fn, f'{secs:.1f}s', {k: len(v) for k, v in song.notes.items()})
