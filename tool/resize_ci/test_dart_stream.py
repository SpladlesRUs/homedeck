"""Strict independent Dart stream verifier. Never substitutes for native ledger."""
import json, pathlib, subprocess, tempfile, unittest, uuid, sys

def verify(lines, nonce):
    seq, digest, terminal = 0, 2166136261, False
    for line in lines:
        row = json.loads(line)
        if terminal or row.get('nonce') != nonce:
            raise ValueError('late delivery or wrong session')
        if row.get('terminal') is True:
            if set(row) != {'nonce','terminal','count','hash','lost','pending'} or row['count'] != seq or row['hash'] != digest or row['lost'] != 0 or row['pending'] != 0:
                raise ValueError('incomplete terminal')
            terminal = True
        else:
            if set(row) != {'nonce','seq','payload'} or row['seq'] != seq + 1 or not isinstance(row['payload'], str):
                raise ValueError('sequence')
            seq += 1
            for b in f"{seq}|{row['payload']}\n".encode():
                digest = ((digest ^ b) * 16777619) & 0xffffffff
    if not terminal or seq == 0:
        raise ValueError('missing terminal or empty producer')
    return seq

class StreamTests(unittest.TestCase):
    def test_transport(self):
        nonce = uuid.uuid4().hex
        with tempfile.TemporaryDirectory() as folder:
            path = pathlib.Path(folder)/'dart.jsonl'
            subprocess.run([sys.argv[1], str(pathlib.Path(__file__).with_name('dart_stream.dart')), str(path), nonce], check=True, timeout=20)
            lines = path.read_text().splitlines()
            self.assertEqual(verify(lines, nonce), 3)
            variants = [lines[:-1], lines[1:], lines[:1]+lines[2:], lines+[lines[0]], lines+[lines[-1]], lines[:1]+lines[:1]+lines[1:], lines[:2]+[lines[2].replace('build_us=10','build_us=11')]+lines[3:], [*lines[:-1], lines[-1].replace('"lost":0','"lost":1')], [*lines[:-1], lines[-1].replace('"pending":0','"pending":1')]]
            for i, variant in enumerate(variants):
                with self.subTest(rejection=i), self.assertRaises(ValueError): verify(variant, nonce)
            with self.assertRaises(ValueError): verify(lines, 'foreign')
            with self.assertRaises(ValueError): verify(lines[:-1]+['{'], nonce)
            print('PASS real Dart file transport; loss, late, missing terminal, corruption, duplicate, pending, wrong nonce rejected')

if __name__ == '__main__':
    unittest.main(argv=[sys.argv[0]])
