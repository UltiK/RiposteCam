shader_type spatial;
// Bouffée à l'impact, toujours face au tireur : un nuage effiloché qui s'étend, et des gouttelettes emportées autour.
render_mode depth_draw_never, cull_disabled, shadows_disabled;

uniform float age : hint_range(0, 1) = 0.0;      // part de sa durée
uniform float seed = 0.0;
uniform vec4 color : source_color = vec4(1.0);
uniform int drops = 0;

#include "bruit.gdshaderinc"

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	float grow = 1.0 - exp(-4.0 * age);
	vec2 q = p + vec2(0.0, 0.25 * age * age);
	float r = length(q);
	float n = fbm(q * 4.0 - q / max(r, 0.01) * grow * 1.6 + seed);
	float edge = 0.12 + 0.5 * grow;
	float a = (1.0 - smoothstep(0.1 * edge, edge, r + (0.5 - n) * edge * 1.5)) * smoothstep(0.2, 0.75, n + 0.3 * (1.0 - age));
	a *= pow(1.0 - age, 1.4);
	for (int i = 0; i < drops; i++) {
		vec3 h = vec3(hash(vec2(float(i), seed)), hash(vec2(seed, float(i) + 7.0)), hash(vec2(float(i) + 3.0, seed + 5.0)));
		float turn = 6.2832 * h.x;
		vec2 way = vec2(cos(turn), sin(turn));
		vec2 d = p - way * (0.12 + 0.8 * h.y) * grow + vec2(0.0, 0.7 * age * age);
		d = vec2(dot(d, way) / (1.0 + 1.6 * (1.0 - age)), dot(d, vec2(-way.y, way.x)));      // étirée dans son mouvement
		float size = 0.008 + 0.018 * h.z * h.z;
		a = max(a, (1.0 - smoothstep(0.5 * size, size, length(d))) * (1.0 - age * age) * 0.95);
	}
	ALBEDO = color.rgb;
	NORMAL = vec3(0.0, 0.0, 1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA = color.a * a;
}
