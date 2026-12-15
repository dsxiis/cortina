#!/bin/zsh
# alterna.sh abrir|fechar: abre ou fecha a barra sem o mouse, pelo mesmo caminho do clique na setinha.
# Só funciona com a Cortina aberta pelo `com-log.sh` (CORTINA_LOG ligado): sem o registro, ela não escuta.
# Espere ao menos 2 s entre abrir e fechar. Se a fase não for a certa (já aberta, ainda fechando), ela ignora e diz no registro.
[[ $1 == abrir || $1 == fechar ]] || { echo "uso: alterna.sh abrir|fechar"; exit 1; }
osascript -l JavaScript -e "ObjC.import('Foundation'); \$.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObject(\$('local.cortina.teste'), \$('$1'))"
