# -*- mode: ruby -*-
# One site (A or B) of the two-site IPsec lab: the 4 Ubuntu VMs.
# The OPNsense VM is created by hand (OPNSENSE.md).
#
# WINDOWS HOST: Ansible cannot run on Windows, so it runs INSIDE each VM. Vagrant uploads the
# playbook (plain file upload over SSH, no shared folder / guest additions needed), then
# scripts/guest-provision.sh installs ansible-core in the VM and applies that VM's role to itself.
require "yaml"

Vagrant.require_version ">= 2.2.19"

CFG  = YAML.load_file(File.join(__dir__, "config.yml"))
SITE = CFG["site"].to_s.upcase
abort "config.yml: 'site' must be A or B" unless %w[A B].include?(SITE)

NET = CFG["sites"][SITE]

# VM name => Ansible group (the playbook targets the groups lb / web / db)
VM_GROUPS = { "db" => "db", "web" => "web", "lb1" => "lb", "lb2" => "lb" }.freeze
MACHINES = %w[db web lb1 lb2].freeze

Vagrant.configure("2") do |config|
  config.vm.box = CFG["box"]
  config.vm.box_check_update = false
  config.vm.synced_folder ".", "/vagrant"#, disabled: true # not needed, files are uploaded instead

  MACHINES.each do |name|
    config.vm.define name do |node|
      node.vm.hostname = "site-#{SITE.downcase}-#{name}"

      node.vm.provider "virtualbox" do |vb|
        vb.name         = "site#{SITE}-#{name}"
        vb.memory       = CFG["vm_memory"][name]
        vb.cpus         = 1
        vb.linked_clone = true # all VMs share one base disk -> minimal disk usage
        vb.check_guest_additions = false
        # Adapter 1 is Vagrant's NAT interface for SSH and initial package access.
        # Adapter 2 joins the pre-created VirtualBox NAT Network used as the lab LAN.
        vb.customize ["modifyvm", :id, "--nic2", "natnetwork"]
        vb.customize ["modifyvm", :id, "--nat-network2", "lan-site-#{SITE.downcase}"]
        # VirtualBox's default NAT range is 10.0.2.0/24 and would collide with the lab LAN.
        vb.customize ["modifyvm", :id, "--natnet1", "10.100.0.0/24"]
        # Do not write a console log file into the project folder.
        vb.customize ["modifyvm", :id, "--uartmode1", "disconnected"]
      end

      # 1) Upload the Ansible project into the VM (re-done on every `vagrant provision`).
      node.vm.provision "upload-ansible", type: "file",
                        source: "ansible", destination: "/vagrant/lab/ansible"
      node.vm.provision "upload-config", type: "file",
                        source: "config.yml", destination: "/vagrant/lab/config.yml"
      node.vm.provision "upload-ansible-cfg", type: "file",
                        source: "ansible.cfg", destination: "/vagrant/lab/ansible.cfg"
      node.vm.provision "upload-script", type: "file",
                        source: "scripts/guest-provision.sh", destination: "/vagrant/lab/guest-provision.sh"

      # 2) Run Ansible inside the VM. Pass names through the environment so the script
      # does not depend on positional arguments being preserved by the shell provisioner.
      node.vm.provision "ansible-in-vm", type: "shell", privileged: true,
                        inline: "tr -d '\\r' < /vagrant/lab/guest-provision.sh | VAGRANT_VM_NAME=#{name} VAGRANT_ANSIBLE_GROUP=#{VM_GROUPS[name]} VAGRANT_LAN_IP=#{NET[name]} bash -s"
    end
  end
end
