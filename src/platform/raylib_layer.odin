package platform

import "../shared"
import "core:log"
import rl "vendor:raylib"
import rlgl "vendor:raylib/rlgl"

// Offscreen layer + melt effect behind shared.Renderer.begin_layer / end_layer /
// draw_melt. One screen-sized render texture is reused for every layer: each
// begin_layer clears only its area. Everything loads lazily on first use, and any
// failure (no shader support, compile error) makes begin_layer return false for
// the rest of the run, so the game falls back to its rect melt.

// Fragment shader: each pixel takes its colour from further up its column, by a
// noisy per-column amount that grows with `melt` (drips of different lengths),
// smeared along that fall path (stretched drips), thresholded into soft liquid
// edges, with a highlight on top edges, evaporating as the melt completes.
// The layer holds premultiplied colour; the output is premultiplied too.
@(private = "file")
MELT_FRAGMENT_SHADER :: `#version 330
in vec2 fragTexCoord;
in vec4 fragColor;
uniform sampler2D texture0;
uniform vec2 screen;   // layer size in pixels
uniform vec4 area;     // x, y, w, h in layer pixels, top-left origin
uniform float melt;    // 0 solid ... 1 gone
uniform float seed;
uniform float time;
uniform float tileH;
out vec4 finalColor;

float hash(float n) { return fract(sin(n * 12.9898 + seed * 78.233) * 43758.5453); }

float noise(float x) {
    float i = floor(x);
    float f = fract(x);
    return mix(hash(i), hash(i + 1.0), f * f * (3.0 - 2.0 * f));
}

vec4 layerAt(vec2 p) {
    p = clamp(p, area.xy, area.xy + area.zw - 1.0);
    return texture(texture0, vec2(p.x / screen.x, 1.0 - p.y / screen.y));
}

// The melted image at p: the most opaque sample along the column's fall path.
vec4 smeared(vec2 p, float fall, float wobble) {
    vec4 acc = vec4(0.0);
    for (int k = 0; k <= 8; k++) {
        float t = mix(0.35, 1.0, float(k) / 8.0);
        vec4 c = layerAt(vec2(p.x + wobble, p.y - fall * t));
        if (c.a > acc.a) acc = c;
    }
    return acc;
}

void main() {
    vec2 p = vec2(fragTexCoord.x * screen.x, (1.0 - fragTexCoord.y) * screen.y);
    float m = clamp(melt, 0.0, 1.0);
    float u = (p.x - area.x) / area.z;

    float n = 0.6 * noise(u * 7.0) + 0.4 * noise(u * 19.0 + 3.0);
    float fall = m * (0.25 + n * n) * tileH * 1.1;
    float wobble = sin(p.y * 0.12 + time * 6.0 + seed * 6.2831) * 1.5 * m;

    vec4 acc = smeared(p, fall, wobble);
    float goo = smoothstep(0.18, 0.5, acc.a);
    float a = mix(acc.a, goo, min(1.0, m * 4.0));
    vec3 col = acc.a > 0.001 ? acc.rgb / acc.a : vec3(0.0);

    // A thin highlight where the liquid has empty space just above it.
    float above = smeared(p - vec2(0.0, 2.0), fall, wobble).a;
    float shine = clamp(acc.a - above, 0.0, 1.0) * min(1.0, m * 3.0);
    col = mix(col, vec3(1.0), 0.45 * shine);

    a *= 1.0 - smoothstep(0.7, 1.0, m);
    finalColor = vec4(col * a, a);
}
`

@(private = "file")
Layer_Effects :: struct {
	tried, ok:  bool, // lazy init attempted / succeeded
	target:     rl.RenderTexture2D,
	shader:     rl.Shader,
	loc_screen: i32,
	loc_area:   i32,
	loc_melt:   i32,
	loc_seed:   i32,
	loc_time:   i32,
	loc_tile_h: i32,
}

@(private = "file")
g_layer: Layer_Effects

@(private = "file")
layer_effects_ready :: proc() -> bool {
	if !g_layer.tried {
		g_layer.tried = true
		g_layer.ok = layer_effects_load()
		if !g_layer.ok { log.warn("Melt shader unavailable; using the rect melt fallback") }
	}
	if !g_layer.ok { return false }

	// Keep the layer the size of the screen so layer and screen coordinates match.
	w, h := rl.GetScreenWidth(), rl.GetScreenHeight()
	if g_layer.target.texture.width != w || g_layer.target.texture.height != h {
		if rl.IsRenderTextureValid(g_layer.target) { rl.UnloadRenderTexture(g_layer.target) }
		g_layer.target = rl.LoadRenderTexture(w, h)
		if !rl.IsRenderTextureValid(g_layer.target) {
			g_layer.ok = false
			log.warn("Layer render texture unavailable; using the rect melt fallback")
			return false
		}
	}
	return true
}

@(private = "file")
layer_effects_load :: proc() -> bool {
	shader := rl.LoadShaderFromMemory(nil, MELT_FRAGMENT_SHADER)
	// A failed compile hands back raylib's default shader rather than an error.
	if !rl.IsShaderValid(shader) || shader.id == rlgl.GetShaderIdDefault() { return false }
	g_layer.shader = shader
	g_layer.loc_screen = i32(rl.GetShaderLocation(shader, "screen"))
	g_layer.loc_area = i32(rl.GetShaderLocation(shader, "area"))
	g_layer.loc_melt = i32(rl.GetShaderLocation(shader, "melt"))
	g_layer.loc_seed = i32(rl.GetShaderLocation(shader, "seed"))
	g_layer.loc_time = i32(rl.GetShaderLocation(shader, "time"))
	g_layer.loc_tile_h = i32(rl.GetShaderLocation(shader, "tileH"))
	if g_layer.loc_area < 0 || g_layer.loc_melt < 0 || g_layer.loc_screen < 0 {
		rl.UnloadShader(shader)
		return false
	}
	return true
}

// Re-applies the renderer's current clip (or none) after a scissor change.
@(private = "file")
restore_clip :: proc() {
	if g_clip_depth > 0 {
		c := g_clip_stack[g_clip_depth - 1]
		rl.BeginScissorMode(i32(c.x), i32(c.y), i32(c.w), i32(c.h))
	} else {
		rl.EndScissorMode()
	}
}

@(private)
raylib_begin_layer :: proc(area: shared.Rect) -> bool {
	if !layer_effects_ready() { return false }
	rl.BeginTextureMode(g_layer.target)
	rl.BeginScissorMode(i32(area.x), i32(area.y), i32(area.w + 1), i32(area.h + 1))
	rl.ClearBackground(rl.BLANK)
	restore_clip()
	// Store premultiplied colour with correct alpha: rgb = src·a + dst·(1−a),
	// alpha = a + dst·(1−a). Plain alpha blending would square the alpha.
	rlgl.SetBlendFactorsSeparate(
		rlgl.SRC_ALPHA,
		rlgl.ONE_MINUS_SRC_ALPHA,
		rlgl.ONE,
		rlgl.ONE_MINUS_SRC_ALPHA,
		rlgl.FUNC_ADD,
		rlgl.FUNC_ADD,
	)
	rl.BeginBlendMode(.CUSTOM_SEPARATE)
	return true
}

@(private)
raylib_end_layer :: proc() {
	rl.EndBlendMode()
	rl.EndTextureMode()
	restore_clip()
}

@(private)
raylib_draw_melt :: proc(area: shared.Rect, params: shared.Melt_Params) {
	if !g_layer.ok { return }
	s := g_layer.shader
	screen := [2]f32{f32(g_layer.target.texture.width), f32(g_layer.target.texture.height)}
	rect := [4]f32{area.x, area.y, area.w, area.h}
	p := params
	rl.SetShaderValue(s, g_layer.loc_screen, &screen, .VEC2)
	rl.SetShaderValue(s, g_layer.loc_area, &rect, .VEC4)
	rl.SetShaderValue(s, g_layer.loc_melt, &p.melt, .FLOAT)
	if g_layer.loc_seed >= 0 { rl.SetShaderValue(s, g_layer.loc_seed, &p.seed, .FLOAT) }
	if g_layer.loc_time >= 0 { rl.SetShaderValue(s, g_layer.loc_time, &p.time, .FLOAT) }
	if g_layer.loc_tile_h >= 0 { rl.SetShaderValue(s, g_layer.loc_tile_h, &p.tile_h, .FLOAT) }

	// Render textures are stored bottom-up: a negative source height flips them,
	// and the source y is measured from the bottom edge.
	source := rl.Rectangle{area.x, screen.y - area.y - area.h, area.w, -area.h}
	dest := rl.Rectangle{area.x, area.y, area.w, area.h}
	rl.BeginShaderMode(s)
	rl.BeginBlendMode(.ALPHA_PREMULTIPLY)
	rl.DrawTexturePro(g_layer.target.texture, source, dest, {0, 0}, 0, rl.WHITE)
	rl.EndBlendMode()
	rl.EndShaderMode()
}

// Frees the layer's GPU resources; call before closing the window.
destroy_layer_effects :: proc() {
	if rl.IsRenderTextureValid(g_layer.target) { rl.UnloadRenderTexture(g_layer.target) }
	if g_layer.ok { rl.UnloadShader(g_layer.shader) }
	g_layer = {}
}
