#!/usr/bin/env python3
"""Derive Android metadata from the existing release metadata."""
import os
import re
import sys
import xml.etree.ElementTree as ET
from copy import deepcopy
from itertools import product
from pathlib import Path

root = Path(__file__).resolve().parents[2]
# Match the project version, allowing Meson's whitespace around the colon.
version = re.search(r"^\s*version\s*:\s*'([^']+)'", (root / 'meson.build').read_text(), re.MULTILINE)[1]
if '--version' in sys.argv:
    print(version)
    sys.exit()

if '--package' not in sys.argv:
    # Pixiewood requires namespaced AppStream; leave desktop consumers alone.
    meta = ET.parse(root / 'data/io.github.trufae.Parla.appdata.xml')
    ns = 'https://specifications.freedesktop.org/metainfo/1.0'
    for element in meta.iter():
        element.tag = f'{{{ns}}}{element.tag}'
    ET.register_namespace('', ns)
    requires = meta.find(f'{{{ns}}}requires')
    ET.SubElement(requires, f'{{{ns}}}internet').text = 'always'
    meta.write(root / '.cache/android/metainfo.xml', encoding='utf-8', xml_declaration=True)
    (root / '.cache/android/extra.cross').write_text("""[binaries]
pkg-config = 'pkg-config'
vala = 'valac'

[properties]
pkg_config_libdir = ['/nonexistent']
""")
else:
    android = root / '.pixiewood/android/app'
    if os.environ.get('ANDROID_MAVEN_CENTRAL_MIRROR'):
        settings = android.parent / 'settings.gradle'
        settings.write_text(settings.read_text().replace(
            'mavenCentral()',
            "maven { url = uri(System.getenv('ANDROID_MAVEN_CENTRAL_MIRROR')) }",
        ))
    ns = 'http://schemas.android.com/apk/res/android'
    ET.register_namespace('android', ns)
    manifest = ET.parse(android / 'src/main/AndroidManifest.xml')
    app = manifest.find('application')
    app.set(f'{{{ns}}}name', 'io.github.trufae.parla.ParlaApplication')
    app.set(f'{{{ns}}}allowBackup', 'false')
    activity = app.find(f"activity[@{{{ns}}}name='org.gtk.android.ToplevelActivity']")
    # Keep GTK's own activity for additional native toplevels. Only Parla's
    # launcher accepts external intents and reuses the already running window.
    secondary = deepcopy(activity)
    secondary.set(f'{{{ns}}}exported', 'false')
    for intent in secondary.findall('intent-filter'):
        secondary.remove(intent)
    app.append(secondary)
    activity.set(f'{{{ns}}}name', 'io.github.trufae.parla.ParlaActivity')
    activity.set(f'{{{ns}}}launchMode', 'singleTask')
    # Pixiewood adds the Webxdc MIME filter from AppStream. File managers may
    # report ZIP or binary instead, so also match URIs with a visible suffix.
    for schemes, mime in [(('content', 'file'), '*/*'), (('file',), None)]:
        intent = ET.SubElement(activity, 'intent-filter')
        ET.SubElement(intent, 'action', {f'{{{ns}}}name': 'android.intent.action.VIEW'})
        ET.SubElement(intent, 'category', {f'{{{ns}}}name': 'android.intent.category.DEFAULT'})
        for scheme in schemes:
            ET.SubElement(intent, 'data', {f'{{{ns}}}scheme': scheme})
        ET.SubElement(intent, 'data', {f'{{{ns}}}host': '*'})
        for suffix in product('xX', 'dD', 'cC'):
            ET.SubElement(intent, 'data', {f'{{{ns}}}pathSuffix': '.' + ''.join(suffix)})
        if mime:
            ET.SubElement(intent, 'data', {f'{{{ns}}}mimeType': mime})
    manifest.write(android / 'src/main/AndroidManifest.xml', encoding='utf-8', xml_declaration=True)
    java = android / 'src/main/java/io/github/trufae/parla'
    java.mkdir(parents=True, exist_ok=True)
    for source in ('ParlaApplication.java', 'ParlaActivity.java'):
        (java / source).write_text((root / 'dist/android' / source).read_text())
    gradle = android / 'build.gradle'
    content = gradle.read_text().replace('enable = true', 'enable = false')
    # AGP sets extractNativeLibs in the merged manifest: the RPC executable
    # must be extracted into nativeLibraryDir, not writable app storage.
    content += '\nandroid { packaging { jniLibs { useLegacyPackaging = true } }; buildTypes { debug { applicationIdSuffix = ".debug" } } }\n'
    gradle.write_text(content)
