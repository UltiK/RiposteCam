shader_type sky;
// Panorama du lieu pour le rendu avancé : le rendu simple plafonne à 1 la lumière du ciel, et les lampes sont réglées pour lui.
// Au-delà, on n'en garde qu'une part : de quoi faire briller les yeux et le métal.
uniform sampler2D panorama : filter_linear;

void sky() {
	vec3 c = texture(panorama, SKY_COORDS).rgb;
	vec3 low = min(c, vec3(1.0));
	COLOR = low + 0.04 * (c - low);
}
