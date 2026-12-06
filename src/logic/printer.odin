package logic

// Writes `f` into `buf` in canonical form and returns the written part:
//   - Unicode connectives (¬ ∧ ∨ → ↔ ⊤ ⊥), one space around each binary one,
//     none after ¬: "¬p ∨ ¬q".
//   - Only the brackets the tree needs, given the binding rules in types.odin:
//     a bracket that the reading order already implies is dropped
//     ("(p ∧ q) ∧ r" prints "p ∧ q ∧ r"), and one that changes the grouping is
//     kept ("p ∧ (q ∧ r)"), so a regrouping is visible to the player.
// So parse(format(f)) rebuilds the same tree, and format(parse(s)) is s in
// canonical form. Returns "" for an empty formula, or when `buf` is too small.
format_formula :: proc(f: Formula, buf: []u8) -> string {
	f := f
	if !has_node(&f, f.root) { return "" }
	w := Writer {
		buf = buf,
	}
	write_node(&w, &f, f.root, 0)
	if w.overflow || w.broken { return "" }
	return string(buf[:w.len])
}

@(private = "package")
Writer :: struct {
	buf:      []u8,
	len:      int,
	overflow: bool, // buf is too small
	broken:   bool, // a node id points outside the arena
}

@(private = "package")
write :: proc(w: ^Writer, s: string) {
	if w.overflow { return }
	if w.len + len(s) > len(w.buf) {
		w.overflow = true
		return
	}
	copy(w.buf[w.len:], s)
	w.len += len(s)
}

// Binding strength: higher binds tighter. Letters, constants and ¬ bind
// tightest of all, so they never need brackets as an operand. Shared with
// tiles.odin, so tiles bracket exactly as the printed text does.
@(private = "package")
ATOM_STRENGTH :: 5

@(private = "file")
strength :: proc(op: Connective) -> int {
	switch op {
	case .Iff: return 1
	case .Implies: return 2
	case .Or: return 3
	case .And: return 4
	}
	return 0
}

// Whether the node at `id` needs brackets where `min_strength` is the weakest
// binding the position can hold without them.
@(private = "package")
needs_brackets :: proc(f: ^Formula, id: Formula_Id, min_strength: int) -> bool {
	s := ATOM_STRENGTH
	if b, ok := f.nodes[id].(Bin); ok { s = strength(b.op) }
	return s < min_strength
}

// The minimum strengths for a binary connective's operands. Same-strength
// operands: the side the connective groups toward reads without brackets; the
// other side needs them. ↔ groups neither way.
@(private = "package")
operand_minimums :: proc(op: Connective) -> (left_min, right_min: int) {
	s := strength(op)
	left_min, right_min = s, s
	switch op {
	case .And, .Or: right_min = s + 1
	case .Implies: left_min = s + 1
	case .Iff: left_min, right_min = s + 1, s + 1
	}
	return
}

@(private = "file")
SYMBOL := [Connective]string {
	.And     = " ∧ ",
	.Or      = " ∨ ",
	.Implies = " → ",
	.Iff     = " ↔ ",
}

// `min_strength`: the weakest binding this position can hold without brackets.
@(private = "file")
write_node :: proc(w: ^Writer, f: ^Formula, id: Formula_Id, min_strength: int) {
	if !has_node(f, id) {
		w.broken = true
		return
	}
	bracket := needs_brackets(f, id, min_strength)
	if bracket { write(w, "(") }
	switch n in f.nodes[id] {
	case Var:
		letter := [1]u8{n.name}
		write(w, string(letter[:]))
	case Const: write(w, n.value ? "⊤" : "⊥")
	case Not:
		write(w, "¬")
		write_node(w, f, n.operand, ATOM_STRENGTH)
	case Bin:
		left_min, right_min := operand_minimums(n.op)
		write_node(w, f, n.left, left_min)
		write(w, SYMBOL[n.op])
		write_node(w, f, n.right, right_min)
	case: w.broken = true
	}
	if bracket { write(w, ")") }
}

// Whether `id` names a node of `f`: false for every id of an empty formula.
@(private = "package")
has_node :: proc(f: ^Formula, id: Formula_Id) -> bool {
	return id >= 0 && int(id) < f.count && f.count <= MAX_NODES
}
