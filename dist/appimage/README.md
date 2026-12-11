# AppImage

Install the GStreamer development files and plugins listed in the [build
instructions](../../README.md#build) to bundle voice calling. Build a Linux
AppImage from the repository root:

```sh
make appimage
```

The build writes:

- `dist/appimage/AppDir`
- `dist/appimage/out/parla-<arch>-<version>.AppImage`
- downloaded packaging tools under `dist/appimage/tools`

The RPC backend is not bundled by default. Set `PARLA_APPIMAGE_RPC_SERVER` only
for a local AppImage that should include a specific backend binary.

Useful overrides:

```sh
PARLA_APPIMAGE_RPC_SERVER=/path/to/deltachat-rpc-server make appimage
ARCH=x86_64 make appimage
PARLA_APPIMAGE_GTK_PLUGIN=0 make appimage
```

For **Open With** support, integrate the AppImage with your desktop. If the
desktop integration does not install the Webxdc MIME definition, extract the
AppImage and register it for the current user:

```sh
./Parla.AppImage --appimage-extract usr/share/mime/packages/io.github.trufae.Parla.xml
xdg-mime install --mode user --novendor squashfs-root/usr/share/mime/packages/io.github.trufae.Parla.xml
```

Use the name of your downloaded AppImage in place of `Parla.AppImage`.
You can also pass a Webxdc file directly as an argument to the AppImage.
