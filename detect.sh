#!/bin/bash
#
# detect.sh - Detecta CMP 30HX y verifica estado del link PCIe
#
# Uso: ./detect.sh
#

echo "=========================================="
echo "  Detección CMP 30HX - PHY Gen2"
echo "=========================================="
echo ""

# 1. Verificar que la GPU está presente
echo "[1] Buscando GPU NVIDIA CMP 30HX (10de:2189)..."
GPU_INFO=$(lspci -d 10de:2189 2>/dev/null)

if [ -z "$GPU_INFO" ]; then
    echo "    ✗ GPU CMP 30HX NO detectada"
    echo ""
    echo "    Verifica que:"
    echo "    - La GPU esté conectada físicamente"
    echo "    - El driver nvidia esté instalado"
    echo "    - lspci -d 10de: muestre la GPU"
    exit 1
fi

echo "    ✓ GPU detectada:"
echo "      $GPU_INFO"
echo ""

# 2. Obtener BDF (Bus:Device.Function)
BDF=$(echo "$GPU_INFO" | awk '{print $1}')
echo "[2] BDF de la GPU: $BDF"
echo ""

# 3. Verificar link PCIe actual
echo "[3] Estado del link PCIe..."
if [ -f "/sys/bus/pci/devices/${BDF}/current_link_speed" ]; then
    SPEED=$(cat "/sys/bus/pci/devices/${BDF}/current_link_speed")
    WIDTH=$(cat "/sys/bus/pci/devices/${BDF}/current_link_width")
    
    echo "    Velocidad: $SPEED"
    echo "    Anchura:   x$WIDTH"
    echo ""
    
    if echo "$SPEED" | grep -q "5.0"; then
        echo "    ✓ Gen2 ACTIVO (5.0 GT/s)"
    elif echo "$SPEED" | grep -q "2.5"; then
        echo "    ✗ Gen1 activo (2.5 GT/s) - se puede mejorar a Gen2"
    else
        echo "    ? Velocidad desconocida"
    fi
else
    echo "    ✗ No se pudo leer el estado del link"
fi
echo ""

# 4. Verificar driver nvidia
echo "[4] Driver nvidia..."
if lsmod | grep -q "^nvidia "; then
    echo "    ✓ Módulo nvidia cargado"
    
    # Verificar versión
    if [ -f "/proc/driver/nvidia/version" ]; then
        VERSION=$(head -1 /proc/driver/nvidia/version | grep -oP '\d+\.\d+\.\d+' || echo "desconocida")
        echo "    Versión: $VERSION"
    fi
    
    # Verificar nvidia-smi
    if command -v nvidia-smi &> /dev/null; then
        echo "    nvidia-smi: disponible"
        nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>/dev/null | head -1 | sed 's/^/      /'
    fi
else
    echo "    ✗ Módulo nvidia NO cargado"
    echo "      Instala el driver nvidia primero"
fi
echo ""

# 5. Verificar módulo phy_gen2_injector
echo "[5] Módulo phy_gen2_injector..."
if lsmod | grep -q "^phy_gen2_injector "; then
    echo "    ✓ Módulo cargado"
    
    # Verificar si el link está en Gen2
    if [ -f "/sys/bus/pci/devices/${BDF}/current_link_speed" ]; then
        SPEED=$(cat "/sys/bus/pci/devices/${BDF}/current_link_speed")
        if echo "$SPEED" | grep -q "5.0"; then
            echo "    ✓ Link en Gen2 (5.0 GT/s)"
        fi
    fi
else
    echo "    ✗ Módulo NO cargado"
    
    # Verificar si está instalado
    if modinfo phy_gen2_injector &> /dev/null; then
        echo "    ✓ Módulo instalado (no cargado)"
        echo "      Carga con: sudo modprobe phy_gen2_injector"
    else
        echo "    ✗ Módulo NO instalado"
        echo "      Ejecuta: sudo ./install.sh"
    fi
fi
echo ""

# 6. Verificar servicio systemd
echo "[6] Servicio systemd..."
if systemctl is-enabled phy-gen2-injector &> /dev/null; then
    echo "    ✓ Servicio habilitado"
    
    if systemctl is-active phy-gen2-injector &> /dev/null; then
        echo "    ✓ Servicio activo"
    else
        echo "    ○ Servicio inactivo (se activará al iniciar)"
    fi
else
    echo "    ✗ Servicio NO habilitado"
    echo "      Ejecuta: sudo ./install.sh"
fi
echo ""

# 7. Verificar DKMS
echo "[7] DKMS..."
if command -v dkms &> /dev/null; then
    DKMS_STATUS=$(dkms status 2>/dev/null | grep phy-gen2-injector || echo "")
    if [ -n "$DKMS_STATUS" ]; then
        echo "    ✓ DKMS configurado"
        echo "      $DKMS_STATUS"
    else
        echo "    ○ DKMS disponible pero módulo no registrado"
    fi
else
    echo "    ○ DKMS no disponible (instalación manual)"
fi
echo ""

# Resumen final
echo "=========================================="
echo "  RESUMEN"
echo "=========================================="

if [ -z "$GPU_INFO" ]; then
    echo "  ✗ GPU no detectada"
    exit 1
fi

if lsmod | grep -q "^phy_gen2_injector " && [ -f "/sys/bus/pci/devices/${BDF}/current_link_speed" ]; then
    SPEED=$(cat "/sys/bus/pci/devices/${BDF}/current_link_speed")
    if echo "$SPEED" | grep -q "5.0"; then
        echo "  ✓ TODO OK - Gen2 activo (5.0 GT/s)"
        exit 0
    fi
fi

echo "  ⚠ Configuración pendiente"
echo ""
echo "  Para completar la configuración:"
echo "    1. Instala el driver nvidia (si no está)"
echo "    2. Ejecuta: sudo ./install.sh"
echo "    3. Reinicia o carga el módulo manualmente"
echo ""