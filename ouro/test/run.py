#!/usr/bin/env python3
"""run.py <harness> <BlueBubblesHelper.dylib>: a made-up BlueBubbles server on a free port. Each case is a list of writes; the helper must act on every command once, in order."""
import json, os, queue, signal, socket, subprocess, sys, threading, time
WAIT = float(os.environ.get("WAIT", "20"))
n = 0
def cmd(action, message=None, tx=None):
    global n; n += 1
    d = {"action": action, "data": {"chatGuid": "any;-;nobody@example.com"}}
    if message is not None: d["data"]["message"] = message; d["transactionId"] = tx or f"t{n}"
    return (json.dumps(d, ensure_ascii=False) + "\n").encode()
on, off = lambda: cmd("start-typing"), lambda: cmd("stop-typing")
send = lambda m, tx=None: cmd("send-message", m, tx)
def cut(b, at): return [b[:at], b[at:]]
emoji = send("café 👋 done"); mid = emoji.index("👋".encode()) + 2
big = send("x" * 300000)
odd = 'a line\nbreak, }\n{ and "}\\n{" inside'
same = send("only once", "same-id")
CASES = [
 ("one command in one read", [send("plain")], ["send plain"]),
 ("typing on, off, on and a reply in one read", [on() + off() + on() + send("the reply")], ["typing-on", "typing-off", "typing-on", "send the reply"]),
 ("a reply then typing off in one read", [send("first") + off()], ["send first", "typing-off"]),
 ("one command split over two reads", cut(send("in two halves"), 40), ["send in two halves"]),
 ("split inside a character", cut(emoji, mid), ["send café 👋 done"]),
 ("whole command, then half of the next", cut(on() + send("half and half"), 100), ["typing-on", "send half and half"]),
 ("line break arrives on its own", cut(send("late break"), -1), ["send late break"]),
 ("braces and line breaks inside a text", [on() + send(odd)], ["typing-on", "send " + odd]),
 ("a long text over many reads, then a short one", [big + send("after the long one")], ["send 300000 chars", "send after the long one"]),
 ("the same command twice in one read", [same + same], ["send only once"]),
 ("twenty replies in one read", [b"".join(send(f"no {i}") for i in range(20))], [f"send no {i}" for i in range(20)]),
 ("blank line and a broken line before a reply", [b"\n{\"action\":\n" + send("still here")], ["send still here"]),
]
def session(paused=False):
    s = socket.create_server(("127.0.0.1", 0)); s.settimeout(120)
    p = subprocess.Popen([sys.argv[1], sys.argv[2], str(s.getsockname()[1])], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True)
    return s, p
def lines_of(p):
    q = queue.Queue(); threading.Thread(target=lambda: [q.put(l.rstrip("\n")) for l in p.stdout], daemon=True).start(); return q
def collect(q, want):
    got, text = [], "\n".join(want); end = time.time() + WAIT
    while time.time() < end:
        try: got.append(q.get(timeout=.2))
        except queue.Empty: pass
        if "\n".join(got) == text: end = min(end, time.time() + 1.5)   # stay a moment for anything extra
    return "\n".join(got)
def replies(c):                                                      # what the helper answered, so a lost or doubled answer shows too
    c.settimeout(.5); b = b""
    try:
        while (d := c.recv(65536)): b += d
    except OSError: pass
    return [json.loads(l).get("transactionId") for l in b.splitlines() if l.strip()]
def ids(b): return [d["transactionId"] for l in b.split(b"\n") if l.strip() and l.endswith(b"}") for d in [json.loads(l)] if "transactionId" in d]
bad = 0
def check(name, got, want, p, c, asked):
    global bad; answered = replies(c); why = []
    if got != "\n".join(want): why.append(f"wanted {want}\n        got    {got.splitlines()}")
    if answered != asked: why.append(f"answers wanted {asked}\n        answers got    {answered}")
    if p.poll() is not None: why.append(f"it crashed ({p.returncode})")
    bad += bool(why); print(("FAIL  " if why else "ok    ") + name + "".join("\n        " + w for w in why), flush=True)
def start():
    s, p = session(); q = lines_of(p)
    c, _ = s.accept(); c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1); c.settimeout(120)
    c.recv(4096)                                                     # its hello
    return s, p, q, c
for name, writes, want in CASES:                                     # a fresh helper each time, so one failure can't spill over
    s, p, q, c = start()
    for w in writes: c.sendall(w); time.sleep(.4)
    asked = list(dict.fromkeys(ids(b"".join(writes))))
    check(name, collect(q, want), want, p, c, asked); p.kill(); p.wait(); c.close(); s.close()
s, p, q, c = start()                                                 # Messages paused while the server goes on
os.kill(p.pid, signal.SIGSTOP); want = []; asked = []
for i in range(4): c.sendall(on()); time.sleep(.2); b = send(f"while paused {i}"); c.sendall(b); asked += ids(b); time.sleep(.2); want += ["typing-on", f"send while paused {i}"]
os.kill(p.pid, signal.SIGCONT); check("paused, then woken with eight commands waiting", collect(q, want), want, p, c, asked)
c.sendall(send("cut off here")[:50]); time.sleep(.4); c.close()      # the line drops in the middle of a command
s.settimeout(60); c, _ = s.accept(); c.recv(4096); b = send("after reconnecting"); c.sendall(b)
want = ["send after reconnecting"]; check("half a command before a lost connection isn't glued to the next", collect(q, want), want, p, c, ids(b)); p.kill()
print(f"{bad} failed" if bad else "all passed"); sys.exit(bool(bad))
