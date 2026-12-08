# Guía rápida para Nobara Linux

## Requisitos previos

### 1. Driver NVIDIA

Nobara debería venir con el driver NVIDIA preinstalado. Verifica:

```bash
# Verificar que nvidia está cargado
lsmod | grep nvidia

# Verificar nvidia-smi
nvidia-smi
```

Si no está instalado:

```bash
# Instalar driver NVIDIA (Nobara/Fedora)
sudo dnf install akmod-nvidia xorg-x11-drv-nvidia-cuda
```

### 2. Kernel headers

```bash
# Verificar que los headers estén instalados
ls /lib/modules/$(uname -r)/build

# Si no existen, instalarlos
sudo dnf install kernel-devel-$(uname -r)
```

### 3. Herramientas de compilación

```bash
# Verificar gcc y make
gcc --version
make --version

# Si no existen
sudo dnf install gcc make
```

## Instalación

### Opción 1: Instalación automática (recomendada)

```bash
cd "/home/lucas/Documentos/CMP 30HX PCI-E GEN2"
sudo ./install.sh
```

El script verificará todo y configurará automáticamente:
- Compilación del módulo
- Instalación en DKMS (para recompilación automática)
- Servicio systemd para activación al iniciar

### Opción 2: Instalación manual

```bash
cd "/home/lucas/Documentos/CMP 30HX PCI-E GEN2"

# Compilar
make

# Copiar módulo
sudo cp phy_gen2_injector.ko /lib/modules/$(uname -r)/updates/dkms/
sudo depmod -a

# Cargar módulo
sudo insmod phy_gen2_injector.ko

# Verificar
dmesg | grep phy_gen2
cat /sys/bus/pci/devices/0000:01:00.0/current_link_speed
```

## Verificación

### Detectar estado actual

```bash
./detect.sh
```

Este script verificará:
- GPU presente
- Link PCIe actual
- Driver nvidia
- Módulo phy_gen2_injector
- Servicio systemd
- DKMS

### Verificar link PCIe manualmente

```bash
# Velocidad
cat /sys/bus/pci/devices/0000:01:00.0/current_link_speed

# Anchura
cat /sys/bus/pci/devices/0000:01:00.0/current_link_width

# Debería mostrar: 5.0 GT/s PCIe x4
```

### Ver logs del servicio

```bash
# Estado
systemctl status phy-gen2-injector

# Logs en tiempo real
journalctl -u phy-gen2-injector -f

# Logs del boot actual
journalctl -u phy-gen2-injector -b
```

## Uso con LLMs

### Para repartir expertos entre GPUs

Con Gen2 activo (5.0 GT/s), la CMP 30HX tendrá el doble de ancho de banda PCIe:

- **Gen1**: 2.5 GT/s × 4 lanes = ~1 GB/s
- **Gen2**: 5.0 GT/s × 4 lanes = ~2 GB/s

Esto mejora significativamente la transferencia de datos entre la RTX 2060 (12GB) y la CMP 30HX (6GB) cuando se reparten expertos de modelos MoE.

### Ejemplo: Configuración para Nobara

```bash
# Verificar que ambas GPUs estén detectadas
lspci -d 10de: | grep -E "RTX|CMP"

# Debería mostrar algo como:
# 01:00.0 3D controller: NVIDIA Corporation TU116 [CMP 30HX] [10de:2189]
# 02:00.0 3D controller: NVIDIA Corporation TU104 [GeForce RTX 2060] [10de:1f03]
```

## Solución de problemas

### El módulo no compila

```bash
# Verificar kernel headers
ls /lib/modules/$(uname -r)/build/Makefile

# Si no existe
sudo dnf install kernel-devel-$(uname -r)
sudo dkms autoinstall
```

### El link no sube a Gen2

```bash
# Verificar que la GPU esté en el bus correcto
lspci -v | grep -A 20 "CMP 30HX"

# Ver logs del módulo
dmesg | grep phy_gen2

# Ejecutar en modo dry-run para diagnosticar
sudo insmod phy_gen2_injector.ko dry_run=1
dmesg | tail -20
```

### El servicio no se ejecuta al iniciar

```bash
# Verificar que esté habilitado
systemctl is-enabled phy-gen2-injector

# Habilitar si es necesario
sudo systemctl enable phy-gen2-injector

# Ver logs del boot
journalctl -u phy-gen2-injector -b
```

### DKMS no recompila automáticamente

```bash
# Verificar estado de DKMS
dkms status

# Si el módulo no aparece
sudo dkms add -m phy-gen2-injector -v 1.0
sudo dkms build -m phy-gen2-injector -v 1.0
sudo dkms install -m phy-gen2-injector -v 1.0
```

## Notas específicas de Nobara

### Diferencias con Debian

1. **Gestor de paquetes**: Nobara usa `dnf` en lugar de `apt`
2. **Kernel headers**: Se instalan con `kernel-devel` en lugar de `linux-headers`
3. **DKMS**: Nobara debería tener DKMS preinstalado (verificar con `dkms --version`)
4. **Systemd**: Igual que Debian, los servicios se gestionan con `systemctl`

### SELinux

Nobara podría tener SELinux activo. Si hay problemas:

```bash
# Verificar estado de SELinux
getenforce

# Si está en modo enforcing y hay problemas
sudo setenforce 0  # Temporal (no recomendado para producción)

# O agregar la política appropriately
sudo audit2allow -a -M phy_gen2
sudo semodule -i phy_gen2.pp
```

### Secure Boot

Si Secure Boot está activo, el módulo podría no cargar:

```bash
# Verificar Secure Boot
mokutil --sb-state

# Si está activo, firmar el módulo
sudo /usr/src/linux-headers-$(uname -r)/scripts/sign-file sha256 \
  /var/lib/dkms/mok.key /var/lib/dkms/mok.pub \
  phy_gen2_injector.ko
```

## Referencia rápida

```bash
# Instalar todo
sudo ./install.sh

# Verificar
./detect.sh

# Ver link PCIe
cat /sys/bus/pci/devices/0000:01:00.0/current_link_speed

# Ver logs
journalctl -u phy-gen2-injector -f

# Reiniciar servicio
sudo systemctl restart phy-gen2-injector

# Desinstalar
sudo systemctl disable phy-gen2-injector
sudo rmmod phy_gen2_injector
sudo dkms remove -m phy-gen2-injector -v 1.0 --all
```

## Soporte

Si tienes problemas:

1. Ejecuta `./detect.sh` y revisa el output
2. Revisa los logs: `journalctl -u phy-gen2-injector -b`
3. Verifica `dmesg | grep phy_gen2`
4. Revisa este README y la sección de solución de problemas