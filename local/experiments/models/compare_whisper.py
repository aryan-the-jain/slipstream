# Transcribe the same recordings with a local Whisper model through whisper-cli and print them next to Parakeet V2. Set WHISPER_PROMPT to your own terms.
# Results hold your own dictations, so they are written outside the repo.
import sqlite3, subprocess, json, os, urllib.parse, sys, time
S=sys.argv[1]
base=os.path.expanduser("~/Library/Application Support/com.prakashjoshipax.VoiceInk")
con=sqlite3.connect(f"file:{urllib.parse.quote(base+'/default.store')}?mode=ro",uri=True)
prev={r["pk"]:r for r in json.load(open(f"{S}/cmp.json"))}
rows=con.execute("select Z_PK,ZAUDIOFILEURL,ZTEXT,ZDURATION from ZTRANSCRIPTION where Z_PK>805 and ZDURATION between 1.5 and 30 order by Z_PK").fetchall()
prompt=os.environ.get("WHISPER_PROMPT","")
out=[]
for pk,url,app,dur in rows:
    p=urllib.parse.unquote(url.replace("file://",""))
    if not os.path.exists(p): continue
    t=time.time()
    r=subprocess.run(["whisper-cli","-m",base+"/WhisperModels/ggml-large-v3-turbo-q5_0.bin","-f",p,"-nt","-np","-l","en","--prompt",prompt],capture_output=True,text=True)
    out.append({"pk":pk,"dur":dur,"secs":round(time.time()-t,2),"whisper":" ".join(r.stdout.split()),"app":app,**{k:prev.get(pk,{}).get(k) for k in("ultra","v2","unified")}})
    json.dump(out,open(f"{S}/wh.json","w"),ensure_ascii=False,indent=1)
for o in out:
    print(o["pk"],o["secs"],"s |",o["whisper"]); print("     v2:",o["v2"] or o["app"])
print("mean secs",sum(o["secs"] for o in out)/len(out))
