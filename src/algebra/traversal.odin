package algebra

@(private = "package")
alg_node :: proc(eq: ^Equation, id: Expr_Id) -> Expr_Node {
	if id < 0 || int(id) >= eq.count { return nil }
	return eq.nodes[id]
}

@(private = "package")
alg_new :: proc(eq: ^Equation, n: Expr_Node) -> Expr_Id {
	if eq.count >= MAX_NODES {
		eq.overflow = true
		return NO_EXPR
	}
	eq.nodes[eq.count] = n
	eq.count += 1
	return Expr_Id(eq.count - 1)
}

// The letter `eq` uses for its variable; ok == false when it has none.
variable_name :: proc(eq: Equation) -> (name: u8, ok: bool) {
	for i in 0 ..< eq.count {
		if v, is_var := eq.nodes[i].(Var); is_var { return v.name, true }
	}
	return 0, false
}

@(private = "package")
alg_eq_name :: proc(eq: ^Equation) -> u8 {
	for i in 0 ..< eq.count {
		if v, ok := eq.nodes[i].(Var); ok { return v.name }
	}
	return 'x'
}

// ---- Additive-term flattening -----------------------------------------------------

@(private = "package")
Sum_Term :: struct {
	node: Expr_Id,
	neg:  bool, // sign contributed by the surrounding − operators
}

@(private = "package")
Sum_List :: struct {
	items:    [MAX_TERMS]Sum_Term,
	count:    int,
	overflow: bool,
}

@(private = "package")
alg_collect :: proc(eq: ^Equation, id: Expr_Id, neg: bool, out: ^Sum_List) {
	if b, ok := alg_node(eq, id).(Bin); ok && b.op != .Mul {
		alg_collect(eq, b.left, neg, out)
		alg_collect(eq, b.right, b.op == .Sub ? !neg : neg, out)
		return
	}
	if out.count >= MAX_TERMS {
		out.overflow = true
		return
	}
	out.items[out.count] = {id, neg}
	out.count += 1
}

// A negative number / negative leading coefficient carries its own sign.
@(private = "package")
alg_intrinsic_neg :: proc(eq: ^Equation, id: Expr_Id) -> bool {
	#partial switch n in alg_node(eq, id) {
	case Num: return rational_is_negative(n.value)
	case Bin: if n.op == .Mul {
				if a, ok := alg_node(eq, n.left).(Num); ok { return rational_is_negative(a.value) }
			}
	}
	return false
}

// How a product is written, shared by the printer and the tokenizer.
//   A leading coefficient of 1 is not written before a factor that is not a
//   number and not negative: "−x × 3", "x", "(x + 2)".
//   A factor after the first that is negative is written in brackets: "(−3)".
//   " × " joins a factor to the one before it when it is written starting
//   with a digit or a negative bracket ("2 × 3 × 4", "x × 3", "2 × (−3)");
//   other factors are written side by side ("3x", "2(x + 1)", "2 × 3x").
@(private = "package")
alg_unit_coefficient :: proc(eq: ^Equation, coefficient: Num, factor: Expr_Id) -> bool {
	_, number := alg_node(eq, factor).(Num)
	return(
		abs_rational(coefficient.value) == whole_rational(1) &&
		!number &&
		!alg_intrinsic_neg(eq, factor) \
	)
}

// Whether factor `id`, written after another factor, takes " × " before it.
@(private = "package")
alg_factor_needs_times :: proc(eq: ^Equation, id: Expr_Id) -> bool {
	if alg_intrinsic_neg(eq, id) { return true } 	// "(−3)", "(−3x)"
	switch n in alg_node(eq, id) {
	case nil, Var: return false
	case Num: return true
	case Bin:
		if n.op != .Mul { return false } 	// "(x + 1)"
		if a, ok := alg_node(eq, n.left).(Num); ok {
			if alg_unit_coefficient(eq, a, n.right) { return alg_factor_needs_times(eq, n.right) }
			return true
		}
		return alg_factor_needs_times(eq, n.left)
	}
	return false
}

@(private = "package")
alg_term_negative :: proc(eq: ^Equation, t: Sum_Term) -> bool {
	return t.neg != alg_intrinsic_neg(eq, t.node)
}
