{
  pkgs,
  perSystem,
  flake,
  ...
}:
perSystem.self.mkScript {
  name = "sshed";
  path = [
    perSystem.self.agenix
    perSystem.self.derive
    perSystem.self.ipaddr
    pkgs.git
    pkgs.gnugrep
    pkgs.gum
    pkgs.inetutils
    pkgs.iptables
    pkgs.netcat
    pkgs.smenu
  ];

  # Derivation scheme of the fleet root
  env.derivation_scheme = toString flake.derivationScheme;

  # Bash script
  text = builtins.readFile ./sshed.sh;
}
