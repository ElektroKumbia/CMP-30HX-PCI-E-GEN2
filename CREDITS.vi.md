# Ghi công và Cảm ơn

Dự án này không thể thực hiện được nếu không có cộng đồng mã nguồn mở. Chúng tôi chân thành cảm ơn tất cả các nhà phát triển đã chia sẻ kiến thức và nỗ lực để mở khóa tiềm năng của GPU NVIDIA CMP.

**Ngôn ngữ**: [English](CREDITS.md) | [Español](CREDITS.es.md) | [Tiếng Việt](CREDITS.vi.md)

## Các repository chính được sử dụng

### 1. CMP30HXmodtoGEN2
- **Tác giả**: NGUYEN THAI HOC (@ngthaihoc)
- **Repository**: https://github.com/ngthaihoc/CMP30HXmodtoGEN2
- **Giấy phép**: MIT
- **Đóng góp**: 
  - Script `Setup_CMP30HX_LinuxAIO.sh` với trình tự nạp PHY
  - Công cụ `linux-mmio/mmio_injector.c` để truy cập trực tiếp thanh ghi PHY
  - Tài liệu quy trình mở khóa Gen2
  - Hỗ trợ Windows và Linux
- **Cảm ơn đặc biệt**: Vì đã miễn phí chia sẻ giải pháp này được phát triển trong những năm đại học

### 2. cmp40hx-unlocker
- **Tác giả**: @quangduyitx
- **Repository**: https://github.com/quangduyitx/cmp40hx-unlocker
- **Giấy phép**: Không xác định
- **Đóng góp**:
  - Công cụ GUI và CLI để mở khóa CMP 40HX
  - Tham khảo kỹ thuật mở khóa trên Linux
  - Hỗ trợ Resizable BAR và tối ưu hiệu năng

### 3. cmp30hx-cmp40hx-cmp50hx-unlock
- **Tác giả**: @e1magic
- **Repository**: https://github.com/e1magic/cmp30hx-cmp40hx-cmp50hx-unlock
- **Giấy phép**: Không xác định
- **Đóng góp**:
  - Thử nghiệm mở khóa PLM/SPEED/PCI-E Gen2
  - Tham khảo kỹ thuật thay thế

### 4. CMP40HX-Unlock
- **Tác giả**: @a1092595196
- **Repository**: https://github.com/a1092595196/CMP40HX-Unlock
- **Giấy phép**: Không xác định
- **Đóng góp**:
  - Triển khai C của việc mở khóa
  - Tham khảo cách tiếp cận mức thấp

## Cộng đồng và tài liệu

### NVIDIA Developer Forums
- Thảo luận về GSP firmware và điều khiển PHY
- Tài liệu chính thức về thanh ghi PCIe
- Chủ đề về CMP 30HX và giới hạn driver

### Linux Kernel Mailing List
- Thảo luận về `pci_iomap()` và truy cập BAR0 từ ring 0
- Tài liệu hệ thống con PCI

### Cộng đồng đào coin và LLM
- Kinh nghiệm chia sẻ về hiệu năng PCIe
- Kỹ thuật tối ưu cho GPU đào coin

## Đóng góp cụ thể cho dự án này

### Nghiên cứu gốc (Tháng 12 2026)
- **Phát hiện**: Chặn BAR0 chỉ ở mức userspace (sysfs `resource0`)
- **Insight**: Một module kernel ở ring 0 có thể ánh xạ BAR0 qua `pci_iomap()` ngay cả khi nvidia đã bind
- **Triển khai**: Module kernel `phy_gen2_injector.ko` nạp lại PHY Gen2 sau init
- **Xác nhận**: Kiểm thử sâu trên Debian 13 (kernel 6.12) với driver nvidia 620.70.10, và Nobara (kernel 7.3) với dual GPU RTX 2060 + CMP 30HX

### Thanh ghi PHY được phát hiện
Dựa trên công trình của @ngthaihoc và tài liệu NVIDIA:

| Offset | Thanh ghi | Mục đích |
|--------|-----------|-----------|
| 0x0008841C | PRIV_MISC_1 | Cấu hình PRIV khác |
| 0x0008872C | XVE_OVR | Ghi đè XVE |
| 0x0008C040 | LINK_CONFIG_0 | Cấu hình link |
| 0x0008C1C0 | PL_LINK_RATE | Tốc độ link PHY |
| 0x0008C2C0 | CYA_0 | Cấu hình CYA |
| 0x00088084 | PHY_CAP | Khả năng PHY (nibble tốc độ) |
| 0x000880A8 | PHY_CTL2 | Điều khiển 2 PHY (nibble tốc độ) |

### Trình tự retrain PCIe
Dựa trên tiêu chuẩn PCIe và thử nghiệm:
- LnkCtl bit 5 (0x0020) = retrain
- Luân phiên giữa GPU và root port
- Tối đa 6 lần thử với delay 300ms + 2200ms

## Giấy phép

### Mã của dự án này
MIT License - Xem file `LICENSE` để biết chi tiết đầy đủ.

### Mã bên thứ ba
- **Setup_CMP30HX_LinuxAIO.sh**: MIT License (© NGUYEN THAI HOC)
- **Thanh ghi PHY và trình tự**: Dựa trên tài liệu công khai và thử nghiệm
- **Kỹ thuật retrain**: Tiêu chuẩn PCIe, không có giới hạn giấy phép

## Cảm ơn đặc biệt

Đến **NGUYEN THAI HOC (@ngthaihoc)** vì:
- Miễn phí chia sẻ công trình phát triển trong những năm đại học
- Tài liệu hóa quy trình mở khóa hoàn chỉnh
- Tạo công cụ cho Windows và Linux
- Truyền cảm hứng cho cộng đồng khám phá tiềm năng của các GPU này

Đến **cộng đồng mã nguồn mở** vì:
- Chia sẻ kiến thức không giới hạn
- Tài liệu hóa kinh nghiệm và thất bại
- Tạo công cụ và script hữu ích
- Khuyến khích khám phá phần cứng bị "giới hạn" nhân tạo

## Lưu ý về sử dụng có trách nhiệm

Dự án này dành cho:
- ✅ Nghiên cứu học thuật
- ✅ Tối ưu hiệu năng trên hệ thống của mình
- ✅ Giáo dục về kiến trúc PCIe và GPU
- ✅ Sử dụng cá nhân GPU CMP mua hợp pháp

**KHÔNG dành cho**:
- ❌ Vi phạm điều khoản dịch vụ của NVIDIA
- ❌ Sử dụng trong môi trường sản xuất không kiểm thử
- ❌ Mục đích thương mại không có giấy phép phù hợp
- ❌ Gây hại cho phần cứng hoặc hệ thống

## Liên hệ và hỗ trợ

Để hỏi về dự án này:
- Mở issue trong repository
- Xem tài liệu trong `README.md`
- Xem `NOBARA_QUICKSTART.md` để cài đặt cụ thể

Cho công trình gốc của @ngthaihoc:
- https://github.com/ngthaihoc/CMP30HXmodtoGEN2
- Quyên góp: MoMo (xem README gốc)

---

**Ngày**: Tháng 12 2026  
**Phiên bản**: 1.1  
**Duy trì bởi**: OpenCode Contributors