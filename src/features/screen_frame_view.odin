package features

import "../core"
import "../shared"

// ============================================================================
// What both puzzle screens draw around their panels, from the frame alone.
// ============================================================================

// Draws the background, the header (the game's title and the run's mode
// tag) and the stats bar (round and progress, score, streak, the clock and
// the pause button, amber while paused).
draw_screen_chrome :: proc(v: ^Painter, f: ^Screen_Frame) {
	gp_draw_background(v, f)
	gp_draw_header(v, f)
	gp_draw_stats(v, f)
}

// Draws the pause veil over the panels, "PAUSED" with how to resume, and the
// pause button again on top so it stays readable and clickable.
draw_screen_pause :: proc(v: ^Painter, f: ^Screen_Frame) {
	gp_draw_pause_veil(v, f)
}

@(private = "file")
gp_draw_background :: proc(v: ^Painter, f: ^Screen_Frame) {
	full := shared.Rect{0, 0, v.size.x, v.size.y}
	v.r.fill_rect(full, GP_BG)
	if f.background != shared.INVALID_TEXTURE_ID {
		v.r.draw_texture(f.background, full, {255, 255, 255, 38})
	}
}

@(private = "file")
gp_draw_header :: proc(v: ^Painter, f: ^Screen_Frame) {
	ox := f.origin_x
	design_w := f.design.x
	gp_fill(v, {0, 0, design_w, GP_HEADER_H}, GP_BAR)
	gp_hline(v, 0, GP_HEADER_H - 1, design_w, GP_DIVIDER)

	gp_ring(v, ox + 65, 38, 16, 2, GP_AMBER)
	gp_text(v, "FORMULA ARCANA", ox + 97, 37, 19, GP_TEXT, f.fonts.display)

	buf: [64]u8
	gp_text(v, format_mode_tag(f.run, buf[:]), ox + 1392, 38, 14, GP_TEAL, f.fonts.mono, .End)
}

@(private = "file")
gp_draw_stats :: proc(v: ^Painter, f: ^Screen_Frame) {
	ox := f.origin_x
	gp_fill(v, {0, GP_HEADER_H, f.design.x, GP_STATS_BOTTOM - GP_HEADER_H}, GP_BAR)
	gp_hline(v, 0, GP_STATS_BOTTOM - 1, f.design.x, GP_DIVIDER)

	buf: [64]u8
	left, bar_w := ox + 56, f32(380)
	gp_text(v, format_round(f.run, buf[:]), left, 116, 13, GP_TEAL, f.fonts.mono)
	gp_text(v, format_progress(f.run, buf[:]), left + bar_w, 116, 13, GP_MUTED, f.fonts.mono, .End)
	gp_fill(v, {left, 132, bar_w, 5}, GP_DIVIDER)
	gp_fill(v, {left, 132, bar_w * progress_fraction(f.run), 5}, GP_GREEN)

	gp_text(v, "SCORE", ox + 652, 107, 12, GP_MUTED, f.fonts.mono)
	gp_text(v, format_score(f.run.score, buf[:]), ox + 652, 132, 21, GP_TEAL_SOFT, f.fonts.mono)
	gp_text(v, "STREAK", ox + 826, 107, 12, GP_MUTED, f.fonts.mono)
	gp_text(v, format_streak(f.run.streak, buf[:]), ox + 826, 132, 21, GP_OP_TEXT, f.fonts.mono)
	gp_text(v, "TIME", ox + 1001, 107, 12, GP_MUTED, f.fonts.mono)
	gp_text(v, format_time(f.elapsed, buf[:]), ox + 1001, 132, 21, GP_AMBER, f.fonts.mono)

	// Pause button: two bars; amber while paused.
	r := f.tree.nodes[f.pause_node].rect
	border := f.paused ? GP_AMBER : GP_AMBER_DIM
	fill := shared.Color{10, 30, 40, 255}
	#partial switch core.button_visual(f.ix, f.pause_node) {
	case .Hover, .Focused: fill = {16, 44, 56, 255}
	case .Pressed: fill = {6, 20, 28, 255}
	}
	gp_box(v, r, fill, border, 1.5)
	bar_h := r.h * 0.42
	gp_fill(v, {r.x + r.w * 0.34, r.y + (r.h - bar_h) / 2, 4, bar_h}, GP_TEXT)
	gp_fill(v, {r.x + r.w * 0.58, r.y + (r.h - bar_h) / 2, 4, bar_h}, GP_TEXT)
}

@(private = "file")
gp_draw_pause_veil :: proc(v: ^Painter, f: ^Screen_Frame) {
	v.r.fill_rect({0, GP_STATS_BOTTOM * v.scale, v.size.x, v.size.y}, GP_VEIL)
	p := gp_rect_formula(f.origin_x)
	cx, cy := p.x + p.w / 2, p.y + p.h / 2
	gp_text(v, "PAUSED", cx, cy - 8, 40, GP_TEXT, f.fonts.display, .Center)
	gp_text(v, "Click the pause button to resume", cx, cy + 30, 15, GP_MUTED, f.fonts.ui, .Center)
	// Keep the pause button itself readable and obviously clickable.
	gp_draw_stats_pause_only(v, f)
}

@(private = "file")
gp_draw_stats_pause_only :: proc(v: ^Painter, f: ^Screen_Frame) {
	r := f.tree.nodes[f.pause_node].rect
	gp_box(v, r, {16, 44, 56, 255}, GP_AMBER, 1.5)
	bar_h := r.h * 0.42
	gp_fill(v, {r.x + r.w * 0.34, r.y + (r.h - bar_h) / 2, 4, bar_h}, GP_TEXT)
	gp_fill(v, {r.x + r.w * 0.58, r.y + (r.h - bar_h) / 2, 4, bar_h}, GP_TEXT)
}
