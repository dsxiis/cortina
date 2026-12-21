# Ferramentas de teste

Para conferir a Cortina na barra de verdade, com o mouse de verdade. Nada aqui entra no app.

## Compilar

```sh
cd testes
swiftc -O clique.swift -o clique -target $(uname -m)-apple-macos26
swiftc -O varre.swift -o varre -target $(uname -m)-apple-macos26
mkdir -p Sonda.app/Contents/MacOS && cp sonda/Info.plist Sonda.app/Contents/
swiftc -O sonda/main.swift -o Sonda.app/Contents/MacOS/Sonda -target $(uname -m)-apple-macos26 && codesign -s - -f Sonda.app
```

Sem o `-target`, o app sai para um macOS mais novo e não abre.

## O que cada uma faz

- `com-log.sh ARQUIVO`: fecha a Cortina e a reabre com o registro ligado (`CORTINA_LOG=1`), como depois de reiniciar o Mac. Cada linha do registro começa com os segundos do relógio. Abre pelo `open` (pelo shell, a Cortina saía com 134) e tira de lugar o arquivo do agente do launchd durante o teste. `com-log.sh fim` devolve o agente e a Cortina volta a ser a dele.
- `alterna.sh abrir|fechar`: abre ou fecha a barra sem mouse, pelo mesmo caminho do clique na setinha. A Cortina escuta uma `DistributedNotificationCenter` (`local.cortina.teste`, objeto `abrir` ou `fechar`) só quando aberta com `CORTINA_LOG` (use o `com-log.sh`); sem o registro, o gancho não existe. Fase errada (já aberta, ainda fechando) é ignorada e fica no registro como `teste: …`. Espere ao menos 2 s entre um e outro, e que a barra pare de abrir ou fechar (cerca de 1,3 s) antes do próximo. `alterna.sh menus X` finge que os menus do app da frente acabam em X (0 volta ao de verdade).
  - `alterna.sh tampa X`: finge o mouse parado em X (x global, na barra da tela principal) por 1,2 s, sem mexer no mouse de verdade. A tampa aparece de verdade e o registro traz `tampa: A-B C-D` (os trechos que ela cobre, com as pílulas de fora). Para conferir quem recebe o clique, rode logo depois `varre` ou uma consulta de acessibilidade no ponto: sobre a pílula responde o `com.apple.MenuBarAgent`, no resto do vão a `local.cortina`. A tampa some sozinha em 1,2 s.
  - Gravar uma abertura e um fechamento: `grava.sh 1300,0,756,30 5 PASTA &`, 0,7 s depois `alterna.sh abrir`, 2,4 s depois `alterna.sh fechar`, e `folha.py` na pasta. Com o registro vêm as linhas `pílulas abrindo` e `pílulas fechando` (de onde para onde elas andam).
- `clique X Y [mover|direito|arrastar X1]`: clique de verdade, em pontos globais com a origem no canto de cima da tela principal. Depois de clicar na setinha, rode `clique X Y mover` longe da barra: com o mouse em cima, ela não fecha sozinha (e, com "abrir ao passar o mouse", abre).
  - Para fechar um menu aberto, use Esc (`osascript -e 'tell application "System Events" to key code 53'`), não um clique: se o menu não abriu, o clique cai na janela de quem estiver ali.
  - "Passar o mouse" só abre com vários `mover` seguidos chegando à setinha; um pulo direto não conta.
- `varre X0 X1 Y`: lista os itens da barra entre X0 e X1 pela acessibilidade.
- `grava.sh X,Y,L,A SEGUNDOS PASTA`: fotos da faixa a cada 50 ms com `screencapture -x`, que não acende o aviso roxo de gravação. `folha.py PASTA SAIDA.png` empilha as fotos pela hora de escrita, com o tempo ao lado. Pela ordem de lançamento elas saem trocadas e parece que pisca.
- `rodadas.sh REGISTRO [N]`: repete o caso em que o macOS deixa a setinha com o fundo cinza preso (clique no meio da abertura, gravando a barra) e confere, rodada a rodada, se o fundo ficou (`cinza.py` olha a foto) e se o clique seguinte abriu e fechou a barra.
- `Sonda.app`: `open -n Sonda.app --args NOME SEMENTE [SEGUNDOS]` cria um ícone "T" com essa posição pedida ao macOS, diz onde ele caiu e sai depois de SEGUNDOS. Serve para ver onde um app novo aparece com a barra fechada (uma semente entre a da setinha e a dos espaçadores cai no vão, à mostra) e para testar o conserto da Cortina. Use um NOME novo a cada vez: o macOS só respeita a semente na primeira vez que vê o nome.

## Cuidados

- Teste com clique só com o ok do dono do Mac: ele pode estar usando o computador, e o mouse fica com o teste. Leva curta, e um agente por vez na barra.
- A setinha muda de lugar quando entra ícone à direita dela (a lua do Foco, por exemplo). Antes de cada clique, calcule o x pela última linha `setinha A-B` do registro: `x = largura da tela - (A + B) / 2`.
- Nunca clique para abrir e fechar a barra em menos de 1 s, nem arraste a setinha com ⌘ sem ter como pôr de volta: a barra é a de uso diário.
- No fim, confira com uma foto que a barra ficou fechada e a setinha no lugar.
- Medidas da ordem dos ícones: `~/Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist`, chave `TrailingItemPreferredPositions` (maior = mais à esquerda; o relógio é 0). O terminal lê; a Cortina não pode (o macOS nega sem perguntar).
