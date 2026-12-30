#!/bin/bash
# ouro/install.sh          puts our helper (and the small server change) into BlueBubbles on this Mac, and keeps them there through updates
# ouro/install.sh --undo   puts back what BlueBubbles came with, and stops keeping ours there
# Run it as the user Messages and BlueBubbles run as. It restarts Messages, and BlueBubbles too when the server part changes.
# A helper it doesn't know is left alone: BlueBubbles may have released one with these fixes in it.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd); app=${BLUEBUBBLES_APP:-/Applications/BlueBubbles.app}
home=${OURO_BLUEBUBBLES_HOME:-$HOME/Library/Application Support/ouro-bluebubbles}; label=bot.ouro.bluebubbles-fixes; job=$HOME/Library/LaunchAgents/$label.plist
res=$app/Contents/Resources; lib=$res/appResources/private-api/macos11/BlueBubblesHelper.dylib; asar=$res/app.asar; uid=$(id -u)
STOCK=6FBA5F6D-DDF9-3461-9DC7-D3843FFBE459   # the arm64e build of 0.0.21, which BlueBubbles 1.9.9 to 1.9.12 ship. Signing it again keeps this id.
OURS="9922365F-9299-3C3B-927E-3903A9C970A4 C798A0D1-296C-3DF4-9E33-5B77FB68DB01"  # two builds of ours from before build.sh marked them
say() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*"; }
die() { say "$*"; exit 1; }
xcode-select -p >/dev/null 2>&1 || die "this needs Apple's command line tools: xcode-select --install"
id_of() { dwarfdump --uuid "$1" 2>/dev/null | awk '/\(arm64e\)/{print $2}'; }
ours() { grep -aq 'ouro-helper:' "$1" || [[ " $OURS " == *" $(id_of "$1") "* ]]; }
version() { plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist"; }
real() { [ -z "${BLUEBUBBLES_APP:-}" ]; }    # a copy of the app, for a try-out: change its files, restart nothing
messages() { pgrep -x -U "$uid" Messages | head -1; }
put() { cp "$1" "$2.new" && chmod 755 "$2.new" && mv -f "$2.new" "$2" || { rm -f "$2.new"; return 1; }; }     # beside it first, so a refusal changes nothing
put_helper() { put "$1" "$lib" && printf %s "$(md5 -q "$1")" > "$lib.md5"; }
connected() {                                # $1: the Messages that ran before
  local port=$((45670 + uid - 501)) now t s=$SECONDS; [ $port -lt 45670 ] && port=45670; [ $port -gt 65535 ] && port=65535
  for t in $(seq 1 90); do sleep 2; now=$(messages); [ -n "$now" ] && [ "$now" != "$1" ] || continue
    lsof -nP -a -p "$now" -iTCP:$port -sTCP:ESTABLISHED >/dev/null 2>&1 && { say "the helper is connected again after about $((SECONDS - s)) s"; return 0; }; done; return 1; }
restart() {                                  # $1: "server" when BlueBubbles itself has to start again
  real || return 0; local before; before=$(messages)
  if [ "$1" = server ] || ! pgrep -x -U "$uid" BlueBubbles >/dev/null; then
    pkill -x -U "$uid" BlueBubbles; for _ in $(seq 1 30); do pgrep -x -U "$uid" BlueBubbles >/dev/null || break; sleep 1; done
    pkill -9 -x -U "$uid" BlueBubbles; open -a "$app"
  elif [ -n "$before" ]; then kill "$before"; fi        # BlueBubbles starts Messages again by itself
  connected "$before"; }

if [ "${1:-}" = --undo ]; then
  launchctl bootout "gui/$uid/$label" 2>/dev/null; rm -f "$job"
  b="$home/before-$(version)"; [ -f "$b/helper.dylib" ] || die "nothing kept from BlueBubbles $(version), so nothing to put back; download BlueBubbles again instead"
  put_helper "$b/helper.dylib" || die "macOS refused the change"; what=messages
  [ -f "$b/app.asar" ] && { put "$b/app.asar" "$asar" || die "macOS refused the change"; what=server; }
  restart $what || die "BlueBubbles' own files are back, but the helper hasn't connected"; say "BlueBubbles is as it came"; exit 0
fi

new=$here/BlueBubblesHelper.dylib; [ -f "$new" ] || die "no BlueBubblesHelper.dylib beside this script: download a release, or run build.sh on this folder first"
[ -f "$lib" ] || die "BlueBubbles isn't in $app"
if [ "$here" != "$home" ]; then mkdir -p "$home"; cp "$here/install.sh" "$here/patch-server.py" "$new" "$home/" || die "couldn't write $home"; fi
is=$(id_of "$lib"); want=$(id_of "$new"); b="$home/before-$(version)"; mkdir -p "$b"; changed=; t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
cp "$lib" "$t/helper.dylib"
if [ "$is" = "$want" ]; then say "helper: already ours"
elif [ "$is" = $STOCK ] || ours "$lib"; then
  [ "$is" = $STOCK ] && cp "$lib" "$b/helper.dylib"
  put_helper "$new" || die "macOS refused the change; nothing changed"; changed=messages; say "helper: ours is in"
else die "helper: BlueBubbles $(version) has one this doesn't know ($is), left alone. Check whether it has both fixes; if so, run --undo and drop the fork."; fi
python3 "$here/patch-server.py" "$asar" "$t/app.asar"; r=$?
case $r in
  0) cp "$asar" "$t/old.asar"; [ -f "$b/app.asar" ] || cp "$asar" "$b/app.asar"
     if put "$t/app.asar" "$asar"; then changed=server; say "server: passes text styles on now"; else say "server: macOS refused the change, so replies stay without text styles"; fi;;
  3) say "server: already passes text styles on";;
  *) say "server: BlueBubbles $(version) looks different inside, so replies stay without text styles until patch-server.py knows it";;
esac
if [ -n "$changed" ] && ! restart $changed; then
  say "the helper didn't connect; putting back what was there"
  put_helper "$t/helper.dylib"; [ -f "$t/old.asar" ] && put "$t/old.asar" "$asar"; restart $changed || say "STILL NOT CONNECTED with the old files"; exit 1
fi
if real && [ "$here" != "$home" ]; then      # run again whenever BlueBubbles' files change, so an update can't quietly undo this
  mkdir -p "$(dirname "$job")"; cat > "$job" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>$label</string>
<key>ProgramArguments</key><array><string>/bin/bash</string><string>-c</string><string>sleep 60; exec "\$0"</string><string>$home/install.sh</string></array>
<key>WatchPaths</key><array><string>$asar</string><string>$lib</string></array><key>RunAtLoad</key><true/>
<key>StandardOutPath</key><string>$home/install.log</string><key>StandardErrorPath</key><string>$home/install.log</string></dict></plist>
P
  launchctl bootout "gui/$uid/$label" 2>/dev/null; sleep 1; launchctl bootstrap "gui/$uid" "$job" && say "an update of BlueBubbles gets them back by itself; the log is $home/install.log"
fi
[ $r = 0 ] || [ $r = 3 ] || exit 2
