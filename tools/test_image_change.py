# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""Images changed, taken out or protected while the guest writes.

tests/image_change_tb.sv puts the floppy controller and a fixed disk client on
the image service of --board mister or sidi, against a model of its host. Every
case is a run of its own; the chain of commands runs with the drive empty for 3 s
of the bench's floppy clock. --controls also undoes each part of the design and wants a failure.
"""
import argparse,json,subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
PCS86=['rtl/platform/mister_pcs86_rw_images.sv','rtl/platform/mister_pcs86_rw_mounts.sv',
 'rtl/platform/mister_pcs86_image_rw_worker.sv','rtl/storage/pcs86_floppy_pair_media_port.v',
 'rtl/storage/pcs86_media_sector_rw_fabric3.v','rtl/storage/pcs86_sector_rw_cdc3.v',
 'rtl/storage/pcs86_sector_rw_arbiter3.v','rtl/management/media_sector_rw_bridge3.v']
SIDI=['boards/sidi/pcs286_sidi_storage.sv','boards/sidi/pcs286_sidi_spi.sv','rtl/pcs286_slow_devices.sv',
 'rtl/pcs286_slow_program.sv','rtl/pcs286_slow_data.sv','vendor/palimPCPeripherals/rtl/engine/palim_slow_engine.sv']
EVENTS=['eject','swap','protect','other','chain','reset','pause','restart','stay'];CHAIN=[(0,4,0,0),(0,4,1,0)];UNSEEN=[(0,4,2,0)];EMPTY=12_000_000
# A reset of the machine, with the same floppy and with another one put in during it.
RESET=[(0,5,0,0),(0,5,1,0)];RESET_EMPTY=30_000
# The host serves nothing for a time below or above the limit of the service.
PAUSE=[(u,6,f,r) for u in (0,2) for f in range(4) for r in (0,1)]
PHASES=['waiting','between','leaving','middle','written','verified','idle','floppy']
# The change of the fixed disk restarts the machine: (change, phase, read, gap).
CHANGES=['eject','swap','same','other size']
RESTART=[(2,7,f,r,-1,c) for c in range(4) for f in (0,1,2,3,6,7) for r in (0,1) if not(f==2 and r)]
STAY=[(2,8,0,0)]
RESTART+=[(2,7,f,0,g,c) for c in (0,1) for f in (4,5) for g in (0,16,256)]
GAPS=[0,3,8,16,32,64,128,256];SHIFTS=[100,200,300,400,500,600]
# (name, file, text, replacement, cases that may see it)
CONTROLS={'mister':[
 ('request-not-withdrawn','mister_pcs86_image_rw_worker.sv',"else if(stale)finish(4);// waiting","",[(0,1,0,0),(2,1,0,0)]),
 ('command-goes-on','pcs286_wd37c65_floppy.sv','else if(change && msr[4])lost_disk<=1;','',[(0,1,5,0,g) for g in GAPS]),
 ('change-not-kept','pcs286_wd37c65_floppy.sv','else if(step_pulse[0] && drive_a_media)changed<=0;','else changed<=0;',UNSEEN),
 ('fixed-disk-goes-on','pcs286_mister_media.sv','if(hdd_used||hdd_take)hdd_lost<=1;','',[(2,1,1,0)]),
 ('protect-ignored','pcs286_mister_media.sv','assign hdd_writable=hdd_image_writable&&allow_sync[1];','assign hdd_writable=hdd_image_writable;',[(2,2,1,0)]),
 ('reset-empties-the-drive','pcs286_mister_media.sv','&&fm_epoch!=floppy_epoch;',';',[(0,5,0,0)]),
 ('change-in-reset-lost','pcs286_mister_media.sv','if(media_present)empty_left<=29\'(SWAP_EMPTY_CLOCKS);\n   media_present<=0;','',[(0,5,1,0)]),
 ('stop-on-limit','mister_pcs86_image_rw_worker.sv','begin late<=1;reply_valid<=1;reply_error<=6;end','begin quarantined<=1;finish(6);end',[(0,6,1,0),(2,6,1,1)]),
 ('late-request-dropped','mister_pcs86_image_rw_worker.sv','begin late<=1;reply_valid<=1;reply_error<=6;end','finish(6);',[(0,6,1,0),(0,6,1,1),(2,6,1,0),(2,6,1,1)]),
 ('late-request-given-up','mister_pcs86_image_rw_worker.sv','(!pending && !late)','!pending',[(0,6,1,0),(0,6,1,1),(2,6,1,0),(2,6,1,1)]),
 ('no-restart','pcs286_mister_disk_restart.sv','if(usable||present)begin restart<=1;left<=12\'hfff;end','',[(2,7,6,0,-1,1),(2,7,3,0,-1,0)]),
 ('restart-on-the-empty-drive','pcs286_mister_disk_restart.sv','if(usable||present)','if(1)',STAY),
 ('disk-taken-out-not-told','pcs286_mister_disk_restart.sv','if(usable||present)','if(usable)',[(2,7,6,0,-1,0)]),
 ('restart-without-end','pcs286_mister_disk_restart.sv','else restart<=0;','',[(2,7,6,0,-1,1)]),
 ('stop-on-change','media_sector_rw_bridge3.v','finish(4);// stale','begin finish(4);if(writing && state==WAIT_REPLY)quarantined<=1;end',[(2,1,4,0,g) for g in GAPS])],
 'sidi':[
 ('request-not-withdrawn','pcs286_sidi_storage.sv','valid<=0;dirty<=0;host_read<=0;host_write<=0;','valid<=0;dirty<=0;',[(0,1,0,0)]),
 ('command-goes-on','pcs286_slow_devices.sv','wire disk_in=media_present&&!absent;','wire disk_in=media_present;',[(0,1,2,0,g) for g in SHIFTS]),
 ('change-not-told','pcs286_slow_devices.sv','wire disk_in=media_present&&!absent;\n assign choice={absent,','wire disk_in=1;\n assign choice={1\'b0,',UNSEEN)]}

def tracked(name):
 return ROOT/'rtl/pcs86'/name.removeprefix('rtl/')

def main():
 p=argparse.ArgumentParser(description=__doc__)
 for n in ['output','iverilog','vvp']:p.add_argument('--'+n,type=Path,required=True)
 p.add_argument('--controls',action='store_true');p.add_argument('--jobs',type=int,default=3)
 p.add_argument('--board',choices=['mister','sidi'],default='mister')
 p.add_argument('--only',help='unit,event,phase,read')
 a=p.parse_args();out=a.output.resolve();out.mkdir(parents=True)
 iv=a.iverilog.resolve();vvp=a.vvp.resolve()
 if a.board=='sidi':files=[ROOT/n for n in SIDI]
 else:files=[tracked(n) for n in PCS86]+[ROOT/n for n in ['rtl/pcs286_mister_media.sv','rtl/pcs286_wd37c65_floppy.sv',
  'boards/mister-de10-nano/pcs286_mister_disk_restart.sv','vendor/palimPCPeripherals/rtl/chips/palim_wd37c65.sv']]
 files.append(ROOT/'tests/image_change_tb.sv')
 def build(name,alter=None,empty=0):
  used=list(files)
  if alter:
   base=next(f for f in files if f.name==alter[0]);s=base.read_text(encoding='utf-8')
   assert s.count(alter[1])==1,(name,s.count(alter[1]))
   target=out/(name+base.suffix);target.write_text(s.replace(alter[1],alter[2]),encoding='utf-8');used=[target if f==base else f for f in files]
  binary=out/(name+'.vvp')
  r=subprocess.run([str(v) for v in [iv,'-B',iv.parent.parent/'lib/ivl','-g2012',*(['-DSIDI'] if a.board=='sidi' else []),'-s','image_change_tb',f'-Pimage_change_tb.SWAP_EMPTY_CLOCKS={empty}','-o',binary,*used]],capture_output=True,text=True)
  assert r.returncode==0,r.stdout+r.stderr
  return binary
 def run(binary,case):
  u,e,f,rd=case[:4];cmd=[str(vvp),str(binary),f'+unit={u}',f'+event={e}',f'+phase={f}']+(['+read'] if rd else [])+([f'+gap={case[4]}'] if len(case)>4 else [])+([f'+change={case[5]}'] if len(case)>5 else [])
  r=subprocess.run(cmd,capture_output=True,text=True,timeout=1800);lines=[l for l in r.stdout.splitlines() if '$finish' not in l]
  return bool(lines) and lines[-1].startswith('PASS'),lines
 cases=[(u,e,f,0) for u in (0,2) for e in range(4) for f in range(4) if not(f==3 and e in (0,1,3))]
 # On the SiDi the protection comes from the same host, between two sectors.
 if a.board=='sidi':cases=[c for c in cases if c[2]!=3]+[(0,1,2,0,g) for g in SHIFTS]
 else:cases+=[(u,1,f,0,g) for u in (0,2) for f in (4,5) for g in GAPS]
 cases+=[(u,e,f,1) for u in (0,2) for e in (0,1) for f in (0,1)]
 # There another image of the fixed disk resets the machine (tools/test_sidi_disk_change.py).
 if a.board=='sidi':cases=[c for c in cases if not(c[0]==2 and c[1]<2 or c[0]==0 and c[1]==3)]
 # The host serves a sector whole: an image changes between sectors, never in one.
 cases+=CHAIN+UNSEEN
 if a.board=='mister':cases+=RESET+PAUSE+RESTART+STAY
 if a.only:cases=[tuple(int(v) for v in a.only.split(','))]
 good=build('design');chain=build('chain',empty=EMPTY);reset=build('reset',empty=RESET_EMPTY);failed=[];pool=ThreadPoolExecutor(a.jobs)
 for c,(ok,lines) in zip(cases,pool.map(lambda c:run(chain if c in CHAIN else reset if c in RESET+UNSEEN else good,c),cases)):
  name=f"unit {c[0]} {EVENTS[c[1]]} {PHASES[c[2]]} {'read' if c[3] else 'write'}"+(f' {CHANGES[c[5]]}' if len(c)>5 else '')+(f' gap {c[4]}' if len(c)>4 and c[4]>=0 else '')
  print('PASS' if ok else 'FAIL',name,flush=True)
  if ok and c in CHAIN:print('\n'.join('    '+l for l in lines[:-1]))
  if not ok:failed.append(name);print('\n'.join('    '+l for l in lines[:6]),flush=True)
 # The board joins the restart to its Reset; the bench has its own copy of that.
 if a.board=='mister':
  top=(ROOT/'boards/mister-de10-nano/pcs286.sv').read_text(encoding='utf-8')
  assert 'RESET||status[0]||buttons[1]||!bios_ready||disk_restart' in top and '.mounted(img_mounted[2]),.image_size(img_size),.restart(disk_restart)' in top
 rejected=[]
 if a.controls:
  for name,file,old,new,seen in CONTROLS[a.board]:
   binary=build(name,(file,old,new),RESET_EMPTY if seen[0] in RESET+UNSEEN else 0);caught=any(not run(binary,c)[0] for c in seen)
   print('control',name,'rejected' if caught else 'NOT SEEN',flush=True)
   (rejected if caught else failed).append(name)
  for c in CHAIN:
   name=f'no-empty-time-{c[2]}';caught=not run(good,c)[0];print('control',name,'rejected' if caught else 'NOT SEEN',flush=True)
   (rejected if caught else failed).append(name)
 (out/'report.json').write_text(json.dumps({'cases':len(cases),'failed':failed,'controls_rejected':rejected},indent=2)+'\n')
 print(f'{len(cases)} cases, {len(failed)} failures, {len(rejected)} controls rejected')
 raise SystemExit(bool(failed))
if __name__=='__main__':main()
