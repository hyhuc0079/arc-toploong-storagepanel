"""Run the embedded RC2 shell and Python fragments without DSM or root."""
import gzip
import subprocess
import tempfile
import unittest
from pathlib import Path

import toploong_m2_v2 as v2

SCRIPT = (Path(__file__).resolve().parents[1] / 'toploong_integration_v32.sh').read_text()
HELPER = SCRIPT.split("<<'PYTHON'\n", 1)[1].split('\nPYTHON\n', 1)[0]
START = SCRIPT.split("panel-custom-start.fragment\" <<'FRAGMENT'\n", 1)[1].split('\nFRAGMENT', 1)[0]


class IntegratedPanel(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.api = dict(__name__='fixture', Path=Path, MODEL='synology_epyc7002_sa6400',
                        digest=v2.hashlib.sha256, gzip=gzip, os=v2.os, atomic_write=v2.write)
        exec(HELPER, self.api)
        self.api.update(BACKUP=self.root / 'backup',
                        digest=lambda data: v2.hashlib.sha256(data).hexdigest())
        self.panel = (b'containerName:"TOPLOONG-24+1","RACK_25_Bay_1-M2X1",'
                      b'"synology_epyc7002_sa6400",defaultMDot2:{' + v2.ONE + b',' +
                      v2.START + v2.ONE)

    def test_layout(self):
        for i in range(3):
            (self.root / ('nvme%d' % i)).mkdir()
        setup = """
        _ssd_bay_to_count() { echo $((${1%X*} * ${1#*X})); }
        _UNIQUE=synology_epyc7002_sa6400
        HDD_BAY=RACK_60_Bay
        SAVED_HDD_BAY=TOPLOONG_24_Bay
        SSD_BAY=${2:-1X1}
        if [ -n "$1" ]; then HDD_BAY=$1; fi
        """
        cmd = setup + START.replace('/sys/class/nvme', str(self.root)) + '\necho "$_TL_SIZE"'
        for args, size in [([], '1X3'), (['TOPLOONG_24_Bay', '2X2'], '2X2')]:
            out = subprocess.check_output(['bash', '-c', cmd, 'panel'] + args, text=True)
            self.assertEqual(out.splitlines()[-1], size)

    def test_preserves_variants_and_repeated_boot(self):
        js = self.root / 'storage_panel.js'
        gz = self.root / 'storage_panel.js.gz'
        js.write_bytes(self.panel)
        gz.write_bytes(gzip.compress(self.panel + b' ' * 155))
        for _ in range(2):
            self.api['install_generated'](None, js, '1X3')
        self.assertEqual(js.read_bytes(), v2.transform(self.panel, v2.ONE, v2.THREE))
        self.assertEqual(gzip.decompress(gz.read_bytes()), js.read_bytes() + b' ' * 155)
        self.assertEqual(len(list(self.api['BACKUP'].iterdir())), 1)

    def test_invalid_size_or_duplicate(self):
        for size in ('0X1', '1X0', '3X6', '1X3x'):
            with self.assertRaises(ValueError):
                self.api['resize'](self.panel, size)
        with self.assertRaises(ValueError):
            self.api['resize'](self.panel + v2.START, '1X3')
