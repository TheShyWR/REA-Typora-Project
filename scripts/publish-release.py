#!/usr/bin/env python3
"""Publish the authenticated Actions queue, verify every download, and support safe retries."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path('.release-input')


def run(*args, **options):
    return subprocess.run(args, check=True, **options)


def gh_json(*args):
    return json.loads(run('gh',*args,stdout=subprocess.PIPE).stdout)


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream,'sha256').hexdigest()


def get_release(tag):
    # Listing includes drafts for the authenticated repository writer.
    releases = gh_json('api','--paginate','--slurp',f'repos/{os.environ["GITHUB_REPOSITORY"]}/releases?per_page=100')
    return next((r for page in releases for r in page if r['tag_name']==tag),None)


def verify(tag, expected):
    with tempfile.TemporaryDirectory() as tmp:
        run('gh','release','download',tag,'--dir',tmp)
        remote = {p.name:digest(p) for p in Path(tmp).iterdir()}
        if remote != expected:
            raise ValueError('Downloaded assets differ: '+tag)


def publish(item):
    tag = item['tag']
    if not re.fullmatch(r'(?:v\d+\.\d+\.\d+|archive-[a-z0-9-]+)',tag):
        raise ValueError('Invalid tag')
    actual = run('git','rev-parse','refs/tags/'+tag+'^{commit}',stdout=subprocess.PIPE).stdout.decode().strip()
    if actual != item['commit']:
        raise ValueError('Tag points at different source: '+tag)
    expected = {}
    for version, checksum in item['packages'].items():
        if not re.fullmatch(r'\d+\.\d+\.\d+',version):
            raise ValueError('Invalid package version')
        name = f'REA-Markdown-{version}-macos-arm64.zip'
        check = ROOT/(name+'.sha256')
        if digest(ROOT/name) != checksum or check.read_text() != checksum+'  '+name+'\n':
            raise ValueError('Invalid submitted package: '+name)
        expected[name] = checksum
        expected[check.name] = digest(check)
    if not expected:
        raise ValueError('No packages for '+tag)
    release = get_release(tag)
    if release and not release['draft']:
        verify(tag,expected)
        print('Existing release verified:',tag,flush=True)
        return
    if not release:
        run('gh','release','create',tag,'--verify-tag','--draft','--title',item['title'],'--notes-file','-',input=item['notes'].encode())
        release = get_release(tag)
    if not release or not release['draft']:
        raise ValueError('Expected a draft for '+tag)
    existing = {a['name'] for a in release['assets']}
    if existing - expected.keys():
        raise ValueError('Unexpected draft assets: '+tag)
    missing = sorted(expected.keys()-existing)
    if missing:
        run('gh','release','upload',tag,*(str(ROOT/name) for name in missing))
    verify(tag,expected)
    run('gh','release','edit',tag,'--verify-tag','--draft=false','--latest='+str(item['latest']).lower())
    verify(tag,expected)
    with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as summary:
        summary.write(f'- Verified [{tag}](https://github.com/{os.environ["GITHUB_REPOSITORY"]}/releases/tag/{tag}) · {len(expected)} assets\n')
    print('Published and verified:',tag,flush=True)


if __name__ == '__main__':
    for release in json.loads((ROOT/'manifest.json').read_text()):
        publish(release)
