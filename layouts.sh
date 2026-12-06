#!/usr/bin/env bash
# Layout comparison. Creates two standalone workspaces and runs the batch-mode variants in both:
#   layouts/A  root aggregator pom (packaging pom, only <modules>) + separate `parent` module
#              (packaging pom, inherits spring-boot-starter-parent); all jar modules inherit `parent`
#   layouts/B  root pom is aggregator AND parent of all jar modules (inherits
#              spring-boot-starter-parent); no separate `parent` module
# Both: lib-1..lib-4, app-x -> lib-1,lib-2, app-y -> lib-3,lib-4, same plugin pins as ../parent/pom.xml.
# Usage: ./layouts.sh [REPEATS]     (default 3; needs `npm install` in the main folder first)
set -u
cd "$(dirname "$0")"
MAIN=$PWD
REPEATS=${1:-3}
NXV=24.0.6
SB=3.5.16

gen_layout() { # $1 = A|B
  local L=$1 dir=layouts/$1
  rm -rf "$dir"; mkdir -p "$dir/.mvn/wrapper"
  cp mvnw "$dir/"; cp .mvn/wrapper/maven-wrapper.properties "$dir/.mvn/wrapper/"
  cp nx.json "$dir/"
  printf '{ "name": "layout-%s", "private": true, "devDependencies": { "nx": "%s", "@nx/maven": "%s" } }\n' "$L" "$NXV" "$NXV" >"$dir/package.json"
  local mods="lib-1 lib-2 lib-3 lib-4 app-x app-y"
  local common_parent_body
  common_parent_body=$(cat <<EOF
  <parent>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-parent</artifactId>
    <version>$SB</version>
    <relativePath/>
  </parent>
EOF
)
  local props_build
  props_build=$(sed -n '/<properties>/,/<\/build>/p' parent/pom.xml)
  if [ "$L" = A ]; then
    {
      echo '<?xml version="1.0" encoding="UTF-8"?>'
      echo '<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion>'
      echo '  <groupId>com.example.repro</groupId><artifactId>root</artifactId><version>1.0.0-SNAPSHOT</version><packaging>pom</packaging>'
      echo '  <modules><module>parent</module>'; for m in $mods; do echo "    <module>$m</module>"; done; echo '  </modules>'
      echo '</project>'
    } >"$dir/pom.xml"
    mkdir -p "$dir/parent"
    {
      echo '<?xml version="1.0" encoding="UTF-8"?>'
      echo '<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion>'
      echo "$common_parent_body"
      echo '  <groupId>com.example.repro</groupId><artifactId>parent</artifactId><version>1.0.0-SNAPSHOT</version><packaging>pom</packaging>'
      echo "$props_build"
      echo '</project>'
    } >"$dir/parent/pom.xml"
    PARENT_ID=parent; REL=../parent/pom.xml
  else
    {
      echo '<?xml version="1.0" encoding="UTF-8"?>'
      echo '<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion>'
      echo "$common_parent_body"
      echo '  <groupId>com.example.repro</groupId><artifactId>root</artifactId><version>1.0.0-SNAPSHOT</version><packaging>pom</packaging>'
      echo '  <modules>'; for m in $mods; do echo "    <module>$m</module>"; done; echo '  </modules>'
      echo "$props_build"
      echo '</project>'
    } >"$dir/pom.xml"
    PARENT_ID=root; REL=../pom.xml
  fi
  for m in $mods; do
    cp -R "$m" "$dir/$m"
    sed -i '' -e "s#<artifactId>parent</artifactId>#<artifactId>$PARENT_ID</artifactId>#" \
              -e "s#<relativePath>../parent/pom.xml</relativePath>#<relativePath>$REL</relativePath>#" "$dir/$m/pom.xml"
    rm -rf "$dir/$m/target"
  done
  (cd "$dir" && npm install --no-audit --no-fund >/dev/null 2>&1)
}

if [ "${GEN_ONLY:-}" = 1 ]; then gen_layout A; gen_layout B; exit 0; fi

# Isolated HOME shared with the main folder (Maven distribution + local repo in ./fakehome).
source ./env.sh

summary=logs/summary-layouts.txt
: >"$summary"
COMMON="--outputStyle=static --skip-nx-cache"
for L in A B; do
  gen_layout $L
  dir=layouts/$L
  (
    cd "$dir"
    rm -rf "$HOME/.m2/repository/com/example"
    # Task graph of the full build: which tasks every module depends on first.
    npx nx run-many -t install --graph="$MAIN/logs/taskgraph-layout$L.json" >/dev/null 2>&1
    for n in $(seq 1 "$REPEATS"); do
      for v in A1 P1; do
        rm -rf ./*/target "$HOME/.m2/repository/com/example"
        log="$MAIN/logs/layout$L-$v-run$n.log"
        if [ $v = A1 ]; then
          npx nx run-many -t install $COMMON 2>&1 | cut -c1-2000 >"$log"; rc=${PIPESTATUS[0]}
        else
          npx nx run-many -t package -p com.example.repro:lib-1,com.example.repro:lib-2 --batch=false $COMMON >"$log.setup" 2>&1
          npx nx run-many -t package -p com.example.repro:lib-1,com.example.repro:lib-2 --exclude-task-dependencies $COMMON 2>&1 | cut -c1-2000 >"$log"; rc=${PIPESTATUS[0]}
        fi
        jar=$(grep -c 'You have to use a classifier' "$log"); inst=$(grep -c 'did not assign a file' "$log")
        jvms=$(grep -c 'Starting Nx Maven batch execution' "$log")
        printf 'layout%s %s run%s exit=%s jvms=%s jar-err=%s inst-err=%s\n' "$L" "$v" "$n" "$rc" "$jvms" "$((jar>0))" "$((inst>0))" | tee -a "$MAIN/$summary"
      done
    done
    rm -rf ./*/target
  )
done
echo "== written $summary"
