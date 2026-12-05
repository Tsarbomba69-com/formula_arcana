package features

import "../core"
import "../shared"

// The settings screen. For now it holds one setting, the cursor: a button per
// style (with its sprite drawn inside) and Back. Picking a style takes effect
// at once; the module reads Settings_State.cursor and applies it (see
// settings_cursor), so the new pointer is what the player sees on release.

SETTINGS_CURSOR_W :: 280
SETTINGS_CURSOR_H :: 64
SETTINGS_PREVIEW :: 44 // sprite side inside a cursor button, design units
SETTINGS_PER_ROW :: 4

Settings_Action :: enum int {
	Back,
	Cursor, // Cursor + int(style)
}

SETTINGS_REST :: shared.Color{28, 38, 44, 255}
SETTINGS_HOVER :: shared.Color{40, 54, 62, 255}
SETTINGS_PRESSED :: shared.Color{20, 28, 32, 255}
SETTINGS_CHOSEN :: shared.Color{22, 70, 78, 255}
SETTINGS_CHOSEN_HOVER :: shared.Color{30, 95, 105, 255}

init_settings :: proc(ctx: ^Context, tab: core.Settings_Tab) -> (s: Settings_State) {
	s.active_tab = tab
	s.pending_audio = ctx.config.audio
	s.pending_graphics = ctx.config.graphics
	s.cursor = ctx.config.cursor
	for art, style in CURSORS {
		if art.path == nil || ctx.load_texture == nil { continue }
		if id, ok := ctx.load_texture(art.path); ok { s.previews[style] = id }
	}
	if ctx.load_font != nil {
		s.font, _ = ctx.load_font("assets/fonts/latinmodern-math.ttf", 64)
	}

	t := &s.tree
	title := core.ui_add(
		t,
		core.Text {
			content = "SETTINGS",
			font_size = 48,
			color = WHITE,
			is_bold = true,
			font = s.font,
		},
	)
	heading := core.ui_add(
		t,
		core.Text{content = "Cursor", font_size = 24, color = MINT, font = s.font},
	)

	rows: [(len(core.Cursor_Style) + SETTINGS_PER_ROW - 1) / SETTINGS_PER_ROW]int
	row_buttons: [SETTINGS_PER_ROW]int
	in_row := 0
	for style in core.Cursor_Style {
		s.cursor_nodes[style] = core.ui_add(
			t,
			core.Button {
				label = CURSORS[style].label,
				action = int(Settings_Action.Cursor) + int(style),
				width = SETTINGS_CURSOR_W,
				height = SETTINGS_CURSOR_H,
				font = s.font,
			},
		)
		row_buttons[in_row] = s.cursor_nodes[style]
		in_row += 1
		if in_row == SETTINGS_PER_ROW || int(style) == len(core.Cursor_Style) - 1 {
			rows[int(style) / SETTINGS_PER_ROW] = core.ui_add(
				t,
				core.Container{direction = .Horizontal, alignment = .Center, spacing = 16},
				..row_buttons[:in_row],
			)
			in_row = 0
		}
	}
	grid := core.ui_add(
		t,
		core.Container{direction = .Vertical, alignment = .Center, spacing = 16},
		..rows[:],
	)

	back := core.ui_add(
		t,
		core.Button {
			label = "Back",
			action = int(Settings_Action.Back),
			width = BUTTON_WIDTH,
			font = s.font,
			normal_color = SETTINGS_REST,
			hover_color = SETTINGS_HOVER,
			pressed_color = SETTINGS_PRESSED,
			padding = {14, 20, 14, 20},
		},
	)

	design := ctx.viewport.size / ctx.viewport.scale
	core.ui_add(
		t,
		core.Container {
			direction = .Vertical,
			alignment = .Center,
			spacing = 28,
			padding = {20, 20, 20, 20},
			width = design.x,
			height = design.y,
		},
		title,
		heading,
		grid,
		back,
	)
	paint_cursor_buttons(&s)
	s.ix.focus = s.cursor_nodes[s.cursor]
	layout_settings(&s, ctx)
	return
}

layout_settings :: proc(s: ^Settings_State, ctx: ^Context) {
	s.viewport = ctx.viewport
	design := ctx.viewport.size / ctx.viewport.scale
	root := &s.tree.nodes[s.tree.root]
	if c, ok := &root.kind.(core.Container); ok { c.width, c.height = design.x, design.y }
	core.ui_layout(&s.tree, design, ctx.renderer.measure_text)
}

// Consumes the frame's events; returns where to go next (nil == stay).
update_settings :: proc(s: ^Settings_State, events: []core.Event) -> core.Navigation {
	nav: core.Navigation
	t := &s.tree
	for ev in events {
		#partial switch e in ev {
		case shared.Mouse_Input:
			p := e.position / s.viewport.scale
			hit, over := core.ui_button_at(t, p)
			s.ix.hover = over ? hit : nil
			if e.pressed && over {
				s.ix.pressed = hit
				s.ix.focus = hit
			}
			if e.released {
				if pr, ok := s.ix.pressed.?; ok {
					if over && hit == pr { nav = settings_activate(s, pr) }
					s.ix.pressed = nil
				}
			}
		case shared.Key_Input: #partial switch e.key {
				case .Left: core.ui_focus_step(t, &s.ix, -1)
				case .Right: core.ui_focus_step(t, &s.ix, +1)
				case .Up: settings_focus_row(s, -1)
				case .Down: settings_focus_row(s, +1)
				case .Confirm: nav = settings_activate(s, s.ix.focus)
				case .Back: nav = core.Go_Main_Menu{}
				}
		}
	}
	return nav
}

// The cursor style the player has picked here, for the module to apply.
settings_cursor :: proc(screen: ^Screen_State) -> (core.Cursor_Style, bool) {
	s, ok := screen.(Settings_State)
	return s.cursor, ok
}

// Keeps the picker in step when the style changes elsewhere (F2).
settings_set_cursor :: proc(screen: ^Screen_State, style: core.Cursor_Style) {
	if s, ok := &screen.(Settings_State); ok {
		s.cursor = style
		paint_cursor_buttons(s)
	}
}

draw_settings :: proc(s: ^Settings_State, ctx: Context) {
	core.ui_draw(&s.tree, s.ix, ctx.renderer, s.viewport.scale)
	if ctx.renderer.draw_texture == nil { return }
	scale := s.viewport.scale
	for node, style in s.cursor_nodes {
		if s.previews[style] == shared.INVALID_TEXTURE_ID { continue }
		r := s.tree.nodes[node].rect
		side := SETTINGS_PREVIEW * scale
		dest := shared.Rect{(r.x + 10) * scale, (r.y + r.h / 2) * scale - side / 2, side, side}
		ctx.renderer.draw_texture(s.previews[style], dest, WHITE)
	}
}

@(private = "file")
settings_activate :: proc(s: ^Settings_State, node: int) -> core.Navigation {
	button, ok := s.tree.nodes[node].kind.(core.Button)
	if !ok { return nil }
	if button.action == int(Settings_Action.Back) { return core.Go_Main_Menu{} }
	style := button.action - int(Settings_Action.Cursor)
	if style >= 0 && style < len(core.Cursor_Style) {
		s.cursor = core.Cursor_Style(style)
		paint_cursor_buttons(s)
	}
	return nil
}

// Up / Down move between the rows of cursors and Back (wrapping), keeping the
// column where there is one.
@(private = "file")
settings_focus_row :: proc(s: ^Settings_State, dir: int) {
	list, count := core.ui_buttons(&s.tree) // the cursors in order, then Back
	cur := 0
	for i in 0 ..< count {
		if list[i] == s.ix.focus { cur = i }
	}
	styles := len(core.Cursor_Style)
	row_count := (styles + SETTINGS_PER_ROW - 1) / SETTINGS_PER_ROW
	back_row := row_count
	row := cur < styles ? cur / SETTINGS_PER_ROW : back_row
	col := cur < styles ? cur % SETTINGS_PER_ROW : 0
	if cur >= styles {
		// From Back, land on the chosen style's column.
		col = int(s.cursor) % SETTINGS_PER_ROW
	}
	row = (row + dir + back_row + 1) % (back_row + 1)
	if row == back_row {
		s.ix.focus = list[count - 1]
		return
	}
	s.ix.focus = list[min(row * SETTINGS_PER_ROW + col, styles - 1)]
}

// The chosen style's button is teal; the rest are slate.
@(private = "file")
paint_cursor_buttons :: proc(s: ^Settings_State) {
	for node, style in s.cursor_nodes {
		b := &s.tree.nodes[node].kind.(core.Button)
		chosen := style == s.cursor
		b.normal_color = chosen ? SETTINGS_CHOSEN : SETTINGS_REST
		b.hover_color = chosen ? SETTINGS_CHOSEN_HOVER : SETTINGS_HOVER
		b.pressed_color = SETTINGS_PRESSED
	}
}
