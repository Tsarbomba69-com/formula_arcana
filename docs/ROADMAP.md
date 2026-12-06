# Formula Arcana Roadmap

**Status:** Working draft, 2026-12-06.
**Scope:** What to build next, design ideas worth exploring, and technical risks. For how the code is organized today, see [ARCHITECTURE.md](ARCHITECTURE.md). Small housekeeping items stay in [TODO.md](TODO.md).

Items marked **(idea)** are proposals, not decisions. Everything else describes a real gap found in the current code.

## Where things stand

Every puzzle in the catalog is playable from puzzle selection, on one of two screens. ALGEBRA and ARITHMETIC puzzles open the Transformation screen: select terms or operators, see valid moves with previews, apply, undo and restart, browse the history, and watch an animation for each move kind. LOGIC puzzles open their own screen with the same frame. Both screens show the puzzle's par, have a HINT button, and name the selected part on the SCOPE line ("SCOPE: 3(x − 4) + 8", "SCOPE: p ∧ q").

The game loop around the puzzles is still a frame:

- **Puzzles:** `PUZZLES` ([puzzles.odin](../src/features/puzzles.odin)) holds 6 ALGEBRA, 5 ARITHMETIC and 7 LOGIC puzzles, grouped by category. ALGEBRA and ARITHMETIC goals are inferred by the engine; LOGIC goals are authored. Every puzzle states its par, and the tests hold each par to its solver.
- **Run loop:** solving a puzzle doesn't unlock the next one, and score and streak always stay at 0.
- **Persistence:** `Config` and `Progress` are never saved to disk.
- **Placeholder screens:** Archives, and Settings beyond the cursor and variable theme.
- **Categories:** `CATEGORIES` gives each category its own completion rules and goal form (ALGEBRA: equation → `x = k`; ARITHMETIC: expression → a single number). Every move kind also belongs to a category (`move_category`: number rules are ARITHMETIC, rules about the unknown or balancing are ALGEBRA), so a puzzle can draw on several categories' moves. Each move card names its category, and the gameplay tabs filter the valid moves by category (none active = all). LOGIC has its own engine ([src/logic](../src/logic/types.odin)) and screen. PHYSICS has no puzzles or moves yet.
- **Engine scope:** the algebra engine handles single-variable linear equations with exact rational constants, coefficients and bracket multipliers (`3/2(x − 4)`, `x = 7/2`). A puzzle's goal is inferred from its start formula (`infer_target`), never authored. `solve` finds a shortest solution over the moves the screen offers (`player_moves`); it sets par and drives hints. Products of any shape print and tokenize as they read ("2 × 3 × 4", "x × 3", "2 × (−3)"), but only `a × b` of two numbers and a coefficient times x or a bracket offer moves.

## Milestones

The order is deliberate: first finish one complete loop, then add content, then meta-progression, then polish.

### M1: Complete game loop (vertical slice)

Goal: a player can go from menu → puzzle → solved → reward → next puzzle, and come back tomorrow with progress intact.

- [ ] **Solved state flow:** a result panel (moves used, time, score), plus *Next puzzle* / *Retry* / *Back*.
- [ ] **Unlock on solve:** set the next bit in `Progress.unlocked`. Nothing writes to it today.
- [ ] **Scoring:** define the formula (see [Scoring ideas](#scoring-and-pacing)) and update `Run_Info.score` / `streak`.
- [ ] **Persistence:** save and load `Config` and `Progress` to a versioned file, through a host-side file service so `features` stays deterministic.
- [ ] **Three to five real linear puzzles** that use every current move kind, so the slice can be tuned. Mostly done: 6 ALGEBRA puzzles, and their shortest solutions use every move kind but **Swap sides** and **Commute** (Apply_Function and Associate are not offered at all).
- [x] **Delete or hide placeholder puzzles** until they have start formulas. Done: removed.

### M2: Engine breadth and content

Goal: enough mechanics and puzzles for a first campaign (about 20–30 algebra puzzles).

- [ ] **Player-chosen transformations:** only the types exist (`Transformation`, `Transform_Result`, `Function_Kind`, `Substitution` in [types.odin](../src/algebra/types.odin)); no procedure uses them, and there are no tests for them yet. Needs an `apply_transformation`, its titles and equivalence warnings, and error messages.
- [ ] **UI for free-form moves:** "multiply both sides by …", "square both sides". Show the `Equivalence` result as a warning when a move is not equivalence-preserving.
- [ ] **`Apply_Function` (Square), `Associate`:** these move kinds exist but nothing offers or animates them.
- [x] **Rational numbers:** `Divide_Both` is only offered when the division is exact. Real puzzles need fractions such as `x = 7/2`. Done: exact `Rational` constants, Divide always offered on `ax = c`.
- [ ] **Rational expressions** (after *Rational numbers*): variables and whole terms in fractions, `x/2`, `(x + 1)/2`, `3/(x + 1) = 2`. Needs a division node, excluded values (`x ≠ −1`), "multiply both sides by the denominator" moves that can introduce extraneous solutions (`Equivalence.May_Introduce_Extra_Solutions`), and a guard against cross-multiplying into `x²`. Gets its own definition.
- [x] **Solver search:** a shortest-path search over moves. Done: `algebra.solve` searches breadth-first over `player_moves`, every move some tile lists (`tile_moves`, tested against the real screen), not only the recommended ones, so par is exactly what a player can reach; a catalog test checks every ALGEBRA and ARITHMETIC puzzle solves within `ALGEBRA_MAX_MOVES`. Every puzzle states its par, checked against the solver. Left: the generator below.
- [ ] **Puzzle data out of code:** move `PUZZLES` to an asset file (ties in with the TODO item *Construct UI by asset file*). Validate every puzzle at load time: it parses, and the solver can reach the goal.
- [ ] **Difficulty curve:** an ordered campaign introducing one concept at a time: balance → combine → distribute → negative terms → fractions → variables on both sides.

### M3: Meta-progression and other categories

- [ ] **Archives:** a codex of rules the player has used, filled from the rule strings `printer.odin` already produces **(idea)**.
- [ ] **Settings:** wire `Audio_Settings` / `Graphics_Settings` to the real window and (future) audio. There is no audio system yet.
- [x] **Category tabs become real:** each category gets its own puzzle set and its own completion rules. Done: `Category` / `CATEGORIES`, `move_category`, tabs filter the valid moves. Next: only offer moves from categories the player has unlocked.
- [x] **ARITHMETIC:** order of operations, simplifying expressions with no `=` goal. Done: one-sided expressions (`parse_expression`, `rhs == NO_EXPR`) and a `Multiply_Constants` move that must come before Combine. Still missing: simplifying inside brackets, division, an animation for Multiply.
- [ ] **Galaxy select screen:** replace the card grid with a galaxy: one star cluster per category, click to zoom in, one star per puzzle. Custom-drawn like gameplay (the UI tree cannot express a camera): cluster/star positions derived from `CATEGORIES` and puzzle index, a camera tween on `Tick_Input`, star/nebula sprites through `draw_texture`, world-space hit-testing, wheel zoom, and `Go_Level_Select` carrying the cluster to return to. Constellation lines would need a `draw_line` primitive (an `ABI_VERSION` bump).
- [ ] **PHYSICS:** "solve for *a*" in `v = u + at`. Needs multi-variable support (see [technical concerns](#algebra-engine)).
- [x] **LOGIC:** boolean identities (De Morgan, implication). This is a different term language, so treat it as a separate engine, not an extension of `algebra`. Built in [src/logic](../src/logic/types.odin), test-first. Done: the term language (parsing with ASCII aliases, canonical printing with minimal brackets, truth tables, equivalence with a counterexample, and the completion and puzzle-validity rules), with a property test that printing never changes a formula. Also done: the rewrite moves. Eight laws (double negation, De Morgan, implication, contraposition, biconditional, commutation, association, distribution), each usable Forward or Backward at any subformula, with property tests that every offered move keeps the formula's meaning, can be undone, and is offered exactly when it applies. Also done: six simplifying laws with ⊤ and ⊥ (identity, domination, complement, idempotence, absorption, constant negation), each checked to make the formula smaller. They run Forward only, since their Backward direction would have to invent part of the formula, so an equivalent goal is not always reachable. Also done: LOGIC puzzles, with a shortest-path solver (`logic.solve`, breadth-first and bounded by `MAX_SEARCH_STATES`, since the search grows about five-fold per move) and a first catalog of seven puzzles (in `PUZZLES`), each with a par the tests hold the solver to. The pars were computed by an independent model of the laws. Solving a catalog puzzle takes milliseconds; a search run into its limit takes about 2 s and 40 MB, so the solver suits catalog checks and short hints, not deep searches during play. Also done: LOGIC gameplay. The session layer (formula tiles that each select a subformula, and `Logic_Workspace` with selection, moves with "add ¬¬" last, apply / undo / restart, completion and hints from the solver) and its own screen, `Logic_Gameplay_State` (tiles to click, scrolling move cards, a HINT button, the goal and par on show). LOGIC puzzles are part of `PUZZLES` and open that screen from puzzle selection. A formula is capped at `LOGIC_MAX_TILES` tiles so it always fits. The testing bot plays LOGIC too, through the same flows as algebra ([src/bot](../src/bot/bot.odin)), with LOGIC's own oracles in [logic_bot.odin](../src/bot/logic_bot.odin): it solves each puzzle along its hints, checking the par, and explores one move off that line at every state, with the same checks as for algebra plus tile selection. Also done: move animations. Every move glides its tiles; Distribution plays the Transformation screen's choreography, a card of the factor visiting each term under PASSING FACTOR, and its Backward direction (factoring) plays the same choreography mirrored. De Morgan plays it with its negation: a card of ¬ visits each term under PASSING NEGATION, then the formula cross-fades under AND BECOMES OR (or OR BECOMES AND); Backward is the mirror, GATHERING NEGATION. The SCOPE line is built from tiles as on the algebra screen (`logic/scope.odin`, sharing `subtree_has` and `subtree_span` with the highlight and the animations). Still open: choosing tiles from the keyboard (tiles are mouse-only for now). A LOGIC puzzle is an authored start and goal, checked for equivalence by `validate_puzzle`, since a formula has no single natural solved form to infer.

### M4: Polish and release

- [ ] Sound effects for moves and solves, plus music.
- [x] **Variable themes:** Settings picks how variables are drawn: Classic letters, or one of nine sprite themes (potion flasks, crystals, scrolls, skulls, orbs, candles, keys, moons, runes), shown everywhere formula text appears. Left: hand-made art to replace the generated sprites, and saving the choice to disk.
- [ ] Onboarding for the first puzzle: highlight a term, explain "select, then apply".
- [ ] Keyboard-only play: tile focus with arrow keys, apply with Confirm. The input events already exist.
- [x] Hint system. Done: HINT on both screens selects the next move of a shortest solution (its tile and card) without applying it, and the formula panel shows PAR beside STEP. The testing bot replays every puzzle by HINT and Apply and checks it is solved in exactly its par, on both screens. Left: scoring against par.
- [ ] Release builds without hot reload, tested on every target OS. Built: `./build.sh build release` links the module in (`HOT_RELOAD=false`), and CI builds, tests and uploads it on Linux, Windows and macOS, smoke-running it on Linux. Left: play the Windows and macOS builds by hand, since CI can't open a window there.
- [x] **Testing bot** (from TODO.md): an automated player that solves every puzzle through gameplay input, run in CI. Done: [src/bot](../src/bot/bot.odin), run by `./build.sh test`; `./build.sh bot` watches it play in a window. It follows the recommended path and, at every state on it, applies every move reachable from any tile (two moves deep; one for LOGIC), then replays the puzzle by HINT and Apply alone, checking general rules (`Check`): solvable, no dead ends, Apply/undo, equivalence, print/parse round trip, tile capacity, every move animates, no jump at an animation's first or last frame, balance chips merge only into a changing term, tabs filter by category, HINT readies the solver's move without applying it, and the hints solve each puzzle in exactly its par. Coverage is limited to shapes the catalog contains (e.g. no group holds three terms yet). Its first run found a dead end (x only on the right, e.g. `12 = 3x`), fixed by a new ALGEBRA move, **Swap sides** (`a = b → b = a`, offered on the `=` tile), plus a jump at the end of the Distribute and Combine/Multiply constants animations, which now cross-fade into the result.

## Game design ideas

### Core feel

- **Moves as spells (idea):** keep the arcane framing consistent. Operand chips in the balance animation read as runes being placed on both sides of the scale, and the `=` pulses as the "balance" of the equation. Extend that language to the other animations and to sound.
- **Mistakes are lessons, not walls (idea):** once free-form transformations exist, allow non-equivalent moves (multiply by 0, squaring). Show the consequence ("this lost information", "check for extra roots") instead of blocking the move. Undo is already cheap.
- **Every move is visible:** each move kind should have an animation that explains *why* the result looks the way it does. Commute, distribute, combine and balance already do, and LOGIC's Distribution and De Morgan use the same card choreography both ways; the other LOGIC laws only glide, and future kinds should meet the same bar.

### Scoring and pacing

- **Par score (idea):** par = the solver's shortest move count (now shown on both screens; nothing scores against it yet). Score rewards solving at or under par, plus a smaller bonus for time. The timer counts up and is a stat, not a countdown, so as not to punish thinking.
- **Streak (idea):** consecutive puzzles solved at par or better.
- **Stars (idea):** 1 star for solving, 2 for par, 3 for par without hints or undo.

### Puzzle types (ideas)

| Type | Rule | Teaches |
| --- | --- | --- |
| Isolate | Reach `x = k` | Core solving |
| Prove | Turn the left side into the right side using identity moves only | Equivalence, identities |
| Restricted | A move kind is forbidden or limited ("no Distribute") | Alternative paths |
| Budget | Solve in at most N moves | Planning |
| Repair | Starts from a broken derivation; find the invalid step | Equivalence checks |

### Content generation (idea)

Generate puzzles backward: start from `x = k` and apply random inverse moves, then use the solver (it exists now, for both engines) to measure difficulty (shortest-path length and number of move kinds used). That gives a daily puzzle and endless practice without hand-authoring.

## Technical concerns

### Algebra engine

- **Fixed capacities:** `MAX_TOKENS = 24`, `MAX_NODES = 64`, `MAX_MOVES = 8`, `MAX_TERMS = 16`, `MAX_HISTORY = 16`. A two-sided equation with a few grouped terms gets close to 24 tokens. Overflow needs a defined player-facing behavior (refuse the move with a message), and capacities should be checked when puzzles are loaded.
- **Arithmetic:** constants are exact `Rational` values (`i64` numerator and denominator), and every move's arithmetic is checked: a move that would overflow is not offered. Coefficients may be fractions too; a fractional coefficient is cleared by multiplying by its reciprocal. Variables inside a denominator wait for *Rational expressions*.
- **Single-variable assumption:** `alg_all_moves`, `alg_analyze` and `infer_target` bail out when they see a second variable letter. PHYSICS and any "solve for" puzzle need this lifted.
- **Recommender vs. legality:** `alg_all_moves` answers "what do we suggest?". Contextual balance and commute moves are patched in separately, and `apply_move` accepts all three. What a player can actually do is now written down in one place, `tile_moves` (tested against the screen), and the solver searches exactly that. The player-chosen transformation API should still become the single legality check, so the recommender only does recommending.

### Gameplay code

- **File size:** animation preparation and drawing moved out into `gameplay_animation.odin` (~820 lines) and `gameplay_animation_view.odin` (~1,180 lines), leaving `gameplay_state.odin` at ~410 and `gameplay_view.odin` at ~800. The animation view is now the one to watch. On the LOGIC side, `logic_gameplay_view.odin` (~640) and `logic_animation.odin` (~460) are growing with each choreography.
- **Animation provenance:** swap and balance animations rebuild token correspondences by diffing token lists, while magnet uses `move_animation_map` from `algebra`. Diffing is fragile with repeated tokens (`x + x`, two `2`s). The long-term fix is for `apply_move` to return token provenance (source token → result token) for every move kind, so the view never guesses.
- **Hardcoded layout:** panel geometry is fixed constants in `gameplay_layout.odin`. That's fine for now, but it blocks the *UI by asset file* TODO and arbitrary aspect ratios.

### Platform and hot reload

- **Thin snapshot:** it keeps only the screen category, so a hot reload during gameplay drops the current puzzle and history. Extending the snapshot to puzzle index plus move history would make iterating on animations much faster.
- **No resource release:** textures and fonts loaded through host callbacks are never released. Repeated screen entry may accumulate them (see [hot-reload.md](hot-reload.md) §13).
- **No file service:** persistence (M1) needs a host callback, an ABI addition, which means an `ABI_VERSION` bump.
- **No audio:** neither the host nor the ABI has audio. Design the service before M3/M4 work starts.

### Testing

- Animation correctness is only checked at the preparation level (token mappings), not frame by frame. A small set of "golden" frame captures at fixed progress values would catch visual regressions.
- The solver is the oracle for puzzle validity: every shipped ALGEBRA and ARITHMETIC puzzle is solvable within `ALGEBRA_MAX_MOVES` ([workspace_test.odin](../src/features/workspace_test.odin)). It does not yet check token capacity along the way.
- The testing bot (M4) is the end-to-end check that every puzzle can be completed through real input, along the recommended moves and along the hints.
- The bot's print/parse round trip only sees shapes the catalog reaches, which is how chained products printed wrong ("2 × 3 × 4" as "2 × 34") without a failure. A property test that prints random trees, of every product shape and sign, and reparses them would close that gap; today a fixed table in `printer_test.odin` covers the known shapes.

## Open questions

1. Should the timer ever matter for the score, or stay purely informational?
2. ~~Is LOGIC worth a second engine?~~ Decided: yes. It is built as its own engine and screen.
3. Hand-authored campaign, generated puzzles, or both (campaign for teaching, generator for practice)?
4. Should non-equivalent moves be allowed at all, or only in a dedicated "Repair" puzzle type?
