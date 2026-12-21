# Cortina: instruções para agentes

App de barra de menu para o macOS 27 que esconde ícones (substitui o Hidden Bar). Swift puro, sem Xcode: compila com as Command Line Tools. Visão geral para pessoas no `README.md`.

## Onde está cada coisa

- `fontes/`: o app. `main.swift` (estados, clique, menu), `Barra.swift` (espaçadores que escondem), `Palco.swift` (fotos dos ícones durante a animação), `Itens.swift` (acessibilidade e fotos), `Estilo.swift` (desenhos da setinha), `Versao.swift` (aviso de versão nova).
- `instalar.sh`: compila, instala em `/Applications` e reabre. `atualizar.sh`: `git pull` e `instalar.sh`.
- `testes/`: clique de verdade, gravação da barra, sonda e registro. Leia `testes/LEIAME.md` antes de testar.
- Notas de quem mantém (medidas do macOS, decisões, histórico) ficam num `ESTADO.md` fora do git. Num worktree, ele está na pasta do clone principal: a primeira linha de `git worktree list`. Leia antes de mexer em `Barra.swift` ou nos estados.

## Comandos

- Compilar sem instalar (não mexe no app de ninguém):
  `swiftc -O -swift-version 5 -target $(uname -m)-apple-macosx26.0 fontes/*.swift -o "$(mktemp -d)/Cortina"`
- Instalar e abrir: `./instalar.sh`. Troca o app que está em uso no Mac: veja as regras abaixo.
- Registro: `testes/com-log.sh ARQUIVO` reabre a Cortina instalada com `CORTINA_LOG=1`, pelo `open` (rodada direto do shell ela sai com 134) e sem o agente do launchd. Terminou: `testes/com-log.sh fim` devolve o agente.
- Não há lint nem testes automáticos. Lógica pura (como `Versao.maior`) se testa compilando o arquivo com um `main.swift` de teste numa pasta temporária.

## Vários agentes ao mesmo tempo

- Cada agente num branch próprio (`agente/<assunto>`), num worktree. Nunca commitar direto na `main`.
- Terminou: abre um PR para a `main`, em português. No texto: o que muda para quem usa, o que foi testado e como, e o que não foi testado.
- Quem dá merge é a conversa principal da Cortina, que mantém o projeto, depois de conferir o PR. Nenhum outro agente dá merge.
- Não suba a versão do `Info.plist` num PR de mudança. Versão nova é um passo à parte, depois do merge: as Cortinas instaladas leem esse número na `main` para avisar de atualização.
- **A barra de menu é uma só.** Só um agente por vez pode rodar a Cortina, instalar ou clicar na barra. Os outros trabalham só no código e compilam sem instalar.
- **Teste com clique de verdade só com o ok do dono do Mac**, que pode estar usando o computador. Leva curta, nunca dezenas de cliques seguidos.
- Instalou um branch para testar? Depois, rode `./instalar.sh` no clone principal, para o app em uso voltar a ser o da `main`. O `instalar.sh` também grava de onde o app veio, e é dali que o item "Atualizar" roda.

## O que já se sabe (não refazer)

- Nunca esconder ligando o "modo prova" do macOS: trava o relógio, as notificações e os indicadores. É o que o Hidden Bar faz no macOS 27.
- A ordem da barra é guardada pelo macOS numa chave por ícone. A posição pedida pelo app só vale na primeira vez que o macOS vê o nome do item; para mudar um item de lugar, só com nome novo.
- A chave é a distância até a borda direita. Arrastar um ícone com ⌘ refaz a de quem está na barra; quem está fora (a lua do Foco desligado) fica com a velha e pode nascer do lado escondido. Por isso `Barra.assentar` recria a setinha no alto da folga depois de cada arrasto.
- Logo depois de abrir, a acessibilidade diz onde os ícones e as pílulas estão no balanço do macOS (0,6 s), não onde vão parar.
- O quadro de um espaçador largo não é confiável. Só o espaçador estreito serve para medir.
- Cada foto de tela acende o aviso de gravação, que empurra os ícones uns 3,5 pt. Nunca fotografar a tela a cada abrir ou fechar.
- O macOS 27 às vezes deixa a setinha com o fundo de "apertada" e engole o clique seguinte. O app não apaga esse fundo; o clique ainda chega pelo monitor global (`talvezEngolido`).
- `pkill` e `pgrep` do macOS pulam os processos pais de quem os chama. Por isso o `instalar.sh` usa `-a`.
- A setinha muda de lugar quando entra ícone à direita dela. Em teste, calcule o x pela linha `setinha A-B` do registro, nunca um x fixo.
- Para fechar um menu aberto num teste, use Esc, nunca um clique fora.
- Com "Abrir com o Mac e manter aberta" ligado, um agente do launchd (`~/Library/LaunchAgents/local.cortina.sempre.plist`) reabre a Cortina se ela cair, e uma aberta à mão sai para dar lugar à dele. O `testes/com-log.sh` tira o agente do ar (e o arquivo dele do lugar) durante o teste; `testes/com-log.sh fim` ou o `./instalar.sh` do clone principal o religa.

## Estilo

- Código, comentários, commits e PRs em português, frases curtas. Comentário explica o porquê, não o quê.
- Mudança mínima que resolve. Sem dependência nova.
- Commit no formato `x.y.z: o que mudou` só nos commits de versão; nos outros, só o que mudou.
