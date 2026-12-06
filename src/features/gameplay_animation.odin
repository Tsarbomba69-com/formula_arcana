package features

import "../algebra"

// Formula animations: payload types, playback timing, and the preparers that
// build each payload from a move's source and result tokens. Drawing lives in
// gameplay_animation_view.odin.

Gameplay_No_Animation :: struct {}

Gameplay_Distribution_Animation :: struct {
	source_tokens:    algebra.Token_List,
	result_tokens:    algebra.Token_List, // cross-faded in while the source settles out
	multiplier_index: int,
	target_indices:   [algebra.MAX_TERMS]int,
	target_count:     int,
}

Gameplay_Magnet_Animation :: struct {
	source_tokens:       algebra.Token_List,
	result_tokens:       algebra.Token_List,
	source_indices:      [algebra.MAX_TOKENS]int,
	destination_indices: [algebra.MAX_TOKENS]int,
	pair_count:          int,
}

// How the signs around a commuted pair behave; each shape is drawn differently.
Swap_Shape :: enum {
	Plain, // `A op B` → `B op A`: the operator slides, the terms orbit
	Signed_Terms, // `s₁A s₂B` → `s₂B s₁A`: both signs travel with their terms
	Minus_Leads_A, // `−B + A` → `A − B`: term A (here `−B`) carries its leading minus, the plus fades
	Minus_Follows_B, // `A − B` → `−B + A`: the minus travels with B, a plus appears
}

Gameplay_Swap_Animation :: struct {
	source_tokens: algebra.Token_List,
	result_tokens: algebra.Token_List,
	shape:         Swap_Shape,
	swap_start:    int, // first token of the swapped region
	swap_a_len:    int, // tokens in term A (left of the operator)
	swap_b_len:    int, // tokens in term B (right of the operator)
}

// Add/Subtract to both sides: an operand chip drops onto each side, cancels the
// target term on one side and merges into (or joins) the other, then the formula
// reflows into the result. No other terms are combined.
Gameplay_Balance_Animation :: struct {
	source_tokens:      algebra.Token_List,
	result_tokens:      algebra.Token_List,
	adding:             bool, // chip reads "+c" (true) or "−c"
	coef:               algebra.Rational, // magnitude of the operand: 4, 1/2
	var_name:           u8, // 0 for a constant operand
	target_side:        algebra.Side,
	cancels:            bool, // the target term disappears from the result
	cancelled:          [algebra.MAX_TOKENS]bool, // source tokens that annihilate with the chip
	merge_lo, merge_hi: int, // source term on the other side the chip merges into; -1 if none
	alignment:          Token_Alignment, // surviving source tokens glide, the rest fade
}

// Divide / Multiply both sides on "ax = c": a "÷a" / "×k" chip attaches beneath
// each side, annihilates the coefficient (and its sign) on the left, merges into
// the constant on the right (c → c/a), then the formula reflows into "x = …".
Gameplay_Scale_Animation :: struct {
	source_tokens:        algebra.Token_List,
	result_tokens:        algebra.Token_List,
	dividing:             bool, // chip reads "÷a" (true) or "×k"
	factor:               algebra.Rational, // the coefficient divided by, or the reciprocal multiplied by
	cancelled:            [algebra.MAX_TOKENS]bool, // coefficient tokens (sign and number) cleared by the chip
	alignment:            Token_Alignment, // only x and = are mapped; the value morphs separately
	value_lo, value_hi:   int, // source tokens of the right-hand value (c)
	result_lo, result_hi: int, // result tokens of the new value (c/a or c·k)
}

// Which source token lands in which result slot. -1 / false: no counterpart, so
// the token fades out (source) or in (result).
Token_Alignment :: struct {
	source_to_result: [algebra.MAX_TOKENS]int,
	result_matched:   [algebra.MAX_TOKENS]bool,
}

gp_alignment_empty :: proc() -> (a: Token_Alignment) {
	for i in 0 ..< algebra.MAX_TOKENS { a.source_to_result[i] = -1 }
	return
}

Gameplay_Animation_Payload :: union {
	Gameplay_No_Animation,
	Gameplay_Distribution_Animation,
	Gameplay_Magnet_Animation,
	Gameplay_Balance_Animation,
	Gameplay_Scale_Animation,
	Gameplay_Swap_Animation, // Commute: term A and term B orbit into each other's slot
	Gameplay_Restart_Animation, // Restart: the formula melts back to the start
}

// Restart: the abandoned formula melts away and the start formula re-forms from
// the puddles. Built as a forward timeline start → abandoned and played as a
// rewind, so it shares the undo overlay and melt with no special cases.
Gameplay_Restart_Animation :: struct {
	source_tokens: algebra.Token_List, // the puzzle's start formula
	result_tokens: algebra.Token_List, // the formula being abandoned
}

Gp_Restart_Formula :: enum {
	Source,
	Result,
}

// Presence (1 = solid … 0 = gone) of token `index` of `count` at forward time
// t ∈ [0, 1]. The start formula melts during the first half and the abandoned one
// forms during the second, each token slightly staggered across the formula.
gp_restart_presence :: proc(t: f32, index, count: int, formula: Gp_Restart_Formula) -> f32 {
	STAGGER :: f32(0.25)
	phase := formula == .Source ? t / 0.5 : (t - 0.5) / 0.5
	offset := count > 1 ? STAGGER * f32(index) / f32(count - 1) : 0
	local := clamp((phase - offset) / (1 - STAGGER), 0, 1)
	return formula == .Source ? 1 - local : local
}

GP_RESTART_DURATION :: f32(1.6)

gameplay_restart_animation :: proc(start, abandoned: algebra.Equation) -> (a: Gameplay_Animation) {
	a.source = start
	a.result = abandoned
	a.duration = GP_RESTART_DURATION
	a.playback = .Rewind
	algebra.label_set(&a.caption, "Back to the start")
	a.payload = Gameplay_Restart_Animation {
		source_tokens = algebra.tokenize(start),
		result_tokens = algebra.tokenize(abandoned),
	}
	return
}

// Forward plays a move; Rewind plays the same move backwards on undo.
// Draw code never flips time itself: it reads gameplay_animation_time.
Gameplay_Playback :: enum {
	Forward,
	Rewind,
}

Gameplay_Animation :: struct {
	elapsed:  f32, // playback clock: 0 → duration, advanced at gameplay_playback_rate
	duration: f32, // length of the move's own timeline, in seconds at forward speed
	source:   algebra.Equation, // always the move's "before", whatever the playback
	result:   algebra.Equation, // always the move's "after"
	payload:  Gameplay_Animation_Payload,
	playback: Gameplay_Playback,
	caption:  algebra.Label, // Rewind: the undone step's title, e.g. "Divide by 3"
}

// Rewinds replay a move the player already watched, so they run faster.
GP_REWIND_RATE :: f32(1.75)

gameplay_playback_rate :: proc(playback: Gameplay_Playback) -> f32 {
	return playback == .Rewind ? GP_REWIND_RATE : 1
}

// Position on the move's own timeline (0 = before the move, duration = after it).
gameplay_animation_time :: proc(a: Gameplay_Animation) -> f32 {
	t := clamp(a.elapsed, 0, a.duration)
	return a.playback == .Rewind ? a.duration - t : t
}

GP_DISTRIBUTION_PASS_DURATION :: f32(0.52)
GP_DISTRIBUTION_SETTLE_DURATION :: f32(0.24)
GP_MAGNET_DURATION :: f32(0.72)
GP_MAGNET_FADE_START :: f32(0.8) // share of the magnet timeline before it cross-fades to the result
GP_SWAP_DURATION :: f32(0.9)
GP_BALANCE_DURATION :: f32(1.6)
GP_SCALE_DURATION :: f32(1.5)

// The animation for `move` taking `before` to `after`, played forward. Apply and
// undo both build from here, so every move animation can also be rewound.
//
// Every preparer has the same shape: (source, result, move) -> (payload,
// duration, ok). ok == false means no animation; the result just appears.
gameplay_move_animation :: proc(
	before, after: algebra.Equation,
	move: algebra.Move,
) -> (
	animation: Gameplay_Animation,
	ok: bool,
) {
	animation.source = before
	animation.result = after
	#partial switch move.kind {
	case .Distribute:
		animation.payload, animation.duration, ok = gameplay_prepare_distribution_animation(
				before,
				after,
				move,
			)
	case .Add_To_Both, .Subtract_From_Both:
		animation.payload, animation.duration, ok = gameplay_prepare_balance_animation(
				before,
				after,
				move,
			)
	case .Divide_Both, .Multiply_Both:
		animation.payload, animation.duration, ok = gameplay_prepare_scale_animation(
				before,
				after,
				move,
			)
	case .Combine_Constants, .Combine_Like_Terms:
		animation.payload, animation.duration, ok = gameplay_prepare_magnet_animation(
				before,
				after,
				move,
			)
	case .Multiply_Constants:
		animation.payload, animation.duration, ok = gameplay_prepare_product_animation(
				before,
				after,
				move,
			)
	case .Swap_Sides:
		animation.payload, animation.duration, ok = gameplay_prepare_sides_animation(
				before,
				after,
				move,
			)
	case .Commute:
		animation.payload, animation.duration, ok = gameplay_prepare_swap_animation(
				before,
				after,
				move,
			)
	}
	if !ok { return {}, false }
	return animation, true
}

// Distribute: the multiplier visits each term inside the brackets in turn.
gameplay_prepare_distribution_animation :: proc(
	source, result: algebra.Equation,
	move: algebra.Move,
) -> (
	animation: Gameplay_Distribution_Animation,
	duration: f32,
	ok: bool,
) {
	animation.multiplier_index = -1
	animation.source_tokens = algebra.tokenize(source)
	animation.result_tokens = algebra.tokenize(result)
	tokens := &animation.source_tokens
	open_index := -1
	for i in 0 ..< tokens.count {
		token := tokens.items[i]
		if token.term == move.target &&
		   token.kind == .Paren &&
		   algebra.label_str(&token.text) == "(" {
			open_index = i
			break
		}
	}
	if open_index < 0 { return }

	for i := open_index - 1; i >= 0; i -= 1 {
		token := tokens.items[i]
		if token.kind == .Operator { continue }
		if token.term == move.target { animation.multiplier_index = i }
		break
	}
	if animation.multiplier_index < 0 { return }

	first := open_index + 1
	for first < tokens.count && tokens.items[first].kind == .Operator {
		first += 1
	}
	if first >= tokens.count { return }
	animation.target_indices[animation.target_count] = first
	animation.target_count += 1

	depth := 1
	for i := open_index + 1; i < tokens.count; i += 1 {
		token := tokens.items[i]
		if token.kind == .Paren {
			text := algebra.label_str(&token.text)
			if text == "(" { depth += 1 }
			if text == ")" { depth -= 1 }
			if depth == 0 { break }
		}
		if depth == 1 && token.kind == .Operator {
			text := algebra.label_str(&token.text)
			if text != "+" && text != "−" { continue }
			next := i + 1
			for next < tokens.count && tokens.items[next].kind == .Operator {
				next += 1
			}

			if next == first { continue }
			if next < tokens.count && animation.target_count < algebra.MAX_TERMS {
				animation.target_indices[animation.target_count] = next
				animation.target_count += 1
			}
		}
	}
	duration =
		f32(animation.target_count) * GP_DISTRIBUTION_PASS_DURATION +
		GP_DISTRIBUTION_SETTLE_DURATION
	return animation, duration, true
}

// Combine: like terms are pulled into the combined term (provenance from algebra).
gameplay_prepare_magnet_animation :: proc(
	source, result: algebra.Equation,
	move: algebra.Move,
) -> (
	animation: Gameplay_Magnet_Animation,
	duration: f32,
	ok: bool,
) {
	animation.source_tokens = algebra.tokenize(source)
	animation.result_tokens = algebra.tokenize(result)
	mapping := algebra.move_animation_map(source, result, move)
	for pair in mapping.pairs[:mapping.count] {
		animation.source_indices[animation.pair_count] = pair.source_token
		animation.destination_indices[animation.pair_count] = pair.destination_token
		animation.pair_count += 1
	}
	if animation.pair_count == 0 { return }
	return animation, GP_MAGNET_DURATION, true
}

// Multiply constants: the tiles of "a × b" (numbers and the × between them) are
// pulled into the single number that replaces them. Everything before the
// product is unchanged, so the product's first tile index is also the index of
// its value in the result.
gameplay_prepare_product_animation :: proc(
	source, result: algebra.Equation,
	move: algebra.Move,
) -> (
	animation: Gameplay_Magnet_Animation,
	duration: f32,
	ok: bool,
) {
	animation.source_tokens = algebra.tokenize(source)
	animation.result_tokens = algebra.tokenize(result)
	src, res := &animation.source_tokens, &animation.result_tokens
	lo, hi := -1, -1
	for i in 0 ..< src.count {
		if src.items[i].term != move.target { continue }
		if lo < 0 { lo = i }
		hi = i
	}
	if lo < 0 || lo >= res.count || res.items[lo].kind != .Constant { return }
	for i in lo ..= hi {
		// Every tile of the product, including the × operator between its factors.
		animation.source_indices[animation.pair_count] = i
		animation.destination_indices[animation.pair_count] = lo
		animation.pair_count += 1
	}
	if animation.pair_count < 2 { return }
	return animation, GP_MAGNET_DURATION, true
}

gp_token_index_of :: proc(tokens: ^algebra.Token_List, text: string) -> int {
	for i in 0 ..< tokens.count {
		if tokens.items[i].kind == .Operator && algebra.label_str(&tokens.items[i].text) == text {
			return i
		}
	}
	return -1
}

// Longest common subsequence between the source (minus `skip`) and the result,
// so unchanged tokens can glide to their new slot while the rest fades.
// `matched` is how many source tokens found a counterpart.
gp_align_tokens :: proc(
	src, res: ^algebra.Token_List,
	skip: ^[algebra.MAX_TOKENS]bool,
) -> (
	alignment: Token_Alignment,
	matched: int,
) {
	alignment = gp_alignment_empty()
	n, m := src.count, res.count
	dp: [algebra.MAX_TOKENS + 1][algebra.MAX_TOKENS + 1]int
	for i := n - 1; i >= 0; i -= 1 {
		for j := m - 1; j >= 0; j -= 1 {
			if !skip[i] && gp_token_same(src.items[i], res.items[j]) {
				dp[i][j] = dp[i + 1][j + 1] + 1
			} else {
				dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
			}
		}
	}
	i, j := 0, 0
	for i < n && j < m {
		if !skip[i] &&
		   gp_token_same(src.items[i], res.items[j]) &&
		   dp[i][j] == dp[i + 1][j + 1] + 1 {
			alignment.source_to_result[i] = j
			alignment.result_matched[j] = true
			i += 1
			j += 1
		} else if dp[i + 1][j] >= dp[i][j + 1] {
			i += 1
		} else {
			j += 1
		}
	}
	return alignment, dp[0][0]
}

// Add / subtract to both sides: see Gameplay_Balance_Animation.
gameplay_prepare_balance_animation :: proc(
	source, result: algebra.Equation,
	move: algebra.Move,
) -> (
	animation: Gameplay_Balance_Animation,
	duration: f32,
	ok: bool,
) {
	animation.source_tokens = algebra.tokenize(source)
	animation.result_tokens = algebra.tokenize(result)
	src, res := &animation.source_tokens, &animation.result_tokens
	animation.adding = move.kind == .Add_To_Both
	animation.coef = move.operand.coef
	animation.target_side = move.side
	animation.merge_lo, animation.merge_hi = -1, -1
	equals := gp_token_index_of(src, "=")
	if equals < 0 || src.count == 0 { return }
	if move.operand.has_var {
		for i in 0 ..< src.count {
			if src.items[i].kind == .Variable {
				animation.var_name = algebra.label_str(&src.items[i].text)[0]
				break
			}
		}
		if animation.var_name == 0 { animation.var_name = 'x' }
	}

	// The target term (and its sign) annihilates with the chip.
	animation.cancels = true
	side_lo, side_hi := 0, equals // exclusive
	other_lo, other_hi := equals + 1, src.count
	if move.side == .Right {
		side_lo, side_hi, other_lo, other_hi = other_lo, other_hi, side_lo, side_hi
	}
	first := -1
	for i in side_lo ..< side_hi {
		if src.items[i].term == move.target && move.target != algebra.NO_EXPR {
			animation.cancelled[i] = true
			if first < 0 { first = i }
		}
	}
	if first < 0 { return }
	if first > side_lo && src.items[first - 1].kind == .Operator {
		sign := algebra.label_str(&src.items[first - 1].text)
		if sign == "+" || sign == "−" { animation.cancelled[first - 1] = true }
	}

	// The chip merges into the first like term on the other side, as the rewrite
	// does. A term spans from its first tile to its last: the operators inside a
	// group ("3(x − 4)") or a product ("2 × 3") belong to no term, so a tile-by-tile
	// scan would mistake the x or 4 inside the brackets for a plain term. Groups
	// and products are never merged into; with no like term the chip lands where
	// the new term appears at the end of that side.
	for i := other_lo; i < other_hi; i += 1 {
		term := src.items[i].term
		if term == algebra.NO_EXPR { continue }
		lo, hi := i, i
		for k in i + 1 ..< other_hi {
			if src.items[k].term == term { hi = k }
		}
		has_var, plain := false, true
		for k in lo ..= hi {
			#partial switch src.items[k].kind {
			case .Variable: has_var = true
			case .Paren, .Operator: plain = false
			}
		}
		if plain && has_var == move.operand.has_var {
			animation.merge_lo, animation.merge_hi = lo, hi
			break
		}
		i = hi // skip the rest of this term
	}

	animation.alignment, _ = gp_align_tokens(src, res, &animation.cancelled)
	return animation, GP_BALANCE_DURATION, true
}

// Maps "ax = c" → "x = c'": the tokens before x on the left are the coefficient
// (a number and/or a leading minus); x and = keep a counterpart, the right-hand
// value is replaced. Not an LCS: in "−x = 5" → "x = −5" an LCS would pair the
// two 5s, while the animation shows 5 turning into −5. No animation for any
// other shape.
gameplay_prepare_scale_animation :: proc(
	source, result: algebra.Equation,
	move: algebra.Move,
) -> (
	animation: Gameplay_Scale_Animation,
	duration: f32,
	ok: bool,
) {
	animation.source_tokens = algebra.tokenize(source)
	animation.result_tokens = algebra.tokenize(result)
	src, res := &animation.source_tokens, &animation.result_tokens
	animation.dividing = move.kind == .Divide_Both
	animation.factor = move.operand.coef
	animation.alignment = gp_alignment_empty()

	src_eq := gp_token_index_of(src, "=")
	res_eq := gp_token_index_of(res, "=")
	if src_eq < 1 || res_eq < 1 { return }

	src_var, res_var := -1, -1
	for i in 0 ..< src_eq { if src.items[i].kind == .Variable { src_var = i } }
	for j in 0 ..< res_eq { if res.items[j].kind == .Variable { res_var = j } }
	if src_var < 0 || res_var < 0 { return }

	for i in 0 ..< src_var { animation.cancelled[i] = true }
	animation.alignment.source_to_result[src_var] = res_var
	animation.alignment.source_to_result[src_eq] = res_eq
	animation.alignment.result_matched[res_var] = true
	animation.alignment.result_matched[res_eq] = true
	animation.value_lo, animation.value_hi = src_eq + 1, src.count - 1
	animation.result_lo, animation.result_hi = res_eq + 1, res.count - 1
	if animation.value_lo > animation.value_hi || animation.result_lo > animation.result_hi {
		return
	}
	return animation, GP_SCALE_DURATION, true
}

gp_token_same :: proc(a, b: algebra.Token) -> bool {
	x, y := a, b
	return a.kind == b.kind && algebra.label_str(&x.text) == algebra.label_str(&y.text)
}

// One past the last source token the swap moves. Signed_Terms blocks carry
// their own signs (swap_b_len includes B's sign), so there is no separate
// operator between them; every other shape has one operator tile between A and B.
gp_swap_region_end :: proc(p: Gameplay_Swap_Animation) -> int {
	if p.shape == .Signed_Terms { return p.swap_start + p.swap_a_len + p.swap_b_len }
	return p.swap_start + p.swap_a_len + 1 + p.swap_b_len
}

// True when a[a_at ..< a_at+n] and b[b_at ..< b_at+n] hold the same tokens.
// Out-of-range spans never match.
gp_ranges_match :: proc(
	a: ^algebra.Token_List,
	a_at: int,
	b: ^algebra.Token_List,
	b_at, n: int,
) -> bool {
	if n < 0 || a_at < 0 || b_at < 0 || a_at + n > a.count || b_at + n > b.count { return false }
	for k in 0 ..< n {
		if !gp_token_same(a.items[a_at + k], b.items[b_at + k]) { return false }
	}
	return true
}

gp_token_is_op :: proc(t: algebra.Token, text: string) -> bool {
	x := t
	return t.kind == .Operator && algebra.label_str(&x.text) == text
}

gp_token_is_paren :: proc(t: algebra.Token, text: string) -> bool {
	x := t
	return t.kind == .Paren && algebra.label_str(&x.text) == text
}

// A constant/variable token glued to its neighbour (the "2" in "2x") belongs to the same term.
gp_token_is_atom :: proc(t: algebra.Token) -> bool {
	return t.kind == .Constant || t.kind == .Variable || t.kind == .Paren
}

// Commute: two adjacent terms orbit into each other's slot. Rather than trust
// token→term ids, the two blocks are found by diffing the token streams.
gameplay_prepare_swap_animation :: proc(
	source, result: algebra.Equation,
	_: algebra.Move,
) -> (
	animation: Gameplay_Swap_Animation,
	duration: f32,
	ok: bool,
) {
	animation.source_tokens = algebra.tokenize(source)
	animation.result_tokens = algebra.tokenize(result)
	src, res := &animation.source_tokens, &animation.result_tokens
	if src.count < 3 { return }
	switch {
	case res.count == src.count + 1: ok = gp_match_minus_follows_b(&animation, src, res)
	case res.count + 1 == src.count: ok = gp_match_minus_leads_a(&animation, src, res)
	case res.count == src.count:
		ok = gp_match_signed_terms(&animation, src, res) || gp_match_plain(&animation, src, res)
	}
	if !ok { return }
	return animation, GP_SWAP_DURATION, true
}

// Swap sides: `A = B` → `B = A`, the Plain swap shape with "=" as its operator.
// Split on the "=" tile itself: a token shared by both sides (a leading "−")
// would fool the diff-based Plain matcher.
gameplay_prepare_sides_animation :: proc(
	source, result: algebra.Equation,
	_: algebra.Move,
) -> (
	animation: Gameplay_Swap_Animation,
	duration: f32,
	ok: bool,
) {
	animation.source_tokens = algebra.tokenize(source)
	animation.result_tokens = algebra.tokenize(result)
	src, res := &animation.source_tokens, &animation.result_tokens
	equals := gp_token_index_of(src, "=")
	if equals <= 0 || equals >= src.count - 1 || res.count != src.count { return }
	a_len, b_len := equals, src.count - equals - 1
	if !gp_token_is_op(res.items[b_len], "=") ||
	   !gp_ranges_match(src, equals + 1, res, 0, b_len) ||
	   !gp_ranges_match(src, 0, res, b_len + 1, a_len) { return }
	animation.shape = .Plain
	animation.swap_start = 0
	animation.swap_a_len = a_len
	animation.swap_b_len = b_len
	return animation, GP_SWAP_DURATION, true
}

// `A − B` → `−B + A`: the result gains a unary-minus token.
//   source: prefix A − B suffix        result: prefix − B + A suffix
gp_match_minus_follows_b :: proc(
	animation: ^Gameplay_Swap_Animation,
	src, res: ^algebra.Token_List,
) -> bool {
	for start in 0 ..< src.count {
		if !gp_ranges_match(src, 0, res, 0, start) { break }
		if !gp_token_is_op(res.items[start], "−") { continue }
		for a_len in 1 ..< src.count - start {
			op := start + a_len
			if !gp_token_is_op(src.items[op], "−") { continue }
			for b_len in 1 ..< src.count - op {
				end := op + b_len + 1
				// result: prefix − B + A suffix → start + 1 + b_len + 1 + a_len tokens before the suffix
				if start + a_len + b_len + 2 > res.count ||
				   !gp_token_is_op(res.items[start + b_len + 1], "+") ||
				   !gp_ranges_match(src, op + 1, res, start + 1, b_len) ||
				   !gp_ranges_match(src, start, res, start + b_len + 2, a_len) ||
				   !gp_ranges_match(src, end, res, end + 1, src.count - end) { continue }
				animation^ = {
					source_tokens = src^,
					result_tokens = res^,
					shape         = .Minus_Follows_B,
					swap_start    = start,
					swap_a_len    = a_len,
					swap_b_len    = b_len,
				}
				return true
			}
		}
	}
	return false
}

// `−B + A` → `A − B`: the result loses the leading unary-minus token.
//   source: prefix − B + A suffix      result: prefix A − B suffix
// Term A of the payload is the signed `−B`, so its minus travels with it.
gp_match_minus_leads_a :: proc(
	animation: ^Gameplay_Swap_Animation,
	src, res: ^algebra.Token_List,
) -> bool {
	for start in 0 ..< src.count {
		if !gp_ranges_match(src, 0, res, 0, start) { break }
		if !gp_token_is_op(src.items[start], "−") { continue }
		for b_len in 1 ..< src.count - start - 1 {
			plus := start + b_len + 1
			if plus >= src.count || !gp_token_is_op(src.items[plus], "+") { continue }
			for a_len in 1 ..< src.count - plus { 	// A may end the formula (right-hand side)
				end := plus + a_len + 1
				if start + a_len + b_len + 1 > res.count ||
				   !gp_token_is_op(res.items[start + a_len], "−") ||
				   !gp_ranges_match(src, plus + 1, res, start, a_len) ||
				   !gp_ranges_match(src, start + 1, res, start + a_len + 1, b_len) ||
				   !gp_ranges_match(src, end, res, end - 1, src.count - end) { continue }
				animation^ = {
					source_tokens = src^,
					result_tokens = res^,
					shape         = .Minus_Leads_A,
					swap_start    = start,
					swap_a_len    = b_len + 1,
					swap_b_len    = a_len,
				}
				return true
			}
		}
	}
	return false
}

// One past the last token of the term starting at `start`. A term runs until a
// `+`/`−` outside its own brackets, the `)` closing the group it sits in, `=`,
// or the end of its side. Token term ids cannot tell terms apart here: every
// tile inside a group carries the group's id.
gp_term_end :: proc(tokens: ^algebra.Token_List, start: int) -> int {
	if start >= tokens.count { return tokens.count }
	side := tokens.items[start].side
	depth := 0
	for i in start ..< tokens.count {
		token := tokens.items[i]
		if token.side != side || gp_token_is_op(token, "=") { return i }
		if gp_token_is_paren(token, "(") { depth += 1 }
		if gp_token_is_paren(token, ")") {
			if depth == 0 { return i }
			depth -= 1
		}
		if i > start &&
		   depth == 0 &&
		   (gp_token_is_op(token, "+") || gp_token_is_op(token, "−")) {
			return i
		}
	}
	return tokens.count
}

// `s₁ A s₂ B` → `s₂ B s₁ A` as two signed blocks, whichever order they are in;
// also inside a group: "3(x + 2 − 5)" → "3(x − 5 + 2)".
gp_match_signed_terms :: proc(
	animation: ^Gameplay_Swap_Animation,
	src, res: ^algebra.Token_List,
) -> bool {
	is_sign :: proc(t: algebra.Token) -> bool {return(
			gp_token_is_op(t, "+") ||
			gp_token_is_op(t, "−") \
		)}
	is_term_start :: proc(t: algebra.Token) -> bool {
		return t.kind == .Constant || t.kind == .Variable || gp_token_is_paren(t, "(")
	}
	for start in 0 ..< src.count {
		if !is_sign(src.items[start]) || start + 1 >= src.count { continue }
		if !is_term_start(src.items[start + 1]) { continue }
		separator := gp_term_end(src, start + 1)
		if separator >= src.count || !is_sign(src.items[separator]) { continue }
		second_start := separator + 1
		if second_start >= src.count || !is_term_start(src.items[second_start]) { continue }
		second_end := gp_term_end(src, second_start)

		first_len := separator - start // sign + term A
		second_len := second_end - second_start // term B (its sign is the separator)
		result_first_sign := start + second_len + 1
		result_first_start := result_first_sign + 1
		if result_first_start + first_len - 1 != second_end ||
		   second_end > res.count ||
		   !gp_token_same(res.items[start], src.items[separator]) ||
		   !gp_token_same(res.items[result_first_sign], src.items[start]) ||
		   !gp_ranges_match(src, 0, res, 0, start) ||
		   !gp_ranges_match(src, second_start, res, start + 1, second_len) ||
		   !gp_ranges_match(src, start + 1, res, result_first_start, first_len - 1) ||
		   !gp_ranges_match(src, second_end, res, second_end, src.count - second_end) {
			continue
		}
		animation^ = {
			source_tokens = src^,
			result_tokens = res^,
			shape         = .Signed_Terms,
			swap_start    = start,
			swap_a_len    = first_len,
			swap_b_len    = second_len + 1,
		}
		return true
	}
	return false
}

// `A op B` → `B op A` with the same token count; only the swapped region differs:
//   source: [ A: lo .. lo+a_len )  OP  [ B ]      result: [ B ]  OP  [ A ]
gp_match_plain :: proc(
	animation: ^Gameplay_Swap_Animation,
	src, res: ^algebra.Token_List,
) -> bool {
	lo, hi := -1, -1
	for i in 0 ..< src.count {
		if !gp_token_same(src.items[i], res.items[i]) {
			if lo < 0 { lo = i }
			hi = i
		}
	}
	if lo < 0 { return false } 	// A and B look identical: nothing to show
	// Widen to whole terms ("2x" when only the 2 differs), but never out through
	// the brackets of a group the swap happens inside: "3(x + 4)" → "3(4 + x)".
	depth := 0
	for lo > 0 && gp_token_is_atom(src.items[lo - 1]) {
		if gp_token_is_paren(src.items[lo - 1], "(") {
			if depth == 0 { break }
			depth -= 1
		} else if gp_token_is_paren(src.items[lo - 1], ")") {
			depth += 1
		}
		lo -= 1
	}
	depth = 0
	for hi + 1 < src.count && gp_token_is_atom(src.items[hi + 1]) {
		if gp_token_is_paren(src.items[hi + 1], ")") {
			if depth == 0 { break }
			depth -= 1
		} else if gp_token_is_paren(src.items[hi + 1], "(") {
			depth += 1
		}
		hi += 1
	}

	n := hi - lo + 1
	for a_len in 1 ..< n - 1 {
		b_len := n - a_len - 1
		op := lo + a_len
		if src.items[op].kind != .Operator ||
		   !gp_token_same(src.items[op], res.items[lo + b_len]) ||
		   !gp_ranges_match(src, op + 1, res, lo, b_len) ||
		   !gp_ranges_match(src, lo, res, lo + b_len + 1, a_len) { continue }
		animation.shape = .Plain
		animation.swap_start = lo
		animation.swap_a_len = a_len
		animation.swap_b_len = b_len
		return true
	}
	return false
}
