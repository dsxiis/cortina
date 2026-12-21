#!/bin/zsh
# alterna.sh abrir|fechar: abre ou fecha a barra sem o mouse, pelo mesmo caminho do clique na setinha.
# alterna.sh tampa X: finge o mouse parado em X (x global, barra da tela principal) por 1,2 s e mostra a tampa de verdade; o registro traz os trechos.
# Só funciona com a Cortina aberta pelo `com-log.sh` (CORTINA_LOG ligado): sem o registro, ela não escuta.
# Espere ao menos 2 s entre abrir e fechar. Se a fase não for a certa (já aberta, ainda fechando), ela ignora e diz no registro.
# alterna.sh menus X: finge que os menus do app da frente acabam em X (0 volta ao de verdade).
[[ $1 == abrir || $1 == fechar || $1 == tampa || $1 == menus ]] || { echo "uso: alterna.sh abrir|fechar|tampa X|menus X"; exit 1; }
[[ $1 == tampa || $1 == menus ]] && set -- "$1:$2"
osascript -l JavaScript -e "ObjC.import('Foundation'); \$.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObject(\$('local.cortina.teste'), \$('$1'))"
