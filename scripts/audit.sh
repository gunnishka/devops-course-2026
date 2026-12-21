#!/usr/bin/env bash
set -uo pipefail

PASS=0; FAIL=0

check() {
    local desc="$1" expected="$2" actual="$3"
    if [[ "$actual" == "$expected" ]]; then
        echo "  [OK]   $desc"; ((PASS++))
    else
        echo "  [FAIL] $desc (ожидалось: '$expected', получено: '$actual')"; ((FAIL++))
    fi
}

echo "Аудит конфигурации: $(hostname -f), $(date '+%Y-%m-%d %H:%M')"

echo "[1] Служба SSH"
check "Вход от имени root запрещён"        "no"  "$(sudo sshd -T | awk '/^permitrootlogin/{print $2}')"
check "Парольная аутентификация отключена" "no"  "$(sudo sshd -T | awk '/^passwordauthentication/{print $2}')"
ports=$(sudo sshd -T | awk '/^port / {print $2}')
valid=no
if [[ -n "$ports" ]] && awk 'NF != 1 || !/^[0-9]+$/ || $1 < 1 || $1 == 22 || $1 > 65535 {exit 1}' <<< "$ports"; then valid=yes; fi
check "SSH использует нестандартный порт ($ports)" yes "$valid"
check "MaxAuthTries" 3 "$(sudo sshd -T | awk '/^maxauthtries / {print $2}')"

echo "[2] Межсетевой экран"
check "Межсетевой экран активен" "active" "$(sudo env LC_ALL=C ufw status | awk '/^Status:/{print $2}')"
check "Входящий трафик по умолчанию запрещён" deny "$(sudo env LC_ALL=C ufw status verbose | awk '/^Default: .*\(incoming\)/ {print $2}')"

echo "[3] Учётные записи"
awk -F: '$3>=1000 && $3<65534 {printf "    %s (uid=%s)\n",$1,$3}' /etc/passwd

echo "[4] Веб-сервер"
check "Nginx запущен" active "$(systemctl is-active nginx)"
nginx_config=no
if sudo nginx -t >/dev/null 2>&1; then nginx_config=yes; fi
check "Конфигурация Nginx корректна" yes "$nginx_config"
cert_valid=no
if openssl x509 -in /etc/ssl/certs/devops.crt -noout -checkend "${CERT_MIN_SECONDS:-2592000}" >/dev/null 2>&1; then cert_valid=yes; fi
check "Остаток срока действия сертификата достаточен" yes "$cert_valid"
web_permissions=no
if writable=$(find /var/www/devops-site -perm -o+w -print -quit) &&
    [[ -z "$writable" && "$(sudo stat -c '%a' /etc/ssl/private/devops.key)" = 600 ]]; then
    web_permissions=yes
fi
check "Права каталога сайта и закрытого ключа корректны" yes "$web_permissions"

echo "[5] Контейнеризация"
check "Docker запущен" active "$(systemctl is-active docker)"
check "PostgreSQL готов" healthy "$(sudo docker inspect -f '{{.State.Health.Status}}' app-db-1 2>/dev/null)"
port_policy=no
if ss -H -tln | awk '$4 ~ /:(5000|5432)$/ && $4 !~ /^127\.0\.0\.1:/ {bad=1} END {exit bad}'; then
    port_policy=yes
fi
check "Порты 5000 и 5432 не слушают внешние адреса" yes "$port_policy"
check "Права файла окружения" 600 "$(stat -c '%a' /home/devops/app/.env 2>/dev/null)"

echo "Пройдено: $PASS, не пройдено: $FAIL"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
