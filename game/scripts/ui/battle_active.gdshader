shader_type spatial;
// Wer ist dran (It. 112): leuchtende Scheibe unter dem Trupp am Zug.
// Gefuellt statt nur umrandet - ein weisser Ring neben neun cremefarbenen war
// nicht zu unterscheiden. Dunkler Rand, damit Gold auch auf Sand steht.
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.78, 0.15, 1.0);

float band(float r, float a, float b) {
	float w = fwidth(r) * 1.2;
	return smoothstep(a - w, a + w, r) * (1.0 - smoothstep(b - w, b + w, r));
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float pulse = 0.5 + 0.5 * sin(TIME * 4.2);
	// Fuellung, zum Rand hin heller.
	float fill = (1.0 - smoothstep(0.66, 0.68, r)) * mix(0.42, 0.85, smoothstep(0.0, 0.66, r));
	float ring = band(r, 0.60, 0.72);
	// Vier umlaufende Boegen.
	float a = fract((atan(p.y, p.x) / 6.28318 + TIME * 0.10) * 4.0);
	float arcs = band(r, 0.79, 0.89 + 0.05 * pulse) * smoothstep(0.0, 0.05, a) * (1.0 - smoothstep(0.55, 0.60, a));
	float dark = max(band(r, 0.56, 0.76), band(r, 0.76, 0.96) * smoothstep(-0.02, 0.0, a) * (1.0 - smoothstep(0.60, 0.65, a)));
	float lit = max(ring, arcs);
	// Ueber 1: Belichtung 0.8 und Saettigung 0.62 des Kampfbilds machen sonst
	// Ocker daraus.
	vec3 glow = tint.rgb * 1.25;
	vec3 bright = glow + vec3(0.02 + 0.28 * pulse);
	ALBEDO = mix(mix(glow, tint.rgb * 0.10, dark), bright, lit);
	ALPHA = clamp(max(max(fill * (0.75 + 0.25 * pulse), dark * 0.60), lit), 0.0, 1.0) * tint.a;
}
