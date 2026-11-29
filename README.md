# Eva Creator

Visual branching narrative editor, live in-memory simulator, graph validator, and strictly-typed GDScript 2.0 code generator for **Godot 4.7+**.

Eva Creator lets writers design, validate, and playtest branching dialogue graphs in a clean `GraphEdit` workspace, then export a **self-contained, read-only `scenario/` folder** that compiles in any Godot 4.7+ game with zero external dependencies and strict GDScript warnings (`=2`) enabled.

## Features

- **Visual Graph Editor (`GraphEdit`):**
  - 7 core node types: `START`, `SPEECH`, `CHOICE`, `BRANCH`, `SET_VAR`, `COMMAND`, `END` (with optional `next_episode_id` jump).
  - Registries for `Episodes`, `Actors` (with emotions & accent colors), `Variables` (`bool` / `int` / `string`), and `Commands` (with simulator `mock_outputs`).
  - Automatic layered DAG layout (`Автораскладка`) and deterministic UTF-8 JSON project format (`*.story.json`, `schema_version = 1`).
  - Node Inspector with live character counters (`N / 200` for `SPEECH`, `N / 60` for `CHOICE`).
- **Graph Validator:**
  - Checks for single `START` per episode, unreachable nodes (BFS), dead ends and unconnected `CHOICE`/`BRANCH` ports, empty texts, unknown `actor_id` / `emotion` / `var_id` / `command_id` / `next_episode_id`, invalid JSON payloads, and text length warnings.
  - Clicking an issue in the Errors tab focuses the graph camera directly on the offending node.
- **Live In-Memory Simulator:**
  - Runs the same deterministic node-tree runtime directly over the live graph (no disk export required).
  - Displays dialogue feed, interactive choice buttons, clickable `Command` mock-output buttons, live `ScenarioState` variable table, `Step Back` (`Шаг назад`), `Restart`, `RU / EN` language switch, and highlights the currently executing node on `GraphEdit`.
- **Deterministic Read-Only `scenario/` Export:**
  - Zero dependencies on Eva Creator — drop the exported `scenario/` directory into any Godot 4.7+ project.
  - Clean git diffs (deterministic sorting, no random timestamps).
  - Compiles cleanly under all 12 GDScript strict typing warnings set to error (`=2`).
- **CSV Importer:**
  - Imports branching dialogue tables (`id,scene,speaker,emotion,condition,ru,en,notes`) directly into a laid-out `StoryProject`.
  - Also available headlessly via CLI:
    ```bash
    godot --headless --path . --script res://scripts/importer/cli_import_csv.gd -- input.csv output.story.json
    ```

## Generated `scenario/` Contract

Exporting produces a self-contained directory:

```text
scenario/
  manifest.json                  # generator version, schema_version, episode index
  contract/
    scenario_contract.gd         # strict Actor, Emotion, Command enums + VAR_* constants & mappers
  runtime/
    scenario_node.gd             # immutable EvaScenarioNode (Node) + 7 typed subclasses
    scenario_state.gd            # separate serializable state (reset, clone, to_dict, from_dict)
    scenario_runner.gd           # deterministic Node runner mounting episode white-Node trees
  episodes/
    ep_<id>.gd                   # 1 typed GDScript builder per episode (0 relative NodePaths)
  l10n/
    strings.csv                  # UTF-8 RFC-4180 localization table (key,ru,en,notes)
    strings.csv.import           # importer="keep" to prevent translation-column import errors
```

### Runtime API (`EvaScenarioRunner`)

- **Signals:**
  - `speech_shown(actor_id: String, emotion: String, text: String, line_id: String)`
  - `choices_offered(options: Array[Dictionary])`
  - `command_requested(command_id: String, payload: Dictionary)`
  - `variable_changed(var_id: String, new_value: String)`
  - `episode_changed(episode_id: String)`
  - `scenario_finished()`
- **Methods:** `start(episode_id)`, `advance()`, `select_choice(index)`, `complete_command(result_vars)`, `step_back()`, `reset()`, `set_language(lang)`, `load_strings_csv(path)`, `get_last_error()`.
- **Softlock protection:** If every option in a `CHOICE` node has a `condition` that evaluates to `false` at runtime, the runner records a diagnostic message in `get_last_error()`, emits `choices_offered([])`, and finishes cleanly via `scenario_finished` instead of hanging indefinitely.

## Getting Started

1. Open the repository in **Godot 4.7.2+** (`GL Compatibility`) and run the main scene (`res://scenes/editor_main.tscn`).
2. The built-in open-source demo **`samples/demo_story.story.json`** (*«Маяк на мысе» / «Cape Lighthouse»*, 24 branches across all 7 node types) opens automatically. You can also click **«Открыть демо»** on the top toolbar at any time.
3. Click **«Симулятор»** to play through the story live, or **«Экспорт scenario/»** to generate a ready-to-use `scenario/` folder.

## Running Automated Tests

Before a release, also run `tests/verify_exported_pck.sh` (checks the CSV importer inside the exported build).

```bash
# Headless boot check (0 parse errors, 0 warnings, 0 leaks)
godot --headless --path . --quit

# Unit tests (serialization, validator, CSV importer, export determinism)
godot --headless --path . --script res://tests/test_unit_suite.gd

# Generated scenario/ runtime integration test (compiles export, runs all 24 branches)
godot --headless --path . --script res://tests/test_generated_scenario_runtime.gd

# Visual editor headless smoke test (GraphEdit, live simulator, fallback font glyph check)
godot --headless --path . --script res://tests/test_editor_scene_smoke.gd
```

## License

MIT License — see [LICENSE](LICENSE).
