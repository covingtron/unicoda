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


def wait_for_frame(client: socket, directory: Path, screen: str) -> None:
    # TCG can spend a minute displaying the heading before any song cards appear, or an empty
    # report before its text.
    # Look for song titles, the report background, white key letters or Neothesia's purple
    # stripes below center.
    colors = {
        'fallingnotes': ('dfe6f2',),
        'neothesia': ('4b2273',),
        'playing': (
            ('dc383b', 'ea7027', '514b50', '138577', '178cc3', '364d94', 'ae3869')
            if environ.get('EDITION') == 'christmas'  # dup christmas/index.js stickers
            else ('39414f',)
        ),
        'report': ('091425',),
    }[screen]
    frame = directory / 'frame.ppm'
    deadline_seconds = monotonic() + 600
    while True:
        monitor_command(client, f'screendump {frame} -f ppm')
        pixels = frame.read_bytes()
        region = len(pixels) // (4 if screen == 'neothesia' else 2)
        lower = pixels[-region:]
        matches = sum(lower.count(bytes.fromhex(color)) for color in colors)
        if matches > (100_000 if screen == 'report' else 500):
            sleep(5)  # let the guest finish painting the last rows
            return
        assert monotonic() < deadline_seconds, f'Never saw {screen}'
        sleep(5)


def capture_report_and_song(client: socket, directory: Path, out: Path, *, emulated: bool) -> None:
    monitor_command(client, 'sendkey tab')
    sleep(1 if emulated else 0.3)
    monitor_command(client, 'sendkey ret')
    wait_for_frame(client, directory, 'report')
    monitor_command(client, f'screendump {out / "screenshot-boot-report.png"} -f png')
    monitor_command(client, 'sendkey esc')
    sleep(10 if emulated else 1)
    monitor_command(client, 'sendkey right')
    wait_for_frame(client, directory, 'playing')
    monitor_command(client, f'screendump {out / "screenshot-playing.png"} -f png')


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
            f'.linux={tmp_path / "linux"}',
        ])
    serial_options = 'console=ttyS0,115200 console=tty0 printk.devkmsg=on'
    boot = (
        [
            '-smbios',
            'type=11,value=io.systemd.stub.kernel-cmdline-extra='
            + serial_options.replace(',', ',,'),
        ]
        if app == 'fallingnotes'
        else [
            '-append',
            (tmp_path / 'cmdline')
            .read_text()
            .strip('\0\n ')
            .replace('kiosk.app=fallingnotes', f'kiosk.app={app}')
            + ' '
            + serial_options,
            '-kernel',
            tmp_path / 'linux',
        ]
    )
    drive = f'file={out / "disk.img"},format=raw,snapshot=on'
    usb = ['-device', 'qemu-xhci', '-device', 'usb-storage,drive=stick']
    monitor = tmp_path / 'monitor.sock'
    screenshot = out / f'screenshot-{app}.png'
    serial = out / f'serial-{app}.log'
    screenshot.unlink(missing_ok=True)
    serial.unlink(missing_ok=True)
    with Popen([
        'qemu-system-x86_64',
        *boot,
        '-accel',
        'tcg' if emulated else 'kvm',
        *(['-cpu', 'max'] if emulated else []),
        '-bios',
        firmware,
        '-display',
        'none',
        '-drive',
        drive if app == 'neothesia' else f'{drive},if=none,id=stick',
        *([] if app == 'neothesia' else usb),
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
            wait_for_serial(f'Started {app}.service'.encode())
            assert b'VFS: Mounted root (squashfs filesystem) readonly' in serial.read_bytes()
            sleep(20)  # seconds for the app to paint
            assert f'Failed to start {app}.service'.encode() not in serial.read_bytes()
            with socket(AF_UNIX) as client:
                client.connect(str(monitor))

                monitor_command(client)
                if emulated:
                    wait_for_frame(client, tmp_path, app)
                monitor_command(client, f'screendump {screenshot} -f png')
                assert screenshot.stat().st_size > 20_000
                if app == 'fallingnotes':
                    wait_for_serial(b'Boot report ready')
                    capture_report_and_song(client, tmp_path, out, emulated=emulated)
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
