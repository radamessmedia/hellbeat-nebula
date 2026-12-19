@tool
extends Node
## Autoload "Assets": every replaceable asset goes through here.
##
##   assets/sprites/<slot>.png   images (see procedural_art.gd PARTS for slot list,
##                               or assets/ASSETS.md). Missing file -> built-in vector art.
##   assets/sfx/<name>.wav|ogg   sound effects. Missing file -> silent.
##   assets/fonts/title.ttf|otf  menu title / big text font
##   assets/fonts/ui.ttf|otf     everything else (missing -> Godot default font)
##   assets/theme.json           colours, sizes, texts
##   assets/gameplay.json        tuning: difficulty, power-ups, player, sync
## Any key left out of the JSON files falls back to the defaults below.

const ProceduralArt = preload("res://scripts/procedural_art.gd")
const DIR := "res://assets"

const DEFAULT_THEME := {
	"side_panel_layout": "lane_bottom",
	"title": "HELLBEAT NEBULA",
	"subtitle": "dodge the music  ·  catch power-ups on the beat",
	"colors": {
		"background": "#000000",
		"stars": "#dde6ff",
		"laser_tint": "#ffffff",
		"spark_hit": "#ff4f9a",
		"spark_graze": "#ffffff",
		"damage_flash": "#ff1a33",
		"panel_bg": "#05030d",
		"panel_border": "#7f40e6",
		"highway_bg": "#0f0820",
		"lane_lines": "#664db3",
		"beat_line": "#9980ff",
		"hit_line": "#ffffff",
		"power_speed": "#ffd933",
		"power_hp": "#59ff73",
		"power_shield": "#59a6ff",
		"power_regen": "#ff66cc",
		"text": "#e6ebff",
		"text_dim": "#a699d9",
		"accent": "#b366ff",
		"title": "#bff2ff",
		"title_outline": "#8c1acc",
		"subtitle": "#ff80d9",
		"hp_full": "#4dff80",
		"hp_low": "#ff334d",
		"boss_hp": "#ff4fa8", "boss_hp_bg": "#2a0f3a", "warning": "#ff3355", "warning_text": "#ffe14a",
		"combo": "#7dffd6", "offbeat": "#ff5577", "beat_ring": "#7dffd6", "phrase": "#ffd24a", "lane_glow": "#8a6bff", "lane_glow_bar": "#ff6bd6",
	},
	"sizes": {
		"bullet_kick": 14.0, "bullet_snare": 12.0, "bullet_tom": 11.0, "bullet_crash": 13.0,
		"bullet_lead": 6.5, "bullet_lead2": 6.5, "bullet_harmony": 5.0, "bullet_player": 6.5, "bullet_power": 7.0, "minion_scale": 1.0,
		"laser_width": 20.0, "boss_scale": 1.0, "ship_scale": 1.0, "star_count": 260,
	},
	"sfx_volume_db": -4.0,
	"music_volume_db": 0.0,
	# sounds listed here never play (firing sounds are off so they don't fight the music)
	"sfx_muted": ["shot_drum", "laser_charge", "graze", "player_shot", "offbeat", "minion_hit", "minion_die", "boss_hit"],
	"bullet_style": "energy",
	"laser_style": "energy",
	"energy_colors": {
		"bullet_kick": ["#fff3c4", "#ff9a2e", "#ff3a1a"],
		"bullet_snare": ["#ffe0ea", "#ff4a6e", "#c0103a"],
		"bullet_tom": ["#fff0c8", "#ffb347", "#ff6a10"],
		"bullet_crash": ["#fffbe6", "#ffe14a", "#ffa000"],
		"bullet_lead": ["#e9ffff", "#48e6ff", "#2a6bff"],
		"bullet_lead2": ["#ffe9fb", "#ff62e2", "#9a24ff"],
		"bullet_harmony": ["#f3ecff", "#a98bff", "#5534d6"],
		"bullet_player": ["#f0fffb", "#7dffd6", "#18b4ff"],
		"bullet_power": ["#fffdf0", "#ffd84a", "#ff7a1a"],
	},
	"player_laser_colors": {"core_color": "#f4fffd", "inner_color": "#46ffd2", "outer_color": "#2a7bff", "warn_color": "#46ffd2"},
	"laser_colors": {"core_color": "#fff6fb", "inner_color": "#ff4fa8", "outer_color": "#8a1aff", "warn_color": "#ff3f7f"},
	"energy_fx": {"glow": 1.0, "halo_falloff": 1.15, "motes": 6, "mote_brightness": 0.9, "mote_size_px": 1.7,
		"flicker": 0.12, "wobble": 1.0, "laser_flow_speed": 1.0, "laser_sparks": 1.0, "laser_glow": 1.0, "lane_glow_strength": 1.0},
}

const DEFAULT_GAMEPLAY := {
	"_comment": "Gameplay tuning. Delete a key to use the built-in default.",
	"player": {
		"hp": 100,
		"speed": 300,
		"focus_multiplier": 0.42,
		"hitbox_radius": 4,
		"invulnerable_after_hit": 0.7
	},
	"powerups": {
		"_comment": "interval_seconds = [min, max] gap between power-up notes per difficulty (harder = fewer). Notes always land on a beat.",
		"interval_seconds": {
			"easy": [
				2.0,
				3.5
			],
			"normal": [
				2.5,
				4.5
			],
			"hard": [
				3.5,
				6.0
			]
		},
		"hit_window_ms": 130,
		"perfect_window_ms": 50,
		"speed_per_stack": 0.1,
		"heal": 25,
		"max_hp_bonus_when_full": 10,
		"max_hp_cap": 200,
		"shield_per_stack": 0.08,
		"regen_per_stack": 0.6,
		"max_stacks": 5
	},
	"difficulty": {
		"_comment": "grid = note value every enemy shot is locked to (4 = 1/4 notes, 8 = 1/8, 16 = 1/16). thirty_second_echoes: in the song's most intense bars, lead shots get a 1/32 follow-up. laser_warning_beats / lead_in_beats are in beats. fire_window_ms = how close to the grid your Space press must be.",
		"easy": {
			"grid": 4,
			"thirty_second_echoes": false,
			"bullet_speed": 0.8,
			"damage": 0.6,
			"laser_warning_beats": 2.0,
			"extra_shots": false,
			"lead_in_beats": 8,
			"fire_window_ms": 120
		},
		"normal": {
			"grid": 8,
			"thirty_second_echoes": false,
			"bullet_speed": 0.97,
			"damage": 1.0,
			"laser_warning_beats": 1.5,
			"extra_shots": false,
			"lead_in_beats": 8,
			"fire_window_ms": 95
		},
		"hard": {
			"grid": 16,
			"thirty_second_echoes": true,
			"bullet_speed": 1.06,
			"damage": 1.15,
			"laser_warning_beats": 1.25,
			"extra_shots": true,
			"lead_in_beats": 8,
			"fire_window_ms": 80
		}
	},
	"sync": {
		"scale_bullet_speed_with_bpm": true,
		"reference_bpm": 130,
		"lane_scroll_beats": 4,
		"quantize_wav_analysis": true,
		"quantize_tolerance_ms": 45,
		"intense_bar_fraction": 0.2
	},
	"damage": {
		"_comment": "Another 20% lower (40% below the first prototype overall).",
		"bullet": 4.8,
		"harmony": 3.6,
		"kick": 9.6,
		"snare": 8.4,
		"tom": 7.2,
		"crash": 8.4,
		"laser_per_second": 27.2,
		"special_orb": 8.0,
		"special_laser_per_second": 27.2,
		"minion_bullet": 3.6,
		"minion_contact": 9.6
	},
	"weapon": {
		"_comment": "Space fires only when pressed on the beat grid. rate levels: 0 = 1/4 notes, 1 = 1/8, 2 = 1/16, 3 = 1/32. Upgrades drop from minions. Every power_shot_every on-beat shots in a row raises the power-shot tier (bigger, stronger, pierce from pierce_tier); one off-beat press resets it.",
		"start_rate_level": 0,
		"shot_speed": 640,
		"shot_radius": 5,
		"base_damage": 1.0,
		"split_spread_deg": 8,
		"max_levels": {
			"rate": 3,
			"power": 5,
			"split": 2,
			"speed": 3,
			"pierce": 1
		},
		"power_per_level": 0.5,
		"speed_per_level": 0.25,
		"power_shot_every": 16,
		"power_shot_max_tier": 4,
		"power_shot_damage_per_tier": 0.5,
		"power_shot_size_per_tier": 0.35,
		"power_shot_pierce_tier": 3
	},
	"minions": {
		"_comment": "Little aliens launched from the boss's claws. HP = base hp x start_hp_mult x (1 + hp_growth_by_song_end x progress) x (your weapon's damage output vs. a fresh weapon) ^ hp_follows_weapon. So a 1/8-note or split upgrade is matched by tougher minions (they still die faster than before the upgrade, just not trivially).",
		"every_bars": {
			"easy": 4,
			"normal": 3,
			"hard": 2
		},
		"hp": {
			"easy": 2,
			"normal": 3,
			"hard": 4
		},
		"fire_every_beats": {
			"easy": 4,
			"normal": 2,
			"hard": 1
		},
		"drop_chance": 0.65,
		"speed": 70,
		"score": 200,
		"start_hp_mult": 0.667,
		"hp_growth_by_song_end": 1.2,
		"speed_growth_by_song_end": 0.5,
		"speed_growth_per_upgrade": 0.06,
		"max_hp_mult": 12.0,
		"max_speed_mult": 2.0,
		"hp_follows_weapon": 0.8,
		"fire_rate_growth_by_song_end": 0.5
	},
	"boss": {
		"name": "HIVE OVERMIND",
		"hp_per_minute": {
			"easy": 140,
			"normal": 200,
			"hard": 280
		},
		"eye_crit_multiplier": 2.0,
		"stagger_bars": 2,
		"stagger_score": 8000,
		"score_per_damage": 10,
		"stagger_score_step": 2000,
		"stagger_heal": 30,
		"stagger_drops": 2,
		"_comment": "Stun reward: score (grows by stagger_score_step each stun), heal, weapon drops, and stagger_bars of no attacks."
	},
	"specials": {
		"_comment": "Special attacks: on the last bar of every `every_bars` section, plus up to `max_extra` high-contrast moments found by the structure analysis. Each is announced one bar ahead.",
		"every_bars": 32,
		"use_structure": true,
		"max_extra": 3,
		"min_gap_bars": 8,
		"types": [
			"nova",
			"cross",
			"rain",
			"swarm",
			"spiral"
		],
		"rain": {
			"_comment": "METEOR RAIN: rows of orbs fall with one safe gap. The gaps form a narrow winding corridor: it starts above your ship, drifts at gap_speed_px per second (ship max is 300), turns every zigzag_every_rows rows and at the walls. Safe width is about gap_px - 28.",
			"rows_per_beat": {
				"easy": 2,
				"normal": 2,
				"hard": 2
			},
			"gap_px": {
				"easy": 150,
				"normal": 118,
				"hard": 100
			},
			"gap_speed_px": {
				"easy": 150,
				"normal": 195,
				"hard": 235
			},
			"zigzag_every_rows": {
				"easy": 3,
				"normal": 3,
				"hard": 2
			},
			"orb_spacing_px": 46,
			"fall_speed": 230,
			"jitter": {
				"easy": 0.0,
				"normal": 0.25,
				"hard": 0.4
			}
		}
	},
	"lane": {
		"_comment": "Pressing A S D F with no note in its window locks all four lanes for this many beats (stops button-mashing for power-ups).",
		"lockout_beats": {
			"easy": 1.0,
			"normal": 1.5,
			"hard": 2.0
		}
	},
	"overdrive": {
		"_comment": "Combo phrases: gold runs of lane notes. Hit every note of one and your ship unleashes a special attack on the next beat.",
		"phrase_every_seconds": {
			"easy": [
				14,
				20
			],
			"normal": [
				16,
				24
			],
			"hard": [
				18,
				28
			]
		},
		"phrase_length": {
			"easy": 4,
			"normal": 5,
			"hard": 6
		},
		"allow_eighths": {
			"easy": false,
			"normal": false,
			"hard": true
		},
		"types": [
			"beat_laser",
			"pulse_nova",
			"purge"
		],
		"laser_beats": 4,
		"laser_width": 26,
		"laser_dps_boss": 40,
		"laser_dps_minion": 14,
		"nova_count": 16,
		"nova_beats": 4,
		"purge_score_per_bullet": 20,
		"purge_heal": 8,
		"purge_boss_damage_per_bullet": 0.4,
		"phrase_note_score": 150,
		"phrase_bonus_score": 1500
	},
	"dynamics": {
		"_comment": "Shot density follows the music: each bar gets a level 0..1 from its loudness/busyness. Loud bars use the difficulty's full grid, medium bars half as fine, quiet bars a quarter. The first ease bars ramp up from ease_start. Bullet speed and Hard's extra shots also follow the level.",
		"ease_bars_short": 8,
		"ease_bars_medium": 16,
		"ease_bars_long": 32,
		"medium_song_bars": 40,
		"long_song_bars": 96,
		"ease_start": 0.3,
		"full_grid_above": 0.7,
		"half_grid_above": 0.38,
		"speed_quiet": 0.85,
		"speed_loud": 1.12,
		"extra_shots_above": 0.72,
		"echo_above": 0.8,
		"rank_weight": 0.5
	}
}

var theme_cfg := {}
var gameplay := {}
var title_font: Font
var ui_font: Font
var _tex := {}
var _sfx := {}
var _players: Array = []
var _last_play := {}
var _muted := {}

## Mixer: linear 0..1 per bus, saved to user://settings.cfg
const BUSES := ["Master", "Music", "SFX"]
const SETTINGS_PATH := "user://settings.cfg"
var volumes := {"Master": 1.0, "Music": 0.85, "SFX": 0.8}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	reload()
	if Engine.is_editor_hint():
		return   # in the editor: only colours/sizes/textures, so scenes can draw their previews
	_setup_buses()
	_load_settings()
	for i in 12:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)


func reload() -> void:
	_tex.clear()
	_sfx.clear()
	theme_cfg = _merge(DEFAULT_THEME.duplicate(true), _read_json(DIR.path_join("theme.json")))
	gameplay = _merge(DEFAULT_GAMEPLAY.duplicate(true), _read_json(DIR.path_join("gameplay.json")))
	_muted.clear()
	for n in theme_cfg.get("sfx_muted", []):
		_muted[String(n)] = true
	title_font = _font("title")
	ui_font = _font("ui")
	if ui_font == null:
		ui_font = ThemeDB.fallback_font


# ---------------------------------------------------------------- lookups
## "128", "92.5", "99.75": whole numbers without decimals, otherwise up to 2 decimals.
static func fmt_bpm(b: float) -> String:
	var r := snappedf(b, 0.01)
	if absf(r - roundf(r)) < 0.005:
		return "%d" % int(roundf(r))
	var t := "%.2f" % r
	return t.rstrip("0").rstrip(".")


func color(key: String) -> Color:
	var v = theme_cfg.colors.get(key, "#ff00ff")
	return Color.html(v) if v is String else Color.MAGENTA


func size(key: String) -> float:
	return float(theme_cfg.sizes.get(key, 1.0))


func gp(section: String, key: String, fallback = null):
	return gameplay.get(section, {}).get(key, fallback)


func diff(level: int) -> Dictionary:
	var key: String = ["easy", "normal", "hard"][clampi(level, 0, 2)]
	return gameplay.difficulty[key]


## Texture for a sprite slot, or null (caller then draws the built-in art).
func tex(slot: String) -> Texture2D:
	if _tex.has(slot):
		return _tex[slot]
	var t: Texture2D = null
	var p := DIR.path_join("sprites/%s.png" % slot)
	if ResourceLoader.exists(p):
		t = load(p)
	_tex[slot] = t
	return t


## Draws a slot on `ci` at the current draw transform, anchored like the built-in art.
## Replacement images are stretched to the slot's nominal size (so hi-res art works).
func draw_slot(ci: CanvasItem, slot: String, modulate := Color.WHITE) -> void:
	var t := tex(slot)
	var info: Array = ProceduralArt.PARTS[slot]
	if t:
		var sz: Vector2 = info[0]
		ci.draw_texture_rect(t, Rect2(-info[1], sz), false, modulate)
	else:
		ProceduralArt.draw(ci, slot)


## Same but stretched into an arbitrary rect (lasers, arm segments).
## `base` must be the transform the caller currently draws with (restored afterwards).
func draw_slot_rect(ci: CanvasItem, slot: String, rect: Rect2, modulate := Color.WHITE, base := Transform2D.IDENTITY) -> void:
	var t := tex(slot)
	if t:
		ci.draw_texture_rect(t, rect, false, modulate)
		return
	var info: Array = ProceduralArt.PARTS[slot]
	var sz: Vector2 = info[0]
	var anchor: Vector2 = info[1]
	var sc := rect.size / sz
	ci.draw_set_transform_matrix(base * Transform2D(0.0, sc, 0.0, rect.position + anchor * sc))
	ProceduralArt.draw(ci, slot)
	ci.draw_set_transform_matrix(base)


# ---------------------------------------------------------------- sound
func sfx(name: String) -> AudioStream:
	if _sfx.has(name):
		return _sfx[name]
	var s: AudioStream = null
	for ext in ["wav", "ogg", "mp3"]:
		var p := DIR.path_join("sfx/%s.%s" % [name, ext])
		if ResourceLoader.exists(p):
			s = load(p)
			break
	_sfx[name] = s
	return s


## Plays a one-shot. min_gap stops rapid repeats (e.g. grazes) from stacking.
func play(name: String, volume_db := 0.0, pitch := 1.0, min_gap := 0.0) -> void:
	if _muted.has(name):
		return
	var s := sfx(name)
	if s == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if min_gap > 0.0 and now - float(_last_play.get(name, -10.0)) < min_gap:
		return
	_last_play[name] = now
	var best: AudioStreamPlayer = null
	for p in _players:
		if not p.playing:
			best = p
			break
	if best == null:
		best = _players[0]
	best.stream = s
	best.volume_db = float(theme_cfg.get("sfx_volume_db", 0.0)) + volume_db
	best.pitch_scale = pitch
	best.play()


# ---------------------------------------------------------------- mixer
func _setup_buses() -> void:
	for b in ["Music", "SFX"]:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")


func set_volume(bus: String, linear: float, save := true) -> void:
	linear = clampf(linear, 0.0, 1.0)
	volumes[bus] = linear
	var i := AudioServer.get_bus_index(bus)
	if i >= 0:
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(linear, 0.0001)))
		AudioServer.set_bus_mute(i, linear <= 0.001)
	if save:
		_save_settings()


func _load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) == OK:
		for b in BUSES:
			volumes[b] = float(cf.get_value("mixer", b, volumes[b]))
	for b in BUSES:
		set_volume(b, volumes[b], false)


func _save_settings() -> void:
	var cf := ConfigFile.new()
	cf.load(SETTINGS_PATH)
	for b in BUSES:
		cf.set_value("mixer", b, volumes[b])
	cf.save(SETTINGS_PATH)


## A ready-made mixer panel (Master / Music / SFX sliders). Used by the menu and pause screen.
func make_mixer(font_size := 15) -> Control:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	for b in BUSES:
		var l := Label.new()
		l.text = b.to_upper()
		l.custom_minimum_size = Vector2(70, 0)
		l.add_theme_font_size_override("font_size", font_size)
		l.add_theme_color_override("font_color", color("text_dim"))
		grid.add_child(l)
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.01
		sl.value = volumes[b]
		sl.custom_minimum_size = Vector2(240, 24)
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var pct := Label.new()
		pct.custom_minimum_size = Vector2(48, 0)
		pct.text = "%d%%" % int(round(volumes[b] * 100.0))
		pct.add_theme_font_size_override("font_size", font_size)
		sl.value_changed.connect(func(v):
			set_volume(b, v, false)
			pct.text = "%d%%" % int(round(v * 100.0)))
		sl.drag_ended.connect(func(_changed):
			_save_settings()
			if b != "Music":
				play("powerup", -6.0))
		grid.add_child(sl)
		grid.add_child(pct)
	return grid


# ---------------------------------------------------------------- helpers
func _font(base: String) -> Font:
	for ext in ["ttf", "otf", "woff2", "woff"]:
		var p := DIR.path_join("fonts/%s.%s" % [base, ext])
		if ResourceLoader.exists(p):
			return load(p)
	return null


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var txt := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(txt) != OK:
		push_warning("%s: JSON error line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	return json.data if json.data is Dictionary else {}


func _merge(base: Dictionary, over: Dictionary) -> Dictionary:
	for k in over:
		if k.begins_with("_"):
			continue   # "_comment" keys
		if base.has(k) and base[k] is Dictionary and over[k] is Dictionary:
			_merge(base[k], over[k])
		else:
			base[k] = over[k]
	return base
