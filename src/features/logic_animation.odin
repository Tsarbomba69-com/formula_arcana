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
// Pure data and timing; drawing is in logic_gameplay_view.odin, which draws
// whatever logic_animation_frame says.
// ============================================================================

LOGIC_MOVE_DURATION :: f32(0.8)
LOGIC_RESTART_CAPTION :: "Back to the start"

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
}

// One tile as drawn at some moment: where, and how present (1 = solid,
// 0 = gone). Forward, a tile at presence < 1 is fading; rewinding, melting.
Logic_Animation_Tile :: struct {
	tile:     logic.Tile,
	rect:     shared.Rect,
	presence: f32,
}

Logic_Animation_Frame :: struct {
	items: [2 * logic.MAX_TILES]Logic_Animation_Tile,
	count: int,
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
