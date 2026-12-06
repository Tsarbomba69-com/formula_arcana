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
import "../core"
import "../features"
import "../logic"
import "../shared"
import "core:fmt"
import "core:strings"

// Moves explored off the main path at every state on it: 1 = each reachable
// move; 2 = also every move after each of those.
BOT_EXPLORE_DEPTH :: 2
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

@(private = "file")
bot_show :: proc(s: ^features.Gameplay_State) {
	bot_show_screen(s)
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

@(private = "file")
bot_draw :: proc(s: ^features.Gameplay_State, ctx: features.Context, frame: ^Frame) {
	frame.count = 0
	frame.used = 0
	frame.scale = max(ctx.viewport.scale, 0.001)
	previous := context.user_ptr
	context.user_ptr = rawptr(frame)
	defer context.user_ptr = previous
	features.draw_gameplay(s, ctx)
}

// ---- Input (what a player does) -------------------------------------------------

@(private = "file")
bot_center :: proc(s: ^features.Gameplay_State, node: int) -> shared.Vec2 {
	r := s.tree.nodes[node].rect
	return {(r.x + r.w / 2) * s.viewport.scale, (r.y + r.h / 2) * s.viewport.scale}
}

@(private = "file")
bot_click :: proc(s: ^features.Gameplay_State, node: int) -> core.Navigation {
	p := bot_center(s, node)
	if bot_watching() {
		// Headed: the cursor glides over (hovering what it passes), presses, releases.
		status := &g_watcher.status
		from := status.pointer
		for i in 1 ..= BOT_GLIDE_FRAMES {
			t := f32(i) / BOT_GLIDE_FRAMES
			status.pointer = from + (p - from) * (t * t * (3 - 2 * t))
			_ = features.update_gameplay(s, {shared.Mouse_Input{position = status.pointer}})
			bot_show(s)
		}
		status.pointer_down = true
		_ = features.update_gameplay(
			s,
			{shared.Mouse_Input{position = p, pressed = true, down = true}},
		)
		for _ in 0 ..< BOT_PRESS_FRAMES {
			_ = features.update_gameplay(s, {shared.Mouse_Input{position = p, down = true}})
			bot_show(s)
		}
		status.pointer_down = false
		navigation := features.update_gameplay(
			s,
			{shared.Mouse_Input{position = p, released = true}},
		)
		bot_show(s)
		return navigation
	}
	_ = features.update_gameplay(s, {shared.Mouse_Input{position = p, pressed = true}})
	return features.update_gameplay(s, {shared.Mouse_Input{position = p, released = true}})
}

@(private = "file")
bot_key :: proc(s: ^features.Gameplay_State, key: shared.Nav_Key) {
	_ = features.update_gameplay(s, {shared.Key_Input{key}})
	bot_show(s)
}

@(private = "file")
bot_tick :: proc(s: ^features.Gameplay_State, dt: f32) {
	_ = features.update_gameplay(s, {shared.Tick_Input{dt = dt}})
	bot_show(s)
}

// Scrolls the moves panel until move card `index` is visible, as a player would.
@(private = "file")
bot_reveal_card :: proc(s: ^features.Gameplay_State, index: int) -> bool {
	view := features.gp_moves_view_rect(s.origin_x)
	for _ in 0 ..< 32 {
		r := s.tree.nodes[s.move_nodes[index]].rect
		center := shared.Vec2{r.x + r.w / 2, r.y + r.h / 2}
		if shared.contains_point(view, center) { return true }
		wheel: f32 = center.y > view.y + view.h ? -1 : 1
		over := shared.Vec2{view.x + view.w / 2, view.y + view.h / 2} * s.viewport.scale
		_ = features.update_gameplay(s, {shared.Mouse_Input{position = over, wheel = wheel}})
		if bot_watching() { g_watcher.status.pointer = over }
		for _ in 0 ..< 4 { bot_show(s) }
	}
	return false
}

// Plays the current animation to its end; false if it never ends.
@(private = "file")
bot_settle :: proc(s: ^features.Gameplay_State) -> bool {
	for _ in 0 ..< 60 * 30 {
		if s.formula_animation.duration <= 0 { return true }
		bot_tick(s, BOT_FRAME)
	}
	return false
}

// ---- Helpers --------------------------------------------------------------------

@(private = "file")
bot_text :: proc(eq: algebra.Equation) -> string {
	buf: [algebra.LABEL_CAP * 2]u8
	return strings.clone(algebra.format_equation(eq, buf[:]), context.temp_allocator)
}

@(private = "file")
bot_current_text :: proc(s: ^features.Gameplay_State) -> string {
	return bot_text(features.workspace_current(&s.workspace))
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

// ---- Per-state checks ---------------------------------------------------------------

@(private = "file")
bot_check_state :: proc(run: ^Run, s: ^features.Gameplay_State, path: string) {
	run.report.states += 1
	w := &s.workspace
	current := features.workspace_current(w)
	if !features.workspace_solved(w) {
		all := algebra.valid_moves(current)
		if all.count == 0 {
			bot_fail(
				run,
				path,
				.Dead_End,
				"%q offers no move but is not solved",
				bot_text(current),
			)
		}
	}

	// Each tab lists exactly its category's moves; clicking it again clears the filter.
	g_quiet += 1
	defer g_quiet -= 1
	for category in features.Category {
		probe := new_clone(s^, context.temp_allocator)
		_ = bot_click(probe, probe.tab_nodes[category])
		filter, filtered := probe.workspace.filter.?
		if !filtered || filter != category {
			bot_fail(run, path, .Filter, "%v tab did not set the filter", category)
			continue
		}
		for m in probe.workspace.moves.items[:probe.workspace.moves.count] {
			if features.move_category(m.kind) != category {
				bot_fail(run, path, .Filter, "%v tab lists %v", category, m.kind)
			}
		}
		want := features.workspace_category_move_count(&probe.workspace, category)
		if probe.workspace.moves.count != want || probe.move_node_count != want {
			bot_fail(
				run,
				path,
				.Filter,
				"%v tab lists %d moves (%d cards), expected %d",
				category,
				probe.workspace.moves.count,
				probe.move_node_count,
				want,
			)
		}
		_ = bot_click(probe, probe.tab_nodes[category])
		if probe.workspace.filter != nil {
			bot_fail(run, path, .Filter, "clicking the active %v tab kept the filter", category)
		}
	}
}

// ---- Per-move checks --------------------------------------------------------------

// `s` has a scope and a selected move card; applies it through the Apply button
// and checks every oracle. On return `s` holds the settled result.
@(private = "file")
bot_check_move :: proc(run: ^Run, s: ^features.Gameplay_State, parent: string) -> bool {
	w := &s.workspace
	move := w.moves.items[w.selected_move]
	before := features.workspace_current(w)
	before_text := bot_text(before)
	action := algebra.describe_move(before, move).action
	path := bot_join(parent, algebra.label_str(&action))
	if g_watcher != nil { g_watcher.status.path = path }
	want, want_ok := algebra.apply_move(before, move)
	step := features.workspace_step(w)
	run.report.transitions += 1
	run.report.kinds[move.kind] += 1

	still_before := &run.frames[0]
	bot_draw(s, run.ctx, still_before)

	_ = bot_click(s, s.apply_node)

	// Apply commits exactly the selected move.
	if features.workspace_step(w) != step + 1 {
		bot_fail(run, path, .Apply, "Apply on %q did not add a step", before_text)
		return false
	}
	after := features.workspace_current(w)
	after_text := bot_text(after)
	if !want_ok || after_text != bot_text(want) {
		bot_fail(run, path, .Apply, "result %q, the engine says %q", after_text, bot_text(want))
	}
	entry := &w.entries[w.entry_count - 1]
	if algebra.label_str(&entry.title) != algebra.label_str(&action) {
		bot_fail(run, path, .Apply, "history reads %q", algebra.label_str(&entry.title))
	}

	// The move keeps the puzzle's solution.
	if target, ok := algebra.infer_target(after); !ok || bot_text(target) != run.target {
		bot_fail(run, path, .Equivalence, "%q no longer solves to %q", after_text, run.target)
	}

	// Printing then parsing gives the same formula; it fits the tiles.
	if reparsed, err := features.parse_start(after_text, run.form); err != .None {
		bot_fail(run, path, .Round_Trip, "%q does not parse back: %v", after_text, err)
	} else if bot_text(reparsed) != after_text {
		bot_fail(run, path, .Round_Trip, "%q reparses as %q", after_text, bot_text(reparsed))
	}
	if tokens := algebra.tokenize(after); tokens.count >= algebra.MAX_TOKENS {
		bot_fail(run, path, .Capacity, "%q needs %d+ tiles", after_text, tokens.count)
	}

	// Every move animates, and its edges match the formulas on either side.
	a := &s.formula_animation
	_, no_animation := a.payload.(features.Gameplay_No_Animation)
	animated := a.payload != nil && !no_animation && a.duration > 0
	if !animated {
		bot_fail(run, path, .Animated, "%v on %q plays no animation", move.kind, before_text)
	} else {
		if balance, is_balance := a.payload.(features.Gameplay_Balance_Animation);
		   is_balance && balance.merge_lo >= 0 {
			// The merged term absorbs the chip, so it must change as a whole ("2x" →
			// "1/2x" keeps its x tile, but not every tile).
			unchanged := true
			for k in balance.merge_lo ..= balance.merge_hi {
				if balance.alignment.source_to_result[k] < 0 { unchanged = false }
			}
			// A flipped sign changes the term too: "2x" → "−2x" keeps both tiles.
			if first := balance.alignment.source_to_result[balance.merge_lo];
			   unchanged && first > 0 {
				sign := balance.result_tokens.items[first - 1]
				is_sign :=
					algebra.label_str(&sign.text) == "+" || algebra.label_str(&sign.text) == "−"
				if sign.kind == .Operator &&
				   is_sign &&
				   !balance.alignment.result_matched[first - 1] {
					unchanged = false
				}
			}
			if unchanged {
				bot_fail(
					run,
					path,
					.Merge_Target,
					"the chip merges into tiles %d..%d, which are unchanged in %q",
					balance.merge_lo,
					balance.merge_hi,
					after_text,
				)
			}
		}
		first := &run.frames[1]
		bot_draw(s, run.ctx, first)
		bot_expect_continuous(
			run,
			path,
			.Start_Continuity,
			"first frame vs before",
			s.origin_x,
			first,
			still_before,
		)
		for fraction in ([?]f32{0.25, 0.5, 0.75}) {
			for a.duration > 0 && a.elapsed < a.duration * fraction { bot_tick(s, BOT_FRAME) }
			bot_draw(s, run.ctx, &run.frames[2]) // must not crash mid-animation
		}
		for a.duration > 0 && a.elapsed + BOT_FRAME < a.duration { bot_tick(s, BOT_FRAME) }
		last := &run.frames[2]
		if a.duration > 0 { bot_draw(s, run.ctx, last) }
	}
	if !bot_settle(s) {
		bot_fail(run, path, .Settles, "the %v animation never ends", move.kind)
		return false
	}
	still_after := &run.frames[3]
	bot_draw(s, run.ctx, still_after)
	if animated {
		// frames[2] still holds the last animated frame drawn above.
		bot_expect_continuous(
			run,
			path,
			.End_Continuity,
			"last frame vs after",
			s.origin_x,
			&run.frames[2],
			still_after,
		)
	}

	// Undo restores the formula and rewinds this move's own animation.
	undo := new_clone(s^, context.temp_allocator)
	bot_key(undo, .Undo)
	if bot_current_text(undo) != before_text {
		bot_fail(
			run,
			path,
			.Undo,
			"undo gives %q, expected %q",
			bot_current_text(undo),
			before_text,
		)
	} else if undo.formula_animation.duration <= 0 || undo.formula_animation.playback != .Rewind {
		bot_fail(run, path, .Undo, "undo of %v plays no rewind", move.kind)
	} else {
		// A rewind replays this move's frames backwards, so its edges are the
		// forward edges checked above; only that it plays and ends is checked here.
		if !bot_settle(undo) {
			bot_fail(run, path, .Undo, "the rewind of %v never ends", move.kind)
		}
	}
	return true
}

// Every move a player can reach from any tile, applied on a copy and checked;
// recurses `depth - 1` more moves from each result.
@(private = "file")
bot_explore :: proc(run: ^Run, s: ^features.Gameplay_State, path: string, depth: int) {
	if depth <= 0 || features.workspace_solved(&s.workspace) { return }
	source := bot_current_text(s)
	for tile in 0 ..< s.tile_node_count {
		if bot_stopped() { return }
		// Which cards this tile lists, found on a copy nobody sees.
		scoped := new_clone(s^, context.temp_allocator)
		g_quiet += 1
		_ = bot_click(scoped, scoped.tile_nodes[tile])
		g_quiet -= 1
		if !features.workspace_has_scope(&scoped.workspace) { continue }
		for card in 0 ..< scoped.move_node_count {
			if bot_stopped() { return }
			key := fmt.tprintf("%s|%v", source, scoped.workspace.moves.items[card])
			if key in run.seen { continue }
			run.seen[key] = true

			// Played from the parent state, as a player would: tile, card, Apply.
			bot_status(path, true)
			chosen := new_clone(s^, context.temp_allocator)
			_ = bot_click(chosen, chosen.tile_nodes[tile])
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
			_ = bot_click(chosen, chosen.move_nodes[card])
			w := &chosen.workspace
			if w.selected_move != card {
				bot_fail(
					run,
					path,
					.Apply,
					"clicking move card %d selected %d",
					card,
					w.selected_move,
				)
				continue
			}
			action :=
				algebra.describe_move(features.workspace_current(w), w.moves.items[card]).action
			if bot_check_move(run, chosen, path) {
				bot_check_state(run, chosen, bot_join(path, algebra.label_str(&action)))
				bot_explore(run, chosen, bot_join(path, algebra.label_str(&action)), depth - 1)
			}
		}
	}
}

// Applies the recommended move the way a player would: select a tile whose
// cards list it, pick that card, Apply. Returns the move's action.
@(private = "file")
bot_play_recommended :: proc(
	run: ^Run,
	s: ^features.Gameplay_State,
	path: string,
) -> (
	action: string,
	ok: bool,
) {
	current := features.workspace_current(&s.workspace)
	all := algebra.valid_moves(current)
	if all.count == 0 { return }
	recommended := all.items[0]
	label := algebra.describe_move(current, recommended).action
	action = strings.clone(algebra.label_str(&label), context.temp_allocator)

	// Find a tile whose cards list it, on copies nobody sees.
	found_tile, found_card := -1, -1
	g_quiet += 1
	scan: for tile in 0 ..< s.tile_node_count {
		scoped := new_clone(s^, context.temp_allocator)
		_ = bot_click(scoped, scoped.tile_nodes[tile])
		// Apply needs a selected term or operator.
		if !features.workspace_has_scope(&scoped.workspace) { continue }
		for card in 0 ..< scoped.move_node_count {
			if scoped.workspace.moves.items[card] == recommended {
				found_tile, found_card = tile, card
				break scan
			}
		}
	}
	g_quiet -= 1
	if found_tile < 0 {
		bot_fail(
			run,
			path,
			.Recommended_Reachable,
			"no tile of %q lists the recommended %q",
			bot_text(current),
			action,
		)
		return
	}

	// Then play it: tile, card, Apply.
	bot_status(bot_join(path, action), false)
	played := new_clone(s^, context.temp_allocator)
	_ = bot_click(played, played.tile_nodes[found_tile])
	if !bot_reveal_card(played, found_card) {
		bot_fail(run, path, .Apply, "the recommended %q card cannot be scrolled into view", action)
		return
	}
	_ = bot_click(played, played.move_nodes[found_card])
	// Checked like any other move, unless exploring already did (headed mode
	// with --depth 0 explores nothing, so the solving line is all it checks).
	key := fmt.tprintf("%s|%v", bot_text(current), recommended)
	if key not_in run.seen {
		run.seen[key] = true
		if !bot_check_move(run, played, path) { return }
	} else {
		step := features.workspace_step(&played.workspace)
		_ = bot_click(played, played.apply_node)
		if features.workspace_step(&played.workspace) != step + 1 {
			bot_fail(run, path, .Apply, "Apply did not commit the recommended %q", action)
			return
		}
		if !bot_settle(played) { return }
	}
	s^ = played^
	return action, true
}

// Plays the hinted move the way a player would: HINT, then Apply. Checks that
// HINT picks the solver's move and the tile workspace_hint names, that the
// tile lists the move when clicked by hand, that nothing is applied, and that
// the card is in view. Returns the move's action.
@(private = "file")
bot_play_hint :: proc(
	run: ^Run,
	s: ^features.Gameplay_State,
	path: string,
) -> (
	action: string,
	ok: bool,
) {
	current := features.workspace_current(&s.workspace)
	hint, tile, has_hint := features.workspace_hint(&s.workspace)
	if !has_hint {
		bot_fail(run, path, .Solvable, "no hint from %q", bot_text(current))
		return
	}
	label := algebra.describe_move(current, hint).action
	action = strings.clone(algebra.label_str(&label), context.temp_allocator)
	if tile < 0 || tile >= s.tile_node_count {
		bot_fail(run, path, .Hint, "the hinted %q names tile %d, not on screen", action, tile)
		return
	}

	// A player can pick it by hand too: clicking that tile lists it.
	g_quiet += 1
	scoped := new_clone(s^, context.temp_allocator)
	_ = bot_click(scoped, scoped.tile_nodes[tile])
	listed := false
	for m in scoped.workspace.moves.items[:scoped.workspace.moves.count] {
		if m == hint { listed = true }
	}
	g_quiet -= 1
	if !listed {
		bot_fail(
			run,
			path,
			.Hint,
			"tile %d of %q does not list the hinted %q",
			tile,
			bot_text(current),
			action,
		)
		return
	}

	// HINT selects that tile and move, applying nothing.
	bot_status(bot_join(path, action), false)
	played := new_clone(s^, context.temp_allocator)
	step := features.workspace_step(&played.workspace)
	_ = bot_click(played, played.hint_node)
	w := &played.workspace
	if w.selected_move < 0 ||
	   w.selected_move >= w.moves.count ||
	   w.moves.items[w.selected_move] != hint {
		bot_fail(run, path, .Hint, "HINT did not select the hinted %q", action)
		return
	}
	if features.workspace_step(w) != step {
		bot_fail(run, path, .Hint, "HINT applied a move")
		return
	}
	token := played.tokens.items[tile]
	on_tile := false
	if token.term != algebra.NO_EXPR {
		term, has_term := w.selection.?
		on_tile = has_term && term == token.term
	} else {
		on_tile = w.selected_op == tile
	}
	if !on_tile {
		bot_fail(run, path, .Hint, "HINT did not select tile %d for %q", tile, action)
		return
	}
	card := played.tree.nodes[played.move_nodes[w.selected_move]].rect
	if !shared.contains_point(
		features.gp_moves_view_rect(played.origin_x),
		{card.x + card.w / 2, card.y + card.h / 2},
	) {
		bot_fail(run, path, .Hint, "HINT picked the %q card but left it out of view", action)
		return
	}

	// Checked like any other move, unless exploring already did.
	key := fmt.tprintf("%s|%v", bot_text(current), hint)
	if key not_in run.seen {
		run.seen[key] = true
		if !bot_check_move(run, played, path) { return }
	} else {
		_ = bot_click(played, played.apply_node)
		if features.workspace_step(w) != step + 1 {
			bot_fail(run, path, .Apply, "Apply did not commit the hinted %q", action)
			return
		}
		if !bot_settle(played) { return }
	}
	run.report.hints += 1
	s^ = played^
	return action, true
}

// Plays the puzzle again from the start, by HINT and Apply only: the hints
// must solve it in exactly its par, and the recommended line (which took
// `recommended_steps`) may not beat par. Once solved, HINT changes nothing.
@(private = "file")
bot_play_hints :: proc(run: ^Run, recommended_steps: int) {
	puzzle := run.puzzle
	s := new(features.Gameplay_State)
	defer free(s)
	defer g_last_shown = nil // runs first: the watcher never sees `s` freed
	s^ = features.init_gameplay(&run.ctx, puzzle, features.run_info_for({}))
	if s.workspace.entry_count == 0 { return } 	// play_algebra already said so

	path := "HINT"
	bot_status(path, false)
	bot_show(s)
	for _ in 0 ..< features.MAX_HISTORY - 1 {
		if features.workspace_solved(&s.workspace) || bot_stopped() { break }
		action, ok := bot_play_hint(run, s, path)
		if !ok { break }
		path = bot_join(path, action)
	}
	if bot_stopped() { return }

	if !features.workspace_solved(&s.workspace) {
		bot_fail(
			run,
			path,
			.Solvable,
			"the hints are stuck at %q, goal %q",
			bot_current_text(s),
			run.target,
		)
		return
	}
	step := features.workspace_step(&s.workspace)
	if step != puzzle.par {
		bot_fail(run, path, .Par, "the hints took %d moves, par is %d", step, puzzle.par)
	}
	if recommended_steps < puzzle.par {
		bot_fail(
			run,
			path,
			.Par,
			"the recommended line took %d moves, fewer than par %d",
			recommended_steps,
			puzzle.par,
		)
	}
	_ = bot_click(s, s.hint_node)
	w := &s.workspace
	if features.workspace_step(w) != step || w.selection != nil || w.selected_op != -1 {
		bot_fail(run, path, .Solved_State, "HINT changed a solved puzzle")
	}
}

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
// state, then again along the hints.
play_algebra :: proc(
	report: ^Report,
	puzzle: features.Puzzle,
	depth := BOT_EXPLORE_DEPTH,
	ctx: Maybe(features.Context) = nil,
) {
	run := Run {
		report = report,
		ctx    = ctx.? or_else bot_context(),
		puzzle = puzzle,
		form   = features.CATEGORIES[puzzle.category].goal_form,
		frames = new([4]Frame),
	}
	run.seen.allocator = context.temp_allocator
	defer free(run.frames)

	s := new(features.Gameplay_State)
	defer free(s)
	defer g_last_shown = nil
	s^ = features.init_gameplay(&run.ctx, puzzle, features.run_info_for({}))
	if s.workspace.entry_count == 0 {
		bot_fail(&run, "", .Start, "%q does not open", puzzle.start)
		return
	}
	run.target = bot_text(s.workspace.target)

	path := ""
	bot_status(path, false)
	bot_show(s)
	for _ in 0 ..< features.MAX_HISTORY - 1 {
		if features.workspace_solved(&s.workspace) || bot_stopped() { break }
		bot_check_state(&run, s, path)
		bot_explore(&run, s, path, depth)
		if bot_stopped() { break }
		action, ok := bot_play_recommended(&run, s, path)
		if !ok { break }
		path = bot_join(path, action)
	}
	if bot_stopped() { return } 	// the watcher skipped or quit: no verdict

	if !features.workspace_solved(&s.workspace) {
		bot_fail(&run, path, .Solvable, "stuck at %q, goal %q", bot_current_text(s), run.target)
		return
	}
	step := features.workspace_step(&s.workspace)
	if s.workspace.moves.count != 0 {
		bot_fail(
			&run,
			path,
			.Solved_State,
			"a solved puzzle lists %d moves",
			s.workspace.moves.count,
		)
	}
	_ = bot_click(s, s.apply_node)
	if features.workspace_step(&s.workspace) != step {
		bot_fail(&run, path, .Solved_State, "Apply changed a solved puzzle")
	}
	// Headed: linger on the solved puzzle for a second.
	if g_watcher != nil {
		for _ in 0 ..< 60 { bot_tick(s, BOT_FRAME) }
	}
	bot_play_hints(&run, step)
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
