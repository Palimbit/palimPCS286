# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). Management protocol and rate arithmetic.
import argparse,json,os,subprocess,shutil,sys
from pathlib import Path
from test_registers import ROOT,sha

def main():
 p=argparse.ArgumentParser()
 for name in ['output','verilator','verilator-root','make']:p.add_argument('--'+name,required=True,type=Path)
 a=p.parse_args();out=a.output.resolve();out.mkdir(parents=True,exist_ok=False)
 names=['boards/mister-de10-nano/pcs286_mister_pll_control.sv','tests/mister_pll_control_tb.sv']
 sources=[]
 for name in names:
  dest=out/Path(name).name;shutil.copy2(ROOT/name,dest);sources.append(dest)
 env=dict(os.environ);env['VERILATOR_ROOT']=a.verilator_root.resolve().as_posix();env['PATH']=str(a.make.resolve().parent)+os.pathsep+env['PATH']
 if os.name=='nt':env['PATH']='C:/msys64/usr/bin;'+env['PATH']
 commands=[]
 def run(command,label):
  commands.append(list(map(str,command)))
  with (out/(label+'.log')).open('w') as log:r=subprocess.run(list(map(str,command)),cwd=out,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=300)
  return r.returncode
 assert run([a.verilator.resolve(),'--cc','--exe','--main','--timing','--assert','-Wno-fatal','--top-module','mister_pll_control_tb','--Mdir','obj',
  '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0',*sources],'verilate')==0
 assert run([a.make.resolve(),'-C','obj','-f','Vmister_pll_control_tb.mk','-j2','PYTHON3='+Path(sys.executable).as_posix()],'build')==0
 exe=out/'obj'/('Vmister_pll_control_tb'+('.exe' if os.name=='nt' else ''))
 assert run([exe],'positive')==0,(out/'positive.log').read_text()[-1500:]
 assert 'PASS PLL host:' in (out/'positive.log').read_text()
 assert run([exe,'+badc=1'],'bad-divider')!=0 and 'Wrong PLL frequency' in (out/'bad-divider.log').read_text()
 control=sources[0];original=control.read_text()
 before='if(watchdog==RECOVERY_CYCLES-1)begin watchdog<=0;state<=BOOT;recovery_reset<=0;end'
 assert original.count(before)==1
 mutant=out/'no-retry.sv';mutant.write_text(original.replace(before,before.replace('state<=BOOT','state<=RECOVER').replace('recovery_reset<=0','recovery_reset<=1')))
 assert run([a.verilator.resolve(),'--cc','--exe','--main','--timing','--assert','-Wno-fatal','--top-module','mister_pll_control_tb','--Mdir','mutant-obj',
  '-CFLAGS','-std=c++20 -D_GLIBCXX_USE_CXX11_ABI=0',mutant,sources[1]],'mutant-verilate')==0
 assert run([a.make.resolve(),'-C','mutant-obj','-f','Vmister_pll_control_tb.mk','-j2','PYTHON3='+Path(sys.executable).as_posix()],'mutant-build')==0
 mutant_exe=out/'mutant-obj'/exe.name
 assert run([mutant_exe],'no-retry')!=0 and 'Configuration did not complete' in (out/'no-retry.log').read_text()
 q=dict(status='pass',commands=commands,source_sha256={name:sha(ROOT/name) for name in names},
  negative_controls_rejected=2,timeout_failure_exercised=True,partial_reset_exercised=True,
  automatic_retry=True,late_initial_lock=True,persistent_fault_visible=True,idle_lock_loss_recovery=True,
  frequencies_MHz=[25.173611,28.320312],loop=dict(N=8,M=145,VCO_MHz=906.25,C=[36,32]),scope='Authored Avalon contract and independent integer-divider arithmetic; no analogue PLL certification',
  logs_sha256={name:sha(out/(name+'.log')) for name in ['positive','bad-divider','no-retry']})
 (out/'report.json').write_text(json.dumps(q,indent=2)+'\n');print('PASS PLL host and bad-divider negative')

if __name__=='__main__':main()
