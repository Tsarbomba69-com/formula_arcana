package logic

import "core:testing"

// ============================================================================
// Feature: what a formula means
//   Rule: each connective has its classical truth table. Tables are written
//         over the letters given, false before true, last letter fastest:
//         over "pq" the rows are (F,F) (F,T) (T,F) (T,T).
// ============================================================================

@(test)
given_each_connective_when_evaluated_then_it_follows_its_truth_table :: proc(t: ^testing.T) {
	expect_truth_table(t, "p", "p", "01")
	expect_truth_table(t, "¬p", "p", "10")
	expect_truth_table(t, "p ∧ q", "pq", "0001")
	expect_truth_table(t, "p ∨ q", "pq", "0111")
	expect_truth_table(t, "p → q", "pq", "1101") // false only when p is true and q false
	expect_truth_table(t, "p ↔ q", "pq", "1001")
}

@(test)
given_the_constants_when_evaluated_then_they_ignore_the_assignment :: proc(t: ^testing.T) {
	expect_truth_table(t, "⊤", "p", "11")
	expect_truth_table(t, "⊥", "p", "00")
}

@(test)
given_a_nested_formula_when_evaluated_then_it_follows_its_grouping :: proc(t: ^testing.T) {
	// The same letters and connectives, grouped two ways, mean different things.
	expect_truth_table(t, "p → q → r", "pqr", "11111101") // p → (q → r)
	expect_truth_table(t, "(p → q) → r", "pqr", "01011101")
	expect_truth_table(t, "¬(p ∧ q)", "pq", "1110")
}

@(test)
given_a_letter_the_formula_does_not_mention_when_evaluated_then_it_has_no_effect :: proc(
	t: ^testing.T,
) {
	expect_truth_table(t, "p", "pq", "0011")
}

@(test)
given_an_empty_formula_when_evaluated_then_it_is_false :: proc(t: ^testing.T) {
	testing.expect(t, !evaluate(Formula{}, {'p'}))
	// Control: a real formula true on the same assignment.
	testing.expect(t, evaluate(parse_ok(t, "p"), {'p'}))
}

// ============================================================================
// Feature: the letters in a formula
// ============================================================================

@(test)
given_a_formula_when_its_variables_are_listed_then_each_letter_appears_once :: proc(
	t: ^testing.T,
) {
	testing.expect_value(t, variables(parse_ok(t, "p ∧ (q → ¬p)")), Var_Set{'p', 'q'})
	testing.expect_value(t, variables(parse_ok(t, "⊤ ∨ ⊥")), Var_Set{})
	testing.expect_value(t, variables(Formula{}), Var_Set{})
}

// ============================================================================
// Feature: equivalence
//   Rule: two formulas are equivalent when they agree on every assignment of
//         ALL the letters either one mentions. When they differ, the first
//         row where they do is reported as the counterexample.
// ============================================================================

@(private = "file")
equivalence :: proc(t: ^testing.T, a, b: string, loc := #caller_location) -> Equivalence_Check {
	return check_equivalence(parse_ok(t, a, loc), parse_ok(t, b, loc))
}

@(test)
given_the_classical_identities_when_compared_then_both_sides_are_equivalent :: proc(
	t: ^testing.T,
) {
	identities := [][2]string {
		{"¬(p ∧ q)", "¬p ∨ ¬q"}, // De Morgan
		{"¬(p ∨ q)", "¬p ∧ ¬q"}, // De Morgan
		{"p → q", "¬p ∨ q"}, // implication
		{"p → q", "¬q → ¬p"}, // contraposition
		{"p ↔ q", "(p → q) ∧ (q → p)"}, // biconditional
		{"¬¬p", "p"}, // double negation
		{"p ∧ (q ∨ r)", "p ∧ q ∨ p ∧ r"}, // distribution
		{"p ∧ q", "q ∧ p"}, // commutation
		{"p ∧ (q ∧ r)", "p ∧ q ∧ r"}, // association
	}
	for pair in identities {
		check := equivalence(t, pair[0], pair[1])
		testing.expectf(t, check.equivalent, "%s ≡ %s", pair[0], pair[1])
	}
}

@(test)
given_formulas_that_differ_on_some_row_when_compared_then_the_first_such_row_is_reported :: proc(
	t: ^testing.T,
) {
	// Given: the classic mistake, "converse of an implication".
	check := equivalence(t, "p → q", "q → p")
	// Then: not equivalent; rows (F,F) agree, (F,T) is the first that differs.
	testing.expect(t, !check.equivalent)
	testing.expect_value(t, check.counterexample, Var_Set{'q'})

	// And: a De Morgan slip ("¬(p ∧ q)" is not "¬p ∧ ¬q") fails at (F,T) too.
	check = equivalence(t, "¬(p ∧ q)", "¬p ∧ ¬q")
	testing.expect(t, !check.equivalent)
	testing.expect_value(t, check.counterexample, Var_Set{'q'})
}

@(test)
given_formulas_over_different_letters_when_compared_then_every_letter_counts :: proc(
	t: ^testing.T,
) {
	// A tautology is equivalent to ⊤ even though ⊤ mentions no letter.
	testing.expect(t, equivalence(t, "p ∨ ¬p", "⊤").equivalent)
	testing.expect(t, equivalence(t, "p ∧ ¬p", "⊥").equivalent)
	// Absorption: q drops out entirely.
	testing.expect(t, equivalence(t, "p ∨ p ∧ q", "p").equivalent)
	// But p is not ⊤: they differ when p is false.
	check := equivalence(t, "p", "⊤")
	testing.expect(t, !check.equivalent)
	testing.expect_value(t, check.counterexample, Var_Set{})
}

@(test)
given_an_empty_formula_when_compared_then_it_is_equivalent_to_nothing :: proc(t: ^testing.T) {
	testing.expect(t, !check_equivalence(Formula{}, Formula{}).equivalent)
	testing.expect(t, !check_equivalence(Formula{}, parse_ok(t, "⊤")).equivalent)
	// Control: ⊤ is equivalent to itself.
	testing.expect(t, check_equivalence(parse_ok(t, "⊤"), parse_ok(t, "⊤")).equivalent)
}
