// Energy beam + telegraph for the bass lasers. Editable; numbers also exposed
// through assets/theme.json -> "energy_fx" and colours through "laser_colors".
// Each laser is one quad along the beam: UV.x = along (0..beam_length_px), UV.y = across.
// Vertex colour: r = mode (0 = warning, 1 = beam), g = charge (warning) or half-height/100 (beam),
//                b = random seed, a = fade.
shader_type canvas_item;
render_mode blend_add;

uniform vec4 core_color : source_color = vec4(1.0, 0.96, 0.99, 1.0);
uniform vec4 inner_color : source_color = vec4(1.0, 0.31, 0.66, 1.0);
uniform vec4 outer_color : source_color = vec4(0.54, 0.1, 1.0, 1.0);
uniform vec4 warn_color : source_color = vec4(1.0, 0.25, 0.5, 1.0);
uniform float beam_length_px = 1500.0;
uniform float flow_speed = 1.0;
uniform float sparks = 1.0;            // 0 = no sparks
uniform float glow = 1.0;

varying vec4 data;

void vertex() {
	data = COLOR;
}

float hash(float n) {
	return fract(sin(n) * 43758.5453123);
}

void fragment() {
	float x = UV.x * beam_length_px;
	float y = (UV.y - 0.5) * 2.0;           // -1..1 across the quad
	float t = TIME * flow_speed;
	float seed = data.b * 100.0;

	if (data.r < 0.5) {
		// telegraph: thin line with dashes racing outward, brighter as it charges
		float k = data.g;
		float dash = smoothstep(0.35, 0.5, fract(x / 26.0 - TIME * 4.0));
		float line = exp(-y * y * 6.0);
		float flick = 0.75 + 0.25 * sin(TIME * 50.0);
		vec3 c = warn_color.rgb * line * (0.25 + 0.75 * dash) * (0.25 + 0.75 * k) * flick * 1.4;
		COLOR = vec4(c, data.a);
	} else {
		float half_px = data.g * 100.0;
		// beam width breathes and ripples along its length
		float w = 1.0 + 0.10 * sin(x * 0.045 - t * 18.0 + seed) + 0.06 * sin(x * 0.13 + t * 27.0);
		float ay = abs(y) / w;
		float core = exp(-pow(ay / 0.13, 2.0));
		float inner = exp(-pow(ay / 0.33, 2.0));
		float halo = exp(-ay * 3.2) * 0.55 * glow;
		// energy pulses flowing outward from the eye
		float flow = pow(0.5 + 0.5 * sin(x * 0.06 - t * 38.0 + sin(x * 0.011 + t * 2.0) * 3.0), 5.0);
		vec3 c = core_color.rgb * core * 1.3
			+ inner_color.rgb * inner * (0.75 + 0.55 * flow)
			+ outer_color.rgb * halo;

		// sparks peeling off the beam edges
		if (sparks > 0.0) {
			float cell_w = 22.0;
			float cx = (x + t * 220.0) / cell_w;
			float cell = floor(cx);
			for (int s = 0; s < 2; s++) {
				float h = hash(cell * 1.7 + float(s) * 31.0 + seed);
				float life = fract(t * (0.8 + h) + h * 7.0);
				float side = h > 0.5 ? 1.0 : -1.0;
				float sy = side * (0.18 + life * 0.75);
				vec2 dp = vec2((fract(cx) - 0.5) * cell_w, (y - sy) * half_px);
				float sd = length(dp);
				c += mix(inner_color.rgb, core_color.rgb, 0.5) * exp(-sd * sd * 0.35) * (1.0 - life) * 1.6 * sparks;
			}
		}
		// muzzle flare at the source
		c += mix(inner_color.rgb, core_color.rgb, 0.6) * exp(-x * 0.03) * exp(-ay * 1.5) * 1.6;
		// soft end so the quad edge never shows
		c *= smoothstep(1.0, 0.8, abs(y));
		COLOR = vec4(c, data.a);
	}
}
