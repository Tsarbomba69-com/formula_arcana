package main

import "base:runtime"
import "core"
import "core:dynlib"
import "core:log"
// Imports can't sit inside `when`, so both builds import what only the release
// build calls. The debug executable exports no dynamic symbols, so its unused
// copy of game_module can't shadow the hot-reloaded library's.
@(require) import "core:os"
@(require) import "game_module"
import "hot_reload"
import "platform"
import "shared"

// Debug builds load the game module as a library and rebuild and reload it when
// a source file changes. Release builds (-define:HOT_RELOAD=false) link the
// module in instead: no library, no watcher, no build tools needed at run time.
// Either way the host talks to the module through the same API table.
HOT_RELOAD :: #config(HOT_RELOAD, true)

WINDOW_W :: 1280
WINDOW_H :: 720
MODULE_CANDIDATE :: "bin/debug/game_module_candidate." + dynlib.LIBRARY_FILE_EXTENSION

g_console_logger: log.Logger

host_context :: proc() -> runtime.Context {
	c := runtime.default_context()
	c.logger = g_console_logger
	return c
}

Host_State :: struct {
	tex_mgr:  platform.Texture_Manager,
	font_mgr: platform.Font_Manager,
	renderer: shared.Renderer,
}

Game :: struct {
	events:     core.Event_Channel,
	host_state: Host_State,
	host_api:   hot_reload.Host_API,
	module:     hot_reload.Hot_Module,
	reloader:   hot_reload.Dev_Reloader,
}

host_log :: proc "c" (user_data: rawptr, level: u32, message: cstring) {
	context = host_context()
	switch log.Level(level) {
	case .Debug: log.debug(string(message))
	case .Info: log.info(string(message))
	case .Warning: log.warn(string(message))
	case .Error: log.error(string(message))
	case .Fatal: log.fatal(string(message))
	}
}

host_load_texture :: proc "c" (user_data: rawptr, path: cstring) -> u32 {
	context = host_context()
	state := (^Host_State)(user_data)
	id, ok := platform.load_texture_from_file(&state.tex_mgr, path)
	return ok ? u32(id) : 0
}

host_load_font :: proc "c" (user_data: rawptr, path: cstring, size: i32) -> u32 {
	context = host_context()
	state := (^Host_State)(user_data)
	id, ok := platform.load_font_from_file(&state.font_mgr, path, size)
	return ok ? u32(id) : 0
}

host_measure_text :: proc "c" (user_data: rawptr, text: cstring, size: i32, font_id: u32) -> f32 {
	context = host_context()
	state := (^Host_State)(user_data)
	return state.renderer.measure_text(string(text), size, shared.Font_Id(font_id))
}

host_draw_text :: proc "c" (
	user_data: rawptr,
	text: cstring,
	x, y: f32,
	size: i32,
	r, g, b, a: u8,
	font_id: u32,
) {
	context = host_context()
	state := (^Host_State)(user_data)
	state.renderer.draw_text(string(text), {x, y}, size, {r, g, b, a}, shared.Font_Id(font_id))
}

host_fill_rect :: proc "c" (user_data: rawptr, x, y, width, height: f32, r, g, b, a: u8) {
	context = host_context()
	state := (^Host_State)(user_data)
	state.renderer.fill_rect({x, y, width, height}, {r, g, b, a})
}

host_outline_rect :: proc "c" (
	user_data: rawptr,
	x, y, width, height, thickness: f32,
	r, g, b, a: u8,
) {
	context = host_context()
	state := (^Host_State)(user_data)
	state.renderer.outline_rect({x, y, width, height}, thickness, {r, g, b, a})
}

host_draw_texture :: proc "c" (
	user_data: rawptr,
	texture_id: u32,
	x, y, width, height: f32,
	r, g, b, a: u8,
) {
	context = host_context()
	state := (^Host_State)(user_data)
	state.renderer.draw_texture(shared.Texture_Id(texture_id), {x, y, width, height}, {r, g, b, a})
}

host_set_cursor_visible :: proc "c" (user_data: rawptr, visible: u32) {
	context = host_context()
	platform.set_cursor_visible(visible != 0)
}

host_begin_clip :: proc "c" (user_data: rawptr, x, y, width, height: f32) {
	context = host_context()
	state := (^Host_State)(user_data)
	state.renderer.begin_clip({x, y, width, height})
}

host_end_clip :: proc "c" (user_data: rawptr) {
	context = host_context()
	state := (^Host_State)(user_data)
	state.renderer.end_clip()
}

host_begin_layer :: proc "c" (user_data: rawptr, x, y, width, height: f32) -> u32 {
	context = host_context()
	state := (^Host_State)(user_data)
	if state.renderer.begin_layer == nil { return 0 }
	return state.renderer.begin_layer({x, y, width, height}) ? 1 : 0
}

host_end_layer :: proc "c" (user_data: rawptr) {
	context = host_context()
	state := (^Host_State)(user_data)
	if state.renderer.end_layer != nil { state.renderer.end_layer() }
}

host_draw_melt :: proc "c" (
	user_data: rawptr,
	x, y, width, height: f32,
	melt, seed, time, tile_height: f32,
) {
	context = host_context()
	state := (^Host_State)(user_data)
	if state.renderer.draw_melt == nil { return }
	state.renderer.draw_melt(
		{x, y, width, height},
		{melt = melt, seed = seed, time = time, tile_h = tile_height},
	)
}

init_host :: proc(app: ^Game) {
	app.host_state.tex_mgr = platform.init_texture_manager()
	app.host_state.font_mgr = platform.init_font_manager()
	app.host_state.renderer = platform.raylib_renderer(
		&app.host_state.tex_mgr,
		&app.host_state.font_mgr,
	)
	app.host_api = {
		abi_version        = hot_reload.ABI_VERSION,
		struct_size        = u32(size_of(hot_reload.Host_API)),
		user_data          = rawptr(&app.host_state),
		log                = host_log,
		load_texture       = host_load_texture,
		load_font          = host_load_font,
		measure_text       = host_measure_text,
		draw_text          = host_draw_text,
		fill_rect          = host_fill_rect,
		outline_rect       = host_outline_rect,
		draw_texture       = host_draw_texture,
		begin_clip         = host_begin_clip,
		end_clip           = host_end_clip,
		begin_layer        = host_begin_layer,
		end_layer          = host_end_layer,
		draw_melt          = host_draw_melt,
		set_cursor_visible = host_set_cursor_visible,
	}
	when HOT_RELOAD { app.reloader = hot_reload.make_dev_reloader() }
}

shutdown_host :: proc(app: ^Game) {
	hot_reload.unload_game_module(&app.module)
	when HOT_RELOAD { hot_reload.destroy_dev_reloader(&app.reloader) }
	platform.destroy_texture_manager(&app.host_state.tex_mgr)
	platform.destroy_font_manager(&app.host_state.font_mgr)
	platform.destroy_layer_effects()
}

collect_events :: proc(app: ^Game) -> []hot_reload.Hot_Event {
	platform.poll_events(&app.events)
	result := make([dynamic]hot_reload.Hot_Event, 0, context.temp_allocator)
	for event in core.poll(&app.events) {
		#partial switch e in event {
		case core.Window_Resized:
			append(
					&result,
					hot_reload.Hot_Event {
						kind = hot_reload.EVENT_WINDOW_RESIZED,
						width = e.width,
						height = e.height,
					},
				)
		case shared.Mouse_Input:
			flags: u32
			if e.pressed { flags |= hot_reload.EVENT_FLAG_PRESSED }
			if e.released { flags |= hot_reload.EVENT_FLAG_RELEASED }
			if e.down { flags |= hot_reload.EVENT_FLAG_DOWN }
			if e.off_screen { flags |= hot_reload.EVENT_FLAG_OFF_SCREEN }
			append(
				&result,
				hot_reload.Hot_Event {
					kind = hot_reload.EVENT_MOUSE_INPUT,
					flags = flags,
					x = e.position.x,
					y = e.position.y,
					wheel = e.wheel,
				},
			)
		case shared.Key_Input:
			key: u32
			switch e.key {
			case .Up: key = hot_reload.KEY_UP
			case .Down: key = hot_reload.KEY_DOWN
			case .Left: key = hot_reload.KEY_LEFT
			case .Right: key = hot_reload.KEY_RIGHT
			case .Confirm: key = hot_reload.KEY_CONFIRM
			case .Back: key = hot_reload.KEY_BACK
			case .Undo: key = hot_reload.KEY_UNDO
			case .Pause: key = hot_reload.KEY_PAUSE
			}
			append(&result, hot_reload.Hot_Event{kind = hot_reload.EVENT_KEY_INPUT, key = key})
		case shared.Tick_Input:
			append(&result, hot_reload.Hot_Event{kind = hot_reload.EVENT_TICK_INPUT, dt = e.dt})
		case core.Cursor_Cycle:
			append(
					&result,
					hot_reload.Hot_Event {
						kind = hot_reload.EVENT_KEY_INPUT,
						key = hot_reload.KEY_NEXT_CURSOR,
					},
				)
		}
	}
	return result[:]
}

main :: proc() {
	g_console_logger = log.create_console_logger()
	defer log.destroy_console_logger(g_console_logger)
	context = host_context()
	when !HOT_RELOAD {
		// Assets ship beside the executable, so load them from there whatever
		// folder the game was started from.
		if dir, err := os.get_executable_directory(context.temp_allocator); err == nil {
			if cd_err := os.set_working_directory(dir); cd_err != nil {
				log.warnf("Could not change to the game's folder %s: %v", dir, cd_err)
			}
		}
	}
	platform.open_window(WINDOW_W, WINDOW_H, "Formula Arcana")
	defer platform.close_window()

	app: Game
	init_host(&app)
	defer shutdown_host(&app)
	if !start_module(&app) {
		log.error("Could not load initial game module")
		return
	}

	width, height: i32 = WINDOW_W, WINDOW_H
	for !platform.should_close() {
		free_all(context.temp_allocator)
		events := collect_events(&app)
		for event in events {
			if event.kind == hot_reload.EVENT_WINDOW_RESIZED {
				width, height = event.width, event.height
			}
		}
		app.module.api.update(app.module.state, raw_data(events), u64(len(events)))
		app.host_state.renderer.begin_frame()
		app.host_state.renderer.clear({24, 28, 36, 255})
		app.module.api.draw(app.module.state)
		app.host_state.renderer.end_frame()

		when HOT_RELOAD {
			if hot_reload.dev_reload_tick(&app.reloader) {
				_ = hot_reload.load_candidate(
					&app.host_api,
					&app.module,
					MODULE_CANDIDATE,
					width,
					height,
				)
			}
		}
	}
}

// Brings up the first game module: the built library in a debug build, the
// linked-in package in a release build.
start_module :: proc(app: ^Game) -> bool {
	when HOT_RELOAD {
		return hot_reload.load_candidate(
			&app.host_api,
			&app.module,
			MODULE_CANDIDATE,
			WINDOW_W,
			WINDOW_H,
		)
	} else {
		api := game_module.api()
		state := api.initialize(&app.host_api, WINDOW_W, WINDOW_H, {})
		if state == nil { return false }
		app.module = {
			api   = api,
			state = state,
		}
		return true
	}
}
