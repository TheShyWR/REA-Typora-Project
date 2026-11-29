#!/bin/zsh
set -eu
cd "${0:A:h}/.."
./scripts/build-macos.sh
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' native/Info.plist)
[[ "$version" == "$(node -p "require('./package.json').version")" ]] || { print -u2 "Info.plist and package.json versions differ"; exit 1; }
name="REA-Markdown-${version}-macos-$(uname -m).zip"
stage=$(mktemp -d "release/.package-XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto -c -k --sequesterRsrc --keepParent 'release/REA Markdown.app' "$stage/$name"
ditto -x -k "$stage/$name" "$stage/unpacked"
codesign --verify --deep --strict "$stage/unpacked/REA Markdown.app"
diff -qr 'release/REA Markdown.app' "$stage/unpacked/REA Markdown.app"
(cd "$stage" && shasum -a 256 "$name" > "$name.sha256" && shasum -a 256 -c "$name.sha256")
mv "$stage/$name" "$stage/$name.sha256" release/
print "Created release/$name"
