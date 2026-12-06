package features

import "../algebra"
import "core:testing"

@(private = "file")
open :: proc(t: ^testing.T, loc := #caller_location) -> Workspace {
	w, err := workspace_init(START)
	testing.expect_value(t, err, Workspace_Error.None, loc)
	return w
}

@(private = "file")
current_is :: proc(t: ^testing.T, w: ^Workspace, want: string, loc := #caller_location) {
	buf: [algebra.LABEL_CAP * 2]u8
	testing.expect_value(t, algebra.format_equation(workspace_current(w), buf[:]), want, loc)
}

@(private = "file")
entry_label :: proc(w: ^Workspace, index: int, note: bool) -> string {
	if note { return algebra.label_str(&w.entries[index].note) }
	return algebra.label_str(&w.entries[index].title)
}

// Plays the reference path: Distribute 3 → Combine constants (the screenshot state).
@(private = "file")
reach_reference_state :: proc(t: ^testing.T, w: ^Workspace) {
	workspace_toggle_term(w, algebra.tokenize(workspace_current(w)).items[0].term)
	testing.expect(t, workspace_apply(w), "Distribute 3 should apply")
	workspace_toggle_term(w, algebra.tokenize(workspace_current(w)).items[3].term)
	testing.expect(t, workspace_apply(w), "Combine constants should apply")
}

// ============================================================================
// Feature: opening a workspace
// ============================================================================

@(test)
given_a_start_and_target_when_the_workspace_opens_then_history_holds_only_the_initial_formula :: proc(
	t: ^testing.T,
) {
	w := open(t)

	testing.expect_value(t, workspace_step(&w), 0)
	testing.expect_value(t, w.entry_count, 1)
	testing.expect_value(t, entry_label(&w, 0, false), "Initial formula")
	testing.expect_value(t, entry_label(&w, 0, true), "Original equation from the codex.")
	current_is(t, &w, START)
	testing.expect(t, !workspace_solved(&w), "the start is not solved")
}

@(test)
given_a_fresh_workspace_when_inspected_then_the_first_move_is_selected_and_recommended :: proc(
	t: ^testing.T,
) {
	w := open(t)

	testing.expect_value(t, w.moves.count, 1)
	testing.expect_value(t, w.selected_move, 0)
	testing.expect(t, w.selection == nil, "scope starts as the whole equation")
	testing.expect(t, workspace_is_recommended(&w, 0), "the first move is recommended")
}

@(test)
given_no_expression_token_is_selected_when_apply_is_requested_then_no_move_is_committed :: proc(
	t: ^testing.T,
) {
	w := open(t)

	testing.expect(t, w.selection == nil, "the workspace starts without an expression selection")
	testing.expect(
		t,
		!workspace_apply(&w),
		"applying requires an explicitly selected expression token",
	)
	testing.expect_value(t, workspace_step(&w), 0)
	testing.expect_value(t, w.entry_count, 1)
	current_is(t, &w, START)
}

@(test)
given_an_unparsable_start_when_the_workspace_opens_then_invalid_start_is_reported :: proc(
	t: ^testing.T,
) {
	_, err := workspace_init("3(x")
	testing.expect_value(t, err, Workspace_Error.Invalid_Start)
}

@(test)
given_a_start_without_a_single_solution_when_the_workspace_opens_then_unsolvable_is_reported :: proc(
	t: ^testing.T,
) {
	for start in ([?]string{"2x + 1 = 2x + 3", "x + 1 = x + 1", "3 = 4"}) {
		_, err := workspace_init(start)
		testing.expectf(t, err == .Unsolvable, "%q: got %v", start, err)
	}
}

@(test)
given_a_start_when_the_workspace_opens_then_the_target_is_inferred_by_the_engine :: proc(
	t: ^testing.T,
) {
	w := open(t)
	buf: [algebra.LABEL_CAP * 2]u8
	testing.expect_value(t, algebra.format_equation(w.target, buf[:]), "x = 21")
}

// ============================================================================
// Feature: applying moves builds the history (right panel)
// ============================================================================

@(test)
given_the_start_when_distribute_is_applied_then_history_gains_a_distribute_entry :: proc(
	t: ^testing.T,
) {
	w := open(t)
	workspace_toggle_term(&w, algebra.tokenize(workspace_current(&w)).items[0].term)

	testing.expect(t, workspace_apply(&w), "apply should succeed")

	testing.expect_value(t, workspace_step(&w), 1)
	testing.expect_value(t, entry_label(&w, 1, false), "Distribute 3")
	testing.expect_value(t, entry_label(&w, 1, true), "3(x − 4) becomes 3x − 12.")
	current_is(t, &w, DISTRIBUTED)
	testing.expect_value(t, w.moves.count, 1) // Combine constants is now the only move
}

@(test)
given_the_reference_path_when_two_moves_are_applied_then_the_screen_state_is_reached :: proc(
	t: ^testing.T,
) {
	w := open(t)

	reach_reference_state(t, &w)

	testing.expect_value(t, workspace_step(&w), 2) // "STEP 02" / "2 MOVES"
	testing.expect_value(t, w.entry_count, 3)
	testing.expect_value(t, entry_label(&w, 0, false), "Initial formula")
	testing.expect_value(t, entry_label(&w, 1, false), "Distribute 3")
	testing.expect_value(t, entry_label(&w, 2, false), "Combine constants")
	testing.expect_value(t, entry_label(&w, 2, true), "−12 + 8 becomes −4.")
	current_is(t, &w, REFERENCE)
	testing.expect_value(t, w.moves.count, 3)
	testing.expect_value(t, w.selected_move, 0)
	testing.expect(t, workspace_is_recommended(&w, 0), "Subtract 2x is recommended")
	testing.expect(t, !workspace_is_recommended(&w, 1), "Add 4 is not recommended")
}

// ============================================================================
// Feature: previewing without committing
// ============================================================================

@(test)
given_the_reference_state_when_a_move_is_selected_then_the_preview_changes_but_history_does_not :: proc(
	t: ^testing.T,
) {
	w := open(t)
	reach_reference_state(t, &w)
	buf: [algebra.LABEL_CAP * 2]u8

	preview, ok := workspace_preview(&w)
	testing.expect(t, ok, "a move is selected")
	testing.expect_value(t, algebra.format_equation(preview, buf[:]), "x − 4 = 17")

	testing.expect(t, workspace_select_move(&w, 1), "Add 4 exists")
	preview, ok = workspace_preview(&w)
	testing.expect(t, ok, "a move is selected")
	testing.expect_value(t, algebra.format_equation(preview, buf[:]), "3x = 2x + 21")

	testing.expect_value(t, workspace_step(&w), 2)
	testing.expect_value(t, w.entry_count, 3)
	current_is(t, &w, REFERENCE)
}

@(test)
given_three_moves_when_selecting_out_of_range_then_it_is_rejected_and_selection_is_kept :: proc(
	t: ^testing.T,
) {
	w := open(t)
	reach_reference_state(t, &w)
	testing.expect(t, workspace_select_move(&w, 2), "Subtract 17 exists")

	testing.expect(t, !workspace_select_move(&w, 3), "index 3 does not exist")
	testing.expect(t, !workspace_select_move(&w, -1), "negative index does not exist")

	testing.expect_value(t, w.selected_move, 2)
}

@(test)
given_the_last_move_is_selected_when_stepping_down_then_selection_wraps_to_the_first :: proc(
	t: ^testing.T,
) {
	w := open(t)
	reach_reference_state(t, &w)
	_ = workspace_select_move(&w, 2)

	workspace_step_selection(&w, +1)
	testing.expect_value(t, w.selected_move, 0)

	workspace_step_selection(&w, -1)
	testing.expect_value(t, w.selected_move, 2)
}

// ============================================================================
// Feature: scope — whole equation vs selected term
// ============================================================================

@(test)
given_the_reference_state_when_a_term_is_toggled_then_moves_narrow_and_toggling_again_restores_them :: proc(
	t: ^testing.T,
) {
	w := open(t)
	reach_reference_state(t, &w)
	four := algebra.tokenize(workspace_current(&w)).items[3].term

	workspace_toggle_term(&w, four)
	testing.expect_value(t, w.moves.count, 1)
	testing.expect(t, w.selection != nil, "scope is now a term")

	workspace_toggle_term(&w, four)
	testing.expect_value(t, w.moves.count, 3)
	testing.expect(t, w.selection == nil, "scope is the whole equation again")
}

@(test)
given_a_term_is_selected_when_a_move_is_applied_then_scope_returns_to_the_whole_equation :: proc(
	t: ^testing.T,
) {
	w := open(t)
	reach_reference_state(t, &w)
	workspace_toggle_term(&w, algebra.tokenize(workspace_current(&w)).items[3].term)

	testing.expect(t, workspace_apply(&w), "Add 4 applies")

	testing.expect(t, w.selection == nil, "node ids change after a move, so scope resets")
	testing.expect_value(t, w.selected_move, 0)
	current_is(t, &w, "3x = 2x + 21")
}

// ============================================================================
// Feature: undo / restart
// ============================================================================

@(test)
given_two_moves_applied_when_undo_is_requested_then_the_last_move_is_removed :: proc(
	t: ^testing.T,
) {
	w := open(t)
	reach_reference_state(t, &w)

	testing.expect(t, workspace_undo(&w), "undo should succeed")

	testing.expect_value(t, workspace_step(&w), 1)
	testing.expect_value(t, w.entry_count, 2)
	current_is(t, &w, DISTRIBUTED)
	testing.expect_value(t, w.moves.count, 1)
}

@(test)
given_no_moves_applied_when_undo_is_requested_then_nothing_happens :: proc(t: ^testing.T) {
	w := open(t)

	testing.expect(t, !workspace_undo(&w), "the initial formula cannot be undone")

	testing.expect_value(t, w.entry_count, 1)
	current_is(t, &w, START)
}

@(test)
given_moves_applied_when_restart_is_requested_then_the_start_formula_is_back :: proc(
	t: ^testing.T,
) {
	w := open(t)
	reach_reference_state(t, &w)

	workspace_restart(&w)

	testing.expect_value(t, workspace_step(&w), 0)
	testing.expect_value(t, w.entry_count, 1)
	current_is(t, &w, START)
	testing.expect_value(t, w.moves.count, 1)
	testing.expect_value(t, w.selected_move, 0)
}

// ============================================================================
// Feature: solving
// ============================================================================

@(test)
given_the_reference_state_when_subtract_2x_then_add_4_are_applied_then_x_equals_21_is_solved :: proc(
	t: ^testing.T,
) {
	w := open(t)
	reach_reference_state(t, &w)

	workspace_toggle_term(&w, algebra.tokenize(workspace_current(&w)).items[5].term)
	testing.expect(t, workspace_apply(&w), "Subtract 2x (recommended, selected by default)")
	current_is(t, &w, "x − 4 = 17")
	testing.expect(t, !workspace_solved(&w), "not solved yet")
	workspace_toggle_term(&w, algebra.tokenize(workspace_current(&w)).items[2].term)
	testing.expect(t, workspace_apply(&w), "Add 4")

	current_is(t, &w, "x = 21")
	testing.expect(t, workspace_solved(&w), "x = 21 is the target")
	testing.expect_value(t, workspace_step(&w), 4)
	testing.expect_value(t, w.moves.count, 0)
}

@(test)
given_a_solved_workspace_when_apply_is_requested_then_it_is_rejected :: proc(t: ^testing.T) {
	w := open(t)
	reach_reference_state(t, &w)
	workspace_toggle_term(&w, algebra.tokenize(workspace_current(&w)).items[5].term)
	_ = workspace_apply(&w)
	workspace_toggle_term(&w, algebra.tokenize(workspace_current(&w)).items[2].term)
	_ = workspace_apply(&w)

	testing.expect(t, !workspace_apply(&w), "nothing left to apply")
	testing.expect_value(t, workspace_step(&w), 4)
}

@(test)
given_a_solved_workspace_when_undo_is_requested_then_it_is_playable_again :: proc(t: ^testing.T) {
	w := open(t)
	reach_reference_state(t, &w)
	workspace_toggle_term(&w, algebra.tokenize(workspace_current(&w)).items[5].term)
	_ = workspace_apply(&w)
	workspace_toggle_term(&w, algebra.tokenize(workspace_current(&w)).items[2].term)
	_ = workspace_apply(&w)

	testing.expect(t, workspace_undo(&w), "undo from a solved state")

	testing.expect(t, !workspace_solved(&w), "no longer solved")
	current_is(t, &w, "x − 4 = 17")
}

// ============================================================================
// Feature: puzzles that end by clearing the coefficient
//   Scenario: playing only by selecting terms (as the player does), the puzzle
//             is solved and its last move is Divide / Multiply both sides.
// ============================================================================

@(private = "file")
puzzle_titled :: proc(t: ^testing.T, title: string, loc := #caller_location) -> (Puzzle, bool) {
	for p in PUZZLES {
		if p.title == title { return p, true }
	}
	testing.expectf(t, false, "no puzzle titled %q", title, loc = loc)
	return {}, false
}

// Selects the first term that offers a move and applies its first move, until solved.
@(private = "file")
play_by_term_selection :: proc(t: ^testing.T, w: ^Workspace, loc := #caller_location) {
	for _ in 0 ..< MAX_HISTORY {
		if workspace_solved(w) { return }
		tokens := algebra.tokenize(workspace_current(w))
		applied := false
		for i in 0 ..< tokens.count {
			term := tokens.items[i].term
			if term == algebra.NO_EXPR { continue }
			workspace_toggle_term(w, term)
			if w.moves.count > 0 && workspace_apply(w) {
				applied = true
				break
			}
			workspace_toggle_term(w, term)
		}
		if !applied { break }
	}
	buf: [algebra.LABEL_CAP * 2]u8
	testing.expectf(
		t,
		workspace_solved(w),
		"stuck at %q",
		algebra.format_equation(workspace_current(w), buf[:]),
		loc = loc,
	)
}

@(private = "file")
expect_puzzle_ends_with :: proc(
	t: ^testing.T,
	title: string,
	before_last: string,
	last_move: string,
	loc := #caller_location,
) {
	puzzle, found := puzzle_titled(t, title, loc)
	if !found { return }
	w, err := workspace_init(puzzle.start, CATEGORIES[puzzle.category].goal_form)
	testing.expect_value(t, err, Workspace_Error.None, loc)
	if err != .None { return }

	play_by_term_selection(t, &w, loc)

	last := w.entry_count - 1
	testing.expect(t, last >= 1, "at least one move", loc = loc)
	if last < 1 { return }
	buf: [algebra.LABEL_CAP * 2]u8
	testing.expect_value(
		t,
		algebra.format_equation(w.entries[last - 1].equation, buf[:]),
		before_last,
		loc,
	)
	testing.expect_value(t, algebra.label_str(&w.entries[last].title), last_move, loc)
}

@(test)
given_the_clear_the_coefficient_puzzle_when_played_by_selecting_terms_then_it_ends_with_divide_by_3 :: proc(
	t: ^testing.T,
) {
	expect_puzzle_ends_with(t, "CLEAR THE COEFFICIENT", "3x = 18", "Divide by 3")
}

@(test)
given_the_flip_the_sign_puzzle_when_played_by_selecting_terms_then_it_ends_with_multiply_by_minus_1 :: proc(
	t: ^testing.T,
) {
	expect_puzzle_ends_with(t, "FLIP THE SIGN", "−x = 5", "Multiply by −1")
}

@(test)
given_the_art_of_isolation_puzzle_when_played_by_selecting_terms_then_it_ends_with_multiply_by_minus_2 :: proc(
	t: ^testing.T,
) {
	expect_puzzle_ends_with(t, "THE ART OF ISOLATION", "−1/2x = 15", "Multiply by −2")
}

@(test)
given_every_catalog_puzzle_when_played_by_selecting_terms_then_its_inferred_goal_is_reached :: proc(
	t: ^testing.T,
) {
	for puzzle in PUZZLES {
		if goal_is_authored(puzzle.category) { continue } 	// LOGIC: logic_workspace_test
		w, err := workspace_init(puzzle.start, CATEGORIES[puzzle.category].goal_form)
		testing.expectf(t, err == .None, "%q: %v", puzzle.title, err)
		if err != .None { continue }
		play_by_term_selection(t, &w)
	}
}

// ============================================================================
// Feature: history remembers the move behind each step (so undo can rewind it)
// ============================================================================

@(test)
given_a_move_is_applied_when_history_is_inspected_then_the_entry_remembers_that_move :: proc(
	t: ^testing.T,
) {
	w := open(t)
	workspace_toggle_term(&w, algebra.tokenize(workspace_current(&w)).items[0].term)
	move := w.moves.items[w.selected_move]

	testing.expect(t, workspace_apply(&w), "Distribute 3 should apply")
	testing.expect_value(t, w.entries[1].move, move)
}

// ============================================================================
// Feature: categories own their puzzles and completion rules
// ============================================================================

@(test)
given_the_order_of_operations_puzzle_when_played_by_selecting_terms_then_it_ends_with_combine :: proc(
	t: ^testing.T,
) {
	expect_puzzle_ends_with(t, "ORDER OF OPERATIONS", "2 + 12", "Combine constants")
}

@(test)
given_an_arithmetic_start_when_the_workspace_opens_then_the_target_is_a_single_number :: proc(
	t: ^testing.T,
) {
	w, err := workspace_init("2 + 3 × 4", .Expression)
	testing.expect_value(t, err, Workspace_Error.None)
	buf: [algebra.LABEL_CAP * 2]u8
	testing.expect_value(t, algebra.format_equation(w.target, buf[:]), "14")
	testing.expect(t, !workspace_solved(&w), "2 + 3 × 4 is not yet a number")
}

@(test)
given_an_equation_written_as_an_expression_when_the_workspace_opens_then_the_start_is_invalid :: proc(
	t: ^testing.T,
) {
	_, err := workspace_init("x + 1 = 2", .Expression)
	testing.expect_value(t, err, Workspace_Error.Invalid_Start)
}

@(test)
given_every_category_when_its_copy_is_read_then_name_objective_and_rule_are_set :: proc(
	t: ^testing.T,
) {
	for info, category in CATEGORIES {
		testing.expectf(t, info.name != "", "%v: name", category)
		testing.expectf(t, info.objective != "", "%v: objective", category)
		testing.expectf(t, info.rule != "", "%v: rule", category)
		if category_has_puzzles(category) {
			testing.expectf(t, info.completion_rule != "", "%v: completion rule", category)
		}
	}
}

@(test)
given_the_catalog_when_categories_are_listed_then_all_but_physics_have_puzzles :: proc(
	t: ^testing.T,
) {
	testing.expect(t, category_has_puzzles(.Algebra), "ALGEBRA has puzzles")
	testing.expect(t, category_has_puzzles(.Arithmetic), "ARITHMETIC has puzzles")
	testing.expect(t, category_has_puzzles(.Logic), "LOGIC has puzzles")
	testing.expect(t, !category_has_puzzles(.Physics), "PHYSICS is coming soon")
	// Grouped by category in tab order, so each category is one contiguous run.
	for i in 1 ..< len(PUZZLES) {
		testing.expectf(
			t,
			PUZZLES[i - 1].category <= PUZZLES[i].category,
			"%q is out of category order",
			PUZZLES[i].title,
		)
	}
}

@(test)
given_every_catalog_puzzle_when_its_goal_is_read_then_the_engine_infers_one :: proc(
	t: ^testing.T,
) {
	for puzzle in PUZZLES {
		buf: [algebra.LABEL_CAP]u8
		testing.expectf(t, puzzle_goal(puzzle, buf[:]) != "", "%q: no goal", puzzle.title)
	}
	buf: [algebra.LABEL_CAP]u8
	first, _ := first_puzzle_in(.Arithmetic)
	testing.expect_value(t, puzzle_goal(PUZZLES[first], buf[:]), "14")
}

// ============================================================================
// Feature: LOGIC puzzles join the catalog
//   Rule: LOGIC puzzles are part of PUZZLES, after ARITHMETIC, with their goal
//         and par written down; the other categories infer theirs.
// ============================================================================

@(test)
given_a_logic_puzzle_when_its_goal_is_read_then_the_authored_goal_is_given :: proc(t: ^testing.T) {
	buf: [algebra.LABEL_CAP]u8
	mirror := Puzzle {
		title    = "MIRROR",
		category = .Logic,
		start    = "¬(p ∧ q)",
		goal     = "¬p ∨ ¬q",
		par      = 1,
	}
	testing.expect_value(t, puzzle_goal(mirror, buf[:]), "¬p ∨ ¬q")
	// Control: an inferred goal is still inferred.
	testing.expect_value(t, puzzle_goal({category = .Arithmetic, start = "2 + 3"}, buf[:]), "5")
}

@(test)
given_the_catalog_when_each_category_is_listed_then_it_is_one_run_of_puzzles :: proc(
	t: ^testing.T,
) {
	total := 0
	for category in Category {
		run := puzzles_in(category)
		total += len(run)
		for &puzzle in run {
			if !testing.expectf(
				t,
				puzzle_index(&puzzle) >= 0,
				"%s (%v) is part of PUZZLES",
				puzzle.title,
				category,
			) {
				break
			}
			testing.expectf(t, puzzle.category == category, "%s is %v", puzzle.title, category)
		}
	}
	testing.expect_value(t, total, len(PUZZLES)) // and no puzzle is left out
	testing.expect(t, len(puzzles_in(.Logic)) > 0, "LOGIC has puzzles")
	testing.expect_value(t, len(puzzles_in(.Physics)), 0)
}

@(test)
given_each_catalog_puzzle_when_its_goal_is_checked_then_only_logic_authors_one :: proc(
	t: ^testing.T,
) {
	for puzzle in PUZZLES {
		if goal_is_authored(puzzle.category) {
			testing.expectf(
				t,
				puzzle.goal != "" && puzzle.par > 0,
				"%s: goal and par",
				puzzle.title,
			)
		} else {
			testing.expectf(
				t,
				puzzle.goal == "" && puzzle.par > 0,
				"%s: the goal is inferred, the par stated",
				puzzle.title,
			)
		}
	}
	testing.expect(t, goal_is_authored(.Logic), "LOGIC authors its goals")
	testing.expect(t, !goal_is_authored(.Algebra), "ALGEBRA infers its goals")
	testing.expect(t, !goal_is_authored(.Arithmetic), "ARITHMETIC infers its goals")
}

@(test)
given_the_logic_category_when_its_copy_is_read_then_it_explains_how_to_win :: proc(t: ^testing.T) {
	info := CATEGORIES[.Logic]
	testing.expect(t, info.objective != "COMING SOON", "LOGIC is no longer coming soon")
	testing.expect(t, info.completion_rule != "", "LOGIC has a completion rule")
	testing.expect_value(t, info.goal_form, Goal_Form.Formula)
}

@(test)
given_every_move_kind_when_its_category_is_read_then_numbers_are_arithmetic_and_balance_is_algebra :: proc(
	t: ^testing.T,
) {
	arithmetic := [?]algebra.Move_Kind {
		.Multiply_Constants,
		.Combine_Constants,
		.Distribute,
		.Commute,
		.Associate,
	}
	algebra := [?]algebra.Move_Kind {
		.Combine_Like_Terms,
		.Add_To_Both,
		.Subtract_From_Both,
		.Divide_Both,
		.Multiply_Both,
		.Apply_Function,
	}
	for kind in arithmetic { testing.expect_value(t, move_category(kind), Category.Arithmetic) }
	for kind in algebra { testing.expect_value(t, move_category(kind), Category.Algebra) }
}

@(test)
given_the_reference_state_when_counted_by_category_then_the_filter_lists_exactly_those_moves :: proc(
	t: ^testing.T,
) {
	w, _ := workspace_init(REFERENCE)
	// 3x − 4 = 2x + 17 offers Subtract 2x, Add 4 and Subtract 17: all ALGEBRA.
	testing.expect_value(t, workspace_category_move_count(&w, .Algebra), 3)
	testing.expect_value(t, workspace_category_move_count(&w, .Arithmetic), 0)

	workspace_set_filter(&w, Category.Arithmetic)
	testing.expect_value(t, w.moves.count, 0)
	testing.expect_value(t, workspace_category_move_count(&w, .Algebra), 3) // ignores the filter

	workspace_set_filter(&w, nil)
	testing.expect_value(t, w.moves.count, 3)
}

// ============================================================================
// Feature: every shipped puzzle with an inferred goal can be finished
//   Rule: the solver reaches each ALGEBRA and ARITHMETIC puzzle's target in
//         at most ALGEBRA_MAX_MOVES player moves.
// ============================================================================

@(test)
given_each_inferred_goal_puzzle_when_solved_then_its_target_is_reached_within_the_move_cap :: proc(
	t: ^testing.T,
) {
	checked := 0
	for puzzle in PUZZLES {
		if goal_is_authored(puzzle.category) { continue }
		start, err := parse_puzzle_start(puzzle)
		if !testing.expectf(t, err == .None, "%s: %v", puzzle.title, err) { return }
		target, ok := algebra.infer_target(start)
		if !testing.expectf(t, ok, "%s: no target", puzzle.title) { return }
		s := algebra.solve(start, target, ALGEBRA_MAX_MOVES)
		if !testing.expectf(
			t,
			s.status == .Solved,
			"%s: %v after %d states",
			puzzle.title,
			s.status,
			s.states,
		) {
			return
		}
		testing.expectf(t, s.count > 0, "%s: already solved at the start", puzzle.title)
		checked += 1
	}
	testing.expectf(t, checked >= 11, "only %d puzzles checked", checked)
}

// ---- par and hints -----------------------------------------------------------

@(private = "file")
open_puzzle :: proc(t: ^testing.T, puzzle: Puzzle, loc := #caller_location) -> (Workspace, bool) {
	w, err := workspace_init(puzzle.start, CATEGORIES[puzzle.category].goal_form, puzzle.par)
	ok := testing.expectf(t, err == .None, "%s: %v", puzzle.title, err, loc = loc)
	return w, ok
}

@(private = "file")
lists_move :: proc(list: algebra.Move_List, m: algebra.Move) -> bool {
	list := list
	for c in list.items[:list.count] {
		if c == m { return true }
	}
	return false
}

// Moves left to the target from the current formula (-1: none in the cap).
@(private = "file")
moves_left :: proc(w: ^Workspace) -> int {
	s := algebra.solve(workspace_current(w), w.target, ALGEBRA_MAX_MOVES)
	return s.status == .Solved ? s.count : -1
}

// ============================================================================
// Feature: par
//   Rule: every inferred-goal puzzle's par is its shortest solution over the
//         moves the screen offers; the workspace keeps it.
// ============================================================================

@(test)
given_each_inferred_goal_puzzle_when_solved_then_its_par_is_the_shortest_solution :: proc(
	t: ^testing.T,
) {
	for puzzle in PUZZLES {
		if goal_is_authored(puzzle.category) { continue }
		w, ok := open_puzzle(t, puzzle)
		if !ok { return }
		left := moves_left(&w)
		if !testing.expectf(
			t,
			puzzle.par > 0 && puzzle.par == left,
			"%s: par %d, the shortest solution takes %d",
			puzzle.title,
			puzzle.par,
			left,
		) {
			return
		}
	}
}

@(test)
given_a_par_when_the_workspace_opens_then_it_is_kept_through_restart :: proc(t: ^testing.T) {
	w, err := workspace_init(START, .Equation, 4)
	if !testing.expect_value(t, err, Workspace_Error.None) { return }
	testing.expect_value(t, w.par, 4)
	_ = workspace_take_hint(&w)
	_ = workspace_apply(&w)
	workspace_restart(&w)
	testing.expect_value(t, w.par, 4)
}

// ============================================================================
// Feature: hints
//   Rule: a hint is the next move of a shortest solution and the first tile
//         that lists it; taking it selects both without applying anything.
// ============================================================================

@(test)
given_the_start_when_a_hint_is_asked_then_its_first_tile_lists_it_and_it_saves_a_move :: proc(
	t: ^testing.T,
) {
	for puzzle in PUZZLES {
		if goal_is_authored(puzzle.category) { continue }
		w, ok := open_puzzle(t, puzzle)
		if !ok { return }
		before := moves_left(&w)
		hint, tile, has := workspace_hint(&w)
		if !testing.expectf(t, has, "%s: the start has a hint", puzzle.title) { return }
		current := workspace_current(&w)
		if !testing.expectf(
			t,
			lists_move(algebra.tile_moves(current, tile), hint),
			"%s: tile %d does not list the hint %v",
			puzzle.title,
			tile,
			hint.kind,
		) {
			return
		}
		for earlier in 0 ..< max(tile, 0) {
			if !testing.expectf(
				t,
				!lists_move(algebra.tile_moves(current, earlier), hint),
				"%s: tile %d lists the hint before tile %d",
				puzzle.title,
				earlier,
				tile,
			) {
				return
			}
		}
		after, applied := algebra.apply_move(current, hint)
		if !testing.expectf(t, applied, "%s: the hint does not apply", puzzle.title) { return }
		rest := algebra.solve(after, w.target, ALGEBRA_MAX_MOVES)
		if !testing.expectf(
			t,
			rest.status == .Solved && rest.count == before - 1,
			"%s: after the hint %d moves are left, want %d",
			puzzle.title,
			rest.count,
			before - 1,
		) {
			return
		}
	}
}

@(test)
given_a_hint_when_taken_then_its_tile_and_move_are_selected_but_nothing_is_applied :: proc(
	t: ^testing.T,
) {
	w := open(t)
	hint, tile, has := workspace_hint(&w)
	if !testing.expect(t, has, "the start has a hint") { return }
	if !testing.expect(t, workspace_take_hint(&w), "the hint is taken") { return }

	testing.expect_value(t, workspace_step(&w), 0)
	token := algebra.tokenize(workspace_current(&w)).items[tile]
	if token.term != algebra.NO_EXPR {
		testing.expect_value(t, w.selection, Maybe(algebra.Expr_Id)(token.term))
		testing.expect_value(t, w.selected_op, -1)
	} else {
		testing.expect_value(t, w.selected_op, tile)
		testing.expect(t, w.selection == nil, "no term selected")
	}
	if !testing.expect(t, w.selected_move < w.moves.count, "a move is chosen") { return }
	testing.expect_value(t, w.moves.items[w.selected_move], hint)

	want, _ := algebra.apply_move(workspace_current(&w), hint)
	if !testing.expect(t, workspace_apply(&w), "the hinted move applies") { return }
	testing.expect_value(t, workspace_step(&w), 1)
	testing.expect(t, workspace_current(&w) == want, "the hinted move was applied")
}

@(test)
given_a_filter_hiding_the_hint_when_it_is_taken_then_the_filter_is_cleared :: proc(t: ^testing.T) {
	w := open(t)
	hint, _, has := workspace_hint(&w)
	if !testing.expect(t, has, "the start has a hint") { return }
	own := move_category(hint.kind)
	other := own == .Algebra ? Category.Arithmetic : Category.Algebra

	workspace_set_filter(&w, other)
	if !testing.expect(t, workspace_take_hint(&w), "the hint is taken") { return }
	testing.expect(t, w.filter == nil, "the hiding filter is cleared")
	testing.expect_value(t, w.moves.items[w.selected_move], hint)

	w = open(t)
	workspace_set_filter(&w, own)
	if !testing.expect(t, workspace_take_hint(&w), "the hint is taken") { return }
	testing.expect_value(t, w.filter, Maybe(Category)(own)) // it shows the hint: kept
}

@(test)
given_a_solved_workspace_when_a_hint_is_asked_then_there_is_none_and_nothing_changes :: proc(
	t: ^testing.T,
) {
	w, err := workspace_init("x + 7 = 12")
	if !testing.expect_value(t, err, Workspace_Error.None) { return }
	if !testing.expect(t, workspace_take_hint(&w) && workspace_apply(&w), "one hint solves it") {
		return
	}
	if !testing.expect(t, workspace_solved(&w), "solved") { return }
	_, _, has := workspace_hint(&w)
	testing.expect(t, !has, "no hint once solved")
	step := workspace_step(&w)
	testing.expect(t, !workspace_take_hint(&w), "nothing to take")
	testing.expect_value(t, workspace_step(&w), step)
}

@(test)
given_a_player_off_the_shortest_path_when_a_hint_is_taken_then_it_leads_back :: proc(
	t: ^testing.T,
) {
	// From every move a player can make at the start, the hint still saves a move.
	w := open(t)
	start := workspace_current(&w)
	hint, _, _ := workspace_hint(&w)
	moves := algebra.player_moves(start)
	tried := 0
	for m in moves.items[:moves.count] {
		if m == hint { continue }
		after, ok := algebra.apply_move(start, m)
		if !ok { continue }
		off := Workspace {
			start  = after,
			target = w.target,
		}
		workspace_restart(&off)
		left := moves_left(&off)
		if left <= 0 { continue }
		if !testing.expect(t, workspace_take_hint(&off) && workspace_apply(&off), "hint applies") {
			return
		}
		if !testing.expectf(
			t,
			moves_left(&off) == left - 1,
			"after %v the hint saves no move",
			m.kind,
		) {
			return
		}
		tried += 1
	}
	testing.expect(t, tried > 0, "some move leaves the shortest path")
}

@(test)
given_each_inferred_goal_puzzle_when_played_by_hints_then_it_is_solved_at_par :: proc(
	t: ^testing.T,
) {
	for puzzle in PUZZLES {
		if goal_is_authored(puzzle.category) { continue }
		w, ok := open_puzzle(t, puzzle)
		if !ok { return }
		for _ in 0 ..< puzzle.par {
			if !workspace_take_hint(&w) || !workspace_apply(&w) { break }
		}
		if !testing.expectf(
			t,
			workspace_solved(&w) && workspace_step(&w) == puzzle.par,
			"%s: %d moves by hints, solved %v, par %d",
			puzzle.title,
			workspace_step(&w),
			workspace_solved(&w),
			puzzle.par,
		) {
			return
		}
	}
}

// ============================================================================
// Feature: the solver plays by the screen's rules
//   Rule: selecting a tile lists exactly algebra.tile_moves, so the moves the
//         solver searches are the ones a player can make.
// ============================================================================

@(test)
given_each_puzzle_start_when_a_tile_is_selected_then_its_moves_are_the_engines_tile_moves :: proc(
	t: ^testing.T,
) {
	for puzzle in PUZZLES {
		if goal_is_authored(puzzle.category) { continue }
		base, ok := open_puzzle(t, puzzle)
		if !ok { return }
		current := workspace_current(&base)
		tokens := algebra.tokenize(current)
		for i in 0 ..< tokens.count {
			token := tokens.items[i]
			w := base
			switch {
			case token.term != algebra.NO_EXPR: workspace_toggle_term(&w, token.term)
			case token.kind == .Operator: workspace_toggle_op(&w, i)
			case: continue
			}
			want := algebra.tile_moves(current, i)
			if !testing.expectf(
				t,
				w.moves == want,
				"%s: tile %d lists %d moves, tile_moves %d",
				puzzle.title,
				i,
				w.moves.count,
				want.count,
			) {
				return
			}
		}
	}
}

@(test)
given_a_puzzle_where_the_recommender_is_not_shortest_when_played_by_hints_then_hints_take_the_shortest_path :: proc(
	t: ^testing.T,
) {
	// The recommender combines the constants after distributing (5 moves);
	// hints subtract 2x instead, and then 1 from both sides (4 moves).
	w, err := workspace_init("2(x + 1) + 1 = 3x + 1")
	if !testing.expect_value(t, err, Workspace_Error.None) { return }
	for _ in 0 ..< 4 {
		if !workspace_take_hint(&w) || !workspace_apply(&w) { break }
	}
	testing.expect(t, workspace_solved(&w), "solved by hints")
	testing.expect_value(t, workspace_step(&w), 4)
}

// ============================================================================
// Feature: the RECOMMENDED badge
//   Rule: the recommended move is the first of the UNFILTERED list for the
//         current formula. The workspace keeps it, worked out on every
//         refresh, so drawing a card's badge asks the engine nothing.
// ============================================================================

// What the badge means, from the engine directly.
@(private = "file")
recommended_by_engine :: proc(w: ^Workspace) -> Maybe(algebra.Move) {
	unfiltered := algebra.valid_moves(workspace_current(w))
	if unfiltered.count == 0 { return nil }
	return unfiltered.items[0]
}

@(private = "file")
expect_badge_in_step :: proc(t: ^testing.T, w: ^Workspace, what: string) -> bool {
	want := recommended_by_engine(w)
	if !testing.expectf(
		t,
		w.recommended == want,
		"after %s: keeps %v, the engine says %v",
		what,
		w.recommended,
		want,
	) {
		return false
	}
	for i in 0 ..< w.moves.count {
		badge := want != nil && w.moves.items[i] == want.?
		if !testing.expectf(
			t,
			workspace_is_recommended(w, i) == badge,
			"after %s: card %d's badge",
			what,
			i,
		) {
			return false
		}
	}
	return testing.expect(t, !workspace_is_recommended(w, w.moves.count), "no badge out of range")
}

@(test)
given_any_play_when_the_cards_are_drawn_then_the_badge_follows_the_engine :: proc(t: ^testing.T) {
	for puzzle in PUZZLES {
		if goal_is_authored(puzzle.category) { continue }
		w, err := workspace_init(puzzle.start, CATEGORIES[puzzle.category].goal_form, puzzle.par)
		if !testing.expect_value(t, err, Workspace_Error.None) { return }
		if !expect_badge_in_step(t, &w, "opening") { return }
		seed := u32(len(puzzle.start))
		for step in 0 ..< 40 {
			seed = seed * 1664525 + 1013904223
			roll := int(seed >> 8)
			tokens := algebra.tokenize(workspace_current(&w))
			what: string
			switch roll % 7 {
			case 0:
				what = "selecting a term"
				if tokens.count >
				   0 { workspace_toggle_term(&w, tokens.items[roll % tokens.count].term) }
			case 1:
				what = "selecting an operator"
				if tokens.count > 0 { workspace_toggle_op(&w, roll % tokens.count) }
			case 2:
				what = "filtering"
				categories := [?]Maybe(Category){nil, .Algebra, .Arithmetic, .Logic}
				workspace_set_filter(&w, categories[roll % len(categories)])
			case 3, 4:
				what = "applying the hint"
				if workspace_take_hint(&w) { _ = workspace_apply(&w) }
			case 5:
				what = "undoing"
				_ = workspace_undo(&w)
			case 6:
				what = step % 3 == 0 ? "restarting" : "stepping the selection"
				if step % 3 == 0 { workspace_restart(&w) } else { workspace_step_selection(&w, 1) }
			}
			if !expect_badge_in_step(t, &w, what) { return }
		}
	}
}
