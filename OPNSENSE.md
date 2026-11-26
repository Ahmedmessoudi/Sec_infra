# OPNsense Configuration README

Vagrant builds the four Ubuntu VMs. You create the OPNsense VM by hand, then connect it to the
same VirtualBox NAT Network as the Ubuntu machines. This guide assumes OPNsense 24.x or
newer; menu names can differ slightly between releases.

For the current project configuration, `config.yml` contains `site: "A"`, so use the Site A
values below. Site B uses the second column.

## Values for your site

| Setting                     | Site A                | Site B                |
|-----------------------------|-----------------------|-----------------------|
| VirtualBox NAT Network     | `lan-site-a`          | `lan-site-b`          |
| LAN address                 | `10.0.3.1/24`         | `10.15.15.1/24`       |
| LAN subnet                  | `10.0.3.0/24`         | `10.15.15.0/24`       |
| Keepalived VIP              | `10.0.3.100`          | `10.15.15.100`        |
| WAN address                 | `wan_ips.A` (config)  | `wan_ips.B` (config)  |
| IPsec local / remote ID     | `site-a` / `site-b`   | `site-b` / `site-a`   |

The pre-shared key is `ipsec_psk` from `config.yml` (same on both sides).

## Site A quick reference

Use these values for the OPNsense VM when `site: "A"` is selected:

| Item | Value |
|------|-------|
| WAN interface | VirtualBox Adapter 1, Bridged Adapter |
| WAN address | `10.26.14.201/24` |
| WAN gateway | `10.26.14.254` |
| LAN interface | VirtualBox Adapter 2, NAT Network `lan-site-a` |
| LAN address | `10.0.3.1/24` |
| LAN subnet | `10.0.3.0/24` |
| Load-balancer VIP | `10.0.3.100` |
| lb1 / lb2 | `10.0.3.5` / `10.0.3.6` |
| web / db | `10.0.3.7` / `10.0.3.8` |

Do not configure OPNsense LAN as `10.26.14.254`. That address belongs to the physical
network router. The `10.26.14.0/24` network is the WAN-side physical network; the Ubuntu
lab network is `10.0.3.0/24`.

## 1. Create the VM in VirtualBox

- Type BSD / FreeBSD (64-bit), 1 vCPU, **1 GB RAM** is a realistic minimum, disk 8-10 GB (dynamic).
  Use the OPNsense `dvd` ISO (or the nano image) from opnsense.org, and install it (`installer` / `opnsense`).
- Adapter 1: **Bridged Adapter** on the physical card that is connected to the network you share with your mate
  (this is WAN). On Windows pick it in the *Name* list (e.g. "Intel(R) Ethernet Connection ..."); Ethernet is much
  more reliable than Wi-Fi for bridging. *Advanced → Promiscuous Mode*: **Allow All**.
- Adapter 2: **NAT Network**, name exactly `lan-site-a` or `lan-site-b` (this is LAN).
- Do not use the NAT adapter, OPNsense does not need it.
- Create the NAT Network before starting OPNsense or Vagrant. Use the same subnet as the table and
  disable its DHCP server; the Ubuntu VMs have static addresses.

## 2. Interfaces (console menu, option 1 and 2)

- Assign WAN = first adapter (usually `em0` or `vtnet0`), LAN = second.
- LAN: static IPv4 from the table, **no DHCP server**.
- WAN: static IPv4 from `wan_ips`, same prefix as your physical network. Set your real router as upstream gateway
  (so OPNsense and the LAN VMs can reach the internet; needed for `apt` during provisioning).
- On the console, choose **1) Assign interfaces** and assign the two detected interfaces:
  Adapter 1 to WAN and Adapter 2 to LAN. Then choose **2) Set interface IP address** and set
  the LAN address to `10.0.3.1` with a `/24` prefix. Do not enable the LAN DHCP server.
- Configure the WAN static address in the web UI as `10.26.14.201/24` and use
  `10.26.14.254` as the upstream gateway. The WAN address must be unused.
- The web UI (default login `root` / `opnsense`) is reachable on the LAN address, but your PC is not on that
  internal network. The current GUI listens on HTTP port 80. After `vagrant up`, tunnel through a LAN VM and open
  <http://localhost:8080>: `vagrant ssh web -- -N -L 8080:10.0.3.1:80` (site B: `10.15.15.1:80`). Leave that
  PowerShell window open while you configure. (Alternative: temporarily add a second adapter to the OPNsense VM,
  or use the VirtualBox console.)

## 3. Access the OPNsense web interface

From PowerShell on the Windows host, in the project directory, create an SSH tunnel through the
`web` VM:

```powershell
vagrant ssh web -- -N -L 8080:10.0.3.1:80
```

Keep that terminal open and browse to `http://localhost:8080`. For Site B, use
`-L 8080:10.15.15.1:80` instead. The current WebGUI uses HTTP; configure HTTPS and restrict its listen interface
to LAN before making the GUI reachable from untrusted networks.

Do not run the `-L` option inside the Ubuntu VM. If you are already inside `web`, type `exit`
first and run the complete command from Windows PowerShell.

## 4. WAN interface

*Interfaces → [WAN]*: **untick "Block private networks" and "Block bogon networks"**. Your WAN is a private
`10.26.14.0/24` network in this lab, and the other site's gateway lives on the same physical network;
otherwise it may be blocked.

Verify under *Interfaces → [WAN]*:

- IPv4 configuration type: **Static IPv4**
- Site A address: `10.26.14.201/24`; Site B address: `10.26.14.202/24`
- Upstream gateway: `10.26.14.254`

## 5. Port forward (80/443 → VIP) — *Firewall → NAT → Destination NAT*

Selon la version d'OPNsense, **Destination NAT** peut être affiché à la place de
**Port Forward**. Il s'agit du même type de redirection.

Add two port-forward entries:

- Interface: WAN, Protocol: TCP
- Destination: **WAN address**
- Destination port: HTTP (80) for the first rule and HTTPS (443) for the second
- Redirect target IP: the VIP from the table (`10.0.3.100` on Site A, `10.15.15.100` on Site B)
- Redirect target port: the same port as the destination
- Filter rule association: *Add associated filter rule*

Apply the changes, then verify that the associated WAN rules exist under *Firewall → Rules → WAN*.

## 6. Outbound NAT, none between the LANs — *Firewall → NAT → Outbound*

- Mode: *Hybrid outbound NAT*.
- Add a rule **above** the automatic ones: Interface WAN, Source = your LAN subnet, Destination = the **other** site's
  subnet, **Do not NAT** ticked.
- Keep the automatic LAN → WAN rule so the LAN VMs can reach the internet.

## 7. IPsec — *VPN → IPsec*

In *Pre-Shared Keys*, create one entry with:

- Local identifier: `site-a` (or `site-b`)
- Remote identifier: the other site's identifier
- Key: the value of `ipsec_psk` in `config.yml`
- Type: PSK

*Connections* → add:

| Field                | Value                                                            |
|----------------------|------------------------------------------------------------------|
| Version              | IKEv2                                                            |
| Local addresses      | your WAN address                                                 |
| Remote addresses     | the other gateway's WAN address                                  |
| Proposals            | AES-256, SHA-256, DH group 14 (modp2048)                         |
| Local authentication | Pre-Shared Key, ID = your identifier                             |
| Remote authentication| Pre-Shared Key, ID = the other identifier                        |
| Keep alive / DPD     | on (delay about 15 s)                                            |

*Children* of that connection: mode **tunnel**, local network = your LAN subnet, remote network = the other LAN
subnet, ESP proposals AES-256 / SHA-256, start action **Start** (so it comes up by itself).
Tick **Enable IPsec** (top of the Connections page) and apply.

## 8. Firewall rules

Create or verify these rules on both OPNsense firewalls:

### WAN rules

Under *Firewall → Rules → WAN*:

1. Pass IPv4 UDP from the other OPNsense WAN address to **WAN address**, destination ports
   `500` and `4500` (one rule with a port alias is fine).
2. Pass IPv4 **ESP** (IP protocol 50) from the other OPNsense WAN address to **WAN address**.
3. Keep the two automatically associated port-forward rules for TCP `80` and `443`.

If the WAN is on a private network, keep **Block private networks** and **Block bogon networks**
disabled as described above.

### IPsec rules

Under *Firewall → Rules → IPsec*:

1. Pass IPv4 from the other LAN subnet to the local LAN subnet.
2. For initial testing, destination can be **any**; restrict it to the local LAN subnet afterward.

### LAN rules

Under *Firewall → Rules → LAN*:

1. Keep the default **LAN net → any** pass rule.
2. Do not add NAT between the two LAN subnets.

### Outbound NAT

Under *Firewall → NAT → Outbound*, use **Hybrid outbound NAT** and add a rule above the
automatic rules:

- Interface: WAN
- Source: local LAN subnet
- Destination: other LAN subnet
- Translation: **Do not NAT** (or exclude this destination from the automatic masquerade rule,
  depending on the OPNsense version)

Keep the automatic local LAN-to-Internet masquerade rule.

## 9. Order of operations

1. Create the OPNsense VM, boot it, and do step 2's console part (interfaces and addresses).
2. `vagrant up`. The 4 Ubuntu VMs download packages through their own Vagrant NAT adapter, so this works even
   before OPNsense is configured. At the very end each VM gets OPNsense's LAN address as its default route.
3. Open the web UI through the SSH tunnel (step 2) and do steps 3-7.
4. When both sides are up, check *VPN → IPsec → Status Overview*, then from `web`: `ping 10.15.15.7` (site A).

Later `vagrant provision` runs use OPNsense as the way out to the internet, so its WAN needs a working upstream
gateway by then.

## 10. Verification checklist

From the OPNsense console, use **7) Ping host** to test the physical router (normally
`10.26.14.254`) and then a public address such as `8.8.8.8`.

From PowerShell, confirm the VMs are running:

```powershell
vagrant status
```

Open the OPNsense web UI through an SSH tunnel:

```powershell
vagrant ssh web -- -N -L 8080:10.0.3.1:80
```

Leave that terminal open and browse to <http://localhost:8080>. Then test the LAN and the
application path:

```powershell
vagrant ssh web -c "ping -c 3 10.0.3.1"
vagrant ssh web -c "curl -i http://10.0.3.100/health"
curl.exe -i http://10.26.14.201/health
curl.exe -k -i https://10.26.14.201/health
```

The health endpoint should return `HTTP 200` and `ok`. Check *VPN → IPsec → Status Overview*
for an established tunnel, then test the remote site's web address from a LAN VM.

## Troubleshooting

- If the web UI is unreachable, verify that OPNsense LAN is `10.0.3.1/24` and Adapter 2 is
  attached to the NAT Network named `lan-site-a`.
- If OPNsense cannot reach the Internet, verify the bridged adapter, WAN address, upstream
  gateway, and that private/bogon blocking is disabled on WAN.
- If the Ubuntu VMs lose Internet access after provisioning, confirm the OPNsense WAN gateway
  works before running `vagrant provision` again.
- If IPsec does not establish, verify both WAN addresses, identifiers, PSK, UDP 500/4500,
  ESP rules, and matching local/remote child subnets.
