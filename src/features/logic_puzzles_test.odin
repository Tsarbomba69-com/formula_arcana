package features

import "../logic"
import "core:testing"

// ============================================================================
// Feature: the LOGIC puzzle catalog
//   Rule: every shipped LOGIC puzzle can be completed. Its start and goal
//         parse and print exactly as written, mean the same thing, and the
//         solver reaches the goal in exactly the puzzle's par.
// ============================================================================

@(test)
given_each_logic_puzzle_when_parsed_then_start_and_goal_read_exactly_as_written :: proc(
	t: ^testing.T,
) {
	for puzzle in puzzles_in(.Logic) {
		start, goal, ok := parse_logic_puzzle(puzzle)
		if !testing.expectf(t, ok, "%s: start and goal parse", puzzle.title) { continue }
		// What the player sees is the canonical text, so the catalog stores it.
		buf: [logic.LABEL_CAP * 2]u8
		testing.expect_value(t, logic.format_formula(start, buf[:]), puzzle.start)
		testing.expect_value(t, logic.format_formula(goal, buf[:]), puzzle.goal)
	}
}

@(test)
given_each_logic_puzzle_when_validated_then_its_goal_means_the_same_as_its_start :: proc(
	t: ^testing.T,
) {
	for puzzle in puzzles_in(.Logic) {
		start, goal, ok := parse_logic_puzzle(puzzle)
		if !testing.expectf(t, ok, "%s parses", puzzle.title) { continue }
		testing.expectf(
			t,
			logic.validate_puzzle(start, goal) == .None,
			"%s: %v",
			puzzle.title,
			logic.validate_puzzle(start, goal),
		)
	}
}

@(test)
given_each_logic_puzzle_when_solved_then_the_goal_is_reached_in_exactly_its_par :: proc(
	t: ^testing.T,
) {
	for puzzle in puzzles_in(.Logic) {
		start, goal, ok := parse_logic_puzzle(puzzle)
		if !testing.expectf(t, ok, "%s parses", puzzle.title) { continue }
		s := logic.solve(start, goal, LOGIC_MAX_MOVES)
		if !testing.expectf(t, s.status == .Solved, "%s: %v", puzzle.title, s.status) {
			continue
		}
		testing.expectf(
			t,
			s.count == puzzle.par,
			"%s: solved in %d moves, par says %d",
			puzzle.title,
			s.count,
			puzzle.par,
		)
		// And: the solution replays to the goal.
		f := start
		for m in s.moves[:s.count] {
			result := logic.apply_move(f, m)
			if !testing.expectf(t, result.error == .None, "%s: a move fails", puzzle.title) {
				break
			}
			f = result.formula
		}
		testing.expectf(t, logic.is_solved(f, goal), "%s: replay reaches the goal", puzzle.title)
	}
}

@(test)
given_the_logic_catalog_when_checked_then_entries_are_complete_and_ordered_by_difficulty :: proc(
	t: ^testing.T,
) {
	catalog := puzzles_in(.Logic)
	testing.expect(t, len(catalog) > 0, "the catalog is not empty")
	previous_rating := 1
	for puzzle, i in catalog {
		testing.expectf(t, puzzle.title != "", "puzzle %d has a title", i)
		testing.expectf(t, puzzle.brief != "", "%s has a brief", puzzle.title)
		testing.expectf(t, puzzle.category == .Logic, "%s is a LOGIC puzzle", puzzle.title)
		testing.expectf(t, puzzle.par >= 1, "%s: par is at least one move", puzzle.title)
		testing.expectf(
			t,
			puzzle.par <= LOGIC_MAX_MOVES,
			"%s: par within LOGIC_MAX_MOVES",
			puzzle.title,
		)
		testing.expectf(
			t,
			puzzle.rating >= previous_rating && puzzle.rating <= 3,
			"%s: rating %d (1 ..= 3, never dropping)",
			puzzle.title,
			puzzle.rating,
		)
		previous_rating = puzzle.rating
		for other in catalog[i + 1:] {
			testing.expectf(t, other.title != puzzle.title, "%s: titles are unique", puzzle.title)
		}
	}
}

@(test)
given_a_puzzle_that_does_not_parse_when_parsed_then_it_is_refused :: proc(t: ^testing.T) {
	bad := Puzzle {
		title = "BROKEN",
		start = "p ∧",
		goal  = "p",
	}
	_, _, ok := parse_logic_puzzle(bad)
	testing.expect(t, !ok, "a start that does not parse is refused")
	bad.start, bad.goal = "p", "(p"
	_, _, ok = parse_logic_puzzle(bad)
	testing.expect(t, !ok, "a goal that does not parse is refused")
	// Control: a well-formed one parses.
	_, _, ok = parse_logic_puzzle(puzzles_in(.Logic)[0])
	testing.expect(t, ok, "a shipped puzzle parses")
}
