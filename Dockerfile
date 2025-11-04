FROM nginx:alpine

# Instalar gettext para envsubst (ya viene en alpine, pero por si acaso)
RUN apk add --no-cache gettext

# Copiar entrypoint script
COPY entrypoint-lb.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# Copiar template (opcional, el script puede generar directamente)
COPY nginx-lb.conf.template /etc/nginx/nginx.conf.template

# Usar el entrypoint script en lugar del comando por defecto
ENTRYPOINT ["/entrypoint.sh"]

