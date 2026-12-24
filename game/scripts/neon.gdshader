shader_type spatial;
// Enseigne en tubes de néon : distance au tube le plus proche, d'où le verre éclatant et son halo. Elle se dessine par-dessus la façade,
// dont le relief mesuré est bosselé ; vue de la rue, personne n'est assez grand pour passer devant.
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;

uniform vec2 size;                  // du panneau, en m
uniform vec4 strokes[8];            // traits droits : deux bouts
uniform vec4 ring;                  // lettre ronde : centre, rayons
uniform vec3 color : source_color;
uniform float level;

void fragment() {
	vec2 p = (UV - 0.5) * vec2(1.0, -1.0) * size;
	float d = abs(length((p - ring.xy) / ring.zw) - 1.0) * ring.w;
	for (int i = 0; i < 8; i++) {
		vec2 a = p - strokes[i].xy;
		vec2 b = strokes[i].zw - strokes[i].xy;
		d = min(d, length(a - b * clamp(dot(a, b) / dot(b, b), 0.0, 1.0)));
	}
	float soft = fwidth(p.x);
	float tube = 1.0 - smoothstep(0.018 - soft * 0.6, 0.018 + soft * 0.6, d);
	vec2 edge = smoothstep(vec2(0.0), vec2(0.45), size * 0.5 - abs(p));
	float halo = (0.30 * exp(-d / 0.035) + 0.16 * exp(-d / 0.16)) * edge.x * edge.y;
	ALBEDO = level * (mix(color, vec3(1.0), 0.75) * tube + color * halo * (1.0 - tube));
}
