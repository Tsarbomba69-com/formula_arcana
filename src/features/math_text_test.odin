package features

import "core:strings"
import "core:testing"

@(private = "file")
SIZE :: f32(40)

@(private = "file")
layout :: proc(text: string) -> Math_Layout {
	return math_layout(nil, 1, text, SIZE, {})
}

// Rebuilds the source text from a layout: text pieces in order, with "/" between
// a fraction's numerator and denominator.
@(private = "file")
reconstruct :: proc(l: Math_Layout, buf: ^strings.Builder) -> string {
	strings.builder_reset(buf)
	for i in 0 ..< l.count {
		p := l.pieces[i]
		if p.kind == .Bar { continue }
		strings.write_string(buf, p.text)
		// A numerator is the text piece directly followed by its denominator and bar.
		if i + 2 < l.count &&
		   l.pieces[i + 2].kind == .Bar &&
		   l.pieces[i + 1].kind == .Text &&
		   p.dy < 0 {
			strings.write_byte(buf, '/')
		}
	}
	return strings.to_string(buf^)
}

@(test)
given_text_without_a_fraction_when_laid_out_then_it_is_one_unchanged_piece :: proc(t: ^testing.T) {
	l := layout("3(x − 4) + 8 = 2x + 17")
	testing.expect_value(t, l.fractions, 0)
	testing.expect_value(t, l.count, 1)
	testing.expect_value(t, l.pieces[0].text, "3(x − 4) + 8 = 2x + 17")
	testing.expect_value(t, l.pieces[0].dy, f32(0))
}

@(test)
given_x_equals_7_over_2_when_laid_out_then_7_sits_over_a_bar_over_2 :: proc(t: ^testing.T) {
	l := layout("x = 7/2")
	testing.expect_value(t, l.fractions, 1)
	testing.expect_value(t, l.count, 4)
	lead, num, den, bar := l.pieces[0], l.pieces[1], l.pieces[2], l.pieces[3]
	testing.expect_value(t, lead.text, "x = ")
	testing.expect_value(t, num.text, "7")
	testing.expect_value(t, den.text, "2")
	testing.expect_value(t, bar.kind, Math_Piece_Kind.Bar)

	// Numerator above the bar, denominator below, both smaller than the line.
	testing.expect(t, num.dy < bar.dy && bar.dy + bar.size < den.dy)
	testing.expect(t, num.size < SIZE && num.size == den.size)
	// The fraction starts after the lead text, and the bar covers both parts.
	testing.expect(t, bar.x >= lead.x + lead.w)
	testing.expect(t, bar.x <= num.x && num.x + num.w <= bar.x + bar.w)
	testing.expect(t, bar.x <= den.x && den.x + den.w <= bar.x + bar.w)
}

@(test)
given_a_negative_fraction_when_laid_out_then_the_sign_stays_on_the_line :: proc(t: ^testing.T) {
	l := layout("−7/2")
	testing.expect_value(t, l.fractions, 1)
	testing.expect_value(t, l.pieces[0].text, "−")
	testing.expect_value(t, l.pieces[0].dy, f32(0))
	testing.expect_value(t, l.pieces[1].text, "7")
}

@(test)
given_a_multi_digit_fraction_when_laid_out_then_it_is_narrower_than_inline :: proc(t: ^testing.T) {
	stacked := layout("21/4").width
	inline := gp_text_width(nil, 1, "21/4", SIZE, {})
	testing.expect(t, stacked < inline)
}

@(test)
given_two_fractions_when_laid_out_then_both_stack_in_order :: proc(t: ^testing.T) {
	l := layout("2x + 1/2 = 15/4")
	testing.expect_value(t, l.fractions, 2)
	testing.expect_value(t, l.pieces[0].text, "2x + ")
	testing.expect_value(t, l.pieces[1].text, "1")
	testing.expect_value(t, l.pieces[2].text, "2")
	testing.expect_value(t, l.pieces[4].text, " = ")
	testing.expect_value(t, l.pieces[5].text, "15")
	testing.expect_value(t, l.pieces[6].text, "4")
	testing.expect(t, l.pieces[3].x + l.pieces[3].w < l.pieces[7].x)
}

@(test)
given_a_slash_without_digits_on_both_sides_when_laid_out_then_it_stays_inline :: proc(
	t: ^testing.T,
) {
	for text in ([]string{"x/2", "7/x", "7/", "/2", "a / b"}) {
		l := layout(text)
		testing.expectf(t, l.fractions == 0, "%q should not stack", text)
	}
}

@(test)
given_an_operation_chip_when_laid_out_then_the_operator_stays_on_the_line :: proc(t: ^testing.T) {
	l := layout("÷−3/4")
	testing.expect_value(t, l.fractions, 1)
	testing.expect_value(t, l.pieces[0].text, "÷−")
}

@(test)
given_more_fractions_than_pieces_when_laid_out_then_the_rest_stays_inline :: proc(t: ^testing.T) {
	b := strings.builder_make(context.temp_allocator)
	for i in 0 ..< 20 {
		if i > 0 { strings.write_string(&b, " + ") }
		strings.write_string(&b, "1/2")
	}
	text := strings.to_string(b)
	l := layout(text)
	testing.expect(t, l.fractions > 0 && l.fractions < 20)
	testing.expect(t, l.count <= MAX_MATH_PIECES)
	rb := strings.builder_make(context.temp_allocator)
	testing.expect_value(t, reconstruct(l, &rb), text)
}

// P: laying out never loses, reorders or invents text, and pieces never overlap
// horizontally on the line (fractions occupy their own span).
@(test)
prop_layout_reconstructs_the_source_text :: proc(t: ^testing.T) {
	alphabet := "0123456789//x+= ()"
	state: u64 = 0x5eed_f4ac
	b := strings.builder_make(context.temp_allocator)
	rb := strings.builder_make(context.temp_allocator)
	for _ in 0 ..< 250 {
		strings.builder_reset(&b)
		state ~= state << 13
		state ~= state >> 7
		state ~= state << 17
		n := int(state % 30)
		for _ in 0 ..< n {
			state ~= state << 13
			state ~= state >> 7
			state ~= state << 17
			strings.write_byte(&b, alphabet[state % u64(len(alphabet))])
		}
		text := strings.to_string(b)
		l := layout(text)
		got := reconstruct(l, &rb)
		if !testing.expectf(t, got == text, "%q laid out as %q", text, got) { return }

		right: f32 = 0
		for i in 0 ..< l.count {
			p := l.pieces[i]
			if p.dy != 0 && p.kind == .Text { continue } 	// numerator / denominator: inside the bar
			if !testing.expectf(
				t,
				p.x >= right - 0.001,
				"%q: piece %d overlaps",
				text,
				i,
			) { return }
			right = p.x + p.w
		}
		testing.expect(t, l.width >= right - 0.001)
	}
}
