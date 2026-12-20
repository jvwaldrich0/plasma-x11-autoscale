<p align="center">
  <img src="assets/banner.svg" alt="plasma-x11-autoscale: escala por monitor no KDE Plasma em X11" width="100%">
</p>

<p align="center">
  <a href="https://github.com/jvwaldrich0/plasma-x11-autoscale/actions/workflows/tests.yml"><img alt="testes" src="https://github.com/jvwaldrich0/plasma-x11-autoscale/actions/workflows/tests.yml/badge.svg"></a>
  <img alt="KDE Plasma 5 e 6" src="https://img.shields.io/badge/KDE%20Plasma-5%20%7C%206-1d99f3?logo=kde&logoColor=white">
  <img alt="X11" src="https://img.shields.io/badge/sess%C3%A3o-X11%20%2F%20Xorg-0b1220">
  <img alt="bash" src="https://img.shields.io/badge/feito%20em-bash-4EAA25?logo=gnubash&logoColor=white">
  <img alt="licença MIT" src="https://img.shields.io/badge/licen%C3%A7a-MIT-f6b73c">
</p>

<p align="center">
  <b>Notebook em 100%, monitor 4K em 125%, e a troca acontece sozinha quando você pluga ou desconecta o cabo.</b><br>
  <sub>Para quem precisa continuar no Xorg e não pode usar a escala por monitor do Wayland.</sub>
</p>

---

## O problema

No **KDE Plasma em X11** existe **uma única escala global** para todas as telas, e mudar essa escala exige sair e entrar na sessão. Quem trabalha com um monitor 4K em 125% e depois desconecta o cabo fica com a tela 1080p do notebook gigante:

<p align="center">
  <img src="assets/before-after.svg" alt="Antes: tudo grande demais no notebook. Depois: tamanho confortável." width="100%">
</p>

O Wayland resolve isso com escala por monitor, mas nem sempre dá para usar Wayland (driver, captura de tela, apps legados, VPN corporativa, ferramentas de acesso remoto…). Este projeto entrega a mesma experiência **no Xorg**.

## Como funciona

<p align="center">
  <img src="assets/how-it-works.svg" alt="Diagrama: no login escolhe a escala nativa; no hotplug compensa com xrandr --scale" width="100%">
</p>

São duas camadas que trabalham juntas:

| Camada | Quando | O que faz | Resultado |
|---|---|---|---|
| **Hook de login** | antes do Plasma subir | detecta as telas conectadas e grava a escala nativa (`kdeglobals`, `forceFontDPI`, `Xft.dpi`, `QT_SCREEN_SCALE_FACTORS`) | 🔍 **nitidez total** |
| **Watcher** | ao plugar ou desconectar | ouve eventos `udev` do subsistema `drm`, espera o KScreen montar o layout e aplica `xrandr --scale` = escala do login ÷ escala desejada | ⚡ **tamanho certo na hora**, sem logout |

Exemplo: você fez login com o 4K (1.25) e desconectou o cabo. O notebook passa a ser renderizado em **2400×1350** e reduzido para 1080p, o que dá exatamente o tamanho de 100%. Uma notificação avisa que, no próximo login, a imagem volta a ficar 100% nítida.

> [!NOTE]
> Na compensação temporária o texto fica levemente mais suave, porque a imagem é redimensionada pela GPU. Basta sair e entrar na sessão quando quiser a nitidez máxima: o hook de login escolhe a escala nativa certa.

## Instalação

```bash
git clone https://github.com/jvwaldrich0/plasma-x11-autoscale.git
cd plasma-x11-autoscale
./install.sh
```

Não precisa de `sudo`. O instalador:

- copia `plasma-autoscale` para `~/.local/bin/`;
- instala o hook de login em `~/.config/plasma-workspace/env/`;
- coloca o watcher no autostart do Plasma (`~/.config/autostart/`);
- cria `~/.config/plasma-autoscale.conf` com os valores padrão;
- faz **backup** do `kdeglobals` e do `kcmfonts` em `~/.config/plasma-autoscale-backup/`;
- já inicia o watcher na sessão atual.

**Dependências** (quase sempre já instaladas num Plasma X11): `xrandr`, `xrdb`, `kwriteconfig6` (ou `kwriteconfig5`), `udevadm`, `flock` e, opcionalmente, `notify-send`.

<details>
<summary>Instalar as dependências manualmente</summary>

```bash
# Arch / Manjaro
sudo pacman -S --needed xorg-xrandr xorg-xrdb kconfig libnotify
# Debian / Ubuntu / KDE neon
sudo apt install x11-xserver-utils libkf6config-bin libnotify-bin
# Fedora
sudo dnf install xrandr xrdb kf6-kconfig libnotify
```
</details>

## Configuração

Edite `~/.config/plasma-autoscale.conf`:

```bash
SCALE_HIDPI=1.25      # escala desejada no monitor 4K
SCALE_DEFAULT=1.0     # escala desejada no notebook / 1080p
HIDPI_MIN_WIDTH=3840  # use 2560 para tratar monitores 1440p como HiDPI
SETTLE_SECONDS=4      # espera pelo KScreen após o hotplug
NOTIFY=1              # notificação quando a compensação estiver ativa
```

Achou o notebook pequeno demais em 1.0? Use `SCALE_DEFAULT=1.1`.

## Comandos

```text
plasma-autoscale status      escala do login, telas e compensação atual
plasma-autoscale doctor      verifica dependências, instalação e watcher
plasma-autoscale apply -n    mostra o comando xrandr que seria aplicado
plasma-autoscale apply       aplica a compensação agora
plasma-autoscale reset       remove a compensação (scale 1x1)
```

```console
$ plasma-autoscale status
plasma-autoscale 1.0.0
escala do login : 1.25
alvos           : HiDPI (>= 3840px) = 1.25 · padrão = 1.0

SAÍDA        ATIVA  MODO        ALVO   ATUAL   ESPERADO
eDP-1-1      sim    1920x1080   1.0    1.2500  1.2500
```

Logs: `~/.cache/plasma-autoscale/watch.log` e `login.log`.

## Desinstalar

```bash
./install.sh --uninstall
```

O desinstalador remove a compensação ativa, apaga os arquivos e mantém a sua configuração e o backup do KDE.

## Testes

Os testes simulam o `xrandr`, o `kwriteconfig6` e o `xrdb`, então rodam em qualquer máquina, até sem interface gráfica:

```bash
tests/run.sh
```

Cenários cobertos: só notebook, só 4K com a tampa fechada, telas lado a lado, telas empilhadas, compensação idempotente, configuração inválida e dry-run.

## Limitações

- Funciona só em **X11**. No Wayland o próprio Plasma já faz escala por monitor e você não precisa disto.
- Com **duas telas ligadas ao mesmo tempo** e escalas diferentes, uma delas fica no modo compensado até o próximo login.
- O reposicionamento automático mantém telas lado a lado e empilhadas encostadas. Layouts muito exóticos podem precisar de um ajuste manual nas Configurações do Sistema.

## Licença

[MIT](LICENSE)
