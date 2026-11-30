package shared

// The only door to the graphics backend. Features and widgets draw through
// this; `platform` fills it with raylib; tests fill only what they need.

Measure_Text :: #type proc(text: string, font_size: i32, font_id: Font_Id = INVALID_FONT_ID) -> f32

Renderer :: struct {
	begin_frame:  proc(),
	end_frame:    proc(),
	clear:        proc(color: Color),
	measure_text: Measure_Text,
	draw_text:    proc(
		text: string,
		pos: Vec2,
		font_size: i32,
		color: Color,
		font_id: Font_Id = INVALID_FONT_ID,
	),
	fill_rect:    proc(r: Rect, color: Color),
	outline_rect: proc(r: Rect, thickness: f32, color: Color),
	draw_texture: proc(id: Texture_Id, dest: Rect, tint: Color),
	begin_clip:   proc(r: Rect),
	end_clip:     proc(),

	// ---- Optional effects (nil = unsupported; callers must fall back) ----
	// Redirects drawing into a cleared offscreen layer covering `area`. Returns
	// false when the backend cannot, in which case nothing is redirected and
	// end_layer must not be called.
	begin_layer:  proc(area: Rect) -> bool,
	end_layer:    proc(),
	// Composites the layer's `area` onto the screen through the melt effect.
	draw_melt:    proc(area: Rect, params: Melt_Params),
}

// Inputs of the melt effect for one tile drawn into the layer.
Melt_Params :: struct {
	melt:   f32, // 0 = solid … 1 = fully melted (gone)
	seed:   f32, // varies drip placement per token
	time:   f32, // seconds, for the liquid's wobble
	tile_h: f32, // tile height in pixels; drips scale with it
}
