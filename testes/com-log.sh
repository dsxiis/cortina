#!/bin/zsh
# com-log.sh ARQUIVO: reabre a Cortina instalada com o registro ligado (como depois de reiniciar o Mac).
pkill -x Cortina; while pgrep -x Cortina >/dev/null; do sleep 0.2; done
CORTINA_LOG=1 nohup /Applications/Cortina.app/Contents/MacOS/Cortina > ${1:-/tmp/cortina.log} 2>&1 &
