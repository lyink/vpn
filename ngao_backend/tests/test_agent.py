"""The server agent's own logic, without WireGuard or root. The real thing is
tested by tests/netns/run.sh on a Linux machine."""
import base64
import contextlib
import importlib.util
import io
import json
import os
import secrets
import tempfile
from pathlib import Path
from unittest import mock

from django.test import SimpleTestCase

AGENT = Path(__file__).resolve().parent.parent / 'vpn' / 'agent' / 'ngao_agent.py'


def load_agent(**env):
    spec = importlib.util.spec_from_file_location('ngao_agent_under_test', AGENT)
    module = importlib.util.module_from_spec(spec)
    with mock.patch.dict(os.environ, env):
        spec.loader.exec_module(module)
    return module


def key():
    return base64.b64encode(secrets.token_bytes(32)).decode()


class Firewall(SimpleTestCase):
    def test_rules_share_internet_keep_people_apart_and_block_mail(self):
        rules = load_agent().firewall(['10.8.0.1/20'])
        self.assertIn('iifname "ngao0" oifname "ngao0" drop', rules)
        for private in ('10.0.0.0/8', '100.64.0.0/10', '169.254.0.0/16', '172.16.0.0/12', '192.168.0.0/16'):
            self.assertIn(private, rules)
        self.assertIn('fc00::/7', rules)
        self.assertIn('tcp dport 25 drop', rules)
        self.assertIn('ip saddr 10.8.0.1/20 oifname != "ngao0" masquerade', rules)
        self.assertIn('maxseg size set rt mtu', rules, 'MSS clamping, so large pages don\'t stall on small links')
        self.assertTrue(rules.startswith('table inet ngao\ndelete table inet ngao'), 'Replaces only its own table')
        self.assertNotIn('flush ruleset', rules)

    def test_ipv6_gets_its_own_nat_line(self):
        rules = load_agent().firewall(['10.8.0.1/20', 'fd00:8::1/64'])
        self.assertIn('ip6 saddr fd00:8::1/64 oifname != "ngao0" masquerade', rules)


class Peers(SimpleTestCase):
    def test_a_peer_that_makes_no_sense_is_refused_before_wireguard_sees_it(self):
        agent = load_agent()
        good = {'public_key': key(), 'preshared_key': key(), 'allowed_ips': ['10.8.0.2/32']}
        for bad in ({**good, 'public_key': 'x'}, {**good, 'preshared_key': 'not base64'},
                    {**good, 'allowed_ips': ['10.8.0.2/32\nPostUp = rm -rf /']}):
            with mock.patch.object(agent, 'private_key', return_value=key()), mock.patch.object(agent, 'run') as run:
                with self.assertRaises(ValueError):
                    agent.apply([bad], 51820)
                run.assert_not_called()

    def test_traffic_report_leaves_out_where_people_connect_from(self):
        agent = load_agent()
        dump = ('PRIV\tPUB\t51820\toff\n'
                f'{key()}\t{key()}\t196.249.1.2:40000\t10.8.0.2/32\t1767100000\t100\t200\t25\n')
        with mock.patch.object(agent, 'run', return_value=dump):
            report = agent.traffic()
        self.assertEqual(set(report[0]), {'public_key', 'handshake', 'rx', 'tx'})
        self.assertNotIn('196.249.1.2', json.dumps(report))


class SavedState(SimpleTestCase):
    def test_the_last_answer_is_kept_and_read_back(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, 'state.json')
            agent = load_agent(NGAO_STATE_FILE=path)
            answer = {'address': ['10.8.0.1/20'], 'port': 51820, 'probe_port': 8443, 'digest': 'abc',
                      'peers': [{'public_key': key(), 'preshared_key': key(), 'allowed_ips': ['10.8.0.2/32']}]}
            agent.save_state(answer)
            self.assertEqual(agent.load_state(), answer)
            if os.name == 'posix':
                self.assertEqual(os.stat(path).st_mode & 0o777, 0o600)

    def test_a_damaged_file_is_ignored(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, 'state.json')
            Path(path).write_text('{not json')
            self.assertIsNone(load_agent(NGAO_STATE_FILE=path).load_state())
            self.assertIsNone(load_agent(NGAO_STATE_FILE=os.path.join(folder, 'missing.json')).load_state())


class Check(SimpleTestCase):
    def test_check_prints_no_keys_or_tokens(self):
        token = 'tok_' + secrets.token_urlsafe(24)
        private = key()
        with tempfile.TemporaryDirectory() as folder:
            key_file = os.path.join(folder, 'private.key')
            Path(key_file).write_text(private)
            agent = load_agent(NGAO_URL='https://panel.invalid', NGAO_TOKEN=token, NGAO_KEY_FILE=key_file,
                               NGAO_STATE_FILE=os.path.join(folder, 'state.json'))

            def fake(command, **kwargs):
                return mock.Mock(returncode=1, stdout='', stderr='')

            real_open = open

            def fake_open(path, *args, **kwargs):
                return io.StringIO('1') if 'ip_forward' in str(path) else real_open(path, *args, **kwargs)

            out = io.StringIO()
            with mock.patch.object(agent.subprocess, 'run', side_effect=fake), \
                    mock.patch.object(agent, 'run', return_value='PUBLICKEY'), \
                    mock.patch.object(agent, 'cpu', return_value=5), \
                    mock.patch('builtins.open', side_effect=fake_open), \
                    mock.patch.object(agent.urllib.request, 'urlopen', side_effect=OSError('unreachable')), \
                    contextlib.redirect_stdout(out):
                code = agent.check()
        text = out.getvalue()
        self.assertEqual(code, 1)
        self.assertNotIn(token, text)
        self.assertNotIn(private, text)
        self.assertIn('FAIL', text)
        self.assertIn('Fix:', text)
