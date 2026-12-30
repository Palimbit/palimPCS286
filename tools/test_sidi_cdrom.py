#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
"""The ATAPI CD-ROM of the SiDi build with a model of the microcontroller (tests/sidi_cdrom_tb.sv).

    python tools/test_sidi_cdrom.py <new directory> [--bytes 2048|1024] [--mutants [--part I/N] [--only TEXT]] [--iverilog PATH --vvp PATH]

The slot card, the storage module and its SPI block, between a host that
issues the register sequences of ATA/ATAPI-4 and a model of the firmware's IDE
service on the SPI pins. With --mutants each change of the list must make the
bench fail. Simulation only.
"""
import argparse, subprocess, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
CARD = 'boards/sidi/pcs286_sidi_cdrom.sv'
SPI = 'boards/sidi/pcs286_sidi_spi.sv'
STORAGE = 'boards/sidi/pcs286_sidi_storage.sv'
FILES = [SPI, STORAGE, CARD, 'tests/sidi_cdrom_tb.sv']
MUTANTS = [
    # the slot
    ('376h not the card\'s', CARD, "control_block=io_port==16'h0376;", "control_block=1'b0;"),
    ('377h the card\'s too', CARD, "control_block=io_port==16'h0376;", "control_block=io_port[15:1]==15'h01bb;"),
    ('178h-17Fh the card\'s too', CARD, "command_block=io_port[15:3]==13'h002e", "command_block=io_port[15:4]==12'h017"),
    ('everything goes on', CARD, 'assign next_valid=io_valid&&!card;', 'assign next_valid=io_valid;'),
    ('nothing goes on', CARD, 'assign next_valid=io_valid&&!card;', 'assign next_valid=0;'),
    ('reply of the next device lost', CARD, 'if(io_valid&&io_ready)owner<=card;', 'if(io_valid&&io_ready)owner<=1;'),
    ('error of the next device', CARD, "assign io_error=owner?2'd0:next_error;", "assign io_error=2'd0;"),
    # registers
    ('status of device 1', CARD, "wire [7:0] status=device?8'h00:", "wire [7:0] status=(1'b0)?8'h00:"),
    ('no BSY with SRST', CARD, '{bsy||srst,drdy,', '{bsy,drdy,'),
    ('interrupt with device 1', CARD, 'assign irq=interrupt&&!nien&&!device&&fitted;', 'assign irq=interrupt&&!nien&&fitted;'),
    ('nIEN', CARD, 'assign irq=interrupt&&!nien&&!device&&fitted;', 'assign irq=interrupt&&!device&&fitted;'),
    ('nIEN not written', CARD, 'nien<=io_wdata[1];srst<=io_wdata[2];', 'srst<=io_wdata[2];'),
    ('SRST not written', CARD, 'nien<=io_wdata[1];srst<=io_wdata[2];', 'nien<=io_wdata[1];'),
    ('Alternate Status takes the interrupt', CARD, 'if(host_read&&command_block&&host_reg==7&&!device)interrupt<=0;', 'if(host_read&&host_reg[2:1]==3&&!device)interrupt<=0;'),
    ('Status of device 1 takes the interrupt', CARD, 'if(host_read&&command_block&&host_reg==7&&!device)interrupt<=0;', 'if(host_read&&command_block&&host_reg==7)interrupt<=0;'),
    ('Status does not take the interrupt', CARD, 'if(host_read&&command_block&&host_reg==7&&!device)interrupt<=0;', ''),
    ('signature: count', CARD, "task signature;begin count<=8'h01;", "task signature;begin count<=8'h00;"),
    ('signature: number', CARD, "number<=8'h01;cyll<=8'h14;", "number<=8'h00;cyll<=8'h14;"),
    ('signature: cylinder low', CARD, "cyll<=8'h14;cylh<=8'heb;end endtask", "cyll<=8'h00;cylh<=8'heb;end endtask"),
    ('signature: cylinder high', CARD, "cyll<=8'h14;cylh<=8'heb;end endtask", "cyll<=8'h14;cylh<=8'h00;end endtask"),
    ('Error after reset', CARD, "give_up;signature;error<=8'h01;head<=0;bsy<=0;", "give_up;signature;error<=8'h00;head<=0;bsy<=0;"),
    ('DEV after reset', CARD, "give_up;signature;error<=8'h01;head<=0;bsy<=0;", "give_up;signature;error<=8'h01;bsy<=0;"),
    ('DRDY after reset', CARD, "error<=8'h01;head<=0;bsy<=0;drdy<=0;", "error<=8'h01;head<=0;bsy<=0;"),
    ('interrupt kept over reset', CARD, 'drdy<=0;err<=0;interrupt<=0;dma<=0;mode<=0;', 'drdy<=0;err<=0;dma<=0;mode<=0;'),
    # commands of the device
    ('device 1 takes commands', CARD, 'end else if(!device)begin', 'end else begin'),
    ('DIAGNOSTIC keeps DEV', CARD, "give_up;signature;head<=0;error<=8'h01;", "give_up;signature;error<=8'h01;"),
    ('DIAGNOSTIC without interrupt', CARD, "head<=0;error<=8'h01;bsy<=0;drdy<=0;err<=0;interrupt<=1;", "head<=0;error<=8'h01;bsy<=0;drdy<=0;err<=0;"),
    ('DIAGNOSTIC only for device 0', CARD, "7:if(io_wdata[7:0]==8'h90)begin", "7:if(io_wdata[7:0]==8'h90&&!device)begin"),
    ('DEVICE RESET with interrupt', CARD, "give_up;signature;error<=8'h01;bsy<=0;drdy<=0;err<=0;interrupt<=0;", "give_up;signature;error<=8'h01;bsy<=0;drdy<=0;err<=0;interrupt<=1;"),
    ('DEVICE RESET without signature', CARD, "give_up;signature;error<=8'h01;bsy<=0;drdy<=0;err<=0;interrupt<=0;", "give_up;error<=8'h01;bsy<=0;drdy<=0;err<=0;interrupt<=0;"),
    ('DEVICE RESET keeps the command', CARD, "give_up;signature;error<=8'h01;bsy<=0;drdy<=0;err<=0;interrupt<=0;", "signature;error<=8'h01;bsy<=0;drdy<=0;err<=0;interrupt<=0;"),
    ('DEVICE RESET sets DRDY', CARD, "give_up;signature;error<=8'h01;bsy<=0;drdy<=0;err<=0;interrupt<=0;", "give_up;signature;error<=8'h01;bsy<=0;drdy<=1;err<=0;interrupt<=0;"),
    ('DEVICE RESET refused when busy', CARD, "if(io_wdata[7:0]==8'h08)begin", "if(io_wdata[7:0]==8'h08&&!bsy&&!drq)begin"),
    ('commands taken when busy', CARD, 'end else if(!bsy&&!drq)begin', 'end else begin'),
    ('IDENTIFY DEVICE without signature', CARD, "8'hec:begin signature;aborted;end", "8'hec:aborted;"),
    ('IDENTIFY DEVICE to the microcontroller', CARD, "8'hec:begin signature;aborted;end", "8'hec:begin bsy<=1;pending<=1;command<=8'hec;end"),
    ('PACKET with DMA taken', CARD, "8'ha0:if(dma)aborted;else begin", "8'ha0:begin"),
    ('SET FEATURES: any subcommand', CARD, "8'hef:if(mode&&(", "8'hef:if(("),
    ('SET FEATURES: any mode', CARD, "(count[7:1]==0||count[7:3]==5'b00001))begin", "(1'b1))begin"),
    ('SET FEATURES: no PIO modes', CARD, "count[7:1]==0||count[7:3]==5'b00001", "count[7:1]==0"),
    ('SET FEATURES: no default mode', CARD, "count[7:1]==0||count[7:3]==5'b00001", "count[7:3]==5'b00001"),
    ('SET FEATURES without interrupt', CARD, "begin drdy<=1;interrupt<=1;end else aborted;", "begin drdy<=1;end else aborted;"),
    ('abort: Error', CARD, "task aborted;begin error<=8'h04;", "task aborted;begin error<=8'h00;"),
    ('abort: no ERR', CARD, "error<=8'h04;err<=1;drdy<=1;", "error<=8'h04;drdy<=1;"),
    ('abort: no interrupt', CARD, 'bsy<=0;interrupt<=1;end endtask', 'bsy<=0;end endtask'),
    ('ERR kept by the next command', CARD, 'interrupt<=0;err<=0;\n      case', 'interrupt<=0;\n      case'),
    ('no BSY after PACKET', CARD, "else begin bsy<=1;pending<=1;command<=8'ha0;end", "else begin pending<=1;command<=8'ha0;end"),
    ('no BSY after IDENTIFY PACKET', CARD, "8'ha1:begin bsy<=1;pending<=1;command<=8'ha1;end", "8'ha1:begin pending<=1;command<=8'ha1;end"),
    # blocks
    ('word 49 as sent', CARD, "(!packet&&pointer=={{(AB-6){1'b0}},7'd98}) ? 8'h02 : fw_data", 'fw_data'),
    ('word 49 in packet data too', CARD, "(!packet&&pointer==", "(pointer=="),
    ('odd block: last byte lost', CARD, 'wire fw_tail=fw_status&&!discard&&loading&&low_valid;', 'wire fw_tail=0;'),
    ('odd block: length rounded down', CARD, 'length<=low_valid?advanced:pointer;', 'length<=pointer;'),
    ('block shown before the status', CARD, 'if(low_valid)pointer<=advanced;\n', 'if(low_valid)pointer<=advanced;drq<=1;bsy<=0;\n'),
    ('block without interrupt', CARD, "drq<=1;bsy<=0;last<=fw_data[7];last_error<=fw_data[0];\n     if(fw_data[4])interrupt<=1;", "drq<=1;bsy<=0;last<=fw_data[7];last_error<=fw_data[0];"),
    ('last block not known', CARD, 'drq<=1;bsy<=0;last<=fw_data[7];', "drq<=1;bsy<=0;last<=1'b0;"),
    ('every block the last', CARD, 'drq<=1;bsy<=0;last<=fw_data[7];', "drq<=1;bsy<=0;last<=1'b1;"),
    ('no interrupt at the end', CARD, "if(packet)begin count<=8'h03;interrupt<=1;end", "if(packet)begin count<=8'h03;end"),
    ('no reason at the end', CARD, "if(packet)begin count<=8'h03;interrupt<=1;end", "if(packet)begin interrupt<=1;end"),
    ('interrupt at the end of IDENTIFY', CARD, "if(packet)begin count<=8'h03;interrupt<=1;end", "begin interrupt<=1;end"),
    ('BSY after the last block', CARD, 'if(!last)bsy<=1;', "if(1'b1)bsy<=1;"),
    ('no BSY between blocks', CARD, 'if(!last)bsy<=1;', "if(1'b0)bsy<=1;"),
    ('DRQ one word short', CARD, 'wire block_done=advanced>=length;', 'wire block_done=advanced+2>=length;'),
    ('DRQ one word long', CARD, 'wire block_done=advanced>=length;', 'wire block_done=advanced>length;'),
    ('block kept unread', CARD, '    else begin\n     unread<=0;', '    else begin'),
    ('unread not set', CARD, "begin loading<=1;unread<=1;pointer<=0;low_valid<=0;end", "begin loading<=1;pointer<=0;low_valid<=0;end"),
    ('pointer not rewound for a block', CARD, "begin loading<=1;unread<=1;pointer<=0;low_valid<=0;end", "begin loading<=1;unread<=1;low_valid<=0;end"),
    ('pointer not rewound for the host', CARD, 'loading<=0;low_valid<=0;pointer<=0;length<=', 'loading<=0;low_valid<=0;length<='),
    ('data read without DRQ moves', CARD, 'wire data_access=strobe&&command_block&&host_reg==0&&drq&&!device;', 'wire data_access=strobe&&command_block&&host_reg==0&&!device;'),
    ('host writes into a block for it', CARD, 'host_put=data_access&&io_write&&!to_host', 'host_put=data_access&&io_write'),
    ('direction not set', CARD, 'if(fw_data[3])begin to_host<=1;packet<=fw_data[5];end', 'if(fw_data[3])begin packet<=fw_data[5];end'),
    ('packet flag not set', CARD, 'if(fw_data[3])begin to_host<=1;packet<=fw_data[5];end', 'if(fw_data[3])begin to_host<=1;end'),
    # data from the host
    ('command packet of 10 bytes', CARD, "4'd12}", "4'd10}"),
    ('command packet as long as the limit', CARD, "length<=count[0] ? ", "length<=1'b0 ? "),
    ('list as long as the buffer', CARD, "unlimited ? FULL : limit[AB:0];", "FULL;"),
    ('no interrupt for the list', CARD, "else begin drq<=1;bsy<=0;end\n     if(fw_data[4])interrupt<=1;", "else begin drq<=1;bsy<=0;end"),
    ('written never told', CARD, 'if(!to_host)begin bsy<=1;written<=1;end', 'if(!to_host)begin bsy<=1;end'),
    ('no BSY after the packet', CARD, 'if(!to_host)begin bsy<=1;written<=1;end', 'if(!to_host)begin written<=1;end'),
    ('written told at once', CARD, "level_written<=written&&!discard;", "level_written<=!discard;"),
    ('read back: high and low swapped', CARD, 'sck_reply=sck_high?sck_q[15:8]:sck_q[7:0];', 'sck_reply=sck_high?sck_q[7:0]:sck_q[15:8];'),
    ('read back: from byte 5', CARD, "wire [10:0] sck_index=sck_count-11'd5;", "wire [10:0] sck_index=sck_count-11'd4;"),
    # the end of a command
    ('end without interrupt', CARD, "if(command==8'ha0)count<=8'h03;\n      if(fw_data[4])interrupt<=1;", "if(command==8'ha0)count<=8'h03;"),
    ('end without reason', CARD, "if(command==8'ha0)count<=8'h03;", ''),
    ('end without ERR', CARD, 'drq<=0;bsy<=0;err<=fw_data[0];written<=0;', 'drq<=0;bsy<=0;written<=0;'),
    ('no DRDY with an answer', CARD, '    drdy<=1;\n    if(fw_data[3])', '    if(fw_data[3])'),
    ('command kept pending', CARD, 'if(fw_data[7])begin pending<=0;taken<=0;command<=0;end', 'if(fw_data[7])begin taken<=0;command<=0;end'),
    ('Error not written', CARD, 'if(fw_index==9)error<=fw_data;', ''),
    ('count not written', CARD, '11:count<=fw_data;13:number<=fw_data;', '13:number<=fw_data;'),
    ('byte count low not written', CARD, '15:cyll<=fw_data;17:cylh<=fw_data;', '17:cylh<=fw_data;'),
    ('byte count high not written', CARD, '15:cyll<=fw_data;17:cylh<=fw_data;', '15:cyll<=fw_data;'),
    # what the microcontroller reads
    ('limit as the host wrote it', CARD, 'wire [15:0] told=unlimited ? LIMIT : ', "wire [15:0] told=1'b0 ? LIMIT : "),
    ('limit 0 as it is', CARD, 'wire unlimited=limit==0||limit>LIMIT;', 'wire unlimited=limit>LIMIT;'),
    ('odd limit as it is', CARD, "limit==16'd1 ? limit : {limit[15:1],1'b0};", 'limit;'),
    ('limit 1 becomes 0', CARD, "limit==16'd1 ? limit : {limit[15:1],1'b0};", "{limit[15:1],1'b0};"),
    ('channel bit', CARD, "18:sck_reply=8'h01;", "18:sck_reply=8'h00;"),
    ('command not read', CARD, '21:sck_reply=command;', '21:sck_reply=0;'),
    ('Device/Head not read', CARD, '19:sck_reply=head;', '19:sck_reply=0;'),
    ('count read as limit', CARD, '15:sck_reply=told[7:0];17:sck_reply=told[15:8];', '15:sck_reply=cyll;17:sck_reply=cylh;'),
    # the status bits
    ('command bit never', CARD, "command_sync&&settled,2'b0}", "1'b0,2'b0}"),
    ('command bit while a block is unread', CARD, 'level_command<=discard||(pending&&!unread);', 'level_command<=discard||pending;'),
    ('command bit not held for one given up', CARD, 'level_command<=discard||(pending&&!unread);', 'level_command<=pending&&!unread;'),
    ('command bit as before the frame', CARD, "command_sync&&settled,2'b0}", "command_sync,2'b0}"),
    ('written bit as before the frame', CARD, 'written_sync&&settled,', 'written_sync,'),
    ('A0h frames not counted', CARD, "(sck_byte==8'ha0||sck_byte==8'hf0)", "(sck_byte==8'hf0)"),
    ('F0h frames not counted', CARD, "(sck_byte==8'ha0||sck_byte==8'hf0)", "(sck_byte==8'ha0)"),
    ('A0h frames not acknowledged', CARD, "mark<=fw_status||(fw_valid&&fw_sof&&fw_data==8'ha0);", 'mark<=fw_status;'),
    ('F0h frames not acknowledged', CARD, "mark<=fw_status||(fw_valid&&fw_sof&&fw_data==8'ha0);", "mark<=(fw_valid&&fw_sof&&fw_data==8'ha0);"),
    # a command given up
    ('nothing dropped', CARD, 'if((taken||fw_taking)&&!fw_ending)discard<=1;', ''),
    ('taken not kept', CARD, 'if(fw_taking)begin taken<=1;if(!pending)discard<=1;end', 'if(fw_taking)begin if(!pending)discard<=1;end'),
    ('dropping never ends', CARD, 'if(discard)begin if(fw_data[7])begin discard<=0;taken<=0;end end', 'if(discard)begin end'),
    ('dropping ends with any status', CARD, 'if(discard)begin if(fw_data[7])begin discard<=0;taken<=0;end end', 'if(discard)begin discard<=0;taken<=0;end'),
    ('registers of a command given up', CARD, "wire fw_registers=fw_byte&&fw_command==8'h90&&!discard;", "wire fw_registers=fw_byte&&fw_command==8'h90;"),
    ('blocks of a command given up', CARD, "if(fw_data==8'ha0&&!discard)begin", "if(fw_data==8'ha0)begin"),
    ('machine reset keeps the command', CARD, '  if(reset||srst)begin\n   give_up;', '  if(reset||srst)begin\n   if(srst)give_up;'),
    # SPI block and storage
    ('no features', STORAGE, "CDROM!=0?32'h00000200:32'h0", "32'h0"),
    ('features of an ATA disk', STORAGE, "CDROM!=0?32'h00000200:32'h0", "32'h00000100"),
    ('features of the other device', STORAGE, "CDROM!=0?32'h00000200:32'h0", "32'h00000800"),
    ('features without 80h', SPI, "1:reply=8'h80;2:reply=FEATURES[31:24];", "1:reply=8'h00;2:reply=FEATURES[31:24];"),
    ('features a byte early', SPI, '4:reply=FEATURES[15:8];5:reply=FEATURES[7:0];', '3:reply=FEATURES[15:8];4:reply=FEATURES[7:0];'),
    ('no reply on the data select', SPI, 'else if(channel==0)reply=data_reply;', ''),
    ('frames of the user select counted', SPI, 'assign data_first=first&&channel==0;', 'assign data_first=first;'),
    ('frames of the user select to the card', STORAGE, 'assign cd_valid=take&&rx_channel==0;', 'assign cd_valid=take;'),
    ('menu without the entry', STORAGE, "CDROM!=0?$bits(CONF_CD)/8:$bits(CONF)/8", '$bits(CONF)/8'),
]


class Invalid(Exception):
    pass


def compile_(a, out, replace=None):
    paths = [str((replace or {}).get(x, ROOT / x)) for x in FILES]
    cmd = [a.iverilog, '-g2012', '-DSIMULATION', '-P', f'sidi_cdrom_tb.BYTES={a.bytes}', '-s', 'sidi_cdrom_tb', '-o', str(out / 'tb.vvp')] + paths
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode:
        if replace: raise Invalid((r.stdout + r.stderr)[-300:])
        sys.exit((r.stdout + r.stderr)[-3000:])


def run(a, out):
    try:
        r = subprocess.run([a.vvp, '-n', 'tb.vvp'] + (['+trace'] if a.trace else []), cwd=out, capture_output=True, text=True, timeout=a.timeout)
        text = r.stdout + r.stderr
    except subprocess.TimeoutExpired as e:
        text = (e.stdout or b'').decode(errors='replace') if isinstance(e.stdout, bytes) else (e.stdout or '')
        text += '\nFAIL: the run did not end'
        r = None
    (out / 'run.log').write_text(text)
    line = [x for x in text.splitlines() if x.startswith('PASS SiDi CD-ROM')]
    return (line[0] if line and r and not r.returncode else None), text


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('directory', type=Path)
    ap.add_argument('--bytes', type=int, default=2048, choices=(1024, 2048))
    ap.add_argument('--mutants', action='store_true'); ap.add_argument('--part', default='1/1')
    ap.add_argument('--only', action='append', help='with --mutants: only those whose name has this text')
    ap.add_argument('--trace', action='store_true', help='every command of the model in run.log')
    ap.add_argument('--timeout', type=int, default=1800)
    ap.add_argument('--iverilog', default='iverilog'); ap.add_argument('--vvp', default='vvp')
    a = ap.parse_args(); out = a.directory.resolve(); out.mkdir(parents=True, exist_ok=True)
    if not a.mutants:
        compile_(a, out); ok, text = run(a, out)
        print('\n'.join(x for x in text.splitlines() if x.startswith(('FAIL', 'PASS', 'commands'))))
        sys.exit(0 if ok else 1)
    part, parts = map(int, a.part.split('/'))
    survivors = []
    todo = [m for i, m in enumerate(MUTANTS) if i % parts == part - 1 and (not a.only or any(x in m[0] for x in a.only))]
    for name, path, old, new in todo:
        text = (ROOT / path).read_text()
        if text.count(old) != 1: sys.exit(f'{name}: the text occurs {text.count(old)} times in {path}')
        d = out / f'm{MUTANTS.index((name, path, old, new)):03d}'; d.mkdir(exist_ok=True)
        (d / Path(path).name).write_text(text.replace(old, new))
        try:
            compile_(a, d, {path: d / Path(path).name}); ok, log = run(a, d)
        except Invalid as e:
            print(f'INVALID: {name}  {str(e).strip().splitlines()[-1][:120]}', flush=True); survivors.append(name + ' (does not compile)')
            continue
        why = next((x for x in log.splitlines() if x.startswith('FAIL')), '')
        print(f'{"SURVIVES" if ok else "rejected"}: {name}  {why[:90]}', flush=True)
        if ok: survivors.append(name)
        (d / 'tb.vvp').unlink(missing_ok=True)
    print(f'{len(todo) - len(survivors)} of {len(todo)} rejected' + (': ' + ', '.join(survivors) if survivors else ''))
    sys.exit(1 if survivors else 0)


if __name__ == '__main__':
    main()
