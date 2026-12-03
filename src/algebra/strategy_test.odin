package algebra

import "core:testing"

@(test)
given_the_start_formula_when_listing_moves_then_only_distribute_3_is_offered :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, START)
	moves := valid_moves(eq)

	testing.expect_value(t, moves.count, 1)
	testing.expect_value(t, moves.items[0].kind, Move_Kind.Distribute)
	expect_label(t, title_of(eq, moves.items[0]), "Distributive property")
}

@(test)
given_a_distributive_move_when_described_then_its_title_names_the_general_transformation :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, START)
	moves := valid_moves(eq)
	expect_label(t, describe_move(eq, moves.items[0]).title, "Distributive property")
}

@(test)
given_expression_tokens_when_each_term_is_selected_then_all_valid_moves_for_that_term_are_listed :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, START)
	tokens := tokenize(eq)
	distributable_term := tokens.items[0].term

	for i in 0 ..< tokens.count {
		term := tokens.items[i].term
		if term == NO_EXPR { continue }

		already_checked := false
		for previous in 0 ..< i {
			if tokens.items[previous].term == term {
				already_checked = true
				break
			}
		}
		if already_checked { continue }

		moves := valid_moves(eq, term)
		if term == distributable_term {
			testing.expect_value(t, moves.count, 1)
			testing.expect_value(t, moves.items[0].kind, Move_Kind.Distribute)
		} else {
			testing.expect_value(t, moves.count, 0)
		}
	}
}

@(test)
given_a_distributed_formula_when_listing_moves_then_only_combine_constants_is_offered :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, DISTRIBUTED)
	moves := valid_moves(eq)

	testing.expect_value(t, moves.count, 1)
	testing.expect_value(t, moves.items[0].kind, Move_Kind.Combine_Constants)
	expect_label(t, title_of(eq, moves.items[0]), "Combine constants")
}

@(test)
given_the_reference_formula_when_listing_moves_then_three_balance_moves_appear_in_design_order :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, REFERENCE)
	moves := valid_moves(eq)

	testing.expect_value(t, moves.count, 3)
	titles := [?]string{"Subtract 2x", "Add 4", "Subtract 17"}
	for i in 0 ..< min(moves.count, len(titles)) {
		expect_label(t, title_of(eq, moves.items[i]), titles[i])
	}
	// "Subtract 3x" is NOT offered: it would leave a negative variable coefficient.
}

@(test)
given_the_reference_formula_when_describing_moves_then_cards_show_preview_and_hint :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, REFERENCE)
	moves := valid_moves(eq)

	previews := [?]string {
		"3x − 4 − 2x = 2x + 17 − 2x",
		"3x − 4 + 4 = 2x + 17 + 4",
		"3x − 4 − 17 = 2x + 17 − 17",
	}
	hints := [?]string {
		"Cancel the variable on the right.",
		"Remove the constant on the left.",
		"Move the right-hand constant.",
	}
	for i in 0 ..< min(moves.count, len(previews)) {
		view := describe_move(eq, moves.items[i])
		expect_label(t, view.preview, previews[i])
		expect_label(t, view.hint, hints[i])
	}
}

@(test)
given_a_move_when_described_then_heading_is_uppercase_but_the_variable_stays_lowercase :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, REFERENCE)
	moves := valid_moves(eq)

	expect_label(t, describe_move(eq, moves.items[0]).heading, "AFTER SUBTRACTING 2x")
	expect_label(t, describe_move(eq, moves.items[1]).heading, "AFTER ADDING 4")

	start := parse_ok(t, START)
	expect_label(
		t,
		describe_move(start, valid_moves(start).items[0]).heading,
		"AFTER DISTRIBUTING 3",
	)
}

@(test)
given_variables_on_both_sides_when_the_left_coefficient_is_smaller_then_the_right_variable_is_still_cancelled :: proc(
	t: ^testing.T,
) {
	// Cancelling 2x would strand x on the right, where no move can solve it.
	eq := parse_ok(t, "2x + 1 = 5x − 3")
	moves := valid_moves(eq)

	testing.expect_value(t, moves.count, 3)
	titles := [?]string{"Subtract 5x", "Subtract 1", "Add 3"}
	for i in 0 ..< min(moves.count, len(titles)) {
		expect_label(t, title_of(eq, moves.items[i]), titles[i])
	}
	expect_label(t, describe_move(eq, moves.items[0]).hint, "Cancel the variable on the right.")
}

@(test)
given_a_smaller_left_coefficient_when_the_first_move_is_always_taken_then_the_inferred_target_is_reached :: proc(
	t: ^testing.T,
) {
	for start in ([?]string{"2x + 1 = 5x − 3", "3/2(x − 4) + 8 = 2x + 17"}) {
		eq := parse_ok(t, start)
		target, ok := infer_target(eq)
		testing.expectf(t, ok, "%q: target", start)
		for _ in 0 ..< 16 {
			if is_solved(eq, target) { break }
			moves := valid_moves(eq)
			if moves.count == 0 { break }
			eq, _ = apply_move(eq, moves.items[0])
		}
		buf: [LABEL_CAP * 2]u8
		testing.expectf(
			t,
			is_solved(eq, target),
			"%q: stuck at %q",
			start,
			format_equation(eq, buf[:]),
		)
	}
}

@(test)
given_the_variable_is_only_on_the_left_when_listing_moves_then_only_left_constants_are_offered :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, "x − 4 = 17")
	moves := valid_moves(eq)

	testing.expect_value(t, moves.count, 1)
	expect_label(t, title_of(eq, moves.items[0]), "Add 4")
}

@(test)
given_a_solved_formula_when_listing_moves_then_nothing_is_offered :: proc(t: ^testing.T) {
	moves := valid_moves(parse_ok(t, "x = 21"))
	testing.expect_value(t, moves.count, 0)
}

// ---- term selection narrows the list ---------------------------------------

@(test)
given_a_constant_term_is_selected_when_listing_moves_then_only_moves_on_that_term_remain :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, REFERENCE)
	tokens := tokenize(eq)

	moves := valid_moves(eq, tokens.items[3].term) // the "4" of −4

	testing.expect_value(t, moves.count, 1)
	expect_label(t, title_of(eq, moves.items[0]), "Add 4")
}

@(test)
given_the_right_variable_term_is_selected_when_listing_moves_then_subtract_2x_remains :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, REFERENCE)
	tokens := tokenize(eq)

	moves := valid_moves(eq, tokens.items[5].term) // the "2x"

	testing.expect_value(t, moves.count, 1)
	expect_label(t, title_of(eq, moves.items[0]), "Subtract 2x")
}

@(test)
given_a_term_with_no_valid_move_is_selected_when_listing_moves_then_the_list_is_empty :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, REFERENCE)
	tokens := tokenize(eq)

	moves := valid_moves(eq, tokens.items[0].term) // the "3x"

	testing.expect_value(t, moves.count, 0)
}

// ============================================================================
// Feature: applying a move
// ============================================================================

@(test)
given_the_start_formula_when_the_implicit_multiply_or_paren_is_selected_then_distribute_is_offered :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, START) // 3(x − 4) + 8 = 2x + 17

	// Selecting "(" at index 1 targets the grouped product 3(x − 4)
	moves := valid_moves(eq, 1)

	testing.expect_value(t, moves.count, 1)
	testing.expect_value(t, moves.items[0].kind, Move_Kind.Distribute)
}

@(test)
given_a_distributed_formula_when_the_plus_between_constants_is_selected_then_combine_constants_is_offered :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, DISTRIBUTED) // 3x − 12 + 8 = 2x + 17
	tokens := tokenize(eq)

	// Tokens: 0:"3", 1:"x", 2:"−", 3:"12", 4:"+", 5:"8", ...
	plus_idx := 4
	expect_label(t, tokens.items[plus_idx].text, "+")

	moves := valid_moves(eq, plus_idx)

	testing.expect_value(t, moves.count, 2)
	testing.expect_value(t, moves.items[0].kind, Move_Kind.Combine_Constants)
	testing.expect_value(t, moves.items[1].kind, Move_Kind.Commute)
}

@(test)
given_an_equation_when_the_equals_sign_is_selected_then_no_local_operation_move_is_offered :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, REFERENCE) // 3x − 4 = 2x + 17
	tokens := tokenize(eq)

	// Token 4 is "="
	expect_label(t, tokens.items[4].text, "=")
	moves := valid_moves(eq, 4)

	testing.expect_value(t, moves.count, 0)
}

// ============================================================================
// Feature: valid_moves offers divide / multiply both sides as the final step
//   Rule: once the equation reads "ax = c", the coefficient is cleared:
//         Divide by a when |a| ≥ 2 and a divides c exactly (integer engine),
//         Multiply by −1 when a = −1. Never earlier, never for an inexact split.
// ============================================================================

@(private = "file")
find_kind :: proc(moves: Move_List, kind: Move_Kind) -> (Move, bool) {
	moves := moves
	for m in moves.items[:moves.count] {
		if m.kind == kind { return m, true }
	}
	return {}, false
}

@(private = "file")
expect_only_move :: proc(
	t: ^testing.T,
	src: string,
	kind: Move_Kind,
	coef: i64,
	title: string,
	result: string,
	loc := #caller_location,
) {
	eq := parse_ok(t, src, loc)
	moves := valid_moves(eq)

	testing.expect_value(t, moves.count, 1, loc)
	if moves.count != 1 { return }
	m := moves.items[0]
	testing.expect_value(t, m.kind, kind, loc)
	testing.expect_value(t, m.operand.coef, whole_rational(coef), loc)
	expect_label(t, title_of(eq, m), title, loc)

	out, ok := apply_move(eq, m)
	testing.expect(t, ok, "the offered move must apply", loc = loc)
	expect_equation(t, out, result, loc)
}

@(test)
given_3x_equals_21_when_listing_moves_then_only_divide_by_3_is_offered_and_isolates_x :: proc(
	t: ^testing.T,
) {
	expect_only_move(t, "3x = 21", .Divide_Both, 3, "Divide by 3", "x = 7")
}

@(test)
given_minus_3x_equals_12_when_listing_moves_then_divide_by_minus_3_is_offered_and_isolates_x :: proc(
	t: ^testing.T,
) {
	expect_only_move(t, "−3x = 12", .Divide_Both, -3, "Divide by −3", "x = −4")
}

@(test)
given_minus_x_equals_7_when_listing_moves_then_multiply_by_minus_1_is_offered_instead_of_divide :: proc(
	t: ^testing.T,
) {
	expect_only_move(t, "−x = 7", .Multiply_Both, -1, "Multiply by −1", "x = −7")

	_, has_divide := find_kind(valid_moves(parse_ok(t, "−x = 7")), .Divide_Both)
	testing.expect(t, !has_divide, "−x = 7 must not offer Divide by −1")
}

@(test)
given_minus_x_equals_7_when_describing_multiply_then_the_card_shows_the_rule_and_raw_preview :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, "−x = 7")
	m, ok := find_kind(valid_moves(eq), .Multiply_Both)
	testing.expect(t, ok, "Multiply by −1 should be offered")
	if !ok { return }
	view := describe_move(eq, m)

	expect_label(t, view.rule, "a = b  →  a × c = b × c")
	expect_label(t, view.preview, "−x × −1 = 7 × −1")
	expect_label(t, view.heading, "AFTER MULTIPLYING BY −1")
	expect_label(t, explain_move(eq, m), "Multiplied both sides by −1.")
}

// Fractions make every whole coefficient divisible.
@(test)
given_3x_equals_20_when_listing_moves_then_divide_by_3_gives_a_fraction :: proc(t: ^testing.T) {
	expect_only_move(t, "3x = 20", .Divide_Both, 3, "Divide by 3", "x = 20/3")
}

@(test)
given_2x_plus_4_equals_10_when_listing_moves_then_divide_waits_until_the_constant_is_moved :: proc(
	t: ^testing.T,
) {
	expect_only_move(t, "2x + 4 = 10", .Subtract_From_Both, 4, "Subtract 4", "2x = 6")
}

// ---- selection narrows divide / multiply to the coefficient term -------------------

@(test)
given_3x_equals_21_when_each_token_is_selected_then_only_the_coefficient_and_variable_offer_divide :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, "3x = 21") // tokens: 3 x = 21
	want := [4]bool{true, true, false, false}

	for offers, i in want {
		_, has_divide := find_kind(valid_moves(eq, i), .Divide_Both)
		testing.expectf(t, has_divide == offers, "token %d: divide offered = %v", i, has_divide)
	}
}

@(test)
given_minus_x_equals_7_when_each_token_is_selected_then_only_the_variable_offers_multiply :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, "−x = 7") // tokens: − x = 7
	want := [4]bool{false, true, false, false}

	for offers, i in want {
		_, has_multiply := find_kind(valid_moves(eq, i), .Multiply_Both)
		testing.expectf(
			t,
			has_multiply == offers,
			"token %d: multiply offered = %v",
			i,
			has_multiply,
		)
	}
}

@(test)
given_3x_equals_21_when_the_constant_term_is_selected_then_divide_is_not_listed :: proc(
	t: ^testing.T,
) {
	eq := parse_ok(t, "3x = 21")
	tokens := tokenize(eq)

	_, on_coefficient := find_kind(valid_moves(eq, tokens.items[0].term), .Divide_Both)
	_, on_constant := find_kind(valid_moves(eq, tokens.items[3].term), .Divide_Both)

	testing.expect(t, on_coefficient, "selecting 3x lists Divide by 3")
	testing.expect(t, !on_constant, "selecting 21 must not list Divide by 3")
}

// ============================================================================
// T9 (rational numbers): the final step on "ax = c" (D6)
// ============================================================================

@(test)
given_coefficient_equations_with_fractions_when_moves_are_listed_then_the_final_step_matches_d6 :: proc(
	t: ^testing.T,
) {
	Case :: struct {
		src:   string,
		count: int,
		kind:  Move_Kind,
		title: string,
	}
	cases := [?]Case {
		{"2x = 7", 1, .Divide_Both, "Divide by 2"},
		{"3x = 1/2", 1, .Divide_Both, "Divide by 3"},
		{"−x = 7/2", 1, .Multiply_Both, "Multiply by −1"},
		{"−1/2x = 15", 1, .Multiply_Both, "Multiply by −2"}, // fractions multiply by the reciprocal
		{"3/2x = 6", 1, .Multiply_Both, "Multiply by 2/3"},
		{"x = 7/2", 0, {}, ""},
	}
	for c in cases {
		eq := parse_ok(t, c.src)
		all := alg_all_moves(&eq)
		testing.expectf(t, all.count == c.count, "%q: got %d moves", c.src, all.count)
		if c.count == 0 || all.count == 0 { continue }
		testing.expectf(t, all.items[0].kind == c.kind, "%q: got %v", c.src, all.items[0].kind)
		title := title_of(eq, all.items[0])
		testing.expectf(t, label_str(&title) == c.title, "%q: title %q", c.src, label_str(&title))
	}
}
