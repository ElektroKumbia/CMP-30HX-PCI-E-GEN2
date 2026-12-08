#!/bin/bash
#
# install.sh - Instalador para PHY Gen2 Injector (CMP 30HX)
#
# Uso: sudo ./install.sh
#
# Este script:
# 1. Verifica prerequisites (kernel headers, nvidia driver)
# 2. Compila el módulo kernel
# 3. Instala en DKMS (si está disponible) o manualmente
# 4. Crea y habilita el servicio systemd
# 5. Verifica que todo funciona
#

set -e

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Rutas
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODULE_NAME="phy_gen2_injector"
DKMS_MODULE="phy-gen2-injector"
DKMS_VERSION="1.0"
SERVICE_NAME="phy-gen2-injector"
INSTALL_DIR="/usr/local/bin"
SYSTEMD_DIR="/etc/systemd/system"

# Verificar que se ejecuta como root
if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}ERROR: Este script debe ejecutarse como root${NC}"
    echo "Uso: sudo ./install.sh"
    exit 1
fi

echo "=========================================="
echo "  PHY Gen2 Injector - Instalador"
echo "  CMP 30HX (TU116) PCIe Gen2 Unlock"
echo "=========================================="
echo ""

# ==========================================
# 1. Verificar prerequisites
# ==========================================
echo -e "${YELLOW}[1/6]${NC} Verificando prerequisites..."

# Verificar kernel headers
KERNEL_VERSION=$(uname -r)
if [ ! -d "/lib/modules/${KERNEL_VERSION}/build" ]; then
    echo -e "${RED}ERROR: Kernel headers no encontrados para ${KERNEL_VERSION}${NC}"
    echo ""
    echo "Instala los headers con:"
    echo "  Debian/Ubuntu: sudo apt install linux-headers-${KERNEL_VERSION}"
    echo "  Fedora/Nobara: sudo dnf install kernel-devel-${KERNEL_VERSION}"
    echo "  Arch:          sudo pacman -S linux-headers"
    exit 1
fi
echo -e "${GREEN}✓${NC} Kernel headers encontrados: ${KERNEL_VERSION}"

# Verificar que nvidia está cargado
if ! lsmod | grep -q "^nvidia "; then
    echo -e "${YELLOW}⚠${NC} Módulo nvidia no está cargado"
    echo "  El servicio esperará hasta 60s a que se cargue al iniciar"
else
    echo -e "${GREEN}✓${NC} Módulo nvidia cargado"
fi

# Verificar que la GPU está presente
if ! lspci -d 10de:2189 | grep -q "CMP"; then
    echo -e "${YELLOW}⚠${NC} GPU CMP 30HX (10de:2189) no detectada"
    echo "  Verifica que la GPU esté conectada y el driver nvidia instalado"
else
    echo -e "${GREEN}✓${NC} GPU CMP 30HX detectada"
    lspci -d 10de:2189 | head -1
fi

# Verificar gcc
if ! command -v gcc &> /dev/null; then
    echo -e "${RED}ERROR: gcc no encontrado${NC}"
    echo "Instala gcc con:"
    echo "  Debian/Ubuntu: sudo apt install build-essential"
    echo "  Fedora/Nobara: sudo dnf install gcc"
    exit 1
fi
echo -e "${GREEN}✓${NC} gcc disponible: $(gcc --version | head -1)"

# Verificar make
if ! command -v make &> /dev/null; then
    echo -e "${RED}ERROR: make no encontrado${NC}"
    echo "Instala make con:"
    echo "  Debian/Ubuntu: sudo apt install build-essential"
    echo "  Fedora/Nobara: sudo dnf install make"
    exit 1
fi
echo -e "${GREEN}✓${NC} make disponible"

echo ""

# ==========================================
# 2. Compilar el módulo
# ==========================================
echo -e "${YELLOW}[2/6]${NC} Compilando módulo kernel..."

cd "$SCRIPT_DIR"

# El sistema de compilación del kernel no soporta espacios en la ruta.
# Copiamos a un directorio temporal sin espacios para compilar.
BUILD_DIR="/tmp/opencode/phy_gen2_build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
cp "${MODULE_NAME}.c" "Makefile" "$BUILD_DIR/"

cd "$BUILD_DIR"
if make clean &> /dev/null; then
    echo "  Limpieza previa OK"
fi

if ! make 2>&1 | tee /tmp/phy_gen2_build.log | grep -q "phy_gen2_injector.ko"; then
    echo -e "${RED}ERROR: Compilación falló${NC}"
    echo "Revisa /tmp/phy_gen2_build.log para detalles"
    exit 1
fi

if [ ! -f "${MODULE_NAME}.ko" ]; then
    echo -e "${RED}ERROR: ${MODULE_NAME}.ko no generado${NC}"
    exit 1
fi

# Copiar el .ko compilado de vuelta al directorio del script
cp "${MODULE_NAME}.ko" "$SCRIPT_DIR/"
cd "$SCRIPT_DIR"

echo -e "${GREEN}✓${NC} Módulo compilado: ${MODULE_NAME}.ko"
ls -lh "${MODULE_NAME}.ko" | awk '{print "  Tamaño: " $5}'

echo ""

# ==========================================
# 3. Instalar en DKMS (si está disponible)
# ==========================================
echo -e "${YELLOW}[3/6]${NC} Instalando en DKMS..."

if command -v dkms &> /dev/null; then
    echo -e "${GREEN}✓${NC} DKMS encontrado: $(dkms --version 2>&1 | head -1)"
    DKMS_OK=true
    
    # Crear directorio fuente
    DKMS_SRC="/usr/src/${DKMS_MODULE}-${DKMS_VERSION}"
    mkdir -p "$DKMS_SRC"
    
    # Copiar archivos fuente
    cp "${MODULE_NAME}.c" "$DKMS_SRC/"
    cp "Makefile" "$DKMS_SRC/"
    
    # Crear dkms.conf
    cat > "$DKMS_SRC/dkms.conf" << EOF
PACKAGE_NAME="${DKMS_MODULE}"
PACKAGE_VERSION="${DKMS_VERSION}"
AUTOINSTALL=yes

BUILT_MODULE_NAME[0]="${MODULE_NAME}"
DEST_MODULE_LOCATION[0]=/updates/dkms

MAKE[0]="make -C \${kernel_source_dir} M=\${source_dir} modules"
CLEAN[0]="make -C \${kernel_source_dir} M=\${source_dir} clean"
EOF
    
    echo "  dkms.conf creado"
    
    # Registrar en DKMS
    dkms add -m "$DKMS_MODULE" -v "$DKMS_VERSION" 2>&1 | grep -v "already" || true
    
    # Compilar e instalar
    if dkms build -m "$DKMS_MODULE" -v "$DKMS_VERSION" --force 2>&1 | grep -q "done\|Building"; then
        dkms install -m "$DKMS_MODULE" -v "$DKMS_VERSION" --force 2>&1 | tail -3
        echo -e "${GREEN}✓${NC} Módulo instalado vía DKMS"
        echo "  Se recompilará automáticamente al actualizar el kernel"
    else
        echo -e "${YELLOW}⚠${NC} DKMS build falló, instalando manualmente..."
        DKMS_OK=false
    fi
else
    echo -e "${YELLOW}⚠${NC} DKMS no disponible, instalando manualmente..."
    DKMS_OK=false
fi

# Si DKMS no está disponible o falló, instalar manualmente
if [ "$DKMS_OK" != "true" ]; then
    # Copiar módulo
    cp "${MODULE_NAME}.ko" "/lib/modules/${KERNEL_VERSION}/updates/dkms/" 2>/dev/null || \
        cp "${MODULE_NAME}.ko" "/lib/modules/${KERNEL_VERSION}/kernel/drivers/misc/" 2>/dev/null || \
        mkdir -p "/lib/modules/${KERNEL_VERSION}/updates/dkms" && \
        cp "${MODULE_NAME}.ko" "/lib/modules/${KERNEL_VERSION}/updates/dkms/"
    
    depmod -a
    echo -e "${GREEN}✓${NC} Módulo instalado manualmente"
fi

echo ""

# ==========================================
# 4. Crear script helper
# ==========================================
echo -e "${YELLOW}[4/6]${NC} Creando script helper..."

cat > "${INSTALL_DIR}/phy-gen2-injector.sh" << 'EOF'
#!/bin/bash
# phy-gen2-injector.sh - Wait for nvidia module and inject PHY Gen2
# Used by phy-gen2-injector.service

MAX_WAIT=60

# Wait for nvidia module to be loaded
for i in $(seq 1 $MAX_WAIT); do
    if lsmod | grep -q "^nvidia "; then
        break
    fi
    sleep 1
done

# Check if nvidia is loaded
if ! lsmod | grep -q "^nvidia "; then
    logger -t phy-gen2-injector "ERROR: nvidia module not loaded after ${MAX_WAIT}s"
    exit 1
fi

# Check if module is already loaded
if lsmod | grep -q "^phy_gen2_injector "; then
    logger -t phy-gen2-injector "phy_gen2_injector already loaded"
    exit 0
fi

# Inject using modprobe (DKMS-managed) or insmod (manual)
if command -v modprobe &> /dev/null && modinfo phy_gen2_injector &> /dev/null; then
    if modprobe phy_gen2_injector 2>&1; then
        logger -t phy-gen2-injector "SUCCESS: PHY Gen2 injected (modprobe)"
        exit 0
    fi
fi

# Fallback to insmod
MODULE_PATH="/lib/modules/$(uname -r)/updates/dkms/phy_gen2_injector.ko"
if [ ! -f "$MODULE_PATH" ]; then
    MODULE_PATH="/lib/modules/$(uname -r)/kernel/drivers/misc/phy_gen2_injector.ko"
fi

if [ -f "$MODULE_PATH" ]; then
    if insmod "$MODULE_PATH" 2>&1; then
        logger -t phy-gen2-injector "SUCCESS: PHY Gen2 injected (insmod)"
        exit 0
    fi
fi

logger -t phy-gen2-injector "ERROR: Could not load phy_gen2_injector"
exit 1
EOF

chmod +x "${INSTALL_DIR}/phy-gen2-injector.sh"
echo -e "${GREEN}✓${NC} Script creado: ${INSTALL_DIR}/phy-gen2-injector.sh"

echo ""

# ==========================================
# 5. Crear servicio systemd
# ==========================================
echo -e "${YELLOW}[5/6]${NC} Creando servicio systemd..."

cat > "${SYSTEMD_DIR}/${SERVICE_NAME}.service" << EOF
[Unit]
Description=PHY Gen2 Injector for NVIDIA CMP 30HX
After=multi-user.target
Wants=multi-user.target

[Service]
Type=oneshot
ExecStart=${INSTALL_DIR}/phy-gen2-injector.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable "$SERVICE_NAME"
echo -e "${GREEN}✓${NC} Servicio habilitado: ${SERVICE_NAME}.service"

echo ""

# ==========================================
# 6. Verificación final
# ==========================================
echo -e "${YELLOW}[6/6]${NC} Verificación final..."

# Verificar que el módulo se puede cargar
if lsmod | grep -q "^phy_gen2_injector "; then
    echo -e "${GREEN}✓${NC} Módulo ya cargado"
else
    echo "  Intentando cargar módulo..."
    if systemctl start "$SERVICE_NAME" 2>&1; then
        sleep 2
        if lsmod | grep -q "^phy_gen2_injector "; then
            echo -e "${GREEN}✓${NC} Módulo cargado exitosamente"
        else
            echo -e "${YELLOW}⚠${NC} Módulo no se cargó (puede ser normal si el link ya está en Gen2)"
        fi
    fi
fi

# Verificar link speed (BDF de la CMP 30HX detectado dinámicamente)
CMP_BDF=$(lspci -d 10de:2189 -D 2>/dev/null | awk '{print $1}' | head -1)
if [ -n "$CMP_BDF" ] && [ -f "/sys/bus/pci/devices/${CMP_BDF}/current_link_speed" ]; then
    LINK_SPEED=$(cat "/sys/bus/pci/devices/${CMP_BDF}/current_link_speed")
    LINK_WIDTH=$(cat "/sys/bus/pci/devices/${CMP_BDF}/current_link_width")
    echo ""
    echo "  CMP 30HX BDF: ${CMP_BDF}"
    echo "  Link PCIe actual: ${LINK_SPEED} x${LINK_WIDTH}"
    if echo "$LINK_SPEED" | grep -q "5.0"; then
        echo -e "  ${GREEN}✓ Gen2 activo (5.0 GT/s)${NC}"
    else
        echo -e "  ${YELLOW}⚠ Link en Gen1 (2.5 GT/s) - el servicio lo activará al iniciar${NC}"
    fi
fi

echo ""
echo "=========================================="
echo -e "${GREEN}  Instalación completada${NC}"
echo "=========================================="
echo ""
echo "Comandos útiles:"
echo "  systemctl status ${SERVICE_NAME}    # Ver estado del servicio"
echo "  journalctl -u ${SERVICE_NAME} -f    # Ver logs en tiempo real"
echo "  sudo systemctl start ${SERVICE_NAME} # Ejecutar manualmente"
echo ""
echo "El link PCIe se activará automáticamente al iniciar la PC."
echo ""