package logic

// Each law is matched in one place (match_move), so what valid_moves offers,
// what apply_move accepts and what describe_move shows can't disagree.

// The moves the player can make at the subformula `at`: every rule and
// direction whose shape matches there, in Rule order, Forward before Backward.
// Empty when `at` is not a node of `f`.
//
// Shapes, per law (a, b, c stand for any subformulas):
//   Double_Negation  Forward: ¬¬a.  Backward: any subformula (it gains ¬¬).
//   De_Morgan        Forward: ¬(a ∧ b) or ¬(a ∨ b).  Backward: ¬a ∨ ¬b or ¬a ∧ ¬b.
//   Implication      Forward: a → b.  Backward: ¬a ∨ b.
//   Contraposition   Forward: a → b.  Backward: ¬b → ¬a.
//   Biconditional    Forward: a ↔ b.  Backward: (a → b) ∧ (b → a), where the
//                    two implications mirror each other exactly (same_formula).
//   Commutation      Forward only, as it is its own inverse: a ∧ b, a ∨ b, a ↔ b.
//   Association      Forward: (a ∧ b) ∧ c, or the same with ∨.
//                    Backward: a ∧ (b ∧ c), or the same with ∨.
//   Distribution     Forward: a ∧ (b ∨ c) or a ∨ (b ∧ c).
//                    Backward: a ∧ b ∨ a ∧ c or (a ∨ b) ∧ (a ∨ c), where both
//                    a's are the same formula. The shared part is on the left;
//                    commute first to factor out a right-hand one.
//
// The simplifying laws are Forward only. Their constant, repeated or negated
// part is on the right, like the shared part above (commute it there first):
//   Identity           a ∧ ⊤ or a ∨ ⊥.
//   Domination         a ∧ ⊥ or a ∨ ⊤.
//   Complement         a ∧ ¬a or a ∨ ¬a, both a's the same formula.
//   Idempotence        a ∧ a or a ∨ a, both a's the same formula.
//   Absorption         a ∧ (a ∨ b) or a ∨ a ∧ b, both a's the same formula.
//   Constant_Negation  ¬⊤ or ¬⊥.
valid_moves :: proc(f: Formula, at: Formula_Id) -> (list: Move_List) {
	f := f
	for rule in Rule {
		for direction in Direction {
			m := Move {
				rule      = rule,
				direction = direction,
				at        = at,
			}
			if _, ok := match_move(&f, m); ok && list.count < MAX_MOVES {
				list.items[list.count] = m
				list.count += 1
			}
		}
	}
	return
}

// Applies `m` and returns the rewritten formula. Only the subformula at m.at
// changes; the rest of the tree is kept as it was. The result's arena is
// rebuilt compactly, so node ids differ from the input's: Move_Result.at says
// where the rewritten part ended up.
// A move valid_moves would not offer is refused with .Not_Applicable.
apply_move :: proc(f: Formula, m: Move) -> Move_Result {
	f := f
	refused := Move_Result {
		formula = f,
		at      = m.at,
		error   = .Not_Applicable,
	}
	parts, ok := match_move(&f, m)
	if !ok { return refused }
	b := Builder {
		src  = &f,
		move = m,
		at   = NO_FORMULA,
	}
	root := rebuild(&b, f.root, &parts, 0)
	if b.overflow {
		refused.error = .Too_Many_Nodes
		return refused
	}
	if b.at == NO_FORMULA { return refused } 	// m.at is not reachable from the root
	b.out.root = root
	return {formula = b.out, at = b.at, error = .None}
}

// The rule's name and the case of its law that `m` uses, for the move card.
// The zero value when `m` is not applicable to `f`. Laws are written with
// a, b, c, exactly as in the Rule comments in types.odin.
describe_move :: proc(f: Formula, m: Move) -> Move_View {
	f := f
	parts, ok := match_move(&f, m)
	if !ok { return {} }
	return {name = RULE_NAMES[m.rule], law = law_text(m.rule, parts)}
}

// Whether `rule` is a simplifying law: Forward only, and its result always has
// fewer nodes than what it replaces. Such a move is undone with Undo, as no
// move can rebuild what it removed.
simplifies :: proc(rule: Rule) -> bool {
	switch rule {
	case .Identity, .Domination, .Complement, .Idempotence, .Absorption, .Constant_Negation:
		return true
	case .Double_Negation,
		 .De_Morgan,
		 .Implication,
		 .Contraposition,
		 .Biconditional,
		 .Commutation,
		 .Association,
		 .Distribution:
		return false
	}
	return false
}

// ---- Matching --------------------------------------------------------------

// The pieces of the law's matched side, as ids in the source formula.
@(private = "file")
Parts :: struct {
	a, b, c: Formula_Id,
	// The connective that picks the law's case: the outer connective of the
	// law's LEFT side (De Morgan: the one under ¬). Unused by single-case laws.
	op:      Connective,
	// The constant in the law: Domination's ⊥ / ⊤, Constant_Negation's
	// negated constant.
	value:   bool,
}

@(private = "file")
dual :: proc(op: Connective) -> Connective {
	return op == .And ? .Or : .And // only called for ∧ / ∨
}

@(private = "file")
is_and_or :: proc(op: Connective) -> bool {
	return op == .And || op == .Or
}

// Whether `m.rule` in `m.direction` matches at m.at, and its pieces if so.
@(private = "file")
match_move :: proc(f: ^Formula, m: Move) -> (p: Parts, ok: bool) {
	if !has_node(f, m.at) { return }
	node := f.nodes[m.at]
	forward := m.direction == .Forward
	switch m.rule {
	case .Double_Negation:
		if !forward { return {a = m.at}, true }
		outer := node.(Not) or_return
		inner := f.nodes[outer.operand].(Not) or_return
		return {a = inner.operand}, true

	case .De_Morgan:
		if forward {
			neg := node.(Not) or_return
			bin := f.nodes[neg.operand].(Bin) or_return
			if !is_and_or(bin.op) { return }
			return {a = bin.left, b = bin.right, op = bin.op}, true
		}
		bin := node.(Bin) or_return
		if !is_and_or(bin.op) { return }
		left := f.nodes[bin.left].(Not) or_return
		right := f.nodes[bin.right].(Not) or_return
		return {a = left.operand, b = right.operand, op = dual(bin.op)}, true

	case .Implication:
		bin := node.(Bin) or_return
		if forward {
			if bin.op != .Implies { return }
			return {a = bin.left, b = bin.right}, true
		}
		if bin.op != .Or { return }
		left := f.nodes[bin.left].(Not) or_return
		return {a = left.operand, b = bin.right}, true

	case .Contraposition:
		bin := node.(Bin) or_return
		if bin.op != .Implies { return }
		if forward { return {a = bin.left, b = bin.right}, true }
		left := f.nodes[bin.left].(Not) or_return // ¬b
		right := f.nodes[bin.right].(Not) or_return // ¬a
		return {a = right.operand, b = left.operand}, true

	case .Biconditional:
		bin := node.(Bin) or_return
		if forward {
			if bin.op != .Iff { return }
			return {a = bin.left, b = bin.right}, true
		}
		if bin.op != .And { return }
		there := f.nodes[bin.left].(Bin) or_return // a → b
		back := f.nodes[bin.right].(Bin) or_return // b → a
		if there.op != .Implies || back.op != .Implies { return }
		if !same_node(f, there.left, f, back.right, 0) { return }
		if !same_node(f, there.right, f, back.left, 0) { return }
		return {a = there.left, b = there.right}, true

	case .Commutation:
		if !forward { return } 	// its own inverse: Forward covers both ways
		bin := node.(Bin) or_return
		if bin.op == .Implies { return }
		return {a = bin.left, b = bin.right, op = bin.op}, true

	case .Association:
		bin := node.(Bin) or_return
		if !is_and_or(bin.op) { return }
		if forward {
			inner := f.nodes[bin.left].(Bin) or_return // (a ∘ b) ∘ c
			if inner.op != bin.op { return }
			return {a = inner.left, b = inner.right, c = bin.right, op = bin.op}, true
		}
		inner := f.nodes[bin.right].(Bin) or_return // a ∘ (b ∘ c)
		if inner.op != bin.op { return }
		return {a = bin.left, b = inner.left, c = inner.right, op = bin.op}, true

	case .Distribution:
		bin := node.(Bin) or_return
		if !is_and_or(bin.op) { return }
		if forward {
			inner := f.nodes[bin.right].(Bin) or_return // a ∘ (b • c)
			if inner.op != dual(bin.op) { return }
			return {a = bin.left, b = inner.left, c = inner.right, op = bin.op}, true
		}
		left := f.nodes[bin.left].(Bin) or_return // a • b ∘ a • c
		right := f.nodes[bin.right].(Bin) or_return
		if left.op != dual(bin.op) || right.op != left.op { return }
		if !same_node(f, left.left, f, right.left, 0) { return }
		return {a = left.left, b = left.right, c = right.right, op = left.op}, true

	case .Identity, .Domination:
		// a ∧ ⊤ / a ∨ ⊥ (identity), a ∧ ⊥ / a ∨ ⊤ (domination)
		if !forward { return } 	// simplifying laws run Forward only
		bin := node.(Bin) or_return
		if !is_and_or(bin.op) { return }
		constant := f.nodes[bin.right].(Const) or_return
		// The neutral constant is ⊤ for ∧ and ⊥ for ∨; the other dominates.
		neutral := constant.value == (bin.op == .And)
		if neutral != (m.rule == .Identity) { return }
		return {a = bin.left, op = bin.op, value = constant.value}, true

	case .Complement, .Idempotence:
		// a ∧ ¬a / a ∨ ¬a (complement), a ∧ a / a ∨ a (idempotence)
		if !forward { return }
		bin := node.(Bin) or_return
		if !is_and_or(bin.op) { return }
		other := bin.right
		if m.rule == .Complement {
			neg := f.nodes[bin.right].(Not) or_return
			other = neg.operand
		}
		if !same_node(f, bin.left, f, other, 0) { return }
		return {a = bin.left, op = bin.op}, true

	case .Absorption:
		// a ∧ (a ∨ b), a ∨ a ∧ b
		if !forward { return }
		bin := node.(Bin) or_return
		if !is_and_or(bin.op) { return }
		inner := f.nodes[bin.right].(Bin) or_return
		if inner.op != dual(bin.op) { return }
		if !same_node(f, bin.left, f, inner.left, 0) { return }
		return {a = bin.left, b = inner.right, op = bin.op}, true

	case .Constant_Negation:
		// ¬⊤, ¬⊥
		if !forward { return }
		neg := node.(Not) or_return
		constant := f.nodes[neg.operand].(Const) or_return
		return {value = constant.value}, true
	}
	return
}

// ---- Rebuilding ------------------------------------------------------------

@(private = "file")
Builder :: struct {
	src:      ^Formula,
	move:     Move,
	out:      Formula,
	at:       Formula_Id, // where the rewritten part landed in `out`
	overflow: bool,
}

@(private = "file")
emit :: proc(b: ^Builder, n: Formula_Node) -> Formula_Id {
	if b.out.count >= MAX_NODES {
		b.overflow = true
		return NO_FORMULA
	}
	id := Formula_Id(b.out.count)
	b.out.nodes[id] = n
	b.out.count += 1
	return id
}

@(private = "file")
emit_not :: proc(b: ^Builder, operand: Formula_Id) -> Formula_Id {
	return emit(b, Not{operand = operand})
}

@(private = "file")
emit_bin :: proc(b: ^Builder, op: Connective, left, right: Formula_Id) -> Formula_Id {
	return emit(b, Bin{op = op, left = left, right = right})
}

// Copies the source subtree at `id` unchanged, children before parents.
@(private = "file")
copy_tree :: proc(b: ^Builder, id: Formula_Id, depth: int) -> Formula_Id {
	if b.overflow || !has_node(b.src, id) || depth > MAX_NODES { return NO_FORMULA }
	switch n in b.src.nodes[id] {
	case Var, Const: return emit(b, n)
	case Not: return emit_not(b, copy_tree(b, n.operand, depth + 1))
	case Bin:
		left := copy_tree(b, n.left, depth + 1)
		right := copy_tree(b, n.right, depth + 1)
		return emit_bin(b, n.op, left, right)
	}
	return NO_FORMULA
}

// Copies the whole source tree, putting the law's other side in place of the
// node at move.at.
@(private = "file")
rebuild :: proc(b: ^Builder, id: Formula_Id, p: ^Parts, depth: int) -> Formula_Id {
	if b.overflow || !has_node(b.src, id) || depth > MAX_NODES { return NO_FORMULA }
	if id == b.move.at {
		b.at = rewritten(b, p)
		return b.at
	}
	switch n in b.src.nodes[id] {
	case Var, Const: return emit(b, n)
	case Not: return emit_not(b, rebuild(b, n.operand, p, depth + 1))
	case Bin:
		left := rebuild(b, n.left, p, depth + 1)
		right := rebuild(b, n.right, p, depth + 1)
		return emit_bin(b, n.op, left, right)
	}
	return NO_FORMULA
}

// The law's other side, built from the matched pieces.
@(private = "file")
rewritten :: proc(b: ^Builder, p: ^Parts) -> Formula_Id {
	forward := b.move.direction == .Forward
	a :: proc(b: ^Builder, p: ^Parts) -> Formula_Id { return copy_tree(b, p.a, 0) }
	switch b.move.rule {
	case .Double_Negation:
		// ¬¬a ≡ a
		if forward { return a(b, p) }
		return emit_not(b, emit_not(b, a(b, p)))

	case .De_Morgan:
		// ¬(a ∘ b) ≡ ¬a • ¬b, with • the dual of ∘
		if forward {
			left := emit_not(b, a(b, p))
			right := emit_not(b, copy_tree(b, p.b, 0))
			return emit_bin(b, dual(p.op), left, right)
		}
		inner := emit_bin(b, p.op, a(b, p), copy_tree(b, p.b, 0))
		return emit_not(b, inner)

	case .Implication:
		// a → b ≡ ¬a ∨ b
		if forward { return emit_bin(b, .Or, emit_not(b, a(b, p)), copy_tree(b, p.b, 0)) }
		return emit_bin(b, .Implies, a(b, p), copy_tree(b, p.b, 0))

	case .Contraposition:
		// a → b ≡ ¬b → ¬a
		if forward {
			left := emit_not(b, copy_tree(b, p.b, 0))
			return emit_bin(b, .Implies, left, emit_not(b, a(b, p)))
		}
		return emit_bin(b, .Implies, a(b, p), copy_tree(b, p.b, 0))

	case .Biconditional:
		// a ↔ b ≡ (a → b) ∧ (b → a)
		if forward {
			there := emit_bin(b, .Implies, a(b, p), copy_tree(b, p.b, 0))
			back := emit_bin(b, .Implies, copy_tree(b, p.b, 0), a(b, p))
			return emit_bin(b, .And, there, back)
		}
		return emit_bin(b, .Iff, a(b, p), copy_tree(b, p.b, 0))

	case .Commutation:
		// a ∘ b ≡ b ∘ a
		right := copy_tree(b, p.b, 0)
		return emit_bin(b, p.op, right, a(b, p))

	case .Association:
		// (a ∘ b) ∘ c ≡ a ∘ (b ∘ c)
		if forward {
			left := a(b, p)
			inner := emit_bin(b, p.op, copy_tree(b, p.b, 0), copy_tree(b, p.c, 0))
			return emit_bin(b, p.op, left, inner)
		}
		inner := emit_bin(b, p.op, a(b, p), copy_tree(b, p.b, 0))
		return emit_bin(b, p.op, inner, copy_tree(b, p.c, 0))

	case .Distribution:
		// a ∘ (b • c) ≡ a ∘ b • a ∘ c, with • the dual of ∘
		if forward {
			left := emit_bin(b, p.op, a(b, p), copy_tree(b, p.b, 0))
			right := emit_bin(b, p.op, a(b, p), copy_tree(b, p.c, 0))
			return emit_bin(b, dual(p.op), left, right)
		}
		inner := emit_bin(b, dual(p.op), copy_tree(b, p.b, 0), copy_tree(b, p.c, 0))
		return emit_bin(b, p.op, a(b, p), inner)

	case .Identity, .Idempotence, .Absorption: // a ∧ ⊤ ≡ a, a ∧ a ≡ a, a ∧ (a ∨ b) ≡ a, and their ∨ cases
			return a(b, p)
	case .Domination: // a ∧ ⊥ ≡ ⊥, a ∨ ⊤ ≡ ⊤: the dominating constant is what remains
			return emit(b, Const{value = p.value})
	case .Complement: // a ∨ ¬a ≡ ⊤, a ∧ ¬a ≡ ⊥
			return emit(b, Const{value = p.op == .Or})
	case .Constant_Negation: // ¬⊤ ≡ ⊥, ¬⊥ ≡ ⊤
			return emit(b, Const{value = !p.value})
	}
	return NO_FORMULA
}

// ---- Move cards ------------------------------------------------------------

@(private = "file")
RULE_NAMES := [Rule]string {
	.Double_Negation   = "Double negation",
	.De_Morgan         = "De Morgan's law",
	.Implication       = "Implication",
	.Contraposition    = "Contraposition",
	.Biconditional     = "Biconditional",
	.Commutation       = "Commutation",
	.Association       = "Association",
	.Distribution      = "Distribution",
	.Identity          = "Identity",
	.Domination        = "Domination",
	.Complement        = "Complement",
	.Idempotence       = "Idempotence",
	.Absorption        = "Absorption",
	.Constant_Negation = "Constant negation",
}

// The law as written, left ≡ right; the matched parts pick the case of a
// multi-case law.
@(private = "file")
law_text :: proc(rule: Rule, p: Parts) -> string {
	op := p.op
	switch rule {
	case .Double_Negation: return "¬¬a ≡ a"
	case .De_Morgan:
		return op == .And ? "¬(a ∧ b) ≡ ¬a ∨ ¬b" : "¬(a ∨ b) ≡ ¬a ∧ ¬b"
	case .Implication: return "a → b ≡ ¬a ∨ b"
	case .Contraposition: return "a → b ≡ ¬b → ¬a"
	case .Biconditional: return "a ↔ b ≡ (a → b) ∧ (b → a)"
	case .Commutation: #partial switch op {
			case .And: return "a ∧ b ≡ b ∧ a"
			case .Or: return "a ∨ b ≡ b ∨ a"
			case .Iff: return "a ↔ b ≡ b ↔ a"
			}
	case .Association:
		return(
				op == .And ? "(a ∧ b) ∧ c ≡ a ∧ (b ∧ c)" : "(a ∨ b) ∨ c ≡ a ∨ (b ∨ c)" \
			)
	case .Distribution:
		return(
				op == .And ? "a ∧ (b ∨ c) ≡ a ∧ b ∨ a ∧ c" : "a ∨ b ∧ c ≡ (a ∨ b) ∧ (a ∨ c)" \
			)
	case .Identity: return op == .And ? "a ∧ ⊤ ≡ a" : "a ∨ ⊥ ≡ a"
	case .Domination: return op == .And ? "a ∧ ⊥ ≡ ⊥" : "a ∨ ⊤ ≡ ⊤"
	case .Complement: return op == .And ? "a ∧ ¬a ≡ ⊥" : "a ∨ ¬a ≡ ⊤"
	case .Idempotence: return op == .And ? "a ∧ a ≡ a" : "a ∨ a ≡ a"
	case .Absorption: return op == .And ? "a ∧ (a ∨ b) ≡ a" : "a ∨ a ∧ b ≡ a"
	case .Constant_Negation: return p.value ? "¬⊤ ≡ ⊥" : "¬⊥ ≡ ⊤"
	}
	return ""
}
