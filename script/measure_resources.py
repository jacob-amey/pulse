#!/usr/bin/env python3
# Optional release-engineering observer; never used by Pulse at runtime.
# Usage: python3 script/measure_resources.py PID SECONDS output.json
# Use at least 60 seconds. Run the same window/view/pin configuration for comparisons.
# Native physical footprint differs from RSS. Counters are proxies, not calibrated watts.
import ctypes,json,time,subprocess,os,sys,statistics
pid=int(sys.argv[1]);duration=int(sys.argv[2]);out=sys.argv[3]
fields=['user','system','idleWakeups','interruptWakeups','pageins','wired','resident','footprint','start','exit','childUser','childSystem','childIdle','childInterrupt','childPageins','childElapsed','readBytes','writeBytes']
class Usage(ctypes.Structure):
 _fields_=[('uuid',ctypes.c_uint8*16)]+[(n,ctypes.c_uint64) for n in fields]
lib=ctypes.CDLL('/usr/lib/libproc.dylib');lib.proc_pid_rusage.argtypes=[ctypes.c_int,ctypes.c_int,ctypes.c_void_p]
start=time.monotonic();samples=[]
while True:
 now=time.monotonic();r=Usage();result=lib.proc_pid_rusage(pid,2,ctypes.byref(r))
 if result!=0:
  samples.append({'elapsed':now-start,'error':'process unavailable'});break
 samples.append({'elapsed':now-start,'cpuSeconds':(r.user+r.system)/1e9,'residentMiB':r.resident/1048576,'footprintMiB':r.footprint/1048576,'childCPUSeconds':(r.childUser+r.childSystem)/1e9,'diskReadBytes':r.readBytes,'diskWriteBytes':r.writeBytes,'idleWakeups':r.idleWakeups,'interruptWakeups':r.interruptWakeups})
 with open(out,'w') as f:json.dump({'pid':pid,'durationTarget':duration,'samples':samples},f,indent=2)
 if now-start>=duration:break
 time.sleep(min(10,duration-(now-start)))
if len(samples)>1 and 'error' not in samples[-1]:
 first,last=samples[0],samples[-1];elapsed=last['elapsed']-first['elapsed'];steady=[s for s in samples if s['elapsed']>=60]
 report={'elapsedSeconds':elapsed,'sampleCount':len(samples),'meanCPUPercentOfOneCore':100*(last['cpuSeconds']-first['cpuSeconds'])/elapsed,'idleWakeupsPerSecond':(last['idleWakeups']-first['idleWakeups'])/elapsed,'interruptWakeupsPerSecond':(last['interruptWakeups']-first['interruptWakeups'])/elapsed,'diskWriteBytesPerSecond':(last['diskWriteBytes']-first['diskWriteBytes'])/elapsed,'childCPUPercentOfOneCore':100*(last['childCPUSeconds']-first['childCPUSeconds'])/elapsed,'steadyResidentMiBMin':min(s['residentMiB'] for s in steady),'steadyResidentMiBMax':max(s['residentMiB'] for s in steady),'steadyFootprintMiBMin':min(s['footprintMiB'] for s in steady),'steadyFootprintMiBMax':max(s['footprintMiB'] for s in steady),'steadyFootprintGrowthMiB':steady[-1]['footprintMiB']-steady[0]['footprintMiB']}
 with open(out.replace('.json','-summary.json'),'w') as f:json.dump(report,f,indent=2)
 print(json.dumps(report))
else:print('Process disappeared or insufficient samples',file=sys.stderr)
