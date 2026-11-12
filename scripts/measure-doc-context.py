#!/usr/bin/env python3
"""Measure repository text locally; no model calls, log reads, or network requests.

Requires an already installed tiktoken. Counts are a shared proxy, not vendor billing.
Run from any directory: python3 scripts/measure-doc-context.py
"""
import argparse
import collections
import hashlib
import re
import statistics
import json
from pathlib import Path

import tiktoken

ROOT = Path(__file__).resolve().parents[1]
REPORT = 'docs/qa/2026-11-12-doc-context-research.md'
ENCODING = tiktoken.get_encoding('o200k_base')
COMMON = ['AGENTS.md', 'CLAUDE.md', 'docs/README.md', 'docs/operations/sdd-pilot.md']
# Experimental reading packets only; these do not replace approved specifications.
CASES = [
    {
        'name': 'web-localization',
        'sources': ['docs/archive/specs/2026-11-10-web-localization.md',
                    'docs/archive/plans/2026-11-10-web-localization.md'],
        'capsule': 'Verified intent, not a fresh code verification: / is Korean; /en/ is English. '
                   'URL preserves locale; no browser-language detection. Localized language disclosure '
                   'sits left of Download. Keyboard, Escape/focus restoration, outside-click/focus '
                   'departure, metadata, preview, FAQ and mobile overflow matter. Static export remains. '
                   'Downloads remain preparation. Native localization and publishing are out of scope.',
        'probes': ['default and English routes', 'keyboard dismissal and focus',
                   'static export and unpublished downloads'],
    },
    {
        'name': 'confirmed-agent-activity',
        'sources': ['docs/archive/specs/2026-11-11-confirmed-agent-activity.md',
                    'docs/plans/2026-11-11-confirmed-agent-activity.md'],
        'capsule': 'Verified intent, not a fresh code verification: local Claude Code/Codex task '
                   'start/end records drive pet activity. App focus and input do not prove work. '
                   'Observe recent log tails independently of full usage scan; concurrent active tasks '
                   'keep activity. Stop after 60 seconds without a turn record. Include final usage '
                   'within 5 seconds of normal completion. Ordinary Claude/ChatGPT without verified '
                   'work earns no new local XP. Do not store/upload prompt or response bodies. '
                   'Historical plan mentions older reward behavior; resolve against current spec/code.',
        'probes': ['60 second expiry', '5 second final usage',
                   'no focus rewards or body collection', 'historical-plan conflict'],
    },
    {
        'name': 'client-server-responsibilities',
        'sources': ['docs/specs/2026-11-09-client-server-responsibilities.md',
                    'docs/specs/2026-11-09-online-services-design.md',
                    'docs/adr/0002-local-game-and-online-services.md'],
        'capsule': 'Approved responsibility policy; detailed online design remains Draft. '
                   'Single-player rules run locally. Server owns accounts, cloud-save coordination, '
                   'PvP outcomes and trade ownership. Local Pokemon may enter casual online play; '
                   'local progression authenticity is not guaranteed. Login is not upload consent. '
                   'Save choice A versus merge B is unresolved. Source documents report the app '
                   'local-only and old server contracts incompatible; inspect current code before '
                   'claiming implementation. Never upload raw CLI logs or conversation bodies.',
        'probes': ['approved versus implemented', 'A/B unresolved',
                   'login is not consent', 'casual trust boundary'],
    },
]


def tokens(text):
    return len(ENCODING.encode(text, disallowed_special=()))


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


def packet(paths):
    return '\n\n'.join('FILE: ' + p + '\n' + read(p) for p in paths)


def audit():
    """Inventory signals for human triage, never an automatic deletion decision."""
    specs = sorted((ROOT / 'docs/specs').glob('20??-??-??-*.md'))
    documents = [p for p in sorted((ROOT / 'docs').rglob('*.md'))
                 if p.name != '2026-11-12-spec-usefulness-and-cleanup.md'] + [ROOT / p for p in ['README.md', 'AGENTS.md', 'CLAUDE.md']]
    incoming = collections.defaultdict(set)
    broken = []
    for source in documents:
        body = source.read_text(encoding='utf-8')
        references = re.findall(r'\]\(([^)]+)\)', body)
        for target in references:
            if '://' in target or target.startswith('#') or '<' in target:
                continue
            target = target.split('#', 1)[0]
            if not target.endswith('.md'):
                continue
            resolved = (source.parent / target).resolve()
            if resolved in specs:
                incoming[resolved].add(source.relative_to(ROOT).as_posix())
            if source in specs and not resolved.exists():
                broken.append({'source': source.relative_to(ROOT).as_posix(), 'target': target})
    rows = []
    for p in specs:
        body = p.read_text(encoding='utf-8')
        match = re.search(r'^\s*>?\s*(?:\*\*)?Status(?:\*\*)?\s*:\s*(.*)', body, re.M | re.I)
        raw = match.group(1) if match else None
        status = next((name for name in ['Verified', 'Superseded', 'Implementing', 'Approved', 'Draft']
                       if raw and raw.lower().startswith(name.lower())), 'Other' if raw else 'Unspecified')
        refs = sorted(incoming[p])
        rows.append({'path': p.relative_to(ROOT).as_posix(), 'tokens': tokens(body),
                     'status_group': status, 'status_text': raw, 'incoming_markdown_sources': refs,
                     'has_verification_date_field': bool(re.search(r'Last verified against code:\s*\d{4}-\d{2}-\d{2}', body)),
                     'has_historical_or_supersession_text': bool(re.search(r'부분 대체|Partially superseded|Status: Superseded|이전 정책|historical|구현 이력', body, re.I)),
                     'sha256': hashlib.sha256(p.read_bytes()).hexdigest()})
    counts = collections.Counter(r['status_group'] for r in rows)
    plans = []
    for p in sorted((ROOT / 'docs/plans').glob('20??-??-??-*.md')):
        marks = re.findall(r'^\s*-?\s*(?:\d+\.\s*)?\[([ xX])\]', p.read_text(), re.M)
        plans.append({'path': p.relative_to(ROOT).as_posix(), 'tokens': tokens(p.read_text()),
                      'checked': sum(m.lower() == 'x' for m in marks), 'checkboxes': len(marks)})
    return {'scope': 'docs Markdown plus root README/AGENTS/CLAUDE, excluding the report of this audit; Markdown links only; plain paths/backticks and source-code references excluded',
            'tokenizer_proxy': 'o200k_base',
            'archived_specs': len(list((ROOT / 'docs/archive/specs').glob('20??-??-??-*.md'))),
            'archived_plans': len(list((ROOT / 'docs/archive/plans').glob('20??-??-??-*.md'))),
            'spec_count': len(rows), 'spec_tokens': sum(r['tokens'] for r in rows),
            'median_spec_tokens': statistics.median(r['tokens'] for r in rows), 'status_counts': dict(counts),
            'status_tokens': {name: sum(r['tokens'] for r in rows if r['status_group'] == name) for name in counts},
            'specs_at_most_600_tokens': sum(r['tokens'] <= 600 for r in rows),
            'no_incoming_markdown_count': sum(not r['incoming_markdown_sources'] for r in rows),
            'historical_text_count': sum(r['has_historical_or_supersession_text'] for r in rows),
            'broken_local_links_in_specs': broken, 'specs': rows, 'plans': plans}


def main():
    assert tokens('') == 0 and tokens('hello') > 0
    assert len({case['name'] for case in CASES}) == len(CASES)
    groups = {
        'instructions': [ROOT / p for p in ['AGENTS.md', 'CLAUDE.md']],
        'specs': sorted((ROOT / 'docs/specs').glob('20??-??-??-*.md')),
        'plans': sorted((ROOT / 'docs/plans').glob('20??-??-??-*.md')),
        'all_docs_excluding_this_report': [p for p in sorted((ROOT / 'docs').rglob('*.md'))
                                          if p.relative_to(ROOT).as_posix() != REPORT],
    }
    inventory = {name: {'files': len(paths),
                        'tokens': sum(tokens(p.read_text(encoding='utf-8')) for p in paths)}
                 for name, paths in groups.items()}
    results = []
    for case in CASES:
        paths = COMMON + case['sources']
        baseline = tokens(packet(paths))
        wiki = tokens(packet(COMMON) + '\n\nEXPERIMENTAL WIKI\n' + case['capsule']
                      + '\nSources:\n' + '\n'.join(case['sources']))
        # Behavior changes still inspect source contracts; this bounds the claimed savings.
        safe_change = tokens(packet(paths) + '\n\nEXPERIMENTAL WIKI\n' + case['capsule'])
        assert baseline > 0 and wiki > 0 and safe_change >= baseline
        results.append({**case, 'baseline_packet_tokens': baseline,
                        'wiki_lookup_packet_tokens': wiki,
                        'lookup_reduction_percent': round(100 * (1 - wiki / baseline), 1),
                        'wiki_plus_full_sources_tokens': safe_change,
                        'source_sha256': {p: hashlib.sha256((ROOT / p).read_bytes()).hexdigest()
                                          for p in paths}})
    print(json.dumps({'tokenizer_proxy': 'o200k_base', 'inventory': inventory,
                      'common_packet_paths': COMMON, 'common_packet_tokens': tokens(packet(COMMON)),
                      'cases': results}, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--audit', action='store_true', help='Inventory status, links and plan checkboxes; no models')
    if parser.parse_args().audit:
        print(json.dumps(audit(), ensure_ascii=False, indent=2))
    else:
        main()
