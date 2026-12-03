package algebra

// ============================================================================
// Completion rule
// ============================================================================

// Equation target "x = k": the variable alone on the LEFT, a number equal to k on
// the right. Expression target "k": the expression is that single number.
is_solved :: proc(eq: Equation, target: Equation) -> bool {
	eq, target := eq, target
	if eq.count == 0 || target.count == 0 { return false }
	if target.rhs == NO_EXPR {
		if eq.rhs != NO_EXPR { return false }
		value, v_ok := alg_node(&eq, eq.lhs).(Num)
		want, w_ok := alg_node(&target, target.lhs).(Num)
		return v_ok && w_ok && value.value == want.value
	}

	lv, l_ok := alg_node(&eq, eq.lhs).(Var)
	rv, r_ok := alg_node(&eq, eq.rhs).(Num)
	tl, tl_ok := alg_node(&target, target.lhs).(Var)
	tr, tr_ok := alg_node(&target, target.rhs).(Num)
	if !(l_ok && r_ok && tl_ok && tr_ok) { return false }
	return lv.name == tl.name && rv.value == tr.value
}
