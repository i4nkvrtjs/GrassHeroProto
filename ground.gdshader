shader_type spatial;

uniform vec3 color_a : source_color = vec3(0.34, 0.55, 0.28);
uniform vec3 color_b : source_color = vec3(0.41, 0.63, 0.31);
uniform vec3 rock_color : source_color = vec3(0.50, 0.42, 0.33);
// Pendiente (1 - normal.y) donde empieza y termina el color de roca. 0.03 ~ 14 grados (límite de los árboles).
uniform float rock_start : hint_range(0.0, 1.0) = 0.03;
uniform float rock_end : hint_range(0.0, 1.0) = 0.12;

varying vec3 wpos;
varying vec3 wnormal;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float n = sin(wpos.x * 0.35) * sin(wpos.z * 0.31) + 0.5 * sin(wpos.x * 0.9 + wpos.z * 0.7);
	vec3 grass = mix(color_a, color_b, smoothstep(-0.8, 0.8, n));
	float slope = 1.0 - clamp(normalize(wnormal).y, 0.0, 1.0);
	ALBEDO = mix(grass, rock_color, smoothstep(rock_start, rock_end, slope));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
