# R800TEST

What a real R800 (MSX turbo R) does with some undocumented instructions, compared with the Z80 of the same machine.

Written for [openMSX issue #2378](https://github.com/openMSX/openMSX/issues/2378).

## Files

| File | What it is |
|---|---|
| `r800test.asm` | Source, version 1.2b. Assemble with `pasmo r800test.asm R800TEST.COM`. Comments are in Spanish; the header lists the inputs and the memory map |
| `R800TEST.COM` | The binary that was run on both machines (MSX-DOS 1, 2 or Nextor) |
| `GT12.TXT` | Output on a real Panasonic FS-A1GT, 12 Dec 2026 |
| `ST12.TXT` | Output on a real Panasonic FS-A1ST, same day. Byte-identical to `GT12.TXT` |
| `openmsx_a1gt_12.txt` | Output of the same binary on openMSX, FS-A1GT machine |
| `LEEME.txt` | Instructions and how to read the output (Spanish) |

## What it does

- **Part 1:** 26 single instructions, each run once with the Z80 and once with the R800 (ROM mode, switched with `CHGCPU`). It prints memory, registers, flags and any byte changed in `1000h-87FFh` that should not have changed (`EXTRA`).
- **Part 2 (sweep):** all 256 values of `op` in `DD CB 05 op` and `FD CB 05 op`, first on the Z80 and then on the R800. Each R800 result is classified against the Z80 one:

| Mark | Meaning |
|---|---|
| `Z` | Same as the Z80 |
| `z` | Same except bits 3 and 5 of F |
| `.` | Nothing changed from the inputs |
| `!` | Wrote to memory outside its target |
| `?` | Anything else |

Only the instruction under test runs on the CPU under test; everything else runs on the original CPU.

## Running it

Use a test disk with no data you care about: some of these instructions could write anywhere. Type `MODE 40` first, run `R800TEST` and answer `S` to save `R800TEST.TXT`.

## Not measured

Cycle counts, other displacement values than `05h`, and other register values than the ones in the source header.

## License

MIT, see `LICENSE`.