# The menu and its safety rules

The image boots straight to U-Boot's menu. On its own it never writes the phone's storage and starts
nothing found on it: UEFI variables stay in memory, capsule updates are off, fastboot can't run
U-Boot commands, U-Boot doesn't start UFS (that writes device settings; no `preboot` scan and no
capsule support, whose start-up code probes UFS; `scsi scan` at the serial console still does), and
the menu has no USB mass storage or fastboot entry and boots nothing from the phone
(`build/u-boot/`). Its one boot entry, "Linux shell", starts only the kernel packed in the image,
only when picked, and that Linux mounts none of the phone's storage.

The menu works with the phone's keys alone: Volume Up and Down move, Power picks. Its first page is
for someone holding the phone:

- **LineageOS**: restarts the phone (`reset`). U-Boot writes no reboot reason and no `misc` message,
  so ABL starts the active slot as on any start, unless a reboot reason the PMIC still holds says
  otherwise. Qualcomm's ABL clears that reason once it has read it, where its reset-reason protocol
  is new enough. On a KB2005 on 2026-12-07, this entry and a plain power-on after a restart to
  recovery both started LineageOS.
- **Linux shell**: the kernel packed in the image, below.
- **Power off**.
- **Tools**: a second page with "Back", "Enable serial console gadget", "U-Boot shell (serial
  console)", "Board info", "Dump environment", "Dump clocks" and "Dump bootargs".

Every entry that returns shows the menu again, so the phone never sits at U-Boot's prompt, where its
keys can't type (they send only Enter and the arrow keys). "Enable serial console gadget" waits up
to 20 seconds for a computer on USB (U-Boot patch 0003; U-Boot alone waits for ever), then says
whether one answered. Unplugging the cable with the console on leaves the menu answering the keys,
and the console comes back when the cable does (patches 0004 and 0005). With 0003 and 0004 alone,
U-Boot froze at the next redraw, seen on a KB2005 on 2026-12-07; unpatched U-Boot freezing too is
read from its source, not seen. 0005's fix was seen working there the same day. "U-Boot shell" opens
the prompt only once that console really started, and the prompt goes back to the menu after 60
seconds without a command; at the console, `setenv bootretry -1` keeps it. No key held at start runs
anything before the menu. U-Boot always lists an "Exit" entry last; here it shows the menu again.
Nothing in the menu picks by itself, times out into an OS or remembers a choice: remembering would
mean writing to the phone. The pages live in U-Boot's environment in memory only
(`build/u-boot/osier-phone.env`).

No key exits the Linux shell. During a trial, type `poweroff` over USB and
[undo the trial](../README.md#undo-the-trial). Avoid both `reboot` and the **LineageOS** menu
entry until the trial is over. Both restart the phone with the trial slot active and its `dtbo`
missing. After installation you can use `poweroff` or `reboot` over USB.

On a KB2005 on 2026-12-07, holding Power and Volume Up together reset U-Boot twice from
installed recovery, once at the prompt and once at a frozen menu. Power alone and Power with
Volume Down had no visible effect at the prompt. The reset remains untested during a trial and
under Linux.

Commands typed at U-Boot's serial console can still write, as they can in any U-Boot. Only someone
with the phone plugged into a computer can reach that console, and with the bootloader unlocked
fastboot already lets them erase anything. Osier's rule is that nothing changes unless a person asks
for it (decided 2026-12-07). [milestones.md](milestones.md) records the runs on a phone.

## Changing the menu or its safety settings

The menu and its safety settings sit in four places, which change together in one commit:

- `build/u-boot/osier-phone.env`: the environment, the menu's pages and every command they run;
- `build/u-boot/check-env.sh`: the exact values the build expects for that environment, kept apart
  from it so an edit to the environment alone fails the build;
- `build/u-boot/osier.config`: U-Boot's config fragment;
- `build/build-in-container.sh`: its own list of the safety lines that fragment must leave in
  U-Boot's final `.config`, for the same reason.

A change to what the menu shows or does also changes the user guide in `README.md`.
