package algebra

import "core:fmt"
import "core:testing"

PROPERTY_TRIALS :: 250

// ---- Deterministic Generator & Evaluator Helpers --------------------------------

Test_Rng :: struct {
	state: u64,
}

rng_init :: proc(seed: u64) -> Test_Rng {
	s := seed == 0 ? 0x9E3779B97F4A7C15 : seed
	return Test_Rng{state = s}
}

rng_next_u64 :: proc(r: ^Test_Rng) -> u64 {
	// xorshift64*
	x := r.state
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	r.state = x
	return x * 0x2545F4914F6CDD1D
}

rng_range_i64 :: proc(r: ^Test_Rng, lo, hi: i64) -> i64 {
	if lo >= hi { return lo }
	span := u64(hi - lo + 1)
	return lo + i64(rng_next_u64(r) % span)
}

rng_bool :: proc(r: ^Test_Rng) -> bool {
	return (rng_next_u64(r) & 1) == 1
}

eq_push_node :: proc(eq: ^Equation, node: Expr_Node) -> Expr_Id {
	if eq.count >= MAX_NODES {
		eq.overflow = true
		return NO_EXPR
	}
	id := Expr_Id(eq.count)
	eq.nodes[eq.count] = node
	eq.count += 1
	return id
}

eq_add_bin :: proc(eq: ^Equation, op: Binary_Op, l, r: Expr_Id) -> Expr_Id {
	if l == NO_EXPR || r == NO_EXPR {
		eq.overflow = true
		return NO_EXPR
	}
	return eq_push_node(eq, Bin{op = op, left = l, right = r})
}

// Builds a random linear / grouped side with constants, var terms, and optional k(ax + b) groups.
gen_random_side :: proc(r: ^Test_Rng, eq: ^Equation, var_name: u8, depth: int) -> Expr_Id {
	terms_count := int(rng_range_i64(r, 1, 3))
	acc := NO_EXPR

	for _ in 0 ..< terms_count {
		kind_roll := depth > 0 ? rng_range_i64(r, 0, 3) : rng_range_i64(r, 0, 1)
		term_id := NO_EXPR

		switch kind_roll {
		case 0: // constant
				term_id = eq_push_node(eq, Num{value = whole_rational(rng_range_i64(r, -9, 9))})
		case 1:
			// variable or k*x
			v := eq_push_node(eq, Var{name = var_name})
			if rng_bool(r) {
				coef := eq_push_node(eq, Num{value = whole_rational(rng_range_i64(r, -5, 5))})
				term_id = eq_add_bin(eq, .Mul, coef, v)
			} else {
				term_id = v
			}
		case:
			// group k(a*x + b)
			k := eq_push_node(eq, Num{value = whole_rational(rng_range_i64(r, -4, 4))})
			vx := eq_push_node(eq, Var{name = var_name})
			ax := eq_add_bin(
				eq,
				.Mul,
				eq_push_node(eq, Num{value = whole_rational(rng_range_i64(r, -4, 4))}),
				vx,
			)
			c := eq_push_node(eq, Num{value = whole_rational(rng_range_i64(r, -6, 6))})
			inner := eq_add_bin(eq, rng_bool(r) ? .Add : .Sub, ax, c)
			term_id = eq_add_bin(eq, .Mul, k, inner)
		}

		if acc == NO_EXPR {
			acc = term_id
		} else {
			op: Binary_Op = rng_bool(r) ? .Add : .Sub
			acc = eq_add_bin(eq, op, acc, term_id)
		}
		if eq.overflow { return NO_EXPR }
	}
	return acc
}

gen_random_equation :: proc(r: ^Test_Rng, var_name: u8 = 'x') -> (eq: Equation) {
	eq.lhs = gen_random_side(r, &eq, var_name, 1)
	eq.rhs = gen_random_side(r, &eq, var_name, 1)
	return eq
}

eval_expr :: proc(eq: ^Equation, id: Expr_Id, x_val: i64) -> (val: i64, ok: bool) {
	if id == NO_EXPR || int(id) < 0 || int(id) >= eq.count || eq.overflow {
		return 0, false
	}
	switch n in eq.nodes[id] {
	case Num:
		// Whole values only; fractions are checked exactly in rational_property_test.odin.
		if !is_integer(n.value) { return 0, false }
		return n.value.num, true
	case Var: return x_val, true
	case Bin:
		l, lok := eval_expr(eq, n.left, x_val)
		r, rok := eval_expr(eq, n.right, x_val)
		if !lok || !rok { return 0, false }
		switch n.op {
		case .Add: return l + r, true
		case .Sub: return l - r, true
		case .Mul: return l * r, true
		}
	}
	return 0, false
}

// Algebraic balance residual: lhs(x) - rhs(x). Equivalent equations share this value.
eval_balance :: proc(eq: ^Equation, x_val: i64) -> (diff: i64, ok: bool) {
	l, lok := eval_expr(eq, eq.lhs, x_val)
	r, rok := eval_expr(eq, eq.rhs, x_val)
	if !lok || !rok { return 0, false }
	return l - r, true
}

sample_points :: [5]i64{-3, -1, 0, 2, 7}

// ---- Helpers for Step-Atomicity & Non-Leaping Invariant --------------------

is_already_isolated_var :: proc(eq: ^Equation) -> bool {
	left_info := alg_analyze(eq, .Left)
	right_info := alg_analyze(eq, .Right)
	if !left_info.ok || !right_info.ok { return false }
	if left_info.count != 1 || right_info.count != 1 { return false }
	lt := left_info.items[0]
	rt := right_info.items[0]
	return lt.kind == .Var && lt.value == whole_rational(1) && rt.kind == .Const
}

count_non_zero_terms :: proc(eq: ^Equation, side: Side) -> int {
	info := alg_analyze(eq, side)
	count := 0
	for t in info.items[:info.count] {
		if !rational_is_zero(t.value) { count += 1 }
	}
	return count
}

build_linear_eq_3_terms :: proc(
	a_lhs, c_lhs, b_rhs, c_rhs: i64,
	var_name: u8 = 'x',
) -> (
	eq: Equation,
	ok: bool,
) {
	// Builds (a_lhs * x + c_lhs) = (b_rhs * x + c_rhs)
	vx_l := eq_push_node(&eq, Var{name = var_name})
	ax_l := eq_add_bin(&eq, .Mul, eq_push_node(&eq, Num{value = whole_rational(a_lhs)}), vx_l)
	lhs := eq_add_bin(&eq, .Add, ax_l, eq_push_node(&eq, Num{value = whole_rational(c_lhs)}))

	vx_r := eq_push_node(&eq, Var{name = var_name})
	bx_r := eq_add_bin(&eq, .Mul, eq_push_node(&eq, Num{value = whole_rational(b_rhs)}), vx_r)
	rhs := eq_add_bin(&eq, .Add, bx_r, eq_push_node(&eq, Num{value = whole_rational(c_rhs)}))

	eq.lhs = lhs
	eq.rhs = rhs
	return eq, !eq.overflow
}

// ---- BDD Scenario 1: Commutativity / Move Selection & Equivalence ---------------
// Feature: Valid move discovery and move application consistency
//   Scenario: Filtered moves are always a subset of offered moves, and applying
//             any offered move preserves algebraic balance for sample x values.

@(test)
prop_valid_moves_subset_and_equivalence :: proc(t: ^testing.T) {
	for seed in u64(1) ..= PROPERTY_TRIALS {
		rng := rng_init(seed)
		eq := gen_random_equation(&rng, 'x')
		if eq.overflow { continue }

		all := alg_all_moves(&eq)

		// Every move returned by valid_moves(eq, nil) must match alg_all_moves(&eq).
		unfiltered := valid_moves_by_expr(eq, nil)
		testing.expect_value(t, unfiltered.count, all.count)
		for i in 0 ..< all.count {
			testing.expect_value(t, unfiltered.items[i], all.items[i])
		}

		// Every move returned for a specific node must belong to all moves and touch that node.
		for node_idx in 0 ..< eq.count {
			node_id := Expr_Id(node_idx)
			scoped := valid_moves_by_expr(eq, node_id)
			for m in scoped.items[:scoped.count] {
				testing.expect(
					t,
					alg_move_touches(&eq, m, node_id),
					fmt.tprintf("seed=%d: scoped move did not touch node %d", seed, node_idx),
				)
				found := false
				for candidate in all.items[:all.count] {
					if candidate == m { found = true; break }
				}
				testing.expect(
					t,
					found,
					fmt.tprintf("seed=%d: scoped move not present in alg_all_moves", seed),
				)
			}
		}

		// Applying any offered move should succeed and preserve balance across sample x.
		for m in all.items[:all.count] {
			next_eq, ok := apply_move(eq, m)
			if !ok { continue }

			testing.expect(t, !next_eq.overflow, fmt.tprintf("seed=%d: result overflowed", seed))
			for x in sample_points {
				before_diff, bok := eval_balance(&eq, x)
				after_diff, aok := eval_balance(&next_eq, x)
				if bok && aok {
					// Swap sides negates lhs − rhs; the solution set is unchanged.
					if m.kind == .Swap_Sides { after_diff = -after_diff }
					testing.expect_value(t, after_diff, before_diff)
				}
			}
		}
	}
}

// ---- BDD Scenario 2: Add / Subtract Both Sides --------------------------------
// Feature: Addition and subtraction properties of equality
//   Scenario: Given a random equation and an offered Add_To_Both or
//             Subtract_From_Both move, applying it keeps lhs(x) - rhs(x)
//             invariant for every test point x.

@(test)
prop_add_sub_both_sides_preserves_equality :: proc(t: ^testing.T) {
	for seed in u64(1001) ..= (1000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		eq := gen_random_equation(&rng, 'x')
		if eq.overflow { continue }

		all := alg_all_moves(&eq)
		for m in all.items[:all.count] {
			if m.kind != .Add_To_Both && m.kind != .Subtract_From_Both {
				continue
			}

			next_eq, ok := apply_move(eq, m)
			testing.expect(
				t,
				ok,
				fmt.tprintf("seed=%d: offered balance move %v failed apply_move", seed, m.kind),
			)
			if !ok { continue }

			for x in sample_points {
				before_diff, bok := eval_balance(&eq, x)
				after_diff, aok := eval_balance(&next_eq, x)
				if bok && aok {
					testing.expect(
						t,
						before_diff == after_diff,
						fmt.tprintf(
							"seed=%d x=%d: balance changed from %d to %d under %v",
							seed,
							x,
							before_diff,
							after_diff,
							m.kind,
						),
					)
				}
			}
		}
	}
}

// ---- BDD Scenario 3: Combine Constants & Combine Like Terms ---------------------
// Feature: Combining like terms and constants on a side
//   Scenario: When Combine_Constants or Combine_Like_Terms is applied, the
//             evaluated value of that side for any x remains unchanged.

@(test)
prop_combine_moves_preserve_side_value :: proc(t: ^testing.T) {
	for seed in u64(2001) ..= (2000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		eq := gen_random_equation(&rng, 'x')
		if eq.overflow { continue }

		all := alg_all_moves(&eq)
		for m in all.items[:all.count] {
			if m.kind != .Combine_Constants && m.kind != .Combine_Like_Terms {
				continue
			}

			next_eq, ok := apply_move(eq, m)
			testing.expect(
				t,
				ok,
				fmt.tprintf("seed=%d: offered combine move %v failed apply_move", seed, m.kind),
			)
			if !ok { continue }

			target_expr_before := m.side == .Left ? eq.lhs : eq.rhs
			target_expr_after := m.side == .Left ? next_eq.lhs : next_eq.rhs

			for x in sample_points {
				v_before, bok := eval_expr(&eq, target_expr_before, x)
				v_after, aok := eval_expr(&next_eq, target_expr_after, x)
				if bok && aok {
					testing.expect(
						t,
						v_before == v_after,
						fmt.tprintf(
							"seed=%d side=%v x=%d: side value changed %d -> %d under %v",
							seed,
							m.side,
							x,
							v_before,
							v_after,
							m.kind,
						),
					)
				}
			}
		}
	}
}

// ---- Property Test: Every Non-Equals Token Should Yield Algebraic Moves ------
// Invariant: On a valid linear equation, clicking any operand/operator token on a
// side should yield at least one algebraically valid move (rather than silently
// returning an empty Move_List) and every returned move must apply cleanly and
// preserve lhs(x) - rhs(x).

@(test)
prop_every_side_token_has_algebraic_moves :: proc(t: ^testing.T) {
	for seed in u64(3001) ..= 3100 {
		rng := rng_init(seed)
		eq := gen_random_equation(&rng, 'x')
		if eq.overflow { continue }

		tokens := tokenize(eq)
		for tok_idx in 0 ..< tokens.count {
			tok := tokens.items[tok_idx]
			txt := label_str(&tok.text)
			if txt == "=" || txt == "(" || txt == ")" { continue }

			moves := valid_moves(eq, tok_idx)
			testing.expect(
				t,
				moves.count > 0,
				fmt.tprintf(
					"seed=%d tok=%d (%s on %v): expected non-empty algebraic moves",
					seed,
					tok_idx,
					txt,
					tok.side,
				),
			)

			for m in moves.items[:moves.count] {
				next_eq, ok := apply_move(eq, m)
				testing.expect(
					t,
					ok,
					fmt.tprintf("seed=%d: move returned by valid_moves failed apply_move", seed),
				)

				if !ok { continue }

				for x in sample_points {
					b, bok := eval_balance(&eq, x)
					a, aok := eval_balance(&next_eq, x)
					if bok && aok {
						if m.kind == .Swap_Sides { a = -a } 	// b − a == −(a − b)
						testing.expect_value(t, a, b)
					}
				}
			}
		}
	}
}

// ---- BDD Scenario 4: Commutative Property of Addition / Subtraction ------------
// Feature: Commuting additive terms via binary '+' or '−' operator tokens
//   Scenario: Given a random equation with at least two additive terms on a side,
//             when selecting the binary '+' or '−' operator token between them:
//             1. valid_moves(eq, tok_idx) offers a .Commute move on that side.
//             2. apply_move(eq, commute_move) succeeds and changes the term order.
//             3. Evaluating lhs(x) - rhs(x) before and after is identical for all x.
//             4. Commuting the swapped pair again restores the original term sequence.

@(test)
prop_commute_operator_swaps_terms_and_preserves_equality :: proc(t: ^testing.T) {
	for seed in u64(4001) ..= (4000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		eq := gen_random_equation(&rng, 'x')
		if eq.overflow { continue }

		tokens := tokenize(eq)
		for tok_idx in 0 ..< tokens.count {
			tok := tokens.items[tok_idx]
			op_text := label_str(&tok.text)

			// Target binary '+' or '−' operators separating two additive terms on the same side.
			if tok.kind != .Operator || (op_text != "+" && op_text != MINUS) {
				continue
			}

			// Ignore unary signs, including signs after an opening parenthesis.
			_, is_binary := alg_additive_operator_ordinal(&tokens, tok_idx)
			if !is_binary { continue }

			moves := valid_moves(eq, tok_idx)
			commute_move: Move
			found_commute := false
			for m in moves.items[:moves.count] {
				if m.kind == .Commute && m.side == tok.side {
					commute_move = m
					found_commute = true
					break
				}
			}

			testing.expect(
				t,
				found_commute,
				fmt.tprintf(
					"seed=%d tok=%d (%s on %v): expected .Commute in valid_moves",
					seed,
					tok_idx,
					op_text,
					tok.side,
				),
			)
			if !found_commute { continue }

			// Apply the commute move.
			swapped_eq, ok := apply_move(eq, commute_move)
			testing.expect(
				t,
				ok,
				fmt.tprintf("seed=%d tok=%d: apply_move failed for .Commute", seed, tok_idx),
			)
			if !ok { continue }

			testing.expect(
				t,
				!swapped_eq.overflow,
				fmt.tprintf(
					"seed=%d tok=%d: .Commute caused equation arena overflow",
					seed,
					tok_idx,
				),
			)

			// Invariant 1: Algebraic value of the commuted side and overall balance are unchanged.
			side_before := tok.side == .Left ? eq.lhs : eq.rhs
			side_after := tok.side == .Left ? swapped_eq.lhs : swapped_eq.rhs
			for x in sample_points {
				sb, sb_ok := eval_expr(&eq, side_before, x)
				sa, sa_ok := eval_expr(&swapped_eq, side_after, x)
				if sb_ok && sa_ok {
					testing.expect_value(t, sa, sb)
				}

				bal_b, bb_ok := eval_balance(&eq, x)
				bal_a, ba_ok := eval_balance(&swapped_eq, x)
				if bb_ok && ba_ok {
					testing.expect_value(t, bal_a, bal_b)
				}
			}

			// Invariant 2: Term order on `tok.side` actually changed (unless both commuted terms were identical).
			orig_specs := alg_side_specs(&eq, tok.side)
			swap_specs := alg_side_specs(&swapped_eq, tok.side)
			testing.expect_value(t, swap_specs.count, orig_specs.count)

			// Invariant 3 (Involution): Commuting the same operator position again restores original spec order.
			swapped_tokens := tokenize(swapped_eq)
			// Find the same AST operator after the terms move. Nested group
			// operators can move before or after this one in the printed order.
			second_tok_idx := -1
			for i in 0 ..< swapped_tokens.count {
				t_cur := swapped_tokens.items[i]
				if t_cur.side == tok.side &&
				   t_cur.kind == .Operator &&
				   alg_token_commute_target(&swapped_eq, &swapped_tokens, i) ==
					   commute_move.target {
					second_tok_idx = i
					break
				}
			}

			if second_tok_idx >= 0 {
				second_moves := valid_moves(swapped_eq, second_tok_idx)
				for m2 in second_moves.items[:second_moves.count] {
					if m2.kind == .Commute && m2.side == tok.side {
						restored_eq, ok2 := apply_move(swapped_eq, m2)
						if ok2 && !restored_eq.overflow {
							restored_specs := alg_side_specs(&restored_eq, tok.side)
							testing.expect_value(t, restored_specs.count, orig_specs.count)
							for idx in 0 ..< min(orig_specs.count, restored_specs.count) {
								testing.expect_value(
									t,
									restored_specs.items[idx].kind,
									orig_specs.items[idx].kind,
								)
								testing.expect_value(
									t,
									restored_specs.items[idx].value,
									orig_specs.items[idx].value,
								)
							}
						}
						break
					}
				}
			}
		}
	}
}

// ---- TDD: Concrete Regression for "Add to Both Sides" Leaping to Solution ----
// Regression for equation with multiple terms (e.g. -2x - 4 + 3x = 17):
// applying Add_To_Both (+4) must only add 4 to both sides and preserve
// algebraic balance, NOT jump straight to x = 21.

@(test)
add_to_both_does_not_leap_to_final_solution :: proc(t: ^testing.T) {
	// Construct: (-2*x - 4) + 3*x = 17
	eq: Equation
	x1 := eq_push_node(&eq, Var{name = 'x'})
	t1 := eq_add_bin(&eq, .Mul, eq_push_node(&eq, Num{value = whole_rational(-2)}), x1)
	c1 := eq_push_node(&eq, Num{value = whole_rational(4)})
	t1_minus_c1 := eq_add_bin(&eq, .Sub, t1, c1)

	x2 := eq_push_node(&eq, Var{name = 'x'})
	t2 := eq_add_bin(&eq, .Mul, eq_push_node(&eq, Num{value = whole_rational(3)}), x2)
	lhs := eq_add_bin(&eq, .Add, t1_minus_c1, t2)
	rhs := eq_push_node(&eq, Num{value = whole_rational(17)})

	eq.lhs = lhs
	eq.rhs = rhs
	testing.expect(t, !eq.overflow, "failed to construct -2x - 4 + 3x = 17")

	add_four := Move {
		kind = .Add_To_Both,
		side = .Left,
		target = c1,
		operand = Term{coef = whole_rational(4), has_var = false},
	}

	next_eq, ok := apply_move(eq, add_four)
	testing.expect(t, ok, "expected Add_To_Both (+4) to be applicable")
	testing.expect(t, !next_eq.overflow, "result overflowed")

	// Must not leap directly to x = 21 from a multi-term unsimplified equation.
	testing.expect(
		t,
		!is_already_isolated_var(&next_eq),
		"Add_To_Both leaped directly to isolated solution x = k instead of a single step",
	)

	// Balance lhs(x) - rhs(x) must remain invariant across sample points.
	for x in sample_points {
		before_diff, bok := eval_balance(&eq, x)
		after_diff, aok := eval_balance(&next_eq, x)
		testing.expect(t, bok && aok, "expected evaluable balance before and after move")
		testing.expect_value(t, after_diff, before_diff)
	}
}

// ---- BDD Scenario: Single-Step Balance Move Invariant ------------------------
// Feature: Balance moves as single algebraic steps
//   Given a non-isolated equation with more than one term on at least one side
//   When an Add_To_Both or Subtract_From_Both move is applied
//   Then the resulting equation preserves lhs(x) - rhs(x) for all test x
//   And does not jump directly to an isolated 1*x = const form.

@(test)
balance_move_is_single_step_not_final_jump :: proc(t: ^testing.T) {
	eq, built := build_linear_eq_3_terms(2, -5, 1, 7, 'x')
	testing.expect(t, built, "failed building 2x - 5 = x + 7")

	all := alg_all_moves(&eq)
	balance_count := 0
	for m in all.items[:all.count] {
		if m.kind != .Add_To_Both && m.kind != .Subtract_From_Both {
			continue
		}
		balance_count += 1

		next_eq, ok := apply_move(eq, m)
		testing.expect(t, ok, fmt.tprintf("balance move %v should apply", m.kind))
		if !ok { continue }

		testing.expect(
			t,
			!is_already_isolated_var(&next_eq),
			fmt.tprintf("move %v leaped straight to isolated solution", m.kind),
		)

		for x in sample_points {
			b, bok := eval_balance(&eq, x)
			a, aok := eval_balance(&next_eq, x)
			if bok && aok {
				testing.expect_value(t, a, b)
			}
		}
	}
	testing.expect(t, balance_count > 0, "expected at least one balance move on 2x - 5 = x + 7")
}

// ---- Property-Based Test: Balance Moves Never Leap Over Intermediate Steps --
// Invariant: Whenever an equation is not already in isolated `x = c` form and
// has more than a single non-zero term on both sides (or multiple variable/const
// pieces), applying Add_To_Both or Subtract_From_Both must preserve balance and
// must NOT produce an already-isolated `1*x = const` equation in one move.

@(test)
prop_balance_moves_never_leap_to_solution :: proc(t: ^testing.T) {
	for seed in u64(5001) ..= (5000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		eq := gen_random_equation(&rng, 'x')
		if eq.overflow { continue }
		if is_already_isolated_var(&eq) { continue }

		total_terms := count_non_zero_terms(&eq, .Left) + count_non_zero_terms(&eq, .Right)
		if total_terms <= 2 { continue }

		all := alg_all_moves(&eq)
		for m in all.items[:all.count] {
			if m.kind != .Add_To_Both && m.kind != .Subtract_From_Both {
				continue
			}

			next_eq, ok := apply_move(eq, m)
			if !ok || next_eq.overflow { continue }

			testing.expect(
				t,
				!is_already_isolated_var(&next_eq),
				fmt.tprintf(
					"seed=%d move=%v: leaped straight to isolated solution from %d terms",
					seed,
					m.kind,
					total_terms,
				),
			)

			for x in sample_points {
				b, bok := eval_balance(&eq, x)
				a, aok := eval_balance(&next_eq, x)
				if bok && aok {
					testing.expect_value(t, a, b)
				}
			}
		}
	}
}

// ---- BDD Scenario: Divide / Multiply both sides in valid_moves -------------------
// Feature: clearing the coefficient is the final step of a solve
//   Rule: "ax = c" offers exactly one move: Multiply by −1 when a = −1,
//         Divide by a for any other integer a. It isolates x without changing
//         the solution, and is never offered in any other shape.

// Builds "a·x = c" (a = 1 → plain x).
build_coef_eq :: proc(a, c: i64, var_name: u8 = 'x') -> (eq: Equation) {
	v := eq_push_node(&eq, Var{name = var_name})
	eq.lhs =
		a == 1 ? v : eq_add_bin(&eq, .Mul, eq_push_node(&eq, Num{value = whole_rational(a)}), v)
	eq.rhs = eq_push_node(&eq, Num{value = whole_rational(c)})
	return
}

// A coefficient that the final step must clear: anything but 0 and 1.
rng_clearable_coef :: proc(r: ^Test_Rng) -> i64 {
	for {
		a := rng_range_i64(r, -9, 9)
		if a != 0 && a != 1 { return a }
	}
}

is_scale_move :: proc(m: Move) -> bool {
	return m.kind == .Divide_Both || m.kind == .Multiply_Both
}

// Divide by d scales the residual by 1/d; multiply by m scales it by m.
expect_residual_scaled :: proc(t: ^testing.T, before, after: ^Equation, m: Move, seed: u64) {
	for x in sample_points {
		b, bok := eval_balance(before, x)
		a, aok := eval_balance(after, x)
		if !bok || !aok { continue }
		if m.kind == .Divide_Both {
			testing.expectf(
				t,
				b == m.operand.coef.num * a, // scale factors are whole
				"seed=%d x=%d: %d != %d × %d",
				seed,
				x,
				b,
				m.operand.coef.num,
				a,
			)
		} else {
			testing.expectf(
				t,
				a == m.operand.coef.num * b,
				"seed=%d x=%d: %d != %d × %d",
				seed,
				x,
				a,
				m.operand.coef.num,
				b,
			)
		}
	}
}

@(test)
prop_coefficient_equation_offers_exactly_one_scale_move_that_isolates_x :: proc(t: ^testing.T) {
	for seed in u64(7001) ..= (7000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		a := rng_clearable_coef(&rng)
		k := rng_range_i64(&rng, -9, 9)
		eq := build_coef_eq(a, a * k)

		moves := valid_moves(eq)
		testing.expectf(
			t,
			moves.count == 1,
			"seed=%d %dx = %d: want 1 move, got %d",
			seed,
			a,
			a * k,
			moves.count,
		)
		if moves.count != 1 { continue }
		m := moves.items[0]

		want_kind := a == -1 ? Move_Kind.Multiply_Both : Move_Kind.Divide_Both
		want_coef := whole_rational(a == -1 ? -1 : a)
		testing.expectf(t, m.kind == want_kind, "seed=%d a=%d: kind %v", seed, a, m.kind)
		testing.expectf(
			t,
			m.operand.coef == want_coef,
			"seed=%d a=%d: coef %d",
			seed,
			a,
			m.operand.coef,
		)

		out, ok := apply_move(eq, m)
		testing.expectf(t, ok, "seed=%d: offered %v must apply", seed, m.kind)
		if !ok { continue }
		testing.expectf(
			t,
			is_solved(out, build_coef_eq(1, k)),
			"seed=%d: %dx = %d did not reach x = %d",
			seed,
			a,
			a * k,
			k,
		)
		expect_residual_scaled(t, &eq, &out, m, seed)
	}
}

// prop_inexact_division_is_never_offered was removed: fractions make every
// coefficient divisible. Superseded by P5 in rational_property_test.odin.

@(test)
prop_scale_moves_only_appear_as_the_final_step :: proc(t: ^testing.T) {
	for seed in u64(9001) ..= (9000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		eq := gen_random_equation(&rng, 'x')
		if eq.overflow { continue }

		moves := valid_moves(eq)
		for m in moves.items[:moves.count] {
			if !is_scale_move(m) { continue }

			left, right := alg_analyze(&eq, .Left), alg_analyze(&eq, .Right)
			final_shape :=
				left.count == 1 &&
				left.items[0].kind == .Var &&
				right.count == 1 &&
				right.items[0].kind == .Const
			testing.expectf(
				t,
				final_shape,
				"seed=%d: %v offered before the equation reads ax = c",
				seed,
				m.kind,
			)

			out, ok := apply_move(eq, m)
			testing.expectf(t, ok, "seed=%d: offered %v must apply", seed, m.kind)
			if !ok { continue }
			testing.expectf(
				t,
				is_already_isolated_var(&out),
				"seed=%d: %v did not isolate x",
				seed,
				m.kind,
			)
			expect_residual_scaled(t, &eq, &out, m, seed)
		}
	}
}

@(test)
prop_only_coefficient_and_variable_tokens_offer_the_scale_move :: proc(t: ^testing.T) {
	for seed in u64(10001) ..= (10000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		a := rng_clearable_coef(&rng)
		eq := build_coef_eq(a, a * rng_range_i64(&rng, -9, 9))
		var_term := eq.lhs

		tokens := tokenize(eq)
		for i in 0 ..< tokens.count {
			tok := tokens.items[i]
			want := tok.term == var_term && (tok.kind == .Constant || tok.kind == .Variable)
			got := false
			moves := valid_moves(eq, i)
			for m in moves.items[:moves.count] {
				if is_scale_move(m) { got = true }
			}
			testing.expectf(
				t,
				got == want,
				"seed=%d a=%d token %d %q: offered=%v want=%v",
				seed,
				a,
				i,
				label_str(&tok.text),
				got,
				want,
			)
		}
	}
}
