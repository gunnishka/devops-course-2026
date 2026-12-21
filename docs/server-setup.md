# Конфигурация виртуальной машины devops-vm

Установлена Ubuntu Server 24.04.5 LTS и OpenSSH. При первом запуске возникала ошибка таймера IO-APIC. Рабочие настройки ВМ включают IO-APIC, x2APIC, HPET и профиль KVM. Параметр ядра clocksource=acpi_pm. Ubuntu показывает два доступных vCPU.

## 1. Параметры машины

VirtualBox 7.2.24, Ubuntu Server 24.04 LTS (amd64), 2048 МБ ОЗУ, 2 ядра, динамический VDI 25 ГБ на SATA.

## 2. Сетевые интерфейсы

1. NAT обеспечивает доступ к пакетам Ubuntu.
2. VirtualBox Host-Only Ethernet Adapter связывает ВМ с Windows. Хост 192.168.56.1/24, DHCP включён.

Проверено командой `ip -brief address`: NAT 10.0.2.15/24, Host-only 192.168.56.101/24. Хостовой интерфейс 192.168.56.1.

## 3. Правило проброса портов

В VirtualBox у первого адаптера задано правило ssh для TCP с 127.0.0.1:2222 на порт 22 гостя. После настройки SSH изменён гостевой порт проброса на 2222. Действующее правило 127.0.0.1:2222 → гостевая ВМ:2222.

## 4. Учётные записи

Из консоли student выполнить `sudo adduser devops`, затем `sudo usermod -aG sudo devops`. Проверить группы через `id devops`. В консоли проверить отпечаток командой `sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`.

С хоста перенести только открытый ключ devops_vm.pub в ~/.ssh/authorized_keys пользователя devops. Владелец каталога и файла — devops. Права 700 и 600 соответственно. В конфигурации клиента задать Host devops, HostName 127.0.0.1, Port 2222, User devops и IdentityFile ~/.ssh/devops_vm. Проверить вход через `ssh devops` до отключения паролей.

## 5. Служба SSH

Сохранить резервную копию sshd_config. В /etc/ssh/sshd_config.d/99-hardening.conf записать

```text
Port 2222
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
LoginGraceTime 30
AllowUsers devops
```

Проверить ранние директивы в 50-cloud-init.conf. Если PasswordAuthentication yes имеет приоритет, закомментировать эту строку. Из консоли ВМ выполнить по порядку

```bash
sudo sshd -t && sudo sshd -T | grep -E '^(port|permitrootlogin|passwordauthentication|maxauthtries|allowusers) '
sudo systemctl disable --now ssh.socket
sudo systemctl enable --now ssh.service
sudo systemctl restart ssh
sudo ss -tlnp | grep sshd
```

После изменения проброса проверить новый сеанс. Для локального имени добавить в hosts Windows строку `192.168.56.101 devops.local`. В гостевой /etc/hosts задать `127.0.1.1 devops-vm.devops.local devops-vm` и проверить `hostname -f`.

## 6. Правила межсетевого экрана

В чистой системе после проверки SSH выполнить из консоли

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw limit 2222/tcp
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw enable
sudo ufw logging medium
sudo ufw status verbose
```

При восстановлении проверить отсутствие отдельного разрешающего правила для 2222/tcp перед LIMIT. Запустить `bash scripts/audit.sh` из корня репозитория.

## 7. Снимки состояния

Этапы воспроизведены и сохранены по отдельности. На чистом этапе есть student и OpenSSH на 22, учётная запись devops отсутствует, UFW выключен. Для усиления SSH из воспроизведённой базы переместите файл 01-pr05-baseline.conf из каталога sshd_config.d, если он присутствует.

- 01-clean-install после обновления и выключения Ubuntu.
- 02-keys-configured после успешного входа по ключу.
- 03-ssh-hardened после проверки нового порта 2222, до включения UFW.

## 8. Nginx, TLS и публикация сайта

Nginx и rsync установлены из репозитория Ubuntu. Сайт размещён в `/var/www/devops-site`, каталог принадлежит `devops:devops` и имеет режим `755`; файлы принадлежат `devops:devops` и имеют режим `644`. Веб-процессы `www-data` могут читать файлы, но не изменять их. Стандартная конфигурация отключена, активна ссылка `sites-enabled/devops-site`.

Конфигурация `/etc/nginx/sites-available/devops-site` перенаправляет HTTP на HTTPS с кодом 301 и обслуживает TLS 1.2/1.3 на 443. Открытый сертификат `/etc/ssl/certs/devops.crt` доступен для чтения; закрытый ключ `/etc/ssl/private/devops.key` принадлежит root и имеет режим `600`. Ключ открывает главный процесс Nginx, а рабочие процессы обслуживают запросы без доступа к нему.

Сертификат выпущен на 365 дней командой `sudo openssl req -x509 -nodes -days 365 -newkey rsa:2048 -keyout /etc/ssl/private/devops.key -out /etc/ssl/certs/devops.crt -subj '/CN=devops.local' -addext 'subjectAltName=DNS:devops.local'`. Сертификат самоподписанный; клиент проверяет его явно через `curl --cacert ~/devops.crt`. Сценарий `scripts/deploy.sh` синхронизирует `site/` посредством rsync с `--delete --chmod=D755,F644`, используя одно непарольное SSH-соединение, затем проверяет HTTPS. `scripts/audit.sh` проверяет службу и конфигурацию Nginx, остаток срока сертификата не менее 30 дней, отсутствие world-writable файлов сайта и режим `600` закрытого ключа.

## 9. Контейнеризация

Docker Engine 29.10.2 и Compose 5.8.1 установлены из официального apt-репозитория Docker для Ubuntu Noble. Пользователь devops входит в группу docker. Проект находится в /home/devops/app. Файл .env создаётся на ВМ по шаблону .env.example и принадлежит devops с правами 600.

Flask слушает порт 5000, доступный на ВМ только через 127.0.0.1. Порт PostgreSQL не опубликован. Сервисы используют сеть backend, данные PostgreSQL хранятся в томе app_db_data. Nginx передаёт /app/ на http://127.0.0.1:5000/ с заголовками Host, X-Real-IP, X-Forwarded-For и X-Forwarded-Proto.

## 10. Ansible

Проект расположен в ansible/ и запускается из файловой системы WSL. Управляемый узел devops-pr11 доступен по адресу 192.168.56.110. Первичный запуск использует inventory/bootstrap.ini и пользователя student, повторные запуски используют inventory/prod.ini и ключ пользователя devops. Ключ хоста сверяется по консоли ВМ.

Роль base устанавливает Docker и зависимости. Роль ssh добавляет пользователя и ключ до отключения парольного входа и настраивает UFW. Роль nginx проксирует HTTP на 127.0.0.1:5000. Роль app загружает ghcr.io/gunnishka/devops-ci-app:d8cb929d05732de3a6f5de307034575073d8ba20 и проверяет /health.

Из ansible/ сначала выполняется ansible-playbook -i inventory/bootstrap.ini site.yml --ask-pass --ask-become-pass, затем ansible-playbook site.yml. Проверка без изменений выполняется командой ansible-playbook verify.yml.
