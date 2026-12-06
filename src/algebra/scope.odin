package algebra

import "../engine"

// ============================================================================
// The text of what a tile selects, for the screen's "SCOPE: …" line: a term
// (its sign included) or the operation an operator joins, printed from the
// tiles with the canonical spacing, so it reads as format_equation prints it.
// logic/scope.odin does the same for formulas; both space operators with
// engine.write_spaced.
// ============================================================================

// Room for the text of any span of a formula the game can show.
SCOPE_TEXT_CAP :: 512

// Tiles lo ..= hi of `tokens`, spaced as format_equation spaces them: " + ",
// " − ", " × ", " = " between operands, a sign written tight ("−x", "= −30",
// "(−4"). The whole list prints exactly as format_equation. The result
// aliases `buf`; empty when the range is empty or out of bounds.
format_tokens :: proc(tokens: Token_List, lo, hi: int, buf: []u8) -> string {
	tokens := tokens
	if lo < 0 || hi >= tokens.count || lo > hi { return "" }
	w := engine.Writer {
		buf = buf,
	}
	for i in lo ..= hi {
		operator := tokens.items[i].kind == .Operator && !scope_is_sign(&tokens, i, lo)
		engine.write_spaced(&w, label_str(&tokens.items[i].text), operator)
	}
	return engine.writer_text(&w)
}

// The tiles of additive term `term` (brackets included), with the "−" before
// it when it is negative. ok == false when no tile belongs to it.
term_span :: proc(tokens: Token_List, term: Expr_Id) -> (span: [2]int, ok: bool) {
	tokens := tokens
	if term == NO_EXPR { return }
	span = {-1, -1}
	for i in 0 ..< tokens.count {
		if tokens.items[i].term != term { continue }
		if span[0] < 0 { span[0] = i }
		span[1] = i
	}
	if span[0] < 0 { return {}, false }
	if span[0] > 0 && label_str(&tokens.items[span[0] - 1].text) == MINUS { span[0] -= 1 }
	return span, true
}

// The operation the operator tile `op_idx` joins: its operand on either side,
// at the operator's own bracket depth. "+" and "−" join terms (the left one
// keeping its "−" sign); "×" joins factors. ok == false for "=", a leading
// sign, a non-operator, or an index out of range.
operation_span :: proc(tokens: Token_List, op_idx: int) -> (span: [2]int, ok: bool) {
	tokens := tokens
	if op_idx < 0 || op_idx >= tokens.count { return }
	op := tokens.items[op_idx]
	if op.kind != .Operator { return }
	text := label_str(&op.text)
	if text == "=" { return }
	product := text == "×"

	// Walk out from the operator until an operator that binds no tighter, at
	// the same bracket depth, or the bracket that encloses the operation.
	stops :: proc(tokens: ^Token_List, i: int, product: bool) -> bool {
		t := label_str(&tokens.items[i].text)
		if tokens.items[i].kind != .Operator { return false }
		return t == "=" || t == "+" || t == MINUS || (product && t == "×")
	}
	lo, depth := op_idx - 1, 0
	for ; lo >= 0; lo -= 1 {
		t := label_str(&tokens.items[lo].text)
		if t == ")" { depth += 1 }
		if t == "(" {
			if depth == 0 { break }
			depth -= 1
		}
		if depth == 0 && stops(&tokens, lo, product) { break }
	}
	// A sum's left operand keeps its "−" sign.
	if !product && lo >= 0 && label_str(&tokens.items[lo].text) == MINUS {
		lo -= 1
	}
	hi := op_idx + 1
	depth = 0
	for ; hi < tokens.count; hi += 1 {
		t := label_str(&tokens.items[hi].text)
		if t == "(" { depth += 1 }
		if t == ")" {
			if depth == 0 { break }
			depth -= 1
		}
		if depth == 0 && stops(&tokens, hi, product) { break }
	}
	// A sign has no left operand: the walk stops at once at "(", "=" or the
	// start.
	span = {lo + 1, hi - 1}
	if span[0] >= op_idx || span[1] <= op_idx { return {}, false }
	return span, true
}

// Whether operator tile `i` is a sign rather than a binary operator: the first
// tile shown (index `first`), or right after "(" or "=".
@(private = "file")
scope_is_sign :: proc(tokens: ^Token_List, i, first: int) -> bool {
	if label_str(&tokens.items[i].text) != MINUS { return false }
	if i <= first { return true }
	before := label_str(&tokens.items[i - 1].text)
	return before == "(" || before == "="
}
