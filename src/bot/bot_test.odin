package bot

import "../features"
import "core:log"
import "core:testing"

// Plays every catalog puzzle through gameplay input and fails with one line per
// broken rule (see Check in bot.odin), naming the puzzle and the moves that led there.
@(test)
the_bot_plays_every_puzzle_without_breaking_a_rule :: proc(t: ^testing.T) {
	report := play_catalog()
	log.infof(
		"bot: %d puzzles, %d states, %d moves checked, %d played by HINT",
		len(features.PUZZLES),
		report.states,
		report.transitions,
		report.hints,
	)
	for count, kind in report.kinds {
		if count > 0 { log.infof("bot:   %v × %d", kind, count) }
	}
	for count, rule in report.rules {
		if count > 0 { log.infof("bot:   %v × %d", rule, count) }
	}
	for v in report.violations {
		testing.expectf(t, false, "%s", format_violation(v))
	}
}

// ============================================================================
// Feature: the bot plays LOGIC puzzles on the LOGIC screen
//   Rule: every LOGIC puzzle is solved along its hints in exactly its par,
//         every move checked on the way, and no rule is broken.
// ============================================================================

@(test)
given_the_logic_puzzles_when_the_bot_plays_them_then_every_law_is_checked_on_the_logic_screen :: proc(
	t: ^testing.T,
) {
	report: Report
	report.violations.allocator = context.temp_allocator
	played := 0
	for puzzle, i in features.PUZZLES {
		if puzzle.category != .Logic { continue }
		play_logic_puzzle(&report, i)
		played += 1
	}
	testing.expect(t, played > 0, "there are LOGIC puzzles")
	for v in report.violations {
		testing.expectf(t, false, "%s", format_violation(v))
	}
	// Moves were really played and checked, and not just one kind of law.
	laws := 0
	for count in report.rules {
		if count > 0 { laws += 1 }
	}
	testing.expectf(t, report.transitions > played, "%d moves checked", report.transitions)
	testing.expectf(t, laws >= 5, "%d different laws checked", laws)
}

@(test)
given_a_logic_puzzle_whose_par_is_wrong_when_the_bot_plays_it_then_it_says_so :: proc(
	t: ^testing.T,
) {
	// Control: the oracles can fail. A par one more than the truth is caught.
	logic_puzzles := features.puzzles_in(.Logic)
	if !testing.expect(t, len(logic_puzzles) > 0, "there is a LOGIC puzzle") { return }
	wrong := logic_puzzles[0]
	wrong.par += 1

	report: Report
	report.violations.allocator = context.temp_allocator
	play_logic(&report, wrong, 0)

	caught := false
	for v in report.violations {
		if v.check == .Par { caught = true }
	}
	testing.expect(t, caught, "the wrong par is reported")
}

// ============================================================================
// Feature: the bot follows the hints on the Transformation screen
//   Rule: after the recommended line, every ALGEBRA and ARITHMETIC puzzle is
//         played again by HINT and Apply alone and solved in exactly its par;
//         the recommended line never beats par.
// ============================================================================

@(private = "file")
algebra_report :: proc() -> (report: Report) {
	report.violations.allocator = context.temp_allocator
	return
}

@(private = "file")
reported :: proc(report: Report, check: Check) -> bool {
	for v in report.violations {
		if v.check == check { return true }
	}
	return false
}

@(test)
given_the_inferred_goal_puzzles_when_the_bot_plays_them_then_hints_solve_each_at_par :: proc(
	t: ^testing.T,
) {
	report := algebra_report()
	pars := 0
	for puzzle, i in features.PUZZLES {
		if features.goal_is_authored(puzzle.category) { continue }
		play_puzzle(&report, i, 0)
		pars += puzzle.par
	}
	for v in report.violations {
		testing.expectf(t, false, "%s", format_violation(v))
	}
	testing.expect(t, pars > 0, "there are puzzles with a par")
	testing.expectf(
		t,
		report.hints == pars,
		"%d moves by HINT, the pars add up to %d",
		report.hints,
		pars,
	)
}

@(test)
given_a_puzzle_where_hints_beat_the_recommender_when_the_bot_plays_it_then_both_lines_pass :: proc(
	t: ^testing.T,
) {
	// The recommended line takes 5 moves, the hints 4: par is the hints'.
	puzzle := features.puzzles_in(.Algebra)[0]
	puzzle.start, puzzle.par = "2(x + 1) + 1 = 3x + 1", 4
	report := algebra_report()
	play_algebra(&report, puzzle, 0)
	for v in report.violations {
		testing.expectf(t, false, "%s", format_violation(v))
	}
	testing.expect_value(t, report.hints, 4)

	// Control: par 5 (the recommender's length) is not what the hints take.
	puzzle.par = 5
	report = algebra_report()
	play_algebra(&report, puzzle, 0)
	testing.expect(t, reported(report, .Par), "par 5 is reported")
}

@(test)
given_an_algebra_puzzle_whose_par_is_wrong_when_the_bot_plays_it_then_it_says_so :: proc(
	t: ^testing.T,
) {
	// Control: the oracles can fail. A par one off either way is caught.
	for delta in ([?]int{1, -1}) {
		wrong := features.puzzles_in(.Algebra)[0]
		wrong.par += delta
		report := algebra_report()
		play_algebra(&report, wrong, 0)
		testing.expectf(t, reported(report, .Par), "par %+d is reported", delta)
	}
}

// ============================================================================
// Feature: the bot explores off its line on either screen
//   Rule: with no exploring, every move on the solving line is still checked;
//         each level of exploring checks more moves and states than the last.
// ============================================================================

@(test)
given_either_screen_when_the_bot_explores_deeper_then_it_checks_more :: proc(t: ^testing.T) {
	for category in ([2]features.Category{.Algebra, .Logic}) {
		puzzle := features.puzzles_in(category)[0]
		previous: Report
		for depth in 0 ..= 2 {
			report := algebra_report()
			if category == .Logic {
				play_logic(&report, puzzle, depth)
			} else {
				play_algebra(&report, puzzle, depth)
			}
			if !testing.expectf(
				t,
				len(report.violations) == 0,
				"%v at depth %d: %d violations",
				category,
				depth,
				len(report.violations),
			) {
				return
			}
			if depth == 0 {
				testing.expectf(
					t,
					report.transitions >= puzzle.par,
					"%v: %d line moves checked, par is %d",
					category,
					report.transitions,
					puzzle.par,
				)
			} else {
				testing.expectf(
					t,
					report.transitions > previous.transitions && report.states > previous.states,
					"%v: depth %d checks %d moves and %d states, depth %d checked %d and %d",
					category,
					depth,
					report.transitions,
					report.states,
					depth - 1,
					previous.transitions,
					previous.states,
				)
			}
			previous = report
		}
	}
}
