# Como usar o launcher do GTA VI (victory)

O launcher é uma janela só para jogar, ajudar nos testes do projeto, entrar no multiplayer e baixar os componentes opcionais das fabricantes de placa de vídeo. Ele vem dentro do kit de testes do projeto.

## Antes de começar

- **Windows 11 de 64 bits** (recomendado). O Windows 10 pode não funcionar.
- **Placa de vídeo com DirectX 12.** Para DLSS e geração de quadros, precisa de **placa NVIDIA RTX** (veja a aba Componentes opcionais).
- **O que já foi testado:** placa de vídeo com **8 GB** e **32 GB de RAM**. Abaixo disso o jogo pode ficar muito lento ou fechar sozinho. O launcher avisa antes de jogar ou de entrar na fila, mas deixa você tentar mesmo assim.
- **A sua própria cópia do jogo**, instalada no seu PC. O projeto não traz nenhum arquivo do jogo. Quando o launcher ou o kit pedir a **pasta do jogo**, escolha a pasta onde está o arquivo `game_scarlett_master.exe`.
- Espaço em disco para a pasta de trabalho do kit, onde ficam as versões baixadas, os registros e, se você quiser, os componentes opcionais. Um SSD é melhor.

## Primeira abertura

1. Extraia o kit numa pasta sua (por exemplo, na pasta Documentos).
2. Dê dois cliques em **`launcher.cmd`**. A janela do launcher abre sem deixar janela preta para trás.
3. No alto da janela aparecem a sua placa de vídeo e a versão do kit.
4. Na primeira vez que você jogar ou entrar na fila, o kit pede a pasta do jogo. Em alguns casos ele também pede a pasta de trabalho.

O launcher guarda as suas escolhas no arquivo `launcher.json`, na pasta do kit. Na próxima vez, ele abre com as últimas escolhas que você usou.

Cada aba tem um botão grande embaixo, que faz a ação principal dela. O botão **Só mostrar o comando** mostra o que seria feito, sem fazer nada.

## Aba Jogar

Abre o jogo **sem rede**. Neste modo o jogo não fala com nenhum servidor de jogo.

A **versão do jogo** é escolhida por quem organiza os testes. O kit baixa essa versão, confere se ela é a original (hash e assinatura) e abre o jogo. Ao fechar, ele manda o registro da sessão para o servidor de testes do projeto, sem nenhum arquivo seu. Se uma medição estiver rodando, o jogo abre quando ela terminar (até uns 6 minutos).

Na primeira vez, o launcher pergunta ao kit quais opções este PC e esta versão aceitam. Isso leva alguns segundos. As opções começam com as recomendadas para essa versão, e as que você escolher ficam guardadas para a próxima vez.

As opções da aba:

| Opção | O que faz | Para qual placa |
|---|---|---|
| Xbox Series S / Series X | Perfil de console que o jogo imita. O S é mais leve e o X é mais bonito e mais pesado. | Qualquer uma |
| Mouse e teclado | Joga com mouse e teclado em vez de controle. Com isso ligado, o cursor fica preso na janela do jogo; para soltar, use Alt-Tab. Só aparece ligável quando a versão do jogo tem esse recurso. | Qualquer uma |
| Escala própria 2/3 | O jogo desenha a 2/3 da resolução e depois amplia. É o padrão, com bom equilíbrio. | Qualquer uma |
| Resolução cheia | Desenha na resolução inteira: mais nítido, menos fps. | Placas fortes |
| DLSS Qualidade / Equilibrado / Desempenho | O DLSS da NVIDIA amplia a imagem. Quanto mais para "Desempenho", mais fps e imagem mais mole. | NVIDIA RTX, com o componente da NVIDIA instalado |
| Ray tracing | Reflexos e luz mais realistas, bem mais pesado. | Placas fortes |
| Gerar quadros 2x | Cria um quadro extra entre cada dois: a imagem fica mais fluida, mas o controle segue no fps real. Só funciona com DLSS ligado. | RTX 40/50 (o da NVIDIA) ou outras RTX (o FSR 3 da AMD, com o componente da AMD) |
| Mostrar fps real × gerado | Mostra no título da janela quanto do fps é real e quanto é gerado. | Junto com "Gerar quadros" |
| Som ligado | Desligado, o jogo abre mudo. | — |

Quando uma opção não serve para a sua placa ou para a versão do jogo, ela fica cinza com o motivo escrito embaixo. Quando falta só um componente, o motivo vira um link para a aba **Componentes opcionais**. Uma sugestão de perfil (Series S ou X) aparece conforme a memória de vídeo e a RAM do PC, mas o launcher nunca troca sozinho.

Se a pasta de trabalho do kit estiver num HD (disco mecânico), aparece um aviso: o jogo carrega bem mais devagar e trava mais. Se puder, use um SSD.

### Preparar o jogo

No alto da aba aparece se o jogo já está preparado para a versão atual. Preparar traduz os shaders do jogo antes de jogar, para a primeira partida travar menos. Se você já jogou neste PC, também aquece o que as suas partidas usaram.

- Leva alguns minutos e usa bastante o processador. Fica em segundo plano: você pode fechar a janela de preparo.
- **Pausar** e **Continuar** não perdem o que já foi feito.
- Quando a versão do jogo muda, aparece "a versão mudou: prepare de novo".
- O **Jogar** do kit também prepara sozinho antes de abrir o jogo, se faltar.

## Aba Entrar na fila de testes

Empresta o seu PC para o projeto medir o desempenho do jogo enquanto você não joga.

- **Entrar na fila:** na primeira vez aparece uma tela que diz o que é enviado. Nela você escolhe **Participar** (sem convite), **Tenho um convite** ou **Agora não**.
- **Enquanto está na fila:** de tempos em tempos o PC abre o jogo sozinho numa cena fixa, mede por uns 5 minutos e fecha, sem som. A janela mostra o que está acontecendo, por exemplo "Na fila, aguardando tarefa" ou "Rodando tarefa".
- **Se você quiser jogar:** pode abrir o jogo normalmente. A fila espera a medição em andamento acabar e fica em pausa enquanto você joga.
- **Sair da fila:** a medição em andamento termina, o resultado é enviado e o kit para. Nada se perde. Enquanto ele não sai, aparece **Continuar na fila**, para desistir da saída.
- **Parar agora:** fecha a medição na hora. Ela é descartada e volta para a fila. O launcher pede confirmação antes.

**O que é enviado:** modelo da placa de vídeo, do processador e quantidade de memória; versão do Windows e do driver de vídeo; os números de desempenho de cada medição; três imagens reduzidas, só da janela do jogo.

**O que não é enviado:** seu nome, seu nome de usuário do Windows, o nome do computador, seus arquivos e os caminhos das suas pastas. O seu PC é identificado só por um código aleatório.

Se houver muita gente participando, o seu PC pode ficar numa **lista de espera**. O kit tenta de novo sozinho a cada 30 minutos.

## Aba Multiplayer

Você escolhe o **nome** que os outros jogadores vão ver: até 24 letras sem acento, números, espaço, `_` ou `-`.

> **Atenção: este é o único modo que usa a rede de jogo.** Enquanto o jogo estiver aberto, o seu nome e a posição e a velocidade do seu personagem (10 vezes por segundo) vão para o servidor de multiplayer do projeto, que só repassa esses dados aos outros jogadores. Em Jogar e na fila de testes o jogo roda sem rede.

O launcher pede uma confirmação antes de entrar. O multiplayer é experimental: o outro jogador aparece para você como um personagem do jogo, que desliza até a posição recebida. Por enquanto ele está disponível só para quem entrou com convite.

## Aba Componentes opcionais

O DLSS e a geração de quadros usam peças (DLLs) das fabricantes das placas. Elas **não vêm com o projeto**: cada PC baixa a sua cópia direto da conta oficial da fabricante no GitHub.

| Componente | Serve para | Placa |
|---|---|---|
| NVIDIA Streamline SDK 2.14.16 (263 MB para baixar) | DLSS e a geração de quadros da NVIDIA | NVIDIA RTX |
| AMD FidelityFX SDK 2.4.0 (28 MB) | Geração de quadros FSR 3 | RTX 20/30, ou RTX 40/50 sem o "agendamento de GPU por hardware" ligado |

Cada componente aparece como **Instalado e conferido**, **Faltando** ou **Não se aplica a esta placa**.

Para baixar:

1. Clique em **Baixar...** no componente.
2. Leia a tela que abre. Ela diz a fabricante, o que vai ser baixado (nome, versão e tamanho), de onde vem, para onde vai e o link da licença da fabricante.
3. Para baixar, marque **Li e aceito** e clique em **Baixar**. Quem aceita a licença é você, para o seu PC. Sem o aceite, nada é baixado. O launcher nunca baixa nada sozinho.
4. A versão é fixa. O arquivo baixado e a assinatura digital da fabricante são conferidos. Se algo não bater, o que foi baixado é apagado e aparece o erro.

## Problemas comuns

- **A janela não abre, ou o Windows diz que o arquivo foi bloqueado.** Arquivos baixados da internet vêm marcados como bloqueados. Clique com o botão direito no zip do kit, depois em **Propriedades**, marque **Desbloquear** e extraia de novo. Outra forma é abrir o PowerShell na pasta do kit e rodar:

  ```powershell
  Get-ChildItem -Recurse | Unblock-File
  ```

- **"A execução de scripts foi desabilitada neste sistema".** O `launcher.cmd` já abre o launcher liberando os scripts só para ele. Abra sempre pelo `.cmd`, não pelo `launcher.ps1`. Se mesmo assim aparecer o erro, é possível que uma política do computador (de empresa ou escola) proíba scripts. Nesse caso, use outro PC.
- **"O jogo já está aberto".** Feche o jogo, ou espere a medição da fila de testes terminar. A aba da fila mostra o que está rodando.
- **DLSS ou Gerar quadros cinza.** Leia o motivo embaixo da opção. Pode ser que a placa não seja NVIDIA RTX, que falte um componente (baixe na aba Componentes opcionais) ou que o "agendamento de GPU por hardware" esteja desligado. Ele fica no Windows em **Configurações > Sistema > Tela > Gráficos**.
- **O download de um componente falhou.** Confira a internet e se algum firewall bloqueia o GitHub, e tente de novo. Nada pela metade fica instalado.
- **A fila diz "inscrições fechadas" ou "lista de espera".** É o limite de participantes do projeto. Tente mais tarde, ou entre com um convite.
