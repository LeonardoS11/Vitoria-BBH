# Kit de testes do victory: ajude a otimizar o GTA VI no PC

Este kit usa o seu PC, **só enquanto você deixar a fila de testes ligada**, para medir o desempenho do GTA VI
rodando pela camada de compatibilidade *victory*. Cada medição abre o jogo sozinha, vai até uma cena fixa do
prólogo, anota os números por 5 minutos e fecha. Quanto mais PCs diferentes medirem, melhor fica o código.

## O que você precisa

- Windows 10 ou 11.
- Os arquivos do jogo (a pasta com `game_scarlett_master.exe`). O kit **não** traz nenhum arquivo do jogo.
- Uns 20 GB livres num SSD/NVMe para o cache de shaders.
- Nada para instalar: é só PowerShell, que já vem no Windows.

## Como usar

1. Extraia a pasta `kit-victory` onde quiser.
2. Abra `launcher.cmd` e escolha **Entrar na fila de testes**. (Sem o launcher: `iniciar.cmd`, e aperte Enter
   quando ele pedir o convite.)
3. Na primeira vez, o kit mostra o que é enviado e pergunta se você quer participar.

O passo a passo do launcher, com as telas, está em `COMO-USAR.md`. No launcher dá também para baixar, por clique, os
componentes opcionais da NVIDIA (Streamline/DLSS) e da AMD (FidelityFX), direto do site oficial de cada fabricante,
depois de aceitar a licença deles.

Se houver muita gente participando, você entra numa fila de espera e o kit tenta de novo sozinho a cada 30 minutos.

`launcher.cmd` também tem **Jogar**: abre a versão de teste para você jogar, sem rede. O multiplayer é só para
quem tem convite, por enquanto.

## O que é enviado

- modelo da placa de vídeo, do processador e quantidade de memória;
- versão do Windows e do driver de vídeo;
- os números de desempenho de cada medição;
- três imagens **só da janela do jogo**, reduzidas.

O endereço do servidor de medições é fixo e público (está nos scripts do kit); ele só recebe os números, a ficha do
hardware e os prints da janela do jogo. O servidor **não registra o seu endereço IP**: guarda só um código
embaralhado, para limitar abuso.

**Não é enviado**: seu nome, nome de usuário do Windows, nome do computador, seus arquivos, caminhos de pastas.
O seu PC é identificado só por um código aleatório criado na primeira vez. Não sai nenhum log de sessão de jogo.

## O que entra no seu PC

Versões de teste do `victory.exe`. Cada uma só roda depois de conferidos o hash SHA-256 e uma assinatura
digital de quem organiza os testes; o kit não aceita nenhum outro tipo de comando do servidor. Os scripts do
kit se atualizam sozinhos pela mesma regra. Antivírus às vezes estranham executáveis novos.

## Como sair e desinstalar

- **Sair da fila**: botão **Sair da fila** no launcher (a medição em andamento termina e nada mais é enviado), ou
  feche a janela do kit, ou rode `parar.cmd`.
- **Desinstalar**: apague a pasta `kit-victory` e a pasta de trabalho que você escolheu (padrão `C:\victory-kit`).
  O kit não instala serviço, não inicia com o Windows e não mexe em mais nada.
