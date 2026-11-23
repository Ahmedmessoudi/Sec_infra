# OPNsense IPsec IKEv2 - Guide statique

Ce guide configure le tunnel IPsec IKEv2 entre deux sites utilisant des adresses WAN
statique. Les adresses LAN du laboratoire ne sont pas en DHCP.

## 1. Architecture

```text
Site A : 10.0.3.0/24
Site B : 10.15.15.0/24

Site A WAN : 10.26.14.201
Site B WAN : 10.26.14.202

Passerelle physique : 10.26.14.254
```

Le rôle des composants est :

- IKEv2 : authentifie les deux OPNsense et négocie les clés ;
- ESP : transporte les paquets IPsec chiffrés ;
- UDP 500 : IKE ;
- UDP 4500 : IKE avec NAT-Traversal ;
- Child SA : associe les deux LAN ;
- PSK : secret partagé utilisé pour l'authentification.

## 2. Valeurs communes

Configurez exactement les mêmes valeurs PSK sur les deux machines :

```text
Pre-Shared Key : valeur ipsec_psk dans config.yml
Version : IKEv2
Enchiffrement : AES-256
Hash/PRF : SHA-256
DH group : 14 / modp2048
IKE DPD : 15 secondes
ESP encryption : AES-256
ESP integrity : SHA-256
ESP DH : 14 / modp2048
Mode : Tunnel
Start action : Start
```

La valeur actuelle du projet est :

```text
ChangeThisSharedSecret
```

Pour un laboratoire réel, remplacez cette valeur par un secret personnel
communiquez-le à votre partenaire par un canal sûr.

## 3. Configuration réseau des WAN

### VirtualBox

Configurez OPNsense avec :

```text
Adapter 1 : Bridged Adapter
Adapter 2 : NAT Network
```

### Site A

Dans **Interfaces > [WAN]** :

```text
IPv4 Configuration Type : Static IPv4
IPv4 address : 10.26.14.201
IPv4 prefix : 24
Gateway : 10.26.14.254
Block private networks : désactivé
Block bogon networks : désactivé
```

Dans **Interfaces > [LAN]** :

```text
IPv4 address : 10.0.3.1
IPv4 prefix : 24
DHCP LAN : désactivé
```

### Site B

Dans **Interfaces > [WAN]** :

```text
IPv4 Configuration Type : Static IPv4
IPv4 address : 10.26.14.202
IPv4 prefix : 24
Gateway : 10.26.14.254
Block private networks : désactivé
Block bogon networks : désactivé
```

Dans **Interfaces > [LAN]** :

```text
IPv4 address : 10.15.15.1
IPv4 prefix : 24
DHCP LAN : désactivé
```

N'utilisez pas `10.26.14.254` comme adresse WAN locale. C'est la passerelle
du routeur physique.

### Vérification WAN

Depuis la console OPNsense, option `7) Ping host` :

```text
10.26.14.254
8.8.8.8
```

Depuis le shell OPNsense :

```sh
ifconfig
netstat -rn
ping -c 3 10.26.14.254
ping -c 3 8.8.8.8
```

Si le ping vers `8.8.8.8` échoue, corrigez d'abord l'adresse WAN,
le masque, le gateway ou la route avant de créer IPsec.

## 4. Règles firewall WAN

Ouvrez **Firewall > Rules > WAN** sur chaque OPNsense.

### Règle IKE

Sur le Site A :

```text
Action : Pass
Interface : WAN
Protocol : UDP
Source : 10.26.14.202
Source port : any
Destination : WAN address
Destination port : 500
```

Sur le Site B :

```text
Source : 10.26.14.201
Destination : WAN address
Destination port : 500
```

### Règle IKE NAT-T

Ajoutez une deuxième règle avec le même source/destination :

```text
Protocol : UDP
Destination port : 4500
```

### Règle ESP

```text
Action : Pass
Interface : WAN
Protocol : ESP / IP protocol 50
Source : WAN de l'autre site
Destination : WAN address
```

Pour le Site A :

```text
Source : 10.26.14.202
Destination : 10.26.14.201
```

Pour le Site B :

```text
Source : 10.26.14.201
Destination : 10.26.14.202
```

## 5. Pré-Shared Key

Dans **VPN > IPsec > Pre-Shared Keys**, créez une entrée.

### Site A

```text
Local identifier : site-a
Remote identifier : site-b
Type : PSK
Secret : secret partagé
```

### Site B

```text
Local identifier : site-b
Remote identifier : site-a
Type : PSK
Secret : le même secret partagé
```

La clé PSK ne doit pas être affichée dans l'interface finale à chaque
participant comme un mot de passe public. Elle sert à prouver que les
deux extrémités appartiennent au même laboratoire.

## 6. Connexion IKEv2

Ouvrez **VPN > IPsec > Connections** puis créez une connexion.

### Site A

| Champ | Valeur |
|---|---|
| Name | `site-a-to-site-b` |
| Version | `IKEv2` |
| Local address | `10.26.14.201` |
| Remote address | `10.26.14.202` |
| Local auth | `Pre-Shared Key` |
| Local ID | `site-a` |
| Remote auth | `Pre-Shared Key` |
| Remote ID | `site-b` |
| Proposal | `AES-256 / SHA-256 / modp2048` |
| DPD | activé, 15 secondes |

### Site B

| Champ | Valeur |
|---|---|
| Name | `site-b-to-site-a` |
| Version | `IKEv2` |
| Local address | `10.26.14.202` |
| Remote address | `10.26.14.201` |
| Local auth | `Pre-Shared Key` |
| Local ID | `site-b` |
| Remote auth | `Pre-Shared Key` |
| Remote ID | `site-a` |
| Proposal | `AES-256 / SHA-256 / modp2048` |
| DPD | activé, 15 secondes |

Cliquez sur **Apply** après chaque modification.

## 7. Child SA

Ajoutez une Child SA dans chaque connexion.

### Site A

```text
Name : lan-to-lan
Mode : Tunnel
Local network : 10.0.3.0/24
Remote network : 10.15.15.0/24
ESP proposal : AES-256 / SHA-256 / modp2048
Start action : Start
DPD action : Restart
```

### Site B

```text
Name : lan-to-lan
Mode : Tunnel
Local network : 10.15.15.0/24
Remote network : 10.0.3.0/24
ESP proposal : AES-256 / SHA-256 / modp2048
Start action : Start
DPD action : Restart
```

La Child SA représente la partie réellement chiffrée qui transporte le
trafic entre les LAN.

## 8. NAT sortant inter-sites

Ouvrez **Firewall > NAT > Outbound**.

Sélectionnez **Hybrid outbound NAT** ou **Manual outbound NAT** selon
la version d'OPNsense, puis ajoutez une règle avant les autres règles :

### Site A

```text
Interface : WAN
Source : 10.0.3.0/24
Destination : 10.15.15.0/24
Translation : No NAT
```

### Site B

```text
Interface : WAN
Source : 10.15.15.0/24
Destination : 10.0.3.0/24
Translation : No NAT
```

Conservez la règle automatique LAN vers Internet qui fait masquerade
de votre LAN sortant vers Internet. Ne mettez pas cette règle sur le
trafic inter-LAN.

## 9. Règles firewall IPsec

Ouvrez **Firewall > Rules > IPsec**.

Sur le Site A :

```text
Action : Pass
Interface : IPsec
Protocol : IPv4
Source : 10.15.15.0/24
Destination : 10.0.3.0/24
```

Sur le Site B :

```text
Action : Pass
Interface : IPsec
Protocol : IPv4
Source : 10.0.3.0/24
Destination : 10.15.15.0/24
```

Pour les premiers tests, la destination peut être `any`, puis elle doit
être réduite au LAN local pour limiter les flux autorisés.

## 10. Activer IPsec

Sur les deux OPNsense :

1. Activez IPsec avec l'interrupteur ou l'option disponible en haut de
   **VPN > IPsec > Connections**.
2. Cliquez sur **Apply**.
3. Cliquez sur **Start** pour lancer la connexion.

Ouvrez ensuite **VPN > IPsec > Status Overview**.

La connexion est opérationnelle lorsqu'elle affiche :

```text
State : ESTABLISHED
IKE : IKEv2
Child SA : INSTALLED
Encapsulation : ESP
```

## 11. Vérification depuis les VMs

Depuis PowerShell sur l'hôte Windows :

```powershell
vagrant ssh web -c "ping -c 3 10.0.3.1"
vagrant ssh web -c "ping -c 3 10.15.15.7"
vagrant ssh web -c "curl -i http://10.15.15.100"
vagrant ssh web -c "curl -i http://10.15.15.7"
```

Depuis un terminal Windows, vous pouvez vérifier les adresses locales :

```powershell
vagrant status
```

## 12. Vérification des adresses

| Élément | Site A | Site B |
|---|---|---|
| WAN | `10.26.14.201` | `10.26.14.202` |
| Gateway WAN | `10.26.14.254` | `10.26.14.254` |
| LAN | `10.0.3.0/24` | `10.15.15.0/24` |
| Gateway LAN | `10.0.3.1` | `10.15.15.1` |
| VIP | `10.0.3.100` | `10.15.15.100` |
| Web | `10.0.3.7` | `10.15.15.7` |
| DB | `10.0.3.8` | `10.15.15.8` |
| lb1 | `10.0.3.5` | `10.15.15.10` |
| lb2 | `10.0.3.6` | `10.15.15.11` |
| IKE ID | `site-a` | `site-b` |

## 13. Diagnostic

### L'IKE n'est pas établi

Vérifiez :

- la PSK est identique ;
- les IPsec IDs sont inversés correctement ;
- les adresses WAN locales/distantes sont exactes ;
- UDP 500 et 4500 passent entre les routeurs ;
- ESP est autorisé ;
- les deux WAN peuvent joindre les adresses publiques distantes ;
- aucune adresse privée n'est bloquée en sortie ou entrée.

Depuis OPNsense, testez :

```sh
ping 10.26.14.202
```

Depuis Site A vers Site B.

### Un paquet est établi sans trafic

Vérifiez :

- les Child SA contiennent les bons réseaux ;
- aucun NAT existe entre les LAN ;
- la règle firewall IPsec autorise le bon sens ;
- les routes locales sont présentes ;
- le payload arrivant utilise la bonne interface.

Depuis le Site A :

```powershell
vagrant ssh web -c "ping -c 3 10.15.15.7"
vagrant ssh web -c "traceroute 10.15.15.7"
```

### Le tunnel tombe

Vérifiez :

- DPD est activé ;
- l’adresse WAN distante est correcte ;
- aucun routeur ne bloque UDP 4500 ;
- les deux extrémités utilisent Start action ;
- les propositions IKE et ESP sont compatibles.

## 14. Ordre recommandé

1. Configurez les WAN statiques.
2. Vérifiez Internet depuis chaque OPNsense.
3. Configurez les règles WAN UDP 500/4500 et ESP.
4. Configurez les PSK.
5. Configurez les connexions IKEv2.
6. Configurez les Child SA.
7. Désactivez le NAT inter-LAN.
8. Ajoutez les règles firewall IPsec.
9. Activez les deux tunnels.
10. Vérifiez l'état IKE.
11. Testez le ping inter-sites.
12. Testez HTTP entre les VIP.
