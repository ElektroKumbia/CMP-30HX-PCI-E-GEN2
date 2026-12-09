# CMP 30HX PCIe Gen2 Unlock

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Platform](https://img.shields.io/badge/Platform-Linux-blue.svg)](https://kernel.org)
[![GPU](https://img.shields.io/badge/GPU-NVIDIA%20CMP%2030HX-green.svg)](https://nvidia.com)
[![PCIe](https://img.shields.io/badge/PCIe-Gen2%20x4%20(5.0%20GT%2Fs)-orange.svg)](https://pcisig.com)

**Mở khóa PCIe Gen2 (5.0 GT/s) trên NVIDIA CMP 30HX (TU116) cho Linux**

> **Ghi công**: Dựa trên công trình của [NGUYEN THAI HOC (@ngthaihoc)](https://github.com/ngthaihoc/CMP30HXmodtoGEN2) và cộng đồng mã nguồn mở. Xem [CREDITS.md](CREDITS.md) để biết đầy đủ ghi công.

**Ngôn ngữ**: [English](README.md) | [Español](README.es.md) | [Tiếng Việt](README.vi.md)

## Tài liệu

| Tài liệu | Mục đích |
|----------|----------|
| [ARCHITECTURE.md](ARCHITECTURE.md) | Thiết kế, thành phần, luồng dữ liệu, đường khôi phục |
| [SECURITY.md](SECURITY.md) | Cơ chế an toàn và rủi ro còn lại (BAR0) |
| [COMPATIBILITY.md](COMPATIBILITY.md) | Ma trận driver/kernel đã xác minh |
| [TESTING.md](TESTING.md) | Cách chạy test unit/cài đặt/vật lý |
| [CHANGELOG.md](CHANGELOG.md) | Danh sách thay đổi v2.0 đầy đủ |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Quy tắc phát triển và phong cách |
| [docs/REGISTER_SEQUENCE.md](docs/REGISTER_SEQUENCE.md) | Trình tự thanh ghi PHY chính xác + cảnh báo |

## Mô tả

Dự án này chứa module kernel `phy_gen2_injector.ko` mở khóa PCIe Gen2 (5.0 GT/s x4) trên GPU NVIDIA CMP 30HX (TU116), nhân đôi băng thông PCIe từ 2.5 GT/s lên 5.0 GT/s.

## Vấn đề

CMP 30HX có khả năng hoạt động ở PCIe Gen2 x4 (5.0 GT/s), nhưng firmware GSP của driver nvidia ép nó về Gen1 (2.5 GT/s) trong quá trình khởi tạo. Không có tham số module nào ngăn điều này:

- `EnablePCIeGen3=1`: Không được triển khai trong module open
- `EnableGpuFirmware=0`: Vẫn đặt lại về Gen1
- Tái nạp userspace: BAR0 bị chặn (`mmap: Invalid argument`)

## Giải pháp

Module kernel này:

1. **Tìm CMP 30HX theo device ID** (`10de:2189`) trên bất kỳ bus nào — hoạt động bất kể BDF
2. **Ánh xạ BAR0** qua `pci_iomap()` từ ring 0 (hoạt động khi nvidia đã bind)
3. **Nạp các thanh ghi PHY Gen2** theo thứ tự chính xác đã được kiểm chứng
4. **Kích hoạt retrain PCIe** luân phiên giữa GPU và root port
5. **Link tăng lên Gen2** (5.0 GT/s) và duy trì

### Phát hiện chính

Chặn BAR0 chỉ ở mức userspace (sysfs `resource0`). Một module kernel ở ring 0 có thể ánh xạ BAR0 qua `pci_iomap()` ngay cả khi nvidia đã bind — hệ thống con PCI cho phép điều này.

## Tính năng

- ✅ **Không sửa driver nvidia** - Không cần patch hay biên dịch lại
- ✅ **Không sửa kernel** - Module kernel tiêu chuẩn
- ✅ **Tự động phát hiện BDF** - Tìm CMP 30HX theo device ID trên **tất cả các domain PCI**, hoạt động ở bất kỳ khe nào
- ✅ **Tự động biên dịch lại** - Tích hợp DKMS
- ✅ **Tự động kích hoạt** - Dịch vụ systemd khi khởi động + quy tắc udev cho hotplug
- ✅ **Phát hiện thông minh** - Nếu link đã ở Gen2, không làm gì
- ✅ **Chế độ dry-run** - Chẩn đoán mà không ghi
- ✅ **Snapshot thanh ghi** - Trạng thái PHY gốc được lưu trước khi ghi bất kỳ gì (điểm khôi phục)
- ✅ **Rollback tự động** - Bất kỳ lỗi nào khôi phục chỉ các thanh ghi đã ghi, đã xác minh
- ✅ **Khôi phục tùy chọn khi gỡ** - `restore_on_exit` (mặc định TẮT): `PHY_CAP`/`PHY_CAP_AUX` là write-1-to-set và không thể xóa; khởi động lại là cách khôi phục đáng tin cậy (xem SECURITY.md)
- ✅ **An toàn với nhiều thẻ** - Từ chối đoán khi có nhiều CMP; `cmp_bdf` rõ ràng chọn một
- ✅ **Tự bật thiết bị** - Tự gọi `pci_enable_device()` (không phụ thuộc nvidia)
- ✅ **Xác minh nghiêm ngặt** - Tham số, BDF, độ dài BAR0, danh tính chip, tất cả được kiểm tra
- ✅ **Tự động cài đặt phụ thuộc** - Phát hiện và cài headers/dkms/gcc (với phê duyệt)
- ✅ **Trình cài đặt idempotent** - An toàn khi chạy lại; `--dry-run` không xâm lấn
- ✅ **Chẩn đoán** - `detect.sh` (nhanh) và `diagnose.sh` (đầy đủ, `--json`)
- ✅ **Hỗ trợ Debian và Nobara** - Đã kiểm thử trên cả hai distro

Xem [CHANGELOG.md](CHANGELOG.md) để biết danh sách thay đổi v2.0 đầy đủ và
[ARCHITECTURE.md](ARCHITECTURE.md) / [SECURITY.md](SECURITY.md) cho chi tiết thiết
kế và an toàn.

## Yêu cầu

- Linux kernel 6.x+ (đã kiểm thử trên 6.12 và 7.3)
- Driver nvidia 620.x+ (open kernel module)
- GPU NVIDIA CMP 30HX (PCI ID: 10de:2189)
- Kernel headers đã cài (trình cài đặt tự động cài)
- gcc và make (trình cài đặt tự động cài)

## Cài đặt

### Cài đặt nhanh (khuyên dùng)

```bash
cd "CMP 30HX PCI-E GEN2"
sudo ./install.sh
```

Script sẽ:
1. Phát hiện distro của bạn (Debian/Ubuntu, Fedora/Nobara, Arch)
2. Kiểm tra và tự động cài đặt các gói phụ thuộc
3. Biên dịch module
4. Cài đặt qua DKMS để tự động biên dịch lại khi cập nhật kernel
5. Tạo và kích hoạt dịch vụ systemd
6. Nạp module và xác minh Gen2 đã hoạt động

### Tùy chọn trình cài đặt

```bash
sudo ./install.sh              # Cài đặt đầy đủ
sudo ./install.sh --dry-run    # Chỉ kiểm tra phụ thuộc
sudo ./install.sh --uninstall  # Gỡ cài đặt đầy đủ
sudo ./install.sh --yes        # Tự động trả lời có cho tất cả
```

### Cài đặt thủ công

```bash
# Biên dịch (trong thư mục không có khoảng trắng)
mkdir /tmp/build && cp phy_gen2_injector.c Makefile /tmp/build/ && cd /tmp/build
make

# Sao chép module
sudo cp phy_gen2_injector.ko /lib/modules/$(uname -r)/updates/dkms/
sudo depmod -a

# Nạp
sudo insmod phy_gen2_injector.ko
```

### Xác minh

```bash
# Kiểm tra trạng thái hiện tại
./detect.sh

# Xem link PCIe (BDF động)
BDF=$(lspci -d 10de:2189 -D | awk '{print $1}' | head -1)
cat /sys/bus/pci/devices/${BDF}/current_link_speed
# Phải hiển thị: 5.0 GT/s PCIe

# Xem log dịch vụ
journalctl -u phy-gen2-injector -f
```

## Sử dụng

### Kiểm tra trạng thái

```bash
# Xem link PCIe
BDF=$(lspci -d 10de:2189 -D | awk '{print $1}' | head -1)
cat /sys/bus/pci/devices/${BDF}/current_link_speed
cat /sys/bus/pci/devices/${BDF}/current_link_width

# Xem trạng thái dịch vụ
systemctl status phy-gen2-injector

# Xem log
journalctl -u phy-gen2-injector -f
dmesg | grep phy_gen2
```

### Chạy thủ công

```bash
sudo systemctl start phy-gen2-injector
```

### Tham số module

```bash
# Xem các tham số có sẵn
modinfo phy_gen2_injector

# Nạp với tham số tùy chỉnh
sudo insmod phy_gen2_injector.ko init_delay_ms=5000 max_attempts=10

# Chỉ định BDF cụ thể (nếu có nhiều GPU NVIDIA)
sudo insmod phy_gen2_injector.ko cmp_bdf="0000:02:00.0"
```

Tham số:
- `init_delay_ms`: Độ trễ trước khi nạp, 0-60000 (mặc định: 3000)
- `max_attempts`: Số lần retrain tối đa, 1-20 (mặc định: 6)
- `dry_run`: Chỉ đọc, không ghi, 0/1 (mặc định: 0)
- `cmp_bdf`: BDF cụ thể của CMP 30HX, định dạng `DDDD:BB:DD.F` (mặc định: trống = tự động phát hiện trên tất cả domain)
- `restore_on_exit`: Cố gắng khôi phục thanh ghi PHY gốc khi `rmmod`, 0/1 (mặc định: 0 = không khôi phục; `PHY_CAP`/`PHY_CAP_AUX` là write-1-to-set và không thể xóa, và rollback một phần có thể làm thẻ rơi khỏi bus PCIe — khởi động lại là cách khôi phục đáng tin cậy. Xem SECURITY.md)
- `strict_bar0`: Từ chối ghi nếu driver nvidia đã bind, 0/1 (mặc định: 0)

> **Lưu ý:** khi có nhiều thẻ CMP 30HX và không có `cmp_bdf`, module
> từ chối đoán và liệt kê các ứng viên. Đặt `cmp_bdf` để chọn một.

## Distro được hỗ trợ

### Debian (đã kiểm thử)
- Debian 13 (trixie)
- Kernel 6.12.x
- Driver nvidia 620.x+

### Nobara Linux (đã kiểm thử)
- Nobara (dựa trên Fedora)
- Kernel 7.x
- Driver nvidia 620.x+

### Distro khác
Module nên hoạt động trên bất kỳ distro nào có:
- Kernel 6.x+
- nvidia open module 620.x+
- DKMS khả dụng (tùy chọn nhưng khuyến nghị)

## Khắc phục sự cố

### Module không biên dịch được

Kiểm tra kernel headers đã cài chưa:
```bash
# Debian/Ubuntu
sudo apt install linux-headers-$(uname -r)

# Fedora/Nobara
sudo dnf install kernel-devel-$(uname -r)

# Arch
sudo pacman -S linux-headers
```

### Link không tăng lên Gen2

1. Xác minh GPU được phát hiện:
   ```bash
   lspci -d 10de:2189
   ```

2. Xác minh nvidia đã nạp:
   ```bash
   lsmod | grep nvidia
   ```

3. Xem log:
   ```bash
   journalctl -u phy-gen2-injector -n 50
   dmesg | grep phy_gen2
   ```

4. Chạy ở chế độ dry-run để chẩn đoán:
   ```bash
   sudo insmod phy_gen2_injector.ko dry_run=1
   dmesg | tail -20
   ```

5. Nếu có nhiều GPU NVIDIA và auto-scan thất bại:
   ```bash
   # Tìm BDF của CMP 30HX
   lspci -d 10de:2189 -D
   
   # Nạp với BDF cụ thể
   sudo insmod phy_gen2_injector.ko cmp_bdf="0000:02:00.0"
   ```

### Dịch vụ không chạy khi khởi động

```bash
# Kiểm tra đã bật chưa
systemctl is-enabled phy-gen2-injector

# Bật nếu cần
sudo systemctl enable phy-gen2-injector

# Xem log khởi động
journalctl -u phy-gen2-injector -b
```

### Secure Boot bật

Nếu Secure Boot đang bật, module sẽ không nạp được nếu không ký:
```bash
# Kiểm tra trạng thái
mokutil --sb-state

# Nếu bật, ký bằng MOK
sudo /usr/src/linux-headers-$(uname -r)/scripts/sign-file sha256 \
  /var/lib/dkms/mok.key /var/lib/dkms/mok.pub \
  phy_gen2_injector.ko
```

## Gỡ cài đặt

```bash
# Cách 1: Script tích hợp
sudo ./install.sh --uninstall

# Cách 2: Script độc lập
sudo ./uninstall.sh

# Cách 3: Thủ công
sudo systemctl stop phy-gen2-injector
sudo systemctl disable phy-gen2-injector
sudo rmmod phy_gen2_injector
sudo dkms remove -m phy-gen2-injector -v 1.1 --all
sudo rm /etc/systemd/system/phy-gen2-injector.service
sudo rm /usr/local/bin/phy-gen2-injector.sh
sudo systemctl daemon-reload
```

## Cách module kernel hoạt động

Phần này giải thích internals của `phy_gen2_injector.ko` để bạn có thể hiểu, kiểm tra và tin tưởng vào những gì nó làm với phần cứng của bạn.

### Bối cảnh: tại sao thẻ bị khóa ở Gen1?

CMP 30HX (silicon TU116) về mặt vật lý có khả năng PCIe Gen2 x4 (5.0 GT/s mỗi lane). Tuy nhiên, firmware **GSP (GPU System Processor)** của driver nvidia ép link PCIe xuống Gen1 (2.5 GT/s) trong quá trình khởi tạo driver. Đây là chính sách ở mức firmware, không phải giới hạn phần cứng, và không có cách nào được hỗ trợ để ghi đè:

- `EnablePCIeGen3=1`: không được triển khai trong open kernel module
- `EnableGpuFirmware=0`: tắt GSP nhưng vẫn reset link về Gen1
- Truy cập BAR0 từ userspace: bị driver chặn (`mmap: Invalid argument`)

Kết quả: thẻ chạy ở một nửa băng thông PCIe tiềm năng (~1 GB/s thay vì ~2 GB/s trên x4).

### Chìa khóa

Chặn BAR0 chỉ được thực thi **ở mức userspace**. Driver từ chối `mmap()` của file sysfs `resource0`, và mmap handler của open module từ chối truy cập từ userspace. Nhưng đây là chính sách phần mềm, không phải khóa phần cứng.

Một module kernel chạy ở **ring 0** có thể ánh xạ BAR0 trực tiếp bằng `pci_iomap()`, ngay cả khi driver nvidia đang bind vào thiết bị. Hệ thống con PCI cho phép điều này — các driver của kernel liên tục làm kiểu truy cập MMIO này. Một khi có thể ghi vào BAR0, chúng ta có thể lập trình lại PHY.

### Hoạt động của module, từng bước

Khi `phy_gen2_injector.ko` được nạp (`insmod`/`modprobe`), `phy_init()` của nó chạy:

1. **Tìm thiết bị.** Quét mọi bus/slot PCI tìm vendor `0x10de` (NVIDIA) + device `0x2189` (CMP 30HX). Điều này làm module không phụ thuộc BDF — hoạt động bất kể thẻ ở khe nào. Tham số tùy chọn `cmp_bdf=` cho phép ép một địa chỉ cụ thể.

2. **Thoát sớm nếu đã mở khóa.** Đọc thanh ghi PCIe Link Status (LnkSta). Nếu trường tốc độ đã đọc `2` (Gen2), module không làm gì và thoát sạch. Điều này làm nó an toàn khi nạp lặp lại.

3. **Ánh xạ BAR0.** Gọi `pci_iomap(gpu, 0, 0)` để ánh xạ BAR0 của GPU (cửa sổ thanh ghi MMIO) vào không gian địa chỉ ảo kernel. Nếu thất bại, dùng `ioremap()` làm fallback. BAR0 chứa các thanh ghi điều khiển của GPU, bao gồm PHY.

4. **Chờ nvidia khởi tạo xong.** Ngủ `init_delay_ms` (mặc định 3000 ms). Driver nvidia ép Gen1 *trong* quá trình init của nó; chúng ta phải để nó kết thúc trước khi lập trình lại PHY, nếu không nvidia sẽ ghi đè thay đổi của chúng ta.

5. **Nạp cấu hình PHY Gen2.** Ghi một chuỗi giá trị cụ thể vào các thanh ghi PHY trong BAR0 (xem bảng thanh ghi bên dưới). Điều này lập trình lại tốc độ link mục tiêu của PHY từ Gen1 sang Gen2.

6. **Xác minh việc nạp.** Đọc lại `PHY_CAP` và `PHY_CTL2` và xác nhận nibble tốc độ của chúng bằng `2`. Nếu xác minh thất bại, module hủy với lỗi và để link ở Gen1 (không gây hại).

7. **Kích hoạt retrain PCIe.** Đặt bit **Retrain Link** (bit 5) trong thanh ghi PCIe Link Control. Điều này báo cho link partner thương lượng lại tốc độ và độ rộng. Module luân phiên retrain giữa endpoint GPU và root port phía trên, vì cả hai phía đều có thể khởi tạo thương lượng lại.

8. **Xác nhận thành công.** Sau mỗi lần thử retrain, đọc lại LnkSta. Khi trường tốc độ đọc `2`, link giờ là Gen2 (5.0 GT/s) và module báo thành công. Thử lại tối đa `max_attempts` (mặc định 6) lần, ngủ 300 ms + 2200 ms giữa các lần.

### Chuỗi nạp thanh ghi PHY

Đây là các offset BAR0 được ghi trong bước 5, theo thứ tự. Các giá trị đến từ chuỗi lập trình PHY TU116 được cộng đồng tài liệu hóa (xem [CREDITS.vi.md](CREDITS.vi.md)):

| Offset | Thanh ghi | Giá trị ghi | Mục đích |
|--------|-----------|-------------|-----------|
| `0x0008841C` | PRIV_MISC_1 | `0xE0B42D00` | Mở khóa cấu hình PRIV khác |
| `0x0008872C` | XVE_OVR | `0x00000006` | Ghi đè XVE (cho phép ghi PHY) |
| `0x0008C040` | LINK_CONFIG_0 | `0x80085800` | Cấu hình link |
| `0x0008C1C0` | PL_LINK_RATE | `0x00240036` | Mục tiêu tốc độ link PHY |
| `0x0008C2C0` | CYA_0 | `0x068731B3` | Cấu hình CYA (clock/PLL) |
| `0x00088084` | PHY_CAP | `(orig & ~0xF) \| 2` | Đặt nibble tốc độ về 2 (Gen2) |
| `0x000880A4` | PHY_CAP_AUX | `0x00000006` | PHY cap phụ |
| `0x000880F0` | PHY_CAP_AUX2 | `0x00000006` | PHY cap phụ 2 |
| `0x000880A8` | PHY_CTL2 | `(orig & ~0xF) \| 2` | Đặt nibble tốc độ về 2 (Gen2) |

Các lần ghi vào `PHY_CAP` và `PHY_CTL2` giữ nguyên 28 bit trên của thanh ghi và chỉ thay đổi nibble thấp (mục tiêu tốc độ) thành `2`.

### Cơ chế retrain PCIe

Thanh ghi **Link Control** PCIe (config space, offset `0x10` từ khả năng PCIe) có bit **Retrain Link** tại bit 5 (`0x0020`). Ghi `1` vào đó ép link vật lý thương lượng lại tốc độ và độ rộng với link partner.

Module luân phiên giữa:
- **Endpoint GPU** (thiết bị kiểu `0000:02:00.0`)
- **Root port phía trên** (bridge PCI phía trên GPU, ví dụ `0000:00:06.0`)

Luân phiên quan trọng vì retrain có thể được khởi tạo từ cả hai phía của link, và một số root port chỉ phản hồi request retrain từ phía riêng của nó. Sau mỗi lần thử, module đọc **Link Status** (LnkSta, offset `0x12`) để kiểm tra tốc độ đã thương lượng.

### Mã hóa tốc độ PCIe (LnkSta)

4 bit thấp của thanh ghi Link Status mã hóa tốc độ đã thương lượng:

| Giá trị | Tốc độ | Ghi chú |
|---------|--------|---------|
| `0x1` | 2.5 GT/s | Gen1 (mặc định bị khóa) |
| `0x2` | 5.0 GT/s | **Gen2 (mục tiêu của chúng ta)** |
| `0x3` | 8.0 GT/s | Gen3 |
| `0x4` | 16.0 GT/s | Gen4 |

### Tại sao điều này an toàn (và rủi ro còn lại ở đâu)

- **Không sửa driver hay kernel.** Đây là module loadable độc lập; driver nvidia và kernel còn nguyên.
- **Không flash firmware.** Chỉ ghi các thanh ghi PHY bay hơi trong BAR0. Không có gì được lưu vào firmware GPU.
- **Snapshot + rollback.** Trước khi ghi bất kỳ gì, module lưu giá trị gốc của mỗi thanh ghi sẽ sửa. Nếu bất kỳ việc ghi, xác minh, hoặc retrain thất bại, nó khôi phục **chỉ các thanh ghi đã thực sự ghi**, theo thứ tự ngược, xác minh mỗi lần khôi phục. Xem [SECURITY.md](SECURITY.md).
- **Khôi phục khi gỡ (tùy chọn, mặc định TẮT).** `PHY_CAP` và `PHY_CAP_AUX` là write-1-to-set / latching: một khi đã ghi giá trị Gen2, không thể xóa bằng một lần ghi rollback, và rollback một phần có thể làm thẻ rơi khỏi bus PCIe (đã quan sát trên phần cứng đã thử). Vì vậy `restore_on_exit` mặc định là `0` — sau `rmmod` thẻ giữ nguyên cấu hình Gen2. Cách khôi phục đáng tin cậy về Gen1 là **khởi động lại** (các thanh ghi PHY là bay hơi). Bật `restore_on_exit=1` là khả thi nhưng best-effort và rủi ro; xem [SECURITY.md](SECURITY.md).
- **Targeting thiết bị chính xác.** Module chỉ chạm vào thiết bị khớp `10de:2189`. Với nhiều CMP, nó từ chối đoán trừ khi bạn cung cấp `cmp_bdf` rõ ràng. GPU khác không bao giờ bị chạm.
- **Thất bại an toàn.** Nếu snapshot không thể lưu, việc nạp không bao giờ bắt đầu. Nếu xác minh thất bại, rollback chạy. Không có trạng thái "mở khóa nửa vời" im lặng.
- **Idempotent.** Nạp nó khi link đã ở Gen2 là no-op.

**Rủi ro còn lại — truy cập BAR0 khi nvidia đã bind.** Module ánh xạ BAR0 với `pci_iomap()` và thực hiện MMIO trong khi driver nvidia có thể cũng đang dùng thiết bị. **Việc ánh xạ thành công KHÔNG phải bằng chứng rằng truy cập được phối hợp với nvidia** — không có lock chung. Việc nạp là một trình tự ngắn, single-shot sau `init_delay_ms`, và module không tự làm MMIO đồng thời, nhưng rủi ro còn lại được dự án chấp nhận. Nếu bạn cần an toàn nghiêm ngặt, đặt `strict_bar0=1` (từ chối ghi khi nvidia đã bind) hoặc chạy việc nạp với nvidia đã gỡ. Chi tiết đầy đủ trong [SECURITY.md](SECURITY.md).

### Giới hạn và cảnh báo

- **Cần driver nvidia đã nạp.** Module ánh xạ BAR0 sau khi nvidia đã khởi tạo; nếu nvidia chưa nạp, dịch vụ chờ tối đa 60 s.
- **Chỉ TU116 / CMP 30HX.** Các offset thanh ghi PHY cụ thể cho silicon này. GPU đào coin khác (CMP 40HX, v.v.) có layout khác và không được module này hỗ trợ.
- **Nhạy cảm với phiên bản driver.** Các offset và giá trị thanh ghi được xác nhận với nvidia driver 620.x+. Một bản cập nhật driver lớn có thể thay đổi layout PHY; nếu vậy, việc nạp sẽ thất bại xác minh và link ở lại Gen1 (an toàn, nhưng không mở khóa). Kiểm tra `dmesg | grep phy_gen2` sau các bản cập nhật driver.
- **Gen2 là trần.** PHY TU116 trong thẻ này sẽ không vượt quá Gen2 dù silicon hỗ trợ nhiều hơn; việc nạp target Gen2 cụ thể.

## Hiệu năng

### Băng thông PCIe

| Thế hệ | Tốc độ | Độ rộng | Băng thông lý thuyết |
|---------|--------|---------|----------------------|
| Gen1 | 2.5 GT/s | x4 | ~1 GB/s |
| **Gen2** | **5.0 GT/s** | **x4** | **~2 GB/s** |

Với Gen2 hoạt động, CMP 30HX có băng thông PCIe gấp đôi, cải thiện đáng kể:
- Truyền chuyên gia giữa các GPU trong mô hình MoE
- Offload lớp mô hình
- Nạp mô hình lớn
- Offload KV cache (Tier-1 RAM trong elastic KV)

## Đóng góp

Mọi đóng góp đều được hoan nghênh. Vui lòng:

1. Fork repository
2. Tạo nhánh cho tính năng của bạn (`git checkout -b feature/AmazingFeature`)
3. Commit thay đổi (`git commit -m 'Add some AmazingFeature'`)
4. Push lên nhánh (`git push origin feature/AmazingFeature`)
5. Mở Pull Request

## Giấy phép

Dự án này được cấp phép theo MIT License - xem file [LICENSE](LICENSE) để biết chi tiết.

## Ghi công và cảm ơn

Dự án này không thể thực hiện được nếu không có cộng đồng mã nguồn mở. Xem [CREDITS.md](CREDITS.md) để biết đầy đủ ghi công.

### Cảm ơn đặc biệt

- **NGUYEN THAI HOC (@ngthaihoc)**: Vì đã miễn phí chia sẻ công trình mở khóa CMP 30HX/40HX
- **Cộng đồng mã nguồn mở**: Vì chia sẻ kiến thức không giới hạn
- **NVIDIA**: Vì tài liệu công khai về thanh ghi PCIe

## Hỗ trợ

Nếu bạn gặp vấn đề:

1. Chạy `./detect.sh` và kiểm tra kết quả
2. Xem log: `journalctl -u phy-gen2-injector -b`
3. Kiểm tra `dmesg | grep phy_gen2`
4. Xem phần khắc phục sự cố
5. Mở issue trên GitHub

## Lịch sử phiên bản

### v2.0 (Tháng 12 2026) — bản phát hành hardening
- **Snapshot thanh ghi** trước khi ghi PHY bất kỳ (điểm khôi phục cho 9 thanh ghi đã sửa + LnkCtl)
- **Rollback tự động** khi bất kỳ lỗi: khôi phục chỉ các thanh ghi đã ghi, xác minh, báo cáo đầy đủ/một phần
- **Khôi phục tùy chọn khi `rmmod`** (`restore_on_exit`, mặc định TẮT — thanh ghi latching không thể xóa; khởi động lại là cách khôi phục đáng tin cậy)
- **Phát hiện PCI đa domain** (không chỉ domain 0)
- **Xử lý nhiều thẻ rõ ràng** (từ chối đoán khi có nhiều CMP)
- **Tự bật thiết bị** (`pci_enable_device()`; v1.1 phụ thuộc nvidia)
- **Xác minh tham số/BDF nghiêm ngặt** với giới hạn được tài liệu hóa
- **Tách tốc độ/độ rộng** (LnkCap vs LnkSta giải mã độc lập)
- **Trừu tượng hóa ánh xạ BAR0** với unmap đúng + xác minh độ dài
- **Tùy chọn `strict_bar0`** để từ chối ghi khi nvidia đã bind
- **Sửa** PL_LINK_RATE read-back (bit 20-21 là cặp strobe/status), rò rỉ tham chiếu root port, hàm unmap sai
- **Công cụ mới:** `diagnose.sh` (với `--json`), `detect.sh` viết lại, `benchmark.sh`
- **Trình cài đặt v2:** `--dry-run` không xâm lấn, idempotent, phê duyệt phụ thuộc, ma trận tương thích, phát hiện Secure Boot, gỡ cài đặt báo lỗi
- **Test:** unit test (logic thuần túy), suite test trình cài đặt, ma trận hồi quy (R01-R18)
- **Tài liệu:** ARCHITECTURE, SECURITY, TESTING, COMPATIBILITY, CONTRIBUTING, CHANGELOG, REGISTER_SEQUENCE
- **CI:** GitHub Actions (build, lint, tests)

### v1.1 (Tháng 12 2026)
- Tự động phát hiện BDF theo device ID (hoạt động ở bất kỳ khe nào)
- Tham số `cmp_bdf` cho BDF cụ thể
- Tự động phát hiện distro (Debian/Fedora/Nobara/Arch)
- Tự động cài đặt phụ thuộc (kernel headers, dkms, gcc, make)
- Tùy chọn `--uninstall` tích hợp
- Tùy chọn `--dry-run` để xác minh không thay đổi
- Script `uninstall.sh` độc lập
- Biên dịch trong thư mục không khoảng trắng (sửa lỗi đường dẫn có khoảng trắng)
- Sửa logic DKMS (fallback thủ công chỉ khi DKMS thất bại)
- Đã kiểm thử trên Nobara (kernel 7.3, dual GPU RTX 2060 + CMP 30HX)
- Tài liệu ba ngôn ngữ (EN/ES/VI)

### v1.0 (Tháng 12 2026)
- Phiên bản đầu tiên
- Nạp PHY Gen2
- Retrain PCIe tự động
- Hỗ trợ DKMS
- Dịch vụ systemd
- Phát hiện thông minh (bỏ qua nếu đã Gen2)
- Chế độ dry-run để chẩn đoán

## Lộ trình

- [x] Hỗ trợ nhiều BDF (auto-scan, tất cả domain PCI)
- [x] Tự động cài đặt phụ thuộc (với phê duyệt)
- [x] Gỡ cài đặt sạch (báo lỗi)
- [x] Tài liệu ba ngôn ngữ (EN/ES/VI)
- [x] Snapshot thanh ghi + rollback tự động
- [x] Khôi phục tùy chọn khi gỡ module (`restore_on_exit`, mặc định TẮT)
- [x] Suite test unit + trình cài đặt
- [x] CI (build, lint, tests)
- [x] Phát hiện Secure Boot + hướng dẫn MOK
- [ ] Xác minh vật lý Gen2 trên phần cứng mục tiêu (xem TESTING.md / COMPATIBILITY.md)
- [ ] Hỗ trợ CMP 40HX (TU106)
- [ ] Hỗ trợ thêm GPU đào coin
- [ ] Giao diện đồ họa để quản lý
- [ ] Kiểm thử tự động trên nhiều distro hơn

---

**Lưu ý**: Dự án này dành cho mục đích giáo dục và nghiên cứu. Sử dụng dưới rủi ro của bạn. Tác giả không chịu trách nhiệm về hư hỏng phần cứng hoặc hệ thống.