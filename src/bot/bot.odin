package bot

// ============================================================================
// Testing bot: an automated player that solves every puzzle through gameplay
// input (clicks on tiles, move cards, tabs and Apply; Undo; frame ticks) and
// checks general rules ("oracles") on every step instead of expected outputs.
//
// Unit tests pin behaviour someone thought of. The bot catches what nobody
// specified: a move that silently loses its animation, a formula that jumps at
// the end of an animation, a reachable dead end, a chip landing on a tile that
// does not change. It plays the recommended path to the solution and, at every
// state on that path, applies every move a player can reach from any tile.
//
// Pure: no window, no raylib. Drawing goes to a capture renderer that records
// each draw_text call with its position. Headed mode (src/bot/headed, run with
// `./build.sh bot`) plays the same game in a window: a Watcher is shown every
// simulated frame of the state the bot acts on.
// ============================================================================

import "../algebra"
import "../features"
import "../logic"
import "../shared"
import "core:fmt"
import "core:strings"

// Moves explored off the main path at every state on it: 1 = each reachable
// move; 2 = also every move after each of those.
BOT_EXPLORE_DEPTH :: 2
// LOGIC states offer more moves than algebra ones (any part of any formula),
// so the CI run explores one level less there.
BOT_LOGIC_EXPLORE_DEPTH :: 1
// Frames the headed bot lingers on a solved puzzle.
BOT_LINGER_FRAMES :: 60
// Frame tick used to advance animations, in seconds.
BOT_FRAME :: f32(1.0 / 60.0)
// Glyphs within this many design units count as "in the same place".
BOT_POSITION_TOLERANCE :: f32(2)

Check :: enum {
	Start, // the puzzle opens with a playable workspace
	Solvable, // the recommended path reaches the solved state
	Recommended_Reachable, // the recommended move can be reached by selecting a tile
	Dead_End, // an unsolved state offers no move
	Apply, // Apply commits exactly the selected move
	Equivalence, // a move keeps the puzzle's solution
	Round_Trip, // printing then parsing a formula gives the same formula
	Capacity, // the formula fits the tile capacity
	Animated, // every applied move plays an animation
	Settles, // an animation ends
	Start_Continuity, // an animation's first frame matches the formula before it
	End_Continuity, // an animation's last frame matches the formula after it
	Merge_Target, // a balance chip merges only into a tile that changes
	Undo, // undo restores the previous formula and rewinds the move's animation
	Filter, // a category tab lists only that category's moves
	Solved_State, // a solved puzzle offers no move and rejects Apply
	Selection, // LOGIC: a tile selects the part it names; clicking it again, the whole formula
	Hint, // HINT selects the solver's next move (and its tile) without applying it
	Par, // following the hints solves the puzzle in exactly its par, and no line beats it
}

Violation :: struct {
	puzzle: string,
	path:   string, // moves from the start: "Distribute 3 → Combine constants"
	check:  Check,
	detail: string,
}

Report :: struct {
	violations:  [dynamic]Violation,
	transitions: int, // moves applied and checked
	states:      int, // distinct formulas checked
	kinds:       [algebra.Move_Kind]int, // transitions per move kind
	rules:       [logic.Rule]int, // LOGIC transitions per law
	hints:       int, // moves played through HINT and Apply, on either screen
}

// The screen a watcher is shown: Transformation, or LOGIC.
Bot_Screen :: union {
	^features.Gameplay_State,
	^features.Logic_Gameplay_State,
}

// ---- Headed mode -----------------------------------------------------------------

// What a watcher shows besides the game: where the bot is and what it found.
Watch_Status :: struct {
	report:       ^Report,
	puzzle:       int, // catalog index
	path:         string, // moves from the start to the move being played
	exploring:    bool, // off the recommended line
	pointer:      shared.Vec2, // the bot's cursor, screen pixels
	pointer_down: bool,
	stop:         Watch_Stop, // set by the watcher
}

Watch_Stop :: enum {
	None,
	Next_Puzzle,
	Quit,
}

// `frame` is called once per simulated frame (1/60 s) of the state the bot is
// acting on, after the bot changed it; it may block (pause) and set status.stop.
Watcher :: struct {
	data:   rawptr,
	frame:  proc(data: rawptr, screen: Bot_Screen, status: ^Watch_Status),
	status: Watch_Status,
}

// Input helpers (bot_click, bot_tick, ...) are called from everywhere without a
// Run, so the watcher is per thread; nil when headless (the CI test).
@(private, thread_local)
g_watcher: ^Watcher
// > 0 while the bot probes copies a player would never see (tab checks, the
// scan for the recommended move's tile).
@(private, thread_local)
g_quiet: int
@(private, thread_local)
g_last_shown: Bot_Screen

// Frames the cursor takes to glide to a button, and holds it pressed.
BOT_GLIDE_FRAMES :: 14
BOT_PRESS_FRAMES :: 5

@(private)
bot_watching :: proc() -> bool {
	return g_watcher != nil && g_quiet == 0 && g_watcher.status.stop == .None
}

@(private)
bot_show_screen :: proc(screen: Bot_Screen) {
	if !bot_watching() { return }
	g_last_shown = screen
	g_watcher.frame(g_watcher.data, screen, &g_watcher.status)
}

@(private)
bot_stopped :: proc() -> bool {
	return g_watcher != nil && g_watcher.status.stop != .None
}

@(private)
bot_status :: proc(path: string, exploring: bool) {
	if g_watcher == nil { return }
	g_watcher.status.path = path
	g_watcher.status.exploring = exploring
}

// ---- Capture renderer ---------------------------------------------------------

Glyph :: struct {
	text:  string,
	pos:   shared.Vec2, // design units
	size:  i32,
	alpha: u8,
}

Frame :: struct {
	glyphs: [1024]Glyph,
	count:  int,
	bytes:  [65536]u8, // owned copies: the screen formats labels into stack buffers
	used:   int,
	scale:  f32,
}

@(private = "file")
bot_capture_text :: proc(
	text: string,
	pos: shared.Vec2,
	size: i32,
	color: shared.Color,
	_: shared.Font_Id,
) {
	frame := (^Frame)(context.user_ptr)
	if frame == nil || frame.count >= len(frame.glyphs) { return }
	if frame.used + len(text) > len(frame.bytes) { return }
	start := frame.used
	copy(frame.bytes[start:], text)
	frame.used += len(text)
	frame.glyphs[frame.count] = {
		text  = string(frame.bytes[start:frame.used]),
		pos   = pos / frame.scale,
		size  = size,
		alpha = color[3],
	}
	frame.count += 1
}

@(private = "file")
bot_measure_text :: proc(text: string, font_size: i32, _: shared.Font_Id) -> f32 {
	return f32(len(text)) * f32(font_size) * 0.5
}

bot_context :: proc() -> features.Context {
	return {
		viewport = shared.viewport_of(1440, 900),
		renderer = {
			measure_text = bot_measure_text,
			draw_text = bot_capture_text,
			fill_rect = proc(_: shared.Rect, _: shared.Color) {  },
			outline_rect = proc(_: shared.Rect, _: f32, _: shared.Color) {  },
			draw_texture = proc(_: shared.Texture_Id, _: shared.Rect, _: shared.Color) {  },
			begin_clip = proc(_: shared.Rect) {  },
			end_clip = proc() {  },
		},
	}
}

// ---- Helpers --------------------------------------------------------------------

@(private)
bot_text :: proc(eq: algebra.Equation) -> string {
	buf: [algebra.LABEL_CAP * 2]u8
	return strings.clone(algebra.format_equation(eq, buf[:]), context.temp_allocator)
}

@(private)
bot_join :: proc(path, step: string) -> string {
	// Always a copy: `step` often points into a short-lived Label.
	if path == "" { return strings.clone(step, context.temp_allocator) }
	return fmt.tprintf("%s → %s", path, step)
}

@(private)
Run :: struct {
	report: ^Report,
	ctx:    features.Context,
	puzzle: features.Puzzle,
	form:   features.Goal_Form,
	target: string, // the goal: inferred ("x = 21") or, for LOGIC, as authored
	goal:   logic.Formula, // LOGIC: the authored goal, parsed
	seen:   map[string]bool, // "formula|move" pairs already checked
	frames: ^[4]Frame, // scratch frames, heap-allocated (they are large)
}

@(private)
bot_fail :: proc(run: ^Run, path: string, check: Check, format: string, args: ..any) {
	append(
		&run.report.violations,
		Violation {
			puzzle = run.puzzle.title,
			path = path,
			check = check,
			detail = fmt.tprintf(format, ..args),
		},
	)
	// Headed: show the state the violation was found on (the watcher may pause).
	if g_watcher != nil && g_watcher.status.stop == .None && g_last_shown != nil {
		g_watcher.frame(g_watcher.data, g_last_shown, &g_watcher.status)
	}
}

// ---- Continuity: the formula never jumps at an animation's edges ------------------

// Glyphs drawn inside the formula box (below the banner line), solid enough to see.
@(private)
bot_formula_glyphs :: proc(origin_x: f32, frame: ^Frame) -> (out: [dynamic]Glyph) {
	out.allocator = context.temp_allocator
	box := features.gp_rect_formula_box(origin_x)
	BANNER_BAND :: f32(26) // the move banner sits at the top of the box
	for g in frame.glyphs[:frame.count] {
		if g.alpha < 128 { continue }
		if g.pos.x < box.x || g.pos.x > box.x + box.w { continue }
		if g.pos.y < box.y + BANNER_BAND || g.pos.y > box.y + box.h { continue }
		// The same glyph drawn twice in one place (a moving tile over its own
		// source slot) looks like one glyph: count it once.
		duplicate := false
		for h in out {
			if h.text == g.text &&
			   abs(h.pos.x - g.pos.x) <= BOT_POSITION_TOLERANCE &&
			   abs(h.pos.y - g.pos.y) <= BOT_POSITION_TOLERANCE {
				duplicate = true
				break
			}
		}
		if !duplicate { append(&out, g) }
	}
	return
}

// Glyphs of `a` with no counterpart (same text and size, within tolerance) in
// `b`, and vice versa, as "text@x,y" lists; "" when the formulas look the same.
@(private)
bot_glyph_diff :: proc(a, b: []Glyph) -> string {
	used := make([]bool, len(b), context.temp_allocator)
	missing: [dynamic]string
	missing.allocator = context.temp_allocator
	for g in a {
		found := false
		for h, j in b {
			if used[j] || h.text != g.text || abs(h.size - g.size) > 1 { continue }
			if abs(h.pos.x - g.pos.x) > BOT_POSITION_TOLERANCE ||
			   abs(h.pos.y - g.pos.y) > BOT_POSITION_TOLERANCE { continue }
			used[j], found = true, true
			break
		}
		if !found { append(&missing, fmt.tprintf("−%s@%.0f,%.0f", g.text, g.pos.x, g.pos.y)) }
	}
	for h, j in b {
		if !used[j] { append(&missing, fmt.tprintf("+%s@%.0f,%.0f", h.text, h.pos.x, h.pos.y)) }
	}
	if len(missing) == 0 { return "" }
	return strings.join(missing[:min(len(missing), 8)], " ", context.temp_allocator)
}

@(private)
bot_expect_continuous :: proc(
	run: ^Run,
	path: string,
	check: Check,
	what: string,
	origin_x: f32,
	animated, still: ^Frame,
) {
	diff := bot_glyph_diff(
		bot_formula_glyphs(origin_x, animated)[:],
		bot_formula_glyphs(origin_x, still)[:],
	)
	if diff != "" { bot_fail(run, path, check, "%s: %s", what, diff) }
}

// ---- Engine oracles: what each screen checks its own way ------------------------

// What the engine makes of move `index` on the current formula, printed.
@(private = "file")
bot_engine_result :: proc(screen: Bot_Screen, index: int) -> (text: string, ok: bool) {
	switch s in screen {
	case ^features.Gameplay_State:
		w := &s.workspace
		after, applied := algebra.apply_move(features.workspace_current(w), w.moves.items[index])
		return bot_text(after), applied
	case ^features.Logic_Gameplay_State:
		w := &s.workspace
		r := logic.apply_move(features.logic_workspace_current(w), w.moves.items[index])
		return logic_text(r.formula), r.error == .None
	}
	return
}

// After Apply: history names the move, the move keeps the puzzle's answer,
// the formula prints and parses back and fits the tiles.
@(private = "file")
bot_check_result :: proc(run: ^Run, screen: Bot_Screen, path, name, after_text: string) {
	switch s in screen {
	case ^features.Gameplay_State: algebra_check_result(run, s, path, name, after_text)
	case ^features.Logic_Gameplay_State: logic_check_result(run, s, path, name, after_text)
	}
}

// What the forward animation of a move must show besides its edges.
@(private = "file")
bot_check_animation :: proc(run: ^Run, screen: Bot_Screen, path, name, after_text: string) {
	switch s in screen {
	case ^features.Gameplay_State: algebra_check_animation(run, s, path, after_text)
	case ^features.Logic_Gameplay_State: logic_check_animation(run, s, path, name)
	}
}

// Whether the move just applied plays its own animation (not a placeholder).
@(private = "file")
bot_move_animated :: proc(screen: Bot_Screen) -> bool {
	switch s in screen {
	case ^features.Gameplay_State: return algebra_move_animated(s)
	case ^features.Logic_Gameplay_State: return logic_move_animated(s)
	}
	return false
}

// Counts move `index` in the report; returns its kind or law for messages.
@(private = "file")
bot_count_move :: proc(run: ^Run, screen: Bot_Screen, index: int) -> string {
	switch s in screen {
	case ^features.Gameplay_State:
		kind := s.workspace.moves.items[index].kind
		run.report.kinds[kind] += 1
		return fmt.tprint(kind)
	case ^features.Logic_Gameplay_State:
		rule := s.workspace.moves.items[index].rule
		run.report.rules[rule] += 1
		return fmt.tprint(rule)
	}
	return ""
}

// The checks on a state itself: no dead end, and the screen's own controls
// (the Transformation screen's tabs, LOGIC's tile selection).
@(private = "file")
bot_check_state :: proc(run: ^Run, screen: Bot_Screen, path: string) {
	run.report.states += 1
	switch s in screen {
	case ^features.Gameplay_State: algebra_check_state(run, s, path)
	case ^features.Logic_Gameplay_State: logic_check_state(run, s, path)
	}
}

// ---- Per-move checks --------------------------------------------------------------

// `screen` has a scope and a selected move card; applies it through the Apply
// button and checks every oracle. On return `screen` holds the settled result.
@(private)
bot_check_move :: proc(run: ^Run, screen: Bot_Screen, parent: string) -> bool {
	_, selected := bot_moves(screen)
	name := bot_move_name(screen, selected)
	before_text := bot_current_text(screen)
	path := bot_join(parent, name)
	if g_watcher != nil { g_watcher.status.path = path }
	want_text, want_ok := bot_engine_result(screen, selected)
	step := bot_step(screen)
	run.report.transitions += 1
	label := bot_count_move(run, screen, selected)

	still_before := &run.frames[0]
	bot_draw(screen, run.ctx, still_before)
	_ = bot_click(screen, bot_frame(screen).apply_node)

	// Apply commits exactly the selected move.
	if bot_step(screen) != step + 1 {
		bot_fail(run, path, .Apply, "Apply on %q did not add a step", before_text)
		return false
	}
	after_text := bot_current_text(screen)
	if !want_ok || after_text != want_text {
		bot_fail(run, path, .Apply, "result %q, the engine says %q", after_text, want_text)
	}
	bot_check_result(run, screen, path, name, after_text)

	// Every move animates, and its edges match the formulas on either side.
	origin_x := bot_frame(screen).origin_x
	animated := bot_move_animated(screen)
	if !animated {
		bot_fail(run, path, .Animated, "%s on %q plays no animation", label, before_text)
	} else {
		bot_check_animation(run, screen, path, name, after_text)
		first := &run.frames[1]
		bot_draw(screen, run.ctx, first)
		bot_expect_continuous(
			run,
			path,
			.Start_Continuity,
			"first frame vs before",
			origin_x,
			first,
			still_before,
		)
		for fraction in ([?]f32{0.25, 0.5, 0.75}) {
			for {
				elapsed, duration := bot_animation_clock(screen)
				if duration <= 0 || elapsed >= duration * fraction { break }
				bot_tick(screen, BOT_FRAME)
			}
			bot_draw(screen, run.ctx, &run.frames[2]) // must not crash mid-animation
		}
		for {
			elapsed, duration := bot_animation_clock(screen)
			if duration <= 0 || elapsed + BOT_FRAME >= duration { break }
			bot_tick(screen, BOT_FRAME)
		}
		if bot_animating(screen) { bot_draw(screen, run.ctx, &run.frames[2]) }
	}
	if !bot_settle(screen) {
		bot_fail(run, path, .Settles, "the %s animation never ends", label)
		return false
	}
	still_after := &run.frames[3]
	bot_draw(screen, run.ctx, still_after)
	if animated {
		// frames[2] still holds the last animated frame drawn above.
		bot_expect_continuous(
			run,
			path,
			.End_Continuity,
			"last frame vs after",
			origin_x,
			&run.frames[2],
			still_after,
		)
	}

	// Undo restores the formula and rewinds this move under its name. A rewind
	// replays the move's frames backwards, so its edges are the forward edges
	// checked above; that it plays, names the move and ends is checked here.
	undo := bot_clone(screen)
	defer bot_release(undo)
	bot_key(undo, .Undo)
	rewinding, caption := bot_animation_view(undo)
	switch {
	case bot_current_text(undo) != before_text:
		bot_fail(
				run,
				path,
				.Undo,
				"undo gives %q, expected %q",
				bot_current_text(undo),
				before_text,
			)
	case !rewinding: bot_fail(run, path, .Undo, "undo of %s plays no rewind", label)
	case caption != name: bot_fail(run, path, .Undo, "the rewind banner reads %q", caption)
	case !bot_settle(undo): bot_fail(run, path, .Undo, "the rewind of %s never ends", label)
	}
	return true
}

// Every move a player can reach from any tile, applied on a copy and checked;
// recurses `depth - 1` more moves from each result.
@(private = "file")
bot_explore :: proc(run: ^Run, screen: Bot_Screen, path: string, depth: int) {
	if depth <= 0 || bot_solved(screen) { return }
	for tile in 0 ..< bot_tile_count(screen) {
		if bot_stopped() { return }
		// Which cards this tile lists, found on a copy nobody sees.
		scoped := bot_clone(screen)
		defer bot_release(scoped)
		g_quiet += 1
		_ = bot_click(scoped, bot_tile_node(scoped, tile))
		g_quiet -= 1
		if !bot_has_scope(scoped) { continue }
		for card in 0 ..< bot_frame(scoped).move_node_count {
			if bot_stopped() { return }
			key := bot_move_key(scoped, card)
			if key in run.seen { continue }
			run.seen[key] = true

			// Played from the parent state, as a player would: tile, card, Apply.
			bot_status(path, true)
			chosen := bot_clone(screen)
			defer bot_release(chosen)
			_ = bot_click(chosen, bot_tile_node(chosen, tile))
			if !bot_reveal_card(chosen, card) {
				bot_fail(
					run,
					path,
					.Apply,
					"move card %d of tile %d cannot be scrolled into view",
					card,
					tile,
				)
				continue
			}
			_ = bot_click(chosen, bot_frame(chosen).move_nodes[card])
			if _, selected := bot_moves(chosen); selected != card {
				bot_fail(run, path, .Apply, "clicking move card %d selected %d", card, selected)
				continue
			}
			name := bot_move_name(chosen, card)
			if bot_check_move(run, chosen, path) {
				bot_check_state(run, chosen, bot_join(path, name))
				bot_explore(run, chosen, bot_join(path, name), depth - 1)
			}
		}
	}
}

// ---- Playing a line ------------------------------------------------------------

// Whether clicking tile `tile` lists the move keyed `key`; with tile < 0,
// whether some tile does. Probed on copies nobody sees.
@(private)
bot_tile_lists :: proc(screen: Bot_Screen, tile: int, key: string) -> (found_tile, card: int) {
	g_quiet += 1
	defer g_quiet -= 1
	first, last := tile, tile
	if tile < 0 { first, last = 0, bot_tile_count(screen) - 1 }
	for t in first ..= last {
		scoped := bot_clone(screen)
		defer bot_release(scoped)
		_ = bot_click(scoped, bot_tile_node(scoped, t))
		if !bot_has_scope(scoped) { continue }
		count, _ := bot_moves(scoped)
		for c in 0 ..< count {
			if bot_move_key(scoped, c) == key { return t, c }
		}
	}
	return -1, -1
}

// The selected move, already on `played`: checked like any other move unless
// exploring already did, else just applied and settled.
@(private)
bot_commit :: proc(run: ^Run, played: Bot_Screen, path, key, what: string) -> bool {
	if key not_in run.seen {
		run.seen[key] = true
		return bot_check_move(run, played, path)
	}
	step := bot_step(played)
	_ = bot_click(played, bot_frame(played).apply_node)
	if bot_step(played) != step + 1 {
		bot_fail(run, path, .Apply, "Apply did not commit %s", what)
		return false
	}
	return bot_settle(played)
}

// Plays the hinted move the way a player would: HINT, then Apply. Checks that
// a player can reach it by hand (on the tile the hint names, or on some tile),
// that HINT puts the cursor on it without applying anything, and that its
// card is in view. Returns the move's name.
@(private = "file")
bot_play_hint :: proc(run: ^Run, screen: Bot_Screen, path: string) -> (name: string, ok: bool) {
	text := bot_current_text(screen)
	key, hinted, tile, has := bot_hint(screen)
	name = hinted
	if !has {
		bot_fail(run, path, .Solvable, "no hint from %q", text)
		return
	}
	if tile >= bot_tile_count(screen) {
		bot_fail(run, path, .Hint, "the hinted %q names tile %d, not on screen", name, tile)
		return
	}
	if found, _ := bot_tile_lists(screen, tile, key); found < 0 {
		if tile >= 0 {
			bot_fail(
				run,
				path,
				.Hint,
				"tile %d of %q does not list the hinted %q",
				tile,
				text,
				name,
			)
			return
		}
		bot_fail(
			run,
			path,
			.Recommended_Reachable,
			"no tile of %q lists the hinted %q",
			text,
			name,
		)
	}

	// HINT selects that move, applying nothing, and shows its card.
	bot_status(bot_join(path, name), false)
	played := bot_clone(screen)
	defer bot_release(played)
	step := bot_step(played)
	_ = bot_click(played, bot_frame(played).hint_node)
	count, selected := bot_moves(played)
	if selected < 0 || selected >= count || bot_move_key(played, selected) != key {
		bot_fail(run, path, .Hint, "HINT did not select the hinted %q", name)
		return
	}
	if bot_step(played) != step {
		bot_fail(run, path, .Hint, "HINT applied a move")
		return
	}
	if !bot_hint_on_tile(played, tile) {
		bot_fail(run, path, .Hint, "HINT did not select tile %d for %q", tile, name)
		return
	}
	f := bot_frame(played)
	card := f.tree.nodes[f.move_nodes[selected]].rect
	if !shared.contains_point(
		features.gp_moves_view_rect(f.origin_x),
		{card.x + card.w / 2, card.y + card.h / 2},
	) {
		bot_fail(run, path, .Hint, "HINT picked the %q card but left it out of view", name)
		return
	}

	if !bot_commit(run, played, path, key, fmt.tprintf("the hinted %q", name)) { return }
	run.report.hints += 1
	bot_adopt(screen, played)
	return name, true
}

// Whether HINT also selected the tile its hint names (the Transformation
// screen's hints name one); true when it names none.
@(private = "file")
bot_hint_on_tile :: proc(screen: Bot_Screen, tile: int) -> bool {
	if s, is_algebra := screen.(^features.Gameplay_State); is_algebra {
		return tile >= 0 && algebra_selects_tile(s, tile)
	}
	return true
}

Bot_Line :: enum {
	Recommended, // the Transformation screen's recommended moves, picked by hand
	Hints, // HINT then Apply
}

// Plays `screen` along `line` from `path` until solved, stopped or stuck.
// With `explore`, checks every state on the way and explores `depth` moves
// off the line. Returns the path played.
@(private = "file")
bot_play_line :: proc(
	run: ^Run,
	screen: Bot_Screen,
	path: string,
	line: Bot_Line,
	explore: bool,
	depth: int,
) -> string {
	path := path
	bot_status(path, false)
	bot_show_screen(screen)
	for _ in 0 ..< features.MAX_HISTORY - 1 {
		if bot_solved(screen) || bot_stopped() { break }
		if explore {
			bot_check_state(run, screen, path)
			bot_explore(run, screen, path, depth)
			if bot_stopped() { break }
		}
		name: string
		ok: bool
		switch line {
		case .Hints: name, ok = bot_play_hint(run, screen, path)
		case .Recommended:
			name, ok = algebra_play_recommended(run, screen.(^features.Gameplay_State), path)
		}
		if !ok { break }
		path = bot_join(path, name)
	}
	return path
}

// After a line: the puzzle is solved, lists no move, and Apply and HINT
// change nothing. False when it is not solved or the watcher stopped (then
// there is no verdict).
@(private = "file")
bot_check_finish :: proc(run: ^Run, screen: Bot_Screen, path: string) -> bool {
	if bot_stopped() { return false }
	if !bot_solved(screen) {
		bot_fail(
			run,
			path,
			.Solvable,
			"stuck at %q, goal %q",
			bot_current_text(screen),
			run.target,
		)
		return false
	}
	step := bot_step(screen)
	count, _ := bot_moves(screen)
	if count != 0 || bot_frame(screen).move_node_count != 0 {
		bot_fail(run, path, .Solved_State, "a solved puzzle lists %d moves", count)
	}
	_ = bot_click(screen, bot_frame(screen).apply_node)
	_ = bot_click(screen, bot_frame(screen).hint_node)
	if bot_step(screen) != step {
		bot_fail(run, path, .Solved_State, "Apply or HINT changed a solved puzzle")
	}
	if s, is_algebra := screen.(^features.Gameplay_State); is_algebra {
		w := &s.workspace
		if w.selection != nil || w.selected_op != -1 {
			bot_fail(run, path, .Solved_State, "HINT selected something on a solved puzzle")
		}
	}
	return true
}

// Headed: linger on the solved puzzle for a second.
@(private = "file")
bot_linger :: proc(screen: Bot_Screen) {
	if g_watcher == nil { return }
	for _ in 0 ..< BOT_LINGER_FRAMES { bot_tick(screen, BOT_FRAME) }
}

// Opens `puzzle` on its screen for `run`, on the heap (bot_release it). Nil,
// reported, when it doesn't open.
@(private = "file")
bot_open :: proc(run: ^Run, puzzle: features.Puzzle) -> Bot_Screen {
	screen: Bot_Screen
	if features.goal_is_authored(puzzle.category) {
		s := new(features.Logic_Gameplay_State)
		s^ = features.init_logic_gameplay(&run.ctx, puzzle, features.run_info_for({}))
		screen = s
		if s.workspace.entry_count > 0 { return screen }
	} else {
		s := new(features.Gameplay_State)
		s^ = features.init_gameplay(&run.ctx, puzzle, features.run_info_for({}))
		screen = s
		if s.workspace.entry_count > 0 { return screen }
	}
	bot_fail(run, "", .Start, "%q does not open", puzzle.start)
	bot_release(screen)
	return nil
}

@(private = "file")
bot_new_run :: proc(
	report: ^Report,
	puzzle: features.Puzzle,
	ctx: Maybe(features.Context),
) -> Run {
	run := Run {
		report = report,
		ctx    = ctx.? or_else bot_context(),
		puzzle = puzzle,
		form   = features.CATEGORIES[puzzle.category].goal_form,
		target = puzzle.goal,
		frames = new([4]Frame),
	}
	run.seen.allocator = context.temp_allocator
	return run
}

// ---- Entry points -----------------------------------------------------------------

// Plays puzzle `index` to the end, checking every oracle along the way. Headed
// mode passes its own `ctx` (real fonts and text measuring) and its own depth.
play_puzzle :: proc(
	report: ^Report,
	index: int,
	depth := BOT_EXPLORE_DEPTH,
	ctx: Maybe(features.Context) = nil,
) {
	play_algebra(report, features.PUZZLES[index], depth, ctx)
}

// Plays `puzzle`, which need not be in the catalog (tests pass edited copies):
// along the recommended moves, exploring `depth` moves off the line at every
// state, then again from the start by HINT and Apply alone, which must solve
// it in exactly its par; the recommended line may not beat par.
play_algebra :: proc(
	report: ^Report,
	puzzle: features.Puzzle,
	depth := BOT_EXPLORE_DEPTH,
	ctx: Maybe(features.Context) = nil,
) {
	run := bot_new_run(report, puzzle, ctx)
	defer free(run.frames)
	screen := bot_open(&run, puzzle)
	if screen == nil { return }
	defer bot_release(screen)
	run.target = bot_text(screen.(^features.Gameplay_State).workspace.target)

	path := bot_play_line(&run, screen, "", .Recommended, true, depth)
	if !bot_check_finish(&run, screen, path) { return }
	recommended_steps := bot_step(screen)
	bot_linger(screen)

	hinted := bot_open(&run, puzzle)
	if hinted == nil { return }
	defer bot_release(hinted)
	path = bot_play_line(&run, hinted, "HINT", .Hints, false, 0)
	if !bot_check_finish(&run, hinted, path) { return }
	if step := bot_step(hinted); step != puzzle.par {
		bot_fail(&run, path, .Par, "the hints took %d moves, par is %d", step, puzzle.par)
	}
	if recommended_steps < puzzle.par {
		bot_fail(
			&run,
			path,
			.Par,
			"the recommended line took %d moves, fewer than par %d",
			recommended_steps,
			puzzle.par,
		)
	}
}

// Plays LOGIC puzzle `index` to the end along the hints, checking every
// oracle on the way and exploring `depth` moves off the line at each state.
play_logic_puzzle :: proc(
	report: ^Report,
	index: int,
	depth := BOT_LOGIC_EXPLORE_DEPTH,
	ctx: Maybe(features.Context) = nil,
) {
	play_logic(report, features.PUZZLES[index], depth, ctx)
}

// Plays LOGIC `puzzle`, which need not be in the catalog: along the hints,
// which must solve it in exactly its par.
play_logic :: proc(
	report: ^Report,
	puzzle: features.Puzzle,
	depth := BOT_LOGIC_EXPLORE_DEPTH,
	ctx: Maybe(features.Context) = nil,
) {
	run := bot_new_run(report, puzzle, ctx)
	defer free(run.frames)
	goal, goal_err := logic.parse_formula(puzzle.goal)
	if goal_err != .None {
		bot_fail(&run, "", .Start, "goal %q does not parse: %v", puzzle.goal, goal_err)
		return
	}
	run.goal = goal
	screen := bot_open(&run, puzzle)
	if screen == nil { return }
	defer bot_release(screen)

	path := bot_play_line(&run, screen, "", .Hints, true, depth)
	if !bot_check_finish(&run, screen, path) { return }
	if step := bot_step(screen); step != puzzle.par {
		bot_fail(&run, path, .Par, "the hints took %d moves, par is %d", step, puzzle.par)
	}
	bot_linger(screen)
}

// Plays catalog puzzle `index` on the screen it opens: the Transformation
// screen, or the LOGIC screen for a puzzle with an authored goal.
play_any_puzzle :: proc(
	report: ^Report,
	index: int,
	depth := BOT_EXPLORE_DEPTH,
	ctx: Maybe(features.Context) = nil,
) {
	if features.goal_is_authored(features.PUZZLES[index].category) {
		play_logic_puzzle(report, index, min(depth, BOT_LOGIC_EXPLORE_DEPTH), ctx)
	} else {
		play_puzzle(report, index, depth, ctx)
	}
}

// Plays every puzzle in the catalog.
play_catalog :: proc() -> (report: Report) {
	report.violations.allocator = context.temp_allocator
	for i in 0 ..< len(features.PUZZLES) { play_any_puzzle(&report, i) }
	return
}

// Plays catalog puzzles from `first` (all the rest, or only `first`), showing
// `watcher` every frame. Stops early when the watcher quits.
play_catalog_watched :: proc(
	watcher: ^Watcher,
	ctx: features.Context,
	depth: int,
	first := 0,
	only_first := false,
) -> (
	report: Report,
) {
	report.violations.allocator = context.temp_allocator
	g_watcher = watcher
	defer g_watcher = nil
	watcher.status.report = &report
	defer watcher.status.report = nil // `report` is returned by copy: don't leave the watcher pointing at this frame
	last := only_first ? first : len(features.PUZZLES) - 1
	for i in first ..= last {
		if watcher.status.stop == .Quit { break }
		watcher.status.stop = .None
		watcher.status.puzzle = i
		play_any_puzzle(&report, i, depth, ctx)
	}
	return
}

// One line per violation, grouped as the test prints them.
format_violation :: proc(v: Violation) -> string {
	return fmt.tprintf(
		"[%v] %s: %s\n    path: %s",
		v.check,
		v.puzzle,
		v.detail,
		v.path == "" ? "(start)" : v.path,
	)
}
