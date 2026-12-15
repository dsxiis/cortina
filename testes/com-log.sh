#!/bin/zsh
# com-log.sh ARQUIVO: reabre a Cortina instalada com o registro ligado (como depois de reiniciar o Mac).
# com-log.sh fim: fecha essa e devolve a Cortina ao agente do launchd, como estava.
# Abre pelo `open`: rodando o binário direto de um terminal, quem responde pela acessibilidade e pelas fotos é o
# terminal, e a Cortina saía na hora com 134 (visto em 14/12 no shell do Claude). O `open` troca o
# XPC_SERVICE_NAME, então, para a Cortina aberta à mão não devolver a vez ao agente, o arquivo dele sai do
# lugar durante o teste (com ele fora, ela se vê com "Abrir com o Mac e manter aberta" desligado).
agente=~/Library/LaunchAgents/local.cortina.sempre.plist
guardado=~/Library/LaunchAgents/.local.cortina.sempre.plist.teste
launchctl bootout gui/$(id -u)/local.cortina.sempre 2>/dev/null
pkill -a -x Cortina; while pgrep -a -x Cortina >/dev/null; do sleep 0.2; done
if [[ $1 == fim ]]; then
  [[ -f $guardado ]] && mv $guardado $agente
  [[ -f $agente ]] && launchctl bootstrap gui/$(id -u) $agente || open -a /Applications/Cortina.app
  exit
fi
[[ -f $agente ]] && mv $agente $guardado
saida=${1:-/tmp/cortina.log}
: > $saida
open -n -a /Applications/Cortina.app --env CORTINA_LOG=1 --stderr $saida
