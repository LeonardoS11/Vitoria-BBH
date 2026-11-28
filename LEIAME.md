# Vitória (BBH)

Camada de compatibilidade que roda um título de Xbox Series nativamente no
Windows, a partir dos arquivos que o próprio usuário fornece. É um fork de
trabalho da linha [VIctory](https://github.com/Marvisak/VIctory), com foco em
placas NVIDIA: imagem correta primeiro, depois 30 fps no modo história.

**Este repositório não contém arquivos, código nem conteúdo do jogo.** É preciso
ter a sua própria cópia. O projeto não é afiliado nem endossado pela
desenvolvedora ou pela distribuidora do jogo.

## Ramos

| Ramo | O que é |
|---|---|
| `main` / `zig/base` | base de trabalho: correções de imagem e otimizações já medidas |
| `dlss/base` | base + DLSS, geração de quadros da NVIDIA e FSR 3 (tudo desligado por padrão) |
| `fix/base` | correções gráficas e de estabilidade em andamento |
| `pre/kbm` | mouse e teclado (opcional, por `VICTORY_MNK_BINDINGS`) |

Os ramos fora do `main` são trabalho em andamento e podem mudar sem aviso.

## DLLs de terceiros

As DLLs do DLSS/Streamline (NVIDIA) e do FidelityFX (AMD) **não** estão aqui e
não podem ser redistribuídas por nós. Quem quiser usar baixa os pacotes oficiais
de cada fabricante. Desbloqueadores de geração de quadros não são usados nem
suportados.

## Créditos e licença

GPL-3.0, como o projeto de origem (veja `LICENSE`). O histórico de commits
preserva a autoria original. Este trabalho se apoia em:

- [Marvisak/VIctory](https://github.com/Marvisak/VIctory), o projeto original;
- os forks de Zignixx, avatarmanz, fxceless, trustno1-coder, ExoCalibra e
  Steenax6, e nas contribuições de quem enviou PRs a eles.

O `README.md` em inglês é o do fork de origem e descreve a linha AMD; os números
de lá não são os desta base.

Parte deste código foi escrita com assistência de IA (Claude, no Claude Code).
