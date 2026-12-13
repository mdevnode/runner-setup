#!/usr/bin/env python3
# Размер распакованного содержимого архива без скачивания самого архива (читаются только конец файла и каталог записей, HTTP Range).
#   python3 tools/archive-size.py zip|xz URL   -> печатает байты и код 0; нет данных — код 1.
# zip: сумма «uncompressed size» из центрального каталога; xz: сумма из индекса потока (для .tar.xz — размер tar).
import struct, sys, urllib.request

def rng(url, a, b=None):
    h = {'Range': 'bytes=%d-%s' % (a, '' if b is None else b)}
    return urllib.request.urlopen(urllib.request.Request(url, headers=h), timeout=40).read()

def length(url):
    return int(urllib.request.urlopen(urllib.request.Request(url, method='HEAD'), timeout=40).headers['Content-Length'])

def zip_size(url):
    n = length(url); t = rng(url, max(0, n - 70000), n - 1)
    i = t.rfind(b'PK\x05\x06')
    if i < 0: return None
    ent, cs, co = struct.unpack('<HII', t[i + 10:i + 20])
    if ent == 0xFFFF or cs == 0xFFFFFFFF or co == 0xFFFFFFFF: return None   # zip64 — не разбираем
    cd = rng(url, co, co + cs - 1); p = 0; tot = 0
    for _ in range(ent):
        if cd[p:p + 4] != b'PK\x01\x02': return None
        tot += struct.unpack('<I', cd[p + 24:p + 28])[0]
        nl, el, cl = struct.unpack('<HHH', cd[p + 28:p + 34]); p += 46 + nl + el + cl
    return tot

def vli(b, p):
    v = 0; s = 0
    while True:
        c = b[p]; p += 1; v |= (c & 0x7F) << s; s += 7
        if not c & 0x80: return v, p

def xz_size(url):
    n = length(url); f = rng(url, n - 12, n - 1)
    if f[10:12] != b'YZ': return None
    back = (struct.unpack('<I', f[4:8])[0] + 1) * 4
    ix = rng(url, n - 12 - back, n - 13)
    if ix[0] != 0: return None
    cnt, p = vli(ix, 1); tot = 0
    for _ in range(cnt):
        _, p = vli(ix, p); u, p = vli(ix, p); tot += u
    return tot

if __name__ == '__main__':
    try:
        r = {'zip': zip_size, 'xz': xz_size}[sys.argv[1]](sys.argv[2])
    except Exception:
        r = None
    if not r: sys.exit(1)
    print(r)
