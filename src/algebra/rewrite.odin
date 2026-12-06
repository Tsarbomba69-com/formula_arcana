package algebra

import "../engine"

@(private = "package")
Spec_Kind :: enum {
	Const,
	Var,
	Node, // copy a term subtree from the source equation (a group we do not expand)
}

@(private = "package")
Spec :: struct {
	kind:  Spec_Kind,
	value: Rational, // Const / Var: signed constant or coefficient
	name:  u8,
	src:   Expr_Id, // Node: term in the source equation
	neg:   bool, // Node: final sign in the sum
}

@(private = "package")
Spec_List :: struct {
	items: [MAX_TERMS * 2]Spec,
	count: int,
}

@(private = "package")
spec_push :: proc(l: ^Spec_List, s: Spec) {
	if l.count >= len(l.items) { return }
	l.items[l.count] = s
	l.count += 1
}

@(private = "package")
ZERO_SPEC :: Spec {
	kind  = .Const,
	value = {0, 1},
}

// The magnitude of `r` with the requested sign.
@(private = "package")
signed_rational :: proc(r: Rational, negative: bool) -> Rational {
	m := abs_rational(r)
	return negative ? negate_rational(m) : m
}

@(private = "package")
spec_negative :: proc(s: Spec) -> bool {
	return s.kind == .Node ? s.neg : rational_is_negative(s.value)
}

@(private = "package")
alg_side_specs :: proc(eq: ^Equation, side: Side) -> (out: Spec_List) {
	info := alg_analyze(eq, side)
	for t in info.items[:info.count] {
		switch t.kind {
		case .Const: if t.product {
					// "a × b" stays written out until Multiply_Constants evaluates it.
					spec_push(&out, Spec{kind = .Node, src = t.node, neg = t.neg})
				} else {
					spec_push(&out, Spec{kind = .Const, value = t.value})
				}
		case .Var: spec_push(&out, Spec{kind = .Var, value = t.value, name = t.name})
		case .Group, .Other: spec_push(&out, Spec{kind = .Node, src = t.node, neg = t.neg})
		}
	}
	return
}

// Copies a subtree as-is.
@(private = "package")
alg_copy :: proc(dst, src: ^Equation, id: Expr_Id) -> Expr_Id {
	switch n in alg_node(src, id) {
	case nil: return NO_EXPR
	case Num: return alg_new(dst, n)
	case Var: return alg_new(dst, n)
	case Bin:
		l := alg_copy(dst, src, n.left)
		r := alg_copy(dst, src, n.right)
		return alg_new(dst, Bin{n.op, l, r})
	}
	return NO_EXPR
}

// Copies a term so its OWN sign (leading coefficient) is `negative`.
@(private = "package")
alg_copy_signed :: proc(dst, src: ^Equation, id: Expr_Id, negative: bool) -> Expr_Id {
	switch n in alg_node(src, id) {
	case nil: return NO_EXPR
	case Num: return alg_new(dst, Num{signed_rational(n.value, negative)})
	case Var:
		v := alg_new(dst, n)
		if !negative { return v }
		return alg_new(dst, Bin{.Mul, alg_new(dst, Num{whole_rational(-1)}), v})
	case Bin:
		if n.op == .Mul {
			if a, ok := alg_node(src, n.left).(Num); ok {
				coef := alg_new(dst, Num{signed_rational(a.value, negative)})
				return alg_new(dst, Bin{.Mul, coef, alg_copy(dst, src, n.right)})
			}
		}
		whole := alg_copy(dst, src, id)
		if !negative { return whole }
		return alg_new(dst, Bin{.Mul, alg_new(dst, Num{whole_rational(-1)}), whole})
	}
	return NO_EXPR
}

@(private = "package")
alg_make_term :: proc(dst, src: ^Equation, s: Spec, intrinsic_neg: bool) -> Expr_Id {
	switch s.kind {
	case .Const: return alg_new(dst, Num{signed_rational(s.value, intrinsic_neg)})
	case .Var:
		v := alg_new(dst, Var{s.name != 0 ? s.name : 'x'})
		if abs_rational(s.value) == whole_rational(1) && !intrinsic_neg { return v }
		coef := alg_new(dst, Num{signed_rational(s.value, intrinsic_neg)})
		return alg_new(dst, Bin{.Mul, coef, v})
	case .Node: return alg_copy_signed(dst, src, s.src, intrinsic_neg)
	}
	return NO_EXPR
}

// Left-associative sum. The first term carries its own sign; later terms use Add / Sub.
@(private = "package")
alg_build_side :: proc(dst, src: ^Equation, specs: []Spec) -> Expr_Id {
	if len(specs) == 0 { return alg_new(dst, Num{whole_rational(0)}) }
	acc: Expr_Id
	for s, i in specs {
		neg := spec_negative(s)
		if i == 0 {
			acc = alg_make_term(dst, src, s, neg)
		} else {
			t := alg_make_term(dst, src, s, false)
			acc = alg_new(dst, Bin{neg ? .Sub : .Add, acc, t})
		}
	}
	return acc
}

@(private = "package")
alg_assemble :: proc(src: ^Equation, l, r: []Spec) -> (out: Equation, ok: bool) {
	out.lhs = alg_build_side(&out, src, l)
	out.rhs = src.rhs == NO_EXPR ? NO_EXPR : alg_build_side(&out, src, r) // expressions stay one-sided
	return out, !out.overflow
}

// Text of a standalone sum of specs ("−12 + 8").
@(private = "package")
alg_specs_text :: proc(src: ^Equation, specs: []Spec, w: ^engine.Writer) {
	tmp: Equation
	root := alg_build_side(&tmp, src, specs)
	alg_print_side(&tmp, root, w)
}

// Replaces all specs of `kind` with their sum, placed where the first one was.
// ok == false if the sum overflows.
@(private = "package")
alg_combine :: proc(specs: Spec_List, kind: Spec_Kind, name: u8) -> (out: Spec_List, ok: bool) {
	first := -1
	total := whole_rational(0)
	for i in 0 ..< specs.count {
		s := specs.items[i]
		if s.kind == kind {
			total = add_rational(total, s.value) or_return
			if first < 0 {
				first = out.count
				spec_push(&out, Spec{kind = kind, name = name}) // placeholder
			}
		} else {
			spec_push(&out, s)
		}
	}
	if first >= 0 {
		out.items[first].value = total
		if rational_is_zero(total) {
			for i in first ..< out.count - 1 { out.items[i] = out.items[i + 1] }
			out.count -= 1
		}
	}
	if out.count == 0 { spec_push(&out, ZERO_SPEC) }
	return out, true
}

// ok == false if scaling a bracketed term overflows.
@(private = "package")
alg_expand_group :: proc(eq: ^Equation, g: Term_Info) -> (out: Spec_List, ok: bool) {
	list: Sum_List
	alg_collect(eq, g.inner, false, &list)
	for t in list.items[:list.count] {
		ti := alg_classify(eq, t, false)
		v := multiply_rational(g.value, ti.value) or_return
		if rational_is_zero(v) { continue }
		if ti.kind == .Var {
			spec_push(&out, Spec{kind = .Var, value = v, name = ti.name})
		} else {
			spec_push(&out, Spec{kind = .Const, value = v})
		}
	}
	return out, true
}

// Sums the specs of `kind`. ok == false on overflow.
@(private = "package")
alg_sum_specs :: proc(specs: Spec_List, kind: Spec_Kind) -> (total: Rational, ok: bool) {
	total = whole_rational(0)
	for i in 0 ..< specs.count {
		s := specs.items[i]
		if s.kind == kind { total = add_rational(total, s.value) or_return }
	}
	return total, true
}

// Applies `m` WITHOUT checking that it is offered (callers check). `source`
// is left as it was: some moves rebuild the tree in place, so they work on a
// copy, and a caller may perform several moves on one equation.
@(private = "package")
alg_perform :: proc(source: ^Equation, m: Move) -> (out: Equation, ok: bool) {
	when ODIN_TEST { g_perform_calls += 1 }
	work := source^
	eq := &work
	name := alg_eq_name(eq)
	left, right := alg_side_specs(eq, .Left), alg_side_specs(eq, .Right)

	#partial switch m.kind {
	case .Distribute:
		specs := m.side == .Left ? &left : &right
		info := alg_analyze(eq, m.side)
		rebuilt: Spec_List
		for t, i in info.items[:info.count] {
			if t.node == m.target && t.kind == .Group {
				expanded := alg_expand_group(eq, t) or_return
				for e in expanded.items[:expanded.count] { spec_push(&rebuilt, e) }
			} else {
				spec_push(&rebuilt, specs.items[i])
			}
		}
		if rebuilt.count == 0 { spec_push(&rebuilt, ZERO_SPEC) }
		specs^ = rebuilt

	case .Multiply_Constants:
		specs := m.side == .Left ? &left : &right
		info := alg_analyze(eq, m.side)
		found := false
		for t, i in info.items[:info.count] {
			if t.node != m.target || !t.product { continue }
			specs.items[i] = Spec {
				kind  = .Const,
				value = t.value,
			}
			found = true
		}
		if !found { return eq^, false }

	case .Combine_Constants, .Combine_Like_Terms:
		specs := m.side == .Left ? &left : &right
		kind: Spec_Kind = m.kind == .Combine_Constants ? .Const : .Var
		specs^ = alg_combine(specs^, kind, name) or_return

	case .Add_To_Both, .Subtract_From_Both:
		extra := Spec {
			kind  = m.operand.has_var ? .Var : .Const,
			value = m.kind == .Add_To_Both ? m.operand.coef : negate_rational(m.operand.coef),
			name  = m.operand.has_var ? name : 0,
		}
		target_specs := m.side == .Left ? &left : &right
		other_specs := m.side == .Left ? &right : &left
		info := alg_analyze(eq, m.side)
		kept: Spec_List
		removed := false
		for t, i in info.items[:info.count] {
			if !removed && t.node == m.target {
				removed = true
				continue
			}
			spec_push(&kept, target_specs.items[i])
		}
		if !removed { return eq^, false }
		if kept.count == 0 { spec_push(&kept, ZERO_SPEC) }
		target_specs^ = kept

		merged := false
		for i in 0 ..< other_specs.count {
			if other_specs.items[i].kind != extra.kind { continue }
			other_specs.items[i].value = add_rational(
				other_specs.items[i].value,
				extra.value,
			) or_return
			if rational_is_zero(other_specs.items[i].value) {
				for j in i ..< other_specs.count - 1 { other_specs.items[j] = other_specs.items[j + 1] }
				other_specs.count -= 1
				if other_specs.count == 0 { spec_push(other_specs, ZERO_SPEC) }
			}
			merged = true
			break
		}
		if !merged {
			// "0 = 15 + 1/2x" − 1/2x → "−1/2x = 15", not "0 − 1/2x": a lone zero
			// beside a term is left with no move to clear it.
			only_zero :=
				other_specs.count == 1 &&
				other_specs.items[0].kind == .Const &&
				rational_is_zero(other_specs.items[0].value)
			if only_zero { other_specs.count = 0 }
			spec_push(other_specs, extra)
		}

	case .Swap_Sides:
		if eq.rhs == NO_EXPR { return eq^, false }
		out = eq^
		out.lhs, out.rhs = eq.rhs, eq.lhs
		return out, true

	case .Commute:
		root := m.side == .Left ? eq.lhs : eq.rhs
		chain_root := alg_commute_chain_root(eq, root, m.target)
		if chain_root == NO_EXPR { return eq^, false }
		pair_index := 0
		if !alg_commute_chain_ordinal(eq, chain_root, m.target, &pair_index) { return eq^, false }
		return eq^, alg_swap_commute_pair(eq, m.side, chain_root, pair_index)

	case .Apply_Function: return eq^, false

	case .Multiply_Both:
		// "ax = c" × k → "(a·k)x = c·k"; offered as "−x = c" × −1, which isolates x.
		k := m.operand.coef
		a := alg_sum_specs(left, .Var) or_return
		c := alg_sum_specs(right, .Const) or_return
		left = {}
		spec_push(&left, Spec{kind = .Var, value = multiply_rational(a, k) or_return, name = name})
		right = {}
		spec_push(&right, Spec{kind = .Const, value = multiply_rational(c, k) or_return})

	case .Divide_Both:
		a := m.operand.coef
		if rational_is_zero(a) { return eq^, false }
		c := alg_sum_specs(right, .Const) or_return
		left = {}
		spec_push(&left, Spec{kind = .Var, value = whole_rational(1), name = name})
		right = {}
		spec_push(&right, Spec{kind = .Const, value = divide_rational(c, a) or_return})
	}
	return alg_assemble(eq, left.items[:left.count], right.items[:right.count])
}

// Every move performs exactly one step; balance moves touch only their target and one like term.
// ok == false (and the input unchanged) if `m` is not offered for `eq`.
apply_move :: proc(eq: Equation, m: Move) -> (result: Equation, ok: bool) {
	eq := eq
	all := alg_all_moves(&eq)
	if !alg_is_offered(&eq, &all, m) { return eq, false }
	out, built := alg_perform(&eq, m)
	if !built { return eq, false }
	return out, true
}

// Whether apply_move accepts `m` on `eq`, given `all` (alg_all_moves of
// `eq`): a move it offers, or a balance or commute a tile anchors.
@(private = "package")
alg_is_offered :: proc(eq: ^Equation, all: ^Move_List, m: Move) -> bool {
	for c in all.items[:all.count] {
		if c == m { return true }
	}
	return alg_is_contextual_balance_move(eq, m) || alg_is_contextual_commute_move(eq, m)
}

@(private = "package")
alg_is_contextual_balance_move :: proc(eq: ^Equation, m: Move) -> bool {
	if m.kind != .Add_To_Both && m.kind != .Subtract_From_Both { return false }
	if eq.rhs == NO_EXPR { return false } 	// an expression has no sides to balance
	if m.target == NO_EXPR || rational_is_negative(m.operand.coef) { return false }
	info := alg_analyze(eq, m.side)
	for t in info.items[:info.count] {
		if t.node != m.target || (t.kind != .Var && t.kind != .Const) { continue }
		if m.operand.has_var != (t.kind == .Var) || m.operand.coef != abs_rational(t.value) {
			return false
		}
		if rational_is_negative(t.value) && m.kind != .Add_To_Both { return false }
		if rational_is_positive(t.value) && m.kind != .Subtract_From_Both { return false }
		return true
	}
	return false
}
