# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""PC speaker output of the MiSTer build without the sound card.

    python tools/test_mister_speaker.py --output build/<new dir> --iverilog <exe> --vvp <exe>

1. Routing: the MiSTer body connects, in its branch without the card
   (AUDIO_ENABLE=0), the system's pc_speaker, the menu's speaker switch
   (audio_settings[2], status[36]) and the machine reset to
   pcs286_mister_speaker, and that module to audio_left/audio_right, which
   pcs286.sv wires to AUDIO_L/AUDIO_R.
2. Simulation (Icarus): tests/mister_speaker_tb.sv drives the speaker bit
   from the CPU clock and compares every service-clock sample with a model of
   the speaker filter, at the four volumes, in reset and with a constant level.
3. Negative controls: five mutations of pcs286_mister_speaker.sv must fail,
   each at the comparison that covers it.

Functional simulation only; no fit, timing or hardware claim.
"""
import argparse,json,re,shutil,subprocess
from pathlib import Path
from test_registers import ROOT,sha

FILES=['boards/mister-de10-nano/pcs286_mister_speaker.sv','rtl/pcs86/audio/pcs86_audio_mix.sv','tests/mister_speaker_tb.sv',
 'boards/mister-de10-nano/derived/pcs286_mister_body.vh','boards/mister-de10-nano/pcs286.sv','boards/mister-de10-nano/pcs286_options.vh','tools/test_mister_speaker.py']
MUTATIONS={'positive':None,
 'speaker-disconnected':('.speaker_bit(speaker_sync[1])',".speaker_bit(1'b0)",'model mismatches (full volume)'),
 'unsynchronized':('.speaker_bit(speaker_sync[1])','.speaker_bit(pc_speaker)','model mismatches (full volume)'),
 'volume-ignored':('.speaker_volume(speaker_volume)',".speaker_volume(2'd0)",'model mismatches (50%)'),
 'right-silent':('assign audio_right=pcm;','assign audio_right=0;',' right 0'),
 'reset-ignored':('.reset_n(machine_reset_n)',".reset_n(1'b1)",'model mismatches (full volume)')}

SETTINGS='.audio_settings(status[38:34])'


def routing():
 body=(ROOT/'boards/mister-de10-nano/derived/pcs286_mister_body.vh').read_text()
 branch=body.split('end else begin:no_audio',1)[1].split('end endgenerate',1)[0]
 m=re.search(r'pcs286_mister_speaker\s+speaker\((.*?)\);',branch,re.S)
 assert m,'no pcs286_mister_speaker in the branch without the card'
 ports=dict(re.findall(r'\.(\w+)\(([^()]*)\)',m.group(1)))
 want={'service_clk':'video_clk','machine_reset_n':'cold_reset_n','pc_speaker':'pc_speaker','speaker_volume':"audio_settings[2] ? 2'd3 : 2'd0",
  'audio_left':'board_left','audio_right':'board_right'}
 assert ports==want,ports
 assert not re.search(r'assign (audio|board)_(left|right)',branch.split('if(CDROM_ENABLE)',1)[0]),'audio output also assigned elsewhere in the branch'
 # board_left/board_right reach the output through the sum with the CD audio, or directly without the CD-ROM card.
 cd=branch.split('if(CDROM_ENABLE)begin:cd_audio',1)[1].split('if(DIAG_VIDEO)',1)[0];with_cd,without=cd.split('end else begin:no_cd_audio')
 assert '.audio_left(board_left),.audio_right(board_right),.mix_left(audio_left),.mix_right(audio_right)' in with_cd,'the sum with the CD audio'
 assert 'assign audio_left=board_left;assign audio_right=board_right;' in without,'the output without the CD-ROM card'
 assert '.pc_speaker(pc_speaker)' in body.split('generate if(AUDIO_ENABLE)',1)[0],'system pc_speaker not connected'
 top=(ROOT/'boards/mister-de10-nano/pcs286.sv').read_text()
 assert '.AUDIO_ENABLE(SOUND_CARD)' in top and SETTINGS in top and '.audio_left(AUDIO_L),.audio_right(AUDIO_R)' in top
 return dict(ports=want,top='pcs286.sv: AUDIO_ENABLE(SOUND_CARD), audio_settings(status[38:34]), audio_left/right to AUDIO_L/AUDIO_R')


def main():
 ap=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
 for n in ['output','iverilog','vvp']:ap.add_argument('--'+n,type=Path,required=True)
 a=ap.parse_args();out=a.output.resolve();out.mkdir(parents=True,exist_ok=False)
 hashes={n:sha(ROOT/n) for n in FILES}
 for n in FILES:p=out/'inputs'/n;p.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(ROOT/n,p)
 route=routing();print('routing: body branch without the card drives AUDIO_L/AUDIO_R from pc_speaker',flush=True)
 src=out/'inputs/boards/mister-de10-nano/pcs286_mister_speaker.sv';iv=a.iverilog.resolve();line=None
 for name,mutation in MUTATIONS.items():
  source=src
  if mutation:
   text=src.read_text();assert text.count(mutation[0])==1,name;source=out/(name+'.sv');source.write_text(text.replace(*mutation[:2]))
  binary=out/(name+'.vvp')
  r=subprocess.run([str(x) for x in [iv,'-B',iv.parent.parent/'lib/ivl','-g2012','-s','mister_speaker_tb','-o',binary,source,
   out/'inputs/rtl/pcs86/audio/pcs86_audio_mix.sv',out/'inputs/tests/mister_speaker_tb.sv']],capture_output=True,text=True)
  (out/('compile-'+name+'.log')).write_text(r.stdout+r.stderr);assert r.returncode==0,r.stdout+r.stderr
  r=subprocess.run([a.vvp.resolve(),binary],capture_output=True,text=True,timeout=1800);(out/(name+'.log')).write_text(r.stdout+r.stderr)
  passed='PASS MISTER SPEAKER' in r.stdout and r.returncode==0
  assert passed if mutation is None else r.returncode!=0 and mutation[2] in r.stdout,(name,r.stdout[-1500:])
  if mutation:print('rejected',name,flush=True)
  else:line=next(x for x in r.stdout.splitlines() if x.startswith('PASS '));print(line,flush=True)
 for n,h in hashes.items():assert sha(ROOT/n)==h,n
 (out/'report.json').write_text(json.dumps({'schema':'pcs286-mister-speaker-v1','status':'pass','project_inputs_sha256':hashes,'routing':route,
  'result':line,'mutations_rejected':list(MUTATIONS)[1:],'simulator':'Icarus Verilog','physical_validation':False},indent=2)+'\n')
if __name__=='__main__':main()
