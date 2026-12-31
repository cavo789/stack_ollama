#!/usr/bin/env python3
"""Replays benchmarks/prompts/ on any OpenAI-compatible server (Basalt, Strata, vLLM,
llama.cpp, or Ollama's own /v1), so another engine can be compared with bench.sh runs.

Usage: bench_openai.py LABEL URL MODEL EFFORT TOP_K [--no-system] [--key KEY]

  LABEL   folder name under benchmarks/runs/<date>_engines/ (grade.sh reads it)
  URL     server root, without /v1        MODEL  model name the server reports
  EFFORT  reasoning_effort: low, high, xhigh... or "default"
  TOP_K   the model's own default (Muse Glimmer 64, Qwen4 20)
  --no-system  don't send the quality tier's SYSTEM (for code-quality, which has it)

Example: bench_openai.py ollama-muse-low http://host.docker.internal:11434 code-quality low 64 --no-system

Speeds are measured by the client: "prefill" is prompt tokens / time to first token,
so compare them with other bench_openai.py runs, not with bench.sh. An engine failure
is counted, not fatal. Unload the other models first. Method and results:
benchmarks/engines.md.
"""
import json,re,subprocess,sys,time,urllib.request,pathlib,datetime
REPO=pathlib.Path(__file__).resolve().parents[2]; P=REPO/'benchmarks/prompts'
if len(sys.argv)<6: sys.exit(__doc__)
label,url,model,effort,topk=sys.argv[1:6]
key=sys.argv[sys.argv.index('--key')+1] if '--key' in sys.argv else 'x'
sysp='' if '--no-system' in sys.argv else re.search(r'SYSTEM """(.*?)"""',(REPO/'modelfiles/quality.Modelfile').read_text(),re.S)[1]
out=REPO/'benchmarks/runs'/f'{datetime.date.today()}_engines'/label; out.mkdir(parents=True,exist_ok=True)
def vram(): return int(subprocess.run('docker exec ollama nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits',shell=True,capture_output=True,text=True).stdout)
def ask(text,seed,maxtok=None):
    b=dict(model=model,stream=True,stream_options={'include_usage':True},seed=seed,temperature=1.0,top_p=0.95,top_k=int(topk),
      messages=([{'role':'system','content':sysp}] if sysp else [])+[{'role':'user','content':text}])
    if effort!='default': b['reasoning_effort']=effort
    if maxtok: b['max_tokens']=maxtok
    r=urllib.request.Request(url+'/v1/chat/completions',json.dumps(b).encode(),{'Content-Type':'application/json','Authorization':'Bearer '+key})
    t0=time.monotonic(); first=None; c=[];th=[];u={};fin=None
    with urllib.request.urlopen(r,timeout=900) as f:
        for l in f:
            if not l.startswith(b'data: ') or b'[DONE]' in l: continue
            d=json.loads(l[6:])
            if d.get('error'): raise RuntimeError(d['error'])
            u=d.get('usage') or u
            for ch in d.get('choices',[]):
                m=ch.get('delta',{}); x=m.get('content') or ''; y=m.get('reasoning_content') or m.get('reasoning') or ''
                if (x or y) and first is None: first=time.monotonic()
                c.append(x); th.append(y); fin=ch.get('finish_reason') or fin
    t1=time.monotonic(); first=first or t1
    return ''.join(c),''.join(th),dict(prompt_tokens=u['prompt_tokens'],prompt_s=first-t0,gen_tokens=u['completion_tokens'],gen_s=max(t1-first,1e-3),wall_s=round(t1-t0,2),finish=fin)
ask('Say OK.',1,8); ask('Write a haiku about rivers.',2,64)
v0=vram(); res=[]; passed=total=fails=0
for f in sorted(P.glob('[0-9][0-9]-*.md')):
    for seed in ([42,43,44] if f.stem=='04-code' else [42]):
        sid=f.stem+('' if seed==42 else f'.seed{seed}')
        try: a,t,j=ask(f.read_text(),seed)
        except Exception as e:
            print(f"{sid:18} ENGINE FAILURE {str(e)[:160]}",flush=True); fails+=1
            if f.stem=='04-code': total+=13
            for _ in range(40):
                try: ask('Say OK.',1,8); break
                except Exception: time.sleep(3)
            continue
        res.append(j)
        (out/f'{sid}.md').write_text(a); (out/f'{sid}.thinking.md').write_text(t); (out/f'{sid}.json').write_text(json.dumps(j))
        extra=''
        if f.stem=='04-code':
            m=re.search(r'^[ \t]*```[^\n]*\n(.*?)^[ \t]*```',a,re.S|re.M); (out/f'{sid}.sh').write_text(m[1] if m else '')
            s=subprocess.run([str(P/'04-code.test.sh'),str(out/f'{sid}.sh')],capture_output=True,text=True).stdout.strip(); p,q=map(int,s.split('/')); passed+=p; total+=q; extra=s
        print(f"{sid:18} {j['gen_tokens']:6} tok {j['wall_s']:7}s gen {j['gen_tokens']/j['gen_s']:6.0f}/s ttft {j['prompt_s']:.2f}s ({j['prompt_tokens']}) {j['finish']} {extra}",flush=True)
(out/'04-code.score').write_text(f'{passed}/{total}\n')
L=max(res,key=lambda j:j['prompt_tokens'])
(out/'summary.json').write_text(json.dumps(dict(date=str(datetime.date.today()),ollama='n/a',model=label,tier='quality',think=effort,ctx=32768,load_s=0,size_gb=0,gpu_pct=0,gpu_pct_end=0,vram_mib=max(v0,vram()),
 gen_tps=round(sum(j['gen_tokens'] for j in res)/sum(j['gen_s'] for j in res),1),prefill_tps=int(L['prompt_tokens']/L['prompt_s']),gen_tokens_total=sum(j['gen_tokens'] for j in res),wall_s_total=round(sum(j['wall_s'] for j in res)),code_tests=f'{passed}/{total}')))
print('failures',fails,(out/'summary.json').read_text())
