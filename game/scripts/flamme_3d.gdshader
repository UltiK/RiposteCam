shader_type spatial;
// Flamme d'une arme dans la scène, toujours face au tireur.
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;

uniform float age : hint_range(0, 1) = 0.0;
uniform float seed = 0.0;

#include "feu.gdshaderinc"

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	ALBEDO = fire(UV * 2.0 - 1.0, age, seed) * 1.6;
	ALPHA = 1.0;      // sans quoi le moteur la dessinerait opaque
}
