shader_type canvas_item;
// Flamme de l'arme du tireur, par-dessus l'image. Son cœur la cache : ajouté à un fond clair, il en blanchirait les contours.
render_mode blend_premul_alpha, unshaded;

uniform float age : hint_range(0, 1) = 0.0;
uniform float seed = 0.0;

#include "feu.gdshaderinc"

void fragment() {
	vec3 c = fire(UV * 2.0 - 1.0, age, seed);
	COLOR = vec4(c, clamp(max(c.r, max(c.g, c.b)), 0.0, 1.0));
}
