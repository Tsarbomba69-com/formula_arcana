package logic

import "core:testing"

// ============================================================================
// Feature: reading and writing formulas
//   Rule: the player always sees one canonical spelling. Unicode connectives,
//         one space around each binary connective, none after ¬, and only the
//         brackets the grouping needs.
// ============================================================================

@(test)
given_a_canonical_formula_when_parsed_and_printed_then_it_reads_the_same :: proc(t: ^testing.T) {
	for src in ([]string{"p", "¬p", "¬¬p", "p ∧ q", "¬p ∨ ¬q", "¬(p ∧ q)", "p → q", "p ↔ q", "⊤", "⊥"}) {
		expect_canonical(t, src, src)
	}
}

@(test)
given_ascii_connectives_when_parsed_then_they_print_as_unicode :: proc(t: ^testing.T) {
	// Given: the ASCII spellings a keyboard can type.
	// Then: each prints with its Unicode connective.
	expect_canonical(t, "~p", "¬p")
	expect_canonical(t, "!p", "¬p")
	expect_canonical(t, "p & q", "p ∧ q")
	expect_canonical(t, "p | q", "p ∨ q")
	expect_canonical(t, "p -> q", "p → q")
	expect_canonical(t, "p <-> q", "p ↔ q")
	expect_canonical(t, "T & F", "⊤ ∧ ⊥")
}

@(test)
given_irregular_spacing_when_parsed_then_it_prints_canonically :: proc(t: ^testing.T) {
	expect_canonical(t, "  p∧q ", "p ∧ q")
	expect_canonical(t, "¬ p", "¬p")
	expect_canonical(t, "(p)", "p")
	expect_canonical(t, "((p ∨ q))", "p ∨ q")
}

// ============================================================================
// Feature: binding and grouping
//   Rule: ¬ binds tightest, then ∧, ∨, →, ↔. ∧ and ∨ group to the left,
//         → to the right, and ↔ does not chain.
// ============================================================================

@(test)
given_mixed_connectives_without_brackets_when_parsed_then_they_bind_tightest_first :: proc(
	t: ^testing.T,
) {
	// Then: the tree is what the binding order says, shown by its root.
	f := parse_ok(t, "¬p ∧ q ∨ r → s ↔ p")
	root, ok := f.nodes[f.root].(Bin)
	testing.expect(t, ok && root.op == .Iff, "↔ binds loosest, so it is the root")
	if !ok { return }
	left, l_ok := f.nodes[root.left].(Bin)
	testing.expect(t, l_ok && left.op == .Implies, "then →")
	if !l_ok { return }
	or_node, o_ok := f.nodes[left.left].(Bin)
	testing.expect(t, o_ok && or_node.op == .Or, "then ∨")
	if !o_ok { return }
	and_node, a_ok := f.nodes[or_node.left].(Bin)
	testing.expect(t, a_ok && and_node.op == .And, "then ∧")
	if !a_ok { return }
	_, negated := f.nodes[and_node.left].(Not)
	testing.expect(t, negated, "¬ applies to p alone")
	// And: it prints back without brackets, because none are needed.
	expect_canonical(t, "¬p ∧ q ∨ r → s ↔ p", "¬p ∧ q ∨ r → s ↔ p")
}

@(test)
given_brackets_that_follow_the_reading_order_when_printed_then_they_are_dropped :: proc(
	t: ^testing.T,
) {
	expect_canonical(t, "(p ∧ q) ∧ r", "p ∧ q ∧ r")
	expect_canonical(t, "(p ∨ q) ∨ r", "p ∨ q ∨ r")
	expect_canonical(t, "p → (q → r)", "p → q → r")
	expect_canonical(t, "(p ∧ q) ∨ r", "p ∧ q ∨ r")
	expect_canonical(t, "(¬p) ∧ q", "¬p ∧ q")
}

@(test)
given_brackets_that_change_the_grouping_when_printed_then_they_are_kept :: proc(t: ^testing.T) {
	// So a regrouping move is visible to the player.
	expect_canonical(t, "p ∧ (q ∧ r)", "p ∧ (q ∧ r)")
	expect_canonical(t, "p ∨ (q ∨ r)", "p ∨ (q ∨ r)")
	expect_canonical(t, "(p → q) → r", "(p → q) → r")
	expect_canonical(t, "p ∧ (q ∨ r)", "p ∧ (q ∨ r)")
	expect_canonical(t, "¬(p ∨ q)", "¬(p ∨ q)")
	expect_canonical(t, "(p ↔ q) ↔ r", "(p ↔ q) ↔ r")
	expect_canonical(t, "p ↔ (q ↔ r)", "p ↔ (q ↔ r)")
}

@(test)
given_an_implication_chain_when_parsed_then_it_groups_to_the_right :: proc(t: ^testing.T) {
	f := parse_ok(t, "p → q → r")
	root, ok := f.nodes[f.root].(Bin)
	testing.expect(t, ok && root.op == .Implies)
	if !ok { return }
	_, left_is_var := f.nodes[root.left].(Var)
	testing.expect(t, left_is_var, "p → (q → r): the left operand is p alone")
}

@(test)
given_a_conjunction_chain_when_parsed_then_it_groups_to_the_left :: proc(t: ^testing.T) {
	f := parse_ok(t, "p ∧ q ∧ r")
	root, ok := f.nodes[f.root].(Bin)
	testing.expect(t, ok && root.op == .And)
	if !ok { return }
	_, right_is_var := f.nodes[root.right].(Var)
	testing.expect(t, right_is_var, "(p ∧ q) ∧ r: the right operand is r alone")
}

// ============================================================================
// Feature: rejecting malformed formulas
//   Rule: a formula that can't be read is refused with a reason, never
//         half-built.
// ============================================================================

@(test)
given_malformed_text_when_parsed_then_the_reason_is_reported :: proc(t: ^testing.T) {
	expect_parse_error(t, "", .Empty)
	expect_parse_error(t, "   ", .Empty)
	expect_parse_error(t, "(p ∧ q", .Unbalanced_Parens)
	expect_parse_error(t, "p ∧ q)", .Unbalanced_Parens)
	expect_parse_error(t, "p # q", .Unexpected_Character)
	expect_parse_error(t, "P ∧ q", .Unexpected_Character)
	expect_parse_error(t, "p - q", .Unexpected_Character) // "-" without ">"
	expect_parse_error(t, "p ∧", .Expected_Formula)
	expect_parse_error(t, "∨ q", .Expected_Formula)
	expect_parse_error(t, "()", .Expected_Formula)
	expect_parse_error(t, "¬", .Expected_Formula)
	expect_parse_error(t, "p q", .Unexpected_Character) // two operands, no connective
}

@(test)
given_a_biconditional_chain_without_brackets_when_parsed_then_it_is_refused :: proc(
	t: ^testing.T,
) {
	expect_parse_error(t, "p ↔ q ↔ r", .Chained_Biconditional)
	expect_parse_error(t, "p <-> q <-> r", .Chained_Biconditional)
}

@(test)
given_too_many_letters_when_parsed_then_too_many_variables_is_reported :: proc(t: ^testing.T) {
	// Given: MAX_VARIABLES + 1 distinct letters.
	expect_parse_error(t, "a ∧ b ∧ c ∧ d ∧ e ∧ f ∧ g", .Too_Many_Variables)
	// And: repeating a letter does not count it twice.
	parse_ok(t, "a ∧ b ∧ c ∧ d ∧ e ∧ f ∧ a")
}

@(test)
given_a_formula_larger_than_the_arena_when_parsed_then_too_many_nodes_is_reported :: proc(
	t: ^testing.T,
) {
	// Given: MAX_NODES negations of p need MAX_NODES + 1 nodes.
	buf: [MAX_NODES * 3 + 1]u8 // "¬" is 3 bytes of UTF-8
	n := 0
	for _ in 0 ..< MAX_NODES {
		n += copy(buf[n:], "¬")
	}
	buf[n] = 'p'
	expect_parse_error(t, string(buf[:n + 1]), .Too_Many_Nodes)
}

// ============================================================================
// Feature: printing edge cases
// ============================================================================

@(test)
given_an_empty_formula_when_printed_then_the_text_is_empty :: proc(t: ^testing.T) {
	buf: [16]u8
	testing.expect_value(t, format_formula(Formula{}, buf[:]), "")
	// Control: the same buffer prints a real formula.
	testing.expect_value(t, format_formula(parse_ok(t, "p"), buf[:]), "p")
}

@(test)
given_a_buffer_too_small_when_printed_then_the_text_is_empty :: proc(t: ^testing.T) {
	// Never a cut-off formula, which would read as a different one.
	buf: [4]u8
	testing.expect_value(t, format_formula(parse_ok(t, "p ∧ q"), buf[:]), "")
	// Control: "p ∧ q" is 7 bytes ("∧" is 3), and 7 is enough.
	exact: [7]u8
	testing.expect_value(t, format_formula(parse_ok(t, "p ∧ q"), exact[:]), "p ∧ q")
}
