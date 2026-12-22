# XLX_AllInOne

Automated installer for the XLX multiprotocol reflector (xlxd 2.7) on Debian-based systems, with a dashboard, an optional Echo Test server and a user manager.

> **Work in progress.** Tested so far on Ubuntu 24.04 with a simulated systemd and simulated radios. Do not run it on a production reflector yet.

## Status

| Part | State |
| --- | --- |
| xlxd 2.7.2, configured through `/xlxd/xlxd.ini` | Included |
| Dark theme dashboard | Included |
| Echo Test on module E (optional) | Included |
| User manager | Included |
| Software transcoder (optional), no AMBE dongle needed | Included, not tested on air yet |

## Installation

Use a clean server. You need a domain name pointing to it if you want HTTPS.

```bash
sudo apt install git
cd /opt
sudo git clone https://github.com/PP5PK/XLX_AllInOne.git
cd XLX_AllInOne
sudo bash installer.sh
```

The installer asks its questions first and shows a summary before changing anything. Type `X` at any prompt to cancel.

## Configuration

Reflector settings are in `/xlxd/xlxd.ini`, readable by root only. Each setting in the file says whether it needs a restart:

```bash
sudo systemctl restart xlxd
```

The number of modules is the exception: it is set when xlxd is compiled.

## Software transcoder

With the transcoder installed, D-Star, DMR, YSF, NXDN, M17 and P25 stations on a module hear each other. It is `ambed` with the [SoftAMBE](https://github.com/PP5PK/SoftAMBE) vocoder in place of DVSI hardware.

| Path | How | Added delay |
| --- | --- | --- |
| D-Star to and from DMR, YSF, NXDN | Voice parameters converted directly | None |
| M17 and P25 to D-Star, DMR, YSF, NXDN | Through PCM | 60 to 80 ms |
| Any mode to M17 and P25 | Through PCM | None |

Settings are in `/ambed/ambed.ini`. Gain and AGC changes apply within 3 minutes, from the next transmission:

- `PCM_TO_DMR` and `PCM_TO_DSTAR` set how loud other modes sound on DMR/YSF and on D-Star radios.
- `DIRECT_TRANSCODING=0` sends D-Star and DMR through PCM too, adding the bandpass filter and the delay.
- `SOFT_STREAMS` is how many stations can talk at the same time. Needs a restart.

After each transmission `journalctl -u ambed` shows its audio levels.

AMBE and AMBE+2 are DVSI technologies. Check the patent situation in your country before enabling the transcoder.

## Echo Test

With Echo Test installed, xlxd listens on the server's own IPv4 address instead of `0.0.0.0`, because both use UDP port 10002. If that address changes, update `LISTEN_IP` in `xlxd.ini`.

## File locations

| Path | Contents |
| --- | --- |
| `/opt/XLX_AllInOne/` | This repository, with the downloaded sources in `src/` |
| `/xlxd/` | `xlxd`, `xlxecho`, `xlxd.ini`, whitelist, blacklist, interlink, terminal, DMR IDs |
| `/ambed/` | `ambed` and `ambed.ini`, if the transcoder is installed |
| `/xlxd/users_db/` | User database, its tools and the user manager |
| `/var/www/html/xlxd/` | Dashboard |
| `/var/log/` | `xlx.log`, `xlxecho.log`, `update_XLX_db.log`, and the `xlxd.pid` and `xlxd.xml` files xlxd keeps there |
| `/var/log/xlx_allinone/` | Installer and uninstaller logs |
| `/etc/systemd/system/` | Service units |

`/xlxd` is the standard xlxd folder, so tools made for other XLX installations work unchanged.

## Source versions

xlxd, Echo Test and the dashboard are installed from fixed, tested commits, set at the top of `installer.sh`. The changes in [patches/](patches/README.md) are made for those commits. To try another commit, tag or branch of xlxd:

```bash
sudo env XLXREP_REF=master bash installer.sh
```

## User manager

See [docs/REFLECTOR_USER_MANAGER.md](docs/REFLECTOR_USER_MANAGER.md).

## Uninstall

```bash
cd /opt/XLX_AllInOne
sudo bash scripts/uninstaller.sh
```

## Credits

- xlxd: Jean-Luc Deltombe LX3JL and Luc Engelmann LX1IQ, [LX3JL/xlxd](https://github.com/LX3JL/xlxd)
- SoftAMBE vocoder (xombe): x0rro, [x0rro/xombe](https://github.com/x0rro/xombe)
- Installer and dashboard: Daniel K., [PP5PK](https://pp5pk.net)

## License

[The Unlicense](LICENSE). The software it installs keeps its own licenses.
