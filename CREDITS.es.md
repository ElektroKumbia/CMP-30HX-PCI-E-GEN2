# Créditos y Agradecimientos

Este proyecto sería imposible sin el trabajo de la comunidad de código abierto. Agradecemos profundamente a todos los desarrolladores que compartieron su conocimiento y esfuerzo para desbloquear el potencial de las GPUs NVIDIA CMP.

**Idioma**: [English](CREDITS.md) | [Español](CREDITS.es.md) | [Tiếng Việt](CREDITS.vi.md)

## Repositorios principales utilizados

### 1. CMP30HXmodtoGEN2
- **Autor**: NGUYEN THAI HOC (@ngthaihoc)
- **Repositorio**: https://github.com/ngthaihoc/CMP30HXmodtoGEN2
- **Licencia**: MIT
- **Contribución**: 
  - Script `Setup_CMP30HX_LinuxAIO.sh` con la secuencia de inyección PHY
  - Herramienta `linux-mmio/mmio_injector.c` para acceso directo a registros PHY
  - Documentación del proceso de desbloqueo Gen2
  - Soporte para Windows y Linux
- **Agradecimiento especial**: Por compartir esta solución gratuita desarrollada durante sus años universitarios

### 2. cmp40hx-unlocker
- **Autor**: @quangduyitx
- **Repositorio**: https://github.com/quangduyitx/cmp40hx-unlocker
- **Licencia**: No especificada
- **Contribución**:
  - Herramienta GUI y CLI para desbloquear CMP 40HX
  - Referencia para técnicas de desbloqueo en Linux
  - Soporte para Resizable BAR y optimizaciones de rendimiento

### 3. cmp30hx-cmp40hx-cmp50hx-unlock
- **Autor**: @e1magic
- **Repositorio**: https://github.com/e1magic/cmp30hx-cmp40hx-cmp50hx-unlock
- **Licencia**: No especificada
- **Contribución**:
  - Experimentos de desbloqueo PLM/SPEED/PCI-E Gen2
  - Referencia para técnicas alternativas

### 4. CMP40HX-Unlock
- **Autor**: @a1092595196
- **Repositorio**: https://github.com/a1092595196/CMP40HX-Unlock
- **Licencia**: No especificada
- **Contribución**:
  - Implementación en C del desbloqueo
  - Referencia para approaches de bajo nivel

## Comunidad y documentación

### NVIDIA Developer Forums
- Discusiones sobre GSP firmware y control de PHY
- Documentación oficial de registros PCIe
- Threads sobre CMP 30HX y limitaciones de driver

### Linux Kernel Mailing List
- Discusiones sobre `pci_iomap()` y acceso a BAR0 desde ring 0
- Documentación del subsistema PCI

### Comunidades de mining y LLMs
- Experiencias compartidas sobre rendimiento PCIe
- Técnicas de optimización para GPUs de mining

## Contribuciones específicas a este proyecto

### Investigación original (Diciembre 2026)
- **Descubrimiento**: El bloqueo de BAR0 es solo a nivel userspace (sysfs `resource0`)
- **Insight**: Un módulo kernel en ring 0 puede mapear BAR0 vía `pci_iomap()` aunque nvidia esté bound
- **Implementación**: Módulo kernel `phy_gen2_injector.ko` que re-inyecta PHY Gen2 post-init
- **Validación**: Testing extensivo en Debian 13 (kernel 6.12) con driver nvidia 620.70.10, y Nobara (kernel 7.3) con dual GPU RTX 2060 + CMP 30HX

### Registros PHY descubiertos
Basado en el trabajo de @ngthaihoc y documentación de NVIDIA:

| Offset | Registro | Propósito |
|--------|----------|-----------|
| 0x0008841C | PRIV_MISC_1 | Configuración miscelánea PRIV |
| 0x0008872C | XVE_OVR | Override de XVE |
| 0x0008C040 | LINK_CONFIG_0 | Configuración de link |
| 0x0008C1C0 | PL_LINK_RATE | Rate de link PHY |
| 0x0008C2C0 | CYA_0 | Configuración CYA |
| 0x00088084 | PHY_CAP | Capacidad PHY (nibble de velocidad) |
| 0x000880A8 | PHY_CTL2 | Control 2 PHY (nibble de velocidad) |

### Secuencia de retrain PCIe
Basado en el estándar PCIe y experimentación:
- LnkCtl bit 5 (0x0020) = retrain
- Alternar entre GPU y root port
- Hasta 6 intentos con delays de 300ms + 2200ms

## Licencias

### Código de este proyecto
MIT License - Ver archivo `LICENSE` para detalles completos.

### Código de terceros
- **Setup_CMP30HX_LinuxAIO.sh**: MIT License (© NGUYEN THAI HOC)
- **Registros PHY y secuencias**: Basado en documentación pública y experimentación
- **Técnicas de retrain**: Estándar PCIe, sin restricción de licencia

## Agradecimientos especiales

A **NGUYEN THAI HOC (@ngthaihoc)** por:
- Compartir gratuitamente su trabajo desarrollado durante sus años universitarios
- Documentar el proceso completo de desbloqueo
- Crear herramientas para Windows y Linux
- Inspirar a la comunidad a explorar el potencial de estas GPUs

A la **comunidad de código abierto** por:
- Compartir conocimiento sin restricciones
- Documentar experiencias y fallos
- Crear herramientas y scripts útiles
- Fomentar la exploración de hardware "limitado" artificialmente

## Nota sobre el uso responsable

Este proyecto está destinado para:
- ✅ Investigación académica
- ✅ Optimización de rendimiento en sistemas propios
- ✅ Educación sobre arquitectura PCIe y GPUs
- ✅ Uso personal de GPUs CMP adquiridas legítimamente

**NO está destinado para**:
- ❌ Violación de términos de servicio de NVIDIA
- ❌ Uso en entornos de producción sin testing
- ❌ Fines comerciales sin licencia appropriately
- ❌ Daño a hardware o sistemas

## Contacto y soporte

Para preguntas sobre este proyecto:
- Abrir un issue en el repositorio
- Consultar la documentación en `README.md`
- Revisar `NOBARA_QUICKSTART.md` para instalación específica

Para el trabajo original de @ngthaihoc:
- https://github.com/ngthaihoc/CMP30HXmodtoGEN2
- Donaciones: MoMo (ver README original)

---

**Fecha**: Diciembre 2026  
**Versión**: 1.1  
**Mantenido por**: OpenCode Contributors