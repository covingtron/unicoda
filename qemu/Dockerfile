FROM debian:trixie
# hadolint ignore=DL3008
RUN apt-get update \
    && apt-get install --no-install-recommends --yes binutils ovmf python3-pytest qemu-system-x86 \
    && rm --recursive /var/lib/apt/lists/*
WORKDIR /test
ENV QEMU_ACCEL=tcg
ENTRYPOINT ["python3", "-m", "pytest", "-v", "test_image.py"]
