package features

import "../shared"
import "core:testing"

// ============================================================================
// Feature: the frame both puzzle screens share
//   Rule: a layout fits the frame to the window and rebuilds its five buttons
//         and its move cards where the layout says, keeping the scroll in range.
//   Rule: the wheel scrolls the panel under the pointer, and only that panel.
//   Rule: a button activates on a press and a release over it; a card scrolled
//         out of its panel can't be hovered or clicked.
//   Rule: the clock runs until the puzzle is solved.
// ============================================================================

// 1920 × 900: scale 1, so design units are pixels, and 240 of margin each side.
@(private = "file")
sf_context :: proc() -> Context {
	return {viewport = shared.viewport_of(1920, 900)}
}

// A frame laid out like a screen: buttons, then `cards` move cards.
@(private = "file")
sf_frame :: proc(cards: int) -> (f: Screen_Frame) {
	ctx := sf_context()
	begin_screen_layout(&f, &ctx)
	add_screen_buttons(&f)
	add_screen_cards(&f, cards)
	return
}

@(private = "file")
sf_center :: proc(r: shared.Rect) -> shared.Vec2 {
	return {r.x + r.w / 2, r.y + r.h / 2}
}

@(private = "file")
sf_mouse :: proc(f: ^Screen_Frame, at: shared.Vec2, pressed, released: bool) -> (int, bool) {
	return track_screen_pointer(f, {position = at, pressed = pressed, released = released}, at)
}

@(test)
given_a_wide_window_when_a_layout_begins_then_the_frame_fits_it_and_starts_empty :: proc(
	t: ^testing.T,
) {
	f := sf_frame(3)
	f.moves_scroll_y = 40
	f.history_scroll_y = 25
	ctx := sf_context()
	begin_screen_layout(&f, &ctx)

	testing.expect_value(t, f.design, shared.Vec2{1920, 900})
	testing.expect_value(t, f.origin_x, f32(240))
	testing.expect_value(t, f.viewport, ctx.viewport)
	testing.expect_value(t, f.tree.count, 0)
	testing.expect_value(t, f.move_node_count, 0)
	testing.expect_value(t, f.moves_scroll_y, f32(40)) // kept until the cards clamp it
	testing.expect_value(t, f.history_scroll_y, f32(25))
}

@(test)
given_a_layout_when_the_buttons_are_added_then_each_sits_at_its_rect :: proc(t: ^testing.T) {
	f := sf_frame(0)
	ox := f.origin_x
	nodes := [5]int{f.apply_node, f.undo_node, f.restart_node, f.hint_node, f.pause_node}
	rects := [5]shared.Rect {
		gp_rect_apply(ox),
		gp_rect_undo(ox),
		gp_rect_restart(ox),
		gp_rect_hint(ox),
		gp_rect_pause(ox),
	}
	testing.expect_value(t, f.tree.count, 5)
	for node, i in nodes {
		testing.expect_value(t, node, i) // added in this order
		testing.expect_value(t, f.tree.nodes[node].rect, rects[i])
	}
}

@(test)
given_more_cards_than_fit_when_added_then_they_are_capped_placed_and_scroll_clamped :: proc(
	t: ^testing.T,
) {
	f := sf_frame(SCREEN_MAX_CARDS + 3)
	testing.expect_value(t, f.move_node_count, SCREEN_MAX_CARDS)
	for i in 0 ..< f.move_node_count {
		node := f.move_nodes[i]
		testing.expect(t, is_card_node(&f, node), "a card node is a card")
		testing.expect_value(
			t,
			f.tree.nodes[node].rect,
			gp_move_card_rect(f.origin_x, i, f.move_node_count),
		)
	}
	testing.expect(t, !is_card_node(&f, f.apply_node), "APPLY is not a card")

	limit := max_moves_scroll(&f)
	want := gp_moves_content_height(SCREEN_MAX_CARDS) - gp_moves_view_rect(f.origin_x).h
	if !testing.expectf(t, want > 0, "%d cards overflow the panel", SCREEN_MAX_CARDS) { return }
	testing.expect_value(t, limit, want)

	// A rebuild with the scroll past the end clamps it and moves the cards up.
	f.moves_scroll_y = limit + 500
	ctx := sf_context()
	begin_screen_layout(&f, &ctx)
	add_screen_cards(&f, SCREEN_MAX_CARDS)
	testing.expect_value(t, f.moves_scroll_y, limit)
	first := gp_move_card_rect(f.origin_x, 0, SCREEN_MAX_CARDS)
	testing.expect_value(t, f.tree.nodes[f.move_nodes[0]].rect.y, first.y - limit)
}

@(test)
given_few_cards_or_entries_when_their_scroll_is_asked_then_there_is_none :: proc(t: ^testing.T) {
	f := sf_frame(1)
	testing.expect_value(t, max_moves_scroll(&f), f32(0))
	testing.expect_value(t, max_history_scroll(&f, 1), f32(0))
	many := 40
	want := gp_history_content_height(many) - gp_history_view_rect(f.origin_x).h
	if !testing.expect(t, want > 0, "40 entries overflow the history") { return }
	testing.expect_value(t, max_history_scroll(&f, many), want)

	f.history_scroll_y = want + 99
	clamp_screen_history(&f, many)
	testing.expect_value(t, f.history_scroll_y, want)
	clamp_screen_history(&f, 1)
	testing.expect_value(t, f.history_scroll_y, f32(0))
}

@(test)
given_the_wheel_when_turned_then_only_the_panel_under_the_pointer_scrolls :: proc(t: ^testing.T) {
	f := sf_frame(SCREEN_MAX_CARDS)
	entries := 40
	moves := sf_center(gp_moves_view_rect(f.origin_x))
	history := sf_center(gp_history_view_rect(f.origin_x))
	card_y := f.tree.nodes[f.move_nodes[0]].rect.y

	// Down one notch over the moves panel: it and its cards move, not the history.
	scroll_screen_panels(&f, moves, -1, entries)
	testing.expect_value(t, f.moves_scroll_y, GP_SCROLL_STEP)
	testing.expect_value(t, f.tree.nodes[f.move_nodes[0]].rect.y, card_y - GP_SCROLL_STEP)
	testing.expect_value(t, f.history_scroll_y, f32(0))

	// Up past the top: clamped at 0, cards back home.
	scroll_screen_panels(&f, moves, 5, entries)
	testing.expect_value(t, f.moves_scroll_y, f32(0))
	testing.expect_value(t, f.tree.nodes[f.move_nodes[0]].rect.y, card_y)

	// Over the history: only the history moves, and stops at its end.
	scroll_screen_panels(&f, history, -1000, entries)
	testing.expect_value(t, f.history_scroll_y, max_history_scroll(&f, entries))
	testing.expect_value(t, f.moves_scroll_y, f32(0))

	// Elsewhere (the left margin): nothing, though the history could go back up.
	before := f
	scroll_screen_panels(&f, {1, 1}, 1, entries)
	testing.expect_value(t, f.moves_scroll_y, before.moves_scroll_y)
	testing.expect_value(t, f.history_scroll_y, before.history_scroll_y)
}

@(test)
given_a_button_when_pressed_and_released_over_it_then_it_activates :: proc(t: ^testing.T) {
	f := sf_frame(2)
	apply := sf_center(f.tree.nodes[f.apply_node].rect)
	undo := sf_center(f.tree.nodes[f.undo_node].rect)

	// Hovering highlights; leaving clears it.
	_, ok := sf_mouse(&f, apply, false, false)
	testing.expect(t, !ok, "hovering activates nothing")
	testing.expect_value(t, f.ix.hover, f.apply_node)
	_, _ = sf_mouse(&f, {1, 1}, false, false)
	testing.expect_value(t, f.ix.hover, nil)

	// A press focuses the button pressed.
	_, _ = sf_mouse(&f, undo, true, false)
	testing.expect_value(t, f.ix.focus, f.undo_node)
	_, _ = sf_mouse(&f, undo, false, false)
	f.ix.pressed = nil

	// Press and release on APPLY: it activates, and the press focused it.
	_, ok = sf_mouse(&f, apply, true, false)
	testing.expect(t, !ok, "a press alone activates nothing")
	testing.expect_value(t, f.ix.pressed, f.apply_node)
	testing.expect_value(t, f.ix.focus, f.apply_node)
	node: int
	node, ok = sf_mouse(&f, apply, false, true)
	testing.expect(t, ok, "press and release on APPLY activates it")
	testing.expect_value(t, node, f.apply_node)
	testing.expect_value(t, f.ix.pressed, nil)

	// Press on APPLY, release on UNDO: nothing.
	_, _ = sf_mouse(&f, apply, true, false)
	_, ok = sf_mouse(&f, undo, false, true)
	testing.expect(t, !ok, "a release elsewhere activates nothing")
	testing.expect_value(t, f.ix.pressed, nil)
}

@(test)
given_a_card_scrolled_out_of_its_panel_when_clicked_then_it_is_not_hit :: proc(t: ^testing.T) {
	f := sf_frame(SCREEN_MAX_CARDS)
	moves := sf_center(gp_moves_view_rect(f.origin_x))
	scroll_screen_panels(&f, moves, -1000, 0) // to the end: the first card leaves the top
	first := f.tree.nodes[f.move_nodes[0]].rect
	at := sf_center(first)
	view := gp_moves_view_rect(f.origin_x)
	if !testing.expect(t, !shared.contains_point(view, at), "the first card left the panel") {
		return
	}

	_, ok := sf_mouse(&f, at, true, false)
	testing.expect_value(t, f.ix.hover, nil)
	_, ok = sf_mouse(&f, at, false, true)
	testing.expect(t, !ok, "a card out of its panel can't be clicked")

	last := sf_center(f.tree.nodes[f.move_nodes[SCREEN_MAX_CARDS - 1]].rect)
	_, _ = sf_mouse(&f, last, true, false)
	node: int
	node, ok = sf_mouse(&f, last, false, true)
	testing.expect(t, ok, "a card inside its panel can")
	testing.expect_value(t, node, f.move_nodes[SCREEN_MAX_CARDS - 1])
}

@(test)
given_the_clock_when_ticked_then_it_runs_until_solved :: proc(t: ^testing.T) {
	f: Screen_Frame
	tick_screen_clock(&f, 1.5, false)
	testing.expect_value(t, f.elapsed, f32(1.5))
	tick_screen_clock(&f, -3, false)
	testing.expect_value(t, f.elapsed, f32(1.5))
	tick_screen_clock(&f, 2, true)
	testing.expect_value(t, f.elapsed, f32(1.5))
}

@(test)
given_a_scaled_window_when_a_position_is_converted_then_it_is_in_design_units :: proc(
	t: ^testing.T,
) {
	f: Screen_Frame
	ctx := Context {
		viewport = shared.viewport_of(2880, 1800), // scale 2
	}
	begin_screen_layout(&f, &ctx)
	testing.expect_value(t, scale_to_design(&f, {200, 100}), shared.Vec2{100, 50})
	testing.expect_value(t, f.design, shared.Vec2{1440, 900})
	testing.expect_value(t, f.origin_x, f32(0))
}

// ---- Drawing the frame ------------------------------------------------------

@(private = "file")
Sf_Capture :: struct {
	text:  [64]string,
	bytes: [2048]u8,
	used:  int,
	count: int,
}

@(private = "file")
sf_capture_text :: proc(text: string, _: shared.Vec2, _: i32, _: shared.Color, _: shared.Font_Id) {
	c := (^Sf_Capture)(context.user_ptr)
	if c == nil || c.count >= len(c.text) || c.used + len(text) > len(c.bytes) { return }
	copy(c.bytes[c.used:], text)
	c.text[c.count] = string(c.bytes[c.used:c.used + len(text)])
	c.used += len(text)
	c.count += 1
}

@(private = "file")
sf_painter :: proc() -> Painter {
	return {
		r = {
			draw_text = sf_capture_text,
			fill_rect = proc(_: shared.Rect, _: shared.Color) {  },
			outline_rect = proc(_: shared.Rect, _: f32, _: shared.Color) {  },
			draw_texture = proc(_: shared.Texture_Id, _: shared.Rect, _: shared.Color) {  },
		},
		scale = 1,
		size = {1920, 900},
	}
}

@(private = "file")
sf_has :: proc(c: ^Sf_Capture, want: string) -> bool {
	for text in c.text[:c.count] {
		if text == want { return true }
	}
	return false
}

@(private = "file")
sf_drawn_frame :: proc() -> Screen_Frame {
	f := sf_frame(0)
	f.run = {
		mode         = "ARCANE TRIALS",
		tier         = .Easy,
		round        = 7,
		rounds_total = 10,
		score        = 4280,
		streak       = 6,
	}
	f.elapsed = 75
	return f
}

@(test)
given_a_frame_when_its_chrome_is_drawn_then_it_shows_the_title_and_the_run :: proc(t: ^testing.T) {
	f := sf_drawn_frame()
	v := sf_painter()
	capture: Sf_Capture
	context.user_ptr = &capture
	draw_screen_chrome(&v, &f)

	buf: [6][64]u8
	wants := [?]string {
		"FORMULA ARCANA",
		format_mode_tag(f.run, buf[0][:]),
		format_round(f.run, buf[1][:]),
		format_progress(f.run, buf[2][:]),
		"SCORE",
		format_score(f.run.score, buf[3][:]),
		"STREAK",
		format_streak(f.run.streak, buf[4][:]),
		"TIME",
		format_time(f.elapsed, buf[5][:]),
	}
	for want in wants {
		testing.expectf(t, sf_has(&capture, want), "the chrome draws %q", want)
	}
	testing.expect(t, !sf_has(&capture, "PAUSED"), "the chrome alone has no veil")
}

@(test)
given_a_paused_frame_when_the_veil_is_drawn_then_it_says_how_to_resume :: proc(t: ^testing.T) {
	f := sf_drawn_frame()
	f.paused = true
	v := sf_painter()
	capture: Sf_Capture
	context.user_ptr = &capture
	draw_screen_pause(&v, &f)

	testing.expect(t, sf_has(&capture, "PAUSED"), "the veil says PAUSED")
	testing.expect(t, sf_has(&capture, "Click the pause button to resume"), "and how to resume")
}

@(private = "file")
sf_load_font :: proc(path: cstring, _: i32) -> (shared.Font_Id, bool) {
	switch path {
	case GP_FONT_UI_PATH: return shared.Font_Id(1), true
	case GP_FONT_DISPLAY_PATH: return shared.Font_Id(2), true
	}
	return shared.INVALID_FONT_ID, false // mono is missing
}

@(test)
given_a_host_when_assets_load_then_missing_fonts_fall_back_to_the_ui_font :: proc(t: ^testing.T) {
	f: Screen_Frame
	ctx := Context {
		load_font = sf_load_font,
		load_texture = proc(_: cstring) -> (shared.Texture_Id, bool) {
			return shared.Texture_Id(7), true
		},
	}
	load_screen_assets(&f, &ctx)
	testing.expect_value(t, f.fonts.ui, shared.Font_Id(1))
	testing.expect_value(t, f.fonts.display, shared.Font_Id(2))
	testing.expect_value(t, f.fonts.mono, shared.Font_Id(1)) // fell back to the UI font
	testing.expect_value(t, f.background, shared.Texture_Id(7))

	// No loaders (tests, a headless host): the renderer's default font, no background.
	bare: Screen_Frame
	none: Context
	load_screen_assets(&bare, &none)
	testing.expect_value(t, bare.fonts.ui, shared.INVALID_FONT_ID)
	testing.expect_value(t, bare.fonts.mono, shared.INVALID_FONT_ID)
	testing.expect_value(t, bare.background, shared.INVALID_TEXTURE_ID)
}
