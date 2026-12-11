# Cortina

Hides menu bar icons on macOS 27. Click the arrow and the hidden icons appear in place in the menu bar.

![Icons shown, then hidden](previa.png)

## Why another one

On macOS 27, Hidden Bar and similar apps hide icons by turning on the system's assessment (exam) mode. While that mode is on, macOS blocks the clock, Notification Center and some indicators.

Cortina does not use that mode. It places invisible spacers next to its arrow, and the icons to their left no longer fit on the bar. It has no network code.

Showing those icons again makes macOS slide them in from the end of the app menus, across half the screen on an external display, and hiding them slides them back. Nothing inside the menu bar changes that. So while macOS moves them, Cortina covers that part of the bar with a picture of it, where each icon grows or shrinks in its own place. When the real icons stop, the picture goes away and the bar underneath looks the same.

## Install

You need macOS 27 and the Command Line Tools (`xcode-select --install`). Xcode is not required.

```sh
git clone https://github.com/dsxiis/cortina.git
cd cortina
./instalar.sh
```

The script builds the app on your Mac and copies it to `/Applications`.

## Permissions

Icons appearing in place needs two permissions, which Cortina asks for the first time it opens:

- **Accessibility**, to find the hidden icons and where the app menus end.
- **Screen Recording**, to take the pictures of the bar and of each icon. macOS asks you to reopen Cortina after you turn it on.

Without them, Cortina still hides and shows the icons, but they slide in and out as macOS moves them. Without Accessibility it also can't see an app's icon that lands next to the arrow while the icons are hidden; it stays visible until you open and close once.

Every picture turns on macOS's screen recording dot next to the clock for a few seconds, and the dot nudges the menu bar icons a few points. So Cortina takes as few as it can: it keeps the picture of the bar and only takes new pictures of the icons when they change.

## Use

- **Choose what hides:** hold ⌘ and drag icons to the left of the arrow.
- **Options:** right-click the arrow to change its style (chevron, arrow, dot, line, three dots or invisible), the auto-hide delay, show on hover and open at login.
- **Always on:** "Open at login and keep running" adds a small launch agent (`~/Library/LaunchAgents/local.cortina.sempre.plist`). It opens Cortina at login and reopens it within seconds if it ever stops on its own. "Quit Cortina" still quits it for good.
- **Updates:** once a day Cortina reads the version number from this repository. When there is a newer one, the right-click menu shows "Update to version…", which runs `git pull` and `./instalar.sh` in the folder you installed from. Turn it off with "Check for updates" in the same menu. Versions before 1.5.0 don't check: update them once with `git pull && ./instalar.sh`.

## Limits

- Tested on macOS 27.2.1 with a notched MacBook Pro and a 1920 pt external display. Please open an issue with your display sizes if icons stay visible or macOS shows its own `«` button.
- System indicators that appear left of the arrow, such as the screen recording one, hide too.
- While they appear, icons look the way they did the last time Cortina took their picture. One that changes on its own, like a timer, may change when the picture goes away.
- A macOS update can change how the menu bar lays out icons and break this.

## Em português

A Cortina esconde os ícones da barra de menu no macOS 27 sem travar o relógio e as notificações. Ao clicar na bolinha, os escondidos aparecem no próprio lugar na barra, sem vir deslizando. Instale com os comandos acima e libere Acessibilidade e Gravação de Tela quando o Mac pedir. Para escolher o que some, segure ⌘ e arraste o ícone para a esquerda da setinha. Quando sai versão nova, o menu do botão direito mostra "Atualizar para a versão…", que baixa e instala sozinho. Com "Abrir com o Mac e manter aberta" ligado, a Cortina abre com o Mac e, se fechar sem ser por "Sair da Cortina", volta sozinha em segundos.

## Credits

`AutoCollapsePopupGuard.swift` and the arrow styles come from [Hidden Bar](https://github.com/consolelabs/hidden) (MIT, see `LICENCA-HiddenBar.txt`).
