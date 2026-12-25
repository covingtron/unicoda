# Build a UEFI live USB image: docker build --output=out .
ARG EDITION=standard
FROM debian:trixie AS fallingnotes
ADD https://github.com/christianpasinrey/falling-notes.git#edcfc70906c4abdbfe9d88908544da560602b87b \
    /srv/fallingnotes
ADD --checksum=sha256:c86d0937570fb425d981e156ddf919c43dbc45d4e91fd7c8dd0de56723b3ec71 \
    https://registry.npmjs.org/three/-/three-0.169.0.tgz /tmp/three.tgz
WORKDIR /srv/fallingnotes
COPY fallingnotes/*.patch /patches/
# hadolint ignore=DL3008 # Debian stable mirrors drop superseded versions, so pins break builds
RUN apt-get update \
    && apt-get install --no-install-recommends --yes patch \
    && for patch in /patches/*.patch; do patch --strip=1 < "$patch"; done \
    && rm --recursive /var/lib/apt/lists/*
# The stick has no network, so vendor three.js and fall back to local fonts
RUN mkdir vendor \
    && tar --directory=vendor --extract --file=/tmp/three.tgz --transform=s/^package/three/ \
        package/build/three.module.js package/examples/jsm \
    && sed --in-place \
        --expression='s#https://cdn.jsdelivr.net/npm/three@0.169.0/#vendor/three/#' \
        --expression='/fonts.googleapis.com\|fonts.gstatic.com/d' \
        index.html

FROM debian:trixie AS rootfs
# hadolint ignore=DL3008 # dup :10
RUN printf 'path-exclude=/usr/share/%s/*\n' doc locale man > /etc/dpkg/dpkg.cfg.d/excludes \
    && sed --in-place 's/^Components: main$/Components: main non-free-firmware/' \
        /etc/apt/sources.list.d/debian.sources \
    && apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install --no-install-recommends --yes \
        cage chromium dbus efibootmgr \
        firmware-intel-graphics firmware-nvidia-graphics fonts-dejavu-core \
        libegl1 libgl1-mesa-dri libpam-systemd \
        libvulkan1 libwayland-client0 libxkbcommon0 kmod \
        mesa-vulkan-drivers pciutils systemd-sysv udev \
    && rm --recursive /var/lib/apt/lists/*
COPY out/neothesia_*.deb /tmp/
# hadolint ignore=DL3008 # dup :10
RUN apt-get update \
    && apt-get install --no-install-recommends --yes /tmp/neothesia_*.deb \
    && rm --recursive /tmp/neothesia_*.deb /var/lib/apt/lists/*
COPY --from=fallingnotes /srv/fallingnotes /srv/fallingnotes
COPY out/kernel/lib/modules/ /usr/lib/modules/
COPY rootfs/ /

FROM rootfs AS standard
COPY songs/ /srv/fallingnotes/songs/

FROM rootfs AS christmas
COPY christmas/index.js /srv/fallingnotes/js/pieces/
COPY christmas/songs/ /srv/fallingnotes/songs/
RUN sed -i '/^function fmtDur(s) {/a\  s = Math.round(s);' /srv/fallingnotes/js/catalog.js
RUN sed -i 's/bach-prelude-in-c.mid/01-o-holy-night.mid/' /etc/skel/.config/neothesia/settings.ron \
    && sed -i \
        -e 's/nine featured pieces · a library of 2124/twelve Christmas carols/' \
        -e 's/<button id="explore-btn">.*<\/button>/<button id="explore-btn" hidden><\/button>/' \
        -e 's/music engraved .* the$/carols from Open Hymnal/' \
        -e '/^ *Mutopia Project$/d' \
        /srv/fallingnotes/index.html

FROM ${EDITION} AS kiosk
RUN useradd --create-home --uid=1000 --groups=render,video piano \
    && chown -R piano:piano /etc/skel/.config \
    && truncate -s 0 /etc/machine-id \
    && mkdir -p /srv/stick \
    && systemctl enable boot-timeline.service fallingnotes.service kiosk-boot-entries.service \
        neothesia.service \
    && systemctl set-default graphical.target

FROM debian:trixie AS assemble
# hadolint ignore=DL3008 # dup :10
RUN apt-get update \
    && apt-get install --no-install-recommends --yes \
        dosfstools fdisk mtools squashfs-tools systemd-boot-efi systemd-ukify \
    && rm --recursive /var/lib/apt/lists/*
COPY out/kernel/vmlinuz /vmlinuz
COPY --from=kiosk / /rootfs
WORKDIR /build
COPY assemble.bash /usr/bin/
RUN assemble.bash

FROM scratch
COPY --from=assemble /build/BOOTX64.EFI /build/disk.img /
