# HP OMEN desktop lighting: how it was worked out

Machine: HP OMEN 16L Gaming Desktop TG03 (board `8D31`, AMI BIOS F.13,
2026-04-10). OpenRGB 1.1 finds no controller for the case/fan lighting, and
there is no HP lighting device on USB.

## Where the lighting lives

The DSDT's HP WMI device (`\_SB.WMID`, GUID `5FB7F034-2C63-45E9-BE91-3D44E2C707E4`)
exposes method `WMAA`, which dispatches HP BIOS commands (`HWMC`). Command
`0x20009` — the lighting command OMEN laptops use for their keyboards — is
handed to SMM with `WSMI(0x20009, type, in-size, out-size)`, for these types:

| Type | In | Out | Laptop meaning | On this desktop |
|-----:|---:|----:|----------------|-----------------|
| 1 | 0 | 4 | lighting supported | `03 xx 00 00` |
| 2 / 3 | – / 128 | 128 / – | read / write zone colours | write accepted, nothing stored, no effect |
| 4 / 5 | – / 4 | 4 / – | read / write on-off | accepts 1–100, stored, no visible effect |
| 6 / 7 | 1 / 128 | 128 / – | read / write animation table | **drives the case/fan LEDs** |
| 0x0A | 4 | 4 | unknown | not explored |

Other HP command groups seen: `0x20008` is CPU power/thermal limits, and the
second WMI device (`WMPS`) is a stub.

## Request format

`WMAA(0, mid, buffer)`; `mid` selects the reply size (1: none, 2: 4 bytes,
3: 128 bytes). The input buffer (144 bytes):

    "SECU"   command (u32 LE)   type (u32 LE)   data size (u32 LE)   data[128]

The reply: `"PASS"` (or `"FAIL"`), return code (u32 LE), then data. Return
codes seen: 0 ok, 1 unsupported value (e.g. effect), 5 invalid value.

## The lighting table (types 6 / 7, index 0)

Only index 0 exists (`get-anim` 1–255 fail with 5). Only the first 17 bytes
are stored:

| Byte | Meaning |
|-----:|---------|
| 0 | zone — only 0 accepted |
| 1 | effect: 1 static. 0 and 3 are accepted but showed no animation; others fail with 1 |
| 2 | accepts any value; no visible effect found |
| 3 | `0x0a` by default (speed?); no visible effect with static |
| 4 | number of colours, 1–16 (0 rejected; only 4 are kept) |
| 5–16 | up to four RGB triples |

`omen-light set-color RRGGBB` writes `00 01 00 0a 01 RR GG BB` and zeros.
Colour `000000` turns the lights off. The LEDs look nearly full brightness at
low values (`0x4D` looked bright), so the widget dims with a gamma curve.

Tests were checked by eye on the machine; for example red, green and black
(off) all showed as expected.

## Reading full tables

Stock `acpi_call` returns only about 41 bytes of a reply, so 128-byte reads
show `TRUNCATED`. `tools/patch-acpi-call.sh` rebuilds it with a 1 KiB buffer.
The widget does not need this.

## Open questions

- Whether any effect (byte 1 = 0 or 3, or byte 2 / byte 3 values) animates.
- What type 0x0A does.
- Whether other OMEN desktops (25L/40L/45L) use the same table.
