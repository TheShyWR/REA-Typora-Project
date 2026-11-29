#!/usr/bin/env python3
"""Submit the reviewed source, tags and exact local packages in one atomic push."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import uuid
import zipfile

GIT = '/usr/bin/git'


def git(*args, env=None, data=None):
    return subprocess.check_output([GIT, *args], input=data, env=env).decode().strip()


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def submit(releases, directory):
    if git('branch', '--show-current') != 'main' or git('status', '--porcelain'):
        raise ValueError('Commit the reviewed project on main before submitting.')
    head = git('rev-parse', 'HEAD')
    if not releases:
        raise ValueError('Empty release list.')
    refs = []
    files = {}
    for item in releases:
        tag = item['tag']
        if not re.fullmatch(r'(?:v\d+\.\d+\.\d+|archive-[a-z0-9-]+)', tag):
            raise ValueError(f'Invalid release tag: {tag}')
        ref = 'refs/tags/' + tag
        if git('rev-parse', ref+'^{commit}') != item['commit']:
            raise ValueError(f'Tag source mismatch: {tag}')
        refs.append(ref)
        for version, expected in item['packages'].items():
            if not re.fullmatch(r'\d+\.\d+\.\d+', version):
                raise ValueError('Invalid version.')
            name = f'REA-Markdown-{version}-macos-arm64.zip'
            archive = directory/name
            check = directory/(name+'.sha256')
            if sha256(archive) != expected or check.read_text() != expected+'  '+name+'\n':
                raise ValueError('Checksum mismatch: '+name)
            with zipfile.ZipFile(archive) as bundle:
                info = plistlib.loads(bundle.read('REA Markdown.app/Contents/Info.plist'))
                if info['CFBundleShortVersionString'] != version:
                    raise ValueError('Application version mismatch: '+name)
            if name in files:
                raise ValueError('Duplicate package: '+name)
            files[name] = archive
            files[check.name] = check

    with tempfile.TemporaryDirectory() as tmp:
        env = dict(os.environ, GIT_INDEX_FILE=str(Path(tmp)/'index'))
        git('read-tree', head, env=env)
        manifest = Path(tmp)/'manifest.json'
        manifest.write_text(json.dumps(releases, ensure_ascii=False, indent=2)+'\n')
        files[manifest.name] = manifest
        for name, path in files.items():
            oid = git('hash-object', '-w', str(path))
            git('update-index', '--add', '--cacheinfo', '100644', oid, '.release-input/'+name, env=env)
        tree = git('write-tree', env=env)
    queue = 'refs/heads/release-input/'+head[:12]+'-'+uuid.uuid4().hex[:8]
    commit = git('commit-tree', tree, '-p', head, '-m', 'Publish verified release packages')
    # All refs succeed together. Existing tags and non-fast-forward pushes are rejected.
    subprocess.run([GIT,'push','--atomic','origin',head+':refs/heads/main',*refs,commit+':'+queue],check=True)
    print('Release queue:',queue,'commit:',commit,flush=True)


def main():
    root = Path(git('rev-parse','--show-toplevel'))
    os.chdir(root)
    version = json.loads(Path('package.json').read_text())['version']
    tag = 'v'+version
    head = git('rev-parse','HEAD')
    if git('status','--porcelain') or git('branch','--show-current') != 'main':
        raise ValueError('Commit all reviewed source on main first.')
    notes = re.search(r'^## '+re.escape(version)+r'\b[^\n]*\n(.*?)(?=^## |\Z)',Path('CHANGELOG.md').read_text(),re.M|re.S)
    if not notes:
        raise ValueError('Missing changelog entry for '+version)
    if subprocess.run([GIT,'show-ref','--verify','--quiet','refs/tags/'+tag]).returncode:
        git('tag','-a',tag,'-m','REA Markdown '+version,head)
    name = f'REA-Markdown-{version}-macos-arm64.zip'
    submit([dict(tag=tag,commit=head,title='REA Markdown '+version,notes=notes[1].strip(),latest=True,
                 packages={version:sha256(Path('release')/name)})],Path('release'))


if __name__ == '__main__':
    main()
