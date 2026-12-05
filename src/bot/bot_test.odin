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
	for v in report.violations {
		testing.expectf(t, false, "%s", format_violation(v))
	}
}

// ============================================================================
// Feature: the bot plays the puzzles of the screen it drives
//   Rule: LOGIC puzzles (authored goal, their own screen) are skipped; every
//         other catalog puzzle is played.
// ============================================================================

@(test)
given_a_logic_puzzle_when_the_bot_picks_puzzles_then_it_skips_it :: proc(t: ^testing.T) {
	logic_puzzles := features.puzzles_in(.Logic)
	if !testing.expect(t, len(logic_puzzles) > 0, "the LOGIC catalog is not empty") { return }
	for puzzle in logic_puzzles {
		testing.expectf(t, !bot_plays(puzzle), "%s is skipped", puzzle.title)
	}
	// Control: every other catalog puzzle is played.
	for puzzle in features.PUZZLES {
		if puzzle.category == .Logic { continue }
		testing.expectf(t, bot_plays(puzzle), "%s is played", puzzle.title)
	}
}
