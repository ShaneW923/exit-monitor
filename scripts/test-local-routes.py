#!/usr/bin/env python3
"""Offline integration fixtures: real curl requests, loopback-only fake proxies."""
import json
import os
from pathlib import Path
import socketserver
import struct
import subprocess
import threading

root = Path(__file__).resolve().parent.parent
requests = []
lock = threading.Lock()

def receive(stream, length):
    result = b''
    while len(result) < length:
        chunk = stream.read(length - len(result))
        if not chunk:
            raise ConnectionError('Unexpected EOF')
        result += chunk
    return result

class HTTPHandler(socketserver.StreamRequestHandler):
    def handle(self):
        line = self.rfile.readline().decode('ascii').strip()
        while self.rfile.readline().strip():
            pass
        with lock:
            requests.append((self.server.kind, line))
        if '/cdn-cgi/trace' in line:
            body = b'ip=203.0.113.42\n'
        else:
            body = json.dumps({'ip': '203.0.113.42'}).encode()
        self.wfile.write(b'HTTP/1.1 200 OK\r\nContent-Length: ' + str(len(body)).encode()
                         + b'\r\nConnection: close\r\n\r\n' + body)

class SocksHandler(HTTPHandler):
    def handle(self):
        version, count = receive(self.rfile, 2)
        assert version == 5
        receive(self.rfile, count)
        self.wfile.write(b'\x05\x00')
        self.wfile.flush()
        version, command, reserved, address_type = receive(self.rfile, 4)
        assert version == 5 and command == 1 and address_type == 3
        length = receive(self.rfile, 1)[0]
        host = receive(self.rfile, length).decode('ascii')
        assert host == 'probe.invalid'
        assert struct.unpack('!H', receive(self.rfile, 2))[0] == 80
        self.wfile.write(b'\x05\x00\x00\x01\x7f\x00\x00\x01\x00\x50')
        self.wfile.flush()
        super().handle()

class FixtureServer(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True

servers = []
try:
    environment = os.environ.copy()
    environment.update(http_proxy='http://127.0.0.1:1', https_proxy='http://127.0.0.1:1',
                       ALL_PROXY='socks5://127.0.0.1:1', no_proxy='*', NO_PROXY='*')
    for kind, handler in [('http', HTTPHandler), ('socks', SocksHandler), ('direct', HTTPHandler)]:
        server = FixtureServer(('127.0.0.1', 0), handler)
        server.kind = kind
        threading.Thread(target=server.serve_forever, daemon=True).start()
        servers.append(server)
        environment['EXIT_TEST_' + kind.upper() + '_PORT'] = str(server.server_address[1])
    subprocess.run([str(root / 'build/tests/ExitMonitorTests'), '--route-test'], env=environment, check=True, timeout=30)
    assert [kind for kind, _ in requests] == ['http', 'http', 'socks', 'direct'], requests
    assert requests[0][1].startswith('GET http://probe.invalid/')
    assert requests[2][1] == 'GET /ip HTTP/1.1'
finally:
    for server in servers:
        server.shutdown()
        server.server_close()
