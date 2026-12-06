package engine

import "core:testing"

// ============================================================================
// Feature: one bounded text writer for every engine
//   Rule: a piece is written whole or not at all; once a piece does not fit,
//         the writer stops for good and reports the overflow, so the text is
//         always a prefix of whole pieces (never half a UTF-8 character).
// ============================================================================

@(test)
given_room_when_pieces_are_written_then_they_join_in_order :: proc(t: ^testing.T) {
	buf: [16]u8
	w := Writer {
		buf = buf[:],
	}
	write(&w, "¬p")
	write_byte(&w, ' ')
	write(&w, "∨ q")
	testing.expect_value(t, writer_text(&w), "¬p ∨ q")
	testing.expect(t, !w.overflow, "no overflow")
}

@(test)
given_a_piece_that_does_not_fit_when_written_then_the_writer_stops_for_good :: proc(
	t: ^testing.T,
) {
	buf: [4]u8
	w := Writer {
		buf = buf[:],
	}
	write(&w, "ab")
	write(&w, "−1") // U+2212 is three bytes: 2 + 4 > 4
	write(&w, "c") // would fit, but the text must stay a prefix
	write_byte(&w, 'd')
	testing.expect_value(t, writer_text(&w), "ab")
	testing.expect(t, w.overflow, "the overflow is reported")
}

@(test)
given_an_exact_fit_when_written_then_nothing_overflows :: proc(t: ^testing.T) {
	buf: [3]u8
	w := Writer {
		buf = buf[:],
	}
	write(&w, "∧") // three bytes
	testing.expect_value(t, writer_text(&w), "∧")
	testing.expect(t, !w.overflow, "an exact fit is not an overflow")
	write_byte(&w, '!')
	testing.expect(t, w.overflow, "one byte more is")
}

@(test)
given_a_used_writer_when_reset_then_it_writes_from_the_start_again :: proc(t: ^testing.T) {
	buf: [4]u8
	w := Writer {
		buf = buf[:],
	}
	write(&w, "too long")
	writer_reset(&w)
	testing.expect(t, !w.overflow, "the overflow is cleared")
	write(&w, "ok")
	testing.expect_value(t, writer_text(&w), "ok")
}

@(test)
given_operators_and_operands_when_written_spaced_then_only_operators_get_spaces :: proc(
	t: ^testing.T,
) {
	buf: [32]u8
	w := Writer {
		buf = buf[:],
	}
	write_spaced(&w, "(", false)
	write_spaced(&w, "p", false)
	write_spaced(&w, "∧", true)
	write_spaced(&w, "q", false)
	write_spaced(&w, ")", false)
	testing.expect_value(t, writer_text(&w), "(p ∧ q)")
}
