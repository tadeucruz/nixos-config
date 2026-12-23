{
  config,
  pkgs,
  username,
  ...
}:
let
  # Debian stable (trixie) generic cloud image, provisioned on first boot via
  # a NoCloud seed ISO. Hermes Agent installs natively inside the VM (official
  # install script) so the agent's shell access is isolated from omega.
  debianImage = pkgs.fetchurl {
    url = "https://cloud.debian.org/images/cloud/trixie/latest/debian-13-genericcloud-amd64.qcow2";
    sha512 = "95353a3ba8480eb3560ccbb6cff82738d9d0fb066cc30fff9ce8d6978468f8cb82d5b935b8f150d3f481f33dba62be6b2236e7a79111e33569762269867a2e42";
  };

  userData = ''
    #cloud-config
    users:
      - name: ${username}
        groups: [sudo]
        shell: /bin/bash
        sudo: ["ALL=(ALL) NOPASSWD:ALL"]
        ssh_authorized_keys:
          - ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIB/cjwPFM4oVlrqYLY5LxeExIc/qPOH+AQzlPMeV+s9l
    runcmd:
      - apt-get update
      - apt-get install -y git qemu-guest-agent
      - systemctl enable --now qemu-guest-agent
  '';

  metaData = ''
    instance-id: hermes-vm
    local-hostname: hermes
  '';

  # NoCloud with no network-config leaves the NIC unconfigured on Debian
  # (cloud-init writes ENI, no default DHCP); pin the MAC so the match is
  # deterministic across re-define
  networkConfig = ''
    network:
      version: 2
      ethernets:
        lan:
          match:
            macaddress: "52:54:00:12:34:56"
          dhcp4: true
  '';
in
{
  assertions = [
    {
      assertion = config.virtualisation.libvirtd.enable;
      message = "modules/services/hermes-agent.nix requires modules/server/libvirt.nix (virtualisation.libvirtd.enable)";
    }
  ];

  environment.etc."cloud-init/user-data".text = userData;
  environment.etc."cloud-init/meta-data".text = metaData;
  environment.etc."cloud-init/network-config".text = networkConfig;

  environment.etc."libvirt/qemu/hermes.xml".text = ''
    <domain type='kvm'>
      <name>hermes</name>
      <uuid>89910c88-59c2-4008-bde7-f74e5caf3ee8</uuid>
      <memory unit='GiB'>4</memory>
      <vcpu>4</vcpu>
      <cpu mode='host-passthrough'/>
      <os firmware='efi'>
        <type arch='x86_64'>hvm</type>
      </os>
      <features>
        <acpi/>
        <apic/>
      </features>
      <devices>
        <disk type='file' device='disk'>
          <driver name='qemu' type='qcow2'/>
          <source file='/var/lib/libvirt/images/hermes.qcow2'/>
          <target dev='vda' bus='virtio'/>
          <boot order='1'/>
        </disk>
        <disk type='file' device='cdrom'>
          <driver name='qemu' type='raw'/>
          <source file='/var/lib/libvirt/images/hermes-seed.iso'/>
          <target dev='sdb' bus='sata'/>
          <readonly/>
        </disk>
        <interface type='bridge'>
          <mac address='52:54:00:12:34:56'/>
          <source bridge='br0'/>
          <model type='virtio'/>
        </interface>
        <channel type='unix'>
          <source mode='bind'/>
          <target type='virtio' name='org.qemu.guest_agent.0'/>
        </channel>
        <serial type='pty'>
          <target port='0'/>
        </serial>
        <console>
          <target port='0'/>
        </console>
        <video>
          <model type='virtio'/>
        </video>
      </devices>
    </domain>
  '';

  systemd.services.hermes-vm = {
    description = "Set up hermes VM image, cloud-init seed, and libvirt domain";
    wantedBy = [ "multi-user.target" ];
    after = [ "libvirtd.service" ];
    requires = [ "libvirtd.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      set -eu
      mkdir -p /var/lib/libvirt/images
      image=/var/lib/libvirt/images/hermes.qcow2
      if [ ! -f "$image" ]; then
        cp ${debianImage} "$image"
      fi
      state=$(${pkgs.libvirt}/bin/virsh domstate hermes 2>/dev/null || echo missing)
      if [ "$state" = "running" ]; then
        # running domain holds the qcow2 write lock; resize via libvirt instead
        ${pkgs.libvirt}/bin/virsh blockresize hermes vda 50G
      else
        ${pkgs.qemu}/bin/qemu-img resize "$image" 50G
      fi
      chmod 0644 "$image"
      chown qemu-libvirtd:qemu-libvirtd "$image"
      seed=/var/lib/libvirt/images/hermes-seed.iso
      # /etc/cloud-init/* are symlinks into /etc/static; without -f xorriso
      # copies the symlink itself and cloud-init rejects the seed as invalid
      ${pkgs.xorriso}/bin/xorriso -as mkisofs -quiet -f -o "$seed" -V CIDATA -r -J \
        /etc/cloud-init/user-data /etc/cloud-init/meta-data /etc/cloud-init/network-config
      chown qemu-libvirtd:qemu-libvirtd "$seed"
      ${pkgs.libvirt}/bin/virsh define /etc/libvirt/qemu/hermes.xml
      ${pkgs.libvirt}/bin/virsh autostart hermes
      # autostart only fires on libvirtd boot; a domain defined while libvirtd
      # is already running stays shut off until started explicitly
      if [ "$state" != "running" ]; then
        ${pkgs.libvirt}/bin/virsh start hermes
      fi
    '';
  };
}
