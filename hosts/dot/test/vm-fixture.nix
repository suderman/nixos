# Disposable test only. Public roots and credentials must never be used on real hosts.
{
  flake,
  pkgs,
  lib,
  # The derivation scheme under test (flake.nix derivationScheme).
  scheme ? 2,
}: let
  derive = flake.packages.x86_64-linux.derive;
  fixtures = pkgs.runCommand "dot-public-test-fixtures" {nativeBuildInputs = [pkgs.openssh pkgs.age pkgs.git derive];} ''
    mkdir -p "$out/hosts/dot" "$out/secrets" "$out/zones"
    # Exercise the normal checkout hook without fetching GitHub in the VM.
    git init --quiet "$out/agents"
    cp ${./root.hex} "$out/root.hex"
    cp ${../../../secrets/default.nix} "$out/secrets/default.nix"
    cp ${../../../zones/ca.crt} "$out/zones/ca.crt"
    # Every public file the scheme names, and the private files beside them.
    # host is the one private item a host needs before agenix: its age identity.
    derive files ${toString scheme} host | while read -r name slot; do
      derive id ${toString scheme} host dot "$slot" <"$out/root.hex" | derive public >"$out/hosts/dot/$name"
    done
    derive files ${toString scheme} host | head -n1 | cut -d' ' -f1 >"$out/host-ssh-name"
    cp "$out/hosts/dot/$(cat "$out/host-ssh-name")" "$out/host-ssh.pub"
    derive files ${toString scheme} host-age | cut -d' ' -f1 >"$out/host-target"
    derive id ${toString scheme} host dot age <"$out/root.hex" >"$out/host"
    derive public <"$out/host" >"$out/host.pub"
    derive id ${toString scheme} host dot machine-id <"$out/root.hex" >"$out/machine-id"
    derive files ${toString scheme} user | head -n1 | cut -d' ' -f1 | sed 's/\.pub$//' >"$out/user-ssh-name"
    for user in ${lib.concatStringsSep " " (builtins.attrNames flake.users)}; do
      mkdir -p "$out/users/$user"
      derive files ${toString scheme} user | while read -r name slot; do
        derive id ${toString scheme} user "$user" "$slot" <"$out/root.hex" >"$out/users/$user/''${name%.pub}"
        derive public <"$out/users/$user/''${name%.pub}" >"$out/users/$user/$name"
      done
    done
    for name in client installer; do
      ssh-keygen -q -t ed25519 -N "" -C "dot-vm-test-only" -f "$out/$name"
    done
    age -r "$(cat "$out/host.pub")" <"$out/root.hex" >"$out/hex.age"
    printf 'dot-test-only\n' | age -r "$(cat "$out/host.pub")" >"$out/password.age"
    printf 'dot-test-secret\n' | age -r "$(cat "$out/host.pub")" >"$out/probe.age"
    printf 'dot-test-secret\n' | age -r "$(cat "$out/users/jon/id_age.pub")" >"$out/home.age"
  '';
  # Substitute public test identities, while running the real shared activation.
  testFlake =
    flake
    // {
      derivationScheme = scheme;
      outPath = fixtures;
      users = lib.mapAttrs (name: user:
        if builtins.elem name ["root" "jon"]
        then user // {openssh.authorizedKeys.keys = [(builtins.readFile "${fixtures}/client.pub")];}
        else user)
      flake.users;
    };
  dot = flake.nixosConfigurations.dot;
  installed = dot.extendModules {
    specialArgs.flake = testFlake;
    modules = [
      {
        # Dot accepts SSH only over Tailscale; the test reaches it on the QEMU NIC.
        networking.firewall.interfaces.eth0.allowedTCPPorts = [22];
        age.secrets =
          lib.mapAttrs (name: _: {
            rekeyFile = lib.mkForce null;
            file = lib.mkForce "${fixtures}/${
              if name == "hex"
              then "hex"
              else "password"
            }.age";
          })
          dot.config.age.secrets
          // {
            dot-vm-probe.file = "${fixtures}/probe.age";
          };
        home-manager.extraSpecialArgs = lib.mkForce (dot.config.home-manager.extraSpecialArgs // {flake = testFlake;});
        home-manager.users.jon.age.secrets =
          lib.mapAttrs (_: _: {
            rekeyFile = lib.mkForce null;
            file = lib.mkForce "${fixtures}/home.age";
          })
          dot.config.home-manager.users.jon.age.secrets;
      }
    ];
  };
  installer = flake.inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [
      ({modulesPath, ...}: {imports = [(modulesPath + "/virtualisation/qemu-vm.nix")];})
      {
        networking.hostName = "dot-installer-test";
        system.stateVersion = "26.05";
        system.nixos.variant_id = "installer";
        virtualisation = {
          memorySize = 4096;
          graphics = false;
          diskImage = "installer.qcow2";
          forwardPorts = [
            {
              from = "host";
              host.address = "127.0.0.1";
              host.port = 22281;
              guest.port = 22;
            }
          ];
          qemu.options = ["-drive file=system.qcow2,format=qcow2,if=ide"];
        };
        services.openssh = {
          enable = true;
          hostKeys = [
            {
              path = "/etc/ssh/ssh_host_ed25519_key";
              type = "ed25519";
            }
          ];
          settings = {
            PermitRootLogin = "prohibit-password";
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
          };
        };
        users.users.root.hashedPassword = lib.mkForce "";
        users.users.root.openssh.authorizedKeys.keys = [(builtins.readFile "${fixtures}/client.pub")];
        system.activationScripts.installerKey.text = ''
          install -D -m600 ${fixtures}/installer /etc/ssh/ssh_host_ed25519_key
        '';
        boot.supportedFilesystems = ["btrfs"];
        environment.systemPackages = [pkgs.jq pkgs.openssh];
        nix.settings.experimental-features = ["nix-command" "flakes"];
      }
    ];
  };
in {
  inherit fixtures;
  # The age agenix decrypts with on the host, so it is in the guest's closure.
  age = lib.findFirst (p: "${p}/bin/age" == installed.config.age.ageBin) (throw "age.ageBin is not pkgs.age") [pkgs.age];
  system = installed.config.system.build.toplevel;
  second = (installed.extendModules {modules = [{environment.etc."dot-vm-generation".text = "second";}];}).config.system.build.toplevel;
  disko = installed.config.system.build.diskoScript;
  mount = installed.config.system.build.mountScript;
  installer = installer.config.system.build.vm;
  tools = pkgs.buildEnv {
    name = "dot-test-tools";
    paths = [pkgs.qemu pkgs.nixos-anywhere (pkgs.python3.withPackages (p: [p.pexpect]))];
  };
}
