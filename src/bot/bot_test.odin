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
