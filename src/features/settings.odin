package features

import "../core"
import "../shared"

// The settings screen: the cursor (a button per style, its sprite drawn
// inside), the variable theme (a button per theme, its first icon inside) and
// Back. Picking takes effect at once: the module reads Settings_State.cursor
// and .variables and applies them (see settings_cursor, settings_variables),
// so the new pointer is what the player sees on release, and the next puzzle
// opened draws the new theme.

SETTINGS_CURSOR_W :: 280
SETTINGS_CURSOR_H :: 64
SETTINGS_PREVIEW :: 44 // sprite side inside a cursor button, design units
SETTINGS_PER_ROW :: 4
SETTINGS_THEME_W :: 250
SETTINGS_THEMES_PER_ROW :: 5

Settings_Action :: enum int {
	Back,
	Cursor, // Cursor + int(style)
	Variables = 100, // Variables + int(theme)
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
	s.variables = ctx.config.variables
	for art, style in CURSORS {
		if art.path == nil || ctx.load_texture == nil { continue }
		if id, ok := ctx.load_texture(art.path); ok { s.previews[style] = id }
	}
	for art, theme in VARIABLE_THEMES {
		if art.icons[0] == nil || ctx.load_texture == nil { continue }
		if id, ok := ctx.load_texture(art.icons[0]); ok { s.variable_previews[theme] = id }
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

	variables_heading := core.ui_add(
		t,
		core.Text{content = "Variables", font_size = 24, color = MINT, font = s.font},
	)
	theme_rows: [(len(core.Variable_Theme) + SETTINGS_THEMES_PER_ROW - 1) /
	SETTINGS_THEMES_PER_ROW]int
	theme_buttons: [SETTINGS_THEMES_PER_ROW]int
	in_row = 0
	for theme in core.Variable_Theme {
		s.variable_nodes[theme] = core.ui_add(
			t,
			core.Button {
				label = VARIABLE_THEMES[theme].label,
				action = int(Settings_Action.Variables) + int(theme),
				width = SETTINGS_THEME_W,
				height = SETTINGS_CURSOR_H,
				font = s.font,
			},
		)
		theme_buttons[in_row] = s.variable_nodes[theme]
		in_row += 1
		if in_row == SETTINGS_THEMES_PER_ROW || int(theme) == len(core.Variable_Theme) - 1 {
			theme_rows[int(theme) / SETTINGS_THEMES_PER_ROW] = core.ui_add(
				t,
				core.Container{direction = .Horizontal, alignment = .Center, spacing = 16},
				..theme_buttons[:in_row],
			)
			in_row = 0
		}
	}
	themes := core.ui_add(
		t,
		core.Container{direction = .Vertical, alignment = .Center, spacing = 16},
		..theme_rows[:],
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
		variables_heading,
		themes,
		back,
	)
	paint_settings_buttons(&s)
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

// The variable theme the player has picked here, for the module to apply.
settings_variables :: proc(screen: ^Screen_State) -> (core.Variable_Theme, bool) {
	s, ok := screen.(Settings_State)
	return s.variables, ok
}

// Keeps the picker in step when the style changes elsewhere (F2).
settings_set_cursor :: proc(screen: ^Screen_State, style: core.Cursor_Style) {
	if s, ok := &screen.(Settings_State); ok {
		s.cursor = style
		paint_settings_buttons(s)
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
	for node, theme in s.variable_nodes {
		if s.variable_previews[theme] == shared.INVALID_TEXTURE_ID { continue }
		r := s.tree.nodes[node].rect
		side := SETTINGS_PREVIEW * scale
		dest := shared.Rect{(r.x + 10) * scale, (r.y + r.h / 2) * scale - side / 2, side, side}
		ctx.renderer.draw_texture(s.variable_previews[theme], dest, WHITE)
	}
}

@(private = "file")
settings_activate :: proc(s: ^Settings_State, node: int) -> core.Navigation {
	button, ok := s.tree.nodes[node].kind.(core.Button)
	if !ok { return nil }
	if button.action == int(Settings_Action.Back) { return core.Go_Main_Menu{} }
	if theme := button.action - int(Settings_Action.Variables);
	   theme >= 0 && theme < len(core.Variable_Theme) {
		s.variables = core.Variable_Theme(theme)
		paint_settings_buttons(s)
		return nil
	}
	style := button.action - int(Settings_Action.Cursor)
	if style >= 0 && style < len(core.Cursor_Style) {
		s.cursor = core.Cursor_Style(style)
		paint_settings_buttons(s)
	}
	return nil
}

@(private = "file")
SETTINGS_CURSOR_ROWS :: (len(core.Cursor_Style) + SETTINGS_PER_ROW - 1) / SETTINGS_PER_ROW
@(private = "file")
SETTINGS_THEME_ROWS ::
	(len(core.Variable_Theme) + SETTINGS_THEMES_PER_ROW - 1) / SETTINGS_THEMES_PER_ROW

// Up / Down move between the rows (cursors, then themes, then Back; wrapping),
// keeping the column where there is one. From Back, focus lands on the chosen
// item's column of the row it reaches.
@(private = "file")
settings_focus_row :: proc(s: ^Settings_State, dir: int) {
	rows := SETTINGS_CURSOR_ROWS + SETTINGS_THEME_ROWS + 1
	back_row := rows - 1
	row, col := back_row, -1
	for node, style in s.cursor_nodes {
		if node ==
		   s.ix.focus { row, col = int(style) / SETTINGS_PER_ROW, int(style) % SETTINGS_PER_ROW }
	}
	for node, theme in s.variable_nodes {
		if node == s.ix.focus {
			row = SETTINGS_CURSOR_ROWS + int(theme) / SETTINGS_THEMES_PER_ROW
			col = int(theme) % SETTINGS_THEMES_PER_ROW
		}
	}
	row = (row + dir + rows) % rows
	switch {
	case row == back_row:
		list, count := core.ui_buttons(&s.tree) // Back is the last button
		s.ix.focus = list[count - 1]
	case row < SETTINGS_CURSOR_ROWS:
		if col < 0 { col = int(s.cursor) % SETTINGS_PER_ROW }
		style := min(row * SETTINGS_PER_ROW + col, len(core.Cursor_Style) - 1)
		s.ix.focus = s.cursor_nodes[core.Cursor_Style(style)]
	case:
		if col < 0 { col = int(s.variables) % SETTINGS_THEMES_PER_ROW }
		theme := (row - SETTINGS_CURSOR_ROWS) * SETTINGS_THEMES_PER_ROW + col
		theme = min(theme, len(core.Variable_Theme) - 1)
		s.ix.focus = s.variable_nodes[core.Variable_Theme(theme)]
	}
}

// The chosen style's and theme's buttons are teal; the rest are slate.
@(private = "file")
paint_settings_buttons :: proc(s: ^Settings_State) {
	paint :: proc(s: ^Settings_State, node: int, chosen: bool) {
		b := &s.tree.nodes[node].kind.(core.Button)
		b.normal_color = chosen ? SETTINGS_CHOSEN : SETTINGS_REST
		b.hover_color = chosen ? SETTINGS_CHOSEN_HOVER : SETTINGS_HOVER
		b.pressed_color = SETTINGS_PRESSED
	}
	for node, style in s.cursor_nodes { paint(s, node, style == s.cursor) }
	for node, theme in s.variable_nodes { paint(s, node, theme == s.variables) }
}
