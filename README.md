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

## Installation & Update (prebuilt binaries)

No Godot installation is required. Your story projects (`*.story.json`) live wherever you saved them and are **not** touched by installing or updating.

### Recommended: Eva Creator Launcher (one-click updates, v0.2.0+)

Download the launcher once, then install and update the editor with one button.

1. From the [latest release](https://github.com/Breakdown08/eva-creator/releases/latest) download `eva-creator-launcher-linux-x86_64.tar.gz` (Linux) or `eva-creator-launcher-windows-x86_64.zip` (Windows).
2. Extract it anywhere and run `eva-creator-launcher.x86_64` / `eva-creator-launcher.exe` (keep the `.pck` file next to it). On Linux, if double-click does nothing: right-click → Properties → Permissions → "Allow executing file as program".
3. Click **«Установить»** (Install), then **«Запустить»** (Launch). Next time click **«Обновить до …»** (Update) when a new version is shown.

The launcher checks GitHub Releases, verifies every download with SHA256, keeps the current and one previous version (**«Откатить на …»** rolls back), works offline with the installed version, and can show test builds (*dev* switch). Versions are stored in `~/.local/share/godot/app_userdata/Eva Creator Launcher/` (Linux) or `%APPDATA%\Godot\app_userdata\Eva Creator Launcher\` (Windows). If a newer launcher is released, it tells you to download it again (the launcher does not update itself).

The manual instructions below remain as a fallback.

### Linux x86_64 (manual install or update to the latest release)

Run from any directory; it installs into `~/Apps/eva-creator`, replacing a previous version:

```bash
set -e
TAG=$(curl -fsSL https://api.github.com/repos/Breakdown08/eva-creator/releases/latest | python3 -c 'import sys,json;print(json.load(sys.stdin)["tag_name"])')
NAME="eva-creator-${TAG}-linux-x86_64"
TMP=$(mktemp -d) && cd "$TMP"
curl -fsSLO "https://github.com/Breakdown08/eva-creator/releases/download/${TAG}/${NAME}.tar.gz"
curl -fsSLO "https://github.com/Breakdown08/eva-creator/releases/download/${TAG}/SHA256SUMS"
sha256sum -c SHA256SUMS --ignore-missing          # must print: ... OK
tar -xzf "${NAME}.tar.gz"
rm -rf ~/Apps/eva-creator && mkdir -p ~/Apps && mv "${NAME}" ~/Apps/eva-creator
chmod +x ~/Apps/eva-creator/eva-creator.x86_64
echo "Installed ${TAG}"
```

Run: `~/Apps/eva-creator/eva-creator.x86_64`

Optional menu shortcut:

```bash
mkdir -p ~/.local/share/applications
cat > ~/.local/share/applications/eva-creator.desktop <<EOF
[Desktop Entry]
Type=Application
Name=Eva Creator
Exec=$HOME/Apps/eva-creator/eva-creator.x86_64
Terminal=false
Categories=Development;
EOF
```

### Windows x86_64

Download `eva-creator-<version>-windows-x86_64.zip` from the [latest release](https://github.com/Breakdown08/eva-creator/releases/latest), extract it and run `eva-creator.exe` (keep `eva-creator.pck` next to it). To update, replace the folder.

### Version notes

- **v0.1.0 cannot import CSV files** in prebuilt binaries — use v0.1.1 or newer.
- CSV import expects UTF-8 with comma separators (`id,scene,speaker,emotion,condition,ru,en,notes`). Avoid re-saving the CSV in a spreadsheet app with another encoding or `;` separators. After importing, save the project as `*.story.json` and keep working in it.

### Установка и обновление (кратко, RU)

**Рекомендуется — лаунчер (с v0.2.0):** один раз скачайте со страницы [последнего релиза](https://github.com/Breakdown08/eva-creator/releases/latest) архив `eva-creator-launcher-linux-x86_64.tar.gz` (Windows — `eva-creator-launcher-windows-x86_64.zip`), распакуйте в любую папку и запустите `eva-creator-launcher.x86_64` (файл `.pck` должен лежать рядом; если двойной щелчок не срабатывает — правый клик → Свойства → Права → «Разрешить выполнение файла как программы»). Дальше всё делается кнопками: «Установить», «Запустить», «Обновить до …», «Откатить на …». Лаунчер проверяет контрольные суммы, хранит текущую и одну предыдущую версию и без интернета запускает уже установленную. Тестовые версии включаются переключателем «Показывать тестовые версии (dev)».

Вручную (запасной вариант): Linux — выполнить блок команд из раздела «Linux x86_64» выше — он скачает последнюю версию, проверит контрольную сумму и установит её в `~/Apps/eva-creator` вместо старой. Запуск: `~/Apps/eva-creator/eva-creator.x86_64`. Файлы проектов `*.story.json` при обновлении не затрагиваются.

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

Launcher (separate Godot project in `launcher/`, ignored by the main project via `launcher/.gdignore`):

```bash
# Offline logic suite (channels, pck vs full archive, SHA256, state.json/rollback, HTTP errors)
godot --headless --path launcher --script res://tests/test_launcher_logic.gd
# Launcher scene smoke test (no network)
godot --headless --path launcher --script res://tests/test_launcher_scene_smoke.gd
# Optional, read-only request to the live GitHub API: installs a release into a temp dir
godot --headless --path launcher --script res://tests/live_github_check.gd -- --tag=v0.1.1
```

## Building a Release

```bash
tools/make_release.sh 0.2.0            # exports editor + launcher, writes build/release/v0.2.0/
tests/verify_release_assets.sh 0.2.0   # launcher installs and boots the built assets locally
```

`tools/make_release.sh` only builds assets (`*.pck`, Linux `.tar.gz`, Windows `.zip`, launcher archives, `release-meta.json`, `SHA256SUMS`); publishing the GitHub release is a separate manual step. Bump `LAUNCHER_VERSION` in `launcher/scripts/launcher_config.gd` whenever the launcher changes.

## License

MIT License — see [LICENSE](LICENSE).
