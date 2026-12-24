shader_type canvas_item;
// Fumée du tir : quelques volutes légères qui s'élargissent, montent et s'effacent. Elle naît aux sept dixièmes de la hauteur de l'image.
render_mode unshaded;

uniform float age : hint_range(0, 1) = 0.0;
uniform float seed = 0.0;
uniform float shade = 0.6;

#include "bruit.gdshaderinc"

void fragment() {
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.4 - UV.y * 2.0);
	float grow = 1.0 - exp(-2.8 * age);
	p += 0.16 * grow * (vec2(fbm(p * 2.4 + seed - age), fbm(p * 2.4 + seed + 20.0)) - 0.5) * 2.0;
	float thick = 0.0;
	for (int i = 0; i < 8; i++) {
		vec2 h = vec2(hash(vec2(seed, float(i))), hash(vec2(float(i) + 9.0, seed)));
		vec2 at = vec2(0.75 * (h.x - 0.5), 0.12 + 0.72 * h.y) * grow;      // chaque bouffée monte à sa vitesse
		float wide = 0.07 + (0.10 + 0.16 * h.y) * grow;
		vec2 d = (p - at) / wide;
		thick += exp(-dot(d, d)) * mix(1.0, 0.6, grow);
	}
	float a = 1.0 - exp(-0.75 * thick);
	a *= 0.55 + 0.9 * (fbm(p * 5.0 + vec2(seed, -2.0 * age)) - 0.2);
	a *= smoothstep(0.0, 0.05, age) * pow(1.0 - age, 1.1) * (1.0 - smoothstep(0.75, 1.0, abs(p.x)));
	COLOR = vec4(shade * vec3(1.0, 0.985, 0.96), 0.8 * clamp(a, 0.0, 1.0));
}
