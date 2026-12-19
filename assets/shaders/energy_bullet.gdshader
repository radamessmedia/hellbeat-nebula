// Energy-shot look for every bullet. Editable: tweak freely, or change the
// numbers in assets/theme.json -> "energy_fx" (they are passed in as uniforms).
// Colours per bullet type come from theme.json -> "energy_colors" via `palette`
// (column = bullet type, rows = inner / mid / outer colour).
//
// Each bullet is one quad, quad_scale core-radii wide. Per-bullet data arrives
// in the vertex colour: r = type, g = random seed, b = radius/32, a = alpha.
shader_type canvas_item;
render_mode blend_add;

uniform sampler2D palette : filter_nearest;
uniform float quad_scale = 8.0;        // must match BulletField.ENERGY_QUAD
uniform float glow = 1.0;              // halo strength
uniform float halo_falloff = 1.15;      // bigger = tighter halo
uniform float motes = 6.0;             // light particles orbiting each bullet (0-10)
uniform float mote_brightness = 0.9;
uniform float mote_size_px = 1.7;
uniform float flicker = 0.12;
uniform float wobble = 1.0;            // plasma edge wobble amount

varying vec4 data;

void vertex() {
	data = COLOR;
}

float hash(float n) {
	return fract(sin(n) * 43758.5453123);
}

void fragment() {
	int kind = int(floor(data.r * 16.0));
	float seed = data.g;
	float radius_px = max(data.b * 32.0, 1.0);
	vec3 c_in = texelFetch(palette, ivec2(kind, 0), 0).rgb;
	vec3 c_mid = texelFetch(palette, ivec2(kind, 1), 0).rgb;
	vec3 c_out = texelFetch(palette, ivec2(kind, 2), 0).rgb;

	vec2 p = (UV - 0.5) * quad_scale;      // units of core radius
	float d = length(p);
	float t = TIME + seed * 37.0;
	float ang = atan(p.y, p.x);

	// living plasma edge (subtle, many small ripples so it stays round)
	float wob = 1.0 + wobble * (0.035 * sin(ang * 7.0 + t * 7.0) + 0.025 * sin(ang * 4.0 - t * 4.3));
	float dd = d / wob;

	// soft multi-stop gradient: hot centre -> inner -> mid -> outer halo
	vec3 col = mix(c_mid, c_in, smoothstep(1.05, 0.15, dd));
	col = mix(col, vec3(1.0), smoothstep(0.38, 0.0, dd) * 0.7);
	float core_a = smoothstep(1.2, 0.5, dd);
	float halo = exp(-max(dd - 0.55, 0.0) * halo_falloff) * glow;
	vec3 halo_col = mix(c_mid, c_out, smoothstep(0.7, 2.8, dd));
	vec3 c = col * core_a * 0.92 + halo_col * halo * 0.6 * (1.0 - core_a * 0.7);

	// shimmering rings of energy inside the halo
	c += c_mid * 0.12 * halo * (0.5 + 0.5 * sin(dd * 9.0 - t * 12.0));
	c *= 1.0 + flicker * sin(t * 23.0 + seed * 9.0);

	// orbiting light motes
	float mote_r = mote_size_px / radius_px;
	for (int i = 0; i < 10; i++) {
		float fi = float(i);
		if (fi >= motes) { break; }
		float orbit = 1.35 + 1.9 * hash(fi * 1.31 + seed * 17.0);
		float dir = hash(fi * 7.7 + seed) > 0.5 ? 1.0 : -1.0;
		float spd = (0.9 + 1.6 * hash(fi * 3.1 + seed * 5.0)) * dir;
		float a = hash(fi * 1.7 + seed * 11.0) * 6.2832 + t * spd;
		float rr = orbit + 0.25 * sin(t * 2.3 + fi * 1.9);
		vec2 mp = vec2(cos(a), sin(a) * 0.85) * rr;
		float md = length(p - mp) / mote_r;
		float twinkle = 0.45 + 0.55 * sin(t * 6.0 + fi * 2.4);
		c += mix(c_in, vec3(1.0), 0.6) * exp(-md * md * 1.4) * mote_brightness * twinkle;
	}

	// fade out at the quad edge so nothing gets clipped hard
	c *= smoothstep(quad_scale * 0.5, quad_scale * 0.38, d);
	COLOR = vec4(c, data.a);
}
