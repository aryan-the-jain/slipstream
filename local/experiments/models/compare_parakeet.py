# Transcribe recent short recordings from the history with three Parakeet models (needs a built fluidaudiocli in the folder given as the first argument).
# Results hold your own dictations, so they are written outside the repo.
import sqlite3, subprocess, json, os, re, urllib.parse, sys
S=sys.argv[1]
db=os.path.expanduser("~/Library/Application Support/com.prakashjoshipax.VoiceInk/default.store")
con=sqlite3.connect(f"file:{urllib.parse.quote(db)}?mode=ro",uri=True)
rows=con.execute("select Z_PK,ZAUDIOFILEURL,ZTEXT from ZTRANSCRIPTION where Z_PK>805 and ZDURATION between 1.5 and 30 order by Z_PK").fetchall()
cli=f"{S}/FluidAudio/.build/release/fluidaudiocli"
out=[]
for pk,url,app in rows:
    p=urllib.parse.unquote(url.replace("file://",""))
    if not os.path.exists(p): continue
    r={"pk":pk,"app":app}
    for m in ("ultra","v2","unified"):
        o=f"{S}/cmp_o.json"
        if os.path.exists(o): os.remove(o)
        subprocess.run([cli,"transcribe",p,"--model-version",m,"--output-json",o],capture_output=True)
        try: r[m]=json.load(open(o)).get("text","")
        except Exception as e: r[m]="<fail>"
    out.append(r)
    json.dump(out,open(f"{S}/cmp.json","w"),ensure_ascii=False,indent=1)
print(len(out))
