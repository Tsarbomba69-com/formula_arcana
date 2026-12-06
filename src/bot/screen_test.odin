package bot

import "../algebra"
import "../features"
import "../logic"
import "core:testing"

// ============================================================================
// Feature: the bot drives either screen the same way
//   Rule: what the bot reads (formula, step, moves, history, animation) and
//         what it does (click, key, tick, scroll, settle, copy) mean the same
//         on the Transformation screen and on the LOGIC screen.
// ============================================================================

@(private = "file")
first_puzzle :: proc(category: features.Category) -> features.Puzzle {
	for p in features.PUZZLES {
		if p.category == category { return p }
	}
	return {}
}

// Opens `puzzle` on its screen, on the heap; free it with bot_release.
@(private = "file")
open_screen :: proc(puzzle: features.Puzzle) -> Bot_Screen {
	ctx := bot_context()
	if features.goal_is_authored(puzzle.category) {
		s := new(features.Logic_Gameplay_State)
		s^ = features.init_logic_gameplay(&ctx, puzzle, features.run_info_for({}))
		return s
	}
	s := new(features.Gameplay_State)
	s^ = features.init_gameplay(&ctx, puzzle, features.run_info_for({}))
	return s
}

@(private = "file")
canonical :: proc(puzzle: features.Puzzle) -> string {
	if features.goal_is_authored(puzzle.category) {
		f, _ := logic.parse_formula(puzzle.start)
		buf: [logic.LABEL_CAP * 2]u8
		return clone_text(logic.format_formula(f, buf[:]))
	}
	eq, _ := features.parse_puzzle_start(puzzle)
	buf: [algebra.LABEL_CAP * 2]u8
	return clone_text(algebra.format_equation(eq, buf[:]))
}

@(private = "file")
clone_text :: proc(s: string) -> string {
	return bot_join("", s)
}

@(private = "file")
BOTH :: [2]features.Category{.Algebra, .Logic}

@(test)
given_either_screen_when_opened_then_the_bot_reads_its_start :: proc(t: ^testing.T) {
	for category in BOTH {
		puzzle := first_puzzle(category)
		screen := open_screen(puzzle)
		defer bot_release(screen)
		testing.expectf(
			t,
			bot_current_text(screen) == canonical(puzzle),
			"%v: reads %q, want %q",
			category,
			bot_current_text(screen),
			canonical(puzzle),
		)
		testing.expect_value(t, bot_step(screen), 0)
		testing.expect(t, !bot_solved(screen), "not solved at the start")
		testing.expect(t, bot_tile_count(screen) > 0, "tiles to click")
		count, _ := bot_moves(screen)
		testing.expectf(t, count > 0, "%v: moves listed at the start", category)
		testing.expect(t, !bot_animating(screen), "nothing plays at the start")
		frame := bot_frame(screen)
		testing.expect(t, frame != nil && frame.tree.count > 0, "the frame has its tree")
	}
}

@(test)
given_either_screen_when_the_pause_button_is_clicked_then_it_pauses :: proc(t: ^testing.T) {
	for category in BOTH {
		screen := open_screen(first_puzzle(category))
		defer bot_release(screen)
		_ = bot_click(screen, bot_frame(screen).pause_node)
		testing.expectf(t, bot_frame(screen).paused, "%v: the pause button pauses", category)
		bot_key(screen, .Pause)
		testing.expectf(t, !bot_frame(screen).paused, "%v: Pause resumes", category)
	}
}

@(test)
given_either_screen_when_the_hint_is_applied_and_undone_then_it_animates_both_ways :: proc(
	t: ^testing.T,
) {
	for category in BOTH {
		screen := open_screen(first_puzzle(category))
		defer bot_release(screen)
		before := bot_current_text(screen)

		_ = bot_click(screen, bot_frame(screen).hint_node)
		_, selected := bot_moves(screen)
		if !testing.expectf(t, selected >= 0, "%v: HINT puts the cursor on a move", category) {
			continue
		}
		name := bot_move_name(screen, selected)
		key := bot_move_key(screen, selected)
		testing.expect(t, name != "", "the move has a name")
		testing.expectf(
			t,
			len(key) > len(before) && key[:len(before)] == before && key[len(before)] == '|',
			"%v: the key %q starts with the formula",
			category,
			key,
		)

		_ = bot_click(screen, bot_frame(screen).apply_node)
		testing.expect_value(t, bot_step(screen), 1)
		testing.expectf(t, bot_animating(screen), "%v: the move animates", category)
		elapsed, duration := bot_animation_clock(screen)
		testing.expect(t, duration > 0 && elapsed >= 0, "the animation has a clock")
		rewinding, _ := bot_animation_view(screen)
		testing.expect(t, !rewinding, "a move plays forward")
		title, _ := bot_last_entry(screen)
		testing.expectf(t, title == name, "%v: history reads %q, want %q", category, title, name)
		testing.expectf(t, bot_settle(screen), "%v: the move settles", category)
		testing.expect(t, !bot_animating(screen), "and stops")

		bot_key(screen, .Undo)
		caption: string
		rewinding, caption = bot_animation_view(screen)
		testing.expectf(t, rewinding, "%v: undo rewinds", category)
		testing.expectf(
			t,
			caption == name,
			"%v: the rewind reads %q, want %q",
			category,
			caption,
			name,
		)
		testing.expect(t, bot_settle(screen), "the rewind settles")
		testing.expect_value(t, bot_current_text(screen), before)
	}
}

@(test)
given_a_copy_when_it_plays_on_then_the_original_is_untouched_until_it_adopts_it :: proc(
	t: ^testing.T,
) {
	for category in BOTH {
		screen := open_screen(first_puzzle(category))
		defer bot_release(screen)
		probe := bot_clone(screen)
		defer bot_release(probe)
		_ = bot_click(probe, bot_frame(probe).hint_node)
		_ = bot_click(probe, bot_frame(probe).apply_node)
		_ = bot_settle(probe)
		testing.expect_value(t, bot_step(probe), 1)
		testing.expectf(t, bot_step(screen) == 0, "%v: the original did not move", category)
		bot_adopt(screen, probe)
		testing.expect_value(t, bot_step(screen), 1)
		testing.expect_value(t, bot_current_text(screen), bot_current_text(probe))
	}
}

@(test)
given_more_cards_than_the_panel_shows_when_the_last_is_revealed_then_it_is_in_view :: proc(
	t: ^testing.T,
) {
	puzzle := first_puzzle(.Logic)
	puzzle.start = "(p ∨ q) ∧ (p ∨ q)" // five moves at the whole formula
	puzzle.goal = "p ∨ q"
	screen := open_screen(puzzle)
	defer bot_release(screen)
	count, _ := bot_moves(screen)
	if !testing.expect(t, count >= 5, "five cards") { return }
	frame := bot_frame(screen)
	view := features.gp_moves_view_rect(frame.origin_x)
	last := frame.move_nodes[count - 1]
	r := frame.tree.nodes[last].rect
	if !testing.expect(
		t,
		r.y + r.h / 2 > view.y + view.h,
		"the last card starts below the panel",
	) {
		return
	}
	testing.expect(t, bot_reveal_card(screen, count - 1), "the wheel brings it into view")
	r = frame.tree.nodes[last].rect
	testing.expect(t, r.y + r.h / 2 <= view.y + view.h, "and it is")
}

@(test)
given_the_transformation_screen_when_a_tile_is_clicked_then_apply_has_a_scope :: proc(
	t: ^testing.T,
) {
	algebra_screen := open_screen(first_puzzle(.Algebra))
	defer bot_release(algebra_screen)
	testing.expect(t, !bot_has_scope(algebra_screen), "nothing selected at the start")
	_ = bot_click(algebra_screen, algebra_screen.(^features.Gameplay_State).tile_nodes[0])
	testing.expect(t, bot_has_scope(algebra_screen), "a clicked tile is a scope")

	logic_screen := open_screen(first_puzzle(.Logic))
	defer bot_release(logic_screen)
	testing.expect(t, bot_has_scope(logic_screen), "LOGIC always has a selection")
}

@(test)
given_either_screen_when_drawn_then_the_capture_holds_its_glyphs :: proc(t: ^testing.T) {
	frames := new([1]Frame)
	defer free(frames)
	for category in BOTH {
		screen := open_screen(first_puzzle(category))
		defer bot_release(screen)
		bot_draw(screen, bot_context(), &frames[0])
		testing.expectf(t, frames[0].count > 0, "%v: drawing records glyphs", category)
		found := false
		for g in frames[0].glyphs[:frames[0].count] {
			if g.text == "FORMULA ARCANA" { found = true }
		}
		testing.expectf(t, found, "%v: the frame's header is captured", category)
	}
}
