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

### WAN en DHCP lorsque le routeur ou la position change

Vous pouvez activer **IPv4 Configuration Type: DHCP** sur WAN. OPNsense recevra alors
automatiquement une adresse IP et une passerelle depuis le routeur local. Cette modification
ne change pas le LAN :

```text
LAN Site A : 10.0.3.1/24
LAN Site B : 10.15.15.1/24
```

En revanche, l'adresse WAN peut changer. Les anciennes valeurs `10.26.14.201` et
`10.26.14.202` ne doivent donc plus être utilisées comme adresses fixes dans les tests.
La règle Destination NAT qui utilise **WAN address** suit automatiquement l'adresse WAN
actuelle d'OPNsense.

Le tunnel IPsec est différent : si l'adresse WAN d'un site change, la connexion IPsec
configurée avec l'ancienne adresse distante peut ne plus fonctionner. Pour chaque changement,
vérifiez les adresses WAN dans **Interfaces > Overview**, puis mettez à jour les adresses
locales/distantes dans **VPN > IPsec** des deux sites.

Pour des changements fréquents, utilisez plutôt un nom DNS dynamique :

```text
site-a.example-ddns.net
site-b.example-ddns.net
```

Configurez **Services > Dynamic DNS** sur chaque OPNsense, puis utilisez les noms DNS comme
identifiants/adresses des pairs IPsec si votre version d'OPNsense/strongSwan le permet.
Le pair distant doit rester joignable et les ports UDP `500` et `4500` doivent être
transférés/autorisé par le routeur amont. Si les deux sites sont derrière un NAT amont,
activez NAT-T et vérifiez que le routeur ne bloque pas les connexions entrantes.

La valeur `wan_ips` dans `config.yml` est seulement une référence documentaire pour
l'ancienne configuration statique ; elle ne configure pas automatiquement le WAN
d'OPNsense.

### Trouver l'adresse WAN réelle

`10.26.14.254` n'est pas l'adresse WAN d'OPNsense. Dans ce réseau, c'est
normalement l'adresse du routeur physique qui sert de passerelle. Ne configurez pas
cette adresse comme WAN local.

Dans OPNsense, les méthodes suivantes donnent l'adresse du WAN :

1. Ouvrez **Interfaces > Overview** et lisez l'adresse IPv4 de l'interface WAN.
2. Depuis le menu console, choisissez `8) Shell`, puis exécutez :

```sh
ifconfig
```

Cherchez l'adresse IPv4 sur l'interface bridge/physique appelée `em0`, `vtnet0`
ou `igb0`. Avec DHCP, vous pouvez aussi utiliser :

```sh
netstat -rn
```

La route par défaut doit pointer vers la passerelle du routeur. Pour confirmer
la connexion Internet publique, depuis le Shell :

```sh
ping -c 3 8.8.8.8
```

Depuis Windows, vous pouvez aussi ouvrir le DHCP lease du routeur. La réponse
Internet peut masquer l'adresse WAN si la machine est elle-même derrière un routeur
NAT. Dans ce cas, la véritable adresse publique à communiquer peut être différente
de l'adresse DHCP du bridge.

Utilisez ensuite l'adresse WAN réelle dans les règles IPsec et demandez votre partenaire
de faire de même. Pour un test temporaire avec les anciennes adresses fixes,
demandez aussi au partenaire quelle adresse apparaît sur son OPNsense.

### Obtenir un nom DDNS

Un DDNS est utile si le WAN peut changer. Vous avez besoin :

- d'un compte auprès d'un fournisseur DDNS ;
- d'un nom comme `site-a.freeddns.example` ;
- d'un identifiant et/ou d'un mot de passe fourni par le fournisseur ;
- d'un appareil qui met à jour le nom lorsque l'adresse WAN change.

Dans OPNsense :

1. Ouvrez **Services > Dynamic DNS > Settings**.
2. Cliquez sur **+**.
3. Sélectionnez le fournisseur DDNS.
4. Entrez le nom DDNS qui vous a été attribué.
5. Entrez les identifiants du fournisseur.
6. Sélectionnez l'interface WAN.
7. Activez la mise à jour automatique.
8. Vérifiez les logs jusqu'à voir une mise à jour réussie.

Depuis Windows ou OPNsense, vérifiez la résolution avec :

```powershell
nslookup site-a.votre-fournisseur.example
```

Remplacez ce nom par le vrai nom DDNS. La réponse doit être égale à l'adresse WAN
actuelle du site. Configurez ensuite dans le tunnel IPsec :

```text
Local address/peer address: le nom DDNS ou %any, selon l'option disponible
Remote address: nom DDNS du partenaire
Local ID: site-a
Remote ID: site-b
```

Ne confondez pas le nom DDNS avec l'IPsec ID. `site-a` reste un identifiant IKE
de la connexion, alors que le nom DDNS représente l'adresse publique du WAN.

## 4. Redirections Web

Dans votre version d'OPNsense, le menu **Firewall > NAT > Destination NAT** remplace
**Port Forward**. Ouvrez donc **Destination NAT** et créez deux règles sur chaque site.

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

### Configuration requise avant de commencer

Les deux partenaires doivent coordonner ces valeurs exactement :

| Information | Site A | Site B |
|---|---|---|
| LAN local | `10.0.3.0/24` | `10.15.15.0/24` |
| Passerelle LAN | `10.0.3.1` | `10.15.15.1` |
| IPsec ID local | `site-a` | `site-b` |
| IPsec ID distant | `site-b` | `site-a` |
| PSK | Même secret | Même secret |
| WAN local | À obtenir avec la procédure précédente | À obtenir auprès du partenaire |
| WAN distant | Adresse WAN du Site B | Adresse WAN du Site A |

Note importante : `10.26.14.254` est la passerelle du réseau physique dans
votre laboratoire actuel. Ce n'est pas l'adresse WAN d'OPNsense. Si
`10.26.14.254` a été saisi comme adresse WAN ou remote address, corrigez-le.

### Étapes communes sur les deux OPNsense

1. Ouvrez **VPN > IPsec > Connections**.
2. Créez une connexion IKEv2.
3. Configurez les adresses locales/distantes en utilisant l'adresse WAN réelle
   ou un nom DDNS résolu.
4. Configurez les IPsec IDs avec `site-a`/`site-b`.
5. Entrez la même PSK des deux côtés.
6. Ajoutez une Child SA.
7. Configurez les réseaux locaux/distants.
8. Vérifiez les règles WAN UDP `500/4500` et ESP.
9. Vérifiez les règles IPsec pour les deux LAN.
10. Activez IPsec et lancez la connexion.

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

## 9. Signification des protocoles et des règles

### WAN, LAN et NAT Network

- **WAN** est l'interface externe d'OPNsense. Elle utilise le réseau physique bridgé
  (`10.26.14.0/24` dans ce laboratoire) et permet de communiquer avec l'autre site.
- **LAN** est le réseau interne du site. Le LAN du Site A est `10.0.3.0/24` et celui
  du Site B est `10.15.15.0/24`.
- Le **VirtualBox NAT Network** relie OPNsense et les quatre VMs Ubuntu du même site.
  Il ne s'agit pas du NAT sortant d'OPNsense : c'est le réseau virtuel de niveau 2
  utilisé par les VMs.
- L'adresse LAN d'OPNsense (`10.0.3.1` ou `10.15.15.1`) est la passerelle des VMs.

### IKEv2

**IKEv2** (*Internet Key Exchange version 2*) négocie et maintient la sécurité du
tunnel IPsec. Il :

- authentifie les deux OPNsense ;
- vérifie la clé pré-partagée (**PSK**) ;
- négocie les algorithmes de chiffrement ;
- crée les paramètres et les clés de session ;
- surveille la connexion avec DPD (*Dead Peer Detection*).

IKEv2 utilise principalement les ports UDP `500` et `4500`. Le port `4500` est utilisé
notamment lorsque la traversée NAT (**NAT-T**) est nécessaire. C'est pourquoi ces deux
ports doivent être autorisés sur WAN.

### ESP

**ESP** (*Encapsulating Security Payload*) est le protocole IP `50` qui transporte les
données du réseau distant dans le tunnel IPsec. IKEv2 négocie le tunnel, tandis qu'ESP
transporte le trafic chiffré entre les LAN :

```text
Site A LAN 10.0.3.0/24 <-> ESP/IPsec <-> Site B LAN 10.15.15.0/24
```

La règle WAN ESP autorise uniquement le protocole IP `50` provenant de l'adresse WAN
de l'autre OPNsense vers l'adresse WAN locale. Elle est différente d'une règle TCP ou
UDP : ESP n'utilise pas de port.

### Propositions AES-256, SHA-256 et DH14

- **AES-256** chiffre les données du tunnel.
- **SHA-256** vérifie l'intégrité et détecte les modifications des paquets.
- **DH group 14 / modp2048** permet de négocier des clés de session sans envoyer la
  clé secrète directement sur le réseau.
- **PSK** authentifie les deux sites. La même valeur doit être configurée des deux côtés.

Les paramètres IKE servent à protéger la négociation. Les paramètres ESP/Child SA servent
à protéger les données LAN réellement transportées dans le tunnel.

### Child SA et sélecteurs de trafic

La **Child SA** définit quel trafic doit entrer dans le tunnel :

```text
Site A : local 10.0.3.0/24, distant 10.15.15.0/24
Site B : local 10.15.15.0/24, distant 10.0.3.0/24
```

Ces réseaux sont appelés des *traffic selectors*. Ils empêchent d'envoyer tout le
trafic Internet dans le tunnel et limitent IPsec au trafic inter-sites.

### Destination NAT et redirection de ports

**Destination NAT** modifie la destination d'une connexion entrante. Les règles HTTP et
HTTPS transforment :

```text
10.26.14.201:80  -> 10.0.3.100:80
10.26.14.201:443 -> 10.0.3.100:443
```

Le client utilise donc l'adresse WAN, mais le service est fourni par le VIP Keepalived.
L'option **Register rule** crée automatiquement la règle firewall WAN correspondante ;
Destination NAT seul ne suffit pas si le firewall bloque la connexion.

### VIP, Keepalived et HAProxy

- Le **VIP** (`10.0.3.100` ou `10.15.15.100`) est une adresse virtuelle partagée entre
  `lb1` et `lb2`.
- **Keepalived** détermine quel load balancer possède le VIP. Si `lb1` tombe, `lb2`
  reprend automatiquement l'adresse.
- **HAProxy** reçoit les connexions sur le VIP et les distribue vers les services Web
  et MySQL configurés.

Cette séparation permet à OPNsense de rediriger vers une seule adresse stable même si
le load balancer actif change.

### Règles LAN et IPsec

- La règle **LAN → any** permet aux VMs locales d'accéder à Internet et au réseau
  distant.
- La règle **IPsec** autorise le trafic qui arrive du tunnel vers le LAN local.
- Les règles WAN UDP `500/4500` autorisent la négociation IKEv2.
- La règle WAN ESP autorise le transport des paquets IPsec.
- Les règles WAN TCP `80/443` autorisent les connexions destinées aux redirections Web.

Les règles sont nécessaires car chaque interface OPNsense possède sa propre politique de
filtrage. Autoriser IKEv2 ne suffit pas à autoriser les données ESP, et autoriser ESP ne
suffit pas à autoriser les connexions Web.

### Pourquoi aucun NAT entre les LAN

Le trafic inter-sites doit rester adressé avec les IP originales :

```text
10.0.3.7 -> 10.15.15.7
```

Si ce trafic était masqué, le site distant ne verrait plus l'adresse source réelle et
les règles IPsec ainsi que le diagnostic réseau deviendraient moins clairs. Le NAT est
donc réservé au trafic local qui sort vers Internet.

## 10. Vérification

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

## 10. Dépannage du WebGUI

Si `https://localhost:8443` ne répond pas alors que le tunnel SSH est ouvert, vérifiez
le service directement dans la console VirtualBox d'OPNsense :

1. Choisissez `8) Shell`.
2. Affichez les ports WebGUI en écoute :

```sh
sockstat -4 -l | grep -E ':(443|8443)'
```

3. Redémarrez le WebGUI :

```sh
configctl webgui restart
```

4. Vérifiez à nouveau les ports :

```sh
sockstat -4 -l | grep -E ':(443|8443)'
```

Le port affiché est le port réel du WebGUI. Depuis PowerShell Windows, utilisez le même
port côté distant. Par exemple, si OPNsense écoute sur `8443` :

```powershell
vagrant ssh web -- -L 8443:10.0.3.1:8443
```

Si OPNsense écoute sur `443` :

```powershell
vagrant ssh web -- -L 8443:10.0.3.1:443
```

Dans les deux cas, l'adresse du navigateur reste :

```text
https://localhost:8443
```

Si aucun port n'est affiché, sélectionnez dans la console OPNsense `11) Reload all
services`, attendez quelques secondes, puis répétez la vérification. Vérifiez également
dans **System > Settings > Administration** que le WebGUI est activé et utilise HTTPS.

## 11. Tester le site et le basculement HAProxy

L'adresse WAN peut ne pas être joignable depuis le même PC lorsque le réseau bridgé ou
le routeur physique bloque le retour local. Pour tester le site depuis le navigateur
Windows, créez un tunnel vers le VIP à travers la VM `web` :

```powershell
vagrant ssh web -- -N -L 8080:10.0.3.100:80
```

Ouvrez ensuite :

```text
http://localhost:8080/health
```

Pour tester HTTPS vers le VIP :

```powershell
vagrant ssh web -- -N -L 8444:10.0.3.100:443
```

Ouvrez `https://localhost:8444/health` et acceptez l'avertissement du certificat.

Avant le basculement, vérifiez que le VIP est sur `lb1` :

```powershell
vagrant ssh lb1 -c "ip -4 addr show enp0s8"
vagrant ssh lb2 -c "ip -4 addr show enp0s8"
```

Arrêtez temporairement Keepalived sur `lb1` :

```powershell
vagrant ssh lb1 -c "sudo systemctl stop keepalived"
```

Après quelques secondes, le VIP `10.0.3.100` doit apparaître sur `lb2`. Testez la
continuité :

```powershell
vagrant ssh web -c "curl -i http://10.0.3.100/health"
```

Le résultat attendu est `HTTP/1.1 200 OK` avec le contenu `ok`.

Pour restaurer le fonctionnement normal :

```powershell
vagrant ssh lb1 -c "sudo systemctl start keepalived"
```

Avec la priorité actuelle, `lb1` doit reprendre le VIP. Ne stoppez pas HAProxy et
Keepalived simultanément si vous voulez tester uniquement la haute disponibilité
Keepalived.

### Tester l'arrêt de HAProxy uniquement

Le contrôle Keepalived utilise `pgrep -x haproxy`. Il détecte donc l'arrêt du service
HAProxy sans arrêter Keepalived :

```powershell
vagrant ssh lb1 -c "sudo systemctl stop haproxy"
```

Attendez environ 5 secondes, puis vérifiez :

```powershell
vagrant ssh lb1 -c "ip -4 addr show enp0s8"
vagrant ssh lb2 -c "ip -4 addr show enp0s8"
vagrant ssh web -c "curl -i http://10.0.3.100/health"
```

Le VIP doit quitter `lb1`, apparaître sur `lb2`, et le test doit retourner `HTTP 200`
avec `ok`. Pour restaurer `lb1` :

```powershell
vagrant ssh lb1 -c "sudo systemctl start haproxy"
```

Le VIP revient ensuite sur `lb1`, car sa priorité normale (`150`) est supérieure à
celle de `lb2` (`100`).
