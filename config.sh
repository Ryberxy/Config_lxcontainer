#!/bin/bash
# Roberto Martín Rivera
# Script para configurar contenedor LXC/LXD con netplan

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # Sin color

echo -e "${GREEN}=== Configurador de Contenedor LXC ===${NC}\n"

# Pedir nombre del contenedor
read -p "Introduce el nombre del contenedor: " CONTENEDOR

# Verificar si el contenedor existe
if ! lxc-info -n "$CONTENEDOR"; then
    echo -e "${RED}Error: El contenedor '$CONTENEDOR' no existe${NC}"
    exit 1
fi

echo -e "${GREEN} Contenedor '$CONTENEDOR' encontrado${NC}"

# Verificar el estado del contenedor
ESTADO=$(lxc-info -n "$CONTENEDOR" -s | awk '{print $2}')

if [ "$ESTADO" != "RUNNING" ]; then
    echo -e "${YELLOW}El contenedor está detenido. Iniciando...${NC}"
    lxc-start -n "$CONTENEDOR"
    sleep 3
    echo -e "${GREEN} Contenedor iniciado${NC}"
else
    echo -e "${GREEN} Contenedor ya está en ejecución${NC}"
fi

# Instalar paquetes
echo -e "\n${YELLOW}Instalando nano y netplan.io...${NC}"
lxc-attach -n "$CONTENEDOR" -- apt update
lxc-attach -n "$CONTENEDOR" -- apt install -y nano netplan.io
echo -e "${GREEN}✓ Paquetes instalados${NC}"

# Crear directorio y script udevadm
echo -e "\n${YELLOW}Configurando udevadm mock...${NC}"
lxc-attach -n "$CONTENEDOR" -- mkdir -p /usr/local/bin
lxc-attach -n "$CONTENEDOR" -- bash -c "echo -e '#!/bin/sh\nexit 0' > /usr/local/bin/udevadm"
lxc-attach -n "$CONTENEDOR" -- chmod +x /usr/local/bin/udevadm
echo -e "${GREEN} udevadm mock creado${NC}"

# Obtener interfaces de red del contenedor
echo -e "\n${YELLOW}Detectando interfaces de red del contenedor...${NC}"
INTERFACES=$(lxc-attach -n "$CONTENEDOR" -- ip -o link show | awk -F': ' '{print $2}' | grep -v "lo" | cut -d'@' -f1)

if [ -z "$INTERFACES" ]; then
    echo -e "${RED}No se encontraron interfaces de red${NC}"
    exit 1
fi

echo -e "${GREEN}Interfaces encontradas:${NC}"
echo "$INTERFACES"

# Configurar netplan
echo -e "\n${YELLOW}=== Configuración de Netplan ===${NC}\n"

# Crear el archivo YAML
NETPLAN_FILE="/etc/netplan/10-lxc.yaml"
YAML_CONTENT="network:\n  version: 2\n  ethernets:"

# Procesar cada interfaz
for IFACE in $INTERFACES; do
    echo -e "\n${GREEN}Configurando interfaz: $IFACE${NC}"
    
    # Preguntar tipo de configuración
    echo "¿Cómo quieres configurar $IFACE?"
    echo "1) DHCP"
    echo "2) IP estática"
    read -p "Selecciona una opción (1/2): " OPCION
    
    YAML_CONTENT="${YAML_CONTENT}\n    $IFACE:"
    
    case $OPCION in
        1)
            echo -e "${GREEN}Configurando $IFACE con DHCP${NC}"
            YAML_CONTENT="${YAML_CONTENT}\n      dhcp4: true"
            ;;
        2)
            read -p "Introduce la dirección IP (ej: 192.168.1.100): " IP_ADDRESS
	    read -p "Introduce la máscara de red (ej: 24): " SUBRED
            read -p "Introduce la puerta de enlace (ej: 192.168.1.1): " GATEWAY
            read -p "Introduce los servidores DNS separados por coma (ej: 8.8.8.8,8.8.4.4): " DNS_SERVERS
            
            YAML_CONTENT="${YAML_CONTENT}\n      dhcp4: false"
            YAML_CONTENT="${YAML_CONTENT}\n      addresses:"
            YAML_CONTENT="${YAML_CONTENT}\n        - $IP_ADDRESS/$SUBRED"
            
            if [ -n "$GATEWAY" ]; then
                YAML_CONTENT="${YAML_CONTENT}\n      routes:"
                YAML_CONTENT="${YAML_CONTENT}\n        - to: default"
                YAML_CONTENT="${YAML_CONTENT}\n          via: $GATEWAY"
            fi
            
            if [ -n "$DNS_SERVERS" ]; then
                YAML_CONTENT="${YAML_CONTENT}\n      nameservers:"
                YAML_CONTENT="${YAML_CONTENT}\n        addresses: [${DNS_SERVERS}]"
            fi
            
            echo -e "${GREEN} $IFACE configurada con IP estática${NC}"
            ;;
        *)
            echo -e "${YELLOW}Opción no válida, configurando $IFACE con DHCP por defecto${NC}"
            YAML_CONTENT="${YAML_CONTENT}\n      dhcp4: true"
            ;;
    esac
done

# Crear el archivo netplan en el contenedor
echo -e "\n${YELLOW}Creando archivo de configuración netplan...${NC}"
lxc-attach -n "$CONTENEDOR" -- bash -c "echo -e '$YAML_CONTENT' > $NETPLAN_FILE"

# Mostrar la configuración creada
echo -e "\n${GREEN}=== Configuración creada en $NETPLAN_FILE ===${NC}"
lxc-attach -n "$CONTENEDOR" -- cat "$NETPLAN_FILE"

# Preguntar si quiere aplicar la configuración
echo -e "\n${YELLOW}¿Quieres aplicar la configuración de red ahora?${NC}"
read -p "(s/n): " APLICAR

if [ "$APLICAR" = "s" ] || [ "$APLICAR" = "S" ]; then
    echo -e "${YELLOW}Aplicando configuración netplan...${NC}"
    lxc-attach -n "$CONTENEDOR" -- netplan apply
    echo -e "${GREEN} Configuración aplicada${NC}"
    
    echo -e "\n${GREEN}Nuevas direcciones IP:${NC}"
    lxc-attach -n "$CONTENEDOR" -- ip addr show
else
    echo -e "${YELLOW}Configuración guardada pero no aplicada.${NC}"
    echo -e "Para aplicarla más tarde, ejecuta: ${GREEN}lxc-attach -n $CONTENEDOR -- netplan apply${NC}"
fi

# Resumen final
echo -e "\n${GREEN}=== Configuración completada ===${NC}"
echo -e "Contenedor: ${GREEN}$CONTENEDOR${NC}"
echo -e "Estado: ${GREEN}RUNNING${NC}"
echo -e "Paquetes instalados: ${GREEN}nano, netplan.io${NC}"
echo -e "udevadm mock: ${GREEN}Creado${NC}"
echo -e "Netplan: ${GREEN}Configurado en $NETPLAN_FILE${NC}"
echo -e "\n${YELLOW}Para acceder al contenedor: ${GREEN}lxc-attach -n $CONTENEDOR -- bash${NC}"
