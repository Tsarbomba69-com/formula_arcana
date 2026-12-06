package features

import "../algebra"
import "../shared"
import "core:fmt"
import "core:math"

// Drawing for the formula animations prepared in gameplay_animation.odin, plus
// the rewind (undo) overlay shared by all of them.

// Every move animation is drawn on its own forward timeline: `a.elapsed` is
// replaced by gameplay_animation_time, so a rewind needs no per-move code.
gp_draw_formula_animation :: proc(v: ^Gp_View, box: shared.Rect) {
	a := v.s.formula_animation
	a.elapsed = gameplay_animation_time(a)
	rewinding := a.playback == .Rewind
	frame := box
	if rewinding { frame.x += gp_rewind_jitter(a) }

	switch payload in a.payload {
	case Gameplay_No_Animation: return
	case Gameplay_Magnet_Animation: gp_draw_magnet_animation(v, frame, a, payload)
	case Gameplay_Balance_Animation: gp_draw_balance_animation(v, frame, a, payload)
	case Gameplay_Scale_Animation: gp_draw_scale_animation(v, frame, a, payload)
	case Gameplay_Swap_Animation: gp_draw_swap_animation(v, frame, a, payload)
	case Gameplay_Distribution_Animation: gp_draw_distribution_animation(v, frame, a, payload)
	case Gameplay_Restart_Animation: gp_draw_restart_animation(v, frame, a, payload)
	}
	if rewinding { gp_draw_rewind_overlay(v, box, a) }
}

// ---- Seams shared by every move animation ------------------------------------------

// The banner a move shows while it plays forward. A rewind draws its own banner.
gp_draw_animation_banner :: proc(v: ^Gp_View, box: shared.Rect, text: string) {
	if v.s.formula_animation.playback == .Rewind { return }
	gp_text(v, text, box.x + box.w / 2, box.y + 14, 12, GP_TEAL, v.s.fonts.mono, .Center)
}

// How tokens come and go mid-animation.
Gp_Transient_Style :: enum {
	Fade, // forward: a plain cross-fade
	Melt, // rewind: tiles melt into a puddle, or re-form out of one
}

gp_transient_style :: proc(playback: Gameplay_Playback) -> Gp_Transient_Style {
	return playback == .Rewind ? .Melt : .Fade
}

// A token that appears (presence 0 → 1) or vanishes (1 → 0) mid-animation. The
// one place that decides HOW tokens come and go. Rewinds play time backwards, so
// a token that vanished during the move re-forms, and one that appeared melts.
gp_draw_transient_token :: proc(
	v: ^Gp_View,
	token: algebra.Token,
	r: shared.Rect,
	font_size: f32,
	presence: f32,
	draw_tile: bool,
) {
	switch gp_transient_style(v.s.formula_animation.playback) {
	case .Fade:
		alpha := u8(math.round(255 * clamp(presence, 0, 1)))
		if alpha == 0 { return }
		gp_draw_formula_token(v, token, r, font_size, alpha, draw_tile)
	case .Melt:
		if gp_draw_shader_melting_token(v, token, r, font_size, presence, draw_tile) { return }
		gp_draw_melting_token(v, token, r, font_size, presence, draw_tile) // fallback
	}
}

// ---- Shader melt -------------------------------------------------------------------

// The layer region for one melting tile: the tile itself, a little sideways room
// for the wobble, and room below for the drips to fall into.
gp_melt_area :: proc(r: shared.Rect) -> shared.Rect {
	side := r.w * 0.15
	return {r.x - side, r.y, r.w + 2 * side, r.h * 2.2}
}

// Draws the token solid into an offscreen layer, then composites it through the
// melt effect. False when the renderer has no layers (or refuses one): the
// caller then draws the rect melt instead.
gp_draw_shader_melting_token :: proc(
	v: ^Gp_View,
	token: algebra.Token,
	r: shared.Rect,
	font_size: f32,
	presence: f32,
	draw_tile: bool,
) -> bool {
	if v.r.begin_layer == nil || v.r.end_layer == nil || v.r.draw_melt == nil { return false }
	if presence <= 0 { return true } 	// fully melted: nothing left to draw
	if presence >= 1 { 	// solid: no effect needed
		gp_draw_formula_token(v, token, r, font_size, 255, draw_tile)
		return true
	}

	area := gp_scaled(v, gp_melt_area(r))
	if !v.r.begin_layer(area) { return false }
	gp_draw_formula_token(v, token, r, font_size, 255, draw_tile)
	v.r.end_layer()

	v.r.draw_melt(
		area,
		{
			melt = 1 - clamp(presence, 0, 1),
			seed = f32(gp_token_seed(token) & 0xFFFF) / 0xFFFF,
			time = v.s.formula_animation.elapsed,
			tile_h = r.h * v.scale,
		},
	)
	return true
}

// Restart: both formulas sit in their own slots; every token is transient, so
// during the rewind the abandoned formula melts and the start formula re-forms.
gp_draw_restart_animation :: proc(
	v: ^Gp_View,
	box: shared.Rect,
	a: Gameplay_Animation,
	payload: Gameplay_Restart_Animation,
) {
	p := payload
	t := a.duration > 0 ? clamp(a.elapsed / a.duration, 0, 1) : 1
	for formula in Gp_Restart_Formula {
		tokens := formula == .Source ? &p.source_tokens : &p.result_tokens
		font := gp_formula_font_size(box, tokens.count)
		for i in 0 ..< tokens.count {
			r := gp_formula_tile_rect(box, tokens.count, i)
			presence := gp_restart_presence(t, i, tokens.count, formula)
			gp_draw_transient_token(v, tokens.items[i], r, font, presence, true)
		}
	}
}

// ---- Melt (rewind) ---------------------------------------------------------------

GP_MELT_DRIPS :: 3

// One frame of a melting tile, as plain rects (the renderer has no shaders).
Gp_Melt_Shape :: struct {
	body:         shared.Rect, // the tile fill, sagging onto its baseline
	body_alpha:   f32,
	glyph:        shared.Rect, // the rect the glyph is centred in
	glyph_scale:  f32,
	glyph_alpha:  f32,
	puddle:       shared.Rect, // spreads beneath the tile, then evaporates
	puddle_alpha: f32,
	drips:        [GP_MELT_DRIPS]shared.Rect, // hang from the body's bottom
	drip_alpha:   f32,
}

// Pure geometry: presence 1 is exactly the tile, presence 0 leaves nothing.
// `seed` varies the drips per token; it never depends on position, so the melt
// moves rigidly with the rewind jitter.
gp_melt_shape :: proc(r: shared.Rect, presence: f32, seed: u32) -> (m: Gp_Melt_Shape) {
	melt := 1 - clamp(presence, 0, 1)
	bottom := r.y + r.h
	cx := r.x + r.w / 2
	liquid := math.sin(melt * math.PI) // 0 when solid or gone, 1 half-melted

	// The body softens: it sags onto the baseline and spreads a little.
	body_w := r.w * (1 + 0.12 * melt)
	body_h := r.h * (1 - 0.75 * melt)
	m.body = {cx - body_w / 2, bottom - body_h, body_w, body_h}
	m.body_alpha = 1 - melt * melt

	// The glyph sinks with it, shrinking and fading.
	m.glyph = r
	m.glyph.y += r.h * 0.38 * melt
	m.glyph_scale = 1 - 0.3 * melt
	m.glyph_alpha = 1 - melt

	// A puddle spreads beneath the tile and evaporates as the melt completes.
	puddle_w := r.w * (0.5 + 0.9 * melt)
	puddle_h := 2 + 4 * melt
	m.puddle = {cx - puddle_w / 2, bottom - puddle_h / 2, puddle_w, puddle_h}
	m.puddle_alpha = 0.9 * liquid

	// Drips run down from the body's bottom edge, each in its own lane, starting
	// at slightly different moments.
	m.drip_alpha = liquid
	drip_w := max(2, r.w * 0.06)
	for i in 0 ..< GP_MELT_DRIPS {
		jitter := gp_melt_hash(seed, u32(i))
		lane := (f32(i) + 0.25 + 0.5 * jitter) / GP_MELT_DRIPS
		onset := 0.2 + 0.4 * gp_melt_hash(seed, u32(i) + 7)
		grow := clamp(melt * 1.6 - onset, 0, 1)
		m.drips[i] = {
			r.x + lane * (r.w - drip_w),
			m.body.y + m.body.h,
			drip_w,
			r.h * (0.25 + 0.3 * jitter) * grow,
		}
	}
	return
}

// Deterministic 0..1 noise.
gp_melt_hash :: proc(seed, salt: u32) -> f32 {
	x := seed * 0x9E3779B1 + salt * 0x85EBCA6B
	x ~= x >> 15
	x *= 0x2C1B3C6D
	x ~= x >> 12
	return f32(x & 0xFFFF) / 0xFFFF
}

// Same token text and kind → same drips, wherever the tile is.
gp_token_seed :: proc(token: algebra.Token) -> u32 {
	tok := token
	h := u32(2166136261) ~ u32(token.kind)
	for c in transmute([]u8)algebra.label_str(&tok.text) {
		h = (h ~ u32(c)) * 16777619
	}
	return h
}

gp_draw_melting_token :: proc(
	v: ^Gp_View,
	token: algebra.Token,
	r: shared.Rect,
	font_size: f32,
	presence: f32,
	draw_tile: bool,
) {
	m := gp_melt_shape(r, presence, gp_token_seed(token))
	glyph, tile, has_tile := gp_token_colors(token.kind)

	// The liquid takes the glyph's colour: amber constants, blue variables…
	if m.puddle_alpha > 0 { gp_fill(v, m.puddle, gp_with_alpha(glyph, 0.55 * m.puddle_alpha)) }
	for d in m.drips {
		if d.h >= 0.5 { gp_fill(v, d, gp_with_alpha(glyph, 0.8 * m.drip_alpha)) }
	}
	if draw_tile && has_tile && m.body_alpha > 0 {
		gp_fill(v, m.body, gp_with_alpha(tile, m.body_alpha))
	}
	if m.glyph_alpha > 0 {
		alpha := u8(math.round(255 * m.glyph_alpha))
		gp_draw_formula_token(v, token, m.glyph, font_size * m.glyph_scale, alpha, false)
	}
}

gp_with_alpha :: proc(c: shared.Color, alpha: f32) -> shared.Color {
	out := c
	out[3] = u8(math.round(255 * clamp(alpha, 0, 1)))
	return out
}

// ---- Rewind (undo) ---------------------------------------------------------------

GP_REWIND_TINT :: shared.Color{70, 150, 220, 34}

// Envelope that is 0 at both ends of the rewind and 1 in the middle.
gp_rewind_envelope :: proc(a: Gameplay_Animation) -> f32 {
	return gp_rewind_envelope_at(a.elapsed, a.duration)
}

gp_rewind_envelope_at :: proc(elapsed, duration: f32) -> f32 {
	if duration <= 0 { return 0 }
	return math.sin(clamp(elapsed / duration, 0, 1) * math.PI)
}

// A tape-like horizontal wobble while time runs backwards.
gp_rewind_jitter :: proc(a: Gameplay_Animation) -> f32 {
	return gp_rewind_jitter_at(a.elapsed, a.duration)
}

gp_rewind_jitter_at :: proc(elapsed, duration: f32) -> f32 {
	return 1.6 * gp_rewind_envelope_at(elapsed, duration) * math.sin(elapsed * 70)
}

gp_draw_rewind_overlay :: proc(v: ^Gp_View, box: shared.Rect, a: Gameplay_Animation) {
	caption := a.caption
	gp_draw_rewind_overlay_at(
		v,
		box,
		a.elapsed,
		a.duration,
		algebra.label_str(&caption),
		v.s.fonts.mono,
	)
}

// The rewind look over the formula box, shared by both gameplay screens: a
// cool tint, scanlines drifting up, and « REWINDING · CAPTION.
gp_draw_rewind_overlay_at :: proc(
	v: ^Gp_View,
	box: shared.Rect,
	elapsed, duration: f32,
	caption: string,
	font: shared.Font_Id,
) {
	envelope := gp_rewind_envelope_at(elapsed, duration)

	// Cool tint over the whole formula box.
	tint := GP_REWIND_TINT
	tint[3] = u8(math.round(f32(tint[3]) * (0.4 + 0.6 * envelope)))
	gp_fill(v, box, tint)

	// Scanlines drifting upward: the "tape" running in reverse.
	SCANLINES :: 4
	for i in 0 ..< SCANLINES {
		phase := math.mod(f32(i) / SCANLINES + (1 - elapsed / max(duration, 0.001)) * 1.5, 1)
		line := GP_TEAL
		line[3] = u8(math.round(60 * envelope))
		gp_fill(v, {box.x + 2, box.y + 2 + phase * (box.h - 4), box.w - 4, 1}, line)
	}

	// Banner: « REWINDING · DIVIDE BY 3
	title_buf: [algebra.LABEL_CAP]u8
	title := gp_ascii_upper(caption, title_buf[:])
	banner_buf: [algebra.LABEL_CAP + 24]u8
	banner := fmt.bprintf(banner_buf[:], "« REWINDING · %s", title)
	if len(title) == 0 { banner = "« REWINDING" }
	gp_text(v, banner, box.x + box.w / 2, box.y + 14, 12, GP_TEAL, font, .Center)
}

// Upper-cases ASCII letters only, leaving UTF-8 sequences such as "−" intact.
// The result aliases `buf`.
gp_ascii_upper :: proc(text: string, buf: []u8) -> string {
	n := min(len(text), len(buf))
	for i in 0 ..< n {
		c := text[i]
		buf[i] = c >= 'a' && c <= 'z' ? c - 32 : c
	}
	return string(buf[:n])
}

gp_draw_distribution_animation :: proc(
	v: ^Gp_View,
	box: shared.Rect,
	a: Gameplay_Animation,
	payload: Gameplay_Distribution_Animation,
) {
	pass_time := f32(payload.target_count) * GP_DISTRIBUTION_PASS_DURATION

	if a.elapsed < pass_time {
		stage := int(a.elapsed / GP_DISTRIBUTION_PASS_DURATION)
		stage = min(stage, payload.target_count - 1)
		stage_elapsed := a.elapsed - f32(stage) * GP_DISTRIBUTION_PASS_DURATION
		stage_progress := clamp(stage_elapsed / GP_DISTRIBUTION_PASS_DURATION, 0, 1)
		target_index := payload.target_indices[stage]
		gp_draw_distribution_source(v, box, payload.source_tokens, target_index, 1)

		label_buf: [32]u8
		label := fmt.bprintf(
			label_buf[:],
			"PASSING FACTOR · %02d / %02d",
			stage + 1,
			payload.target_count,
		)
		gp_draw_animation_banner(v, box, label)

		source_rect := gp_formula_tile_rect(
			box,
			payload.source_tokens.count,
			payload.multiplier_index,
		)
		target_rect := gp_formula_tile_rect(box, payload.source_tokens.count, target_index)
		start_x, start_y := source_rect.x + source_rect.w / 2, source_rect.y + source_rect.h / 2
		end_x, end_y := target_rect.x + target_rect.w / 2, target_rect.y + target_rect.h / 2
		travel := clamp(stage_progress / 0.72, 0, 1)
		eased := travel * travel * (3 - 2 * travel)
		card_x := start_x + (end_x - start_x) * eased
		card_y := start_y + (end_y - start_y) * eased - math.sin(travel * 3.14159) * 18
		if travel >= 1 { gp_outline(v, target_rect, 2.5, GP_TEAL) }

		// The card is a copy of the multiplier tile, so its first frame sits
		// exactly on the tile it lifts off.
		card := shared.Rect {
			card_x - source_rect.w / 2,
			card_y - source_rect.h / 2,
			source_rect.w,
			source_rect.h,
		}
		gp_fill(v, card, {5, 16, 24, 255})
		gp_draw_formula_token(
			v,
			payload.source_tokens.items[payload.multiplier_index],
			card,
			gp_formula_font_size(box, payload.source_tokens.count),
			255,
			true,
		)
		gp_outline(v, card, 1.5, GP_TEAL)
		return
	}

	// Settle: the source fades out while the expanded result fades in, so the
	// last frame is the formula the move left behind.
	settle_progress := clamp((a.elapsed - pass_time) / GP_DISTRIBUTION_SETTLE_DURATION, 0, 1)
	gp_draw_distribution_source(v, box, payload.source_tokens, -1, 1 - settle_progress)
	gp_draw_distribution_source(v, box, payload.result_tokens, -1, settle_progress)
	gp_draw_animation_banner(v, box, "DISTRIBUTED")
}

gp_draw_distribution_source :: proc(
	v: ^Gp_View,
	box: shared.Rect,
	tokens: algebra.Token_List,
	highlight_index: int,
	presence: f32,
) {
	for i in 0 ..< tokens.count {
		r := gp_formula_tile_rect(box, tokens.count, i)
		gp_draw_transient_token(
			v,
			tokens.items[i],
			r,
			gp_formula_font_size(box, tokens.count),
			presence,
			true,
		)
		if i == highlight_index { gp_outline(v, r, 2, GP_TEAL) }
	}
}

gp_draw_magnet_animation :: proc(
	v: ^Gp_View,
	box: shared.Rect,
	a: Gameplay_Animation,
	payload: Gameplay_Magnet_Animation,
) {
	progress := clamp(a.elapsed / a.duration, 0, 1)
	src_font := gp_formula_font_size(box, payload.source_tokens.count)
	res_font := gp_formula_font_size(box, payload.result_tokens.count)
	// The tail cross-fades the source (and its chips) into the result, so the
	// last frame is the formula the move left behind.
	fade := clamp((progress - GP_MAGNET_FADE_START) / (1 - GP_MAGNET_FADE_START), 0, 1)
	chip_alpha := u8(math.round(255 * (1 - fade)))

	gp_draw_distribution_source(v, box, payload.source_tokens, -1, 1 - fade)

	// Subtle destination outlines where tokens are landing.
	ghost_alpha := u8(math.round((35 + progress * 85) * (1 - fade)))
	for i in 0 ..< payload.result_tokens.count {
		if gp_token_is_magnetic_destination(payload, i) {
			r := gp_formula_tile_rect(box, payload.result_tokens.count, i)
			color := GP_TEAL
			color[3] = ghost_alpha
			gp_outline(v, r, 1.5, color)
			gp_draw_formula_token(
				v,
				payload.result_tokens.items[i],
				r,
				res_font,
				ghost_alpha,
				false,
			)
		}
	}

	arc_height := min(box.h * 0.2, 16)
	for i in 0 ..< payload.pair_count {
		source_index := payload.source_indices[i]
		destination_index := payload.destination_indices[i]
		from := gp_formula_tile_rect(box, payload.source_tokens.count, source_index)
		to := gp_formula_tile_rect(box, payload.result_tokens.count, destination_index)

		stagger := f32(i) * 0.03
		local := clamp((progress - stagger) / max(1 - stagger, 0.001), 0, 1)
		eased := 1 - math.pow(1 - local, 3)

		// Fade out the old token in place as the moving tile takes over.
		old_token := payload.source_tokens.items[source_index]
		gp_fill(v, from, {5, 16, 24, chip_alpha})
		gp_draw_transient_token(v, old_token, from, src_font, (1 - eased) * (1 - fade), true)

		// Interpolate tile dimensions and font size smoothly into the destination slot.
		cur_w := from.w + (to.w - from.w) * eased
		cur_h := from.h + (to.h - from.h) * eased
		from_cx, from_cy := from.x + from.w / 2, from.y + from.h / 2
		to_cx, to_cy := to.x + to.w / 2, to.y + to.h / 2
		cx := from_cx + (to_cx - from_cx) * eased
		cy := from_cy + (to_cy - from_cy) * eased - math.sin(local * math.PI) * arc_height
		cur_font := src_font + (res_font - src_font) * eased

		chip := shared.Rect{cx - cur_w / 2, cy - cur_h / 2, cur_w, cur_h}
		if chip_alpha == 0 { continue }
		gp_fill(v, chip, {5, 16, 24, chip_alpha})
		gp_draw_formula_token(v, old_token, chip, cur_font, chip_alpha, true)
		outline := GP_TEAL
		outline[3] = u8(f32(outline[3]) * (1 - fade))
		gp_outline(v, chip, 1.5, outline)
	}

	gp_draw_distribution_source(v, box, payload.result_tokens, -1, fade)
	gp_draw_animation_banner(v, box, "PULLING TOKENS INTO PLACE")
}

// Bounding rect of tokens [lo, hi] laid out in a formula of `count` tiles.
gp_tile_span :: proc(box: shared.Rect, count, lo, hi: int) -> shared.Rect {
	a := gp_formula_tile_rect(box, count, lo)
	b := gp_formula_tile_rect(box, count, hi)
	return {a.x, a.y, b.x + b.w - a.x, a.h}
}

gp_rect_grow :: proc(r: shared.Rect, d: f32) -> shared.Rect {
	return {r.x - d, r.y - d, r.w + 2 * d, r.h + 2 * d}
}

// Where the operand chip lands on one side: the cancelled term, the like term it
// merges into, or (failing both) the new tokens that appear at that side's end.
gp_balance_landing :: proc(
	box: shared.Rect,
	p: ^Gameplay_Balance_Animation,
	side: algebra.Side,
) -> shared.Rect {
	src, res := &p.source_tokens, &p.result_tokens
	src_eq := gp_token_index_of(src, "=")
	res_eq := gp_token_index_of(res, "=")
	if p.cancels && side == p.target_side {
		lo, hi := -1, -1
		for i in 0 ..< src.count {
			if !p.cancelled[i] { continue }
			if lo < 0 { lo = i }
			hi = i
		}
		return gp_tile_span(box, src.count, lo, hi)
	}
	if p.cancels && p.merge_lo >= 0 {
		return gp_tile_span(box, src.count, p.merge_lo, p.merge_hi)
	}
	r_lo, r_hi := 0, res_eq - 1
	if side == .Right { r_lo, r_hi = res_eq + 1, res.count - 1 }
	lo, hi := -1, -1
	for j in r_lo ..= r_hi {
		if j < 0 || j >= res.count || p.alignment.result_matched[j] { continue }
		if lo < 0 { lo = j }
		hi = j
	}
	if lo >= 0 { return gp_tile_span(box, res.count, lo, hi) }
	last := side == .Left ? src_eq - 1 : src.count - 1
	return gp_formula_tile_rect(box, src.count, max(last, 0))
}

gp_draw_balance_animation :: proc(
	v: ^Gp_View,
	box: shared.Rect,
	a: Gameplay_Animation,
	payload: Gameplay_Balance_Animation,
) {
	s := v.s
	p := payload
	progress := clamp(a.elapsed / a.duration, 0, 1)
	src, res := &p.source_tokens, &p.result_tokens
	src_font := gp_formula_font_size(box, src.count)
	res_font := gp_formula_font_size(box, res.count)
	smooth :: proc(t: f32) -> f32 { return t * t * (3 - 2 * t) }

	// Timeline: chips drop in, settle onto their landing spot, hit, then the
	// formula reflows into the simplified result.
	HOVER :: f32(0.26)
	LAND :: f32(0.5)
	IMPACT :: f32(0.64)
	REFLOW :: f32(0.62)

	reflow := smooth(clamp((progress - REFLOW) / (1 - REFLOW), 0, 1))
	impact := clamp((progress - LAND) / (IMPACT - LAND), 0, 1)

	// Formula tokens.
	for i in 0 ..< src.count {
		token := src.items[i]
		from := gp_formula_tile_rect(box, src.count, i)
		if p.cancelled[i] {
			gp_draw_transient_token(v, token, from, src_font, 1 - impact, true)
			continue
		}
		dest := p.alignment.source_to_result[i]
		if dest < 0 {
			gp_draw_transient_token(v, token, from, src_font, 1 - reflow, true)
			continue
		}
		to := gp_formula_tile_rect(box, res.count, dest)
		gp_draw_reflow_token(v, token, from, to, src_font, res_font, reflow)
	}
	for j in 0 ..< res.count {
		if p.alignment.result_matched[j] || reflow <= 0 { continue }
		r := gp_formula_tile_rect(box, res.count, j)
		gp_draw_transient_token(v, res.items[j], r, res_font, reflow, true)
		gp_outline(
			v,
			r,
			1.5,
			{GP_TEAL[0], GP_TEAL[1], GP_TEAL[2], u8(math.round(140 * (1 - reflow)))},
		)
	}

	// The equals sign pulses while the same operation lands on both sides.
	if progress < IMPACT {
		eq := gp_token_index_of(src, "=")
		if eq >= 0 {
			pulse := 0.5 + 0.5 * math.sin(progress * 4 * math.PI)
			c := GP_TEAL
			c[3] = u8(math.round(90 + 140 * pulse))
			gp_outline(v, gp_formula_tile_rect(box, src.count, eq), 2, c)
		}
	}

	// Operand chips, one per side.
	chip_buf: [24]u8
	sign := p.adding ? "+" : "−"
	chip_text: string
	coef_buf: [24]u8
	coef_text := algebra.format_rational(p.coef, coef_buf[:])
	if p.var_name != 0 {
		name := [1]u8{p.var_name}
		if p.coef == (algebra.Rational{1, 1}) {
			chip_text = fmt.bprintf(chip_buf[:], "%s%s", sign, string(name[:]))
		} else {
			chip_text = fmt.bprintf(chip_buf[:], "%s%s%s", sign, coef_text, string(name[:]))
		}
	} else {
		chip_text = fmt.bprintf(chip_buf[:], "%s%s", sign, coef_text)
	}
	tile_w := gp_formula_tile_width(box, src.count)
	chip_h := GP_TILE_H * 0.62
	chip_font := src_font * 0.85
	for side in algebra.Side {
		landing := gp_balance_landing(box, &p, side)
		lx, ly := landing.x + landing.w / 2, landing.y + landing.h / 2
		annihilates := p.cancels && side == p.target_side

		if progress < IMPACT {
			start_y := box.y - chip_h * 0.2
			hover_y := landing.y + chip_h * 0.15
			cy: f32
			alpha := f32(1)
			switch {
			case progress < HOVER:
				t := smooth(progress / HOVER)
				cy = start_y + (hover_y - start_y) * t
				alpha = t
			case progress < LAND:
				t := smooth((progress - HOVER) / (LAND - HOVER))
				cy = hover_y + (ly - hover_y) * t
			case:
				cy = ly
				alpha = 1 - impact
			}
			w := max(tile_w * 1.5, landing.w * 0.8) * (1 - 0.35 * impact)
			h := chip_h * (1 - 0.35 * impact)
			chip := shared.Rect{lx - w / 2, cy - h / 2, w, h}
			fill := GP_TILE_CONST
			fill[3] = u8(math.round(255 * alpha))
			border := GP_TEAL
			border[3] = fill[3]
			text := GP_AMBER
			text[3] = fill[3]
			gp_box(v, chip, fill, border, 1.5)
			gp_math_text(v, chip_text, lx, cy, chip_font, text, s.fonts.math, .Center)
		}

		// Impact: a ring bursts out of the landing spot.
		if progress >= LAND && progress < 0.85 {
			t := clamp((progress - LAND) / (0.85 - LAND), 0, 1)
			ring := GP_TEAL
			if annihilates { ring = GP_AMBER }
			ring[3] = u8(math.round(220 * (1 - t)))
			gp_outline(v, gp_rect_grow(landing, 2 + 14 * t), 2, ring)
		}
		if annihilates && progress >= LAND && progress < 0.85 {
			t := clamp((progress - LAND) / (0.85 - LAND), 0, 1)
			zero := GP_AMBER
			zero[3] = u8(math.round(255 * math.sin(t * math.PI)))
			gp_text(v, "0", lx, ly - GP_TILE_H * 0.15 * t, src_font, zero, s.fonts.math, .Center)
		}
	}

	label_buf: [48]u8
	label: string
	amount := chip_text[len(sign):]
	if progress < REFLOW {
		if p.adding {
			label = fmt.bprintf(label_buf[:], "ADDING %s TO BOTH SIDES", amount)
		} else {
			label = fmt.bprintf(label_buf[:], "SUBTRACTING %s FROM BOTH SIDES", amount)
		}
	} else {
		label = p.cancels ? "CANCELLED · SIMPLIFYING" : "BOTH SIDES BALANCED"
	}
	gp_draw_animation_banner(v, box, label)
}

gp_draw_scale_animation :: proc(
	v: ^Gp_View,
	box: shared.Rect,
	a: Gameplay_Animation,
	payload: Gameplay_Scale_Animation,
) {
	s := v.s
	p := payload
	progress := clamp(a.elapsed / a.duration, 0, 1)
	src, res := &p.source_tokens, &p.result_tokens
	src_font := gp_formula_font_size(box, src.count)
	res_font := gp_formula_font_size(box, res.count)
	smooth :: proc(t: f32) -> f32 { return t * t * (3 - 2 * t) }

	// Timeline: chips rise beneath each side (a fraction bar draws for ÷), press
	// into the coefficient and the value, then the formula reflows into x = c'.
	ATTACH :: f32(0.3)
	MEET :: f32(0.52)
	IMPACT :: f32(0.66)
	REFLOW :: f32(0.62)

	attach := smooth(clamp(progress / ATTACH, 0, 1))
	meet := smooth(clamp((progress - ATTACH) / (MEET - ATTACH), 0, 1))
	impact := clamp((progress - MEET) / (IMPACT - MEET), 0, 1)
	reflow := smooth(clamp((progress - REFLOW) / (1 - REFLOW), 0, 1))

	// Landing spots: the coefficient (or x when there is none) and the right value.
	src_eq := gp_token_index_of(src, "=")
	coef_lo, coef_hi := -1, -1
	for i in 0 ..< src.count {
		if !p.cancelled[i] { continue }
		if coef_lo < 0 { coef_lo = i }
		coef_hi = i
	}
	left_target :=
		coef_lo >= 0 ? gp_tile_span(box, src.count, coef_lo, coef_hi) : gp_tile_span(box, src.count, 0, max(src_eq - 1, 0))
	left_side := gp_tile_span(box, src.count, 0, max(src_eq - 1, 0))
	right_side := gp_tile_span(box, src.count, p.value_lo, p.value_hi)

	// Formula tokens.
	for i in 0 ..< src.count {
		token := src.items[i]
		from := gp_formula_tile_rect(box, src.count, i)
		if p.cancelled[i] {
			gp_draw_transient_token(v, token, from, src_font, 1 - impact, true)
			continue
		}
		dest := p.alignment.source_to_result[i]
		if dest < 0 {
			gp_draw_transient_token(v, token, from, src_font, 1 - max(impact, reflow), true)
			continue
		}
		to := gp_formula_tile_rect(box, res.count, dest)
		gp_draw_reflow_token(v, token, from, to, src_font, res_font, reflow)
	}
	if reflow > 0 {
		for j in p.result_lo ..= p.result_hi {
			r := gp_formula_tile_rect(box, res.count, j)
			gp_draw_transient_token(v, res.items[j], r, res_font, reflow, true)
			gp_outline(
				v,
				r,
				1.5,
				{GP_TEAL[0], GP_TEAL[1], GP_TEAL[2], u8(math.round(140 * (1 - reflow)))},
			)
		}
	}

	// The equals sign pulses while the same factor lands on both sides.
	if progress < IMPACT && src_eq >= 0 {
		pulse := 0.5 + 0.5 * math.sin(progress * 4 * math.PI)
		c := GP_TEAL
		c[3] = u8(math.round(90 + 140 * pulse))
		gp_outline(v, gp_formula_tile_rect(box, src.count, src_eq), 2, c)
	}

	// Factor chips, one per side.
	chip_buf: [24]u8
	op := p.dividing ? "÷" : "×"
	factor_buf: [24]u8
	chip_text := fmt.bprintf(
		chip_buf[:],
		"%s%s",
		op,
		algebra.format_rational(p.factor, factor_buf[:]),
	)
	tile_w := gp_formula_tile_width(box, src.count)
	chip_h := GP_TILE_H * 0.62
	chip_font := src_font * 0.85
	for side in algebra.Side {
		whole := side == .Left ? left_side : right_side
		target := side == .Left ? left_target : right_side
		cx := whole.x + whole.w / 2
		below := whole.y + whole.h + chip_h * 0.75

		if progress < IMPACT {
			// Rise in under the side, then slide onto the coefficient / value.
			tx := target.x + target.w / 2
			ty := target.y + target.h / 2
			start := below + chip_h * 0.9
			x := cx + (tx - cx) * meet
			y := start + (below - start) * attach
			y = y + (ty - y) * meet
			alpha := attach * (1 - impact)
			w := max(tile_w * 1.5, target.w * 0.8) * (1 - 0.35 * impact)
			h := chip_h * (1 - 0.35 * impact)
			fill := GP_TILE_CONST
			fill[3] = u8(math.round(255 * alpha))
			border := GP_TEAL
			border[3] = fill[3]
			text := GP_AMBER
			text[3] = fill[3]

			// ÷ reads as a fraction: a bar spans the side until the chip lifts off.
			if p.dividing && meet < 1 {
				bar := GP_TEAL
				bar[3] = u8(math.round(220 * attach * (1 - meet)))
				gp_fill(v, {whole.x, whole.y + whole.h + 4, whole.w * attach, 2}, bar)
			}
			gp_box(v, {x - w / 2, y - h / 2, w, h}, fill, border, 1.5)
			gp_math_text(v, chip_text, x, y, chip_font, text, s.fonts.math, .Center)
		}

		// Impact: the coefficient collapses to 1 on the left; the value transforms on the right.
		if progress >= MEET && progress < 0.85 {
			t := clamp((progress - MEET) / (0.85 - MEET), 0, 1)
			ring := side == .Left ? GP_AMBER : GP_TEAL
			ring[3] = u8(math.round(220 * (1 - t)))
			gp_outline(v, gp_rect_grow(target, 2 + 14 * t), 2, ring)
			if side == .Left && coef_lo >= 0 {
				one := GP_AMBER
				one[3] = u8(math.round(255 * math.sin(t * math.PI)))
				lx, ly := target.x + target.w / 2, target.y + target.h / 2
				gp_text(
					v,
					"1",
					lx,
					ly - GP_TILE_H * 0.15 * t,
					src_font,
					one,
					s.fonts.math,
					.Center,
				)
			}
		}
	}

	label_buf: [48]u8
	label: string
	amount := chip_text[len(op):]
	if progress < REFLOW {
		verb := p.dividing ? "DIVIDING" : "MULTIPLYING"
		label = fmt.bprintf(label_buf[:], "%s BOTH SIDES BY %s", verb, amount)
	} else {
		label = "COEFFICIENT CLEARED · ISOLATING"
	}
	gp_draw_animation_banner(v, box, label)
}

gp_token_is_magnetic_destination :: proc(a: Gameplay_Magnet_Animation, index: int) -> bool {
	for i in 0 ..< a.pair_count {
		if a.destination_indices[i] == index { return true }
	}
	return false
}

// Half-turn orbit from `from` to `to`: x follows the circle around the midpoint, y is capped
// so long hops stay inside the formula box. A (moving right) passes over, B (moving left)
// passes under, because both turn the same way around their own midpoint.
gp_swap_orbit :: proc(from, to: shared.Rect, theta, cap: f32) -> (x, y: f32) {
	fx, fy := from.x + from.w / 2, from.y + from.h / 2
	tx, ty := to.x + to.w / 2, to.y + to.h / 2
	mx, my := (fx + tx) / 2, (fy + ty) / 2
	hx, hy := fx - mx, fy - my
	x = mx + hx * math.cos(theta) - hy * math.sin(theta)
	y = my + hy * math.cos(theta) + clamp(hx, -cap, cap) * math.sin(theta)
	return
}

gp_draw_swap_animation :: proc(
	v: ^Gp_View,
	box: shared.Rect,
	a: Gameplay_Animation,
	payload: Gameplay_Swap_Animation,
) {
	progress := clamp(a.elapsed / a.duration, 0, 1)
	eased := progress * progress * (3 - 2 * progress)
	theta := eased * math.PI

	count := payload.source_tokens.count
	font := gp_formula_font_size(box, count)
	a_lo := payload.swap_start
	op := a_lo + payload.swap_a_len
	b_lo := op + 1
	end := gp_swap_region_end(payload) // exclusive
	cap := box.h * 0.28
	if payload.shape == .Signed_Terms {
		// Both signs belong to their terms. Move the two complete signed
		// blocks, rather than treating either sign as an operator tile.
		for i in 0 ..< count {
			if i >= a_lo && i < end { continue }
			r := gp_formula_tile_rect(box, count, i)
			gp_draw_formula_token(v, payload.source_tokens.items[i], r, font, 255, true)
		}
		ghost := GP_TEAL
		ghost[3] = u8(math.round(40 + 90 * progress))
		for i in a_lo ..< end {
			gp_outline(v, gp_formula_tile_rect(box, count, i), 1.5, ghost)
		}
		for k in 0 ..< payload.swap_b_len {
			from := gp_formula_tile_rect(box, count, a_lo + payload.swap_a_len + k)
			to := gp_formula_tile_rect(box, count, a_lo + k)
			gp_draw_swap_token(
				v,
				payload.source_tokens.items[a_lo + payload.swap_a_len + k],
				from,
				to,
				theta,
				cap,
				font,
			)
		}
		for k in 0 ..< payload.swap_a_len {
			from := gp_formula_tile_rect(box, count, a_lo + k)
			to := gp_formula_tile_rect(box, count, a_lo + payload.swap_b_len + k)
			gp_draw_swap_token(
				v,
				payload.source_tokens.items[a_lo + k],
				from,
				to,
				theta,
				cap,
				font,
			)
		}
		gp_draw_animation_banner(v, box, "SWAPPING TERMS")
		return
	}
	if payload.shape == .Minus_Follows_B {
		// `A − B` becomes `−B + A`: the minus is B's sign, so it travels with
		// B to the front. A new plus fades in between the terms, and the rest
		// of the formula reflows to make room for the extra token.
		result_count := payload.result_tokens.count
		result_font := gp_formula_font_size(box, result_count)
		result_plus := a_lo + 1 + payload.swap_b_len
		result_a := result_plus + 1
		result_end := result_a + payload.swap_a_len // exclusive

		for i in 0 ..< count {
			if i >= a_lo && i < end { continue }
			result_index := i
			if i >= end { result_index += 1 }
			from := gp_formula_tile_rect(box, count, i)
			to := gp_formula_tile_rect(box, result_count, result_index)
			gp_draw_reflow_token(
				v,
				payload.source_tokens.items[i],
				from,
				to,
				font,
				result_font,
				eased,
			)
		}

		ghost := GP_TEAL
		ghost[3] = u8(math.round(40 + 90 * progress))
		for i in a_lo ..< result_end {
			if i == result_plus { continue }
			gp_outline(v, gp_formula_tile_rect(box, result_count, i), 1.5, ghost)
		}

		// The new plus has no source token; fade it in at its slot.
		if result_plus < result_count {
			gp_draw_transient_token(
				v,
				payload.result_tokens.items[result_plus],
				gp_formula_tile_rect(box, result_count, result_plus),
				result_font,
				eased,
				true,
			)
		}

		// Signed B (minus + magnitude) first, underneath; then A on top.
		for k in 0 ..< payload.swap_b_len + 1 {
			from := gp_formula_tile_rect(box, count, op + k)
			to := gp_formula_tile_rect(box, result_count, a_lo + k)
			gp_draw_swap_token_reflow(
				v,
				payload.source_tokens.items[op + k],
				from,
				to,
				theta,
				cap,
				font,
				result_font,
				eased,
			)
		}
		for k in 0 ..< payload.swap_a_len {
			from := gp_formula_tile_rect(box, count, a_lo + k)
			to := gp_formula_tile_rect(box, result_count, result_a + k)
			gp_draw_swap_token_reflow(
				v,
				payload.source_tokens.items[a_lo + k],
				from,
				to,
				theta,
				cap,
				font,
				result_font,
				eased,
			)
		}
		gp_draw_animation_banner(v, box, "SWAPPING TERMS")
		return
	}
	if payload.shape == .Minus_Leads_A {
		// The leading sign travels with term A and lands in the new operator
		// slot. Reflow the rest of the formula at the same time, so the right
		// side slides into the space freed by the removed plus token.
		sign_index := a_lo
		result_count := payload.result_tokens.count
		result_font := gp_formula_font_size(box, result_count)
		result_op := sign_index + payload.swap_b_len
		result_magnitude := result_op + 1
		destination_end := result_magnitude + payload.swap_a_len - 1

		for i in 0 ..< count {
			if i >= sign_index && i < end { continue }
			if i == op { continue }
			result_index := i
			if i >= end { result_index -= 1 }
			from := gp_formula_tile_rect(box, count, i)
			to := gp_formula_tile_rect(box, result_count, result_index)
			gp_draw_reflow_token(
				v,
				payload.source_tokens.items[i],
				from,
				to,
				font,
				result_font,
				eased,
			)
		}

		ghost := GP_TEAL
		ghost[3] = u8(math.round(40 + 90 * progress))
		for i in sign_index ..< destination_end {
			gp_outline(v, gp_formula_tile_rect(box, result_count, i), 1.5, ghost)
		}

		for k in 0 ..< payload.swap_b_len {
			from := gp_formula_tile_rect(box, count, b_lo + k)
			to := gp_formula_tile_rect(box, result_count, sign_index + k)
			gp_draw_swap_token_reflow(
				v,
				payload.source_tokens.items[b_lo + k],
				from,
				to,
				theta,
				cap,
				font,
				result_font,
				eased,
			)
		}

		sign_from := gp_formula_tile_rect(box, count, sign_index)
		sign_to := gp_formula_tile_rect(box, result_count, result_op)
		gp_draw_swap_token_reflow(
			v,
			payload.source_tokens.items[sign_index],
			sign_from,
			sign_to,
			theta,
			cap,
			font,
			result_font,
			eased,
		)
		for k in 0 ..< payload.swap_a_len - 1 {
			from := gp_formula_tile_rect(box, count, a_lo + 1 + k)
			to := gp_formula_tile_rect(box, result_count, result_magnitude + k)
			gp_draw_swap_token_reflow(
				v,
				payload.source_tokens.items[a_lo + 1 + k],
				from,
				to,
				theta,
				cap,
				font,
				result_font,
				eased,
			)
		}

		// The source plus has no matching token in `A − B`; fade it as the
		// signed term's minus sign takes the operator's destination.
		plus_rect := gp_formula_tile_rect(box, count, op)
		gp_draw_transient_token(
			v,
			payload.source_tokens.items[op],
			plus_rect,
			font,
			1 - eased,
			true,
		)
		gp_draw_animation_banner(v, box, "SWAPPING TERMS")
		return
	}

	// Everything outside the swapped region stays put.
	for i in 0 ..< count {
		if i >= a_lo && i < end { continue }
		r := gp_formula_tile_rect(box, count, i)
		gp_draw_formula_token(v, payload.source_tokens.items[i], r, font, 255, true)
	}

	// Destination slots fade in as a hint of where each term is heading.
	ghost := GP_TEAL
	ghost[3] = u8(math.round(40 + 90 * progress))
	for i in a_lo ..< end {
		if i == a_lo + payload.swap_b_len { continue } 	// the operator slot is drawn below
		gp_outline(v, gp_formula_tile_rect(box, count, i), 1.5, ghost)
	}

	// The operator slides to its new slot (a no-op when both terms have the same length).
	op_from := gp_formula_tile_rect(box, count, op)
	op_to := gp_formula_tile_rect(box, count, a_lo + payload.swap_b_len)
	op_rect := op_from
	op_rect.x += (op_to.x - op_from.x) * eased
	op_rect.y += (op_to.y - op_from.y) * eased
	gp_fill(v, op_rect, {5, 16, 24, 255})
	gp_draw_formula_token(v, payload.source_tokens.items[op], op_rect, font, 255, true)

	// B first (underneath), then A on top.
	for k in 0 ..< payload.swap_b_len {
		from := gp_formula_tile_rect(box, count, b_lo + k)
		to := gp_formula_tile_rect(box, count, a_lo + k)
		gp_draw_swap_token(v, payload.source_tokens.items[b_lo + k], from, to, theta, cap, font)
	}
	for k in 0 ..< payload.swap_a_len {
		from := gp_formula_tile_rect(box, count, a_lo + k)
		to := gp_formula_tile_rect(box, count, a_lo + payload.swap_b_len + 1 + k)
		gp_draw_swap_token(v, payload.source_tokens.items[a_lo + k], from, to, theta, cap, font)
	}

	gp_draw_animation_banner(v, box, "SWAPPING TERMS")
}

gp_draw_swap_token :: proc(
	v: ^Gp_View,
	token: algebra.Token,
	from, to: shared.Rect,
	theta, cap, font: f32,
) {
	x, y := gp_swap_orbit(from, to, theta, cap)
	r := shared.Rect{x - from.w / 2, y - from.h / 2, from.w, from.h}
	gp_fill(v, r, {5, 16, 24, 255}) // hide whatever it passes over
	gp_draw_formula_token(v, token, r, font, 255, true)
	gp_outline(v, r, 1.5, GP_TEAL)
}

gp_draw_reflow_token :: proc(
	v: ^Gp_View,
	token: algebra.Token,
	from, to: shared.Rect,
	from_font, to_font, progress: f32,
) {
	r := shared.Rect {
		x = from.x + (to.x - from.x) * progress,
		y = from.y + (to.y - from.y) * progress,
		w = from.w + (to.w - from.w) * progress,
		h = from.h + (to.h - from.h) * progress,
	}
	font := from_font + (to_font - from_font) * progress
	gp_draw_formula_token(v, token, r, font, 255, true)
}

gp_draw_swap_token_reflow :: proc(
	v: ^Gp_View,
	token: algebra.Token,
	from, to: shared.Rect,
	theta, cap, from_font, to_font, progress: f32,
) {
	x, y := gp_swap_orbit(from, to, theta, cap)
	w := from.w + (to.w - from.w) * progress
	h := from.h + (to.h - from.h) * progress
	r := shared.Rect{x - w / 2, y - h / 2, w, h}
	font := from_font + (to_font - from_font) * progress
	gp_fill(v, r, {5, 16, 24, 255})
	gp_draw_formula_token(v, token, r, font, 255, true)
	gp_outline(v, r, 1.5, GP_TEAL)
}
