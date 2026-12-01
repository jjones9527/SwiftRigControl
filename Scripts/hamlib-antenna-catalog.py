#!/usr/bin/env python3
"""Inventory antenna declarations and pinned backend hooks without opening radios.

Uses the rebuilt client and the existing catalog's explicit reference model map.
This is a declaration audit, not wire or hardware certification.
"""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parent.parent
PIN = '49d0aeb3d6c6f2dd78623f973e057869ee8fa374'


def antenna_hooks(text):
    result = {}
    for direction in ('get', 'set'):
        match = re.search(r'Can ' + direction + r' Ant:.*?([YN])', text)
        if not match:
            raise ValueError(f'Missing {direction} antenna declaration')
        result[direction] = match[1] == 'Y'
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--json', required=True)
    args = parser.parse_args()
    build = Path(os.environ.get('HAMLIB_BUILD', ROOT / '.build/HamlibParityReference'))
    head = subprocess.check_output(['git', '-C', str(build), 'rev-parse', 'HEAD'], text=True).strip()
    rigctl = str(build / 'tests/rigctl')
    version = subprocess.check_output([rigctl, '--version'], text=True)
    if head != PIN or PIN[:7] not in version:
        parser.error('Hamlib source and binary must match the pin')
    client = str(ROOT / 'Tools/SwiftRigControlTools/.build/debug/HamlibDiffClient')
    caps = [json.loads(line) for line in subprocess.check_output([client, '--list', '--caps'], text=True).splitlines()]
    traits = {parts[0]: parts[1:] for line in subprocess.check_output([client, '--list', '--traits'], text=True).splitlines()
              if len(parts := line.split('\t')) == 3}
    reference = {item['radio']: item for item in json.loads((ROOT / 'Documentation/HAMLIB_CATALOG_2026-11-30.json').read_text())['radios']}
    dumps, rows = {}, []
    for cap in caps:
        name = cap['name']
        # Explicit historical rename; preserve the baseline model mapping.
        key = 'Ten-Tec Orion II (TT-599)' if name == 'Ten-Tec Orion II (TT-566)' else name
        model = reference[key].get('model')
        hooks = None
        if model is not None:
            if model not in dumps:
                dump = subprocess.check_output([rigctl, '-m', str(model), '-u'], text=True, stderr=subprocess.DEVNULL)
                dumps[model] = antenna_hooks(dump)
            hooks = dumps[model]
        protocol, names = traits[name]
        row = dict(radio=name, protocol=protocol, antenna_count=cap['antennaCount'],
                   antenna_trait='Antenna' in names.split(','), reference_model=model, reference_hooks=hooks)
        disposition = None
        if name == 'Icom IC-7100':
            disposition = 'Excluded: band-assigned connectors; manufacturer guide has no software antenna selector (see existing antenna evidence)'
        elif name in ('Yaesu FT-817', 'Yaesu FT-818'):
            disposition = 'Implemented read-only EEPROM path; no EEPROM writes or software setter'
        elif name in ('Elecraft KX2', 'Elecraft KX3'):
            disposition = 'Implemented single-port AN path; no multi-port switching advertised'
        row['disposition'] = disposition
        row['hook_gap'] = bool(hooks and any(hooks.values()) and cap['antennaCount'] <= 1 and disposition is None)
        rows.append(row)
    result = dict(reference=head, measurement='Declarations only; no radio opened; not wire/hardware parity', radios=rows)
    Path(args.json).write_text(json.dumps(result, indent=2) + '\n')
    for row in rows:
        if row['hook_gap']:
            print('HOOK-GAP', row['radio'], row['reference_hooks'])
    print(f'{len(rows)} entries; {sum(row["antenna_count"] > 1 for row in rows)} selectable; '
          f'{sum(row["hook_gap"] for row in rows)} reference hook gaps')


if __name__ == '__main__':
    main()
