# Cut one long recording at pauses and run Whisper on each piece. Set WHISPER_PROMPT to your own terms.
# Results hold your own dictations, so they are written outside the repo.
import wave, struct, sys, os, subprocess, time, array
src, S = sys.argv[1], sys.argv[2]
w=wave.open(src); sr=w.getframerate(); n=w.getnframes(); a=array.array('h'); a.frombytes(w.readframes(n))
if w.getnchannels()>1: a=a[::w.getnchannels()]
hop=int(sr*0.05); en=[sum(abs(x) for x in a[i:i+hop])/hop for i in range(0,len(a)-hop,hop)]
# smooth over 0.4 s
sm=[sum(en[max(0,i-4):i+4])/8 for i in range(len(en))]
cuts=[0]; pos=0
while len(en)-pos > 25*20:
    lo,hi=pos+12*20,pos+25*20
    c=min(range(lo,hi),key=lambda i:sm[i]); cuts.append(c); pos=c
cuts.append(len(en))
base=os.path.expanduser("~/Library/Application Support/com.prakashjoshipax.VoiceInk/WhisperModels/ggml-large-v3-turbo-q5_0.bin")
out=[]; t0=time.time()
for i,(s,e) in enumerate(zip(cuts,cuts[1:])):
    p=f"{S}/piece{i}.wav"; o=wave.open(p,'w'); o.setnchannels(1); o.setsampwidth(2); o.setframerate(sr); o.writeframes(a[s*hop:e*hop].tobytes()); o.close()
    r=subprocess.run(["whisper-cli","-m",base,"-f",p,"-nt","-np","-l","en","--prompt",os.environ.get("WHISPER_PROMPT","")],capture_output=True,text=True)
    out.append(f"[{(e-s)/20:.0f}s] "+" ".join(r.stdout.split()))
print("\n".join(out)); print("pieces",len(out),"total secs",round(time.time()-t0,1))
