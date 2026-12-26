"""Summarize run.py NDJSON from stdin. One row per revision and workload."""
import csv
import json
from statistics import median
import sys

groups = {}
samples = set()
for raw in sys.stdin:
    r = json.loads(raw)
    if 'revision' in r:
        rev = r['revision'][:7]
        samples.add(r['sample'])
        continue
    label, n = r['label'], r['n']
    if label.startswith('scan'):
        assert not r['ops']
        label += '-warm' if n else '-first'
    if label.startswith('switch'):
        label += '-first10' if n <= 10 else '-next100'
    if label == 'rest':
        label = f"after-{((n - 1) // 10 + 1) * 10:03d}-" + ('base' if n % 2 else 'fio')
    groups.setdefault((rev, label), []).append(r)
assert len(samples) == 1
ops = ['read', 'decode', 'inflate', 'wrap', 'hit', 'miss', 'evict', 'prefetch']
writer = csv.writer(sys.stdout, lineterminator='\n')
writer.writerow(['sha', 'phase', 'n', 'firstMs', 'medianMs', 'maxMs', 'totalMs',
                 'cpuMedianMs', 'cpuMaxMs', 'cpuTotalMs', 'minRSS', 'medianRSS', 'maxRSS',
                 'peakRSS', 'cacheMax', 'cacheEstMax', 'snapMax', *ops])
for (rev, label), rows in groups.items():
    times = [r['ms'] for r in rows]
    cpu = [r['cpuMs'] for r in rows]
    rss = [r['rss'] / 2**20 for r in rows]
    def metric(k):
        return max(r.get('metrics', {}).get(k, 0) for r in rows)
    values = [times[0], median(times), max(times), sum(times), median(cpu), max(cpu), sum(cpu),
              min(rss), median(rss), max(rss), max(r['peak'] for r in rows) / 2**20]
    cache = [metric('cache'), round(metric('cacheEstimate') / 2**20, 2),
             round(metric('compressed') / 2**20, 2)] if 'metrics' in rows[0] else ['']*3
    writer.writerow([rev, label, len(rows), *[round(x, 3) for x in values], *cache,
                     *[sum(r['ops'].get(k, 0) for r in rows) for k in ops]])
