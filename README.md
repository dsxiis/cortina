# Cortina

Hides menu bar icons on macOS 27. Click the arrow to show them, click again to hide them.

![Icons shown, then hidden](previa.png)

## Why another one

On macOS 27, Hidden Bar and similar apps hide icons by turning on the system's assessment (exam) mode. While that mode is on, macOS blocks the clock, Notification Center and some indicators.

Cortina does not use that mode. It places invisible spacers next to its arrow, and the icons to their left no longer fit on the bar. It needs no permissions and has no network code.

## Install

You need macOS 27 and the Command Line Tools (`xcode-select --install`). Xcode is not required.

```sh
git clone https://github.com/dsxiis/cortina.git
cd cortina
./instalar.sh
```

The script builds the app on your Mac and copies it to `/Applications`.

## Use

- **Choose what hides:** hold ⌘ and drag icons to the left of the arrow.
- **Options:** right-click the arrow to change its style (chevron, arrow, dot, line, three dots or invisible), the auto-hide delay, show on hover and open at login.

## Limits

- Tested on macOS 27.2.1 with a notched MacBook Pro and a 1920 pt external display. Please open an issue with your display sizes if icons stay visible or macOS shows its own `«` button.
- The spacers leave a small gap next to the arrow while icons are shown.
- System indicators that appear left of the arrow, such as the screen recording one, hide too.
- A macOS update can change how the menu bar lays out icons and break this.

## Em português

A Cortina esconde os ícones da barra de menu no macOS 27 sem travar o relógio e as notificações. Instale com os comandos acima. Para escolher o que some, segure ⌘ e arraste o ícone para a esquerda da setinha.

## Credits

`AutoCollapsePopupGuard.swift` and the arrow styles come from [Hidden Bar](https://github.com/consolelabs/hidden) (MIT, see `LICENCA-HiddenBar.txt`).
