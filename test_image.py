"""Boot out/disk.img from mise build and check each kiosk app reaches the screen."""

from os import environ
from pathlib import Path
from shutil import which
from socket import AF_UNIX, socket
from subprocess import Popen, check_call
from time import monotonic, sleep

from pytest import mark, skip


def monitor_command(client: socket, message: str = '') -> None:
    if message:
        client.sendall(f'{message}\n'.encode())
    received = b''
    while b'(qemu)' not in received:
        chunk = client.recv(4096)
        assert chunk, 'QEMU monitor closed'
        received += chunk


def capture_app(client: socket, screenshot: Path, *, emulated: bool) -> None:
    deadline_seconds = monotonic() + (600 if emulated else 0)
    # Under TCG a full screen of console messages can still be visible after 20 seconds.
    minimum_bytes = 60_000 if emulated else 20_000
    while True:
        monitor_command(client, f'screendump {screenshot} -f png')
        if screenshot.stat().st_size > minimum_bytes:
            return
        assert monotonic() < deadline_seconds, 'Kiosk screen stayed blank'
        sleep(5)


@mark.parametrize('app', ('fallingnotes', 'neothesia'))
def test_image_boots_to_kiosk(app: str, tmp_path: Path) -> None:
    """Save the screenshot and serial log beside the image for debugging."""
    out = Path('out')
    firmware = Path('/usr/share/ovmf/OVMF.fd')
    emulated = environ.get('QEMU_ACCEL') == 'tcg'
    if not (out / 'disk.img').exists():
        skip('mise build makes out/disk.img')
    if not (
        (emulated or Path('/dev/kvm').exists())
        and firmware.exists()
        and which('objcopy')
        and which('qemu-system-x86_64')
    ):
        skip('needs KVM, OVMF, objcopy and QEMU, or run mise qemu-tcg')
    # BOOTX64.EFI defaults to Falling Notes; firmware boot entries pass other command lines
    if app != 'fallingnotes':
        check_call([
            'objcopy',
            out / 'BOOTX64.EFI',
            tmp_path / 'BOOTX64.EFI',
            '--dump-section',
            f'.cmdline={tmp_path / "cmdline"}',
            '--dump-section',
            f'.initrd={tmp_path / "initrd"}',
            '--dump-section',
            f'.linux={tmp_path / "linux"}',
        ])
    direct_boot = (
        []
        if app == 'fallingnotes'
        else [
            '-append',
            (tmp_path / 'cmdline')
            .read_text()
            .strip('\0\n ')
            .replace('kiosk.app=fallingnotes', f'kiosk.app={app}'),
            '-initrd',
            tmp_path / 'initrd',
            '-kernel',
            tmp_path / 'linux',
        ]
    )
    drive = f'file={out / "disk.img"},format=raw,snapshot=on'
    usb = ['-device', 'qemu-xhci', '-device', 'usb-storage,drive=stick']
    monitor = tmp_path / 'monitor.sock'
    started = f'Started {app}.service'.encode()
    screenshot = out / f'screenshot-{app}.png'
    serial = out / f'serial-{app}.log'
    screenshot.unlink(missing_ok=True)
    serial.unlink(missing_ok=True)
    with Popen([
        'qemu-system-x86_64',
        *direct_boot,
        '-accel',
        'tcg' if emulated else 'kvm',
        *(['-cpu', 'max'] if emulated else []),
        '-bios',
        firmware,
        '-display',
        'none',
        '-drive',
        drive if direct_boot else f'{drive},if=none,id=stick',
        *([] if direct_boot else usb),
        '-m',
        '4G',
        '-monitor',
        f'unix:{monitor},server,nowait',
        '-serial',
        f'file:{serial}',
        '-smp',
        '2',
    ]) as qemu:

        def wait_for_serial(text: bytes) -> None:
            deadline_seconds = monotonic() + (900 if emulated else 300)
            while not serial.exists() or text not in serial.read_bytes():
                assert qemu.poll() is None, 'QEMU exited'
                assert monotonic() < deadline_seconds, f'serial never logged {text!r}'
                sleep(1)

        try:
            wait_for_serial(started)
            sleep(20)  # seconds for the app to paint
            assert f'Failed to start {app}.service'.encode() not in serial.read_bytes()
            with socket(AF_UNIX) as client:
                client.connect(str(monitor))

                monitor_command(client)
                capture_app(client, screenshot, emulated=emulated)
                if app == 'fallingnotes':
                    wait_for_serial(b'Boot report ready')
                    monitor_command(client, 'sendkey tab')
                    sleep(1 if emulated else 0.3)
                    monitor_command(client, 'sendkey ret')
                    sleep(15 if emulated else 2)
                    monitor_command(
                        client, f'screendump {out / "screenshot-boot-report.png"} -f png'
                    )
                else:
                    # Right arrow plays the next song on the stick
                    monitor_command(client, 'sendkey right')
                    wait_for_serial(
                        b'02-silent-night.mid'
                        if environ.get('EDITION') == 'christmas'
                        else b'beethoven-fur-elise.mid'
                    )
                # Ctrl+Alt+F2 should switch to the journal on tty2
                monitor_command(client, 'sendkey ctrl-alt-f2')
                sleep(10 if emulated else 3)
                monitor_command(client, f'screendump {out / f"screenshot-{app}-tty2.png"} -f png')
        finally:
            qemu.kill()
