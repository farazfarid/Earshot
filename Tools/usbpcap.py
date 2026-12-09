import struct, sys, collections

def read(path):
    f = open(path, 'rb')
    gh = f.read(24)
    magic, = struct.unpack('<I', gh[:4])
    assert magic == 0xa1b2c3d4, hex(magic)
    linktype, = struct.unpack('<I', gh[20:24])
    assert linktype == 249, linktype
    t0 = None
    while True:
        rh = f.read(16)
        if len(rh) < 16: break
        sec, usec, incl, orig = struct.unpack('<IIII', rh)
        pkt = f.read(incl)
        t = sec + usec / 1e6
        if t0 is None: t0 = t
        hlen, irp, status, func, info, bus, dev, ep, xfer, dlen = struct.unpack('<HQIHBHHBBI', pkt[:27])
        stage = pkt[27] if xfer == 2 and hlen > 27 else None
        data = pkt[hlen:]
        yield dict(t=t - t0, irp=irp, status=status, func=func, out=not (info & 1), dev=dev,
                   ep=ep, xfer=xfer, stage=stage, data=data, hdr=pkt[:hlen])

XFER = {0: 'iso', 1: 'intr', 2: 'ctrl', 3: 'bulk'}

if __name__ == '__main__' and len(sys.argv) == 2:
    pkts = list(read(sys.argv[1]))
    print('packets', len(pkts), 'duration %.1fs' % pkts[-1]['t'])
    c = collections.Counter((p['dev'], hex(p['ep']), XFER.get(p["xfer"], str(p["xfer"])), 'out' if p['out'] else 'in') for p in pkts)
    for k, v in sorted(c.items()): print(k, v)

# Usage: python3 Tools/usbpcap.py <file.pcap>          endpoint summary
#        python3 Tools/usbpcap.py <file.pcap> dump     control and bulk payloads
if __name__ == '__main__' and len(sys.argv) > 2 and sys.argv[2] == 'dump':
    for p in read(sys.argv[1]):
        if p['xfer'] in (2, 3) and p['data']:
            print('%8.3f %-4s ep%-4s %s len%-4d %s' % (p['t'], XFER[p['xfer']], hex(p['ep']),
                  'H->D' if p['out'] else 'D->H', len(p['data']), p['data'].hex(' ')))

def cobs_decode(b):
    """Decode one COBS frame (without the trailing 00)."""
    out, i = bytearray(), 0
    while i < len(b):
        code = b[i]; i += 1
        out += b[i:i + code - 1]; i += code - 1
        if code < 0xff and i < len(b): out.append(0)
    return bytes(out)

# python3 Tools/usbpcap.py <file.pcap> cobs   bulk messages, COBS-decoded
if __name__ == '__main__' and len(sys.argv) > 2 and sys.argv[2] == 'cobs':
    for p in read(sys.argv[1]):
        if p['xfer'] == 3 and p['data']:
            for frame in p['data'].split(b'\x00'):
                if frame:
                    print('%8.3f %s %s' % (p['t'], 'H->D' if p['out'] else 'D->H', cobs_decode(frame).hex(' ')))
