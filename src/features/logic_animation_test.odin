package features

import "../logic"
import "../shared"
import "core:math"
import "core:testing"

// ---- helpers -----------------------------------------------------------------

@(private = "file")
BOX :: shared.Rect{376, 347, 651, 115} // the formula box at 1440 wide

@(private = "file")
formula_of :: proc(t: ^testing.T, src: string, loc := #caller_location) -> logic.Formula {
	f, err := logic.parse_formula(src)
	testing.expectf(t, err == .None, "%q parses: %v", src, err, loc = loc)
	return f
}

// The move with this rule and direction at the part the nth tile reading
// `text` selects, and the formula it gives.
@(private = "file")
move_at :: proc(
	t: ^testing.T,
	f: logic.Formula,
	text: string,
	nth: int,
	rule: logic.Rule,
	direction: logic.Direction,
	loc := #caller_location,
) -> (
	move: logic.Move,
	after: logic.Formula,
	ok: bool,
) {
	tiles := logic.formula_tiles(f)
	seen := 0
	for tile in tiles.items[:tiles.count] {
		if tile.text != text { continue }
		if seen < nth {
			seen += 1
			continue
		}
		moves := logic.valid_moves(f, tile.node)
		for m in moves.items[:moves.count] {
			if m.rule != rule || m.direction != direction { continue }
			result := logic.apply_move(f, m)
			if result.error != .None { break }
			return m, result.formula, true
		}
		break
	}
	testing.expectf(t, false, "no %v %v at tile %q #%d", rule, direction, text, nth, loc = loc)
	return {}, {}, false
}

@(private = "file")
animate :: proc(
	t: ^testing.T,
	src: string,
	text: string,
	nth: int,
	rule: logic.Rule,
	direction: logic.Direction,
	loc := #caller_location,
) -> (
	a: Logic_Animation,
	ok: bool,
) {
	before := formula_of(t, src, loc)
	move, after := move_at(t, before, text, nth, rule, direction, loc) or_return
	a, ok = logic_move_animation(before, after, move)
	testing.expectf(t, ok, "%q: %v animates", src, rule, loc = loc)
	return
}

@(private = "file")
expect_mapping :: proc(t: ^testing.T, a: ^Logic_Animation, want: []int, loc := #caller_location) {
	if !testing.expectf(
		t,
		a.source.count == len(want),
		"%d source tiles, want %d",
		a.source.count,
		len(want),
		loc = loc,
	) {
		return
	}
	for w, i in want {
		testing.expectf(
			t,
			a.source_to_result[i] == w,
			"source tile %d (%q) goes to %d, want %d",
			i,
			a.source.items[i].text,
			a.source_to_result[i],
			w,
			loc = loc,
		)
	}
}

@(private = "file")
near :: proc(a, b: shared.Rect) -> bool {
	return(
		math.abs(a.x - b.x) < 0.01 &&
		math.abs(a.y - b.y) < 0.01 &&
		math.abs(a.w - b.w) < 0.01 &&
		math.abs(a.h - b.h) < 0.01 \
	)
}

// The frame shows exactly `tiles`, solid, in their own slots, and nothing else.
@(private = "file")
shows_exactly :: proc(frame: ^Logic_Animation_Frame, tiles: ^logic.Tile_List) -> bool {
	visible := 0
	for item in frame.items[:frame.count] {
		if item.presence > 0.001 { visible += 1 }
	}
	if visible != tiles.count { return false }
	for i in 0 ..< tiles.count {
		want := lg_tile_rect(BOX, tiles.count, i)
		found := false
		for item in frame.items[:frame.count] {
			if item.tile.text == tiles.items[i].text &&
			   near(item.rect, want) &&
			   item.presence > 0.999 {
				found = true
				break
			}
		}
		if !found { return false }
	}
	return true
}

@(private = "file")
at_time :: proc(a: Logic_Animation, elapsed: f32, playback: Gameplay_Playback) -> Logic_Animation {
	b := a
	b.elapsed = elapsed
	b.playback = playback
	return b
}

// ============================================================================
// Feature: tiles that survive a move travel to their new place
//   Rule: the unchanged start and end of the formula stay paired in order; in
//         between, each result tile takes the nearest unused source tile that
//         reads the same. Other source tiles fade out, other result tiles in.
// ============================================================================

@(test)
given_a_commutation_when_animated_then_the_two_sides_swap_places :: proc(t: ^testing.T) {
	a, ok := animate(t, "p ∧ q", "∧", 0, .Commutation, .Forward)
	if !ok { return }
	// p ∧ q → q ∧ p: p and q trade slots, ∧ stays.
	expect_mapping(t, &a, {2, 1, 0})
	testing.expect_value(t, a.caption, "Commutation")
	testing.expect_value(t, a.kind, Logic_Animation_Kind.Move)
	testing.expect_value(t, a.playback, Gameplay_Playback.Forward)
	testing.expect_value(t, a.duration, LOGIC_MOVE_DURATION)
}

@(test)
given_an_implication_when_animated_then_letters_travel_and_the_connective_is_replaced :: proc(
	t: ^testing.T,
) {
	a, ok := animate(t, "p → q", "→", 0, .Implication, .Forward)
	if !ok { return }
	// p → q → ¬ p ∨ q
	expect_mapping(t, &a, {1, -1, 3})
	want_matched := [?]bool{false, true, false, true}
	for w, i in want_matched {
		testing.expectf(t, a.result_matched[i] == w, "result tile %d matched: %v", i, w)
	}
	testing.expect_value(t, a.caption, "Implication")
	testing.expect_value(t, a.choreography, Logic_Choreography.Glide)
}

@(test)
given_a_move_inside_a_larger_formula_when_animated_then_the_surroundings_stay_paired :: proc(
	t: ^testing.T,
) {
	// r ∧ (p → q) → r ∧ (¬p ∨ q), Implication on the inner arrow.
	a, ok := animate(t, "r ∧ (p → q)", "→", 0, .Implication, .Forward)
	if !ok { return }
	// Source: r ∧ ( p → q ); result: r ∧ ( ¬ p ∨ q )
	expect_mapping(t, &a, {0, 1, 2, 4, -1, 6, 7})
}

@(test)
given_absorption_when_animated_then_the_letter_that_survives_is_the_outer_one :: proc(
	t: ^testing.T,
) {
	// p ∧ (p ∨ q) → p: the law keeps the outer p, so that one stays; the
	// inner p, though nearer the result's slot, goes with the rest.
	a, ok := animate(t, "p ∧ (p ∨ q)", "∧", 0, .Absorption, .Forward)
	if !ok { return }
	expect_mapping(t, &a, {0, -1, -1, -1, -1, -1, -1})
}

@(test)
given_an_empty_formula_when_animated_then_there_is_no_animation :: proc(t: ^testing.T) {
	f := formula_of(t, "p ∧ q")
	_, ok := logic_move_animation({}, f, {})
	testing.expect(t, !ok, "no source formula")
	_, ok = logic_move_animation(f, {}, {})
	testing.expect(t, !ok, "no result formula")
}

// ============================================================================
// Feature: a move animation starts and ends exactly on the formulas
//   Rule: for ANY move a player can make in the LOGIC catalog, the first frame
//         is exactly the formula before it and the last exactly the one after
//         it; rewound, the other way round. Matched tiles read the same, and
//         no tile is matched twice.
// ============================================================================

@(test)
given_every_move_from_every_logic_start_when_animated_then_it_starts_and_ends_on_the_formulas :: proc(
	t: ^testing.T,
) {
	checked := 0
	for puzzle in puzzles_in(.Logic) {
		w, err := logic_workspace_init(puzzle)
		if !testing.expectf(t, err == .None, "%s starts", puzzle.title) { continue }
		before := logic_workspace_current(&w)
		tiles := logic.formula_tiles(before)
		for tile in tiles.items[:tiles.count] {
			logic_workspace_select(&w, tile.node)
			for m in w.moves.items[:w.moves.count] {
				moved := logic.apply_move(before, m)
				a, ok := logic_move_animation(before, moved.formula, m)
				if !testing.expectf(t, ok, "%s: %v animates", puzzle.title, m.rule) { return }
				checked += 1

				used: [logic.MAX_TILES]bool
				for i in 0 ..< a.source.count {
					j := a.source_to_result[i]
					if j < 0 { continue }
					if !testing.expectf(
						t,
						j < a.result.count &&
						!used[j] &&
						a.result_matched[j] &&
						a.source.items[i].text == a.result.items[j].text,
						"%s %v: source tile %d pairs with result tile %d",
						puzzle.title,
						m.rule,
						i,
						j,
					) {
						return
					}
					used[j] = true
				}

				first := logic_animation_frame(at_time(a, 0, .Forward), BOX)
				last := logic_animation_frame(at_time(a, a.duration, .Forward), BOX)
				undo_first := logic_animation_frame(at_time(a, 0, .Rewind), BOX)
				undo_last := logic_animation_frame(at_time(a, a.duration, .Rewind), BOX)
				if !testing.expectf(
					t,
					shows_exactly(&first, &a.source) &&
					shows_exactly(&last, &a.result) &&
					shows_exactly(&undo_first, &a.result) &&
					shows_exactly(&undo_last, &a.source),
					"%s %v %v: frames start and end on the formulas",
					puzzle.title,
					m.rule,
					m.direction,
				) {
					return
				}
			}
		}
		logic_workspace_select(&w, before.root)
	}
	testing.expect(t, checked > 20, "many moves were checked")
}

@(test)
given_a_move_halfway_when_framed_then_its_tiles_are_between_the_two_formulas :: proc(
	t: ^testing.T,
) {
	a, ok := animate(t, "p ∧ q", "∧", 0, .Commutation, .Forward)
	if !ok { return }
	frame := logic_animation_frame(at_time(a, a.duration / 2, .Forward), BOX)
	// p travels from slot 0 to slot 2: halfway, it is strictly in between.
	from := lg_tile_rect(BOX, 3, 0)
	to := lg_tile_rect(BOX, 3, 2)
	found := false
	for item in frame.items[:frame.count] {
		if item.tile.text != "p" { continue }
		found = true
		testing.expectf(
			t,
			item.rect.x > from.x && item.rect.x < to.x,
			"p at %v, between %v and %v",
			item.rect,
			from,
			to,
		)
	}
	testing.expect(t, found, "p is drawn")
}

// ============================================================================
// Feature: restart melts the formula back to the start
// ============================================================================

@(test)
given_a_restart_when_it_plays_then_the_abandoned_formula_gives_way_to_the_start :: proc(
	t: ^testing.T,
) {
	start := formula_of(t, "¬(p → q)")
	abandoned := formula_of(t, "¬¬¬(p → q)")
	a := logic_restart_animation(start, abandoned)

	testing.expect_value(t, a.kind, Logic_Animation_Kind.Restart)
	testing.expect_value(t, a.playback, Gameplay_Playback.Rewind)
	testing.expect_value(t, a.caption, LOGIC_RESTART_CAPTION)
	testing.expect(t, a.duration > 0, "it takes time")
	first := logic_animation_frame(a, BOX)
	testing.expect(t, shows_exactly(&first, &a.result), "it starts on the abandoned formula")
	a.elapsed = a.duration
	last := logic_animation_frame(a, BOX)
	testing.expect(t, shows_exactly(&last, &a.source), "it ends on the start formula")
}

// ============================================================================
// Feature: playback
//   Rule: a move plays for LOGIC_MOVE_DURATION; a rewind replays it faster;
//         either ends on its own.
// ============================================================================

@(test)
given_a_move_animation_when_time_passes_then_it_ends_after_its_duration :: proc(t: ^testing.T) {
	a, ok := animate(t, "p ∧ q", "∧", 0, .Commutation, .Forward)
	if !ok { return }
	logic_animation_tick(&a, LOGIC_MOVE_DURATION * 0.5)
	testing.expect_value(t, a.kind, Logic_Animation_Kind.Move)
	testing.expect_value(t, logic_animation_time(a), LOGIC_MOVE_DURATION * 0.5)
	logic_animation_tick(&a, LOGIC_MOVE_DURATION * 0.6)
	testing.expect_value(t, a.kind, Logic_Animation_Kind.None)
}

@(test)
given_a_rewind_when_time_passes_then_it_runs_faster_and_backwards :: proc(t: ^testing.T) {
	a, ok := animate(t, "p ∧ q", "∧", 0, .Commutation, .Forward)
	if !ok { return }
	a.playback = .Rewind
	testing.expect_value(t, logic_animation_time(a), LOGIC_MOVE_DURATION) // starts at "after"
	rewind := LOGIC_MOVE_DURATION / GP_REWIND_RATE
	logic_animation_tick(&a, rewind * 0.9)
	testing.expect_value(t, a.kind, Logic_Animation_Kind.Move)
	logic_animation_tick(&a, rewind * 0.2)
	testing.expect_value(t, a.kind, Logic_Animation_Kind.None)
}

// ============================================================================
// Feature: Distribution passes its factor like ALGEBRA's Distribute
//   Rule: forward, a ∘ (b • c) lifts a copy of "a ∘" and carries it to b, then
//         to c, outlining each as it lands ("PASSING FACTOR · 01 / 02"), then
//         cross-fades into the result ("DISTRIBUTED"). Backward (factoring)
//         keeps the glide.
// ============================================================================

@(private = "file")
card_items :: proc(frame: ^Logic_Animation_Frame) -> (texts: [8]string, count: int) {
	for item in frame.items[:frame.count] {
		if !item.card || item.presence <= 0.001 { continue }
		if count < len(texts) {
			texts[count] = item.tile.text
			count += 1
		}
	}
	return
}

@(private = "file")
expect_distribution :: proc(
	t: ^testing.T,
	src: string,
	text: string,
	factor: [2]int,
	targets: [2][2]int,
	loc := #caller_location,
) -> (
	a: Logic_Animation,
	ok: bool,
) {
	a = animate(t, src, text, 0, .Distribution, .Forward, loc) or_return
	testing.expect_value(t, a.choreography, Logic_Choreography.Distribute, loc = loc)
	testing.expect_value(t, a.distribution.factor, factor, loc = loc)
	testing.expect_value(t, a.distribution.targets, targets, loc = loc)
	testing.expect_value(t, a.duration, LOGIC_DISTRIBUTION_DURATION, loc = loc)
	return a, true
}

@(test)
given_a_forward_distribution_when_animated_then_the_factor_and_its_two_terms_are_found :: proc(
	t: ^testing.T,
) {
	// p ∧ ( q ∨ r ): the factor is "p ∧", the terms q and r.
	_, _ = expect_distribution(t, "p ∧ (q ∨ r)", "∧", {0, 1}, {{3, 3}, {5, 5}})
	// ¬ p ∨ q ∧ r: a negated factor, terms without brackets.
	_, _ = expect_distribution(t, "¬p ∨ q ∧ r", "∨", {0, 2}, {{3, 3}, {5, 5}})
	// ( p ∨ q ) ∧ ( r ∨ s ): a bracketed factor carries its brackets.
	_, _ = expect_distribution(t, "(p ∨ q) ∧ (r ∨ s)", "∧", {0, 5}, {{7, 7}, {9, 9}})
	// p ∧ ( ¬ q ∨ r ): a term of several tiles.
	_, _ = expect_distribution(t, "p ∧ (¬q ∨ r)", "∧", {0, 1}, {{3, 4}, {6, 6}})
}

@(test)
given_a_forward_distribution_when_it_plays_then_the_factor_card_visits_each_term_in_turn :: proc(
	t: ^testing.T,
) {
	a, ok := expect_distribution(t, "p ∧ (q ∨ r)", "∧", {0, 1}, {{3, 3}, {5, 5}})
	if !ok { return }
	n := a.source.count
	pass := GP_DISTRIBUTION_PASS_DURATION

	// Halfway through the first pass: "p ∧" is in flight towards q, every
	// source tile still solid in its slot.
	frame := logic_animation_frame(at_time(a, pass * 0.4, .Forward), BOX)
	testing.expect_value(t, frame.banner, Logic_Banner.Passing_Factor)
	testing.expect_value(t, frame.stage, 1)
	testing.expect_value(t, frame.stages, 2)
	texts, count := card_items(&frame)
	testing.expect(t, count == 2 && texts[0] == "p" && texts[1] == "∧", "the card reads p ∧")
	start := lg_tile_rect(BOX, n, 0)
	q := lg_tile_rect(BOX, n, 3)
	testing.expectf(
		t,
		frame.card.x > start.x && frame.card.x < q.x,
		"the card at %v, on its way from %v to %v",
		frame.card,
		start,
		q,
	)
	testing.expect(t, !frame.has_highlight, "q is not outlined before the card lands")
	solid := 0
	for item in frame.items[:frame.count] {
		if !item.card && item.presence > 0.999 { solid += 1 }
	}
	testing.expect_value(t, solid, n)

	// Landed: q is outlined.
	frame = logic_animation_frame(at_time(a, pass * 0.9, .Forward), BOX)
	testing.expect(t, frame.has_highlight && near(frame.highlight, q), "q is outlined")

	// Second pass: on its way to r.
	frame = logic_animation_frame(at_time(a, pass * 1.4, .Forward), BOX)
	testing.expect_value(t, frame.stage, 2)
	r := lg_tile_rect(BOX, n, 5)
	testing.expectf(
		t,
		frame.card.x > start.x && frame.card.x < r.x,
		"the card heads for r: %v",
		frame.card,
	)
	frame = logic_animation_frame(at_time(a, pass * 1.9, .Forward), BOX)
	testing.expect(t, frame.has_highlight && near(frame.highlight, r), "r is outlined")

	// Settling: no card, the two formulas cross-fade.
	frame = logic_animation_frame(
		at_time(a, 2 * pass + GP_DISTRIBUTION_SETTLE_DURATION / 2, .Forward),
		BOX,
	)
	testing.expect_value(t, frame.banner, Logic_Banner.Distributed)
	_, count = card_items(&frame)
	testing.expect_value(t, count, 0)
	fading := 0
	for item in frame.items[:frame.count] {
		if item.presence > 0.01 && item.presence < 0.99 { fading += 1 }
	}
	testing.expect_value(t, fading, a.source.count + a.result.count)
}

@(test)
given_a_forward_distribution_when_played_or_undone_then_it_starts_and_ends_on_the_formulas :: proc(
	t: ^testing.T,
) {
	Case :: struct {
		src, op: string, // the formula and its outer connective
	}
	for c in ([?]Case{{"p ∧ (q ∨ r)", "∧"}, {"¬p ∨ q ∧ r", "∨"}, {"(p ∨ q) ∧ (r ∨ s)", "∧"}}) {
		src := c.src
		a, ok := animate(t, src, c.op, 0, .Distribution, .Forward)
		if !ok { return }
		first := logic_animation_frame(at_time(a, 0, .Forward), BOX)
		last := logic_animation_frame(at_time(a, a.duration, .Forward), BOX)
		undo_first := logic_animation_frame(at_time(a, 0, .Rewind), BOX)
		undo_last := logic_animation_frame(at_time(a, a.duration, .Rewind), BOX)
		if !testing.expectf(
			t,
			shows_exactly(&first, &a.source) &&
			shows_exactly(&last, &a.result) &&
			shows_exactly(&undo_first, &a.result) &&
			shows_exactly(&undo_last, &a.source),
			"%q: frames start and end on the formulas",
			src,
		) {
			return
		}
	}
}

@(test)
given_a_backward_distribution_when_animated_then_it_mirrors_the_forward_one :: proc(
	t: ^testing.T,
) {
	// p ∧ q ∨ p ∧ r → p ∧ ( q ∨ r ): the ranges are the bracketed formula's.
	a, ok := animate(t, "p ∧ q ∨ p ∧ r", "∨", 0, .Distribution, .Backward)
	if !ok { return }
	testing.expect_value(t, a.choreography, Logic_Choreography.Distribute)
	testing.expect(t, a.mirrored, "mirrored")
	testing.expect_value(t, a.duration, LOGIC_DISTRIBUTION_DURATION)
	testing.expect_value(t, a.distribution.factor, [2]int{0, 1})
	testing.expect_value(t, a.distribution.targets, [2][2]int{{3, 3}, {5, 5}})

	// Every frame is the forward Distribution of the result, time reversed.
	forward, f_ok := animate(t, "p ∧ (q ∨ r)", "∧", 0, .Distribution, .Forward)
	if !f_ok { return }
	samples := [?]f32{0, 0.1, 0.25, 0.4, 0.55, 0.7, 0.85, 1}
	for u in samples {
		back := logic_animation_frame(at_time(a, u * a.duration, .Forward), BOX)
		ahead := logic_animation_frame(at_time(forward, (1 - u) * a.duration, .Forward), BOX)
		same := back.count == ahead.count && back.has_highlight == ahead.has_highlight
		for k in 0 ..< min(back.count, ahead.count) {
			x, y := back.items[k], ahead.items[k]
			if x.tile.text != y.tile.text ||
			   !near(x.rect, y.rect) ||
			   math.abs(x.presence - y.presence) > 0.001 ||
			   x.card != y.card {
				same = false
			}
		}
		if !testing.expectf(t, same, "at %v the frame mirrors the forward one", u) { return }
	}
}

@(test)
given_a_backward_distribution_when_it_plays_then_it_factors_and_gathers_the_copies :: proc(
	t: ^testing.T,
) {
	a, ok := animate(t, "p ∧ q ∨ p ∧ r", "∨", 0, .Distribution, .Backward)
	if !ok { return }
	pass, settle := GP_DISTRIBUTION_PASS_DURATION, GP_DISTRIBUTION_SETTLE_DURATION
	n := a.result.count // the passes play over the bracketed formula

	frame := logic_animation_frame(at_time(a, settle / 2, .Forward), BOX)
	testing.expect_value(t, frame.banner, Logic_Banner.Factoring)

	// The first gathering leaves r: the card is between r and the factor.
	frame = logic_animation_frame(at_time(a, settle + pass * 0.6, .Forward), BOX)
	testing.expect_value(t, frame.banner, Logic_Banner.Gathering_Factor)
	testing.expect_value(t, frame.stage, 1)
	testing.expect_value(t, frame.stages, 2)
	factor := lg_tile_rect(BOX, n, 0)
	r := lg_tile_rect(BOX, n, 5)
	testing.expectf(t, frame.card.x > factor.x && frame.card.x < r.x, "the card at %v", frame.card)
	texts, count := card_items(&frame)
	testing.expect(t, count == 2 && texts[0] == "p" && texts[1] == "∧", "the card reads p ∧")

	// Then the copy on q.
	frame = logic_animation_frame(at_time(a, settle + pass * 1.6, .Forward), BOX)
	testing.expect_value(t, frame.stage, 2)
	q := lg_tile_rect(BOX, n, 3)
	testing.expectf(
		t,
		frame.card.x > factor.x && frame.card.x < q.x,
		"the card heads back from q: %v",
		frame.card,
	)
}

@(test)
given_a_backward_distribution_when_played_or_undone_then_it_starts_and_ends_on_the_formulas :: proc(
	t: ^testing.T,
) {
	Case :: struct {
		src, op: string,
	}
	for c in ([?]Case{{"p ∧ q ∨ p ∧ r", "∨"}, {"(¬p ∨ q) ∧ (¬p ∨ r)", "∧"}, {"s ∧ (p ∧ q ∨ p ∧ r)", "∨"}}) {
		a, ok := animate(t, c.src, c.op, 0, .Distribution, .Backward)
		if !ok { return }
		if !testing.expectf(
			t,
			a.choreography == .Distribute,
			"%q: mirrored Distribute",
			c.src,
		) { return }
		first := logic_animation_frame(at_time(a, 0, .Forward), BOX)
		last := logic_animation_frame(at_time(a, a.duration, .Forward), BOX)
		undo_first := logic_animation_frame(at_time(a, 0, .Rewind), BOX)
		undo_last := logic_animation_frame(at_time(a, a.duration, .Rewind), BOX)
		if !testing.expectf(
			t,
			shows_exactly(&first, &a.source) &&
			shows_exactly(&last, &a.result) &&
			shows_exactly(&undo_first, &a.result) &&
			shows_exactly(&undo_last, &a.source),
			"%q: frames start and end on the formulas",
			c.src,
		) {
			return
		}
	}
}

// ============================================================================
// Feature: De Morgan's law passes its negation like Distribution
//   Rule: forward, ¬(a ∘ b) lifts a copy of "¬" and carries it to a, then to
//         b, outlining each as it lands ("PASSING NEGATION · 01 / 02"), then
//         cross-fades into ¬a • ¬b ("AND BECOMES OR"). Backward plays the
//         forward choreography of the inverse move, time reversed: the
//         formula folds into ¬(a ∘ b), then the copies of ¬ are gathered
//         ("GATHERING NEGATION").
// ============================================================================

@(private = "file")
expect_de_morgan :: proc(
	t: ^testing.T,
	src: string,
	text: string,
	direction: logic.Direction,
	targets: [2][2]int,
	flip: [2]logic.Connective,
	loc := #caller_location,
) -> (
	a: Logic_Animation,
	ok: bool,
) {
	a = animate(t, src, text, 0, .De_Morgan, direction, loc) or_return
	testing.expect_value(t, a.choreography, Logic_Choreography.Distribute, loc = loc)
	testing.expect(t, a.distribution.negation, "the visiting part is a negation", loc = loc)
	testing.expect_value(t, a.distribution.factor, [2]int{0, 0}, loc = loc)
	testing.expect_value(t, a.distribution.targets, targets, loc = loc)
	testing.expect_value(t, a.distribution.flip, flip, loc = loc)
	testing.expect_value(t, a.duration, LOGIC_DISTRIBUTION_DURATION, loc = loc)
	testing.expect_value(t, a.mirrored, direction == .Backward, loc = loc)
	return a, true
}

@(test)
given_a_de_morgan_move_when_animated_then_the_negation_and_its_two_terms_are_found :: proc(
	t: ^testing.T,
) {
	// ¬ ( p ∧ q ): the negation, then p and q.
	_, _ = expect_de_morgan(t, "¬(p ∧ q)", "¬", .Forward, {{2, 2}, {4, 4}}, {.And, .Or})
	// ¬ ( ¬ p ∨ q ∧ r ): terms of several tiles.
	_, _ = expect_de_morgan(
		t,
		"¬(¬p ∨ q ∧ r)",
		"¬",
		.Forward,
		{{2, 3}, {5, 7}},
		{.Or, .And},
	)
	// Backward, the ranges are those of the folded formula ¬ ( p ∧ q ).
	_, _ = expect_de_morgan(t, "¬p ∨ ¬q", "∨", .Backward, {{2, 2}, {4, 4}}, {.Or, .And})
	// Distribution is not a negation.
	a, ok := animate(t, "p ∧ (q ∨ r)", "∧", 0, .Distribution, .Forward)
	if ok { testing.expect(t, !a.distribution.negation, "Distribution passes a factor") }
}

@(test)
given_a_forward_de_morgan_when_it_plays_then_the_negation_visits_each_term_in_turn :: proc(
	t: ^testing.T,
) {
	a, ok := expect_de_morgan(t, "¬(p ∧ q)", "¬", .Forward, {{2, 2}, {4, 4}}, {.And, .Or})
	if !ok { return }
	n := a.source.count
	pass := GP_DISTRIBUTION_PASS_DURATION

	frame := logic_animation_frame(at_time(a, pass * 0.4, .Forward), BOX)
	testing.expect_value(t, frame.banner, Logic_Banner.Passing_Negation)
	testing.expect_value(t, frame.stage, 1)
	testing.expect_value(t, frame.stages, 2)
	texts, count := card_items(&frame)
	testing.expect(t, count == 1 && texts[0] == "¬", "the card reads ¬")
	p := lg_tile_rect(BOX, n, 2)
	frame = logic_animation_frame(at_time(a, pass * 0.9, .Forward), BOX)
	testing.expect(t, frame.has_highlight && near(frame.highlight, p), "p is outlined")

	frame = logic_animation_frame(at_time(a, pass * 1.9, .Forward), BOX)
	testing.expect_value(t, frame.stage, 2)
	q := lg_tile_rect(BOX, n, 4)
	testing.expect(t, frame.has_highlight && near(frame.highlight, q), "q is outlined")

	frame = logic_animation_frame(
		at_time(a, 2 * pass + GP_DISTRIBUTION_SETTLE_DURATION / 2, .Forward),
		BOX,
	)
	testing.expect_value(t, frame.banner, Logic_Banner.Flipped)
	_, count = card_items(&frame)
	testing.expect_value(t, count, 0)
}

@(test)
given_a_backward_de_morgan_when_it_plays_then_it_folds_and_gathers_the_negations :: proc(
	t: ^testing.T,
) {
	a, ok := expect_de_morgan(t, "¬p ∨ ¬q", "∨", .Backward, {{2, 2}, {4, 4}}, {.Or, .And})
	if !ok { return }
	pass, settle := GP_DISTRIBUTION_PASS_DURATION, GP_DISTRIBUTION_SETTLE_DURATION

	frame := logic_animation_frame(at_time(a, settle / 2, .Forward), BOX)
	testing.expect_value(t, frame.banner, Logic_Banner.Flipped)
	frame = logic_animation_frame(at_time(a, settle + pass * 0.6, .Forward), BOX)
	testing.expect_value(t, frame.banner, Logic_Banner.Gathering_Negation)
	testing.expect_value(t, frame.stage, 1)
	texts, count := card_items(&frame)
	testing.expect(t, count == 1 && texts[0] == "¬", "the card reads ¬")

	// Every frame is the forward De Morgan of the result, time reversed.
	forward, f_ok := animate(t, "¬(p ∧ q)", "¬", 0, .De_Morgan, .Forward)
	if !f_ok { return }
	for u in ([?]f32{0, 0.1, 0.25, 0.4, 0.55, 0.7, 0.85, 1}) {
		back := logic_animation_frame(at_time(a, u * a.duration, .Forward), BOX)
		ahead := logic_animation_frame(at_time(forward, (1 - u) * a.duration, .Forward), BOX)
		same := back.count == ahead.count && back.has_highlight == ahead.has_highlight
		for k in 0 ..< min(back.count, ahead.count) {
			x, y := back.items[k], ahead.items[k]
			if x.tile.text != y.tile.text ||
			   !near(x.rect, y.rect) ||
			   math.abs(x.presence - y.presence) > 0.001 ||
			   x.card != y.card {
				same = false
			}
		}
		if !testing.expectf(t, same, "at %v the frame mirrors the forward one", u) { return }
	}
}

@(test)
given_a_de_morgan_move_when_played_or_undone_then_it_starts_and_ends_on_the_formulas :: proc(
	t: ^testing.T,
) {
	Case :: struct {
		src, text: string,
		direction: logic.Direction,
	}
	cases := [?]Case {
		{"¬(p ∧ q)", "¬", .Forward},
		{"¬(¬p ∨ q ∧ r)", "¬", .Forward},
		{"s ∧ ¬(p ∨ q)", "¬", .Forward},
		{"¬p ∨ ¬q", "∨", .Backward},
		{"¬(p ∨ q) ∧ ¬r", "∧", .Backward},
	}
	for c in cases {
		a, ok := animate(t, c.src, c.text, 0, .De_Morgan, c.direction)
		if !ok { return }
		if !testing.expectf(
			t,
			a.choreography == .Distribute,
			"%q: passes the negation",
			c.src,
		) { return }
		first := logic_animation_frame(at_time(a, 0, .Forward), BOX)
		last := logic_animation_frame(at_time(a, a.duration, .Forward), BOX)
		undo_first := logic_animation_frame(at_time(a, 0, .Rewind), BOX)
		undo_last := logic_animation_frame(at_time(a, a.duration, .Rewind), BOX)
		if !testing.expectf(
			t,
			shows_exactly(&first, &a.source) &&
			shows_exactly(&last, &a.result) &&
			shows_exactly(&undo_first, &a.result) &&
			shows_exactly(&undo_last, &a.source),
			"%q: frames start and end on the formulas",
			c.src,
		) {
			return
		}
	}
}
