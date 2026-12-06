package features

import "../algebra"
import "../core"
import "../logic"
import "../shared"
import "core:fmt"

// ============================================================================
// Painter for the LOGIC screen. Same frame and primitives as the
// Transformation screen (gameplay_view.odin); formulas use the UI font, which
// has every logic glyph.
// ============================================================================

// Draws the screen. Text it draws, among the rest:
//   the run (as the Transformation screen's stats bar), title, brief, "LOGIC"
//     and the category's objective
//   "CURRENT FORMULA", "STEP 01" (two digits), "PAR 3", each tile's text in
//     order, and the scope: LOGIC_SCOPE_WHOLE, or "SCOPE: " + the selected
//     part as format_formula prints it ("SCOPE: p ∧ q")
//   the goal (puzzle.goal), and the preview of the selected move's result
//   "VALID TRANSFORMATIONS" and, per card, the move's name and law
//     (logic.describe_move: "De Morgan's law", "¬(a ∧ b) ≡ ¬a ∨ ¬b")
//   "TRANSFORMATION HISTORY", each entry's title and note
//   "APPLY TRANSFORM", "UNDO LAST", "RESTART", LOGIC_HINT_LABEL
//   LOGIC_SOLVED_TEXT once solved
// Draws nothing when the tree is empty.
draw_logic_gameplay :: proc(s: ^Logic_Gameplay_State, ctx: Context) {
	if s.tree.count == 0 { return }
	v := Gp_View {
		r     = ctx.renderer,
		scale = ctx.viewport.scale,
		size  = ctx.viewport.size,
	}
	frame := Gp_Frame {
		origin_x     = s.origin_x,
		design       = s.design,
		run          = s.run,
		fonts        = s.fonts,
		background   = s.background,
		elapsed      = s.elapsed,
		paused       = s.paused,
		pause_rect   = s.tree.nodes[s.pause_node].rect,
		pause_visual = core.button_visual(s.ix, s.pause_node),
	}
	gp_draw_background(&v, frame)
	gp_draw_header(&v, frame)
	gp_draw_stats(&v, frame)
	lg_draw_title(&v, s)
	lg_draw_moves_panel(&v, s)
	lg_draw_formula_panel(&v, s)
	lg_draw_goal_panel(&v, s)
	lg_draw_history_panel(&v, s)
	if s.paused { gp_draw_pause_veil(&v, frame) }
}

LG_HINT_ROOT :: "Click a symbol to select the part it belongs to."
LG_HINT_PART :: "Click the selection again to return to the whole formula."
LG_HINT_SOLVED :: "The formula reads as the goal."

@(private = "file")
lg_solved :: proc(s: ^Logic_Gameplay_State) -> bool {
	return s.workspace.entry_count > 0 && logic_workspace_solved(&s.workspace)
}

@(private = "file")
lg_whole_selected :: proc(s: ^Logic_Gameplay_State) -> bool {
	return(
		s.workspace.entry_count == 0 ||
		s.workspace.selection == logic_workspace_current(&s.workspace).root \
	)
}

@(private = "file")
lg_draw_title :: proc(v: ^Gp_View, s: ^Logic_Gameplay_State) {
	ox := s.origin_x
	title_size := gp_fit(v, s.puzzle.title, 26, 640, 16, s.fonts.display)
	gp_text(v, s.puzzle.title, ox + 32, 210, title_size, GP_TEXT, s.fonts.display)
	home := CATEGORIES[s.puzzle.category].name
	gp_text(v, home, ox + 32, 237, 12, GP_TEAL, s.fonts.mono)
	brief_x := ox + 32 + gp_measure(v, home, 12, s.fonts.mono) + 12
	gp_text(v, s.puzzle.brief, brief_x, 237, 14, GP_MUTED, s.fonts.ui)
}

// ---- Left: valid transformations -----------------------------------------------

@(private = "file")
lg_draw_moves_panel :: proc(v: ^Gp_View, s: ^Logic_Gameplay_State) {
	w := &s.workspace
	p := gp_rect_moves(s.origin_x)
	gp_panel(v, p)

	x := p.x + 22
	gp_text(v, "VALID TRANSFORMATIONS", x, p.y + 33, 17, GP_TEXT, s.fonts.display)
	buf: [64]u8
	subtitle: string
	if lg_solved(s) {
		subtitle = "Proof complete · nothing to apply"
	} else {
		subtitle = fmt.bprintf(
			buf[:],
			"%d valid move%s · %s",
			w.moves.count,
			w.moves.count == 1 ? "" : "s",
			lg_whole_selected(s) ? "whole formula" : "selected part",
		)
	}
	gp_text(v, subtitle, x, p.y + 61, 14, GP_MUTED, s.fonts.ui)
	gp_hline(v, x, p.y + 83, p.w - 44, GP_DIVIDER)

	if w.entry_count > 0 {
		current := logic_workspace_current(w)
		gp_begin_panel_clip(v, gp_moves_view_rect(s.origin_x))
		for index in 0 ..< s.move_node_count {
			lg_draw_move_card(v, s, current, index)
		}
		gp_end_panel_clip(v)
		if scroll_max := lg_moves_scroll_max(s); scroll_max > 0 {
			view := gp_moves_view_rect(s.origin_x)
			track := shared.Rect{view.x + view.w - GP_SCROLLBAR_W, view.y, GP_SCROLLBAR_W, view.h}
			thumb := gp_scrollbar_thumb(
				track,
				view.h,
				gp_moves_content_height(s.move_node_count),
				s.moves_scroll_y,
				scroll_max,
			)
			gp_draw_scrollbar(v, track, thumb)
		}
	}

	footnote_size := gp_fit(v, GP_FOOTNOTE, 13, p.w - 44, 10, s.fonts.ui)
	gp_text(v, GP_FOOTNOTE, x, p.y + p.h - 39, footnote_size, GP_MUTED, s.fonts.ui)
}

@(private = "file")
lg_draw_move_card :: proc(
	v: ^Gp_View,
	s: ^Logic_Gameplay_State,
	current: logic.Formula,
	index: int,
) {
	node := s.move_nodes[index]
	r := s.tree.nodes[node].rect
	selected := index == s.workspace.selected_move
	vis := core.button_visual(s.ix, node)

	box := r
	if selected {
		box.x -= 8 // the selected card pops out of the column
		box.w += 16
	}
	fill, border := GP_CARD, GP_CARD_BORDER
	thickness := f32(1)
	if selected {
		fill, border, thickness = GP_TEAL_FILL, GP_TEAL, 1.5
	} else if vis == .Hover || vis == .Pressed {
		border = GP_TEAL_DIM
	}
	gp_box(v, box, fill, border, thickness)

	view := logic.describe_move(current, s.workspace.moves.items[index])
	compact := r.h < 110
	x := r.x + 16
	text_w := r.w - 32
	tag_y := r.y + (compact ? 16 : 20)
	name_y := r.y + (compact ? 44 : 52)
	law_y := r.y + (compact ? 72 : 86)

	buf: [16]u8
	gp_text(v, format_index(index + 1, buf[:]), x, tag_y, 12, GP_MUTED, s.fonts.mono)
	if selected {
		gp_text(v, "SELECTED", r.x + r.w - 16, tag_y, 12, GP_TEAL, s.fonts.mono, .End)
	}
	gp_text(
		v,
		view.name,
		x,
		name_y,
		gp_fit(v, view.name, 17, text_w, 12, s.fonts.ui),
		GP_TEXT,
		s.fonts.ui,
	)
	gp_text(
		v,
		view.law,
		x,
		law_y,
		gp_fit(v, view.law, 15, text_w, 10, s.fonts.ui),
		GP_AMBER,
		s.fonts.ui,
	)
}

// ---- Center: current formula, preview, apply -----------------------------------

@(private = "file")
lg_draw_formula_panel :: proc(v: ^Gp_View, s: ^Logic_Gameplay_State) {
	w := &s.workspace
	p := gp_rect_formula(s.origin_x)
	gp_panel(v, p)
	x := p.x + 24
	solved := lg_solved(s)

	gp_text(v, "CURRENT FORMULA", x, p.y + 30, 13, GP_TEAL, s.fonts.mono)
	par_buf, step_buf: [32]u8
	par := fmt.bprintf(par_buf[:], "PAR %d", s.puzzle.par)
	right := p.x + p.w - 24
	gp_text(v, par, right, p.y + 30, 13, GP_AMBER, s.fonts.mono, .End)
	step_right := right - gp_measure(v, par, 13, s.fonts.mono) - 18
	gp_text(
		v,
		format_step(logic_workspace_step(w), step_buf[:]),
		step_right,
		p.y + 30,
		13,
		GP_MUTED,
		s.fonts.mono,
		.End,
	)
	hint := solved ? LG_HINT_SOLVED : (lg_whole_selected(s) ? LG_HINT_ROOT : LG_HINT_PART)
	gp_text(v, hint, x, p.y + 56, 15, GP_TEXT, s.fonts.ui)

	box := gp_rect_formula_box(s.origin_x)
	gp_box(v, box, {5, 16, 24, 255}, solved ? GP_GREEN : GP_TEAL, 1.5)
	if s.animation.kind != .None {
		lg_draw_animation(v, s, box)
	} else {
		lg_draw_tiles(v, s)
	}

	// Legend and scope
	ly := p.y + 231
	gp_text(v, "p", p.x + 38, ly, 18, GP_VAR, s.fonts.ui, .Center)
	gp_text(v, "Letter", p.x + 56, ly, 14, GP_MUTED, s.fonts.ui)
	gp_box(v, {p.x + 130, ly - 12, 24, 24}, GP_TILE_OP, GP_TILE_OP)
	gp_text(v, "∧", p.x + 142, ly, 15, GP_OP_TEXT, s.fonts.ui, .Center)
	gp_text(v, "Connective", p.x + 162, ly, 14, GP_MUTED, s.fonts.ui)
	gp_box(v, {p.x + 270, ly - 12, 24, 24}, GP_TILE_CONST, GP_TILE_CONST)
	gp_text(v, "⊤", p.x + 282, ly, 15, GP_AMBER, s.fonts.ui, .Center)
	gp_text(v, "Constant", p.x + 302, ly, 14, GP_MUTED, s.fonts.ui)
	scope := LOGIC_SCOPE_WHOLE
	scope_buf: [logic.LABEL_CAP * 2 + 16]u8
	if !lg_whole_selected(s) {
		part := logic_workspace_current(w)
		part.root = w.selection
		part_buf: [logic.LABEL_CAP * 2]u8
		scope = fmt.bprintf(scope_buf[:], "SCOPE: %s", logic.format_formula(part, part_buf[:]))
	}
	scope_size := gp_fit(v, scope, 12, 260, 9, s.fonts.ui)
	gp_text(v, scope, p.x + p.w - 24, ly, scope_size, GP_TEAL, s.fonts.ui, .End)
	gp_hline(v, x, p.y + 261, p.w - 48, GP_DIVIDER)

	lg_draw_preview(v, s, p, solved)
}

@(private = "file")
lg_draw_tiles :: proc(v: ^Gp_View, s: ^Logic_Gameplay_State) {
	for i in 0 ..< s.tile_node_count {
		node := s.tile_nodes[i]
		r := s.tree.nodes[node].rect
		vis := core.button_visual(s.ix, node)
		lit := logic_gameplay_tile_selected(s, i)
		lg_draw_tile(v, s, s.tiles.items[i], r, 1, lit)
		if lit {
			gp_outline(v, r, 1.5, GP_TEAL)
		} else if vis == .Hover || vis == .Pressed {
			gp_outline(v, r, 1, GP_TEAL_DIM)
		}
	}
}

// Tile glyphs scale with the tile width, which shrinks as formulas grow.
@(private = "file")
lg_tile_font_size :: proc(tile_w: f32) -> f32 {
	return clamp(tile_w * 0.75, 14, 34)
}

// Glyph colour and tile fill per kind. Letters and brackets have no tile.
@(private = "file")
lg_tile_colors :: proc(kind: logic.Tile_Kind) -> (glyph, fill: shared.Color, has_fill: bool) {
	switch kind {
	case .Letter: return GP_VAR, {}, false
	case .Constant: return GP_AMBER, GP_TILE_CONST, true
	case .Negation, .Connective: return GP_OP_TEXT, GP_TILE_OP, true
	case .Open, .Close: return GP_TEAL_SOFT, {}, false
	}
	return GP_TEXT, {}, false
}

// One tile in `r` at `alpha` (0 … 1); `glyph_scale` shrinks the glyph (melts).
@(private = "file")
lg_draw_tile :: proc(
	v: ^Gp_View,
	s: ^Logic_Gameplay_State,
	tile: logic.Tile,
	r: shared.Rect,
	alpha: f32,
	lit := false,
	glyph_scale: f32 = 1,
	draw_fill := true,
) {
	glyph, fill, has_fill := lg_tile_colors(tile.kind)
	if lit {
		gp_fill(v, r, gp_with_alpha(GP_TEAL_FILL, alpha))
	} else if has_fill && draw_fill {
		gp_fill(v, r, gp_with_alpha(fill, alpha))
	}
	cx, cy := r.x + r.w / 2, r.y + r.h / 2
	if tile.kind == .Letter && draw_fill {
		underline := r.w * 0.55
		gp_fill(
			v,
			{cx - underline / 2, r.y + r.h - 8, underline, 1.5},
			gp_with_alpha(GP_VAR, alpha),
		)
	}
	size := lg_tile_font_size(r.w) * glyph_scale
	gp_text(v, tile.text, cx, cy, size, gp_with_alpha(glyph, alpha), s.fonts.ui, .Center)
}

// ---- Animation ---------------------------------------------------------------

// The move, undo or restart playing in the formula box: every tile where
// logic_animation_frame puts it. Forward, tiles that come and go fade, under
// the rule's name; rewinding, they melt, under « REWINDING.
@(private = "file")
lg_draw_animation :: proc(v: ^Gp_View, s: ^Logic_Gameplay_State, box: shared.Rect) {
	a := s.animation
	time := logic_animation_time(a)
	rewinding := a.playback == .Rewind
	frame_box := box
	if rewinding { frame_box.x += gp_rewind_jitter_at(time, a.duration) }

	frame := logic_animation_frame(a, frame_box)
	card_presence: f32 = 0
	for item in frame.items[:frame.count] {
		if item.card {
			card_presence = max(card_presence, item.presence)
			continue
		}
		switch {
		case item.presence <= 0:
		case item.presence >= 1: lg_draw_tile(v, s, item.tile, item.rect, 1)
		case rewinding: lg_draw_melting_tile(v, s, item, time)
		case: lg_draw_tile(v, s, item.tile, item.rect, item.presence)
		}
	}
	// Distribution: the term the factor landed on, then the factor card on
	// its dark plate, as on the Transformation screen.
	if frame.has_highlight { gp_outline(v, frame.highlight, 2.5, GP_TEAL) }
	if card_presence > 0 {
		gp_fill(v, frame.card, gp_with_alpha({5, 16, 24, 255}, card_presence))
		for item in frame.items[:frame.count] {
			if item.card && item.presence > 0 {
				lg_draw_tile(v, s, item.tile, item.rect, item.presence)
			}
		}
		gp_outline(v, frame.card, 1.5, gp_with_alpha(GP_TEAL, card_presence))
	}

	if rewinding {
		gp_draw_rewind_overlay_at(v, box, time, a.duration, a.caption, s.fonts.mono)
		return
	}
	buf: [algebra.LABEL_CAP]u8
	banner: string
	switch frame.banner {
	case .Caption: banner = gp_ascii_upper(a.caption, buf[:])
	case .Passing_Factor:
		banner = fmt.bprintf(buf[:], "PASSING FACTOR · %02d / %02d", frame.stage, frame.stages)
	case .Distributed: banner = "DISTRIBUTED"
	case .Factoring: banner = "FACTORING"
	case .Gathering_Factor:
		banner = fmt.bprintf(buf[:], "GATHERING FACTOR · %02d / %02d", frame.stage, frame.stages)
	}
	gp_text(v, banner, box.x + box.w / 2, box.y + 14, 12, GP_TEAL, s.fonts.mono, .Center)
}

// A tile part-way through melting (or re-forming, as time runs backwards):
// through the renderer's melt effect when it has layers, else as rects.
@(private = "file")
lg_draw_melting_tile :: proc(
	v: ^Gp_View,
	s: ^Logic_Gameplay_State,
	item: Logic_Animation_Tile,
	time: f32,
) {
	r := item.rect
	seed := lg_tile_seed(item.tile)
	if v.r.begin_layer != nil && v.r.end_layer != nil && v.r.draw_melt != nil {
		area := gp_scaled(v, gp_melt_area(r))
		if v.r.begin_layer(area) {
			lg_draw_tile(v, s, item.tile, r, 1)
			v.r.end_layer()
			v.r.draw_melt(
				area,
				{
					melt = 1 - item.presence,
					seed = f32(seed & 0xFFFF) / 0xFFFF,
					time = time,
					tile_h = r.h * v.scale,
				},
			)
			return
		}
	}
	m := gp_melt_shape(r, item.presence, seed)
	glyph, fill, has_fill := lg_tile_colors(item.tile.kind)
	if m.puddle_alpha > 0 { gp_fill(v, m.puddle, gp_with_alpha(glyph, 0.55 * m.puddle_alpha)) }
	for d in m.drips {
		if d.h >= 0.5 { gp_fill(v, d, gp_with_alpha(glyph, 0.8 * m.drip_alpha)) }
	}
	if has_fill && m.body_alpha > 0 { gp_fill(v, m.body, gp_with_alpha(fill, m.body_alpha)) }
	if m.glyph_alpha > 0 {
		lg_draw_tile(
			v,
			s,
			item.tile,
			m.glyph,
			m.glyph_alpha,
			glyph_scale = m.glyph_scale,
			draw_fill = false,
		)
	}
}

// Same text and kind → same drips, wherever the tile is.
@(private = "file")
lg_tile_seed :: proc(tile: logic.Tile) -> u32 {
	h := u32(2166136261) ~ u32(tile.kind)
	for c in transmute([]u8)tile.text {
		h = (h ~ u32(c)) * 16777619
	}
	return h
}

@(private = "file")
lg_draw_preview :: proc(v: ^Gp_View, s: ^Logic_Gameplay_State, p: shared.Rect, solved: bool) {
	w := &s.workspace
	x := p.x + 24
	heading, result: string
	rbuf: [logic.LABEL_CAP * 2]u8
	enabled := false
	switch {
	case w.entry_count == 0: heading = "NO FORMULA"
	case solved:
		heading = LOGIC_SOLVED_TEXT
		result = logic.format_formula(logic_workspace_current(w), rbuf[:])
	case w.moves.count > 0 && w.selected_move < w.moves.count:
		heading = "PREVIEW"
		if preview, ok := logic_workspace_preview(w); ok {
			result = logic.format_formula(preview, rbuf[:])
		}
		enabled = !s.paused
	case: heading = "NO VALID MOVE"
	}

	r := s.tree.nodes[s.apply_node].rect
	gp_text(v, heading, x, p.y + 287, 13, solved ? GP_GREEN : GP_TEAL, s.fonts.mono)
	result_size := gp_fit(v, result, 30, r.x - 16 - x, 14, s.fonts.ui)
	gp_text(v, result, x, p.y + 326, result_size, GP_TEAL_SOFT, s.fonts.ui)

	fill, border, label := shared.Color{14, 70, 78, 255}, GP_TEAL, GP_TEXT
	if !enabled {
		fill, border, label = {10, 28, 36, 255}, GP_DISABLED, GP_DISABLED
	} else {
		switch core.button_visual(s.ix, s.apply_node) {
		case .Hover, .Focused: fill = {20, 90, 98, 255}
		case .Pressed: fill = {10, 52, 58, 255}
		case .Rest:
		}
	}
	gp_box(v, r, fill, border, 1.5)
	gp_text(
		v,
		"APPLY TRANSFORM",
		r.x + r.w / 2,
		r.y + r.h / 2,
		15,
		label,
		s.fonts.display,
		.Center,
	)
	gp_text(
		v,
		"Preview only · history updates after applying",
		x,
		p.y + 366,
		13,
		GP_MUTED,
		s.fonts.ui,
	)
}

// ---- Bottom center: the goal and the hint ------------------------------------------

@(private = "file")
lg_draw_goal_panel :: proc(v: ^Gp_View, s: ^Logic_Gameplay_State) {
	p := gp_rect_goal(s.origin_x)
	gp_panel(v, p)
	x := p.x + 24
	solved := lg_solved(s)
	category := CATEGORIES[s.puzzle.category]

	gp_text(v, "END GOAL", x, p.y + 30, 13, GP_TEAL, s.fonts.mono)
	gp_text(v, category.objective, x, p.y + 60, 19, GP_TEXT, s.fonts.display)
	gp_text(v, category.rule, x, p.y + 89, 15, GP_MUTED, s.fonts.ui)

	t := gp_rect_target(s.origin_x)
	gp_box(v, t, {8, 44, 40, 255}, solved ? GP_GREEN : GP_TEAL, 1.5)
	cx := t.x + t.w / 2
	goal_size := gp_fit(v, s.puzzle.goal, 30, t.w - 24, 12, s.fonts.ui)
	gp_text(v, s.puzzle.goal, cx, t.y + 44, goal_size, GP_TEAL_SOFT, s.fonts.ui, .Center)
	gp_text(v, "TARGET STATE", cx, t.y + 82, 12, GP_TEAL, s.fonts.mono, .Center)

	gp_text(v, "COMPLETION RULE", x, p.y + 135, 13, GP_TEAL, s.fonts.mono)
	gp_text(v, category.completion_rule, x, p.y + 159, 14, GP_TEXT, s.fonts.ui)

	hint_enabled := s.workspace.entry_count > 0 && !solved && !s.paused
	lg_draw_button(v, s, s.hint_node, LOGIC_HINT_LABEL, hint_enabled)
}

// ---- Right: history -----------------------------------------------------------------

@(private = "file")
lg_draw_history_panel :: proc(v: ^Gp_View, s: ^Logic_Gameplay_State) {
	w := &s.workspace
	ox := s.origin_x
	p := gp_rect_history(ox)
	gp_panel(v, p)

	x := p.x + 22
	buf: [64]u8
	gp_text(v, "TRANSFORMATION HISTORY", x, p.y + 33, 17, GP_TEXT, s.fonts.display)
	gp_text(v, "Every step, preserved.", x, p.y + 61, 12, GP_MUTED, s.fonts.ui)
	badge := shared.Rect{p.x + 252, p.y + 49, 62, 25}
	gp_box(v, badge, {10, 50, 56, 255}, GP_TEAL_DIM)
	gp_text(
		v,
		format_move_count(logic_workspace_step(w), buf[:]),
		badge.x + badge.w / 2,
		badge.y + badge.h / 2,
		12,
		GP_TEAL,
		s.fonts.mono,
		.Center,
	)
	gp_hline(v, x, p.y + 83, p.w - 44, GP_DIVIDER)

	view := gp_history_view_rect(ox)
	gp_begin_panel_clip(v, view)
	for i in 0 ..< w.entry_count {
		lg_draw_history_card(v, s, i)
	}
	gp_end_panel_clip(v)
	if scroll_max := lg_history_scroll_max(s); scroll_max > 0 {
		track := shared.Rect{view.x + view.w - GP_SCROLLBAR_W, view.y, GP_SCROLLBAR_W, view.h}
		thumb := gp_scrollbar_thumb(
			track,
			view.h,
			gp_history_content_height(w.entry_count),
			s.history_scroll_y,
			scroll_max,
		)
		gp_draw_scrollbar(v, track, thumb)
	}

	can_go_back := w.entry_count > 1 && !s.paused
	lg_draw_button(v, s, s.undo_node, "UNDO LAST", can_go_back)
	lg_draw_button(v, s, s.restart_node, "RESTART", can_go_back)
}

@(private = "file")
lg_draw_history_card :: proc(v: ^Gp_View, s: ^Logic_Gameplay_State, index: int) {
	w := &s.workspace
	r := gp_history_card_rect(s.origin_x, index)
	r.y -= s.history_scroll_y
	current := index == w.entry_count - 1
	if current {
		gp_box(v, r, GP_TEAL_FILL, GP_TEAL, 1.5)
	} else {
		gp_box(v, r, GP_CARD, GP_CARD_BORDER)
	}

	entry := &w.entries[index]
	buf: [16]u8
	badge := shared.Rect{r.x + 14, r.y + 15, 28, 19}
	gp_box(v, badge, {6, 18, 26, 255}, current ? GP_TEAL_DIM : GP_CARD_BORDER)
	gp_text(
		v,
		format_index(index, buf[:]),
		badge.x + badge.w / 2,
		badge.y + badge.h / 2,
		12,
		GP_MUTED,
		s.fonts.mono,
		.Center,
	)

	tx := r.x + 54
	gp_text(v, entry.title, tx, r.y + 21, 14, GP_TEXT, s.fonts.ui)
	tag := "APPLIED"
	if index == 0 {
		tag = "STARTING STATE"
	} else if current {
		tag = "CURRENT"
	}
	gp_text(v, tag, tx, r.y + 40, 12, current ? GP_TEAL : GP_MUTED, s.fonts.mono)

	fbuf: [logic.LABEL_CAP * 2]u8
	text := logic.format_formula(entry.formula, fbuf[:])
	gp_text(
		v,
		text,
		r.x + 14,
		r.y + 64,
		gp_fit(v, text, 20, r.w - 28, 11, s.fonts.ui),
		GP_AMBER,
		s.fonts.ui,
	)
	gp_text(
		v,
		entry.note,
		r.x + 14,
		r.y + 92,
		gp_fit(v, entry.note, 13, r.w - 28, 9, s.fonts.ui),
		GP_MUTED,
		s.fonts.ui,
	)
}

@(private = "file")
lg_draw_button :: proc(
	v: ^Gp_View,
	s: ^Logic_Gameplay_State,
	node: int,
	label: string,
	enabled: bool,
) {
	r := s.tree.nodes[node].rect
	fill, border, text := GP_CARD, GP_PANEL_BORDER, GP_TEXT
	if !enabled {
		text = GP_DISABLED
	} else {
		#partial switch core.button_visual(s.ix, node) {
		case .Hover, .Focused: border = GP_TEAL_DIM
		case .Pressed: fill = {6, 20, 28, 255}
		}
	}
	gp_box(v, r, fill, border)
	gp_text(v, label, r.x + r.w / 2, r.y + r.h / 2, 13, text, s.fonts.mono, .Center)
}
