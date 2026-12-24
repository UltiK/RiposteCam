shader_type spatial;
// Un grain par carré, face au tireur. Il dérive lentement et réapparaît de l'autre côté du volume quand il en sort.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 room;
uniform float sun = 0.0;            // force des rayons de soleil ; nulle s'il n'y en a pas
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec4 torch_at = vec4(0.0);
uniform vec3 torch_dir = vec3(0.0, 0.0, -1.0);
uniform vec4 torch_cone[2];
uniform vec4 flash[2];
varying flat vec3 glow;

#include "bruit.gdshaderinc"

void vertex() {
	vec4 r = INSTANCE_CUSTOM;
	float t = TIME;
	vec3 at = fract(r.xyz + vec3(0.012 * (r.w - 0.3), -0.006 - 0.006 * r.x, 0.010 * (r.y - 0.5)) * t);
	at = vec3((at.x - 0.5) * room.x, at.y * room.y, -0.5 - at.z * room.z);
	at += 0.05 * sin(vec3(0.7, 0.5, 0.6) * t * (0.5 + r.w) + 40.0 * r.zxy);
	float spark = 0.55 + 0.45 * sin(t * (0.8 + 2.0 * r.y) + 50.0 * r.x);      // il tourne sur lui-même
	glow = vec3(0.0);
	if (torch_at.w > 0.0) {
		vec3 l = at - torch_at.xyz;
		float d = length(l);
		for (int i = 0; i < 2; i++) {
			float rim = (1.0 - dot(l / d, torch_dir)) / (1.0 - torch_cone[i].y);
			if (rim < 1.0) {
				glow += vec3(1.0, 0.97, 0.9) * 0.16 * torch_cone[i].x * (1.0 - pow(max(rim, 1e-4), torch_cone[i].z)) / max(d, 0.8);
			}
		}
	}
	if (sun > 0.0) {      // rayons parallèles, plus ou moins ouverts selon l'endroit d'où ils viennent
		vec3 u = normalize(cross(sun_dir, vec3(0.0, 1.0, 0.0)));
		vec2 q = vec2(dot(at, u), dot(at, cross(u, sun_dir)));
		glow += vec3(1.0, 0.96, 0.86) * sun * smoothstep(0.5, 0.75, soft(q * 1.3 + 3.0));
	}
	for (int i = 0; i < 2; i++) {
		vec3 l = flash[i].xyz - at;
		glow += vec3(1.0, 0.59, 0.25) * 0.05 * flash[i].w / (0.4 + dot(l, l));
	}
	glow = min(glow * spark, vec3(1.0));
	float size = mix(0.0022, 0.0050, r.w * r.w);
	vec3 seen = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(seen + vec3(VERTEX.xy * size * step(0.004, glow.r), 0.0), 1.0);
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	ALBEDO = glow * (1.0 - smoothstep(0.2, 1.0, r));
}
