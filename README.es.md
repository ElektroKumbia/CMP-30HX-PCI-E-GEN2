# CMP 30HX PCIe Gen2 Unlock

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Platform](https://img.shields.io/badge/Platform-Linux-blue.svg)](https://kernel.org)
[![GPU](https://img.shields.io/badge/GPU-NVIDIA%20CMP%2030HX-green.svg)](https://nvidia.com)
[![PCIe](https://img.shields.io/badge/PCIe-Gen2%20x4%20(5.0%20GT%2Fs)-orange.svg)](https://pcisig.com)

**Desbloquea PCIe Gen2 (5.0 GT/s) en NVIDIA CMP 30HX (TU116) para Linux**

> **Créditos**: Basado en el trabajo de [NGUYEN THAI HOC (@ngthaihoc)](https://github.com/ngthaihoc/CMP30HXmodtoGEN2) y la comunidad de código abierto. Ver [CREDITS.md](CREDITS.md) para atribuciones completas.

**Idioma**: [English](README.md) | [Español](README.es.md) | [Tiếng Việt](README.vi.md)

## Documentación

| Documento | Propósito |
|-----------|-----------|
| [ARCHITECTURE.md](ARCHITECTURE.md) | Diseño, componentes, flujo de datos, rutas de recuperación |
| [SECURITY.md](SECURITY.md) | Mecanismos de seguridad y riesgos residuales (BAR0) |
| [COMPATIBILITY.md](COMPATIBILITY.md) | Matriz de drivers/kernels verificados |
| [TESTING.md](TESTING.md) | Cómo ejecutar tests unitarios/de instalador/físicos |
| [CHANGELOG.md](CHANGELOG.md) | Lista completa de cambios v2.0 |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Reglas de desarrollo y estilo |
| [docs/REGISTER_SEQUENCE.md](docs/REGISTER_SEQUENCE.md) | Secuencia exacta de registros PHY + advertencias |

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
- ✅ **Auto-detección de BDF** - Busca la CMP 30HX por device ID en **todos los dominios PCI**, funciona en cualquier slot
- ✅ **Recompilación automática** - Integración con DKMS
- ✅ **Activación automática** - Servicio systemd al iniciar + regla udev para hotplug
- ✅ **Detección inteligente** - Si el link ya está en Gen2, no hace nada
- ✅ **Modo dry-run** - Para diagnóstico sin escribir
- ✅ **Snapshots de registros** - Estado PHY original guardado antes de cualquier escritura (punto de recuperación)
- ✅ **Rollback automático** - Cualquier fallo restaura solo los registros escritos, verificado
- ✅ **Restauración opcional al descargar** - `restore_on_exit` (default OFF): `PHY_CAP`/`PHY_CAP_AUX` son write-1-to-set y no pueden limpiarse; el reinicio es la vía de recuperación confiable (ver SECURITY.md)
- ✅ **Seguro con múltiples tarjetas** - Se niega a adivinar cuando hay varios CMPs; `cmp_bdf` explícito selecciona uno
- ✅ **Auto-habilitación del dispositivo** - Llama `pci_enable_device()` por sí mismo (no depende de nvidia)
- ✅ **Validación estricta** - Parámetros, BDF, longitud de BAR0, identidad del chip, todo verificado
- ✅ **Auto-instalación de prerequisitos** - Detecta e instala headers/dkms/gcc (con aprobación)
- ✅ **Instalador idempotente** - Seguro de re-ejecutar; `--dry-run` no invasivo
- ✅ **Diagnósticos** - `detect.sh` (rápido) y `diagnose.sh` (completo, `--json`)
- ✅ **Soporte Debian y Nobara** - Probado en ambas distros

Ver [CHANGELOG.md](CHANGELOG.md) para la lista completa de cambios v2.0 y
[ARCHITECTURE.md](ARCHITECTURE.md) / [SECURITY.md](SECURITY.md) para detalles de
diseño y seguridad.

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
- `init_delay_ms`: Delay antes de la inyección, 0-60000 (default: 3000)
- `max_attempts`: Máximo de intentos de retrain, 1-20 (default: 6)
- `dry_run`: Solo lectura, no escribe, 0/1 (default: 0)
- `cmp_bdf`: BDF explícito de la CMP 30HX, formato `DDDD:BB:DD.F` (default: vacío = auto-detección en todos los dominios)
- `restore_on_exit`: Intentar restaurar registros PHY originales en `rmmod`, 0/1 (default: 0 = no restaurar; `PHY_CAP`/`PHY_CAP_AUX` son write-1-to-set y no pueden limpiarse, y un rollback parcial puede dejar la tarjeta fuera del bus — el reinicio es la vía de recuperación confiable. Ver SECURITY.md)
- `strict_bar0`: Rechazar escritura si el driver nvidia está bound, 0/1 (default: 0)

> **Nota:** con múltiples tarjetas CMP 30HX presentes y sin `cmp_bdf`, el módulo
> se niega a adivinar y lista los candidatos. Establece `cmp_bdf` para seleccionar una.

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

## Cómo funciona el módulo kernel

Esta sección explica los internals de `phy_gen2_injector.ko` para que puedas entender, auditar y confiar en lo que hace a tu hardware.

### Contexto: ¿por qué la tarjeta está bloqueada en Gen1?

La CMP 30HX (silicio TU116) es físicamente capaz de PCIe Gen2 x4 (5.0 GT/s por lane). Sin embargo, el firmware **GSP (GPU System Processor)** del driver nvidia fuerza el link PCIe a Gen1 (2.5 GT/s) durante la inicialización del driver. Esta es una política a nivel de firmware, no una limitación de hardware, y no hay forma soportada de anularla:

- `EnablePCIeGen3=1`: no implementado en el módulo kernel open
- `EnableGpuFirmware=0`: desactiva GSP pero igualmente resetea el link a Gen1
- Acceso BAR0 desde userspace: bloqueado por el driver (`mmap: Invalid argument`)

Resultado: la tarjeta corre a la mitad de su ancho de banda PCIe potencial (~1 GB/s en vez de ~2 GB/s en x4).

### La clave

El bloqueo de BAR0 se aplica **solo a nivel de userspace**. El driver rechaza el `mmap()` del archivo sysfs `resource0`, y el handler de mmap del módulo open rechaza el acceso desde userspace. Pero esta es una política de software, no un bloqueo de hardware.

Un módulo kernel corriendo en **ring 0** puede mapear BAR0 directamente con `pci_iomap()`, incluso mientras el driver nvidia está bound al dispositivo. El subsistema PCI lo permite — los drivers del kernel hacen este tipo de acceso MMIO todo el tiempo. Una vez que podemos escribir en BAR0, podemos reprogramar el PHY.

### Operación del módulo, paso a paso

Cuando se carga `phy_gen2_injector.ko` (`insmod`/`modprobe`), su `phy_init()` ejecuta:

1. **Encontrar el dispositivo.** Escanea todos los buses/slots PCI buscando vendor `0x10de` (NVIDIA) + device `0x2189` (CMP 30HX). Esto hace al módulo agnóstico al BDF — funciona sin importar en qué slot esté la tarjeta. Un parámetro opcional `cmp_bdf=` permite forzar una dirección específica.

2. **Salida temprana si ya está desbloqueado.** Lee el registro PCIe Link Status (LnkSta). Si el campo de velocidad ya lee `2` (Gen2), el módulo no hace nada y sale limpio. Esto lo hace seguro de cargar repetidamente.

3. **Mapear BAR0.** Llama `pci_iomap(gpu, 0, 0)` para mapear el BAR0 de la GPU (la ventana de registros MMIO) al espacio de direcciones virtual del kernel. Si falla, usa `ioremap()` como fallback. BAR0 contiene los registros de control de la GPU, incluido el PHY.

4. **Esperar a que nvidia termine de inicializar.** Duerme `init_delay_ms` (default 3000 ms). El driver nvidia fuerza Gen1 *durante* su init; debemos dejar que termine antes de reprogramar el PHY, o nvidia sobrescribiría nuestros cambios.

5. **Inyectar la configuración PHY Gen2.** Escribe una secuencia específica de valores en los registros PHY de BAR0 (ver tabla de registros abajo). Esto reprograma la velocidad de link objetivo del PHY de Gen1 a Gen2.

6. **Verificar la inyección.** Lee de vuelta `PHY_CAP` y `PHY_CTL2` y confirma que su nibble de velocidad equals `2`. Si la verificación falla, el módulo aborta con error y deja el link en Gen1 (sin daño).

7. **Disparar el retrain PCIe.** Setea el bit **Retrain Link** (bit 5) en el registro PCIe Link Control. Esto le dice al link partner renegociar velocidad y anchura. El módulo alterna el retrain entre el endpoint de la GPU y su root port upstream, porque cualquiera de los dos lados puede iniciar la renegociación.

8. **Confirmar éxito.** Después de cada intento de retrain, lee LnkSta de nuevo. Cuando el campo de velocidad lee `2`, el link ahora es Gen2 (5.0 GT/s) y el módulo reporta éxito. Reintenta hasta `max_attempts` (default 6) veces, durmiendo 300 ms + 2200 ms entre intentos.

### Secuencia de inyección de registros PHY

Estos son los offsets de BAR0 escritos durante el paso 5, en orden. Los valores provienen de la secuencia de programación PHY del TU116 documentada por la comunidad (ver [CREDITS.md](CREDITS.es.md)):

| Offset | Registro | Valor escrito | Propósito |
|--------|----------|---------------|-----------|
| `0x0008841C` | PRIV_MISC_1 | `0xE0B42D00` | Desbloquear config miscelánea PRIV |
| `0x0008872C` | XVE_OVR | `0x00000006` | Override XVE (habilitar escrituras PHY) |
| `0x0008C040` | LINK_CONFIG_0 | `0x80085800` | Configuración de link |
| `0x0008C1C0` | PL_LINK_RATE | `0x00240036` | Objetivo de rate de link PHY |
| `0x0008C2C0` | CYA_0 | `0x068731B3` | Configuración CYA (clock/PLL) |
| `0x00088084` | PHY_CAP | `(orig & ~0xF) \| 2` | Setear nibble de velocidad a 2 (Gen2) |
| `0x000880A4` | PHY_CAP_AUX | `0x00000006` | PHY cap auxiliar |
| `0x000880F0` | PHY_CAP_AUX2 | `0x00000006` | PHY cap auxiliar 2 |
| `0x000880A8` | PHY_CTL2 | `(orig & ~0xF) \| 2` | Setear nibble de velocidad a 2 (Gen2) |

Las escrituras a `PHY_CAP` y `PHY_CTL2` preservan los upper 28 bits del registro y solo cambian el nibble bajo (el objetivo de velocidad) a `2`.

### Mecanismo de retrain PCIe

El registro **Link Control** PCIe (config space, offset `0x10` desde la capacidad PCIe) tiene un bit **Retrain Link** en el bit 5 (`0x0020`). Escribir `1` en él fuerza al link físico a renegociar su velocidad y anchura con el link partner.

El módulo alterna entre:
- **El endpoint de la GPU** (dispositivo estilo `0000:02:00.0`)
- **El root port upstream** (el bridge PCI sobre la GPU, ej. `0000:00:06.0`)

Alternar importa porque el retrain puede ser iniciado desde cualquiera de los dos lados del link, y algunos root ports solo responden a requests de retrain desde su propio lado. Después de cada intento el módulo lee **Link Status** (LnkSta, offset `0x12`) para chequear la velocidad negociada.

### Encoding de velocidad PCIe (LnkSta)

Los lower 4 bits del registro Link Status codifican la velocidad negociada:

| Valor | Velocidad | Notas |
|-------|-----------|-------|
| `0x1` | 2.5 GT/s | Gen1 (el default bloqueado) |
| `0x2` | 5.0 GT/s | **Gen2 (nuestro objetivo)** |
| `0x3` | 8.0 GT/s | Gen3 |
| `0x4` | 16.0 GT/s | Gen4 |

### Por qué esto es seguro (y dónde está el riesgo residual)

- **Sin modificar driver ni kernel.** Es un módulo loadable standalone; el driver nvidia y el kernel quedan intactos.
- **Sin flashear firmware.** Solo escribe registros PHY volátiles en BAR0. Nada se persiste al firmware de la GPU.
- **Snapshots + rollback.** Antes de cualquier escritura, el módulo guarda el valor original de cada registro que va a modificar. Si alguna escritura, verificación o retrain falla, restaura **solo los registros que realmente escribió**, en orden inverso, verificando cada restauración. Ver [SECURITY.md](SECURITY.md).
- **Restauración al descargar (opcional, default OFF).** `PHY_CAP` y `PHY_CAP_AUX` son write-1-to-set / latching: una vez escritas las valores Gen2 no pueden limpiarse con una escritura de rollback, y un rollback parcial puede dejar la tarjeta fuera del bus PCIe (observado en el hardware probado). Por eso `restore_on_exit` vale `0` por defecto — tras `rmmod` la tarjeta mantiene su configuración Gen2. La vía de recuperación confiable a Gen1 es un **reinicio** (los registros PHY son volátiles). Activar `restore_on_exit=1` es posible pero best-effort y riesgoso; ver [SECURITY.md](SECURITY.md).
- **Targeting quirúrgico del dispositivo.** El módulo solo toca el dispositivo que matchea `10de:2189`. Con varios CMPs presentes se niega a adivinar a menos que des un `cmp_bdf` explícito. Otros GPUs nunca son tocados.
- **Falla seguro.** Si el snapshot no puede guardarse, la inyección nunca comienza. Si la verificación falla, se ejecuta el rollback. No hay estado "medio desbloqueado" silencioso.
- **Idempotente.** Cargarlo cuando el link ya está en Gen2 es un no-op.

**Riesgo residual — acceso BAR0 mientras nvidia está bound.** El módulo mapea BAR0 con `pci_iomap()` y hace MMIO mientras el driver nvidia puede estar usando también el dispositivo. **Una mapping exitosa NO es prueba de que el acceso esté coordinado con nvidia** — no hay un lock compartido. La inyección es una secuencia corta y single-shot después de `init_delay_ms`, y el módulo no hace MMIO concurrente por su cuenta, pero el riesgo residual es aceptado por el proyecto. Si requieres seguridad estricta, establece `strict_bar0=1` (rechaza escribir mientras nvidia está bound) o ejecuta la inyección con nvidia descargado. Detalles completos en [SECURITY.md](SECURITY.md).

### Limitaciones y advertencias

- **Requiere el driver nvidia cargado.** El módulo mapea BAR0 después de que nvidia se inicializó; si nvidia no está cargado, el servicio espera hasta 60 s.
- **Solo TU116 / CMP 30HX.** Los offsets de registros PHY son específicos de este silicio. Otros GPUs de mining (CMP 40HX, etc.) tienen layouts diferentes y no son soportados por este módulo.
- **Sensible a la versión del driver.** Los offsets y valores de registros fueron validados contra nvidia driver 620.x+. Un update mayor del driver podría cambiar el layout PHY; en ese caso la inyección fallaría la verificación y el link quedaría en Gen1 (seguro, pero sin unlock). Chequea `dmesg | grep phy_gen2` después de updates del driver.
- **Gen2 es el techo.** El PHY del TU116 en esta tarjeta no irá más allá de Gen2 aunque el silicio soporte más; la inyección targetea Gen2 específicamente.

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

### v2.0 (Diciembre 2026) — release de hardening
- **Snapshots de registros** antes de cualquier escritura PHY (punto de recuperación para los 9 registros modificados + LnkCtl)
- **Rollback automático** en cualquier fallo: restaura solo los registros escritos, verificado, reporta completo/parcial
- **Restauración opcional en `rmmod`** (`restore_on_exit`, default OFF — los registros latching no pueden limpiarse; el reinicio es la vía de recuperación confiable)
- **Detección PCI multi-dominio** (ya no solo dominio 0)
- **Manejo explícito de múltiples tarjetas** (se niega a adivinar con varios CMPs)
- **Auto-habilitación del dispositivo** (`pci_enable_device()`; v1.1 dependía de nvidia)
- **Validación estricta de parámetros/BDF** con límites documentados
- **Separación velocidad/anchura** (LnkCap vs LnkSta decodificados independientemente)
- **Abstracción de mapping BAR0** con unmap correcto + validación de longitud
- **Opción `strict_bar0`** para rechazar escrituras mientras nvidia está bound
- **Fixes** PL_LINK_RATE read-back (bits 20-21 son un par strobe/status), fuga de referencia del root port, función de unmap incorrecta
- **Nuevas herramientas:** `diagnose.sh` (con `--json`), `detect.sh` reescrito, `benchmark.sh`
- **Instalador v2:** `--dry-run` no invasivo, idempotente, aprobación de dependencias, matriz de compatibilidad, detección de Secure Boot, desinstalación que reporta errores
- **Tests:** unit tests (lógica pura), suite de tests del instalador, matriz de regresión (R01-R18)
- **Docs:** ARCHITECTURE, SECURITY, TESTING, COMPATIBILITY, CONTRIBUTING, CHANGELOG, REGISTER_SEQUENCE
- **CI:** GitHub Actions (build, lint, tests)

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

- [x] Soporte para múltiples BDFs (auto-scan, todos los dominios PCI)
- [x] Auto-instalación de prerequisites (con aprobación)
- [x] Desinstalación limpia (reporta errores)
- [x] Documentación trilingüe (EN/ES/VI)
- [x] Snapshots de registros + rollback automático
- [x] Restauración opcional al descargar el módulo (`restore_on_exit`, default OFF)
- [x] Suites de tests unitarios + instalador
- [x] CI (build, lint, tests)
- [x] Detección de Secure Boot + guía MOK
- [ ] Verificación física Gen2 en hardware objetivo (ver TESTING.md / COMPATIBILITY.md)
- [ ] Soporte para CMP 40HX (TU106)
- [ ] Soporte para más GPUs de mining
- [ ] Interfaz gráfica para gestión
- [ ] Tests automatizados en más distribuciones

---

**Nota**: Este proyecto está destinado para uso educativo e investigación. Úsalo bajo tu propio riesgo. El autor no se hace responsable de daños a hardware o sistemas.