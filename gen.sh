#!/usr/bin/env bash
# Generates root aggregator, parent and N jar modules. Usage: ./gen.sh [NUM_LIBS]
set -e
cd "$(dirname "$0")"
N=${1:-4}
LIBS=""; for i in $(seq 1 $N); do LIBS="$LIBS lib-$i"; done
APPS="app-x app-y"
rm -rf lib-* app-*
{
cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://maven.apache.org/POM/4.0.0 https://maven.apache.org/xsd/maven-4.0.0.xsd">
  <modelVersion>4.0.0</modelVersion>
  <groupId>com.example.repro</groupId>
  <artifactId>root</artifactId>
  <version>1.0.0-SNAPSHOT</version>
  <packaging>pom</packaging>
  <modules>
    <module>parent</module>
EOF
for m in $LIBS $APPS; do echo "    <module>$m</module>"; done
cat <<EOF
  </modules>
</project>
EOF
} > pom.xml
for m in $LIBS $APPS; do
  pkg=$(echo $m | tr -d -)
  cls=$(echo $pkg | awk '{print toupper(substr($0,1,1)) substr($0,2)}')
  mkdir -p $m/src/main/java/com/example/$pkg $m/src/test/java/com/example/$pkg
  deps=""
  case $m in
    app-x) deps="lib-1 lib-2";;
    app-y) deps="lib-3 lib-4";;
  esac
  depxml=""
  for d in $deps; do depxml="$depxml
    <dependency><groupId>com.example.repro</groupId><artifactId>$d</artifactId><version>1.0.0-SNAPSHOT</version></dependency>"; done
  cat > $m/pom.xml <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://maven.apache.org/POM/4.0.0 https://maven.apache.org/xsd/maven-4.0.0.xsd">
  <modelVersion>4.0.0</modelVersion>
  <parent>
    <groupId>com.example.repro</groupId>
    <artifactId>parent</artifactId>
    <version>1.0.0-SNAPSHOT</version>
    <relativePath>../parent/pom.xml</relativePath>
  </parent>
  <artifactId>$m</artifactId>
  <dependencies>$depxml
  </dependencies>
</project>
EOF
  cat > $m/src/main/java/com/example/$pkg/$cls.java <<EOF
package com.example.$pkg;

public class $cls {
    public static String name() { return "$m"; }
}
EOF
  cat > $m/src/test/java/com/example/$pkg/${cls}Test.java <<EOF
package com.example.$pkg;

import static org.junit.jupiter.api.Assertions.assertEquals;
import org.junit.jupiter.api.Test;

class ${cls}Test {
    @Test
    void name() { assertEquals("$m", $cls.name()); }
}
EOF
done
