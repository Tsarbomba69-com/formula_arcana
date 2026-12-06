package features

import "../algebra"
import "../core"
import "../shared"
import "core:fmt"
import "core:testing"

// ============================================================================
// BDD scenarios for the Transformation screen.
// Reference design: 1440x900, "THE ART OF ISOLATION", round 07/10.
// Renderer is faked: no window, no raylib (same approach as puzzle_selection_test).
// ============================================================================

Gameplay_Test_Capture :: struct {
	text:          [512]string,
	sizes:         [512]i32, // the pixel size each text was drawn at
	count:         int,
	// Owned copies of every captured string. The screen formats many labels
	// ("ROUND 07 / 10", "STEP 00", ...) into short-lived stack buffers and hands
	// the renderer a slice of that buffer. Keeping only the slice would leave it
	// pointing at memory that is overwritten or dead by the time the test reads it.
	bytes:         [32768]u8,
	used:          int,
	// Offscreen-layer calls (only when the test renderer offers layers).
	layers_begun:  int,
	layers_ended:  int,
	melts:         [64]Gameplay_Test_Melt,
	melt_count:    int,
	refuse_layers: bool, // begin_layer reports "unsupported"
}

Gameplay_Test_Melt :: struct {
	area:   shared.Rect,
	params: shared.Melt_Params,
	layer:  shared.Rect, // area of the layer drawn just before
}

@(private = "file")
gp_capture_text :: proc(
	text: string,
	_: shared.Vec2,
	size: i32,
	_: shared.Color,
	_: shared.Font_Id,
) {
	capture := (^Gameplay_Test_Capture)(context.user_ptr)
	if capture == nil || capture.count >= len(capture.text) { return }
	if capture.used + len(text) > len(capture.bytes) { return }

	start := capture.used
	copy(capture.bytes[start:], text)
	capture.used += len(text)
	capture.text[capture.count] = string(capture.bytes[start:capture.used])
	capture.sizes[capture.count] = size
	capture.count += 1
}

// Fill/outline/texture are called by core.ui_draw for every node, so they must not be nil.
// (Signatures inferred from the call sites in ui_draw.odin.)
@(private = "file")
gp_context :: proc() -> Context {
	return {
		viewport = shared.viewport_of(1440, 900),
		renderer = {
			measure_text = puzzle_test_measure_text,
			draw_text = gp_capture_text,
			fill_rect = proc(_: shared.Rect, _: shared.Color) {  },
			outline_rect = proc(_: shared.Rect, _: f32, _: shared.Color) {  },
			draw_texture = proc(_: shared.Texture_Id, _: shared.Rect, _: shared.Color) {  },
		},
	}
}

@(private = "file")
gp_puzzle :: proc() -> Puzzle {
	return {
		title = "THE ART OF ISOLATION",
		brief = "Preserve equivalence. Transform the formula into its final form.",
		category = .Algebra,
		start = "3(x − 4) + 8 = 2x + 17",
		par = 4,
	}
}

@(private = "file")
gp_run :: proc() -> Run_Info {
	return {
		mode = "ARCANE TRIALS",
		tier = .Easy,
		round = 7,
		rounds_total = 10,
		score = 4280,
		streak = 6,
	}
}

@(private = "file")
gp_open :: proc(t: ^testing.T, ctx: ^Context) -> Gameplay_State {
	state := init_gameplay(ctx, gp_puzzle(), gp_run())
	testing.expect(t, state.tree.count > 0, "gameplay should build its UI tree")
	return state
}

@(private = "file")
gp_key :: proc(s: ^Gameplay_State, key: shared.Nav_Key) -> core.Navigation {
	return update_gameplay(s, {shared.Key_Input{key}})
}

@(private = "file")
gp_center :: proc(s: ^Gameplay_State, node: int) -> shared.Vec2 {
	rect := s.tree.nodes[node].rect
	return {(rect.x + rect.w / 2) * s.viewport.scale, (rect.y + rect.h / 2) * s.viewport.scale}
}

@(private = "file")
gp_click :: proc(s: ^Gameplay_State, node: int) -> core.Navigation {
	p := gp_center(s, node)
	_ = update_gameplay(s, {shared.Mouse_Input{position = p, pressed = true}})
	return update_gameplay(s, {shared.Mouse_Input{position = p, released = true}})
}

@(private = "file")
gp_tick :: proc(s: ^Gameplay_State, dt: f32) {
	_ = update_gameplay(s, {shared.Tick_Input{dt = dt}})
}

// Distribute 3 → Combine constants, using the keyboard (Confirm applies the selected move).
@(private = "file")
gp_reach_reference_state :: proc(s: ^Gameplay_State) {
	_ = gp_click(s, s.tile_nodes[0]) // select the grouped term to distribute
	_ = gp_key(s, .Confirm)
	_ = gp_click(s, s.tile_nodes[3]) // select a constant for combining
	_ = gp_key(s, .Confirm)
}

@(private = "file")
gp_draw :: proc(s: ^Gameplay_State, ctx: Context, capture: ^Gameplay_Test_Capture) {
	capture.count = 0
	capture.used = 0
	previous_user_ptr := context.user_ptr
	context.user_ptr = rawptr(capture)
	defer context.user_ptr = previous_user_ptr
	draw_gameplay(s, ctx)
}

@(private = "file")
gp_count :: proc(capture: ^Gameplay_Test_Capture, want: string) -> (n: int) {
	for text in capture.text[:capture.count] {
		if text == want { n += 1 }
	}
	return
}

@(private = "file")
gp_has :: proc(capture: ^Gameplay_Test_Capture, want: string) -> bool {
	return gp_count(capture, want) > 0
}

// `want` must appear in this order (other text may be interleaved).
@(private = "file")
gp_has_in_order :: proc(capture: ^Gameplay_Test_Capture, want: []string) -> bool {
	next := 0
	for text in capture.text[:capture.count] {
		if next < len(want) && text == want[next] { next += 1 }
	}
	return next == len(want)
}

@(private = "file")
gp_expect_all :: proc(
	t: ^testing.T,
	capture: ^Gameplay_Test_Capture,
	wants: []string,
	loc := #caller_location,
) {
	for want in wants {
		testing.expectf(t, gp_has(capture, want), "screen should draw %q", want, loc = loc)
	}
}

// ============================================================================
// Feature: opening the screen
// ============================================================================

@(test)
given_a_run_when_gameplay_opens_then_the_top_bar_shows_mode_round_score_streak_and_time :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture

	gp_draw(&state, ctx, &capture)

	gp_expect_all(
		t,
		&capture,
		{"ARCANE TRIALS / Easy", "ROUND 07 / 10", "70%", "04,280", "× 6", "00:00"},
	)
	gp_expect_all(t, &capture, {"SCORE", "STREAK", "TIME"})
}

@(test)
given_a_puzzle_when_gameplay_opens_then_title_brief_and_category_tabs_are_shown :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture

	gp_draw(&state, ctx, &capture)

	gp_expect_all(
		t,
		&capture,
		{
			"THE ART OF ISOLATION",
			"Preserve equivalence. Transform the formula into its final form.",
		},
	)
	testing.expect(
		t,
		gp_has_in_order(&capture, {"ALGEBRA", "ARITHMETIC", "LOGIC", "PHYSICS"}),
		"the four category tabs should appear in design order",
	)
}

@(test)
given_the_start_formula_when_gameplay_opens_then_the_panels_show_the_initial_state :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture

	gp_draw(&state, ctx, &capture)

	gp_expect_all(
		t,
		&capture,
		{
			"VALID TRANSFORMATIONS",
			"1 valid move · whole equation",
			"Distributive property",
			"CURRENT FORMULA",
			"STEP 00",
			GP_SCOPE_WHOLE_EQUATION,
			"Select a term or operator to inspect it.",
			"TRANSFORMATION HISTORY",
			"Every step, preserved.",
			"0 MOVES",
			"Initial formula",
			"STARTING STATE",
			"Original equation from the codex.",
			"APPLY TRANSFORM",
			"UNDO LAST",
			"RESTART",
		},
	)
	testing.expect(
		t,
		gp_has_in_order(
			&capture,
			{"3", "(", "x", "−", "4", ")", "+", "8", "=", "2", "x", "+", "17"},
		),
		"formula tiles should read 3 ( x − 4 ) + 8 = 2 x + 17",
	)
}

@(test)
given_a_puzzle_when_gameplay_opens_then_the_end_goal_card_shows_the_target :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture

	gp_draw(&state, ctx, &capture)

	gp_expect_all(
		t,
		&capture,
		{
			"END GOAL",
			"ISOLATE THE UNKNOWN",
			"One variable. One value. No extra terms.",
			"x = 21",
			"TARGET STATE",
			"COMPLETION RULE",
			"x alone on the left, equal to a number.",
		},
	)
}

@(test)
given_gameplay_opens_when_laid_out_then_the_three_panels_sit_left_center_right :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	nodes := state.tree.nodes

	moves_x := nodes[state.move_nodes[0]].rect.x
	apply := nodes[state.apply_node].rect
	undo_x := nodes[state.undo_node].rect.x

	testing.expect(t, moves_x < apply.x, "move cards are left of the formula panel")
	testing.expect(t, apply.x < undo_x, "history controls are right of the formula panel")
	testing.expect(t, apply.x + apply.w <= 1440, "Apply stays inside the 1440 design width")
}

@(test)
given_the_transformation_list_overflows_when_the_wheel_moves_over_it_then_its_cards_scroll :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	state.workspace.moves.count = 8
	layout_gameplay(&state, &ctx)
	view := gp_moves_view_rect(state.origin_x)
	position := shared.Vec2{view.x + view.w / 2, view.y + view.h / 2} * state.viewport.scale

	_ = update_gameplay(&state, {shared.Mouse_Input{position = position, wheel = -1}})

	testing.expect(
		t,
		state.moves_scroll_y > 0,
		"wheel input should advance the transformation list",
	)
	testing.expect(
		t,
		state.tree.nodes[state.move_nodes[0]].rect.y < gp_move_card_rect(state.origin_x, 0, 8).y,
		"scrolled transformation card geometry should move upward",
	)
}

@(test)
given_the_history_overflows_when_the_wheel_moves_over_it_then_history_scrolls_independently :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	state.workspace.entry_count = 8
	layout_gameplay(&state, &ctx)
	view := gp_history_view_rect(state.origin_x)
	position := shared.Vec2{view.x + view.w / 2, view.y + view.h / 2} * state.viewport.scale

	_ = update_gameplay(&state, {shared.Mouse_Input{position = position, wheel = -1}})

	testing.expect(t, state.history_scroll_y > 0, "wheel input should advance the history panel")
	testing.expect_value(t, state.moves_scroll_y, 0)
}

@(test)
given_the_history_has_a_scrollbar_when_its_thumb_is_dragged_then_the_history_offset_changes :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	state.workspace.entry_count = 8
	layout_gameplay(&state, &ctx)
	view := gp_history_view_rect(state.origin_x)
	track_x := view.x + view.w - 7
	start := shared.Vec2{track_x, view.y + 20} * state.viewport.scale
	finish := shared.Vec2{track_x, view.y + view.h - 20} * state.viewport.scale

	_ = update_gameplay(
		&state,
		{shared.Mouse_Input{position = start, pressed = true, down = true}},
	)
	_ = update_gameplay(&state, {shared.Mouse_Input{position = finish, down = true}})
	_ = update_gameplay(&state, {shared.Mouse_Input{position = finish, released = true}})

	testing.expect(
		t,
		state.history_scroll_y > 0,
		"dragging the history thumb should change its offset",
	)
}

// ============================================================================
// Feature: the reference screen (after Distribute 3 → Combine constants)
// ============================================================================

@(test)
given_two_moves_were_applied_when_the_screen_draws_then_it_matches_the_reference_design :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)
	// The second applied move starts the token magnet animation; inspect the
	// settled reference layout after it completes.
	gp_tick(&state, 1.0)
	capture: Gameplay_Test_Capture
	gp_draw(&state, ctx, &capture)

	// Top of the center panel + header counters.
	gp_expect_all(t, &capture, {"STEP 02", "2 MOVES", GP_SCOPE_WHOLE_EQUATION})
	testing.expect(
		t,
		gp_has_in_order(&capture, {"3", "x", "−", "4", "=", "2", "x", "+", "17"}),
		"formula tiles should read 3 x − 4 = 2 x + 17",
	)
	// Left panel: three cards.
	gp_expect_all(
		t,
		&capture,
		{
			"3 valid moves · whole equation",
			"Subtract 2x",
			"a = b  →  a − c = b − c",
			"Cancel the variable on the right.",
			"Add 4",
			"a = b  →  a + c = b + c",
			"Remove the constant on the left.",
			"Subtract 17",
			"a = b  →  a − c = b − c",
			"Move the right-hand constant.",
			"RECOMMENDED",
			"SELECTED",
			"02",
			"03",
		},
	)

	// Preview block for the selected (recommended) move.
	gp_expect_all(
		t,
		&capture,
		{
			"AFTER SUBTRACTING 2x",
			"x − 4 = 17",
			"Equivalent for every x ∈ ℝ",
			"Preview only · history updates after applying",
		},
	)

	// Right panel: three history cards.
	gp_expect_all(
		t,
		&capture,
		{
			"Initial formula",
			"STARTING STATE",
			"3(x − 4) + 8 = 2x + 17",
			"Distribute 3",
			"APPLIED",
			"3x − 12 + 8 = 2x + 17",
			"3(x − 4) becomes 3x − 12.",
			"Combine constants",
			"CURRENT",
			"−12 + 8 becomes −4.",
			"00",
			"01",
		},
	)
}

@(test)
given_the_reference_screen_when_drawn_then_exactly_one_card_is_selected_and_one_is_current :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)
	capture: Gameplay_Test_Capture
	gp_draw(&state, ctx, &capture)

	testing.expect_value(t, gp_count(&capture, "SELECTED"), 1)
	testing.expect_value(t, gp_count(&capture, "RECOMMENDED"), 1)
	testing.expect_value(t, gp_count(&capture, "CURRENT"), 1)
	testing.expect_value(t, gp_count(&capture, "STARTING STATE"), 1)
}

// ============================================================================
// Feature: choosing a move (preview, never commits)
// ============================================================================

@(test)
given_the_reference_state_when_down_is_pressed_then_the_next_move_is_previewed_not_applied :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)
	capture: Gameplay_Test_Capture
	navigation := gp_key(&state, .Down)
	gp_draw(&state, ctx, &capture)

	testing.expect(t, navigation == nil, "choosing a move should not navigate")
	testing.expect_value(t, state.workspace.selected_move, 1)
	testing.expect_value(t, workspace_step(&state.workspace), 2)
	testing.expect(t, gp_has(&capture, "AFTER ADDING 4"), "preview heading follows the selection")
	testing.expect(t, gp_has(&capture, "3x = 2x + 21"), "preview shows the simplified result")
	testing.expect_value(t, gp_count(&capture, "SELECTED"), 1)
}

@(test)
given_the_first_move_is_selected_when_up_is_pressed_then_selection_wraps_to_the_last :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)

	_ = gp_key(&state, .Up)

	testing.expect_value(t, state.workspace.selected_move, 2)
}

@(test)
given_a_move_card_is_clicked_when_released_on_the_same_card_then_it_is_selected_not_applied :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)

	navigation := gp_click(&state, state.move_nodes[2])

	testing.expect(t, navigation == nil, "selecting a card should not navigate")
	testing.expect_value(t, state.workspace.selected_move, 2)
	testing.expect_value(t, workspace_step(&state.workspace), 2)
}

@(test)
given_a_card_is_pressed_when_released_over_another_card_then_the_selection_is_unchanged :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)
	first := gp_center(&state, state.move_nodes[0])
	third := gp_center(&state, state.move_nodes[2])

	_ = update_gameplay(&state, {shared.Mouse_Input{position = first, pressed = true}})
	_ = update_gameplay(&state, {shared.Mouse_Input{position = third, released = true}})

	testing.expect_value(t, state.workspace.selected_move, 0)
}

// ============================================================================
// Feature: applying a transform
// ============================================================================

@(test)
given_a_selected_move_when_confirm_is_pressed_then_it_is_applied_and_history_grows :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)
	capture: Gameplay_Test_Capture
	_ = gp_click(&state, state.tile_nodes[5]) // select 2x before applying
	navigation := gp_key(&state, .Confirm) // Subtract 2x
	gp_draw(&state, ctx, &capture)

	testing.expect(t, navigation == nil, "applying should not navigate")
	testing.expect_value(t, workspace_step(&state.workspace), 3)
	gp_expect_all(t, &capture, {"STEP 03", "3 MOVES", "Subtract 2x", "x − 4 = 17"})
}

@(test)
given_the_apply_button_is_clicked_when_released_on_it_then_the_selected_move_is_applied :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture
	_ = gp_click(&state, state.tile_nodes[0]) // select the grouped term to distribute
	_ = gp_click(&state, state.apply_node) // Distribute 3

	testing.expect_value(t, workspace_step(&state.workspace), 1)
	gp_draw(&state, ctx, &capture)
	gp_expect_all(t, &capture, {"STEP 01", "1 MOVE", "3x − 12 + 8 = 2x + 17"})
}

@(test)
given_the_apply_button_is_pressed_when_released_elsewhere_then_nothing_is_applied :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	press := gp_center(&state, state.apply_node)
	elsewhere := gp_center(&state, state.undo_node)

	_ = update_gameplay(&state, {shared.Mouse_Input{position = press, pressed = true}})
	_ = update_gameplay(&state, {shared.Mouse_Input{position = elsewhere, released = true}})

	testing.expect_value(t, workspace_step(&state.workspace), 0)
}

// ============================================================================
// Feature: inspecting a term (scope)
// ============================================================================

@(test)
given_any_expression_term_when_selected_then_every_valid_transformation_for_that_term_is_shown :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture
	checked_terms: [algebra.MAX_TOKENS]algebra.Expr_Id
	checked_count := 0

	for i in 0 ..< state.tile_node_count {
		term := state.tokens.items[i].term
		if term == algebra.NO_EXPR { continue }

		already_checked := false
		for checked in checked_terms[:checked_count] {
			if checked == term { already_checked = true; break }
		}
		if already_checked { continue }
		checked_terms[checked_count] = term
		checked_count += 1

		_ = gp_click(&state, state.tile_nodes[i])
		expected := algebra.valid_moves(workspace_current(&state.workspace), term)
		testing.expect_value(t, state.workspace.moves.count, expected.count)
		gp_draw(&state, ctx, &capture)
		for move in expected.items[:expected.count] {
			view := algebra.describe_move(workspace_current(&state.workspace), move)
			testing.expect(
				t,
				gp_has(&capture, algebra.label_str(&view.title)),
				"every valid transformation for a selected expression term should be rendered",
			)
		}
	}
}

@(test)
given_the_distributive_property_is_available_when_the_moves_panel_draws_then_general_addition_and_subtraction_rules_are_shown :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture
	gp_draw(&state, ctx, &capture)

	gp_expect_all(
		t,
		&capture,
		{
			"Distributive property",
			"Addition: a(b + c) = ab + ac",
			"Subtraction: a(b - c) = ab - ac",
		},
	)
}

@(test)
given_no_expression_token_is_selected_when_apply_is_clicked_then_the_formula_and_history_stay_unchanged :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)

	testing.expect(t, state.workspace.selection == nil, "no token is selected on entry")
	_ = gp_click(&state, state.apply_node)

	testing.expect_value(t, workspace_step(&state.workspace), 0)
	testing.expect_value(t, state.workspace.entry_count, 1)
	buf: [algebra.LABEL_CAP * 2]u8
	testing.expect_value(
		t,
		algebra.format_equation(workspace_current(&state.workspace), buf[:]),
		START,
	)
}

@(test)
given_the_reference_state_when_a_tile_is_clicked_then_scope_becomes_the_term_and_moves_narrow :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture
	gp_reach_reference_state(&state)

	_ = gp_click(&state, state.tile_nodes[3]) // the "4" of −4
	gp_draw(&state, ctx, &capture)

	testing.expect_value(t, state.workspace.moves.count, 1)
	gp_expect_all(t, &capture, {"SCOPE: −4", "1 valid move · selected term", "Add 4"})
	testing.expect_value(t, gp_count(&capture, "Subtract 2x"), 0)
}

@(test)
given_a_term_is_selected_when_the_same_tile_is_clicked_again_then_scope_returns_to_the_equation :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture
	gp_reach_reference_state(&state)
	_ = gp_click(&state, state.tile_nodes[3])

	_ = gp_click(&state, state.tile_nodes[3])
	gp_draw(&state, ctx, &capture)

	testing.expect_value(t, state.workspace.moves.count, 3)
	gp_expect_all(t, &capture, {GP_SCOPE_WHOLE_EQUATION, "3 valid moves · whole equation"})
}

@(test)
given_an_addition_operator_when_clicked_then_it_is_selected_independently_of_its_term :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture
	plus_node := -1
	for i in 0 ..< state.tile_node_count {
		token := state.tokens.items[i]
		if token.kind == .Operator && algebra.label_str(&token.text) == "+" {
			plus_node = state.tile_nodes[i]
			break
		}
	}
	testing.expect(t, plus_node >= 0, "the formula should expose its addition operator as a tile")
	if plus_node < 0 { return }

	_ = gp_click(&state, plus_node)
	gp_draw(&state, ctx, &capture)

	testing.expect(
		t,
		state.selection.kind == .Operator,
		"the clicked operation should be selected",
	)
	testing.expect(
		t,
		state.workspace.selection == nil,
		"operation selection should not need an expression term id",
	)
	gp_expect_all(
		t,
		&capture,
		{"SCOPE: 3(x − 4) + 8", "Selected operation: + · click again to clear"},
	)

	// The selected scope changes the move list and rebuilds the tree, so node
	// indices may shift. Resolve the operator node again before clicking it.
	plus_node = -1
	for i in 0 ..< state.tile_node_count {
		token := state.tokens.items[i]
		if token.kind == .Operator && algebra.label_str(&token.text) == "+" {
			plus_node = state.tile_nodes[i]
			break
		}
	}
	testing.expect(
		t,
		plus_node >= 0,
		"the selected operator should remain available after rebuilding",
	)
	if plus_node < 0 { return }

	_ = gp_click(&state, plus_node)
	testing.expect_value(t, state.selection.kind, Gameplay_Selection_Kind.None)
}

// ============================================================================
// Feature: undo and restart
// ============================================================================

@(test)
given_two_moves_applied_when_undo_last_is_clicked_then_only_the_last_move_is_removed :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)
	capture: Gameplay_Test_Capture
	_ = gp_click(&state, state.undo_node)
	gp_draw(&state, ctx, &capture)

	testing.expect_value(t, workspace_step(&state.workspace), 1)
	gp_expect_all(t, &capture, {"STEP 01", "1 MOVE", "3x − 12 + 8 = 2x + 17"})
	testing.expect_value(t, gp_count(&capture, "Combine constants"), 1) // the move card; its history card is gone
}

@(test)
given_two_moves_applied_when_the_undo_key_is_pressed_then_the_last_move_is_removed :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)

	_ = gp_key(&state, .Undo)

	testing.expect_value(t, workspace_step(&state.workspace), 1)
}

@(test)
given_no_moves_applied_when_undo_is_pressed_then_nothing_changes :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)

	_ = gp_key(&state, .Undo)
	_ = gp_click(&state, state.undo_node)

	testing.expect_value(t, workspace_step(&state.workspace), 0)
}

@(test)
given_two_moves_applied_when_restart_is_clicked_then_the_start_formula_returns :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)
	capture: Gameplay_Test_Capture
	_ = gp_click(&state, state.restart_node)
	gp_draw(&state, ctx, &capture)

	testing.expect_value(t, workspace_step(&state.workspace), 0)
	gp_expect_all(t, &capture, {"STEP 00", "0 MOVES", "1 valid move · whole equation"})
}

// ============================================================================
// Feature: the clock and pause
// ============================================================================

@(test)
given_the_clock_is_running_when_ticks_arrive_then_time_advances_in_whole_seconds :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture
	gp_tick(&state, 12.4)
	gp_tick(&state, 12.4)
	gp_draw(&state, ctx, &capture)

	gp_expect_all(t, &capture, {"00:24"})
}

@(test)
given_the_pause_button_is_clicked_when_ticks_arrive_then_time_does_not_advance :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_tick(&state, 5)

	_ = gp_click(&state, state.pause_node)
	gp_tick(&state, 10)

	testing.expect(t, state.paused, "the pause button pauses")
	testing.expect_value(t, state.elapsed, f32(5))
}

@(test)
given_the_game_is_paused_when_pause_is_pressed_again_then_the_clock_resumes :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	_ = gp_key(&state, .Pause)

	_ = gp_key(&state, .Pause)
	gp_tick(&state, 3)

	testing.expect(t, !state.paused, "second press resumes")
	testing.expect_value(t, state.elapsed, f32(3))
}

@(test)
given_the_game_is_paused_when_confirm_is_pressed_then_no_move_is_applied :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	_ = gp_key(&state, .Pause)

	_ = gp_key(&state, .Confirm)
	_ = gp_click(&state, state.apply_node)

	testing.expect_value(t, workspace_step(&state.workspace), 0)
}

// ============================================================================
// Feature: solving the puzzle
// ============================================================================

@(test)
given_the_reference_state_when_subtract_2x_and_add_4_are_applied_then_the_puzzle_is_solved_and_the_clock_stops :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture
	gp_reach_reference_state(&state)
	gp_tick(&state, 24)

	_ = gp_click(&state, state.tile_nodes[5]) // select 2x
	_ = gp_key(&state, .Confirm) // Subtract 2x
	_ = gp_click(&state, state.tile_nodes[2]) // select 4
	_ = gp_key(&state, .Confirm) // Add 4
	gp_tick(&state, 10)
	gp_draw(&state, ctx, &capture)

	testing.expect(t, workspace_solved(&state.workspace), "x = 21 solves the puzzle")
	testing.expect_value(t, state.elapsed, f32(24))
	gp_expect_all(t, &capture, {"STEP 04", "4 MOVES", "00:24", "0 valid moves · whole equation"})
}

@(test)
given_a_solved_puzzle_when_confirm_is_pressed_then_nothing_more_is_applied :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)
	_ = gp_click(&state, state.tile_nodes[5]) // select 2x
	_ = gp_key(&state, .Confirm)
	_ = gp_click(&state, state.tile_nodes[2]) // select 4
	_ = gp_key(&state, .Confirm)

	navigation := gp_key(&state, .Confirm)

	testing.expect(t, navigation == nil, "no auto-navigation on solve yet (open question)")
	testing.expect_value(t, workspace_step(&state.workspace), 4)
}

// ============================================================================
// Feature: leaving the screen
// ============================================================================

@(test)
given_gameplay_is_open_when_back_is_pressed_then_level_select_is_requested :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)

	navigation := gp_key(&state, .Back)
	_, ok := navigation.(core.Go_Level_Select)

	testing.expect(t, ok, "Back should request level select")
}

// ============================================================================
// Feature: resizing keeps the screen interactive
// ============================================================================

@(test)
given_the_window_is_resized_when_a_card_is_clicked_at_the_new_scale_then_it_is_selected :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)
	ctx.viewport = shared.viewport_of(1920, 1080)
	state.viewport = ctx.viewport
	layout_gameplay(&state, &ctx)

	_ = gp_click(&state, state.move_nodes[1])

	testing.expect_value(t, state.workspace.selected_move, 1)
}

// ============================================================================
// Feature: balance (add/subtract to both sides) animation
// ============================================================================

@(test)
given_a_leading_negative_constant_when_adding_it_to_both_sides_then_the_term_cancels_and_the_chip_merges :: proc(
	t: ^testing.T,
) {
	source, err := algebra.parse_equation("-12 + 3x + 8 = 2x + 17")
	testing.expect(t, err == .None, "equation should parse")
	moves := algebra.valid_moves_by_token(source, 1) // the "12" tile
	move: algebra.Move
	found := false
	for m in moves.items[:moves.count] {
		if m.kind == .Add_To_Both &&
		   !m.operand.has_var &&
		   m.operand.coef == (algebra.Rational{12, 1}) {
			move, found = m, true
		}
	}
	testing.expect(t, found, "Add 12 should be offered")
	if !found { return }
	result, ok := algebra.apply_move(source, move)
	testing.expect(t, ok, "Add 12 should apply")

	anim, duration, prepared := gameplay_prepare_balance_animation(source, result, move)
	testing.expect(t, prepared, "the balance animation should be prepared")
	testing.expect_value(t, duration, GP_BALANCE_DURATION)
	testing.expect(t, anim.cancels, "the −12 should cancel")
	// source tokens: − 12 + 3 x + 8 = 2 x + 17
	testing.expect(t, anim.cancelled[0] && anim.cancelled[1], "the sign and 12 annihilate")
	testing.expect(t, !anim.cancelled[2], "the plus before 3x is not part of the cancelled term")
	testing.expect_value(t, anim.merge_lo, 11)
	testing.expect_value(t, anim.merge_hi, 11)
	testing.expect(t, anim.alignment.source_to_result[3] >= 0, "3 glides to its new slot")
	testing.expect_value(t, anim.alignment.source_to_result[11], -1) // 17 fades as 29 appears
}

// Applies the offered balance move that moves `operand` (by text) off `side`.
@(private = "file")
gp_balance_case :: proc(
	t: ^testing.T,
	start: string,
	token: int,
	loc := #caller_location,
) -> (
	anim: Gameplay_Balance_Animation,
	ok: bool,
) {
	source, err := algebra.parse_equation(start)
	testing.expect(t, err == .None, "equation should parse", loc = loc)
	moves := algebra.valid_moves_by_token(source, token)
	for m in moves.items[:moves.count] {
		if m.kind != .Add_To_Both && m.kind != .Subtract_From_Both { continue }
		result, applied := algebra.apply_move(source, m)
		testing.expect(t, applied, "the balance move should apply", loc = loc)
		prepared: bool
		anim, _, prepared = gameplay_prepare_balance_animation(source, result, m)
		testing.expect(t, prepared, "the balance animation should be prepared", loc = loc)
		return anim, prepared
	}
	testing.expectf(t, false, "%q: no balance move on token %d", start, token, loc = loc)
	return
}

// The chip may only merge into a plain like term. A group's inner x / constant
// is not one: the rewrite appends a new term instead, so the chip must land there.
@(test)
given_a_group_on_the_other_side_when_a_term_is_moved_across_then_the_chip_lands_on_the_new_term :: proc(
	t: ^testing.T,
) {
	Case :: struct {
		start:          string,
		token:          int, // tile of the term being moved
		new_lo, new_hi: int, // result tiles of the appended term (sign + term)
	}
	cases := [?]Case {
		// 5 + 2x = 3(x − 4)  → Subtract 2x →  5 = 3(x − 4) − 2x
		{"5 + 2x = 3(x − 4)", 2, 8, 10},
		// 2x + 5 = 3(4 + x)  → Subtract 5 →  2x = 3(4 + x) − 5
		{"2x + 5 = 3(4 + x)", 3, 9, 10},
	}
	for c in cases {
		anim, ok := gp_balance_case(t, c.start, c.token)
		if !ok { continue }
		testing.expectf(t, anim.merge_lo == -1, "%q: must not merge into the group", c.start)
		res := &anim.result_tokens
		equals := gp_token_index_of(res, "=")
		for j in equals + 1 ..< res.count {
			appended := j >= c.new_lo && j <= c.new_hi
			testing.expectf(
				t,
				anim.alignment.result_matched[j] != appended,
				"%q: result tile %d (%s) appended=%v",
				c.start,
				j,
				algebra.label_str(&res.items[j].text),
				appended,
			)
		}
	}
}

@(test)
given_a_plain_like_term_after_a_group_when_a_term_is_moved_across_then_the_chip_merges_into_it :: proc(
	t: ^testing.T,
) {
	// 2x + 5 = 3(x − 4) + 9 → Subtract 5: the 9 (tile 12) absorbs the chip, not the 4.
	anim, ok := gp_balance_case(t, "2x + 5 = 3(x − 4) + 9", 3)
	if !ok { return }
	testing.expect_value(t, anim.merge_lo, 12)
	testing.expect_value(t, anim.merge_hi, 12)
}

// ============================================================================
// Feature: scale (divide / multiply both sides) animation
//   Rule: on "ax = c", a "÷a" / "×−1" chip attaches beneath each side. On the
//         left it annihilates the coefficient (and its sign); on the right it
//         merges into the constant, which becomes c/a. x and = glide into place.
// ============================================================================

@(private = "file")
gp_prepare_scale :: proc(
	t: ^testing.T,
	src: string,
	kind: algebra.Move_Kind,
	loc := #caller_location,
) -> (
	anim: Gameplay_Scale_Animation,
	ok: bool,
) {
	source, err := algebra.parse_equation(src)
	testing.expect_value(t, err, algebra.Parse_Error.None, loc)
	moves := algebra.valid_moves(source)
	testing.expect(t, moves.count == 1 && moves.items[0].kind == kind, "one scale move", loc = loc)
	if moves.count != 1 { return }
	result, applied := algebra.apply_move(source, moves.items[0])
	testing.expect(t, applied, "the scale move should apply", loc = loc)
	anim, _, ok = gameplay_prepare_scale_animation(source, result, moves.items[0])
	testing.expect(t, ok, "the scale animation should be prepared", loc = loc)
	return
}

@(test)
given_3x_equals_18_when_dividing_by_3_then_the_coefficient_cancels_and_18_becomes_6 :: proc(
	t: ^testing.T,
) {
	anim, ok := gp_prepare_scale(t, "3x = 18", .Divide_Both)
	if !ok { return }
	// source: 3 x = 18      result: x = 6
	testing.expect(t, anim.dividing, "the chip reads ÷")
	testing.expect_value(t, anim.factor, algebra.Rational{3, 1})
	testing.expect(t, anim.cancelled[0], "the 3 is cleared by the chip")
	testing.expect(t, !anim.cancelled[1] && !anim.cancelled[2], "x and = survive")
	testing.expect_value(t, anim.alignment.source_to_result[1], 0) // x glides
	testing.expect_value(t, anim.alignment.source_to_result[2], 1) // = glides
	testing.expect_value(t, anim.value_lo, 3)
	testing.expect_value(t, anim.value_hi, 3)
	testing.expect_value(t, anim.result_lo, 2)
	testing.expect_value(t, anim.result_hi, 2)
	testing.expect_value(t, anim.alignment.source_to_result[3], -1) // 18 morphs into 6
}

@(test)
given_minus_3x_equals_12_when_dividing_by_minus_3_then_the_sign_and_coefficient_cancel_together :: proc(
	t: ^testing.T,
) {
	anim, ok := gp_prepare_scale(t, "−3x = 12", .Divide_Both)
	if !ok { return }
	// source: − 3 x = 12    result: x = − 4
	testing.expect_value(t, anim.factor, algebra.Rational{-3, 1})
	testing.expect(t, anim.cancelled[0] && anim.cancelled[1], "−3 is cleared as one coefficient")
	testing.expect_value(t, anim.alignment.source_to_result[2], 0)
	testing.expect_value(t, anim.value_lo, 4)
	testing.expect_value(t, anim.value_hi, 4)
	testing.expect_value(t, anim.result_lo, 2) // the new value is "−4": two tiles
	testing.expect_value(t, anim.result_hi, 3)
}

@(test)
given_minus_x_equals_5_when_multiplying_by_minus_1_then_the_sign_cancels_and_5_becomes_minus_5 :: proc(
	t: ^testing.T,
) {
	anim, ok := gp_prepare_scale(t, "−x = 5", .Multiply_Both)
	if !ok { return }
	// source: − x = 5       result: x = − 5
	testing.expect(t, !anim.dividing, "the chip reads ×")
	testing.expect_value(t, anim.factor, algebra.Rational{-1, 1})
	testing.expect(t, anim.cancelled[0], "the leading minus is the coefficient −1")
	testing.expect(t, !anim.cancelled[1], "x survives")
	testing.expect_value(t, anim.alignment.source_to_result[1], 0)
	testing.expect_value(t, anim.value_lo, 3)
	testing.expect_value(t, anim.value_hi, 3)
	testing.expect_value(t, anim.result_lo, 2)
	testing.expect_value(t, anim.result_hi, 3)
}

@(test)
given_3x_equals_18_on_screen_when_divide_is_applied_then_the_scale_animation_plays_and_settles :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	puzzle := gp_puzzle()
	puzzle.start = "3x = 18"
	state := init_gameplay(&ctx, puzzle, gp_run())

	_ = gp_click(&state, state.tile_nodes[0]) // the 3 of 3x
	_ = gp_key(&state, .Confirm)

	_, is_scale := state.formula_animation.payload.(Gameplay_Scale_Animation)
	testing.expect(t, is_scale, "Divide by 3 plays the scale animation")
	testing.expect_value(t, state.formula_animation.duration, GP_SCALE_DURATION)

	capture: Gameplay_Test_Capture
	gp_tick(&state, GP_SCALE_DURATION * 0.3)
	gp_draw(&state, ctx, &capture)
	gp_expect_all(t, &capture, {"DIVIDING BOTH SIDES BY 3", "÷3"})

	gp_tick(&state, GP_SCALE_DURATION)
	testing.expect_value(t, state.formula_animation.duration, f32(0))
}

// ============================================================================
// Feature: undo rewinds the move's animation
//   Rule: undoing a step replays that step's own animation backwards (faster),
//         under a rewind banner; the formula is already back to the earlier step.
// ============================================================================

@(private = "file")
gp_open_divide :: proc(t: ^testing.T, ctx: ^Context) -> Gameplay_State {
	puzzle := gp_puzzle()
	puzzle.start = "3x = 18"
	state := init_gameplay(ctx, puzzle, gp_run())
	_ = gp_click(&state, state.tile_nodes[0]) // the 3 of 3x
	_ = gp_key(&state, .Confirm)
	gp_tick(&state, GP_SCALE_DURATION) // let Divide by 3 finish
	testing.expect_value(t, state.formula_animation.duration, f32(0))
	return state
}

@(private = "file")
gp_current_is :: proc(t: ^testing.T, s: ^Gameplay_State, want: string, loc := #caller_location) {
	buf: [algebra.LABEL_CAP * 2]u8
	testing.expect_value(
		t,
		algebra.format_equation(workspace_current(&s.workspace), buf[:]),
		want,
		loc,
	)
}

@(test)
given_divide_by_3_was_applied_when_undo_is_pressed_then_the_scale_animation_rewinds :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open_divide(t, &ctx)

	_ = gp_key(&state, .Undo)

	gp_current_is(t, &state, "3x = 18")
	a := state.formula_animation
	_, is_scale := a.payload.(Gameplay_Scale_Animation)
	testing.expect(t, is_scale, "undo replays the move's own animation")
	testing.expect_value(t, a.playback, Gameplay_Playback.Rewind)
	testing.expect_value(t, a.duration, GP_SCALE_DURATION)
	// The animation still maps "before" → "after"; rewinding plays it from the end.
	buf: [algebra.LABEL_CAP * 2]u8
	testing.expect_value(t, algebra.format_equation(a.source, buf[:]), "3x = 18")
	testing.expect_value(t, algebra.format_equation(a.result, buf[:]), "x = 6")
	testing.expect_value(t, gameplay_animation_time(a), GP_SCALE_DURATION)
}

@(test)
given_a_rewind_when_time_passes_then_it_runs_faster_than_the_move_and_ends_at_the_start :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open_divide(t, &ctx)
	_ = gp_key(&state, .Undo)
	rewind_seconds := GP_SCALE_DURATION / GP_REWIND_RATE

	gp_tick(&state, rewind_seconds * 0.5)
	half := gameplay_animation_time(state.formula_animation)
	testing.expectf(t, abs(half - GP_SCALE_DURATION * 0.5) < 0.001, "halfway back, got %v", half)

	gp_tick(&state, rewind_seconds * 0.6)
	testing.expect_value(t, state.formula_animation.duration, f32(0))
}

@(test)
given_a_rewind_on_screen_when_drawn_then_the_rewind_banner_replaces_the_move_banner :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open_divide(t, &ctx)
	_ = gp_key(&state, .Undo)
	gp_tick(&state, GP_SCALE_DURATION / GP_REWIND_RATE * 0.8) // late in the rewind = early in the move

	capture: Gameplay_Test_Capture
	gp_draw(&state, ctx, &capture)

	testing.expect(t, gp_has(&capture, "« REWINDING · DIVIDE BY 3"), "rewind banner is shown")
	testing.expect(
		t,
		!gp_has(&capture, "DIVIDING BOTH SIDES BY 3"),
		"the forward banner is hidden",
	)
}

@(test)
given_divide_by_3_was_applied_when_the_undo_button_is_clicked_then_it_also_rewinds :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open_divide(t, &ctx)

	_ = gp_click(&state, state.undo_node)

	gp_current_is(t, &state, "3x = 18")
	testing.expect_value(t, state.formula_animation.playback, Gameplay_Playback.Rewind)
}

@(test)
given_a_rewind_is_playing_when_undo_is_pressed_again_then_the_previous_step_starts_rewinding :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state) // Distribute 3 → Combine constants
	gp_tick(&state, 10)

	_ = gp_key(&state, .Undo) // rewinds Combine constants
	gp_tick(&state, 0.1)
	_ = gp_key(&state, .Undo) // interrupts it and rewinds Distribute 3

	gp_current_is(t, &state, START)
	_, is_distribution := state.formula_animation.payload.(Gameplay_Distribution_Animation)
	testing.expect(t, is_distribution, "the Distribute 3 animation rewinds")
	testing.expect_value(t, state.formula_animation.playback, Gameplay_Playback.Rewind)
}

@(test)
given_nothing_to_undo_when_undo_is_pressed_then_no_animation_starts :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)

	_ = gp_key(&state, .Undo)

	testing.expect_value(t, state.formula_animation.duration, f32(0))
}

@(test)
given_a_move_plays_forward_when_its_clock_is_read_then_time_runs_with_elapsed :: proc(
	t: ^testing.T,
) {
	a := Gameplay_Animation {
		elapsed  = 0.4,
		duration = 1.6,
	}
	testing.expect_value(t, gameplay_animation_time(a), f32(0.4))
	a.playback = .Rewind
	testing.expect_value(t, gameplay_animation_time(a), f32(1.2))
}

// ============================================================================
// Feature: swap (commute) animation
//   Rule: the two commuted blocks are found by diffing source and result
//         tokens; the shape decides which signs travel with which term.
// ============================================================================

@(test)
given_each_commute_shape_when_the_swap_is_prepared_then_blocks_and_shape_match :: proc(
	t: ^testing.T,
) {
	Case :: struct {
		source, result:      string,
		shape:               Swap_Shape,
		start, a_len, b_len: int,
	}
	cases := []Case {
		{"2x + 3 = 9", "3 + 2x = 9", .Plain, 0, 2, 1},
		{"x − 3 = 5", "−3 + x = 5", .Minus_Follows_B, 0, 1, 1},
		{"−3 + x = 5", "x − 3 = 5", .Minus_Leads_A, 0, 2, 1},
		{"x + 2 − 3 = 5", "x − 3 + 2 = 5", .Signed_Terms, 1, 2, 2},
		// The same shapes on the right-hand side, where the swapped terms end the
		// formula and no suffix follows them.
		{"x = 2x + 3", "x = 3 + 2x", .Plain, 2, 2, 1},
		{"x = 8 − 2x", "x = −2x + 8", .Minus_Follows_B, 2, 1, 2},
		{"x = −2x + 8", "x = 8 − 2x", .Minus_Leads_A, 2, 3, 1},
		{"x = 3 + 2 − 5", "x = 3 − 5 + 2", .Signed_Terms, 3, 2, 2},
		// Inside a group: the swap stays within the brackets.
		{"3(x + 4) = 9", "3(4 + x) = 9", .Plain, 2, 1, 1},
		{"x = 3(x + 4)", "x = 3(4 + x)", .Plain, 4, 1, 1},
		{"3(x − 4) = 9", "3(−4 + x) = 9", .Minus_Follows_B, 2, 1, 1},
		{"3(−4 + x) = 9", "3(x − 4) = 9", .Minus_Leads_A, 2, 2, 1},
		{"3(x + 2 − 5) = 1", "3(x − 5 + 2) = 1", .Signed_Terms, 3, 2, 2},
		{"x = 2(1 + x − 5)", "x = 2(1 − 5 + x)", .Signed_Terms, 5, 2, 2},
		// A whole group as one of the swapped terms.
		{"3(x + 4) + 1 = 9", "1 + 3(x + 4) = 9", .Plain, 0, 6, 1},
		{"x + 3(x + 1) − 2 = 0", "x − 2 + 3(x + 1) = 0", .Signed_Terms, 1, 7, 2},
	}
	for c in cases {
		source, source_err := algebra.parse_equation(c.source)
		result, result_err := algebra.parse_equation(c.result)
		testing.expect_value(t, source_err, algebra.Parse_Error.None)
		testing.expect_value(t, result_err, algebra.Parse_Error.None)
		anim, duration, ok := gameplay_prepare_swap_animation(source, result, {})
		testing.expectf(t, ok, "%s → %s should animate", c.source, c.result)
		testing.expect_value(t, duration, GP_SWAP_DURATION)
		testing.expect_value(t, anim.shape, c.shape)
		testing.expect_value(t, anim.swap_start, c.start)
		testing.expect_value(t, anim.swap_a_len, c.a_len)
		testing.expect_value(t, anim.swap_b_len, c.b_len)
	}
}

@(test)
given_signed_terms_next_to_equals_when_swapped_then_the_equals_stays_outside_the_moving_region :: proc(
	t: ^testing.T,
) {
	// source tokens: 3 x − 12 + 8 = 2 x + 17   ("=" is token 6)
	source, _ := algebra.parse_equation("3x − 12 + 8 = 2x + 17")
	result, _ := algebra.parse_equation("3x + 8 − 12 = 2x + 17")
	anim, _, ok := gameplay_prepare_swap_animation(source, result, {})
	testing.expect(t, ok, "the signed terms should swap")
	testing.expect_value(t, anim.shape, Swap_Shape.Signed_Terms)
	testing.expect_value(t, anim.swap_start, 2) // "− 12" and "+ 8" move: tokens 2 ..< 6
	testing.expect_value(t, gp_swap_region_end(anim), 6)
}

// ============================================================================
// Feature: tokens melt while time rewinds
//   Rule: forward playback fades tokens in and out; a rewind melts them.
//         One shape, driven by presence (1 = solid tile, 0 = gone), covers both
//         directions: falling presence melts into a puddle that evaporates,
//         rising presence re-forms the tile out of the puddle.
// ============================================================================

@(private = "file")
GP_TEST_TILE :: shared.Rect{100, 40, 48, 60}

@(test)
given_each_playback_when_choosing_how_tokens_come_and_go_then_forward_fades_and_rewind_melts :: proc(
	t: ^testing.T,
) {
	testing.expect_value(t, gp_transient_style(.Forward), Gp_Transient_Style.Fade)
	testing.expect_value(t, gp_transient_style(.Rewind), Gp_Transient_Style.Melt)
}

@(test)
given_a_solid_token_when_shaped_then_it_is_exactly_its_tile_and_nothing_drips :: proc(
	t: ^testing.T,
) {
	m := gp_melt_shape(GP_TEST_TILE, 1, 7)

	testing.expect_value(t, m.body, GP_TEST_TILE)
	testing.expect_value(t, m.glyph, GP_TEST_TILE)
	testing.expect_value(t, m.body_alpha, f32(1))
	testing.expect_value(t, m.glyph_alpha, f32(1))
	testing.expect_value(t, m.glyph_scale, f32(1))
	testing.expect_value(t, m.puddle_alpha, f32(0))
	testing.expect_value(t, m.drip_alpha, f32(0))
}

@(test)
given_a_fully_melted_token_when_shaped_then_nothing_is_left_visible :: proc(t: ^testing.T) {
	m := gp_melt_shape(GP_TEST_TILE, 0, 7)

	testing.expect_value(t, m.body_alpha, f32(0))
	testing.expect_value(t, m.glyph_alpha, f32(0))
	testing.expect(t, m.puddle_alpha < 0.001, "the puddle has evaporated")
	testing.expect(t, m.drip_alpha < 0.001, "the drips have evaporated")
}

@(test)
given_presence_falling_when_shaped_then_the_token_sags_sinks_and_spreads_on_its_baseline :: proc(
	t: ^testing.T,
) {
	STEPS :: 40
	bottom := GP_TEST_TILE.y + GP_TEST_TILE.h
	prev := gp_melt_shape(GP_TEST_TILE, 1, 7)
	for i in 1 ..= STEPS {
		presence := 1 - f32(i) / STEPS
		m := gp_melt_shape(GP_TEST_TILE, presence, 7)

		testing.expectf(t, m.body.h <= prev.body.h, "p=%v: the body sags", presence)
		testing.expectf(
			t,
			abs(m.body.y + m.body.h - bottom) < 0.001,
			"p=%v: the body rests on the baseline",
			presence,
		)
		testing.expectf(t, m.glyph.y >= prev.glyph.y, "p=%v: the glyph sinks", presence)
		testing.expectf(t, m.glyph_scale <= prev.glyph_scale, "p=%v: the glyph shrinks", presence)
		testing.expectf(t, m.glyph_alpha <= prev.glyph_alpha, "p=%v: the glyph fades", presence)
		testing.expectf(t, m.puddle.w >= prev.puddle.w, "p=%v: the puddle spreads", presence)
		testing.expectf(
			t,
			abs((m.puddle.x + m.puddle.w / 2) - (GP_TEST_TILE.x + GP_TEST_TILE.w / 2)) < 0.001,
			"p=%v: the puddle is centred",
			presence,
		)
		prev = m
	}
}

@(test)
given_a_melting_token_when_shaped_then_its_drips_run_down_from_the_body_inside_its_column :: proc(
	t: ^testing.T,
) {
	for i in 1 ..< 20 {
		presence := f32(i) / 20
		for seed in u32(0) ..< 16 {
			m := gp_melt_shape(GP_TEST_TILE, presence, seed)
			for d in m.drips {
				if d.h <= 0 { continue }
				testing.expectf(
					t,
					d.x >= GP_TEST_TILE.x && d.x + d.w <= GP_TEST_TILE.x + GP_TEST_TILE.w,
					"p=%v seed=%d: drip leaves its column",
					presence,
					seed,
				)
				testing.expectf(
					t,
					abs(d.y - (m.body.y + m.body.h)) < 0.001,
					"p=%v seed=%d: drip starts at the body's bottom",
					presence,
					seed,
				)
			}
		}
	}
}

@(test)
given_the_formula_box_jitters_when_shaped_then_the_melt_moves_with_it_unchanged :: proc(
	t: ^testing.T,
) {
	DX :: f32(1.6)
	shifted := GP_TEST_TILE
	shifted.x += DX
	for i in 0 ..= 10 {
		presence := f32(i) / 10
		a := gp_melt_shape(GP_TEST_TILE, presence, 3)
		b := gp_melt_shape(shifted, presence, 3)
		testing.expectf(t, abs(b.body.x - a.body.x - DX) < 0.001, "p=%v: body", presence)
		testing.expectf(t, abs(b.puddle.x - a.puddle.x - DX) < 0.001, "p=%v: puddle", presence)
		for k in 0 ..< len(a.drips) {
			testing.expectf(
				t,
				abs(b.drips[k].x - a.drips[k].x - DX) < 0.001,
				"p=%v: drip %d",
				presence,
				k,
			)
		}
	}
}

@(test)
given_a_rewind_mid_melt_on_screen_when_drawn_then_the_formula_still_draws_its_tokens :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open_divide(t, &ctx)
	_ = gp_key(&state, .Undo)
	gp_tick(&state, GP_SCALE_DURATION / GP_REWIND_RATE * 0.5)

	capture: Gameplay_Test_Capture
	gp_draw(&state, ctx, &capture)

	testing.expect(t, gp_has(&capture, "x"), "the variable is on screen")
	testing.expect(
		t,
		gp_has(&capture, "« REWINDING · DIVIDE BY 3"),
		"the rewind banner is on screen",
	)
}

// ============================================================================
// Feature: restart melts the formula back to the start
//   Rule: the current formula melts away and the start formula re-forms from
//         the puddles, under the rewind overlay. Nothing to restart, no animation.
// ============================================================================

@(test)
given_moves_were_applied_when_restart_is_clicked_then_the_formula_melts_back_to_the_start :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state) // Distribute 3 → Combine constants
	gp_tick(&state, 10)

	_ = gp_click(&state, state.restart_node)

	gp_current_is(t, &state, START)
	testing.expect_value(t, state.elapsed, f32(0))
	a := state.formula_animation
	_, is_restart := a.payload.(Gameplay_Restart_Animation)
	testing.expect(t, is_restart, "restart plays the melt-back animation")
	testing.expect_value(t, a.playback, Gameplay_Playback.Rewind)
	testing.expect_value(t, a.duration, GP_RESTART_DURATION)
	caption := a.caption
	testing.expect_value(t, algebra.label_str(&caption), "Back to the start")
	buf: [algebra.LABEL_CAP * 2]u8
	testing.expect_value(t, algebra.format_equation(a.source, buf[:]), START)
	testing.expect_value(t, algebra.format_equation(a.result, buf[:]), REFERENCE)
}

@(test)
given_nothing_was_applied_when_restart_is_clicked_then_no_animation_starts :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)

	_ = gp_click(&state, state.restart_node)

	testing.expect_value(t, state.formula_animation.duration, f32(0))
	gp_current_is(t, &state, START)
}

@(test)
given_a_restart_melt_when_it_plays_then_it_shows_the_banner_and_ends_on_time :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	gp_reach_reference_state(&state)
	gp_tick(&state, 10)
	_ = gp_click(&state, state.restart_node)
	rewind_seconds := GP_RESTART_DURATION / GP_REWIND_RATE

	gp_tick(&state, rewind_seconds * 0.5)
	capture: Gameplay_Test_Capture
	gp_draw(&state, ctx, &capture)
	testing.expect(t, gp_has(&capture, "« REWINDING · BACK TO THE START"), "restart banner")

	gp_tick(&state, rewind_seconds * 0.6)
	testing.expect_value(t, state.formula_animation.duration, f32(0))
}

@(test)
given_the_restart_timeline_when_sampled_then_one_formula_melts_before_the_other_forms :: proc(
	t: ^testing.T,
) {
	COUNT :: 9
	for i in 0 ..< COUNT {
		testing.expect_value(t, gp_restart_presence(0, i, COUNT, .Source), f32(1))
		testing.expect_value(t, gp_restart_presence(0, i, COUNT, .Result), f32(0))
		testing.expect_value(t, gp_restart_presence(1, i, COUNT, .Source), f32(0))
		testing.expect_value(t, gp_restart_presence(1, i, COUNT, .Result), f32(1))

		prev_source, prev_result := f32(1), f32(0)
		for step in 1 ..= 50 {
			time := f32(step) / 50
			source := gp_restart_presence(time, i, COUNT, .Source)
			result := gp_restart_presence(time, i, COUNT, .Result)
			testing.expectf(t, source <= prev_source, "t=%v i=%d: source only melts", time, i)
			testing.expectf(t, result >= prev_result, "t=%v i=%d: result only forms", time, i)
			prev_source, prev_result = source, result
		}
	}
}

// ============================================================================
// Feature: shader melt with the rect melt as fallback
//   Rule: while rewinding, each melting token is drawn alone into an offscreen
//         layer and composited through the melt effect. When the renderer has
//         no layers, or refuses one, the rect melt draws instead.
// ============================================================================

@(private = "file")
gp_layer_begin :: proc(area: shared.Rect) -> bool {
	c := (^Gameplay_Test_Capture)(context.user_ptr)
	if c == nil || c.refuse_layers { return false }
	c.layers_begun += 1
	if c.melt_count < len(c.melts) { c.melts[c.melt_count].layer = area }
	return true
}

@(private = "file")
gp_layer_end :: proc() {
	c := (^Gameplay_Test_Capture)(context.user_ptr)
	if c != nil { c.layers_ended += 1 }
}

@(private = "file")
gp_layer_melt :: proc(area: shared.Rect, params: shared.Melt_Params) {
	c := (^Gameplay_Test_Capture)(context.user_ptr)
	if c == nil || c.melt_count >= len(c.melts) { return }
	c.melts[c.melt_count].area = area
	c.melts[c.melt_count].params = params
	c.melt_count += 1
}

@(private = "file")
gp_layer_context :: proc() -> Context {
	ctx := gp_context()
	ctx.renderer.begin_layer = gp_layer_begin
	ctx.renderer.end_layer = gp_layer_end
	ctx.renderer.draw_melt = gp_layer_melt
	return ctx
}

// Divide by 3 → undo, drawn at 40% of the rewind: the move's own timeline is at
// 60%, where the 3 is part-way through cancelling (tokens mid-melt).
@(private = "file")
gp_draw_mid_rewind :: proc(t: ^testing.T, ctx: ^Context, capture: ^Gameplay_Test_Capture) {
	state := gp_open_divide(t, ctx)
	_ = gp_key(&state, .Undo)
	gp_tick(&state, GP_SCALE_DURATION / GP_REWIND_RATE * 0.4)
	gp_draw(&state, ctx^, capture)
}

@(test)
given_a_renderer_with_layers_when_a_rewind_melts_tokens_then_each_goes_through_the_melt_effect :: proc(
	t: ^testing.T,
) {
	ctx := gp_layer_context()
	capture: Gameplay_Test_Capture
	gp_draw_mid_rewind(t, &ctx, &capture)

	testing.expect(t, capture.melt_count > 0, "melting tokens use the shader")
	testing.expect_value(t, capture.layers_ended, capture.layers_begun)
	testing.expect_value(t, capture.layers_begun, capture.melt_count)
	for m in capture.melts[:capture.melt_count] {
		testing.expect_value(t, m.area, m.layer) // composite exactly the layer drawn
		testing.expectf(
			t,
			m.params.melt > 0 && m.params.melt < 1,
			"mid-melt, got %v",
			m.params.melt,
		)
		testing.expect(t, m.params.tile_h > 0, "the shader knows the tile height")
	}
	testing.expect(t, gp_has(&capture, "« REWINDING · DIVIDE BY 3"), "the overlay still draws")
}

@(test)
given_a_renderer_that_refuses_layers_when_a_rewind_melts_tokens_then_the_rect_melt_draws_them :: proc(
	t: ^testing.T,
) {
	ctx := gp_layer_context()
	capture: Gameplay_Test_Capture
	capture.refuse_layers = true
	gp_draw_mid_rewind(t, &ctx, &capture)

	testing.expect_value(t, capture.melt_count, 0)
	testing.expect_value(t, capture.layers_ended, 0)
	testing.expect(t, gp_has(&capture, "x"), "tokens still draw through the fallback")
}

@(test)
given_a_forward_move_when_drawn_with_layers_then_no_melt_effect_is_used :: proc(t: ^testing.T) {
	ctx := gp_layer_context()
	puzzle := gp_puzzle()
	puzzle.start = "3x = 18"
	state := init_gameplay(&ctx, puzzle, gp_run())
	_ = gp_click(&state, state.tile_nodes[0])
	_ = gp_key(&state, .Confirm)
	gp_tick(&state, GP_SCALE_DURATION * 0.7)

	capture: Gameplay_Test_Capture
	gp_draw(&state, ctx, &capture)

	testing.expect_value(t, capture.layers_begun, 0)
	testing.expect_value(t, capture.melt_count, 0)
}

@(test)
given_a_token_tile_when_its_melt_area_is_computed_then_it_covers_the_tile_and_room_to_drip :: proc(
	t: ^testing.T,
) {
	area := gp_melt_area(GP_TEST_TILE)

	testing.expect(
		t,
		area.x <= GP_TEST_TILE.x && area.x + area.w >= GP_TEST_TILE.x + GP_TEST_TILE.w,
		"covers the tile's width",
	)
	testing.expect_value(t, area.y, GP_TEST_TILE.y)
	testing.expect(
		t,
		area.y + area.h >= GP_TEST_TILE.y + GP_TEST_TILE.h * 1.8,
		"leaves room below to drip",
	)
}

// ============================================================================
// Feature: solving to a fraction
//   Rule: fractions are ordinary constants on screen: one tile, drawn stacked
//         (7 over a bar over 2, never inline "7/2"), and Divide by a is
//         always offered on "ax = c".
// ============================================================================

@(private = "file")
gp_open_fraction :: proc(ctx: ^Context, start: string = "2x + 1 = 8") -> Gameplay_State {
	puzzle := gp_puzzle()
	puzzle.start = start
	return init_gameplay(ctx, puzzle, gp_run())
}

@(test)
given_a_fraction_goal_when_gameplay_opens_then_the_goal_card_shows_the_fraction :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open_fraction(&ctx)
	capture: Gameplay_Test_Capture

	gp_draw(&state, ctx, &capture)

	gp_expect_all(t, &capture, {"END GOAL"})
	testing.expect(t, gp_has_in_order(&capture, {"x = ", "7", "2"}), "the goal stacks 7 over 2")
	testing.expect(t, !gp_has(&capture, "x = 7/2"), "the goal is not drawn inline")
}

// T11: the scale preparer carries the fractional result as one value tile.
@(test)
given_2x_equals_7_when_dividing_by_2_then_the_scale_animation_targets_one_fraction_tile :: proc(
	t: ^testing.T,
) {
	anim, ok := gp_prepare_scale(t, "2x = 7", .Divide_Both)
	if !ok { return }
	// source: 2 x = 7       result: x = 7/2
	testing.expect(t, anim.dividing, "the chip reads ÷")
	testing.expect(t, anim.cancelled[0], "the 2 is cleared by the chip")
	testing.expect_value(t, anim.value_lo, 3)
	testing.expect_value(t, anim.value_hi, 3)
	testing.expect_value(t, anim.result_lo, 2) // "7/2" is a single tile
	testing.expect_value(t, anim.result_hi, 2)
	result := anim.result_tokens.items[2]
	testing.expect_value(t, algebra.label_str(&result.text), "7/2")
}

@(test)
given_2x_equals_7_when_divide_is_applied_then_the_value_morphs_into_a_fraction :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open_fraction(&ctx, "2x = 7")

	_ = gp_click(&state, state.tile_nodes[0]) // the 2 of 2x
	_ = gp_key(&state, .Confirm)

	_, is_scale := state.formula_animation.payload.(Gameplay_Scale_Animation)
	testing.expect(t, is_scale, "Divide by 2 plays the scale animation")
	capture: Gameplay_Test_Capture
	gp_tick(&state, GP_SCALE_DURATION * 0.3)
	gp_draw(&state, ctx, &capture)
	gp_expect_all(t, &capture, {"DIVIDING BOTH SIDES BY 2", "÷2"})

	gp_tick(&state, GP_SCALE_DURATION)
	gp_draw(&state, ctx, &capture)
	testing.expect(t, gp_has_in_order(&capture, {"7", "2"}), "the result tile stacks 7 over 2")
	testing.expect(t, !gp_has(&capture, "7/2"), "the result tile is not drawn inline")
}

@(test)
given_the_fraction_puzzle_when_subtract_1_and_divide_by_2_are_applied_then_it_is_solved :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open_fraction(&ctx)
	gp_tick(&state, 12)

	_ = gp_click(&state, state.tile_nodes[3]) // the 1 of "+ 1"
	_ = gp_key(&state, .Confirm) // Subtract 1 → 2x = 7
	_ = gp_click(&state, state.tile_nodes[0]) // the 2 of 2x
	_ = gp_key(&state, .Confirm) // Divide by 2 → x = 7/2
	gp_tick(&state, 10)

	buf: [algebra.LABEL_CAP * 2]u8
	testing.expect_value(
		t,
		algebra.format_equation(workspace_current(&state.workspace), buf[:]),
		"x = 7/2",
	)
	testing.expect(t, workspace_solved(&state.workspace), "x = 7/2 solves the puzzle")
	testing.expect_value(t, state.elapsed, f32(12))
}

@(test)
given_a_fractional_constant_when_balanced_then_the_chip_shows_the_fraction :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open_fraction(&ctx, "x + 1/2 = 3")

	_ = gp_click(&state, state.tile_nodes[2]) // the 1/2 tile
	_ = gp_key(&state, .Confirm) // Subtract 1/2

	_, is_balance := state.formula_animation.payload.(Gameplay_Balance_Animation)
	testing.expect(t, is_balance, "Subtract 1/2 plays the balance animation")
	capture: Gameplay_Test_Capture
	gp_tick(&state, GP_BALANCE_DURATION * 0.3)
	gp_draw(&state, ctx, &capture)
	testing.expect(
		t,
		gp_has_in_order(&capture, {"−", "1", "2"}),
		"the chip stacks 1 over 2 after the sign",
	)
	testing.expect(t, !gp_has(&capture, "−1/2"), "the chip is not drawn inline")
}

@(test)
given_a_fraction_result_when_undone_then_the_integer_state_returns :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open_fraction(&ctx, "2x = 7")
	_ = gp_click(&state, state.tile_nodes[0])
	_ = gp_key(&state, .Confirm)
	gp_tick(&state, GP_SCALE_DURATION)

	_ = gp_key(&state, .Undo)
	gp_tick(&state, GP_SCALE_DURATION)

	buf: [algebra.LABEL_CAP * 2]u8
	testing.expect_value(
		t,
		algebra.format_equation(workspace_current(&state.workspace), buf[:]),
		"2x = 7",
	)
	testing.expect_value(t, state.formula_animation.duration, f32(0))
}

// ============================================================================
// Feature: category tabs filter the valid moves
//   Rule: no tab is active on open (every move shows); a tab narrows the list
//         to its category, clicking it again clears the filter. Tabs never
//         navigate; a tab with no moves is dimmed but still selectable.
// ============================================================================

@(test)
given_the_start_formula_when_no_tab_is_active_then_moves_of_every_category_are_listed :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	testing.expect(t, state.workspace.filter == nil, "no filter on open")
	// 3(x − 4) + 8 = 2x + 17 offers only Distribute (ARITHMETIC).
	testing.expect_value(t, state.workspace.moves.count, 1)
}

@(test)
given_a_tab_when_clicked_then_moves_are_filtered_and_no_puzzle_opens :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)

	navigation := gp_click(&state, state.tab_nodes[.Algebra])

	testing.expect(t, navigation == nil, "tabs never navigate")
	testing.expect_value(t, state.workspace.filter, Maybe(Category)(Category.Algebra))
	testing.expect_value(t, state.workspace.moves.count, 0)
	testing.expect_value(t, state.move_node_count, 0)

	_ = gp_click(&state, state.tab_nodes[.Arithmetic])
	testing.expect_value(t, state.workspace.moves.count, 1)
	testing.expect_value(t, state.workspace.moves.items[0].kind, algebra.Move_Kind.Distribute)
}

@(test)
given_an_active_tab_when_clicked_again_then_every_move_shows_again :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	_ = gp_click(&state, state.tab_nodes[.Logic])
	testing.expect_value(t, state.workspace.moves.count, 0)

	_ = gp_click(&state, state.tab_nodes[.Logic])

	testing.expect(t, state.workspace.filter == nil, "filter cleared")
	testing.expect_value(t, state.workspace.moves.count, 1)
}

@(test)
given_a_filter_when_a_move_is_applied_then_the_filter_stays_on :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	_ = gp_click(&state, state.tab_nodes[.Arithmetic])
	_ = gp_click(&state, state.tile_nodes[0]) // the grouped term
	_ = gp_key(&state, .Confirm) // Distribute 3

	testing.expect_value(t, workspace_step(&state.workspace), 1)
	testing.expect_value(t, state.workspace.filter, Maybe(Category)(Category.Arithmetic))
	for m in state.workspace.moves.items[:state.workspace.moves.count] {
		testing.expect_value(t, move_category(m.kind), Category.Arithmetic)
	}
}

@(test)
given_a_filter_when_the_moves_panel_is_drawn_then_its_subtitle_names_the_category :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	_ = gp_click(&state, state.tab_nodes[.Algebra])
	capture: Gameplay_Test_Capture

	gp_draw(&state, ctx, &capture)

	gp_expect_all(t, &capture, {"0 valid moves · whole equation · ALGEBRA"})
}

@(test)
given_a_move_card_when_drawn_then_it_names_the_category_of_its_move :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture

	gp_draw(&state, ctx, &capture)

	testing.expect(
		t,
		gp_has_in_order(&capture, {"RECOMMENDED", "ARITHMETIC", "Distributive property"}),
		"the Distribute card is tagged ARITHMETIC",
	)
}

@(test)
given_an_algebra_puzzle_when_drawn_then_its_own_category_leads_the_brief :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture

	gp_draw(&state, ctx, &capture)

	testing.expect(
		t,
		gp_has_in_order(
			&capture,
			{"ALGEBRA", "Preserve equivalence. Transform the formula into its final form."},
		),
		"the home category precedes the brief",
	)
}

@(test)
given_an_arithmetic_puzzle_when_gameplay_opens_then_its_category_rules_and_goal_are_shown :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	first, _ := first_puzzle_in(.Arithmetic)
	state := init_gameplay(&ctx, PUZZLES[first], gp_run())
	capture: Gameplay_Test_Capture

	gp_draw(&state, ctx, &capture)

	info := CATEGORIES[.Arithmetic]
	gp_expect_all(t, &capture, {info.objective, info.rule, info.completion_rule, "14"})
	testing.expect(
		t,
		!gp_has(&capture, "x alone on the left, equal to a number."),
		"no algebra rule",
	)
}

@(test)
given_an_arithmetic_puzzle_when_played_through_the_tiles_then_it_is_solved :: proc(t: ^testing.T) {
	ctx := gp_context()
	first, _ := first_puzzle_in(.Arithmetic)
	state := init_gameplay(&ctx, PUZZLES[first], gp_run())
	// 2 + 3 × 4 → tiles: 2 + 3 × 4; select the product (the 3), apply Multiply.
	_ = gp_click(&state, state.tile_nodes[2])
	_ = gp_key(&state, .Confirm)
	// 2 + 12 → select the 2, apply Combine constants.
	_ = gp_click(&state, state.tile_nodes[0])
	_ = gp_key(&state, .Confirm)

	testing.expect(t, workspace_solved(&state.workspace), "2 + 3 × 4 evaluates to 14")
}

// ============================================================================
// Feature: multiply constants animation
//   Rule: the tiles of "a × b" (both factors and the ×) are pulled into the
//         single number that replaces them.
// ============================================================================

@(test)
given_a_product_when_multiplied_then_its_three_tiles_are_pulled_into_the_value :: proc(
	t: ^testing.T,
) {
	source, _ := algebra.parse_expression("2 + 3 × 4")
	moves := algebra.valid_moves(source)
	testing.expect_value(t, moves.count, 1)
	if moves.count != 1 { return }
	result, _ := algebra.apply_move(source, moves.items[0])

	anim, duration, ok := gameplay_prepare_product_animation(source, result, moves.items[0])

	testing.expect(t, ok, "Multiply 3 × 4 should animate")
	testing.expect_value(t, duration, GP_MAGNET_DURATION)
	testing.expect_value(t, anim.pair_count, 3)
	// source tiles: 2 + 3 × 4  → result tiles: 2 + 12
	for i in 0 ..< anim.pair_count {
		testing.expect_value(t, anim.source_indices[i], 2 + i)
		testing.expect_value(t, anim.destination_indices[i], 2)
	}
}

@(test)
given_a_negative_product_on_the_right_when_multiplied_then_the_sign_stays_put :: proc(
	t: ^testing.T,
) {
	source, _ := algebra.parse_equation("x = 1 − 2 × 3")
	result, _ := algebra.parse_equation("x = 1 − 6")
	tokens := algebra.tokenize(source)
	// The product term owns tiles 4 .. 6 ("2 × 3"); the − before it is an operator.
	move := algebra.Move {
		kind   = .Multiply_Constants,
		side   = .Right,
		target = tokens.items[4].term,
	}

	anim, _, ok := gameplay_prepare_product_animation(source, result, move)

	testing.expect(t, ok, "the product should animate")
	testing.expect_value(t, anim.pair_count, 3)
	testing.expect_value(t, anim.source_indices[0], 4)
	testing.expect_value(t, anim.destination_indices[0], 4)
}

@(test)
given_an_arithmetic_puzzle_when_multiply_is_applied_then_the_magnet_animation_plays :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	first, _ := first_puzzle_in(.Arithmetic)
	state := init_gameplay(&ctx, PUZZLES[first], gp_run())
	_ = gp_click(&state, state.tile_nodes[2]) // the 3 of 3 × 4
	_ = gp_key(&state, .Confirm)

	_, is_magnet := state.formula_animation.payload.(Gameplay_Magnet_Animation)
	testing.expect(t, is_magnet, "Multiply 3 × 4 plays the magnet animation")
	testing.expect_value(t, state.formula_animation.duration, GP_MAGNET_DURATION)
}

// ============================================================================
// Feature: par and hints on the Transformation screen
//   Rule: the formula panel shows PAR beside STEP; HINT, under the goal card,
//         readies the next move of a shortest solution without applying it.
// ============================================================================

@(test)
given_the_screen_when_drawn_then_the_par_and_the_hint_button_show :: proc(t: ^testing.T) {
	ctx := gp_context()
	s := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture
	gp_draw(&s, ctx, &capture)
	gp_expect_all(t, &capture, {"STEP 00", "PAR 4", GP_HINT_LABEL})
}

@(test)
given_the_hint_button_when_laid_out_then_it_sits_in_the_goal_panel_under_the_goal_card :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	s := gp_open(t, &ctx)
	hint := s.tree.nodes[s.hint_node].rect
	testing.expect_value(t, hint, gp_rect_hint(s.origin_x))
	panel := gp_rect_goal(s.origin_x)
	card := gp_rect_target(s.origin_x)
	testing.expect(t, hint.w > 0 && hint.h > 0, "the button has a size")
	testing.expect(
		t,
		hint.x >= panel.x &&
		hint.x + hint.w <= panel.x + panel.w &&
		hint.y + hint.h <= panel.y + panel.h,
		"inside the goal panel",
	)
	testing.expect(t, hint.y >= card.y + card.h, "under the goal card")
	testing.expect(
		t,
		hint.x == card.x && hint.w == card.w,
		"in the goal card's column, as wide as it",
	)
	// The completion rule (left column, from panel.x + 24) ends before it.
	rule := CATEGORIES[.Algebra].completion_rule
	rule_end := panel.x + 24 + puzzle_test_measure_text(rule, 14, s.fonts.ui)
	testing.expect(t, rule_end < hint.x, "clear of the completion rule")
	testing.expect(t, s.hint_node != s.apply_node, "HINT is its own button")
}

@(test)
given_the_hint_button_when_clicked_then_the_hinted_move_is_ready_in_view_but_not_applied :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	s := gp_open(t, &ctx)
	hint, _, ok := workspace_hint(&s.workspace)
	if !testing.expect(t, ok, "the start has a hint") { return }

	_ = gp_click(&s, s.hint_node)

	w := &s.workspace
	testing.expect_value(t, workspace_step(w), 0)
	if !testing.expect(t, w.selected_move < w.moves.count, "a move is chosen") { return }
	testing.expect_value(t, w.moves.items[w.selected_move], hint)
	if !testing.expect(t, w.selected_move < s.move_node_count, "its card exists") { return }
	card := s.tree.nodes[s.move_nodes[w.selected_move]].rect
	view := gp_moves_view_rect(s.origin_x)
	testing.expect(
		t,
		card.y >= view.y && card.y + card.h <= view.y + view.h,
		"the hinted card is in view",
	)
}

@(test)
given_each_inferred_goal_puzzle_when_played_by_the_hint_and_apply_buttons_then_it_is_solved_at_par :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	for puzzle in PUZZLES {
		if goal_is_authored(puzzle.category) { continue }
		s := init_gameplay(&ctx, puzzle, gp_run())
		for _ in 0 ..< puzzle.par {
			_ = gp_click(&s, s.hint_node)
			_ = gp_click(&s, s.apply_node)
			gp_tick(&s, 5) // let the move's animation finish
		}
		w := &s.workspace
		if !testing.expectf(
			t,
			workspace_solved(w) && workspace_step(w) == puzzle.par,
			"%s: %d moves by HINT and APPLY, solved %v, par %d",
			puzzle.title,
			workspace_step(w),
			workspace_solved(w),
			puzzle.par,
		) {
			return
		}
		capture: Gameplay_Test_Capture
		gp_draw(&s, ctx, &capture)
		buf: [32]u8
		par := fmt.bprintf(buf[:], "PAR %d", puzzle.par)
		if !testing.expectf(t, gp_has(&capture, par), "%s: draws %q", puzzle.title, par) { return }
	}
}

@(test)
given_the_screen_paused_or_solved_when_hint_is_clicked_then_nothing_changes :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	s := gp_open(t, &ctx)
	_ = gp_key(&s, .Pause)
	_ = gp_click(&s, s.hint_node)
	w := &s.workspace
	testing.expect(t, w.selection == nil && w.selected_op == -1, "paused: nothing selected")

	puzzle := gp_puzzle()
	puzzle.start, puzzle.par = "x + 7 = 12", 1
	s = init_gameplay(&ctx, puzzle, gp_run())
	_ = gp_click(&s, s.hint_node)
	_ = gp_click(&s, s.apply_node)
	gp_tick(&s, 5)
	w = &s.workspace
	if !testing.expect(t, workspace_solved(w), "solved by one hint") { return }
	_ = gp_click(&s, s.hint_node)
	testing.expect(t, w.selection == nil && w.selected_op == -1, "solved: nothing selected")
	testing.expect_value(t, workspace_step(w), 1)
}

@(test)
given_a_card_below_the_visible_ones_when_revealed_then_the_moves_panel_scrolls_to_it :: proc(
	t: ^testing.T,
) {
	// The helper HINT uses to bring its card into view.
	count := GP_MOVES_VISIBLE_MAX + 3
	view := gp_moves_view_rect(0)
	for index in ([?]int{count - 1, 0, GP_MOVES_VISIBLE_MAX}) {
		scroll: f32 = index == 0 ? 500 : 0
		gp_reveal_card(&scroll, 0, index, count)
		card := gp_move_card_rect(0, index, count)
		card.y -= scroll
		if !testing.expectf(
			t,
			card.y >= view.y && card.y + card.h <= view.y + view.h + 0.01,
			"card %d of %d is in view after scrolling to %v",
			index,
			count,
			scroll,
		) {
			return
		}
	}
	scroll: f32 = 7
	gp_reveal_card(&scroll, 0, count, count) // out of range: no change
	testing.expect_value(t, scroll, 7)
}

@(private = "file")
gp_tile_named :: proc(s: ^Gameplay_State, text: string) -> int {
	for i in 0 ..< s.tile_node_count {
		if algebra.label_str(&s.tokens.items[i].text) == text { return s.tile_nodes[i] }
	}
	return -1
}

@(test)
given_the_equals_tile_when_clicked_then_the_scope_is_the_whole_equation :: proc(t: ^testing.T) {
	ctx := gp_context()
	state := gp_open(t, &ctx)
	capture: Gameplay_Test_Capture
	equals := gp_tile_named(&state, "=")
	if !testing.expect(t, equals >= 0, "the formula should show its = tile") { return }

	_ = gp_click(&state, equals)
	gp_draw(&state, ctx, &capture)

	testing.expect(t, state.selection.kind == .Operator, "= is selected as an operator")
	gp_expect_all(t, &capture, {GP_SCOPE_WHOLE_EQUATION})
}

@(test)
given_an_expression_puzzle_when_drawn_then_the_scope_names_the_whole_expression_or_the_part :: proc(
	t: ^testing.T,
) {
	ctx := gp_context()
	puzzle := gp_puzzle()
	puzzle.category = .Arithmetic
	puzzle.start = "3 × 4 − 2 × 5"
	state := init_gameplay(&ctx, puzzle, gp_run())
	capture: Gameplay_Test_Capture

	gp_draw(&state, ctx, &capture)
	gp_expect_all(t, &capture, {GP_SCOPE_WHOLE_EXPRESSION})
	testing.expect_value(t, gp_count(&capture, GP_SCOPE_WHOLE_EQUATION), 0)

	times := gp_tile_named(&state, "×") // the first ×: 3 × 4
	if !testing.expect(t, times >= 0, "the expression should show its × tile") { return }
	_ = gp_click(&state, times)
	gp_draw(&state, ctx, &capture)
	gp_expect_all(t, &capture, {"SCOPE: 3 × 4"})

	minus := gp_tile_named(&state, "−")
	if !testing.expect(t, minus >= 0, "the expression should show its − tile") { return }
	_ = gp_click(&state, minus)
	gp_draw(&state, ctx, &capture)
	gp_expect_all(t, &capture, {"SCOPE: 3 × 4 − 2 × 5"})
}

@(test)
given_a_long_scope_when_drawn_then_it_shrinks_to_fit_beside_the_legend :: proc(t: ^testing.T) {
	ctx := gp_context()
	puzzle := gp_puzzle()
	puzzle.start = "3(x − 4 + 2x + 5 − 4x + 1 + 7x − 9 + 6x) = 17"
	state := init_gameplay(&ctx, puzzle, gp_run())
	capture: Gameplay_Test_Capture
	gp_draw(&state, ctx, &capture)
	full := gp_size_of(&capture, GP_SCOPE_WHOLE_EQUATION)
	if !testing.expect(t, full > 0, "the whole-equation scope is drawn first") { return }

	_ = gp_click(&state, state.tile_nodes[0]) // the 3: the whole grouped term
	gp_draw(&state, ctx, &capture)

	size := gp_size_of(&capture, "SCOPE: 3(x − 4 + 2x + 5 − 4x + 1 + 7x − 9 + 6x)")
	if !testing.expect(t, size > 0, "the scope names the grouped term") { return }
	testing.expectf(t, size < full, "the long scope shrinks below %v, got %v", full, size)
}

@(private = "file")
gp_size_of :: proc(capture: ^Gameplay_Test_Capture, want: string) -> i32 {
	for i in 0 ..< capture.count {
		if capture.text[i] == want { return capture.sizes[i] }
	}
	return 0
}
