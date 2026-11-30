package algebra

import "core:testing"

// ============================================================================
// Feature: completion rule ("One variable. One value. No extra terms.")
// ============================================================================

@(test)
given_the_start_formula_when_distribute_is_applied_then_brackets_expand_without_combining :: proc(
	t: ^testing.T,
) {
	expect_equation(t, apply_pick(t, START, 0), DISTRIBUTED)
}

@(test)
given_a_distributed_formula_when_combine_constants_is_applied_then_constants_merge :: proc(
	t: ^testing.T,
) {
	expect_equation(t, apply_pick(t, DISTRIBUTED, 0), REFERENCE)
}

@(test)
given_the_reference_formula_when_subtract_2x_is_applied_then_the_result_is_simplified :: proc(
	t: ^testing.T,
) {
	expect_equation(t, apply_pick(t, REFERENCE, 0), "x − 4 = 17")
}

@(test)
given_the_reference_formula_when_add_4_is_applied_then_the_left_constant_disappears :: proc(
	t: ^testing.T,
) {
	expect_equation(t, apply_pick(t, REFERENCE, 1), "3x = 2x + 21")
}

@(test)
given_the_reference_formula_when_subtract_17_is_applied_then_the_right_constant_disappears :: proc(
	t: ^testing.T,
) {
	expect_equation(t, apply_pick(t, REFERENCE, 2), "3x − 21 = 2x")
}

@(test)
given_x_minus_4_equals_17_when_add_4_is_applied_then_x_equals_21 :: proc(t: ^testing.T) {
	expect_equation(t, apply_pick(t, "x − 4 = 17", 0), "x = 21")
}

@(test)
given_a_move_from_another_formula_when_applied_then_it_is_rejected_and_nothing_changes :: proc(
	t: ^testing.T,
) {
	distribute := valid_moves(parse_ok(t, START)).items[0]
	other := parse_ok(t, "x − 4 = 17")

	result, ok := apply_move(other, distribute)

	testing.expect(t, !ok, "a stale move must not apply")
	expect_equation(t, result, "x − 4 = 17")
}

// ---- history notes -------------------------------------------------------------

@(test)
given_a_distribute_move_when_explained_then_it_says_what_it_became :: proc(t: ^testing.T) {
	eq := parse_ok(t, START)
	expect_label(t, explain_move(eq, valid_moves(eq).items[0]), "3(x − 4) becomes 3x − 12.")
}

@(test)
given_a_combine_move_when_explained_then_it_says_what_it_became :: proc(t: ^testing.T) {
	eq := parse_ok(t, DISTRIBUTED)
	expect_label(t, explain_move(eq, valid_moves(eq).items[0]), "−12 + 8 becomes −4.")
}
