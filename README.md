# CMP 30HX PCIe Gen2 Unlock

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Platform](https://img.shields.io/badge/Platform-Linux-blue.svg)](https://kernel.org)
[![GPU](https://img.shields.io/badge/GPU-NVIDIA%20CMP%2030HX-green.svg)](https://nvidia.com)
[![PCIe](https://img.shields.io/badge/PCIe-Gen2%20x4%20(5.0%20GT%2Fs)-orange.svg)](https://pcisig.com)

**Desbloquea PCIe Gen2 (5.0 GT/s) en NVIDIA CMP 30HX (TU116) para Linux**

> **Créditos**: Basado en el trabajo de [NGUYEN THAI HOC (@ngthaihoc)](https://github.com/ngthaihoc/CMP30HXmodtoGEN2) y la comunidad de código abierto. Ver [CREDITS.md](CREDITS.md) para atribuciones completas.

## Descripción

Este proyecto contiene un módulo kernel `phy_gen2_injector.ko` que desbloquea PCIe Gen2 (5.0 GT/s x4) en la GPU NVIDIA CMP 30HX (TU116), duplicando el ancho de banda PCIe de 2.5 GT/s a 5.0 GT/s.

## Problema

La CMP 30HX es capaz de operar a PCIe Gen2 x4 (5.0 GT/s), pero el firmware GSP del driver nvidia la fuerza a Gen1 (2.5 GT/s) durante la inicialización. No hay parámetros de módulo que lo impidan:

- `EnablePCIeGen3=1`: No implementado en el módulo open
- `EnableGpuFirmware=0`: Resetea a Gen1 igual
- Re-inyección userspace: BAR0 bloqueado (`mmap: Invalid argument`)

## Solución

Este módulo kernel:

1. **Mapea BAR0** vía `pci_iomap()` desde ring 0 (funciona con nvidia bound)
2. **Inyecta los registros PHY Gen2** en el orden exacto probado
3. **Dispara retrain PCIe** alternando GPU y root port
4. **El link sube a Gen2** (5.0 GT/s) y se sostiene

### Hallazgo clave

El bloqueo de BAR0 es solo a nivel userspace (sysfs `resource0`). Un módulo kernel en ring 0 puede mapear BAR0 vía `pci_iomap()` aunque nvidia esté bound — el subsistema PCI lo permite.

## Características

- ✅ **Sin modificar el driver nvidia** - No requiere parches ni recompilación
- ✅ **Sin modificar el kernel** - Módulo kernel estándar
- ✅ **Recompilación automática** - Integración con DKMS
- ✅ **Activación automática** - Servicio systemd al iniciar
- ✅ **Detección inteligente** - Si el link ya está en Gen2, no hace nada
- ✅ **Modo dry-run** - Para diagnóstico sin escribir
- ✅ **Soporte Debian y Nobara** - Probado en ambas distros

## Requisitos

- Linux kernel 6.x (probado en 6.12)
- Driver nvidia 620.x+ (open kernel module)
- GPU NVIDIA CMP 30HX (PCI ID: 10de:2189)
- Kernel headers instalados
- gcc y make

## Requisitos

- Linux kernel 6.x (probado en 6.12)
- Driver nvidia 620.x+ (open kernel module)
- GPU NVIDIA CMP 30HX (PCI ID: 10de:2189)
- Kernel headers instalados
- gcc y make

## Instalación

### Instalación rápida (recomendada)

```bash
git clone https://github.com/tu-usuario/cmp30hx-gen2-unlock.git
cd cmp30hx-gen2-unlock
sudo ./install.sh
```

El script:
1. Verifica prerequisites
2. Compila el módulo
3. Instala en DKMS (si está disponible) para recompilación automática
4. Crea el servicio systemd
5. Habilita el servicio para que se ejecute al iniciar

### Instalación manual

```bash
# Compilar
make

# Copiar módulo
sudo cp phy_gen2_injector.ko /lib/modules/$(uname -r)/updates/dkms/
sudo depmod -a

# Cargar
sudo insmod phy_gen2_injector.ko
```

### Verificación

```bash
# Detectar estado actual
./detect.sh

# Ver link PCIe
cat /sys/bus/pci/devices/0000:01:00.0/current_link_speed
# Debería mostrar: 5.0 GT/s PCIe

# Ver logs del servicio
journalctl -u phy-gen2-injector -f
```

## Uso

### Verificar estado

```bash
# Ver link PCIe
cat /sys/bus/pci/devices/0000:01:00.0/current_link_speed
cat /sys/bus/pci/devices/0000:01:00.0/current_link_width

# Ver estado del servicio
systemctl status phy-gen2-injector

# Ver logs
journalctl -u phy-gen2-injector -f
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
```

Parámetros:
- `init_delay_ms`: Delay antes de la inyección (default: 3000)
- `max_attempts`: Máximo de intentos de retrain (default: 6)
- `dry_run`: Solo lectura, no escribe (default: 0)

## Distribuciones soportadas

### Debian (probado)
- Debian 13 (trixie)
- Kernel 6.12.x
- Driver nvidia 620.x+

### Nobara Linux (preparado)
- Nobara (basado en Fedora)
- Kernel 6.x
- Driver nvidia 620.x+
- Ver `NOBARA_QUICKSTART.md` para instrucciones específicas

### Otras distribuciones
El módulo debería funcionar en cualquier distribución con:
- Kernel 6.x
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

### El servicio no se ejecuta al iniciar

```bash
# Verificar que esté habilitado
systemctl is-enabled phy-gen2-injector

# Habilitar si es necesario
sudo systemctl enable phy-gen2-injector

# Ver logs del boot
journalctl -u phy-gen2-injector -b
```

## Desinstalación

```bash
# Detener y deshabilitar servicio
sudo systemctl stop phy-gen2-injector
sudo systemctl disable phy-gen2-injector

# Remover módulo
sudo rmmod phy_gen2_injector

# Si se instaló con DKMS
sudo dkms remove -m phy-gen2-injector -v 1.0 --all

# Remover archivos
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

### v1.0 (Diciembre 2026)
- Versión inicial
- Inyección PHY Gen2
- Retrain PCIe automático
- Soporte DKMS
- Servicio systemd
- Detección inteligente (skip si ya está en Gen2)
- Modo dry-run para diagnóstico

## Roadmap

- [ ] Soporte para CMP 40HX (TU106)
- [ ] Soporte para más GPUs de mining
- [ ] Interfaz gráfica para gestión
- [ ] Soporte para Secure Boot (firmado de módulos)
- [ ] Tests automatizados en más distribuciones

---

**Nota**: Este proyecto está destinado para uso educativo e investigación. Úsalo bajo tu propio riesgo. El autor no se hace responsable de daños a hardware o sistemas.