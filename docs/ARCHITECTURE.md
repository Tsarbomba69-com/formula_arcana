# Formula Arcana Architecture

**Status:** Describes the current implementation, including unfinished work; it is not a target-state specification.  
**Scope:** Runtime lifecycle, package responsibilities, module boundary, and contributor guidance.

## Overview

Formula Arcana is an Odin game application using Raylib for its window and drawing backend. A stable host process owns the window, platform services, renderer, event polling, and frame loop. Game logic is loaded from a dynamically linked module and can be replaced during development without restarting the host.

The current codebase contains an interactive main menu, a puzzle-selection flow, and two gameplay screens: the Transformation screen for ALGEBRA and ARITHMETIC puzzles, backed by the algebra engine, and the LOGIC screen, backed by a separate propositional-logic engine. Both show the puzzle's par and offer a HINT from their engine's solver. A testing bot plays every puzzle through real input. Archives is a placeholder; Settings currently offers only the cursor choice. Player-chosen transformations exist only as algebra types; see [Current implementation status](#current-implementation-status).

## Quick orientation

| Concern | Current location | Responsibility |
| --- | --- | --- |
| Host process and frame loop | `src/main.odin` | Window lifetime, host services, event translation, update/draw calls, reload polling |
| Module implementation | `src/game_module/module.odin` | Module state, screen composition, ABI callbacks, snapshot serialization |
| Screen flow and UI | `src/features/` | Screen state, navigation, menu, puzzle selection, the two gameplay screens and their animations, par and hints |
| Equation engine | `src/algebra/` | Parsing, tokenizing, move recommendation, the moves each tile offers, rewriting, equivalence, shortest-solution search |
| Logic engine | `src/logic/` | Propositional formulas: parsing, printing, truth tables, laws as moves, formula tiles, shortest-solution search |
| Engine utilities | `src/engine/` | What the term engines share: the bounded text `Writer` and `LABEL_CAP`, and the bounded breadth-first search bookkeeping with the `Solution` result |
| Testing bot | `src/bot/` | Plays every puzzle through gameplay input and checks general rules on every move; `headed/` watches it in a window |
| Reusable application/UI foundations | `src/core/` | Events, navigation, configuration/progress values, UI tree and drawing |
| ABI and reload loader | `src/hot_reload/` | ABI declarations, dynamic library lifecycle, source watcher |
| Raylib integration | `src/platform/` | Window, renderer, texture and font managers |
| Backend-neutral contracts | `src/shared/` | Renderer, geometry, input and resource-ID values |
| Build and tests | `build.sh` | Format, build, module, run, test, bot, and clean commands (see [Build and test commands](#build-and-test-commands)) |
| Reload design details | `docs/hot-reload.md` | Detailed ABI, transaction, snapshot, and failure-handling notes |

## Runtime and frame flow

The host opens the window and initializes host-owned services before loading the first module. On each loop iteration it clears temporary allocations, collects and translates platform events, updates the active module, draws it inside a renderer frame, and then checks for a completed development build/reload request.

```mermaid
flowchart TD
    Start[Open window and initialize host services] --> Load[Load and initialize initial module]
    Load --> Poll[Poll platform events]
    Poll --> Translate[Translate events to ABI records]
    Translate --> Update[Call active module update]
    Update --> Begin[Begin renderer frame and clear]
    Begin --> Draw[Call active module draw]
    Draw --> End[End renderer frame]
    End --> Watch[Poll watcher and build if needed]
    Watch --> Candidate{Candidate build succeeded?}
    Candidate -->|No change or failure| Poll
    Candidate -->|Yes| Replace[Snapshot, validate, initialize, activate candidate]
    Replace --> Poll
```

The update callback has no separate delta-time argument; frame time is delivered as an `EVENT_TICK_INPUT` record (`dt` field) alongside the other events in the flat array of ABI event records. Gameplay uses it for the clock and formula animations. The host tracks window dimensions from resize events and supplies the current dimensions when initializing a replacement module.

## Packages and responsibilities

Odin treats each directory as a package. The layout below describes current code, not a requirement to create a package for every feature.

```text
src/
├── main.odin                 # Stable process, window/frame loop, host services
├── game_module/              # Reloadable module implementation
├── core/                     # UI foundations, navigation, events, config/progress
├── features/                 # Screen flow and game-facing feature code
├── algebra/                  # Equation engine (no UI, no host dependencies)
├── logic/                    # Propositional-logic engine behind the LOGIC screen
├── engine/                   # Writer and bounded search shared by the engines
├── bot/                      # Testing bot (headless tests; headed/ shows it in a window)
├── hot_reload/               # ABI, loader, and development source watcher
├── platform/                 # Raylib window, renderer, texture/font managers
└── shared/                   # Backend-neutral contracts and value types
```

### Host: `src/main.odin`

The host remains loaded for the process lifetime. It owns the Raylib window, renderer, texture and font managers, event collection, and development reloader. It translates platform events into `Hot_Event` values, calls module update and draw callbacks, and invokes reload processing after the draw callback and renderer frame have completed.

Host callbacks expose logging, resource loading, text measurement, and drawing. The module calls them through the ABI; game code does not call Raylib directly.

### Reloadable module: `src/game_module/`

`module.odin` (package `game_module`) builds the API table of initialize, update, draw, snapshot, and shutdown callbacks in `api()`, and exports it as `game_module_api_v1` for the hot-reloading debug host. A release build imports the package and calls `api()` directly (see [Release builds](#release-builds)). `module_test.odin` drives the module through that table with a fake host. The module owns `Game_State`, including feature context and active screen state. It adapts the shared renderer and asset-loading calls to host callbacks.

### Features: `src/features/`

`screens.odin` defines the active screen union and routes screen entry, update, resize, and drawing. `main_menu.odin` implements the menu; `puzzle_selection.odin` implements the puzzle-selection screen; `settings.odin` implements the settings screen (the cursor and variable-theme pickers). Archives is a placeholder screen in `screens.odin`.

Both puzzle screens are built on a shared frame:

| File | Responsibility |
| --- | --- |
| `screen_frame.odin` | `Screen_Frame`, embedded by both screen states (`using frame`): puzzle and run, clock and pause, fit to the window, the UI tree with its move cards and five buttons, the moves and history scroll, fonts and background; `Screen_Action`, the node tags. Mechanics only (`begin_screen_layout`, `add_screen_buttons`, `add_screen_cards`, `scroll_screen_panels`, `track_screen_pointer`, `tick_screen_clock`); each screen decides when they apply and what an activated node does |
| `screen_frame_view.odin` | What both screens draw around their panels, from the frame alone: background, header, stats bar (`draw_screen_chrome`) and the pause veil (`draw_screen_pause`) |
| `painter.odin` | `Painter` (renderer and scale; drawing works in design units), the palette and the drawing primitives (`gp_text`, `gp_fit`, `gp_box`, clips, scrollbars) |

The Transformation screen (ALGEBRA and ARITHMETIC) is split by concern:

| File | Responsibility |
| --- | --- |
| `workspace.odin` | Puzzle session: start formula (equation or expression) and its engine-inferred target, par, move history, term/operator selection, valid moves for the current scope, hints (`workspace_hint`, `workspace_take_hint`), undo/restart |
| `gameplay_state.odin` | Screen state, input handling, apply/undo/restart/hint, the SCOPE text (`gp_scope_text`) |
| `gameplay_view.odin` | Drawing panels, formula tiles, preview, history, STEP and PAR (`Gp_View`: the painter plus this screen's state) |
| `gameplay_animation.odin` | Animation payload types, playback (forward/rewind) timing, and the per-move preparers |
| `gameplay_animation_view.odin` | Drawing each animation payload and the rewind overlay |
| `puzzles.odin` | Categories (`CATEGORIES`: completion rules, goal form), the puzzle catalog (`PUZZLES`, grouped by category, each with its par), `ALGEBRA_MAX_MOVES`, and the HUD run info derived from progress |
| `gameplay_layout.odin` | Fixed panel and formula-tile geometry, shared by both screens (including the HINT button and scrolling a card into view) |
| `hud.odin` | Round, score, streak, and clock formatting |
| `math_text.odin` | Stacked fractions in formula text, and `.Icon` pieces that draw a variable as its theme's sprite |
| `variables.odin` | Variable themes: `VARIABLE_THEMES` (label and six sprite paths per `core.Variable_Theme`), `Variable_Icons` (loaded textures plus the puzzle's letters in alphabetical order), and `variable_icon_at`, which finds a lone lowercase puzzle letter in text. The painter (`Painter.variables`) draws and measures through it |

The LOGIC screen uses the same frame, painter and panel geometry:

| File | Responsibility |
| --- | --- |
| `logic_workspace.odin` | LOGIC puzzle session: authored start and goal, par, selection (always the whole formula or a part), moves for the selection, hints, undo/restart, a tile cap |
| `logic_gameplay.odin` | Screen state, input, apply/undo/restart/hint, layout, the SCOPE text (`lg_scope_text`) |
| `logic_gameplay_view.odin` | Drawing the LOGIC panels, tiles and move animations |
| `logic_animation.odin` | Move, undo and restart animations as pure data (`logic_animation_frame`): tiles glide to their new places, except Distribution and De Morgan: forward Distribution passes its factor to each term like the Transformation screen's Distribute, forward De Morgan passes its ¬ the same way (PASSING NEGATION, then AND BECOMES OR), and each law's backward direction plays its choreography mirrored |
| `logic_puzzles.odin` | Parsing a LOGIC puzzle and its move cap (`LOGIC_MAX_MOVES`) |

`screens.odin` sends a puzzle whose category authors its goal (`goal_is_authored`, LOGIC) to the LOGIC screen and every other puzzle to the Transformation screen.

Applying a move starts a short, non-interactive formula animation whose payload depends on the move kind. `gameplay_move_animation` picks the preparer; every preparer has the shape `(source, result, move) -> (payload, duration, ok)` and builds its payload from the source and result token lists. Drawing is in `gameplay_animation_view.odin`. Undo replays the same animation backwards (`Gameplay_Playback.Rewind`), so every move animation is reversible without extra code:

| Move kind | Payload | What the player sees |
| --- | --- | --- |
| Distribute | `Gameplay_Distribution_Animation` | The multiplier visits each term inside the brackets |
| Combine constants / like terms | `Gameplay_Magnet_Animation` | Like terms are pulled into the combined term |
| Add / subtract to both sides | `Gameplay_Balance_Animation` | An operand chip drops on each side, cancels the target term (or merges into a like term), then unchanged tokens glide into the simplified result |
| Divide / multiply both sides (`ax = c`) | `Gameplay_Scale_Animation` | A `÷a` / `×k` chip clears the coefficient on the left and turns `c` into the new value on the right |
| Commute | `Gameplay_Swap_Animation` | Two adjacent terms orbit into each other's slot; signs travel with their terms |

If preparation cannot match the tokens, no animation plays and the result appears immediately. Animations are presentation-only: the workspace already holds the result when the animation starts.

Keep screen-specific state and behavior together in this package. A domain concept may start in the existing package; add a separate feature package only when the code's cohesion and dependencies justify it.

### Algebra: `src/algebra/`

The algebra package is the equation engine. It has no UI or host dependencies and is tested on its own. `types.odin` holds the fixed-capacity expression tree (`Equation`, `Expr_Id`) and move types; `parser.odin` and `lexer.odin` convert text to equations and equations to display tokens; `analyze.odin` classifies additive terms and builds token-level animation provenance; `strategy.odin` recommends moves (`valid_moves`), says what the screen lists for each tile (`tile_moves`), and lists every move a player can make (`player_moves`, the union over tiles); `rewrite.odin` applies them (`apply_move`); `scope.odin` prints what a tile selects (`term_span`, `operation_span`, `format_tokens`) for the screen's SCOPE line; `equivalence.odin`, `solver.odin`, and `printer.odin` cover equivalence metadata, solved-state detection with a breadth-first shortest-solution search (`solve`), and player-facing descriptions.

`solve` searches exactly `player_moves`, so par and hints never rely on a move the screen doesn't offer; a features test checks that selecting each tile lists exactly `tile_moves`. `player_moves` works a state's moves out once and derives every tile's list from them, performs each move it lists once (the balance moves operator tiles anchor are checked there, not per tile), and `solve` takes each move's result from that listing instead of applying it again; tests hold both to this by counting `alg_all_moves` and `alg_perform` calls. Applying a move never changes the equation it is applied to, so one equation can take several moves in turn.

Balance moves return a simplified result but deliberately keep the operation explicit when simplifying would finish the solve in the same step.

### Logic: `src/logic/`

The logic package is a second, independent engine for propositional formulas (∧ ∨ ¬ → ↔ ⊤ ⊥). It has no UI or host dependencies. It parses (with ASCII aliases) and prints canonically, compares meanings by truth table, offers laws as moves at any subformula (`valid_moves`, `apply_move`), splits a formula into tiles that each select a subformula (`formula_tiles`), prints what a tile selects for the SCOPE line (`scope.odin`: `part_span`, `format_tiles`, as in algebra, on top of the subtree helpers `subtree_has` and `subtree_span` the screen and animations share), and finds shortest solutions (`solve`, bounded by `MAX_SEARCH_STATES`) for par and hints. A LOGIC goal is authored, since a formula has no single solved form to infer.

### Engine utilities: `src/engine/`

What the term engines share, so a third engine (PHYSICS) starts from one copy. `text.odin`: `Writer`, which writes a piece whole or not at all and stops at the first piece that does not fit (so text is never cut inside a character; `overflow` says so), `write_spaced` (the operator spacing both SCOPE printers use), and `LABEL_CAP`, which each engine re-exports. `search.odin`: `Search($Move)`, the bookkeeping of a bounded breadth-first search (a string arena of canonical state keys, the seen set, parent links and depth, the state limit, the path back), and the result type `Solution($Move)` with `Solve_Status`, which each engine names as its own `Solution`. Each engine still runs its own loop over its own state: algebra keeps the current layer of whole equations, so its moves replay exactly; logic keeps only the keys, re-parses each state to expand it, and carries each move's node over by its path from the root when it rebuilds the solution. The span-finding halves of the two `scope.odin` files stay apart, since one walks tokens with signs and bracket depth and the other walks a formula tree.

### Testing bot: `src/bot/`

The bot plays every catalog puzzle through gameplay input only (clicks, keys, frame ticks) against a capture renderer, on the screen the puzzle opens. It follows the recommended moves (LOGIC: the hints), explores every move a tile offers a few moves off that line, and on the Transformation screen replays each puzzle by HINT and Apply alone. Every move is checked against general rules (`Check` in [bot.odin](../src/bot/bot.odin)). `headed/` runs the same bot in a window.

Both screens are played by the same flows; only what each engine knows is per screen:

| File | Contents |
| ------ | ---------- |
| `screen.odin` | The screen layer: input (click, key, tick, wheel, settle) and what the bot reads (formula, step, moves, history, animation, hint), each dispatching on `Bot_Screen` and going through the shared `Screen_Frame`; copies on the heap (`bot_clone`, `bot_release`, `bot_adopt`) |
| `bot.odin` | `Check` and `Report`, the watcher, the capture renderer, and the shared flows: checking a move (Apply, the engine's result, animation edges, undo), exploring off the line, playing by HINT, the finish and par checks, and the entry points |
| `algebra_bot.odin` | The Transformation screen's own oracles: the category tabs, the inferred answer kept, the balance chip's merge target, the tile HINT selects, and the recommended line |
| `logic_bot.odin` | The LOGIC screen's own oracles: tile selection, meaning kept against the goal, the law in history and the banner |

### Core: `src/core/`

Core contains reusable foundations: the bounded event channel, navigation values, configuration and progress data, the generic UI tree/layout implementation, and UI drawing helpers. Use it for mechanisms that are genuinely shared, rather than as a default home for feature-specific rules.

### Platform: `src/platform/`

Platform wraps Raylib window operations, rendering, and texture/font loading. It implements the backend-neutral renderer contract. Window, renderer, and resource managers remain host-owned across game-module reloads.

### Shared: `src/shared/`

Shared defines backend-neutral values and contracts used across package boundaries: vectors, rectangles, viewport scaling, input event values, resource IDs, colors, and the renderer procedure table. Keep this layer small and independent of Raylib and feature-specific state.

### Cursor

The game draws its own pointer (`src/features/cursor.odin`): a sprite from `assets/cursors/`, drawn by the module after the active screen, while the host hides the OS cursor through the optional `set_cursor_visible` ABI callback. Each style is one `CURSORS` entry (image path, hotspot as a fraction of the image, drawn size in design units) keyed by `core.Cursor_Style`. The default is the quill. The Settings screen picks a style from a button per style, each showing its sprite; the choice applies at once, because the module reads `Settings_State.cursor` after every update (`dispatch` in `module.odin`). **F2** cycles the styles anywhere in-game and briefly shows the style's name, and on the Settings screen the picker follows it. The cursor falls back to the OS cursor when a sprite fails to load, when the style is `System`, or when the host predates the callback. `scripts/make_cursors.py` regenerates the prototype sprites; hand-made PNGs can replace them directly.

Variable themes (`src/features/variables.odin`) replace a puzzle's variable letters with sprites from `assets/variables/<theme>_<1..6>.png`, everywhere formula text is drawn: both gameplay screens, move cards and previews, history, and the puzzle-selection cards. Each puzzle's letters take icons in alphabetical order (ALGEBRA has one variable; LOGIC uses the letters of start and goal together), and each of the six slots is a different object in its own colour. A letter is a variable only when it stands alone: not next to another letter or an apostrophe. `Classic` keeps the letters, and so does any theme whose sprites fail to load or a host without an asset loader (the bot and headless tests). Settings picks the theme from a row of buttons with previews; the module applies `settings_variables` after every update, as it does the cursor. `scripts/make_variable_icons.py` regenerates the sprites from the shape toolkit in `make_cursors.py` (`--preview <png>` writes a contact sheet).

### Assets and build

`assets/` contains the menu background image, the UI, display, monospace, and math fonts, and the cursor sprites (`assets/cursors/`). `build.sh` provides `format`, `build`, `module`, `run`, `test`, `bot`, and `clean` commands; build artifacts go under `bin/`. `build debug` builds the host and the hot-reload module; `build release` builds the host with the module linked in (no hot reload). The test command runs the package suites with the vet flags used by the build, and checks that the host compiles in both modes.

## Dependency direction

The current practical dependency boundaries are:

- `features` depends on `core`, `shared`, `algebra`, and `logic`, and names engine symbols fully qualified (`algebra.Equation`, `logic.apply_move`).
- `algebra` and `logic` depend only on `engine` and Odin's standard library, and not on each other. `engine` depends only on the standard library.
- `bot` depends on `features`, `algebra`, `logic`, `core`, and `shared`; nothing depends on it.
- `core` uses `shared` values and renderer contracts where needed.
- `platform` implements shared renderer/resource behavior using Raylib.
- `game_module` composes `core`, `features`, `shared`, and the ABI definitions.
- `main` composes host-side `core`, `platform`, `shared`, and `hot_reload`.
- `hot_reload/api.odin` stays independent of game packages so the ABI remains explicit and small.

```mermaid
flowchart TB
    %% Styling
    classDef host fill:#1e293b,stroke:#38bdf8,stroke-width:2px,color:#f8fafc
    classDef boundary fill:#451a03,stroke:#f59e0b,stroke-width:2px,stroke-dasharray: 5 5,color:#fef3c7
    classDef module fill:#1e1b4b,stroke:#818cf8,stroke-width:2px,color:#f8fafc
    classDef shared fill:#064e3b,stroke:#34d399,stroke-width:2px,color:#ecfdf5

    %% Top: Host Process Layer (Process Lifetime)
    subgraph HostProcess ["HOST PROCESS (Process Lifetime — Persistent)"]
        direction TB
        Main["<b>src/main.odin</b><br/>Frame Loop, Event Translation, Host Services"]:::host
        
        subgraph HostSubsystems ["Host-Owned Subsystems"]
            direction LR
            Platform["<b>src/platform/</b><br/>Raylib Window, Renderer,<br/>Texture & Font Managers"]:::host
            ReloadLoader["<b>src/hot_reload/</b> (Loader & Watcher)<br/>Dynamic Library Lifecycle, Source Polling"]:::host
        end

        Main --> Platform
        Main --> ReloadLoader
    end

    %% Middle: C ABI Boundary
    subgraph ABIBoundary ["C ABI BOUNDARY (Version 1 — Value/Pointer Contract)"]
        direction LR
        API["<b>src/hot_reload/api.odin</b><br/>game_module_api_v1 (init, update, draw, snapshot, shutdown)<br/>Host Callback Table & Flat Hot_Event Records"]:::boundary
    end

    %% Bottom: Reloadable Module Layer (Swappable)
    subgraph GuestModule ["RELOADABLE GAME MODULE (Dynamic Library — Swappable)"]
        direction TB
        GameMod["<b>src/game_module/module.odin</b><br/>Module Lifecycle, Game_State, Snapshot Serialization"]:::module
        Features["<b>src/features/</b><br/>Screens (Menu, Puzzle Select, Transformation, LOGIC)"]:::module
        Algebra["<b>src/algebra/</b><br/>Equation Engine (Parse, Moves, Rewrite, Solve)"]:::module
        Logic["<b>src/logic/</b><br/>Logic Engine (Parse, Laws, Tiles, Solve)"]:::module
        Core["<b>src/core/</b><br/>UI Tree/Layout, Bounded Event Channel, Navigation, Config"]:::module

        GameMod --> Features
        GameMod --> Core
        Features --> Core
        Features --> Algebra
        Features --> Logic
    end

    %% Foundation: Backend-Neutral Contracts
    subgraph Foundation ["FOUNDATION LAYER (Backend-Neutral & Dependency-Free)"]
        Shared["<b>src/shared/</b><br/>Renderer Procedure Table, Geometry, Input Values, Resource IDs"]:::shared
    end

    %% Cross-Boundary & Foundation Wiring
    ReloadLoader <==>|"Loads / Snapshots / Swaps"| API
    Main -.->|"Passes Host Callbacks & Events"| API
    API <==>|"Implements & Invokes"| GameMod

    Platform -->|"Implements"| Shared
    Main -->|"Uses"| Shared
    Core -->|"Uses"| Shared
    Features -->|"Uses"| Shared
    GameMod -->|"Adapts"| Shared
```

### Where should a change go?

| Change | Likely location | Guideline |
| --- | --- | --- |
| New screen or screen-specific rules | `src/features/` | Keep its state, update, and drawing logic with the feature/screen flow. |
| Equation rules, new move kinds, parsing or printing | `src/algebra/` | Keep it UI-free; expose results as values the gameplay screen can display. A move a tile should offer belongs in `tile_moves`' sources, or the solver won't use it. |
| Logic laws, formula syntax | `src/logic/` | Keep it UI-free and independent of `algebra`. |
| New puzzle | `PUZZLES` in `src/features/puzzles.odin` | State its par; the tests check it against the solver, and the bot plays it. |
| New move animation | `src/features/gameplay_animation.odin` + `gameplay_animation_view.odin` | Add a payload to `Gameplay_Animation_Payload`, a `gameplay_prepare_*` with the common shape, a case in `gameplay_move_animation`, and a draw proc. |
| Generic UI tree/layout behavior reused by screens | `src/core/` | Keep reusable UI foundations independent of a particular screen. |
| Raylib window, drawing, or resource-manager implementation | `src/platform/` | Keep backend-specific calls at the platform edge. |
| Backend-neutral renderer contract or shared value type | `src/shared/` | Add only values/contracts needed across package boundaries. |
| ABI field, callback, or event record | `src/hot_reload/api.odin` | Preserve fixed layout and update/validate compatibility deliberately. |
| Host reload policy or dynamic-library handling | `src/hot_reload/` | Keep process-lifetime loading policy out of game feature code. |
| Host frame-loop or service wiring | `src/main.odin` | Keep window, callback table, and orchestration host-owned. |

## Module boundary and ownership

The host/module boundary is a C ABI boundary, not an ordinary Odin package interface. `src/hot_reload/api.odin` defines the ABI (currently `ABI_VERSION :: 3`; the entry point keeps the name `game_module_api_v1`), fixed-width fields, raw pointers, C strings, flat event records, and callback tables. Do not pass Odin-managed strings, slices, unions, maps, allocators, or game structs across this boundary. Host and module must agree on target, calling convention, integer widths, field layout, and ownership rules.

| Resource or state | Owner | Lifetime and rule |
| --- | --- | --- |
| Window, event polling, renderer, texture/font managers | Host | Process lifetime; a module must not destroy them. |
| Active module handle, API table, and callbacks | Host loader | Until that module is shut down and unloaded; never call a module callback after unload. |
| Game/screen state and module allocations | Active module | Released by that module's shutdown callback before unload. |
| Host callback table and `user_data` | Host | Valid while the module is active, per the API contract. |
| Snapshot bytes during replacement | Host | Temporary host-owned copy; opaque to the host and copied before unloading the old module. |
| Texture/font resources created through host callbacks | Host managers | Survive module replacement; current ABI does not expose a corresponding release callback. |

### Snapshot format currently implemented

The module snapshot is serialized data, not a raw copy of `Game_State`. The current format is four `u32` words (16 bytes): a module state version, a screen-category value, the cursor style, and the variable theme. Version 1 preserves the active screen category, cursor style and variable theme only (the LOGIC screen is saved as puzzle selection, since no puzzle index is kept); a snapshot from before the cursor existed stops after 8 bytes and the cursor falls back to its default, and one from before variable themes stops after 12 bytes and the theme falls back to Classic. Focus, pending settings, and other screen-local state are recreated from defaults.

The host queries the required size, allocates a host-owned buffer, asks the module to write it, and verifies the byte count. The loader rejects snapshot creation failures and snapshots larger than 16 MiB. The module currently initializes to the main menu if the snapshot is absent, shorter than 8 bytes, or has an unrecognized version; it does not implement a general migration system. Update this document and tests if the format or fallback behavior changes.

## Development reload and failure behavior

In the development workflow, the watcher polls source inputs, coalesces changes with a debounce, and runs `bash build.sh module`. A successful build writes a candidate shared library. The loader snapshots the active module, copies the candidate to a unique active filename, loads and validates the API version/table/callbacks, and initializes the candidate from the snapshot. Only after initialization succeeds does it switch active modules, shut down the old module, and unload it. The host executable and platform layer are not hot-reloaded.

### Release builds

`./build.sh build release` defines `HOT_RELOAD=false`. The host ([main.odin](../src/main.odin)) then links `game_module` in and starts it with `game_module.api()`: there is no shared library, file watcher, or build step at run time, and the release folder is just the executable and `assets/`. It changes its working directory to the executable's folder first, so the game finds its assets wherever it is started from. Both builds go through the same API table, so the release game runs the code the debug game and the tests exercise. Imports can't be made conditional in Odin, so the debug host links an unused copy of `game_module` too. That is harmless because the executable exports no dynamic symbols, so the copy can't shadow the reloaded library's. CI builds and tests on Linux, Windows, and macOS, smoke-runs the release game on Linux under a virtual display, and uploads each release folder as a build artifact.

Reload operations and module callbacks currently run synchronously through the host's main loop. Do not unload a module while one of its callbacks is running. If module code ever starts worker threads, those threads must be stopped and joined before shutdown/unload; the current ABI provides no thread-lifecycle mechanism.

| Failure | Current behavior |
| --- | --- |
| Build fails or candidate cannot be staged/loaded | Keep the current module active and report the failure. |
| Export, ABI version, table size, or required callback is invalid | Reject and unload the candidate; keep the current module active. |
| Snapshot creation fails or exceeds the loader limit | Abort replacement; keep the current module active. |
| Candidate initialization returns nil | Reject candidate; keep the current module active. |
| Candidate crashes inside a callback | Not recoverable by the in-process reload transaction. |
| Host resource is loaded during candidate initialization | The old module remains active on failure, but the current resource API has no rollback/release callback; avoid assuming such side effects are rolled back. |

The loader's rollback guarantee concerns which module remains active. It does not imply transactional rollback of host-service side effects performed during candidate initialization. In particular, asset loads can affect host-owned managers. Avoid relying on candidate initialization to make irreversible host-side changes until the host API provides a staging or cleanup mechanism.

## Current implementation status

### Implemented

- Stable host owns the window, platform event polling, renderer, resource managers, and frame loop.
- Versioned module API and host-service API are in place.
- Module update/draw calls and flat event translation are wired through the ABI.
- Development watcher builds a candidate and the loader validates and activates it while retaining the previous module on reported pre-activation failures.
- Main menu, puzzle-selection flow, core UI foundations, and package tests exist.
- Transformation screen: term and operator selection, recommended and contextual moves with previews, category tabs, apply/undo/restart, transformation history, clock/pause, solved-state detection, per-move formula animations, PAR, and HINT.
- LOGIC screen: formula tiles that select a subformula, law cards, apply/undo/restart with move, rewind and restart animations, history, clock/pause, PAR, and HINT.
- Algebra engine: parsing, tokenizing, Distribute, Combine constants/like terms, Multiply constants, Add/Subtract to both sides, Divide/Multiply both sides, Swap sides, Commute, equivalence metadata, and a shortest-solution solver over the moves the screen offers.
- Logic engine: parsing and printing, truth-table equivalence, fourteen laws as moves, formula tiles, and a shortest-solution solver.
- Testing bot: plays every puzzle on its screen through input, including a replay by HINT that checks par.

### Partial or placeholder

- Level Select is implemented as a puzzle-selection screen, but should not be read as a complete campaign/progression system.
- Archives renders a placeholder and returns to the menu. Settings offers the cursor style and the variable theme, and the choices are not saved to disk: it lasts for the session and survives hot reload through the module snapshot. Audio and graphics settings are not wired through the screen.
- Player-chosen transformations exist only as types (`Transformation`, `Transform_Result`, `Function_Kind`, `Substitution` in `src/algebra/types.odin`); no procedure uses them yet. Gameplay offers only what tiles list: the recommender's moves plus contextual balance, commute, and swap-sides moves. `Apply_Function` and `Associate` are move kinds nothing offers.
- LOGIC tiles are mouse-only; there is no keyboard tile selection yet.
- Par is shown, but nothing scores against it.
- Snapshot persistence currently covers only the screen category, cursor style and variable theme, not full screen state or game progress.
- Texture/font manager lifetime is host-wide, and the current ABI has no module-facing resource-release callback.

### Current limits

- The input surface currently covers mouse position, button edges/held state, and wheel; window resize; frame ticks; and navigation keys (up/down/left/right, confirm, back, undo, pause).
- The renderer exposes text drawing and measurement, filled/outlined rectangles, textures, and rectangular clipping; it is not a general scene renderer.
- Frame time arrives only as a tick event, not as an update parameter.
- Hot reload requires compatible host/module targets and ABI layouts; it is a development workflow, not a general plugin compatibility promise.

## Build and test commands

Run from the repository root:

```sh
./build.sh format
./build.sh build          # debug by default
./build.sh build release
./build.sh run            # debug by default
./build.sh test
./build.sh bot            # watch the testing bot play (--help for options)
./build.sh clean
```

`./build.sh test` runs the test suites of `src/core`, `src/features`, `src/algebra`, `src/logic`, `src/hot_reload` (ABI layout), `src/bot`, and `src/game_module`, checks that the headed bot compiles, and checks that the host compiles in both debug and release modes. The bot (`src/bot`) plays every catalog puzzle through gameplay input against a capture renderer and checks general rules on every move (see `Check` in [bot.odin](../src/bot/bot.odin)); a failure prints the rule, the puzzle and the moves that led there. `./build.sh bot` runs the same bot headed, in a window ([src/bot/headed](../src/bot/headed/main.odin)): it plays in real time with a visible cursor and flashes (and pauses on) each violation, for judging animations by eye. `--cursor NAME` draws its pointer with one of the game's cursor sprites, and `--cycle-cursors [S]` switches sprite every S seconds, for comparing cursor styles in play; `./build.sh test` only checks that it compiles. The platform layer and the reload transaction have no tests, so reload behavior also needs runtime/manual validation.

## Maintaining this document

When changing package ownership, the ABI, snapshot format/fallback, event surface, frame order, build workflow, or feature completion status, update this document and the relevant tests. Keep implementation facts separate from design intentions, and link to `docs/hot-reload.md` for detailed reload protocol changes.
