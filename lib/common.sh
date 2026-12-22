# Общие функции для скриптов, которые выполняются на ВМ.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/config.env"
source "$ROOT/secrets.env"
export DEBIAN_FRONTEND=noninteractive

log() { echo -e "\n=== [$(hostname)] $* ==="; }
die() { echo "ОШИБКА: $*" >&2; exit 1; }

# защита от случайного запуска не на той машине
require_vm() {
  [[ $EUID -eq 0 ]] || die "нужен sudo"
  grep -q '^ID=ubuntu' /etc/os-release || die "скрипт только для ВМ с Ubuntu"
}

apt_install() {
  apt-get -o DPkg::Lock::Timeout=300 update -qq
  apt-get -o DPkg::Lock::Timeout=300 install -y -qq "$@" >/dev/null
}

sql() { mysql -N -B -e "$1"; }

enable_restart() { systemctl reset-failed "$@" 2>/dev/null || true; systemctl enable -q "$@"; systemctl restart "$@"; }
