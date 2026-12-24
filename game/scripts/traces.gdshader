shader_type spatial;
// Traces d'impact posées par-dessus les matières d'un personnage. Elles se repèrent sur le corps au repos (CUSTOM0) : elles suivent
// la peau et les vêtements. Bord irrégulier, coulures vers le bas, centre plus sombre.
render_mode depth_draw_never;

const int MARKS = 12;
uniform int count = 0;
uniform vec4 mark[MARKS];           // endroit au repos, rayon en mètres
uniform vec3 tint : source_color;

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
	if (a < 0.02) {
		discard;
	}
	ALBEDO = tint * mix(1.0, 0.72, core);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA = 0.92 * a;
}
