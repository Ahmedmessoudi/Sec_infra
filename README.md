# Two-site IPsec lab, Windows host — one site per PC

Vagrant project that builds **one** site of the architecture on your Windows PC: 4 Ubuntu 22.04 VMs (no GUI).
The OPNsense firewall is created by you ([OPNSENSE.md](OPNSENSE.md)). Run it with `site: "A"`; your mate runs the same
project with `site: "B"`.

```
 clients ──80/443──► OPNsense ──VIP──► lb1 (Keepalived MASTER + HAProxy) ─┐
 (real network)         │              lb2 (Keepalived BACKUP + HAProxy) ─┼─► web (Nginx+PHP) ─► db (MySQL)
                        └── IPsec IKEv2/ESP ──► other site's OPNsense
```

 Final network architecture: each OPNsense has a bridged WAN and a VirtualBox NAT Network LAN.
 Site A uses `10.0.3.0/24` (`10.0.3.1` gateway, VIP `10.0.3.100`) and Site B uses
 `10.15.15.0/24` (`10.15.15.1` gateway, VIP `10.15.15.100`). The site-to-site IPsec tunnel
 carries LAN-to-LAN traffic without NAT; Internet traffic is masqueraded only on the local WAN.

 > The supplied architecture image labels Site A as `10.0.2.0/24`, but this implementation uses
 > `10.0.3.0/24`. Use the values in `config.yml`, not the image, when configuring OPNsense.

| VM   | Role                          | Site A      | Site B       | RAM    |
|------|-------------------------------|-------------|--------------|--------|
| (you)| OPNsense, made by hand        | 10.0.3.1    | 10.15.15.1   | ~1 GB  |
| lb1  | Keepalived MASTER + HAProxy   | 10.0.3.5    | 10.15.15.10  | 256 MB |
| lb2  | Keepalived BACKUP + HAProxy   | 10.0.3.6    | 10.15.15.11  | 256 MB |
| web  | Nginx + PHP-FPM demo app      | 10.0.3.7    | 10.15.15.7   | 384 MB |
| db   | MySQL 8                       | 10.0.3.8    | 10.15.15.8   | 512 MB |
| VIP  | Keepalived virtual IP         | 10.0.3.100  | 10.15.15.100 |        |

## How it works on Windows

Ansible cannot run on Windows, so **it runs inside each VM**: Vagrant uploads the `ansible/` folder over SSH
(no shared folder, no VirtualBox Guest Additions needed), then `scripts/guest-provision.sh` installs `ansible-core`
in that VM and applies the playbook to the VM itself. Each VM only runs the part meant for it (db, web or lb).
You do **not** need Ansible, WSL, Python or OpenSSL on your PC.

## Requirements (on your PC)

- [VirtualBox](https://www.virtualbox.org/) ≥ 7.0 and [Vagrant](https://developer.hashicorp.com/vagrant/install) ≥ 2.2.19. That is all.
- Use **PowerShell** or Windows Terminal, in the project folder.
- Internet access (box download, then `apt` and `pip` inside the VMs).
- About 3 GB of free RAM with the OPNsense VM.
- If Hyper-V / WSL2 / Windows Sandbox are enabled, VirtualBox still works but runs slower; if VMs hang at boot,
  disable the "Windows Hypervisor Platform" feature or Hyper-V.

## Setup

1. Edit `config.yml`: `site: "A"` on one PC, `"B"` on the other. Keep the remaining
   shared lab settings consistent. OPNsense WAN addresses are obtained by DHCP; use
   DHCP reservations on the upstream routers when stable IPsec peer addresses are needed.
2. Create and configure the OPNsense VM following **[OPNSENSE.md](OPNSENSE.md)** (interfaces first, the rest through its web UI).
3. `vagrant up` in the project folder. The first run downloads the Ubuntu box and installs everything, several minutes
   per VM. Re-run Ansible at any time with `vagrant provision` (or `vagrant provision web` for one VM).

> Do not leave `vagrant up` and OPNsense half-configured for long: at the end of provisioning, each VM gets OPNsense's
> LAN address as default route. Later `vagrant provision` runs reach the internet through OPNsense, so its WAN must work by then.

## Check it works (PowerShell)

```powershell
# Web path, from a machine that can reach the OPNsense WAN (use its current DHCP lease)
$wan = "CURRENT_OPNSENSE_WAN_IP"
curl.exe "http://$wan/"               # shows web host, MySQL host, visit count
curl.exe -k "https://$wan/"

# Tunnel: in the OPNsense web UI, VPN > IPsec > Status Overview

# Inter-site traffic, no NAT (site A example)
vagrant ssh web -c "ping -c3 10.15.15.7"
vagrant ssh web -c "curl -s http://10.15.15.100"        # the other site's VIP, through the tunnel

# Keepalived failover
vagrant ssh lb1 -c "ip -4 a | grep 10.0.3.100"           # VIP lives on lb1
vagrant halt lb1                                         # then curl again: lb2 answers
vagrant up lb1                                           # VIP moves back (higher priority)
```

HAProxy stats (from inside the LAN): `http://<lb ip>:8404/stats`.

## If something fails

```powershell
vagrant ssh db -c "tail -n 60 /var/log/cloud-init-output.log"   # not Ansible, but boot problems
vagrant provision db                                            # re-run: it is idempotent
vagrant ssh lb1 -c "sudo systemctl status haproxy keepalived --no-pager"
vagrant ssh lb1 -c "sudo journalctl -u keepalived -n 30 --no-pager"
```

- **`vagrant up` stops with an SSH/network error on Windows**: run it again, VirtualBox sometimes needs a second try on the first boot.
- **Ansible run fails**: the full Ansible output is shown by Vagrant; send me the failing `TASK [...]` block.
- **Out of memory** (`Killed` in the log): raise that VM's value in `vm_memory`, then `vagrant halt` and `vagrant up`.
  Every VM already gets a 256 MB swap file.
- **Files saved with Windows line endings (CRLF)** are handled: the guest script converts them before use.
  Keep `.gitattributes` if you put the project in git.
- **Start over**: `vagrant destroy -f`.

## Design notes

- **Space**: `linked_clone` shares one base disk between the VMs; packages are installed without extras, unneeded
  services are disabled, the apt cache is cleaned. Each VM also holds `ansible-core` (about 60 MB) and a 256 MB swap file.
- **RAM**: values live in `config.yml` (`vm_memory`).
- Site A uses the pre-created VirtualBox NAT Network `lan-site-a` on `10.0.3.0/24`, with DHCP disabled.
- `db_via_haproxy: true` makes the web app connect to `VIP:3306`, which HAProxy forwards to MySQL (the crossing
  arrows in the slide). Set it to `false` to connect directly.
- `lb1` and `lb2` each generate their own self-signed HTTPS certificate, so after a failover the browser sees a different
  (equally untrusted) certificate. Use `curl.exe -k` or accept the warning.
- Differences from the Linux/macOS version: no Ansible on the host, no Ubuntu-gateway option, certificate generated per
  balancer instead of once on the host, a swap file, and one Ansible run per VM instead of one run for all.
