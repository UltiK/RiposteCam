// Flamme de bouche : cœur presque blanc, langues irrégulières et déchirées, lueur orangée, quelques étincelles. p : de -1 à 1 ; old : part de sa durée ; pick : tirage.
#include "bruit.gdshaderinc"

vec3 fire(vec2 p, float old, float pick) {
	float open = 0.8 + 0.5 * old;
	vec2 q = p + 0.34 * (vec2(fbm(p * 3.4 + pick), fbm(p * 3.4 + pick + 31.0)) - 0.46) / open;
	float r = length(q);
	vec2 way = q / max(r, 0.001);
	float reach = (0.27 + 0.48 * soft(way * 2.4 + pick)) * open;
	float torn = fbm(q * 7.0 - way * 3.0 * old + pick);
	float body = 1.0 - smoothstep(0.1 * reach, reach, r + 0.45 * reach * (0.55 - torn));
	float far = length(p);
	float halo = exp(-3.6 * far) * (1.0 - smoothstep(0.6, 1.0, far));
	vec3 hot = mix(vec3(0.95, 0.24, 0.03), vec3(1.0, 0.66, 0.24), smoothstep(0.05, 0.55, body));
	hot = mix(hot, vec3(1.0, 0.95, 0.80), smoothstep(0.55, 0.95, body));
	float sparks = 0.0;
	for (int i = 0; i < 9; i++) {
		float turn = 6.2832 * hash(vec2(pick, float(i)));
		float fly = (0.35 + 0.6 * hash(vec2(float(i), pick + 2.0))) * (0.45 + 0.55 * old);
		vec2 along = vec2(cos(turn), sin(turn));
		vec2 d = p - along * fly;
		sparks += 1.0 - smoothstep(0.004, 0.013, length(vec2(dot(d, along) * 0.25, dot(d, vec2(-along.y, along.x)))));
	}
	return (hot * body * 1.15 + vec3(1.0, 0.46, 0.15) * halo * 0.5 + vec3(1.0, 0.7, 0.35) * sparks * 0.8) * pow(1.0 - old, 1.5);
}
