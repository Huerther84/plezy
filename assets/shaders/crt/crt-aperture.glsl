// CRT Aperture, adapted from mpv-retro-shaders (crt-aperture.glsl, generated
// by mpv-libretro from the libretro crt-aperture.slang shader).
// The upstream file carries no license text; see the upstream sources.
//
// Changes for OpenGL ES (Android):
//  - the //!PARAM blocks are plain #defines (edit the numbers below to tune),
//  - no global initializers that read uniforms/varyings (not allowed in ES),
//  - unused vertex-stage copies removed, negative values clamped before
//    sqrt/pow, scale guarded against 0.

//!HOOK MAIN
//!BIND HOOKED
//!SAVE MAIN_RGB
//!COMPONENTS 4
//!DESC sRGB to linear RGB

#ifndef linearize
// Implementation from mpv's gpu-next
vec4 linearize(vec4 color) {
	const float _const_0_1 = 0.05958483740687370300;
	const float _const_1_1 = 0.87031054496765136718;
	color.rgb = max(color.rgb, 0.0);
	color.rgb = _const_1_1 * pow(color.rgb + vec3(_const_0_1), vec3(2.4));
	return color;
}
#endif

vec4 hook() {
	return linearize(HOOKED_tex(HOOKED_pos));
}

//!HOOK MAIN
//!BIND MAIN_RGB
//!BIND HOOKED
//!WIDTH OUTPUT.w
//!HEIGHT OUTPUT.h
//!COMPONENTS 4
//!DESC CRT Aperture

// ---- Parameters (tune here) -------------------------------------------
#define BRIGHTNESS 1.5
#define GAMMA_INPUT 2.4
#define GAMMA_OUTPUT 2.4
#define GLOW_DIFFUSION 0.05
#define GLOW_HALATION 0.1
#define GLOW_HEIGHT 0.5
#define GLOW_WIDTH 0.5
#define MASK_COLORS 2.0
#define MASK_SIZE 1.0
#define MASK_STRENGTH 0.3
#define SCANLINE_OFFSET 1.0
#define SCANLINE_SHAPE 2.5
#define SCANLINE_SIZE_MAX 1.5
#define SCANLINE_SIZE_MIN 0.5
#define SHARPNESS_EDGES 3.0
#define SHARPNESS_IMAGE 1.0
// ------------------------------------------------------------------------

#ifndef delinearize
// Implementation from mpv's gpu-next
vec4 delinearize(vec4 color) {
	const float _const_0_2 = 0.05958483740687370300;
	const float _const_1_2 = 1.14901518821716308593;
	color.rgb = max(color.rgb, 0.0);
	color.rgb = pow(_const_1_2 * color.rgb, vec3(1.0/2.4)) - vec3(_const_0_2);
	return color;
}
#endif

mat3 get_color_matrix(sampler2D tex, vec2 co, vec2 dx) {
	return mat3(
		pow(max(texture(tex, co - dx).rgb, vec3(0.0)), vec3(GAMMA_INPUT)),
		pow(max(texture(tex, co).rgb, vec3(0.0)), vec3(GAMMA_INPUT)),
		pow(max(texture(tex, co + dx).rgb, vec3(0.0)), vec3(GAMMA_INPUT)));
}

vec3 blur(mat3 m, float dist, float rad) {
	vec3 x = vec3(dist - 1.0, dist, dist + 1.0) / rad;
	vec3 w = exp2(x * x * -1.0);
	return (m[0] * w.x + m[1] * w.y + m[2] * w.z) / (w.x + w.y + w.z);
}

vec3 filter_gaussian(sampler2D tex, vec2 co, vec2 tex_size) {
	vec2 dx = vec2(1.0 / tex_size.x, 0.0);
	vec2 dy = vec2(0.0, 1.0 / tex_size.y);
	vec2 pix_co = co * tex_size;
	vec2 tex_co = (floor(pix_co) + 0.5) / tex_size;
	vec2 dist = (fract(pix_co) - 0.5) * -1.0;
	mat3 line0 = get_color_matrix(tex, tex_co - dy, dx);
	mat3 line1 = get_color_matrix(tex, tex_co, dx);
	mat3 line2 = get_color_matrix(tex, tex_co + dy, dx);
	mat3 column = mat3(
		blur(line0, dist.x, GLOW_WIDTH),
		blur(line1, dist.x, GLOW_WIDTH),
		blur(line2, dist.x, GLOW_WIDTH));
	return blur(column, dist.y, GLOW_HEIGHT);
}

vec3 filter_lanczos(sampler2D tex, vec2 co, vec2 tex_size, float sharp) {
	tex_size.x *= sharp;
	vec2 dx = vec2(1.0 / tex_size.x, 0.0);
	vec2 pix_co = co * tex_size - vec2(0.5, 0.0);
	vec2 tex_co = (floor(pix_co) + vec2(0.5, 0.001)) / tex_size;
	vec2 dist = fract(pix_co);
	vec4 coef = 3.1415927 * vec4(dist.x + 1.0, dist.x, dist.x - 1.0, dist.x - 2.0);
	coef = max(abs(coef), vec4(0.00001));
	coef = 2.0 * sin(coef) * sin(coef / 2.0) / (coef * coef);
	coef /= dot(coef, vec4(1.0));
	vec4 col1 = vec4(pow(max(texture(tex, tex_co).rgb, vec3(0.0)), vec3(GAMMA_INPUT)), 1.0);
	vec4 col2 = vec4(pow(max(texture(tex, tex_co + dx).rgb, vec3(0.0)), vec3(GAMMA_INPUT)), 1.0);
	return (mat4(col1, col1, col2, col2) * coef).rgb;
}

vec3 get_scanline_weight(float x, vec3 col) {
	vec3 beam = mix(vec3(SCANLINE_SIZE_MIN), vec3(SCANLINE_SIZE_MAX),
		pow(max(col, vec3(0.0)), vec3(1.0 / SCANLINE_SHAPE)));
	vec3 x_mul = 2.0 / beam;
	vec3 x_offset = x_mul * 0.5;
	return smoothstep(vec3(0.0), vec3(1.0), 1.0 - abs(x * x_mul - x_offset)) * x_offset;
}

vec3 get_mask_weight(float x) {
	float i = mod(floor(x * target_size.x / MASK_SIZE), MASK_COLORS);
	if (i == 0.0) {
		return mix(vec3(1.0, 0.0, 1.0), vec3(1.0, 0.0, 0.0), MASK_COLORS - 2.0);
	} else if (i == 1.0) {
		return vec3(0.0, 1.0, 0.0);
	}
	return vec3(0.0, 0.0, 1.0);
}

vec4 hook() {
	vec2 src_size = MAIN_RGB_size;
	vec2 src_pt = MAIN_RGB_pt;

	float scale = max(floor(target_size.y * src_pt.y), 1.0);
	float offset = 1.0 / scale * 0.5;
	if (mod(scale, 2.0) != 0.0) offset = 0.0;

	vec2 co = (HOOKED_pos * src_size - vec2(0.0, offset * SCANLINE_OFFSET)) * src_pt;

	vec3 col_glow = filter_gaussian(MAIN_RGB_raw, co, src_size);
	vec3 col_soft = filter_lanczos(MAIN_RGB_raw, co, src_size, SHARPNESS_IMAGE);
	vec3 col_sharp = filter_lanczos(MAIN_RGB_raw, co, src_size, SHARPNESS_EDGES);
	vec3 col = sqrt(max(col_sharp * col_soft, vec3(0.0)));

	col *= get_scanline_weight(fract(co.y * src_size.y), col_soft);
	col_glow = clamp(col_glow - col, 0.0, 1.0);
	col += col_glow * col_glow * GLOW_HALATION;
	col = mix(col, col * get_mask_weight(HOOKED_pos.x) * MASK_COLORS, MASK_STRENGTH);
	col += col_glow * GLOW_DIFFUSION;
	col = pow(max(col * BRIGHTNESS, vec3(0.0)), vec3(1.0 / GAMMA_OUTPUT));

	return delinearize(vec4(col, 1.0));
}
