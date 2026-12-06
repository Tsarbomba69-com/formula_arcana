package features

import "../logic"
import "../shared"
import "core:math"

// ============================================================================
// LOGIC move animations. One choreography fits every law: tiles that survive
// the move travel to their new place (the untouched surroundings reflow,
// letters glide, so commutation swaps them), tiles the move removes fade out
// and new ones fade in. Undo plays the same timeline backwards, faster, and
// with the Transformation screen's rewind look: tiles melt and re-form under
// the « REWINDING banner. Restart melts the formula back to the start.
//
// One law has its own choreography: forward Distribution plays like the
// Transformation screen's Distribute. A copy of the factor "a ∘" visits each
// term of the brackets in turn, then the formula cross-fades into the result.
// Backward Distribution (factoring) is its mirror: the forward choreography of
// the inverse move, time reversed. The formula cross-fades into the bracketed
// one, then a copy of the factor leaves each term and merges into the factor.
// De Morgan's law plays the same way with its negation for the factor:
// forward, a copy of "¬" visits a, then b, of ¬(a ∘ b), and the formula
// cross-fades into ¬a • ¬b; backward is the mirror.
//
// Pure data and timing; drawing is in logic_gameplay_view.odin, which draws
// whatever logic_animation_frame says.
// ============================================================================

LOGIC_MOVE_DURATION :: f32(0.8)
LOGIC_RESTART_CAPTION :: "Back to the start"
// Two passes of the factor, then the settle, timed as ALGEBRA's Distribute.
LOGIC_DISTRIBUTION_DURATION :: 2 * GP_DISTRIBUTION_PASS_DURATION + GP_DISTRIBUTION_SETTLE_DURATION

// How a Move animation's tiles behave.
Logic_Choreography :: enum {
	Glide, // surviving tiles travel, removed ones fade out, new ones fade in
	Distribute, // Distribution or De Morgan: the factor is passed to each term
}

// Forward Distribution, a ∘ (b • c), or forward De Morgan, ¬(b ∘ c): tile
// ranges, first and last inclusive (brackets included where the formula
// prints them).
Logic_Distribution :: struct {
	factor:   [2]int, // "a ∘": a's tiles, then the connective; De Morgan: the ¬
	targets:  [2][2]int, // b's tiles, then c's
	negation: bool, // De Morgan: the factor passed is a negation
	flip:     [2]logic.Connective, // De Morgan: the connective before → after the move
}

// What the banner over the formula says during a forward Move.
Logic_Banner :: enum {
	Caption, // the rule's name, upper-cased
	Passing_Factor, // "PASSING FACTOR · 01 / 02" (stage / stages)
	Distributed, // "DISTRIBUTED"
	Factoring, // backward: "FACTORING", while the formula folds into brackets
	Gathering_Factor, // backward: "GATHERING FACTOR · 01 / 02"
	Passing_Negation, // De Morgan: "PASSING NEGATION · 01 / 02"
	Gathering_Negation, // backward De Morgan: "GATHERING NEGATION · 01 / 02"
	Flipped, // De Morgan's cross-fade: "AND BECOMES OR" (distribution.flip)
}

Logic_Animation_Kind :: enum {
	None,
	Move, // a law applied (Forward) or undone (Rewind)
	Restart, // the abandoned formula melts back into the start (always Rewind)
}

Logic_Animation :: struct {
	kind:             Logic_Animation_Kind,
	elapsed:          f32, // playback clock: 0 → duration, advanced at gameplay_playback_rate
	duration:         f32, // length of the forward timeline, in seconds
	playback:         Gameplay_Playback,
	caption:          string, // the rule's name ("De Morgan's law") or LOGIC_RESTART_CAPTION; static
	// The timeline runs source → result: a move's before → after, or for
	// Restart, the start formula → the abandoned one (played as a rewind).
	source:           logic.Tile_List,
	result:           logic.Tile_List,
	// Move only: which result tile each source tile travels to; -1 when it
	// fades out. result_matched marks result tiles that arrive from a source
	// tile; the rest fade in. Matched tiles always read the same.
	source_to_result: [logic.MAX_TILES]int,
	result_matched:   [logic.MAX_TILES]bool,
	choreography:     Logic_Choreography,
	distribution:     Logic_Distribution, // when choreography == .Distribute
	// Backward Distribution: `distribution` names tiles of `result` (the
	// bracketed formula), and frames are the forward choreography result →
	// source, time reversed.
	mirrored:         bool,
}

// One tile as drawn at some moment: where, and how present (1 = solid,
// 0 = gone). Forward, a tile at presence < 1 is fading; rewinding, melting.
Logic_Animation_Tile :: struct {
	tile:     logic.Tile,
	rect:     shared.Rect,
	presence: f32,
	card:     bool, // part of the travelling factor card (drawn last, on a card)
}

Logic_Animation_Frame :: struct {
	items:         [3 * logic.MAX_TILES]Logic_Animation_Tile,
	count:         int,
	banner:        Logic_Banner,
	stage, stages: int, // Passing_Factor: which pass (from 1) of how many
	card:          shared.Rect, // the factor card's outline, when a card item is present
	highlight:     shared.Rect, // the term the card has landed on
	has_highlight: bool,
}

// The animation of `move` taking `before` to `after`, ready to play forward
// (set playback = .Rewind, elapsed = 0 to play it as an undo). Tiles are
// matched so that the longest common run at the start and at the end stay
// paired in order, and in between each result tile takes the nearest unused
// source tile reading the same. The caption is the rule's name. ok == false
// when either formula is empty.
logic_move_animation :: proc(
	before, after: logic.Formula,
	move: logic.Move,
) -> (
	a: Logic_Animation,
	ok: bool,
) {
	if before.count == 0 || after.count == 0 { return {}, false }
	a.kind = .Move
	a.duration = LOGIC_MOVE_DURATION
	a.playback = .Forward
	a.caption = logic.describe_move(before, move).name
	a.source = logic.formula_tiles(before)
	a.result = logic.formula_tiles(after)
	if a.source.count == 0 || a.result.count == 0 { return {}, false }
	lg_align_tiles(&a)
	if move.rule == .Distribution || move.rule == .De_Morgan {
		find := move.rule == .Distribution ? lg_find_distribution : lg_find_de_morgan
		d: Logic_Distribution
		found := false
		if move.direction == .Forward {
			d, found = find(before, a.source, move.at)
		} else if inverse, has := lg_inverse_move(before, after, move.rule); has {
			d, found = find(after, a.result, inverse)
			d.flip = {d.flip[1], d.flip[0]} // played backwards, the dual becomes the original
		}
		if found {
			a.choreography = .Distribute
			a.distribution = d
			a.duration = LOGIC_DISTRIBUTION_DURATION
			a.mirrored = move.direction == .Backward
		}
	}
	return a, true
}

// Restart: the abandoned formula melts away, then the start formula re-forms,
// tiles staggered left to right (gp_restart_presence). A rewind of the
// timeline start → abandoned, captioned LOGIC_RESTART_CAPTION.
logic_restart_animation :: proc(start, abandoned: logic.Formula) -> (a: Logic_Animation) {
	a.kind = .Restart
	a.duration = GP_RESTART_DURATION
	a.playback = .Rewind
	a.caption = LOGIC_RESTART_CAPTION
	a.source = logic.formula_tiles(start)
	a.result = logic.formula_tiles(abandoned)
	return
}

// Position on the forward timeline: 0 = source, duration = result.
logic_animation_time :: proc(a: Logic_Animation) -> f32 {
	t := clamp(a.elapsed, 0, a.duration)
	return a.playback == .Rewind ? a.duration - t : t
}

// Advances the playback clock (rewinds run GP_REWIND_RATE times faster); the
// animation ends (kind = .None) once the clock reaches its duration.
logic_animation_tick :: proc(a: ^Logic_Animation, dt: f32) {
	if a.kind == .None { return }
	a.elapsed += max(dt, 0) * gameplay_playback_rate(a.playback)
	if a.elapsed >= a.duration { a^ = {} }
}

// Every tile to draw at the animation's current moment, laid out in `box` as
// the screen lays out tiles (lg_tile_rect). At timeline time 0 this is exactly
// the source formula, all solid; at the end exactly the result. In between:
//   a source tile with no match fades out over the first part,
//   a matched tile travels from its source slot to its result slot,
//   a result tile with no match fades in over the last part.
// Restart instead keeps both formulas in their slots, each tile's presence
// following gp_restart_presence.
logic_animation_frame :: proc(
	a: Logic_Animation,
	box: shared.Rect,
) -> (
	frame: Logic_Animation_Frame,
) {
	u := a.duration > 0 ? logic_animation_time(a) / a.duration : 1
	switch a.kind {
	case .None:
	case .Restart: for formula in Gp_Restart_Formula {
				tiles := formula == .Source ? a.source : a.result
				for i in 0 ..< tiles.count {
					lg_push_frame_tile(
						&frame,
						tiles.items[i],
						lg_tile_rect(box, tiles.count, i),
						gp_restart_presence(u, i, tiles.count, formula),
					)
				}
			}
	case .Move:
		if a.choreography == .Distribute {
			lg_distribution_frame(&frame, a, box)
			return
		}
		for i in 0 ..< a.source.count {
			from := lg_tile_rect(box, a.source.count, i)
			j := a.source_to_result[i]
			if j < 0 {
				lg_push_frame_tile(
					&frame,
					a.source.items[i],
					from,
					1 - lg_smooth(u / LG_FADE_OUT_END),
				)
				continue
			}
			to := lg_tile_rect(box, a.result.count, j)
			p := lg_smooth((u - LG_TRAVEL_START) / (LG_TRAVEL_END - LG_TRAVEL_START))
			rect := shared.Rect {
				from.x + (to.x - from.x) * p,
				from.y + (to.y - from.y) * p,
				from.w + (to.w - from.w) * p,
				from.h + (to.h - from.h) * p,
			}
			// Tiles that travel far arc over the others.
			lift := min(LG_TRAVEL_LIFT_MAX, abs(to.x - from.x) * 0.15)
			rect.y -= lift * math.sin(p * math.PI)
			lg_push_frame_tile(&frame, a.source.items[i], rect, 1)
		}
		for j in 0 ..< a.result.count {
			if a.result_matched[j] { continue }
			presence := lg_smooth((u - LG_FADE_IN_START) / (1 - LG_FADE_IN_START))
			lg_push_frame_tile(
				&frame,
				a.result.items[j],
				lg_tile_rect(box, a.result.count, j),
				presence,
			)
		}
	}
	return
}

// ---- Internals ---------------------------------------------------------------

// Shares of the forward timeline: removed tiles fade out first, surviving tiles
// travel through the middle, new tiles fade in last.
LG_FADE_OUT_END :: f32(0.35)
LG_TRAVEL_START :: f32(0.15)
LG_TRAVEL_END :: f32(0.85)
LG_FADE_IN_START :: f32(0.6)
LG_TRAVEL_LIFT_MAX :: f32(18)

// Smoothstep of x clamped to [0, 1].
@(private = "file")
lg_smooth :: proc(x: f32) -> f32 {
	t := clamp(x, 0, 1)
	return t * t * (3 - 2 * t)
}

@(private = "file")
lg_push_frame_tile :: proc(
	frame: ^Logic_Animation_Frame,
	tile: logic.Tile,
	rect: shared.Rect,
	presence: f32,
) {
	if frame.count >= len(frame.items) { return }
	frame.items[frame.count] = {
		tile     = tile,
		rect     = rect,
		presence = clamp(presence, 0, 1),
	}
	frame.count += 1
}

// Pairs source and result tiles: the common start and end in order, then, in
// between, repeatedly the closest unpaired pair reading the same (closest by
// where the tiles sit on screen).
@(private = "file")
lg_align_tiles :: proc(a: ^Logic_Animation) {
	for i in 0 ..< logic.MAX_TILES {
		a.source_to_result[i] = -1
		a.result_matched[i] = false
	}
	src, res := &a.source, &a.result
	n, m := src.count, res.count
	pair :: proc(a: ^Logic_Animation, i, j: int) {
		a.source_to_result[i] = j
		a.result_matched[j] = true
	}

	lo := 0
	for lo < n && lo < m && src.items[lo].text == res.items[lo].text {
		pair(a, lo, lo)
		lo += 1
	}
	tail := 0
	for tail < n - lo &&
	    tail < m - lo &&
	    src.items[n - 1 - tail].text == res.items[m - 1 - tail].text {
		pair(a, n - 1 - tail, m - 1 - tail)
		tail += 1
	}

	box := gp_rect_formula_box(0)
	for {
		best_i, best_j := -1, -1
		best_d := max(f32)
		for i in lo ..< n - tail {
			if a.source_to_result[i] >= 0 { continue }
			from := lg_tile_rect(box, n, i)
			for j in lo ..< m - tail {
				if a.result_matched[j] || src.items[i].text != res.items[j].text { continue }
				to := lg_tile_rect(box, m, j)
				if d := abs(to.x - from.x); d < best_d {
					best_i, best_j, best_d = i, j, d
				}
			}
		}
		if best_i < 0 { break }
		pair(a, best_i, best_j)
	}
}

// ---- Distribution --------------------------------------------------------------

// The factor and the two terms of a forward Distribution at `at`, as source
// tile ranges. found == false when the formula is not a ∘ (b • c) there.
@(private = "file")
lg_find_distribution :: proc(
	f: logic.Formula,
	tiles: logic.Tile_List,
	at: logic.Formula_Id,
) -> (
	d: Logic_Distribution,
	found: bool,
) {
	f := f
	tiles := tiles
	if int(at) < 0 || int(at) >= f.count { return }
	outer := f.nodes[at].(logic.Bin) or_return
	inner := f.nodes[outer.right].(logic.Bin) or_return
	factor := logic.subtree_span(f, tiles, outer.left) or_return
	connective := -1
	for i in factor[1] + 1 ..< tiles.count {
		if tiles.items[i].kind == .Connective && tiles.items[i].node == at {
			connective = i
			break
		}
	}
	if connective < 0 { return }
	d.factor = {factor[0], connective}
	d.targets[0] = logic.subtree_span(f, tiles, inner.left) or_return
	d.targets[1] = logic.subtree_span(f, tiles, inner.right) or_return
	return d, true
}

// The negation and the two terms of a forward De Morgan at `at`, ¬(b ∘ c),
// as tile ranges (a negation's first tile is its ¬). found == false when the
// formula is not a negated binary there; the move has already checked that
// ∘ is ∧ or ∨.
@(private = "file")
lg_find_de_morgan :: proc(
	f: logic.Formula,
	tiles: logic.Tile_List,
	at: logic.Formula_Id,
) -> (
	d: Logic_Distribution,
	found: bool,
) {
	f := f
	if int(at) < 0 || int(at) >= f.count { return }
	neg := f.nodes[at].(logic.Not) or_return
	inner := f.nodes[neg.operand].(logic.Bin) or_return
	span := logic.subtree_span(f, tiles, at) or_return
	d.factor = {span[0], span[0]}
	d.targets[0] = logic.subtree_span(f, tiles, inner.left) or_return
	d.targets[1] = logic.subtree_span(f, tiles, inner.right) or_return
	d.negation = true
	d.flip = {inner.op, inner.op == .And ? .Or : .And}
	return d, true
}

// The node of `after` where `rule` played forward gives back `before`: the
// subformula a backward move produced (Distribution: the bracketed one; De
// Morgan: the negation).
@(private = "file")
lg_inverse_move :: proc(
	before, after: logic.Formula,
	rule: logic.Rule,
) -> (
	at: logic.Formula_Id,
	ok: bool,
) {
	for i in 0 ..< after.count {
		moves := logic.valid_moves(after, logic.Formula_Id(i))
		for m in moves.items[:moves.count] {
			if m.rule != rule || m.direction != .Forward { continue }
			result := logic.apply_move(after, m)
			if result.error == .None && logic.same_formula(result.formula, before) {
				return m.at, true
			}
		}
	}
	return
}

// ALGEBRA's Distribute, for LOGIC tiles: each pass lifts a copy of the factor
// off its tiles and carries it, arcing, to the centre of the next term, which
// is outlined once the card lands (gp_draw_distribution_animation). Then the
// source cross-fades into the result. The card fades in over the start of each
// pass, so the first frame shows the formula alone.
@(private = "file")
lg_distribution_frame :: proc(
	frame: ^Logic_Animation_Frame,
	a: Logic_Animation,
	box: shared.Rect,
) {
	d := a.distribution
	time := logic_animation_time(a)
	from, to := a.source, a.result
	if a.mirrored {
		from, to = a.result, a.source
		time = a.duration - time
	}
	n := from.count
	pass_time := 2 * GP_DISTRIBUTION_PASS_DURATION
	if time >= pass_time {
		settle := clamp((time - pass_time) / GP_DISTRIBUTION_SETTLE_DURATION, 0, 1)
		frame.banner = d.negation ? .Flipped : a.mirrored ? .Factoring : .Distributed
		for i in 0 ..< n {
			lg_push_frame_tile(frame, from.items[i], lg_tile_rect(box, n, i), 1 - settle)
		}
		for j in 0 ..< to.count {
			lg_push_frame_tile(frame, to.items[j], lg_tile_rect(box, to.count, j), settle)
		}
		return
	}

	stage := min(int(time / GP_DISTRIBUTION_PASS_DURATION), 1)
	progress := clamp(
		(time - f32(stage) * GP_DISTRIBUTION_PASS_DURATION) / GP_DISTRIBUTION_PASS_DURATION,
		0,
		1,
	)
	frame.banner = d.negation ? .Passing_Negation : .Passing_Factor
	frame.stage, frame.stages = stage + 1, 2
	if a.mirrored { 	// reversed, the passes run last to first
		frame.banner = d.negation ? .Gathering_Negation : .Gathering_Factor
		frame.stage = 2 - stage
	}
	for i in 0 ..< n {
		lg_push_frame_tile(frame, from.items[i], lg_tile_rect(box, n, i), 1)
	}

	home := lg_span_rect(box, n, d.factor)
	target := lg_span_rect(box, n, d.targets[stage])
	travel := clamp(progress / 0.72, 0, 1)
	eased := travel * travel * (3 - 2 * travel)
	dx := (target.x + target.w / 2) - (home.x + home.w / 2)
	dy := (target.y + target.h / 2) - (home.y + home.h / 2)
	shift := shared.Vec2{dx * eased, dy * eased - math.sin(travel * math.PI) * LG_TRAVEL_LIFT_MAX}
	if travel >= 1 {
		frame.highlight = target
		frame.has_highlight = true
	}
	presence := clamp(progress / LG_CARD_FADE_IN, 0, 1)
	frame.card = {home.x + shift.x, home.y + shift.y, home.w, home.h}
	for i in d.factor[0] ..= d.factor[1] {
		r := lg_tile_rect(box, n, i)
		start := frame.count
		lg_push_frame_tile(
			frame,
			from.items[i],
			{r.x + shift.x, r.y + shift.y, r.w, r.h},
			presence,
		)
		if frame.count > start { frame.items[start].card = true }
	}
}

// The share of a pass over which the factor card fades in.
@(private = "file")
LG_CARD_FADE_IN :: f32(0.06)

// The rect around tiles span[0] ..= span[1] of a formula laid out in `box`.
@(private = "file")
lg_span_rect :: proc(box: shared.Rect, count: int, span: [2]int) -> shared.Rect {
	first := lg_tile_rect(box, count, span[0])
	last := lg_tile_rect(box, count, span[1])
	return {first.x, first.y, last.x + last.w - first.x, first.h}
}
