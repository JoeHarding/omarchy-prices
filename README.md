# omarchy-prices

An [Omarchy](https://omarchy.org/) Quickshell bar widget (`jwh.prices`) displaying live **BTC, XMR, Gold (XAU), Silver (XAG), SPY, and NASDAQ** prices with interactive line charts and a mempool.space-style popup for Bitcoin and Monero.

## Features

- Live price ticker directly in the Omarchy bar
- Interactive popup with historical line charts
- Bitcoin (mempool.space API) and Monero (public daemon RPC) network & mempool views
- Follows your active Omarchy theme and font automatically

## Install

```bash
omarchy plugin add https://github.com/JoeHarding/omarchy-prices.git --enable
```

## Configuration

Customize via `omarchy bar set jwh.prices <key> <value>` or `~/.config/omarchy/shell.json`:

| Option | Default | Description |
| --- | --- | --- |
| `currency` | `"usd"` | Fiat currency code (`usd`, `eur`, `gbp`, etc.) |
| `refreshSeconds` | `900` | Refresh interval in seconds |
| `showSymbol` | `false` | Show ticker code next to the price |
| `btcApiUrl` | `"https://mempool.space"` | Bitcoin mempool.space API base URL |
| `xmrNodeUrl` | `"https://node.sethforprivacy.com"` | Monero public daemon RPC URL |

## License

MIT
