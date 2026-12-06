# Minimal repro: @nx/maven `package` fails with "use a classifier" (stale build state + lost batch results)

Built 2026-12-06 with `nx`/`@nx/maven` 24.0.6 and 24.1.1, Maven 3.10.2 (wrapper), Java 21.0.2
(Corretto), macOS arm64, 16 CPUs.

## Result in short

Two defects combine; both are verified here.

1. **Stale build state (deterministic, batch and non-batch).** After a `package`,
   `target/nx-build-state.json` records `mainArtifact.file = target/<artifact>.jar`. When a later
   `package` task starts in a Maven run in which `compile` of that project does not run first, the
   recorded state is applied back to the project. If the jar exists, `project.getArtifact().getFile()`
   is an existing file, and `maven-jar-plugin:3.4.2:jar` builds the jar and then throws
   `You have to use a classifier to attach supplemental artifacts to the project instead of replacing them.`
   Variants P1–P4, S1, S2: 100 % failures, also with `--batch=false` / `NX_BATCH_MODE=false`.
2. **Lost task results in the Maven 3 batch runner (intermittent).** While one task is inside Maven,
   `System.err` of the whole JVM is redirected into that task's output. A task finishing on another
   worker thread writes its `NX_RESULT:` line there instead of to the stderr pipe Nx reads. Nx never
   gets the result and runs the task again in a new batch-runner JVM ("wave"). A re-run `package`
   then meets condition 1. Variants A1–A3 (clean full build): re-run waves in every run, failures in
   7/9 runs (24.0.6) and 3/9 runs (24.1.1). Without the batch runner (A4, A5): 0/12.

A real CI run (Nx Agents) shows the same sequence: a `package` task succeeded in one wave, was run
again in the next wave and failed there with the classifier error (see the linked nx issue).

## Layout

| Path | Purpose |
|---|---|
| `pom.xml` | root aggregator (`parent`, `lib-1`…`lib-4`, `app-x`, `app-y`) |
| `parent/pom.xml` | plugin versions: maven-jar-plugin 3.4.2, surefire 3.5.2, compiler 3.14.0, install 3.1.4, junit 5.11.4 |
| `lib-*/`, `app-*/` | one trivial class + one JUnit test each; `app-x` → lib-1, lib-2; `app-y` → lib-3, lib-4 |
| `gen.sh` | regenerates the modules (`./gen.sh [NUM_LIBS]`, default 4) |
| `nx.json`, `package.json` | `nx` + `@nx/maven` 24.0.6, plugin registered, nothing else |
| `.mvn/wrapper`, `mvnw` | Maven wrapper pinned to Maven 3.10.2 |
| `env.sh` | isolation: `HOME`, `user.home` and the local repository inside `./fakehome`; Nx daemon and Nx Cloud off |
| `check.sh` | runs variants A/P/S, writes `logs/nx<version>-<variant>-run<n>.log` and `logs/summary-nx<version>.txt` |
| `summarize.sh` | builds the results table from those logs (`logs/results-table.md`) |
| `layouts.sh` | layout comparison (separate `parent` module vs. root = parent, both on spring-boot-starter-parent) → `layouts/A`, `layouts/B`, `logs/summary-layouts.txt` |
| `taskgraph.py` | prints roots and shared dependencies of an exported task graph (`logs/taskgraph-layout*.json`) |
| `logs/` | result summaries, task graphs and the logs cited below (first manual experiments in `logs/exploratory/`) |

## Steps

Requirements: Node 20+, Java 21 on `PATH`.

```bash
npm install
./check.sh 3          # ~30 min (the non-batch variants A4/A5 take ~2 min each)
./summarize.sh
./layouts.sh 3        # ~10 min
```

Defect 1 by hand (deterministic):

```bash
source ./env.sh
npx nx run com.example.repro:lib-1:package --batch=false --skip-nx-cache                 # jar + build state on disk
npx nx run com.example.repro:lib-1:package --exclude-task-dependencies --skip-nx-cache   # fails (S1)
npx nx run com.example.repro:lib-1:package --exclude-task-dependencies --batch=false --skip-nx-cache   # fails too (S2)
```

Defect 2 by hand (intermittent; look for more than one `Running N tasks with @nx/maven:maven` /
`Starting Nx Maven batch execution` per command and for lines starting with `NX_RESULT:`):

```bash
source ./env.sh
rm -rf */target && npx nx run-many -t install --skip-nx-cache
```

## Variants

All with `--skip-nx-cache`, Nx daemon off, after `rm -rf */target` and removal of the project's
artifacts from the local repository.

| Id | Command |
|---|---|
| A1 | `nx run-many -t install` (default `--parallel`, 3) |
| A2 | `nx run-many -t install --parallel 5` |
| A3 | `nx run-many -t install --parallel 1` |
| A4 | `nx run-many -t install --batch=false` |
| A5 | `NX_BATCH_MODE=false nx run-many -t install` |
| P1 | after `nx run-many -t package -p lib-1,lib-2 --batch=false`: `nx run-many -t package -p lib-1,lib-2 --exclude-task-dependencies` (a batch of exactly two `package` tasks) |
| P2 | P1 with `--parallel 1` |
| P3 | P1 with `--batch=false` |
| P4 | P1 with `NX_BATCH_MODE=false` |
| S1 | after `nx run lib-1:package --batch=false`: `nx run lib-1:package --exclude-task-dependencies` (one task) |
| S2 | S1 with `--batch=false` |

## Results

Three runs per variant and version. Columns: **fail** non-zero exit; **jar-err** "use a classifier";
**inst-err** `maven-install-plugin … did not assign a file to the build artifact` (the second text
from nrwl/nx#36949); **jvms>1** more than one batch-runner JVM for one command, i.e. Nx re-ran tasks;
**lost** distinct tasks whose `NX_RESULT` line reached stdout (before any failure dump), min–max.

| nx | variant | fail | jar-err | inst-err | jvms>1 | lost results (min-max) |
|---|---|---|---|---|---|---|
| 24.0.6 | A1 | 2/3 | 2/3 | 0/3 | 3/3 | 57-116 |
| 24.0.6 | A2 | 2/3 | 1/3 | 1/3 | 3/3 | 72-107 |
| 24.0.6 | A3 | 3/3 | 2/3 | 1/3 | 3/3 | 92-120 |
| 24.0.6 | A4 | 0/3 | 0/3 | 0/3 | 0/3 | 0-0 |
| 24.0.6 | A5 | 0/3 | 0/3 | 0/3 | 0/3 | 0-0 |
| 24.0.6 | P1 | 3/3 | 3/3 | 0/3 | 0/3 | 0-0 |
| 24.0.6 | P2 | 3/3 | 3/3 | 0/3 | 0/3 | 0-0 |
| 24.0.6 | P3 | 3/3 | 3/3 | 0/3 | 0/3 | 0-0 |
| 24.0.6 | P4 | 3/3 | 3/3 | 0/3 | 0/3 | 0-0 |
| 24.0.6 | S1 | 3/3 | 3/3 | 0/3 | 0/3 | 0-0 |
| 24.0.6 | S2 | 3/3 | 3/3 | 0/3 | 0/3 | 0-0 |
| 24.1.1 | A1 | 1/3 | 1/3 | 0/3 | 3/3 | 58-102 |
| 24.1.1 | A2 | 1/3 | 1/3 | 0/3 | 3/3 | 59-73 |
| 24.1.1 | A3 | 1/3 | 0/3 | 1/3 | 3/3 | 77-110 |
| 24.1.1 | A4 | 0/3 | 0/3 | 0/3 | 0/3 | 0-0 |
| 24.1.1 | A5 | 0/3 | 0/3 | 0/3 | 0/3 | 0-0 |
| 24.1.1 | P1 | 3/3 | 3/3 | 0/3 | 0/3 | 0-1 |
| 24.1.1 | P2 | 3/3 | 3/3 | 0/3 | 0/3 | 0-1 |
| 24.1.1 | P3 | 3/3 | 3/3 | 0/3 | 0/3 | 0-0 |
| 24.1.1 | P4 | 3/3 | 3/3 | 0/3 | 0/3 | 0-0 |
| 24.1.1 | S1 | 3/3 | 3/3 | 0/3 | 0/3 | 0-0 |
| 24.1.1 | S2 | 3/3 | 3/3 | 0/3 | 0/3 | 0-0 |

Reading: in batch mode every clean full build (A1–A3) re-ran tasks in later waves, with
`--parallel 1` as well. Whether a run then fails depends on which tasks get re-run. P and S show that
the stale state alone is enough, with and without the batch runner; in P1/P2 both `package` tasks fail
together in the first and only JVM.

### Layout comparison (nx 24.0.6, 3 runs each, `layouts.sh`)

Both layouts inherit `spring-boot-starter-parent` 3.5.16 (the log shows `maven-jar-plugin:3.4.2`).
A = root aggregator (packaging pom, only `<modules>`) plus a separate `parent` module that all jar
modules inherit. B = the root pom is aggregator and parent; no `parent` module.

| Layout | tasks in `install` graph | task-graph roots | shared dependency chain of every module's tasks | A1 (clean full build, batch) fail | A1 jar-err | A1 jvms>1 | P1 fail / jar-err |
|---|---|---|---|---|---|---|---|
| A (separate `parent`) | 176 | `parent:validate`, `root:validate` | all 22 phase tasks of `parent` (`parent:validate` … `parent:install`); every `<module>:validate` depends on `parent:install`; `root:*` is not needed by any module | 0/3 | 0/3 | 3/3 | 3/3 / 3/3 |
| B (root = parent) | 154 | `root:validate` | all 22 phase tasks of `root` (`root:validate` … `root:install`); every `<module>:validate` depends on `root:install` | 2/3 | 2/3 | 3/3 | 3/3 / 3/3 |

Both layouts re-ran tasks in every batch run (lost results per run: A 66–98, B 58–83). With three
runs each, the 0/3 vs. 2/3 difference in A1 is not enough to say that the layout changes the failure
rate. P1 fails in both layouts every time.

## Evidence and source references

Verified in this repro (only the logs named here are committed; `check.sh` and `layouts.sh` regenerate the rest):

1. **Results reach stdout and the tasks run again.**
   - `logs/exploratory/nx24.0.6-A3-run1.log`: in the first wave (`Running 176 tasks`), 76 distinct tasks
     have their `NX_RESULT:` line on stdout; the next wave is `Running 76 tasks`.
   - `logs/exploratory/nx24.0.6-C4-run1.log` (setup: batch `package-ci` of lib-1/lib-2, then both jars
     deleted, then `nx run-many -t package -p lib-1,lib-2 --exclude-task-dependencies`): `lib-1:package`
     builds its jar on `[Thread-0]`, its `NX_RESULT` line appears on stdout while `[Thread-1]` builds
     lib-2, Nx starts a second runner (`Starting Nx Maven batch execution (1 tasks)`) for
     `lib-1:package`, which fails in 484 ms with the classifier error. The jar it trips over was built
     by the first, lost run.
2. **Stale build state alone fails `package`.** S1/S2, P1–P4 fail on every run. With
   `--batch=false` the nx Maven plugin goal `dev.nx.maven:nx-maven-plugin:0.0.21:apply` logs
   `Applying build state to 4 projects...` right before the failing `jar:jar` (`logs/nx24.0.6-P3-run1.log`).
3. **`compile` in the same run hides it.** When `compile` runs before `package` in the same Maven run,
   Maven logs `Overwriting artifact's file from …/<artifact>.jar to …/target/classes` and `package`
   succeeds (`logs/exploratory/nx24.0.6-A3-run1.log`, waves 2 and 3).
4. **`--parallel` does not decide it.** A3 and P2 (`--parallel 1`) fail as well. The batch runner sizes
   its own thread pool by `availableProcessors()`.

Source (nrwl/nx tag 24.0.6; the listed batch-runner files are identical in 24.1.1 and on `master`,
checked 2026-12-06):

- `packages/maven/batch-runner/src/main/kotlin/dev/nx/maven/runner/MavenInvokerRunner.kt`
  L44–47 (thread pool = `availableProcessors()`), L90–98 (`executeSingleTask`, then `emitResult`,
  outside any lock), L304 (`System.err.println("NX_RESULT:$json")`).
- `packages/maven/batch-runner-adapters/maven3/src/main/kotlin/dev/nx/maven/adapter/maven3/CachingMaven3Invoker.kt`
  L86–87 (`@Synchronized invoke`), L99–100 (`System.setOut` / `System.setErr` for the whole JVM during
  the Maven invocation), L126–127 (restore).
- `packages/maven/batch-runner/src/main/kotlin/dev/nx/maven/runner/ResidentMavenExecutor.kt` L80 and
  `TeeOutputStream.kt` L11 (tee to whatever `System.out` is when the stream is created).
- `packages/nx/src/tasks-runner/task-orchestrator.ts` L980, L999: tasks "left out by the executor
  stay incomplete and go again" in the next wave.
- `packages/maven/batch-runner-adapters/maven3/src/main/kotlin/dev/nx/maven/adapter/maven3/NxMaven3.kt`
  L106 (`applyBuildStates` for all projects when the graph cache is set up), L190 (for the selected
  projects before every invocation).
- `packages/maven/shared/src/main/kotlin/dev/nx/maven/shared/BuildStateApplier.kt` L146–151
  (`project.artifact.file = <mainArtifact.file>` if that file exists; missing files are skipped).
- maven-jar-plugin 3.4.2 `AbstractJarMojo.java` L345–364 (sources jar from Maven Central):
  `createArchive()`, then throw if `project.getArtifact().getFile()` is an existing file.

Not verified:

- How the jar and the state got onto the agent before the failing wave in CI beyond what the agent log
  shows (one `package` that succeeded and was re-run). Whether cache restores of other targets also
  create condition 1 was not tested.
- Why `--parallel 1` made the CI build pass.
- Maven 4 (`Maven4AdapterInvoker`) was not tested.
- The non-batch plugin `nx-maven-plugin` 0.0.21 is resolved from Maven Central; its source was not
  compared with the batch runner's `BuildStateApplier`.
- One exploratory non-batch run (`logs/exploratory/nx24.0.6-C3-run1.log`, setup by a batch
  `package-ci`) passed although P3/S2 fail; not investigated.
- Whether deleting `target/*.jar` before such a `package` avoids defect 1 (expected from
  `BuildStateApplier`, not tested on its own).

<sub>AI-assisted</sub>
