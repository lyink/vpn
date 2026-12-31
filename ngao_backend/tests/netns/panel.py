"""A stand-in panel for tests/netns/run.sh. It answers /health/ and
/agent/sync/ like the real one, with the peers in peers.json, and keeps every
traffic report it gets in reports.json."""
import hashlib
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

FOLDER = Path(sys.argv[2])
TOKEN = (FOLDER / 'token').read_text().strip()


class Panel(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass  # Quiet, and no addresses kept

    def answer(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        self.answer(200 if self.path == '/health/' else 404, {'ok': True})

    def do_POST(self):
        if self.path != '/agent/sync/':
            return self.answer(404, {})
        if self.headers.get('Authorization') != f'Bearer {TOKEN}':
            return self.answer(401, {'detail': 'Unknown server token.'})
        body = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        if body.get('peers'):
            reports = json.loads((FOLDER / 'reports.json').read_text() or '[]')
            reports.append(body['peers'])
            (FOLDER / 'reports.json').write_text(json.dumps(reports))
        peers = json.loads((FOLDER / 'peers.json').read_text())
        digest = hashlib.sha256(repr(peers).encode()).hexdigest()
        self.answer(200, {'address': ['10.99.0.1/24'], 'port': 51999, 'probe_port': 18443, 'digest': digest,
                          'peers': None if digest == body.get('digest') else peers})


ThreadingHTTPServer((sys.argv[1], 8000), Panel).serve_forever()
