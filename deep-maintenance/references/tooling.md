# Tooling by ecosystem

**Order of preference:** (1) the exact commands CI runs, (2) the project's own scripts
(`package.json`, `Makefile`, `justfile`, `Taskfile`, `pyproject` scripts), (3) the
generic commands below. Use only tools that are already installed or declared in the
project. A missing tool is a "suggested tooling" line in the report, not something to
install silently.

Detect the package manager from the lockfile, not by guessing:
`pnpm-lock.yaml` → pnpm, `yarn.lock` → yarn, `bun.lockb`/`bun.lock` → bun,
`package-lock.json` → npm, `uv.lock` → uv, `poetry.lock` → poetry, `Pipfile.lock` →
pipenv, `requirements*.txt` → pip.

Monorepos: run checks per workspace/package when the root has no aggregate command
(`pnpm -r`, `turbo run`, `nx affected`, `dotnet test <sln>`, `cargo test --workspace`,
`go test ./...`).

## JavaScript / TypeScript

| Check | Command (pick the one matching the project) |
|---|---|
| Install | `npm ci` · `pnpm install --frozen-lockfile` · `yarn install --immutable` · `bun install --frozen-lockfile` |
| Build | `<pm> run build` |
| Types | `<pm> exec tsc --noEmit` (or `-p <tsconfig>` per package) |
| Lint | `<pm> run lint` · `<pm> exec eslint . --max-warnings=0` · `biome check .` |
| Tests | `<pm> test` · `vitest run --coverage` · `jest --coverage` · `playwright test` (only if CI runs it) |
| Vulns | `npm audit --omit=dev` · `pnpm audit --prod` · `yarn npm audit` |
| Outdated | `<pm> outdated` |
| Dead code / unused deps | `knip` (best single tool) · `ts-prune` · `depcheck` |
| Duplication | `jscpd --min-lines 8 --reporters json <src>` |
| Boundaries / cycles | `dependency-cruiser` · `madge --circular <src>` |

## Python

| Check | Command |
|---|---|
| Install | `uv sync --frozen` · `poetry sync` (Poetry ≥ 2.0; `poetry install --sync` on 1.x) · `pip install -r requirements.txt` |
| Types | `mypy <pkg>` · `pyright` |
| Lint | `ruff check .` · `ruff format --check .` · `flake8` · `pylint <pkg>` |
| Tests | `pytest -q --cov=<pkg> --cov-report=term-missing` (add `-p no:randomly` only if CI does) |
| Vulns | `pip-audit` · `uv pip audit` · `safety check` |
| Outdated | `uv pip list --outdated` · `pip list --outdated` · `poetry show --outdated` |
| Dead code | `vulture <pkg> --min-confidence 80` |
| Complexity | `radon cc -s -n C <pkg>` · `lizard <pkg>` |
| Boundaries | `import-linter` (`lint-imports`) |

## .NET (C#/F#)

| Check | Command |
|---|---|
| Restore / build | `dotnet restore` · `dotnet build -warnaserror` (only if CI does) |
| Format / analyzers | `dotnet format --verify-no-changes` |
| Tests | `dotnet test --collect:"XPlat Code Coverage"` |
| Vulns | `dotnet list package --vulnerable --include-transitive` |
| Outdated | `dotnet list package --outdated` |
| Deprecated | `dotnet list package --deprecated` |

## Go

| Check | Command |
|---|---|
| Build / vet | `go build ./...` · `go vet ./...` |
| Lint | `golangci-lint run` · `staticcheck ./...` |
| Tests | `go test -race -cover ./...` |
| Vulns | `govulncheck ./...` |
| Dead code | `deadcode ./...` |
| Tidy | `go mod tidy -diff` (Go ≥ 1.23) or check `git diff` after `go mod tidy` |

## Rust

| Check | Command |
|---|---|
| Build / lint | `cargo build --all-targets` · `cargo clippy --all-targets -- -D warnings` · `cargo fmt --check` |
| Tests | `cargo test --workspace` |
| Vulns / licenses | `cargo audit` · `cargo deny check` |
| Unused deps | `cargo machete` · `cargo udeps` (nightly) |

## Java / Kotlin

| Check | Command |
|---|---|
| Build + tests | `./gradlew check` · `./mvnw verify` |
| Static analysis | `spotbugs`, `pmd`, `detekt`, `ktlint` (as configured) |
| Vulns | `./gradlew dependencyCheckAnalyze` · `mvn org.owasp:dependency-check-maven:check` |
| Outdated | `./gradlew dependencyUpdates` · `./mvnw versions:display-dependency-updates` |
| Architecture | ArchUnit tests |

## Language-agnostic

| Check | Tool |
|---|---|
| Secrets | `gitleaks detect --source "<WT>" --redact --no-banner --exit-code 0 --report-format json --report-path "<RUN_DIR>/gitleaks.json"` (on v8.19+, `gitleaks git "<WT>" …` instead of `detect --source`). Always pass the path: the shell's directory may be the user's checkout. Without `--exit-code 0`, exit code 1 means "leaks found", not a tool failure. Without a report file gitleaks prints only a count; read only `File`, `StartLine` and `RuleID` from the JSON. Always `--redact`: without it the full secret is written. `trufflehog` prints raw secrets; if it is the only scanner, run it with `--json` and keep only the detector name, file and line from each result, never the `Raw` fields |
| Vulns across lockfiles | `osv-scanner scan -r .` |
| SAST | `semgrep scan --config p/default --metrics=off --json --output "<RUN_DIR>/semgrep.json" "<WT>"` (`--config auto` needs metrics on, so it refuses `--metrics=off`). Its text output prints matched source lines, secrets included, so write JSON to a file and read only `path`, `start.line` and `check_id` |
| Duplication | `jscpd` (works for most languages) |
| Complexity | `lizard -C 15 -w <src>` (many languages, warnings only) |
| IaC | `checkov -d .` · `tflint` |
| Containers | `hadolint Dockerfile` · `trivy fs --scanners vuln,misconfig "<WT>"` (its default secret scanner prints matches; gitleaks covers secrets) |

## repo_metrics.py output

The `--out` file of `scripts/repo_metrics.py` contains:

- `summary`: counts of suppressions, type escapes, skipped/focused tests, debug
  leftovers, empty catches and TODO markers, file and line counts, excluded counts,
  and the `checks` passed with `--checks`. `examples` has sample locations per
  category; `large_files` and `hotspots` (churn × size) list the top files.
- `delta`: changes against the previous history line, including check results
  (`checks.coverage_pct`, `checks.build: {from, to}`, …) and `checks.new_flaky_tests`.
  This is the "vs last run" data.
- `review_units` (with `--units`): **every** tracked source and test file, in units of
  ≤ ~4,000 lines that follow the directory tree.
- `excluded`: files not reviewed, by reason: `excluded_dirs` (`vendor/`,
  `third_party/`, `generated/`, `node_modules/`, top-level `build/`, `dist/`, `obj/`, and
  top-level `bin/` in .NET repos only), `unreadable` (files that couldn't be opened:
  list each one in the coverage section),
  `vendored` (`.js`/`.css` in web-root vendor folders such as `wwwroot/lib`, `static/vendor`, or
  `linguist-vendored` in `.gitattributes`), `generated` (`linguist-generated`,
  scaffolded EF Core migrations, generated-file headers) and `minified` (JS whose text
  sits almost entirely in very long lines). List them in the report's coverage
  section. An explicit `-linguist-vendored` or `-linguist-generated` in
  `.gitattributes` (either one) keeps a file in, overriding every heuristic (folder,
  filename, header, minified); an explicit `linguist-vendored`/`linguist-generated`
  always excludes it. For vendored or generated code the script missed, suggest marking it
  in `.gitattributes` and leave it out of the units.
- `unreviewed_by_ext`: tracked files that are not source code by the script's list
  (docs, data, styles, config, images…), counted by extension. Name the main ones in
  the report's coverage section, so it is clear what the pass did not look at.
- `oversized_files` per unit (and in the stdout summary): files larger than a whole
  unit, each in a unit of its own. Check each before Phase 2. It is usually
  third-party, bundled or generated code the filters missed (a copied library in an
  unusual folder, a bundle without `.min` in its name): drop it and list it as
  excluded, with the `.gitattributes` line that would exclude it next time. If it
  really is hand-written, keep it; it is a god-file finding, and its reviewer reviews
  it section by section.

## Interpreting results

- Treat **warnings that CI ignores** as signal, not failure: count them and track the
  trend in the report.
- An audit vulnerability in a dev-only dependency that never runs in production is
  low severity; say so instead of inflating the report.
- For coverage, the per-file numbers of recently changed and critical files matter far
  more than the global percentage.
