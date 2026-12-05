package algebra

import "core:fmt"
import "core:testing"

// Rational numbers: property-based invariants P1–P8.
// Generators reuse the deterministic Test_Rng from algebra_property_test.odin,
// with one seed band per property.

// ---- Generators --------------------------------------------------------------------

@(private = "file")
Text :: struct {
	buf: [256]u8,
	n:   int,
}

@(private = "file")
text_write :: proc(b: ^Text, format: string, args: ..any) {
	b.n += len(fmt.bprintf(b.buf[b.n:], format, ..args))
}

@(private = "file")
text_str :: proc(b: ^Text) -> string {
	return string(b.buf[:b.n])
}

// A constant magnitude: whole (0..9) or a fraction p/q (p 1..9, q 2..6, unreduced allowed).
@(private = "file")
write_constant :: proc(r: ^Test_Rng, b: ^Text) {
	if rng_bool(r) {
		text_write(b, "%d", rng_range_i64(r, 0, 9))
	} else {
		text_write(b, "%d/%d", rng_range_i64(r, 1, 9), rng_range_i64(r, 2, 6))
	}
}

// 1–3 signed terms: constants (possibly fractional), integer-coefficient x terms,
// and at most one group k(ax ± c) whose inner constant may be a fraction.
@(private = "file")
write_side :: proc(r: ^Test_Rng, b: ^Text) {
	count := int(rng_range_i64(r, 1, 3))
	used_group := false
	for i in 0 ..< count {
		roll := rng_range_i64(r, 0, used_group ? 1 : 2)
		negative := rng_bool(r)
		if i == 0 {
			if negative { text_write(b, "-") }
		} else {
			text_write(b, negative ? " - " : " + ")
		}
		switch roll {
		case 0: write_constant(r, b)
		case 1:
			k := rng_range_i64(r, 1, 5)
			if k == 1 { text_write(b, "x") } else { text_write(b, "%dx", k) }
		case:
			used_group = true
			text_write(
				b,
				"%d(%dx %s ",
				rng_range_i64(r, 2, 4),
				rng_range_i64(r, 1, 4),
				rng_bool(r) ? "+" : "-",
			)
			write_constant(r, b)
			text_write(b, ")")
		}
	}
}

@(private = "file")
gen_fraction_equation :: proc(t: ^testing.T, r: ^Test_Rng, seed: u64) -> (eq: Equation, ok: bool) {
	b: Text
	write_side(r, &b)
	text_write(&b, " = ")
	write_side(r, &b)
	err: Parse_Error
	eq, err = parse_equation(text_str(&b))
	testing.expectf(t, err == .None, "seed=%d: %q failed to parse: %v", seed, text_str(&b), err)
	return eq, err == .None
}

@(private = "file")
rng_rational :: proc(r: ^Test_Rng, lo, hi: i64, max_den: i64) -> Rational {
	return rat(rng_range_i64(r, lo, hi), rng_range_i64(r, 1, max_den))
}

// ---- Exact evaluation ----------------------------------------------------------------

@(private = "file")
eval_exact :: proc(eq: ^Equation, id: Expr_Id, x: Rational) -> (v: Rational, ok: bool) {
	if id == NO_EXPR || int(id) < 0 || int(id) >= eq.count { return }
	switch n in eq.nodes[id] {
	case Num: return n.value, true
	case Var: return x, true
	case Bin:
		l := eval_exact(eq, n.left, x) or_return
		r := eval_exact(eq, n.right, x) or_return
		switch n.op {
		case .Add: return add_rational(l, r)
		case .Sub: return subtract_rational(l, r)
		case .Mul: return multiply_rational(l, r)
		}
	}
	return
}

// lhs(x) − rhs(x), exactly. ok == false only if the evaluation itself overflows.
@(private = "file")
residual_exact :: proc(eq: ^Equation, x: Rational) -> (v: Rational, ok: bool) {
	l := eval_exact(eq, eq.lhs, x) or_return
	r := eval_exact(eq, eq.rhs, x) or_return
	return subtract_rational(l, r)
}

@(private = "file")
exact_points :: proc() -> [6]Rational {
	return {rat(-3), rat(-1), rat(0), rat(2), rat(7), rat(1, 2)}
}

// Every offered move keeps the residual; Divide by a scales it by 1/a, Multiply by k by k,
// and Swap sides negates it.
// With `require_eval`, an evaluation overflow fails the check instead of skipping it.
@(private = "file")
expect_residual_kept :: proc(
	t: ^testing.T,
	before, after: ^Equation,
	m: Move,
	seed: u64,
	require_eval: bool,
) {
	for x in exact_points() {
		b, bok := residual_exact(before, x)
		a, aok := residual_exact(after, x)
		if require_eval {
			testing.expectf(t, bok && aok, "seed=%d x=%v: residual must evaluate", seed, x)
		}
		if !bok || !aok { continue }
		want := b
		got := a
		factor := m.operand.coef
		#partial switch m.kind {
		case .Divide_Both: got, _ = multiply_rational(a, factor) // b == a·factor
		case .Multiply_Both: want, _ = multiply_rational(b, factor) // a == b·factor
		case .Swap_Sides: want, _ = multiply_rational(b, rat(-1)) // b − a == −(a − b)
		}
		testing.expectf(
			t,
			got == want,
			"seed=%d x=%v %v: residual %v became %v",
			seed,
			x,
			m.kind,
			b,
			a,
		)
	}
}

@(private = "file")
gcd_i64 :: proc(x, y: i64) -> i64 {
	a, b := abs(x), abs(y)
	for b != 0 { a, b = b, a % b }
	return a
}

// ============================================================================
// P1: canonical form
// ============================================================================

@(test)
prop_make_rational_is_canonical :: proc(t: ^testing.T) {
	for seed in u64(20001) ..= (20000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		n1, n2 := rng_range_i64(&rng, -1000, 1000), rng_range_i64(&rng, -1000, 1000)
		d1, d2 := rng_range_i64(&rng, 1, 50), rng_range_i64(&rng, 1, 50)
		if rng_bool(&rng) { d1 = -d1 }
		if rng_bool(&rng) { d2 = -d2 }

		r1, ok1 := make_rational(n1, d1)
		r2, ok2 := make_rational(n2, d2)
		testing.expectf(t, ok1 && ok2, "seed=%d: small values must be representable", seed)
		if !ok1 || !ok2 { continue }

		for r in ([2]Rational{r1, r2}) {
			testing.expectf(t, r.den > 0, "seed=%d %v: positive denominator", seed, r)
			testing.expectf(t, gcd_i64(r.num, r.den) == 1, "seed=%d %v: lowest terms", seed, r)
			if r.num == 0 { testing.expectf(t, r.den == 1, "seed=%d: zero is 0/1", seed) }
		}
		same_value := n1 * d2 == n2 * d1
		testing.expectf(
			t,
			(r1 == r2) == same_value,
			"seed=%d: %d/%d vs %d/%d: == must mean equal value",
			seed,
			n1,
			d1,
			n2,
			d2,
		)
	}
}

// ============================================================================
// P2: field laws
// ============================================================================

@(private = "file")
must :: proc(
	t: ^testing.T,
	r: Rational,
	ok: bool,
	seed: u64,
	loc := #caller_location,
) -> Rational {
	testing.expectf(t, ok, "seed=%d: small-operand arithmetic must succeed", seed, loc = loc)
	return r
}

@(test)
prop_rational_arithmetic_obeys_field_laws :: proc(t: ^testing.T) {
	for seed in u64(21001) ..= (21000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		a := rng_rational(&rng, -20, 20, 12)
		b := rng_rational(&rng, -20, 20, 12)
		c := rng_rational(&rng, -20, 20, 12)
		zero := Rational{0, 1}
		one := Rational{1, 1}

		ab_sum := must(t, add_rational(a, b), seed)
		ba_sum := must(t, add_rational(b, a), seed)
		testing.expectf(t, ab_sum == ba_sum, "seed=%d: a + b = b + a", seed)

		ab_prod := must(t, multiply_rational(a, b), seed)
		ba_prod := must(t, multiply_rational(b, a), seed)
		testing.expectf(t, ab_prod == ba_prod, "seed=%d: a × b = b × a", seed)

		left_assoc := must(t, add_rational(ab_sum, c), seed)
		bc_sum := must(t, add_rational(b, c), seed)
		right_assoc := must(t, add_rational(a, bc_sum), seed)
		testing.expectf(t, left_assoc == right_assoc, "seed=%d: + is associative", seed)

		ab_c := must(t, multiply_rational(ab_prod, c), seed)
		bc_prod := must(t, multiply_rational(b, c), seed)
		a_bc := must(t, multiply_rational(a, bc_prod), seed)
		testing.expectf(t, ab_c == a_bc, "seed=%d: × is associative", seed)

		distributed := must(t, multiply_rational(a, bc_sum), seed)
		ac_prod := must(t, multiply_rational(a, c), seed)
		expanded := must(t, add_rational(ab_prod, ac_prod), seed)
		testing.expectf(t, distributed == expanded, "seed=%d: a(b + c) = ab + ac", seed)

		neg_a := must(t, subtract_rational(zero, a), seed)
		testing.expectf(
			t,
			must(t, add_rational(a, neg_a), seed) == zero,
			"seed=%d: a + (−a) = 0",
			seed,
		)

		if a != zero {
			inverse := must(t, divide_rational(one, a), seed)
			testing.expectf(
				t,
				must(t, multiply_rational(a, inverse), seed) == one,
				"seed=%d: a × 1/a = 1",
				seed,
			)
		}
		if b != zero {
			quotient := must(t, divide_rational(a, b), seed)
			testing.expectf(
				t,
				must(t, multiply_rational(quotient, b), seed) == a,
				"seed=%d: (a ÷ b) × b = a",
				seed,
			)
		}
	}
}

// ============================================================================
// P3: print / parse round trip
// ============================================================================

@(test)
prop_rational_print_parse_round_trips :: proc(t: ^testing.T) {
	for seed in u64(22001) ..= (22000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)

		value: [32]u8
		src: [48]u8
		r := rng_rational(&rng, -99, 99, 20)
		text := fmt.bprintf(src[:], "x = %s", format_rational(r, value[:]))
		eq, err := parse_equation(text)
		testing.expectf(t, err == .None, "seed=%d: %q must parse", seed, text)
		expect_equation(t, eq, text)

		generated, ok := gen_fraction_equation(t, &rng, seed)
		if !ok { continue }
		first_buf, second_buf: [LABEL_CAP * 2]u8
		first := format_equation(generated, first_buf[:])
		reparsed, reparse_err := parse_equation(first)
		testing.expectf(t, reparse_err == .None, "seed=%d: printed %q must parse", seed, first)
		second := format_equation(reparsed, second_buf[:])
		testing.expectf(t, first == second, "seed=%d: %q reprinted as %q", seed, first, second)
	}
}

// ============================================================================
// P4: every offered move is exactly sound with fractions
// ============================================================================

@(test)
prop_offered_moves_preserve_exact_residual_with_fractions :: proc(t: ^testing.T) {
	for seed in u64(23001) ..= (23000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		eq, ok := gen_fraction_equation(t, &rng, seed)
		if !ok { continue }

		moves := valid_moves(eq)
		for m in moves.items[:moves.count] {
			out, applied := apply_move(eq, m)
			testing.expectf(t, applied, "seed=%d: offered %v must apply", seed, m.kind)
			if !applied { continue }
			expect_residual_kept(t, &eq, &out, m, seed, true)
		}
	}
}

// ============================================================================
// P5: "ax = c" always has its final step (replaces prop_inexact_division_is_never_offered)
// ============================================================================

@(test)
prop_every_coefficient_equation_offers_one_scale_move_to_its_rational_solution :: proc(
	t: ^testing.T,
) {
	for seed in u64(24001) ..= (24000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		a := rng_clearable_coef(&rng)
		p := rng_range_i64(&rng, -20, 20)
		q := rng_range_i64(&rng, 1, 9)

		src_buf: [48]u8
		src := fmt.bprintf(src_buf[:], "%dx = %d/%d", a, p, q)
		eq, err := parse_equation(src)
		testing.expectf(t, err == .None, "seed=%d: %q must parse", seed, src)
		if err != .None { continue }

		moves := valid_moves(eq)
		testing.expectf(
			t,
			moves.count == 1,
			"seed=%d %q: want 1 move, got %d",
			seed,
			src,
			moves.count,
		)
		if moves.count != 1 { continue }
		m := moves.items[0]
		testing.expectf(t, is_scale_move(m), "seed=%d %q: offered %v", seed, src, m.kind)

		out, applied := apply_move(eq, m)
		testing.expectf(t, applied, "seed=%d %q: the scale move must apply", seed, src)
		if !applied { continue }

		value: [32]u8
		goal_buf: [48]u8
		solution, solution_ok := make_rational(p, q * a)
		testing.expectf(t, solution_ok, "seed=%d: c/a is representable", seed)
		goal := fmt.bprintf(goal_buf[:], "x = %s", format_rational(solution, value[:]))
		target, goal_err := parse_equation(goal)
		testing.expectf(t, goal_err == .None, "seed=%d: goal %q must parse", seed, goal)
		testing.expectf(t, is_solved(out, target), "seed=%d: %q did not reach %q", seed, src, goal)
		expect_residual_kept(t, &eq, &out, m, seed, true)
	}
}

// ============================================================================
// P6: integer coefficients are closed under every offered move
// ============================================================================

@(private = "file")
WALK_STEPS :: 12

@(test)
prop_offered_moves_keep_coefficients_integer :: proc(t: ^testing.T) {
	for seed in u64(25001) ..= (25000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		eq, ok := gen_fraction_equation(t, &rng, seed)
		if !ok { continue }

		for step in 0 ..< WALK_STEPS {
			for side in Side {
				info := alg_analyze(&eq, side)
				for term in info.items[:info.count] {
					if term.kind != .Var && term.kind != .Group { continue }
					testing.expectf(
						t,
						is_integer(term.value),
						"seed=%d step=%d: %v term has a non-integer multiplier",
						seed,
						step,
						term.kind,
					)
				}
			}
			moves := valid_moves(eq)
			if moves.count == 0 { break }
			m := moves.items[rng_range_i64(&rng, 0, i64(moves.count - 1))]
			out, applied := apply_move(eq, m)
			testing.expectf(
				t,
				applied,
				"seed=%d step=%d: offered %v must apply",
				seed,
				step,
				m.kind,
			)
			if !applied { break }
			eq = out
		}
	}
}

// ============================================================================
// P7: overflow is refused, never wrapped
// ============================================================================

@(private = "file")
LARGE_PRIMES :: [?]i64{999999937, 999999929, 999999893, 999999883, 999999797}

@(private = "file")
large_prime :: proc(r: ^Test_Rng) -> i64 {
	primes := LARGE_PRIMES
	return primes[rng_range_i64(r, 0, len(primes) - 1)]
}

@(test)
given_three_reciprocal_primes_when_combined_then_the_overflowing_move_is_refused :: proc(
	t: ^testing.T,
) {
	// The exact sum has denominator 999999937·999999929·999999893 ≈ 10^27 > max(i64).
	src := "1/999999937 + 1/999999929 + 1/999999893 = x"
	eq := parse_ok(t, src)
	moves := valid_moves(eq)
	for m in moves.items[:moves.count] {
		testing.expectf(t, m.kind != .Combine_Constants, "%q: overflowing combine is offered", src)
	}
	out, ok := apply_move(eq, Move{.Combine_Constants, .Left, NO_EXPR, {}})
	testing.expect(t, !ok, "a forced overflowing combine is refused")
	expect_equation(t, out, src)
}

@(test)
prop_overflowing_moves_are_refused_not_wrapped :: proc(t: ^testing.T) {
	for seed in u64(26001) ..= (26000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		src_buf: [96]u8
		src: string
		if rng_bool(&rng) {
			src = fmt.bprintf(
				src_buf[:],
				"%dx + 1/%d = 1/%d",
				rng_range_i64(&rng, 2, 9),
				large_prime(&rng),
				large_prime(&rng),
			)
		} else {
			src = fmt.bprintf(
				src_buf[:],
				"1/%d + 1/%d + 1/%d = %dx",
				large_prime(&rng),
				large_prime(&rng),
				large_prime(&rng),
				rng_range_i64(&rng, 2, 9),
			)
		}
		eq, err := parse_equation(src)
		testing.expectf(t, err == .None, "seed=%d: %q must parse", seed, src)
		if err != .None { continue }

		moves := valid_moves(eq)
		for m in moves.items[:moves.count] {
			out, applied := apply_move(eq, m)
			testing.expectf(t, applied, "seed=%d %q: offered %v must apply", seed, src, m.kind)
			if !applied { continue }
			// The test evaluator may itself overflow here; when it can evaluate, the result is exact.
			expect_residual_kept(t, &eq, &out, m, seed, false)
		}
	}
}

// ============================================================================
// P8: one tile per constant
// ============================================================================

@(test)
prop_each_fraction_is_one_constant_tile :: proc(t: ^testing.T) {
	for seed in u64(27001) ..= (27000 + PROPERTY_TRIALS) {
		rng := rng_init(seed)
		eq, ok := gen_fraction_equation(t, &rng, seed)
		if !ok { continue }

		tokens := tokenize(eq)
		for i in 0 ..< tokens.count {
			text := label_str(&tokens.items[i].text)
			testing.expectf(t, text != "/", "seed=%d: '/' is never its own tile", seed)
			if tokens.items[i].kind != .Constant { continue }

			slashes := 0
			for c in transmute([]u8)text { if c == '/' { slashes += 1 } }
			testing.expectf(t, slashes <= 1, "seed=%d: %q has more than one '/'", seed, text)

			src_buf: [48]u8
			src := fmt.bprintf(src_buf[:], "x = %s", text)
			_, err := parse_equation(src)
			testing.expectf(
				t,
				err == .None,
				"seed=%d: tile %q is not a constant literal",
				seed,
				text,
			)
		}
	}
}
