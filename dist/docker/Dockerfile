FROM debian:trixie-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential ca-certificates curl gettext libglib2.0-dev libjson-glib-dev \
        libzip-dev meson pkg-config python3 valac \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src
COPY dist/flatpak/io.github.trufae.Parla.json dist/flatpak/
# Share the pinned Chatmail Core release and checksums with the Flatpak build.
RUN <<'SH'
set -eu
python3 - "$(uname -m)" > /tmp/chatmail-release <<'PY'
import json
import sys

with open("dist/flatpak/io.github.trufae.Parla.json") as manifest:
    modules = json.load(manifest)["modules"]
core = next(module for module in modules if module["name"] == "deltachat-rpc-server")
source = next(source for source in core["sources"] if sys.argv[1] in source["only-arches"])
print(source["url"], source["sha256"], sep="\n")
PY
{
    read -r url
    read -r checksum
} < /tmp/chatmail-release
curl --fail --location --retry 3 "$url" -o /tmp/deltachat-rpc-server
printf '%s  %s\n' "$checksum" /tmp/deltachat-rpc-server | sha256sum --check
install -Dm755 /tmp/deltachat-rpc-server /out/usr/local/bin/deltachat-rpc-server
SH

COPY meson.build meson_options.txt ./
COPY po/ po/
COPY safestore/lib/ safestore/lib/
COPY src/ src/
COPY terminal/ terminal/
COPY tests/ tests/
RUN meson setup /build --buildtype=release --prefix=/usr/local \
        -Dgui=false -Dcli=true -Dupdate_checks=false \
        -Drpc_server_path=/usr/local/bin/deltachat-rpc-server \
    && meson compile -C /build parla-cli parla-gmo \
    && meson install -C /build --no-rebuild --destdir /out

FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates gocryptfs libglib2.0-0t64 libjson-glib-1.0-0 \
        libzip5 shared-mime-info util-linux \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /var/lib/parla/vault /run/parla \
    && chmod 0700 /var/lib/parla

COPY --from=build /out/ /
COPY --chmod=755 dist/docker/entrypoint.sh /usr/local/bin/parla-vault
ENV LANG=C.UTF-8 TERM=xterm-256color PARLA_CHECK_UPDATES=0
ENTRYPOINT ["/usr/local/bin/parla-vault"]
