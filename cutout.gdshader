shader_type spatial;

// Material para árboles y edificios.
//  - color plano (albedo)
//  - "agujero" circular (un cono que va de la cámara al jugador) para ver al jugador cuando algo se interpone.
//    Solo actúa si cutout_radius > 0 (lo activa la cámara orbital).
//  - opacity < 1 desvanece el objeto con un patrón de puntos (lo usan los techos).

uniform vec4 albedo : source_color = vec4(1.0);
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;
uniform float cutout_softness : hint_range(0.05, 1.0) = 0.4;

global uniform vec3 cutout_camera_pos;
global uniform vec3 cutout_target_pos;
global uniform float cutout_radius;

void fragment() {
	ALBEDO = albedo.rgb;
	ROUGHNESS = roughness;
	SPECULAR = 0.0;

	float noise = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));

	if (opacity < 1.0 && opacity < noise) {
		discard;
	}

	if (cutout_radius > 0.0) {
		vec3 wpos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 ray = cutout_target_pos - cutout_camera_pos;
		float len = length(ray);
		vec3 dir = ray / max(len, 0.001);
		float t = dot(wpos - cutout_camera_pos, dir);
		if (t > 0.0 && t < len - 0.3) {
			float d = length(wpos - (cutout_camera_pos + dir * t));
			float r = cutout_radius * (t / len);
			float a = smoothstep(r * (1.0 - cutout_softness), r, d);
			if (a < noise) {
				discard;
			}
		}
	}
}
