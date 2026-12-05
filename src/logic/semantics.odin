package logic

// The variables `f` mentions. Empty for an empty formula.
variables :: proc(f: Formula) -> Var_Set {
	f := f
	if !has_node(&f, f.root) { return {} }
	return node_variables(&f, f.root, 0)
}

// The truth value of `f` when exactly the variables in `true_vars` are true.
// An empty formula evaluates to false.
evaluate :: proc(f: Formula, true_vars: Var_Set) -> bool {
	f := f
	if !has_node(&f, f.root) { return false }
	return eval_node(&f, f.root, true_vars, 0)
}

// Whether `a` and `b` agree on every assignment of their combined variables
// (at most 2 × MAX_VARIABLES letters, so at most 4096 rows). A variable that
// only one side mentions still counts: p ∨ ¬p and ⊤ are equivalent, p and ⊤
// are not. Two empty formulas are not equivalent to anything.
check_equivalence :: proc(a, b: Formula) -> Equivalence_Check {
	a, b := a, b
	if !has_node(&a, a.root) || !has_node(&b, b.root) { return {} }
	letters: [26]rune
	n := 0
	for letter in node_variables(&a, a.root, 0) + node_variables(&b, b.root, 0) {
		letters[n] = letter // bit_set iteration runs in ascending order
		n += 1
	}
	// Formulas from parse_formula never get here; a hand-built one might.
	if n > 2 * MAX_VARIABLES { return {} }
	for row in 0 ..< 1 << uint(n) {
		true_vars: Var_Set
		for i in 0 ..< n {
			// The first letter is the most significant bit: false before true,
			// the last letter changing fastest.
			if row & (1 << uint(n - 1 - i)) != 0 { true_vars += {letters[i]} }
		}
		if eval_node(&a, a.root, true_vars, 0) != eval_node(&b, b.root, true_vars, 0) {
			return {equivalent = false, counterexample = true_vars}
		}
	}
	return {equivalent = true}
}

// Recursion stops at MAX_NODES levels: a well-formed tree is never deeper than
// its node count, so only a hand-built cycle reaches it.
@(private = "file")
node_variables :: proc(f: ^Formula, id: Formula_Id, depth: int) -> Var_Set {
	if !has_node(f, id) || depth > MAX_NODES { return {} }
	switch n in f.nodes[id] {
	case Var: return {rune(n.name)}
	case Const: return {}
	case Not: return node_variables(f, n.operand, depth + 1)
	case Bin: return node_variables(f, n.left, depth + 1) + node_variables(f, n.right, depth + 1)
	}
	return {}
}

@(private = "file")
eval_node :: proc(f: ^Formula, id: Formula_Id, true_vars: Var_Set, depth: int) -> bool {
	if !has_node(f, id) || depth > MAX_NODES { return false }
	switch n in f.nodes[id] {
	case Var: return rune(n.name) in true_vars
	case Const: return n.value
	case Not: return !eval_node(f, n.operand, true_vars, depth + 1)
	case Bin:
		l := eval_node(f, n.left, true_vars, depth + 1)
		r := eval_node(f, n.right, true_vars, depth + 1)
		switch n.op {
		case .And: return l && r
		case .Or: return l || r
		case .Implies: return !l || r
		case .Iff: return l == r
		}
	}
	return false
}
