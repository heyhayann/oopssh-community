# Oopssh Community (by HeyHayann)

Public binary & installer distribution for **Oopssh** — a self-hosted Linux VM Management Platform (`linux/amd64` & `linux/arm64`).

## Quick Install (All 7 Modes)

```bash
curl -fsSL https://raw.githubusercontent.com/heyhayann/oopssh-community/main/install.sh | sudo bash
```

## Install a Single-Mode Edition

```bash
curl -fsSL https://raw.githubusercontent.com/heyhayann/oopssh-community/main/install.sh | sudo bash -s -- --mode=database-server
curl -fsSL https://raw.githubusercontent.com/heyhayann/oopssh-community/main/install.sh | sudo bash -s -- --mode=file-manager
curl -fsSL https://raw.githubusercontent.com/heyhayann/oopssh-community/main/install.sh | sudo bash -s -- --mode=hosting-server
curl -fsSL https://raw.githubusercontent.com/heyhayann/oopssh-community/main/install.sh | sudo bash -s -- --mode=monitoring
curl -fsSL https://raw.githubusercontent.com/heyhayann/oopssh-community/main/install.sh | sudo bash -s -- --mode=storage-bucket
```

## Lifecycle

```bash
sudo oopssh update
sudo oopssh repair
sudo oopssh uninstall
```

Licensed under the [HeyHayann Proprietary Freeware EULA](./LICENSE). Official websites: https://oopssh.com | https://heyhayann.com
