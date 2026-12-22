# Patches

Applied by `installer.sh` on top of the pinned commits, only when the software transcoder is installed.

| Patch | Applied to | What it does |
| --- | --- | --- |
| `softambe-gain.patch` | [SoftAMBE](https://github.com/PP5PK/SoftAMBE) | Adds `xombe_xc_set_gain()`, a level change inside the direct D-Star/DMR conversion |
| `xlx_reflector-softambe.patch` | [XLX_Reflector](https://github.com/PP5PK/XLX_Reflector) | Adds the software vocoder to `ambed`, building without the FTDI library, and the `[Vocoder]` settings in `ambed.ini`. In `xlxd`, measures the transcoder delay per packet, so M17 and P25 frames are not lost after a network gap |

When a pinned commit in `installer.sh` changes, check that the patches still apply:

```bash
git -C src/xlxd apply --check ../../patches/xlx_reflector-softambe.patch
```
