# Cortina

Hides menu bar icons on macOS 27. Click the arrow and the hidden icons appear in a small strip under the menu bar. Click one to use it.

![Icons shown, then hidden](previa.png)

## Why another one

On macOS 27, Hidden Bar and similar apps hide icons by turning on the system's assessment (exam) mode. While that mode is on, macOS blocks the clock, Notification Center and some indicators.

Cortina does not use that mode. It places invisible spacers next to its arrow, and the icons to their left no longer fit on the bar. It has no network code.

Showing those icons in the bar again makes macOS slide them in from the far left, across half the screen on an external display. So Cortina shows them in a strip under the bar instead, where each one appears in place. Clicking a system icon in the strip opens its menu right there. An app's icon only answers from the bar, so Cortina covers the bar with a picture of itself, brings the icon back underneath and opens it, then hides it again when the menu closes.

## Install

You need macOS 27 and the Command Line Tools (`xcode-select --install`). Xcode is not required.

```sh
git clone https://github.com/dsxiis/cortina.git
cd cortina
./instalar.sh
```

The script builds the app on your Mac and copies it to `/Applications`.

## Permissions

The strip needs two permissions, which Cortina asks for the first time it opens:

- **Accessibility**, to find the hidden icons and click them.
- **Screen Recording**, to show what each icon looks like. Without it the strip shows the app icons instead. macOS asks you to reopen Cortina after you turn it on.

To choose between the strip and the bar itself, right-click the arrow and open **Where to show hidden icons**. Without Accessibility, Cortina always uses the bar.

## Use

- **Choose what hides:** hold ⌘ and drag icons to the left of the arrow.
- **Show in the bar:** ⌥-click the arrow.
- **Options:** right-click the arrow to change its style (chevron, arrow, dot, line, three dots or invisible), the auto-hide delay, show on hover and open at login.

## Limits

- Tested on macOS 27.2.1 with a notched MacBook Pro and a 1920 pt external display. Please open an issue with your display sizes if icons stay visible or macOS shows its own `«` button.
- System indicators that appear left of the arrow, such as the screen recording one, hide too.
- The strip shows each icon as it looked the last time it was in the bar. Icons that change on their own, like a timer, may look older there.
- A macOS update can change how the menu bar lays out icons and break this.

## Em português

A Cortina esconde os ícones da barra de menu no macOS 27 sem travar o relógio e as notificações. Ao clicar na bolinha, os escondidos aparecem numa faixa embaixo da barra. Instale com os comandos acima e libere Acessibilidade e Gravação de Tela quando o Mac pedir. Para escolher o que some, segure ⌘ e arraste o ícone para a esquerda da setinha. Para ver os escondidos na própria barra, clique com o botão direito na bolinha e escolha em **Onde mostrar os escondidos**.

## Credits

`AutoCollapsePopupGuard.swift` and the arrow styles come from [Hidden Bar](https://github.com/consolelabs/hidden) (MIT, see `LICENCA-HiddenBar.txt`).
