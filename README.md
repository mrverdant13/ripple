# Ripple

Repo-agnostic CLI for discovering Dart packages and running commands or named
scripts across a consumer repository via `ripple.yaml`.

Ripple does **not** create or manage Dart workspaces, generate
`pubspec_overrides`, or link packages. It can **detect and respect** existing
[Dart pub workspaces](https://dart.dev/tools/pub/workspaces): expand
`workspace:` include entries, validate intermediate standalones, and treat
shared resolution roots when filtering on `pubGet`. Otherwise each package is
discovered by `pubspec.yaml` presence and commands run in that package (or once
at the repo root for `run:` scripts).

## Install

Requires the [Dart SDK](https://dart.dev/get-dart) (stable 3.5+).

Distribution for v1 is **git tags** (not pub.dev). Install the `ripple`
executable globally with [`dart install`](https://dart.dev/tools/dart-install)
using a [package descriptor](https://dart.dev/to/package-descriptors):

```bash
dart install 'ripple_cli@{git: {url: https://github.com/mrverdant13/ripple.git, ref: ripple_cli/<version>}}'
```

The `ref` must be a git tag (or commit SHA). Release tags follow
`ripple_cli/<version>`, where `<version>` is the exact string from
`pubspec.yaml` (no `v` prefix).

Equivalent URL form:

```bash
dart install https://github.com/mrverdant13/ripple.git --git-ref ripple_cli/<version>
```

Re-run the same command to upgrade. For a local checkout:

```bash
dart install 'ripple_cli@{path: /path/to/ripple}'
```

Confirm the install:

```bash
ripple --version
# ripple_cli <version>
```

## Quick start

1. **Add a `ripple.yaml`** at the root of your consumer repository:

   ```yaml
   name: my_repo

   packages:
     include:
       - packages/*
       - tool
     exclude:
       - '**/example/**'

   scripts:
     format:
       run: dart format --set-exit-if-changed .
     analyze:
       exec: dart analyze --fatal-infos --fatal-warnings .
       filters:
         - dirExists: [lib]
   ```

2. **List discovered packages** (directories under `include` that contain
   `pubspec.yaml`, minus `exclude`):

   ```bash
   ripple list
   ```

3. **Run an ad-hoc command** once per matching package (pass the command after
   `--`):

   ```bash
   ripple exec -- dart test
   ```

4. **Run a named script** from `ripple.yaml`:

   ```bash
   ripple run format
   ripple run analyze
   ```

5. **List named scripts** from `ripple.yaml`:

   ```bash
   ripple scripts
   ```

6. **Check workspace hygiene** (read-only; does not create or edit files):

   ```bash
   ripple doctor
   ```

Ripple walks upward from the current working directory until it finds
`ripple.yaml`; that file's directory is the Ripple root.

To run a workspace Dart/Flutter wrapper (FVM, Puro, a pinned SDK path) without
hard-coding it in every script, declare a `replacements` map and wrap **only
the key**:

```yaml
replacements:
  dart: fvm dart

scripts:
  analyze:
    exec: "{{dart}} analyze --fatal-infos --fatal-warnings ."
```

YAML must quote a command string that starts with `{{`. In PowerShell
(Windows), quote each placeholder token; in bash or cmd that quoting is
optional (see [Shell quoting](#shell-quoting)).

## `ripple.yaml`

### Top-level keys

| Key | Required | Description |
| --- | --- | --- |
| `name` | no | Optional display name for the workspace. |
| `replacements` | no | Named command aliases expanded from `{{key}}` placeholders. |
| `replacementOverrides` | no | Filter-scoped overlays of `replacements` (first match wins). |
| `packages` | no | Package discovery settings (`include`, `exclude`, `groups`, `filtersPresets`). |
| `scripts` | no | Named scripts keyed by id (ids may contain dots, e.g. `format.ci`). |

### `packages`

```yaml
packages:
  include:
    - packages/standalone_*
    - workspace: packages/app_ws
    - tool
  exclude:
    - '**/example/**'
    - '**/test/**'
  groups:
    core:
      - packages/a
      - packages/b
  filtersPresets:
    e2eTestable:
      - dependsOn: [test]
      - dirExists: [e2e]
```

`packages.include` entries are either:

- a **glob string** (unchanged) — directories under the Ripple root with a
  `pubspec.yaml`, or
- a **`workspace: <path>`** map — expand that Dart workspace root and all
  transitive members from its `workspace:` field (including nested workspaces).
  Standalone packages under a member are **not** included; add a separate glob.

Invalid Dart workspace layouts (a non-member `pubspec.yaml` on the path from a
workspace root to a member) hard-fail every command that discovers packages.

- **`include`** — glob patterns relative to the Ripple root for candidate
  package directories (a directory is a package iff it contains `pubspec.yaml`).
  Patterns that match the Ripple root itself (e.g. `**`, `.`) select the root
  package when it has a `pubspec.yaml`.
- **`exclude`** — glob patterns subtracted from include matches.
- **`groups`** — named sets of path globs used when filtering by group.
- **`filtersPresets`** — named filter expression fragments reusable via
  `preset:` nodes (in any filter AST) or CLI `--preset`. Each value is a
  list-form filter expression (same shape as script `filters`).

### `replacements`

A string-to-string map of placeholder keys to command strings. Values are
parsed like `run:` / `exec:` steps (may be multiple tokens). Wrap **only the
key**; flags stay outside the braces.

```yaml
replacements:
  dart: fvm dart
  flutter: fvm flutter
  coverde: "{{dart}} run coverde"

scripts:
  analyze:
    exec: "{{dart}} analyze --fatal-infos --fatal-warnings ."
  test:
    exec: "{{flutter}} test"
    filters:
      - dependsOn: [flutter]
  coverage.check:
    run: "{{coverde}} check --input $RIPPLE_ROOT_PATH/coverage/lcov.merged.info 100"
```

- `{{dart}}` with `dart: fvm dart` splices to `fvm`, `dart`. The rest of the
  command is unchanged. Bare `dart` / `flutter` outside placeholders are **not**
  rewritten.
- Values may contain `{{key}}`. Those expand using the same merged map, so
  `coverde: "{{dart}} run coverde"` becomes `fvm`, `dart`, `run`, `coverde`. A
  matching `replacementOverrides` change to `dart` flows into `coverde`.
- Unknown keys and empty `{{}}` fail with a config error. Nested `{{` inside a
  placeholder is rejected. Circular references fail with a path such as
  `dart -> coverde -> dart`. Bare tokens in values and spliced argv are **not**
  treated as keys — `dart: fvm dart` plus a key `fvm` still yields `fvm`,
  `dart`.
- `$RIPPLE_*` / `${RIPPLE_*}` still substitute in command arguments **and** in
  replacement values (`dart: $RIPPLE_PACKAGE_PATH/.fvm/flutter_sdk/bin/dart`).
- Keys must be non-empty, must not start with `RIPPLE_`, and values must be
  non-empty command strings (unquoted `&&` is rejected, same as script steps).
- Command banners print the **post-expansion** argv.

Configs without `replacements` are unchanged. Placeholders in commands then
fail as unknown keys.

#### Shell quoting

Quoting each `{{key}}` token is **required in PowerShell** (the default
shell on Windows, including GitHub Actions `windows-latest`) and
**optional in bash and cmd**:

```bash
ripple exec -- '{{dart}}' analyze .
```

Unquoted `{...}` is a PowerShell script block. PowerShell rewrites
`{{dart}}` to `-encodedCommand …` before Ripple starts, so the child
executable becomes `-encodedCommand` and fails. bash (Linux, macOS, Git
Bash) and `cmd.exe` leave the token alone, so the unquoted form works
there.

Quote **only** the placeholder. `'{{dart}} analyze .'` as one argument is
a single argv token: Ripple expands `{{dart}}` and attaches ` analyze .`
to the last replacement token instead of passing `analyze` and `.`
separately.

### `replacementOverrides`

A list of `{ filters, replacements }` entries. `filters` is the same list-form
AST as script `filters`. For `ripple exec` and `exec:` scripts, Ripple walks
the list in YAML order and applies the **first** matching overlay (shallow
merge: unspecified keys fall through to the global `replacements` map).
Overlapping filters are first-wins; later matches are ignored.

`run:` scripts have no package, so they use the global `replacements` map
only.

```yaml
replacements:
  dart: fvm dart
  flutter: fvm flutter

replacementOverrides:
  - filters:
      - group: puro
    replacements:
      dart: puro dart
      flutter: puro flutter
  - filters:
      - match: [legacy_pos]
    replacements:
      dart: $RIPPLE_ROOT_PATH/tool/sdks/flutter-3.16/bin/dart
      flutter: $RIPPLE_ROOT_PATH/tool/sdks/flutter-3.16/bin/flutter

packages:
  groups:
    puro:
      - apps/new_mobile
      - packages/new_design_system
```

- Packages in `puro` spawn `puro dart` / `puro flutter` (Puro reads that
  package's `.puro.json` from cwd).
- `legacy_pos` uses absolute SDK binaries. Other packages keep `fvm dart`.
- A root `run: "{{dart}} format ."` always uses `fvm dart`, even when an
  override would match some package.

### `ripple_overrides.yaml`

If `ripple_overrides.yaml` exists **next to** `ripple.yaml` (the Ripple root,
not the current working directory), Ripple merges it after loading the main
config:

- Overlay `replacements` keys **replace** matching keys in `ripple.yaml`.
- Overlay `replacementOverrides` are **prepended** (they win first-match
  before committed overrides).

The overlay file may contain **only** `replacements` and/or
`replacementOverrides`. Any other top-level key is an error. If the file is
absent, behavior is unchanged.

Use this for machine-local pins (FVM on a laptop) that should not be
committed. Add it to the consumer repo's `.gitignore`. Do not commit
`ripple_overrides.yaml`.

Select the overlay with `--override` or `RIPPLE_OVERRIDE` (same grammar;
`--override` wins when both are set). Unprefixed paths are errors. An empty
or whitespace-only env value is unset.

| Descriptor | Behavior |
| --- | --- |
| *(unset)* | Same as `default`: load `ripple_overrides.yaml` if it exists. |
| `none` | Load no overlay (`{{dart}}` still comes from `ripple.yaml`). |
| `default` | Load `ripple_overrides.yaml` if it exists. Absence is not an error. |
| `file:<path>` | That file, relative to the Ripple root (absolute paths allowed). **Missing file is an error.** |

PATH Dart in CI is an explicit overlay file, not `none`:

```bash
RIPPLE_OVERRIDE=file:ripple.ci.yaml ripple run analyze
ripple exec --override=none -- '{{dart}}' analyze .
ripple exec --override=default -- '{{dart}}' analyze .
```

```yaml
# ripple.ci.yaml (committed)
replacements:
  dart: dart
  flutter: flutter
```

```yaml
# ripple_overrides.yaml (gitignored)
replacements:
  dart: fvm dart
  flutter: fvm flutter
```

Another pattern: PATH Dart for packages without Flutter, FVM for apps:

```yaml
replacements:
  dart: dart
  flutter: flutter

replacementOverrides:
  - filters:
      - dependsOn: [flutter]
    replacements:
      dart: fvm dart
      flutter: fvm flutter
```

### `scripts`

Each script must declare **exactly one** of `run:` or `exec:` (XOR):

- **`run:`** — execute once with cwd = the Ripple root. Must not declare
  `filters`, `dependentsFilters`, or `dependenciesFilters`.
- **`exec:`** — execute once per matching package with cwd = that package.
  Optional `filters` is a **list** of single-key filter nodes (see below).
  Optional `dependentsFilters` / `dependenciesFilters` expand the selection
  beyond seed packages (see [Package selection](#package-selection)).

Optional `description:` is a one-line summary shown by
[`ripple scripts`](#ripple-scripts). It is ignored by `ripple run`.

Optional `quiet: true` omits banners and child stdout/stderr for successful
packages (`exec:`) or successful root steps (`run:`). Failed packages or steps
still print banners and output. CLI `--quiet` enables the same behavior and
wins when both are set.

Optional `concurrency: <n>` on `exec:` scripts bounds how many packages run at
once (default **1**, sequential by relative path). `n` must be at least 1.
Invalid on `run:` scripts. CLI `--concurrency` enables the same behavior and
wins when both are set.

Optional `order: path | layers` on `exec:` scripts selects package scheduling
(default **`path`**, today’s relative-path order). With `layers`, workspace
dependencies finish before dependents; packages in the same layer may run in
parallel up to `concurrency`. A dependency cycle among the selected packages
is a hard error (no commands run). Invalid on `run:` scripts. CLI `--order`
wins when both are set.

The value of `run:` / `exec:` is either a **string** (one command) or a **YAML
list of strings** (sequential steps). Steps always stop on the first non-zero
exit. For `exec:` lists, all steps run for a package before that package's work
is complete (unless `--fail-fast` stops starting further packages). With
`--concurrency` greater than 1, multiple packages may run at the same time.
Commands are not run through a
shell — use `sh -c '…'` inside a step when you need pipes, redirects, or other
shell features. Unquoted `&&` in a string command is rejected; use a YAML list
instead.

```yaml
scripts:
  format.ci:
    description: Format the repository
    run: dart format --set-exit-if-changed .

  check.ci:
    quiet: true
    run:
      - dart format --set-exit-if-changed .
      - dart analyze --fatal-infos --fatal-warnings .
      - dart test

  analyze.ci:
    concurrency: 4
    order: layers
    exec: dart analyze --fatal-infos --fatal-warnings .
    filters:
      - dirExists: [lib]
      - match: ['*_api', core]
      - noMatch: ['*_test']

  test.e2e:
    exec: dart test
    filters:
      - preset: e2eTestable
      - match: ['*_app']
      - or:
          - dependsOn: [test]
          - dirExists: [test]
      - noMatch: ['*_test']
      - fileExists: [pubspec.yaml]

  test.dependents:
    exec: dart test
    filters:
      - match: [core]
    dependentsFilters: []

  test.dependencies:
    exec: dart test
    filters:
      - match: ['*_app']
    dependenciesFilters:
      - dirExists: [lib]
```

`filters` is list-form only. A top-level list is an implicit **and**. Nested
`and` / `or` nodes are allowed. Each node is a map with **exactly one** key:

| Key | Value | Semantics |
| --- | --- | --- |
| `and` / `or` | list of filter nodes | Boolean combination |
| `preset` | string | Expand `packages.filtersPresets.<name>` in place |
| `dirExists` / `fileExists` | list of relative paths | Every path must exist (AND) |
| `noDirExists` / `noFileExists` | list of relative paths | Every path must be absent (AND) |
| `dependsOn` | list of package names | Every name must be a direct dep (AND) |
| `group` | string | Package must be in that `packages.groups` entry |
| `match` | list of name globs | Package name matches any glob (OR) |
| `noMatch` | list of name globs | Package name matches none (OR exclude) |
| `changed` | descriptor string, list of descriptors, or map | Package owns a git path change (see below). A list unions descriptors. A map sets `checks` plus optional `include` / `exclude` |
| `sdk` | `dart` or `flutter` | Pubspec `environment.flutter` absent / present |
| `pubGet` | `missing` or `resolved` | Resolution metadata missing/stale vs up to date |
| `asOf` | `start` or `live` (optional; default `live`) | Only valid with `pubGet`: snapshot at command start vs live filesystem check |

`sdk: flutter` means the package declares `environment.flutter` in
`pubspec.yaml`. A `flutter:` SDK dependency alone does **not** count (use
`dependsOn: [flutter]` for that). `sdk: dart` is the complement. Pass at most
one `--sdk` value (two values would be an empty set).

`pubGet` may appear alone or with `asOf` in the same map:

```yaml
filters:
  - pubGet: missing
  - pubGet: resolved
    asOf: start
```

Standalone packages use that package's `.dart_tool/package_config.json` vs its
`pubspec.yaml` / `pubspec.lock`. Dart workspace members share the **workspace
root** resolution. Prefer a root `run: dart pub get` to bootstrap a workspace,
or `exec` with `pubGet: missing` and `asOf: live` so concurrent/ordered runs
skip siblings once the shared root is resolved.

There is no built-in `analyze` command. Prefer a script such as
`{{dart}} analyze --no-pub` when packages are already resolved.

`changed` accepts a descriptor **string**, a **non-empty list** of descriptor
strings, or a **map**. A string is one descriptor. A list unions those
descriptors. A map requires `checks` (a descriptor string or a non-empty list)
and may set `include` and `exclude`. Repeated CLI `--changed` values are a
union of those leaves. Combining with `or:` remains valid:

```yaml
filters:
  - changed:
      - since:origin/main
      - workdir:HEAD
```

```yaml
filters:
  - changed:
      checks:
        - since:origin/main
        - workdir:HEAD
      include:
        - '**/*.md'
        - docs/**
      exclude:
        - '**/CHANGELOG.md'
```

| Descriptor | Meaning |
| --- | --- |
| `since:<ref>` | Commit-tree diff `{ref}...HEAD` (typical CI: `since:origin/main`) |
| `range:<A..B>` / `range:<A...B>` | Explicit git range passed to `git diff` |
| `workdir:<tree-ish>` | Working tree vs tree-ish (tracked dirty **and** untracked; local: `workdir:HEAD`) |
| `since-latest-tag` | Same as `since:<tag>` for the latest reachable tag from `HEAD` (errors if none) |
| `staged` | Staged index vs `HEAD` only |
| `unstaged` | Tracked unstaged vs the index |
| `untracked` | Untracked files (`git ls-files --others --exclude-standard`) |

`workdir:HEAD` remains the union of tracked dirty + untracked. `staged`,
`unstaged`, and `untracked` are opt-in splits of that surface.

`include` and `exclude` are repo-relative path globs applied **before**
longest-prefix ownership. `include` keeps a path when it matches any glob.
`exclude` drops a path when it matches any glob. With both, a path must match
`include` and miss `exclude`. With neither, every changed path counts.

```yaml
filters:
  - changed:
      checks: since:origin/main
      exclude:
        - '**/*.md'
```

On the CLI, quote a YAML list or map. Put double quotes around globs inside the
map, and single quotes around the whole value:

```bash
ripple list --changed since:origin/main
ripple list --changed '[since:origin/main, workdir:HEAD]'
ripple list --changed '{checks: [since:origin/main, workdir:HEAD], include: ["**/*.md", "docs/**"]}'
```

Ripple maps changed repo paths to packages using longest-prefix ownership
among discovered packages (nested packages win over an ancestor root package).
Requires a git checkout at the Ripple root. Use `workdir:HEAD` for uncommitted
changes — not `since:HEAD` (that compares commit trees only).

`preset` may appear in any filter AST (script `filters`, expansion filters,
preset bodies, or CLI `--preset`). Unknown names and cyclic references
(`a` → `b` → `a`) fail with a clear config error. Presets are expression
fragments only — they cannot declare expansion keys
(`dependentsFilters` / `dependenciesFilters`).

`match` / `noMatch` are **package-name** globs (not path globs). They are
distinct from top-level `packages.include` / `packages.exclude`, which match
relative package paths. CLI flat flags (`--match`, `--dir-exists`, …) build an
in-memory `and` of the same leaf kinds. CLI `--preset` ANDs named presets into
that seed expression. CLI `--no-match`, `--no-dir-exists`, and
`--no-file-exists` follow the `--no-<filter>` / `no<Filter>` negation pattern.

### Package selection

For `exec:` scripts under `ripple run`, the final package set is:

```text
seeds ∪ filteredDependents ∪ filteredDependencies
```

1. **Seeds** — packages matching script `filters` intersected with CLI flags and
   `RIPPLE_PACKAGES`.
2. **Dependents** — when `dependentsFilters` is present, the transitive reverse
   closure of the seeds over the workspace graph (packages that depend on a
   seed, directly or indirectly), then constrained by that filter AST.
3. **Dependencies** — when `dependenciesFilters` is present, the transitive
   forward closure of the seeds (workspace packages a seed depends on), then
   constrained by that filter AST.

Key semantics for `dependentsFilters` / `dependenciesFilters`:

| YAML | Behavior |
| --- | --- |
| key **absent** | Do not expand that direction |
| key present as `[]` | Exhaustive closure (all transitive members) |
| key present as a non-empty list | Keep only closure members that match the AST |

The workspace graph includes an edge `A → B` only when `A` declares `B` in
`dependencies` or `dev_dependencies` **and** `B` is a discovered workspace
package. Hosted deps whose name is not in the workspace are ignored. Closures
are transitive and exclude the seed packages themselves (seeds remain via the
seed set).

Bare `ripple list` / `ripple exec` are **seed-only by default**. Pass
`--dependents` and/or `--dependencies` for an exhaustive reverse and/or
forward workspace closure from those seeds (same as YAML
`dependentsFilters: []` / `dependenciesFilters: []`). Constrained expansion
(non-empty filter AST) stays YAML-only on `exec:` scripts under `ripple run`.
Those CLI flags are not options on `ripple run` — declare expansion on the
script in `ripple.yaml` instead.

Map-form filters (a YAML map of leaf keys) are rejected. Invalid configs (both
`run` and `exec`, neither, `filters` / expansion keys on a `run:` script, empty
command lists, unquoted `&&` in a string command, invalid filter nodes, or
malformed YAML) fail with a clear config error.

There is no cross-script composition (for example sip-style `${{ }}`
references to other script ids). `{{key}}` placeholders expand `replacements`
only — they are not script references. Compose named scripts from the shell
when needed (`ripple run format.ci && ripple run analyze.ci`).

## Commands

### `ripple list`

Print packages discovered from `packages.include` / `packages.exclude`, after
optional seed filters. Default output is one relative path per line (relative
to the Ripple root), sorted for stable review. Optional `--dependents` /
`--dependencies` expand the seed set with exhaustive workspace closures (see
[Package selection](#package-selection)). Constrained expansion remains
YAML-only on `exec:` scripts under [`ripple run`](#ripple-run).

```bash
ripple list
ripple list --format paths
ripple list --format json
ripple list --format mermaid
ripple list --group libs
ripple list --match core --match ui
ripple list --no-match '*_test'
ripple list --dir-exists test
ripple list --file-exists README.md
ripple list --no-dir-exists ios/Pods
ripple list --no-file-exists ios/Podfile
ripple list --depends-on path
ripple list --preset e2eTestable
ripple list --sdk dart
ripple list --sdk flutter --group apps
ripple list --pub-get live-missing
ripple list --changed since:origin/main
ripple list --changed workdir:HEAD
ripple list --changed since:origin/main --changed workdir:HEAD
ripple list --changed '[since:origin/main, workdir:HEAD]'
ripple list --changed '{checks: since:origin/main, exclude: ["**/*.md"]}'
ripple list --match core --dependents
ripple list --match app --dependencies
ripple list --changed since:origin/main --dependents
```

| Flag | Description |
| --- | --- |
| `--format <format>` | Output shape: `paths` (default), `json`, or `mermaid`. |
| `--group <name>` | Only packages in that named `packages.groups` entry. |
| `--match <glob>` | Only packages whose name matches this glob (repeatable, OR). |
| `--no-match <glob>` | Exclude packages whose name matches this glob (repeatable, OR). |
| `--dir-exists <path>` | Only packages that contain this relative directory (repeatable, AND). |
| `--file-exists <path>` | Only packages that contain this relative file (repeatable, AND). |
| `--no-dir-exists <path>` | Only packages that do not contain this relative directory (repeatable, AND). |
| `--no-file-exists <path>` | Only packages that do not contain this relative file (repeatable, AND). |
| `--depends-on <pkg>` | Only packages that declare this direct dependency (repeatable, AND). |
| `--preset <name>` | AND a named `packages.filtersPresets` expression into the seed filters (repeatable). |
| `--sdk <dart\|flutter>` | Only packages whose pubspec `environment` matches (`flutter` = `environment.flutter` set). Pass at most once. |
| `--pub-get <value>` | Only packages whose pub get status matches: `start-missing`, `start-resolved`, `live-missing`, or `live-resolved`. |
| `--changed <value>` | Only packages that own a git path change. A value is a descriptor (`since:`, `range:`, `workdir:`, or bare `since-latest-tag` / `staged` / `unstaged` / `untracked`), a YAML list of descriptors, or a YAML map with `checks` and optional `include` / `exclude`. Repeatable; values are a union. Quote the value so the shell does not expand globs or braces. |
| `--dependents` | Union transitive workspace dependents of the seeds (exhaustive reverse closure). |
| `--dependencies` | Union transitive workspace dependencies of the seeds (exhaustive forward closure). |

`--format paths` matches the default (one relative path per line). `--format
json` prints a JSON array of objects, stable by `path`, with:

| Field | Meaning |
| --- | --- |
| `name` | Pubspec package name |
| `path` | Path relative to the Ripple root |
| `version` | Pubspec `version` string, or `null` when absent |
| `sdk` | `"flutter"` when `environment.flutter` is set, otherwise `"dart"` (same rule as `--sdk` / YAML `sdk:`) |
| `workspaceDependencies` | Direct workspace dependency **names** (hosted deps omitted) |
| `workspaceDependents` | Direct workspace dependent **names** |

`--format mermaid` prints a `flowchart TD` of **workspace** edges among the
selected packages. Every selected package is a node (including isolates with
no edges). Unknown `--format` values are a usage error.

`RIPPLE_PACKAGES` (comma-separated **exact** package names, not globs)
intersects with `--match` / `--no-match` and every other active filter. Running
outside any `ripple.yaml` ancestry fails with a config-not-found error.

### `ripple exec`

Run an ad-hoc command **once per matching package**, with cwd set to each
package directory. Pass the executable and its arguments after `--`. Sequential
`exec` and `run` forward stdin to the child only when stdin is a terminal;
otherwise the child's stdin is closed. Default concurrency is **1** (sequential
by relative path). Use `--concurrency <n>` to
run up to `n` packages at once (`n` must be at least 1). Default order is
**`path`** (relative-path sort). Use `--order layers` so workspace dependencies
finish before dependents; packages in the same layer may still overlap up to
`--concurrency`. A selected-package dependency cycle fails with a clear error
and runs no commands.

Each package is wrapped in begin/end stderr banners using that package's
pubspec name and relative path (`name @ path`). Inside that block, Ripple also
prints start/end banners for the resolved command (after `$RIPPLE_*`
substitution and `{{key}}` replacement expansion), stamped with the package
name so each argv is visible next to its output:

```text
[ripple] ▶ core @ packages/core
[ripple][core] $ dart analyze .
… command output …
[ripple][core] $ dart analyze .  (exit 0)
[ripple] ■ core @ packages/core  (exit 0)
```

On an interactive terminal, banners are colorized (cyan start; green or red
end by exit code). Color is disabled when stderr is not a TTY, when
`NO_COLOR` is set, or when `TERM=dumb`. If the previous command left the
cursor mid-line (for example `printf` without a trailing newline), Ripple
inserts a newline before the next banner so markers stay on their own line.

With `--quiet` (or script `quiet: true`), successful packages produce no banners
and no child stdout/stderr. A failing package still prints its banners and
captured output; later packages stay silent when they succeed. Combined with
`--fail-fast`, packages after the first failure are not started (in-flight
packages under `--concurrency` may still finish).

```bash
ripple exec -- dart analyze .
ripple exec -- '{{dart}}' analyze .
ripple exec --group libs -- dart test
ripple exec --match core --match ui --fail-fast -- dart format --set-exit-if-changed .
ripple exec --quiet -- dart analyze --fatal-infos --fatal-warnings .
ripple exec --concurrency 4 -- dart analyze --fatal-infos --fatal-warnings .
ripple exec --order layers --concurrency 4 -- dart analyze --fatal-infos --fatal-warnings .
ripple exec --match core --dependents -- dart test
```

Quoting each `{{key}}` token is required in PowerShell and optional in
bash and cmd. See [Shell quoting](#shell-quoting).

Uses the same filter flags as [`ripple list`](#ripple-list) (including
`--dependents` / `--dependencies`). Additional flags:

| Flag | Description |
| --- | --- |
| `--fail-fast` | Stop starting packages after the first non-zero exit. In-flight packages may still finish when `--concurrency` is greater than 1. |
| `--quiet` | Omit banners and child stdout/stderr for packages that exit 0. Failed packages still print banners and output. |
| `--concurrency` | Max packages to run at once (default: `1`). Must be at least 1. |
| `--order` | Package scheduling: `path` (default, relative-path order) or `layers` (workspace dependencies before dependents). |
| `--override` | Overlay descriptor: `none`, `default`, or `file:<path>`. Overrides `RIPPLE_OVERRIDE`. |

Without `--fail-fast`, every selected package still runs; the overall exit code
is the first non-zero package exit in schedule order (`path`: relative-path
order; `layers`: flattened layer order) or `0` when all succeed.

Missing `--` / an empty command fails with a usage error.

### `ripple run`

Execute a named script from `ripple.yaml`. Script ids may contain dots
(e.g. `format.ci`).

```bash
ripple run format.ci
ripple run analyze.ci --group libs
ripple run analyze.ci --match core --match ui --fail-fast
ripple run check.ci --quiet
ripple run analyze.ci --concurrency 4
ripple run analyze.ci --order layers --concurrency 4
```

Behavior depends on the script kind:

- **`run:`** — runs once with cwd = the Ripple root (all list steps in order).
  Only `RIPPLE_ROOT_PATH` is set. Package-scoped `RIPPLE_PACKAGE_*` variables
  are not injected (and are stripped if present in the parent environment).
  Package filters (`--group`, `--match`, `--no-match`, `--dir-exists`,
  `--file-exists`, `--no-dir-exists`, `--no-file-exists`, `--depends-on`,
  `--preset`, `--changed`, `--sdk`, `--pub-get`, and
  `RIPPLE_PACKAGES`) are rejected. `--concurrency` and `--order` are also
  rejected (a `run:` script has a single root cwd). Begin/end stderr root-scope
  banners use `(root)`; each step also gets command start/end banners stamped
  with `(root)`.
- **`exec:`** — for each matching package, runs all list steps in that package
  (same fail-fast / concurrency / order model as [`ripple exec`](#ripple-exec)).
  Script-declared seed `filters` are intersected with CLI filters and
  `RIPPLE_PACKAGES`, then optional `dependentsFilters` /
  `dependenciesFilters` expand the set (see
  [Package selection](#package-selection)). Graph expansion CLI flags
  (`--dependents` / `--dependencies`) exist only on `list` / `exec`; on
  `run`, use the YAML expansion keys. Package path/name/version vars are
  set in addition to `RIPPLE_ROOT_PATH`. Script `concurrency:` sets the
  default package parallelism; CLI `--concurrency` overrides it. Script
  `order:` sets the default schedule; CLI `--order` overrides it. Begin/end
  stderr package-scope banners use `name @ path` once per package; each
  step also gets its own command start/end banners stamped with the package
  name. The package end banner reports that package's exit code.

Uses the same filter flags as [`ripple list`](#ripple-list). Additional flags:

| Flag | Description |
| --- | --- |
| `--fail-fast` | For `exec:` scripts, stop starting packages after the first non-zero exit. In-flight packages may still finish when `--concurrency` is greater than 1. |
| `--quiet` | Omit banners and child stdout/stderr for successful packages (`exec:`) or successful root steps (`run:`). Failed packages or steps still print banners and output. Overrides script `quiet:` when both are set. |
| `--concurrency` | For `exec:` scripts, max packages to run at once (default: `1`, or script `concurrency:`). Must be at least 1. Rejected for `run:` scripts. Overrides script `concurrency:` when both are set. |
| `--order` | For `exec:` scripts, package scheduling: `path` (default, or script `order:`) or `layers`. Rejected for `run:` scripts. Overrides script `order:` when both are set. |
| `--override` | Overlay descriptor: `none`, `default`, or `file:<path>`. Overrides `RIPPLE_OVERRIDE`. |

Unknown script names fail with a clear error that lists available scripts.

### `ripple scripts`

Print every key under `scripts:` (including dotted ids such as `format.ci`).
Output is one line per script, sorted by id. Each line is the script id, the
kind (`run` or `exec`), and the optional `description:` when present:

```text
analyze.ci  run
format.ci  run  Format the repository
test  exec
```

```bash
ripple scripts
```

The command takes no flags other than `--help`. Unknown options and extra
arguments are usage errors. Running outside any `ripple.yaml` ancestry fails
with the same config-not-found error as other commands.

### `ripple doctor`

Report read-only workspace hygiene findings for the Ripple root. Doctor never
creates or edits files.

Default output is human text. With no findings:

```text
OK: 6 packages
```

Each finding is one line: severity, id, then a path or message:

```text
warning  include.missed  scratch/orphan
error  git.missing  no git checkout at Ripple root
```

Exit **1** when any finding has severity `error`; warnings alone exit **0**,
except `--fatal-constraint-mismatch` also exits **1** when any
`constraint.mismatch` warning is present.

| Id | Severity | Meaning |
| --- | --- | --- |
| `include.missed` | warning | A `pubspec.yaml` on disk is not selected by `packages.include` / `exclude` |
| `git.missing` | error if any script/preset/override uses a `changed` filter; otherwise warning | No `.git` checkout at the Ripple root |
| `replacement.missing` | warning | The first token of a `replacements.dart` or `replacements.flutter` value is not found on `PATH` |
| `resolution.mix` | warning | Some selected packages set `resolution: workspace` and others do not |
| `constraint.mismatch` | warning | A selected package's hosted-style dependency on another selected package does not allow that package's current `version:` |
| `pub.get.stale` | warning | A selected package's resolution root `.dart_tool/package_config.json` is missing or older than that root's `pubspec.yaml` / `pubspec.lock` (and member pubspecs for Dart workspaces) |

`--format json` prints a JSON object with `packageCount` and a `findings` array
(`id`, `severity`, `message`, optional `path`). Constraint mismatches also
include `from`, `to`, `constraint`, and `version`.

Doctor always checks workspace dependency constraints. For each workspace edge
`A → B` where A's pubspec declares a hosted-style constraint on `B` (for
example `core: ^1.0.0`), a `constraint.mismatch` warning is emitted when that
constraint does not allow B's current `version:`. Path, git, and SDK
dependencies are skipped. Warnings alone still exit **0**; pass
`--fatal-constraint-mismatch` (like `dart analyze --fatal-warnings`) to exit
**1** when any `constraint.mismatch` finding is present. Doctor never rewrites
pubspecs.

```bash
ripple doctor
ripple doctor --format json
ripple doctor --fatal-constraint-mismatch
```

Example mismatch:

```text
warning  constraint.mismatch  api_client depends on core ^1.0.0 but core is 2.0.0
```
## Environment variables

Child processes receive these variables in the environment (and as `$VAR` /
`${VAR}` substitutions in command arguments and in `replacements` values):

| Variable | Value |
| --- | --- |
| `RIPPLE_ROOT_PATH` | Absolute path to the Ripple root (directory containing `ripple.yaml`). Always set. |
| `RIPPLE_PACKAGE_PATH` | Absolute path to the current package directory. Set for `exec` / `exec:` only. |
| `RIPPLE_PACKAGE_NAME` | Package name from that package's `pubspec.yaml`. Set for `exec` / `exec:` only. |
| `RIPPLE_PACKAGE_VERSION` | Package version from that package's `pubspec.yaml`. Set for `exec` / `exec:` only when `version:` is present; omitted when the pubspec has no version. |

`RIPPLE_PACKAGES` (exact name allowlist selection filter) is read by Ripple
itself; it is not injected into child processes beyond normal
parent-environment inheritance. For `exec:` scripts it narrows **seeds only**
— dependents/dependencies expansion still runs from those seeds.

`RIPPLE_OVERRIDE` accepts the same descriptors as `--override` (`none`,
`default`, `file:<path>`). `--override` wins when both are set.

## Non-goals

Ripple intentionally does **not**:

- **Create or manage** Dart workspaces (it may detect/respect existing ones)
- Generate **`pubspec_overrides.yaml`** or otherwise link packages
- Provide cross-script composition or sip-style `${{ }}` **script** references
  (use a YAML list for in-script steps, or shell `&&` between `ripple run`
  invocations). `{{key}}` placeholders are only for the `replacements` map.
- Discover packages by anything other than `pubspec.yaml` presence under
  include entries (globs and optional `workspace:` expansions) after exclude
- Publish to pub.dev as the v1 distribution channel (use git tags with
  `dart install` as above)
