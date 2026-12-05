package logic

import "core:testing"

// ============================================================================
// Feature: rewriting with a law
//   Rule: a move applies one law at one subformula, Forward (the law's left
//         side becomes its right side) or Backward. The rest of the formula
//         stays as it was.
// ============================================================================

@(test)
given_a_double_negation_when_it_is_removed_or_added_then_the_formula_follows_the_law :: proc(
	t: ^testing.T,
) {
	expect_rewrite(t, "¬¬p", "", .Double_Negation, .Forward, "p")
	expect_rewrite(t, "p", "", .Double_Negation, .Backward, "¬¬p")
	// Inside a larger formula, only the chosen part changes.
	expect_rewrite(t, "q ∧ ¬¬p", "r", .Double_Negation, .Forward, "q ∧ p")
	expect_rewrite(t, "p ∧ q", "", .Double_Negation, .Backward, "¬¬(p ∧ q)")
}

@(test)
given_a_negated_conjunction_or_disjunction_when_de_morgan_is_applied_then_the_negation_moves_inside :: proc(
	t: ^testing.T,
) {
	expect_rewrite(t, "¬(p ∧ q)", "", .De_Morgan, .Forward, "¬p ∨ ¬q")
	expect_rewrite(t, "¬(p ∨ q)", "", .De_Morgan, .Forward, "¬p ∧ ¬q")
	expect_rewrite(t, "¬p ∨ ¬q", "", .De_Morgan, .Backward, "¬(p ∧ q)")
	expect_rewrite(t, "¬p ∧ ¬q", "", .De_Morgan, .Backward, "¬(p ∨ q)")
	// Operands are whole subformulas, carried over intact.
	expect_rewrite(t, "¬((p → q) ∧ r)", "", .De_Morgan, .Forward, "¬(p → q) ∨ ¬r")
	// In context the printer adds the brackets the new shape needs.
	expect_rewrite(t, "r ∧ ¬(p ∨ q)", "r", .De_Morgan, .Forward, "r ∧ (¬p ∧ ¬q)")
}

@(test)
given_an_implication_when_rewritten_then_it_becomes_a_disjunction_or_its_contrapositive :: proc(
	t: ^testing.T,
) {
	expect_rewrite(t, "p → q", "", .Implication, .Forward, "¬p ∨ q")
	expect_rewrite(t, "¬p ∨ q", "", .Implication, .Backward, "p → q")
	expect_rewrite(t, "p → q", "", .Contraposition, .Forward, "¬q → ¬p")
	expect_rewrite(t, "¬q → ¬p", "", .Contraposition, .Backward, "p → q")
	// Contraposing a contrapositive negates again: undoing it is Backward.
	expect_rewrite(t, "¬q → ¬p", "", .Contraposition, .Forward, "¬¬p → ¬¬q")
}

@(test)
given_a_biconditional_when_rewritten_then_it_becomes_two_implications_and_back :: proc(
	t: ^testing.T,
) {
	expect_rewrite(t, "p ↔ q", "", .Biconditional, .Forward, "(p → q) ∧ (q → p)")
	expect_rewrite(t, "(p → q) ∧ (q → p)", "", .Biconditional, .Backward, "p ↔ q")
}

@(test)
given_a_symmetric_connective_when_commuted_then_its_operands_swap :: proc(t: ^testing.T) {
	expect_rewrite(t, "p ∧ q", "", .Commutation, .Forward, "q ∧ p")
	expect_rewrite(t, "p ∨ q", "", .Commutation, .Forward, "q ∨ p")
	expect_rewrite(t, "p ↔ q", "", .Commutation, .Forward, "q ↔ p")
	expect_rewrite(t, "(p → q) ∧ r", "", .Commutation, .Forward, "r ∧ (p → q)")
}

@(test)
given_a_chain_of_one_connective_when_associated_then_its_grouping_moves :: proc(t: ^testing.T) {
	expect_rewrite(t, "p ∧ q ∧ r", "", .Association, .Forward, "p ∧ (q ∧ r)")
	expect_rewrite(t, "p ∧ (q ∧ r)", "", .Association, .Backward, "p ∧ q ∧ r")
	expect_rewrite(t, "p ∨ q ∨ r", "", .Association, .Forward, "p ∨ (q ∨ r)")
	expect_rewrite(t, "p ∨ (q ∨ r)", "", .Association, .Backward, "p ∨ q ∨ r")
}

@(test)
given_a_connective_over_a_bracket_when_distributed_or_factored_then_the_shared_operand_moves :: proc(
	t: ^testing.T,
) {
	expect_rewrite(t, "p ∧ (q ∨ r)", "", .Distribution, .Forward, "p ∧ q ∨ p ∧ r")
	expect_rewrite(t, "p ∨ q ∧ r", "", .Distribution, .Forward, "(p ∨ q) ∧ (p ∨ r)")
	expect_rewrite(t, "p ∧ q ∨ p ∧ r", "", .Distribution, .Backward, "p ∧ (q ∨ r)")
	expect_rewrite(t, "(p ∨ q) ∧ (p ∨ r)", "", .Distribution, .Backward, "p ∨ q ∧ r")
	// The shared operand can be any subformula.
	expect_rewrite(t, "¬s ∧ (q ∨ r)", "", .Distribution, .Forward, "¬s ∧ q ∨ ¬s ∧ r")
}

// ============================================================================
// Feature: refusing a move
//   Rule: a law only applies where the subformula has its shape. A refused
//         move leaves the formula untouched.
// ============================================================================

@(test)
given_a_subformula_without_the_laws_shape_when_the_law_is_applied_then_the_move_is_refused :: proc(
	t: ^testing.T,
) {
	expect_refused(t, "¬p", "", .Double_Negation, .Forward) // one ¬, not two
	expect_refused(t, "p ∧ q", "", .De_Morgan, .Forward) // no ¬ outside
	expect_refused(t, "¬p ∨ q", "", .De_Morgan, .Backward) // q is not negated
	expect_refused(t, "p ∨ q", "", .Implication, .Backward) // p is not negated
	expect_refused(t, "p → ¬q", "", .Contraposition, .Backward) // p is not negated
	expect_refused(t, "p → q", "", .Commutation, .Forward) // → is not symmetric
	expect_refused(t, "p ∧ q", "", .Commutation, .Backward) // Commutation is Forward only
	expect_refused(t, "p ∧ (q ∨ r)", "", .Association, .Forward) // ∧ over ∨: not one connective
	expect_refused(t, "p ∧ q ∨ r ∧ s", "", .Distribution, .Backward) // nothing shared
	expect_refused(t, "q ∧ p ∨ r ∧ p", "", .Distribution, .Backward) // shared on the right
}

@(test)
given_two_implications_that_do_not_mirror_when_folded_into_a_biconditional_then_it_is_refused :: proc(
	t: ^testing.T,
) {
	expect_refused(t, "(p → q) ∧ (r → p)", "", .Biconditional, .Backward)
	expect_refused(t, "(p → q) ∧ (p → q)", "", .Biconditional, .Backward)
}

@(test)
given_a_position_that_is_not_a_node_when_a_move_is_applied_then_it_is_refused :: proc(
	t: ^testing.T,
) {
	f := parse_ok(t, "¬¬p")
	for at in ([]Formula_Id{NO_FORMULA, Formula_Id(f.count), Formula_Id(MAX_NODES)}) {
		result := apply_move(f, {rule = .Double_Negation, direction = .Backward, at = at})
		testing.expect_value(t, result.error, Move_Error.Not_Applicable)
	}
	empty := apply_move(Formula{}, {rule = .Double_Negation, direction = .Backward, at = 0})
	testing.expect_value(t, empty.error, Move_Error.Not_Applicable)
	// Control: the same move at a real node applies.
	at_root := apply_move(f, {rule = .Double_Negation, direction = .Forward, at = f.root})
	testing.expect_value(t, at_root.error, Move_Error.None)
}

@(private = "file")
negations :: proc(count: int, then: string, buf: []u8) -> string {
	n := 0
	for _ in 0 ..< count {
		n += copy(buf[n:], "¬")
	}
	n += copy(buf[n:], then)
	return string(buf[:n])
}

@(test)
given_a_move_whose_result_would_not_fit_when_applied_then_too_many_nodes_is_reported :: proc(
	t: ^testing.T,
) {
	buf: [MAX_NODES * 3 + 32]u8
	// Given: a 23-node left operand; distributing it copies it, 51 nodes > 48.
	src := negations(22, "p ∧ (q ∨ r)", buf[:])
	f := parse_ok(t, src)
	result := apply_move(f, {rule = .Distribution, direction = .Forward, at = f.root})
	testing.expect_value(t, result.error, Move_Error.Too_Many_Nodes)
	testing.expect(t, same_formula(result.formula, f), "the formula is left unchanged")

	// And: adding ¬¬ to a 47-node formula would need 49.
	g := parse_ok(t, negations(MAX_NODES - 2, "p", buf[:]))
	grown := apply_move(g, {rule = .Double_Negation, direction = .Backward, at = g.root})
	testing.expect_value(t, grown.error, Move_Error.Too_Many_Nodes)
	// Control: one fewer negation leaves room.
	h := parse_ok(t, negations(MAX_NODES - 3, "p", buf[:]))
	fits := apply_move(h, {rule = .Double_Negation, direction = .Backward, at = h.root})
	testing.expect_value(t, fits.error, Move_Error.None)
}

// ============================================================================
// Feature: offering moves
//   Rule: selecting a subformula offers exactly the laws whose shape matches
//         there, in Rule order, Forward before Backward.
// ============================================================================

@(private = "file")
expect_moves :: proc(t: ^testing.T, src, path: string, want: []struct {
		rule:      Rule,
		direction: Direction,
	}, loc := #caller_location) {
	f := parse_ok(t, src, loc)
	at := node_at(t, f, path, loc)
	got := valid_moves(f, at)
	testing.expectf(
		t,
		got.count == len(want),
		"%q at %q: %d moves, want %d",
		src,
		path,
		got.count,
		len(want),
		loc = loc,
	)
	for w, i in want {
		if i >= got.count { break }
		m := got.items[i]
		testing.expectf(
			t,
			m.rule == w.rule && m.direction == w.direction && m.at == at,
			"%q at %q, move %d: got %v %v, want %v %v",
			src,
			path,
			i,
			m.rule,
			m.direction,
			w.rule,
			w.direction,
			loc = loc,
		)
	}
}

@(test)
given_a_selected_subformula_when_moves_are_offered_then_exactly_the_matching_laws_appear :: proc(
	t: ^testing.T,
) {
	expect_moves(t, "¬(p ∧ q)", "", {{.Double_Negation, .Backward}, {.De_Morgan, .Forward}})
	expect_moves(t, "¬¬p", "", {{.Double_Negation, .Forward}, {.Double_Negation, .Backward}})
	expect_moves(
		t,
		"p → q",
		"",
		{{.Double_Negation, .Backward}, {.Implication, .Forward}, {.Contraposition, .Forward}},
	)
	expect_moves(
		t,
		"¬p ∨ ¬q",
		"",
		{
			{.Double_Negation, .Backward},
			{.De_Morgan, .Backward},
			{.Implication, .Backward},
			{.Commutation, .Forward},
		},
	)
	// A letter can only gain ¬¬.
	expect_moves(t, "p ∧ q", "l", {{.Double_Negation, .Backward}})
}

@(test)
given_a_position_that_is_not_a_node_when_moves_are_offered_then_there_are_none :: proc(
	t: ^testing.T,
) {
	f := parse_ok(t, "p ∧ q")
	testing.expect_value(t, valid_moves(f, NO_FORMULA).count, 0)
	testing.expect_value(t, valid_moves(f, Formula_Id(f.count)).count, 0)
	testing.expect_value(t, valid_moves(Formula{}, 0).count, 0)
	// Control: the root has moves.
	testing.expect(t, valid_moves(f, f.root).count > 0)
}

// ============================================================================
// Feature: describing a move
//   Rule: the move card names the rule and shows the case of its law that
//         applies, always written left ≡ right whichever way it is used.
// ============================================================================

@(private = "file")
expect_view :: proc(
	t: ^testing.T,
	src: string,
	rule: Rule,
	direction: Direction,
	name, law: string,
	loc := #caller_location,
) {
	f := parse_ok(t, src, loc)
	view := describe_move(f, {rule = rule, direction = direction, at = f.root})
	testing.expect_value(t, view.name, name, loc = loc)
	testing.expect_value(t, view.law, law, loc = loc)
}

@(test)
given_an_applicable_move_when_described_then_the_card_shows_its_rule_and_law :: proc(
	t: ^testing.T,
) {
	expect_view(t, "¬¬p", .Double_Negation, .Forward, "Double negation", "¬¬a ≡ a")
	expect_view(t, "p", .Double_Negation, .Backward, "Double negation", "¬¬a ≡ a")
	expect_view(
		t,
		"¬(p ∨ q)",
		.De_Morgan,
		.Forward,
		"De Morgan's law",
		"¬(a ∨ b) ≡ ¬a ∧ ¬b",
	)
	expect_view(
		t,
		"¬p ∨ ¬q",
		.De_Morgan,
		.Backward,
		"De Morgan's law",
		"¬(a ∧ b) ≡ ¬a ∨ ¬b",
	)
	expect_view(t, "p → q", .Implication, .Forward, "Implication", "a → b ≡ ¬a ∨ b")
	expect_view(
		t,
		"p → q",
		.Contraposition,
		.Forward,
		"Contraposition",
		"a → b ≡ ¬b → ¬a",
	)
	expect_view(
		t,
		"p ↔ q",
		.Biconditional,
		.Forward,
		"Biconditional",
		"a ↔ b ≡ (a → b) ∧ (b → a)",
	)
	expect_view(t, "p ↔ q", .Commutation, .Forward, "Commutation", "a ↔ b ≡ b ↔ a")
	expect_view(
		t,
		"p ∨ (q ∨ r)",
		.Association,
		.Backward,
		"Association",
		"(a ∨ b) ∨ c ≡ a ∨ (b ∨ c)",
	)
	expect_view(
		t,
		"p ∨ q ∧ r",
		.Distribution,
		.Forward,
		"Distribution",
		"a ∨ b ∧ c ≡ (a ∨ b) ∧ (a ∨ c)",
	)
}

@(test)
given_a_move_that_does_not_apply_when_described_then_the_card_is_empty :: proc(t: ^testing.T) {
	f := parse_ok(t, "p ∧ q")
	testing.expect_value(
		t,
		describe_move(f, {rule = .De_Morgan, direction = .Forward, at = f.root}),
		Move_View{},
	)
	// Control: one that applies is described.
	testing.expect(
		t,
		describe_move(f, {rule = .Commutation, direction = .Forward, at = f.root}) != Move_View{},
	)
}
