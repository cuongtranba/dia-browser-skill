#!/usr/bin/env bash
# What a picture or an Accessibility read of Dia can see right now.
#
#   dia-screen.sh state             "ok", "locked" or "display-asleep"; exits 1 unless ok
#   dia-screen.sh windows           Dia's on-screen windows, front to back: <window id> TAB <title>
#   dia-screen.sh shot [out.png]    a picture of Dia's front window only (screencapture -l),
#                                   never the whole screen; prints the file path
#
# While the session is locked or the display sleeps, CDP commands keep working, but
# screencapture returns the lock screen and Accessibility reads of Dia come back useless.
set -uo pipefail

jxa() { osascript -l JavaScript -e "$1" 2>/dev/null; }

state() {
  jxa '
    ObjC.import("CoreGraphics");
    const session = ObjC.castRefToObject($.CGSessionCopyCurrentDictionary());
    const locked = session.isNil() ? null : session.objectForKey("CGSSessionScreenIsLocked");
    if (locked && !locked.isNil() && locked.boolValue) "locked";
    else if ($.CGDisplayIsAsleep($.CGMainDisplayID())) "display-asleep";
    else "ok";'
}

windows() {
  jxa '
    ObjC.import("CoreGraphics");
    const list = ObjC.castRefToObject($.CGWindowListCopyWindowInfo(
      $.kCGWindowListOptionOnScreenOnly | $.kCGWindowListExcludeDesktopElements, 0));
    const rows = [];
    for (let i = 0; i < list.count; i++) {
      const w = list.objectAtIndex(i);
      if (w.objectForKey("kCGWindowOwnerName").js !== "Dia" || w.objectForKey("kCGWindowLayer").js !== 0) continue;
      const name = w.objectForKey("kCGWindowName");
      rows.push(w.objectForKey("kCGWindowNumber").js + "\t" + (name.isNil() ? "" : name.js));
    }
    rows.join("\n");'
}

case "${1:-}" in
  state)
    s="$(state)"
    echo "${s:-unknown}"
    [[ "$s" == ok ]]
    ;;
  windows)
    windows
    ;;
  shot)
    s="$(state)"
    if [[ "$s" != ok ]]; then
      echo "dia-screen: the screen is ${s:-in an unknown state}, so a picture would show the lock screen; ask the user to unlock (CDP commands keep working)" >&2
      exit 1
    fi
    id="$(windows | head -1 | cut -f1)"
    [[ -n "$id" ]] || { echo "dia-screen: Dia has no window on screen" >&2; exit 1; }
    out="${2:-${TMPDIR:-/tmp}/dia-window-$id.png}"
    screencapture -x -o -l "$id" "$out" || exit 1
    echo "$out"
    ;;
  *)
    echo "usage: dia-screen.sh state | windows | shot [out.png]" >&2
    exit 2
    ;;
esac
