package logic

import "core:testing"

// ============================================================================
// Feature: moves can never break a proof
//   Rule: on ANY formula, at ANY subformula, every offered move keeps the
//         formula's meaning (checked by truth table); a two-way move can be
//         undone by its inverse, and a simplifying move makes the formula
//         smaller; and the offer agrees exactly with what apply_move accepts.
//
// Each test stops at its first failure: one counterexample is what you debug,
// and thousands of repeats only flood the test runner.
// ============================================================================

@(private = "file")
MOVE_TRIALS :: 200

// The move that undoes a two-way move `m`, applied where m's result put the
// rewritten part.
// Commutation is its own inverse; every other law runs the other way.
@(private = "file")
inverse :: proc(m: Move, at: Formula_Id) -> Move {
	direction := m.direction
	if m.rule != .Commutation { direction = m.direction == .Forward ? .Backward : .Forward }
	return {rule = m.rule, direction = direction, at = at}
}

@(private = "file")
offers :: proc(list: Move_List, m: Move) -> bool {
	list := list
	for item in list.items[:list.count] {
		if item == m { return true }
	}
	return false
}

@(test)
given_random_formulas_when_every_offered_move_is_applied_then_meaning_is_kept_and_it_can_be_undone :: proc(
	t: ^testing.T,
) {
	r := Rng {
		state = 0xD1B54A32D192ED03,
	}
	applied, undone, simplified := 0, 0, 0
	buf: [512]u8
	for trial in 0 ..< MOVE_TRIALS {
		// Given: a random formula.
		f: Formula
		f.root = random_node(&r, &f, 4)
		text := format_formula(f, buf[:])
		for node in 0 ..< f.count {
			moves := valid_moves(f, Formula_Id(node))
			for m in moves.items[:moves.count] {
				// When: an offered move is applied.
				result := apply_move(f, m)
				if result.error == .Too_Many_Nodes { continue } 	// a legal refusal
				if !testing.expectf(
					t,
					result.error == .None,
					"trial %d: offered %v %v at node %d of %q is refused: %v",
					trial,
					m.rule,
					m.direction,
					node,
					text,
					result.error,
				) {
					return
				}
				applied += 1
				// Then: the result means the same as the start.
				if !testing.expectf(
					t,
					check_equivalence(result.formula, f).equivalent,
					"trial %d: %v %v at node %d of %q changes its meaning",
					trial,
					m.rule,
					m.direction,
					node,
					text,
				) {
					return
				}
				// And: a simplifying move makes the formula strictly smaller.
				// It has no inverse move (Undo restores it), so it stops here.
				if simplifies(m.rule) {
					if !testing.expectf(
						t,
						result.formula.count < f.count,
						"trial %d: simplifying %v at node %d of %q does not shrink it",
						trial,
						m.rule,
						node,
						text,
					) {
						return
					}
					simplified += 1
					continue
				}
				// And: a two-way move's inverse is offered where the rewrite
				// landed, and applying it gives back the starting formula exactly.
				back := inverse(m, result.at)
				if !testing.expectf(
					t,
					offers(valid_moves(result.formula, result.at), back),
					"trial %d: after %v %v on %q, the inverse is not offered",
					trial,
					m.rule,
					m.direction,
					text,
				) {
					return
				}
				restored := apply_move(result.formula, back)
				if !testing.expectf(
					t,
					restored.error == .None && same_formula(restored.formula, f),
					"trial %d: %v %v on %q is not undone by its inverse (%v)",
					trial,
					m.rule,
					m.direction,
					text,
					restored.error,
				) {
					return
				}
				undone += 1
			}
		}
	}
	// Control: the trials really exercised moves (thousands, not a handful).
	testing.expectf(t, applied > MOVE_TRIALS * 5, "only %d moves were applied", applied)
	testing.expect_value(t, undone + simplified, applied)
	testing.expectf(t, simplified > 0, "no simplifying move was ever applied")
}

@(test)
given_random_formulas_when_any_move_is_tried_then_the_offer_matches_what_applies :: proc(
	t: ^testing.T,
) {
	r := Rng {
		state = 0x2545F4914F6CDD1D,
	}
	tried, offered := 0, 0
	buf: [512]u8
	for trial in 0 ..< MOVE_TRIALS {
		f: Formula
		f.root = random_node(&r, &f, 4)
		text := format_formula(f, buf[:])
		for node in 0 ..< f.count {
			at := Formula_Id(node)
			moves := valid_moves(f, at)
			for rule in Rule {
				for direction in Direction {
					// When: any rule and direction is tried at any subformula.
					m := Move {
						rule      = rule,
						direction = direction,
						at        = at,
					}
					result := apply_move(f, m)
					tried += 1
					// Then: it applies exactly when it is offered.
					if offers(moves, m) {
						offered += 1
						if !testing.expectf(
							t,
							result.error != .Not_Applicable,
							"trial %d: %v %v at node %d of %q is offered but refused",
							trial,
							rule,
							direction,
							node,
							text,
						) {
							return
						}
					} else {
						if !testing.expectf(
							t,
							result.error == .Not_Applicable,
							"trial %d: %v %v at node %d of %q applies but is not offered",
							trial,
							rule,
							direction,
							node,
							text,
						) {
							return
						}
					}
				}
			}
		}
	}
	// Control: some tries were offered and some were not.
	testing.expect(t, offered > 0 && offered < tried, "both outcomes were exercised")
}
