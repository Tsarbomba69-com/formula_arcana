package features

import "../core"
import "../logic"
import "../shared"
import "core:testing"

// ============================================================================
// BDD scenarios for the LOGIC gameplay screen, and how LOGIC puzzles reach it.
// Renderer is faked: no window, no raylib (as in gameplay_test).
// ============================================================================

// ---- helpers -----------------------------------------------------------------

@(private = "file")
MIRROR :: 0 // ¬(p ∧ q) ⟶ ¬p ∨ ¬q, par 1
@(private = "file")
BROKEN_PROMISE :: 3 // ¬(p → q) ⟶ p ∧ ¬q, par 3

// Five moves at the whole formula: one more card than the panel shows.
@(private = "file")
ECHO :: Puzzle {
	title    = "ECHO",
	category = .Logic,
	start    = "(p ∨ q) ∧ (p ∨ q)",
	goal     = "p ∨ q",
	par      = 1,
	rating   = 1,
	brief    = "Saying it twice says nothing more.",
}

@(private = "file")
lg_capture_text :: proc(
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

@(private = "file")
lg_context :: proc() -> Context {
	return {
		viewport = shared.viewport_of(1440, 900),
		renderer = {
			measure_text = puzzle_test_measure_text,
			draw_text = lg_capture_text,
			fill_rect = proc(_: shared.Rect, _: shared.Color) {  },
			outline_rect = proc(_: shared.Rect, _: f32, _: shared.Color) {  },
			draw_texture = proc(_: shared.Texture_Id, _: shared.Rect, _: shared.Color) {  },
		},
	}
}

@(private = "file")
lg_run :: proc() -> Run_Info {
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
lg_open_puzzle :: proc(
	t: ^testing.T,
	ctx: ^Context,
	puzzle: Puzzle,
	loc := #caller_location,
) -> Logic_Gameplay_State {
	state := init_logic_gameplay(ctx, puzzle, lg_run())
	testing.expectf(t, state.tree.count > 0, "%s builds its UI tree", puzzle.title, loc = loc)
	return state
}

@(private = "file")
lg_open :: proc(
	t: ^testing.T,
	ctx: ^Context,
	index: int,
	loc := #caller_location,
) -> Logic_Gameplay_State {
	return lg_open_puzzle(t, ctx, puzzles_in(.Logic)[index], loc)
}

@(private = "file")
lg_key :: proc(s: ^Logic_Gameplay_State, key: shared.Nav_Key) -> core.Navigation {
	return update_logic_gameplay(s, {shared.Key_Input{key}})
}

@(private = "file")
lg_center :: proc(s: ^Logic_Gameplay_State, node: int) -> shared.Vec2 {
	rect := s.tree.nodes[node].rect
	return {(rect.x + rect.w / 2) * s.viewport.scale, (rect.y + rect.h / 2) * s.viewport.scale}
}

@(private = "file")
lg_click :: proc(s: ^Logic_Gameplay_State, node: int) -> core.Navigation {
	p := lg_center(s, node)
	_ = update_logic_gameplay(s, {shared.Mouse_Input{position = p, pressed = true}})
	return update_logic_gameplay(s, {shared.Mouse_Input{position = p, released = true}})
}

@(private = "file")
lg_tick :: proc(s: ^Logic_Gameplay_State, dt: f32) {
	_ = update_logic_gameplay(s, {shared.Tick_Input{dt = dt}})
}

// Index (into tiles / tile_nodes) of the nth tile reading `text`; -1 if none.
@(private = "file")
lg_tile :: proc(
	t: ^testing.T,
	s: ^Logic_Gameplay_State,
	text: string,
	nth := 0,
	loc := #caller_location,
) -> int {
	seen := 0
	for i in 0 ..< min(s.tile_node_count, s.tiles.count) {
		if s.tiles.items[i].text != text { continue }
		if seen == nth { return i }
		seen += 1
	}
	testing.expectf(t, false, "no tile #%d reading %q on screen", nth, text, loc = loc)
	return -1
}

// Clicks the nth tile reading `text`, as the player would.
@(private = "file")
lg_click_tile :: proc(
	t: ^testing.T,
	s: ^Logic_Gameplay_State,
	text: string,
	nth := 0,
	loc := #caller_location,
) -> bool {
	i := lg_tile(t, s, text, nth, loc)
	if i < 0 { return false }
	_ = lg_click(s, s.tile_nodes[i])
	return true
}

// Clicks the card of the offered move with this rule and direction.
@(private = "file")
lg_click_move :: proc(
	t: ^testing.T,
	s: ^Logic_Gameplay_State,
	rule: logic.Rule,
	direction: logic.Direction,
	loc := #caller_location,
) -> bool {
	for m, i in s.workspace.moves.items[:s.workspace.moves.count] {
		if m.rule != rule || m.direction != direction { continue }
		if !testing.expectf(t, i < s.move_node_count, "%v has a card", rule, loc = loc) {
			return false
		}
		_ = lg_click(s, s.move_nodes[i])
		return true
	}
	testing.expectf(t, false, "%v %v is not offered", rule, direction, loc = loc)
	return false
}

@(private = "file")
lg_draw :: proc(s: ^Logic_Gameplay_State, ctx: Context, capture: ^Gameplay_Test_Capture) {
	capture.count = 0
	capture.used = 0
	previous_user_ptr := context.user_ptr
	context.user_ptr = rawptr(capture)
	defer context.user_ptr = previous_user_ptr
	draw_logic_gameplay(s, ctx)
}

@(private = "file")
lg_has :: proc(capture: ^Gameplay_Test_Capture, want: string) -> bool {
	for text in capture.text[:capture.count] {
		if text == want { return true }
	}
	return false
}

@(private = "file")
lg_has_in_order :: proc(capture: ^Gameplay_Test_Capture, want: []string) -> bool {
	next := 0
	for text in capture.text[:capture.count] {
		if next < len(want) && text == want[next] { next += 1 }
	}
	return next == len(want)
}

@(private = "file")
lg_expect_all :: proc(
	t: ^testing.T,
	capture: ^Gameplay_Test_Capture,
	want: []string,
	loc := #caller_location,
) {
	for text in want {
		testing.expectf(t, lg_has(capture, text), "%q is drawn", text, loc = loc)
	}
}

@(private = "file")
lg_expect_current :: proc(
	t: ^testing.T,
	s: ^Logic_Gameplay_State,
	want: string,
	loc := #caller_location,
) {
	buf: [logic.LABEL_CAP * 2]u8
	testing.expect_value(
		t,
		logic.format_formula(logic_workspace_current(&s.workspace), buf[:]),
		want,
		loc = loc,
	)
}

// The tree stays in step with the session: a node per tile and per move.
@(private = "file")
lg_expect_in_step :: proc(t: ^testing.T, s: ^Logic_Gameplay_State, loc := #caller_location) {
	tiles := logic.formula_tiles(logic_workspace_current(&s.workspace))
	testing.expectf(
		t,
		s.tiles.count == tiles.count && s.tile_node_count == tiles.count,
		"%d tiles, %d tile nodes; the formula has %d",
		s.tiles.count,
		s.tile_node_count,
		tiles.count,
		loc = loc,
	)
	testing.expectf(
		t,
		s.move_node_count == s.workspace.moves.count,
		"%d move cards for %d moves",
		s.move_node_count,
		s.workspace.moves.count,
		loc = loc,
	)
}

// ============================================================================
// Feature: LOGIC puzzles open the LOGIC screen
//   Rule: a catalog puzzle whose goal is authored opens Logic_Gameplay_State;
//         the others still open the Transformation screen.
// ============================================================================

@(test)
given_a_logic_puzzle_in_the_catalog_when_entered_then_the_logic_screen_opens :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	logic_puzzles := puzzles_in(.Logic)
	if !testing.expect(t, len(logic_puzzles) > 0, "the LOGIC catalog is not empty") { return }
	index := puzzle_index(&logic_puzzles[MIRROR])
	if !testing.expectf(t, index >= 0, "%s is part of PUZZLES", logic_puzzles[MIRROR].title) {
		return
	}

	screen := enter(core.Go_Gameplay{puzzle_index = index}, &ctx)

	s, ok := screen.(Logic_Gameplay_State)
	if !testing.expect(t, ok, "a LOGIC puzzle opens the LOGIC screen") { return }
	testing.expect_value(t, s.puzzle.title, logic_puzzles[MIRROR].title)
	lg_expect_current(t, &s, "¬(p ∧ q)")
}

@(test)
given_an_algebra_puzzle_when_entered_then_the_transformation_screen_still_opens :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	screen := enter(core.Go_Gameplay{puzzle_index = 0}, &ctx)
	_, ok := screen.(Gameplay_State)
	testing.expect(t, ok, "an ALGEBRA puzzle opens Transformation")
}

@(test)
given_the_logic_section_when_puzzle_selection_draws_then_cards_show_authored_goals :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	state := init_puzzle_select(&ctx, .Normal)
	capture: Gameplay_Test_Capture
	capture.count, capture.used = 0, 0
	previous_user_ptr := context.user_ptr
	context.user_ptr = rawptr(&capture)
	draw_puzzle_select(&state, ctx)
	context.user_ptr = previous_user_ptr

	logic_puzzles := puzzles_in(.Logic)
	for &puzzle in logic_puzzles {
		if !testing.expectf(t, puzzle_index(&puzzle) >= 0, "%s has a card", puzzle.title) {
			return
		}
		testing.expectf(t, lg_has(&capture, puzzle.title), "%s card is drawn", puzzle.title)
		testing.expectf(
			t,
			lg_has(&capture, puzzle.goal),
			"%s card shows %q",
			puzzle.title,
			puzzle.goal,
		)
	}
	// Only PHYSICS is still coming soon.
	soon := 0
	for text in capture.text[:capture.count] {
		if text == "coming soon" { soon += 1 }
	}
	testing.expect_value(t, soon, 1)
}

@(test)
given_a_logic_card_when_clicked_then_that_puzzle_is_requested :: proc(t: ^testing.T) {
	ctx := lg_context()
	state := init_puzzle_select(&ctx, .Normal)
	logic_puzzles := puzzles_in(.Logic)
	index := puzzle_index(&logic_puzzles[BROKEN_PROMISE])
	if !testing.expect(t, index >= 0, "the puzzle is part of PUZZLES") { return }

	position := puzzle_test_card_position(&state, index)
	_ = update_puzzle_select(&state, {shared.Mouse_Input{position = position, pressed = true}})
	navigation := update_puzzle_select(
		&state,
		{shared.Mouse_Input{position = position, released = true}},
	)

	gameplay, ok := navigation.(core.Go_Gameplay)
	testing.expect(t, ok, "clicking a LOGIC card requests gameplay")
	if ok { testing.expect_value(t, gameplay.puzzle_index, index) }
}

// ============================================================================
// Feature: opening the LOGIC screen
//   Rule: it opens on the start formula, whole formula selected, its moves
//         offered as cards and the apply button focused.
// ============================================================================

@(test)
given_a_logic_puzzle_when_the_screen_opens_then_the_start_formula_and_its_moves_are_ready :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, MIRROR)

	lg_expect_current(t, &s, "¬(p ∧ q)")
	testing.expect_value(t, s.workspace.selection, logic_workspace_current(&s.workspace).root)
	testing.expect_value(t, s.workspace.moves.count, 2) // De Morgan, add ¬¬
	lg_expect_in_step(t, &s)
	testing.expect_value(t, s.ix.focus, s.apply_node)
	testing.expect(t, s.apply_node != s.hint_node, "apply and hint are separate buttons")
	testing.expect_value(t, s.elapsed, 0)
}

@(test)
given_the_logic_screen_opens_when_drawn_then_it_shows_puzzle_formula_goal_moves_and_history :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, MIRROR)
	capture: Gameplay_Test_Capture

	lg_draw(&s, ctx, &capture)

	puzzle := puzzles_in(.Logic)[MIRROR]
	lg_expect_all(
		t,
		&capture,
		{
			"ARCANE TRIALS / Easy",
			"ROUND 07 / 10",
			"00:00",
			puzzle.title,
			puzzle.brief,
			"LOGIC",
			CATEGORIES[.Logic].objective,
			"CURRENT FORMULA",
			"STEP 00",
			"PAR 1",
			LOGIC_SCOPE_WHOLE,
			"¬p ∨ ¬q", // the goal (and the preview of De Morgan)
			"VALID TRANSFORMATIONS",
			"De Morgan's law",
			"¬(a ∧ b) ≡ ¬a ∨ ¬b",
			"TRANSFORMATION HISTORY",
			INITIAL_TITLE,
			LOGIC_INITIAL_NOTE,
			"APPLY TRANSFORM",
			"UNDO LAST",
			"RESTART",
			LOGIC_HINT_LABEL,
		},
	)
	testing.expect(
		t,
		lg_has_in_order(&capture, {"¬", "(", "p", "∧", "q", ")"}),
		"the tiles read ¬ ( p ∧ q )",
	)
	testing.expect(t, !lg_has(&capture, LOGIC_SOLVED_TEXT), "not solved yet")
}

@(test)
given_the_logic_screen_when_laid_out_then_tiles_read_left_to_right_and_cards_sit_in_their_panel :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, BROKEN_PROMISE)
	if !testing.expect(t, s.tile_node_count > 1, "tiles are laid out") { return }

	formula := gp_rect_formula(s.origin_x)
	for i in 0 ..< s.tile_node_count {
		rect := s.tree.nodes[s.tile_nodes[i]].rect
		testing.expectf(
			t,
			rect.w > 0 &&
			rect.h > 0 &&
			shared.contains_point(formula, {rect.x, rect.y}) &&
			shared.contains_point(formula, {rect.x + rect.w, rect.y + rect.h}),
			"tile %d at %v is inside the formula panel %v",
			i,
			rect,
			formula,
		)
		if i > 0 {
			previous := s.tree.nodes[s.tile_nodes[i - 1]].rect
			testing.expectf(
				t,
				previous.x + previous.w <= rect.x,
				"tile %d starts after tile %d ends",
				i,
				i - 1,
			)
		}
	}
	moves := gp_rect_moves(s.origin_x)
	for i in 0 ..< s.move_node_count {
		rect := s.tree.nodes[s.move_nodes[i]].rect
		testing.expectf(
			t,
			rect.x >= moves.x && rect.x + rect.w <= moves.x + moves.w,
			"card %d at %v sits in the moves panel %v",
			i,
			rect,
			moves,
		)
	}
}

// ============================================================================
// Feature: selecting part of the formula
//   Rule: clicking a tile selects the part it names: its tiles light up, the
//         scope names it, and its moves become the cards. Clicking the
//         selected part again goes back to the whole formula.
// ============================================================================

@(test)
given_the_logic_screen_when_a_connective_tile_is_clicked_then_its_part_is_selected_and_lit :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, MIRROR)
	capture: Gameplay_Test_Capture

	// When: ∧ is clicked.
	if !lg_click_tile(t, &s, "∧") { return }

	// Then: p ∧ q is selected, its tiles lit (brackets too), the ¬ not.
	and_tile := lg_tile(t, &s, "∧")
	testing.expect_value(t, s.workspace.selection, s.tiles.items[and_tile].node)
	lit := [?]string{"(", "p", "∧", "q", ")"}
	for text in lit {
		testing.expectf(
			t,
			logic_gameplay_tile_selected(&s, lg_tile(t, &s, text)),
			"%q is part of the selection",
			text,
		)
	}
	testing.expect(t, !logic_gameplay_tile_selected(&s, lg_tile(t, &s, "¬")), "¬ is outside it")
	lg_expect_in_step(t, &s)
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "SCOPE: p ∧ q"), "the scope names the part")

	// When: it is clicked again. Then: the whole formula, nothing lit.
	lg_click_tile(t, &s, "∧")
	testing.expect_value(t, s.workspace.selection, logic_workspace_current(&s.workspace).root)
	for i in 0 ..< s.tile_node_count {
		testing.expectf(t, !logic_gameplay_tile_selected(&s, i), "tile %d is not lit", i)
	}
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, LOGIC_SCOPE_WHOLE), "the scope is the whole formula")
}

// ============================================================================
// Feature: choosing and applying a move
//   Rule: a card click or Up / Down only moves the cursor (the preview
//         follows); Confirm or APPLY TRANSFORM applies, the history grows and
//         the tree follows the new formula.
// ============================================================================

@(test)
given_offered_moves_when_up_and_down_are_pressed_then_the_cursor_wraps_and_nothing_applies :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, MIRROR) // two moves
	_ = lg_key(&s, .Down)
	testing.expect_value(t, s.workspace.selected_move, 1)
	_ = lg_key(&s, .Down)
	testing.expect_value(t, s.workspace.selected_move, 0) // wrapped
	_ = lg_key(&s, .Up)
	testing.expect_value(t, s.workspace.selected_move, 1) // wrapped back
	testing.expect_value(t, logic_workspace_step(&s.workspace), 0)
}

@(test)
given_a_move_card_when_clicked_then_it_is_selected_and_previewed_not_applied :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, MIRROR)
	capture: Gameplay_Test_Capture

	if !lg_click_move(t, &s, .Double_Negation, .Backward) { return }

	testing.expect_value(t, s.workspace.selected_move, 1)
	testing.expect_value(t, logic_workspace_step(&s.workspace), 0)
	preview, ok := logic_workspace_preview(&s.workspace)
	testing.expect(t, ok, "the move has a preview")
	buf: [logic.LABEL_CAP * 2]u8
	lg_draw(&s, ctx, &capture)
	want := logic.format_formula(preview, buf[:])
	testing.expectf(t, lg_has(&capture, want), "the preview %q is drawn", want)
}

@(test)
given_a_selected_move_when_confirm_is_pressed_then_it_is_applied_and_recorded :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, BROKEN_PROMISE)
	capture: Gameplay_Test_Capture

	if !lg_click_tile(t, &s, "→") { return }
	if !lg_click_move(t, &s, .Implication, .Forward) { return }
	_ = lg_key(&s, .Confirm)

	lg_expect_current(t, &s, "¬(¬p ∨ q)")
	testing.expect_value(t, logic_workspace_step(&s.workspace), 1)
	lg_expect_in_step(t, &s)
	lg_draw(&s, ctx, &capture)
	lg_expect_all(t, &capture, {"STEP 01", "PAR 3", "Implication", "a → b ≡ ¬a ∨ b"})
}

@(test)
given_a_selected_move_when_the_apply_button_is_clicked_then_it_is_applied :: proc(t: ^testing.T) {
	ctx := lg_context()
	s := lg_open(t, &ctx, MIRROR)
	_ = lg_click(&s, s.apply_node)
	lg_expect_current(t, &s, "¬p ∨ ¬q")
	testing.expect_value(t, logic_workspace_step(&s.workspace), 1)
}

@(test)
given_more_moves_than_the_panel_shows_when_the_wheel_turns_over_it_then_the_cards_scroll :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open_puzzle(t, &ctx, ECHO)
	if !testing.expect(t, s.move_node_count > GP_MOVES_VISIBLE_MAX, "the cards overflow") {
		return
	}
	last := s.move_nodes[s.move_node_count - 1]
	before := s.tree.nodes[last].rect

	// Given: the last card is below the panel, so clicking where it is does nothing.
	_ = lg_click(&s, last)
	testing.expect(
		t,
		s.workspace.selected_move != s.move_node_count - 1,
		"a hidden card can't be clicked",
	)

	// When: the wheel turns down over the panel.
	view := gp_moves_view_rect(s.origin_x)
	over := shared.Vec2{view.x + view.w / 2, view.y + view.h / 2} * s.viewport.scale
	_ = update_logic_gameplay(&s, {shared.Mouse_Input{position = over, wheel = -10}})

	// Then: the cards moved up, and the last one can be clicked.
	testing.expect(t, s.moves_scroll_y > 0, "the panel scrolled")
	testing.expect(t, s.tree.nodes[last].rect.y < before.y, "the last card moved up")
	_ = lg_click(&s, last)
	testing.expect_value(t, s.workspace.selected_move, s.move_node_count - 1)
}

// ============================================================================
// Feature: completing a LOGIC puzzle
//   Rule: reaching the goal stops the clock, says so, and offers nothing
//         more to apply.
// ============================================================================

@(test)
given_the_broken_promise_when_played_through_the_screen_then_it_is_solved_at_par :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, BROKEN_PROMISE)
	capture: Gameplay_Test_Capture

	// When: implication, De Morgan on the whole, then ¬¬p cleared.
	lg_click_tile(t, &s, "→")
	lg_click_move(t, &s, .Implication, .Forward)
	_ = lg_click(&s, s.apply_node)
	lg_click_tile(t, &s, "∨") // the selected part: back to the whole formula
	lg_click_move(t, &s, .De_Morgan, .Forward)
	_ = lg_click(&s, s.apply_node)
	lg_click_tile(t, &s, "¬") // the first ¬ selects ¬¬p
	lg_click_move(t, &s, .Double_Negation, .Forward)
	_ = lg_key(&s, .Confirm)

	// Then: solved at par, said on screen, no cards, the clock stopped.
	lg_expect_current(t, &s, "p ∧ ¬q")
	testing.expect(t, logic_workspace_solved(&s.workspace), "solved")
	testing.expect_value(t, s.move_node_count, 0)
	lg_draw(&s, ctx, &capture)
	lg_expect_all(t, &capture, {LOGIC_SOLVED_TEXT, "STEP 03", "PAR 3"})
	lg_tick(&s, 5)
	testing.expect_value(t, s.elapsed, 0)
	_ = lg_key(&s, .Confirm)
	testing.expect_value(t, logic_workspace_step(&s.workspace), 3)
}

// ============================================================================
// Feature: undo and restart
// ============================================================================

@(test)
given_a_move_was_applied_when_undo_is_pressed_or_clicked_then_it_is_taken_back :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, MIRROR)
	_ = lg_key(&s, .Down) // add ¬¬, which does not solve it
	_ = lg_key(&s, .Confirm)
	_ = lg_key(&s, .Down)
	_ = lg_key(&s, .Confirm)
	if !testing.expect_value(t, logic_workspace_step(&s.workspace), 2) { return }

	_ = lg_key(&s, .Undo)
	testing.expect_value(t, logic_workspace_step(&s.workspace), 1)
	_ = lg_click(&s, s.undo_node)
	testing.expect_value(t, logic_workspace_step(&s.workspace), 0)
	lg_expect_current(t, &s, "¬(p ∧ q)")
	lg_expect_in_step(t, &s)
}

@(test)
given_progress_when_restart_is_clicked_then_the_start_formula_returns_with_a_fresh_clock :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, BROKEN_PROMISE)
	lg_tick(&s, 3)
	_ = lg_key(&s, .Confirm) // add ¬¬ around everything
	if !testing.expect_value(t, logic_workspace_step(&s.workspace), 1) { return }
	testing.expect(t, s.elapsed > 0, "the clock ran")

	_ = lg_click(&s, s.restart_node)

	lg_expect_current(t, &s, "¬(p → q)")
	testing.expect_value(t, logic_workspace_step(&s.workspace), 0)
	testing.expect_value(t, s.elapsed, 0)
	lg_expect_in_step(t, &s)
}

// ============================================================================
// Feature: hints
//   Rule: HINT selects the part and the move of a shortest solution without
//         applying it; following hints solves every LOGIC puzzle at par.
// ============================================================================

@(test)
given_the_hint_button_when_clicked_then_the_hinted_move_is_ready_but_not_applied :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, BROKEN_PROMISE)
	hint, ok := logic_workspace_hint(&s.workspace)
	if !testing.expect(t, ok, "the start has a hint") { return }

	_ = lg_click(&s, s.hint_node)

	testing.expect_value(t, s.workspace.selection, hint.at)
	testing.expect(t, s.workspace.selected_move < s.workspace.moves.count, "a move is chosen")
	if s.workspace.selected_move < s.workspace.moves.count {
		testing.expect_value(t, s.workspace.moves.items[s.workspace.selected_move], hint)
	}
	testing.expect_value(t, logic_workspace_step(&s.workspace), 0)
	lg_expect_in_step(t, &s)
}

@(test)
given_each_logic_puzzle_when_played_by_hint_and_apply_buttons_then_it_is_solved_at_par :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	for puzzle in puzzles_in(.Logic) {
		s := lg_open_puzzle(t, &ctx, puzzle)
		for _ in 0 ..< puzzle.par {
			_ = lg_click(&s, s.hint_node)
			_ = lg_click(&s, s.apply_node)
		}
		testing.expectf(
			t,
			logic_workspace_solved(&s.workspace) &&
			logic_workspace_step(&s.workspace) == puzzle.par,
			"%s: solved in %d moves by hints, par %d",
			puzzle.title,
			logic_workspace_step(&s.workspace),
			puzzle.par,
		)
	}
}

// ============================================================================
// Feature: the clock and pause
//   Rule: time runs while playing; paused, the clock stops and the formula
//         can't change until play resumes.
// ============================================================================

@(test)
given_the_logic_screen_when_paused_then_the_clock_stops_and_nothing_changes :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, MIRROR)
	lg_tick(&s, 2)
	testing.expect_value(t, s.elapsed, 2)

	_ = lg_click(&s, s.pause_node)
	testing.expect(t, s.paused, "paused")
	lg_tick(&s, 5)
	_ = lg_key(&s, .Confirm)
	_ = lg_click(&s, s.apply_node)
	lg_click_tile(t, &s, "∧")
	testing.expect_value(t, s.elapsed, 2)
	testing.expect_value(t, logic_workspace_step(&s.workspace), 0)
	testing.expect_value(t, s.workspace.selection, logic_workspace_current(&s.workspace).root)

	_ = lg_key(&s, .Pause)
	testing.expect(t, !s.paused, "resumed")
	lg_tick(&s, 1)
	testing.expect_value(t, s.elapsed, 3)
}

@(test)
given_the_logic_screen_when_back_is_pressed_then_puzzle_selection_is_requested :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, MIRROR)
	navigation := lg_key(&s, .Back)
	selection, ok := navigation.(core.Go_Level_Select)
	testing.expect(t, ok, "Back asks for puzzle selection")
	if ok { testing.expect_value(t, selection.difficulty, core.Difficulty.Normal) }
}

// ============================================================================
// Feature: a puzzle that can't start
//   Rule: the screen still opens, so the player can go back, and nothing
//         else happens.
// ============================================================================

@(test)
given_a_broken_logic_puzzle_when_the_screen_opens_then_only_back_works :: proc(t: ^testing.T) {
	ctx := lg_context()
	s := init_logic_gameplay(
		&ctx,
		{title = "BROKEN", category = .Logic, start = "p ∧", goal = "p"},
		lg_run(),
	)
	testing.expect_value(t, s.workspace.entry_count, 0)
	testing.expect_value(t, s.tile_node_count, 0)
	testing.expect_value(t, s.move_node_count, 0)
	_ = lg_key(&s, .Confirm)
	_ = lg_key(&s, .Undo)
	_ = lg_click(&s, s.hint_node)
	_ = lg_click(&s, s.restart_node)
	testing.expect_value(t, s.workspace.entry_count, 0)
	navigation := lg_key(&s, .Back)
	_, ok := navigation.(core.Go_Level_Select)
	testing.expect(t, ok, "Back still works")
	// Control: a real puzzle opens with tiles.
	good := init_logic_gameplay(&ctx, puzzles_in(.Logic)[MIRROR], lg_run())
	testing.expect(t, good.tile_node_count > 0, "a shipped puzzle has tiles")
}

// ============================================================================
// Feature: moves animate on screen
//   Rule: applying a move plays it forward under the rule's name; undo
//         rewinds the undone move under « REWINDING; restart with progress
//         melts back to the start. Pausing holds the animation.
// ============================================================================

@(private = "file")
lg_layer_begin :: proc(area: shared.Rect) -> bool {
	c := (^Gameplay_Test_Capture)(context.user_ptr)
	if c == nil || c.refuse_layers { return false }
	c.layers_begun += 1
	return true
}

@(private = "file")
lg_layer_end :: proc() {
	c := (^Gameplay_Test_Capture)(context.user_ptr)
	if c != nil { c.layers_ended += 1 }
}

@(private = "file")
lg_layer_melt :: proc(area: shared.Rect, params: shared.Melt_Params) {
	c := (^Gameplay_Test_Capture)(context.user_ptr)
	if c == nil || c.melt_count >= len(c.melts) { return }
	c.melts[c.melt_count].area = area
	c.melts[c.melt_count].params = params
	c.melt_count += 1
}

@(private = "file")
lg_layer_context :: proc() -> Context {
	ctx := lg_context()
	ctx.renderer.begin_layer = lg_layer_begin
	ctx.renderer.end_layer = lg_layer_end
	ctx.renderer.draw_melt = lg_layer_melt
	return ctx
}

@(test)
given_a_move_when_applied_then_it_plays_forward_under_the_rules_name_and_ends :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, BROKEN_PROMISE)
	capture: Gameplay_Test_Capture
	lg_click_tile(t, &s, "→")
	lg_click_move(t, &s, .Implication, .Forward)

	_ = lg_key(&s, .Confirm)

	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.Move)
	testing.expect_value(t, s.animation.playback, Gameplay_Playback.Forward)
	testing.expect_value(t, s.animation.caption, "Implication")
	lg_tick(&s, LOGIC_MOVE_DURATION / 2)
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "IMPLICATION"), "the banner names the law")
	testing.expect(t, lg_has(&capture, "p") && lg_has(&capture, "q"), "the tiles are drawn")
	lg_tick(&s, LOGIC_MOVE_DURATION)
	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.None)
}

@(test)
given_a_move_was_applied_when_undone_then_it_rewinds_faster_under_the_rewind_banner :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, BROKEN_PROMISE)
	capture: Gameplay_Test_Capture
	lg_click_tile(t, &s, "→")
	lg_click_move(t, &s, .Implication, .Forward)
	_ = lg_key(&s, .Confirm)
	lg_tick(&s, LOGIC_MOVE_DURATION * 2)

	_ = lg_key(&s, .Undo)

	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.Move)
	testing.expect_value(t, s.animation.playback, Gameplay_Playback.Rewind)
	testing.expect_value(t, s.animation.caption, "Implication")
	lg_expect_current(t, &s, "¬(p → q)") // the formula is already back
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "« REWINDING · IMPLICATION"), "the rewind banner")
	rewind := LOGIC_MOVE_DURATION / GP_REWIND_RATE
	lg_tick(&s, rewind * 0.9)
	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.Move)
	lg_tick(&s, rewind * 0.2)
	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.None)
}

@(test)
given_progress_when_restarted_then_the_formula_melts_back_to_the_start :: proc(t: ^testing.T) {
	ctx := lg_context()
	s := lg_open(t, &ctx, BROKEN_PROMISE)
	capture: Gameplay_Test_Capture
	_ = lg_key(&s, .Confirm) // add ¬¬
	lg_tick(&s, LOGIC_MOVE_DURATION * 2)

	_ = lg_click(&s, s.restart_node)

	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.Restart)
	testing.expect_value(t, s.animation.caption, LOGIC_RESTART_CAPTION)
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "« REWINDING · BACK TO THE START"), "the rewind banner")
	lg_tick(&s, s.animation.duration) // rewinds run faster, so this is enough
	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.None)
}

@(test)
given_nothing_was_applied_when_restart_or_undo_is_used_then_nothing_animates :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, BROKEN_PROMISE)
	_ = lg_click(&s, s.restart_node)
	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.None)
	_ = lg_key(&s, .Undo)
	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.None)
}

@(test)
given_an_animation_when_paused_then_it_holds_until_play_resumes :: proc(t: ^testing.T) {
	ctx := lg_context()
	s := lg_open(t, &ctx, MIRROR)
	_ = lg_key(&s, .Confirm)
	_ = lg_key(&s, .Pause)
	lg_tick(&s, LOGIC_MOVE_DURATION * 2)
	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.Move)
	testing.expect_value(t, s.animation.elapsed, 0)
	_ = lg_key(&s, .Pause)
	lg_tick(&s, LOGIC_MOVE_DURATION * 2)
	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.None)
}

@(test)
given_a_renderer_with_layers_when_an_undo_rewinds_then_vanishing_tiles_melt :: proc(
	t: ^testing.T,
) {
	ctx := lg_layer_context()
	s := lg_open(t, &ctx, BROKEN_PROMISE)
	capture: Gameplay_Test_Capture
	lg_click_tile(t, &s, "→")
	lg_click_move(t, &s, .Implication, .Forward)
	_ = lg_key(&s, .Confirm) // Implication: → gives way to ∨ and a second ¬

	// Forward, a quarter in: → is fading out, nothing melts.
	lg_tick(&s, LOGIC_MOVE_DURATION / 4)
	lg_draw(&s, ctx, &capture)
	testing.expect_value(t, capture.melt_count, 0)

	// Rewound, a quarter in: ∨ and the second ¬ are melting away.
	lg_tick(&s, LOGIC_MOVE_DURATION)
	_ = lg_key(&s, .Undo)
	lg_tick(&s, LOGIC_MOVE_DURATION / GP_REWIND_RATE / 4)
	capture.melt_count = 0
	lg_draw(&s, ctx, &capture)
	testing.expect(t, capture.melt_count > 0, "tiles melt through the melt effect")
	testing.expect_value(t, capture.layers_begun, capture.layers_ended)
}

// ============================================================================
// Feature: Distribution plays like ALGEBRA's Distribute on the LOGIC screen
// ============================================================================

@(test)
given_a_distribution_when_applied_on_screen_then_the_factor_is_passed_term_by_term :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	puzzle := Puzzle {
		title    = "SPREAD",
		category = .Logic,
		start    = "p ∧ (q ∨ r)",
		goal     = "p ∧ q ∨ p ∧ r",
		par      = 1,
	}
	s := lg_open_puzzle(t, &ctx, puzzle)
	if !lg_click_tile(t, &s, "∧") { return }
	if !lg_click_move(t, &s, .Distribution, .Forward) { return }
	_ = lg_click(&s, s.apply_node)
	if !testing.expect_value(t, s.animation.choreography, Logic_Choreography.Distribute) { return }

	capture: Gameplay_Test_Capture
	lg_tick(&s, GP_DISTRIBUTION_PASS_DURATION * 0.4)
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "PASSING FACTOR · 01 / 02"), "the first pass is announced")
	p_count := 0
	for text in capture.text[:capture.count] {
		if text == "p" { p_count += 1 }
	}
	testing.expectf(t, p_count >= 2, "p is drawn on its tile and on the card (%d)", p_count)

	lg_tick(&s, GP_DISTRIBUTION_PASS_DURATION)
	lg_draw(&s, ctx, &capture)
	testing.expect(
		t,
		lg_has(&capture, "PASSING FACTOR · 02 / 02"),
		"the second pass is announced",
	)

	lg_tick(&s, GP_DISTRIBUTION_PASS_DURATION * 0.6 + GP_DISTRIBUTION_SETTLE_DURATION / 2)
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "DISTRIBUTED"), "the settle is announced")

	lg_tick(&s, LOGIC_DISTRIBUTION_DURATION)
	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.None)
}

@(test)
given_a_factoring_when_applied_on_screen_then_the_copies_are_gathered_back :: proc(t: ^testing.T) {
	ctx := lg_context()
	puzzle := Puzzle {
		title    = "GATHER",
		category = .Logic,
		start    = "p ∧ q ∨ p ∧ r",
		goal     = "p ∧ (q ∨ r)",
		par      = 1,
	}
	s := lg_open_puzzle(t, &ctx, puzzle)
	if !lg_click_tile(t, &s, "∨") { return }
	if !lg_click_move(t, &s, .Distribution, .Backward) { return }
	_ = lg_click(&s, s.apply_node)
	if !testing.expect(t, s.animation.mirrored, "the mirrored choreography plays") { return }

	capture: Gameplay_Test_Capture
	lg_tick(&s, GP_DISTRIBUTION_SETTLE_DURATION / 2)
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "FACTORING"), "the factoring is announced")
	lg_tick(&s, GP_DISTRIBUTION_SETTLE_DURATION / 2 + GP_DISTRIBUTION_PASS_DURATION * 0.5)
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "GATHERING FACTOR · 01 / 02"), "the first gathering")
	lg_tick(&s, GP_DISTRIBUTION_PASS_DURATION)
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "GATHERING FACTOR · 02 / 02"), "the second gathering")
	lg_tick(&s, LOGIC_DISTRIBUTION_DURATION)
	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.None)
}

@(private = "file")
lg_size_of :: proc(capture: ^Gameplay_Test_Capture, want: string) -> i32 {
	for i in 0 ..< capture.count {
		if capture.text[i] == want { return capture.sizes[i] }
	}
	return 0
}

@(test)
given_a_long_part_when_selected_then_its_scope_shrinks_to_fit_beside_the_legend :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	puzzle := ECHO
	puzzle.start = "(p ∧ q ∨ q ∧ r ∨ r ∧ p → p ∨ q ∨ r) ∧ q"
	puzzle.goal = "q ∧ (p ∧ q ∨ q ∧ r ∨ r ∧ p → p ∨ q ∨ r)"
	s := lg_open_puzzle(t, &ctx, puzzle)
	capture: Gameplay_Test_Capture
	lg_draw(&s, ctx, &capture)
	full := lg_size_of(&capture, LOGIC_SCOPE_WHOLE)
	if !testing.expect(t, full > 0, "the whole-formula scope is drawn first") { return }

	if !lg_click_tile(t, &s, "→") { return }
	lg_draw(&s, ctx, &capture)

	size := lg_size_of(&capture, "SCOPE: p ∧ q ∨ q ∧ r ∨ r ∧ p → p ∨ q ∨ r")
	if !testing.expect(t, size > 0, "the scope names the part, without its brackets") { return }
	testing.expectf(t, size < full, "the long scope shrinks below %v, got %v", full, size)
}

// ============================================================================
// Feature: De Morgan's law passes its negation on the LOGIC screen
// ============================================================================

@(test)
given_de_morgan_when_applied_on_screen_then_the_negation_is_passed_term_by_term :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	s := lg_open(t, &ctx, MIRROR)
	_ = lg_key(&s, .Confirm) // De Morgan: ¬(p ∧ q) → ¬p ∨ ¬q
	if !testing.expect_value(t, s.animation.choreography, Logic_Choreography.Distribute) { return }
	testing.expect_value(t, s.animation.caption, "De Morgan's law")

	capture: Gameplay_Test_Capture
	lg_tick(&s, GP_DISTRIBUTION_PASS_DURATION * 0.4)
	lg_draw(&s, ctx, &capture)
	testing.expect(
		t,
		lg_has(&capture, "PASSING NEGATION · 01 / 02"),
		"the first pass is announced",
	)
	lg_tick(&s, GP_DISTRIBUTION_PASS_DURATION)
	capture = {}
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "PASSING NEGATION · 02 / 02"), "the second pass")
	lg_tick(&s, GP_DISTRIBUTION_PASS_DURATION * 0.6 + GP_DISTRIBUTION_SETTLE_DURATION / 2)
	capture = {}
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "AND BECOMES OR"), "the connective's flip is announced")
	lg_tick(&s, LOGIC_DISTRIBUTION_DURATION)
	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.None)
}

@(test)
given_a_backward_de_morgan_when_applied_on_screen_then_the_negations_are_gathered :: proc(
	t: ^testing.T,
) {
	ctx := lg_context()
	puzzle := Puzzle {
		title    = "FOLD",
		category = .Logic,
		start    = "¬p ∨ ¬q",
		goal     = "¬(p ∧ q)",
		par      = 1,
	}
	s := lg_open_puzzle(t, &ctx, puzzle)
	if !lg_click_tile(t, &s, "∨") { return }
	if !lg_click_move(t, &s, .De_Morgan, .Backward) { return }
	_ = lg_click(&s, s.apply_node)
	if !testing.expect(t, s.animation.mirrored, "the mirrored choreography plays") { return }

	capture: Gameplay_Test_Capture
	lg_tick(&s, GP_DISTRIBUTION_SETTLE_DURATION / 2)
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "OR BECOMES AND"), "the flip is announced first")
	lg_tick(&s, GP_DISTRIBUTION_SETTLE_DURATION / 2 + GP_DISTRIBUTION_PASS_DURATION * 0.5)
	capture = {}
	lg_draw(&s, ctx, &capture)
	testing.expect(t, lg_has(&capture, "GATHERING NEGATION · 01 / 02"), "the first gathering")
	lg_tick(&s, LOGIC_DISTRIBUTION_DURATION)
	testing.expect_value(t, s.animation.kind, Logic_Animation_Kind.None)
}
