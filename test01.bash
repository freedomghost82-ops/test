!/bin/bash

# Скрипт: test_monitor.sh
# Описание: Полное решение для мониторинга процесса test
# Использование:
#   Установка: sudo ./test_monitor.sh --install
#   Удаление: sudo ./test_monitor.sh --uninstall  
#   Ручной запуск: sudo ./test_monitor.sh --run

set -e

# Конфигурация
PROCESS_NAME="test"
MONITOR_URL="https://test.com/monitoring/test/api"
LOG_FILE="/var/log/monitoring.log"
SERVICE_FILE="/etc/systemd/system/monitor-test.service"
TIMER_FILE="/etc/systemd/system/monitor-test.timer"
SCRIPT_FILE="/usr/local/bin/monitor_test.sh"
STATE_FILE="/var/run/monitor_test.state"
TIMEOUT=10

# Цвета для вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Функция логирования
log_message() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"
}

# Проверка прав root
check_root() {
    if [[ $EUID -ne 0 ]]; then
        echo -e "${RED}Ошибка: Скрипт должен запускаться с правами root${NC}"
        exit 1
    fi
}

# Создание скрипта мониторинга
create_monitor_script() {
    cat > "$SCRIPT_FILE" << 'EOF'
#!/bin/bash

# Конфигурация
PROCESS_NAME="test"
MONITOR_URL="https://test.com/monitoring/test/api"
LOG_FILE="/var/log/monitoring.log"
TIMEOUT=10

# Функция логирования
log_message() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"
}

# Проверка запущен ли процесс
check_process() {
    if pgrep -x "$PROCESS_NAME" >/dev/null; then
        return 0
    else
        return 1
    fi
}

# Проверка HTTP доступности
check_http() {
    if command -v curl >/dev/null 2>&1; then
        if curl --silent --max-time "$TIMEOUT" --insecure -f "$MONITOR_URL" >/dev/null 2>&1; then
            return 0
        else
            return 1
        fi
    else
        log_message "ОШИБКА: curl недоступен для HTTP проверки"
        return 1
    fi
}

# Основная логика мониторинга
main() {
    local current_status
    local previous_status
    
    # Читаем предыдущий статус из файла состояния
    local state_file="/var/run/monitor_test.state"
    if [[ -f "$state_file" ]]; then
        previous_status=$(cat "$state_file")
    else
        previous_status="unknown"
    fi
    
    # Проверяем текущий статус процесса
    if check_process; then
        current_status="running"
        
        # Процесс запущен - проверяем HTTP доступность
        if check_http; then
            http_status="available"
        else
            http_status="unavailable"
            log_message "ОШИБКА: Сервер мониторинга $MONITOR_URL недоступен"
        fi
        
        # Логируем перезапуск процесса (если предыдущий статус был restarting)
        if [[ "$previous_status" == "restarting" ]]; then
            log_message "ИНФО: Процесс $PROCESS_NAME был успешно перезапущен"
        elif [[ "$previous_status" != "running" ]]; then
            log_message "ИНФО: Процесс $PROCESS_NAME теперь запущен"
        fi
        
    else
        current_status="stopped"
        
        # Логируем остановку процесса только если ранее он был запущен
        if [[ "$previous_status" == "running" ]]; then
            log_message "ПРЕДУПРЕЖДЕНИЕ: Процесс $PROCESS_NAME остановился"
        fi
        # Если процесс не запущен - ничего не делаем (требование №4)
    fi
    
    # Сохраняем текущий статус для следующей проверки
    echo "$current_status" > "$state_file"
}

# Обработка сигналов для корректного завершения
cleanup() {
    log_message "ИНФО: Скрипт мониторинга остановлен"
    exit 0
}

trap cleanup EXIT INT TERM

# Запуск основной функции
main
EOF

    chmod +x "$SCRIPT_FILE"
    echo -e "${GREEN}Скрипт мониторинга создан: $SCRIPT_FILE${NC}"
}

# Создание systemd сервиса
create_service_file() {
    cat > "$SERVICE_FILE" << EOF
[Unit]
Description=Мониторинг процесса test
After=network.target
Wants=network.target

[Service]
Type=oneshot
User=root
ExecStart=$SCRIPT_FILE
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF
    echo -e "${GREEN}Сервис systemd создан: $SERVICE_FILE${NC}"
}

# Создание systemd таймера
create_timer_file() {
    cat > "$TIMER_FILE" << EOF
[Unit]
Description=Запуск мониторинга процесса test каждую минуту
Requires=monitor-test.service

[Timer]
OnCalendar=*:*:00
AccuracySec=1s
Persistent=true

[Install]
WantedBy=timers.target
EOF
    echo -e "${GREEN}Таймер systemd создан: $TIMER_FILE${NC}"
}

# Установка мониторинга
install_monitoring() {
    echo -e "${YELLOW}Начало установки системы мониторинга...${NC}"
    check_root
    
    # Создаем скрипт мониторинга
    create_monitor_script
    
    # Создаем systemd файлы
    create_service_file
    create_timer_file
    
    # Создаем лог-файл
    touch "$LOG_FILE"
    chmod 644 "$LOG_FILE"
    echo -e "${GREEN}Лог-файл создан: $LOG_FILE${NC}"
    
    # Перезагружаем systemd и включаем сервисы
    systemctl daemon-reload
    systemctl enable monitor-test.timer
    systemctl start monitor-test.timer
    
    echo -e "${GREEN}Установка завершена успешно!${NC}"
    echo -e "${YELLOW}Проверка статуса: systemctl status monitor-test.timer${NC}"
    echo -e "${YELLOW}Просмотр логов: tail -f $LOG_FILE${NC}"
}

# Удаление мониторинга
uninstall_monitoring() {
    echo -e "${YELLOW}Удаление системы мониторинга...${NC}"
    check_root
    
    # Останавливаем и отключаем сервисы
    systemctl stop monitor-test.timer 2>/dev/null || true
    systemctl disable monitor-test.timer 2>/dev/null || true
    
    # Удаляем файлы
    rm -f "$SCRIPT_FILE"
    rm -f "$SERVICE_FILE"
    rm -f "$TIMER_FILE"
    rm -f "$STATE_FILE"
    
    # Перезагружаем systemd
    systemctl daemon-reload
    
    echo -e "${GREEN}Удаление завершено успешно!${NC}"
    echo -e "${YELLOW}Лог-файл $LOG_FILE не был удален (может содержать важную информацию)${NC}"
}

# Ручной запуск мониторинга
run_monitoring() {
    echo -e "${YELLOW}Ручной запуск мониторинга...${NC}"
    check_root
    
    # Если скрипт мониторинга существует - запускаем его
    if [[ -f "$SCRIPT_FILE" ]]; then
        "$SCRIPT_FILE"
        echo -e "${GREEN}Мониторинг выполнен${NC}"
    else
        echo -e "${RED}Скрипт мониторинга не найден. Сначала выполните установку.${NC}"
        exit 1
    fi
}

# Показать справку
show_help() {
    echo "Использование: $0 [OPTION]"
    echo ""
    echo "Опции:"
    echo "  --install    Установить систему мониторинга"
    echo "  --uninstall  Удалить систему мониторинга" 
    echo "  --run        Выполнить мониторинг вручную"
    echo "  --help       Показать эту справку"
    echo ""
    echo "Примеры:"
    echo "  sudo $0 --install   # Установка"
    echo "  sudo $0 --run       # Ручной запуск"
    echo "  sudo $0 --uninstall # Удаление"
}

# Основная логика скрипта
main() {
    case "${1:-}" in
        --install)
            install_monitoring
            ;;
        --uninstall)
            uninstall_monitoring
            ;;
        --run)
            run_monitoring
            ;;
        --help|-h)
            show_help
            ;;
        *)
            echo -e "${RED}Ошибка: Неизвестная команда${NC}"
            echo ""
            show_help
            exit 1
            ;;
    esac
}

# Запуск основной функции
main "$@"
