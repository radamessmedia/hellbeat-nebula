# Replaceable assets

Everything the game shows or plays comes from this folder. Replace a file with your own (same name) and Godot re-imports it; the game picks it up next run. Delete a sprite and the built-in vector version is drawn instead; delete a sound and it's simply silent.

## Seeing everything in Godot

Open **`scenes/asset_preview.tscn`** in the editor: one page showing every sprite slot (green border = your PNG, grey = built-in art) with its size, every bullet type and laser drawn by the real shaders, every theme colour as a swatch, and all sound effects (muted ones marked). It refreshes every second, so a PNG you re-save or a colour you change in `theme.json` shows up there immediately.

- **Sprites, sounds, fonts** — click them in the FileSystem dock to preview (sounds play in the Inspector).
- **`theme.json`, `gameplay.json`, `*.md`** — double-click to edit in Godot's script editor.
- **Shaders** — double-click to edit; the asset preview and the game update live.
- **Songs** (`songs/`) — WAVs preview in the Inspector; `.mid` files show their tempo, length and tracks in the Inspector (via the bundled *Hellbeat Tools* editor plugin, enabled in Project Settings → Plugins). Edit MIDI in your DAW and save over the file.

## UI theme — `assets/ui_theme.tres`

Godot Theme resource for the menu, pause and results screens: button/panel/list/field styles, label colours, the title font and the type variations TitleLabel, SubtitleLabel, CaptionLabel, FooterLabel, PlayButton and CountdownLabel. Double-click it to open Godot's Theme editor. Menu texts and layout are in `scenes/menu.tscn`; the pause/results boxes in `scenes/game.tscn` (UI → Root).

## Bullet & laser shaders — `assets/shaders/`

By default bullets and lasers are drawn by two shaders (`theme.json → "bullet_style": "energy"`, `"laser_style": "energy"`):
- `energy_bullet.gdshader` — white-hot core with a soft inner → mid → outer gradient, rippling plasma edge, shimmering halo and light motes orbiting each shot. Colours per bullet type: `theme.json → energy_colors` (`[inner, mid, outer]`).
- `energy_laser.gdshader` — hot core, energy pulses flowing out from the eye, breathing width, sparks peeling off the edges, muzzle flare; the warning is a dashed line that brightens as it charges. Colours: `theme.json → laser_colors`.
- Quick knobs without touching the shader code: `theme.json → energy_fx` (glow, halo falloff, number/size/brightness of motes, flicker, wobble, laser flow speed, sparks, laser glow).

- **lane_glow.gdshader** — the beat-synced glow on the A S D F lane dividers. Colours: `colors.lane_glow` / `lane_glow_bar`; strength: `energy_fx.lane_glow_strength`.

Set a style to `"sprite"` to use the `bullet_*` / `laser*` PNGs below instead.

## Sprites — `assets/sprites/<slot>.png`

Any resolution works: images are stretched to the slot's size in game pixels, so draw at 2× or 4× for crisp art (the defaults are 2×). Keep the same aspect ratio and put the anchor in the same relative spot.

| Slot | Size in game (px) | Anchor (px from top-left) | What it is |
|---|---|---|---|
| `boss_body` | 400×250 | 200, 150 | Boss dome + jaw. Anchor = boss centre (the eye sits here). |
| `boss_tentacle` | 40×150 | 20, 4 | One tentacle, hangs down from its top-centre anchor. Drawn 7x, swaying. |
| `boss_arm` | 100×26 | 0, 13 | Arm segment, left-centre anchor, stretched shoulder->elbow and elbow->claw. |
| `boss_claw` | 90×96 | 45, 30 | Left claw (mirrored for the right). Anchor = where bullets come out. |
| `boss_mouth` | 120×80 | 60, 40 | Fully open mouth. Squashed vertically when closed. |
| `boss_eye` | 104×104 | 52, 52 | Eyeball without pupil. Turns red while a laser charges. |
| `boss_pupil` | 20×50 | 10, 25 | Pupil, follows the player. |
| `ship` | 40×40 | 20, 20 | Player ship (without flame). Hitbox is the centre. |
| `ship_flame` | 14×28 | 7, 0 | Engine flame, top-centre anchor, flickers to the beat. |
| `bullet_kick` | 64×64 | 32, 32 | Kick drum projectile (incl. glow). |
| `bullet_snare` | 64×64 | 32, 32 | Snare projectile. |
| `bullet_tom` | 64×64 | 32, 32 | Tom projectile. |
| `bullet_crash` | 64×64 | 32, 32 | Cymbal ring projectile. |
| `bullet_lead` | 32×32 | 16, 16 | Lead melody bullet. |
| `bullet_lead2` | 32×32 | 16, 16 | Lead bullet in spiral sections. |
| `bullet_harmony` | 32×32 | 16, 16 | Bullet for other melodic parts. |
| `bullet_power` | power shot (streak tier 1+) |
| `bullet_player` | 32×32 | 16, 16 | Your shots (sprite style only; energy style uses the shader). |
| `minion` | 64×64 | 32, 28 | Little alien minion. Anchor = its centre / hitbox. |
| `pickup_rate` | 36×36 | 18, 18 | Weapon drop: fire on finer notes (1/4 -> 1/8 -> 1/16 -> 1/32). |
| `pickup_power` | 36×36 | 18, 18 | Weapon drop: stronger shots. |
| `pickup_split` | 36×36 | 18, 18 | Weapon drop: shot splitter (1 -> 3 -> 5). |
| `pickup_speed` | 36×36 | 18, 18 | Weapon drop: faster shots. |
| `pickup_pierce` | 36×36 | 18, 18 | Weapon drop: shots pierce through minions. |
| `laser` | 64×40 | 0, 20 | Laser beam slice: x = along the beam (stretched), y = across. |
| `laser_warning` | 64×8 | 0, 4 | Telegraph line shown before a laser fires. |
| `spark` | 8×8 | 4, 4 | Particle (white, tinted by code). |
| `star` | 8×8 | 4, 4 | Background star (white, tinted/scaled by depth). |
| `power_speed` | 60×28 | 30, 14 | SPEED power-up note. |
| `power_hp` | 60×28 | 30, 14 | HP power-up note. |
| `power_shield` | 60×28 | 30, 14 | SHIELD power-up note. |
| `power_regen` | 60×28 | 30, 14 | REGEN power-up note. |
| `phrase_note` | 60×28 | 30, 14 | Gold combo-phrase note (hit the whole run for an overdrive special). |
| `lane_pad` | 52×52 | 26, 26 | Hit-line key pad (white, tinted when pressed). |
| `background` | 860×720 | — | Optional. Not shipped; if present it's drawn behind the stars. |

Bullet sprites include their glow: the solid core should be about 57% of the image width (the hitbox radius is set by `sizes` in theme.json).

To regenerate the defaults from the built-in art: `godot --path . --script res://scripts/dev/bake_assets.gd` (only writes missing files; add `-- --force` to overwrite).

## Sound effects — `assets/sfx/<name>.wav` (or `.ogg` / `.mp3`)

| Name | Plays when |
|---|---|
| `boss_hit` | your shot hits the boss (muted by default) |
| `boss_stagger` | boss stunned |
| `countdown` | 3 / 2 / 1 beats of the countdown |
| `countdown_go` | GO! (first beat of the song) |
| `death` | ship destroyed |
| `graze` | bullet brushes past the ship (muted by default) |
| `hit` | ship hit by a bullet / minion |
| `lane_lockout` | wrong A S D F press -> lanes locked |
| `lane_tap` | lane key pressed / combo-phrase note hit |
| `laser_burn` | standing in a laser (throttled) |
| `laser_charge` | laser telegraph appears (muted by default) |
| `minion_die` | minion destroyed (muted by default) |
| `minion_hit` | minion takes a hit (muted by default) |
| `miss` | power-up note or combo phrase missed |
| `offbeat` | Space pressed off the beat (muted by default) |
| `overdrive` | your overdrive special fires |
| `phrase_complete` | gold combo phrase completed |
| `pickup_weapon` | weapon upgrade collected |
| `player_shot` | your on-beat shot (muted by default) |
| `powerup` | power-up collected (GOOD) |
| `powerup_perfect` | power-up collected (PERFECT) |
| `shot_drum` | boss fires a drum projectile (muted by default) |
| `special_warning` | a boss special attack is announced (one bar ahead) |
| `ui_move` | menu focus / selection change |
| `ui_select` | menu button press |
| `victory` | song survived |

Defaults were generated with `tools/make_sfx.py`. Players set volume with the in-game mixer (menu + pause screen). `theme.json → sfx_muted` lists sounds that never play: by default `shot_drum`, `laser_charge` and `graze` (firing sounds), so only hits, power-ups and the A S D F lane sounds play during the music — delete a name to bring it back.

## Fonts — `assets/fonts/`

- `title.ttf` (or .otf) — title, PLAY button, countdown. Default: Press Start 2P (SIL Open Font License, see `title_font_LICENSE_OFL.txt`).
- `ui.ttf` (or .otf) — everything else. Not shipped; Godot's default font is used until you add one.

## Text, colours, sizes — `assets/theme.json`

Title/subtitle text, every UI and effect colour, bullet sizes, laser width, boss/ship scale, star count, music and SFX volume.

## Gameplay tuning — `assets/gameplay.json`

- `dynamics` — loudness-driven shot density and the ease-in: ease length by song length, grid thresholds, bullet speed range, when Hard's extras and 1/32 echoes kick in.
- `difficulty.*.grid` — note value every enemy shot is locked to: Easy 4 (1/4 notes), Normal 8 (1/8), Hard 16 (1/16). `thirty_second_echoes` adds 1/32 follow-up shots in the most intense bars (Hard). Also bullet speed, damage, laser warning (beats), lead-in (beats), `fire_window_ms` for your weapon timing.
- `powerups` — gap between power-up notes per difficulty (harder = fewer) and their strength.
- `lane` — how many beats the lanes lock after a wrong A S D F press.
- `overdrive` — combo phrases: how often, how many notes, 8th notes allowed, which specials, their power.
- `damage` — every damage source (25% lower than the first prototype).
- `weapon` — shot speed/size/damage, combo bonus, split spread, max upgrade levels.
- `minions` — how often they come (bars), HP, how often they shoot (beats), drop chance.
- `boss` — name, HP per minute of song, eye-crit multiplier, and the stun reward: length (bars), score (+ growth per stun), heal, weapon drops.
- `specials` — every N bars, use the structure analysis, how many extra specials, minimum gap, which types.
- `sync` — bullet speed vs BPM, lane scroll length, WAV quantising, what counts as an "intense" bar.

> Exporting a build: JSON files aren't Godot resources, so in the export preset add `*.json` under **Resources → Filters to export non-resource files**.
