"""Stop-and-wait Garmin link, following GarminDev CSerial's packet discipline.

Uses Pygarmin for framing/checksum and the public higher-level Garmin protocols.
Only data packets are acknowledged; unexpected data is queued, never discarded.
"""
from collections import Counter, deque
import time
from pygarmin.error import LinkError
from emap_serial import EMapSerialLink

class ReliableLink(EMapSerialLink):
    def __init__(self, port):
        super().__init__(port)
        self.packet_pause=0
        self.flush_packets=True
        self.pending=deque()
        self.metrics=Counter()
        self.last_ack=None

    def write(self, data):
        self.metrics['wire_bytes_out']+=len(data)
        self.metrics['frames_out']+=1
        super().write(data)

    def receive(self):
        for attempt in range(4):
            try:
                raw=self.read()
                self.metrics['wire_bytes_in']+=len(raw)
                packet=self.unpack(raw)
                self.metrics['frames_in']+=1
                self.metrics['last_rx_pid']=packet['id']
                return packet
            except LinkError:
                self.metrics['read_errors']+=1
                self.packet_pause=min(.008,self.packet_pause+.002)
                if attempt==3:raise
                # Never acknowledge a malformed packet. Request retransmission
                # using the rejected packet's ID, as GarminDev does.
                self.send_nak()
        raise LinkError('Receive retries exhausted')

    def send_packet(self,pid,data,acknowledge=True):
        if acknowledge:self.metrics['last_command_pid']=pid
        frame=self.pack(pid,data)
        if not acknowledge:
            self.write(frame)
            return
        for attempt in range(4):
            if attempt:self.metrics['retransmissions']+=1
            self.write(frame)
            try:
                for _ in range(24):
                    packet=self.receive()
                    if packet['id']==6:
                        if int.from_bytes(packet['data'],'little')==pid:return
                        self.metrics['stale_acks']+=1
                        continue
                    if packet['id']==21:
                        self.metrics['naks_in']+=1
                        self.packet_pause=min(.008,self.packet_pause+.002)
                        if packet['data'] and int.from_bytes(packet['data'],'little') not in (0,pid):
                            self.metrics['stale_naks']+=1
                            continue
                        break
                    # Preserve early replies (e.g. write-ready or map data)
                    # while waiting for the ACK. Do not lose or re-ACK them.
                    self.send_ack(packet['id'])
                    if len(self.pending)>=24:raise LinkError('Pending packet overflow')
                    self.pending.append(packet)
                else:
                    raise LinkError(f'Too many unexpected replies for {pid}')
            except LinkError:
                if attempt==3:raise
            time.sleep(.005)
        raise LinkError(f'No ACK for packet {pid}')

    def read_packet(self,acknowledge=True):
        if self.pending:
            return self.pending.popleft()
        packet=self.receive()
        if acknowledge and packet['id'] not in (6,21):self.send_ack(packet['id'])
        return packet

    def synchronize(self):
        self.send_packet(10,0,acknowledge=False)
        self.ser.flush()
        time.sleep(.1)
        self.ser.reset_input_buffer()
        self.pending.clear()
        self._wire_buffer=bytearray()
