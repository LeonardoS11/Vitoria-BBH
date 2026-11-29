# Vitória (BBH)

Camada de compatibilidade que roda um título de Xbox Series nativamente no
Windows, a partir dos arquivos que o próprio usuário fornece. É um fork de
trabalho da linha [VIctory](https://github.com/Marvisak/VIctory), com foco em
placas **NVIDIA**.

**Este repositório não contém arquivos, código nem conteúdo do jogo.** É preciso
ter a sua própria cópia. O projeto não é afiliado nem endossado pela
desenvolvedora ou pela distribuidora do jogo.

## Jeito fácil: o kit com launcher

Para jogar ou ajudar nas medições sem compilar nada:

1. Baixe o `kit-victory-publico.zip` na página de
   [releases](https://github.com/LeonardoS11/Vitoria-BBH/releases) e confira o
   SHA-256 publicado ao lado.
2. Extraia numa pasta de um SSD e abra o `launcher.cmd`.
3. Na primeira vez o launcher pede a pasta da **sua** cópia do jogo.

**Antes de baixar, veja se o seu PC dá conta.** Tudo o que medimos foi em
placas NVIDIA RTX com **8 GB ou mais** e PCs com **32 GB de RAM**. Abaixo disso
ainda não funciona direito: o primeiro PC público que testou, uma RTX 2060 de
6 GB com 16 GB de RAM, ficou em 2 fps e o jogo fechou sozinho em pouco mais de
dois minutos. Estamos trabalhando num perfil de pouca memória; por enquanto,
nesses PCs o kit serve para nos mandar essa medição, não para jogar.

O launcher tem quatro abas:

| Aba | Para quê |
|---|---|
| **Jogar** | escolhe o perfil (Series S ou X), ray tracing, escala própria ou DLSS, geração de quadros e som, e abre o jogo. Roda sem rede. |
| **Entrar na fila de testes** | empresta o PC para rodar medições do projeto enquanto você não joga. Não precisa de convite. A tela de entrada diz o que é enviado: modelo da placa, do processador e da memória, versão do Windows e do driver, números de desempenho e prints da janela do jogo. Nada pessoal. Dá para sair a qualquer momento. |
| **Multiplayer** | experimental e, por enquanto, só para quem tem convite. É o único modo que usa a rede do jogo. |
| **Componentes opcionais** | baixa do site oficial do fabricante as DLLs do DLSS (NVIDIA) e do FidelityFX (AMD), depois de você aceitar a licença de cada um. O launcher confere o hash e a assinatura. |

O passo a passo completo, com os problemas comuns, está no
[COMO-USAR.md](https://github.com/LeonardoS11/Vitoria-BBH/blob/kit/COMO-USAR.md).
Os scripts do kit ficam no ramo
[`kit`](https://github.com/LeonardoS11/Vitoria-BBH/tree/kit), para quem quiser
ler antes de rodar; use sempre o zip do release, que é o pacote assinado.

As medições de quem entra sem convite são tratadas como não verificadas: viram
estatística por placa e processador, e não decidem sozinhas nenhuma comparação.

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

**Cidade, ao ar livre, andando** (RTX 3080 Ti, ~5.200 desenhos por quadro). É a
cena que importa e é o foco atual:

| Build, cache de shaders quente | Mediana | 5 % piores | Pior quadro | fps |
|---|---|---|---|---|
| base anterior (só as correções de imagem) | 60,7 ms | 70,7 ms | 74,7 ms | ~16,5 |
| base atual com a configuração de jogar abaixo | 59,7 ms | 72,5 ms | 78,3 ms | ~16,8 |

Uma rodada de cada, na mesma rota. Na cidade o ganho da base atual é pequeno; em
interiores é maior (62,9–64,5 contra 73,0–74,5 ms numa RTX 3080 Ti, e 44 contra
51–52 ms numa RTX 5070 Ti). Números de 70 ms ou mais que citamos antes para a
base anterior eram de cache frio e não valem como comparação.

Duas lições de medição que nos custaram um dia: a primeira abertura de cada
build compila shaders e não serve para comparar (aqueça e descarte), e rodadas
em que o dono do PC mexeu na máquina saem contaminadas mesmo quando alternadas.

Na cidade a placa fica parada cerca de um terço do quadro esperando o
processador. Uma única thread, a que prepara os envios para a placa, trabalha
~61 ms por quadro. Dentro dela, ~23 ms são conferências do que mudou na memória
(quase 10 mil por quadro, e mais de 8 mil não acham nada para copiar), e as
chamadas de remapeamento de páginas esperam 28–33 ms pelas filas, com picos de
100–150 ms.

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
| `zig/base` | a build única: correções de imagem, otimizações, DLSS e geração de quadros (NVIDIA e FSR 3) e mouse e teclado. Tudo que é opcional vem desligado por padrão |
| `kit` | scripts do kit de testes e do launcher |
| `dlss/base`, `fix/base`, `pre/kbm` | ramos de trabalho antigos, já incorporados à `zig/base` |

Mouse e teclado: `VICTORY_MNK_BINDINGS=<arquivo de teclas>`. O mouse gira a
câmera; `F` entra no carro e troca para as teclas de veículo (`W`/`S` aceleram e
freiam); as teclas e a velocidade da câmera ficam num arquivo `.ini` comentado.

## Multiplayer (experimental, desligado por padrão)

Compilado com `--features mp`, o victory pode mostrar outro jogador no seu jogo:
com `VICTORY_MP=<arquivo .cfg>` ele lê a posição do seu personagem, envia o seu
nome e essa posição a um servidor de retransmissão (relay) indicado no arquivo,
e mostra o outro jogador movendo um NPC perto de você. Sem a variável nada disso
roda e nenhuma conexão é aberta. O servidor é o `g6mp-relay`
(`crates/g6mp-relay`): um programa UDP pequeno, sem estado de jogo, que você
roda no seu próprio servidor com `G6MP_SECRET` definido.

Ainda é um protótipo: o outro jogador aparece como um NPC qualquer, sem
animação própria. Para mover esse NPC no momento certo do quadro, o cliente
troca 14 bytes do código do jogo em memória, só depois de conferir que os bytes
originais são os esperados, e desfaz a troca ao sair; o motivo está comentado
em `crates/g6mp-client/src/ghost.rs`.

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
VICTORY_GPU_RO_SKIP=1          VICTORY_REMAP_SYNC_MS=8
VICTORY_TEXTURE_STAGE_MB=64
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
