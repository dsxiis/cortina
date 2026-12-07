#!/bin/zsh
# Compila e instala em /Applications. Só precisa das Command Line Tools.
set -e
cd "${0:A:h}"
A=$(mktemp -d)/Cortina.app
mkdir -p $A/Contents/MacOS
cp Info.plist $A/Contents/
swiftc -O -swift-version 5 -target $(uname -m)-apple-macosx26.0 fontes/*.swift -o $A/Contents/MacOS/Cortina
# Ad-hoc, mas com requisito fixo: o macOS guarda as permissões (Acessibilidade e Gravação de Tela) por ele,
# e não pelo hash do binário, que muda a cada compilação.
codesign -s - -f -r='designated => identifier "local.cortina"' $A
pkill -x Cortina || true
while pgrep -x Cortina >/dev/null; do sleep 0.2; done
sleep 1
ditto $A /Applications/Cortina.app
open /Applications/Cortina.app
