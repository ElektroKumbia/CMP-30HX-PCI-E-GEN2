# CMP 30HX PCIe Gen2 Unlock

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Platform](https://img.shields.io/badge/Platform-Linux-blue.svg)](https://kernel.org)
[![GPU](https://img.shields.io/badge/GPU-NVIDIA%20CMP%2030HX-green.svg)](https://nvidia.com)
[![PCIe](https://img.shields.io/badge/PCIe-Gen2%20x4%20(5.0%20GT%2Fs)-orange.svg)](https://pcisig.com)

**Desbloquea PCIe Gen2 (5.0 GT/s) en NVIDIA CMP 30HX (TU116) para Linux**

> **Créditos**: Basado en el trabajo de [NGUYEN THAI HOC (@ngthaihoc)](https://github.com/ngthaihoc/CMP30HXmodtoGEN2) y la comunidad de código abierto. Ver [CREDITS.md](CREDITS.md) para atribuciones completas.

**Idioma**: [English](README.md) | [Español](README.es.md) | [Tiếng Việt](README.vi.md)

## Descripción

Este proyecto contiene un módulo kernel `phy_gen2_injector.ko` que desbloquea PCIe Gen2 (5.0 GT/s x4) en la GPU NVIDIA CMP 30HX (TU116), duplicando el ancho de banda PCIe de 2.5 GT/s a 5.0 GT/s.

## Problema

La CMP 30HX es capaz de operar a PCIe Gen2 x4 (5.0 GT/s), pero el firmware GSP del driver nvidia la fuerza a Gen1 (2.5 GT/s) durante la inicialización. No hay parámetros de módulo que lo impidan:

- `EnablePCIeGen3=1`: No implementado en el módulo open
- `EnableGpuFirmware=0`: Resetea a Gen1 igual
- Re-inyección userspace: BAR0 bloqueado (`mmap: Invalid argument`)

## Solución

Este módulo kernel:

1. **Busca la CMP 30HX por device ID** (`10de:2189`) en cualquier bus — funciona sin importar el BDF
2. **Mapea BAR0** vía `pci_iomap()` desde ring 0 (funciona con nvidia bound)
3. **Inyecta los registros PHY Gen2** en el orden exacto probado
4. **Dispara retrain PCIe** alternando GPU y root port
5. **El link sube a Gen2** (5.0 GT/s) y se sostiene

### Hallazgo clave

El bloqueo de BAR0 es solo a nivel userspace (sysfs `resource0`). Un módulo kernel en ring 0 puede mapear BAR0 vía `pci_iomap()` aunque nvidia esté bound — el subsistema PCI lo permite.

## Características

- ✅ **Sin modificar el driver nvidia** - No requiere parches ni recompilación
- ✅ **Sin modificar el kernel** - Módulo kernel estándar
- ✅ **Auto-detección de BDF** - Busca la CMP 30HX por device ID, funciona en cualquier slot
- ✅ **Recompilación automática** - Integración con DKMS
- ✅ **Activación automática** - Servicio systemd al iniciar
- ✅ **Detección inteligente** - Si el link ya está en Gen2, no hace nada
- ✅ **Modo dry-run** - Para diagnóstico sin escribir
- ✅ **Auto-instalación de prerequisitos** - Detecta e instala headers/dkms/gcc automáticamente
- ✅ **Soporte Debian y Nobara** - Probado en ambas distros

## Requisitos

- Linux kernel 6.x+ (probado en 6.12 y 7.3)
- Driver nvidia 620.x+ (open kernel module)
- GPU NVIDIA CMP 30HX (PCI ID: 10de:2189)
- Kernel headers instalados (el instalador los instala automáticamente)
- gcc y make (el instalador los instala automáticamente)

## Instalación

### Instalación rápida (recomendada)

```bash
cd "CMP 30HX PCI-E GEN2"
sudo ./install.sh
```

El script:
1. Detecta tu distribución (Debian/Ubuntu, Fedora/Nobara, Arch)
2. Verifica e instala prerequisites automáticamente
3. Compila el módulo
4. Instala en DKMS para recompilación automática en updates de kernel
5. Crea y habilita el servicio systemd
6. Carga el módulo y verifica que Gen2 esté activo

### Opciones del instalador

```bash
sudo ./install.sh              # Instalación completa
sudo ./install.sh --dry-run    # Solo verificar prerequisites
sudo ./install.sh --uninstall  # Desinstalación completa
sudo ./install.sh --yes        # Auto-responder 'sí' a todo
```

### Instalación manual

```bash
# Compilar (en un directorio sin espacios)
mkdir /tmp/build && cp phy_gen2_injector.c Makefile /tmp/build/ && cd /tmp/build
make

# Copiar módulo
sudo cp phy_gen2_injector.ko /lib/modules/$(uname -r)/updates/dkms/
sudo depmod -a

# Cargar
sudo insmod phy_gen2_injector.ko
```

### Verificación

```bash
# Verificar estado actual
./detect.sh

# Ver link PCIe (BDF dinámico)
BDF=$(lspci -d 10de:2189 -D | awk '{print $1}' | head -1)
cat /sys/bus/pci/devices/${BDF}/current_link_speed
# Debería mostrar: 5.0 GT/s PCIe

# Ver logs del servicio
journalctl -u phy-gen2-injector -f
```

## Uso

### Verificar estado

```bash
# Ver link PCIe
BDF=$(lspci -d 10de:2189 -D | awk '{print $1}' | head -1)
cat /sys/bus/pci/devices/${BDF}/current_link_speed
cat /sys/bus/pci/devices/${BDF}/current_link_width

# Ver estado del servicio
systemctl status phy-gen2-injector

# Ver logs
journalctl -u phy-gen2-injector -f
dmesg | grep phy_gen2
```

### Ejecutar manualmente

```bash
sudo systemctl start phy-gen2-injector
```

### Parámetros del módulo

```bash
# Ver parámetros disponibles
modinfo phy_gen2_injector

# Cargar con parámetros personalizados
sudo insmod phy_gen2_injector.ko init_delay_ms=5000 max_attempts=10

# Forzar BDF específico (si hay múltiples GPUs NVIDIA)
sudo insmod phy_gen2_injector.ko cmp_bdf="0000:02:00.0"
```

Parámetros:
- `init_delay_ms`: Delay antes de la inyección (default: 3000)
- `max_attempts`: Máximo de intentos de retrain (default: 6)
- `dry_run`: Solo lectura, no escribe (default: 0)
- `cmp_bdf`: BDF explícito de la CMP 30HX (default: vacío = auto-scan por device ID)

## Distribuciones soportadas

### Debian (probado)
- Debian 13 (trixie)
- Kernel 6.12.x
- Driver nvidia 620.x+

### Nobara Linux (probado)
- Nobara (basado en Fedora)
- Kernel 7.x
- Driver nvidia 620.x+

### Otras distribuciones
El módulo debería funcionar en cualquier distribución con:
- Kernel 6.x+
- Driver nvidia open module 620.x+
- DKMS disponible (opcional pero recomendado)

## Solución de problemas

### El módulo no compila

Verifica que los kernel headers estén instalados:
```bash
# Debian/Ubuntu
sudo apt install linux-headers-$(uname -r)

# Fedora/Nobara
sudo dnf install kernel-devel-$(uname -r)

# Arch
sudo pacman -S linux-headers
```

### El link no sube a Gen2

1. Verifica que la GPU esté detectada:
   ```bash
   lspci -d 10de:2189
   ```

2. Verifica que nvidia esté cargado:
   ```bash
   lsmod | grep nvidia
   ```

3. Revisa los logs:
   ```bash
   journalctl -u phy-gen2-injector -n 50
   dmesg | grep phy_gen2
   ```

4. Ejecuta en modo dry-run para diagnosticar:
   ```bash
   sudo insmod phy_gen2_injector.ko dry_run=1
   dmesg | tail -20
   ```

5. Si hay múltiples GPUs NVIDIA y el auto-scan falla:
   ```bash
   # Ver el BDF de la CMP 30HX
   lspci -d 10de:2189 -D
   
   # Cargar con BDF explícito
   sudo insmod phy_gen2_injector.ko cmp_bdf="0000:02:00.0"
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

### Secure Boot activo

Si Secure Boot está activo, el módulo no se cargará sin firmar:
```bash
# Verificar estado
mokutil --sb-state

# Si está activo, firmar con MOK
sudo /usr/src/linux-headers-$(uname -r)/scripts/sign-file sha256 \
  /var/lib/dkms/mok.key /var/lib/dkms/mok.pub \
  phy_gen2_injector.ko
```

## Desinstalación

```bash
# Opción 1: Script integrado
sudo ./install.sh --uninstall

# Opción 2: Script standalone
sudo ./uninstall.sh

# Opción 3: Manual
sudo systemctl stop phy-gen2-injector
sudo systemctl disable phy-gen2-injector
sudo rmmod phy_gen2_injector
sudo dkms remove -m phy-gen2-injector -v 1.1 --all
sudo rm /etc/systemd/system/phy-gen2-injector.service
sudo rm /usr/local/bin/phy-gen2-injector.sh
sudo systemctl daemon-reload
```

## Arquitectura técnica

### Registros PHY utilizados

| Offset | Registro | Valor | Propósito |
|--------|----------|-------|-----------|
| 0x0008841C | PRIV_MISC_1 | 0xE0B42D00 | Configuración miscelánea PRIV |
| 0x0008872C | XVE_OVR | 0x00000006 | Override de XVE |
| 0x0008C040 | LINK_CONFIG_0 | 0x80085800 | Configuración de link |
| 0x0008C1C0 | PL_LINK_RATE | 0x00240036 | Rate de link PHY |
| 0x0008C2C0 | CYA_0 | 0x068731B3 | Configuración CYA |
| 0x00088084 | PHY_CAP | (orig & ~0xF) \| 2 | Capacidad PHY (nibble de velocidad) |
| 0x000880A8 | PHY_CTL2 | (orig & ~0xF) \| 2 | Control 2 PHY (nibble de velocidad) |

### Retrain PCIe

- LnkCtl bit 5 (0x0020) = retrain
- Alternar entre GPU y root port
- Hasta 6 intentos
- Sleep 300ms + 2200ms entre intentos

### Encoding de velocidad PCIe (LnkSta)

| Valor | Velocidad |
|-------|-----------|
| 0x1 | 2.5 GT/s (Gen1) |
| 0x2 | 5.0 GT/s (Gen2) |
| 0x3 | 8.0 GT/s (Gen3) |
| 0x4 | 16.0 GT/s (Gen4) |

## Rendimiento

### Ancho de banda PCIe

| Generación | Velocidad | Anchura | Ancho de banda teórico |
|------------|-----------|---------|------------------------|
| Gen1 | 2.5 GT/s | x4 | ~1 GB/s |
| **Gen2** | **5.0 GT/s** | **x4** | **~2 GB/s** |

Con Gen2 activo, la CMP 30HX tiene el doble de ancho de banda PCIe, lo que mejora significativamente:
- Transferencia de expertos entre GPUs en modelos MoE
- Offloading de capas del modelo
- Carga de modelos grandes
- KV cache offloading (Tier-1 RAM en elastic KV)

## Contribuciones

Las contribuciones son bienvenidas. Por favor:

1. Fork el repositorio
2. Crea una rama para tu feature (`git checkout -b feature/AmazingFeature`)
3. Commit tus cambios (`git commit -m 'Add some AmazingFeature'`)
4. Push a la rama (`git push origin feature/AmazingFeature`)
5. Abre un Pull Request

## Licencia

Este proyecto está licenciado bajo la MIT License - ver el archivo [LICENSE](LICENSE) para detalles.

## Créditos y agradecimientos

Este proyecto sería imposible sin el trabajo de la comunidad de código abierto. Ver [CREDITS.md](CREDITS.md) para atribuciones completas.

### Agradecimientos especiales

- **NGUYEN THAI HOC (@ngthaihoc)**: Por compartir gratuitamente su trabajo de desbloqueo CMP 30HX/40HX
- **Comunidad de código abierto**: Por compartir conocimiento sin restricciones
- **NVIDIA**: Por la documentación pública de registros PCIe

## Soporte

Si tienes problemas:

1. Ejecuta `./detect.sh` y revisa el output
2. Revisa los logs: `journalctl -u phy-gen2-injector -b`
3. Verifica `dmesg | grep phy_gen2`
4. Revisa la sección de solución de problemas
5. Abre un issue en GitHub

## Historial de versiones

### v1.1 (Diciembre 2026)
- Auto-detección de BDF por device ID (funciona en cualquier slot)
- Parámetro `cmp_bdf` para BDF explícito
- Auto-detección de distribución (Debian/Fedora/Nobara/Arch)
- Auto-instalación de prerequisites (kernel headers, dkms, gcc, make)
- Opción `--uninstall` integrada
- Opción `--dry-run` para verificación sin cambios
- Script `uninstall.sh` standalone
- Build en directorio sin espacios (fix para rutas con espacios)
- Fix lógica DKMS (fallback manual solo cuando DKMS falla)
- Probado en Nobara (kernel 7.3, dual GPU RTX 2060 + CMP 30HX)
- Documentación trilingüe (EN/ES/VI)

### v1.0 (Diciembre 2026)
- Versión inicial
- Inyección PHY Gen2
- Retrain PCIe automático
- Soporte DKMS
- Servicio systemd
- Detección inteligente (skip si ya está en Gen2)
- Modo dry-run para diagnóstico

## Roadmap

- [x] Soporte para múltiples BDFs (auto-scan)
- [x] Auto-instalación de prerequisites
- [x] Desinstalación limpia
- [x] Documentación trilingüe (EN/ES/VI)
- [ ] Soporte para CMP 40HX (TU106)
- [ ] Soporte para más GPUs de mining
- [ ] Interfaz gráfica para gestión
- [ ] Soporte para Secure Boot (firmado de módulos)
- [ ] Tests automatizados en más distribuciones

---

**Nota**: Este proyecto está destinado para uso educativo e investigación. Úsalo bajo tu propio riesgo. El autor no se hace responsable de daños a hardware o sistemas.