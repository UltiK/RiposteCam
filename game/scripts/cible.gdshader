shader_type spatial;
// Carton de la cible, trous et pastilles : posés sur la photo du stand, sous la lumière relevée aux quatre coins de la cible.
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D skin : filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 part = vec4(0.0, 0.0, 1.0, 1.0);      // morceau de l'image : coin, taille
uniform vec4 card;                  // la cible : coin haut gauche dans le monde, largeur et hauteur, en m
uniform vec3 light[4];              // en haut, puis en bas, de gauche à droite
uniform vec4 flash;                 // éclair du tir : position, énergie

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

vec3 coded(vec3 c) {
	return mix(1.055 * pow(max(c, vec3(1e-6)), vec3(1.0 / 2.4)) - 0.055, c * 12.92, lessThan(c, vec3(0.0031308)));
}

void fragment() {
	vec4 c = texture(skin, part.xy + UV * part.zw);
	vec2 at = vec2(world.x - card.x, card.y - world.y) / card.zw;
	vec3 l = mix(mix(light[0], light[1], at.x), mix(light[2], light[3], at.x), at.y);
	if (flash.w > 0.0) {
		vec3 d = flash.xyz - world;
		l += vec3(1.0, 0.59, 0.25) * flash.w * max(normalize(d).z, 0.0) / (1.0 + dot(d, d));
	}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALBEDO = coded(linear(c.rgb) * l);
#else
	ALBEDO = linear(c.rgb) * l;
#endif
	ALPHA = c.a;
}
