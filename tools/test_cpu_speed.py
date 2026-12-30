#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""HISPEED and IOHALFSP from the keyboard controller P2, on the whole system.

    python tools/test_cpu_speed.py --cpu <palim286> --output <dir> --iverilog <iverilog> --vvp <vvp>

An authored real-mode guest (tests/cpu_speed_tb.sv) sets P2 bits 1-0 with
command 84h as BIOS 1.42 does for its 12/12, 12/6 and 6/6 settings and runs
port 61h reads and NOPs; the bench counts the processor clock enables the
CPU gets during I/O bus cycles and the rest (GC101/GC102 data sheet pp.6, 7,
21), in the four CPU frontend modes with 0 and 7 wait states, and the wait states
of each I/O cycle. Five mutants must be rejected: P2 bit 1 not inverted, the
two bits swapped, the HT101A speed block bypassed, no I/O wait states, and a
word with the wait states of a byte. Functional simulation only.
"""
import argparse,json,shutil,struct,subprocess
from pathlib import Path
from test_registers import ROOT,sha,source_matches

def program():
 def poll(mask,branch):return bytes.fromhex('e464a8')+bytes([mask,branch,0xfa])
 def p2(value):return poll(2,0x75)+bytes([0xb0,0x84,0xe6,0x64])+poll(2,0x75)+bytes([0xb0,value,0xe6,0x60])+poll(2,0x75)
 def marker(k):return bytes.fromhex('c606')+struct.pack('<H',0x400+k)+bytes([1])
 # 300 times: IN AL,61h, IN AX,62h and three NOPs.
 loop=bytes.fromhex('b92c01')+bytes.fromhex('e461e562909090e2f7')
 c=bytes.fromhex('b800108ed8')+marker(0)+loop
 # RSEL bits as after reset (P2 bits 7, 2, 4 high), bits 1-0 the setting.
 for k,value in [(1,0xfc),(2,0xfd),(3,0xfe),(4,0xfc)]:c+=p2(value)+marker(k)+loop
 c+=bytes.fromhex('f4')
 ram={0x10100+i:v for i,v in enumerate(c)}
 ram.update({0x10400+i:0 for i in range(8)})
 return ram,{0x1fff0+i:v for i,v in enumerate(bytes.fromhex('ea00010010'))},[(0x10404,1)]

def main():
 ap=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
 for n in ['cpu','output','iverilog','vvp']:ap.add_argument('--'+n,type=Path,required=True)
 a=ap.parse_args();cpu=a.cpu.resolve();out=a.output.resolve();out.mkdir(parents=True,exist_ok=False);frozen=out/'inputs'
 lock=json.loads((ROOT/'cpu-reference-lock.json').read_text());refs={**lock['files_sha256'],**lock['notice_files_sha256']}
 assert subprocess.check_output(['git','-c','safe.directory='+cpu.as_posix(),'-C',cpu,'rev-parse','HEAD'],text=True).strip()==lock['commit']
 for n,h in refs.items():assert source_matches(cpu/n,h),n
 own=[f.relative_to(ROOT).as_posix() for f in (ROOT/'rtl').glob('*.sv')]+['vendor/palimHeadland/rtl/chips/palim_ht101a_nmi_mask.sv','vendor/palimHeadland/rtl/chips/palim_ht101a_misc.sv','vendor/palimHeadland/rtl/chips/palim_ht101a_pic.sv','vendor/palimHeadland/rtl/chips/palim_ht101a_pit.sv','vendor/palimHeadland/rtl/chips/palim_ht101a_dma.sv','vendor/palimHeadland/rtl/chips/palim_ht101a.sv','vendor/palimHeadland/rtl/chips/palim_ht101a_rsel_decode.sv','vendor/palimHeadland/rtl/chips/palim_ht102_a20_gate.sv','vendor/palimHeadland/rtl/chips/palim_ht101a_speed.sv','vendor/palimHeadland/rtl/chips/palim_gc103_regs.sv','vendor/palimPCPeripherals/rtl/chips/palim_pic8259.sv','vendor/palimPCPeripherals/rtl/chips/palim_at_dma.sv','vendor/palimPCPeripherals/rtl/chips/palim_ls612.sv','vendor/palimPCPeripherals/rtl/chips/palim_dma8237.sv','vendor/palimPCPeripherals/rtl/chips/palim_vl16c451.sv','vendor/palimPCPeripherals/rtl/chips/palim_ds1287.sv','vendor/palimOlivetti/rtl/palim_ioc02.sv','vendor/palimPCPeripherals/rtl/chips/palim_pit8254.sv','vendor/palimPCPeripherals/rtl/chips/palim_pit8254_counter.sv']+['tests/cpu_speed_tb.sv','tests/byte_backend.sv','tools/test_cpu_speed.py','tools/test_registers.py','cpu-reference-lock.json']
 hashes={n:sha(ROOT/n) for n in own}
 for base,names,prefix in [(ROOT,own,''),(cpu,refs,'Palim286')]:
  for n in names:p=frozen/prefix/n;p.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(base/n,p)
 ram,rom,checks=program();(out/'programs').mkdir()
 for name,values in [('ram',ram),('rom',rom)]:
  (out/'programs'/(name+'.hex')).write_text(''.join(f'@{k:x} {v:02x}'+chr(10) for k,v in sorted(values.items())),encoding='ascii')
 (out/'programs/checks.txt').write_text(''.join(f'{k:x} {v:x}'+chr(10) for k,v in checks),encoding='ascii')
 iv=a.iverilog.resolve();sources=[frozen/n for n in own if n.endswith('.sv')]+[frozen/'Palim286'/n for n in lock['files_sha256']]
 def compile_(mode,files,binary):
  r=subprocess.run([str(x) for x in [iv,'-B',iv.parent.parent/'lib/ivl','-g2012','-I',frozen/'Palim286/rtl','-s','cpu_speed_tb',f'-Pcpu_speed_tb.MODE={mode}','-o',binary,*files]],capture_output=True,text=True)
  (out/(binary.stem+'-compile.log')).write_text(r.stdout+r.stderr);assert r.returncode==0,r.stderr
 def execute(binary,waits,label):
  try:
   r=subprocess.run([a.vvp.resolve(),binary,'+ram='+str(out/'programs/ram.hex'),'+rom='+str(out/'programs/rom.hex'),
     '+checks='+str(out/'programs/checks.txt'),f'+waits={waits}'],capture_output=True,text=True,timeout=900);log=r.stdout+r.stderr
  except subprocess.TimeoutExpired:log='timeout'
  (out/(label+'.log')).write_text(log);return next((x for x in log.splitlines() if x.startswith('PASS ')),None)
 runs=[]
 for mode in range(4):
  binary=out/f'mode{mode}.vvp';compile_(mode,sources,binary)
  for waits in [0,7]:
   line=execute(binary,waits,f'mode{mode}-w{waits}');assert line,(mode,waits);print(line,flush=True);runs.append({'mode':mode,'waits':waits,'result':line})
 # Negative controls: each must make the guest's checks fail.
 mutants=[('p2-bit1-not-inverted','rtl/pcs286_at_devices.sv','assign hispeed=!s6[1];','assign hispeed=s6[1];'),
          ('p2-bits-swapped','rtl/pcs286_at_devices.sv','assign hispeed=!s6[1];assign iohalfsp=s6[0];','assign hispeed=!s6[0];assign iohalfsp=s6[1];'),
          ('speed-bypassed','rtl/pcs286_system.sv','.ce_out(board_cpu_ce));','.ce_out());assign board_cpu_ce=cpu_ce;'),
          ('no-io-waits','rtl/pcs286_system.sv','.io_waits(cpu_io_waits)',".io_waits(4'd0)"),
          ('word-as-byte','rtl/pcs286_system.sv',"4'd10):4'd4","4'd4):4'd4")]
 rejected=[]
 for name,path,old,new in mutants:
  source=frozen/path;text=source.read_text();assert text.count(old)==1,name
  mdir=out/('mutant-'+name);mdir.mkdir();(mdir/source.name).write_text(text.replace(old,new))
  binary=out/(name+'.vvp');compile_(3,[mdir/source.name if s==source else s for s in sources],binary)
  assert execute(binary,0,'mutant-'+name) is None,('mutant escaped',name);rejected.append(name);print('rejected mutant',name,flush=True)
 for n,h in hashes.items():assert sha(ROOT/n)==h,n
 for n,h in refs.items():assert source_matches(cpu/n,h),n
 (out/'report.json').write_text(json.dumps({'schema':'pcs286-cpu-speed-v1','status':'pass','project_inputs_sha256':hashes,'cpu_reference':lock,
  'runs':runs,'checks':len(checks),'mutants_rejected':rejected,'physical_validation':False},indent=2)+chr(10))
 print('PASS SPEED: %d runs, %d mutants rejected; %s'%(len(runs),len(rejected),out/'report.json'))
if __name__=='__main__':main()
