shader_type spatial;
// A paper target face: scoring rings around a black center, drawn from where each point is on the board, so it needs no
// texture and no UVs.

uniform vec3 paper : source_color = vec3(0.92, 0.9, 0.82);
uniform vec3 ink : source_color = vec3(0.06, 0.06, 0.06);
// Where the center is on the board, in m from its middle, and how far apart the rings are.
uniform vec2 center = vec2(0.0, 0.25);
uniform float ring_spacing = 0.05;
uniform float ring_count = 8.0;
// Rings out to here are filled in.
uniform float black_rings = 3.0;

varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	float ring = length(local.xy - center) / ring_spacing;
	float line = 1.0 - smoothstep(0.03, 0.07, abs(fract(ring + 0.5) - 0.5));
	float inside = step(ring, ring_count + 0.5);
	float black = step(ring, black_rings);
	// White lines on the black, black lines on the paper.
	ALBEDO = mix(paper, ink, inside * mix(line, 1.0 - line, black));
	ROUGHNESS = 0.9;
}
