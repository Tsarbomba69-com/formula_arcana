package features

import "../core"
import "../shared"
import "core:fmt"
import "core:math"

// The game's pointer: a themed sprite drawn over every screen in place of the
// OS cursor. F2 cycles through the styles so they can be compared in play.
//
// To try new art, replace a PNG in assets/cursors/ (any square size works) or
// edit its CURSORS entry: the hotspot is the click point as a fraction of the
// image, the size its drawn height in design units. Edits here hot-reload;
// a replaced PNG is picked up on the next start. scripts/make_cursors.py
// regenerates the prototype art.
//
// To add a style: a value in core.Cursor_Style, an entry here, and its PNG.

Cursor_Art :: struct {
	label:   string,
	path:    cstring, // nil = the OS cursor
	hotspot: shared.Vec2, // click point, as a fraction of the image (0..1)
	size:    f32, // drawn height, in design units
}

CURSORS := [core.Cursor_Style]Cursor_Art {
	.System = {label = "System"},
	.Crystal = {
		label = "Crystal",
		path = "assets/cursors/crystal.png",
		hotspot = {0.109, 0.094},
		size = 52,
	},
	.Staff = {
		label = "Wizard staff",
		path = "assets/cursors/staff.png",
		hotspot = {0.109, 0.094},
		size = 56,
	},
	.Apparatus = {
		label = "Astrolabe pointer",
		path = "assets/cursors/apparatus.png",
		hotspot = {0.109, 0.094},
		size = 54,
	},
	.Compass = {
		label = "Drafting compass",
		path = "assets/cursors/compass.png",
		hotspot = {0.109, 0.094},
		size = 56,
	},
	.Constellation = {
		label = "Constellation",
		path = "assets/cursors/constellation.png",
		hotspot = {0.109, 0.094},
		size = 54,
	},
	.Quill = {
		label = "Quill",
		path = "assets/cursors/quill.png",
		hotspot = {0.109, 0.094},
		size = 56,
	},
	.Rune_Arrow = {
		label = "Rune arrow",
		path = "assets/cursors/rune_arrow.png",
		hotspot = {0.109, 0.094},
		size = 52,
	},
}

CURSOR_PRESS_SCALE :: 0.86 // drawn size while the button is held
CURSOR_LABEL_SECONDS :: 2.0 // how long the style's name shows after F2

Cursor_State :: struct {
	style:      core.Cursor_Style,
	textures:   [core.Cursor_Style]shared.Texture_Id,
	position:   shared.Vec2, // real pixels
	off_screen: bool,
	down:       bool,
	press:      f32, // 0 released … 1 held, eased
	label_time: f32, // seconds left to show the style's name
	os_visible: Maybe(bool), // what the host was last told; nil = not yet told
}

// Loads every style's art (missing files fall back to the OS cursor) and
// tells the host whether to show its own cursor.
init_cursor :: proc(ctx: ^Context, style: core.Cursor_Style) -> (c: Cursor_State) {
	c.style = style
	for art, s in CURSORS {
		if art.path == nil || ctx.load_texture == nil { continue }
		if id, ok := ctx.load_texture(art.path); ok { c.textures[s] = id }
	}
	sync_system_cursor(&c, ctx)
	return
}

// Whether the sprite is drawn: the style has art that loaded, and the host can
// hide its cursor (otherwise both would show).
is_custom_cursor :: proc(c: ^Cursor_State, ctx: ^Context) -> bool {
	return(
		ctx.show_system_cursor != nil &&
		c.style != .System &&
		c.textures[c.style] != shared.INVALID_TEXTURE_ID \
	)
}

// Tells the host to show or hide its cursor, when that changed.
sync_system_cursor :: proc(c: ^Cursor_State, ctx: ^Context) {
	if ctx.show_system_cursor == nil { return }
	visible := !is_custom_cursor(c, ctx)
	if last, told := c.os_visible.?; told && last == visible { return }
	ctx.show_system_cursor(visible)
	c.os_visible = visible
}

// Switches to the next style (wrapping) and shows its name for a moment.
cycle_cursor :: proc(c: ^Cursor_State, ctx: ^Context) {
	c.style = core.Cursor_Style((int(c.style) + 1) % len(core.Cursor_Style))
	c.label_time = CURSOR_LABEL_SECONDS
	sync_system_cursor(c, ctx)
}

// Switches to a given style (from Settings), without the F2 name banner.
set_cursor_style :: proc(c: ^Cursor_State, ctx: ^Context, style: core.Cursor_Style) {
	c.style = style
	sync_system_cursor(c, ctx)
}

track_cursor :: proc(c: ^Cursor_State, mouse: shared.Mouse_Input) {
	c.position = mouse.position
	c.off_screen = mouse.off_screen
	c.down = mouse.down
}

tick_cursor :: proc(c: ^Cursor_State, dt: f32) {
	target: f32 = c.down ? 1 : 0
	c.press += (target - c.press) * min(1, max(dt, 0) * 30)
	c.label_time = max(0, c.label_time - max(dt, 0))
}

// Where the sprite goes: sized from the viewport, scaled around the hotspot
// while pressed so the click point never moves.
cursor_rect :: proc(c: ^Cursor_State, viewport: shared.Viewport) -> shared.Rect {
	art := CURSORS[c.style]
	side := art.size * viewport.scale * math.lerp(f32(1), CURSOR_PRESS_SCALE, c.press)
	return {c.position.x - art.hotspot.x * side, c.position.y - art.hotspot.y * side, side, side}
}

// Draws the cursor and, after F2, the style's name. Call after the screen.
draw_cursor :: proc(c: ^Cursor_State, ctx: ^Context) {
	if c.label_time > 0 { draw_cursor_label(c, ctx) }
	if !is_custom_cursor(c, ctx) || c.off_screen { return }
	ctx.renderer.draw_texture(
		c.textures[c.style],
		cursor_rect(c, ctx.viewport),
		{255, 255, 255, 255},
	)
}

@(private = "file")
draw_cursor_label :: proc(c: ^Cursor_State, ctx: ^Context) {
	s := ctx.viewport.scale
	fade := min(1, c.label_time / 0.4)
	text := fmt.tprintf("Cursor: %s   (F2: next)", CURSORS[c.style].label)
	size := i32(20 * s)
	w := ctx.renderer.measure_text(text, size)
	box := shared.Rect{24 * s, ctx.viewport.size.y - 64 * s, w + 28 * s, 40 * s}
	ctx.renderer.fill_rect(box, {5, 12, 19, u8(220 * fade)})
	ctx.renderer.outline_rect(box, max(1, s), {72, 214, 204, u8(255 * fade)})
	ctx.renderer.draw_text(
		text,
		{box.x + 14 * s, box.y + 10 * s},
		size,
		{214, 228, 232, u8(255 * fade)},
	)
}
