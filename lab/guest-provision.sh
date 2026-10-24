#!/bin/bash
# Runs INSIDE each Ubuntu VM (as root, started by the Vagrantfile).
# Installs ansible-core and applies the playbook to this VM only.
#   usage: guest-provision.sh [<vm name: db|web|lb1|lb2> <ansible group: db|web|lb>]
set -euo pipefail

# Vagrant supplies these as environment variables. Positional arguments remain supported
# for manual runs and older Vagrantfiles.
VM="${1:-${VAGRANT_VM_NAME:-}}"
GROUP="${2:-${VAGRANT_ANSIBLE_GROUP:-}}"

# If the script is run without arguments, infer the VM from the hostname set by Vagrant
# (for example, site-a-db) and derive the matching Ansible group.
if [[ -z "$VM" ]]; then
    VM="$(hostname | sed -E 's/^site-[ab]-(db|web|lb1|lb2)$/\1/')"
fi
if [[ -z "$GROUP" ]]; then
    case "$VM" in
        db) GROUP=db ;;
        web) GROUP=web ;;
        lb1|lb2) GROUP=lb ;;
    esac
fi

case "$VM" in
    db|web|lb1|lb2) ;;
    *) echo "ERROR: unable to determine VM name (expected db, web, lb1 or lb2)" >&2; exit 2 ;;
esac
case "$GROUP" in
    db|web|lb) ;;
    *) echo "ERROR: invalid Ansible group '$GROUP' (expected db, web or lb)" >&2; exit 2 ;;
esac

SRC=/vagrant/lab    # uploaded by Vagrant
DST=/opt/lab        # working copy used for the run
export DEBIAN_FRONTEND=noninteractive
APT="apt-get -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confold -y"

echo "==> [$VM] preparing Ansible project"
# Windows editors may save CRLF line endings; Jinja templates, YAML and shell want LF.
find "$SRC" -type f -exec sed -i 's/\r$//' {} +
rm -rf "$DST"
mkdir -p "$DST"
cp -a "$SRC/ansible" "$SRC/config.yml" "$SRC/ansible.cfg" "$DST/"

# A small swap file: these VMs have only 256-512 MB of RAM and Ansible + apt can briefly spike.
if ! swapon --show | grep -q .; then
    echo "==> [$VM] creating a 256 MB swap file"
    fallocate -l 256M /swapfile
    chmod 600 /swapfile
    mkswap /swapfile >/dev/null
    swapon /swapfile
    grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

if ! command -v ansible-playbook >/dev/null 2>&1; then
    echo "==> [$VM] installing ansible-core (pip)"
    $APT update -qq
    $APT install --no-install-recommends python3-pip python3-apt >/dev/null
    # System python (not a venv): Ansible's apt module needs the python3-apt package.
    pip3 install --no-cache-dir --disable-pip-version-check "ansible-core>=2.14,<2.17"
fi

# One-host inventory: this VM, in its group, talking to itself.
printf '[%s]\n%s ansible_connection=local ansible_python_interpreter=/usr/bin/python3\n' \
    "$GROUP" "$VM" > "$DST/inventory.ini"

echo "==> [$VM] running the playbook"
cd "$DST"
export ANSIBLE_CONFIG="$DST/ansible.cfg" ANSIBLE_FORCE_COLOR=0 PYTHONUNBUFFERED=1
ansible-playbook -i inventory.ini ansible/playbook.yml
echo "==> [$VM] done"
