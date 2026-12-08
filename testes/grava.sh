#!/bin/zsh
# grava.sh X,Y,L,A SEGUNDOS PASTA: fotos da tela (screencapture -x, sem acender o aviso roxo) a cada 50 ms.
# Cada foto é lançada em paralelo; monte a folha pela hora de escrita (folha.py), não pela ordem de lançamento.
mkdir -p $3
fim=$(( $(date +%s) + $2 ))
n=0
while [ $(date +%s) -lt $fim ]; do
  screencapture -x -R$1 $3/q$(printf %05d $n).png &
  n=$((n+1))
  sleep 0.05
done
wait
