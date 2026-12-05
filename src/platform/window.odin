package platform

import "../core"
import "../shared"
import rl "vendor:raylib"

open_window :: proc(w, h: i32, title: cstring) {
	rl.SetConfigFlags({.WINDOW_RESIZABLE})
	rl.InitWindow(w, h, title)
	rl.SetTargetFPS(60)
}

close_window :: proc() { rl.CloseWindow() }

// Shows or hides the OS cursor while it is over the window.
set_cursor_visible :: proc(visible: bool) {
	if visible { rl.ShowCursor() } else { rl.HideCursor() }
}
should_close :: proc() -> bool { return rl.WindowShouldClose() }

// Translates raylib state into the game's event stream.
poll_events :: proc(ch: ^core.Event_Channel) {
	core.publish(
		ch,
		shared.Mouse_Input {
			position = shared.Vec2(rl.GetMousePosition()),
			pressed = rl.IsMouseButtonPressed(.LEFT),
			released = rl.IsMouseButtonReleased(.LEFT),
			down = rl.IsMouseButtonDown(.LEFT),
			wheel = rl.GetMouseWheelMove(),
			off_screen = !rl.IsCursorOnScreen(),
		},
	)
	if rl.IsKeyPressed(.F2) { core.publish(ch, core.Cursor_Cycle{}) }

	if rl.IsKeyPressed(.UP) || rl.IsKeyPressed(.W) { core.publish(ch, shared.Key_Input{.Up}) }
	if rl.IsKeyPressed(.DOWN) || rl.IsKeyPressed(.S) { core.publish(ch, shared.Key_Input{.Down}) }
	if rl.IsKeyPressed(.LEFT) || rl.IsKeyPressed(.A) { core.publish(ch, shared.Key_Input{.Left}) }
	if rl.IsKeyPressed(.RIGHT) ||
	   rl.IsKeyPressed(.D) { core.publish(ch, shared.Key_Input{.Right}) }
	if rl.IsKeyPressed(.ENTER) ||
	   rl.IsKeyPressed(.SPACE) { core.publish(ch, shared.Key_Input{.Confirm}) }
	if rl.IsKeyPressed(.BACKSPACE) { core.publish(ch, shared.Key_Input{.Back}) }

	if rl.IsWindowResized() {
		core.publish(
			ch,
			core.Window_Resized{width = rl.GetScreenWidth(), height = rl.GetScreenHeight()},
		)
	}

	core.publish(ch, shared.Tick_Input{dt = rl.GetFrameTime()})
}
