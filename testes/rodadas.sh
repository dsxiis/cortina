#!/bin/zsh
# rodadas.sh REGISTRO [N]: N rodadas (20 se omitido) de abrir, clicar no meio da abertura, ver se a setinha ficou
# com o fundo cinza preso, clicar de novo (deve abrir) e fechar. Grava a barra durante a rodada, como nos testes
# em que o fundo cinza apareceu (1 vez em 10 a 20).
# Antes: com-log.sh REGISTRO. Mexe no mouse por uns 7 s por rodada: só com o ok do dono do Mac.
cd "${0:A:h}"
LOG=${1:?registro}; N=${2:-20}; D=$(mktemp -d)
LARGURA=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSScreen.screens.objectAtIndex(0).frame.size.width')
linhas() { tr -d '\000' < $LOG | wc -l | tr -d ' '; }
desde() { tr -d '\000' < $LOG | tail -n +$(($1 + 1)); }
for n in $(seq 1 $N); do
  # A setinha muda de lugar quando entra ícone à direita dela: x pela última posição no registro.
  d=$(tr -d '\000' < $LOG | grep -oE 'setinha [0-9]+-[0-9]+' | tail -1 | grep -oE '[0-9]+-[0-9]+')
  X=$(( ${LARGURA%.*} - (${d%-*} + ${d#*-}) / 2 ))
  (./grava.sh $((X - 480)),0,560,38 3 $D/g$n &); sleep 0.5
  ./clique $X 12; sleep 0.7; ./clique $X 12; ./clique $((X - 280)) 400 mover; sleep 2.2
  screencapture -x -R$((X - 82)),0,200,38 $D/s$n.png
  c=$(python3 -W ignore cinza.py $D/s$n.png | cut -d' ' -f1)
  L=$(linhas); ./clique $X 12; ./clique $((X - 280)) 400 mover; sleep 1.6
  g=$(desde $L | grep -c engolido); ab=$(desde $L | grep -c 'fase aberta')
  L=$(linhas); ./clique $X 12; ./clique $((X - 280)) 400 mover; sleep 1.5
  fe=$(desde $L | grep -c 'fase fechada')
  echo "$n x$X $c engolido=$g abriu=$ab fechou=$fe"
done
echo "fotos em $D"
