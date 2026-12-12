"""Boot out/disk.img from mise build and check each kiosk app reaches the screen."""

from os import environ
from pathlib import Path
from shutil import which
from socket import AF_UNIX, socket
from subprocess import Popen, check_call
from time import monotonic, sleep

from pytest import mark, skip


@mark.parametrize('app', ('fallingnotes', 'neothesia'))
def test_image_boots_to_kiosk(app: str, tmp_path: Path) -> None:
    """Save the screenshot and serial log beside the image for debugging."""
    out = Path('out')
    firmware = Path('/usr/share/ovmf/OVMF.fd')
    if not (out / 'disk.img').exists():
        skip('mise build makes out/disk.img')
    if not (
        Path('/dev/kvm').exists()
        and firmware.exists()
        and which('objcopy')
        and which('qemu-system-x86_64')
    ):
        skip('needs KVM, OVMF, objcopy, and QEMU')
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

        def wait_for_serial(text: bytes) -> None:
            deadline_seconds = monotonic() + 300
            while not serial.exists() or text not in serial.read_bytes():
                assert qemu.poll() is None, 'QEMU exited'
                assert monotonic() < deadline_seconds, f'serial never logged {text!r}'
                sleep(1)

        try:
            wait_for_serial(started)
            sleep(20)  # seconds for the app to paint
            with socket(AF_UNIX) as client:
                client.connect(str(monitor))

                def read_prompt() -> None:
                    """Wait for the human monitor to prompt, on connect and after each command."""
                    received = b''
                    while b'(qemu)' not in received:
                        received += client.recv(4096)

                read_prompt()
                client.sendall(f'screendump {screenshot} -f png\n'.encode())
                read_prompt()
                if app == 'neothesia':
                    # Right arrow plays the next song on the stick
                    client.sendall(b'sendkey right\n')
                    read_prompt()
                    wait_for_serial(
                        b'02-silent-night.mid'
                        if environ.get('EDITION') == 'christmas'
                        else b'beethoven-fur-elise.mid'
                    )
                # Ctrl+Alt+F2 should switch to the journal on tty2
                client.sendall(b'sendkey ctrl-alt-f2\n')
                read_prompt()
                sleep(3)
                client.sendall(f'screendump {out / f"screenshot-{app}-tty2.png"} -f png\n'.encode())
                read_prompt()
        finally:
            qemu.kill()
    # A black screen compresses to a few kilobytes
    assert screenshot.stat().st_size > 20_000
