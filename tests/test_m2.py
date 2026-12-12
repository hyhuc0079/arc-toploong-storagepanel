"""Exercise the DSM hotfix on synthetic files only."""
import gzip
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import toploong_m2_v2 as m


class PanelTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.js = root / 'storage_panel.js'
        self.gz = root / 'storage_panel.js.gz'
        mock = patch.multiple(m, JS=self.js, BACK=root / 'backups')
        mock.start()
        self.addCleanup(mock.stop)
        self.stock = b' ' * 11000 + b'defaultMDot2:{' + m.ONE
        self.panel = (self.stock + b',containerName:"TOPLOONG-24+1",'
                      b'"RACK_25_Bay_1-M2X1","synology_epyc7002_sa6400",' + m.START + m.ONE)

    def pair(self):
        return self.js.read_bytes(), self.gz.read_bytes()

    def seed(self, a, b):
        self.js.write_bytes(a)
        self.gz.write_bytes(gzip.compress(b, mtime=0))
        return self.pair()

    def test_roundtrip(self):
        p = self.panel
        for a, b in [(p, p), (p, p + b' ' * 155), (self.stock, p), (p, self.stock)]:
            before = self.seed(a, b)
            m.run('check')
            self.assertEqual(before, self.pair())
            m.run('apply')
            after = self.pair()
            for original, live in zip((a, b), (after[0], gzip.decompress(after[1]))):
                self.assertEqual(live, original.replace(m.START + m.ONE, m.START + m.THREE))
            m.run('apply')
            self.assertEqual(after, self.pair())
            m.run('rollback')
            self.assertEqual(before, self.pair())

    def test_refuse_ambiguous_or_mixed(self):
        p = self.panel
        for bad in (p + m.START, p.replace(m.ONE, m.THREE), p.replace(m.ONE, b'?')):
            before = self.seed(p, bad)
            with self.assertRaises(ValueError):
                m.run('apply')
            self.assertEqual(before, self.pair())

    def test_failed_second_write_restores_first(self):
        before = self.seed(self.panel, self.panel)
        write = m.write
        def fail_once(path, data, meta=None):
            if path == self.gz and data != before[1]:
                raise OSError('test write failure')
            write(path, data, meta)
        with patch.object(m, 'write', fail_once), self.assertRaises(OSError):
            m.run('apply')
        self.assertEqual(before, self.pair())

    def test_refuse_changed_backup(self):
        self.seed(self.panel, self.panel)
        m.run('apply')
        live = self.pair()
        next(m.BACK.glob('*/storage_panel.js')).write_bytes(b'changed')
        with self.assertRaises(ValueError):
            m.run('rollback')
        self.assertEqual(live, self.pair())
