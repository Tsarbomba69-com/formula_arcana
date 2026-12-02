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
given_the_reference_formula_when_subtract_2x_is_applied_then_the_x_terms_cancel_and_merge :: proc(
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

// Balance moves are atomic: only the target and the one like term it lands on
// change. Unrelated terms (here −12 + 8) are left for Combine Constants.
@(private = "file")
apply_balance_on_token :: proc(
	t: ^testing.T,
	src: string,
	tok: int,
	kind: Move_Kind,
	loc := #caller_location,
) -> Equation {
	eq := parse_ok(t, src, loc)
	moves := valid_moves(eq, tok)
	for m in moves.items[:moves.count] {
		if m.kind != kind { continue }
		out, ok := apply_move(eq, m)
		testing.expect(t, ok, "the balance move should apply", loc = loc)
		return out
	}
	testing.expectf(t, false, "%q should offer %v on token %d", src, kind, tok, loc = loc)
	return eq
}

@(test)
given_uncombined_constants_when_subtract_2x_is_applied_then_only_the_x_terms_change :: proc(
	t: ^testing.T,
) {
	// tokens: 3 x − 12 + 8 = 2 x + 17  → token 7 is the "2" of 2x
	expect_equation(
		t,
		apply_balance_on_token(t, DISTRIBUTED, 7, .Subtract_From_Both),
		"x − 12 + 8 = 17",
	)
}

@(test)
given_uncombined_constants_when_subtract_17_is_applied_then_it_merges_into_the_first_constant_only :: proc(
	t: ^testing.T,
) {
	// token 10 is "17"
	expect_equation(
		t,
		apply_balance_on_token(t, DISTRIBUTED, 10, .Subtract_From_Both),
		"3x − 29 + 8 = 2x",
	)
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

// ============================================================================
// T8 (rational numbers): each rewrite is exact with one fractional constant
// ============================================================================

@(test)
given_one_fractional_constant_when_each_move_kind_is_performed_then_the_result_is_exact :: proc(
	t: ^testing.T,
) {
	Case :: struct {
		src:  string,
		kind: Move_Kind,
		want: string,
	}
	cases := [?]Case {
		{"1/2 + 3 = x", .Combine_Constants, "7/2 = x"},
		{"3(x − 1/2) = 4", .Distribute, "3x − 3/2 = 4"},
		{"x + 1/2 = 3", .Subtract_From_Both, "x = 5/2"},
		{"x − 1/3 = 1/2", .Add_To_Both, "x = 5/6"},
		{"2x = 7", .Divide_Both, "x = 7/2"},
		{"−x = 7/2", .Multiply_Both, "x = −7/2"},
	}
	for c in cases {
		eq := parse_ok(t, c.src)
		moves := valid_moves(eq)
		found := false
		for m in moves.items[:moves.count] {
			if m.kind != c.kind { continue }
			found = true
			out, ok := alg_perform(&eq, m)
			testing.expectf(t, ok, "%q: %v should perform", c.src, c.kind)
			buf: [LABEL_CAP * 2]u8
			got := format_equation(out, buf[:])
			testing.expectf(t, got == c.want, "%q %v: got %q, want %q", c.src, c.kind, got, c.want)
			break
		}
		testing.expectf(t, found, "%q should offer %v", c.src, c.kind)
	}
}
