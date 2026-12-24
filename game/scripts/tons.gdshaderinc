// Ton de la photo : contrasté (courbe ACES, blanc à 6), comme un appareil. Les personnages, eux, passent par la courbe « film » du
// moteur (blanc à 1,6), plus douce pour la peau : on défait donc ici celle-ci d'avance.
vec3 photo_tone(vec3 c) {
	c = mat3(vec3(1.074942, 0.136800, 0.051120), vec3(0.638244, 1.635012, 0.240894), vec3(0.086814, 0.028188, 1.507986)) * c;
	c = (c * (c + 0.0245786) - 0.000090537) / (c * (0.983729 * c + 0.4329510) + 0.238081);
	c = mat3(vec3(1.60475, -0.10208, -0.00327), vec3(-0.53108, 1.10813, -0.07276), vec3(-0.07367, -0.00605, 1.07602)) * c;
	const float W = 10.8;
	c = clamp(c / ((W * (W + 0.0245786) - 0.000090537) / (W * (0.983729 * W + 0.4329510) + 0.238081)), 0.0, 0.9999);
	const float A = 0.88;
	const float B = 0.60;
	const float X = 1.6;
	vec3 g = c * ((X * (A * X + 0.06) + 0.002) / (X * (A * X + B) + 0.06) - 0.0333333) + 0.0333333;
	vec3 a = A * (1.0 - g);
	vec3 b = B * (0.1 - g);
	vec3 k = 0.2 * (0.01 - g * 0.3);
	return (-b + sqrt(max(b * b - 4.0 * a * k, 0.0))) / (2.0 * a);
}
