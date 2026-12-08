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
# -a: rodando pelo item "Atualizar" do menu, a Cortina antiga é mãe deste script, e sem -a o pkill a pularia.
pkill -a -x Cortina || true
while pgrep -a -x Cortina >/dev/null; do sleep 0.2; done
sleep 1
ditto $A /Applications/Cortina.app
open /Applications/Cortina.app
