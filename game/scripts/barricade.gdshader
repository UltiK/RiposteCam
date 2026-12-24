shader_type spatial;
// Bois de la barricade et ruban de l'ouverture demandée, sous les tubes du stand : clair en haut, sombre en dessous. Dessiné parmi les
// matières transparentes, après la cible, qui ignore la profondeur.
render_mode unshaded, depth_draw_always, fog_disabled;

#include "res://scripts/tons.gdshaderinc"
uniform sampler2D skin : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 paint = vec4(0.0);      // couleur unie ; transparente : le bois
uniform vec3 light = vec3(0.64, 0.625, 0.60);        // reçue de face, en haut du panneau
uniform vec4 flash;                 // éclair du tir : position, énergie

varying vec3 at;                    // dans le repère du panneau, en m
varying vec3 world;
varying vec3 n;

void vertex() {
	at = VERTEX;
	n = NORMAL;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

vec3 coded(vec3 c) {
	return mix(1.055 * pow(max(c, vec3(1e-6)), vec3(1.0 / 2.4)) - 0.055, c * 12.92, lessThan(c, vec3(0.0031308)));
}

void fragment() {
	vec3 c = linear(paint.rgb);
	if (paint.a < 0.5) {
		bool face = abs(n.z) > 0.5;
		vec2 uv = face ? at.xy : vec2(at.x + at.y, at.z * 6.0);      // tranche : copeaux tassés
		c = linear(texture(skin, uv / 0.6).rgb) * (face ? vec3(1.0) : vec3(0.75, 0.62, 0.5));
	}
	vec3 l = light * mix(0.72, 1.0, clamp(at.y / 2.0, 0.0, 1.0)) * (1.0 + 0.45 * max(n.y, 0.0) - 0.6 * max(-n.y, 0.0) - 0.25 * abs(n.x));
	if (flash.w > 0.0) {
		vec3 d = flash.xyz - world;
		l += vec3(1.0, 0.59, 0.25) * flash.w * max(dot(normalize(d), n), 0.0) / (1.0 + 3.0 * dot(d, d));
	}
	c = photo_tone(c * l);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALBEDO = coded(c);
#else
	ALBEDO = c;
#endif
	ALPHA = 1.0;
}
