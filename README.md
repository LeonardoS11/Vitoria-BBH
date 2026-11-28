# Vitória (BBH)

Camada de compatibilidade que roda um título de Xbox Series nativamente no
Windows, a partir dos arquivos que o próprio usuário fornece. É um fork de
trabalho da linha [VIctory](https://github.com/Marvisak/VIctory), com foco em
placas **NVIDIA**.

**Este repositório não contém arquivos, código nem conteúdo do jogo.** É preciso
ter a sua própria cópia. O projeto não é afiliado nem endossado pela
desenvolvedora ou pela distribuidora do jogo.

## Objetivo

1. **Imagem correta** no modo história, em NVIDIA.
2. **30 fps reais** (33 ms por quadro) no perfil Series S, com escala de
   renderização 2/3, sem depender de geração de quadros.
3. Depois: perfil Series X, ray tracing, DLSS e geração de quadros como opções
   da mesma build.

## Onde estamos (28/11/2026)

A imagem está quase toda certa. O desempenho ainda não chegou à meta: o limite
hoje é o **processador**, não a placa de vídeo.

### Desempenho medido

Perfil Series S, escala 2/3, sem ray tracing, cache de shaders aquecido. Cada
valor é a mediana do tempo de quadro em rodadas de 4 a 7 minutos, quase sempre
**uma rodada por variante**, então diferenças de 1 a 2 ms são ruído.

| Máquina | Cena | ms por quadro | fps |
|---|---|---|---|
| RTX 5070 Ti + Ryzen 7 7700X | interior pequeno (cela) | 41–42 | ~24 |
| RTX 5070 Ti + Ryzen 7 7700X | casa | 43–46 | ~22 |
| RTX 5070 Ti + Ryzen 7 7700X | casa, com `VICTORY_GPU_RO_SKIP=1` | 40–42 | ~24 |
| RTX 3060 Ti + Ryzen 7 5700X3D | interior pequeno (cela) | 52–53 | ~19 |
| RTX 3060 Ti + Ryzen 7 5700X3D | casa | 60–64 | ~16 |
| RTX 3080 Ti | interior pequeno (cela) | ~51 | ~20 |

**Cidade, dirigindo:** ainda sem medição controlada. No olho, fica abaixo de
20 fps numa RTX 3080 Ti. É a cena que importa e é o foco atual.

Perfil Series X com ray tracing (RTX 5070 Ti, DLSS qualidade): 63–67 ms
(15–16 fps) no interior pequeno; 70–90 ms na casa, com travadas de 1 a 1,6 s.

### O que os números dizem

- **A placa sobra.** Na RTX 5070 Ti ela trabalha 8–10 ms por quadro; o resto é
  processador. Por isso o DLSS não muda o tempo real do quadro nessas cenas.
- **O custo está na memória compartilhada do console.** A camada precisa vigiar
  o que o jogo escreve: são cerca de 400–550 interrupções de proteção de página
  por quadro, e a trava global que as organiza custa de 5 a 18 ms por quadro,
  somando todas as threads. Ela é disputada poucas vezes, mas cada espera é
  longa.
- **Geração de quadros funciona, mas não resolve a base.** DLSS-G numa RTX 5070
  Ti: 27,3 fps reais viram 54,6 mostrados. FSR 3 numa RTX 3080 Ti: funciona no
  olho, com os rastros normais da técnica, e custa ~5 ms no quadro real
  (50,9 → 55,6 ms). O comando continua respondendo na taxa real.

### O que já foi corrigido (NVIDIA)

- Câmera submersa preta: um shader de volumetria era recusado na NVIDIA.
- Chão brilhando demais em interiores (`VICTORY_AMBIENT_SPECULAR`).
- Queda entre 70 e 90 s de jogo: era o próprio jogo se encerrando por esperar
  demais uma compilação de pipeline (`VICTORY_PIPELINE_STALL_MS`).
- Uma página de 64 KB que escapava do tratamento de memória "write-combined".
- Asfalto sem definição depois de dirigir um tempo: **causa isolada** (a espera
  pelo remapeamento de páginas). A correção com limite de tempo está no ramo
  `fix/base` (`VICTORY_REMAP_SYNC_MS`), ainda em teste.

### O que ainda falha

- Um aquário aparece rosa pontilhado quando visto de longe.
- Manchas azuladas leves em algumas superfícies.
- 7 shaders de partículas e decalques ainda são recusados na NVIDIA.
- Travadas longas com Series X + ray tracing.

### O que testamos e não ajudou

Para ninguém repetir o trabalho. Todos medidos por nós em NVIDIA:

| Ideia | Resultado |
|---|---|
| Mapa de páginas sujas para as escritas da placa | muito caro na placa: 431 ms contra 64 ms numa RTX 3060 Ti |
| Fila de gravação em várias threads | pior: 69 contra 59 ms |
| Pré-popular o cache de pipelines a partir de uma lista | pior no pior quadro: 8.034 ms contra 658 ms |
| Trava de proteção por lote, sozinha | neutra; só ajuda junto com `GPU_RO_SKIP` (40,2 ms, uma rodada) |
| Preencher direto no recurso posicionado | neutro em NVIDIA (o autor mediu ganho em Radeon) |
| Limite mínimo maior para buffers na placa (512 KB) | pior: 44 → 59 ms |
| Pular a barreira de UAV nas sincronizações | sem diferença (68 contra 69 ms) |
| Recriar as pipelines pré-compiladas do console | desnecessário: recusar é o correto, o jogo recria |

## Ramos

| Ramo | O que é |
|---|---|
| `main` | `zig/base` + este README |
| `zig/base` | base de trabalho: correções de imagem e otimizações já medidas |
| `dlss/base` | base + DLSS, geração de quadros da NVIDIA e FSR 3, tudo desligado por padrão |
| `fix/base` | correções gráficas e de estabilidade em andamento |
| `pre/kbm` | mouse e teclado, opcional (`VICTORY_MNK_BINDINGS`) |

Os ramos fora do `main` são trabalho em andamento e podem mudar sem aviso.

## Como compilar e rodar

Windows 10/11 x64, processador com AVX2, placa Direct3D 12 com shader model 6.6
e mesh shaders, Rust (a versão é fixada pelo repositório), as ferramentas de
compilação do MSVC e a sua própria cópia do jogo.

```powershell
git clone https://github.com/LeonardoS11/Vitoria-BBH
cd Vitoria-BBH
copy victory.example.toml victory.toml      # depois ajuste os caminhos, fora desta pasta
cargo build --locked --profile diag -p victory --features diagnostics
scripts\play-nvidia.ps1 -Exe <caminho do executável da sua cópia>
```

Deixe o jogo, o cache e os dados num SSD. Os comandos, as chaves de depuração e
a descrição do projeto de origem estão em
[docs/README-origem.md](docs/README-origem.md) e
[docs/README-fxceless.md](docs/README-fxceless.md). Cada chave `VICTORY_...` está
descrita num comentário no ponto do código em que é lida.

### Configuração que usamos para jogar

Perfil Series S. É a combinação com a imagem mais correta que temos em NVIDIA:

```
VICTORY_SUBMIT_FRAMES=2        VICTORY_PORT_DESCRIPTORS=1
VICTORY_PIPELINE_BOOK=1        VICTORY_PORT_GUARD=1
VICTORY_FILL_FORWARD=1         VICTORY_PORT_JOURNAL=1
VICTORY_CARD_STEPS_LEARN=0     VICTORY_BAKE_SOURCES=1
VICTORY_PLACED_ORDER=1         VICTORY_SKIP_WC_BACK=1
VICTORY_RENDER_SCALE=0.6667    VICTORY_EARLY_TABLES=16
VICTORY_AMBIENT=0.8            VICTORY_AMBIENT_SPECULAR=0.5
```

O jogo roda sem rede.

## DLLs de terceiros

As DLLs do DLSS/Streamline (NVIDIA) e do FidelityFX (AMD) **não** estão aqui e
não são redistribuídas por nós. Quem quiser usar baixa os pacotes oficiais de
cada fabricante; o código confere o hash e a assinatura antes de carregar. A
geração de quadros da NVIDIA exige RTX 40/50. Desbloqueadores de geração de
quadros não são usados nem suportados.

## Como medimos

- Builds sempre com `--features diagnostics`.
- Mesma cena, mesmo save de teste, cache aquecido, sem som, rede desligada.
- Uma rodada por variante; repetimos só quando o resultado decide algo e está
  na margem do ruído. Onde a tabela diz "uma rodada", leia como indício.
- Código de outros forks só entra depois de leitura de segurança, e só quando
  a origem tem licença compatível (GPL-3). De fontes sem licença aproveitamos
  apenas a ideia, reescrita aqui.

## Créditos e licença

GPL-3.0-or-later, como o projeto de origem (veja [LICENSE](LICENSE)). O
histórico de commits preserva a autoria original, e os commits trazidos de
outros lugares citam o commit e o autor.

- [Marvisak/VIctory](https://github.com/Marvisak/VIctory) e quem contribuiu com
  ele: o carregador, os serviços de execução, o back end Direct3D 12 e o
  recompilador de shaders.
- [fxceless/victory-fork](https://github.com/fxceless/victory-fork),
  [avatarmanz](https://github.com/avatarmanz) e
  [Zignixx/VIctory-7900XTX](https://github.com/Zignixx/VIctory-7900XTX): a linha
  de que este fork parte. A lista completa de créditos dessa linha está em
  [docs/README-origem.md](docs/README-origem.md).
- [trustno1-coder/VIctory-NVIDIA](https://github.com/trustno1-coder/VIctory-NVIDIA)
  e quem enviou PRs para lá: várias otimizações e correções para NVIDIA, e o
  mouse e teclado de ItsMK1.
- ExoCalibra, Steenax6, mgrein, Texbirds e os demais forks que lemos: ideias e
  medições, citadas nos commits correspondentes.

Parte deste código foi escrita com assistência de IA (Claude, no Claude Code).
