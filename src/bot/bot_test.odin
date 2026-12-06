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
		"bot: %d puzzles, %d states, %d moves checked",
		len(features.PUZZLES),
		report.states,
		report.transitions,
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
