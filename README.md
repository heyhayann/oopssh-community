# OOPSSH Community (by HeyHayann)

Public binary & installer distribution for **OOPSSH** — a self-hosted Linux VM Management Platform (`linux/amd64` & `linux/arm64`).

## Quick Install (Interactive Mode Menu)

```bash
curl -fsSL https://raw.githubusercontent.com/heyhayann/oopssh-community/main/install.sh | sudo bash
```

## Install Non-Interactively with a Locked Mode

```bash
curl -fsSL https://raw.githubusercontent.com/heyhayann/oopssh-community/main/install.sh | sudo bash -s -- --mode=monitoring
curl -fsSL https://raw.githubusercontent.com/heyhayann/oopssh-community/main/install.sh | sudo bash -s -- --mode=database-server
curl -fsSL https://raw.githubusercontent.com/heyhayann/oopssh-community/main/install.sh | sudo bash -s -- --mode=file-manager
curl -fsSL https://raw.githubusercontent.com/heyhayann/oopssh-community/main/install.sh | sudo bash -s -- --mode=hosting-server
curl -fsSL https://raw.githubusercontent.com/heyhayann/oopssh-community/main/install.sh | sudo bash -s -- --mode=storage-bucket
```

## Lifecycle & Mode Switching

```bash
sudo oopssh switch-mode              # Interactive numbered mode selector
sudo oopssh switch-mode monitoring   # Lock VM to monitoring mode
sudo oopssh switch-mode all          # Unlock all modules
sudo oopssh update
sudo oopssh repair
sudo oopssh uninstall
```

Licensed under the [HeyHayann Proprietary Freeware EULA](./LICENSE). Official websites: https://oopssh.com | https://heyhayann.com
