FROM debian:trixie AS build
# hadolint ignore=DL3008
RUN apt-get update \
    && apt-get install --no-install-recommends --yes \
        bc bison ca-certificates flex gcc kmod libelf-dev libssl-dev linux-source-6.12 make \
        xz-utils \
    && rm --recursive /var/lib/apt/lists/*
COPY kiosk.config /
# hadolint ignore=DL3003
RUN --mount=type=tmpfs,target=/src \
    tar -xf /usr/src/linux-source-6.12.tar.xz -C /src --strip-components=1 \
    && cd /src \
    && make x86_64_defconfig \
    && scripts/kconfig/merge_config.sh -m .config /kiosk.config \
    && make olddefconfig \
    && grep -Fx 'CONFIG_DRM_I915=m' .config \
    && make -j"$(nproc)" bzImage modules \
    && make INSTALL_MOD_PATH=/export INSTALL_MOD_STRIP=1 modules_install \
    && cp arch/x86/boot/bzImage /export/vmlinuz \
    && cp .config /export/kernel.config

FROM scratch
COPY --from=build /export/ /
