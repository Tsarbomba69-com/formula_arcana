package logic

import "core:testing"

// ============================================================================
// Feature: simplifying with ⊤ and ⊥
//   Rule: the simplifying laws run Forward only and always shrink the
//         formula. The constant, repeated or negated part sits on the right.
// ============================================================================

@(test)
given_a_neutral_constant_when_identity_is_applied_then_it_disappears :: proc(t: ^testing.T) {
	expect_rewrite(t, "p ∧ ⊤", "", .Identity, .Forward, "p")
	expect_rewrite(t, "p ∨ ⊥", "", .Identity, .Forward, "p")
	// Inside a larger formula, only the chosen part changes.
	expect_rewrite(t, "q → p ∧ ⊤", "r", .Identity, .Forward, "q → p")
}

@(test)
given_a_dominating_constant_when_domination_is_applied_then_only_the_constant_remains :: proc(
	t: ^testing.T,
) {
	expect_rewrite(t, "p ∧ ⊥", "", .Domination, .Forward, "⊥")
	expect_rewrite(t, "p ∨ ⊤", "", .Domination, .Forward, "⊤")
	// Whatever the other operand is, it goes.
	expect_rewrite(t, "(p → q) ∨ ⊤", "", .Domination, .Forward, "⊤")
}

@(test)
given_a_formula_with_its_own_negation_when_complement_is_applied_then_it_becomes_a_constant :: proc(
	t: ^testing.T,
) {
	expect_rewrite(t, "p ∨ ¬p", "", .Complement, .Forward, "⊤") // excluded middle
	expect_rewrite(t, "p ∧ ¬p", "", .Complement, .Forward, "⊥") // contradiction
	expect_rewrite(t, "(p ∧ q) ∨ ¬(p ∧ q)", "", .Complement, .Forward, "⊤")
}

@(test)
given_a_repeated_operand_when_idempotence_is_applied_then_one_copy_remains :: proc(t: ^testing.T) {
	expect_rewrite(t, "p ∧ p", "", .Idempotence, .Forward, "p")
	expect_rewrite(t, "p ∨ p", "", .Idempotence, .Forward, "p")
	expect_rewrite(t, "¬q ∨ ¬q", "", .Idempotence, .Forward, "¬q")
}

@(test)
given_an_operand_that_absorbs_the_other_when_absorption_is_applied_then_only_it_remains :: proc(
	t: ^testing.T,
) {
	expect_rewrite(t, "p ∧ (p ∨ q)", "", .Absorption, .Forward, "p")
	expect_rewrite(t, "p ∨ p ∧ q", "", .Absorption, .Forward, "p")
	expect_rewrite(t, "¬r ∨ ¬r ∧ (p → q)", "", .Absorption, .Forward, "¬r")
}

@(test)
given_a_negated_constant_when_constant_negation_is_applied_then_it_flips :: proc(t: ^testing.T) {
	expect_rewrite(t, "¬⊤", "", .Constant_Negation, .Forward, "⊥")
	expect_rewrite(t, "¬⊥", "", .Constant_Negation, .Forward, "⊤")
	expect_rewrite(t, "p ∨ ¬⊥", "r", .Constant_Negation, .Forward, "p ∨ ⊤")
}

// ============================================================================
// Feature: where a simplifying law does not apply
//   Rule: each law matches one shape, part on the right; a law that would
//         need a different shape (or the Backward direction) is refused.
// ============================================================================

@(test)
given_the_part_on_the_left_when_a_simplifying_law_is_applied_then_it_is_refused :: proc(
	t: ^testing.T,
) {
	// Commute it to the right first.
	expect_refused(t, "⊤ ∧ p", "", .Identity, .Forward)
	expect_refused(t, "⊤ ∨ p", "", .Domination, .Forward)
	expect_refused(t, "¬p ∨ p", "", .Complement, .Forward)
	expect_refused(t, "p ∧ (q ∨ p)", "", .Absorption, .Forward)
	expect_refused(t, "p ∧ q ∨ p", "", .Absorption, .Forward)
	// Control: commuted, each one applies.
	expect_rewrite(t, "p ∧ ⊤", "", .Identity, .Forward, "p")
	expect_rewrite(t, "p ∨ ⊤", "", .Domination, .Forward, "⊤")
	expect_rewrite(t, "p ∨ ¬p", "", .Complement, .Forward, "⊤")
	expect_rewrite(t, "p ∧ (p ∨ q)", "", .Absorption, .Forward, "p")
	expect_rewrite(t, "p ∨ p ∧ q", "", .Absorption, .Forward, "p")
}

@(test)
given_a_lookalike_shape_when_a_simplifying_law_is_applied_then_it_is_refused :: proc(
	t: ^testing.T,
) {
	expect_refused(t, "p ∧ ⊥", "", .Identity, .Forward) // that's domination
	expect_refused(t, "p ∨ ⊤", "", .Identity, .Forward)
	expect_refused(t, "p ∧ ⊤", "", .Domination, .Forward) // that's identity
	expect_refused(t, "p → ⊤", "", .Domination, .Forward) // only ∧ and ∨
	expect_refused(t, "p ∨ ¬q", "", .Complement, .Forward) // different letters
	expect_refused(t, "p ↔ ¬p", "", .Complement, .Forward)
	expect_refused(t, "p ∧ q", "", .Idempotence, .Forward)
	expect_refused(t, "p → p", "", .Idempotence, .Forward)
	expect_refused(t, "p ∧ (q ∨ r)", "", .Absorption, .Forward) // nothing shared
	expect_refused(t, "p ∧ (p ∧ q)", "", .Absorption, .Forward) // same connective twice
	expect_refused(t, "¬p", "", .Constant_Negation, .Forward)
	expect_refused(t, "¬¬⊤", "", .Constant_Negation, .Forward) // one ¬ at a time
	// Control: the law each lookalike belongs to does apply.
	expect_rewrite(t, "p ∧ ⊥", "", .Domination, .Forward, "⊥")
	expect_rewrite(t, "p ∧ ⊤", "", .Identity, .Forward, "p")
	expect_rewrite(t, "¬¬⊤", "o", .Constant_Negation, .Forward, "¬⊥")
}

@(test)
given_any_subformula_when_a_simplifying_law_is_applied_backward_then_it_is_refused :: proc(
	t: ^testing.T,
) {
	// Including the very results the law produces.
	for src in ([]string{"p", "⊤", "⊥", "¬q", "p ∧ ⊤", "p ∨ ¬p"}) {
		for rule in ([]Rule{.Identity, .Domination, .Complement, .Idempotence, .Absorption, .Constant_Negation}) {
			expect_refused(t, src, "", rule, .Backward)
		}
	}
	// Control: Forward, the same law applies to the same formula.
	expect_rewrite(t, "p ∧ ⊤", "", .Identity, .Forward, "p")
	expect_rewrite(t, "p ∨ ¬p", "", .Complement, .Forward, "⊤")
}

// ============================================================================
// Feature: offering simplifying moves
// ============================================================================

@(private = "file")
expect_offered :: proc(t: ^testing.T, src: string, want: []Rule, loc := #caller_location) {
	f := parse_ok(t, src, loc)
	got := valid_moves(f, f.root)
	listed: [dynamic]Rule
	listed.allocator = context.temp_allocator
	for m in got.items[:got.count] {
		append(&listed, m.rule)
	}
	testing.expectf(
		t,
		len(listed) == len(want),
		"%q offers %v, want %v",
		src,
		listed[:],
		want,
		loc = loc,
	)
	for w, i in want {
		if i >= len(listed) { break }
		testing.expectf(
			t,
			listed[i] == w,
			"%q offers %v, want %v",
			src,
			listed[:],
			want,
			loc = loc,
		)
	}
}

@(test)
given_a_simplifiable_subformula_when_moves_are_offered_then_the_simplifying_law_is_among_them :: proc(
	t: ^testing.T,
) {
	// In Rule order; the simplifying laws come last, each Forward only.
	expect_offered(t, "p ∨ ¬p", {.Double_Negation, .Commutation, .Complement})
	expect_offered(t, "¬⊤", {.Double_Negation, .Constant_Negation})
	expect_offered(
		t,
		"p ∧ (p ∨ q)",
		{.Double_Negation, .Commutation, .Distribution, .Absorption},
	)
	expect_offered(t, "p ∧ p", {.Double_Negation, .Commutation, .Idempotence})
}

// ============================================================================
// Feature: describing simplifying moves, and telling them apart
// ============================================================================

@(private = "file")
expect_card :: proc(
	t: ^testing.T,
	src: string,
	rule: Rule,
	name, law: string,
	loc := #caller_location,
) {
	f := parse_ok(t, src, loc)
	view := describe_move(f, {rule = rule, direction = .Forward, at = f.root})
	testing.expect_value(t, view.name, name, loc = loc)
	testing.expect_value(t, view.law, law, loc = loc)
}

@(test)
given_a_simplifying_move_when_described_then_the_card_shows_the_case_that_applies :: proc(
	t: ^testing.T,
) {
	expect_card(t, "p ∧ ⊤", .Identity, "Identity", "a ∧ ⊤ ≡ a")
	expect_card(t, "p ∨ ⊥", .Identity, "Identity", "a ∨ ⊥ ≡ a")
	expect_card(t, "p ∧ ⊥", .Domination, "Domination", "a ∧ ⊥ ≡ ⊥")
	expect_card(t, "p ∨ ⊤", .Domination, "Domination", "a ∨ ⊤ ≡ ⊤")
	expect_card(t, "p ∧ ¬p", .Complement, "Complement", "a ∧ ¬a ≡ ⊥")
	expect_card(t, "p ∨ ¬p", .Complement, "Complement", "a ∨ ¬a ≡ ⊤")
	expect_card(t, "p ∧ p", .Idempotence, "Idempotence", "a ∧ a ≡ a")
	expect_card(t, "p ∨ p", .Idempotence, "Idempotence", "a ∨ a ≡ a")
	expect_card(t, "p ∧ (p ∨ q)", .Absorption, "Absorption", "a ∧ (a ∨ b) ≡ a")
	expect_card(t, "p ∨ p ∧ q", .Absorption, "Absorption", "a ∨ a ∧ b ≡ a")
	expect_card(t, "¬⊤", .Constant_Negation, "Constant negation", "¬⊤ ≡ ⊥")
	expect_card(t, "¬⊥", .Constant_Negation, "Constant negation", "¬⊥ ≡ ⊤")
}

@(test)
given_each_rule_when_asked_whether_it_simplifies_then_only_the_one_way_laws_do :: proc(
	t: ^testing.T,
) {
	two_way := []Rule {
		.Double_Negation,
		.De_Morgan,
		.Implication,
		.Contraposition,
		.Biconditional,
		.Commutation,
		.Association,
		.Distribution,
	}
	one_way := []Rule {
		.Identity,
		.Domination,
		.Complement,
		.Idempotence,
		.Absorption,
		.Constant_Negation,
	}
	for rule in two_way {
		testing.expectf(t, !simplifies(rule), "%v runs both ways", rule)
	}
	for rule in one_way {
		testing.expectf(t, simplifies(rule), "%v simplifies", rule)
	}
	testing.expect_value(t, len(two_way) + len(one_way), len(Rule))
}
