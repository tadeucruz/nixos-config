{
  config,
  pkgs,
  lib,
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

  # Same keys that grant SSH access to omega (modules/users/ssh-keys.nix).
  sshKeys = config.users.users.${username}.openssh.authorizedKeys.keys;

  userData = ''
    #cloud-config
    users:
      # console debug access while the VM has no IP yet
      - name: root
        plain_text_passwd: 1q2w3e
        lock_passwd: false
      - name: ${username}
        groups: [sudo]
        shell: /bin/bash
        ssh_authorized_keys:
    ${lib.concatMapStringsSep "\n" (k: "        - ${k}") sshKeys}
    runcmd:
      - apt-get update
      - apt-get install -y git qemu-guest-agent
      - su - ${username} -c 'curl -fsSL https://hermesagent.com/install.sh | bash -s -- --non-interactive'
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

  # exact filenames are mandatory: NoCloud skips a seed missing user-data
  # or meta-data entirely (any other name = invalid seed)
  environment.etc."cloud-init/user-data".text = userData;
  environment.etc."cloud-init/meta-data".text = metaData;
  environment.etc."cloud-init/network-config".text = networkConfig;

  environment.etc."libvirt/qemu/hermes.xml".text = ''
    <domain type='kvm'>
      <name>hermes</name>
      <uuid>89910c88-59c2-4008-bde7-f74e5caf3ee8</uuid>
      <memory unit='GiB'>4</memory>
      <vcpu>2</vcpu>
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
        <graphics type='vnc' port='-1' autoport='yes' listen='127.0.0.1'>
          <listen type='address' address='127.0.0.1'/>
        </graphics>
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
      # nix store files are 0444 and cp preserves that; qemu opens the disk
      # read-write, so the copy must be owner-writable (haos gets 0644 for
      # free from its `xz > file` redirect)
      chmod 0644 "$image"
      chown qemu-libvirtd:qemu-libvirtd "$image"
      # no [ ! -f ] guard: rebuilding costs ~1s and a stale seed (e.g. wrong
      # volume label) would otherwise never self-heal
      seed=/var/lib/libvirt/images/hermes-seed.iso
      # cloud-init NoCloud scans for the volume label CIDATA (uppercase);
      # blkid matching is case-sensitive, a lowercase label = no datasource
      ${pkgs.xorriso}/bin/xorriso -as mkisofs -quiet -o "$seed" -V CIDATA -r -J \
        /etc/cloud-init/user-data /etc/cloud-init/meta-data /etc/cloud-init/network-config
      chown qemu-libvirtd:qemu-libvirtd "$seed"
      ${pkgs.libvirt}/bin/virsh define /etc/libvirt/qemu/hermes.xml
      ${pkgs.libvirt}/bin/virsh autostart hermes
      # autostart only fires on libvirtd boot; a domain defined while libvirtd
      # is already running stays shut off until started explicitly
      if [ "$(${pkgs.libvirt}/bin/virsh domstate hermes 2>/dev/null || echo missing)" != "running" ]; then
        ${pkgs.libvirt}/bin/virsh start hermes
      fi
    '';
  };
}
