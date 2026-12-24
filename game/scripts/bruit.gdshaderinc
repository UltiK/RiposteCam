// Bruit doux partagé par les effets : nuages d'impact, flamme et fumée du tir.
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float soft(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	return 0.5 * soft(p) + 0.27 * soft(p * 2.1 + 17.0) + 0.15 * soft(p * 4.3 + 5.0) + 0.08 * soft(p * 8.9 + 41.0);
}
