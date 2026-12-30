# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). Guard the fitted pixel-PLL reconfiguration.
"""Post-fit guard of the pixel PLL, its management block, the PLL locks and the
video clock settings.

    python tools/test_mister_pll_reconfig.py --fit build/<name> [--quartus-sta <exe>]

Static timing analysis does not see any of these, so a fit can pass it and
still give a wrong or no picture:

1. The management block of the pixel PLL must be the one whose counter-select
   tables the fitter programs (altera_pll_reconfig_top, the framework's
   pll_cfg). The framework's pll_cfg_hdmi always writes physical output
   counter 5, right for the framework's own HDMI PLL only; the fitter is free
   to give the pixel PLL another physical counter, and then the management
   words change nothing while the block still reports completion.
2. The lock output of the pixel PLL is asynchronous. It may reach only the
   first stage of a declared synchronizer; any other register it reaches
   fails the guard.
3. Both video clocks are integer-N (no fractional division): the pixel PLL
   50 MHz /8 x145 = 906.25 MHz with output counter 36 (25.173611 MHz, the
   power-up rate; 32 for 28.320312 MHz is written at run time), and the
   service clock 28.320312 MHz (the same loop, /32).

The fitted location of the pixel PLL's output counter and its loop mode are
recorded.
"""
import argparse, json, re, subprocess
from pathlib import Path

PIXEL = 'pcs286_mister_pixel_pll:clocks|'
SERVICE = 'pcs286_mister_clocks:clocks|altera_pll:video_pll'
# Lock pin of the pixel PLL and the registers its level may reach.
LOCKS = {
    'emu|machine|regular.domain|master|clocks|pixel25_pll|cyclonev_pll|fpll_0|fpll|lock': [
        r'.*\|pcs286_mister_pll_control:control\|lock_sync\[0\]',
        r'.*\|pcs286_mister_pixel_pll:clocks\|pll_cfg:configuration\|.*altera_std_synchronizer:[^|]*\|din_s1',
        r'emu:emu\|pcs286_mister_machine:machine\|clock_probe_sync1\[\d+\]'],
}
PIXEL_EXPECTED = {'type': 'Integer PLL', 'vco': '906.25 MHz', 'fractional': 'N/A', 'm': '145', 'n': '8', 'c': '36',
                  'output': '25.173611 MHz'}
SERVICE_EXPECTED = {'type': 'Integer PLL', 'vco': '906.25 MHz', 'fractional': 'N/A', 'output': '28.320312 MHz'}
TCL = '''package require ::quartus::sta
project_open PCS286
create_timing_netlist
read_sdc
update_timing_netlist
foreach pin {%s} {
 set source [get_pins $pin]
 if {[get_collection_size $source]!=1} {error "Missing PLL lock pin $pin"}
 foreach_in_collection path [get_path -from $source -npaths 2000 -nworst 1] {puts "LOCKDATA\\t$pin\\t[get_node_info -name [get_path_info $path -to]]"}
 puts "LOCKPIN\\t$pin"
}
delete_timing_netlist
project_close
'''


def pll_block(text, marker):
    """The PLL Usage Summary block of the PLL whose header line contains marker."""
    summary = text[text.index('; PLL Usage Summary'):]
    m = re.search(r'^; [^\n]*' + re.escape(marker) + r'[^\n]*\n((?:; +-- [^\n]*\n|; +; +;\n)+)', summary, re.M)
    return m.group(1) if m else ''


def field(block, label):
    m = re.search(r'-- ' + re.escape(label) + r'\s*;\s*([^;\n]*?)\s*;', block)
    return m.group(1) if m else None


def clock_facts(block):
    return {'type': field(block, 'PLL Type'), 'vco': field(block, 'PLL VCO Frequency'),
            'fractional': field(block, 'PLL Fractional Division'), 'm': field(block, 'M Counter'),
            'n': field(block, 'N Counter'), 'c': field(block, 'C Counter'),
            'output': field(block, 'Output Clock Frequency'), 'mode': field(block, 'PLL Operation Mode'),
            'location': field(block, 'Output Clock Location')}


def fit_facts(text):
    """Facts of the fit report (text): management block, loop mode, counter, clocks."""
    generic = re.search(re.escape(PIXEL) + r'pll_cfg:configuration\|altera_pll_reconfig_top:', text) is not None
    fixed = PIXEL + 'pll_cfg_hdmi:' in text
    pixel = clock_facts(pll_block(text, PIXEL + 'altera_pll:pixel25_pll'))
    service = clock_facts(pll_block(text, SERVICE))
    return {'generic_management_block': generic, 'fixed_counter_management_block': fixed,
            'operation_mode': pixel['mode'], 'output_counter_location': pixel['location'],
            'pixel_pll': pixel, 'service_pll': service}


def judge(facts, lock_data, lock_pins):
    """List of failures for the facts and the lock fan-out (empty = pass)."""
    failures = []
    if not facts['generic_management_block'] or facts['fixed_counter_management_block']:
        failures.append('pixel PLL management block does not take its counter from the fitter')
    if not facts['output_counter_location']:
        failures.append('pixel PLL output counter location not found')
    for key, want in PIXEL_EXPECTED.items():
        if facts['pixel_pll'].get(key) != want:
            failures.append('pixel PLL %s is %r, expected %r' % (key, facts['pixel_pll'].get(key), want))
    for key, want in SERVICE_EXPECTED.items():
        if facts['service_pll'].get(key) != want:
            failures.append('service PLL %s is %r, expected %r' % (key, facts['service_pll'].get(key), want))
    for pin, allowed in LOCKS.items():
        if pin not in lock_pins or not lock_data.get(pin):
            failures.append('lock pin not analysed: ' + pin)
        for node in lock_data.get(pin, []):
            if not any(re.fullmatch(a, node) for a in allowed):
                failures.append('raw PLL lock reaches a register that is not a synchronizer: %s -> %s' % (pin, node))
    return failures


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--fit', required=True, type=Path)
    p.add_argument('--quartus-sta', type=Path, default=Path('C:/intelFPGA_lite/21.1/quartus/bin64/quartus_sta.exe'))
    a = p.parse_args()
    fit = a.fit.resolve()
    out = fit / 'pll-reconfig-guards'
    out.mkdir(exist_ok=False)
    text = (fit / 'output_files/PCS286.fit.rpt').read_text(errors='replace')
    facts = fit_facts(text)
    script = out / 'locks.tcl'
    script.write_text(TCL % ' '.join('{%s}' % pin for pin in LOCKS))
    run = subprocess.run([str(a.quartus_sta.resolve()), '-t', str(script)], cwd=fit, capture_output=True, text=True, timeout=1800)
    log = run.stdout + run.stderr
    (out / 'locks.log').write_text(log)
    assert run.returncode == 0, log[-2000:]
    lock_data, lock_pins = {}, set()
    for line in log.splitlines():
        f = line.split('\t')
        if f[0] == 'LOCKDATA':
            lock_data.setdefault(f[1], []).append(f[2])
        elif f[0] == 'LOCKPIN':
            lock_pins.add(f[1])
    failures = judge(facts, lock_data, lock_pins)
    # Controls: the same judgement must reject each defect it exists for.
    controls = {
        'fixed-counter-block': dict(facts, generic_management_block=False, fixed_counter_management_block=True),
        'no-management-block': dict(facts, generic_management_block=False),
        'fractional-pixel': dict(facts, pixel_pll=dict(facts['pixel_pll'], type='Fractional PLL',
                                                       fractional='3908420153 / 4294967296')),
        'old-loop': dict(facts, pixel_pll=dict(facts['pixel_pll'], vco='956.25 MHz', m='153', c='38',
                                               output='25.164473 MHz')),
        'service-28125': dict(facts, service_pll=dict(facts['service_pll'], output='28.125 MHz'))}
    rejected = {name: bool(judge(changed, lock_data, lock_pins)) for name, changed in controls.items()}
    raw = dict(lock_data)
    first = next(iter(LOCKS))
    raw[first] = raw.get(first, []) + ['emu:emu|pcs286_mister_machine:machine|pcs286_mister_video_domain:regular.domain|pcs286_mister_video_master:master|pcs286_mister_pixel_pll:clocks|pcs286_mister_pll_control:control|state.IDLE']
    rejected['raw-lock-into-state'] = bool(judge(facts, raw, lock_pins))
    report = dict(status='pass' if not failures and all(rejected.values()) else 'fail', facts=facts,
                  lock_data_fanout={k: sorted(v) for k, v in lock_data.items()}, failures=failures,
                  negative_controls_rejected=rejected)
    (out / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    assert not failures, failures
    assert all(rejected.values()), rejected
    print('PASS pixel PLL management block, lock fan-out and integer video clocks; output counter at',
          facts['output_counter_location'], 'loop mode', facts['operation_mode'])


if __name__ == '__main__':
    main()
