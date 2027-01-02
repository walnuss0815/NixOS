#!/usr/bin/env bash
# Self-test: drives every browser.sh command once against small local pages.
# shellcheck disable=SC1010 # "do" is a browser.sh command here
B=$(cd "$(dirname "$0")" && pwd)/browser.sh
D=$(mktemp -d /tmp/opencode/ubt.XXXX)/browser
W=$(mktemp -d /tmp/opencode/ubw.XXXX)
cat > "$W/index.html" <<'EOF'
<title>start</title><body style="margin:0">
<button style="position:absolute;left:0;top:0;width:100px;height:40px" onclick="document.title=confirm('Sure?')">Ask</button>
<select style="position:absolute;left:0;top:50px;width:100px;height:40px" onchange="document.title=this.value"><option>One<option>Two</select>
<input type=date style="position:absolute;left:0;top:100px;width:150px;height:40px" onchange="document.title=this.value">
<input id=t style="position:absolute;left:0;top:150px;width:150px;height:40px" oninput="document.title=this.value">
<a style="position:absolute;left:0;top:200px;width:100px;height:40px" target=_blank href="/two.html">tab</a>
<a style="position:absolute;left:0;top:250px;width:100px;height:40px" href="http://example.com/">ext</a>
<input type=file style="position:absolute;left:0;top:300px;width:200px;height:40px" onchange="document.title=this.files[0].name">
<button style="position:absolute;left:0;top:350px;width:100px;height:40px" onclick="setTimeout(()=>alert('late'),200)">Late</button>
<a style="position:absolute;left:0;top:400px;width:100px;height:40px" href="/two.html?slow">slow</a>
<button style="position:absolute;left:0;top:450px;width:100px;height:40px" onclick="fetch('/two.html?slow').then(()=>{document.title='fetched'})">Fetch</button>
EOF
echo '<title>two</title>second' > "$W/two.html"
fail=0
bash "$B" serve "$D" 127.0.0.1 > "$D.log" 2>&1 & srv=$!
for _ in $(seq 120); do grep -q ready "$D.log" 2>/dev/null && break; sleep 1; done
cat > "$W/serve.py" <<'EOP'
import functools, http.server, sys, time
class H(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        time.sleep(1.2 if "slow" in self.path else 0)
        super().do_GET()
http.server.ThreadingHTTPServer(("127.0.0.1", 18477), functools.partial(H, directory=sys.argv[1])).serve_forever()
EOP
"$D/python/bin/python3" "$W/serve.py" "$W" >/dev/null 2>&1 & web=$!
sleep 1
# want <text> <browser.sh arguments>: the output must contain the text
want() {
  local out; out=$(bash "$B" "${@:2}" 2>&1)
  if grep -qF -- "$1" <<<"$out"; then echo "ok   ${*:3}"; else echo "FAIL ${*:3} (wanted: $1)"; echo "$out"; fail=1; fi
}
title() { want "$1" do "$D" expert eval document.title; }
U=http://127.0.0.1:18477/index.html
want "001.png" start "$D" expert $U
want "step 1 of 2" start "$D" t1 $U 375x800 2
want "taken" start "$D" t1 $U
want "confirm dialog opened: 'Sure?'" do "$D" expert click 50 20
want "A dialog blocks" do "$D" expert look
want "screenshot" do "$D" expert dialog accept; title true
want "['One', 'Two']" do "$D" expert click 50 70
want "screenshot" do "$D" expert choose Two; title Two
want "date picker" do "$D" expert click 50 120
want "screenshot" do "$D" expert choose 2027-03-04; title 2027-03-04
want "screenshot" do "$D" expert click 50 170
want "screenshot" do "$D" expert type "a b'c"; title "a b'c"
want "screenshot" do "$D" expert key ctrl+a
want "screenshot" do "$D" expert type two words; title "two words"
want "screenshot" do "$D" expert key ctrl+a
want "screenshot" do "$D" expert key Backspace; title ""
want "file dialog" do "$D" expert click 40 320
want "screenshot" do "$D" expert upload "$W/two.html"; title two.html
want "late" do "$D" expert click 50 370
want "screenshot" do "$D" expert dialog dismiss
want "new tab" do "$D" expert click 10 205; title two
want "index.html" do "$D" expert close-tab
want "leads to example.com" do "$D" expert click 10 255
want "screenshot" do "$D" expert open "$U"
want "two.html?slow" do "$D" expert click 10 410
want "screenshot" do "$D" expert open "$U"
want "screenshot" do "$D" expert click 50 470; title fetched
want "button \"Ask\"" do "$D" expert tree
want "label" do "$D" expert axe
want "screenshot" do "$D" expert size 320x640
want "screenshot" do "$D" expert scheme dark
want "not available to testers" do "$D" t1 tree
want "not available to testers" do "$D" t1 open "$U"
want "step 2 of 2" do "$D" t1 look
want "patience is used up" do "$D" t1 look
want "no session" do "$D" nobody look
want "unknown command" do "$D" expert jump
want "stopped" stop "$D"
wait $srv; echo "server exit $?"
want "no browser is running" do "$D" expert look
grep -q "external link" "$D/expert/events.jsonl" || fail=1
kill $web
rm -r "${D%/browser}" "$W"
exit $fail
