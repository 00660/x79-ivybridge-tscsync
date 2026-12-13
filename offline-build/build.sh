#!/bin/bash
# Build an Apple-created installer volume, without publishing any EFI identity.
set -euo pipefail
ROOT="$GITHUB_WORKSPACE/offline-build"
WORK="$RUNNER_TEMP/sonoma-offline-build"
OUT="$GITHUB_WORKSPACE/offline-output"
mkdir -p "$WORK" "$OUT"
echo 'Initial disk space:'
df -h /
# This is an isolated disposable runner. Remove only unused SDK/tool caches.
for directory in /Applications/Xcode*.app /Library/Developer/CoreSimulator /Users/runner/Library/Android; do
    case "$directory" in
        /Applications/Xcode*.app|/Library/Developer/CoreSimulator|/Users/runner/Library/Android)
            if [ -d "$directory" ]; then sudo rm -rf -- "$directory"; fi
            ;;
        *) exit 20 ;;
    esac
done
df -h /
python3 - "$ROOT/source.json" "$WORK/InstallAssistant.pkg" <<'PY'
import json, os, subprocess, sys
from urllib.parse import urlsplit
source = json.load(open(sys.argv[1], encoding='utf-8'))
assert source['version'] == '14.8.9' and source['build'] == '23J631'
assert urlsplit(source['url']).hostname == 'swcdn.apple.com'
subprocess.run(['curl', '-fL', '--retry', '5', '--retry-all-errors', '-o', sys.argv[2], source['url']], check=True)
assert os.path.getsize(sys.argv[2]) == source['length'], 'Truncated official installer package'
PY
pkgutil --check-signature "$WORK/InstallAssistant.pkg" | tee "$OUT/package-signature.txt"
grep -q 'Status: signed by a certificate trusted by macOS' "$OUT/package-signature.txt"
grep -q 'Apple' "$OUT/package-signature.txt"
PACKAGE_SHA="$(shasum -a 256 "$WORK/InstallAssistant.pkg" | awk '{print $1}')"
sudo installer -pkg "$WORK/InstallAssistant.pkg" -target /
rm -- "$WORK/InstallAssistant.pkg"
APP='/Applications/Install macOS Sonoma.app'
test -x "$APP/Contents/Resources/createinstallmedia"
test -f "$APP/Contents/SharedSupport/SharedSupport.dmg"
codesign --verify --deep --strict "$APP"
hdiutil create -size 22g -fs HFS+ -volname MAC_INSTALL -type SPARSE -layout SPUD "$WORK/Installer.sparseimage"
hdiutil attach "$WORK/Installer.sparseimage" -nobrowse -plist >"$WORK/attach.plist"
DEVICE="$(python3 - "$WORK/attach.plist" <<'PY'
import plistlib, sys
p = plistlib.load(open(sys.argv[1], 'rb'))
matches = [e['dev-entry'] for e in p['system-entities'] if e.get('mount-point') == '/Volumes/MAC_INSTALL']
assert len(matches) == 1
print(matches[0])
PY
)"
sudo "$APP/Contents/Resources/createinstallmedia" --volume /Volumes/MAC_INSTALL --nointeraction | tee "$OUT/createinstallmedia.log"
MOUNT="$(diskutil info -plist "$DEVICE" | python3 -c 'import plistlib,sys;print(plistlib.load(sys.stdin.buffer)["MountPoint"])')"
test -d "$MOUNT/Install macOS Sonoma.app"
test -f "$MOUNT/Install macOS Sonoma.app/Contents/SharedSupport/SharedSupport.dmg"
test -f "$MOUNT/.IABootFiles/boot.efi"
SHARED_SIZE="$(stat -f %z "$MOUNT/Install macOS Sonoma.app/Contents/SharedSupport/SharedSupport.dmg")"
test "$SHARED_SIZE" -gt 10000000000
diskutil info -plist "$DEVICE" >"$WORK/volume-info.plist"
find "$MOUNT" -maxdepth 3 -type f -print >"$OUT/media-files.txt"
if ! command -v zstd >/dev/null; then brew install zstd; fi
diskutil unmount "$DEVICE"
RAW_DEVICE="/dev/r${DEVICE#/dev/}"
sudo dd if="$RAW_DEVICE" bs=4194304 | zstd -T0 -3 -o "$OUT/Sonoma-offline.hfs.zst"
zstd -t "$OUT/Sonoma-offline.hfs.zst"
RAW_SHA="$(zstd -dc "$OUT/Sonoma-offline.hfs.zst" | shasum -a 256 | awk '{print $1}')"
COMPRESSED_SHA="$(shasum -a 256 "$OUT/Sonoma-offline.hfs.zst" | awk '{print $1}')"
export PACKAGE_SHA RAW_SHA COMPRESSED_SHA SHARED_SIZE
python3 - "$ROOT/source.json" "$WORK/volume-info.plist" "$OUT/media.json" <<'PY'
import json, os, plistlib, sys
source = json.load(open(sys.argv[1], encoding='utf-8'))
volume = plistlib.load(open(sys.argv[2], 'rb'))
record = dict(source=source, package_sha256=os.environ['PACKAGE_SHA'],
              raw_sha256=os.environ['RAW_SHA'], compressed_sha256=os.environ['COMPRESSED_SHA'],
              raw_length=volume['TotalSize'], shared_support_length=int(os.environ['SHARED_SIZE']),
              filesystem='HFS+', apple_createinstallmedia=True, apple_package_signature_verified=True,
              payload_available_offline=True, x79_boot_verified=False)
with open(sys.argv[3], 'w', encoding='utf-8') as output:
    json.dump(record, output, indent=2)
    output.write('\n')
print(json.dumps(record, indent=2))
PY
hdiutil detach "${DEVICE%s*}"
