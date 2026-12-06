package algebra

import "../engine"
import "base:intrinsics"

// Exact rational number.
// Invariant: den > 0, gcd(|num|, den) == 1, zero is 0/1. The canonical form makes
// == mean numeric equality. The zero value {0, 0} is NOT a valid Rational.
// num is never min(i64), so negation and abs never overflow.
Rational :: struct {
	num: i64,
	den: i64,
}

// Builds num/den in canonical form.
// ok == false when den == 0, or when either part is min(i64) (its magnitude has no
// i64 representation, so the sign could not be normalized).
make_rational :: proc(num, den: i64) -> (r: Rational, ok: bool) {
	if den == 0 || num == min(i64) || den == min(i64) { return {}, false }
	n, d := num, den
	if d < 0 { n, d = -n, -d }
	g := rational_gcd(abs(n), d)
	return {n / g, d / g}, true
}

// Canonical text of `r`: "7/2", "−7/2" (U+2212), "4" when den == 1.
// The result aliases `buf`; when `buf` is too small it holds only the pieces
// that fit (engine.Writer), never overrunning or splitting a character.
format_rational :: proc(r: Rational, buf: []u8) -> string {
	w := engine.Writer {
		buf = buf,
	}
	w_rational_signed(&w, r)
	return engine.writer_text(&w)
}

// True when `r` is a whole number (den == 1).
is_integer :: proc(r: Rational) -> bool {
	return r.den == 1
}

// ---- Package helpers ----------------------------------------------------------------

@(private = "package")
rational_gcd :: proc(a, b: i64) -> i64 {
	x, y := a, b
	for y != 0 { x, y = y, x % y }
	return x == 0 ? 1 : x
}

// A whole number. `v` must not be min(i64).
@(private = "package")
whole_rational :: proc(v: i64) -> Rational {
	return {v, 1}
}

@(private = "package")
negate_rational :: proc(r: Rational) -> Rational {
	return {-r.num, r.den}
}

@(private = "package")
abs_rational :: proc(r: Rational) -> Rational {
	return {abs(r.num), r.den}
}

@(private = "package")
rational_is_negative :: proc(r: Rational) -> bool {
	return r.num < 0
}

@(private = "package")
rational_is_positive :: proc(r: Rational) -> bool {
	return r.num > 0
}

@(private = "package")
rational_is_zero :: proc(r: Rational) -> bool {
	return r.num == 0
}

// a < b, exactly (128-bit cross multiplication cannot overflow for i64 parts).
@(private = "package")
rational_less :: proc(a, b: Rational) -> bool {
	return i128(a.num) * i128(b.den) < i128(b.num) * i128(a.den)
}

// Checked arithmetic (D2): ok == false on i64 overflow or division by zero; never wraps.

@(private = "package")
add_rational :: proc(a, b: Rational) -> (r: Rational, ok: bool) {
	g := rational_gcd(a.den, b.den)
	left, o1 := intrinsics.overflow_mul(a.num, b.den / g)
	right, o2 := intrinsics.overflow_mul(b.num, a.den / g)
	num, o3 := intrinsics.overflow_add(left, right)
	den, o4 := intrinsics.overflow_mul(a.den, b.den / g)
	if o1 || o2 || o3 || o4 { return {}, false }
	return make_rational(num, den)
}

@(private = "package")
subtract_rational :: proc(a, b: Rational) -> (r: Rational, ok: bool) {
	return add_rational(a, negate_rational(b))
}

@(private = "package")
multiply_rational :: proc(a, b: Rational) -> (r: Rational, ok: bool) {
	// Cross-reduce first so intermediate products stay as small as possible.
	g1 := rational_gcd(abs(a.num), b.den)
	g2 := rational_gcd(abs(b.num), a.den)
	num, o1 := intrinsics.overflow_mul(a.num / g1, b.num / g2)
	den, o2 := intrinsics.overflow_mul(a.den / g2, b.den / g1)
	if o1 || o2 { return {}, false }
	return make_rational(num, den)
}

@(private = "package")
divide_rational :: proc(a, b: Rational) -> (r: Rational, ok: bool) {
	if b.num == 0 { return {}, false }
	reciprocal := make_rational(b.den, b.num) or_return
	return multiply_rational(a, reciprocal)
}
