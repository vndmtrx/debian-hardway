#!/usr/bin/env bash
#
# setup-testbed-vm.sh
# Cria a Máquina Virtual de Testes (debian-hardway-testbed) no KVM/Libvirt
# com UEFI + Secure Boot (Setup Mode) e TPM 2.0 emulado (swtpm),
# carregando a ISO do Debian Live Testing (ou Trixie como fallback).

set -euo pipefail

BOLD="\033[1m"
GREEN="\033[32m"
BLUE="\033[34m"
YELLOW="\033[33m"
CYAN="\033[36m"
RED="\033[31m"
RESET="\033[0m"

VM_NAME="${VM_NAME:-debian-hardway-testbed}"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ISO_PATH="${REPO_DIR}/testbed/debian-live.iso"
DISK_SIZE="${DISK_SIZE:-100}"
RAM_MB="${RAM_MB:-8192}"
CPUS="${CPUS:-4}"

LIVE_TESTING_URL="https://cdimage.debian.org/cdimage/weekly-live-builds/amd64/iso-hybrid/debian-live-testing-amd64-gnome.iso"
LIVE_CURRENT_DIR_URL="https://cdimage.debian.org/debian-cd/current-live/amd64/iso-hybrid/"

OVMF_CODE="/usr/share/OVMF/OVMF_CODE_4M.secboot.fd"
OVMF_VARS="/usr/share/OVMF/OVMF_VARS_4M.fd"

echo -e "\n${BOLD}${BLUE}======================================================================${RESET}"
echo -e "   ${BOLD}🛠️  CRIAÇÃO DA VM DE TESTES KVM (UEFI + Secure Boot + TPM2): ${VM_NAME}${RESET}"
echo -e "${BOLD}${BLUE}======================================================================${RESET}\n"

# 0. Verificar dependências de firmware e TPM no host
for bin in virsh virt-install swtpm wget; do
    if ! command -v "${bin}" &>/dev/null; then
        echo -e "${RED}❌ Dependência ausente no host: '${bin}'. Instale antes de continuar.${RESET}"
        exit 1
    fi
done

if [[ ! -f "${OVMF_CODE}" || ! -f "${OVMF_VARS}" ]]; then
    echo -e "${RED}❌ Arquivos OVMF não encontrados em /usr/share/OVMF/. Instale o pacote 'ovmf'.${RESET}"
    exit 1
fi

# 1. Garantir que o pool 'default' do libvirt existe (apontando para /var/lib/libvirt/images)
if ! virsh --connect qemu:///system pool-info default &>/dev/null; then
    echo -e "${CYAN}ℹ️  Criando pool 'default' no Libvirt em /var/lib/libvirt/images...${RESET}"
    virsh --connect qemu:///system pool-define-as default dir - - - - "/var/lib/libvirt/images"
    virsh --connect qemu:///system pool-build default || true
    virsh --connect qemu:///system pool-start default
    virsh --connect qemu:///system pool-autostart default
    echo -e "${GREEN}✅ Pool 'default' configurado.${RESET}\n"
fi

# 2. Verificar/baixar a ISO do Debian Live em testbed/debian-live.iso
mkdir -p "${REPO_DIR}/testbed"
if [[ ! -f "${ISO_PATH}" ]]; then
    echo -e "${YELLOW}⚠️  A imagem ISO não foi encontrada em: ${BOLD}${ISO_PATH}${RESET}\n"
    read -rp "Deseja baixar a ISO do Debian Live Testing (GNOME) agora? (S/n): " DOWNLOAD_CHOICE
    if [[ "${DOWNLOAD_CHOICE,,}" != "n" && "${DOWNLOAD_CHOICE,,}" != "nao" ]]; then
        echo -e "${CYAN}📥 Tentando baixar Debian Live Testing para ${ISO_PATH}...${RESET}"
        if ! wget -c -O "${ISO_PATH}" "${LIVE_TESTING_URL}"; then
            echo -e "${YELLOW}⚠️  Falha ao baixar Testing. Buscando última ISO Live current (Stable/Trixie)...${RESET}"
            CURRENT_ISO="$(curl -fsSL "${LIVE_CURRENT_DIR_URL}" | grep -oE 'debian-live-[0-9.]+-amd64-gnome\.iso' | head -n1 || true)"
            if [[ -z "${CURRENT_ISO}" ]]; then
                echo -e "${RED}❌ Não foi possível localizar a ISO em ${LIVE_CURRENT_DIR_URL}.${RESET}"
                rm -f "${ISO_PATH}"
                exit 1
            fi
            wget -c -O "${ISO_PATH}" "${LIVE_CURRENT_DIR_URL}${CURRENT_ISO}"
        fi
        echo -e "${GREEN}✅ Download concluído com sucesso!${RESET}\n"
    else
        echo -e "${RED}❌ Coloque o arquivo ISO em '${ISO_PATH}' e execute este script novamente.${RESET}"
        exit 1
    fi
fi

# 3. Verificar se a VM já existe
if virsh --connect qemu:///system dominfo "${VM_NAME}" &>/dev/null; then
    echo -e "${YELLOW}⚠️  A VM '${VM_NAME}' já existe no Libvirt.${RESET}"
    read -rp "Deseja DESTRUIR e RECRIAR a VM do zero (apagará o disco e NVRAM antigos)? (s/N): " RECREATE_CHOICE
    if [[ "${RECREATE_CHOICE,,}" == "s" || "${RECREATE_CHOICE,,}" == "sim" ]]; then
        echo -e "🛑 Removendo VM anterior..."
        virsh --connect qemu:///system destroy "${VM_NAME}" 2>/dev/null || true
        virsh --connect qemu:///system undefine "${VM_NAME}" --nvram --tpm --remove-all-storage --snapshots-metadata 2>/dev/null || \
        virsh --connect qemu:///system undefine "${VM_NAME}" --nvram --remove-all-storage 2>/dev/null || true
        echo -e "${GREEN}✅ VM anterior removida.${RESET}\n"
    else
        echo -e "${CYAN}ℹ️  Operação cancelada. A VM existente foi mantida.${RESET}"
        exit 0
    fi
fi

# 4. Provisionar e inicializar a VM via virt-install
echo -e "${BOLD}Provisionando e inicializando a VM via virt-install...${RESET}"
virt-install \
    --connect qemu:///system \
    --name "${VM_NAME}" \
    --vcpus "${CPUS}" \
    --memory "${RAM_MB}" \
    --disk pool=default,size="${DISK_SIZE}",format=qcow2,bus=virtio \
    --cdrom "${ISO_PATH}" \
    --osinfo debiantesting \
    --boot "loader=${OVMF_CODE},loader.readonly=yes,loader.type=pflash,nvram.template=${OVMF_VARS}" \
    --tpm "backend.type=emulator,backend.version=2.0,model=tpm-crb" \
    --network network=default,model=virtio \
    --graphics spice,listen=127.0.0.1 \
    --channel spicevmc,target_type=virtio,name=com.redhat.spice.0 \
    --channel unix,target_type=virtio,name=org.qemu.guest_agent.0 \
    --noautoconsole

echo -e "\n${BOLD}${GREEN}======================================================================${RESET}"
echo -e "   ${BOLD}🎉 VM '${VM_NAME}' CRIADA E INICIADA COM SUCESSO!${RESET}"
echo -e "${BOLD}${GREEN}======================================================================${RESET}\n"

echo -e "${CYAN}📋 Próximos passos:${RESET}"
echo -e "   1. Abra o console gráfico no ${BOLD}virt-manager${RESET} (ou: ${BOLD}virt-viewer -c qemu:///system ${VM_NAME}${RESET})."
echo -e "   2. A VM subirá no ${BOLD}Debian Live${RESET} com:"
echo -e "      - UEFI + Secure Boot em ${BOLD}Setup Mode${RESET} (OVMF limpo, pronto para chaves próprias)"
echo -e "      - ${BOLD}TPM 2.0${RESET} virtual (/dev/tpmrm0 via swtpm)"
echo -e "   3. Abra o terminal na Live e comece a operação manual (particionamento, LUKS2, Btrfs, debootstrap)."
echo -e "   4. ${YELLOW}(Dica)${RESET} Se preferir operar pelo seu terminal no host, suba o SSH na Live:"
echo -e "      ${BOLD}sudo apt update && sudo apt install -y openssh-server && sudo systemctl start ssh${RESET}\n"
