#!/usr/bin/env python3
"""Fetches the log of the lab app from a connected phone, also of a release build:

  python3 tool/pull_log.py [android|ios] [device] [--since HH:MM]

Writes one file with the lines of the app and the background handler in the
order in which they happened to drives/, and prints the route events.
"""
import argparse
import datetime
import glob
import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADB = os.path.expanduser('~/Library/Android/sdk/platform-tools/adb')
ANDROID_ID = 'com.f2fk.geo_corridor_lab'
IOS_ID = 'com.f2fk.geoCorridorLab'


def run(*args):
    done = subprocess.run(args, capture_output=True, text=True)
    if done.returncode:
        sys.exit((done.stderr or done.stdout).strip())
    return done.stdout


def android(device, folder):
    target = ['-s', device] if device else ['-d']
    run(ADB, *target, 'pull', f'/sdcard/Android/data/{ANDROID_ID}/files/logs', folder)


def ios(device, folder):
    if not device:
        sys.exit('Which iPhone? See: xcrun devicectl list devices')
    run('xcrun', 'devicectl', 'device', 'copy', 'from', '--device', device,
        '--domain-type', 'appDataContainer', '--domain-identifier', IOS_ID,
        '--source', 'Documents/logs', '--destination', os.path.join(folder, 'logs'))


def merge(files):
    lines = []
    for path in files:
        time = 0.0
        with open(path, encoding='utf-8', errors='replace') as file:
            for line in file.read().split('\n'):
                if not line:
                    continue
                try:
                    time = datetime.datetime.fromisoformat(line.split(' ', 1)[0]).timestamp()
                except ValueError:
                    pass  # Belongs to the line before.
                lines.append((time, line))
    return sorted(lines, key=lambda item: item[0])


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('platform', nargs='?', choices=['android', 'ios'], default='android')
    parser.add_argument('device', nargs='?')
    parser.add_argument('--since', metavar='HH:MM')
    args = parser.parse_args()

    with tempfile.TemporaryDirectory() as folder:
        (android if args.platform == 'android' else ios)(args.device, folder)
        lines = merge(sorted(glob.glob(f'{folder}/**/*.log', recursive=True)))
    if args.since:
        hour, minute = map(int, args.since.split(':'))
        start = datetime.datetime.now().replace(hour=hour, minute=minute, second=0, microsecond=0)
        lines = [item for item in lines if item[0] >= start.timestamp()]
    if not lines:
        sys.exit('The log is empty.')

    name = f'{datetime.datetime.now():%Y-%m-%d_%H-%M-%S-%f}_{args.platform}.log'
    os.makedirs(os.path.join(ROOT, 'drives'), exist_ok=True)
    path = os.path.join(ROOT, 'drives', name)
    with open(path, 'x', encoding='utf-8') as file:
        file.write('\n'.join(line for _, line in lines) + '\n')

    for _, line in lines:
        if re.search(r'\] (EVENT|STREAM|MARK|ERROR) ', line):
            print(line[:200])
    print(f'{len(lines)} lines in {os.path.relpath(path, ROOT)}')


if __name__ == '__main__':
    main()
