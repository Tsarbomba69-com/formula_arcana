package core

// Single source of truth for persisted data. Lives on the app, not in menu code.

// Value type (no slice, no allocation): bit N set == level N unlocked.
Level_Set :: bit_set[0 ..< 64;u64]

Progress :: struct {
	unlocked: Level_Set,
}

Audio_Settings :: struct {
	master_volume, music_volume, sfx_volume: f32,
	is_muted:                                bool,
}

Graphics_Settings :: struct {
	fullscreen: bool,
	resolution: [2]i32,
	vsync:      bool,
}

// The pointer's look; the art for each lives in features.CURSORS.
Cursor_Style :: enum u8 {
	System, // the OS cursor
	Crystal,
	Staff,
	Apparatus,
	Compass,
	Constellation,
	Quill,
	Rune_Arrow,
}

// How puzzle variables look: letters, or a set of icons standing for them
// (the art for each lives in features.VARIABLE_THEMES).
Variable_Theme :: enum u8 {
	Classic, // the letters themselves: x, p, q, …
	Potions,
	Crystals,
	Scrolls,
	Skulls,
	Orbs,
	Candles,
	Keys,
	Moons,
	Runes,
}

Config :: struct {
	audio:     Audio_Settings,
	graphics:  Graphics_Settings,
	cursor:    Cursor_Style,
	variables: Variable_Theme,
}

default_config :: proc() -> Config {
	return {
		audio = {master_volume = 0.8, music_volume = 0.5, sfx_volume = 1.0},
		graphics = {fullscreen = false, resolution = {1280, 720}, vsync = true},
		cursor = .Quill,
	}
}
