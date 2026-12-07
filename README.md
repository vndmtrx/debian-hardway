# 🧱 Debian The Hard Way (`sid` + LUKS2 + TPM2 + UKI + `systemd-boot`)

Provisionamento automatizado e determinístico de um desktop **Debian `sid` (unstable)** instalado manualmente (*"the hard way"*), direto de um **LiveCD** via `debootstrap` + `chroot`, **sem `debian-installer` e sem GRUB**.

O objetivo é unir a transparência de uma instalação estilo Arch/Gentoo com uma cadeia de boot moderna, criptografia **LUKS2** com desbloqueio automático via **TPM2**, **Btrfs** pronto para snapshots e provisionamento Day-2 idempotente via **Ansible**.

---

## 🎯 Arquitetura Alvo

| Camada | Escolha | Por quê |
| :--- | :--- | :--- |
| **Mídia de Instalação** | Debian Live (ISO Live) | Terminal completo com `systemd`, `bash`, `NetworkManager`, `git` e `apt` (sem as limitações do BusyBox do D-I) |
| **Distribuição** | Debian `sid` (`unstable`) | Instalação limpa via `debootstrap` + fontes em **DEB822** + escudos `apt-listbugs` e `apt-listchanges` |
| **Particionamento** | GPT: ESP (`1 GiB` FAT32) + LUKS2 | ESP folgada para múltiplos UKIs; disco inteiro protegido em repouso |
| **Sistema de Arquivos** | **Btrfs** (`@`, `@home`, `@log`, `@cache`) | Subvolumes compatíveis com **Timeshift**, `noatime,compress=zstd,space_cache=v2` |
| **Memória / Swap** | **zram** (`4 GiB`, `zstd`) | Sem swap em disco; `vm.swappiness=10` e `vm.vfs_cache_pressure=150` |
| **Initramfs** | **`dracut`** | Suporte nativo a `systemd` no early boot e tokens TPM2 (ao contrário do `initramfs-tools`) |
| **Bootloader & Kernel** | **`systemd-boot`** + **UKI (`ukify`)** | Sem GRUB; kernel + initramfs + `cmdline` empacotados em um único binário PE |
| **Criptografia & Boot** | **LUKS2 + TPM2 (`systemd-cryptenroll`)** | Auto-unlock vinculado ao **PCR 7** + *recovery key* / passphrase forte em slot de fallback |
| **Secure Boot** | Chaves próprias (`sbctl` / `efitools`) | Assinatura do `systemd-boot` e dos UKIs sem depender de shim/chaves genéricas |
| **Pós-instalação (Day-2)** | **Ansible** (via `pipx`, PEP 668) | `extrepo`, GNOME + `dconf` + `gext`, `asdf`, `sdkman`, Docker/KVM (`chattr +C`), Tailscale, UFW, OpenSSH/GnuPG |

---

## 🚀 Fases do Provisionamento

### 1. Day-0: Preparação do Disco e `debootstrap` (`day0-live/`)
Executado diretamente do terminal do **Debian Live**:
- Instalação das ferramentas no ambiente live (`debootstrap`, `gdisk`, `btrfs-progs`, `cryptsetup`, `dosfstools`).
- Particionamento GPT (`1 GiB` EFI + restante LUKS2).
- Criação do container **LUKS2**, formatação **Btrfs** e estruturação dos subvolumes (`@`, `@home`, `@log`, `@cache`).
- Bootstrap do **Debian `sid`** via `debootstrap --arch=amd64 sid /mnt http://deb.debian.org/debian`.
- Geração do `/etc/fstab`, `/etc/crypttab` e entrada no `chroot`.

### 2. Day-1: Sistema Base, `dracut`, UKI, Secure Boot e TPM2 (`day1-chroot/`)
Executado dentro do `chroot` do novo sistema:
- Configuração do APT em **DEB822** (`/etc/apt/sources.list.d/debian.sources`) apenas com `sid` (`main contrib non-free non-free-firmware`) + `apt-listbugs` e `apt-listchanges`.
- Instalação de `linux-image-amd64`, `firmware-linux`, microcode da CPU, `zram-tools` e pacotes essenciais.
- Substituição do `initramfs-tools` pelo **`dracut`** com suporte a `systemd-cryptsetup` e `tpm2-tools`.
- Configuração do **`systemd-boot`** e geração de **UKIs** com `ukify` / `kernel-install`.
- Geração e registro de chaves próprias de **Secure Boot**, assinatura dos binários EFI e vinculação do **TPM2** no LUKS2 (`systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7`) preservando *recovery key* de backup.

### 3. Day-2: Desktop Determinístico com Ansible (`day2-ansible/`)
Executado após o primeiro boot no sistema real:
- `bootstrap.sh` isolado com `pipx` (respeitando PEP 668).
- Repositórios externos curados via `extrepo` (`librewolf`, `vscodium`, `docker-ce`, `tailscale`, `github-cli`).
- Tuning de boot (`systemd-analyze`), socket activation (`docker.socket`, `libvirtd.socket`), `chattr +C` no `/var/lib/libvirt/images`.
- Stack dev (`asdf`, `sdkman`), virtualização (`qemu-system-x86`, Open vSwitch), GNOME (`dconf` + `gext`), privacidade (`ufw`, KeePassXC, Syncthing, OpenSSH, GnuPG).

---

## 📁 Estrutura Planejada

```text
debian-hardway/
├── day0-live/        # Scripts para rodar no LiveCD (disco, LUKS2, Btrfs, debootstrap)
├── day1-chroot/      # Scripts para rodar no chroot (dracut, ukify, systemd-boot, Secure Boot, TPM2)
├── day2-ansible/     # Playbook Ansible idempotente para o desktop pós-boot
├── testbed/          # Validação automatizada em VM KVM (OVMF + Secure Boot + swtpm)
└── README.md
```

---

## 💻 Como Usar (Fluxo Geral)

> [!WARNING]
> Este repositório está em construção ativa. Valide sempre os scripts em ambiente isolado (VM KVM com `OVMF` + `swtpm`) antes de executar em disco físico.

```bash
# No terminal do Debian Live:
sudo apt update && sudo apt install -y git
git clone https://github.com/vndmtrx/debian-hardway.git
cd debian-hardway
```

---

## 🧪 Validação em VM (KVM + OVMF + `swtpm`)

Antes de rodar qualquer alteração destrutiva no hardware físico, o fluxo completo será validado em uma VM KVM equipada com:
- **UEFI + Secure Boot** via `OVMF`
- **TPM 2.0 virtual** via `swtpm`
- Disco NVMe/VirtIO simulado para validar LUKS2, `dracut`, UKI e auto-unlock no reboot.

---

## 📝 Licença

Este projeto está licenciado sob a [MIT License](LICENSE).
