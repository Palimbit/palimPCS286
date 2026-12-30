# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""A reset at every phase of a disk command (tests/ata_reset_tb.sv).

SRST, SRST held and a reset of the machine cut reads and writes of one and
three sectors, with a quick and a slow host. Three altered copies of the drive
must fail.
"""
import argparse,json,subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
PCS86=['platform/mister_pcs86_rw_images.sv','platform/mister_pcs86_rw_mounts.sv','platform/mister_pcs86_image_rw_worker.sv',
 'storage/pcs86_floppy_pair_media_port.v','storage/pcs86_media_sector_rw_fabric3.v','storage/pcs86_sector_rw_cdc3.v',
 'storage/pcs86_sector_rw_arbiter3.v','management/media_sector_rw_bridge3.v']
FILES=['rtl/pcs86/'+n for n in PCS86]+['rtl/pcs286_mister_media.sv','rtl/pcs286_ata_pio.sv','tests/ata_reset_tb.sv']
# (name, file, [(text, replacement)...], arguments). The interrupt is cleared both
# while SRST lasts and at its end: only without the two does it stay.
QUIET=['+event=0','+quiet','+first=0','+last=140','+step=1','+limit=400']
READ=['+event=0','+last=9000','+step=61','+limit=400']
CONTROLS=[
 ('srst-forgets-the-transfer','pcs286_ata_pio.sv',[('if(state!=WAIT_BLOCK||block_rsp_valid)begin','if(1)begin')],READ),
 ('srst-keeps-the-interrupt','pcs286_ata_pio.sv',[('busy<=1;drq<=0;irq_pending<=0;\n    // An image','busy<=1;drq<=0;\n    // An image'),
  ('error_reg<=1;err<=0;drq<=0;busy<=0;irq_pending<=0;','error_reg<=1;err<=0;drq<=0;busy<=0;')],READ),
 ('request-in-reset','pcs286_ata_pio.sv',[('assign block_valid=!reset&&!soft_reset&&!assert_srst&&media_present&&state==REQUEST;','assign block_valid=!reset&&media_present&&state==REQUEST;')],QUIET)]

def main():
 p=argparse.ArgumentParser(description=__doc__)
 for n in ['output','iverilog','vvp']:p.add_argument('--'+n,type=Path,required=True)
 p.add_argument('--jobs',type=int,default=3);p.add_argument('--step',type=int,default=7);p.add_argument('--controls',action='store_true')
 p.add_argument('--only-controls',action='store_true');p.add_argument('--only',help='only the cases whose name has this text')
 a=p.parse_args();out=a.output.resolve();out.mkdir(parents=True);iv=a.iverilog.resolve();vvp=a.vvp.resolve()
 def build(name,alter=None):
  files=[]
  for n in FILES:
   f=ROOT/n
   if alter and f.name==alter[0]:
    text=f.read_text(encoding='utf-8')
    for old,new in alter[1]:
     if text.count(old)!=1:raise SystemExit('control text not found once: '+name)
     text=text.replace(old,new)
    f=out/name/f.name;f.parent.mkdir();f.write_text(text,encoding='utf-8')
   files.append(f)
  target=out/(name+'.vvp')
  r=subprocess.run([str(v) for v in [iv,'-B',iv.parent.parent/'lib/ivl','-g2012','-s','ata_reset_tb','-o',target,*files]],capture_output=True,text=True)
  if r.returncode:raise SystemExit(name+' does not compile\n'+r.stderr[-3000:])
  return target
 def run(binary,args,name):
  r=subprocess.run([str(vvp),'-n',str(binary),*args],capture_output=True,text=True)
  (out/(name+'.log')).write_text(r.stdout+r.stderr,encoding='utf-8')
  line=next((l for l in (r.stdout+r.stderr).splitlines() if l.startswith('PASS')),None)
  return r.returncode==0 and line is not None,line or ' | '.join((r.stdout+r.stderr).splitlines()[:4])
 binary=build('design')
 # The whole command, measured, and some time after it.
 last={}
 for write in (0,1):
  for key in ((1,30),(3,30),(1,3000),(3,3000)):
   ok,line=run(binary,['+measure',f'+sectors={key[0]}',f'+wait={key[1]}']+(['+write'] if write else []),f'measure-{write}-{key[0]}-{key[1]}')
   if not ok:raise SystemExit('the whole command fails: '+line)
   n=int(line.split()[-1]);last[write,key]=n+n//40+300
 print('clocks of each sweep',{f'{"write" if w else "read"} {k[0]} sectors, host wait {k[1]}':v for (w,k),v in last.items()},flush=True)
 cases=[]
 for event in range(3):
  for write in (0,1):
   for (sectors,wait) in ((1,30),(3,30),(1,3000),(3,3000)):
    end=last[write,(sectors,wait)];step=max(a.step,end//(120 if sectors==1 else 80))|1
    parts=4
    for i in range(parts):
     args=[f'+event={event}',f'+sectors={sectors}',f'+wait={wait}',f'+first={end*i//parts+i}',f'+last={end*(i+1)//parts}',f'+step={step}']+(['+write'] if write else [])+(['+whole'] if i==parts-1 else [])
     cases.append((args,f'e{event}-{"w" if write else "r"}{sectors}-h{wait}-{i}'))
  # Every clock while the drive hands the sector to the service.
  cases.append(([f'+event={event}','+sectors=1','+wait=30','+first=0','+last=60','+step=1'],f'e{event}-r1-dense'))
 # With the guest doing nothing: every clock round the request of the sector and
 # round its arrival, for a read of one sector.
 whole=last[0,(1,30)]
 cases.append((['+event=0','+quiet','+first=0','+last=140','+step=1'],'e0-r1-quiet-request'))
 for i in range(4):cases.append((['+event=0','+quiet',f'+first={whole-3600+250*i}',f'+last={whole-3600+250*i+249}','+step=1'],f'e0-r1-quiet-arrival-{i}'))
 if a.only:cases=[c for c in cases if a.only in c[1]]
 if a.only_controls:cases=[];a.controls=True
 failed=[];phases=0
 with ThreadPoolExecutor(a.jobs) as ex:
  for (args,name),(ok,line) in zip(cases,ex.map(lambda c:run(binary,*c),cases)):
   print(name,line,flush=True)
   if ok:phases+=int(line.split(':')[2].split()[0])
   else:failed.append(name)
 rejected=[]
 if a.controls:
  # The limit of simulated time only tells something if the design itself ends
  # within it with the same arguments.
  sets=[(READ,'read'),(QUIET,'quiet')]
  with ThreadPoolExecutor(a.jobs) as ex:
   for (args,kind),(ok,line) in zip(sets,ex.map(lambda x:run(binary,x[0],'control-base-'+x[1]),sets)):
    print('design with the arguments of the controls,',kind,line,flush=True)
    if not ok:failed.append('control-base-'+kind)
  def control(c):
   name,file,changes,args=c
   ok,line=run(build(name,(file,changes)),args,name)
   return name,None if ok else line
  with ThreadPoolExecutor(a.jobs) as ex:
   for name,seen in ex.map(control,CONTROLS):
    print('control',name,'rejected, '+seen if seen else 'NOT REJECTED',flush=True)
    (rejected if seen else failed).append(name)
 (out/'report.json').write_text(json.dumps({'passed':not failed,'phases':phases,'runs':len(cases),'failed':failed,'controls_rejected':rejected},indent=1)+'\n')
 print(('PASS' if not failed else 'FAIL')+f' ATA RESET: {len(cases)} runs, {phases} phases, {len(rejected)} controls rejected; failed: {failed}')
 return bool(failed)
if __name__=='__main__':raise SystemExit(main())
