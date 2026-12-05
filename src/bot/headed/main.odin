package main

// ============================================================================
// Headed bot: the testing bot (src/bot) playing in a window, in real time, so
// its play and the animations it checks can be judged by eye. Same oracles as
// the CI run; violations are flashed on screen (pausing by default) and
// printed when the run ends. The exit code is 1 if any rule was broken.
//
//   ./build.sh bot --help   (options and keys: USAGE below)
// ============================================================================

import "../../bot"
import "../../features"
import "../../platform"
import "../../shared"
import "core:fmt"
import "core:log"
import "core:mem/virtual"
import "core:os"
import "core:strconv"
import rl "vendor:raylib"

WINDOW_W :: 1280
WINDOW_H :: 720
FLASH_SECONDS :: f32(4)

USAGE :: `./build.sh bot [--puzzle N] [--only] [--depth D] [--speed X] [--no-pause]

  --puzzle N   start at catalog puzzle N (1-based; default 1)
  --only       play only that puzzle
  --depth D    moves explored off the recommended line at every state
               (0 = just solve it; default 1; the CI run uses 2)
  --speed X    playback speed (default 1; 0.125 … 16)
  --no-pause   keep playing when a rule is broken

Keys: Space pause/resume · . one frame (paused) · → faster · ← slower ·
      N next puzzle · Esc quit`

Viewer :: struct {
	ctx:                features.Context, // the real renderer, for drawing
	speed:              f32,
	paused:             bool,
	step:               bool,
	pause_on_violation: bool,
	debt:               f32, // screen frames owed to simulated frames
	violations_seen:    int,
	puzzle_shown:       int, // last puzzle announced in the terminal, -1 = none
	flash:              f32, // seconds left on the violation banner
	depth:              int,
	frame_arena:        virtual.Arena,
	// The state on screen: a copy of the bot's, laid out for the window. The bot
	// plays (and checks) at a fixed viewport; resizing only changes the picture.
	shown:              ^features.Gameplay_State,
}

g_textures: platform.Texture_Manager
g_fonts: platform.Font_Manager

viewer_load_texture :: proc(path: cstring) -> (shared.Texture_Id, bool) {
	return platform.load_texture_from_file(&g_textures, path)
}

viewer_load_font :: proc(path: cstring, size: i32) -> (shared.Font_Id, bool) {
	return platform.load_font_from_file(&g_fonts, path, size)
}

Options :: struct {
	first:              int,
	only:               bool,
	depth:              int,
	speed:              f32,
	pause_on_violation: bool,
}

parse_options :: proc() -> (o: Options, ok: bool) {
	o = {
		depth              = 1,
		speed              = 1,
		pause_on_violation = true,
	}
	args := os.args[1:]
	for i := 0; i < len(args); i += 1 {
		arg := args[i]
		value := i + 1 < len(args) ? args[i + 1] : ""
		switch arg {
		case "--help", "-h":
			fmt.println(USAGE)
			os.exit(0)
		case "--only": o.only = true
		case "--no-pause": o.pause_on_violation = false
		case "--puzzle":
			n, n_ok := strconv.parse_int(value)
			if !n_ok || n < 1 || n > len(features.PUZZLES) {
				fmt.eprintfln("--puzzle takes 1 … %d", len(features.PUZZLES))
				return
			}
			o.first = n - 1
			i += 1
		case "--depth":
			n, n_ok := strconv.parse_int(value)
			if !n_ok || n < 0 || n > 3 {
				fmt.eprintln("--depth takes 0 … 3")
				return
			}
			o.depth = n
			i += 1
		case "--speed":
			x, x_ok := strconv.parse_f32(value)
			if !x_ok || x <= 0 {
				fmt.eprintln("--speed takes a positive number")
				return
			}
			o.speed = clamp(x, 0.125, 16)
			i += 1
		case:
			fmt.eprintfln("unknown option %q", arg)
			return
		}
	}
	return o, true
}

// Called by the bot once per simulated frame; shows it at the chosen speed and
// handles the keys. Blocks while paused.
viewer_frame :: proc(data: rawptr, s: ^features.Gameplay_State, status: ^bot.Watch_Status) {
	v := (^Viewer)(data)
	if status.puzzle != v.puzzle_shown {
		v.puzzle_shown = status.puzzle
		fmt.printfln(
			"bot: puzzle %d/%d %s",
			status.puzzle + 1,
			len(features.PUZZLES),
			features.PUZZLES[status.puzzle].title,
		)
	}
	if count := len(status.report.violations); count > v.violations_seen {
		v.violations_seen = count
		v.flash = FLASH_SECONDS
		if v.pause_on_violation { v.paused = true }
	}
	v.debt += 1 / v.speed
	for {
		if rl.WindowShouldClose() {
			status.stop = .Quit
			return
		}
		if rl.IsKeyPressed(.SPACE) { v.paused = !v.paused }
		if rl.IsKeyPressed(.RIGHT) { v.speed = min(v.speed * 2, 16) }
		if rl.IsKeyPressed(.LEFT) { v.speed = max(v.speed / 2, 0.125) }
		if rl.IsKeyPressed(.N) {
			status.stop = .Next_Puzzle
			return
		}
		if v.paused && rl.IsKeyPressed(.PERIOD) { v.step = true }
		if !v.paused && v.debt < 1 { return }

		viewer_render(v, s, status)
		if v.step {
			v.step = false
			v.debt = 0
			return
		}
		if !v.paused {
			v.debt -= 1
			v.flash = max(v.flash - 1.0 / 60, 0)
		}
	}
}

viewer_render :: proc(v: ^Viewer, s: ^features.Gameplay_State, status: ^bot.Watch_Status) {
	// Drawing allocates scratch text; keep it out of the bot's temp allocator,
	// which holds the states it is still exploring.
	context.temp_allocator = virtual.arena_allocator(&v.frame_arena)
	defer free_all(context.temp_allocator)

	v.ctx.viewport = shared.viewport_of(rl.GetScreenWidth(), rl.GetScreenHeight())
	v.shown^ = s^
	features.layout_gameplay(v.shown, &v.ctx)

	r := v.ctx.renderer
	r.begin_frame()
	r.clear({24, 28, 36, 255})
	features.draw_gameplay(v.shown, v.ctx)
	viewer_draw_cursor(v, s, status)
	viewer_draw_overlay(v, status)
	r.end_frame()
}

// The bot's cursor is in its own viewport's pixels; map it through design units
// (whose origin shifts with the aspect ratio) to the window.
viewer_draw_cursor :: proc(v: ^Viewer, s: ^features.Gameplay_State, status: ^bot.Watch_Status) {
	design := status.pointer / max(s.viewport.scale, 0.001)
	design.x += v.shown.origin_x - s.origin_x
	p := rl.Vector2(design * v.ctx.viewport.scale)
	if status.pointer_down {
		rl.DrawCircleV(p, 14, {255, 196, 64, 90})
	}
	rl.DrawCircleV(p, 6, {255, 196, 64, 230})
	rl.DrawCircleLinesV(p, 9, {20, 20, 20, 200})
}

viewer_draw_overlay :: proc(v: ^Viewer, status: ^bot.Watch_Status) {
	w := rl.GetScreenWidth()
	h := rl.GetScreenHeight()
	report := status.report
	puzzle := features.PUZZLES[status.puzzle]

	// Top strip: where the bot is.
	rl.DrawRectangle(0, 0, w, 24, {0, 0, 0, 200})
	state := v.paused ? "PAUSED" : fmt.ctprintf("%gx", v.speed)
	top := fmt.ctprintf(
		"BOT  %d/%d %s  |  %s  |  depth %d  |  %d moves  %d states  |  %d violations",
		status.puzzle + 1,
		len(features.PUZZLES),
		puzzle.title,
		state,
		v.depth,
		report.transitions,
		report.states,
		len(report.violations),
	)
	rl.DrawText(
		top,
		8,
		6,
		14,
		len(report.violations) > 0 ? {255, 120, 110, 255} : {200, 230, 220, 255},
	)

	// Bottom strip: the line being played, and the keys.
	rl.DrawRectangle(0, h - 44, w, 44, {0, 0, 0, 200})
	line := status.path == "" ? "(start)" : status.path
	kind := status.exploring ? "exploring" : "solving"
	rl.DrawText(fmt.ctprintf("%s: %s", kind, line), 8, h - 40, 14, {230, 230, 230, 255})
	rl.DrawText(
		"Space pause  .  step  <- -> speed  N next puzzle  Esc quit",
		8,
		h - 20,
		12,
		{150, 160, 170, 255},
	)

	// The latest violation, for a few seconds (or while paused on it).
	if v.flash > 0 && len(report.violations) > 0 {
		last := report.violations[len(report.violations) - 1]
		rl.DrawRectangle(0, 24, w, 46, {120, 20, 20, 225})
		rl.DrawText(
			fmt.ctprintf("[%v] %s", last.check, last.detail),
			8,
			30,
			14,
			{255, 235, 230, 255},
		)
		after := last.path == "" ? "(start)" : last.path
		rl.DrawText(fmt.ctprintf("after: %s", after), 8, 50, 12, {255, 210, 200, 255})
	}
}

// The end of the run stays on screen until the window is closed.
viewer_summary :: proc(v: ^Viewer, report: ^bot.Report, quit: bool) {
	if quit { return }
	for !rl.WindowShouldClose() {
		context.temp_allocator = virtual.arena_allocator(&v.frame_arena)
		rl.BeginDrawing()
		rl.ClearBackground({16, 18, 24, 255})
		color :=
			len(report.violations) > 0 ? rl.Color{255, 120, 110, 255} : rl.Color{120, 230, 170, 255}
		rl.DrawText(
			fmt.ctprintf(
				"Done: %d moves, %d states checked, %d violations",
				report.transitions,
				report.states,
				len(report.violations),
			),
			40,
			40,
			24,
			color,
		)
		y: i32 = 90
		for violation in report.violations {
			if y > rl.GetScreenHeight() - 60 {
				rl.DrawText(
					"… (all of them are printed in the terminal)",
					40,
					y,
					14,
					{180, 180, 180, 255},
				)
				break
			}
			rl.DrawText(
				fmt.ctprintf("[%v] %s: %s", violation.check, violation.puzzle, violation.detail),
				40,
				y,
				14,
				{230, 230, 230, 255},
			)
			y += 20
		}
		rl.DrawText("Esc to close", 40, rl.GetScreenHeight() - 30, 14, {150, 160, 170, 255})
		rl.EndDrawing()
		free_all(context.temp_allocator)
	}
}

main :: proc() {
	logger := log.create_console_logger(.Warning)
	defer log.destroy_console_logger(logger)
	context.logger = logger

	options, ok := parse_options()
	if !ok { os.exit(2) }

	rl.SetTraceLogLevel(.ERROR)
	rl.SetConfigFlags({.WINDOW_RESIZABLE})
	rl.InitWindow(WINDOW_W, WINDOW_H, "Formula Arcana — bot")
	defer rl.CloseWindow()
	rl.SetTargetFPS(60)
	rl.SetExitKey(.ESCAPE)

	g_textures = platform.init_texture_manager()
	g_fonts = platform.init_font_manager()
	defer platform.destroy_texture_manager(&g_textures)
	defer platform.destroy_font_manager(&g_fonts)
	defer platform.destroy_layer_effects()

	v := Viewer {
		speed              = options.speed,
		pause_on_violation = options.pause_on_violation,
		depth              = options.depth,
		puzzle_shown       = -1,
	}
	if err := virtual.arena_init_growing(&v.frame_arena); err != nil {
		fmt.eprintln("cannot allocate the frame arena")
		os.exit(2)
	}
	defer virtual.arena_destroy(&v.frame_arena)
	v.shown = new(features.Gameplay_State)
	defer free(v.shown)
	v.ctx = {
		viewport     = shared.viewport_of(WINDOW_W, WINDOW_H),
		renderer     = platform.raylib_renderer(&g_textures, &g_fonts),
		load_texture = viewer_load_texture,
		load_font    = viewer_load_font,
	}

	// The bot checks with its capture renderer, but measures text like the
	// screen does, so what it checks is what is shown.
	check_ctx := bot.bot_context()
	check_ctx.viewport = v.ctx.viewport
	check_ctx.renderer.measure_text = v.ctx.renderer.measure_text
	check_ctx.load_texture = viewer_load_texture
	check_ctx.load_font = viewer_load_font

	watcher := bot.Watcher {
		data  = &v,
		frame = viewer_frame,
	}
	watcher.status.pointer = {WINDOW_W / 2, WINDOW_H / 2}
	report := bot.play_catalog_watched(
		&watcher,
		check_ctx,
		options.depth,
		options.first,
		options.only,
	)

	for violation in report.violations {
		fmt.eprintln(bot.format_violation(violation))
	}
	fmt.printfln(
		"bot: %d moves, %d states checked, %d violations",
		report.transitions,
		report.states,
		len(report.violations),
	)
	viewer_summary(&v, &report, watcher.status.stop == .Quit)
	if len(report.violations) > 0 { os.exit(1) }
}
