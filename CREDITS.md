# Credits and Acknowledgments

This project would not be possible without the open-source community. We deeply thank all developers who shared their knowledge and effort to unlock the potential of NVIDIA CMP GPUs.

**Language**: [English](CREDITS.md) | [Español](CREDITS.es.md) | [Tiếng Việt](CREDITS.vi.md)

## Main repositories used

### 1. CMP30HXmodtoGEN2
- **Author**: NGUYEN THAI HOC (@ngthaihoc)
- **Repository**: https://github.com/ngthaihoc/CMP30HXmodtoGEN2
- **License**: MIT
- **Contribution**: 
  - `Setup_CMP30HX_LinuxAIO.sh` script with the PHY injection sequence
  - `linux-mmio/mmio_injector.c` tool for direct PHY register access
  - Documentation of the Gen2 unlock process
  - Windows and Linux support
- **Special thanks**: For sharing this free solution developed during their university years

### 2. cmp40hx-unlocker
- **Author**: @quangduyitx
- **Repository**: https://github.com/quangduyitx/cmp40hx-unlocker
- **License**: Not specified
- **Contribution**:
  - GUI and CLI tool for CMP 40HX unlock
  - Reference for Linux unlock techniques
  - Resizable BAR and performance optimization support

### 3. cmp30hx-cmp40hx-cmp50hx-unlock
- **Author**: @e1magic
- **Repository**: https://github.com/e1magic/cmp30hx-cmp40hx-cmp50hx-unlock
- **License**: Not specified
- **Contribution**:
  - PLM/SPEED/PCI-E Gen2 unlock experiments
  - Reference for alternative techniques

### 4. CMP40HX-Unlock
- **Author**: @a1092595196
- **Repository**: https://github.com/a1092595196/CMP40HX-Unlock
- **License**: Not specified
- **Contribution**:
  - C implementation of the unlock
  - Reference for low-level approaches

## Community and documentation

### NVIDIA Developer Forums
- Discussions on GSP firmware and PHY control
- Official PCIe register documentation
- Threads on CMP 30HX and driver limitations

### Linux Kernel Mailing List
- Discussions on `pci_iomap()` and BAR0 access from ring 0
- PCI subsystem documentation

### Mining and LLM communities
- Shared experiences on PCIe performance
- Optimization techniques for mining GPUs

## Specific contributions to this project

### Original research (December 2026)
- **Discovery**: The BAR0 block is only at userspace level (sysfs `resource0`)
- **Insight**: A kernel module in ring 0 can map BAR0 via `pci_iomap()` even when nvidia is bound
- **Implementation**: Kernel module `phy_gen2_injector.ko` that re-injects Gen2 PHY post-init
- **Validation**: Extensive testing on Debian 13 (kernel 6.12) with nvidia driver 620.70.10, and Nobara (kernel 7.3) with dual GPU RTX 2060 + CMP 30HX

### PHY registers discovered
Based on @ngthaihoc's work and NVIDIA documentation:

| Offset | Register | Purpose |
|--------|----------|-----------|
| 0x0008841C | PRIV_MISC_1 | PRIV miscellaneous config |
| 0x0008872C | XVE_OVR | XVE override |
| 0x0008C040 | LINK_CONFIG_0 | Link configuration |
| 0x0008C1C0 | PL_LINK_RATE | PHY link rate |
| 0x0008C2C0 | CYA_0 | CYA configuration |
| 0x00088084 | PHY_CAP | PHY capability (speed nibble) |
| 0x000880A8 | PHY_CTL2 | PHY control 2 (speed nibble) |

### PCIe retrain sequence
Based on PCIe standard and experimentation:
- LnkCtl bit 5 (0x0020) = retrain
- Alternate between GPU and root port
- Up to 6 attempts with 300ms + 2200ms delays

## Licenses

### This project's code
MIT License - See `LICENSE` file for full details.

### Third-party code
- **Setup_CMP30HX_LinuxAIO.sh**: MIT License (© NGUYEN THAI HOC)
- **PHY registers and sequences**: Based on public documentation and experimentation
- **Retrain techniques**: PCIe standard, no license restriction

## Special thanks

To **NGUYEN THAI HOC (@ngthaihoc)** for:
- Freely sharing their work developed during university years
- Documenting the complete unlock process
- Creating tools for Windows and Linux
- Inspiring the community to explore the potential of these GPUs

To the **open-source community** for:
- Sharing knowledge without restrictions
- Documenting experiences and failures
- Creating useful tools and scripts
- Encouraging exploration of artificially "limited" hardware

## Note on responsible use

This project is intended for:
- ✅ Academic research
- ✅ Performance optimization on own systems
- ✅ Education on PCIe architecture and GPUs
- ✅ Personal use of legitimately acquired CMP GPUs

**NOT intended for**:
- ❌ Violation of NVIDIA terms of service
- ❌ Use in production environments without testing
- ❌ Commercial purposes without appropriate license
- ❌ Damage to hardware or systems

## Contact and support

For questions about this project:
- Open an issue in the repository
- Check documentation in `README.md`
- Review `NOBARA_QUICKSTART.md` for specific installation

For @ngthaihoc's original work:
- https://github.com/ngthaihoc/CMP30HXmodtoGEN2
- Donations: MoMo (see original README)

---

**Date**: December 2026  
**Version**: 1.1  
**Maintained by**: OpenCode Contributors