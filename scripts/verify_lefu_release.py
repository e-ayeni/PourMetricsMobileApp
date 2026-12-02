#!/usr/bin/env python3
"""Check the packaged LeFu parser retains the generic type it reads at runtime."""
import argparse
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--apkanalyzer', required=True)
parser.add_argument('--apk', required=True)
args = parser.parse_args()
name = 'com.peng.ppscale.PPBluetoothKit$analysisConfigByJson$type$1'
result = subprocess.run([args.apkanalyzer, 'dex', 'code', '--class', name, args.apk], text=True, capture_output=True, check=True)
if 'Ldalvik/annotation/Signature;' not in result.stdout or 'Ljava/util/List<' not in result.stdout:
    raise SystemExit('FAIL: LeFu configuration TypeToken lost its generic list signature. Do not distribute this APK.')
print('PASS: packaged LeFu configuration parser retains its runtime generic list signature.')
