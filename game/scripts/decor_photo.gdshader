shader_type spatial;
// Photo d'un lieu réel vue depuis l'endroit où elle a été prise, avec le relief de la scène : les personnages passent derrière
// les piliers, y font de l'ombre, et la lampe torche éclaire les matières. Tout est calculé ici, sans les lumières du moteur.
render_mode unshaded, cull_disabled, depth_draw_always, fog_disabled;

const int PEOPLE = 6;
const int PARTS = 13;
const int LAMPS = 3;
uniform vec4 span;                  // étendue de la photo en degrés : cap et hauteur du coin haut gauche, largeur, hauteur
uniform sampler2D photo : filter_linear_mipmap_anisotropic, repeat_disable;       // matière, codée en sRGB sur 0..4
uniform sampler2D light_map : filter_linear, repeat_disable;       // rouge : lumière du lieu ; vert : clarté de la matière ; bleu : vitres du club
uniform sampler2D relief : filter_linear, repeat_disable;          // distance à l'œil, en mètres
uniform sampler2D normals : filter_linear, repeat_disable;
uniform sampler2D near_photo : filter_linear_mipmap_anisotropic, repeat_disable;     // milieu de la photo, plus fin
uniform vec4 near_span = vec4(0.0);     // son étendue ; largeur nulle s'il n'y en a pas
uniform sampler2D block_photo : filter_linear_mipmap_anisotropic, repeat_disable;    // stand de tir : le bloc et sa cible
uniform vec4 block_span = vec4(0.0);
uniform float block_foot = 0.4;         // sol visible sous son socle, en degrés
uniform vec3 eye;
uniform vec3 tint;                  // couleur de la lumière du lieu
uniform float expo;
uniform float ambient;              // lumière diffuse, dans la même unité que la puissance des lampes
uniform vec4 lamp[LAMPS];           // position, taille
uniform float power[LAMPS];
uniform vec2 sunny;                 // lumière du sol à l'ombre, au soleil : une zone déjà à l'ombre n'en reçoit pas d'autre
uniform int people;
uniform vec4 ball[PEOPLE];          // sphère qui contient chaque personnage
uniform vec4 part_a[78];            // membres : segment et rayon
uniform vec4 part_b[78];
uniform vec4 torch_at;              // position, 1 si allumée
uniform vec3 torch_dir;
uniform vec4 torch_cone[2];         // faisceau, halo : énergie, cosinus du demi-angle, adoucissement du bord, décroissance
uniform vec3 torch_color;
uniform vec4 flash[2];              // éclairs de tir : position, énergie
uniform vec4 club[2];               // lueurs de la boîte de nuit : position, énergie
uniform vec3 club_color[2];
uniform float beat;                 // éclairage derrière ses vitres

varying vec2 screen;

void vertex() {
	screen = VERTEX.xy * 2.0;
	POSITION = vec4(screen, 0.0, 1.0);
}

vec3 linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

vec3 coded(vec3 c) {
	return mix(1.055 * pow(max(c, vec3(1e-6)), vec3(1.0 / 2.4)) - 0.055, c * 12.92, lessThan(c, vec3(0.0031308)));
}

vec2 angles(vec3 d) {
	return degrees(vec2(atan(d.x, -d.z), atan(d.y, length(d.xz))));
}

vec2 place(vec3 d) {
	vec2 a = angles(d);
	return vec2(a.x - span.x, span.y - a.y) / span.zw;
}

// Remplace la photo par une image plus fine là où il y en a une, en fondu sur ses bords. foot : largeur du fondu en bas ;
// a : cap et hauteur du pixel ; en degrés.
vec3 finer(vec3 c, sampler2D map, vec4 s, float foot, vec2 a, vec2 dx, vec2 dy) {
	vec2 at = vec2(a.x - s.x, s.y - a.y);
	vec2 rim = min(at, vec2(s.z - at.x, (s.w - at.y) * 0.4 / foot));
	float u = smoothstep(0.0, 0.4, min(rim.x, rim.y));
	if (u <= 0.0) {
		return c;
	}
	return mix(c, linear(textureGrad(map, at / s.zw, 0.66 * dx / s.zw, 0.66 * dy / s.zw).rgb) * 4.0, u);
}

// Part de lumière arrêtée par un membre : bord d'autant plus flou que la lampe est large et le membre loin du point éclairé.
float blocked(vec3 p, vec3 l, float far, float size, vec4 a, vec3 b) {
	vec3 ba = b - a.xyz;
	vec3 pa = p - a.xyz;
	float bl = dot(ba, l);
	float h = clamp((dot(ba, pa) - bl * dot(l, pa)) / max(dot(ba, ba) - bl * bl, 1e-5), 0.0, 1.0);
	float t = dot(a.xyz + ba * h - p, l);
	if (t <= 0.0 || t >= far) {
		return 0.0;
	}
	float blur = max(size * t / far, 0.003);
	return (1.0 - smoothstep(-blur, blur, length(pa + l * t - ba * h) - a.w)) * min(a.w / blur, 1.0);
}

// Part de lumière qui arrive de « at » jusqu'au point p.
float reaches(vec3 p, vec3 at, float size) {
	vec3 l = at - p;
	float far = length(l);
	l /= far;
	float open = 1.0;
	for (int i = 0; i < people; i++) {
		float t = clamp(dot(ball[i].xyz - p, l), 0.0, far);
		if (distance(p + l * t, ball[i].xyz) < ball[i].w + size * t / far) {
			for (int k = i * PARTS; k < (i + 1) * PARTS; k++) {
				open *= 1.0 - blocked(p, l, far, size, part_a[k], part_b[k].xyz);
			}
		}
	}
	return open;
}

// Lumière diffuse cachée par les corps proches : assoit les pieds au sol.
float openness(vec3 p, vec3 n) {
	float open = 1.0;
	for (int i = 0; i < people; i++) {
		if (distance(p, ball[i].xyz) < ball[i].w + 1.2) {
			for (int k = i * PARTS; k < (i + 1) * PARTS; k++) {
				vec3 a = part_a[k].xyz;
				vec3 ba = part_b[k].xyz - a;
				vec3 d = a + ba * clamp(dot(p - a, ba) / dot(ba, ba), 0.0, 1.0) - p;
				float s = part_a[k].w * 1.25 / max(length(d), part_a[k].w);
				open *= 1.0 - 0.9 * max(dot(normalize(d), n), 0.0) * s * s;
			}
		}
	}
	return open;
}

// Ombre du décor sur lui-même dans la torche : on remonte vers elle en regardant si le relief passe devant.
float clear_way(vec3 p, vec3 at) {
	float open = 1.0;
	for (int i = 1; i < 14; i++) {
		vec3 q = mix(p, at, float(i) / 14.0) - eye;
		open = min(open, smoothstep(-0.35, -0.15, textureLod(relief, place(q), 0.0).r - length(q)));
	}
	return open;
}

// Derrière les vitres dépolies : deux couleurs qui se déplacent. Le couloir de l'entrée, lui, garde la première.
vec3 dance(vec3 p) {
	float s = sin(p.x * 1.3 + TIME * 0.8) * sin(p.x * 0.5 - p.y * 1.4 + TIME * 0.5);
	return beat * mix(club_color[1], club_color[0], p.z < -23.0 ? 1.0 : 0.5 + 0.5 * s);
}

void fragment() {
	vec3 v = vec3(screen.x / PROJECTION_MATRIX[0][0], screen.y / PROJECTION_MATRIX[1][1], -1.0);
	vec3 dir = normalize(mat3(INV_VIEW_MATRIX) * v);
	vec2 uv = place(dir);
	float dist = textureLod(relief, uv, 0.0).r;
	vec3 p = eye + dir * dist;
	vec3 n = normalize(textureLod(normals, uv, 0.0).rgb * 2.0 - 1.0);
	vec3 light = textureLod(light_map, uv, 0.0).rgb;
	vec3 matter = linear(texture(photo, uv, -0.6).rgb) * 4.0;
	if (near_span.z > 0.0) {
		vec2 a = angles(dir);
		vec2 dx = dFdx(a);
		vec2 dy = dFdy(a);
		matter = finer(matter, near_photo, near_span, 0.4, a, dx, dy);
		matter = finer(matter, block_photo, block_span, block_foot, a, dx, dy);
	}

	float direct = smoothstep(sunny.x, sunny.y, light.r);
	float all = ambient;
	float left = ambient * openness(p, n);
	for (int i = 0; i < LAMPS; i++) {
		vec3 l = lamp[i].xyz - p;
		float e = direct * power[i] * max(dot(n, normalize(l)), 0.0) / dot(l, l);
		all += e;
		if (e > 0.02 * ambient) {
			e *= reaches(p, lamp[i].xyz, lamp[i].w);
		}
		left += e;
	}
	vec3 c = matter * tint * light.r * expo * left / all;

	vec3 more = vec3(0.0);
	if (beat > 0.0) {
		c = mix(c, dot(matter, vec3(0.3333)) * light.r * expo * dance(p), light.b);
		for (int i = 0; i < 2; i++) {
			vec3 l = club[i].xyz - p;
			float e = club[i].w * max(dot(n, normalize(l)), 0.0) / (0.6 + dot(l, l));
			if (e > 0.01) {
				more += club_color[i] * e * reaches(p, club[i].xyz, 0.4);
			}
		}
	}
	if (torch_at.w > 0.0) {
		vec3 l = torch_at.xyz - p;
		float d = length(l);
		float turned = dot(-l / d, torch_dir);
		float e = 0.0;
		for (int i = 0; i < 2; i++) {
			float rim = (1.0 - turned) / (1.0 - torch_cone[i].y);
			if (rim < 1.0) {
				e += torch_cone[i].x * (1.0 - pow(max(rim, 1e-4), torch_cone[i].z)) * pow(d, -torch_cone[i].w);
			}
		}
		e *= max(dot(n, l / d), 0.0);
		if (e > 0.002) {
			more += torch_color * e * reaches(p, torch_at.xyz, 0.02) * clear_way(p, torch_at.xyz);
		}
	}
	for (int i = 0; i < 2; i++) {
		if (flash[i].w > 0.0) {
			vec3 l = flash[i].xyz - p;
			more += vec3(1.0, 0.59, 0.25) * flash[i].w * max(dot(n, normalize(l)), 0.0) / (1.0 + dot(l, l));
		}
	}
	ALBEDO = coded(c + matter * light.g * more);
	vec4 q = PROJECTION_MATRIX * vec4(v * dist / length(v), 1.0);
	DEPTH = 0.5 * q.z / q.w + 0.5;
}
