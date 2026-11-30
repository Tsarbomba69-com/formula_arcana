package features

// Formula animations: payload types, playback timing, and the preparers that
// build each payload from a move's source and result tokens. Drawing lives in
// gameplay_animation_view.odin.

Gameplay_No_Animation :: struct {}

Gameplay_Distribution_Animation :: struct {
	source_tokens:    Token_List,
	multiplier_index: int,
	target_indices:   [MAX_TERMS]int,
	target_count:     int,
}

Gameplay_Magnet_Animation :: struct {
	source_tokens:       Token_List,
	result_tokens:       Token_List,
	source_indices:      [MAX_TOKENS]int,
	destination_indices: [MAX_TOKENS]int,
	pair_count:          int,
}

Gameplay_Swap_Animation :: struct {
	source_tokens:     Token_List,
	result_tokens:     Token_List,
	swap_start:        int, // first token of the swapped region
	swap_a_len:        int, // tokens in term A (left of the operator)
	swap_b_len:        int, // tokens in term B (right of the operator)
	swap_signed:       bool, // term A has a leading sign that moves with it
	swap_signed_terms: bool, // both adjacent terms carry their signs while swapping
	swap_minus_with_b: bool, // `A − B` → `−B + A`: the minus travels with B, a plus appears
}

// Add/Subtract to both sides: an operand chip drops onto each side, cancels the
// target term on one side and merges into (or joins) the other, then the formula
// reflows into the simplified result.
Gameplay_Balance_Animation :: struct {
	source_tokens:      Token_List,
	result_tokens:      Token_List,
	adding:             bool, // chip reads "+c" (true) or "−c"
	coef:               i64,
	var_name:           u8, // 0 for a constant operand
	target_side:        Side,
	cancels:            bool, // the target term disappears from the result
	cancelled:          [MAX_TOKENS]bool, // source tokens that annihilate with the chip
	merge_lo, merge_hi: int, // source term on the other side the chip merges into; -1 if none
	source_to_result:   [MAX_TOKENS]int, // result slot for each surviving source token, -1 fades
	result_matched:     [MAX_TOKENS]bool, // result tokens that come from a source token
}

// Divide / Multiply both sides on "ax = c": a "÷a" / "×−1" chip attaches beneath
// each side, annihilates the coefficient (and its sign) on the left, merges into
// the constant on the right (c → c/a), then the formula reflows into "x = …".
Gameplay_Scale_Animation :: struct {
	source_tokens:        Token_List,
	result_tokens:        Token_List,
	dividing:             bool, // chip reads "÷a" (true) or "×k"
	factor:               i64,
	cancelled:            [MAX_TOKENS]bool, // coefficient tokens (sign and number) cleared by the chip
	source_to_result:     [MAX_TOKENS]int, // result slot for x and =; -1 for everything else
	value_lo, value_hi:   int, // source tokens of the right-hand value (c)
	result_lo, result_hi: int, // result tokens of the new value (c/a or c·k)
}

Gameplay_Animation_Payload :: union {
	Gameplay_No_Animation,
	Gameplay_Distribution_Animation,
	Gameplay_Magnet_Animation,
	Gameplay_Balance_Animation,
	Gameplay_Scale_Animation,
	Gameplay_Swap_Animation, // Commute: term A and term B orbit into each other's slot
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
	source:   Equation, // always the move's "before", whatever the playback
	result:   Equation, // always the move's "after"
	payload:  Gameplay_Animation_Payload,
	playback: Gameplay_Playback,
	caption:  Label, // Rewind: the undone step's title, e.g. "Divide by 3"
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
GP_SWAP_DURATION :: f32(0.9)
GP_BALANCE_DURATION :: f32(1.6)
GP_SCALE_DURATION :: f32(1.5)

// The animation for `move` taking `before` to `after`, played forward. Apply and
// undo both build from here, so every move animation can also be rewound.
gameplay_move_animation :: proc(
	before, after: Equation,
	move: Move,
) -> (
	animation: Gameplay_Animation,
	ok: bool,
) {
	animation.source = before
	animation.result = after
	#partial switch move.kind {
	case .Distribute:
		distribution := Gameplay_Distribution_Animation {
			multiplier_index = -1,
		}
		gameplay_prepare_formula_animation(&distribution, before, move)
		if distribution.target_count == 0 { return }
		animation.duration =
			f32(distribution.target_count) * GP_DISTRIBUTION_PASS_DURATION +
			GP_DISTRIBUTION_SETTLE_DURATION
		animation.payload = distribution
	case .Add_To_Both, .Subtract_From_Both:
		balance: Gameplay_Balance_Animation
		if !gameplay_prepare_balance_animation(&balance, before, after, move) { return }
		animation.duration = GP_BALANCE_DURATION
		animation.payload = balance
	case .Divide_Both, .Multiply_Both:
		scale: Gameplay_Scale_Animation
		if !gameplay_prepare_scale_animation(&scale, before, after, move) { return }
		animation.duration = GP_SCALE_DURATION
		animation.payload = scale
	case .Combine_Constants, .Combine_Like_Terms:
		magnet: Gameplay_Magnet_Animation
		gameplay_prepare_magnet_animation(&magnet, before, after, move)
		if magnet.pair_count == 0 { return }
		animation.duration = 0.72
		animation.payload = magnet
	case .Commute:
		swap: Gameplay_Swap_Animation
		gameplay_prepare_swap_animation(&swap, before, after)
		if swap.swap_a_len == 0 { return }
		animation.duration = GP_SWAP_DURATION
		animation.payload = swap
	case: return
	}
	return animation, true
}

gameplay_prepare_formula_animation :: proc(
	animation: ^Gameplay_Distribution_Animation,
	source: Equation,
	move: Move,
) {
	animation.source_tokens = tokenize(source)
	open_index := -1
	for i in 0 ..< animation.source_tokens.count {
		token := animation.source_tokens.items[i]
		if token.term == move.target && token.kind == .Paren && label_str(&token.text) == "(" {
			open_index = i
			break
		}
	}
	if open_index < 0 { return }

	for i := open_index - 1; i >= 0; i -= 1 {
		token := animation.source_tokens.items[i]
		if token.kind == .Operator { continue }
		if token.term == move.target { animation.multiplier_index = i }
		break
	}
	if animation.multiplier_index < 0 { return }

	first := open_index + 1
	for first < animation.source_tokens.count &&
	    animation.source_tokens.items[first].kind == .Operator {
		first += 1
	}
	if first >= animation.source_tokens.count { return }
	animation.target_indices[animation.target_count] = first
	animation.target_count += 1

	depth := 1
	for i := open_index + 1; i < animation.source_tokens.count; i += 1 {
		token := animation.source_tokens.items[i]
		if token.kind == .Paren {
			text := label_str(&token.text)
			if text == "(" { depth += 1 }
			if text == ")" { depth -= 1 }
			if depth == 0 { break }
		}
		if depth == 1 && token.kind == .Operator {
			text := label_str(&token.text)
			if text != "+" && text != "−" { continue }
			next := i + 1
			for next < animation.source_tokens.count &&
			    animation.source_tokens.items[next].kind == .Operator {
				next += 1
			}

			if next == first { continue }
			if next < animation.source_tokens.count && animation.target_count < MAX_TERMS {
				animation.target_indices[animation.target_count] = next
				animation.target_count += 1
			}
		}
	}
}

gameplay_prepare_magnet_animation :: proc(
	animation: ^Gameplay_Magnet_Animation,
	source, result: Equation,
	move: Move,
) {
	animation.source_tokens = tokenize(source)
	animation.result_tokens = tokenize(result)
	mapping := move_animation_map(source, result, move)
	for pair in mapping.pairs[:mapping.count] {
		animation.source_indices[animation.pair_count] = pair.source_token
		animation.destination_indices[animation.pair_count] = pair.destination_token
		animation.pair_count += 1
	}
}

gp_token_index_of :: proc(tokens: ^Token_List, text: string) -> int {
	for i in 0 ..< tokens.count {
		if tokens.items[i].kind == .Operator && label_str(&tokens.items[i].text) == text {
			return i
		}
	}
	return -1
}

// Longest common subsequence between the source (minus `skip`) and the result,
// so unchanged tokens can glide to their new slot while the rest fades.
// Returns how many source tokens were matched.
gp_balance_align :: proc(animation: ^Gameplay_Balance_Animation, skip: ^[MAX_TOKENS]bool) -> int {
	src, res := &animation.source_tokens, &animation.result_tokens
	n, m := src.count, res.count
	dp: [MAX_TOKENS + 1][MAX_TOKENS + 1]int
	for i := n - 1; i >= 0; i -= 1 {
		for j := m - 1; j >= 0; j -= 1 {
			if !skip[i] && gp_token_same(src.items[i], res.items[j]) {
				dp[i][j] = dp[i + 1][j + 1] + 1
			} else {
				dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
			}
		}
	}
	for i in 0 ..< n { animation.source_to_result[i] = -1 }
	for j in 0 ..< m { animation.result_matched[j] = false }
	i, j := 0, 0
	for i < n && j < m {
		if !skip[i] &&
		   gp_token_same(src.items[i], res.items[j]) &&
		   dp[i][j] == dp[i + 1][j + 1] + 1 {
			animation.source_to_result[i] = j
			animation.result_matched[j] = true
			i += 1
			j += 1
		} else if dp[i + 1][j] >= dp[i][j + 1] {
			i += 1
		} else {
			j += 1
		}
	}
	return dp[0][0]
}

gameplay_prepare_balance_animation :: proc(
	animation: ^Gameplay_Balance_Animation,
	source, result: Equation,
	move: Move,
) -> bool {
	animation.source_tokens = tokenize(source)
	animation.result_tokens = tokenize(result)
	src := &animation.source_tokens
	animation.adding = move.kind == .Add_To_Both
	animation.coef = move.operand.coef
	animation.target_side = move.side
	animation.merge_lo, animation.merge_hi = -1, -1
	equals := gp_token_index_of(src, "=")
	if equals < 0 || src.count == 0 { return false }
	if move.operand.has_var {
		for i in 0 ..< src.count {
			if src.items[i].kind == .Variable {
				animation.var_name = label_str(&src.items[i].text)[0]
				break
			}
		}
		if animation.var_name == 0 { animation.var_name = 'x' }
	}

	// When the balance move would finish the solve, the result keeps the
	// operation explicit (`… + c = … + c`): every source token survives.
	none: [MAX_TOKENS]bool
	if gp_balance_align(animation, &none) == src.count { return true }

	// Otherwise the target term (and its sign) annihilates with the chip.
	animation.cancels = true
	side_lo, side_hi := 0, equals // exclusive
	other_lo, other_hi := equals + 1, src.count
	if move.side == .Right {
		side_lo, side_hi, other_lo, other_hi = other_lo, other_hi, side_lo, side_hi
	}
	first := -1
	for i in side_lo ..< side_hi {
		if src.items[i].term == move.target && move.target != NO_EXPR {
			animation.cancelled[i] = true
			if first < 0 { first = i }
		}
	}
	if first < 0 { return false }
	if first > side_lo && src.items[first - 1].kind == .Operator {
		sign := label_str(&src.items[first - 1].text)
		if sign == "+" || sign == "−" { animation.cancelled[first - 1] = true }
	}

	// The chip on the other side merges into a like term when there is one.
	for i in other_lo ..< other_hi {
		term := src.items[i].term
		if term == NO_EXPR { continue }
		lo, hi := i, i
		for hi + 1 < other_hi && src.items[hi + 1].term == term { hi += 1 }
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
	}

	gp_balance_align(animation, &animation.cancelled)
	return true
}

// Maps "ax = c" → "x = c'": the tokens before x on the left are the coefficient
// (a number and/or a leading minus); x and = keep a counterpart, the right-hand
// value is replaced. False (no animation) for any other shape.
gameplay_prepare_scale_animation :: proc(
	animation: ^Gameplay_Scale_Animation,
	source, result: Equation,
	move: Move,
) -> bool {
	animation.source_tokens = tokenize(source)
	animation.result_tokens = tokenize(result)
	src, res := &animation.source_tokens, &animation.result_tokens
	animation.dividing = move.kind == .Divide_Both
	animation.factor = move.operand.coef
	for i in 0 ..< MAX_TOKENS { animation.source_to_result[i] = -1 }

	src_eq := gp_token_index_of(src, "=")
	res_eq := gp_token_index_of(res, "=")
	if src_eq < 1 || res_eq < 1 { return false }

	src_var, res_var := -1, -1
	for i in 0 ..< src_eq { if src.items[i].kind == .Variable { src_var = i } }
	for j in 0 ..< res_eq { if res.items[j].kind == .Variable { res_var = j } }
	if src_var < 0 || res_var < 0 { return false }

	for i in 0 ..< src_var { animation.cancelled[i] = true }
	animation.source_to_result[src_var] = res_var
	animation.source_to_result[src_eq] = res_eq
	animation.value_lo, animation.value_hi = src_eq + 1, src.count - 1
	animation.result_lo, animation.result_hi = res_eq + 1, res.count - 1
	return animation.value_lo <= animation.value_hi && animation.result_lo <= animation.result_hi
}

gp_token_same :: proc(a, b: Token) -> bool {
	x, y := a, b
	return a.kind == b.kind && label_str(&x.text) == label_str(&y.text)
}

gameplay_prepare_signed_swap_animation :: proc(
	animation: ^Gameplay_Swap_Animation,
	source, result: ^Token_List,
) -> bool {
	// Commuting a subtraction rewrites `A − B` as `−B + A`, which adds
	// a unary-minus token. Match the operands and unchanged surrounding
	// tokens while allowing that one extra result token.
	if result.count != source.count + 1 { return false }
	for start in 0 ..< source.count {
		for a_len in 1 ..< source.count - start {
			op := start + a_len
			if source.items[op].kind != .Operator ||
			   label_str(&source.items[op].text) != "−" { continue }
			for b_len in 1 ..< source.count - op {
				source_end := op + b_len + 1
				result_end := start + a_len + b_len + 3
				if result_end > result.count { continue }
				if result.items[start].kind != .Operator ||
				   label_str(&result.items[start].text) != "−" ||
				   result.items[start + b_len + 1].kind != .Operator ||
				   label_str(&result.items[start + b_len + 1].text) != "+" { continue }

				matches := true
				for i in 0 ..< start {
					if !gp_token_same(source.items[i], result.items[i]) {
						matches = false
						break
					}
				}
				if !matches { continue }
				for i in 0 ..< b_len {
					if !gp_token_same(source.items[op + 1 + i], result.items[start + 1 + i]) {
						matches = false
						break
					}
				}
				if !matches { continue }
				for i in 0 ..< a_len {
					if !gp_token_same(
						source.items[start + i],
						result.items[start + b_len + 2 + i],
					) {
						matches = false
						break
					}
				}
				if !matches { continue }
				for i in source_end ..< source.count {
					if !gp_token_same(source.items[i], result.items[i + 1]) {
						matches = false
						break
					}
				}
				if !matches { continue }

				animation.swap_start = start
				animation.swap_a_len = a_len
				animation.swap_b_len = b_len
				animation.swap_minus_with_b = true
				return true
			}
		}
	}
	return false
}

gameplay_prepare_unsigned_swap_animation :: proc(
	animation: ^Gameplay_Swap_Animation,
	source, result: ^Token_List,
) -> bool {
	// The reverse rewrite, `−B + A` to `A − B`, removes the leading
	// unary-minus token. The visible operands still swap around the plus.
	if result.count + 1 != source.count { return false }
	for start in 0 ..< source.count {
		if source.items[start].kind != .Operator ||
		   label_str(&source.items[start].text) != "−" { continue }
		for b_len in 1 ..< source.count - start - 1 {
			plus := start + b_len + 1
			if plus >= source.count ||
			   source.items[plus].kind != .Operator ||
			   label_str(&source.items[plus].text) != "+" { continue }
			for a_len in 1 ..< source.count - plus - 1 {
				source_end := plus + a_len + 1
				if start + a_len + b_len + 1 > result.count { continue }
				if result.items[start + a_len].kind != .Operator ||
				   label_str(&result.items[start + a_len].text) != "−" { continue }

				matches := true
				for i in 0 ..< start {
					if !gp_token_same(source.items[i], result.items[i]) {
						matches = false
						break
					}
				}
				if !matches { continue }
				for i in 0 ..< a_len {
					if !gp_token_same(source.items[plus + 1 + i], result.items[start + i]) {
						matches = false
						break
					}
				}
				if !matches { continue }
				for i in 0 ..< b_len {
					if !gp_token_same(
						source.items[start + 1 + i],
						result.items[start + a_len + 1 + i],
					) {
						matches = false
						break
					}
				}
				if !matches { continue }
				for i in source_end ..< source.count {
					if !gp_token_same(source.items[i], result.items[i - 1]) {
						matches = false
						break
					}
				}
				if !matches { continue }

				// Include the leading minus in term A so it travels with B.
				animation.swap_start = start
				animation.swap_a_len = b_len + 1
				animation.swap_b_len = a_len
				animation.swap_signed = true
				return true
			}
		}
	}
	return false
}

gameplay_prepare_signed_terms_swap_animation :: proc(
	animation: ^Gameplay_Swap_Animation,
	source, result: ^Token_List,
) -> bool {
	// Match `s₁ A s₂ B` to `s₂ B s₁ A` as two signed blocks. Both signs
	// travel with their terms, regardless of which order they are in.
	if source.count != result.count { return false }
	for start in 0 ..< source.count {
		first_sign := source.items[start]
		first_sign_text := label_str(&first_sign.text)
		if first_sign.kind != .Operator || (first_sign_text != "+" && first_sign_text != "−") {
			continue
		}
		if start + 1 >= source.count { continue }
		first_term := source.items[start + 1].term
		if first_term == NO_EXPR { continue }

		for separator in start + 2 ..< source.count {
			separator_token := source.items[separator]
			separator_text := label_str(&separator_token.text)
			if separator_token.kind != .Operator ||
			   (separator_text != "+" && separator_text != "−") {
				continue
			}
			if source.items[separator - 1].term != first_term || separator + 1 >= source.count {
				continue
			}
			second_term := source.items[separator + 1].term
			if second_term == NO_EXPR || second_term == first_term { continue }

			second_start := separator + 1
			second_end := source.count
			for i in second_start + 1 ..< source.count {
				token := source.items[i]
				if token.side != separator_token.side ||
				   (token.kind == .Operator && label_str(&token.text) == "=") {
					second_end = i
					break
				}
				if token.kind == .Operator {
					text := label_str(&token.text)
					if (text == "+" || text == "−") &&
					   source.items[i - 1].term == second_term &&
					   (i + 1 >= source.count || source.items[i + 1].term != second_term) {
						second_end = i
						break
					}
				}
			}
			first_len := separator - start
			second_len := second_end - second_start
			result_first_sign := start + second_len + 1
			result_first_start := result_first_sign + 1
			if result_first_start + first_len - 1 != second_end { continue }
			if result.items[start].kind != .Operator ||
			   label_str(&result.items[start].text) != separator_text ||
			   result.items[result_first_sign].kind != .Operator ||
			   label_str(&result.items[result_first_sign].text) != first_sign_text { continue }

			matches := true
			for i in 0 ..< start {
				if !gp_token_same(source.items[i], result.items[i]) {
					matches = false
					break
				}
			}
			if !matches { continue }
			for i in 0 ..< second_len {
				if !gp_token_same(source.items[second_start + i], result.items[start + 1 + i]) {
					matches = false
					break
				}
			}
			if !matches { continue }
			for i in 0 ..< first_len - 1 {
				if !gp_token_same(
					source.items[start + 1 + i],
					result.items[result_first_start + i],
				) {
					matches = false
					break
				}
			}
			if !matches { continue }
			for i in second_end ..< source.count {
				if !gp_token_same(source.items[i], result.items[i]) {
					matches = false
					break
				}
			}
			if !matches { continue }

			animation.swap_start = start
			animation.swap_a_len = first_len
			animation.swap_b_len = second_len + 1
			animation.swap_signed_terms = true
			return true
		}
	}
	return false
}

// A constant/variable token glued to its neighbour (the "2" in "2x") belongs to the same term.
gp_token_is_atom :: proc(t: Token) -> bool {
	return t.kind == .Constant || t.kind == .Variable || t.kind == .Paren
}

// A Commute turns `A op B` into `B op A`. Rather than trust token->term ids, find the
// two blocks by diffing the token streams (same token count, only the region moves):
//
//   source: [ A: start .. start+a_len )  OP  [ B: .. start+a_len+1+b_len )
//   result: [ B ]                        OP  [ A ]
//
// Leaves swap_a_len == 0 (no animation, the result just appears) if nothing matches.
gameplay_prepare_swap_animation :: proc(
	animation: ^Gameplay_Swap_Animation,
	source, result: Equation,
) {
	animation.source_tokens = tokenize(source)
	animation.result_tokens = tokenize(result)
	src, res := &animation.source_tokens, &animation.result_tokens
	if src.count < 3 { return }
	if src.count != res.count {
		if src.count > res.count {
			gameplay_prepare_unsigned_swap_animation(animation, src, res)
		} else {
			gameplay_prepare_signed_swap_animation(animation, src, res)
		}
		return
	}
	if gameplay_prepare_signed_terms_swap_animation(animation, src, res) { return }

	lo, hi := -1, -1
	for i in 0 ..< src.count {
		if !gp_token_same(src.items[i], res.items[i]) {
			if lo < 0 { lo = i }
			hi = i
		}
	}
	if lo < 0 { return } 	// A and B look identical: nothing to show
	for lo > 0 && gp_token_is_atom(src.items[lo - 1]) { lo -= 1 }
	for hi + 1 < src.count && gp_token_is_atom(src.items[hi + 1]) { hi += 1 }

	n := hi - lo + 1
	for a_len in 1 ..< n - 1 {
		b_len := n - a_len - 1
		op := lo + a_len
		if src.items[op].kind != .Operator { continue }
		if !gp_token_same(src.items[op], res.items[lo + b_len]) { continue }

		ok := true
		for k in 0 ..< b_len {
			if !gp_token_same(src.items[op + 1 + k], res.items[lo + k]) { ok = false; break }
		}
		if ok {
			for k in 0 ..< a_len {
				if !gp_token_same(src.items[lo + k], res.items[lo + b_len + 1 + k]) {
					ok = false
					break
				}
			}
		}
		if ok {
			animation.swap_start = lo
			animation.swap_a_len = a_len
			animation.swap_b_len = b_len
			return
		}
	}
}
