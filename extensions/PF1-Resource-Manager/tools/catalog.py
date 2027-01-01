"""Compile curated mechanical facts offline. Only wholly recognized profiles are executable."""
import argparse
import collections
import csv
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / 'data/afflictions.tsv'
LUA = ROOT / 'src/scripts/standard.lua'
AMOUNT = r'[1-9]\d*(?:d[1-9]\d*(?:\+\d+)?)?'
STAT = r'str|dex|con|int|wis|cha'
UNITS = {'round': 1, 'minute': 10, 'hour': 600, 'day': 14400, 'week': 100800}
CONDITIONS = {'blinded', 'confused', 'dazed', 'deafened', 'nauseated', 'paralyzed',
              'shaken', 'sickened', 'slowed', 'stunned', 'unconscious'}
SYNONYMS = {'blindness': 'blinded', 'confusion': 'confused', 'daze': 'dazed',
            'nausea': 'nauseated', 'paralysis': 'paralyzed'}


def amount(s):
    return int(s) if s.isdecimal() else s


def interval(s):
    m = re.fullmatch(fr'({AMOUNT}) (round|minute|hour|day|week)s?', s)
    if not m:
        return None
    n, unit = m.groups()
    if unit == 'week':
        if not n.isdecimal():
            return None
        return dict(amount=int(n)*7, unit='day')
    return dict(amount=amount(n), unit=unit)


def schedule(text):
    m = re.fullmatch(r'1/(.+?)(?: for (.+))?', text)
    if not m:
        return None
    rate = interval(m[1] if m[1][0].isdigit() else '1 '+m[1])
    if not rate or not isinstance(rate['amount'], int):
        return None
    result = dict(frequency=rate)
    if m[2]:
        duration = interval(m[2])
        if not duration or not isinstance(duration['amount'], int):
            return None
        checks, remainder = divmod(duration['amount']*UNITS[duration['unit']],
                                   rate['amount']*UNITS[rate['unit']])
        if remainder or not checks:
            return None
        result['checks'] = checks
    return result


def components(text):
    """Parse a complete conjunction. A common leading amount distributes over stats."""
    items = []
    shared = None
    text = text.lower().replace(', and ', ' and ')
    for term in re.split(r', | and | plus ', text):
        m = re.fullmatch(fr'(?:({AMOUNT}) )?({STAT})(?: (damage|drain))?', term)
        if m and (m[1] or shared):
            shared = m[1] or shared
            items.append(dict(kind='abilityDrain' if m[3] == 'drain' else 'abilityDamage',
                              amount=amount(shared), ability=m[2].upper()))
            continue
        shared = None
        m = re.fullmatch(fr'({AMOUNT}) (hp|acid|cold|fire|electricity)(?: damage)?', term)
        if m:
            item = dict(kind='damage', amount=amount(m[1]))
            if m[2] != 'hp':
                item['damageType'] = m[2]
            items.append(item)
            continue
        m = re.fullmatch(r'([a-z]+) (?:for )?(.+)', term)
        if m and interval(m[2]):
            condition = SYNONYMS.get(m[1], m[1])
            if condition in CONDITIONS:
                items.append(dict(kind='condition', name=condition.capitalize(), duration=interval(m[2])))
                continue
        return None
    return items


def compile_row(row):
    errors = []
    spec = {}
    m = re.fullmatch(r'(Fort|Will|Reflex) DC ([1-9]\d*)', row['save'])
    if m:
        spec.update(save={'Fort': 'fortitude', 'Will': 'will', 'Reflex': 'reflex'}[m[1]], baseDC=int(m[2]))
    else:
        errors.append('save/DC')
    if row['method'] not in ('injury', 'ingested', 'contact', 'inhaled'):
        errors.append('delivery')
    if row['onset']:
        onset = interval(row['onset'])
        if onset:
            spec['onset'] = onset
        else:
            errors.append('onset')
    rate = schedule(row['frequency'])
    if rate:
        spec.update(rate)
    else:
        errors.append('schedule')
    cure = re.fullmatch(r'([1-9]\d*) (consecutive )?saves?', row['cure'])
    if cure:
        spec['cure'] = dict(successes=int(cure[1]), consecutive=bool(cure[2]))
    else:
        errors.append('cure')
    spec['effects'] = {}
    for field, phase in [('effect', 'initial' if row['secondary'] else 'failure'), ('secondary', 'secondary')]:
        if row[field]:
            items = components(row[field])
            if items:
                spec['effects'][phase] = items
            else:
                errors.append(phase+' effect')
    if row['special']:
        errors.append('special rule')
    # Partial fields are reference material only, never scheduled.
    return spec, ', '.join(errors)


def lua(obj):
    if isinstance(obj, list):
        return '{'+','.join(map(lua, obj))+'}'
    if isinstance(obj, dict):
        return '{'+','.join(k+'='+lua(v) for k,v in obj.items() if v != '')+'}'
    return json.dumps(obj, ensure_ascii=False)


def generate():
    with DATA.open(encoding='utf-8') as f:
        records = list(csv.DictReader(f, delimiter='\t'))
    keys = set()
    names = collections.Counter((r['kind'],r['name'].lower()) for r in records)
    signatures = set()
    mechanics = {}
    counts = collections.Counter()
    lines = []
    for r in records:
        key = r['key']
        assert key not in keys and re.fullmatch('pf1:'+r['kind']+'-[a-z0-9-]+', key), key
        keys.add(key)
        assert r['kind'] in ('poison','disease') and r['source'] and r['effect'] and r['name'], key
        assert None not in r and None not in r.values(), key
        spec, manual = compile_row(r)
        body = lua(spec)
        index = mechanics.setdefault(body, len(mechanics)+1)
        identity = (r['kind'],r['name'].lower())
        signature = (*identity,r['method'],body,manual)
        if manual:
            signature += tuple(r[k] for k in ('save','onset','frequency','effect','secondary','cure','special'))
        assert signature not in signatures, key
        signatures.add(signature)
        if names[identity]>1:
            r['variant'] = True
        overrides = []
        for alias in r['aliases'].split('|'):
            if '=' in alias:
                name, dc = alias.split('=')
                assert name and dc.isdecimal() and int(dc) > 0, key
                overrides.append(dict(name=name, baseDC=int(dc)))
        if overrides:
            r['creatures'] = overrides
        r.update(manual=manual, body=index)
        lines.append('    '+lua(r)+',')
        counts[r['kind']]+=1
        counts['manual' if manual else 'automated']+=1
        counts['overrides']+=r['aliases'].count('=')
    print(dict(counts), 'additional variants',len(records)-len(names),'in',sum(n>1 for n in names.values()),'families')
    return '\n'.join(['-- Generated by tools/catalog.py from data/afflictions.tsv. See OGL.txt.',
        'function loadData()', '  local bodies={', *('    '+m+',' for m in mechanics),
        '  }', '  return bodies,{', *lines, '  }', 'end',''])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    result = generate()
    if parser.parse_args().check:
        if LUA.read_text(encoding='utf-8') != result:
            raise SystemExit('Run python3 tools/catalog.py to refresh standard.lua')
    else:
        LUA.write_text(result, encoding='utf-8')
