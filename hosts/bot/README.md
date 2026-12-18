# bot 🤖

<table>
  <tr>
    <td>
      <img alt="bot, a Dell OptiPlex 5080 Micro mini PC" width="200" src="https://suderman.github.io/assets/nixos/hosts/bot.png" />
    </td>
  <td>
    <ul>
      <li>Dell OptiPlex 5080 Micro (10th-gen Core i5, 6 cores, 12 threads)</li>
      <li>32GB memory</li>
      <li>512GB Kioxia BG4 NVMe storage (system disk)</li>
      <li>500GB WD Blue SATA SSD storage (data disk)</li>
      <li>Intel UHD 630 graphics</li>
      <li>UGREEN DisplayPort dummy plug for the remote desktop</li>
      <li>LESOWN 7-inch 1024x600 touchscreen</li>
    </ul>
  </td>
  </tr>
</table>

June's own always-on desktop, sitting at home. It runs her daemon, Forgejo
(`https://git.bot`), Recall's message capture, and the jobs that write my
calendar, Fresha, Asana and health records into Org.

Its configuration boots it straight into a [Hyprland](https://hypr.land/) desktop
logged in as me, `jon`. The desktop runs on the UGREEN dummy plug (`HDMI-A-2`) at
1920×1080 and 60 Hz. Open **Desktop** in Moonlight at 1080p/60 FPS. Sunshine
uses Intel H.264 hardware encoding. noVNC is the browser fallback and shows
the same output.

The LESOWN touchscreen (`HDMI-A-1`) runs at its native 1024×600. Its touch
input is mapped to that screen, which has its own `kiosk` workspace. The June
app is not set to start there yet. Keep both devices in their assigned ports.

The NVMe holds the whole system, so bot boots and runs without the SATA disk.
The data disk is mounted on demand and watched by
[storage-health](../../modules/nixos/default/options/storage-health/README.md).

## Networking

bot is a fixed home host, like hub, kit, lux and pow: its primary zone is
[home](../../zones/home/), its tailnet address is in
[zones/tail](../../zones/tail/), and it sets
`services.tailscale.preferLocalRoute` to keep local LAN traffic off Tailscale.

## June

June runs in my account here, as she does on kit: my files, repositories and
browser sessions are what make her useful, so a separate user would only move
the same access to different paths. Her daemon runs here, behind
`https://june.bot`, and kit and cog connect to it as runners, so she can start
and watch agents on them. bot is set up as her desktop, with her coding agents
and a Syncthing copy of my org, media and profile folders. See [June's repo](https://github.com/suderman/june)
for what she is.
