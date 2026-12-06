#!/usr/bin/env bash
# Re-reads the logs written by check.sh and prints one row per variant and nx version.
# Usage: ./summarize.sh            (reads logs/nx<version>-<variant>-run<n>.log)
#
# Columns
#   fail      runs with a non-zero exit code / runs
#   jar-err   runs with "maven-jar-plugin ... You have to use a classifier"
#   inst-err  runs with "maven-install-plugin ... did not assign a file to the build artifact"
#   jvms>1    runs in which Nx started more than one batch-runner JVM for the one command
#             (a second JVM means Nx re-ran tasks whose results it never received)
#   lost      distinct tasks whose NX_RESULT line went to stdout instead of the runner's
#             stderr, min-max over the runs
cd "$(dirname "$0")"
printf '| nx | variant | fail | jar-err | inst-err | jvms>1 | lost results (min-max) |\n|---|---|---|---|---|---|---|\n'
for nxv in $(ls logs/nx*-run*.log 2>/dev/null | grep -v setup | sed -E 's#logs/nx([0-9.]+)-.*#\1#' | sort -uV); do
  for v in $(ls logs/nx$nxv-*-run*.log | grep -v setup | sed -E "s#logs/nx$nxv-([A-Z][0-9])-run.*#\1#" | sort -u); do
    runs=0 fail=0 jar=0 inst=0 multi=0 lmin=999999 lmax=0
    for log in logs/nx$nxv-$v-run*.log; do
      [[ $log == *setup* ]] && continue
      runs=$((runs+1))
      grep -q -E '^ NX   (Running target .* failed|.* failed$)' "$log" && fail=$((fail+1))
      grep -q 'You have to use a classifier' "$log" && jar=$((jar+1))
      grep -q 'did not assign a file to the build artifact' "$log" && inst=$((inst+1))
      starts=$(grep -c 'Starting Nx Maven batch execution' "$log")
      waves=$(grep -c -E '^ NX   Running [0-9]+ tasks? with @nx/maven:maven' "$log")
      [ "$starts" -gt 1 ] || [ "$waves" -gt 1 ] && multi=$((multi+1))
      lost=$(awk '/\[Maven Batch\] (Process exited|Failed task outputs)/{exit} /^NX_RESULT:\{"task":"/{match($0,/"task":"[^"]*"/); print substr($0,RSTART,RLENGTH)}' "$log" | sort -u | wc -l | tr -d ' ')
      [ "$lost" -lt "$lmin" ] && lmin=$lost
      [ "$lost" -gt "$lmax" ] && lmax=$lost
    done
    printf '| %s | %s | %d/%d | %d/%d | %d/%d | %d/%d | %s-%s |\n' "$nxv" "$v" "$fail" "$runs" "$jar" "$runs" "$inst" "$runs" "$multi" "$runs" "$lmin" "$lmax"
  done
done
