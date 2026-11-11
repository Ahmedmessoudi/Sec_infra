# Guide de configuration OPNsense

Ce guide correspond à la configuration actuelle du projet `ipsec-site-lab`.

> L'image d'architecture indique `10.0.2.0/24` pour le Site A, mais ce projet utilise
> `10.0.3.0/24`. Il faut suivre les adresses de `config.yml`.

## 1. Architecture finale

Chaque site possède :

- un WAN OPNsense connecté en **Bridged Adapter** ;
- un LAN connecté à un **VirtualBox NAT Network** ;
- un tunnel IPsec IKEv2 entre les deux OPNsense ;
- deux load balancers HAProxy + Keepalived ;
- un serveur Web ;
- un serveur MySQL.

### Site A

| Élément | Adresse |
|---|---|
| NAT Network | `lan-site-a` |
| LAN OPNsense | `10.0.3.1/24` |
| lb1 | `10.0.3.5` |
| lb2 | `10.0.3.6` |
| Web | `10.0.3.7` |
| MySQL | `10.0.3.8` |
| VIP Keepalived | `10.0.3.100` |
| WAN OPNsense | `10.26.14.201/24` |

### Site B

| Élément | Adresse |
|---|---|
| NAT Network | `lan-site-b` |
| LAN OPNsense | `10.15.15.1/24` |
| lb1 | `10.15.15.10` |
| lb2 | `10.15.15.11` |
| Web | `10.15.15.7` |
| MySQL | `10.15.15.8` |
| VIP Keepalived | `10.15.15.100` |
| WAN OPNsense | `10.26.14.202/24` |

Le routeur physique est `10.26.14.254`.

## 2. Accéder à l'interface Web OPNsense

Depuis **PowerShell Windows**, dans le dossier du projet :

```powershell
vagrant ssh web -- -L 8443:10.0.3.1:8443
```

Gardez cette fenêtre ouverte, puis ouvrez dans le navigateur :

```text
https://localhost:8443
```

Pour le Site B, utilisez :

```powershell
vagrant ssh web -- -L 8443:10.15.15.1:8443
```

Acceptez l'avertissement du certificat. Ne lancez pas l'option `-L` à l'intérieur de
la VM Ubuntu.

## 3. Interfaces OPNsense

Dans **Interfaces > Assignments** :

| Interface OPNsense | VirtualBox |
|---|---|
| WAN | Adapter 1, Bridged Adapter |
| LAN | Adapter 2, NAT Network |

Le NAT Network doit être créé avant le démarrage des VMs :

```text
Site A : lan-site-a, 10.0.3.0/24, DHCP désactivé
Site B : lan-site-b, 10.15.15.0/24, DHCP désactivé
```

Dans **Interfaces > LAN** :

```text
Site A : 10.0.3.1/24
Site B : 10.15.15.1/24
DHCP : désactivé
```

Dans **Interfaces > WAN** :

```text
Site A : 10.26.14.201/24
Site B : 10.26.14.202/24
Gateway : 10.26.14.254
```

Désactivez **Block private networks** et **Block bogon networks**, car le WAN de ce
laboratoire utilise un réseau privé.

## 4. Redirections Web

Dans **Firewall > NAT > Port Forward**, créez deux règles sur chaque site.

### Règle HTTP

```text
Interface              : WAN
Protocol               : TCP
Destination            : WAN address
Destination port       : 80
Redirect target IP     : VIP locale
Redirect target port   : 80
Filter rule association: Add associated filter rule
```

### Règle HTTPS

Utilisez la même configuration avec :

```text
Destination port       : 443
Redirect target port   : 443
```

Adresses VIP :

```text
Site A : 10.0.3.100
Site B : 10.15.15.100
```

Le chemin est :

```text
Client -> WAN OPNsense -> VIP -> HAProxy -> Nginx/PHP -> MySQL
```

## 5. Règles WAN pour IPsec

Dans **Firewall > Rules > WAN**, ajoutez ou vérifiez :

### IKEv2

```text
Action       : Pass
Protocol     : UDP
Source       : WAN de l'autre OPNsense
Destination  : WAN address
Destination ports: 500 et 4500
```

### ESP

```text
Action       : Pass
Protocol     : ESP (IP protocol 50)
Source       : WAN de l'autre OPNsense
Destination  : WAN address
```

Pour le Site A, le WAN distant est `10.26.14.202`.
Pour le Site B, le WAN distant est `10.26.14.201`.

Conservez également les règles WAN automatiquement créées pour les redirections TCP
80 et 443.

## 6. Tunnel IPsec IKEv2

Dans **VPN > IPsec**, activez IPsec et créez une connexion IKEv2.

### Site A

```text
Local address : 10.26.14.201
Remote address: 10.26.14.202
Local ID      : site-a
Remote ID     : site-b
```

### Site B

```text
Local address : 10.26.14.202
Remote address: 10.26.14.201
Local ID      : site-b
Remote ID     : site-a
```

Paramètres communs :

```text
Authentification : Pre-Shared Key
PSK              : valeur de ipsec_psk dans config.yml
Version          : IKEv2
Proposition IKE  : AES-256 / SHA-256 / DH group 14
DPD              : activé, environ 15 secondes
```

### Child SA

Site A :

```text
Local network : 10.0.3.0/24
Remote network: 10.15.15.0/24
Mode          : Tunnel
ESP           : AES-256 / SHA-256
Start action  : Start
```

Site B : inversez les réseaux local et distant.

## 7. Règles IPsec

Dans **Firewall > Rules > IPsec**, sur le Site A :

```text
Action      : Pass
Protocol    : IPv4 any
Source      : 10.15.15.0/24
Destination : 10.0.3.0/24
```

Sur le Site B :

```text
Source      : 10.0.3.0/24
Destination : 10.15.15.0/24
```

Pour les premiers tests, la destination peut être `any`, puis être limitée au LAN
local.

## 8. NAT sortant

Dans **Firewall > NAT > Outbound** :

1. Sélectionnez **Hybrid outbound NAT**.
2. Ajoutez une règle placée avant les règles automatiques.
3. Configurez :

```text
Interface   : WAN
Source      : LAN local
Destination : LAN distant
Translation : Do not NAT
```

Ne faites jamais de masquerade entre :

```text
10.0.3.0/24 <-> 10.15.15.0/24
```

Conservez la règle automatique de masquerade du LAN local vers Internet.

## 9. Vérification

Depuis PowerShell :

```powershell
vagrant status
```

Depuis la VM Web du Site A :

```powershell
vagrant ssh web -c "ping -c 3 10.0.3.1"
vagrant ssh web -c "curl -i http://10.0.3.100/health"
```

Vérifiez ensuite dans **VPN > IPsec > Status Overview** que le tunnel est établi.

Test inter-sites depuis le Site A :

```powershell
vagrant ssh web -c "ping -c 3 10.15.15.7"
vagrant ssh web -c "curl -s http://10.15.15.100"
```

Résultat attendu :

```text
HTTP 200
ok
```
