#!/usr/bin/env python3
'''Compile the standalone Solidity contract with solc.'''
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'TimelockQueue.sol'


def run(solc: str, source: Path, out: Path) -> None:
    cmd = [solc, '--bin', '--abi', '--out', str(out), str(source)]
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode != 0:
        sys.stderr.write(result.stderr)
        raise SystemExit(result.returncode)
    print(f'compiled {source.name}')
    for artifact in sorted(out.iterdir()):
        if artifact.suffix in {'.bin', '.abi'}:
            print(f'{artifact.suffix[1:]}: {artifact}')


def main() -> int:
    parser = argparse.ArgumentParser(description='Compile TimelockQueue.sol')
    parser.add_argument('--solc', default='solc', help='solc executable')
    parser.add_argument('--out', type=Path, help='artifact directory')
    parser.add_argument('--check', action='store_true', help='compile to a temporary directory')
    args = parser.parse_args()
    if not SOURCE.exists():
        print(f'missing source: {SOURCE}', file=sys.stderr)
        return 2
    if shutil.which(args.solc) is None:
        print(f'solc not found: {args.solc}', file=sys.stderr)
        return 2
    if args.check or args.out is None:
        with tempfile.TemporaryDirectory(prefix='timelock-') as tmp:
            run(args.solc, SOURCE, Path(tmp))
        return 0
    args.out.mkdir(parents=True, exist_ok=True)
    run(args.solc, SOURCE, args.out)
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
