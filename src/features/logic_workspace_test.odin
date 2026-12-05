package features

import "../logic"
import "core:testing"

// ---- helpers -----------------------------------------------------------------

@(private = "file")
start_logic :: proc(t: ^testing.T, puzzle: Puzzle, loc := #caller_location) -> Logic_Workspace {
	w, err := logic_workspace_init(puzzle)
	testing.expectf(t, err == .None, "%s starts: %v", puzzle.title, err, loc = loc)
	return w
}

@(private = "file")
current_text :: proc(w: ^Logic_Workspace, buf: []u8) -> string {
	return logic.format_formula(logic_workspace_current(w), buf)
}

@(private = "file")
expect_current :: proc(t: ^testing.T, w: ^Logic_Workspace, want: string, loc := #caller_location) {
	buf: [logic.LABEL_CAP * 2]u8
	testing.expect_value(t, current_text(w, buf[:]), want, loc = loc)
}

// Clicks the nth tile reading `text` in the current formula, as the player would.
@(private = "file")
click_tile :: proc(
	t: ^testing.T,
	w: ^Logic_Workspace,
	text: string,
	nth := 0,
	loc := #caller_location,
) -> bool {
	tiles := logic.formula_tiles(logic_workspace_current(w))
	seen := 0
	for tile in tiles.items[:tiles.count] {
		if tile.text != text { continue }
		if seen == nth {
			logic_workspace_select(w, tile.node)
			return true
		}
		seen += 1
	}
	testing.expectf(t, false, "no tile #%d reading %q", nth, text, loc = loc)
	return false
}

// Puts the cursor on the offered move with this rule and direction.
@(private = "file")
choose :: proc(
	t: ^testing.T,
	w: ^Logic_Workspace,
	rule: logic.Rule,
	direction: logic.Direction,
	loc := #caller_location,
) -> bool {
	for m, i in w.moves.items[:w.moves.count] {
		if m.rule == rule && m.direction == direction {
			return logic_workspace_select_move(w, i)
		}
	}
	testing.expectf(t, false, "%v %v is not offered", rule, direction, loc = loc)
	return false
}

@(private = "file")
expect_offered_moves :: proc(t: ^testing.T, w: ^Logic_Workspace, want: []struct {
		rule:      logic.Rule,
		direction: logic.Direction,
	}, loc := #caller_location) {
	if !testing.expectf(
		t,
		w.moves.count == len(want),
		"%d moves offered, want %d",
		w.moves.count,
		len(want),
		loc = loc,
	) {
		return
	}
	for m, i in w.moves.items[:w.moves.count] {
		testing.expectf(
			t,
			m.rule == want[i].rule && m.direction == want[i].direction && m.at == w.selection,
			"move %d: got %v %v at %d, want %v %v at the selection %d",
			i,
			m.rule,
			m.direction,
			m.at,
			want[i].rule,
			want[i].direction,
			w.selection,
			loc = loc,
		)
	}
}

@(private = "file")
MIRROR :: 0 // ¬(p ∧ q) ⟶ ¬p ∨ ¬q, par 1
@(private = "file")
BROKEN_PROMISE :: 3 // ¬(p → q) ⟶ p ∧ ¬q, par 3

// ============================================================================
// Feature: starting a LOGIC puzzle
//   Rule: the session opens on the start formula with the whole formula
//         selected, so its moves are on offer straight away.
// ============================================================================

@(test)
given_a_logic_puzzle_when_it_starts_then_the_whole_start_formula_is_selected :: proc(
	t: ^testing.T,
) {
	w := start_logic(t, puzzles_in(.Logic)[MIRROR])
	expect_current(t, &w, "¬(p ∧ q)")
	testing.expect_value(t, logic_workspace_step(&w), 0)
	testing.expect(t, !logic_workspace_solved(&w), "not solved at the start")
	testing.expect_value(t, w.par, 1)
	start := logic_workspace_current(&w)
	testing.expect_value(t, w.selection, start.root)
	testing.expect_value(t, w.entries[0].title, INITIAL_TITLE)
	testing.expect_value(t, w.entries[0].note, LOGIC_INITIAL_NOTE)
	// The law that fits comes first; adding ¬¬ goes last.
	expect_offered_moves(t, &w, {{.De_Morgan, .Forward}, {.Double_Negation, .Backward}})
	testing.expect_value(t, w.selected_move, 0)
}

@(test)
given_a_puzzle_that_cannot_be_played_when_it_starts_then_the_reason_is_reported :: proc(
	t: ^testing.T,
) {
	_, err := logic_workspace_init({title = "BROKEN", start = "p ∧", goal = "p"})
	testing.expect_value(t, err, Workspace_Error.Invalid_Start)
	_, err = logic_workspace_init({title = "BROKEN", start = "p", goal = "(p"})
	testing.expect_value(t, err, Workspace_Error.Invalid_Start)
	_, err = logic_workspace_init({title = "CONVERSE", start = "p → q", goal = "q → p"})
	testing.expect_value(t, err, Workspace_Error.Unsolvable) // means something else
	_, err = logic_workspace_init({title = "DONE", start = "p ∧ q", goal = "p ∧ q"})
	testing.expect_value(t, err, Workspace_Error.Unsolvable) // nothing to do
	// Control: a shipped puzzle starts.
	_, err = logic_workspace_init(puzzles_in(.Logic)[MIRROR])
	testing.expect_value(t, err, Workspace_Error.None)
}

// ============================================================================
// Feature: selecting part of the formula
//   Rule: clicking a tile selects the part it names and offers that part's
//         moves; clicking the selected part again goes back to the whole.
// ============================================================================

@(test)
given_a_started_puzzle_when_a_tile_is_clicked_then_that_parts_moves_are_offered :: proc(
	t: ^testing.T,
) {
	// Given: ¬(p → q), whole formula selected.
	w := start_logic(t, puzzles_in(.Logic)[BROKEN_PROMISE])
	logic_workspace_step_selection(&w, 1) // move the cursor off the first move
	// When: the → tile is clicked.
	click_tile(t, &w, "→")
	// Then: the implication's moves are offered, cursor back on the first.
	expect_offered_moves(
		t,
		&w,
		{{.Implication, .Forward}, {.Contraposition, .Forward}, {.Double_Negation, .Backward}},
	)
	testing.expect_value(t, w.selected_move, 0)
	// When: it is clicked again.
	click_tile(t, &w, "→")
	// Then: the whole formula is selected again; only ¬¬ fits ¬(p → q).
	testing.expect_value(t, w.selection, logic_workspace_current(&w).root)
	expect_offered_moves(t, &w, {{.Double_Negation, .Backward}})
}

@(test)
given_a_node_outside_the_formula_when_selected_then_nothing_changes :: proc(t: ^testing.T) {
	w := start_logic(t, puzzles_in(.Logic)[MIRROR])
	click_tile(t, &w, "∧")
	before := w
	logic_workspace_select(&w, logic.NO_FORMULA)
	logic_workspace_select(&w, logic.Formula_Id(logic.MAX_NODES))
	testing.expect_value(t, w.selection, before.selection)
	testing.expect_value(t, w.moves.count, before.moves.count)
	// Control: the selection did move off the root when ∧ was clicked.
	testing.expect(t, w.selection != logic_workspace_current(&w).root)
}

@(test)
given_offered_moves_when_the_cursor_moves_then_it_wraps_and_stays_in_range :: proc(t: ^testing.T) {
	w := start_logic(t, puzzles_in(.Logic)[MIRROR]) // two moves offered
	logic_workspace_step_selection(&w, 1)
	testing.expect_value(t, w.selected_move, 1)
	logic_workspace_step_selection(&w, 1)
	testing.expect_value(t, w.selected_move, 0) // wrapped forward
	logic_workspace_step_selection(&w, -1)
	testing.expect_value(t, w.selected_move, 1) // wrapped back
	testing.expect(t, !logic_workspace_select_move(&w, 2), "out of range")
	testing.expect(t, !logic_workspace_select_move(&w, -1), "out of range")
	testing.expect_value(t, w.selected_move, 1)
	testing.expect(t, logic_workspace_select_move(&w, 0), "in range")
	testing.expect_value(t, w.selected_move, 0)
}

// ============================================================================
// Feature: applying moves
//   Rule: the preview shows the selected move's result without committing;
//         applying records it, keeps the rewritten part selected, and the
//         puzzle is solved when the formula IS the goal.
// ============================================================================

@(test)
given_a_selected_move_when_previewed_then_the_result_shows_and_nothing_is_committed :: proc(
	t: ^testing.T,
) {
	w := start_logic(t, puzzles_in(.Logic)[MIRROR])
	result, ok := logic_workspace_preview(&w)
	testing.expect(t, ok, "a move is selected")
	buf: [128]u8
	testing.expect_value(t, logic.format_formula(result, buf[:]), "¬p ∨ ¬q")
	testing.expect_value(t, logic_workspace_step(&w), 0)
	expect_current(t, &w, "¬(p ∧ q)")
}

@(test)
given_the_broken_promise_when_played_move_by_move_then_it_is_solved_at_par :: proc(t: ^testing.T) {
	// Given: ¬(p → q) ⟶ p ∧ ¬q.
	w := start_logic(t, puzzles_in(.Logic)[BROKEN_PROMISE])

	// When: the implication is rewritten.
	click_tile(t, &w, "→")
	choose(t, &w, .Implication, .Forward)
	testing.expect(t, logic_workspace_apply(&w), "implication applies")
	// Then: it is recorded, and the rewritten part stays selected.
	expect_current(t, &w, "¬(¬p ∨ q)")
	testing.expect_value(t, logic_workspace_step(&w), 1)
	testing.expect_value(t, w.entries[1].title, "Implication")
	testing.expect_value(t, w.entries[1].note, "a → b ≡ ¬a ∨ b")
	current := logic_workspace_current(&w)
	inner, is_not := current.nodes[current.root].(logic.Not)
	testing.expect(t, is_not && w.selection == inner.operand, "¬p ∨ q stays selected")

	// When: De Morgan on the whole formula, then ¬¬p is cleared.
	click_tile(t, &w, "∨") // the selected part: back to the whole formula
	choose(t, &w, .De_Morgan, .Forward)
	testing.expect(t, logic_workspace_apply(&w), "De Morgan applies")
	expect_current(t, &w, "¬¬p ∧ ¬q")
	click_tile(t, &w, "¬") // the first ¬ selects ¬¬p
	choose(t, &w, .Double_Negation, .Forward)
	testing.expect(t, logic_workspace_apply(&w), "double negation applies")

	// Then: the goal is reached in exactly par moves.
	expect_current(t, &w, "p ∧ ¬q")
	testing.expect(t, logic_workspace_solved(&w), "solved")
	testing.expect_value(t, logic_workspace_step(&w), w.par)
}

@(test)
given_a_solved_puzzle_when_more_moves_are_tried_then_none_are_offered_or_applied :: proc(
	t: ^testing.T,
) {
	w := start_logic(t, puzzles_in(.Logic)[MIRROR])
	testing.expect(t, logic_workspace_apply(&w), "De Morgan is the first move offered")
	testing.expect(t, logic_workspace_solved(&w), "one move solves the mirror")
	testing.expect_value(t, w.moves.count, 0)
	click_tile(t, &w, "∨")
	testing.expect_value(t, w.moves.count, 0) // not after selecting either
	testing.expect(t, !logic_workspace_apply(&w), "nothing to apply")
	testing.expect_value(t, logic_workspace_step(&w), 1)
}

@(test)
given_a_full_history_when_another_move_is_applied_then_it_is_refused :: proc(t: ^testing.T) {
	// Given: ¬¬ added MAX_HISTORY - 1 times, which never solves the mirror.
	w := start_logic(t, puzzles_in(.Logic)[MIRROR])
	for _ in 0 ..< MAX_HISTORY - 1 {
		choose(t, &w, .Double_Negation, .Backward)
		if !testing.expect(t, logic_workspace_apply(&w), "room for this move") { return }
	}
	testing.expect_value(t, logic_workspace_step(&w), MAX_HISTORY - 1)
	// When / Then: one more is refused, and nothing changes.
	choose(t, &w, .Double_Negation, .Backward)
	testing.expect(t, !logic_workspace_apply(&w), "the history is full")
	testing.expect_value(t, logic_workspace_step(&w), MAX_HISTORY - 1)
}

// ============================================================================
// Feature: undo and restart
// ============================================================================

@(test)
given_applied_moves_when_undone_then_the_previous_formula_returns_with_all_selected :: proc(
	t: ^testing.T,
) {
	w := start_logic(t, puzzles_in(.Logic)[BROKEN_PROMISE])
	testing.expect(t, !logic_workspace_undo(&w), "the start can't be undone")
	click_tile(t, &w, "→")
	choose(t, &w, .Implication, .Forward)
	logic_workspace_apply(&w)
	testing.expect(t, logic_workspace_undo(&w), "the move is undone")
	expect_current(t, &w, "¬(p → q)")
	testing.expect_value(t, logic_workspace_step(&w), 0)
	testing.expect_value(t, w.selection, logic_workspace_current(&w).root)
	expect_offered_moves(t, &w, {{.Double_Negation, .Backward}})
}

@(test)
given_progress_when_restarted_then_the_start_formula_returns :: proc(t: ^testing.T) {
	w := start_logic(t, puzzles_in(.Logic)[BROKEN_PROMISE])
	click_tile(t, &w, "→")
	choose(t, &w, .Implication, .Forward)
	logic_workspace_apply(&w)
	logic_workspace_restart(&w)
	expect_current(t, &w, "¬(p → q)")
	testing.expect_value(t, logic_workspace_step(&w), 0)
	testing.expect_value(t, w.entry_count, 1)
	testing.expect_value(t, w.par, 3)
	testing.expect_value(t, w.selection, logic_workspace_current(&w).root)
}

// ============================================================================
// Feature: hints
//   Rule: a hint is the next move of a shortest solution from where the
//         player is. Taking it selects the part and the move, but applies
//         nothing; following hints from the start solves a puzzle at par.
// ============================================================================

@(test)
given_each_logic_puzzle_when_played_by_following_hints_then_it_is_solved_at_par :: proc(
	t: ^testing.T,
) {
	for puzzle in puzzles_in(.Logic) {
		w := start_logic(t, puzzle)
		for _ in 0 ..< puzzle.par {
			if !testing.expectf(t, logic_workspace_take_hint(&w), "%s: a hint", puzzle.title) {
				break
			}
			if !testing.expectf(
				t,
				logic_workspace_apply(&w),
				"%s: the hint applies",
				puzzle.title,
			) {
				break
			}
		}
		testing.expectf(
			t,
			logic_workspace_solved(&w) && logic_workspace_step(&w) == puzzle.par,
			"%s: solved in %d moves by hints, par %d",
			puzzle.title,
			logic_workspace_step(&w),
			puzzle.par,
		)
	}
}

@(test)
given_a_hint_when_taken_then_it_is_shown_ready_to_apply_but_not_applied :: proc(t: ^testing.T) {
	w := start_logic(t, puzzles_in(.Logic)[BROKEN_PROMISE])
	hint, ok := logic_workspace_hint(&w)
	testing.expect(t, ok, "the start has a hint")
	testing.expect(t, logic_workspace_take_hint(&w), "taking it works")
	// The hinted part is selected, and the cursor is on the hinted move.
	testing.expect_value(t, w.selection, hint.at)
	testing.expect(t, w.selected_move < w.moves.count, "a move is under the cursor")
	if w.selected_move < w.moves.count {
		testing.expect_value(t, w.moves.items[w.selected_move], hint)
	}
	testing.expect_value(t, logic_workspace_step(&w), 0) // nothing applied
}

@(test)
given_a_player_who_wandered_off_when_hints_are_followed_then_they_still_solve_it :: proc(
	t: ^testing.T,
) {
	// Given: a detour, ¬¬ added around the whole formula.
	w := start_logic(t, puzzles_in(.Logic)[BROKEN_PROMISE])
	choose(t, &w, .Double_Negation, .Backward)
	logic_workspace_apply(&w)
	// When: hints are followed from there.
	for _ in 0 ..< LOGIC_MAX_MOVES {
		if logic_workspace_solved(&w) || !logic_workspace_take_hint(&w) { break }
		logic_workspace_apply(&w)
	}
	// Then: the puzzle is solved anyway.
	testing.expect(t, logic_workspace_solved(&w), "hints lead back to the goal")
}

@(test)
given_a_solved_puzzle_when_a_hint_is_asked_then_there_is_none :: proc(t: ^testing.T) {
	w := start_logic(t, puzzles_in(.Logic)[MIRROR])
	logic_workspace_apply(&w)
	_, ok := logic_workspace_hint(&w)
	testing.expect(t, !ok, "nothing left to hint")
	testing.expect(t, !logic_workspace_take_hint(&w), "nothing to take")
	// Control: the puzzle really is solved.
	testing.expect(t, logic_workspace_solved(&w))
}

// ============================================================================
// Feature: the formula fits on the slate
//   Rule: no move is offered whose result would have more than
//         LOGIC_MAX_TILES tiles; a result of exactly that many is fine.
// ============================================================================

@(test)
given_a_formula_near_the_tile_limit_when_moves_are_offered_then_none_overflows_it :: proc(
	t: ^testing.T,
) {
	// Given: 34 negations of (p ∧ q): 34 + 5 = 39 tiles, one under the limit.
	NEGATIONS :: 34
	buf: [NEGATIONS * 3 + 16]u8
	n := 0
	for _ in 0 ..< NEGATIONS { n += copy(buf[n:], "¬") }
	n += copy(buf[n:], "(p ∧ q)")
	w := start_logic(t, {title = "TOWER", start = string(buf[:n]), goal = "p ∧ q"})
	tiles := logic.formula_tiles(logic_workspace_current(&w))
	if !testing.expect_value(t, tiles.count, LOGIC_MAX_TILES - 1) { return }

	// Then: at the whole formula, removing ¬¬ is offered (−2 tiles) but adding
	// it is not (+2 tiles, over the limit).
	expect_offered_moves(t, &w, {{.Double_Negation, .Forward}})

	// When: the innermost negation, ¬(p ∧ q), is selected.
	click_tile(t, &w, "¬", NEGATIONS - 1)
	// Then: De Morgan, to exactly the limit ((¬p ∨ ¬q): one tile more), is
	// offered; adding ¬¬ still is not.
	choose(t, &w, .De_Morgan, .Forward)
	for m in w.moves.items[:w.moves.count] {
		testing.expectf(
			t,
			!(m.rule == .Double_Negation && m.direction == .Backward),
			"adding ¬¬ would overflow the slate",
		)
	}
	testing.expect(t, logic_workspace_apply(&w), "De Morgan applies")
	after := logic.formula_tiles(logic_workspace_current(&w))
	testing.expect_value(t, after.count, LOGIC_MAX_TILES)
}
