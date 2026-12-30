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
id_of() { dwarfdump --uuid "$1" 2>/dev/null | awk '/\(arm64e\)/{print $2}'; }
ours() { grep -aq 'ouro-helper:' "$1" || [[ " $OURS " == *" $(id_of "$1") "* ]]; }
version() { plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist" 2>/dev/null; }
same_version() { [ "$(version)" = "$ver" ]; }
real() { [ -z "${BLUEBUBBLES_APP:-}" ]; }    # a copy of the app, for a try-out: change its files, restart nothing
messages() { pgrep -x -U "$uid" Messages | head -1; }
put() { cp "$1" "$2.new" && chmod 755 "$2.new" && mv -f "$2.new" "$2" || { rm -f "$2.new"; return 1; }; }     # beside it first, so a refusal or a full disk changes nothing
put_helper() { put "$1" "$lib" && printf %s "$(md5 -q "$1")" > "$lib.md5"; }
settle() {                                   # an update may still be copying: wait until nothing has changed for a minute
  local was='' now quiet=0
  while [ $quiet -lt 6 ]; do sleep 10; now=$(stat -f '%z %m %i' "$asar" "$lib" "$app/Contents/Info.plist" 2>&1); [ "$now" = "$was" ] && quiet=$((quiet + 1)) || quiet=0; was=$now; done; }
connected() {                                # $1: the Messages that ran before
  local port=$((45670 + uid - 501)) now s=$SECONDS; [ $port -lt 45670 ] && port=45670; [ $port -gt 65535 ] && port=65535
  while [ $((SECONDS - s)) -lt 180 ]; do sleep 2; now=$(messages); [ -n "$now" ] && [ "$now" != "$1" ] || continue
    lsof -nP -a -p "$now" -iTCP:$port -sTCP:ESTABLISHED >/dev/null 2>&1 && { say "the helper is connected again after $((SECONDS - s)) s"; return 0; }; done; return 1; }
restart() {                                  # $1: "server" when BlueBubbles itself has to start again
  real || { [ -z "${OURO_PRETEND_DOWN:-}" ] || { [ "$OURO_PRETEND_DOWN" = styles ] && ! grep -aq textFormatting:tfmt "$asar"; }; return; }     # try-outs only
  local before; before=$(messages)
  if [ "$1" = server ] || ! pgrep -x -U "$uid" BlueBubbles >/dev/null; then
    pkill -x -U "$uid" BlueBubbles; for _ in $(seq 1 30); do pgrep -x -U "$uid" BlueBubbles >/dev/null || break; sleep 1; done
    pkill -9 -x -U "$uid" BlueBubbles; open -a "$app"
  elif [ -n "$before" ]; then kill "$before"; fi        # BlueBubbles starts Messages again by itself
  connected "$before"; }

case "${1:-}" in ''|--undo) ;; --after-update) settle;; *) die "usage: install.sh [--undo]";; esac
xcode-select -p >/dev/null 2>&1 || die "this needs Apple's command line tools. Run xcode-select --install, let that finish, then run this again."
[ -f "$lib" ] || die "BlueBubbles isn't in $app"
ver=$(version); [ -n "$ver" ] || die "can't read BlueBubbles' version"
b="$home/before-$ver"; bad="$b/did-not-connect"; unproven="$b/not-seen-connecting"; plain="$b/did-not-start-with-text-styles"
job_on() { [ ! -f "$job" ] || launchctl print "gui/$uid/$label" >/dev/null 2>&1 || launchctl bootstrap "gui/$uid" "$job"; }

if [ "${1:-}" = --undo ]; then
  [ -f "$b/helper.dylib" ] || die "nothing kept from BlueBubbles $ver. If ours is in, download BlueBubbles again; to stop keeping it there: launchctl bootout gui/$uid/$label; rm '$job'"
  real && { launchctl bootout "gui/$uid/$label" 2>/dev/null; rm -f "$job"; }; what=messages
  put_helper "$b/helper.dylib" || die "macOS refused the change"
  [ -f "$b/app.asar" ] && { put "$b/app.asar" "$asar" || die "macOS refused the change"; what=server; }
  restart $what || die "BlueBubbles' own files are back, but the helper hasn't connected"; say "BlueBubbles is as it came"; exit 0
fi

new=$here/BlueBubblesHelper.dylib; [ -f "$new" ] || die "no BlueBubblesHelper.dylib beside this script: download a release, or run build.sh on this folder first"
is=$(id_of "$lib"); want=$(id_of "$new"); [ -n "$want" ] && [ -n "$is" ] || die "dwarfdump can't read the helpers, so nothing changed"
by_hand=; [ "${1:-}" = --after-update ] || by_hand=1
[ -z "$by_hand" ] && [ "$(cat "$bad" 2>/dev/null)" = "$want" ] && die "this helper didn't connect in BlueBubbles $ver before, so it isn't tried again. Run the installer by hand to try once more."
mkdir -p "$b" && { [ -z "$by_hand" ] || rm -f "$bad" "$plain"; } || die "couldn't write $home"; changed=; tmp=$(mktemp -d) || exit 1; trap 'rm -rf "$tmp"' EXIT
if [ -n "$by_hand" ] && real; then trap 'rm -rf "$tmp"; job_on' EXIT; launchctl bootout "gui/$uid/$label" 2>/dev/null; fi     # so the job doesn't step in half way
cp "$lib" "$tmp/helper.dylib" || die "couldn't copy the helper that's there, so nothing changed"
if [ "$is" = "$want" ] && [ -f "$unproven" ] && [ -f "$b/helper.dylib" ]; then      # stopped before it was seen connecting, as in a restart of the Mac
  cp "$b/helper.dylib" "$tmp/helper.dylib" || die "couldn't read $b"; changed=messages; say "helper: ours is in, checking that it connects"
elif [ "$is" = "$want" ]; then say "helper: already ours"
elif [ "$is" = $STOCK ] || ours "$lib"; then
  [ "$is" != $STOCK ] || put "$lib" "$b/helper.dylib" || die "couldn't keep a copy of BlueBubbles' own helper, so nothing changed"
  touch "$unproven" || die "couldn't write $home"
  put_helper "$new" || die "macOS refused the change; nothing changed"; changed=messages; say "helper: ours is in"
else die "helper: BlueBubbles $ver has one this doesn't know ($is), left alone. Check whether it has both fixes. If so, this fork isn't needed any more."; fi
if [ -f "$plain" ]; then r=4; else python3 "$here/patch-server.py" "$asar" "$tmp/app.asar"; r=$?; fi
case $r in
  0) if cp "$asar" "$tmp/old.asar" && put "$asar" "$b/app.asar" && same_version && put "$tmp/app.asar" "$asar"; then changed=server; say "server: passes text styles on now"
     else rm -f "$tmp/old.asar"; r=1; say "server: couldn't change it, so replies stay without text styles"; fi;;
  3) say "server: already passes text styles on";;
  4) say "server: BlueBubbles $ver didn't start with text styles before, so replies stay without them";;
  *) say "server: BlueBubbles $ver looks different inside, so replies stay without text styles until patch-server.py knows it";;
esac
up=1; [ -z "$changed" ] || restart $changed || up=
if [ -z "$up" ] && [ -f "$tmp/old.asar" ] && same_version; then      # perhaps it's the server change: without it, is the helper fine?
  say "nothing connected; trying again without the server change"; put "$tmp/old.asar" "$asar"
  if restart server; then up=1; r=4; touch "$plain"; say "server: BlueBubbles $ver doesn't start with text styles, so replies stay without them"; fi
fi
if [ -z "$up" ]; then
  same_version || die "BlueBubbles was updated meanwhile, so its files stay as they are"
  echo "$want" > "$bad"; say "the helper didn't connect; putting back what was there"
  put_helper "$tmp/helper.dylib"; rm -f "$unproven"; restart messages || say "STILL NOT CONNECTED with the old files"; exit 1
fi
rm -f "$unproven"
if [ "$here" != "$home" ]; then put "$new" "$home/BlueBubblesHelper.dylib" && put "$here/patch-server.py" "$home/patch-server.py" && put "$here/install.sh" "$home/install.sh" || die "it's in, but couldn't be kept in $home, so an update of BlueBubbles will undo it"; fi     # only once it has worked
if real && [ "$here" != "$home" ]; then      # run again whenever BlueBubbles' files change, so an update can't quietly undo this
  mkdir -p "$(dirname "$job")"; cat > "$job" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>$label</string>
<key>ProgramArguments</key><array><string>/bin/bash</string><string>$home/install.sh</string><string>--after-update</string></array>
<key>WatchPaths</key><array><string>$asar</string><string>$lib</string></array><key>RunAtLoad</key><true/>
<key>StandardOutPath</key><string>$home/install.log</string><key>StandardErrorPath</key><string>$home/install.log</string></dict></plist>
P
  launchctl bootstrap "gui/$uid" "$job" && say "an update of BlueBubbles gets them back by itself; the log is $home/install.log" || die "it's in, but the job that puts it back after an update didn't start"
fi
[ $r = 0 ] || [ $r = 3 ] || exit 2
