package algebra

import "core:testing"

@(test)
given_the_target_x_equals_21_when_checking_formulas_then_only_the_isolated_value_is_solved :: proc(
	t: ^testing.T,
) {
	target := parse_ok(t, "x = 21")

	testing.expect(t, is_solved(parse_ok(t, "x = 21"), target), "x = 21 solves it")
	testing.expect(t, !is_solved(parse_ok(t, "x = 20"), target), "wrong value")
	testing.expect(t, !is_solved(parse_ok(t, "x − 4 = 17"), target), "extra term")
	testing.expect(t, !is_solved(parse_ok(t, "21 = x"), target), "variable must be on the left")
	testing.expect(t, !is_solved(parse_ok(t, START), target), "start is not solved")
}

// ============================================================================
// Feature: operation selection narrows or triggers structural moves
// ============================================================================

// ============================================================================
// T10 (rational numbers): completion compares exact values (D7)
// ============================================================================

@(test)
given_a_fraction_target_when_checking_formulas_then_equal_values_solve_it :: proc(t: ^testing.T) {
	target := parse_ok(t, "x = 14/4")
	testing.expect(t, is_solved(parse_ok(t, "x = 7/2"), target), "7/2 equals 14/4")
	testing.expect(t, !is_solved(parse_ok(t, "x = 7"), target), "7 is not 7/2")
	testing.expect(t, !is_solved(parse_ok(t, "x = −7/2"), target), "the sign matters")
}
