shader_type spatial;
render_mode blend_mix, depth_draw_always;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;

group_uniforms colors;
uniform vec4 shallow_color : source_color = vec4(0.10, 0.55, 0.60, 1.0);
uniform vec4 deep_color : source_color = vec4(0.01, 0.12, 0.28, 1.0);
uniform vec4 foam_color : source_color = vec4(0.95, 0.98, 1.0, 1.0);
group_uniforms;

group_uniforms flow;
uniform vec2 flow_direction = vec2(1.0, 0.3);
uniform float flow_speed = 0.35;
uniform float stretch = 3.0;
group_uniforms;

group_uniforms waves;
uniform float wave_height = 0.15;
uniform float wave_length = 6.0;
uniform float wave_speed = 1.0;
group_uniforms;

group_uniforms surface;
uniform float detail_scale = 0.8;
uniform float normal_strength = 0.3;
uniform float roughness = 0.05;
group_uniforms;

group_uniforms depth_and_foam;
uniform float depth_fade = 3.0;
uniform float clarity = 1.5;
uniform float refraction_strength = 0.04;
uniform float foam_distance = 0.5;
uniform float crest_foam_threshold = 0.45;
group_uniforms;

group_uniforms shore;
uniform float shore_cut = 0.02;       // water thinner than this (metres) is removed entirely
uniform float shore_softness = 0.35;  // width of the transparent fade-out at the edge
uniform float shore_calm = 1.2;       // ripples/waves flatten within this distance of the shore
group_uniforms;

group_uniforms pond_mask;
uniform bool use_mask = false;
// White = water, black = no water, grey gradient near the edge = calm shallow rim.
uniform sampler2D pond_mask : hint_default_white, filter_linear, repeat_disable;
uniform vec2 mask_origin = vec2(-20.0, -20.0);  // world XZ of the mask's top-left corner
uniform vec2 mask_size = vec2(40.0, 40.0);      // world size the mask covers
uniform float mask_threshold = 0.05;
group_uniforms;

const vec2 W_DIR[3] = vec2[3](vec2(1.0, 0.0), vec2(0.6, 0.8), vec2(-0.5, 0.85));
const float W_LEN[3] = float[3](1.0, 0.57, 0.33);
const float W_AMP[3] = float[3](1.0, 0.5, 0.25);

varying vec2 wpos;
varying vec3 wave_normal;
varying float crest;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float water_height(vec2 p, float t) {
	vec2 f = normalize(flow_direction);
	vec2 perp = vec2(-f.y, f.x);
	vec2 q = vec2(dot(p, f) / stretch, dot(p, perp)) * detail_scale;
	float s = flow_speed * t * detail_scale;

	float h = noise(q - vec2(s / stretch, 0.0)) * 0.5;
	h += noise(q * 2.1 - vec2(s * 1.3 / stretch, -s * 0.2) + vec2(5.2, 1.3)) * 0.25;
	h += noise(q * 4.3 - vec2(s * 1.7 / stretch, s * 0.3) + vec2(8.1, 3.7)) * 0.125;
	return h;
}

float mask_at(vec2 world_xz) {
	vec2 uv = (world_xz - mask_origin) / mask_size;
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return 0.0;
	}
	return textureLod(pond_mask, uv, 0.0).r;
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wpos = wp.xz;

	// Waves shrink toward the pond edge so the surface "settles" into the shore.
	float calm = 1.0;
	if (use_mask) {
		calm = smoothstep(mask_threshold, mask_threshold + 0.35, mask_at(wpos));
	}

	vec2 f = normalize(flow_direction);
	mat2 rot = mat2(f, vec2(-f.y, f.x));

	float h = 0.0;
	vec2 grad = vec2(0.0);
	for (int i = 0; i < 3; i++) {
		vec2 d = normalize(rot * W_DIR[i]);
		float k = TAU / (wave_length * W_LEN[i]);
		float ph = dot(d, wpos) * k - TIME * wave_speed * sqrt(k);
		h += W_AMP[i] * sin(ph);
		grad += d * W_AMP[i] * k * cos(ph);
	}
	h *= wave_height * calm;
	grad *= wave_height * calm;

	VERTEX.y += h;
	wave_normal = normalize(vec3(-grad.x, 1.0, -grad.y));
	crest = h / (wave_height * 1.75 + 0.0001);
}

void fragment() {
	// ---- Pond outline: cut the water where the mask says there is none
	float m = 1.0;
	if (use_mask) {
		m = mask_at(wpos);
		if (m < mask_threshold) {
			discard;
		}
	}

	// ---- Depth of water under this pixel
	float d = texture(depth_texture, SCREEN_UV).r;
	if (d < 0.00001) {
		discard;   // nothing behind the water (sky / void): no water floating in the air
	}
	vec4 pos = INV_PROJECTION_MATRIX * vec4(vec3(SCREEN_UV * 2.0 - 1.0, d), 1.0);
	pos.xyz /= pos.w;
	float diff = max(VERTEX.z - pos.z, 0.0);

	if (diff < shore_cut) {
		discard;   // terrain / obstacle reaches the surface here: no water
	}

	float shore_t = smoothstep(0.0, shore_calm, diff);          // 0 at the shore, 1 in open water
	if (use_mask) {
		shore_t = min(shore_t, smoothstep(mask_threshold, mask_threshold + 0.35, m));
	}
	float edge_alpha = smoothstep(shore_cut, shore_cut + shore_softness, diff);

	// ---- Normal: big-wave normal + scrolling ripples, calmer near the shore
	float e = 0.06;
	float h0 = water_height(wpos, TIME);
	float hx = water_height(wpos + vec2(e, 0.0), TIME);
	float hz = water_height(wpos + vec2(0.0, e), TIME);
	vec2 slope = vec2(h0 - hx, h0 - hz) / e * normal_strength * mix(0.25, 1.0, shore_t);
	vec3 nw = normalize(vec3(wave_normal.x + slope.x, wave_normal.y, wave_normal.z + slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);

	float depth_t = 1.0 - exp(-diff / depth_fade);
	float clear = exp(-diff / clarity);
	vec3 water_col = mix(shallow_color.rgb, deep_color.rgb, depth_t);

	// ---- Refraction (ignore samples that land on objects in front of the water)
	vec2 ref_uv = SCREEN_UV + NORMAL.xy * refraction_strength * shore_t;
	float d2 = texture(depth_texture, ref_uv).r;
	vec4 p2 = INV_PROJECTION_MATRIX * vec4(vec3(ref_uv * 2.0 - 1.0, d2), 1.0);
	p2.xyz /= p2.w;
	if (p2.z > VERTEX.z) {
		ref_uv = SCREEN_UV;
	}
	vec3 refr = textureLod(screen_texture, ref_uv, 0.0).rgb;

	// ---- Foam along the shore and on wave crests
	vec2 fdir = normalize(flow_direction);
	float fn = noise(wpos * 2.5 - fdir * TIME * flow_speed * 0.5) * 0.6
			 + noise(wpos * 7.0 + vec2(TIME * 0.1)) * 0.4;
	float edge = 1.0 - smoothstep(0.0, foam_distance, diff);
	float foam_edge = edge * smoothstep(0.25, 0.6, fn + edge * 0.5);
	float foam_crest = smoothstep(crest_foam_threshold, 0.9, crest) * smoothstep(0.4, 0.7, fn);
	float foam = clamp(foam_edge + foam_crest, 0.0, 1.0);

	// ---- Combine
	float alpha = clamp(1.0 - clear * 0.85, 0.15, 0.97);
	alpha = max(alpha, foam);

	ALBEDO = mix(water_col, foam_color.rgb, foam) * alpha;
	ROUGHNESS = mix(roughness, 0.6, foam);
	SPECULAR = 0.6;
	METALLIC = 0.0;
	EMISSION += refr * mix(vec3(1.0), shallow_color.rgb, 0.4) * (1.0 - alpha);
	EMISSION += shallow_color.rgb * smoothstep(0.2, 1.0, crest) * 0.1;

	ALPHA = edge_alpha;   // soft fade to nothing where water meets terrain or obstacles
}
