package features

import "../algebra"
import "../core"
import "../shared"
import "core:log"

PUZZLE_COLUMNS :: 4
PUZZLE_CARD_W :: f32(246)
PUZZLE_CARD_H :: f32(72)
PUZZLE_CARD_GAP :: f32(12)
PUZZLE_FONT_PATH: cstring = "assets/fonts/DejaVuSans.ttf"
PUZZLE_BACKGROUND_PATH: cstring = "assets/images/main_menu_bg.png"

Puzzle_Select_Action :: enum int {
	Back_To_Menu = -1,
}

// Cards laid out in visual rows: each category starts a new row, so Up / Down
// follow what the player sees rather than flat puzzle indices.
PUZZLE_GRID_MAX_ROWS :: (len(PUZZLES) + PUZZLE_COLUMNS - 1) / PUZZLE_COLUMNS + len(Category)

Puzzle_Grid :: struct {
	rows:      [PUZZLE_GRID_MAX_ROWS][PUZZLE_COLUMNS]int, // puzzle indices
	counts:    [PUZZLE_GRID_MAX_ROWS]int,
	row_count: int,
	row_of:    [len(PUZZLES)]int,
	column_of: [len(PUZZLES)]int,
}

puzzle_grid_build :: proc() -> (grid: Puzzle_Grid) {
	for category in Category {
		started := false
		for puzzle, index in PUZZLES {
			if puzzle.category != category { continue }
			if !started || grid.counts[grid.row_count - 1] == PUZZLE_COLUMNS {
				grid.row_count += 1
				started = true
			}
			row := grid.row_count - 1
			column := grid.counts[row]
			grid.rows[row][column] = index
			grid.counts[row] += 1
			grid.row_of[index] = row
			grid.column_of[index] = column
		}
	}
	return
}

// The puzzle `delta` rows away from `index` (wrapping), in the nearest column.
puzzle_grid_step :: proc(grid: ^Puzzle_Grid, index, delta: int) -> int {
	row := ((grid.row_of[index] + delta) % grid.row_count + grid.row_count) % grid.row_count
	column := min(grid.column_of[index], grid.counts[row] - 1)
	return grid.rows[row][column]
}

puzzle_grid_is_last_row :: proc(grid: ^Puzzle_Grid, index: int) -> bool {
	return grid.row_of[index] == grid.row_count - 1
}

init_puzzle_select :: proc(
	ctx: ^Context,
	difficulty: core.Difficulty,
) -> (
	state: Level_Select_State,
) {
	state.unlocked = ctx.progress.unlocked
	state.difficulty = difficulty
	state.viewport = ctx.viewport

	if ctx.load_font != nil {
		state.font, _ = ctx.load_font(PUZZLE_FONT_PATH, 64)
	}
	if state.font == shared.INVALID_FONT_ID {
		log.warnf("Failed to load UI font at %s, falling back to default", PUZZLE_FONT_PATH)
	}
	icons := load_variable_icons(ctx, ctx.config.variables)
	for puzzle, i in PUZZLES {
		state.variables[i] = icons
		assign_variable_letters(&state.variables[i], puzzle)
	}

	t := &state.tree
	white := shared.Color{230, 235, 240, 255}
	mint := shared.Color{100, 220, 190, 255}

	eyebrow := core.ui_add(
		t,
		core.Text {
			content = "THE LOGIC ALCHEMIST",
			font_size = 16,
			color = mint,
			font = state.font,
		},
	)
	title := core.ui_add(
		t,
		core.Text{content = "PUZZLE SELECT", font_size = 34, color = white, font = state.font},
	)
	description := core.ui_add(
		t,
		core.Text {
			content = "Select a formula to transmute from the codex archives.",
			font_size = 15,
			color = white,
			align = .Center,
			max_width = 1020,
			font = state.font,
		},
	)
	header := core.ui_add(
		t,
		core.Container{direction = .Vertical, alignment = .Center, spacing = 8},
		eyebrow,
		title,
		description,
	)

	// One section per category: its name, then its rows of cards, or "coming soon".
	state.grid = puzzle_grid_build()
	grid := &state.grid
	sections: [len(Category)]int
	next_row := 0
	for category in Category {
		heading := core.ui_add(
			t,
			core.Text {
				content = CATEGORIES[category].name,
				font_size = 15,
				color = mint,
				font = state.font,
			},
		)
		if !category_has_puzzles(category) {
			soon := core.ui_add(
				t,
				core.Text {
					content = "coming soon",
					font_size = 13,
					color = {122, 150, 158, 255},
					font = state.font,
				},
			)
			sections[category] = core.ui_add(
				t,
				core.Container{direction = .Horizontal, alignment = .Center, spacing = 12},
				heading,
				soon,
			)
			continue
		}
		section_nodes: [PUZZLE_GRID_MAX_ROWS + 1]int
		section_nodes[0] = heading
		section_count := 1
		for next_row < grid.row_count && PUZZLES[grid.rows[next_row][0]].category == category {
			section_nodes[section_count] = puzzle_select_add_row(&state, grid, next_row)
			section_count += 1
			next_row += 1
		}
		sections[category] = core.ui_add(
			t,
			core.Container{direction = .Vertical, alignment = .Center, spacing = 8},
			..section_nodes[:section_count],
		)
	}
	cards := core.ui_add(
		t,
		core.Container{direction = .Vertical, alignment = .Center, spacing = 14},
		..sections[:],
	)
	back := core.ui_add(
		t,
		core.Button {
			label = "Back to Main Menu",
			action = int(Puzzle_Select_Action.Back_To_Menu),
			width = 260,
			font = state.font,
			normal_color = {28, 38, 44, 255},
			hover_color = {40, 54, 62, 255},
			pressed_color = {20, 28, 32, 255},
			padding = {12, 20, 12, 20},
		},
	)
	state.back_node = back
	panel := core.ui_add(
		t,
		core.Container {
			direction = .Vertical,
			alignment = .Center,
			spacing = 18,
			padding = {24, 30, 24, 30},
			width = 1080,
		},
		header,
		cards,
		back,
	)
	t.nodes[panel].background = core.UI_Background {
		type  = .Color,
		color = {8, 24, 34, 220},
	}
	core.set_node_border(t, panel, {color = {80, 190, 190, 255}, thickness = 2})
	design := ctx.viewport.size / ctx.viewport.scale
	root := core.ui_add(
		t,
		core.Container {
			direction = .Vertical,
			alignment = .Center,
			width = design.x,
			height = design.y,
		},
		panel,
	)
	if ctx.load_texture != nil {
		background, ok := ctx.load_texture(PUZZLE_BACKGROUND_PATH)
		if ok {
			core.set_node_background_image(t, root, background)
		} else {
			log.warnf("Failed to load puzzle selection background at %s", PUZZLE_BACKGROUND_PATH)
		}
	}
	state.ix.focus = state.puzzle_nodes[0]
	layout_puzzle_select(&state, ctx)
	return
}

// Adds one row of cards (a horizontal container) and records each card's node.
@(private = "file")
puzzle_select_add_row :: proc(state: ^Level_Select_State, grid: ^Puzzle_Grid, row: int) -> int {
	t := &state.tree
	cards: [PUZZLE_COLUMNS]int
	for column in 0 ..< grid.counts[row] {
		index := grid.rows[row][column]
		state.puzzle_nodes[index] = core.ui_add(
			t,
			core.Button {
				label = "",
				action = index,
				width = PUZZLE_CARD_W,
				height = PUZZLE_CARD_H,
				font = state.font,
				normal_color = {8, 20, 28, 255},
				hover_color = {18, 60, 68, 255},
				pressed_color = {14, 42, 48, 255},
				padding = {8, 8, 8, 8},
			},
		)
		cards[column] = state.puzzle_nodes[index]
	}
	return core.ui_add(
		t,
		core.Container{direction = .Horizontal, alignment = .Center, spacing = PUZZLE_CARD_GAP},
		..cards[:grid.counts[row]],
	)
}

layout_puzzle_select :: proc(state: ^Level_Select_State, ctx: ^Context) {
	state.viewport = ctx.viewport
	design := ctx.viewport.size / ctx.viewport.scale
	core.ui_layout(&state.tree, design, ctx.renderer.measure_text)
}

update_puzzle_select :: proc(state: ^Level_Select_State, events: []core.Event) -> core.Navigation {
	t := &state.tree
	if t.count == 0 {
		return update_puzzle_select_uninitialized(state, events)
	}
	for event in events {
		#partial switch input in event {
		case shared.Key_Input: #partial switch input.key {
				case .Up: if state.ix.focus == state.back_node {
							state.selected = len(PUZZLES) - 1
							state.ix.focus = state.puzzle_nodes[state.selected]
						} else {
							state.selected = puzzle_grid_step(&state.grid, state.selected, -1)
							state.ix.focus = state.puzzle_nodes[state.selected]
						}
				case .Down: if puzzle_grid_is_last_row(&state.grid, state.selected) {
							state.ix.focus = state.back_node
						} else {
							state.selected = puzzle_grid_step(&state.grid, state.selected, 1)
							state.ix.focus = state.puzzle_nodes[state.selected]
						}
				case .Left:
					state.selected = (state.selected + len(PUZZLES) - 1) % len(PUZZLES)
					state.ix.focus = state.puzzle_nodes[state.selected]
				case .Right:
					state.selected = (state.selected + 1) % len(PUZZLES)
					state.ix.focus = state.puzzle_nodes[state.selected]
				case .Confirm: if button, ok := t.nodes[state.ix.focus].kind.(core.Button); ok {
							return puzzle_select_navigate(button.action)
						}
				case .Back: return core.Go_Main_Menu{}
				}

		case shared.Mouse_Input:
			position := input.position / state.viewport.scale
			hit, over := core.ui_button_at(t, position)
			if over {
				state.ix.hover = hit
				if button, ok := t.nodes[hit].kind.(core.Button); ok && button.action >= 0 {
					state.selected = button.action
					state.ix.focus = hit
				}
			} else {
				state.ix.hover = nil
			}
			if input.pressed && over {
				state.ix.pressed = hit
				state.ix.focus = hit
			}
			if input.released {
				if pressed, ok := state.ix.pressed.?; ok {
					state.ix.pressed = nil
					if over && hit == pressed {
						if button, is_button := t.nodes[hit].kind.(core.Button); is_button {
							return puzzle_select_navigate(button.action)
						}
					}
				}
			}
		}
	}
	return nil
}

update_puzzle_select_uninitialized :: proc(
	state: ^Level_Select_State,
	events: []core.Event,
) -> core.Navigation {
	for event in events {
		#partial switch input in event {
		case shared.Key_Input: #partial switch input.key {
				case .Up:
					state.selected =
							(state.selected + len(PUZZLES) - PUZZLE_COLUMNS) % len(PUZZLES)
				case .Down: state.selected = (state.selected + PUZZLE_COLUMNS) % len(PUZZLES)
				case .Left: state.selected = (state.selected + len(PUZZLES) - 1) % len(PUZZLES)
				case .Right: state.selected = (state.selected + 1) % len(PUZZLES)
				case .Confirm: return core.Go_Gameplay{puzzle_index = state.selected}
				case .Back: return core.Go_Main_Menu{}
				}
		case shared.Mouse_Input:
			position := input.position / state.viewport.scale
			hit := puzzle_card_at(position)
			if hit >= 0 && input.pressed { state.pressed = hit }
			if input.released {
				if pressed, ok := state.pressed.?; ok {
					state.pressed = nil
					if hit == pressed { return core.Go_Gameplay{puzzle_index = pressed} }
				}
			}
		}
	}
	return nil
}

puzzle_card_rect :: proc(index: int) -> shared.Rect {
	return {
		210 + f32(index % PUZZLE_COLUMNS) * (PUZZLE_CARD_W + PUZZLE_CARD_GAP),
		300 + f32(index / PUZZLE_COLUMNS) * (PUZZLE_CARD_H + PUZZLE_CARD_GAP),
		PUZZLE_CARD_W,
		PUZZLE_CARD_H,
	}
}

puzzle_card_at :: proc(position: shared.Vec2) -> int {
	for index in 0 ..< len(PUZZLES) {
		if shared.contains_point(puzzle_card_rect(index), position) { return index }
	}
	return -1
}

puzzle_select_navigate :: proc(action: int) -> core.Navigation {
	if action == int(Puzzle_Select_Action.Back_To_Menu) {
		return core.Go_Main_Menu{}
	}
	if action >= 0 && action < len(PUZZLES) {
		return core.Go_Gameplay{puzzle_index = action}
	}
	return nil
}

puzzle_stars :: proc(rating: int) -> string {
	switch rating {
	case 1: return "★☆☆"
	case 2: return "★★☆"
	case 3: return "★★★"
	}
	return "☆☆☆"
}

draw_puzzle_select :: proc(state: ^Level_Select_State, ctx: Context) {
	scale := ctx.viewport.scale
	core.ui_draw(&state.tree, state.ix, ctx.renderer, scale)
	white := shared.Color{230, 235, 240, 255}
	mint := shared.Color{100, 220, 190, 255}
	for index in 0 ..< len(PUZZLES) {
		rect := state.tree.nodes[state.puzzle_nodes[index]].rect
		// A painter per card: its text draws the card's own variables.
		v := Painter {
			r         = ctx.renderer,
			scale     = scale,
			size      = ctx.viewport.size,
			variables = &state.variables[index],
		}
		// gp_text places a line by its centre: top + size / 2.
		gp_text(&v, PUZZLES[index].title, rect.x + 8, rect.y + 8 + 7.5, 15, mint, state.font)
		gp_text(&v, "GOAL:", rect.x + 8, rect.y + 34 + 6.5, 13, white, state.font)
		goal_buf: [algebra.LABEL_CAP]u8
		goal := puzzle_goal(PUZZLES[index], goal_buf[:])
		gp_text(&v, goal, rect.x + 54, rect.y + 34 + 6.5, 13, white, state.font)
		stars := puzzle_stars(PUZZLES[index].rating)
		gp_text(&v, stars, rect.x + rect.w - 48, rect.y + 52 + 6.5, 13, mint, state.font)
	}
}
