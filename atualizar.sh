#!/bin/zsh
# Baixa a versão nova e instala. A Cortina roda isto pelo item "Atualizar" do menu, ou: Cortina --atualizar
set -e
cd "${0:A:h}"
git pull --ff-only
./instalar.sh
