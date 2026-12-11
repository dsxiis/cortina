#!/bin/zsh
# com-log.sh ARQUIVO: reabre a Cortina instalada com o registro ligado (como depois de reiniciar o Mac).
# Com "Abrir com o Mac e manter aberta" ligado, o launchd reabriria a Cortina sem registro, e esta, aberta à mão,
# sairia para dar lugar à dele: o agente sai do ar durante o teste, e XPC_SERVICE_NAME faz esta passar pela dele
# (sem isso, ela religaria o agente e sairia). No fim, ./instalar.sh o religa.
launchctl bootout gui/$(id -u)/local.cortina.sempre 2>/dev/null
pkill -x Cortina; while pgrep -x Cortina >/dev/null; do sleep 0.2; done
CORTINA_LOG=1 XPC_SERVICE_NAME=local.cortina.sempre nohup /Applications/Cortina.app/Contents/MacOS/Cortina > ${1:-/tmp/cortina.log} 2>&1 &
