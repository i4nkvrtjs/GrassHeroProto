shader_type canvas_item;
// Pinta el mapa del terreno y lo oculta con niebla donde todavía no se exploró.
// fog_tex: máscara de lo revelado (0 = sin explorar, 1 = explorado), mismo tamaño que el mapa.

uniform sampler2D fog_tex : filter_linear;
uniform vec4 fog_color : source_color = vec4(0.04, 0.05, 0.07, 1.0);

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	float m = texture(fog_tex, UV).r;
	COLOR = mix(fog_color, base, m);
}
