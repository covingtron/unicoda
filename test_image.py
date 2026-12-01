"""Boot out/disk.img from mise build and check the kiosk reaches the screen."""

from pathlib import Path
from shutil import which
from socket import AF_UNIX, socket
from subprocess import Popen
from time import monotonic, sleep

from pytest import skip


def test_image_boots_to_kiosk(tmp_path: Path) -> None:
    """Save screenshot.png and serial.log beside the image for debugging."""
    out = Path('out')
    firmware = Path('/usr/share/ovmf/OVMF.fd')
    if not (out / 'disk.img').exists():
        skip('mise build makes out/disk.img')
    if not (Path('/dev/kvm').exists() and firmware.exists() and which('qemu-system-x86_64')):
        skip('needs KVM, OVMF, and QEMU')
    monitor = tmp_path / 'monitor.sock'
    screenshot = out / 'screenshot.png'
    serial = out / 'serial.log'
    screenshot.unlink(missing_ok=True)
    serial.unlink(missing_ok=True)
    with Popen([
        'qemu-system-x86_64',
        '-accel',
        'kvm',
        '-bios',
        firmware,
        '-display',
        'none',
        '-drive',
        f'file={out / "disk.img"},format=raw,snapshot=on',
        '-m',
        '4G',
        '-monitor',
        f'unix:{monitor},server,nowait',
        '-serial',
        f'file:{serial}',
        '-smp',
        '2',
    ]) as qemu:
        try:
            deadline_seconds = monotonic() + 300
            while not serial.exists() or b'Started fallingnotes.service' not in serial.read_bytes():
                assert qemu.poll() is None, 'QEMU exited'
                assert monotonic() < deadline_seconds, 'fallingnotes.service never started'
                sleep(1)
            sleep(20)  # seconds for Chromium to paint
            with socket(AF_UNIX) as client:
                client.connect(str(monitor))
                client.sendall(f'screendump {screenshot} -f png\n'.encode())
                # The human monitor prompts once on connect and again after the command
                received = b''
                while received.count(b'(qemu)') < 2:
                    received += client.recv(4096)
        finally:
            qemu.kill()
    # A black screen compresses to a few kilobytes
    assert screenshot.stat().st_size > 20_000
