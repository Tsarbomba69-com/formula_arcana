package features

import "../core"
import "../shared"

// Stacked fractions for formula text, laid out like LaTeX's \frac.
// The printer emits fractions inline ("x = 7/2"). These helpers draw every
// DIGITS/DIGITS run as a smaller numerator over a bar over a smaller denominator,
// and draw the rest of the text unchanged. A sign stays in front of the bar: "−7/2".
// Text without a fraction takes the plain gp_text path, so it renders exactly as before.
// With variable icons (variables.odin) the same layout puts an icon piece in
// place of each variable letter.

// All metrics are fractions of the line's font size.
MATH_FRAC_SCALE :: f32(0.68) // numerator and denominator size
MATH_FRAC_SHIFT :: f32(0.36) // distance from the bar to the numerator / denominator centre
MATH_FRAC_PAD :: f32(0.10) // the bar overhangs the wider part by this much on each side
MATH_FRAC_SPACE :: f32(0.08) // space between a fraction and its neighbours
MATH_AXIS_RAISE :: f32(0.04) // the bar sits on the math axis, just above the line centre
MATH_BAR_THICKNESS :: f32(0.045)
MAX_MATH_PIECES :: 48
VARIABLE_ICON_SIZE :: f32(0.95) // an icon's side, as a fraction of the font size
VARIABLE_ICON_SPACE :: f32(0.05) // space on each side of an icon

Math_Piece_Kind :: enum {
	Text,
	Bar,
	Icon, // a variable drawn as its theme's icon
}

Math_Piece :: struct {
	kind: Math_Piece_Kind,
	text: string, // .Text only; a slice of the laid-out string
	icon: shared.Texture_Id, // .Icon only
	x:    f32, // left edge, measured from the layout's left edge
	dy:   f32, // .Text: line centre; .Bar: top edge. Relative to the line centre.
	w:    f32,
	size: f32, // .Text: font size; .Bar: thickness
}

Math_Layout :: struct {
	pieces:    [MAX_MATH_PIECES]Math_Piece,
	count:     int,
	width:     f32,
	fractions: int, // number of stacked fractions
	icons:     int, // number of variable icons
}

// The next DIGITS/DIGITS run that starts at or after `from`.
// The numerator never reaches back before `from`, so a run is never stacked twice.
math_next_fraction :: proc(text: string, from: int) -> (start, slash, end: int, ok: bool) {
	for i := from; i + 1 < len(text); i += 1 {
		if text[i] != '/' || !math_is_digit(text[i + 1]) { continue }
		start = i
		for start > from && math_is_digit(text[start - 1]) { start -= 1 }
		if start == i { continue }
		end = i + 1
		for end < len(text) && math_is_digit(text[end]) { end += 1 }
		return start, i, end, true
	}
	return 0, 0, 0, false
}

// Lays `text` out at font `size`. Pure: with a nil `measure` it uses the same
// width estimate as gp_text_width, which keeps it testable without a renderer.
// With `icons`, each variable is an icon piece; without `stack_fractions`,
// fractions stay inline.
math_layout :: proc(
	measure: shared.Measure_Text,
	scale: f32,
	text: string,
	size: f32,
	font: shared.Font_Id,
	icons: ^Variable_Icons = nil,
	stack_fractions := true,
) -> (
	l: Math_Layout,
) {
	x: f32 = 0
	rest := 0
	for stack_fractions {
		start, slash, end, ok := math_next_fraction(text, rest)
		// Leave room for: leading text + numerator + denominator + bar + trailing text.
		if !ok || l.count + 5 > MAX_MATH_PIECES { break }
		if start > rest {
			x = math_push_line(&l, measure, scale, text[rest:start], x, size, font, icons)
		}

		small := size * MATH_FRAC_SCALE
		num, den := text[start:slash], text[slash + 1:end]
		num_w := gp_text_width(measure, scale, num, small, font)
		den_w := gp_text_width(measure, scale, den, small, font)
		bar_w := max(num_w, den_w) + 2 * size * MATH_FRAC_PAD
		thickness := max(size * MATH_BAR_THICKNESS, 1)
		axis := -size * MATH_AXIS_RAISE

		x += size * MATH_FRAC_SPACE
		math_push_text(
			&l,
			measure,
			scale,
			num,
			x + (bar_w - num_w) / 2,
			axis - size * MATH_FRAC_SHIFT,
			small,
			font,
		)
		math_push_text(
			&l,
			measure,
			scale,
			den,
			x + (bar_w - den_w) / 2,
			axis + size * MATH_FRAC_SHIFT,
			small,
			font,
		)
		l.pieces[l.count] = {
			kind = .Bar,
			x    = x,
			dy   = axis - thickness / 2,
			w    = bar_w,
			size = thickness,
		}
		l.count += 1
		x += bar_w + size * MATH_FRAC_SPACE
		l.fractions += 1
		rest = end
	}
	if rest < len(text) {
		x = math_push_line(&l, measure, scale, text[rest:], x, size, font, icons)
	}
	l.width = x
	return
}

// ---- Painters -------------------------------------------------------------------------

// gp_text with stacked fractions. (x, y) and `align` mean the same as in gp_text.
gp_math_text :: proc(
	v: ^Painter,
	text: string,
	x, y, size: f32,
	color: shared.Color,
	font: shared.Font_Id,
	align: core.Alignment = .Start,
) {
	if len(text) == 0 { return }
	l := math_layout(v.r.measure_text, v.scale, text, size, font, v.variables)
	if l.fractions == 0 && l.icons == 0 {
		gp_text_run(v, text, x, y, size, color, font, align)
		return
	}
	gp_draw_layout(v, &l, x, y, color, font, align)
}

// Draws laid-out pieces; (x, y) and `align` mean the same as in gp_text.
gp_draw_layout :: proc(
	v: ^Painter,
	l: ^Math_Layout,
	x, y: f32,
	color: shared.Color,
	font: shared.Font_Id,
	align: core.Alignment,
) {
	left := x
	switch align {
	case .Start:
	case .Center: left = x - l.width / 2
	case .End: left = x - l.width
	}
	for i in 0 ..< l.count {
		p := l.pieces[i]
		switch p.kind {
		case .Text: gp_text_run(v, p.text, left + p.x, y + p.dy, p.size, color, font)
		case .Bar: gp_fill(v, {left + p.x, y + p.dy, p.w, p.size}, color)
		case .Icon:
			// The art keeps its own colours; the text's opacity fades it too.
			side := p.size * VARIABLE_ICON_SIZE
			icon_x := left + p.x + p.size * VARIABLE_ICON_SPACE
			if v.r.draw_texture != nil {
				v.r.draw_texture(
					p.icon,
					gp_scaled(v, {icon_x, y + p.dy - side / 2, side, side}),
					{255, 255, 255, color.a},
				)
			}
		}
	}
}

gp_math_measure :: proc(v: ^Painter, text: string, size: f32, font: shared.Font_Id) -> f32 {
	return math_layout(v.r.measure_text, v.scale, text, size, font, v.variables).width
}

// gp_fit for gp_math_text.
gp_math_fit :: proc(
	v: ^Painter,
	text: string,
	size, max_w, min_size: f32,
	font: shared.Font_Id,
) -> f32 {
	fs := size
	for fs > min_size && gp_math_measure(v, text, fs, font) > max_w { fs -= 1 }
	return fs
}

// ---- Helpers --------------------------------------------------------------------------

@(private = "file")
math_is_digit :: proc(c: u8) -> bool {
	return c >= '0' && c <= '9'
}

// A run of line text (no fraction in it): text pieces, with an icon piece in
// place of each variable when there are icons.
@(private = "file")
math_push_line :: proc(
	l: ^Math_Layout,
	measure: shared.Measure_Text,
	scale: f32,
	text: string,
	x, size: f32,
	font: shared.Font_Id,
	icons: ^Variable_Icons,
) -> (
	right: f32,
) {
	right = x
	from := 0
	for i in 0 ..< len(text) {
		icon, is_icon := variable_icon_at(icons, text, i)
		// Leave room for this icon and the text after it.
		if !is_icon || l.count + 3 > MAX_MATH_PIECES { continue }
		if i >
		   from { right = math_push_text(l, measure, scale, text[from:i], right, 0, size, font) }
		w := size * (VARIABLE_ICON_SIZE + 2 * VARIABLE_ICON_SPACE)
		l.pieces[l.count] = {
			kind = .Icon,
			icon = icon,
			x    = right,
			w    = w,
			size = size,
		}
		l.count += 1
		l.icons += 1
		right += w
		from = i + 1
	}
	if from < len(text) {
		right = math_push_text(l, measure, scale, text[from:], right, 0, size, font)
	}
	return
}

@(private = "file")
math_push_text :: proc(
	l: ^Math_Layout,
	measure: shared.Measure_Text,
	scale: f32,
	text: string,
	x, dy, size: f32,
	font: shared.Font_Id,
) -> (
	right: f32,
) {
	w := gp_text_width(measure, scale, text, size, font)
	l.pieces[l.count] = {
		kind = .Text,
		text = text,
		x    = x,
		dy   = dy,
		w    = w,
		size = size,
	}
	l.count += 1
	return x + w
}
