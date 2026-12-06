package engine

// ============================================================================
// Utilities shared by the term engines (algebra, logic, and any engine that
// follows): bounded text writing here, bounded breadth-first search in
// search.odin. Nothing here knows about equations or formulas.
// ============================================================================

// Room for one line of engine text: a move's label, a rule, a preview.
LABEL_CAP :: 96

// Writes into a fixed buffer, never past it. Each piece lands whole or not at
// all, and after the first piece that does not fit nothing more is written,
// so the text is always a prefix of whole pieces (never half a UTF-8
// character) and `overflow` tells a caller that wants all or nothing.
Writer :: struct {
	buf:      []u8,
	len:      int,
	overflow: bool,
}

write :: proc(w: ^Writer, s: string) {
	if w.overflow { return }
	if w.len + len(s) > len(w.buf) {
		w.overflow = true
		return
	}
	copy(w.buf[w.len:], s)
	w.len += len(s)
}

write_byte :: proc(w: ^Writer, b: u8) {
	bytes := [1]u8{b}
	write(w, string(bytes[:]))
}

// A tile's text as the engines' printers space it: an operator with one space
// either side ("p ∧ q", "3 + x"), anything else tight.
write_spaced :: proc(w: ^Writer, text: string, operator: bool) {
	if operator {
		write(w, " ")
		write(w, text)
		write(w, " ")
	} else {
		write(w, text)
	}
}

// What has been written; it aliases the buffer.
writer_text :: proc(w: ^Writer) -> string {
	return string(w.buf[:w.len])
}

// Starts again at the front of the same buffer.
writer_reset :: proc(w: ^Writer) {
	w.len = 0
	w.overflow = false
}
