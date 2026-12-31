"""Garmin serial speed negotiation with ACK drain before changing USB UART speed.

Sequence follows GPSBabel's GPS_Serial_Set_Baud_Rate (GPL-2.0-or-later).
"""
import time
import signal
from pygarmin import protocol, link

class EMapSerialLink(link.SerialLink):
    packet_pause=.025
    flush_packets=True
    last_ack = None
    last_received_id = None
    def read(self):
        # Read USB-serial data in available blocks instead of one syscall per
        # byte. Keep surplus bytes for the next Garmin frame.
        if not hasattr(self,'_wire_buffer'):self._wire_buffer=bytearray()
        frame=bytearray()
        escaped=False
        while True:
            if not self._wire_buffer:
                block=self.ser.read(max(1,self.ser.in_waiting))
                if not block:
                    from pygarmin.error import LinkError
                    raise LinkError('Reading packet timed out')
                self._wire_buffer.extend(block)
            block=bytes(self._wire_buffer)
            self._wire_buffer.clear()
            for idx,value in enumerate(block):
                frame.append(value)
                if len(frame)==1:
                    if value!=self.dle:
                        from pygarmin.error import LinkError
                        raise LinkError('Frame does not start with DLE')
                    continue
                if len(frame)==2:
                    self.last_received_id=value
                    continue
                if escaped:
                    if value==self.etx:
                        self._wire_buffer.extend(block[idx+1:])
                        return bytes(frame)
                    if value!=self.dle:
                        from pygarmin.error import LinkError
                        raise LinkError('Invalid DLE escape in frame')
                    escaped=False
                elif value==self.dle:
                    escaped=True

    def send_nak(self):
        # Older receivers require the rejected packet ID in the NAK payload.
        pid=self.last_received_id or self.last_ack or 0
        self.send_packet(self.pid_nak_byte,pid.to_bytes(2,'little'),acknowledge=False)
    def write(self, buffer):
        super().write(buffer)
        if self.flush_packets:self.ser.flush()
        if self.packet_pause:time.sleep(self.packet_pause)

    def send_ack(self, pid):
        self.last_ack=pid
        super().send_ack(pid)

    def read_ack(self,pid):
        from pygarmin.error import LinkError
        for attempt in range(12):
            packet=self.read_packet(acknowledge=False)
            referenced=int.from_bytes(packet['data'],'little')
            if packet['id']==self.pid_ack_byte:
                if referenced==pid:return
                print(f'Extra ACK voor {referenced}; wacht op {pid}',flush=True)
                continue
            if packet['id']==self.pid_nak_byte:
                raise LinkError(f'NAK ontvangen voor pakket {pid}: {packet["data"].hex()}')
            print(f'Extra apparaatpakket {packet["id"]}: {packet["data"].hex()}; wacht op ACK {pid}',flush=True)
            self.send_ack(packet['id'])
        raise LinkError(f'Geen ACK voor pakket {pid}')

    def read_packet(self, acknowledge=True):
        if not acknowledge:
            return super().read_packet(acknowledge=False)
        for attempt in range(10):
            previous_ack=self.last_ack
            packet=super().read_packet(acknowledge=False)
            if packet['id']==self.pid_nak_byte:
                if previous_ack is None:
                    raise RuntimeError('NAK without previous packet acknowledgement')
                self.send_ack(previous_ack)
                continue
            self.send_ack(packet['id'])
            return packet
        raise RuntimeError('Repeated NAK while receiving map data')

class EMapTransmission(protocol.T001):
    def set_baudrate(self, baudrate):
        # Do not let cancellation split the device/host UART transition. The
        # handler runs immediately after the handshake, at a consistent rate,
        # so Card.close can negotiate the normal 9600 baud again.
        previous=signal.pthread_sigmask(signal.SIG_BLOCK,{signal.SIGTERM,signal.SIGINT})
        try:
            return self._set_baudrate(baudrate)
        finally:
            signal.pthread_sigmask(signal.SIG_SETMASK,previous)

    def _set_baudrate(self, baudrate):
        g=self.gps
        g.link.send_packet(g.link.pid_enable_async_events,b'\0\0')
        g.link.send_packet(g.link.pid_baud_rqst_data,baudrate.to_bytes(4,'little'))
        packet=g.link.expect_packet(g.link.pid_baud_acpt_data)
        accepted=int.from_bytes(packet['data'],'little')
        desired=self.desired_baudrate(accepted)
        if desired is None:
            raise RuntimeError(f'Unsupported accepted baudrate: {accepted}')
        # A USB-serial write can still be queued when expect_packet returns.
        try:
            g.phys.ser.flush()
            time.sleep(.15)
        finally:
            g.phys.set_baudrate(desired)
        g.link.send_packet(g.link.pid_command_data,g.command.cmnd_ack_ping)
        g.link.send_packet(g.link.pid_command_data,g.command.cmnd_ack_ping)
        print(f'Seriële verbinding bevestigd op {desired} baud',flush=True)
