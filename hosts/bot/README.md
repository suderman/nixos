# bot 🤖

<table>
  <tr>
    <td>
      <img alt="bot, a Dell OptiPlex 5080 Micro mini PC" width="200" src="../../docs/images/bot.png" />
    </td>
  <td>
    <ul>
      <li>Dell OptiPlex 5080 Micro (10th-gen Core i5, 6 cores, 12 threads)</li>
      <li>32GB memory</li>
      <li>512GB Kioxia BG4 NVMe storage (system disk)</li>
      <li>500GB WD Blue SATA SSD storage (data disk)</li>
      <li>Intel UHD 630 graphics</li>
      <li>DisplayPort dummy plug as its only display</li>
      <li>7-inch 1024x600 touchscreen (on order)</li>
    </ul>
  </td>
  </tr>
</table>

June's own always-on desktop, sitting at home. It is joining the fleet.

Its configuration boots it straight into a [Hyprland](https://hypr.land/) desktop
logged in as June. There is no real monitor: a DisplayPort dummy plug gives
Hyprland its output, and I reach her desktop over Moonlight through Sunshine,
which encodes with the Intel GPU. noVNC in a browser is the fallback for devices
without Moonlight. The touchscreen will be a small kiosk where June can show me
things, not a second desktop.

The NVMe holds the whole system, so bot boots and runs without the SATA disk.
The data disk is mounted on demand and watched by
[storage-health](../../modules/nixos/default/options/storage-health/README.md).

## Networking

bot is a fixed home host, like hub, kit, lux and pow: its primary zone is
[home](../../zones/home/), and it is meant to join the tailnet the same way they
do. Its configuration does not match them yet. It does not set
`services.tailscale.preferLocalRoute`, which the other fixed home hosts use to
keep local LAN traffic off Tailscale, and its tailnet address gets added to
[zones/tail](../../zones/tail/) once it joins.

## June

June's daemon is configured on kit, and bot's June client points there for now.
bot is set up as her desktop, with her coding agents and a Syncthing copy of my
org, media and profile folders. See [June's repo](https://github.com/suderman/june)
for what she is.
