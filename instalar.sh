#!/bin/zsh
# Compila e instala em /Applications. Só precisa das Command Line Tools.
set -e
cd "${0:A:h}"
A=$(mktemp -d)/Cortina.app
mkdir -p $A/Contents/MacOS
cp Info.plist $A/Contents/
# Onde está este clone: o item "Atualizar" do menu roda o atualizar.sh daqui.
plutil -insert CortinaFonte -string "$PWD" $A/Contents/Info.plist
swiftc -O -swift-version 5 -target $(uname -m)-apple-macosx26.0 fontes/*.swift -o $A/Contents/MacOS/Cortina
# Ad-hoc, mas com requisito fixo: o macOS guarda as permissões (Acessibilidade e Gravação de Tela) por ele,
# e não pelo hash do binário, que muda a cada compilação.
codesign -s - -f -r='designated => identifier "local.cortina"' $A
# Com o agente que a mantém aberta (fontes/Sempre.swift), o launchd reabriria a Cortina no meio da troca. Troca o app inteiro de uma vez (a que
# está aberta segue com o arquivo antigo) e pede ao launchd para reiniciá-la já com o novo.
U=gui/$(id -u)/local.cortina.sempre
if launchctl print $U >/dev/null 2>&1; then
    rm -rf /Applications/.Cortina-nova.app /Applications/.Cortina-velha.app
    ditto $A /Applications/.Cortina-nova.app
    mv /Applications/Cortina.app /Applications/.Cortina-velha.app
    mv /Applications/.Cortina-nova.app /Applications/Cortina.app
    rm -rf /Applications/.Cortina-velha.app
    # -a: fecha também a Cortina que chamou este script pelo item "Atualizar" ou por --atualizar.
    pkill -a -x Cortina || true
    launchctl kickstart -k $U
    exit 0
fi
# -a: rodando pelo item "Atualizar" do menu, a Cortina antiga é mãe deste script, e sem -a o pkill a pularia.
pkill -a -x Cortina || true
while pgrep -a -x Cortina >/dev/null; do sleep 0.2; done
sleep 1
ditto $A /Applications/Cortina.app
open /Applications/Cortina.app
