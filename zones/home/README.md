# Home network

- `10.1.0.1` Unifi Router - USG 3P
- `10.1.0.2` Unifi Switch - US 8 150W
- `10.1.0.3` Unifi Access Point - nanoHD
- `10.1.0.4` 2013 Intel NUC - NixOS
  ([hub](https://github.com/suderman/nixos/tree/main/hosts/hub))
- `10.1.0.5` 2021 Intel NUC - NixOS
  ([lux](https://github.com/suderman/nixos/tree/main/hosts/lux))
- `10.1.0.6` 2024 FormD T1 Desktop - NixOS
  ([kit](https://github.com/suderman/nixos/tree/main/hosts/kit))
- `10.1.0.7` 2009 Mac Pro - NixOS
  ([pow](https://github.com/suderman/nixos/tree/main/hosts/pow))
- `10.1.0.8` Universal Devices - ISY-944i
- `10.1.0.9` 2020 MacBook Air - macOS
- `10.1.0.10` Dell OptiPlex 5080 Micro - NixOS
  ([bot](../../hosts/bot/), joining the fleet)

## Router Configuration

<details>
<summary><b>Unifi Devices</b></summary>

|               | https://10.1.0.4:8443/manage/default/devices |
| ------------- | -------------------------------------------- |
| Unifi Devices | _(see below)_                                |

| Name   | Device    | Static IP | Subnet Mask   | Gateway  | Preferred DNS |
| ------ | --------- | --------- | ------------- | -------- | ------------- |
| logos  | USG 3P    | 10.1.0.1  | -             | -        | -             |
| ethos  | US 8 150W | 10.1.0.2  | 255.255.255.0 | 10.1.0.1 | 8.8.8.8       |
| pathos | nanoHD    | 10.1.0.3  | 255.255.255.0 | 10.1.0.1 | 8.8.8.8       |

</details>

<details>
<summary><b>Client Devices</b></summary>

|                  | https://10.1.0.4:8443/manage/default/clients                                                 |
| ---------------- | -------------------------------------------------------------------------------------------- |
| Fixed IP Address | [zones/home/default.nix](https://github.com/suderman/nixos/tree/main/zones/home/default.nix) |

</details>

<details>
<summary><b>Settings: Networks</b></summary>

|                 | https://10.1.0.4:8443/manage/default/settings/networks |
| --------------- | ------------------------------------------------------ |
| Network Name    | `home`                                                 |
| Host Address    | `10.1.0.1`                                             |
| Netmask         | `/16`                                                  |
| IGMP Snooping   | `Off`                                                  |
| Multicast DNS   | `On`                                                   |
| DHCP Mode       | `DHCP Server`                                          |
| DHCP Range      | `10.1.0.1` to `10.1.255.254`                           |
| Default Gateway | `Auto`                                                 |
| DNS Server 1    | `10.1.0.4` _(hub)_                                     |
| DNS Server 2    | `10.1.0.5` _(lux)_                                     |
| DNS Server 3    | `8.8.8.8` _(public fallback)_                          |
| DNS Server 4    | `8.8.4.4` _(public fallback)_                          |
| Domain Name     | `home`                                                 |

</details>

<details>
<summary><b>Settings: Routing</b></summary>

|               | https://10.1.0.4:8443/manage/default/settings/routing |
| ------------- | ----------------------------------------------------- |
| Static Routes | _(see below)_                                         |

| Name | Distance | Destination Network | Type     | Next Hop |
| ---- | -------- | ------------------- | -------- | -------- |
| tail | 5        | 100.64.0.0/10       | Next Hop | 10.1.0.4 |
| work | 2        | 10.2.0.0/16         | Next Hop | 10.1.0.4 |
| star | 3        | 10.3.0.0/16         | Next Hop | 10.1.0.4 |

</details>
