# Compiling and programming the DE1-SoC from a Mac

Quartus is x86-64 only and has no macOS build, so on an Apple Silicon Mac it runs
inside a Linux VM (UTM). This is the whole path from a clean VM to a programmed
board, written down so nobody has to rediscover it.

**Measured on an M5 Mac, UTM + Ubuntu, Quartus 18.1 Lite:** a full compile of the
scoring/display slice takes **~45 seconds**. It is not slow. Iterate freely.

---

## 0. One-time VM setup

UTM must use the **QEMU** backend, not Apple Virtualization. Apple's backend
cannot pass USB devices through, so the board could never be programmed.
Check under VM settings → System.

Install what you need inside the VM:

```sh
sudo apt update
sudo apt install -y git python3 usbutils
```

- `git` — moving code between the Mac and the VM
- `python3` — runs `scripts/compile_fpga.py`
- `usbutils` — provides `lsusb`, needed to confirm the USB-Blaster arrived

If `apt update` fails, the VM has no network: UTM → VM settings → Network →
**Shared Network (NAT)**, then restart the VM.

---

## 1. Get the code into the VM

Git is the transfer mechanism. **Push from the Mac first** — the VM can only see
what has been pushed.

```sh
# --- on the Mac ---
git add -A
git commit -m "..."
git push
```

```sh
# --- in the VM, first time only ---
git clone https://github.com/shizzy6/MTRX3700-Assignment-1.git
cd MTRX3700-Assignment-1
git checkout <your-branch>
```

```sh
# --- in the VM, every time after ---
cd ~/Desktop/MTRX3700-Assignment-1
git pull
```

GitHub no longer accepts account passwords over HTTPS. When git asks:

- **Username:** your GitHub username
- **Password:** a **Personal Access Token**, not your password
  (github.com → Settings → Developer settings → Personal access tokens →
  Tokens (classic) → scope `repo`)

`git config --global credential.helper store` saves it so you only paste it once.
That writes it in plain text to `~/.git-credentials` — fine in a private VM,
never on a shared lab machine.

> ### ⚠️ The mistake that costs the most time
> **`git clone` leaves you on `main`, not your branch.** If you forget the
> `checkout`, Quartus compiles whatever `main`'s `demo.qsf` points at — which
> may be the scaffold blinky rather than your design, and it compiles
> *successfully*, so nothing looks wrong.
>
> **Always check the compile log lists your files:**
> ```
> Info (12127): Elaborating entity "<your top level>" for the top level hierarchy
> ```
> If that names a module you did not expect, stop and check `git branch`.

---

## 2. Plug in the board and pass USB through

1. Power on the DE1-SoC. Use the USB port labelled **USB Blaster** — the one
   nearest the power jack, *not* UART or OTG.
2. In the **UTM toolbar** while the VM runs, click the **USB icon**.
3. Attach the **Altera USB-Blaster** device.

Confirm inside the VM:

```sh
lsusb | grep 09fb
```

`09fb` is Altera's vendor ID. The DE1-SoC carries a USB-Blaster **II**, so
expect `09fb:6010`. Nothing listed means the passthrough did not happen — check
the UTM backend (section 0).

---

## 3. udev rules — the step that blocks everyone

By default only root may talk to the USB-Blaster, but Quartus runs as you.
Symptom: the Programmer opens fine and the hardware dropdown is empty.

```sh
sudo nano /etc/udev/rules.d/51-usbblaster.rules
```

```
# Altera USB-Blaster
SUBSYSTEM=="usb", ATTR{idVendor}=="09fb", ATTR{idProduct}=="6001", MODE="0666"
SUBSYSTEM=="usb", ATTR{idVendor}=="09fb", ATTR{idProduct}=="6002", MODE="0666"
SUBSYSTEM=="usb", ATTR{idVendor}=="09fb", ATTR{idProduct}=="6003", MODE="0666"
# Altera USB-Blaster II  <-- the DE1-SoC
SUBSYSTEM=="usb", ATTR{idVendor}=="09fb", ATTR{idProduct}=="6010", MODE="0666"
SUBSYSTEM=="usb", ATTR{idVendor}=="09fb", ATTR{idProduct}=="6810", MODE="0666"
```

Save, then reload and restart the JTAG daemon:

```sh
sudo udevadm control --reload-rules
sudo udevadm trigger
killall jtagd 2>/dev/null
jtagconfig
```

**`jtagconfig` is the go/no-go test.** Success:

```
1) DE-SoC [3-3]
  4BA00477   SOCVHPS
  02D120DD   5CSE(BA5|MA5)/5CSTFD5D5/..
```

Two devices: `SOCVHPS` is the ARM processor, the `5CSE...` line is the FPGA.
**Do not start a compile until you see both.**

<details>
<summary>If <code>jtagconfig</code> complains about <code>libudev.so.0</code></summary>

Quartus 18.1 wants an old library name that modern Ubuntu no longer ships.
Symlink it:

```sh
sudo ln -s /lib/x86_64-linux-gnu/libudev.so.1 /lib/x86_64-linux-gnu/libudev.so.0
killall jtagd
jtagconfig
```
</details>

<details>
<summary>If it says <code>No JTAG hardware available</code></summary>

Usually the daemon was killed and has not restarted. Just run `jtagconfig` again
— it starts `jtagd` on demand. Otherwise re-check `lsusb`.
</details>

---

## 4. Compile

```sh
cd ~/Desktop/MTRX3700-Assignment-1/home
python3 scripts/compile_fpga.py
```

**Check three things in the output:**

1. `Elaborating entity "<expected top level>"` — the right design (see the
   warning in section 1)
2. Every source file you expect appears in a `Found 1 design units` line
3. `Quartus Prime Full Compilation was successful. 0 errors`

Roughly 200 warnings is normal and expected — mostly pin assignments for board
I/O this design does not use. `compile_fpga.py` filters the known-harmless ones
and prints a summary; anything it *does* show you is worth reading. See the
Quartus warnings section of the top-level `README.md`.

Resource numbers land in `output_files/demo.fit.rpt`:

```sh
head -40 output_files/demo.fit.rpt
```

The bitstream is `output_files/demo.sof`.

---

## 5. Program the board

```sh
quartus_pgm -m jtag -o "p;output_files/demo.sof@2"
```

**`@2` matters.** Device 1 in the JTAG chain is the ARM HPS; device 2 is the
FPGA. Without it you try to program the processor and it fails.

<details>
<summary>GUI equivalent</summary>

`quartus demo.qpf &` → **Tools → Programmer** → **Hardware Setup** → select
`DE-SoC` → tick **Program/Configure** on the `5CSEMA5` row (the *second* one) →
**Start**.
</details>

`.sof` is volatile — it is lost when the board loses power. Just re-run the
command. (A `.pof` writes to flash and survives, but is not needed here.)

---

## 6. Board quirks worth knowing

**KEY0 is unreliable in its top-right corner.** Observed on our board during
bring-up: KEY0 frequently fails to register when pressed near the top-right,
while KEY1–KEY3 respond every time. Almost certainly mechanical wear rather than
a design fault — the debouncer treats all four keys identically.

**Press KEY0 towards its bottom-left corner.** Worth telling whoever drives the
demo, because a missed press reads to a marker as a missed note.

If a key seems dead, check the LED that mirrors it before suspecting the RTL.

---

## 7. Licence expiry

Quartus Lite runs on a 30-day evaluation for compilation support. The banner
near the top of every compile tells you what is left:

```
Info (292036): ... You have N days remaining (until <date>) ...
```

**Check this before the demo.** If it expires you cannot rebuild the `.sof`, and
the submission checklist requires the final one.

---

## 8. Housekeeping

Never commit `db/`, `incremental_db/` or `output_files/` — they are large and
regenerated on every compile. The repo `.gitignore` already excludes them.

The **one exception** is the final `.sof`, which the submission checklist
requires. Because `*.sof` is ignored, force it in when the time comes:

```sh
git add -f home/output_files/demo.sof
```

If you switched `TOP_LEVEL_ENTITY` or enabled extra files in `demo.qsf` to test
something, **change them back before committing**. A `.qsf` pointing at a test
harness will silently build the wrong design for the next person.
