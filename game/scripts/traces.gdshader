shader_type spatial;
// Traces d'impact posées par-dessus les matières d'un personnage. Elles se repèrent sur le corps au repos (CUSTOM0) : elles suivent
// la peau et les vêtements. Bord irrégulier, coulures vers le bas, centre plus sombre.
render_mode depth_draw_never;

const int MARKS = 12;
uniform int count = 0;
uniform vec4 mark[MARKS];           // endroit au repos, rayon en mètres
uniform vec3 tint : source_color;
uniform float band = 0.0;           // brassard : demi-hauteur en mètres, 0 sans brassard
uniform vec3 band_at;               // son milieu, au repos
uniform vec3 band_along;            // vers le coude
uniform vec3 band_front;            // vers l'extérieur du bras
uniform sampler2D band_word : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 rest;

void vertex() {
	rest = CUSTOM0.xyz;
	VERTEX += NORMAL * 0.001;
}

float grain(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	vec4 low = mix(vec4(grain(i), grain(i + vec3(0, 1, 0)), grain(i + vec3(0, 0, 1)), grain(i + vec3(0, 1, 1))),
		vec4(grain(i + vec3(1, 0, 0)), grain(i + vec3(1, 1, 0)), grain(i + vec3(1, 0, 1)), grain(i + vec3(1, 1, 1))), f.x);
	vec2 mid = mix(low.xz, low.yw, f.y);
	return mix(mid.x, mid.y, f.z);
}

void fragment() {
	float a = 0.0;
	float core = 0.0;
	for (int i = 0; i < count; i++) {
		vec3 d = rest - mark[i].xyz;
		d.y *= d.y < 0.0 ? mix(0.3, 0.95, noise(vec3(rest.xz * 55.0, 0.5))) : 1.1;
		float far = length(d) / mark[i].w;
		if (far < 1.4) {
			far += 0.5 * (noise(rest * 60.0) - 0.5) + 0.2 * (noise(rest * 230.0) - 0.5);
			a = max(a, 1.0 - smoothstep(0.7, 1.0, far));
			core = max(core, 1.0 - smoothstep(0.1, 0.8, far));
		}
	}
	vec3 p = rest - band_at;
	float h = dot(p, band_along);
	vec3 q = p - band_along * h;
	bool worn = band > 0.0 && abs(h) < band && length(q) < 0.12;
	if (a < 0.02 && !worn) {
		discard;
	}
	ALBEDO = tint * mix(1.0, 0.72, core);
	ALPHA = 0.92 * a;
	if (worn) {
		float turn = atan(dot(q, cross(band_front, band_along)), dot(q, band_front)) / PI;      // le mot est écrit deux fois autour du bras
		float word = texture(band_word, vec2(turn + 0.5, 0.5 + 0.5 * h / band)).r;
		vec3 cloth = mix(vec3(1.0, 0.18, 0.01), vec3(0.01), word);
		ALBEDO = mix(cloth, ALBEDO, a);
		EMISSION = cloth * 0.25 * (1.0 - a);      // tissu fluorescent
		ALPHA = 1.0;
	}
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
