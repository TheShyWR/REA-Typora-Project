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
    outcome = subprocess.run(args, stderr=subprocess.PIPE, **options)
    if outcome.returncode:
        detail = outcome.stderr.decode(errors='replace').strip()[-1500:]
        raise RuntimeError(' '.join(args[:4]) + f' exited {outcome.returncode}: ' + detail)
    return outcome


def gh_json(*args):
    return json.loads(run('gh',*args,stdout=subprocess.PIPE).stdout)


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream,'sha256').hexdigest()


def get_release(tag):
    # Listing includes drafts for the authenticated repository writer.
    releases = gh_json('api','--paginate','--slurp',f'repos/{os.environ["GITHUB_REPOSITORY"]}/releases?per_page=100')
    return next((r for page in releases for r in page if r['tag_name']==tag),None)


def metadata(endpoint, **options):
    return json.loads(run('gh','api',endpoint,*options.pop('flags',[]),stdout=subprocess.PIPE,**options).stdout)


def verify(release_id, expected):
    base = f'repos/{os.environ["GITHUB_REPOSITORY"]}/releases'
    assets = gh_json('api',f'{base}/{release_id}/assets?per_page=100')
    if {a['name'] for a in assets} != set(expected):
        raise ValueError('Unexpected remote asset inventory for release '+str(release_id))
    with tempfile.TemporaryDirectory() as tmp:
        for asset in assets:
            local = Path(tmp)/asset['name']
            with local.open('wb') as dest:
                run('gh','api','-H','Accept: application/octet-stream',f"{base}/assets/{asset['id']}",stdout=dest)
            if digest(local) != expected[asset['name']]:
                raise ValueError('Remote download mismatch: '+asset['name'])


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
    print("Preparing:",tag,flush=True)
    release = get_release(tag)
    if release and not release['draft']:
        verify(release["id"],expected)
        print('Existing release verified:',tag,flush=True)
        return
    if not release:
        values = dict(tag_name=tag,target_commitish=actual,name=item['title'],body=item['notes'],draft=True,make_latest='false')
        release = metadata(f'repos/{os.environ["GITHUB_REPOSITORY"]}/releases',
                           flags=['--method','POST','--input','-'],input=json.dumps(values).encode())
    if not release or not release['draft']:
        raise ValueError('Expected a draft for '+tag)
    existing = {a['name'] for a in release['assets']}
    if existing - expected.keys():
        raise ValueError('Unexpected draft assets: '+tag)
    missing = sorted(expected.keys()-existing)
    if missing:
        run('gh','release','upload',tag,*(str(ROOT/name) for name in missing))
    verify(release["id"],expected)
    run('gh','release','edit',tag,'--verify-tag','--draft=false','--latest='+str(item['latest']).lower())
    verify(release["id"],expected)
    with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as summary:
        summary.write(f'- Verified [{tag}](https://github.com/{os.environ["GITHUB_REPOSITORY"]}/releases/tag/{tag}) · {len(expected)} assets\n')
    print('Published and verified:',tag,flush=True)


if __name__ == '__main__':
    try:
        for release in json.loads((ROOT/'manifest.json').read_text()):
            publish(release)
    except Exception as error:
        message = str(error)
        token = os.environ.get('GH_TOKEN')
        if token: message = message.replace(token,'[redacted]')
        escaped = message.replace('%','%25').replace('\r','%0D').replace('\n','%0A')
        print('::error title=Release publication::'+escaped,flush=True)
        raise SystemExit(1)
