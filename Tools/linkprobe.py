#!/usr/bin/env python3
"""Phase 3 probe: talk to the adapter's control channel on macOS (cu.usbmodem*).

Sends ONLY byte sequences captured verbatim from the official Windows driver (PROTOCOL.md):
  hello, the acks the driver sends, and read requests. No writes to any setting.

  python3 Tools/linkprobe.py [/dev/cu.usbmodemXXXX] [seconds]
"""
import glob, os, select, sys, termios, time
sys.path.insert(0, os.path.dirname(__file__))
from usbpcap import cobs_decode

HELLO = bytes.fromhex('01 02 01 00')                       # decoded: 00 01
ACK_PROP = bytes.fromhex('03 30 01 00')                    # decoded: 30 01
ACK_STATUS = {0x00: bytes.fromhex('02 10 01 01 00'),       # decoded: 10 00 00
              0x01: bytes.fromhex('03 10 01 01 00'),       # 10 01 00
              0x03: bytes.fromhex('03 10 03 01 00'),       # 10 03 00
              0x06: bytes.fromhex('03 10 06 01 00'),       # 10 06 00
              0x08: bytes.fromhex('03 10 08 01 00')}       # 10 08 00
READS = {  # decoded: 20 61 00 00 52 00 fe 03 <prop> fe 00
    'battery': bytes.fromhex('03 20 61 01 02 52 05 fe 03 10 fe 01 00'),
    'name':    bytes.fromhex('03 20 61 01 02 52 05 fe 03 03 fe 01 00'),
    'eq':      bytes.fromhex('03 20 61 01 02 52 06 fe 04 18 fe 01 01 00'),
}

port = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] else (glob.glob('/dev/cu.usbmodem*') or [None])[0]
secs = float(sys.argv[2]) if len(sys.argv) > 2 else 20
if not port: sys.exit('no /dev/cu.usbmodem* found')
fd = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
a = termios.tcgetattr(fd); a[0] = 0; a[1] = 0; a[3] = 0; a[2] |= termios.CLOCAL | termios.CREAD
termios.tcsetattr(fd, termios.TCSANOW, a)
t0 = time.time()

def send(b, what):
    os.write(fd, b); print('%6.2f  -> %-10s %s' % (time.time() - t0, what, b.hex(' ')))

if os.environ.get('STARTUP'):  # raw frames captured from the Windows driver, sent verbatim
    for f in open(os.environ['STARTUP'], 'rb').read().split(b'\x00'):
        if f: send(f + b'\x00', 'startup'); time.sleep(0.06)
else:
    send(HELLO, 'hello')
def frames(path):
    return [f + b'\x00' for f in open(path, 'rb').read().split(b'\x00') if f] if path else []
CONNECT_A = frames(os.environ.get('CONNECT_A'))   # sent once on the first headset announcement (10 01)
CONNECT_B = frames(os.environ.get('CONNECT_B'))   # sent once when the headset is connected (18 82 03)
done_a = done_b = False
buf, sent_reads, end = b'', False, t0 + secs
while time.time() < end:
    if select.select([fd], [], [], 0.3)[0]:
        buf += os.read(fd, 4096)
    while b'\x00' in buf:
        frame, buf = buf.split(b'\x00', 1)
        if not frame: continue
        d = cobs_decode(frame)
        print('%6.2f <-  %s' % (time.time() - t0, d.hex(' ')[:150]))
        if d[:1] == b'\x10' and len(d) > 1 and d[1] in ACK_STATUS: send(ACK_STATUS[d[1]], 'ack')
        elif d[:2] == b'\x20\x20': send(ACK_PROP, 'ack')
        if d[:2] == b'\x10\x01' and CONNECT_A and not done_a:
            done_a = True
            for f in CONNECT_A: send(f, 'connectA'); time.sleep(0.05)
        if d[:3] == b'\x18\x82\x03' and CONNECT_B and not done_b:
            done_b = True; send(ACK_STATUS[0x03], 'ack')
            for f in CONNECT_B: send(f, 'connectB'); time.sleep(0.05)
        if d[:1] == b'\x20' and d[4:5] == b'\x10' and d[5:6] == b'\xfe':
            print('        battery: %d %%' % d[7])
    if not sent_reads and time.time() - t0 > float(os.environ.get('READ_AT', 2)):
        sent_reads = True
        for k, v in READS.items(): send(v, 'read ' + k); time.sleep(0.05)
os.close(fd)
