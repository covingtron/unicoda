# Unicoda

Render musical notes on a staff with Unicode ♪ and CSS.

```bash
uv pip install unicoda
```

## Christmas live USB

Run `mise build --build-arg EDITION=christmas` to create `out/disk.img` for x86-64 UEFI.
The twelve carols match piano stickers across octaves and both hands. C is red, D orange,
E charcoal, F teal, G sky blue, A indigo and B pink. Accidentals follow the printed letter.

Plain `mise build` keeps the standard repertoire.

Keep the stick connected until shutdown. The NVIDIA desktop loads files on demand.
From the opening menu, press Tab then Enter for the boot report, or use F8. Press Esc to
return. Tab twice reaches the first carol. Menu time estimates the
first rendered frame with song cards, measured from kernel start. The report
merges journal messages, process starts and stick reads into one timeline, then keeps the
longest waits. A busy stick suggests slow reads; an idle one suggests slow software. It
appears once the menu stops reading. The events around a wait may be unrelated to its cause.

Falling Notes opens with twelve carols. Press → to play O Holy Night, then use ← and → to
change songs. Neothesia opens the same set from the stick's `songs/` folder.

### Beginner piano

Each carol has one verse with its refrain where applicable. The right hand plays the tune
at or above middle C. The left hand plays one bass note per full bar. Keep your left pinky
on C below middle C and your thumb on G. Neither hand needs to play chords.

Start with “The First Noel.” Falling Notes runs in Listen mode. Use ↓ and ↑ to adjust
the speed and Space to pause while you follow each hand.
Letters name each note and piano key. Lines trace every white key toward the horizon,
brighter at each C.

The [Open Hymnal Project](https://openhymnal.org/genindex.html) marks the source
settings for these beginner arrangements as public domain.
For each linked score, the original MIDI is at `/Midi/<same basename>.mid`.

1. [O Holy Night](https://openhymnal.org/Lyrics/O_Holy_Night-Cantique_de_Noel-Minuit_Chretiens.html)
2. [Silent Night](https://openhymnal.org/Lyrics/Silent_Night-Stille_Nacht.html)
3. [Joy to the World](https://openhymnal.org/Lyrics/Joy_To_The_World-Antioch.html)
4. [Angels We Have Heard on High](https://openhymnal.org/Lyrics/Angels_We_Have_Heard_On_High-Gloria.html)
5. [Away in a Manger](https://openhymnal.org/Lyrics/Away_In_A_Manger-Mueller.html)
6. [God Rest Ye Merry, Gentlemen](https://openhymnal.org/Lyrics/God_Rest_Ye_Merry_Gentlemen-God_Rest_Ye_Merry_Gentlemen.html)
7. [Hark! The Herald Angels Sing](https://openhymnal.org/Lyrics/Hark_The_Herald_Angels_Sing-Mendelssohn.html)
8. [It Came Upon a Midnight Clear](https://openhymnal.org/Lyrics/It_Came_Upon_A_Midnight_Clear-Carol.html)
9. [O Come, All Ye Faithful](https://openhymnal.org/Lyrics/O_Come_All_Ye_Faithful-Adeste_Fideles-Portugese_Hymn.html)
10. [O Little Town of Bethlehem](https://openhymnal.org/Lyrics/O_Little_Town_Of_Bethlehem-St_Louis.html)
11. [The First Noel](https://openhymnal.org/Lyrics/The_First_Noel-The_First_Noel.html)
12. [What Child Is This?](https://openhymnal.org/Lyrics/What_Child_Is_This-Greensleeves.html)

### Boot options

Use the generic UEFI USB entry and hold Space to show the systemd-boot menu. Press E on
Falling Notes or Neothesia and append `console=ttyS0,115200 console=tty0 printk.devkmsg=on`
for one boot with serial logs. Press Enter to boot. The default skips the menu and serial port.
The unsigned image requires Secure Boot off.

The kernel in `kernel/` mounts the second partition directly by PARTUUID. The system and the
EFI songs volume stay read-only. Temporary files, application state and the piano user's home
live in RAM. The GTX 1080 driver loads after mounting root so it can read its firmware.

### Test the USB image

After building, run `mise test` on a KVM host with QEMU, OVMF and objcopy installed.
Without KVM, run `mise qemu-tcg` to boot both apps in a Docker container. For the Christmas
image use `EDITION=christmas mise qemu-tcg`. Append `-- -k fallingnotes` to test just the menu
and boot report. Screenshots and serial logs go to `out/`. Software emulation can take several
minutes and its timings depend on the host.
