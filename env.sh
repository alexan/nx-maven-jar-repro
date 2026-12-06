# source this: isolates HOME / ~/.m2 inside the repro folder
REPRO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export HOME=$REPRO_ROOT/fakehome
export JAVA_TOOL_OPTIONS="-Duser.home=$HOME"
mkdir -p "$HOME/.m2"
cat > "$HOME/.m2/settings.xml" <<XML
<settings><localRepository>$HOME/.m2/repository</localRepository></settings>
XML
export NX_DAEMON=false NX_NO_CLOUD=true NX_TUI=false
unset MAVEN_OPTS
