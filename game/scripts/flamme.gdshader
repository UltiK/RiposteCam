shader_type canvas_item;
// Flamme de l'arme du tireur, par-dessus l'image.
render_mode blend_add, unshaded;

uniform float age : hint_range(0, 1) = 0.0;
uniform float seed = 0.0;

#include "feu.gdshaderinc"

void fragment() {
	COLOR = vec4(fire(UV * 2.0 - 1.0, age, seed), 1.0);
}
