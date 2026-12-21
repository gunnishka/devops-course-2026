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
