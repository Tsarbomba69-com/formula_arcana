package features

import "../core"
import "../shared"
import "core:math"

// ============================================================================
// The painter both puzzle screens draw with: a renderer and the window's
// scale, so drawing code works in design units and the painter scales to
// real pixels. Screen-neutral; a screen that needs its own state while
// drawing embeds it (`using painter: Painter`).
// ============================================================================

Painter :: struct {
	r:         shared.Renderer,
	scale:     f32, // real px per design px
	size:      shared.Vec2, // real window pixels
	variables: ^Variable_Icons, // nil (or not loaded): variables are drawn as letters
}

// ---- Palette ----------------------------------------------------------------

GP_BG :: shared.Color{5, 12, 19, 255}
GP_BAR :: shared.Color{7, 18, 27, 245}
GP_PANEL :: shared.Color{8, 22, 32, 238}
GP_PANEL_BORDER :: shared.Color{24, 62, 72, 255}
GP_DIVIDER :: shared.Color{22, 52, 62, 255}
GP_CARD :: shared.Color{9, 30, 40, 255}
GP_CARD_BORDER :: shared.Color{22, 58, 68, 255}
GP_TEXT :: shared.Color{214, 228, 232, 255}
GP_MUTED :: shared.Color{122, 150, 158, 255}
GP_DISABLED :: shared.Color{70, 92, 98, 255}
GP_TEAL :: shared.Color{72, 214, 204, 255}
GP_TEAL_SOFT :: shared.Color{126, 226, 216, 255}
GP_TEAL_DIM :: shared.Color{34, 120, 124, 255}
GP_TEAL_FILL :: shared.Color{14, 62, 68, 255}
GP_GREEN :: shared.Color{62, 216, 140, 255}
GP_AMBER :: shared.Color{232, 152, 92, 255}
GP_AMBER_DIM :: shared.Color{190, 118, 64, 255}
GP_TILE_CONST :: shared.Color{58, 38, 30, 255}
GP_TILE_OP :: shared.Color{16, 56, 52, 255}
GP_OP_TEXT :: shared.Color{104, 226, 172, 255}
GP_VAR :: shared.Color{96, 206, 255, 255}
GP_VEIL :: shared.Color{2, 6, 10, 170}

gp_text_width :: proc(
	measure: shared.Measure_Text,
	scale: f32,
	text: string,
	size: f32,
	font: shared.Font_Id,
) -> f32 {
	if measure == nil { return f32(len(text)) * size * 0.55 } 	// layout still works without a renderer
	return measure(text, i32(size * scale), font) / scale
}

gp_scaled :: proc(v: ^Painter, r: shared.Rect) -> shared.Rect {
	k := v.scale
	return {r.x * k, r.y * k, r.w * k, r.h * k}
}

gp_draw_scrollbar :: proc(v: ^Painter, track, thumb: shared.Rect) {
	gp_fill(v, track, {5, 14, 21, 255})
	gp_box(v, thumb, GP_TEAL_DIM, GP_TEAL)
}

gp_begin_panel_clip :: proc(v: ^Painter, r: shared.Rect) {
	if v.r.begin_clip != nil { v.r.begin_clip(gp_scaled(v, r)) }
}

gp_end_panel_clip :: proc(v: ^Painter) {
	if v.r.end_clip != nil { v.r.end_clip() }
}

gp_fill :: proc(v: ^Painter, r: shared.Rect, c: shared.Color) {
	v.r.fill_rect(gp_scaled(v, r), c)
}

gp_outline :: proc(v: ^Painter, r: shared.Rect, thickness: f32, c: shared.Color) {
	v.r.outline_rect(gp_scaled(v, r), thickness * v.scale, c)
}

gp_box :: proc(v: ^Painter, r: shared.Rect, fill, border: shared.Color, thickness: f32 = 1) {
	gp_fill(v, r, fill)
	gp_outline(v, r, thickness, border)
}

gp_hline :: proc(v: ^Painter, x, y, w: f32, c: shared.Color) {
	gp_fill(v, {x, y, w, 1}, c)
}

// No circle primitive exists, so a ring is a polyline of small squares.
gp_ring :: proc(v: ^Painter, cx, cy, radius, thick: f32, c: shared.Color) {
	STEPS :: 72
	for i in 0 ..< STEPS {
		a := f32(i) / STEPS * 2 * math.PI
		gp_fill(
			v,
			{
				cx + math.cos(a) * radius - thick / 2,
				cy + math.sin(a) * radius - thick / 2,
				thick,
				thick,
			},
			c,
		)
	}
}

// Counts each variable icon in `text` at its width, not its letter's.
gp_measure :: proc(v: ^Painter, text: string, size: f32, font: shared.Font_Id) -> f32 {
	if variable_icons_in(v.variables, text) {
		return(
			math_layout(v.r.measure_text, v.scale, text, size, font, v.variables, stack_fractions = false).width \
		)
	}
	return gp_text_width(v.r.measure_text, v.scale, text, size, font)
}

// (x, y) = anchor point; y is the vertical CENTRE of the line. `align` says what x means.
// The painter's variables are drawn as their icons (fractions stay inline).
gp_text :: proc(
	v: ^Painter,
	text: string,
	x, y, size: f32,
	color: shared.Color,
	font: shared.Font_Id,
	align: core.Alignment = .Start,
) {
	if len(text) == 0 { return }
	if variable_icons_in(v.variables, text) {
		l := math_layout(
			v.r.measure_text,
			v.scale,
			text,
			size,
			font,
			v.variables,
			stack_fractions = false,
		)
		gp_draw_layout(v, &l, x, y, color, font, align)
		return
	}
	gp_text_run(v, text, x, y, size, color, font, align)
}

// gp_text for text with no variable icons in it.
gp_text_run :: proc(
	v: ^Painter,
	text: string,
	x, y, size: f32,
	color: shared.Color,
	font: shared.Font_Id,
	align: core.Alignment = .Start,
) {
	if len(text) == 0 { return }
	px := x
	switch align {
	case .Start:
	case .Center: px = x - gp_text_width(v.r.measure_text, v.scale, text, size, font) / 2
	case .End: px = x - gp_text_width(v.r.measure_text, v.scale, text, size, font)
	}
	v.r.draw_text(text, {px * v.scale, (y - size / 2) * v.scale}, i32(size * v.scale), color, font)
}

// Largest size <= `size` (never below `min_size`) at which `text` fits in `max_w`.
gp_fit :: proc(
	v: ^Painter,
	text: string,
	size, max_w, min_size: f32,
	font: shared.Font_Id,
) -> f32 {
	fs := size
	for fs > min_size && gp_measure(v, text, fs, font) > max_w { fs -= 1 }
	return fs
}

gp_panel :: proc(v: ^Painter, r: shared.Rect) {
	gp_box(v, r, GP_PANEL, GP_PANEL_BORDER)
}
