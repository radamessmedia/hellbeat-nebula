// Beat-synced glow for the A S D F lane dividers (same family as the energy laser).
// Each divider is one quad: UV.x = across the line (0..1), UV.y = top (0) to hit line (1).
// The game sets beat_phase (0 at each beat -> 1 just before the next) and bar_accent
// (1 on the first beat of a bar). Colours and strength: assets/theme.json
// ("colors": lane_glow / lane_glow_bar, "energy_fx": lane_glow_strength).
shader_type canvas_item;
render_mode blend_add;

uniform vec4 glow_color : source_color = vec4(0.54, 0.42, 1.0, 1.0);
uniform vec4 bar_color : source_color = vec4(1.0, 0.42, 0.84, 1.0);
uniform float beat_phase = 1.0;
uniform float bar_accent = 0.0;
uniform float strength = 1.0;
uniform float base_level = 0.22;     // how visible the line is between beats

void fragment() {
	float x = abs(UV.x - 0.5) * 2.0;            // 0 at the line's centre, 1 at the quad edge
	float core = exp(-pow(x / 0.12, 2.0));
	float halo = exp(-x * 4.5) * (1.0 - x);
	// strobe: a quick flash on the beat that fades well before the next one
	float flash = exp(-beat_phase * 6.0) * (0.75 + 0.5 * bar_accent);
	// a pulse of energy travelling down to the hit line during each beat
	float band = exp(-pow((UV.y - beat_phase) / 0.05, 2.0));
	// faint flowing shimmer, like the laser
	float flow = pow(0.5 + 0.5 * sin(UV.y * 38.0 - TIME * 5.0), 6.0) * 0.12;
	vec3 col = mix(glow_color.rgb, bar_color.rgb, bar_accent * exp(-beat_phase * 3.0));
	float k = core * (base_level + flow + flash * 0.9) + halo * flash * 0.45 + band * (core * 0.7 + halo * 0.3);
	vec3 c = mix(col, vec3(1.0), core * flash * 0.5) * k * strength;
	c *= smoothstep(0.0, 0.12, UV.y);           // fade in from the top of the lane
	COLOR = vec4(c, 1.0);
}
