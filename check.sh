#!/usr/bin/env bash
# Runs every variant of the @nx/maven "use a classifier" reproduction and prints
# one line per run. Usage: ./check.sh [REPEATS]   (default 3)
#
# Isolation: HOME, user.home and the Maven local repository point into ./fakehome
# (see env.sh); the Nx daemon and Nx Cloud are off and every nx call passes
# --skip-nx-cache, so neither ~/.m2 nor an Nx cache influences the result.
set -u
cd "$(dirname "$0")"
source ./env.sh
REPEATS=${1:-3}
NXV=$(node -p 'require("nx/package.json").version')
MVNV=$(./mvnw -v 2>/dev/null | grep -m1 'Apache Maven' | awk '{print $3}')
mkdir -p logs
SUMMARY=logs/summary-nx$NXV.txt
: >"$SUMMARY"

L="com.example.repro:lib"
NX="npx nx"
COMMON="--outputStyle=static --skip-nx-cache"

clean() { rm -rf ./*/target "$HOME/.m2/repository/com/example"; }

# Build lib-1 and lib-2 up to 'package' without the batch runner, so that
# target/classes, target/<artifact>.jar and target/nx-build-state.json exist.
setup_packaged() {
  clean
  $NX run-many -t package -p "$L-1,$L-2" --batch=false $COMMON >"logs/nx$NXV-$1-run$2-setup.log" 2>&1
}

# One summary line per run:
#   exit            exit code of the nx command
#   jvms            number of batch-runner JVMs started ("Starting Nx Maven batch execution")
#   leaked          NX_RESULT lines that reached stdout (they belong on the runner's stderr,
#                   which Nx reads; a line on stdout is a result Nx never received)
#   classifier      projects whose jar:jar failed with "You have to use a classifier"
result() {
  local v=$1 n=$2 log=$3 rc=$4 cls jvms leaked
  cls=$(grep -o 'maven-jar-plugin:3.4.2:jar (default-jar) on project [a-z0-9-]*: You have to use a classifier' "$log" \
        | sed -E 's/.*on project ([a-z0-9-]+).*/\1/' | sort -u | tr '\n' ' ')
  jvms=$(grep -c 'Starting Nx Maven batch execution' "$log")
  # Only count lines before Nx's own failure dump, which re-prints terminal output.
  leaked=$(awk '/\[Maven Batch\] (Process exited|Failed task outputs)/{exit} /^NX_RESULT:/{c++} END{print c+0}' "$log")
  printf '%-3s run%-2s exit=%-2s jvms=%-2s leaked=%-4s classifier=[%s]\n' "$v" "$n" "$rc" "$jvms" "$leaked" "${cls% }" | tee -a "$SUMMARY"
}

# run <variant> <run> <shell snippet>
run() {
  local v=$1 n=$2; shift 2
  local log="logs/nx$NXV-$v-run$n.log"
  # The batch runner copies output of other threads into every task's terminalOutput,
  # so logs grow quickly; keep the first 2000 characters of each line.
  ( eval "$*" ) 2>&1 | cut -c1-2000 >"$log"
  result "$v" "$n" "$log" "${PIPESTATUS[0]}"
}

echo "== nx/@nx/maven $NXV, Maven $MVNV, $(java -version 2>&1 | grep -m1 version), $(sysctl -n hw.ncpu 2>/dev/null || nproc) CPUs, repeats=$REPEATS" | tee -a "$SUMMARY"

for n in $(seq 1 "$REPEATS"); do
  # A: full build from a clean state, as a user would run it.
  clean; run A1 "$n" "$NX run-many -t install $COMMON"                    # default --parallel (3)
  clean; run A2 "$n" "$NX run-many -t install --parallel 5 $COMMON"
  clean; run A3 "$n" "$NX run-many -t install --parallel 1 $COMMON"
  clean; run A4 "$n" "$NX run-many -t install --batch=false $COMMON"
  clean; run A5 "$n" "NX_BATCH_MODE=false $NX run-many -t install $COMMON"

  # P: two independent 'package' tasks are the whole batch (their dependencies ran
  # earlier, as on an Nx Agent that receives only these two tasks).
  setup_packaged P1 "$n"; run P1 "$n" "$NX run-many -t package -p $L-1,$L-2 --exclude-task-dependencies $COMMON"
  setup_packaged P2 "$n"; run P2 "$n" "$NX run-many -t package -p $L-1,$L-2 --exclude-task-dependencies --parallel 1 $COMMON"
  setup_packaged P3 "$n"; run P3 "$n" "$NX run-many -t package -p $L-1,$L-2 --exclude-task-dependencies --batch=false $COMMON"
  setup_packaged P4 "$n"; run P4 "$n" "NX_BATCH_MODE=false $NX run-many -t package -p $L-1,$L-2 --exclude-task-dependencies $COMMON"

  # S: a single 'package' task in a fresh batch-runner JVM while target/<artifact>.jar and
  # target/nx-build-state.json (mainArtifact = that jar) are on disk. No concurrency involved;
  # this is what every re-run of a lost 'package' result looks like.
  setup_packaged S1 "$n"; run S1 "$n" "$NX run $L-1:package --exclude-task-dependencies $COMMON"
  setup_packaged S2 "$n"; run S2 "$n" "$NX run $L-1:package --exclude-task-dependencies --batch=false $COMMON"
done
clean
echo "== summary written to $SUMMARY"
