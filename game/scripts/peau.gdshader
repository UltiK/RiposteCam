shader_type spatial;
// Matière des personnages : peau, yeux, tissu, cuir et métal d'après leurs cartes (tools/assets/matieres.py), et ombre douce que les
// membres et les corps voisins se font entre eux.
render_mode cull_back, sss_mode_skin;

const int PARTS = 26;               // les siens, puis ceux du plus proche voisin
uniform sampler2D colour : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D matter : filter_linear_mipmap_anisotropic;      // rugosité, peau, ciel visible
uniform int parts = 0;
uniform vec4 part_a[PARTS];         // membres : segment et rayon
uniform vec4 part_b[PARTS];
uniform vec4 key;                   // lumière principale : place, et taille ; 0 : le moteur fait ses ombres
uniform float fade = 0.0;           // 1 : couleurs un peu retenues, comme sur une photo

varying vec3 world;
varying vec3 facing;
varying float skin;
varying vec3 to_key;                // vers elle, dans le repère de la vue
varying float sunny;                // part de la lumière principale qui arrive jusqu'ici

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

// Part du ciel que laissent voir les membres proches et le sol.
float openness(vec3 p, vec3 n) {
	float open = 1.0;
	for (int k = 0; k < parts; k++) {
		vec3 a = part_a[k].xyz;
		vec3 ba = part_b[k].xyz - a;
		vec3 d = a + ba * clamp(dot(p - a, ba) / dot(ba, ba), 0.0, 1.0) - p;
		float far = length(d);
		float r = part_a[k].w;
		float s = r / max(far, r);
		open *= 1.0 - 0.85 * smoothstep(0.05, 0.9, dot(d / far, n)) * s * s;
	}
	return open * mix(1.0, smoothstep(-0.05, 0.35, p.y), 0.5 * clamp(0.3 - n.y, 0.0, 1.0));
}

// Part de la lumière principale que laissent passer les membres. Celui sur lequel on se trouve ne compte pas.
float reaches(vec3 p, vec3 n) {
	vec3 l = key.xyz - p;
	float far = length(l);
	l /= far;
	p += n * 0.01;
	float open = 1.0;
	for (int k = 0; k < parts; k++) {
		vec3 a = part_a[k].xyz;
		vec3 ba = part_b[k].xyz - a;
		vec3 pa = p - a;
		float bl = dot(ba, l);
		float h = clamp((dot(ba, pa) - bl * dot(l, pa)) / max(dot(ba, ba) - bl * bl, 1e-5), 0.0, 1.0);
		float t = dot(a + ba * h - p, l);
		if (t > 0.0) {
			float r = part_a[k].w;
			float blur = max(key.w * t / far, 0.012);
			float hit = (1.0 - smoothstep(-blur, blur, length(pa + l * t - ba * h) - r)) * min(r / blur, 1.0);
			open *= 1.0 - hit * smoothstep(r * 1.1, r * 1.1 + 0.06, t);
		}
	}
	return open;
}

void fragment() {
	vec3 m = texture(matter, UV).rgb;
	vec3 c = texture(colour, UV).rgb;
	skin = m.g;
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	c = mix(c, vec3(dot(c, vec3(0.3, 0.6, 0.1))), fade * (1.0 + 1.3 * skin));
	ALBEDO = c * (1.0 + 0.3 * edge * (1.0 - skin) * smoothstep(0.5, 0.8, m.r));      // duvet du tissu, à contre-jour
	NORMAL_MAP = texture(relief, UV).rgb;
	ROUGHNESS = m.r;
	SPECULAR = mix(mix(0.5, 0.22, smoothstep(0.3, 0.7, m.r)), 0.36, skin);
	float open = openness(world, normalize(facing)) * m.b;
	to_key = normalize((VIEW_MATRIX * vec4(key.xyz, 1.0)).xyz - VERTEX);
	sunny = key.w > 0.0 ? reaches(world, normalize(facing)) : 1.0;
	AO = open;
	AO_LIGHT_AFFECT = 0.25;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	SSS_STRENGTH = 0.2 * skin;
#endif
}

float ggx(float nh, float a2) {
	float d = nh * nh * (a2 - 1.0) + 1.0;
	return a2 / (PI * d * d);
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	vec3 colour_in = ATTENUATION * LIGHT_COLOR / PI;
	if (key.w > 0.0) {
		colour_in *= mix(1.0, sunny, step(0.9998, dot(to_key, LIGHT)));      // les autres lampes n'ont pas d'ombre
	}
	// Sous la peau, la lumière diffuse : elle déborde dans l'ombre, le rouge un peu plus ; davantage, cela ressemblerait à du sang.
	vec3 wrap = mix(vec3(0.06), vec3(0.18, 0.165, 0.155), skin);
	vec3 lit = clamp((nl + wrap) / ((1.0 + wrap) * (1.0 + wrap)), 0.0, 1.0);
	DIFFUSE_LIGHT += lit * colour_in;
	float up = clamp(nl, 0.0, 1.0);
	if (up > 0.0) {
		vec3 h = normalize(VIEW + LIGHT);
		float nh = clamp(dot(NORMAL, h), 0.0, 1.0);
		float nv = clamp(dot(NORMAL, VIEW), 0.05, 1.0);
		float a = max(ROUGHNESS * ROUGHNESS, 0.004);
		float d = ggx(nh, a * a);
		if (skin > 0.0) {      // la peau brille deux fois : une pellicule fine, et son grain
			float b = a * 2.2;
			d = mix(d, 0.75 * ggx(nh, b * b) + 0.35 * d, skin);
		}
		float k = a * 0.5;
		float g = 0.25 / ((up * (1.0 - k) + k) * (nv * (1.0 - k) + k));
		float f0 = 0.16 * mix(0.05, 0.13, skin);
		float f = f0 + (1.0 - f0) * pow(1.0 - clamp(dot(LIGHT, h), 0.0, 1.0), 5.0);
		SPECULAR_LIGHT += d * g * f * up * colour_in * SPECULAR_AMOUNT;
	}
}
