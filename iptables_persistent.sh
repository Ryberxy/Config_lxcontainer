#!/bin/bash
#Roberto Martín Rivera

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
    echo -e "${GREEN}✓ Contenedor iniciado${NC}"
else
    echo -e "${GREEN}✓ Contenedor ya está en ejecución${NC}"
fi

# --- 4. Instalar iptables e iptables-persistent dentro del contenedor ---
echo "Instalando iptables y iptables-persistent dentro del contenedor..."
lxc-attach -n "$CONTENEDOR" -- bash -c "apt update && apt install -y iptables iptables-persistent"

# Activar bit de forwarding - router
lxc-attach -n "$CONTENEDOR" -- bash -c 'cat <<EOF > /etc/sysctl.d/10.net.conf
sysctl net.ipv4.ip_forward=1
EOF'

lxc-attach -n "$CONTENEDOR" -- sysctl --system

# --- 5. Crear /usr/local/bin dentro del contenedor ---
lxc-attach -n "$CONTENEDOR" -- mkdir -p /usr/local/bin

# --- 6. Crear el script iptables.sh ---
lxc-attach -n "$CONTENEDOR" -- bash -c 'cat <<EOF > /usr/local/bin/iptables.sh
#!/bin/bash
iptables-restore < /etc/iptables/rules.v4
EOF'

lxc-attach -n "$CONTENEDOR" -- chmod +x /usr/local/bin/iptables.sh

# --- 7. Crear el servicio NATworking.service ---
lxc-attach -n "$CONTENEDOR" -- bash -c 'cat <<EOF > /etc/systemd/system/NATworking.service
[Unit]
Description=Reglas de iptables
After=systemd-sysctl.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/iptables.sh

[Install]
WantedBy=multi-user.target
EOF'

# --- 8. Recargar systemd y habilitar el servicio ---
lxc-attach -n "$CONTENEDOR" -- systemctl daemon-reload
lxc-attach -n "$CONTENEDOR" -- systemctl enable NATworking.service

echo "Configuración completada. El servicio NATworking está habilitado."
