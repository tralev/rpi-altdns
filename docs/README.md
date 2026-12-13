# Pictures

| Picture | Source | Shows |
|---|---|---|
| `altdns-diagram.png` | `diagram.html` | Every traffic flow: devices, ports, containers, outside networks |
| `altdns-boot.png` | `boot.html` | Start order (systemd tiers) and each container's memory cap |

The sources are plain HTML with an inline script; open them in any browser.
To make the PNGs again (any Chromium-based browser, here on Linux):

```sh
chromium --headless --hide-scrollbars --force-device-scale-factor=2 \
  --window-size=1120,1318 --screenshot=altdns-diagram.png diagram.html
chromium --headless --hide-scrollbars --force-device-scale-factor=2 \
  --window-size=1120,984 --screenshot=altdns-boot.png boot.html
```

The page title shows the exact size to use if you change the layout. When
you add or change a container, update `boot.html` together with
`systemd/deps.conf` and `compose.yaml`.
