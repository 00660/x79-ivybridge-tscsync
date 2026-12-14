'''Build an empty APFS target using Apple tools, without user EFI material.'''
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import struct
import subprocess

TARGET = 62520020992
WORK = Path(os.environ['RUNNER_TEMP']) / 'x79-apfs-target'
OUT = Path(os.environ['GITHUB_WORKSPACE']) / 'apfs-output'
WORK.mkdir(exist_ok=True)
OUT.mkdir(exist_ok=True)
bundle = WORK / 'MAC_TARGET.sparsebundle'


def run(*args):
    result = subprocess.run(args, capture_output=True)
    if result.returncode:
        print(result.stdout.decode('utf-8', 'replace'), flush=True)
        print(result.stderr.decode('utf-8', 'replace'), flush=True)
        result.check_returncode()
    print(result.stdout.decode('utf-8', 'replace'), flush=True)
    return result.stdout


run('hdiutil', 'create', '-size', str(TARGET + 1024 ** 3) + 'b', '-type', 'SPARSEBUNDLE',
    '-fs', 'APFS', '-volname', 'FORMAT_TEMP', '-imagekey', 'sparse-band-size=8192', str(bundle))
attached = plistlib.loads(run('hdiutil', 'attach', str(bundle), '-nobrowse', '-plist'))
devices = [item['dev-entry'] for item in attached['system-entities']
           if re.fullmatch(r'/dev/disk[0-9]+', item.get('dev-entry', ''))
           and item.get('content-hint') == 'GUID_partition_scheme']
if len(devices) != 1:
    raise ValueError('No image disk was attached')
disk = devices[0]
try:
    run('diskutil', 'partitionDisk', disk, 'GPT', 'APFS', 'MAC_TARGET', str(TARGET) + 'b',
        'Free Space', 'Unused', 'R')
    layout = plistlib.loads(run('diskutil', 'list', '-plist', disk))
    parts = layout['AllDisksAndPartitions'][0]['Partitions']
    stores = [item for item in parts if item.get('Content') == 'Apple_APFS']
    if len(stores) != 1:
        raise ValueError('Expected one native APFS physical store')
    store = '/dev/' + stores[0]['DeviceIdentifier']
    info = plistlib.loads(run('diskutil', 'info', '-plist', store))
    offset, length = info['PartitionMapPartitionOffset'], info['TotalSize']
    if not 0 < length <= TARGET or TARGET - length > 1048576:
        raise ValueError('Apple partition size does not fit the identified target')
    volume = plistlib.loads(run('diskutil', 'info', '-plist', '/Volumes/MAC_TARGET'))
    if volume.get('FilesystemType') != 'apfs' or volume['VolumeName'] != 'MAC_TARGET':
        raise ValueError('The native formatted volume is not APFS/MAC_TARGET')
    verification = run('diskutil', 'verifyVolume', '/Volumes/MAC_TARGET')
    (OUT / 'apple-verify.log').write_bytes(verification)
    run('diskutil', 'unmountDisk', disk)
    with open('/dev/r' + store.removeprefix('/dev/'), 'rb', buffering=0) as stream:
        header = stream.read(4096)
    if header[32:36] != b'NXSB' or struct.unpack_from('<I', header, 36)[0] != 4096:
        raise ValueError('The native APFS container header is missing')
    container_length = struct.unpack_from('<Q', header, 40)[0] * 4096
    if container_length > length:
        raise ValueError('The APFS block count exceeds its physical store')
finally:
    run('hdiutil', 'detach', disk)

metadata = plistlib.loads((bundle / 'Info.plist').read_bytes())
band_size = metadata['band-size']
bands = []
(OUT / 'bands').mkdir(exist_ok=True)
for file in sorted((bundle / 'bands').iterdir()):
    start = int(file.name, 16) * band_size
    if start >= offset + length or start + file.stat().st_size <= offset:
        continue
    destination = OUT / 'bands' / file.name
    os.link(file, destination)
    destination.chmod(0o644)
    with file.open('rb') as stream:
        digest = hashlib.file_digest(stream, 'sha256').hexdigest()
    bands.append(dict(path='bands/' + file.name, offset=start, length=file.stat().st_size, sha256=digest))
record = dict(target_length=TARGET, source_offset=offset, source_length=length,
              container_length=container_length, band_size=band_size, image_length=metadata['size'],
              filesystem='APFS', volume_name='MAC_TARGET', apple_native_format=True,
              apple_diskutil_verify_passed=True, macos_builder=run('sw_vers').decode(),
              header_sha256=hashlib.sha256(header).hexdigest(), bands=bands,
              physical_write_bytes=sum(min(item['offset'] + item['length'], offset + length)
                                       - max(item['offset'], offset) for item in bands))
(OUT / 'media.json').write_text(json.dumps(record, indent=2) + '\n', encoding='utf-8')
print(json.dumps(record, indent=2))
