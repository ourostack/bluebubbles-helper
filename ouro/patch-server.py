#!/usr/bin/env python3
"""patch-server.py <app.asar> <new app.asar>: lets BlueBubbles' server hand `textFormatting` on to the helper.

The same change as bluebubbles-server #766 and #907, made to the built main.js, because neither is in a release (1.9.12 is the newest).
Exit 0: written. Exit 3: this server already has it, nothing written. Any other exit: the code looks different, nothing written."""
import hashlib, json, re, struct, sys
V = r"[\w$]+"
def patch(s):
    def one(pattern, new):
        nonlocal s
        found = re.findall(pattern, s)
        if len(found) != 1: sys.exit(f"found {len(found)} places, not one, for: {pattern}")
        s = re.sub(pattern, new, s)
    # POST /message/text reads it
    one(rf"(let\{{tempGuid:{V},message:{V},attributedBody:{V},method:{V},chatGuid:{V},effectId:{V},subject:{V},selectedMessageGuid:{V},partIndex:{V},ddScan:{V})(\}}=e\?\.request\?\.body)", r"\1,textFormatting:tfmt\2")
    one(rf"(sendMessageSync\(\{{chatGuid:n,message:{V},method:{V},)(attributedBody:)", r"\1textFormatting:tfmt,\2")
    # the message interface passes it along
    one(r"(static async sendMessageSync\(\{chatGuid:e,message:t,)", r"\1textFormatting:tfmt=null,")
    one(rf"({V}\.sendMessagePrivateApi\(\{{chatGuid:e,message:t,)(attributedBody:)", r"\1textFormatting:tfmt,\2")
    one(r"(static async sendMessagePrivateApi\(\{chatGuid:e,message:t,)", r"\1textFormatting:tfmt=null,")
    one(rf"(privateApi\.message\.send\(e,t,a\?\?null,{V}\?\?null,{V}\?\?null,{V}\?\?null,n\?\?0,o\?\?!1)\)", r"\1,tfmt??null)")
    # and the helper gets it
    one(rf"(async send\(e,t,a=null,{V}=null,{V}=null,{V}=null,n=0,o=!1)(\)\{{this\.throwForNoMissingFields\(\"send-message\",\[e,t\]\);const l=new {V}\({V}\.MESSAGE\),c=\{{chatGuid:e,subject:{V},message:t,)", r"\1,tfmt=null\2textFormatting:tfmt,")
    return s
src, out = sys.argv[1:]
f = open(src, "rb"); _, hsize, _, jlen = struct.unpack("<4I", f.read(16)); head = json.loads(f.read(jlen)); base = 8 + hsize
def ends(d): return max([ends(x) if "files" in x else int(x["offset"]) + x["size"] if "offset" in x else 0 for x in d["files"].values()] or [0])
f.seek(0, 2)
if f.tell() < base + ends(head): sys.exit("app.asar isn't all there yet, nothing written")            # an update may still be copying it
n = head["files"]["dist"]["files"]["main.js"]
f.seek(base + int(n["offset"])); old = f.read(n["size"]).decode()
if "textFormatting" in old: sys.exit(3)
new = patch(old).encode()
f.seek(0, 2); n["offset"], n["size"] = str(f.tell() - base), len(new); bs = 4194304            # the new file goes at the end; the rest stays put
if "integrity" in n: n["integrity"] = {"algorithm": "SHA256", "hash": hashlib.sha256(new).hexdigest(), "blockSize": bs, "blocks": [hashlib.sha256(new[i:i+bs]).hexdigest() for i in range(0, len(new), bs)]}
j = json.dumps(head, separators=(",", ":"), ensure_ascii=False).encode(); pad = -len(j) % 4
with open(out, "wb") as o:
    o.write(struct.pack("<4I", 4, 4 + len(j) + pad + 4, 4 + len(j) + pad, len(j)) + j + b"\0" * pad); f.seek(base)
    while b := f.read(1 << 24): o.write(b)
    o.write(new)
