# NetBird Connect (GitHub Action)

A GitHub Action that joins your NetBird network as an **ephemeral peer**, so a workflow runner can reach private resources (internal services, databases, jump hosts) over an encrypted WireGuard mesh.

Optionally waits for the **local NetBird DNS resolver** to become ready before the next steps run.

Inspired by [shaban00/netbird-connect](https://github.com/shaban00/netbird-connect).

## Usage

```yaml
- name: NetBird Connect
  uses: NomisCZ/netbird-cli-action@v1
  with:
    setup-key: ${{ secrets.NETBIRD_SETUP_KEY }}
    management-url: ${{ secrets.NETBIRD_MANAGEMENT_URL }}
    wait-for-dns: true
    dns-check-host: db.internal.example.com
```

Minimal (no DNS wait):

```yaml
- name: NetBird Connect
  uses: NomisCZ/netbird-cli-action@v1
  with:
    setup-key: ${{ secrets.NETBIRD_SETUP_KEY }}
```

## Inputs

| Input | Required | Default | Description |
| --- | --- | --- | --- |
| `setup-key` | yes | — | Ephemeral, reusable setup key. Store as a **secret**. |
| `management-url` | no | `https://api.netbird.io:443` | Self-hosted management URL, or the cloud default. |
| `hostname` | no | `gh-runner-<repo>` | Peer name shown in the dashboard. |
| `version` | no | `latest` | Release for the [official installer](https://docs.netbird.io/get-started/install/linux) (`NETBIRD_RELEASE`, e.g. `0.73.2`). |
| `preshared-key` | no | `''` | WireGuard PSK, if your peers require one. |
| `allow-ssh` | no | `false` | Enable NetBird SSH access to the runner. |
| `wait-for-dns` | no | `false` | Wait until the local NetBird DNS resolver is ready. |
| `dns-timeout` | no | `60` | Max seconds to wait when `wait-for-dns` is `true`. |
| `dns-check-host` | no | `''` | Optional hostname that must resolve successfully. |

## Wait for local DNS

After `netbird up`, the embedded local DNS resolver may not answer immediately. Turn on the switch when later steps need private DNS names:

```yaml
with:
  setup-key: ${{ secrets.NETBIRD_SETUP_KEY }}
  wait-for-dns: true          # enable / disable
  dns-timeout: 90             # optional
  dns-check-host: api.corp    # optional; if omitted, only probes the resolver
```

When enabled, the action polls `/etc/resolv.conf` and queries the first nameserver (typically NetBird’s local resolver) until it responds, or until `dns-check-host` resolves.

## NetBird side setup

1. **Settings → Setup Keys → Create key**: Make it **reusable** and **ephemeral**, auto-assigned to a dedicated group (e.g. `github-actions`).
2. **Access Control**: Add a policy allowing `github-actions` to reach the target resources.
3. **DNS**: Put the runner group in the nameserver / DNS zone distribution groups so private names are pushed to the peer.

## License

MIT
