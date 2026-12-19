# Hellbeat Nebula: rhythm bullet-hell prototype (Godot 4.3+)

Open the folder in Godot 4.3 or newer (Project Manager → Import → `project.godot`) and press **F5**.
The renderer is GL Compatibility, so it runs on almost anything.

## Controls
| Action | Keyboard | Gamepad |
|---|---|---|
| Move ship | Arrow keys | Left stick / D-pad |
| Fire (only on the beat!) | Space | LB / RT |
| Focus (slow + show hitbox) | Shift | RB |
| Power-up lanes 1–4 | A S D F (a press with no note locks the lanes for 1–2 beats) | X A B Y |
| Pause | Esc | Start |

## Difficulty
| | Easy | Normal | Hard |
|---|---|---|---|
| Finest grid for enemy shots (loud bars) | 1/4 notes | 1/8 notes | 1/16 notes + 1/32 echoes in the loudest bars |
| Medium / quiet bars | 1/8 → 1/4 / 1/2 notes | 1/4 / 1/2 notes | 1/8 / 1/4 notes |
| Power-up gap | 2–3.5 s | 2.5–4.5 s | 3.5–6 s |
| Lane lock after a wrong press | 1 beat | 1.5 beats | 2 beats |
| Combo phrase | 4 notes every 14–20 s | 5 notes every 16–24 s | 6 notes (8ths allowed) every 18–28 s |
| Damage | ×0.6 | ×1 | ×1.15 (base damage is 40% lower than the first prototype) |
| Minions | every 4 bars, 2 HP | every 3 bars, 3 HP | every 2 bars, 4 HP |
| Your timing window | ±120 ms | ±95 ms | ±75 ms |

## Loudness-driven density and ease-in
Each bar gets a **level** from how loud and busy it is (WAV loudness where there is audio; note velocity and density for MIDI), mixed with its rank inside the song so every track has peaks and valleys. Loud bars use the difficulty's finest grid, medium bars half as fine, quiet bars a quarter; bullet speed (×0.85 → ×1.12) and Hard's extra shots follow the level too. Every song **eases in**: the level ramps up over the first **8 / 16 / 32 bars** for short / medium (40+ bars) / long (96+ bars) songs. All of it is tunable in `gameplay.json → dynamics`.

## Beat-synced lane glow
The A S D F lane dividers are drawn by `assets/shaders/lane_glow.gdshader`: a quick flash on every beat (pink on the bar's first beat), a pulse of light running down to the hit line during each beat, and a faint laser-style shimmer. Colours: `theme.json → colors.lane_glow / lane_glow_bar`; strength: `energy_fx.lane_glow_strength`.

## Your weapon
Press **Space on the beat** to fire. You start on 1/4 notes; off-beat presses don't shoot and reset your combo (8+ in a row = stronger shots, "IN THE POCKET"). The ring around your ship closes in on the next grid point. Shots hit **minions** (little aliens launched from the boss's claws on bar downbeats, swaying and shooting on the beat) and the **boss** (eye = weak spot, ×2). Emptying the boss bar **staggers** it for a bar (no attacks, big bonus) and it refills.

Minions drop upgrades: **R** fire rate (1/4 → 1/8 → 1/16 → 1/32), **P** power, **S** splitter (1 → 3 → 5 shots), **V** shot speed, **X** piercing.

## Combo phrases & overdrive
Every 15–25 s a run of **gold notes** (4 on Easy, 5 on Normal, 6 on Hard, joined by a gold line and labelled with the special it unlocks) falls in the lane. Hit every note of it and your ship fires an **overdrive** on the next beat:
- **Beat Laser** — a beam straight up from your ship for 4 beats: burns the boss (eye ×2) and minions and soaks up enemy bullets in its path.
- **Pulse Nova** — a ring of piercing shots from your ship on each of the next 4 beats.
- **Purge** — every enemy bullet on screen is destroyed; score per bullet, a small heal and boss damage.

Missing one gold note breaks the phrase. Mashing doesn't work: a press with no note in its window **locks all four lanes** for 1 / 1.5 / 2 beats (Easy / Normal / Hard).

## Boss stun reward
Emptying the boss bar stuns it for **2 bars** (no attacks, its bullets vanish) and pays **8,000 points (+2,000 more for each further stun), heals 30 HP and drops 2 weapon upgrades**.

## Song structure & special attacks
After loading, each bar of the song is measured (drum / melody / bass activity, cymbal crashes and, for WAVs, loudness). That gives an intensity curve and a novelty curve; novelty peaks are section changes, and the biggest ones with an energy jump are the song's "drops". Special attacks land on:
- the **last bar of every 32-bar section**, and
- up to 3 of the **highest-contrast moments** (at least 8 bars apart).

Each is announced one bar ahead (WARNING banner flashing on the beat) and lasts one bar, locked to the grid: **Nova Bloom** (a ring per beat), **Cross Lock** (two claw lasers forming an X), **Meteor Rain** (rows from the top with a moving safe gap), **Hive Swarm** (a V of minions), **Spiral Storm** (counter-rotating spiral arms). Regular fire pauses during a special. The lead's bullet pattern (Mirror / Spiral / Fan) also changes at the detected section boundaries.

## Mixer
Master / Music / SFX sliders in the song menu and on the pause screen (Esc). Settings are saved to `user://settings.cfg`. Music plays on the `Music` audio bus and effects on `SFX`, so you can also add bus effects in Godot's Audio panel.

During a song only the hit, power-up and lane (A S D F / miss) sounds play; firing and graze sounds are muted in `assets/theme.json → sfx_muted`.

## Seeing everything in Godot
- **`scenes/menu.tscn` and `scenes/game.tscn` are real scenes:** open them and you'll see the menu layout, the boss, ship, stars and side lane drawn with your actual assets (the boss and lane glow animate in the editor). Move, resize or retext anything in the 2D view; the scripts find nodes by name.
- **UI look:** `assets/ui_theme.tres` (double-click → Godot's Theme editor): button, panel, list and label styles, the title font, and the TitleLabel / CaptionLabel / PlayButton / CountdownLabel variations.
- **`scenes/asset_preview.tscn`:** live overview of every sprite, the bullet/laser shaders, theme colours and sound effects.
- **FileSystem dock:** images, sounds, fonts, shaders, the JSON settings (double-click to edit) and the songs — `.mid` files show their tempo and tracks in the Inspector through the bundled *Hellbeat Tools* plugin.

## Replacing assets
Every sprite, sound, font, colour, text and tuning value lives in **`assets/`** — see **`assets/ASSETS.md`** for the full slot list (sizes, anchors, when each sound plays).
- `assets/shaders/*.gdshader` — the energy look of bullets and lasers (colours + knobs in theme.json)
- `assets/sprites/*.png` — boss parts, ship, each bullet type, laser, power-up notes, lane pads, stars, sparks (+ optional `background.png`)
- `assets/sfx/*.wav` — hit, graze, power-up, miss, countdown, death, victory, menu sounds…
- `assets/fonts/` — `title.ttf` (Press Start 2P, OFL) and an optional `ui.ttf`
- `assets/theme.json` — title text, all colours, bullet sizes, scales, volumes
- `assets/gameplay.json` — difficulty table, power-up frequency/strength, player stats, sync options

Overwrite a file with the same name and it's used next run. Delete a sprite and the built-in vector art is drawn instead.

## BPM analysis & sync
- Every song is analysed **once, when it's imported or first scanned**: MIDI tempo, and for WAVs the tempo + beat grid (onset autocorrelation, then a beat tracker that follows small drift). Results are cached in `user://cache`, shown in the song list, and the WAV analysis chart is reused so pressing Play doesn't re-analyse.
- **Decimal tempos** (92.5, 127.3, 99.75…) are detected exactly: after a first estimate, the analyser fits the tempo through every drum hit in the song and polishes it with a comb filter, so the grid stays within ~10 ms from the first beat to the last. Very fast tracks can still be read at half speed — use **2× BPM** or a `174.6bpm` file tag.
- **Tempo in the file name:** end a file's name with its tempo — `boss_theme_128bpm.wav`, `boss theme 128 BPM.mid`, `loop (92.5bpm).wav` — and that tempo is used instead of detection. The tag is left out of the title, and files still pair up if only one of them has it.
- **Set the tempo in the menu:** type the exact BPM next to *Tempo* and press **Set** (re-analyses the song; on MIDI songs the chart is re-timed to it). **Auto** goes back to the file/detected tempo. Priority: menu → `.json` → file name → detection.
- If a WAV is detected at half/double speed, use the **½ BPM / 2× BPM** buttons (saved per song). A `bpm` value in the song's `.json` also forces the tempo.
- In game everything runs on the song's beat grid: countdown (3-2-1-GO on beats), boss pulse/sway/tentacles, star surges, ship flame, laser telegraph length (in beats) and blink, power-up lane scrolling (in beats, with beat/bar lines), spiral/rotor pattern rotation per beat, bullet speed scaled by tempo. WAV-analysed hits are snapped to the 1/16 grid.
- **Import songs…** in the menu copies picked `.mid/.wav/.json` files into your user songs folder and analyses them.

## Adding your own music
Put the files in either of these folders:

1. **`songs/`** in this project folder (where the demos are). It's simplest while you work in the editor.
2. **The user songs folder** (the "Open my songs folder" button in the menu opens it):
   - Windows: `%APPDATA%\Godot\app_userdata\Hellbeat Nebula\songs`
   - macOS: `~/Library/Application Support/Godot/app_userdata/Hellbeat Nebula/songs`
   - Linux: `~/.local/share/godot/app_userdata/Hellbeat Nebula/songs`
3. In an exported build, a `songs/` folder next to the executable is also scanned.

Or use **Import songs…** in the menu (copies into the user folder). Click **Rescan** after dropping files in manually; new songs get their BPM analysed automatically. Subfolders (two levels deep) are scanned too.

**Pairing:** files with the same base name become one song. For example, `boss_theme.mid` + `boss_theme.wav`.

| You provide | Menu source options |
|---|---|
| `.mid` only | **MIDI**: the game charts it and plays it with the built-in chiptune synth |
| `.wav` only | **WAV analysis**: the chart is built from onset/band analysis of the audio |
| `.mid` + `.wav` | All three, including **WAV audio + MIDI chart**, which gives tight sync with your real mix |

Optional `boss_theme.json` next to them:
```json
{ "title": "Boss Theme", "offset_ms": 0, "bpm": 0 }
```
- `offset_ms` shifts the MIDI chart against the WAV. Use it if the bounce has a pre-roll, for example.
- `bpm` overrides tempo detection for WAV-only songs.
- There is also a global **Audio offset** in the menu if your output latency makes things feel late.

### What drives what (MIDI)
- **Channel 10 drums → big, fast projectiles.** Kick (35/36) is aimed at you. Snare (37–40) fires from both claws, one at you and one at your mirror position. Toms fan out by pitch. Crashes (49/52/55/57) fire a rotating ring. Hats and rides make sound but don't fire anything.
- **Bass → lasers from the eye.** A part counts as bass if its track name contains "bass" or its program is 33–40 (GM bass). Otherwise the lowest part is used. Pitch sets the angle, sides alternate left/right, long notes sweep inward, and every laser blinks a warning line first. Repeated same-pitch notes merge into one longer laser.
- **Everything else → single bullets.** The highest part is the "lead" and switches pattern every 8 bars: Mirror, then Spiral, then Aimed fan. Pitch class sets spread and angle. Other parts fire a mirrored "rotor" from the claws.
- **Power-up notes** sit on beats that have a melody or drum hit, spaced by difficulty, and fall in the side lane. Hit them within ±130 ms (±50 ms counts as PERFECT).
  - SPD: +10% move speed
  - HP: +25 heal. When you're already full, max HP goes up by 10 instead.
  - DEF: −8% damage taken
  - REG: +0.6 HP/s
  - SPD, DEF and REG stack up to 5 times.

### WAV notes
- 16-bit PCM loads fastest. 8/24/32-bit integer and 32-bit float also work. OGG and MP3 aren't supported (export to WAV).
- WAV-only analysis is heuristic:
  - Low-band hits that decay fast count as kicks.
  - Low-band energy that sustains counts as bass and becomes a laser.
  - Hits that are bright in both mid and high count as snares.
  - Other mid-band hits count as melody.
  - Tempo comes from onset autocorrelation.
- Dense full mixes chart less cleanly than a MIDI does. For the best result, pair the WAV with a MIDI export of the same song.

## Project layout
```
scenes/menu.tscn, game.tscn       entry scenes (nodes are built in code)
scripts/assets.gd                 autoload: loads every replaceable asset + theme/gameplay JSON
scripts/procedural_art.gd         built-in vector art for each sprite slot (fallback + bake source)
scripts/dev/bake_assets.gd        writes the built-in art out as editable PNGs
scripts/global.gd                 autoload: song scan, import, BPM analysis queue, settings, input
scripts/midi_parser.gd            Standard MIDI File parser (format 0/1, tempo map)
scripts/wav_loader.gd             runtime WAV → AudioStreamWAV + analysis copy
scripts/audio_analyzer.gd         WAV → chart (onsets, bass sustain, BPM/beat grid)
scripts/chiptune_synth.gd         MIDI → audio (pulse / triangle / noise), cached in user://cache
scripts/chart_builder.gd          MIDI → chart, bass lasers, power-up note placement
scripts/song_loader.gd            ties it together (runs on a thread)
scripts/game.gd                   clock/sync, spawning, damage, power-ups, pause/results
scripts/bullet_field.gd           enemy patterns, special attacks, bullets/lasers/particles
scripts/structure.gd              song structure: intensity, sections, contrast points, special plan
scripts/weapon.gd                 beat-timed player weapon + upgrades
scripts/minions.gd                minions + weapon drops
scripts/boss.gd / player.gd / starfield.gd / side_panel.gd   visuals
tools/compose.py, make_sfx.py      regenerate the demo songs / default sound effects (Python + numpy)
songs/                            demo songs (.mid + matching .wav)
addons/hellbeat_tools/            editor plugin: lists .mid files and shows their tempo/tracks
scenes/asset_preview.tscn         live overview of every asset (open it in the editor)
```
Numbers live in `assets/gameplay.json`; the pattern rules themselves are in `bullet_field.gd`.

## Demo songs
| Song | Tempo | Key | Length |
|---|---|---|---|
| Nebula Assault | 150 BPM | A minor | ~53 s |
| Hive Core | 132 BPM | D minor, half-time menace | ~75 s |
| Event Horizon | 168 BPM | E minor, four-on-the-floor | ~59 s |

Each has 4 tracks (Lead, Arp, Bass, Drums), and the WAV is rendered from the same MIDI.

## Exporting
The game reads song files directly, so for an exported build either copy the `songs` folder next to the executable, or add `*.mid, *.wav` to the export preset's non-resource filters. Also add `*.json` to the export preset's non-resource filters so `assets/theme.json` and `gameplay.json` ship.

## Dev hook
`godot --path . -- autotest <song_index> <source 0|1|2> <seconds> [shot.png] [difficulty 0|1|2]` runs a bot, prints stats and saves a screenshot.


## Scaling, power shots and Meteor Rain (Dec 2026)
- **Minions** start at 2/3 HP. HP grows with song progress and follows your weapon's real damage output (fire rate x power x split x pierce), so upgrades are matched by tougher minions. They also move and fire faster later in the song (`minions` block in `assets/gameplay.json`: `start_hp_mult`, `hp_growth_by_song_end`, `hp_follows_weapon`, `speed_growth_*`, `fire_rate_growth_by_song_end`, `max_*_mult`).
- **Power shots**: every 16 on-beat shots in a row raises the power tier (max 4). Each tier adds +50% damage and +35% size; tier 3+ pierces. One off-beat press resets the streak. Tune via `weapon.power_shot_*`; colours in `theme.json → energy_colors.bullet_power`; sprite `assets/sprites/bullet_power.png`; sound `assets/sfx/power_shot_up.wav`.
- **Meteor Rain** now builds a winding corridor that starts above your ship and drifts slower than you can move. Tune per difficulty in `specials.rain` (`gap_px`, `gap_speed_px`, `zigzag_every_rows`, `rows_per_beat`, `orb_spacing_px`, `fall_speed`, `jitter` = chance the route turns unpredictably).
- **Side panel layout**: `theme.json → side_panel_layout`: `lane_bottom` (ASDF lane level with your ship, stats on top; default) or `lane_top`.
