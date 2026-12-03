package algebra

Solver_Status :: enum {
	Solved,
	Search_Not_Implemented,
}

Solver_Result :: struct {
	status: Solver_Status,
	moves:  Move_List,
}

// solve reports an equation that already meets its target. Planning rewrite
// sequences is intentionally left for a later implementation.
solve :: proc(start, target: Equation) -> Solver_Result {
	if is_solved(start, target) {
		return {status = .Solved}
	}
	return {status = .Search_Not_Implemented}
}

// The target state of a puzzle start, inferred exactly:
//   equation   → "x = value": both sides reduced to a·x + b (brackets expanded) and solved.
//   expression → "value": the single number it evaluates to.
// ok == false when the engine does not understand a term, an equation has no
// variable or no unique solution (0x = c), an expression has a variable, or the
// arithmetic overflows.
infer_target :: proc(start: Equation) -> (target: Equation, ok: bool) {
	eq := start
	if eq.count == 0 || eq.overflow { return }
	name: u8
	coef, constant: [2]Rational
	for side in Side {
		info := alg_analyze(&eq, side)
		if !info.ok { return }
		coef[side], constant[side] = whole_rational(0), whole_rational(0)
		specs: Spec_List
		for t in info.items[:info.count] {
			switch t.kind {
			case .Const: spec_push(&specs, Spec{kind = .Const, value = t.value})
			case .Var: spec_push(&specs, Spec{kind = .Var, value = t.value, name = t.name})
			case .Group:
				expanded := alg_expand_group(&eq, t) or_return
				for e in expanded.items[:expanded.count] { spec_push(&specs, e) }
			case .Other: return
			}
		}
		for s in specs.items[:specs.count] {
			if s.kind == .Var {
				if name != 0 && name != s.name { return }
				name = s.name
			}
		}
		coef[side] = alg_sum_specs(specs, .Var) or_return
		constant[side] = alg_sum_specs(specs, .Const) or_return
	}
	if start.rhs == NO_EXPR {
		if name != 0 { return } 	// expressions are pure arithmetic
		value := [1]Spec{{kind = .Const, value = constant[Side.Left]}}
		return alg_assemble(&eq, value[:], nil)
	}
	if name == 0 { return }

	// a_l·x + b_l = a_r·x + b_r  →  x = (b_r − b_l) / (a_l − a_r)
	a := subtract_rational(coef[Side.Left], coef[Side.Right]) or_return
	if rational_is_zero(a) { return }
	b := subtract_rational(constant[Side.Right], constant[Side.Left]) or_return
	value := divide_rational(b, a) or_return

	left := [1]Spec{{kind = .Var, value = whole_rational(1), name = name}}
	right := [1]Spec{{kind = .Const, value = value}}
	return alg_assemble(&eq, left[:], right[:])
}
