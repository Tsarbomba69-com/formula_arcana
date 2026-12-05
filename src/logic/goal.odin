package logic

// A LOGIC puzzle is an authored start and goal: "rewrite ¬(p ∧ q) into
// ¬p ∨ ¬q". Unlike ALGEBRA (whose goal x = k is inferred), there is no single
// natural "solved form" for a formula, so the goal is written down and the
// engine checks that the pair makes sense.

// Whether two formulas are the same tree: the same connectives, operands and
// grouping, wherever their nodes sit in the arena. Not semantic: p ∧ q and
// q ∧ p are different formulas (equivalent ones).
same_formula :: proc(a, b: Formula) -> bool {

	a, b := a, b
	if !has_node(&a, a.root) || !has_node(&b, b.root) { return false }
	return same_node(&a, a.root, &b, b.root, 0)
}

// The completion rule: the player's formula IS the goal (same_formula), not
// merely equivalent to it. Every legal move keeps equivalence, so being
// equivalent proves nothing; reaching the goal's exact shape is the puzzle.
is_solved :: proc(f, goal: Formula) -> bool {
	return same_formula(f, goal)
}

// Checks an authored start / goal pair, for the puzzle catalog's tests.
validate_puzzle :: proc(start, goal: Formula) -> Puzzle_Error {
	start, goal := start, goal
	if !has_node(&start, start.root) || !has_node(&goal, goal.root) { return .Empty }
	if same_formula(start, goal) { return .Already_Solved }
	if !check_equivalence(start, goal).equivalent { return .Not_Equivalent }
	return .None
}

// Shared with moves.odin: laws whose shape repeats an operand compare with it.
@(private = "package")
same_node :: proc(a: ^Formula, ai: Formula_Id, b: ^Formula, bi: Formula_Id, depth: int) -> bool {
	if !has_node(a, ai) || !has_node(b, bi) || depth > MAX_NODES { return false }
	switch x in a.nodes[ai] {
	case Var:
		y, ok := b.nodes[bi].(Var)
		return ok && x.name == y.name
	case Const:
		y, ok := b.nodes[bi].(Const)
		return ok && x.value == y.value
	case Not:
		y, ok := b.nodes[bi].(Not)
		return ok && same_node(a, x.operand, b, y.operand, depth + 1)
	case Bin:
		y, ok := b.nodes[bi].(Bin)
		return(
			ok &&
			x.op == y.op &&
			same_node(a, x.left, b, y.left, depth + 1) &&
			same_node(a, x.right, b, y.right, depth + 1) \
		)
	}
	return false
}
