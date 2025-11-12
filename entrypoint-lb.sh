#!/bin/sh
# Entrypoint script para generar nginx-lb.conf dinámicamente
# Esta es la práctica estándar en producción: generar configuración dinámica al inicio

set -e

# Obtener número de réplicas de la variable de entorno
# La variable es pasada desde docker-compose.yml o desde el .env
REPLICAS=${DATA_INGESTION_REPLICAS:-1}

# Validar que sea un número válido
if ! [ "$REPLICAS" -ge 1 ] 2>/dev/null; then
    echo "Warning: DATA_INGESTION_REPLICAS inválido ('$REPLICAS'), usando 1 por defecto"
    REPLICAS=1
fi

echo "[Load Balancer] Generando configuración para $REPLICAS réplica(s)..."

# Generar configuración completa dinámicamente
cat > /etc/nginx/nginx.conf << EOF
worker_processes auto;

events {
  worker_connections 1024;
}

http {
  # Resolver DNS de Docker para descubrimiento dinámico
  resolver 127.0.0.11 valid=10s;
  resolver_timeout 5s;

  # Formato de log personalizado con información detallada de upstream
  log_format upstream_detailed '\$remote_addr - \$remote_user [\$time_local] '
                           '"\$request" \$status \$body_bytes_sent '
                           '"\$http_referer" "\$http_user_agent" '
                           'upstream_addr: \$upstream_addr '
                           'upstream_status: \$upstream_status '
                           'upstream_response_time: \$upstream_response_time '
                           'request_time: \$request_time';

  # Logging con formato detallado
  access_log /var/log/nginx/lb-access.log upstream_detailed;
  access_log /dev/stdout upstream_detailed;
  error_log /var/log/nginx/lb-error.log warn;
  error_log /dev/stderr warn;

  # Load balancer para be-data-ingestion
  # Configuración generada dinámicamente con $REPLICAS réplica(s)
  upstream be-data-ingestion {
EOF

# Agregar una línea server por cada réplica individual
# Docker Compose crea réplicas con nombres: rootly-deployment-be-data-ingestion-1, rootly-deployment-be-data-ingestion-2, etc.
for i in $(seq 1 $REPLICAS); do
    echo "    server rootly-deployment-be-data-ingestion-$i:8000 max_fails=3 fail_timeout=30s;" >> /etc/nginx/nginx.conf
done

cat >> /etc/nginx/nginx.conf << EOF
    
    # Método de balanceo: round-robin (por defecto)
    # Cambiar a 'least_conn;' para balanceo por conexiones
    # Cambiar a 'ip_hash;' para sticky sessions
    keepalive 32;
  }

  server {
    listen 80;
    server_name load-balancer;

    location / {
      proxy_pass http://be-data-ingestion;
      proxy_http_version 1.1;
      proxy_set_header Host \$host;
      proxy_set_header X-Real-IP \$remote_addr;
      proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
      proxy_set_header X-Forwarded-Proto \$scheme;
      proxy_set_header Connection "";
      
      proxy_connect_timeout 60s;
      proxy_send_timeout 60s;
      proxy_read_timeout 60s;
      
      proxy_buffering on;
      proxy_buffer_size 4k;
      proxy_buffers 8 4k;
      
      # Health check para remover instancias no disponibles
      proxy_next_upstream error timeout http_500 http_502 http_503;
      proxy_next_upstream_tries 3;
      proxy_next_upstream_timeout 10s;
    }

    location /lb-health {
      access_log off;
      return 200 "Load balancer healthy - Replicas: $REPLICAS\n";
      add_header Content-Type text/plain;
    }
  }
}
EOF

# Test de la configuración de nginx antes de iniciar
echo "[Load Balancer] Validando configuración..."
nginx -t

echo "[Load Balancer] ✓ Configuración generada y validada para $REPLICAS réplica(s)"
for i in $(seq 1 $REPLICAS); do
    echo "[Load Balancer]   → rootly-deployment-be-data-ingestion-$i:8000"
done

# Ejecutar nginx en primer plano
exec nginx -g 'daemon off;'

