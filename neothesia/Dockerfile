# Build a patched Neothesia Debian package: docker build --output=out neothesia
FROM rust:1-trixie AS build
# hadolint ignore=DL3008 # dup Dockerfile:9
RUN apt-get update \
    && apt-get install --no-install-recommends --yes clang cmake libasound2-dev pkg-config \
    && rm --recursive /var/lib/apt/lists/*
RUN cargo install --locked cargo-deb@3.8.0
ADD https://github.com/PolyMeilex/Neothesia.git#cd7f146f3804bc2744e2293438c935be84c4ab58 /src
WORKDIR /src
COPY *.patch /patches/
RUN for patch in /patches/*.patch; do patch --strip=1 < "$patch"; done \
    && cargo deb --output=/out/ --package=neothesia

FROM scratch
COPY --from=build /out/ /
