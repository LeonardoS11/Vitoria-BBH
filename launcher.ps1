# Launcher do GTA VI (victory): uma janela com três modos — Jogar, Entrar na fila de testes e Multiplayer.
# Funciona em dois lugares (o "layout" é descoberto na partida, em Get-Layout):
#   kit    launcher.ps1 na pasta do kit (ao lado de worker.ps1 e comum.ps1): só chama o worker.ps1 do kit
#          (-Jogar, -Agente, -Componentes/-Baixar) e o iniciar.cmd; nada de caminho, servidor ou segredo aqui.
#   local  PC de quem organiza: TODOS os caminhos vêm de launcher.local.json ao lado do launcher (não é publicado);
#          mesma chamada dos jogar-*.ps1 (receita da z32 + opções) e o mesmo trinco da placa.
#   nenhum fora do kit e sem launcher.local.json: só avisa para abrir o launcher de dentro da pasta do kit.
# Uso:
#   Jogar.cmd (duplo clique)                     abre a janela
#   powershell -File launcher.ps1 -Simular [-Modo jogar|ajudar|multiplayer] [opções]   só mostra o que faria
#   opções: -Console S|X -RT 0|1 -Upscaling propria|cheia|quality|balanced|performance -FG 0|1 -FGDebug 0|1
#           -Som 0|1 -Build jogavel|dlss -Chao 0|1 -Mnk 0|1 -Nome <nome no multiplayer>
#           -Ajuda entrar|sair|continuar|parar-agora|participar|convite [-Jogo <pasta do jogo>]
#           (participar = entrar sem convite, kit 18: worker -Agente abrir; convite = iniciar.cmd)
#   -Simular -Modo componentes [-Pacote streamline|fidelityfx]   estado das DLLs dos fabricantes e o que baixaria (sem rede)
#   -Simular -Modo preparar [opções]   o que "Preparar o jogo" faria para o exe dessas opções (sem rodar nada)
#   -Preparar [opções] [-LimiteWarm N]  prepara no console (traduz shaders; aquece pipelines se houver histórico); só PC local
#   -Simular -Modo atualizar   o que a verificação de atualização do kit faria ao abrir (kit 21: worker -Atualizar)
#           (-Modo ajudar = "Entrar na fila de testes", o mesmo do iniciar.cmd do kit)
#           (o que não for passado vem das preferências salvas; senão do padrão)
#           -PlacaFingida '<nome>' -HagsFingido 0|1|2 simulam outra placa (só com -Simular)
param(
    [switch]$Simular, [switch]$Executar, [switch]$InjetarMp, [string]$Token = '',
    [ValidateSet('jogar','ajudar','multiplayer','componentes','preparar','atualizar')][string]$Modo,
    [switch]$Preparar, [int]$LimiteWarm = 0,
    [ValidateSet('streamline','fidelityfx')][string]$Pacote,
    [ValidateSet('S','X')][string]$Console,
    [ValidateSet('0','1')][string]$RT,
    [ValidateSet('propria','cheia','quality','balanced','performance')][string]$Upscaling,
    [ValidateSet('0','1')][string]$FG,
    [ValidateSet('0','1')][string]$FGDebug,
    [ValidateSet('0','1')][string]$Som,
    [ValidateSet('jogavel','dlss')][string]$Build,
    [ValidateSet('0','1')][string]$Chao,
    [ValidateSet('0','1')][string]$Mnk,
    [ValidateSet('bot','online')][string]$MpModo,           # PC local: teste com bot (v2, 127.0.0.1) ou online
    [ValidateSet('pe','carro','entrasai')][string]$MpBot,   # o que o bot faz no teste com bot
    [string]$PararMp = '',                                  # interno: arquivo que encerra o teste com bot (o jogo fechou)
    [string]$Nome,
    [ValidateSet('entrar','sair','continuar','parar-agora','participar','convite')][string]$Ajuda,
    [string]$Jogo,
    [string]$PlacaFingida, [string]$HagsFingido
)

$Pasta = Split-Path -Parent $MyInvocation.MyCommand.Path
$Padrao = [ordered]@{ Modo='jogar'; Console='S'; RT='0'; Upscaling='propria'; FG='0'; FGDebug='1'; Som='1'; Build='jogavel'; Chao='0'; Mnk='0'; MpModo='bot'; MpBot='pe'; Nome='' }
$UrlComoUsar = 'https://github.com/LeonardoS11/Vitoria-BBH'   # repositório público do kit (COMO-USAR.md)
$RegexNome = '^[A-Za-z0-9 _-]{1,24}$'   # o mesmo que o kit aceita (Initialize-Multiplayer)

# Chamada direta ao worker (saída capturada): o worker escreve em UTF-8, e o PowerShell decodifica a saída de um filho
# pela página do console (OEM) — "não" virava "n├úo". Troca a página só durante a chamada.
function Invoke-WorkerUtf8([string[]]$a) {
    $ant = $null; try { $ant = [Console]::OutputEncoding; [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch {}
    try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $L.Worker @a 2>$null }
    finally { if ($ant) { try { [Console]::OutputEncoding = $ant } catch {} } }
}
# ================================================================ layout (o ÚNICO lugar com caminhos)
function Get-Layout {
    $worker = Join-Path $Pasta 'worker.ps1'; $comum = Join-Path $Pasta 'comum.ps1'
    if ((Test-Path -LiteralPath $worker) -and (Test-Path -LiteralPath $comum)) {
        # Contrato do kit 17 (nota kit-layout-para-launcher.md): o launcher só chama o worker.ps1; exe, variáveis e
        # perfil vêm assinados do servidor do kit. config.json desta pasta é do kit: as preferências vão em launcher.json.
        $L = [ordered]@{ Tipo = 'kit'; Raiz = $Pasta; Prefs = (Join-Path $Pasta 'launcher.json')
            Worker = $worker; CmdIniciar = (Join-Path $Pasta 'iniciar.cmd'); Versao = ''; TemAgente = $false; TemNomeOnline = $false; TemAbrir = $false; TemComponentes = $false; TemPreparar = $false; TemOpcoes = $false; TemAtualizar = $false; TemSens = $false }
        try { $m = [regex]::Match([IO.File]::ReadAllText($comum), '(?m)^\$script:KitVersao\s*=\s*(\d+)'); if ($m.Success) { $L.Versao = $m.Groups[1].Value } } catch {}
        try { $w = [IO.File]::ReadAllText($worker); $L.TemAgente = $w -match '\$Agente\b'; $L.TemNomeOnline = $w -match '\$NomeOnline\b'; $L.TemAbrir = $w -match "'abrir'"; $L.TemComponentes = $w -match '\$Componentes\b'; $L.TemPreparar = $w -match '\$PrepararJogo\b'; $L.TemOpcoes = $w -match '\$JogarOpcoes\b'; $L.TemAtualizar = $w -match '\$Atualizar\b'; $L.TemSens = $w -match '\$Sensibilidade\b' } catch {}
        return [pscustomobject]$L
    }
    # PC de quem organiza: o layout inteiro vem de launcher.local.json (não publicado). Campos:
    #   Testar ExeJogavel NomeJogavel | ExeDlss NomeDlss DlssFsr (versão com DLSS FIXA, sem escolher a mais nova)
    #   ExeUnico NomeUnico UnicoFsr UnicoVars{} (se ExeUnico vier preenchido, ele é o único exe: as opções viram só variáveis;
    #   UnicoVars são as VICTORY_* que a receita dele soma à da z32 — z40: GPU_RO_SKIP=1, REMAP_SYNC_MS=8 — e o "Chão" some)
    #   MnkIni Streamline FidelityFX BaixarStreamline BaixarFidelityFX CacheDir DataDir Trinco MpScript MpPreciso[]
    #   MpScriptBot MpPrecisoBot[] (teste do multiplayer v2 com bot neste PC) MpServidorV2 (se existir, o online é o v2)
    $arq = Join-Path $Pasta 'launcher.local.json'
    if (-not (Test-Path -LiteralPath $arq)) { return [pscustomobject]@{ Tipo = 'nenhum'; Erro = '' } }
    try { $j = Get-Content -LiteralPath $arq -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop }
    catch { return [pscustomobject]@{ Tipo = 'nenhum'; Erro = "launcher.local.json inválido: $($_.Exception.Message)" } }
    $L = [ordered]@{ Tipo = 'local'; Prefs = (Join-Path $Pasta 'config.json'); MpLog = (Join-Path $Pasta 'multiplayer.log') }
    foreach ($k in 'Testar', 'GameDir', 'ExeJogavel', 'NomeJogavel', 'ExeDlss', 'NomeDlss', 'ExeUnico', 'NomeUnico', 'MnkIni', 'MnkIniVeiculo', 'MnkIniAntigo', 'Streamline', 'FidelityFX',
                   'BaixarStreamline', 'BaixarFidelityFX', 'CacheDir', 'DataDir', 'Trinco', 'MpScript', 'MpScriptBot', 'MpServidorV2') { $L[$k] = [string]$j.$k }
    $L.MpPrecisoBot = @($j.MpPrecisoBot | Where-Object { $_ } | ForEach-Object { [string]$_ })
    $L.UnicoVars = [ordered]@{}; if ($j.UnicoVars) { foreach ($pr in $j.UnicoVars.PSObject.Properties) { if ($pr.Name -like 'VICTORY_*') { $L.UnicoVars[$pr.Name] = [string]$pr.Value } } }
    $L.DlssFsr = [bool]$j.DlssFsr; $L.UnicoFsr = [bool]$j.UnicoFsr; $L.MpPreciso = @($j.MpPreciso | Where-Object { $_ } | ForEach-Object { [string]$_ })
    if (-not $L.NomeJogavel) { $L.NomeJogavel = 'jogável' }; if (-not $L.NomeUnico) { $L.NomeUnico = 'única' }
    $falta = @('Testar', 'ExeJogavel', 'CacheDir', 'DataDir', 'Trinco', 'Streamline', 'FidelityFX' | Where-Object { -not $L[$_] })
    if ($falta) { return [pscustomobject]@{ Tipo = 'nenhum'; Erro = "launcher.local.json sem: $($falta -join ', ')" } }
    $L.Raiz = Split-Path $L.Testar -Parent
    [pscustomobject]$L
}
$L = Get-Layout
$Marca = 'usuario jogando (launcher)'
if ($L.Tipo -eq 'nenhum') {
    $comoUsar = Join-Path $Pasta 'COMO-USAR.md'
    $msg = "Abra o launcher de dentro da pasta do kit de testes: dê dois cliques em 'launcher.cmd' lá.`r`n`r`nComo usar: $(if (Test-Path -LiteralPath $comoUsar) {'COMO-USAR.md, nesta pasta, ou '})$UrlComoUsar"
    if ($L.Erro) { $msg = "$($L.Erro)`r`n`r`n$msg" }
    if ($Simular) { 'Layout:   nenhum'; $msg; return }
    if ($Executar -or $InjetarMp) { return }
    Add-Type -AssemblyName System.Windows.Forms
    if (Test-Path -LiteralPath $comoUsar) {
        if ([System.Windows.Forms.MessageBox]::Show("$msg`r`n`r`nAbrir o COMO-USAR agora?", 'GTA VI — victory', 'YesNo', 'Information') -eq 'Yes') { Start-Process $comoUsar }
    } else { [void][System.Windows.Forms.MessageBox]::Show($msg, 'GTA VI — victory', 'OK', 'Information') }
    return
}

# ================================================================ detecção (placa, builds, multiplayer, ajuda)
function Get-BuildDlss {
    # Versão com DLSS FIXA no launcher.local.json (hoje a d4, a testada no olho); nunca "a mais nova". Com exe único, não há troca.
    if ($L.Tipo -ne 'local' -or $L.ExeUnico -or -not $L.ExeDlss -or -not (Test-Path -LiteralPath $L.ExeDlss)) { return $null }
    [pscustomobject]@{ Nome = $(if ($L.NomeDlss) { $L.NomeDlss } else { 'com DLSS' }); Exe = $L.ExeDlss; Fsr = $L.DlssFsr }
}
# O exe que vai rodar tem a geração de quadros FSR 3 da AMD?
function Test-ExeFsr { if ($L.ExeUnico) { $L.UnicoFsr } else { [bool]($script:Dlss -and $script:Dlss.Fsr) } }
# Arquivo de teclas para um exe. Desde a troca da sessão do MnK (28/11 17:30) o MnkIni (bindings.ini) tem o conteúdo novo
# (modo veículo e menu): vale para os exes com o marcador "VehicleToggle" (z42+, k2/k3). Exes sem ele recusariam as linhas
# novas: usam o MnkIniAntigo (bindings-antigo.ini), como os jogar-z40/z41/mnk. MnkIniVeiculo (antes da troca) ainda é aceito.
function Get-MnkIniPara([string]$exe) {
    $veic = $exe -and (Test-ExeTexto $exe 'VehicleToggle')
    if ($veic -and $L.MnkIniVeiculo -and (Test-Path -LiteralPath $L.MnkIniVeiculo)) { return $L.MnkIniVeiculo }
    if (-not $veic -and $L.MnkIniAntigo -and (Test-Path -LiteralPath $L.MnkIniAntigo)) { return $L.MnkIniAntigo }
    $L.MnkIni
}
# Mouse e teclado: '' se dá para ligar, senão o motivo. Só no exe único (as builds z32/d4 não têm).
function Get-MnkFalta {
    if (Test-KitOpcoes) { $k = Get-OpcoesKit; if ($k.aceita.mnk) { return '' }; return $(if ($k.porque.mnk) { [string]$k.porque.mnk } else { 'esta versão do jogo não tem' }) }
    if ($L.Tipo -ne 'local') { return 'no kit, quem escolhe é quem organiza os testes' }
    if (-not $L.ExeUnico) { return 'só na versão única do jogo (ainda não há uma)' }
    $ini = Get-MnkIniPara $L.ExeUnico; if (-not $ini -or -not (Test-Path -LiteralPath $ini)) { return 'falta o arquivo de teclas (MnkIni)' }
    ''
}

function Get-Placa {
    if ($PlacaFingida) { $nomes = @($PlacaFingida) }
    else { $nomes = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) }
    $nv = $nomes | Where-Object { $_ -match 'NVIDIA' } | Select-Object -First 1
    if ($HagsFingido -ne '') { $hags = $HagsFingido }
    else { $hags = [string](Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name HwSchMode -ErrorAction SilentlyContinue).HwSchMode }
    [pscustomobject]@{
        Nome    = $(if ($nv) { $nv } elseif ($nomes) { $nomes[0] } else { '(não encontrada)' })
        Rtx     = [bool]($nv -and $nv -match 'RTX')
        Rtx4050 = [bool]($nv -and $nv -match 'RTX\s+[45]0[5-9]0')
        Hags    = $hags   # '2' ligado, '1' desligado, '' não informado
    }
}
$script:Placa = Get-Placa
$script:Dlss  = Get-BuildDlss

# Kit 20: "worker.ps1 -JogarOpcoes" (contrato da sessão do kit) diz o que ESTE PC + o exe do servidor aceitam:
#   {configurado, exe{nome,sha,origem,perfil}, opcoes{perfil{valores,ok}, rt{ok}, upscaling{valores,dlss_ok,porque},
#    fg{valores,nvidia_ok,fsr_ok,porque}, fgdebug{ok}, som{ok}, mnk{ok,porque}}, disco{tipo,hdd,aviso}}
# Aqui vira o formato interno (aceita/porque/fgmodo/disco). $env:LAUNCHER_OPCOES_FINGIDO (JSON do kit) só para testes.
function ConvertFrom-JogarOpcoes($j) {
    if (-not $j -or -not $j.configurado) { return $null }
    $op = $j.opcoes
    $up = @($op.upscaling.valores | Where-Object { $_ -notin 'quality', 'balanced', 'performance' -or $op.upscaling.dlss_ok })
    $fgModo = if ($op.fg.nvidia_ok) { 'nvidia' } elseif ($op.fg.fsr_ok) { 'fsr' } else { 'off' }
    [pscustomobject]@{
        exe = [string]$j.exe.nome; trabalho = ''
        aceita = [pscustomobject]@{ console = @($(if ($op.perfil.ok) { @($op.perfil.valores) } else { @('S') }) | ForEach-Object { ([string]$_).ToUpper() })
            rt = [bool]$op.rt.ok; upscaling = $up; fg = $fgModo -ne 'off'; fgdebug = [bool]$op.fgdebug.ok; som = [bool]$op.som.ok; mnk = [bool]$op.mnk.ok }
        porque = [pscustomobject]@{ dlss = [string]$op.upscaling.porque; fg = [string]$op.fg.porque; mnk = [string]$op.mnk.porque }
        # mnk.sens (kit com -Sensibilidade): velocidade da câmera atual no bindings.ini do kit; $null sem a linha
        sens = $(if ($null -ne $op.mnk.sens -and "$($op.mnk.sens)" -ne '') { [double]$op.mnk.sens } else { $null })
        senspadrao = $(if ($op.mnk.sens_padrao) { [double]$op.mnk.sens_padrao } else { $null })
        fgmodo = $fgModo; fgtipo = $(switch ($fgModo) { 'nvidia' { 'DLSS Frame Generation (NVIDIA)' } 'fsr' { 'FSR 3 da AMD' } default { '' } })
        disco = $j.disco; req = $j.req   # req{vram_mb, ram_gb, abaixo_min, aviso}: opcional (se o kit um dia mandar, vale o dele)
        # padrao do kit (nomes do -Jogar) no formato das opções do launcher; $null se o kit não mandou
        padrao = $(if ($j.padrao) { $p = $j.padrao; [ordered]@{ Console = ([string]$p.Perfil).ToUpper(); RT = [string]$p.RT; Upscaling = [string]$p.Upscaling
                    FG = $(if ($p.FG -and $p.FG -ne 'off') { '1' } else { '0' }); FGDebug = [string]$p.FGDebug; Som = [string]$p.Som; Mnk = [string]$p.Mnk } } else { $null })
    }
}
# O -JogarOpcoes usa rede (lê a jogável e a baixa se faltar): nunca em loop. Na janela roda em segundo plano — uma vez ao
# abrir, de novo ao voltar para a aba Jogar e depois de baixar um componente (Request-OpcoesKit); fora da janela, direto.
function Read-JogarOpcoes([string[]]$linhas) {
    $j = @($linhas) | Where-Object { "$_".TrimStart().StartsWith('{') } | Select-Object -Last 1
    if (-not $j) { $script:OpcErro = 'o kit não respondeu sobre as opções'; return $null }
    try { $o = $j | ConvertFrom-Json } catch { $script:OpcErro = 'resposta do kit ilegível'; return $null }
    $script:OpcErro = [string]$o.erro
    ConvertFrom-JogarOpcoes $o
}
function Request-OpcoesKit {
    if ($L.Tipo -ne 'kit' -or -not $L.TemOpcoes -or $env:LAUNCHER_OPCOES_FINGIDO) { return }
    if ($script:OpcJob -and -not $script:OpcJob.Proc.HasExited) { return }
    $f = Join-Path $env:TEMP "launcher-jogaropcoes-$PID.txt"; Remove-Item -LiteralPath $f -ErrorAction SilentlyContinue
    try { $p = Start-Process powershell.exe -WindowStyle Hidden -WorkingDirectory $L.Raiz -RedirectStandardOutput $f -PassThru -ErrorAction Stop -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($L.Worker)`"", '-JogarOpcoes')
          try { [void]$p.Handle } catch {}; $script:OpcJob = [pscustomobject]@{ Proc = $p; Arq = $f } } catch { $script:OpcErro = "não consegui perguntar ao kit: $($_.Exception.Message)" }
}
# Devolve $true quando uma consulta em segundo plano acabou de chegar (a janela então se redesenha).
function Receive-OpcoesKit {
    $jb = $script:OpcJob; if (-not $jb -or -not $jb.Proc.HasExited) { return $false }
    $script:OpcJob = $null
    # a saída redirecionada de um powershell filho vem na página de código do console (OEM), salvo se o worker usar UTF-8
    $txt = @()
    try { $b = [IO.File]::ReadAllBytes($jb.Arq)
          $s = try { (New-Object Text.UTF8Encoding($false, $true)).GetString($b) } catch { [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage).GetString($b) }
          $txt = $s -split "`r?`n" } catch {}
    Remove-Item -LiteralPath $jb.Arq -ErrorAction SilentlyContinue
    $script:OpcCache = Read-JogarOpcoes $txt; $script:OpcPronto = $true; $true
}
function Get-OpcoesKit {
    if ($L.Tipo -ne 'kit' -or -not $L.TemOpcoes) { return $null }
    if ($env:LAUNCHER_OPCOES_FINGIDO) { return (ConvertFrom-JogarOpcoes ($env:LAUNCHER_OPCOES_FINGIDO | ConvertFrom-Json)) }
    if ($script:OpcPronto) { return $script:OpcCache }
    if ($script:NaJanela) { [void](Receive-OpcoesKit); if ($script:OpcPronto) { return $script:OpcCache }; Request-OpcoesKit; return $null }
    # fora da janela (-Simular): pergunta direto, uma vez
    $s = @(); try { $s = Invoke-WorkerUtf8 @('-JogarOpcoes') } catch {}
    $script:OpcCache = Read-JogarOpcoes $s; $script:OpcPronto = $true; $script:OpcCache
}
# ---- atualização do kit ao abrir (kit 21; contrato da sessão do kit): "worker.ps1 -Atualizar verificar|aplicar".
# As duas imprimem 1 linha JSON {instalada, disponivel, ha_nova, medindo, agente, resultado, erro}.
#   verificar.resultado: atualizado | ha_nova | nao_verificado (sem rede/servidor; ~5 s de rede, ~7 s com o PowerShell).
#   aplicar.resultado:   aplicada (scripts novos e launcher.ps1/.cmd regravados: reabrir) | adiada (medição em curso) |
#                        pelo_agente (a fila está ligada e o agente aplica entre tarefas) | recusada (assinatura/hash) |
#                        atualizado | nao_verificado.
# Aqui tudo em segundo plano, com teto de $TetoVerificar s. Trocar o launcher.ps1 com ele aberto não estraga esta janela
# (o PowerShell já leu o script); depois reabre pelo launcher.cmd. $env:LAUNCHER_ATUALIZAR_FINGIDO (JSON) só para testes.
$TetoVerificar = 12
$ArqAtualizado = Join-Path $env:TEMP 'launcher-kit-atualizado.json'   # a janela reaberta mostra "atualizado agora de N para M"
function Read-LinhaJson([string[]]$linhas) {
    $j = @($linhas) | Where-Object { "$_".TrimStart().StartsWith('{') } | Select-Object -Last 1
    if ($j) { try { return ($j | ConvertFrom-Json) } catch {} }
    $null
}
function Read-SaidaProcesso([string]$arq) {   # stdout redirecionado de um powershell filho: UTF-8, senão OEM
    try { $b = [IO.File]::ReadAllBytes($arq)
          $s = try { (New-Object Text.UTF8Encoding($false, $true)).GetString($b) } catch { [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage).GetString($b) }
          return @($s -split "`r?`n") } catch { return @() }
}
function Start-ProcWorker([string[]]$argsW, [string]$nome) {
    $f = Join-Path $env:TEMP "launcher-$nome-$PID.txt"; Remove-Item -LiteralPath $f -ErrorAction SilentlyContinue
    $p = Start-Process powershell.exe -WindowStyle Hidden -WorkingDirectory $L.Raiz -RedirectStandardOutput $f -PassThru -ErrorAction Stop -ArgumentList (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($L.Worker)`"") + $argsW)
    try { [void]$p.Handle } catch {}
    [pscustomobject]@{ Proc = $p; Arq = $f; Inicio = Get-Date }
}
# Estado: '' (sem recurso) | verificando | atualizado | disponivel-ocupado | atualizando | reabrindo | falhou
function Request-Atualizacao {
    if ($L.Tipo -ne 'kit' -or -not $L.TemAtualizar) { return }
    if ($env:LAUNCHER_ATUALIZAR_FINGIDO) { $script:AtuInfo = $env:LAUNCHER_ATUALIZAR_FINGIDO | ConvertFrom-Json; Set-DecisaoAtualizacao; return }
    try { $script:AtuJob = Start-ProcWorker @('-Atualizar', 'verificar') 'atualizar'; $script:AtuEstado = 'verificando' }
    catch { $script:AtuEstado = 'falhou'; $script:AtuErro = "não consegui perguntar ao kit: $($_.Exception.Message)" }
}
function Set-DecisaoAtualizacao {
    $i = $script:AtuInfo
    if (-not $i) { $script:AtuEstado = 'falhou'; if (-not $script:AtuErro) { $script:AtuErro = 'o kit não respondeu' }; return }
    switch ([string]$i.resultado) {
        'atualizado' { $script:AtuEstado = 'atualizado' }
        'ha_nova'    { if ($i.medindo) { $script:AtuEstado = 'aviso'; $script:AtuErro = 'há medição em curso: o kit atualiza quando ela terminar' } else { $script:AtuEstado = 'atualizar' } }   # a janela começa o aplicar
        default      { $script:AtuEstado = 'falhou'; $script:AtuErro = $(if ($i.erro) { [string]$i.erro } else { "resposta inesperada do kit ($($i.resultado))" }) }
    }
}
# Resultado do aplicar (pelo JSON; o código de saída não importa).
function Set-ResultadoAplicar($i) {
    if ($i) { $script:AtuInfo = $i }
    switch ([string]$i.resultado) {
        'aplicada'    { $script:AtuEstado = 'reabrindo'
                        try { ([pscustomobject]@{ de = [string]$script:AtuDe; para = [string]$i.instalada; quando = (Get-Date -Format s) } | ConvertTo-Json -Compress) | Set-Content -LiteralPath $ArqAtualizado -Encoding UTF8 } catch {} }
        'adiada'      { $script:AtuEstado = 'aviso'; $script:AtuErro = $(if ($i.erro) { [string]$i.erro } else { 'há medição em curso: o kit atualiza quando ela terminar' }) }
        'pelo_agente' { $script:AtuEstado = 'aviso'; $script:AtuErro = $(if ($i.erro) { [string]$i.erro } else { 'a fila de testes está ligada: o agente atualiza o kit entre as tarefas' }) }
        'atualizado'  { $script:AtuEstado = 'atualizado' }
        'recusada'    { $script:AtuEstado = 'falhou'; $script:AtuErro = "atualização recusada: $([string]$i.erro)" }
        default       { $script:AtuEstado = 'falhou'; $script:AtuErro = $(if ($i -and $i.erro) { [string]$i.erro } elseif ($script:AtuErro) { $script:AtuErro } else { 'a atualização não respondeu' }) }
    }
}
function Start-AplicarAtualizacao {
    if ($script:AtuEstado -ne 'atualizar') { return }
    $script:AtuDe = if ($script:AtuInfo.instalada) { $script:AtuInfo.instalada } else { $L.Versao }
    if ($env:LAUNCHER_ATUALIZAR_FINGIDO -and -not $env:LAUNCHER_ATUALIZAR_APLICA) { $script:AtuEstado = 'atualizando'; return }   # teste: não aplica
    try { $script:AplJob = Start-ProcWorker @('-Atualizar', 'aplicar') 'aplicar'; $script:AtuEstado = 'atualizando' }
    catch { $script:AtuEstado = 'falhou'; $script:AtuErro = "não consegui atualizar: $($_.Exception.Message)" }
}
# Chamado pelo relógio. Devolve $true quando o estado mudou (a janela se redesenha).
function Receive-Atualizacao {
    $jb = $script:AtuJob
    if ($jb) {
        if (-not $jb.Proc.HasExited -and ((Get-Date) - $jb.Inicio).TotalSeconds -lt $TetoVerificar) { return $false }
        $script:AtuJob = $null
        if (-not $jb.Proc.HasExited) { & taskkill.exe /PID $jb.Proc.Id /T /F 2>&1 | Out-Null; $script:AtuInfo = $null; $script:AtuErro = "sem resposta em $TetoVerificar s" }
        else { $script:AtuInfo = Read-LinhaJson (Read-SaidaProcesso $jb.Arq) }
        Remove-Item -LiteralPath $jb.Arq -ErrorAction SilentlyContinue
        Set-DecisaoAtualizacao; Start-AplicarAtualizacao; return $true
    }
    $ap = $script:AplJob
    if ($ap -and $ap.Proc.HasExited) {
        $script:AplJob = $null; $sai = Read-SaidaProcesso $ap.Arq; Remove-Item -LiteralPath $ap.Arq -ErrorAction SilentlyContinue
        $ji = Read-LinhaJson $sai
        if (-not $ji) { $script:AtuErro = "a atualização não respondeu: $(@($sai | Where-Object { $_.Trim() }) | Select-Object -Last 1)" }
        Set-ResultadoAplicar $ji
        return $true
    }
    $false
}
function Get-TextoAtualizacao {
    $i = $script:AtuInfo; $v = if ($i -and $i.instalada) { $i.instalada } else { $L.Versao }; $n = if ($i) { $i.disponivel } else { '' }
    if ($script:AtuAgora -and $script:AtuEstado -in '', 'verificando', 'atualizado') { return "Kit versão $v — atualizado agora de $($script:AtuAgora.de) para $($script:AtuAgora.para)" }
    switch ($script:AtuEstado) {
        'verificando' { "Kit versão $v — procurando atualização..." }
        'atualizado'  { "Kit versão $v — atualizado" }
        'atualizar'   { "Kit versão $v — atualizando para $n..." }
        'atualizando' { "Atualizando o kit de $v para $n... (a janela reabre sozinha)" }
        'reabrindo'   { "Kit atualizado para $(if ($i.instalada) {$i.instalada} else {$n}): reabrindo..." }
        'aviso'       { "Kit versão $v$(if ($n -and "$n" -ne "$v") {" (versão $n disponível)"}) — $($script:AtuErro)" }
        'falhou'      { "Kit versão $v — $(if ($script:AtuErro -like 'não deu*' -or $script:AtuErro -like 'atualização recusada*') {$script:AtuErro} else {"não verificado ($($script:AtuErro))"})" }
        default       { "Kit de testes do projeto$(if ($L.Versao) {", versão $($L.Versao)"})" }
    }
}
# Janela reaberta logo depois de um "aplicada": mostra "atualizado agora de N para M" (marcador de até 5 min).
function Read-AtualizadoAgora {
    try { if (Test-Path -LiteralPath $ArqAtualizado) {
        $m = Get-Content -LiteralPath $ArqAtualizado -Raw -Encoding UTF8 | ConvertFrom-Json; Remove-Item -LiteralPath $ArqAtualizado -ErrorAction SilentlyContinue
        if (((Get-Date) - [datetime]$m.quando).TotalMinutes -lt 5) { return $m } } } catch {}
    $null
}
# Reabre pelo .cmd do kit (que o aplicar também regravou) e fecha esta janela.
function Restart-Launcher {
    $cmd = Join-Path $Pasta 'launcher.cmd'
    if (Test-Path -LiteralPath $cmd) { Start-Process -FilePath $cmd -WorkingDirectory $Pasta | Out-Null }
    else { Start-Process powershell.exe -WindowStyle Hidden -WorkingDirectory $Pasta -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $Pasta 'launcher.ps1')`"") | Out-Null }
}

# As opções que vão ao "worker.ps1 -Jogar" (lista fechada; o kit valida de novo).
function Get-ArgsOpcoesKit($o) {
    $k = Get-OpcoesKit; $fg = if ($o.FG -eq '1' -and $k -and $k.fgmodo -ne 'off') { $k.fgmodo } else { 'off' }
    @('-Perfil', $o.Console, '-RT', $o.RT, '-Upscaling', $o.Upscaling, '-FG', $fg, '-FGDebug', $o.FGDebug, '-Som', $o.Som, '-Mnk', $o.Mnk)
}
# Tipo de mídia do disco de uma pasta: 'HDD' | 'SSD' | '' (na dúvida, '' — e aí não se avisa nada).
function Get-TipoDisco([string]$pasta) {
    if (-not $pasta) { return '' }
    try { $letra = ([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($pasta))).Substring(0, 1) } catch { return '' }
    if (-not $script:DiscoCache) { $script:DiscoCache = @{} }
    if ($script:DiscoCache.ContainsKey($letra)) { return $script:DiscoCache[$letra] }
    $t = ''
    try {
        $n = (Get-Partition -DriveLetter $letra -ErrorAction Stop).DiskNumber
        $m = [string](Get-PhysicalDisk -ErrorAction Stop | Where-Object { [string]$_.DeviceId -eq [string]$n } | Select-Object -First 1).MediaType
        if ($m -eq 'HDD') { $t = 'HDD' } elseif ($m -eq 'SSD') { $t = 'SSD' }
    } catch {}
    $script:DiscoCache[$letra] = $t; $t
}
# Aviso (não bloqueia) quando o cache do jogo / a pasta de trabalho do kit está num disco mecânico.
function Get-AvisoHdd {
    if ($L.Tipo -eq 'kit') {   # no kit, quem detecta o disco da pasta de trabalho é o worker (campo disco do -JogarOpcoes)
        $k = Get-OpcoesKit; if ($k -and $k.disco -and $k.disco.hdd) { return "Atenção: $(if ($k.disco.aviso) {$k.disco.aviso} else {'a pasta de trabalho do kit está num HD: o jogo carrega mais devagar; prefira um SSD'})." -replace '\.\.$', '.' }
        return ''
    }
    $p = $L.CacheDir
    if ((Get-TipoDisco $p) -ne 'HDD') { return '' }
    "Atenção: $(if ($L.Tipo -eq 'kit') {'a pasta de trabalho do kit'} else {'o cache do jogo'}) ($p) está num HD (disco mecânico): o jogo carrega bem mais devagar e trava mais. Se puder, use um SSD."
}
# Kit com opções: a aba Jogar é a mesma do PC local, habilitada pelo que o worker aceita.
function Test-KitOpcoes { [bool]($L.Tipo -eq 'kit' -and $L.TemOpcoes -and (Get-OpcoesKit)) }
function Get-Suporte {
    $p = $script:Placa; $d = $script:Dlss
    $s = [ordered]@{ Dlss = $true; DlssPorque = ''; Fg = $true; FgPorque = ''; FgTipo = '' }
    if (Test-KitOpcoes) {
        $k = Get-OpcoesKit; $up = @($k.aceita.upscaling)
        $s.Dlss = [bool]($up | Where-Object { $_ -in 'quality', 'balanced', 'performance' }); if (-not $s.Dlss) { $s.DlssPorque = $(if ($k.porque.dlss) { [string]$k.porque.dlss } else { 'esta versão ou esta placa não tem DLSS' }) }
        $s.Fg = [bool]$k.aceita.fg; if (-not $s.Fg) { $s.FgPorque = $(if ($k.porque.fg) { [string]$k.porque.fg } else { 'não disponível neste PC' }) } else { $s.FgTipo = [string]$k.fgtipo }
        return [pscustomobject]$s
    }
    if ($L.Tipo -eq 'kit')           { $s.Dlss = $false; $s.DlssPorque = 'no kit, quem escolhe é quem organiza os testes' }
    elseif (-not $p.Rtx)             { $s.Dlss = $false; $s.DlssPorque = 'precisa de placa NVIDIA RTX' }
    elseif (-not $d -and -not $L.ExeUnico) { $s.Dlss = $false; $s.DlssPorque = 'a versão com DLSS deste PC não foi encontrada' }
    elseif (-not (Test-Path (Join-Path $L.Streamline 'sl.interposer.dll'))) { $s.Dlss = $false; $s.DlssPorque = 'faltam as DLLs da NVIDIA: baixe na aba Componentes opcionais' }
    $fsrExe = Test-ExeFsr
    $temFsr = $fsrExe -and (Test-Path -LiteralPath $L.FidelityFX)
    if (-not $s.Dlss) { $s.Fg = $false; $s.FgPorque = $(if ($L.Tipo -eq 'kit') { $s.DlssPorque } else { 'precisa do DLSS' }) }
    elseif ($p.Rtx4050 -and $p.Hags -eq '2') { $s.FgTipo = 'DLSS Frame Generation (NVIDIA)' }
    elseif ($temFsr) {
        $s.FgTipo = if ($p.Rtx4050 -and $p.Hags -eq '') { 'DLSS Frame Generation se o Windows deixar (agendamento de GPU por hardware); senão FSR 3 da AMD' }
                    elseif ($p.Rtx4050) { 'FSR 3 da AMD (o da NVIDIA pede o agendamento de GPU por hardware ligado no Windows)' }
                    else { 'FSR 3 da AMD (o da NVIDIA só existe nas RTX 40/50)' }
    }
    elseif (-not $fsrExe) { $s.Fg = $false; $s.FgPorque = $(if ($p.Rtx4050) { 'ligue o agendamento de GPU por hardware no Windows (Configurações > Tela > Gráficos)' } else { 'a da NVIDIA só existe nas RTX 40/50 e esta versão do jogo não tem a da AMD' }) }
    elseif ($p.Rtx4050) { $s.Fg = $false; $s.FgPorque = 'ligue o agendamento de GPU por hardware no Windows (Configurações > Tela > Gráficos), ou baixe o FidelityFX da AMD na aba Componentes opcionais' }
    else { $s.Fg = $false; $s.FgPorque = 'a da NVIDIA só existe nas RTX 40/50; para a da AMD, baixe o FidelityFX na aba Componentes opcionais' }
    [pscustomobject]$s
}

# ================================================================ componentes opcionais (DLLs dos fabricantes)
# Não vêm no kit nem no repositório (licença dos fabricantes): cada PC baixa a sua cópia, só por clique da pessoa e depois
# do aceite da licença. O download é SEMPRE o caminho fixado (origem oficial, versão fixa, SHA-256 do zip e das DLLs,
# Authenticode do fabricante; se algo falhar, apaga): baixar-streamline/fidelityfx.ps1 no PC local, "worker.ps1 -Baixar" no kit.
$Pacotes = [ordered]@{
    streamline = [pscustomobject]@{ Id = 'streamline'; Curto = 'DLSS (NVIDIA Streamline)'; Fabricante = 'NVIDIA'
        Nome = 'NVIDIA Streamline SDK'; Versao = '2.14.16 (DLSS 310.9.16)'; Tamanho = '263 MB para baixar; ficam 8 DLLs (67 MB)'
        Origem = 'github.com/NVIDIA-RTX/Streamline, release v2.14.16 (conta oficial da NVIDIA no GitHub)'
        Licenca = 'NVIDIA RTX SDKs License'; LicencaUrl = 'https://github.com/NVIDIA-RTX/Streamline/blob/v2.14.16/license.txt'
        Assinante = 'NVIDIA Corporation'; Serve = 'Libera o DLSS (Qualidade, Equilibrado, Desempenho) e a geração de quadros da NVIDIA (RTX 40/50).' }
    fidelityfx = [pscustomobject]@{ Id = 'fidelityfx'; Curto = 'FSR 3 (AMD FidelityFX)'; Fabricante = 'AMD'
        Nome = 'AMD FidelityFX SDK'; Versao = '2.4.0'; Tamanho = '28 MB (2 DLLs)'
        Origem = 'github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK, versão v2.4.0 (conta oficial da AMD no GitHub)'
        Licenca = 'licença do AMD FidelityFX SDK'; LicencaUrl = 'https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/blob/v2.4.0/Kits/FidelityFX/docs/license.md'
        Assinante = 'Advanced Micro Devices'; Serve = 'Geração de quadros FSR 3 nas placas RTX sem a da NVIDIA (RTX 20/30, ou 40/50 sem o agendamento de GPU por hardware). Funciona junto com o DLSS.' }
}
# '' se o pacote serve para esta placa, senão o motivo.
function Get-AplicaPacote([string]$id) {
    if (-not $script:Placa.Rtx) { return $(if ($id -eq 'streamline') { 'o DLSS precisa de placa NVIDIA RTX' } else { 'a geração de quadros funciona junto com o DLSS, que precisa de placa NVIDIA RTX' }) }
    ''
}
# Conferência sem rede, no PC local: os mesmos SHA-256 fixados no script de download (lidos de lá: uma fonte só) e a assinatura.
function Test-PacoteLocal($pac, [string]$bin, [string]$script) {
    $esp = @{}
    foreach ($m in [regex]::Matches([IO.File]::ReadAllText($script), "'([\w.]+\.dll)'\s*=\s*'([0-9a-f]{64})'")) { $esp[$m.Groups[1].Value] = $m.Groups[2].Value }
    $tem = @(Get-ChildItem -LiteralPath $bin -File -Force -ErrorAction SilentlyContinue)
    if (-not $tem.Count) { return 'falta' }
    if (-not $esp.Count -or $tem.Count -ne $esp.Count) { return 'invalido' }
    foreach ($f in $tem) {
        if (-not $esp.ContainsKey($f.Name)) { return 'invalido' }
        if ((Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLower() -ne $esp[$f.Name]) { return 'invalido' }
        $a = Get-AuthenticodeSignature -LiteralPath $f.FullName
        if ($a.Status -ne 'Valid' -or $a.SignerCertificate.Subject -notmatch "CN=$([regex]::Escape($pac.Assinante))") { return 'invalido' }
    }
    'ok'
}
# Estado de cada pacote (guardado até a próxima invalidação: conferir assinaturas custa ~1 s).
# Estado: ok | falta | invalido | '' (não deu para saber). Pode = dá para baixar por aqui.
function Get-EstadoPacotes {
    if ($script:PacCache) { return $script:PacCache }
    $r = [ordered]@{}
    $kitJ = $null; $kitPorque = ''
    if ($L.Tipo -eq 'kit') {
        if ($env:LAUNCHER_COMPONENTES_FINGIDO) { $kitJ = $env:LAUNCHER_COMPONENTES_FINGIDO | ConvertFrom-Json }
        elseif (-not $L.TemComponentes) { $kitPorque = 'este kit ainda não baixa componentes pelo launcher (chega numa atualização do kit)' }
        else {
            try {
                $saida = Invoke-WorkerUtf8 @('-Componentes')
                $j = @($saida) | Where-Object { "$_".TrimStart().StartsWith('{') } | Select-Object -Last 1
                if ($j) { $kitJ = $j | ConvertFrom-Json }
            } catch {}
            if (-not $kitJ) { $kitPorque = 'não consegui ler o estado dos componentes no kit' }
        }
        if ($kitJ -and -not $kitJ.configurado) { $kitPorque = 'o kit ainda não tem pasta de trabalho: entre na fila de testes uma vez (ou abra o iniciar.cmd)' }
    }
    foreach ($pac in $Pacotes.Values) {
        $e = [ordered]@{ Estado = ''; Bin = ''; Destino = ''; Aplica = (Get-AplicaPacote $pac.Id); Pode = $false; Porque = ''; Comando = '' }
        if ($L.Tipo -eq 'kit') {
            if ($kitJ) { $k = $kitJ.($pac.Id); if ($k) { $e.Estado = [string]$k.estado; $e.Bin = [string]$k.pasta; if ($e.Bin) { $e.Destino = Split-Path $e.Bin -Parent } } }
            $e.Pode = -not $kitPorque; $e.Porque = $kitPorque
            if (-not $e.Destino) { $e.Destino = 'pasta de trabalho do kit' }
            $e.Comando = "powershell -NoProfile -ExecutionPolicy Bypass -File '$($L.Worker)' -Baixar $($pac.Id) -AceitoLicenca"
        } else {
            $e.Bin = if ($pac.Id -eq 'streamline') { $L.Streamline } else { $L.FidelityFX }
            $e.Destino = Split-Path $e.Bin -Parent
            $scr = if ($pac.Id -eq 'streamline') { $L.BaixarStreamline } else { $L.BaixarFidelityFX }
            if (Test-Path -LiteralPath $scr) { $e.Estado = Test-PacoteLocal $pac $e.Bin $scr; $e.Pode = $true; $e.Comando = "powershell -NoProfile -ExecutionPolicy Bypass -File '$scr' -Destino '$($e.Destino)'" }
            else { $e.Porque = "não achei o script de download ($scr)" }
        }
        $r[$pac.Id] = [pscustomobject]$e
    }
    $script:PacCache = $r; $r
}
function Get-TextoPacote($pac, $e) {
    if ($script:Baixando -and $script:Baixando.Id -eq $pac.Id) { return 'Baixando e conferindo... (pode levar alguns minutos)' }
    $t = switch ($e.Estado) { 'ok' { 'Instalado e conferido' } 'falta' { 'Faltando' } 'invalido' { 'Instalado, mas não passou na conferência: baixe de novo' } default { 'Estado desconhecido' } }
    if ($e.Aplica) { $t = "Não se aplica a esta placa: $($e.Aplica)$(if ($e.Estado -eq 'ok') {' (está instalado)'})" }
    elseif (-not $e.Pode -and $e.Estado -ne 'ok') { $t += " · $($e.Porque)" }
    $t
}

# Multiplayer disponível aqui? Devolve '' se sim, senão o motivo. PC local: $modo 'bot' (teste v2 neste PC) ou 'online'.
function Get-MpFalta([string]$modo = 'online') {
    if ($L.Tipo -eq 'kit') {
        if (-not $L.TemNomeOnline) { return 'este kit é antigo para o launcher (entre na fila de testes uma vez para ele se atualizar)' }
        if ($L.TemAbrir) { $a = Get-EstadoAgente; if ($a -and $a.classe -eq 'aberta') { return 'multiplayer só para convidados por enquanto' } }
        return ''
    }
    if ($modo -eq 'bot') {
        if (-not $L.MpScriptBot) { return 'o teste com bot não está configurado neste PC (MpScriptBot)' }
        $f = @(@($L.MpScriptBot) + $L.MpPrecisoBot | Where-Object { -not (Test-Path -LiteralPath $_) } | Select-Object -Unique)
    } else {
        if (-not $L.MpScript) { return 'o multiplayer não está configurado neste PC' }
        $f = @(@($L.MpScript) + $L.MpPreciso | Where-Object { -not (Test-Path -LiteralPath $_) } | Select-Object -Unique)
    }
    if ($f) { return "faltam arquivos do multiplayer: $($f -join ', ')" }
    ''
}
# Online no PC local: v2 quando existir o arquivo do servidor v2 (o jogar-online.ps1 lê o endereço dele), senão v1 (relay).
function Test-OnlineV2 { [bool]($L.MpServidorV2 -and (Test-Path -LiteralPath $L.MpServidorV2)) }
# Argumentos do bot no teste com bot (só os seguros: a pé, -Carro, -EntraSai; nada de -CarroNovo/-Novo/-Roupa/-Porta/-Natives).
function Get-ArgsBot([string]$mpBot) { switch ($mpBot) { 'carro' { @('-Carro') } 'entrasai' { @('-EntraSai') } default { @() } } }
function Get-TextoBot([string]$mpBot) { switch ($mpBot) { 'carro' { 'de carro' } 'entrasai' { 'entrando e saindo do carro' } default { 'a pé' } } }

# Fila de testes = o agente do kit (o mesmo do iniciar.cmd). Só existe no layout kit; o estado vem de
# "worker.ps1 -Agente estado" (uma linha JSON, sem rede). $env:LAUNCHER_ESTADO_FINGIDO (JSON) só para -Simular/testes.
function Get-EstadoAgente {
    if ($env:LAUNCHER_ESTADO_FINGIDO) { return ($env:LAUNCHER_ESTADO_FINGIDO | ConvertFrom-Json) }
    # Cada consulta abre um powershell (~0,5–1 s): guarda o resultado por 3 s para a janela não travar.
    if ($script:EstadoCache -and ((Get-Date) - $script:EstadoCacheEm).TotalSeconds -lt 3) { return $script:EstadoCache }
    $r = $null
    try {
        $saida = Invoke-WorkerUtf8 @('-Agente', 'estado')
        $j = @($saida) | Where-Object { "$_".TrimStart().StartsWith('{') } | Select-Object -Last 1
        if ($j) { $r = $j | ConvertFrom-Json }
    } catch {}
    $script:EstadoCache = $r; $script:EstadoCacheEm = Get-Date
    $r
}

function Get-EstadoAjuda {
    # Agente: desligado | ligado | saindo (termina a medição e sai) | parando (parar-agora / parar.cmd).
    # Acao = o que o botão principal faz: entrar (-Agente ligar), sair (-Agente desligar), continuar (-Agente ligar, cancela a saída), '' (esperar).
    $e = [ordered]@{ Disponivel = $false; Porque = ''; Agente = ''; Acao = ''; PodePararAgora = $false; Medindo = $false; Jogando = $false; Configurado = $true; Texto = ''; Erro = ''
                     Classe = ''; Novo = $false; Espera = 0; Pastas = $true }
    if ($L.Tipo -ne 'kit') { $e.Porque = 'neste PC não há o kit de testes instalado (aqui é onde as medições são organizadas)'; return [pscustomobject]$e }
    if (-not $L.TemAgente) { $e.Porque = 'este kit é antigo para o launcher; abra o iniciar.cmd uma vez para ele se atualizar'; return [pscustomobject]$e }
    $a = Get-EstadoAgente
    if (-not $a) { $e.Porque = 'não consegui ler o estado do kit'; return [pscustomobject]$e }
    $e.Disponivel = $true; $e.Configurado = [bool]$a.configurado; $e.Jogando = [bool]$a.jogando
    $e.Agente = [string]$a.agente; $e.Medindo = $a.situacao -eq 'medindo'
    # Kit 18 (modo aberto): classe '' = este PC ainda não participa (sem token) -> oferecer "Participar sem convite".
    $e.Classe = [string]$a.classe; $e.Novo = $L.TemAbrir -and $e.Classe -eq ''
    try { $e.Espera = [int]$a.espera } catch {}
    # Kit 18: pastas = jogo (com o exe) e trabalho ok. Sem elas, "Participar" pede a pasta do jogo antes do abrir.
    $e.Pastas = if ($null -ne $a.pastas) { [bool]$a.pastas } else { $e.Configurado }
    $e.Acao = switch ($e.Agente) { 'desligado' { 'entrar' } 'ligado' { 'sair' } 'saindo' { 'continuar' } default { '' } }
    $e.PodePararAgora = $e.Agente -eq 'saindo' -or ($e.Agente -eq 'ligado' -and $e.Medindo)
    $det = [string]$a.detalhe
    $desde = ''; try { if ($a.desde) { $desde = ([datetime]$a.desde).ToString('HH:mm') } } catch {}
    $e.Texto = switch ($e.Agente) {
        'parando' { 'Parando: fechando o jogo e saindo da fila...' }
        'saindo'  { "Saindo da fila ao fim da tarefa atual$(if ($det) {": $det"})" }
        'ligado'  {
            switch ($a.situacao) {
                'medindo'    { "Rodando tarefa: $det$(if ($desde) {" (desde $desde)"})" }
                'esperando'  { 'Na fila, aguardando tarefa' }
                'pausado'    { if ($e.Jogando) { 'Na fila, em pausa enquanto você joga' } else { "Na fila, em pausa$(if ($det) {": $det"})" } }
                'preparando' { "Na fila, preparando$(if ($det) {": $det"})" }
                'enviando'   { 'Na fila, enviando resultados' }
                'iniciando'  { "Entrando na fila$(if ($det) {": $det"} else {'...'})" }
                'lote'       { 'Rodando um lote de testes' }
                'fila de espera' { "Na lista de espera para participar$(if ($e.Espera -gt 0) {": posição $($e.Espera)"} elseif ($det) {": $det"}). O kit tenta de novo sozinho a cada 30 minutos." }
                default      { "Na fila$(if ($det) {": $det"})" }
            }
        }
        default   { 'Fora da fila' }
    }
    if ($a.agente -eq 'desligado' -and $a.erro) { $e.Erro = [string]$a.erro }
    [pscustomobject]$e
}

# ================================================================ preferências
function Read-Prefs {
    $o = [ordered]@{}; foreach ($k in $Padrao.Keys) { $o[$k] = $Padrao[$k] }
    try {
        if (Test-Path -LiteralPath $L.Prefs) {
            $j = Get-Content -LiteralPath $L.Prefs -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($k in $Padrao.Keys) { if ($null -ne $j.$k -and "$($j.$k)" -ne '') { $o[$k] = [string]$j.$k } }
        }
    } catch {}
    $o
}
function Save-Prefs($o) { try { ([pscustomobject]$o | ConvertTo-Json) | Set-Content -LiteralPath $L.Prefs -Encoding UTF8 } catch {} }

# ================================================================ opções -> chamada (modo jogar/multiplayer local)
function Resolve-Opcoes($entrada) {
    $o = [ordered]@{}; foreach ($k in $Padrao.Keys) { $o[$k] = [string]$entrada[$k] }
    $s = Get-Suporte; $notas = @()
    if (Test-KitOpcoes) {
        # mesma validação do PC local, mas pela lista fechada que o worker aceita; versão e "Chão" não existem no kit
        $k = Get-OpcoesKit; $o.Build = 'jogavel'; $o.Chao = '0'
        if ($o.Console -notin @($k.aceita.console)) { $notas += "Series $($o.Console) não disponível neste PC: Series $(@($k.aceita.console)[0])."; $o.Console = [string]@($k.aceita.console)[0] }
        if ($o.RT -eq '1' -and -not $k.aceita.rt) { $notas += 'Ray tracing não disponível neste PC: desligado.'; $o.RT = '0' }
        if ($o.Upscaling -notin @($k.aceita.upscaling)) { $notas += "$(if ($o.Upscaling -in 'quality','balanced','performance') {"DLSS desligado: $($s.DlssPorque)."} else {'Modo de imagem não disponível: escala própria.'})"; $o.Upscaling = $(if ('propria' -in @($k.aceita.upscaling)) { 'propria' } else { [string]@($k.aceita.upscaling)[0] }) }
        $ehDlss = $o.Upscaling -in 'quality', 'balanced', 'performance'
        if ($o.FG -eq '1' -and (-not $ehDlss -or -not $s.Fg)) { if ($s.Fg -and -not $ehDlss) { $notas += 'Geração de quadros só funciona com DLSS ligado: desligada.' } elseif (-not $s.Fg) { $notas += "Geração de quadros desligada: $($s.FgPorque)." }; $o.FG = '0' }
        if ($o.FGDebug -eq '1' -and -not $k.aceita.fgdebug) { $o.FGDebug = '0' }
        if ($o.Som -eq '0' -and $k.aceita.som -eq $false) { $o.Som = '1' }
        if ($o.Mnk -eq '1') { $mf = Get-MnkFalta; if ($mf) { $notas += "Mouse e teclado desligado: $mf."; $o.Mnk = '0' } }
        return [pscustomobject]@{ Opcoes = $o; Notas = $notas; Suporte = $s }
    }
    if ($L.Tipo -eq 'kit') { return [pscustomobject]@{ Opcoes = $o; Notas = $notas; Suporte = $s } }
    $ehDlss = $o.Upscaling -in 'quality','balanced','performance'
    if ($ehDlss -and -not $s.Dlss) { $notas += "DLSS desligado: $($s.DlssPorque)."; $o.Upscaling = 'propria'; $ehDlss = $false }
    if ($L.ExeUnico) { $o.Build = 'jogavel' }   # um exe só: as opções viram só variáveis
    else {
        if ($ehDlss) { $o.Build = 'dlss' }
        if ($o.Build -eq 'dlss' -and -not $script:Dlss) { $notas += 'Versão com DLSS não encontrada: usando a jogável.'; $o.Build = 'jogavel' }
    }
    if ($o.FG -eq '1' -and -not $ehDlss) { if ($s.Dlss) { $notas += 'Geração de quadros só funciona com DLSS ligado: desligada.' }; $o.FG = '0' }
    if ($o.FG -eq '1' -and -not $s.Fg) { $notas += "Geração de quadros desligada: $($s.FgPorque)."; $o.FG = '0' }
    if ($o.Chao -eq '1' -and ($o.Build -ne 'dlss' -or $L.ExeUnico)) { $o.Chao = '0' }   # com exe único o teto do remap é padrão da receita
    if ($o.Chao -eq '1') { $notas += 'Chão alternativo é EXPERIMENTAL: risco medido de perder a placa na entrada do mundo e decalques piscando.' }
    if ($o.Mnk -eq '1') { $mf = Get-MnkFalta; if ($mf) { $notas += "Mouse e teclado desligado: $mf."; $o.Mnk = '0' } }
    [pscustomobject]@{ Opcoes = $o; Notas = $notas; Suporte = $s }
}

function Get-Chamada($o) {
    # Receita da z32 (igual em jogar-z32/d2/d4), sem as chaves de upscaling, que dependem da escolha.
    $z = @{ VICTORY_CACHE_DIR=$L.CacheDir; VICTORY_DATA_DIR=$L.DataDir
            VICTORY_TEXTURE_NO_WAIT='0'; VICTORY_RELAY='2'; VICTORY_WIDE_BACK='1'; VICTORY_CARD_REHASH_RUNS='1'; VICTORY_JOIN_COPIES='1'
            VICTORY_INDIRECT_WINDOW='1'; VICTORY_RELAY_COPY='1'; VICTORY_CARD_STEPS='1'; VICTORY_INDIRECT_BATCH='2'; VICTORY_MAP_THREADS='1'
            VICTORY_TITLE_PRIORITIES='0'; VICTORY_CARD_AWAKE='1'; VICTORY_SHOW_AFTER='1'; VICTORY_AMBIENT='0.8'; VICTORY_D3D12_DRED='light'
            VICTORY_SKIP_PIPELINES='rt_off'; VICTORY_THIN='1'; VICTORY_JOIN_PARTS='8'; VICTORY_UPLOAD_AHEAD='1'; VICTORY_PIPELINE_WAIT_MS='10000'
            VICTORY_DYNAMIC_SLOTS='524288'; VICTORY_BVH_MISS='1'
            VICTORY_CARD_BUFFERS_MIN_KB='64'; VICTORY_CARD_BUFFERS_MB='1536'; VICTORY_COMPOSE='1'; VICTORY_VIEW_BYTES='0'
            VICTORY_EARLY_TABLES='16'; VICTORY_SUBMIT_FRAMES='2'; VICTORY_PIPELINE_BOOK='1'; VICTORY_FILL_FORWARD='1'; VICTORY_CARD_STEPS_LEARN='0'; VICTORY_PLACED_ORDER='1'; VICTORY_PORT_DESCRIPTORS='1'; VICTORY_PORT_GUARD='1'; VICTORY_PORT_JOURNAL='1'; VICTORY_BAKE_SOURCES='1'; VICTORY_SKIP_WC_BACK='1'; VICTORY_AMBIENT_SPECULAR='0.5' }
    switch ($o.Upscaling) {
        'propria' { $z.VICTORY_OWN_UPSCALER = '1'; $z.VICTORY_RENDER_SCALE = '0.6667' }   # z32 / d* -SemDlss
        'cheia'   { $z.VICTORY_OWN_UPSCALER = '1' }                                       # z32 -ResolucaoCheia
        default   {                                                                       # d* -Modo <x> [-GerarQuadros]
            $z.VICTORY_STREAMLINE_DIR = $L.Streamline; $z.VICTORY_DLSS = $o.Upscaling
            if ($o.FG -eq '1') {
                $z.VICTORY_FRAMEGEN = '1'
                if (Test-ExeFsr) { $z.VICTORY_FSR_FRAMEGEN = '1'; $z.VICTORY_FIDELITYFX_DIR = $L.FidelityFX }
                if ($o.FGDebug -eq '0') { $z.VICTORY_FG_DEBUG = '0' }   # ligado sozinho nas builds diag
            }
        }
    }
    if ($L.ExeUnico) { foreach ($k in $L.UnicoVars.Keys) { $z[$k] = $L.UnicoVars[$k] } }   # o que a receita do exe único soma à da z32
    if ($o.RT -eq '1')   { $z.VICTORY_SKIP_PIPELINES = 'none' }   # sem o corte dos shaders de ray tracing
    if ($o.Chao -eq '1') { $z.VICTORY_REMAP_SYNC = '0' }          # d* -SemRemapSync
    if ($L.ExeUnico) { $exe = $L.ExeUnico; $nb = $L.NomeUnico }
    elseif ($o.Build -eq 'dlss') { $exe = $script:Dlss.Exe; $nb = $script:Dlss.Nome }
    else { $exe = $L.ExeJogavel; $nb = $L.NomeJogavel }
    if ($o.Mnk -eq '1') { $z.VICTORY_MNK_BINDINGS = Get-MnkIniPara $exe }   # jogar-mnk: teclas do arquivo; cursor preso, Alt-Tab solta
    [pscustomobject]@{
        Exe = $exe; Build = $nb
        Console = $(if ($o.Console -eq 'X') { 'series-x' } else { 'series-s' }); ComSom = ($o.Som -eq '1'); Extra = $z
    }
}

# ================================================================ preparar o jogo (PC local; no kit será o -PrepararJogo do worker)
# 1) "victory shaders <jogo>": traduz todos os shaders para o cache (uns 2 min; uma vez por versão do tradutor).
# 2) "victory warm --used": cria os pipelines que partidas anteriores usaram — só quando o cache tem histórico
#    (pipelines\known-pipelines.bin). Nada de lista distribuída: pré-popular a partir de lista piorou o pior quadro.
# Pausar = encerrar o processo (e os filhos); continuar = rodar de novo: o cache e o warm-done.txt pulam o que já foi feito.
# A marca "preparado" é por SHA-256 do exe, em preparado.json ao lado do launcher: exe novo => preparar de novo.
$ArqPreparado = Join-Path $Pasta 'preparado.json'
function Get-ShaExe([string]$exe) {
    if (-not $exe -or -not (Test-Path -LiteralPath $exe)) { return '' }
    $i = Get-Item -LiteralPath $exe; $k = "$exe|$($i.Length)|$($i.LastWriteTimeUtc.Ticks)"
    if (-not $script:ShaCache) { $script:ShaCache = @{} }
    if (-not $script:ShaCache.ContainsKey($k)) { $script:ShaCache[$k] = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLower() }
    $script:ShaCache[$k]
}
function Read-Preparado {
    try { if (Test-Path -LiteralPath $ArqPreparado) { $p = Get-Content -LiteralPath $ArqPreparado -Raw -Encoding UTF8 | ConvertFrom-Json; return [pscustomobject]@{ feitos = @($p.feitos | Where-Object { $_ }); recusado = @($p.recusado | Where-Object { $_ }); ultimo = $p.ultimo } } } catch {}
    [pscustomobject]@{ feitos = @(); recusado = @(); ultimo = $null }
}
function Save-Preparado($p) { try { ([pscustomobject]@{ feitos = @($p.feitos); recusado = @($p.recusado); ultimo = $p.ultimo } | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath $ArqPreparado -Encoding UTF8 } catch {} }
# PC local, ao abrir: o exe único (ou o jogável) mudou de hash desde a última abertura? Guarda o de agora para a próxima.
function Test-ExeMudouDesdeUltima([switch]$SoLer) {
    if ($L.Tipo -ne 'local') { return $false }
    $exe = if ($L.ExeUnico) { $L.ExeUnico } else { $L.ExeJogavel }; $sha = Get-ShaExe $exe; if (-not $sha) { return $false }
    $p = Read-Preparado; $u = $p.ultimo
    $mudou = [bool]($u -and $u.exe -eq $exe -and $u.sha -and $u.sha -ne $sha)
    if (-not $SoLer -and (-not $u -or $u.sha -ne $sha -or $u.exe -ne $exe)) { $p.ultimo = [pscustomobject]@{ exe = $exe; sha = $sha; quando = (Get-Date -Format s) }; Save-Preparado $p }
    $mudou
}
# Kit 20: "worker.ps1 -PrepararJogo estado" (uma linha JSON, sem rede). $env:LAUNCHER_PREPARO_FINGIDO (JSON) só para testes.
function Get-EstadoPreparoKit([switch]$Agora) {
    if ($env:LAUNCHER_PREPARO_FINGIDO) { return ($env:LAUNCHER_PREPARO_FINGIDO | ConvertFrom-Json) }
    if (-not $Agora -and $script:PrepKitCache -and ((Get-Date) - $script:PrepKitEm).TotalSeconds -lt 2) { return $script:PrepKitCache }
    $r = $null
    try { $s = Invoke-WorkerUtf8 @('-PrepararJogo', 'estado')
          $j = @($s) | Where-Object { "$_".TrimStart().StartsWith('{') } | Select-Object -Last 1; if ($j) { $r = $j | ConvertFrom-Json } } catch {}
    $script:PrepKitCache = $r; $script:PrepKitEm = Get-Date; $r
}
# Estado do preparo para um exe: Feito (registro) | Mudou (a mesma versão de nome já foi preparada com outro exe) | Historico.
# No kit, o exe, o cache e as etapas são do worker: tudo vem do -PrepararJogo estado (Kit = o JSON).
function Get-Preparo([string]$exe, [string]$nome, [switch]$Agora) {
    $e = [ordered]@{ Exe = $exe; Nome = $nome; Sha = ''; Feito = $null; Mudou = $false; Historico = $false; TotalShaders = 25800; Pode = $true; Porque = ''; Recusado = $false; Kit = $null }
    if ($L.Tipo -ne 'local') {
        if (-not $L.TemPreparar) { $e.Pode = $false; $e.Porque = 'este kit ainda não prepara o jogo pelo launcher (chega no kit 20)'; return [pscustomobject]$e }
        $k = Get-EstadoPreparoKit -Agora:$Agora
        if (-not $k) { $e.Pode = $false; $e.Porque = 'não consegui ler o estado do preparo no kit'; return [pscustomobject]$e }
        $e.Kit = $k; $e.Pode = [bool]$k.disponivel; $e.Porque = [string]$k.porque; $e.Nome = [string]$k.nome; $e.Sha = [string]$k.exe_sha
        if ($k.preparado) { $e.Feito = [pscustomobject]@{ quando = [string]$k.quando } }
        $e.Mudou = [bool]$k.mudou; $e.Historico = [bool]$k.historico; $e.Recusado = $true   # no kit não pergunta: o -Jogar já pré-carrega
        return [pscustomobject]$e
    }
    $e.Sha = Get-ShaExe $exe
    if (-not $e.Sha) { $e.Pode = $false; $e.Porque = "não achei o jogo em $exe" }
    elseif (-not $L.GameDir -or -not (Test-Path -LiteralPath $L.GameDir)) { $e.Pode = $false; $e.Porque = 'falta a pasta do jogo (GameDir no launcher.local.json)' }
    $p = Read-Preparado
    $e.Feito = $p.feitos | Where-Object { $_.sha -eq $e.Sha -and $_.cache -eq $L.CacheDir } | Select-Object -Last 1
    $e.Mudou = (-not $e.Feito) -and [bool]($p.feitos | Where-Object { $_.nome -eq $nome -and $_.cache -eq $L.CacheDir })
    $t = $p.feitos | Where-Object { [int]$_.shaders -gt 0 } | Select-Object -Last 1; if ($t) { $e.TotalShaders = [int]$t.shaders }
    $e.Historico = Test-Path -LiteralPath (Join-Path $L.CacheDir 'pipelines\known-pipelines.bin')
    $e.Recusado = $e.Sha -and (@($p.recusado) -contains $e.Sha)
    [pscustomobject]$e
}
function Get-TextoPreparo($e) {
    if (-not $e.Pode) { return "Preparar o jogo: indisponível ($($e.Porque))." }
    if ($e.Kit -and $e.Kit.rodando) { return "Preparando o jogo ($($e.Nome)): $(if ($e.Kit.etapa -eq 'warm') {'aquecendo pipelines'} else {'traduzindo shaders'}) $($e.Kit.feitos) de $($e.Kit.total)." }
    if ($e.Feito) { $q = ''; try { if ($e.Feito.quando) { $q = " em $(([datetime]$e.Feito.quando).ToString('dd/MM HH:mm'))" } } catch {}; return "Jogo preparado para esta versão ($($e.Nome))$q." }
    if ($e.Mudou -or ($script:ExeMudou -and $L.Tipo -eq 'local')) { return "A versão do jogo ($($e.Nome)) mudou$(if ($script:ExeMudou) {' desde a última abertura'} else {' desde a última preparação'}): prepare de novo para evitar travadas." }
    "Jogo não preparado ($($e.Nome)): a primeira partida pode travar enquanto compila. Prepare antes (uns minutos)."
}
function Add-Preparado($e, $res) {
    $p = Read-Preparado
    $p.feitos = @($p.feitos | Where-Object { -not ($_.sha -eq $e.Sha -and $_.cache -eq $L.CacheDir) })
    $p.feitos += [pscustomobject]@{ sha = $e.Sha; exe = $e.Exe; nome = $e.Nome; cache = $L.CacheDir; quando = (Get-Date -Format s)
        shaders = [int]$res.shaders.Feitos; shaders_s = [int]$res.shaders.Seg; warm = $(if ($res.warm) { [int]$res.warm.Feitos } else { 0 }); warm_s = $(if ($res.warm) { [int]$res.warm.Seg } else { 0 }) }
    $p.feitos = @($p.feitos | Select-Object -Last 30); Save-Preparado $p
}
function Add-Recusado($e) { if (-not $e.Sha) { return }; $p = Read-Preparado; if (@($p.recusado) -notcontains $e.Sha) { $p.recusado = @(@($p.recusado) + $e.Sha | Select-Object -Last 30); Save-Preparado $p } }
function Get-PlanoPreparo($e) { if ($e.Historico) { @('shaders', 'warm') } else { @('shaders') } }
function Get-ArgsEtapa([string]$etapa) {
    if ($etapa -eq 'shaders') { return @('shaders', "`"$($L.GameDir)`"") }
    $a = @('warm', '--used'); if ($LimiteWarm -gt 0) { $a += @('--limit', "$LimiteWarm") }; $a
}
# Ambiente limpo: só VICTORY_CACHE_DIR e VICTORY_GAME_DIR, nada herdado. Prioridade abaixo do normal (os filhos herdam).
function Start-Etapa($e, [string]$etapa) {
    $base = Join-Path $env:TEMP "launcher-preparo-$etapa"; Remove-Item "$base.out", "$base.err" -ErrorAction SilentlyContinue
    Get-ChildItem env:VICTORY_* -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item "env:$($_.Name)" }
    $env:VICTORY_CACHE_DIR = $L.CacheDir; $env:VICTORY_GAME_DIR = $L.GameDir
    try { $p = Start-Process -FilePath $e.Exe -ArgumentList (Get-ArgsEtapa $etapa) -WorkingDirectory (Split-Path $e.Exe -Parent) -WindowStyle Hidden -RedirectStandardOutput "$base.out" -RedirectStandardError "$base.err" -PassThru -ErrorAction Stop }
    finally { Remove-Item env:VICTORY_CACHE_DIR, env:VICTORY_GAME_DIR -ErrorAction SilentlyContinue }
    try { [void]$p.Handle } catch {}
    try { $p.PriorityClass = 'BelowNormal' } catch {}
    [pscustomobject]@{ Etapa = $etapa; Proc = $p; Out = "$base.out"; Err = "$base.err"; Inicio = (Get-Date); T1 = $null; N1 = 0 }
}
function Read-Etapa($j, $e) {
    $txt = ''
    foreach ($f in $j.Out, $j.Err) { try { $fs = [IO.File]::Open($f, 'Open', 'Read', 'ReadWrite'); try { $txt += (New-Object IO.StreamReader($fs)).ReadToEnd() + "`n" } finally { $fs.Dispose() } } catch {} }
    $r = [ordered]@{ Etapa = $j.Etapa; Feitos = 0; Total = 0; Seg = [int]((Get-Date) - $j.Inicio).TotalSeconds; Fim = $j.Proc.HasExited; Codigo = $null; Resumo = ''; Nada = $false; Ultima = '' }
    if ($j.Etapa -eq 'shaders') {
        $r.Total = $e.TotalShaders
        $m = [regex]::Matches($txt, '(\d+) shaders in the cache(, (\d+) do not translate)?, (\d+) s')
        if ($m.Count) { $u = $m[$m.Count - 1]; $r.Feitos = [int]$u.Groups[1].Value
            if ($u.Groups[2].Success) { $r.Total = $r.Feitos; $r.Resumo = "$($r.Feitos) shaders no cache ($($u.Groups[3].Value) não traduzem), $($u.Groups[4].Value) s" } }
        if ($r.Feitos -gt $r.Total) { $r.Total = $r.Feitos }
    } else {
        $m = [regex]::Match($txt, '(\d+) to make'); if ($m.Success) { $r.Total = [int]$m.Groups[1].Value; if ($r.Total -eq 0) { $r.Nada = $true; $r.Resumo = 'nada a aquecer' } }
        $m = [regex]::Matches($txt, '(\d+) of (\d+), (\d+) s'); if ($m.Count) { $u = $m[$m.Count - 1]; $r.Feitos = [int]$u.Groups[1].Value; $r.Total = [int]$u.Groups[2].Value }
        $m = [regex]::Match($txt, '(\d+) made in (\d+) s')
        if ($m.Success) {
            $r.Feitos = [int]$m.Groups[1].Value
            # aquecer é o melhor possível: se nada saiu, avisa sem tratar como falha (a partida compila o que faltar)
            $r.Resumo = if ($r.Total -gt 0 -and $r.Feitos -eq 0) { "nenhum dos $($r.Total) pipelines foi aquecido (a partida compila na hora o que precisar)" }
                        else { "$($r.Feitos) de $($r.Total) pipelines criados em $($m.Groups[2].Value) s" }
        }
    }
    if ($r.Fim) { $r.Codigo = $j.Proc.ExitCode }
    # o tempo que falta conta do primeiro progresso: antes disso o shaders passa ~45 s lendo os arquivos do jogo
    if ($r.Feitos -gt 0 -and $null -eq $j.T1) { $j.T1 = $r.Seg; $j.N1 = $r.Feitos }
    $r.T1 = $j.T1; $r.N1 = $j.N1
    $r.Ultima = @($txt -split "`r?`n" | Where-Object { $_.Trim() -and $_ -notmatch '^\s*(\+|No |At )' }) | Select-Object -Last 1
    [pscustomobject]$r
}
function Test-EtapaOk($r) { [bool]($r.Fim -and ($r.Resumo -or $r.Nada) -and ($r.Codigo -eq 0 -or $null -eq $r.Codigo)) }
function Stop-Etapa($j) { if ($j -and $j.Proc -and -not $j.Proc.HasExited) { & taskkill.exe /PID $j.Proc.Id /T /F 2>&1 | Out-Null } }
function Format-Eta($r) {
    if ($r.Feitos -le 0) { return $(if ($r.Etapa -eq 'shaders') { 'lendo os arquivos do jogo...' } else { '' }) }
    if ($r.Total -le 0 -or $r.Feitos -ge $r.Total -or $null -eq $r.T1 -or ($r.Seg - $r.T1) -lt 6 -or $r.Feitos -le $r.N1) { return '' }
    $s = [int](($r.Seg - $r.T1) / ($r.Feitos - $r.N1) * ($r.Total - $r.Feitos)); if ($s -lt 60) { "falta ~$s s" } else { "falta ~$([math]::Ceiling($s / 60)) min" }
}

# ================================================================ mouse e teclado: velocidade da câmera (PC local)
# Só a linha "Sensitivity = <n>" do arquivo de teclas (MnkIni) é trocada; o resto (comentários, teclas, campos que outras
# sessões acrescentarem) é regravado como estava, na mesma codificação. Cópia .bak antes da 1ª alteração. O jogo lê o
# arquivo ao abrir: vale na próxima vez. Não grava com o jogo DA PESSOA aberto (medições das sessões não contam).
$SensPadrao = 0.135; $SensMin = 0.03; $SensMax = 0.40; $SensPasso = 0.005
$RegexSens = '(?m)^([ \t]*Sensitivity[ \t]*=[ \t]*)([0-9]*\.?[0-9]+)'
# Só a resposta JÁ recebida do -JogarOpcoes: não recolhe nem pede de novo (quem recolhe é o relógio, que então redesenha
# a janela; recolher no meio de um desenho deixava a tela em "o kit não respondeu").
function Get-OpcoesKitPronto {
    if ($L.Tipo -ne 'kit' -or -not $L.TemOpcoes) { return $null }
    if ($env:LAUNCHER_OPCOES_FINGIDO -or -not $script:NaJanela) { return (Get-OpcoesKit) }
    if ($script:OpcPronto) { $script:OpcCache } else { $null }
}
function Get-SensPadrao {   # o kit pode mandar o padrão dele (mnk.sens_padrao); senão o do launcher
    if ($L.Tipo -eq 'kit') { $k = Get-OpcoesKitPronto; if ($k -and $k.senspadrao) { return [double]$k.senspadrao } }
    $SensPadrao
}
function Get-SensMnk {
    if ($L.Tipo -eq 'kit') {   # kit: o arquivo de teclas é do kit; o valor vem do -JogarOpcoes (ou da última gravação)
        if ($null -ne $script:SensKitGravado) { return $script:SensKitGravado }
        $k = Get-OpcoesKitPronto; if ($k) { return $k.sens }; return $null
    }
    $ini = Get-MnkIniPara $L.ExeUnico; if (-not $ini -or -not (Test-Path -LiteralPath $ini)) { return $null }
    try { $m = [regex]::Match([IO.File]::ReadAllText($ini, [Text.Encoding]::UTF8), $RegexSens)
          if ($m.Success) { return [double]::Parse($m.Groups[2].Value, [Globalization.CultureInfo]::InvariantCulture) } } catch {}
    $null
}
# Validação do arquivo de teclas (formato da sessão do MnK): "Nome = tecla, tecla", "#" comenta, nomes sem distinção de
# maiúsculas. Um nome ou tecla desconhecidos fazem o jogo recusar o arquivo INTEIRO (mouse e teclado desligado), então a
# tela avisa. Modo veículo (Vehicle.*, VehicleToggle, VehicleSwitch, CapsLock) só nas builds que o conhecem (k2+).
$MnkCampos = @('MoveUp', 'MoveDown', 'MoveLeft', 'MoveRight', 'RT', 'LT', 'A', 'B', 'X', 'Y', 'LB', 'RB', 'LS', 'RS', 'Menu', 'View', 'DpadUp', 'DpadDown', 'DpadLeft', 'DpadRight')
$MnkNomesTecla = @('Mouse1', 'Mouse2', 'Mouse3', 'Mouse4', 'Mouse5', 'Shift', 'Ctrl', 'Alt', 'Enter', 'Esc', 'Space', 'Tab', 'Backspace', 'Up', 'Down', 'Left', 'Right')
# O exe conhece um recurso do MnK? Marcadores combinados com a sessão do MnK (conferidos no binário): "VehicleToggle"
# (modo veículo, k2+) e, para o modo menu (k3+), o log "menu mode switched" — o nome MenuToggle não fica como texto
# contíguo no exe. Guardado por SHA do exe.
function Test-ExeTexto([string]$exe, [string]$texto) {
    $sha = Get-ShaExe $exe; if (-not $sha) { return $false }
    if (-not $script:ExeTxtCache) { $script:ExeTxtCache = @{} }
    if (-not $script:ExeTxtCache.ContainsKey($sha)) { $t = ''; try { $t = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($exe)) } catch {}
        $script:ExeTxtCache[$sha] = @{ VehicleToggle = $t.Contains('VehicleToggle'); MenuToggle = $t.Contains('menu mode switched') } }
    [bool]$script:ExeTxtCache[$sha][$texto]
}
function Test-ExeVeiculo([string]$exe) { Test-ExeTexto $exe 'VehicleToggle' }
# Devolve {Ok, Erro, Carro, Menu}: Erro = '' ou "linha N: motivo"; Carro/Menu = resumos ('' se não houver).
function Test-ArquivoTeclas([string]$ini, [bool]$temVeiculo, [bool]$temMenu = $false) {
    $r = [ordered]@{ Ok = $true; Erro = ''; Carro = ''; Menu = '' }
    if (-not $ini -or -not (Test-Path -LiteralPath $ini)) { $r.Ok = $false; $r.Erro = 'arquivo de teclas não encontrado'; return [pscustomobject]$r }
    $linhas = [IO.File]::ReadAllText($ini, [Text.Encoding]::UTF8) -split "`r?`n"; $v = @{}
    for ($i = 0; $i -lt $linhas.Count; $i++) {
        $s = ($linhas[$i] -replace '#.*$', '').Trim(); if (-not $s) { continue }
        $n = $i + 1; $p = $s.IndexOf('=')
        if ($p -lt 1) { $r.Ok = $false; $r.Erro = "linha ${n}: falta o '='"; break }
        $nome = $s.Substring(0, $p).Trim(); $val = $s.Substring($p + 1).Trim()
        $veic = $nome -like 'Vehicle*'
        $menu = $nome -in 'MenuToggle', 'MenuStep'
        $nomeOk = ($nome -eq 'Sensitivity') -or ($MnkCampos -contains $nome) -or ($nome -in 'VehicleToggle', 'VehicleSwitch', 'Vehicle.Free') -or $menu -or
                  ($nome -like 'Vehicle.*' -and $MnkCampos -contains $nome.Substring(8))
        if (-not $nomeOk) { $r.Ok = $false; $r.Erro = "linha ${n}: nome desconhecido '$nome'"; break }
        if ($veic -and -not $temVeiculo) { $r.Ok = $false; $r.Erro = "linha ${n}: '$nome' é do modo veículo, que esta versão do jogo não conhece"; break }
        if ($menu -and -not $temMenu) { $r.Ok = $false; $r.Erro = "linha ${n}: '$nome' é do modo menu, que esta versão do jogo não conhece"; break }
        if ($nome -eq 'MenuStep') {
            $dv = 0.0; if (-not [double]::TryParse($val, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$dv) -or $dv -lt 8 -or $dv -gt 400) { $r.Ok = $false; $r.Erro = "linha ${n}: MenuStep precisa ser um número de 8 a 400 (com ponto)"; break }
            continue
        }
        if ($nome -eq 'Sensitivity') {
            $d = 0.0; if (-not [double]::TryParse($val, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -or $d -le 0) { $r.Ok = $false; $r.Erro = "linha ${n}: Sensitivity precisa ser um número maior que zero (com ponto)"; break }
            continue
        }
        foreach ($t in @($val -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
            $tOk = ($t -match '^[A-Za-z0-9]$') -or ($t -match '^0[xX][0-9A-Fa-f]{1,2}$') -or ($MnkNomesTecla -contains $t) -or ($t -eq 'CapsLock' -and $temVeiculo)
            if (-not $tOk) { $r.Ok = $false; $r.Erro = "linha ${n}: tecla desconhecida '$t'$(if ($t -eq 'CapsLock') {' (só nas versões com modo veículo)'})"; break }
        }
        if (-not $r.Ok) { break }
        $v[$nome.ToLower()] = ($val -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join '/'
    }
    if ($r.Ok -and ($v.Keys | Where-Object { $_ -like 'vehicle.*' })) {
        $partes = @()
        if ($v['vehicle.rt']) { $partes += "$($v['vehicle.rt']) acelera" }; if ($v['vehicle.lt']) { $partes += "$($v['vehicle.lt']) freia" }
        $c = if ($partes) { "No carro: $($partes -join ', ')" } else { 'No carro: modo veículo configurado' }
        if ($v['vehicletoggle']) { $c += "; $($v['vehicletoggle']) entra/sai e troca o modo" }; if ($v['vehicleswitch']) { $c += "; $($v['vehicleswitch']) corrige o modo" }
        $r.Carro = $c + '.'
    }
    if ($r.Ok -and $v['menutoggle']) { $r.Menu = "Menus: $($v['menutoggle']) liga/desliga o mouse nos menus." }
    [pscustomobject]$r
}

# Kit com "worker.ps1 -Sensibilidade <n>" (contrato com a sessão do kit, 02/12): o worker troca só a linha Sensitivity do
# bindings.ini do kit, limita a faixa, recusa com o jogo aberto e responde UMA linha JSON {ok, sens} | {ok:false, porque}.
# Na janela roda em segundo plano (Start-SensKit + Receive-SensKit no relógio curto); fora dela, direto.
function Read-SensKit([string[]]$linhas) {
    $j = @($linhas) | Where-Object { "$_".TrimStart().StartsWith('{') } | Select-Object -Last 1
    if (-not $j) { return 'o kit não respondeu' }
    try { $o = $j | ConvertFrom-Json } catch { return 'resposta do kit ilegível' }
    if (-not $o.ok) { return $(if ($o.porque) { [string]$o.porque } else { 'o kit recusou' }) }
    if ($null -ne $o.sens) { $script:SensKitGravado = [double]$o.sens }
    ''
}
function Start-SensKit([double]$v) {
    if ($script:SensJob -and -not $script:SensJob.Proc.HasExited) { $script:SensPendente = $v; return '' }   # grava o último depois
    $txtV = $v.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)
    $f = Join-Path $env:TEMP "launcher-sens-$PID.txt"; Remove-Item -LiteralPath $f -ErrorAction SilentlyContinue
    try { $p = Start-Process powershell.exe -WindowStyle Hidden -WorkingDirectory $L.Raiz -RedirectStandardOutput $f -PassThru -ErrorAction Stop -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($L.Worker)`"", '-Sensibilidade', $txtV)
          try { [void]$p.Handle } catch {}; $script:SensJob = [pscustomobject]@{ Proc = $p; Arq = $f; Valor = $v }; '' } catch { "não consegui chamar o kit: $($_.Exception.Message)" }
}
# $null enquanto não terminou; senão '' (gravou) ou o motivo.
function Receive-SensKit {
    $jb = $script:SensJob; if (-not $jb -or -not $jb.Proc.HasExited) { return $null }
    $script:SensJob = $null; $txt = @()
    try { $b = [IO.File]::ReadAllBytes($jb.Arq)
          $s = try { (New-Object Text.UTF8Encoding($false, $true)).GetString($b) } catch { [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage).GetString($b) }
          $txt = $s -split "`r?`n" } catch {}
    Remove-Item -LiteralPath $jb.Arq -ErrorAction SilentlyContinue
    Read-SensKit $txt
}
# Devolve '' se gravou, senão o motivo.
function Set-SensMnk([double]$v) {
    if ($L.Tipo -eq 'kit') {
        if (-not $L.TemSens) { return 'este kit ainda não grava a velocidade' }
        $s = @(); try { $s = Invoke-WorkerUtf8 @('-Sensibilidade', $v.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)) } catch {}
        return (Read-SensKit $s)
    }
    $ini = Get-MnkIniPara $L.ExeUnico; if (-not $ini -or -not (Test-Path -LiteralPath $ini)) { return 'não achei o arquivo de teclas' }
    # só o jogo da pessoa lê o arquivo de teclas (as medições não usam mouse e teclado): recusa só quando é ela jogando
    # (trinco "usuario jogando…", que o launcher e os jogar-*.ps1 gravam)
    $tr = if ($L.Trinco) { Get-Content -LiteralPath $L.Trinco -Raw -ErrorAction SilentlyContinue } else { '' }
    if ($tr -and $tr.StartsWith('usuario jogando') -and (Get-Process victory -ErrorAction SilentlyContinue)) { return 'o jogo está aberto: feche-o para gravar (o arquivo é lido ao abrir)' }
    $v = [Math]::Min($SensMax, [Math]::Max($SensMin, [Math]::Round($v / $SensPasso) * $SensPasso))
    $txtV = $v.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)
    try {
        $b = [IO.File]::ReadAllBytes($ini)
        $bom = $b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF
        $t = (New-Object Text.UTF8Encoding($false, $true)).GetString($b, $(if ($bom) { 3 } else { 0 }), $b.Length - $(if ($bom) { 3 } else { 0 }))
        $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
        $novo = if ([regex]::IsMatch($t, $RegexSens)) { [regex]::Replace($t, $RegexSens, { param($m) $m.Groups[1].Value + $txtV }, 'None') }
                else { $t.TrimEnd("`r", "`n") + "$nl${nl}Sensitivity = $txtV$nl" }
        if ($novo -ceq $t) { return '' }
        $bak = "$ini.bak"; if (-not (Test-Path -LiteralPath $bak)) { Copy-Item -LiteralPath $ini -Destination $bak }
        [IO.File]::WriteAllText($ini, $novo, (New-Object Text.UTF8Encoding($bom)))
        ''
    } catch { "não consegui gravar: $($_.Exception.Message)" }
}

# ================================================================ perfil sugerido (só sugestão; nunca troca sozinho)
function Get-Memorias {
    if ($env:LAUNCHER_MEM_FINGIDA) { $v = $env:LAUNCHER_MEM_FINGIDA -split ','; return [pscustomobject]@{ VramGB = [double]$v[0]; RamGB = [double]$v[1] } }   # testes: "vram,ram" em GB
    $ram = 0; try { $ram = [math]::Round((Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory / 1GB, 1) } catch {}
    $vram = 0
    Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue | ForEach-Object {
        $v = (Get-ItemProperty -LiteralPath $_.PSPath -Name 'HardwareInformation.qwMemorySize' -ErrorAction SilentlyContinue).'HardwareInformation.qwMemorySize'
        if ($v -is [byte[]]) { $b = New-Object byte[] 8; [Array]::Copy($v, $b, [Math]::Min(8, $v.Length)); $v = [BitConverter]::ToUInt64($b, 0) }
        if ($v) { $g = [math]::Round([double]$v / 1GB, 1); if ($g -gt $vram) { $vram = $g } } }
    [pscustomobject]@{ RamGB = $ram; VramGB = $vram }
}
# Aviso de requisitos (kit 22, combinado com a sessão do kit): abaixo do que já foi testado (placa de 8 GB, 32 GB de RAM)
# o jogo pode ficar muito lento ou perder a placa. Não bloqueia. Se o kit mandar req{abaixo_min, aviso} no -JogarOpcoes,
# vale o dele; senão, a leitura daqui (margem: < 7,5 GiB de vídeo ou < 30 GiB de RAM; VRAM ilegível = não avisa).
function Get-AvisoRequisitos {
    $k = Get-OpcoesKit
    if ($k -and $k.req) { if ($k.req.abaixo_min) { return $(if ($k.req.aviso) { [string]$k.req.aviso } else { 'Atenção: o seu PC está abaixo do que já testamos.' }) } else { return '' } }
    if (-not $script:Mem) { $script:Mem = Get-Memorias }
    $m = $script:Mem
    if ($m.VramGB -le 0) { return '' }
    if ($m.VramGB -ge 7.5 -and $m.RamGB -ge 30) { return '' }
    "Atenção: o seu PC está abaixo do que já testamos (placa de 8 GB, 32 GB de RAM). O jogo pode ficar muito lento ou fechar sozinho. Você pode tentar mesmo assim.`r`nEste PC: $([math]::Round($m.VramGB)) GB de vídeo, $([math]::Round($m.RamGB)) GB de RAM."
}
function Get-TextoPerfil {
    if (-not $script:Mem) { $script:Mem = Get-Memorias }
    $m = $script:Mem; $tem = "$([math]::Round($m.VramGB)) GB de vídeo, $([math]::Round($m.RamGB)) GB de RAM"
    if ($m.VramGB -ge 11.5 -and $m.RamGB -ge 30) { return "Sugerido: Series S. X possível aqui ($tem), mas hoje bem mais lento." }
    "Sugerido: Series S. O X pede 12 GB de vídeo e 32 GB de RAM (aqui: $tem)."
}

# ================================================================ textos
$TxtRedeMpBot = 'Teste neste PC: nada sai deste PC. O servidor do multiplayer e o bot rodam aqui mesmo (127.0.0.1, só dentro do PC); o bot aparece ao seu lado e segue você. Fechar o jogo encerra o servidor e o bot.'
$TxtExMpBot = 'Experimental (multiplayer v2): um personagem aparece perto (o primeiro pode levar alguns segundos) e acompanha você. De carro, o bot usa um carro PARADO perto de você; se não houver nenhum, ele não aparece.'
$TxtRedeMp = 'Este é o único modo que usa a rede: enquanto o jogo estiver aberto, o seu nome e a posição/velocidade do seu personagem (10 vezes por segundo) vão para o servidor do multiplayer do projeto, que só repassa aos outros jogadores. Em Jogar e na fila de testes o jogo roda sem rede.'
$TxtKitServidor = 'O kit, em qualquer modo, fala com o servidor de testes do projeto: pega a versão a usar e, quando o jogo fecha, manda o registro da sessão (sem arquivos seus).'
$TxtFilaApoio = 'Empresta este PC para rodar medições do projeto enquanto você não joga.'
$TxtAjuda = 'Na fila, este PC pega medições do projeto (o mesmo que o iniciar.cmd do kit): abre o jogo sozinho numa cena fixa, mede por uns 5 minutos e fecha, sem som. Enquanto mede, o PC fica ocupado; se você abrir o jogo, ele espera a medição acabar (até uns 6 minutos) e as medições ficam em pausa enquanto você joga.'
$TxtAjudaEnvio = 'O que é enviado, por medição: números de desempenho (ms por quadro, tempo de GPU), as últimas linhas do log, três prints só da janela do jogo, a configuração do teste e a ficha da máquina (placa, memória de vídeo, driver, processador, RAM, versão do Windows, tipo de disco e resolução). Não sai nenhum arquivo seu nem do jogo, nem o nome de usuário ou do computador.'

# Tela de entrada sem convite (kit 18; texto combinado com o kit, kit-modo-aberto-proposta.md item 6)
$TxtAbertoTitulo = 'Ajudar a otimizar o GTA VI no PC'
$TxtAberto = "Enquanto esta opção estiver ligada, o seu PC roda medições automáticas do jogo e manda os números para o nosso servidor.`r`n`r`n" +
    "O que é enviado: modelo da placa de vídeo, do processador e quantidade de memória; versão do Windows e do driver de vídeo; os números de desempenho de cada medição; três imagens só da janela do jogo, reduzidas.`r`n`r`n" +
    "O que não é enviado: seu nome, nome de usuário do Windows, nome do computador, seus arquivos, caminhos de pastas. O seu PC é identificado só por um código aleatório criado agora.`r`n`r`n" +
    "Você pode sair a qualquer momento no botão Sair da fila: a medição em andamento termina e nada mais é enviado."
$JogoExe = 'game_scarlett_master.exe'
# Códigos de saída de "worker.ps1 -Agente abrir" (contrato do kit 18).
function Get-TextoAbrir([int]$c) {
    switch ($c) {
        0 { 'Pronto: o kit ligou e está pedindo o código deste PC ao servidor. Acompanhe o estado nesta aba.' }
        3 { "Falta a pasta do jogo (a que tem o $JogoExe). Clique em Entrar na fila de novo e escolha a pasta." }
        # 4 e 5 não vêm do kit 18 (fechado/espera chegam pelo estado); ficam por segurança.
        4 { 'As inscrições sem convite estão fechadas agora. Tente mais tarde, ou entre com um convite.' }
        5 { 'Muita gente participando agora: este PC ficou na lista de espera e o kit tenta de novo sozinho a cada 30 minutos.' }
        default { "O kit não conseguiu inscrever este PC (código $c). Tente de novo mais tarde." }
    }
}

function Get-Resumo($r) {
    $o = $r.Opcoes
    if ($o.Modo -eq 'componentes') {
        $ps = Get-EstadoPacotes
        return (($Pacotes.Values | ForEach-Object { "$($_.Curto): $(Get-TextoPacote $_ $ps[$_.Id])" }) -join "`r`n") +
            "`r`nSó baixa quando você clica em Baixar e aceita a licença do fabricante."
    }
    if ($o.Modo -eq 'ajudar') {
        $e = Get-EstadoAjuda
        if (-not $e.Disponivel) { return "Fila de testes indisponível: $($e.Porque)." }
        $t = $e.Texto
        if ($e.Acao -eq 'sair' -and $e.Medindo) { $t += "`r`nO PC está ocupado com a medição. Sair da fila espera ela terminar (até uns 6 minutos) e não perde nada." }
        if ($e.Novo) { $t += "`r`nPrimeira vez: Entrar na fila mostra o que é enviado e pergunta se você quer participar (sem convite, ou com um convite)." }
        elseif (-not $e.Configurado) { $t += "`r`nPrimeira vez: a janela do kit vai pedir a pasta do jogo, a pasta de trabalho e o convite." }
        if ($e.Erro) { $t += "`r`nÚltimo erro: $($e.Erro)" }
        return $t
    }
    if (Test-KitOpcoes) {
        $k = Get-OpcoesKit
        $img = switch ($o.Upscaling) { 'propria' { 'escala própria 2/3' } 'cheia' { 'resolução cheia' } 'quality' { 'DLSS Qualidade' } 'balanced' { 'DLSS Equilibrado' } 'performance' { 'DLSS Desempenho' } }
        $t = "$(if ($o.Modo -eq 'multiplayer') {"MULTIPLAYER como '$($o.Nome)' · "})Series $($o.Console) · $img · ray tracing $(if ($o.RT -eq '1') {'LIGADO'} else {'desligado'}) · som $(if ($o.Som -eq '1') {'ligado'} else {'mudo'})"
        if ($o.FG -eq '1') { $t += " · gerar quadros 2x$(if ($o.FGDebug -eq '1') {' (fps no título)'})" }
        if ($o.Mnk -eq '1') { $t += ' · mouse e teclado' }
        $t += "`r`nVersão: $($k.exe), definida por quem organiza os testes (o kit baixa e confere sozinho)."
        if ($r.Notas) { $t += "`r`n" + ($r.Notas -join ' ') }
        $av = Get-AvisoHdd; if ($av) { $t += "`r`n$av" }
        return $t
    }
    if ($L.Tipo -eq 'kit') {
        $t = if ($o.Modo -eq 'multiplayer') { "Multiplayer como '$($o.Nome)'" } else { 'Jogar' }
        $t += ': versão para jogar definida por quem organiza os testes (o kit baixa e confere sozinho).'
        $t += "`r`nSe uma medição estiver rodando, o jogo abre quando ela acabar (até uns 6 minutos)."
        return $t
    }
    $c = Get-Chamada $o
    $img = switch ($o.Upscaling) { 'propria' { 'escala própria 2/3' } 'cheia' { 'resolução cheia' } 'quality' { 'DLSS Qualidade' } 'balanced' { 'DLSS Equilibrado' } 'performance' { 'DLSS Desempenho' } }
    $mpT = if ($o.MpModo -eq 'bot') { "TESTE COM BOT ($(Get-TextoBot $o.MpBot)), sem rede" } else { "MULTIPLAYER ONLINE $(if (Test-OnlineV2) {'v2'} else {'v1'})" }
    $t = "$(if ($o.Modo -eq 'multiplayer') {"$mpT como '$($o.Nome)' · "})Series $($o.Console) · $img · ray tracing $(if ($o.RT -eq '1') {'LIGADO'} else {'desligado'}) · som $(if ($c.ComSom) {'ligado'} else {'mudo'})"
    if ($o.FG -eq '1') { $t += "`r`nGeração de quadros 2x: $($r.Suporte.FgTipo)$(if ($o.FGDebug -eq '1') {' · fps real × gerado no título'})" }
    if ($o.Chao -eq '1') { $t += ' · CHÃO ALTERNATIVO (experimental: risco de perder a placa na entrada do mundo)' }
    if ($o.Mnk -eq '1') { $t += ' · mouse e teclado (cursor preso; Alt-Tab solta)' }
    $t += "`r`nVersão: $($c.Build)  ($($c.Exe))"
    if ($r.Notas) { $t += "`r`n" + ($r.Notas -join ' ') }
    $av = Get-AvisoHdd; if ($av) { $t += "`r`n$av" }
    $t
}

function Format-Simulacao($r) {
    $o = $r.Opcoes
    $linhas = @("Layout:   $($L.Tipo)$(if ($L.Tipo -eq 'kit') {" (kit $($L.Versao), pasta $($L.Raiz))"})", "Modo:     $($o.Modo)")
    if ($o.Modo -in 'jogar', 'multiplayer', 'ajudar') {
        $avR = Get-AvisoRequisitos
        $linhas += "Requisitos: $(if ($avR) {"ABAIXO do testado: antes de $(if ($o.Modo -eq 'ajudar') {'entrar na fila'} else {'jogar'}) a janela pergunta [$(if ($o.Modo -eq 'ajudar') {'Entrar'} else {'Jogar'}) mesmo assim | Cancelar] (uma vez por abertura): " + ($avR -replace "`r`n", ' ')} else {'ok (sem aviso)'})"
    }
    if ($o.Modo -eq 'componentes') {
        $ps = Get-EstadoPacotes
        foreach ($pac in $Pacotes.Values) {
            if ($Pacote -and $Pacote -ne $pac.Id) { continue }
            $e = $ps[$pac.Id]
            $linhas += "Pacote:   $($pac.Nome) $($pac.Versao) ($($pac.Fabricante)) — $($pac.Serve)"
            $linhas += "  Estado:  $(Get-TextoPacote $pac $e)"
            $linhas += "  Pasta:   $(if ($e.Bin) {$e.Bin} else {$e.Destino})"
            if ($e.Aplica) { $linhas += '  Botão:   Baixar desligado (não se aplica a esta placa)'; continue }
            if (-not $e.Pode) { $linhas += "  Botão:   Baixar desligado ($($e.Porque))"; continue }
            $linhas += "  Botão:   '$(if ($e.Estado -eq 'ok') {'Instalado'} elseif ($e.Estado -eq 'invalido') {'Baixar de novo'} else {'Baixar'})'$(if ($e.Estado -eq 'ok') {' (desligado)'})"
            $linhas += "  Antes:   tela de consentimento: fabricante $($pac.Fabricante); $($pac.Nome) $($pac.Versao); $($pac.Tamanho); origem $($pac.Origem); destino $($e.Destino);"
            $linhas += "           licença '$($pac.Licenca)' ($($pac.LicencaUrl)) e a caixa 'Li e aceito'. Sem o aceite, não baixa."
            $linhas += "  Baixaria: $($e.Comando)   (oculto; saída num registro temporário)"
            $linhas += "  Confere: SHA-256 fixo$(if ($pac.Id -eq 'streamline') {' do zip e'}) de cada DLL + assinatura Authenticode de '$($pac.Assinante)'; se falhar, o script apaga a pasta bin$(if ($L.Tipo -eq 'local') {' e o launcher apaga o zip baixado'}) e mostra o erro."
        }
        $linhas += 'Rede:     nenhuma nesta simulação; o download só acontece pelo botão, depois do aceite.'
        return $linhas -join "`r`n"
    }
    if ($o.Modo -eq 'atualizar') {
        if ($L.Tipo -eq 'local') {
            $exeV = if ($L.ExeUnico) { $L.ExeUnico } else { $L.ExeJogavel }; $shaV = Get-ShaExe $exeV; $u = (Read-Preparado).ultimo
            $linhas += "Local:    não há kit para atualizar; a linha do topo mostra a versão do jogo: $(if ($L.ExeUnico) {$L.NomeUnico} else {$L.NomeJogavel}) ($(if ($shaV) {$shaV.Substring(0, 16)}))"
            $linhas += "Última:   $(if ($u) {"$($u.exe) ($([string]$u.sha -replace '^(.{16}).*$', '$1')…, $($u.quando))"} else {'nenhuma abertura registrada'})"
            $linhas += "Mudou:    $(if (Test-ExeMudouDesdeUltima -SoLer) {'SIM: aviso "mudou desde a última abertura: prepare de novo"'} else {'não'})   (a janela grava a abertura em $ArqPreparado; esta simulação não grava)"
            return $linhas -join "`r`n"
        }
        if (-not $L.TemAtualizar) { $linhas += 'Atualizar: este kit ainda não se atualiza pelo launcher (chega no kit 21).'; return $linhas -join "`r`n" }
        if ($env:LAUNCHER_ATUALIZAR_FINGIDO) { $script:AtuInfo = $env:LAUNCHER_ATUALIZAR_FINGIDO | ConvertFrom-Json }
        else { $s = @(); try { $s = Invoke-WorkerUtf8 @('-Atualizar', 'verificar') } catch {}; $script:AtuInfo = Read-LinhaJson $s }
        Set-DecisaoAtualizacao
        $linhas += "Verificar: powershell -File '$($L.Worker)' -Atualizar verificar   (na janela: em segundo plano, teto de $TetoVerificar s)"
        $linhas += "Resposta: $(if ($script:AtuInfo) {$script:AtuInfo | ConvertTo-Json -Compress} else {'(nenhuma)'})"
        $linhas += "Estado:   $(Get-TextoAtualizacao)"
        $linhas += switch ($script:AtuEstado) {
            'atualizar'  { "Faria:    powershell -File '$($L.Worker)' -Atualizar aplicar (oculto; o botão JOGAR fica travado). Pelo resultado: aplicada = reabre pelo $(Join-Path $L.Raiz 'launcher.cmd') e fecha esta janela (a nova mostra 'atualizado agora de N para M'); adiada / pelo_agente = mostra a frase do kit e segue normal; recusada = mostra o motivo." }
            'aviso'      { 'Faria:    nada agora (não corta a medição); mostra a frase do kit e segue normal.' }
            'atualizado' { 'Faria:    nada.' }
            default      { 'Faria:    nada; mostra o motivo, discreto, e segue com a versão atual.' }
        }
        return $linhas -join "`r`n"
    }
    if ($o.Modo -eq 'preparar') {
        if ($L.Tipo -ne 'local') {
            $e = Get-Preparo '' ''
            $linhas += "Estado:   $(Get-TextoPreparo $e)"
            if (-not $L.TemPreparar -or -not $e.Pode) { return $linhas -join "`r`n" }
            $linhas += "Botão:    powershell -File '$($L.Worker)' -PrepararJogo iniciar   (oculto; 0 começou, 3 sem pastas, 4 medição/jogo, 5 já rodando)"
            $linhas += "Pausar:   powershell -File '$($L.Worker)' -PrepararJogo pausar"
            $linhas += "Janela:   acompanha '-PrepararJogo estado' a cada ~2 s (etapa, feitos/total, tempo); o launcher não roda o exe nem mexe no cache do kit"
            $linhas += "Etapas:   shaders$(if ($e.Historico) {' + warm --used (há histórico)'} else {' (warm só quando houver partidas)'}); exe $($e.Nome) $(if ($e.Sha) {$e.Sha.Substring(0, [Math]::Min(16, $e.Sha.Length)) + '…'})"
            return $linhas -join "`r`n"
        }
        $c = Get-Chamada $o; $e = Get-Preparo $c.Exe $c.Build
        $linhas += "Exe:      $($c.Exe)  ($($c.Build); SHA-256 $(if ($e.Sha) {$e.Sha.Substring(0, 16) + '…'} else {'?'}))"
        $linhas += "Estado:   $(Get-TextoPreparo $e)"
        if (-not $e.Pode) { return $linhas -join "`r`n" }
        $linhas += "Cache:    $($L.CacheDir)   (histórico de partidas: $(if ($e.Historico) {'sim'} else {'não'}))"
        $linhas += "Trinco:   pega $($L.Trinco) antes (só se livre e sem victory.exe vivo); solta ao terminar ou pausar"
        $linhas += 'Ambiente: só VICTORY_CACHE_DIR e VICTORY_GAME_DIR (nenhuma VICTORY_* herdada); prioridade abaixo do normal'
        $n = 1
        foreach ($et in Get-PlanoPreparo $e) {
            $linhas += "Etapa ${n}:  & '$($c.Exe)' $((Get-ArgsEtapa $et) -join ' ')   $(if ($et -eq 'shaders') {"(traduz ~$($e.TotalShaders) shaders; ~2 min aqui)"} else {'(pipelines que partidas anteriores usaram)'})"; $n++
        }
        if (-not $e.Historico) { $linhas += 'Pula:     warm --used (o cache ainda não tem partidas; fica para depois de jogar)' }
        $linhas += "Marca:    $ArqPreparado  (sha do exe + cache; exe novo = preparar de novo)"
        $linhas += 'Pausar:   encerra o processo (e os filhos) e solta o trinco; Continuar roda a etapa de novo, pulando o que o cache já tem'
        return $linhas -join "`r`n"
    }
    if ($o.Modo -eq 'ajudar') {
        $e = Get-EstadoAjuda
        if (-not $e.Disponivel) { $linhas += "Indisponível: $($e.Porque)."; return $linhas -join "`r`n" }
        $linhas += "Estado:   $($e.Texto)$(if ($e.Erro) {" (último erro: $($e.Erro))"})"
        $acao = if ($Ajuda) { $Ajuda } else { $e.Acao }
        if ($acao -eq 'entrar' -and $e.Novo) {
            $linhas += "Classe:   este PC ainda não participa (sem token). 'Entrar na fila' abre a tela '$TxtAbertoTitulo' com [Participar] [Tenho um convite] [Agora não]."
            $linhas += ($TxtAberto -split "`r`n" | Where-Object { $_ } | ForEach-Object { "  | $_" })
            $acao = 'participar'
        }
        switch ($acao) {
            'participar'  {
                if (-not $L.TemAbrir) { $linhas += 'Participar: este kit não tem o modo sem convite (precisa do kit 18).'; break }
                $linhas += "Pastas:   $(if ($e.Pastas) {'jogo e trabalho já configurados no kit'} else {'faltam: a janela pede a pasta do jogo antes (trabalho = padrão do kit)'})"
                $pj = if ($Jogo) { $Jogo } elseif ($e.Pastas) { '' } else { '<pasta escolhida na janela>' }
                if ($Jogo -and -not (Test-Path -LiteralPath (Join-Path $Jogo $JogoExe))) { $linhas += "Participar: recusado antes de chamar o kit: '$Jogo' não tem o $JogoExe."; break }
                $linhas += "Participar: powershell -File '$($L.Worker)' -Agente abrir$(if ($pj) {" -Jogo '$pj'"})   (oculto; $(if ($pj) {"o launcher confere o $JogoExe na pasta; "})sem -Trabalho = padrão do kit)"
                $linhas += 'Resultado: saída 0 = na fila; 3 = falta a pasta do jogo; 4 = inscrições sem convite fechadas; 5 = lista de espera (o kit tenta de novo a cada 30 min)'
                $linhas += "Convite:  botão 'Tenho um convite' = Start-Process '$($L.CmdIniciar)'"
            }
            'convite'     { $linhas += "Convite:  Start-Process '$($L.CmdIniciar)'   (console do kit: pastas e convite)" }
            'entrar'      { if (-not $e.Configurado) { $linhas += "Entrar:   Start-Process '$($L.CmdIniciar)'   (primeira configuração no console do kit)" }
                            else { $linhas += "Entrar:   powershell -File '$($L.Worker)' -Agente ligar   (o kit abre o agente minimizado, igual ao iniciar.cmd)" } }
            'sair'        { $linhas += "Sair:     powershell -File '$($L.Worker)' -Agente desligar   (limpo: $(if ($e.Medindo) {'termina a medição atual, envia o resultado e sai sozinho'} else {'sai em ~1 s'}))" }
            'continuar'   { $linhas += "Continuar: powershell -File '$($L.Worker)' -Agente ligar   (cancela a saída; segue na fila)" }
            'parar-agora' { $linhas += "Parar agora: powershell -File '$($L.Worker)' -Agente parar-agora   (só com confirmação: fecha o jogo, a medição em andamento é descartada e a tarefa volta para a fila)" }
            default       { $linhas += 'Botão:    aguardando o kit terminar de parar' }
        }
        if ($e.PodePararAgora -and $acao -ne 'parar-agora') { $linhas += "Também:   botão 'Parar agora' = -Agente parar-agora (com confirmação; descarta a medição em andamento)" }
        return $linhas -join "`r`n"
    }
    if ($o.Modo -eq 'multiplayer') {
        $bot = $L.Tipo -eq 'local' -and $o.MpModo -eq 'bot'
        $f = Get-MpFalta $(if ($bot) { 'bot' } else { 'online' }); if ($f) { $linhas += "Indisponível: $f."; return $linhas -join "`r`n" }
        if ($o.Nome -notmatch $RegexNome) { $linhas += "Nome inválido: '$($o.Nome)' (1 a 24 letras sem acento, números, espaço, _ ou -)."; return $linhas -join "`r`n" }
        $linhas += "Nome:     $($o.Nome)"
        if ($L.Tipo -eq 'local') { $linhas += "Como:     $(if ($bot) {"testar neste PC com bot ($(Get-TextoBot $o.MpBot)), multiplayer v2"} else {"online, $(if (Test-OnlineV2) {'v2 (servidor do arquivo MpServidorV2)'} else {'v1 (relay; ainda não há servidor v2)'})"})" }
        $linhas += "Aviso:    $(if ($bot) {$TxtRedeMpBot} else {$TxtRedeMp})"
    }
    if ($L.Tipo -eq 'kit') {
        $ko = Test-KitOpcoes
        $linhas += "Abre:     powershell -NoProfile -ExecutionPolicy Bypass -File '$($L.Worker)' -Jogar$(if ($o.Modo -eq 'multiplayer') {" -Online -NomeOnline '$($o.Nome)'"})$(if ($ko) {' ' + ((Get-ArgsOpcoesKit $o) -join ' ')})   (janela de console do kit)"
        if ($ko) {
            $k = Get-OpcoesKit
            $linhas += "Versão:   $($k.exe) (vem do servidor do kit, conferida por hash e assinatura); opções escolhidas aqui, validadas de novo pelo kit"
            $linhas += "Aceita:   console $(@($k.aceita.console) -join '/'); imagem $(@($k.aceita.upscaling) -join '/'); RT $(if ($k.aceita.rt) {'sim'} else {'não'}); FG $(if ($k.aceita.fg) {'sim'} else {'não'}); mouse e teclado $(if ($k.aceita.mnk) {'sim'} else {'não'})"
            foreach ($n in $r.Notas) { $linhas += "Ajuste:   $n" }
        } else { $linhas += 'Versão/opções: as marcadas para jogar no servidor do kit (/api/jogavel), conferidas por hash e assinatura.' }
        $av = Get-AvisoHdd; if ($av) { $linhas += "Aviso:    $av" }
        $linhas += "Rede:     $TxtKitServidor"
        return $linhas -join "`r`n"
    }
    $c = Get-Chamada $o
    $linhas += @("Exe:      $($c.Exe)", "Build:    $($c.Build)", "Console:  $($c.Console)", "Som:      $(if ($c.ComSom) {'ligado (-ComSom)'} else {'mudo'})")
    $linhas += "Comando:  & $($L.Testar) -SemTeclas$(if ($c.ComSom) {' -ComSom'}) -Segundos 14400 -Nome 'jogo-usuario-launcher' -Console '$($c.Console)' -Exe '$($c.Exe)' -Extra `$z -Print @()"
    if ($o.Modo -eq 'multiplayer') {
        $linhas += "Depois:   quando o victory.exe carregar a imagem do jogo (oculto, registro em $($L.MpLog)):"
        if ($o.MpModo -eq 'bot') {
            $linhas += "          & '$($L.MpScriptBot)' -Nome '$($o.Nome)'$(((Get-ArgsBot $o.MpBot) | ForEach-Object { " $_" }) -join '') -Parar '<arquivo de parada>' -EsperaPos 600"
            $linhas += '          (servidor v2 e bot locais; o bot entra quando o cliente informar a sua posição; segredo temporário lido e apagado pelo próprio script)'
            $linhas += 'Fim:      ao fechar o jogo, o launcher cria o arquivo de parada e o script encerra: g6mp-ghost.off, bot, servidor e segredo temporário'
        } else {
            $linhas += "          & '$($L.MpScript)' -Nome '$($o.Nome)'$(if (Test-OnlineV2) {' -Protocolo 2'})   (segredo e endereço lidos pelo próprio script)"
        }
    }
    foreach ($n in $r.Notas) { $linhas += "Ajuste:   $n" }
    $av = Get-AvisoHdd; if ($av) { $linhas += "Aviso:    $av" }
    $linhas += "Variáveis ($($c.Extra.Count)):"
    $linhas += ($c.Extra.Keys | Sort-Object | ForEach-Object { "  $_=$($c.Extra[$_])" })
    $linhas -join "`r`n"
}

# ================================================================ trinco (layout local)
function Get-Executor {
    @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like '*launcher.ps1*-Executar*' -and $_.ProcessId -ne $PID })
}
# Trinco que este launcher deixou para trás (janela fechada no X): sem jogo e sem executor vivos, é nosso e pode sair.
function Clear-TrincoVelho {
    $t = Get-Content $L.Trinco -Raw -ErrorAction SilentlyContinue
    if ($t -like "$Marca*" -and -not (Get-Process victory -ErrorAction SilentlyContinue) -and -not (Get-Executor)) { Remove-Item $L.Trinco -ErrorAction SilentlyContinue }
}
# Devolve '' se pegou o trinco (com o token dentro), senão o motivo.
function Lock-Placa($tok) {
    Clear-TrincoVelho
    if (Get-Process victory -ErrorAction SilentlyContinue) { return 'O jogo (victory.exe) já está aberto — pode ser você jogando ou um teste de outra sessão. Feche-o ou espere terminar.' }
    if (Test-Path $L.Trinco) { return "A placa está reservada por outro teste:`r`n$((Get-Content $L.Trinco -Raw -ErrorAction SilentlyContinue).Trim())`r`nEspere terminar e tente de novo." }
    try { New-Item -ItemType File $L.Trinco -Value "$Marca desde $(Get-Date -Format 'dd/MM HH:mm') [$tok]" -ErrorAction Stop | Out-Null; return '' }
    catch { return 'Outra sessão reservou a placa agora mesmo. Tente de novo em instantes.' }
}
function Test-TrincoMeu($tok) { $t = Get-Content $L.Trinco -Raw -ErrorAction SilentlyContinue; [bool]($t -and $t.StartsWith($Marca) -and $t.Contains("[$tok]")) }   # Contains: '[' é curinga no -like
function Unlock-Placa($tok) { if (Test-TrincoMeu $tok) { Remove-Item $L.Trinco -ErrorAction SilentlyContinue } }

# ================================================================ download de componente (só depois do aceite na janela)
# Devolve '' se iniciou (o relógio da janela acompanha $script:Baixando), senão a mensagem.
function Start-Baixar([string]$id) {
    if ($script:Baixando) { return 'Já tem um download em andamento; espere ele terminar.' }
    $script:PacCache = $null; $e = (Get-EstadoPacotes)[$id]
    if ($e.Aplica) { return "Não se aplica a esta placa: $($e.Aplica)." }
    if (-not $e.Pode) { return "Indisponível: $($e.Porque)." }
    $log = Join-Path $env:TEMP "launcher-baixar-$id.log"; Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
    if ($L.Tipo -eq 'kit') { $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($L.Worker)`"", '-Baixar', $id, '-AceitoLicenca') }
    else {
        $scr = if ($id -eq 'streamline') { $L.BaixarStreamline } else { $L.BaixarFidelityFX }
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$scr`"", '-Destino', "`"$($e.Destino)`"")
    }
    try { $p = Start-Process powershell.exe -WindowStyle Hidden -WorkingDirectory $env:TEMP -ArgumentList $a -RedirectStandardOutput $log -PassThru -ErrorAction Stop }
    catch { return "Falhou ao iniciar o download: $($_.Exception.Message)" }
    try { [void]$p.Handle } catch {}   # sem guardar o Handle o PS 5.1 perde o ExitCode
    $script:Baixando = [pscustomobject]@{ Id = $id; Proc = $p; Log = $log; Destino = $e.Destino }
    ''
}
# Chamado quando o processo do download termina. Devolve a mensagem final (ok ou o erro).
function Complete-Baixar {
    $b = $script:Baixando; $script:Baixando = $null; $script:PacCache = $null
    Request-OpcoesKit   # um componente novo pode liberar DLSS/FG: o kit refaz a lista de opções
    $pac = $Pacotes[$b.Id]; $c = $b.Proc.ExitCode
    $oem = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
    $ult = ''; try { $ult = @([IO.File]::ReadAllLines($b.Log, $oem) | Where-Object { $_.Trim() }) | Select-Object -Last 1 } catch {}
    Remove-Item -LiteralPath $b.Log -ErrorAction SilentlyContinue
    if ($c -eq 0) {
        $e = (Get-EstadoPacotes)[$b.Id]
        if ($e.Estado -eq 'ok') { return "$($pac.Nome) $($pac.Versao) instalado e conferido." }
        return "O download terminou, mas a conferência do launcher não passou ($($e.Estado)). Tente de novo."
    }
    if ($L.Tipo -eq 'local') {
        # O script já apaga a pasta bin quando algo não bate; aqui some também o zip que possa ter ficado pela metade.
        Get-ChildItem -LiteralPath $b.Destino -Filter 'streamline-sdk-*.zip' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
        $bin = Join-Path $b.Destino 'bin'; if ((Test-Path -LiteralPath $bin) -and (Get-EstadoPacotes)[$b.Id].Estado -ne 'ok') { Remove-Item -LiteralPath $bin -Recurse -Force -ErrorAction SilentlyContinue; $script:PacCache = $null }
    }
    switch ($c) {
        2 { 'O kit ainda não tem pasta de trabalho: entre na fila de testes uma vez (ou abra o iniciar.cmd) e tente de novo.' }
        default { "Não deu certo, e nada ficou instalado.`r`n$(if ($ult) {$ult} else {"(código $c)"})" }
    }
}

# ================================================================ ações
# Devolve '' se iniciou, senão a mensagem para a pessoa.
function Start-Acao($o) {
    if ($o.Modo -eq 'ajudar') {
        $e = Get-EstadoAjuda
        if (-not $e.Disponivel) { return "Indisponível: $($e.Porque)." }
        if ($o.PararAgora) { if (-not $e.PodePararAgora) { return 'Não há medição para parar agora.' }; $acao = 'parar-agora' }
        elseif ($o.Participar -eq 'convite') { Start-Process -FilePath $L.CmdIniciar -WorkingDirectory $L.Raiz | Out-Null; return '' }
        elseif ($o.Participar -eq 'aberto') {
            # Kit 18: inscreve este PC sem convite e liga o agente. Roda oculto; o relógio da janela lê o código de saída.
            if (-not $L.TemAbrir) { return 'Este kit não tem a entrada sem convite. Use um convite (iniciar.cmd).' }
            $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($L.Worker)`"", '-Agente', 'abrir')
            if ($o.Jogo) {
                if (-not (Test-Path -LiteralPath (Join-Path $o.Jogo $JogoExe))) { return "Essa pasta não tem o ${JogoExe}:`r`n$($o.Jogo)`r`nEscolha a pasta onde o jogo está instalado." }
                $pj = $o.Jogo; if ($pj.EndsWith('\')) { $pj += '.' }   # "C:\" antes da aspas escaparia a aspas
                $a += @('-Jogo', "`"$pj`"")
            }
            $script:ProcAbrir = Start-Process powershell.exe -WindowStyle Hidden -WorkingDirectory $L.Raiz -ArgumentList $a -PassThru
            try { [void]$script:ProcAbrir.Handle } catch {}   # sem guardar o Handle o PS 5.1 perde o ExitCode
            return ''
        }
        else {
            if ($e.Acao -eq 'entrar' -and -not $e.Configurado) { Start-Process -FilePath $L.CmdIniciar -WorkingDirectory $L.Raiz | Out-Null; return '' }   # primeira configuração no console
            $acao = switch ($e.Acao) { 'entrar' { 'ligar' } 'continuar' { 'ligar' } 'sair' { 'desligar' } default { '' } }
            if (-not $acao) { return 'O kit está terminando de parar; espere alguns segundos.' }
        }
        Start-Process powershell.exe -WindowStyle Hidden -WorkingDirectory $L.Raiz -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($L.Worker)`"", '-Agente', $acao) | Out-Null
        return ''
    }
    if ($o.Modo -eq 'multiplayer') {
        $f = Get-MpFalta $(if ($L.Tipo -eq 'local' -and $o.MpModo -eq 'bot') { 'bot' } else { 'online' }); if ($f) { return "Multiplayer indisponível: $f." }
        if ($o.Nome -notmatch $RegexNome) { return 'Escolha um nome de 1 a 24 caracteres: letras sem acento, números, espaço, _ ou -.' }
    }
    if ($L.Tipo -eq 'kit') {
        # O worker confere se o jogo já está aberto e espera a medição em curso; a janela de console dele mostra o progresso.
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($L.Worker)`"", '-Jogar')
        if ($o.Modo -eq 'multiplayer') { $a += @('-Online', '-NomeOnline', "`"$($o.Nome)`"") }
        if (Test-KitOpcoes) { $a += Get-ArgsOpcoesKit $o }
        Start-Process powershell.exe -WorkingDirectory $L.Raiz -ArgumentList $a | Out-Null
        return ''
    }
    $c = Get-Chamada $o
    if (-not (Test-Path $c.Exe)) { return "Não achei o jogo em:`r`n$($c.Exe)" }
    $tok = [guid]::NewGuid().ToString('N').Substring(0, 8)
    $m = Lock-Placa $tok; if ($m) { return $m }
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Executar', '-Token', $tok)
    foreach ($k in $Padrao.Keys) { if ($k -ne 'Nome') { $a += @("-$k", $o[$k]) } }
    if ($o.Modo -eq 'multiplayer') { $a += @('-Nome', "`"$($o.Nome)`"") }
    try { Start-Process powershell.exe -ArgumentList $a -WindowStyle Minimized -ErrorAction Stop | Out-Null }
    catch { Unlock-Placa $tok; return "Falhou ao abrir: $($_.Exception.Message)" }
    ''
}

# ================================================================ linha de comando
$script:SemPrefs = -not (Test-Path -LiteralPath $L.Prefs)   # kit: sem preferências salvas, começa pelo padrao do -JogarOpcoes
$entrada = Read-Prefs
foreach ($k in $Padrao.Keys) { if ($PSBoundParameters.ContainsKey($k)) { $entrada[$k] = [string]$PSBoundParameters[$k] } }

if ($Simular) {
    $r = Resolve-Opcoes $entrada
    "Placa:    $($script:Placa.Nome) (RTX: $($script:Placa.Rtx), RTX 40/50: $($script:Placa.Rtx4050), HAGS: $(if ($script:Placa.Hags) {$script:Placa.Hags} else {'não informado'}))"
    Format-Simulacao $r
    return
}

if ($Preparar) {
    # "Preparar o jogo" no console (o mesmo da janela). Sai 0 = preparado; 1 = falhou; 2 = placa ocupada; 3 = indisponível.
    if ($L.Tipo -ne 'local') { "No kit, quem prepara é o próprio kit$(if ($L.TemPreparar) {": worker.ps1 -PrepararJogo iniciar"})."; exit 3 }
    $r = Resolve-Opcoes $entrada; $c = Get-Chamada $r.Opcoes; $e = Get-Preparo $c.Exe $c.Build
    "Preparar $($e.Nome) ($($e.Exe)), cache $($L.CacheDir)"
    if (-not $e.Pode) { "Indisponível: $($e.Porque)."; exit 3 }
    $tok = [guid]::NewGuid().ToString('N').Substring(0, 8)
    $m = Lock-Placa $tok; if ($m) { $m; exit 2 }
    $j = $null; $res = @{}; $cod = 0
    try {
        foreach ($et in Get-PlanoPreparo $e) {
            $j = Start-Etapa $e $et
            while (-not $j.Proc.HasExited) { Start-Sleep -Seconds 2; $p = Read-Etapa $j $e; Write-Host -NoNewline ("`r{0}: {1} de {2}, {3} s {4}          " -f $et, $p.Feitos, $p.Total, $p.Seg, (Format-Eta $p)) }
            Start-Sleep -Milliseconds 300; $p = Read-Etapa $j $e; ''
            if (-not (Test-EtapaOk $p)) { "$et falhou (código $($p.Codigo)): $($p.Ultima)"; $cod = 1; break }
            "${et}: $($p.Resumo)"; $res[$et] = $p
        }
        if ($cod -eq 0) {
            if ($LimiteWarm -gt 0) { 'Teste com -LimiteWarm: não marquei como preparado.' }
            else { Add-Preparado $e $res; "Preparado: $($e.Nome) (exe $($e.Sha.Substring(0, 16))…)" }
        }
    } finally { Stop-Etapa $j; Unlock-Placa $tok }
    exit $cod
}

if ($InjetarMp) {
    # Multiplayer local: espera o jogo DESTE launcher carregar a imagem (mesma regra do kit) e chama o script do multiplayer.
    function Write-Mp($t) { Add-Content -LiteralPath $L.MpLog -Value "$(Get-Date -Format 'dd/MM HH:mm:ss') $t" -Encoding UTF8 }
    Write-Mp "esperando o jogo carregar para entrar como '$Nome'"
    $ate = (Get-Date).AddMinutes(10)
    while ((Get-Date) -lt $ate -and (Test-TrincoMeu $Token)) {
        $q = Get-Process victory -ErrorAction SilentlyContinue | Select-Object -First 1
        $ok = $false; if ($q) { try { $ok = [bool](@($q.Modules) | Where-Object { $_.ModuleName -like 'victory-image*' }) } catch {} }
        if ($ok) {
            try {
                if ($MpModo -eq 'bot') {
                    # teste v2 neste PC: servidor e bot locais; o script fica rodando até o arquivo de parada (o jogo fechou)
                    $ab = Get-ArgsBot $MpBot
                    Write-Mp "teste com bot ($(Get-TextoBot $MpBot)): $($L.MpScriptBot) $($ab -join ' ')"
                    # injeta ainda no carregamento: espera até 10 min o cliente informar a posição (= já no mundo) antes do bot
                    & $L.MpScriptBot -Nome $Nome @ab -Parar $PararMp -EsperaPos 600 *>&1 | ForEach-Object { Write-Mp $_ }
                } elseif (Test-OnlineV2) { Write-Mp 'online v2'; & $L.MpScript -Nome $Nome -Protocolo 2 *>&1 | ForEach-Object { Write-Mp $_ } }
                else { Write-Mp 'online v1 (relay)'; & $L.MpScript -Nome $Nome *>&1 | ForEach-Object { Write-Mp $_ } }
            } catch { Write-Mp "falhou: $($_.Exception.Message)" }
            return
        }
        Start-Sleep -Seconds 2
    }
    Write-Mp 'o jogo não carregou em 10 minutos (ou fechou); multiplayer não entrou nesta sessão.'
    return
}

if ($Executar) {
    $Host.UI.RawUI.WindowTitle = 'GTA VI (victory) — deixe esta janela aberta enquanto joga'
    $r = Resolve-Opcoes $entrada; $c = Get-Chamada $r.Opcoes
    if (-not $Token) { $Token = [guid]::NewGuid().ToString('N').Substring(0, 8); $m = Lock-Placa $Token; if ($m) { $m; Read-Host 'Enter para fechar'; return } }
    $inicio = Get-Date
    try {
        if (Get-Process victory -ErrorAction SilentlyContinue) { 'Outro victory.exe abriu agora: não abro por cima.'; Read-Host 'Enter para fechar'; return }
        Format-Simulacao $r
        ''
        $pararMp = ''
        if ($r.Opcoes.Modo -eq 'multiplayer') {
            $pararMp = Join-Path $env:TEMP "launcher-mp-parar-$Token.txt"; Remove-Item -LiteralPath $pararMp -ErrorAction SilentlyContinue
            Start-Process powershell.exe -WindowStyle Hidden -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-InjetarMp', '-Token', $Token,
                '-Nome', "`"$($r.Opcoes.Nome)`"", '-MpModo', $r.Opcoes.MpModo, '-MpBot', $r.Opcoes.MpBot, '-PararMp', "`"$pararMp`"") | Out-Null
            "Multiplayer ($(if ($r.Opcoes.MpModo -eq 'bot') {"teste neste PC com bot $(Get-TextoBot $r.Opcoes.MpBot)"} else {'online'})): entra sozinho quando o jogo carregar (registro em $($L.MpLog))."
        }
        $p = @{ SemTeclas = $true; ComSom = $c.ComSom; Segundos = 14400; Nome = 'jogo-usuario-launcher'; Console = $c.Console; Exe = $c.Exe; Extra = $c.Extra; Print = @() }
        & $L.Testar @p
    } finally {
        if ($pararMp) { try { Set-Content -LiteralPath $pararMp -Value (Get-Date -Format s) } catch {} }   # o jogo fechou: encerra o teste com bot (servidor, bot, cliente)
        Unlock-Placa $Token
    }
    if (((Get-Date) - $inicio).TotalSeconds -lt 90) { ''; 'O jogo fechou rápido demais — veja as mensagens acima.'; Read-Host 'Enter para fechar' }
    return
}

# ================================================================ janela
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$script:NaJanela = $true   # daqui em diante o -JogarOpcoes do kit roda em segundo plano
Request-OpcoesKit
if ($L.Tipo -eq 'kit') { $script:AtuAgora = Read-AtualizadoAgora }   # reaberta depois de um "aplicada"?
Request-Atualizacao; Start-AplicarAtualizacao   # kit 21: procura atualização ao abrir (em segundo plano)
$script:ExeMudou = Test-ExeMudouDesdeUltima      # PC local: o exe mudou desde a última abertura?
$cinza = [System.Drawing.Color]::FromArgb(110, 110, 110)
$f = New-Object System.Windows.Forms.Form
$f.Text = 'GTA VI — victory'; $f.Font = New-Object System.Drawing.Font('Segoe UI', 10); $f.AutoScaleMode = 'Dpi'
$f.ClientSize = New-Object System.Drawing.Size(600, 848); $f.FormBorderStyle = 'FixedSingle'; $f.MaximizeBox = $false; $f.StartPosition = 'CenterScreen'

function New-Ctl($tipo, $pai, $x, $y, $w, $h, $texto) {
    $c = New-Object "System.Windows.Forms.$tipo"; $c.Location = New-Object System.Drawing.Point($x, $y)
    $c.Size = New-Object System.Drawing.Size($w, $h); if ($null -ne $texto) { $c.Text = $texto }; $pai.Controls.Add($c); $c
}
function New-Dica($pai, $x, $y, $w, $h = 20) { $d = New-Ctl Label $pai $x $y $w $h ''; $d.ForeColor = $cinza; $d.Font = New-Object System.Drawing.Font('Segoe UI', 8.5); $d }

$tit = New-Ctl Label $f 16 8 560 34 'GTA VI — victory'; $tit.Font = New-Object System.Drawing.Font('Segoe UI', 16, [System.Drawing.FontStyle]::Bold)
$lPlaca = New-Ctl Label $f 16 44 570 40 ''; $lPlaca.ForeColor = $cinza
$s0 = Get-Suporte
# Linha do topo: no kit, a versão e o estado da atualização; no PC local, a versão do jogo (exe único) e o suporte.
function Update-LinhaTopo {
    $lPlaca.AutoEllipsis = $true
    if ($L.Tipo -eq 'kit') { $lPlaca.Text = "Placa de vídeo: $($script:Placa.Nome)`r`n$(Get-TextoAtualizacao)"; if ($tt) { $tt.SetToolTip($lPlaca, $lPlaca.Text) }; return }
    $exeV = if ($L.ExeUnico) { $L.ExeUnico } else { $L.ExeJogavel }; $nomeV = if ($L.ExeUnico) { $L.NomeUnico } else { $L.NomeJogavel }
    $shaV = Get-ShaExe $exeV
    $lPlaca.Text = "Placa de vídeo: $($script:Placa.Nome)  ·  Versão do jogo: $nomeV$(if ($shaV) {" ($($shaV.Substring(0, 8)))"})`r`n" +   # o "mudou desde a última abertura" fica na linha do Preparar
                   "DLSS: $(if ($s0.Dlss) {'disponível'} else {'não — ' + $s0.DlssPorque})  ·  Geração de quadros: $(if ($s0.Fg) {$s0.FgTipo} else {'não — ' + $s0.FgPorque})"
}
Update-LinhaTopo

$tabs = New-Ctl TabControl $f 10 88 580 584 $null
$tJ = New-Object System.Windows.Forms.TabPage 'Jogar'; $tA = New-Object System.Windows.Forms.TabPage 'Entrar na fila de testes'; $tM = New-Object System.Windows.Forms.TabPage 'Multiplayer'
$tCo = New-Object System.Windows.Forms.TabPage 'Componentes opcionais'
$tabs.TabPages.AddRange(@($tJ, $tA, $tM, $tCo)); foreach ($t in $tJ, $tA, $tM, $tCo) { $t.UseVisualStyleBackColor = $true }
# Dica que vira link para a aba Componentes opcionais quando o texto fala dela.
function New-DicaLink($pai, $x, $y, $w, $h = 20) {
    $d = New-Ctl LinkLabel $pai $x $y $w $h ''; $d.ForeColor = $cinza; $d.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
    $d.Add_LinkClicked({ $tabs.SelectedTab = $tCo }); $d
}
function Set-DicaLink($d, [string]$t) {
    $d.Text = $t; $i = $t.IndexOf('Componentes opcionais')
    if ($i -ge 0) { $d.LinkArea = New-Object System.Windows.Forms.LinkArea($i, 21) } else { $d.LinkArea = New-Object System.Windows.Forms.LinkArea(0, 0) }
}

# ---- aba Jogar (opções; valem também para o multiplayer no PC local)
$painel = New-Object System.Windows.Forms.Panel; $painel.Location = New-Object System.Drawing.Point(0, 0); $painel.Size = New-Object System.Drawing.Size(572, 552); $tJ.Controls.Add($painel)
$dKit = New-Dica $painel 8 4 556 34
# Linha do "Preparar o jogo" (só PC local): estado da marca por hash do exe + link que abre a janela de preparo.
$dPrep = New-Ctl LinkLabel $painel 8 $(if ($L.Tipo -eq 'kit') { 214 } else { 2 }) 556 34 ''; $dPrep.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
$dPrep.Visible = $L.Tipo -eq 'local' -or $L.TemPreparar   # no kit fica abaixo do texto "Versão para jogar…"
$dPrep.Add_LinkClicked({ Show-Preparar })
$dKit.Visible = $L.Tipo -eq 'kit'; $dPrep.BringToFront()
$gC = New-Ctl GroupBox $painel 4 36 562 150 'Console e controles'
$rS = New-Ctl RadioButton $gC 12 22 250 24 'Xbox Series S — mais leve'
$rX = New-Ctl RadioButton $gC 280 22 270 24 'Xbox Series X — mais pesado'
$cMnk = New-Ctl CheckBox $gC 12 48 540 24 'Mouse e teclado'
# velocidade da câmera do mouse (linha Sensitivity do arquivo de teclas) + editar teclas + restaurar padrão
$lSens = New-Ctl Label $gC 12 79 146 20 'Velocidade da câmera:'; $lSens.Font = New-Object System.Drawing.Font('Segoe UI', 9)
$tbSens = New-Object System.Windows.Forms.TrackBar; $tbSens.AutoSize = $false; $tbSens.Location = New-Object System.Drawing.Point(152, 76); $tbSens.Size = New-Object System.Drawing.Size(150, 26)
$tbSens.BackColor = [System.Drawing.Color]::FromArgb(249, 249, 249)   # o fundo da aba (estilo visual); a TrackBar não é transparente
$tbSens.Minimum = [int][Math]::Round($SensMin / $SensPasso); $tbSens.Maximum = [int][Math]::Round($SensMax / $SensPasso); $tbSens.TickStyle = 'None'; $tbSens.SmallChange = 1; $tbSens.LargeChange = 4; $gC.Controls.Add($tbSens)
$lSensV = New-Ctl Label $gC 304 79 44 20 ''; $lSensV.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$bTec = New-Ctl Button $gC 350 75 92 26 'Editar teclas'; $bTec.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
$bSensP = New-Ctl Button $gC 444 75 112 26 'Restaurar padrão'; $bSensP.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
$dSens = New-Dica $gC 12 104 540; $dSens.AutoEllipsis = $true   # texto longo (carro + menus): corta e mostra inteiro na dica do mouse
$dPerfil = New-Dica $gC 12 124 540
$gI = New-Ctl GroupBox $painel 4 190 562 144 'Imagem'
$rPr = New-Ctl RadioButton $gI 12 22 270 24 'Escala própria 2/3 (recomendado)'
$rCh = New-Ctl RadioButton $gI 12 48 270 24 'Resolução cheia (mais nítido)'
$rQ  = New-Ctl RadioButton $gI 290 22 262 24 'DLSS Qualidade (NVIDIA)'
$rB  = New-Ctl RadioButton $gI 290 48 262 24 'DLSS Equilibrado'
$rD  = New-Ctl RadioButton $gI 290 74 262 24 'DLSS Desempenho (mais fps)'
$dDlss = New-DicaLink $gI 12 98 540
$cRT = New-Ctl CheckBox $gI 12 116 540 24 'Ray tracing — reflexos e luz mais realistas (bem mais pesado)'
$gF = New-Ctl GroupBox $painel 4 338 562 100 'Geração de quadros'
$cFG = New-Ctl CheckBox $gF 12 22 540 24 'Gerar quadros 2x — imagem mais fluida (o controle segue no fps real)'
$cFD = New-Ctl CheckBox $gF 32 48 520 24 'Mostrar no título da janela o fps real × o fps gerado'
$dFG = New-DicaLink $gF 32 70 520 28
$gV = New-Ctl GroupBox $painel 4 442 562 108 'Versão do jogo e outros'
$rJ  = New-Ctl RadioButton $gV 12 22 540 24 $(if ($L.ExeUnico) { "Versão única ($($L.NomeUnico)) — todas as opções no mesmo jogo" } else { "Jogável ($($L.NomeJogavel)) — a mais testada" })
$rDl = New-Ctl RadioButton $gV 12 48 540 24 $(if ($L.Tipo -eq 'kit') { 'Com DLSS — experimental' } elseif ($L.ExeUnico) { 'Com DLSS: não precisa, a versão única já tem' } else { "Com DLSS ($(if ($script:Dlss) {$script:Dlss.Nome} else {'não encontrada'})) — experimental; escolher DLSS troca sozinho" })
$cCh = New-Ctl CheckBox $gV 12 76 270 24 'Chão alternativo (experimental)'
$cCh.ForeColor = [System.Drawing.Color]::FromArgb(170, 60, 0)
$cSom = New-Ctl CheckBox $gV 290 76 260 24 'Som ligado'

# ---- aba Ajudar
$lAjApo = New-Ctl Label $tA 10 10 552 24 $TxtFilaApoio; $lAjApo.Font = New-Object System.Drawing.Font('Segoe UI', 10.5, [System.Drawing.FontStyle]::Bold)
$lAjTxt = New-Ctl Label $tA 10 38 552 80 $TxtAjuda
$lAjEnv = New-Ctl Label $tA 10 122 552 100 $TxtAjudaEnvio; $lAjEnv.ForeColor = $cinza
$bPa = New-Ctl Button $tA 10 440 260 34 'Parar agora (descarta a medição)'; $bPa.Visible = $false
$lAjKit = New-Ctl Label $tA 10 222 552 44 $TxtKitServidor; $lAjKit.ForeColor = $cinza
$lAjEst = New-Ctl Label $tA 10 274 552 120 ''; $lAjEst.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)

# ---- aba Multiplayer
New-Ctl Label $tM 10 14 140 24 'Seu nome no jogo:' | Out-Null
$tNome = New-Ctl TextBox $tM 150 11 250 26 ''; $tNome.MaxLength = 24
$dNome = New-Dica $tM 150 40 400
$lMpAv = New-Ctl Label $tM 10 68 552 96 $TxtRedeMp; $lMpAv.ForeColor = [System.Drawing.Color]::FromArgb(170, 60, 0)
$lMpEx = New-Ctl Label $tM 10 170 552 64 'Experimental: o outro jogador aparece para você como o NPC mais próximo, deslizando até a posição recebida, sem animação própria. Os dois precisam estar jogando ao mesmo tempo.'
$lMpOp = New-Ctl Label $tM 10 240 552 60 ''; $lMpOp.ForeColor = $cinza
# PC local: como jogar o multiplayer (o kit não muda: lá é sempre o online do kit)
$gMp = New-Ctl GroupBox $tM 4 66 562 132 'Como jogar'
$rMpBot = New-Ctl RadioButton $gMp 12 22 540 24 'Testar neste PC (com bot): servidor e bot aqui mesmo, sem rede'
$rMpOnl = New-Ctl RadioButton $gMp 12 48 540 24 'Online (servidor do projeto)'
# as opções do bot num painel próprio: botões de opção do mesmo contêiner se excluem entre si
$pBot = New-Object System.Windows.Forms.Panel; $pBot.Location = New-Object System.Drawing.Point(28, 72); $pBot.Size = New-Object System.Drawing.Size(526, 28); $gMp.Controls.Add($pBot)
$lMpBot = New-Ctl Label $pBot 4 6 70 22 'O bot:'
$rBotPe = New-Ctl RadioButton $pBot 76 4 90 24 'a pé'
$rBotCarro = New-Ctl RadioButton $pBot 168 4 110 24 'de carro'
$rBotES = New-Ctl RadioButton $pBot 280 4 240 24 'entra e sai do carro'
$dMpBot = New-Dica $gMp 32 102 520
$gMp.Visible = $L.Tipo -eq 'local'
if ($L.Tipo -eq 'local') { $lMpAv.Top = 204; $lMpAv.Height = 80; $lMpEx.Top = 288; $lMpEx.Height = 56; $lMpOp.Top = 348; $lMpOp.Height = 40 }

# ---- aba Componentes opcionais
New-Ctl Label $tCo 10 8 552 78 'Peças dos fabricantes de placa de vídeo que o jogo usa para DLSS e geração de quadros. Elas não vêm com o projeto: cada PC baixa a sua cópia direto da conta oficial do fabricante, só quando você clica em Baixar e aceita a licença dele. A versão é fixa; o arquivo e a assinatura digital são conferidos e, se algo não bater, nada fica instalado.' | Out-Null
$CoUi = @{}
$yCo = 90
foreach ($pac in $Pacotes.Values) {
    $g = New-Ctl GroupBox $tCo 4 $yCo 562 168 "$($pac.Nome) — $($pac.Fabricante)"
    $ls = New-Ctl Label $g 12 24 538 40 $pac.Serve
    $li = New-Ctl Label $g 12 66 538 22 "Versão $($pac.Versao) · $($pac.Tamanho)"; $li.ForeColor = $cinza
    $le = New-Ctl Label $g 12 92 380 66 ''; $le.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)
    $bb = New-Ctl Button $g 404 112 146 40 'Baixar...'; $bb.Tag = $pac.Id
    $bb.Add_Click({ param($s, $ev) Invoke-BotaoBaixar $s.Tag })
    $CoUi[$pac.Id] = @{ Estado = $le; Botao = $bb }
    $yCo += 176
}
$lCoSt = New-Ctl Label $tCo 10 444 552 48 ''; $lCoSt.ForeColor = [System.Drawing.Color]::FromArgb(170, 60, 0)

# Tela de consentimento por pacote. Devolve $true só com "Li e aceito" marcado e Baixar clicado.
function Show-Licenca($pac, $e) {
    $d = New-Object System.Windows.Forms.Form; $d.Text = "Baixar $($pac.Nome)"; $d.Font = $f.Font; $d.AutoScaleMode = 'Dpi'
    $d.ClientSize = New-Object System.Drawing.Size(580, 430); $d.FormBorderStyle = 'FixedDialog'; $d.MaximizeBox = $false; $d.MinimizeBox = $false; $d.StartPosition = 'CenterParent'
    $t = New-Ctl Label $d 16 12 548 30 "Baixar componente da $($pac.Fabricante)"; $t.Font = New-Object System.Drawing.Font('Segoe UI', 13, [System.Drawing.FontStyle]::Bold)
    $txt = "Fabricante: $($pac.Fabricante)`r`nO que será baixado: $($pac.Nome), versão $($pac.Versao)`r`nTamanho: $($pac.Tamanho)`r`nDe onde: $($pac.Origem)`r`nPara onde: $($e.Destino)`r`n`r`n" +
           "Este componente é da $($pac.Fabricante) e vem com a licença dela. Quem aceita a licença é você, para o seu PC; o projeto não a aceita por você nem redistribui estes arquivos."
    New-Ctl Label $d 16 48 548 200 $txt | Out-Null
    $ll = New-Ctl LinkLabel $d 16 254 548 24 "Ler a licença: $($pac.Licenca)"
    $ll.LinkArea = New-Object System.Windows.Forms.LinkArea(15, $pac.Licenca.Length)
    $ll.Add_LinkClicked({ try { Start-Process $pac.LicencaUrl } catch {} }.GetNewClosure())
    $lu = New-Ctl Label $d 16 278 548 36 $pac.LicencaUrl; $lu.ForeColor = $cinza; $lu.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
    $ck = New-Ctl CheckBox $d 16 318 548 40 "Li e aceito a $($pac.Licenca)"
    $bOk = New-Ctl Button $d 16 372 200 44 'Baixar'; $bOk.Enabled = $false
    $bNo = New-Ctl Button $d 228 372 150 44 'Cancelar'
    $ck.Add_CheckedChanged({ $bOk.Enabled = $ck.Checked }.GetNewClosure())
    $bOk.Add_Click({ $d.DialogResult = 'OK'; $d.Close() }.GetNewClosure()); $bNo.Add_Click({ $d.Close() }.GetNewClosure())
    $d.CancelButton = $bNo
    ($d.ShowDialog($f) -eq 'OK') -and $ck.Checked
}
function Invoke-BotaoBaixar([string]$id) {
    $script:PacCache = $null; $e = (Get-EstadoPacotes)[$id]; $pac = $Pacotes[$id]
    if ($e.Aplica -or -not $e.Pode -or $script:Baixando) { Update-Janela $null; return }
    if (-not (Show-Licenca $pac $e)) { $lCoSt.Text = 'Nada foi baixado (licença não aceita).'; return }
    $m = Start-Baixar $id
    $lCoSt.Text = if ($m) { $m } else { "Baixando $($pac.Nome) de $($pac.Origem.Split(',')[0])..." }
    Update-Janela $null
}

$lRes = New-Ctl Label $f 16 678 570 84 ''; $lRes.ForeColor = [System.Drawing.Color]::FromArgb(40, 40, 40)
$bJ = New-Ctl Button $f 16 766 400 52 'JOGAR'; $bJ.Font = New-Object System.Drawing.Font('Segoe UI', 15, [System.Drawing.FontStyle]::Bold)
$bJ.BackColor = [System.Drawing.Color]::FromArgb(30, 140, 60); $bJ.ForeColor = [System.Drawing.Color]::White; $bJ.FlatStyle = 'Flat'
$bS = New-Ctl Button $f 428 766 156 52 'Só mostrar o comando'
$lSt = New-Ctl Label $f 16 822 570 22 ''; $lSt.ForeColor = [System.Drawing.Color]::FromArgb(170, 60, 0)
# Kit sem "-Sensibilidade" no worker: não há a linha da velocidade da câmera; fecha o vão de 48 px. Com ela, a linha
# fica (sem "Editar teclas": o arquivo de teclas é do kit e a atualização o repõe).
$script:LinhaSens = $L.Tipo -eq 'local' -or ($L.Tipo -eq 'kit' -and $L.TemSens)
if ($L.Tipo -eq 'kit' -and $L.TemSens) { $bSensP.Left = $bTec.Left; $bTec.Visible = $false }
if ($L.Tipo -eq 'kit' -and -not $L.TemSens) {
    $dy = 48
    $gC.Height -= $dy; $dPerfil.Top = 76
    foreach ($c in $gI, $gF, $gV) { $c.Top -= $dy }
    $painel.Height -= $dy; $tabs.Height -= $dy; $f.ClientSize = New-Object System.Drawing.Size($f.ClientSize.Width, ($f.ClientSize.Height - $dy))
    foreach ($c in $lRes, $bJ, $bS, $lSt) { $c.Top -= $dy }
}

$tt = New-Object System.Windows.Forms.ToolTip; $tt.AutoPopDelay = 15000
$tt.SetToolTip($rPr, 'O upscaler do próprio jogo desenha a 2/3 da resolução e amplia. É o padrão da jogável.')
$tt.SetToolTip($rCh, 'Sem redução de escala: imagem mais nítida, fps menor.')
$tt.SetToolTip($rQ, 'DLSS da NVIDIA desenhando a 2/3 da resolução. Usa a versão com DLSS (experimental).')
$tt.SetToolTip($rB, 'DLSS desenhando a ~58% da resolução.')
$tt.SetToolTip($rD, 'DLSS desenhando a 1/2 da resolução: mais fps, imagem mais mole.')
$tt.SetToolTip($cRT, 'Liga os shaders de ray tracing que a receita normal corta. Muito mais pesado.')
$tt.SetToolTip($cFG, 'Cria um quadro extra entre cada dois: dobra o fps mostrado. RTX 40/50: o da NVIDIA; outras RTX: o FSR 3 da AMD.')
$tt.SetToolTip($cCh, 'EXPERIMENTAL, só neste PC (nunca no kit): VICTORY_REMAP_SYNC=0, para o chão que some ao andar muito. Risco medido: pode perder a placa de vídeo na entrada do mundo (34 de 115 vezes sem o sync, em outro fork) e faz decalques piscarem. Deixe desligado. A correção definitiva (VICTORY_REMAP_SYNC_MS) vira padrão quando entrar na build única.')
$tt.SetToolTip($cMnk, "Joga com mouse e teclado em vez de controle (teclas no arquivo de teclas $(if ($L.Tipo -eq 'kit') { 'do kit' } else { 'deste PC' })). Com isto ligado o cursor fica preso na janela do jogo; Alt-Tab solta.")
$tt.SetToolTip($tbSens, 'Quanto a câmera gira por movimento do mouse (linha Sensitivity do arquivo de teclas). Grava sozinho ao soltar o controle; vale na próxima vez que abrir o jogo.')
$tt.SetToolTip($bTec, 'Abre o arquivo de teclas no Bloco de Notas. Edite com o jogo fechado.')
$tt.SetToolTip($bSensP, "Volta a velocidade da câmera para $SensPadrao (não mexe nas teclas).")
$tt.SetToolTip($cSom, 'Desligado: o jogo abre mudo (só ele, no mixer do Windows).')

$script:ocupado = $false
function Get-ModoAba { switch ($tabs.SelectedIndex) { 1 { 'ajudar' } 2 { 'multiplayer' } 3 { 'componentes' } default { 'jogar' } } }
function Get-DaJanela {
    $o = [ordered]@{}
    $o.Modo = Get-ModoAba
    $o.Console = if ($rX.Checked) { 'X' } else { 'S' }
    $o.RT = if ($cRT.Checked) { '1' } else { '0' }
    $o.Upscaling = if ($rCh.Checked) { 'cheia' } elseif ($rQ.Checked) { 'quality' } elseif ($rB.Checked) { 'balanced' } elseif ($rD.Checked) { 'performance' } else { 'propria' }
    $o.FG = if ($cFG.Checked) { '1' } else { '0' }
    $o.FGDebug = if ($cFD.Checked) { '1' } else { '0' }
    $o.Som = if ($cSom.Checked) { '1' } else { '0' }
    $o.Build = if ($rDl.Checked) { 'dlss' } else { 'jogavel' }
    $o.Chao = if ($cCh.Checked) { '1' } else { '0' }
    $o.Mnk = if ($cMnk.Checked) { '1' } else { '0' }
    $o.MpModo = if ($rMpOnl.Checked) { 'online' } else { 'bot' }
    $o.MpBot = if ($rBotCarro.Checked) { 'carro' } elseif ($rBotES.Checked) { 'entrasai' } else { 'pe' }
    $o.Nome = $tNome.Text.Trim()
    $o
}
function Set-NaJanela($o) {
    $rS.Checked = $o.Console -ne 'X'; $rX.Checked = $o.Console -eq 'X'; $cRT.Checked = $o.RT -eq '1'
    $rPr.Checked = $o.Upscaling -eq 'propria'; $rCh.Checked = $o.Upscaling -eq 'cheia'
    $rQ.Checked = $o.Upscaling -eq 'quality'; $rB.Checked = $o.Upscaling -eq 'balanced'; $rD.Checked = $o.Upscaling -eq 'performance'
    $cFG.Checked = $o.FG -eq '1'; $cFD.Checked = $o.FGDebug -eq '1'; $cSom.Checked = $o.Som -eq '1'
    $rJ.Checked = $o.Build -ne 'dlss'; $rDl.Checked = $o.Build -eq 'dlss'; $cCh.Checked = $o.Chao -eq '1'
    $cMnk.Checked = $o.Mnk -eq '1'
    $rMpOnl.Checked = $o.MpModo -eq 'online'; $rMpBot.Checked = $o.MpModo -ne 'online'
    $rBotCarro.Checked = $o.MpBot -eq 'carro'; $rBotES.Checked = $o.MpBot -eq 'entrasai'; $rBotPe.Checked = $o.MpBot -notin 'carro', 'entrasai'
}
function Update-Janela($quem) {
    if ($script:ocupado) { return }; $script:ocupado = $true
    try {
        $s = Get-Suporte
        if ($quem -eq $rJ -and $rJ.Checked -and ($rQ.Checked -or $rB.Checked -or $rD.Checked)) { $rPr.Checked = $true }   # z32 não tem DLSS
        $r = Resolve-Opcoes (Get-DaJanela)
        Set-NaJanela $r.Opcoes
        $kit = $L.Tipo -eq 'kit'; $ko = Test-KitOpcoes
        # Kit 20 com -Opcoes: a MESMA aba do PC local (versão vem do servidor; sem a escolha de versão e sem o "Chão").
        # Kit sem -Opcoes: a tela de antes (só a versão definida por quem organiza).
        foreach ($g in $gC, $gI, $gF, $gV) { $g.Visible = (-not $kit) -or $ko }
        $dKit.Visible = $kit -and -not $ko
        $dKit.Text = if ($kit -and -not $ko) {
            $pre = if ($L.TemOpcoes -and $script:OpcJob) { "Perguntando ao kit quais opções este PC aceita (alguns segundos na primeira vez)...`r`n`r`n" } elseif ($L.TemOpcoes -and $script:OpcErro) { "Opções indisponíveis agora: $($script:OpcErro).`r`n`r`n" } else { '' }
            "${pre}Versão para jogar: definida por quem organiza os testes. O kit baixa, confere (hash e assinatura) e abre com as configurações certas para este PC.`r`n`r`n$TxtKitServidor" } else { '' }
        if ($kit -and -not $ko) { $dKit.Size = New-Object System.Drawing.Size(556, 200); $dKit.Font = $f.Font; $dKit.ForeColor = [System.Drawing.Color]::FromArgb(40, 40, 40) }
        $dPrep.Top = if ($kit -and -not $ko) { 214 } else { 2 }
        if ($ko) {
            $k = Get-OpcoesKit; $up = @($k.aceita.upscaling)
            $rJ.Text = "Versão do jogo: $($k.exe) — definida por quem organiza os testes"; $rJ.Checked = $true; $rJ.Enabled = $false
            $rDl.Visible = $false; $cCh.Visible = $false; $gV.Text = 'Versão do jogo e outros'
            $rS.Enabled = 'S' -in @($k.aceita.console); $rX.Enabled = 'X' -in @($k.aceita.console)
            $rPr.Enabled = 'propria' -in $up; $rCh.Enabled = 'cheia' -in $up
            $rQ.Enabled = 'quality' -in $up; $rB.Enabled = 'balanced' -in $up; $rD.Enabled = 'performance' -in $up
            $cRT.Enabled = [bool]$k.aceita.rt; $cSom.Enabled = $k.aceita.som -ne $false
            Set-DicaLink $dDlss $(if ($s.Dlss) { '' } else { "DLSS indisponível: $($s.DlssPorque)." })
        } else {
            foreach ($c in $rQ, $rB, $rD) { $c.Enabled = $s.Dlss }
            Set-DicaLink $dDlss $(if ($s.Dlss -or $kit) { '' } else { "DLSS indisponível: $($s.DlssPorque)." })
            $rDl.Enabled = [bool]$script:Dlss -and -not $L.ExeUnico
        }
        $mf = Get-MnkFalta
        $cMnk.Enabled = -not $mf
        $cMnk.Text = if ($mf) { "Mouse e teclado — $mf" } else { 'Mouse e teclado (o cursor fica preso no jogo; Alt-Tab solta)' }
        # velocidade da câmera: PC local (arquivo de teclas deste PC) ou kit com -Sensibilidade, com o mouse e teclado disponível
        $temSens = $script:LinhaSens -and -not $mf
        foreach ($c in $lSens, $tbSens, $lSensV, $bSensP, $dSens) { $c.Visible = $script:LinhaSens }
        $bTec.Visible = $L.Tipo -eq 'local'
        foreach ($c in $lSens, $tbSens, $lSensV, $bTec, $bSensP) { $c.Enabled = $temSens }
        if ($L.Tipo -eq 'kit' -and $L.TemSens -and -not $script:SensMexendo -and -not $script:SensMsg) {
            $sv = Get-SensMnk
            if ($null -ne $sv) { $script:SensCarregando = $true; $tbSens.Value = [Math]::Min($tbSens.Maximum, [Math]::Max($tbSens.Minimum, [int][Math]::Round($sv / $SensPasso))); $script:SensCarregando = $false
                                 $lSensV.Text = $sv.ToString('0.000', [Globalization.CultureInfo]::InvariantCulture) }
            $dSens.ForeColor = $cinza
            $dSens.Text = if ($mf) { '' } elseif (-not (Get-OpcoesKitPronto)) { 'Esperando o kit dizer a velocidade atual…' }
                          elseif ($null -eq $sv) { 'O arquivo de teclas do kit não tem a linha Sensitivity: mover o controle acrescenta.' }
                          else { "Padrão $((Get-SensPadrao).ToString('0.000', [Globalization.CultureInfo]::InvariantCulture)). Maior = gira mais rápido. Vale na próxima vez que abrir o jogo." }
            if ($tt) { $tt.SetToolTip($dSens, $dSens.Text) }
        }
        if ($L.Tipo -eq 'local' -and -not $script:SensMexendo) {
            $sv = Get-SensMnk
            if ($null -ne $sv) { $script:SensCarregando = $true; $tbSens.Value = [Math]::Min($tbSens.Maximum, [Math]::Max($tbSens.Minimum, [int][Math]::Round($sv / $SensPasso))); $script:SensCarregando = $false
                                 $lSensV.Text = $sv.ToString('0.000', [Globalization.CultureInfo]::InvariantCulture) }
            # validação do arquivo para o exe que vai rodar: um nome/tecla desconhecido desliga o mouse e teclado no jogo
            $exeMnk = (Get-Chamada $r.Opcoes).Exe
            $tv = if ($mf) { $null } else { Test-ArquivoTeclas (Get-MnkIniPara $exeMnk) (Test-ExeTexto $exeMnk 'VehicleToggle') (Test-ExeTexto $exeMnk 'MenuToggle') }
            if ($tv -and -not $tv.Ok) {
                $dSens.Text = "Atenção: o jogo recusaria o arquivo de teclas ($($tv.Erro)) e o mouse e teclado ficaria desligado. Corrija em Editar teclas."
                $dSens.ForeColor = [System.Drawing.Color]::FromArgb(170, 60, 0)
            } elseif (-not $script:SensMsg) {
                $dSens.ForeColor = $cinza
                $dSens.Text = if ($mf) { '' } elseif ($null -eq $sv) { 'Não achei a linha Sensitivity no arquivo de teclas: mover o controle acrescenta.' }
                              elseif ($tv.Carro -or $tv.Menu) { (@($tv.Carro, $tv.Menu) | Where-Object { $_ }) -join ' ' }
                              else { "Padrão $($SensPadrao.ToString('0.000', [Globalization.CultureInfo]::InvariantCulture)). Maior = gira mais rápido. Vale na próxima vez que abrir o jogo." }
            }
            if ($tt) { $tt.SetToolTip($dSens, $dSens.Text) }
        }
        $ehDlss = $r.Opcoes.Upscaling -in 'quality','balanced','performance'
        $cFG.Enabled = $s.Fg -and $ehDlss
        $cFD.Enabled = $cFG.Enabled -and $cFG.Checked
        Set-DicaLink $dFG $(if ($kit -and -not $ko) { '' } elseif (-not $s.Fg) { "Indisponível: $($s.FgPorque)." } elseif (-not $ehDlss) { 'Escolha um modo DLSS para liberar.' } else { "Nesta placa: $($s.FgTipo)" })
        $cCh.Enabled = $r.Opcoes.Build -eq 'dlss'; $cCh.Visible = -not $L.ExeUnico -and -not $kit
        if ($L.Tipo -eq 'local') {
            # preparo do exe que vai rodar com estas opções (marca por hash) + perfil sugerido
            $cc = Get-Chamada $r.Opcoes; $pe = Get-Preparo $cc.Exe $cc.Build
            $tp = Get-TextoPreparo $pe; $lk = if (-not $pe.Pode) { '' } elseif ($pe.Feito) { 'Preparar de novo' } else { 'Preparar o jogo...' }
            $dPrep.Text = if ($lk) { "$tp  $lk" } else { $tp }
            $dPrep.LinkArea = if ($lk) { New-Object System.Windows.Forms.LinkArea(($tp.Length + 2), $lk.Length) } else { New-Object System.Windows.Forms.LinkArea(0, 0) }
            $dPrep.ForeColor = if ($pe.Feito) { [System.Drawing.Color]::FromArgb(30, 120, 50) } else { [System.Drawing.Color]::FromArgb(170, 60, 0) }
            $dPerfil.Text = Get-TextoPerfil
        } elseif ($L.TemPreparar) {
            # kit 20: o estado vem do worker; o -Jogar do kit já pré-carrega, então aqui só informa e oferece a janela
            $pe = Get-Preparo '' ''
            $tp = Get-TextoPreparo $pe; $lk = if (-not $pe.Pode) { '' } elseif ($pe.Kit.rodando) { 'Ver o preparo' } elseif ($pe.Feito) { 'Preparar de novo' } else { 'Preparar o jogo...' }
            $dPrep.Text = if ($lk) { "$tp  $lk" } else { $tp }
            $dPrep.LinkArea = if ($lk) { New-Object System.Windows.Forms.LinkArea(($tp.Length + 2), $lk.Length) } else { New-Object System.Windows.Forms.LinkArea(0, 0) }
            $dPrep.ForeColor = if ($pe.Feito) { [System.Drawing.Color]::FromArgb(30, 120, 50) } else { [System.Drawing.Color]::FromArgb(170, 60, 0) }
        }
        if ($ko) { $dPerfil.Text = Get-TextoPerfil }
        # multiplayer
        $mpBot = $L.Tipo -eq 'local' -and $r.Opcoes.MpModo -eq 'bot'
        $mpFalta = Get-MpFalta $(if ($mpBot) { 'bot' } else { 'online' })
        if ($L.Tipo -eq 'local') {
            foreach ($c in $lMpBot, $rBotPe, $rBotCarro, $rBotES) { $c.Enabled = $mpBot }
            $rMpOnl.Text = "Online (servidor do projeto, $(if (Test-OnlineV2) {'v2'} else {'v1'}))"
            $dMpBot.Text = if (-not $mpBot) { '' } elseif ($r.Opcoes.MpBot -eq 'pe') { 'O bot anda ao seu lado e segue você.' } else { 'O bot usa um carro PARADO perto de você; sem carro por perto, ele não aparece.' }
            $lMpAv.Text = if ($mpBot) { $TxtRedeMpBot } else { $TxtRedeMp }
            $lMpAv.ForeColor = if ($mpBot) { [System.Drawing.Color]::FromArgb(30, 120, 50) } else { [System.Drawing.Color]::FromArgb(170, 60, 0) }
            $lMpEx.Text = if ($mpBot) { $TxtExMpBot } else { 'Experimental: o outro jogador aparece para você como o NPC mais próximo, deslizando até a posição recebida, sem animação própria. Os dois precisam estar jogando ao mesmo tempo.' }
        }
        $tNome.Enabled = -not $mpFalta
        $dNome.Text = if ($mpFalta) { "Indisponível: $mpFalta." } elseif ($r.Opcoes.Nome -notmatch $RegexNome) { 'Letras sem acento, números, espaço, _ ou - (até 24).' } else { 'É o nome que os outros jogadores veem.' }
        $lMpOp.Text = if ($ko) { "Usa as opções escolhidas na aba Jogar. $TxtKitServidor" } elseif ($kit) { $TxtKitServidor } else { 'Usa a versão e as opções escolhidas na aba Jogar.' }
        # ajudar
        $e = Get-EstadoAjuda
        $lAjEst.Text = if (-not $e.Disponivel) { "Indisponível neste PC: $($e.Porque)." } else { "Agora: $($e.Texto)" }
        $bPa.Visible = $e.Disponivel -and $e.PodePararAgora
        # componentes (a conferência custa ~1 s: só quando a aba está aberta ou já há estado guardado)
        if ($r.Opcoes.Modo -eq 'componentes' -or $script:PacCache) {
            $ps = Get-EstadoPacotes
            foreach ($pac in $Pacotes.Values) {
                $pe = $ps[$pac.Id]; $u = $CoUi[$pac.Id]
                $u.Estado.Text = Get-TextoPacote $pac $pe
                $u.Estado.ForeColor = if ($pe.Estado -eq 'ok' -and -not $pe.Aplica) { [System.Drawing.Color]::FromArgb(30, 120, 50) } elseif ($pe.Aplica) { $cinza } else { [System.Drawing.Color]::FromArgb(170, 60, 0) }
                $u.Botao.Text = if ($script:Baixando -and $script:Baixando.Id -eq $pac.Id) { 'Baixando...' } elseif ($pe.Estado -eq 'ok') { 'Instalado' } elseif ($pe.Estado -eq 'invalido') { 'Baixar de novo...' } else { 'Baixar...' }
                $u.Botao.Enabled = (-not $script:Baixando) -and (-not $pe.Aplica) -and $pe.Pode -and $pe.Estado -ne 'ok'
            }
        }
        # botão e resumo
        switch ($r.Opcoes.Modo) {
            'ajudar'      { $bJ.Text = if (-not $e.Disponivel) { 'INDISPONÍVEL' } else { switch ($e.Acao) { 'entrar' { 'ENTRAR NA FILA' } 'sair' { 'SAIR DA FILA' } 'continuar' { 'CONTINUAR NA FILA' } default { 'PARANDO...' } } }
                            $bJ.Enabled = $e.Disponivel -and [bool]$e.Acao }
            'multiplayer' { $bJ.Text = if ($mpBot) { 'TESTAR COM BOT' } else { 'ENTRAR NO MULTIPLAYER' }; $bJ.Enabled = (-not $mpFalta) -and ($r.Opcoes.Nome -match $RegexNome) }
            'componentes' { $bJ.Text = 'VOLTAR PARA JOGAR'; $bJ.Enabled = $true }
            default       { $bJ.Text = 'JOGAR'; $bJ.Enabled = $true }
        }
        if ($script:AtuEstado -in 'atualizar', 'atualizando', 'reabrindo') { $bJ.Text = 'ATUALIZANDO...'; $bJ.Enabled = $false }   # não abre nada com o kit trocando arquivos
        Update-LinhaTopo
        $bJ.BackColor = if ($bJ.Enabled) { [System.Drawing.Color]::FromArgb(30, 140, 60) } else { [System.Drawing.Color]::FromArgb(150, 150, 150) }
        $lRes.Text = Get-Resumo $r
        if ($r.Opcoes.Modo -in 'jogar', 'multiplayer', 'ajudar' -and (Get-AvisoRequisitos)) { $lRes.Text += "`r`nAbaixo do já testado (8 GB de vídeo, 32 GB de RAM): pode ficar lento ou fechar." }
    } finally { $script:ocupado = $false }
}

Set-NaJanela $entrada; $tNome.Text = $entrada.Nome
$tabs.SelectedIndex = switch ($entrada.Modo) { 'ajudar' { 1 } 'multiplayer' { 2 } 'componentes' { 3 } default { 0 } }
foreach ($c in $rS, $rX, $rPr, $rCh, $rQ, $rB, $rD, $rJ, $rDl) { $c.Add_CheckedChanged({ param($s, $e) if ($s.Checked) { Update-Janela $s } }) }
foreach ($c in $cRT, $cFG, $cFD, $cCh, $cSom, $cMnk) { $c.Add_CheckedChanged({ param($s, $e) Update-Janela $s }) }
foreach ($c in $rMpBot, $rMpOnl, $rBotPe, $rBotCarro, $rBotES) { $c.Add_CheckedChanged({ param($s, $e) if ($s.Checked) { Update-Janela $s } }) }
$tNome.Add_TextChanged({ Update-Janela $tNome })
# Primeira vez no kit (sem launcher.json): as opções começam pelo padrao da versão para jogar (uma vez só).
function Use-PadraoKit {
    if (-not $script:SemPrefs -or $script:PadraoAplicado) { return }
    $k = Get-OpcoesKit; if (-not $k -or -not $k.padrao) { return }
    $o = Get-DaJanela; foreach ($c in $k.padrao.Keys) { if ($k.padrao[$c]) { $o[$c] = $k.padrao[$c] } }
    $script:ocupado = $true; try { Set-NaJanela $o } finally { $script:ocupado = $false }
    $script:PadraoAplicado = $true
}
Use-PadraoKit   # com resposta já disponível (testes), aplica na hora
# velocidade da câmera: grava 0,7 s depois de parar de mexer (não a cada passo do controle)
$relSens = New-Object System.Windows.Forms.Timer; $relSens.Interval = 700
function Show-SensGravado([double]$v, [string]$m) {
    $script:SensMexendo = $false; $script:SensMsg = [bool]$m
    $dSens.Text = if ($m) { "Não gravei: $m." } else { "Gravado: $($v.ToString('0.000', [Globalization.CultureInfo]::InvariantCulture)). Vale na próxima vez que abrir o jogo." }
    $dSens.ForeColor = if ($m) { [System.Drawing.Color]::FromArgb(170, 60, 0) } else { [System.Drawing.Color]::FromArgb(30, 120, 50) }
    if ($tt) { $tt.SetToolTip($dSens, $dSens.Text) }
}
# kit: o worker grava em segundo plano; este relógio curto recolhe a resposta (e grava o último valor se mexeram no meio)
$relSensKit = New-Object System.Windows.Forms.Timer; $relSensKit.Interval = 300
$relSensKit.Add_Tick({
    $m = Receive-SensKit; if ($null -eq $m) { return }
    $v = $script:SensPendente
    if ($null -ne $v -and -not $m) { $script:SensPendente = $null; $m2 = Start-SensKit $v; if (-not $m2) { return }; $m = $m2 }
    $relSensKit.Stop()
    $vv = if ($null -ne $script:SensKitGravado) { $script:SensKitGravado } else { $tbSens.Value * $SensPasso }
    Show-SensGravado $vv $m
})
$relSens.Add_Tick({
    $relSens.Stop()
    $v = $tbSens.Value * $SensPasso
    if ($L.Tipo -eq 'kit') {
        $script:SensMsg = $false; $dSens.ForeColor = $cinza; $dSens.Text = 'Gravando no kit…'
        $m = Start-SensKit $v
        if ($m) { Show-SensGravado $v $m } else { $relSensKit.Start() }
        return
    }
    $m = Set-SensMnk $v; Show-SensGravado $v $m
})
$tbSens.Add_ValueChanged({
    if ($script:SensCarregando) { return }
    $lSensV.Text = ($tbSens.Value * $SensPasso).ToString('0.000', [Globalization.CultureInfo]::InvariantCulture)
    $script:SensMexendo = $true; $relSens.Stop(); $relSens.Start()
})
$bTec.Add_Click({ $ini = Get-MnkIniPara $L.ExeUnico; if ($ini -and (Test-Path -LiteralPath $ini)) { $script:ProcNotepad = Start-Process notepad.exe -ArgumentList "`"$ini`"" -PassThru } })
$bSensP.Add_Click({ $tbSens.Value = [int][Math]::Round((Get-SensPadrao) / $SensPasso) })
$tabs.Add_SelectedIndexChanged({ $lSt.Text = ''; if ((Get-ModoAba) -eq 'componentes' -and -not $script:Baixando) { $script:PacCache = $null }
    if ((Get-ModoAba) -eq 'jogar') { Request-OpcoesKit }   # ao abrir a aba (não em loop); a resposta chega pelo relógio
    Update-Janela $tabs })
$relogio = New-Object System.Windows.Forms.Timer; $relogio.Interval = 4000
$script:ProcAbrir = $null; $script:Baixando = $null; $script:PacCache = $null
$relogio.Add_Tick({
    if (Receive-Atualizacao) {   # verificar/aplicar da atualização do kit terminou
        if ($script:AtuEstado -eq 'reabrindo') { $relogio.Stop(); Restart-Launcher; $f.Close(); return }
        Update-Janela $null; return
    }
    if (Receive-OpcoesKit) {   # chegou a resposta do -JogarOpcoes
        Use-PadraoKit; Update-Janela $null; return
    }
    if ($script:ProcNotepad -and $script:ProcNotepad.HasExited) { $script:ProcNotepad = $null; $script:SensMsg = $false; Update-Janela $null; return }   # revalida o arquivo de teclas depois de editar
    if ($script:Baixando -and $script:Baixando.Proc.HasExited) {   # fim do download de um componente
        $m = Complete-Baixar; $lCoSt.Text = $m; Update-Janela $null
        $ok = $m -like '*instalado e conferido*'
        [void][System.Windows.Forms.MessageBox]::Show($m, 'GTA VI — componentes opcionais', 'OK', $(if ($ok) {'Information'} else {'Warning'}))
        return
    }
    if ($script:ProcAbrir -and $script:ProcAbrir.HasExited) {   # resultado da inscrição sem convite
        $c = $script:ProcAbrir.ExitCode; $script:ProcAbrir = $null; $script:EstadoCache = $null
        $lSt.Text = Get-TextoAbrir $c; Update-Janela $null
        if ($c -ne 0) { [void][System.Windows.Forms.MessageBox]::Show((Get-TextoAbrir $c), 'GTA VI — fila de testes', 'OK', $(if ($c -eq 5) {'Information'} else {'Warning'})) }
        return
    }
    if ((Get-ModoAba) -eq 'ajudar' -and $L.Tipo -eq 'kit') { Update-Janela $null }
}); $relogio.Start()
Update-Janela $null

$bS.Add_Click({
    $r = Resolve-Opcoes (Get-DaJanela)
    $v = New-Object System.Windows.Forms.Form; $v.Text = 'O que vai ser feito'; $v.ClientSize = New-Object System.Drawing.Size(860, 560); $v.StartPosition = 'CenterParent'
    $tb = New-Object System.Windows.Forms.TextBox; $tb.Multiline = $true; $tb.ReadOnly = $true; $tb.ScrollBars = 'Both'; $tb.WordWrap = $false
    $tb.Dock = 'Fill'; $tb.Font = New-Object System.Drawing.Font('Consolas', 9.5); $tb.Text = Format-Simulacao $r; $v.Controls.Add($tb)
    $v.Add_Shown({ $tb.SelectionStart = 0; $tb.SelectionLength = 0 })
    [void]$v.ShowDialog($f)
})

# ---- janela "Preparar o jogo" (PC local). Etapas em fila; pausar solta a placa; continuar retoma pelo cache.
function Start-PrepEtapa {
    $p = $script:Prep; $u = $script:PrepUi
    if ($L.Tipo -eq 'kit') {   # o kit roda as etapas em segundo plano; a janela só acompanha pelo estado
        $kp = Start-Process powershell.exe -WindowStyle Hidden -WorkingDirectory $L.Raiz -PassThru -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($L.Worker)`"", '-PrepararJogo', 'iniciar')
        try { [void]$kp.Handle } catch {}
        $p.KitProc = $kp; $u.Ini.Enabled = $false; $u.Pau.Enabled = $true; $u.St.Text = 'Pedindo ao kit para preparar...'; return
    }
    if (-not $p.Tok) { $tok = [guid]::NewGuid().ToString('N').Substring(0, 8); $m = Lock-Placa $tok; if ($m) { $u.St.Text = $m; return }; $p.Tok = $tok }
    try { $p.Job = Start-Etapa $p.E $p.Plano[$p.Idx] } catch { Unlock-Placa $p.Tok; $p.Tok = ''; $u.St.Text = "Não consegui abrir o preparo: $($_.Exception.Message)"; return }
    $u.Ini.Enabled = $false; $u.Pau.Enabled = $true; $u.St.Text = 'Começando...'
}
function Suspend-Prep {
    $p = $script:Prep; $u = $script:PrepUi
    if ($L.Tipo -eq 'kit') {
        Start-Process powershell.exe -WindowStyle Hidden -WorkingDirectory $L.Raiz -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($L.Worker)`"", '-PrepararJogo', 'pausar') | Out-Null
        $p.KitProc = $null; $p.KitVisto = $false
        $u.Ini.Text = 'Continuar'; $u.Ini.Enabled = $true; $u.Pau.Enabled = $false
        $u.St.Text = 'Pausado. O que já foi feito fica no cache do kit; Continuar retoma de onde parou.'; return
    }
    Stop-Etapa $p.Job; $p.Job = $null; if ($p.Tok) { Unlock-Placa $p.Tok; $p.Tok = '' }
    $u.Ini.Text = 'Continuar'; $u.Ini.Enabled = $true; $u.Pau.Enabled = $false
    $u.St.Text = 'Pausado. O que já foi feito fica no cache; Continuar retoma de onde parou.'
}
function Update-PrepKit {
    $p = $script:Prep; $u = $script:PrepUi
    if ($p.KitProc -and $p.KitProc.HasExited) {
        $c = $p.KitProc.ExitCode; $p.KitProc = $null
        if ($c -ne 0 -and $c -ne 5) {
            $u.St.Text = switch ($c) { 3 { 'O kit ainda não tem a pasta do jogo: entre na fila de testes ou abra o iniciar.cmd uma vez.' }
                                       4 { 'Agora não dá: há uma medição rodando ou o jogo está aberto. Tente de novo daqui a pouco.' }
                                       default { "O kit não conseguiu começar (código $c)." } }
            $u.Ini.Text = 'Tentar de novo'; $u.Ini.Enabled = $true; $u.Pau.Enabled = $false; return
        }
        $p.KitVisto = $true
    }
    if (-not $p.KitVisto -and -not $p.KitProc) { return }
    $k = Get-EstadoPreparoKit; if (-not $k) { return }
    if ($k.rodando) {
        $p.KitVisto = $true; $sh = $k.etapa -ne 'warm'
        if ($p.Etapa -ne $k.etapa) { $p.Etapa = $k.etapa; $p.T1 = $null; $p.N1 = 0 }
        if ([int]$k.feitos -gt 0 -and $null -eq $p.T1) { $p.T1 = [int]$k.seg; $p.N1 = [int]$k.feitos }
        $r = [pscustomobject]@{ Etapa = $(if ($sh) { 'shaders' } else { 'warm' }); Feitos = [int]$k.feitos; Total = [int]$k.total; Seg = [int]$k.seg; T1 = $p.T1; N1 = $p.N1 }
        $pb = if ($sh) { $u.Pb1 } else { $u.Pb1.Value = $u.Pb1.Maximum; $u.Pb2 }
        if ($r.Total -gt 0) { $pb.Maximum = $r.Total; $pb.Value = [Math]::Min($r.Feitos, $r.Total) }
        $u.St.Text = "$(if ($sh) {'Traduzindo shaders'} else {'Aquecendo pipelines'}): $($r.Feitos) de $($r.Total) · $($r.Seg) s · $(Format-Eta $r)`r`nPode fechar esta janela: o kit continua em segundo plano."
        $u.Ini.Enabled = $false; $u.Pau.Enabled = $true; return
    }
    if ($p.KitProc) { return }   # o iniciar ainda não respondeu
    $p.KitVisto = $false; $u.Pau.Enabled = $false
    if ($k.preparado) {
        foreach ($b in $u.Pb1, $u.Pb2) { $b.Maximum = [Math]::Max(1, $b.Maximum); $b.Value = $b.Maximum }
        $u.Ini.Text = 'Pronto'; $u.Ini.Enabled = $false; $p.Fim = $true; $u.St.Text = "Pronto: jogo preparado para $($k.nome). Pode fechar e jogar."
    } elseif ($k.erro) { $u.Ini.Text = 'Tentar de novo'; $u.Ini.Enabled = $true; $u.St.Text = "Falhou: $($k.erro)" }
    else { $u.Ini.Text = 'Continuar'; $u.Ini.Enabled = $true; $u.St.Text = 'Pausado. Continuar retoma de onde parou.' }
}
function Update-Prep {
    if ($L.Tipo -eq 'kit') { if ($script:Prep) { Update-PrepKit }; return }
    $p = $script:Prep; $u = $script:PrepUi; if (-not $p -or -not $p.Job) { return }
    $r = Read-Etapa $p.Job $p.E
    $sh = $r.Etapa -eq 'shaders'; $pb = if ($sh) { $u.Pb1 } else { $u.Pb2 }; $lb = if ($sh) { $u.L1 } else { $u.L2 }
    $nomeEt = if ($sh) { 'Traduzindo shaders' } else { 'Aquecendo pipelines' }
    if ($r.Total -gt 0) { $pb.Maximum = $r.Total; $pb.Value = [Math]::Min($r.Feitos, $r.Total) }
    $u.St.Text = "${nomeEt}: $($r.Feitos) de $(if ($sh -and -not $r.Resumo) {'~'})$($r.Total) · $($r.Seg) s · $(Format-Eta $r)"
    if (-not $r.Fim) { return }
    Start-Sleep -Milliseconds 300; $r = Read-Etapa $p.Job $p.E; $p.Job = $null
    if (-not (Test-EtapaOk $r)) {
        if ($p.Tok) { Unlock-Placa $p.Tok; $p.Tok = '' }
        $u.Ini.Text = 'Tentar de novo'; $u.Ini.Enabled = $true; $u.Pau.Enabled = $false
        $u.St.Text = "Falhou em ${nomeEt} (código $($r.Codigo)): $($r.Ultima)"; return
    }
    $p.Res[$r.Etapa] = $r; $pb.Maximum = [Math]::Max(1, $pb.Maximum); $pb.Value = $pb.Maximum; $lb.Text += "  — feito: $($r.Resumo)"
    $p.Idx++
    if ($p.Idx -lt $p.Plano.Count) { Start-PrepEtapa; return }
    if ($p.Tok) { Unlock-Placa $p.Tok; $p.Tok = '' }
    Add-Preparado $p.E $p.Res; $p.Fim = $true
    $u.Ini.Text = 'Pronto'; $u.Ini.Enabled = $false; $u.Pau.Enabled = $false
    $u.St.Text = "Pronto: jogo preparado para $($p.E.Nome). Pode fechar e jogar."
}
function Show-Preparar {
    if ($L.Tipo -eq 'kit') { $e = Get-Preparo '' '' -Agora } else { $cc = Get-Chamada (Resolve-Opcoes (Get-DaJanela)).Opcoes; $e = Get-Preparo $cc.Exe $cc.Build }
    if (-not $e.Pode) { [void][System.Windows.Forms.MessageBox]::Show((Get-TextoPreparo $e), 'GTA VI', 'OK', 'Information'); return }
    $script:Prep = [pscustomobject]@{ E = $e; Plano = @(Get-PlanoPreparo $e); Idx = 0; Job = $null; Tok = ''; Res = @{}; Fim = $false
                                      KitProc = $null; KitVisto = [bool]($e.Kit -and $e.Kit.rodando); Etapa = ''; T1 = $null; N1 = 0 }
    $d = New-Object System.Windows.Forms.Form; $d.Text = 'Preparar o jogo'; $d.Font = $f.Font; $d.AutoScaleMode = 'Dpi'
    $d.ClientSize = New-Object System.Drawing.Size(560, 360); $d.FormBorderStyle = 'FixedDialog'; $d.MaximizeBox = $false; $d.MinimizeBox = $false; $d.StartPosition = 'CenterParent'
    $t = New-Ctl Label $d 16 10 528 30 "Preparar o jogo ($($e.Nome))"; $t.Font = New-Object System.Drawing.Font('Segoe UI', 13, [System.Drawing.FontStyle]::Bold)
    New-Ctl Label $d 16 44 528 72 'Traduz os shaders do jogo e, se você já jogou neste PC, aquece os pipelines que as suas partidas usaram: a próxima partida trava menos. Leva alguns minutos e usa bastante o processador. Dá para pausar e continuar depois sem perder o que já foi feito. Uma vez por versão do jogo.' | Out-Null
    $l1 = New-Ctl Label $d 16 120 528 22 'Etapa 1: traduzir os shaders'
    $p1 = New-Object System.Windows.Forms.ProgressBar; $p1.Location = New-Object System.Drawing.Point(16, 144); $p1.Size = New-Object System.Drawing.Size(528, 18); $d.Controls.Add($p1)
    $l2 = New-Ctl Label $d 16 170 528 22 $(if ($e.Historico) { 'Etapa 2: aquecer os pipelines das suas partidas' } else { 'Etapa 2: aquecer pipelines — pulada (ainda não há partidas neste PC; fica para depois de jogar)' })
    $p2 = New-Object System.Windows.Forms.ProgressBar; $p2.Location = New-Object System.Drawing.Point(16, 194); $p2.Size = New-Object System.Drawing.Size(528, 18); $p2.Enabled = $e.Historico; $d.Controls.Add($p2)
    $lS = New-Ctl Label $d 16 222 528 64 $(if ($e.Mudou) { 'A versão do jogo mudou desde a última preparação.' } else { '' })
    $bI = New-Ctl Button $d 16 298 180 44 'Começar'; $bI.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
    $bP = New-Ctl Button $d 208 298 150 44 'Pausar'; $bP.Enabled = $false
    $bF = New-Ctl Button $d 370 298 174 44 'Fechar'
    $script:PrepUi = @{ L1 = $l1; L2 = $l2; Pb1 = $p1; Pb2 = $p2; St = $lS; Ini = $bI; Pau = $bP }
    $bI.Add_Click({ Start-PrepEtapa }); $bP.Add_Click({ Suspend-Prep }); $bF.Add_Click({ $d.Close() })
    $rel = New-Object System.Windows.Forms.Timer; $rel.Interval = 1000; $rel.Add_Tick({ Update-Prep }); $rel.Start()
    $d.Add_FormClosing({ param($s, $ev)
        if ($script:Prep.Job) {
            $ok = [System.Windows.Forms.MessageBox]::Show('O preparo está rodando. Pausar e fechar? O que já foi feito fica no cache.', 'Preparar o jogo', 'YesNo', 'Question')
            if ($ok -ne 'Yes') { $ev.Cancel = $true; return }
            Suspend-Prep
        } })
    [void]$d.ShowDialog($f); $rel.Stop(); $rel.Dispose()
    if ($script:Prep.Tok) { Unlock-Placa $script:Prep.Tok }
    Update-Janela $null
}

# Aviso de requisitos antes de jogar/entrar na fila. Devolve $true se a pessoa quiser seguir. Não bloqueia.
function Show-AvisoRequisitos([string]$texto, [string]$botao) {
    $d = New-Object System.Windows.Forms.Form; $d.Text = 'GTA VI — antes de começar'; $d.Font = $f.Font; $d.AutoScaleMode = 'Dpi'
    $d.ClientSize = New-Object System.Drawing.Size(520, 230); $d.FormBorderStyle = 'FixedDialog'; $d.MaximizeBox = $false; $d.MinimizeBox = $false; $d.StartPosition = 'CenterParent'
    $t = New-Ctl Label $d 16 12 488 28 'Este PC está abaixo do que já testamos'; $t.Font = New-Object System.Drawing.Font('Segoe UI', 12, [System.Drawing.FontStyle]::Bold); $t.ForeColor = [System.Drawing.Color]::FromArgb(170, 60, 0)
    New-Ctl Label $d 16 46 488 112 $texto | Out-Null
    $bS = New-Ctl Button $d 16 170 220 44 $botao; $bS.Font = New-Object System.Drawing.Font('Segoe UI', 10.5, [System.Drawing.FontStyle]::Bold)
    $bC = New-Ctl Button $d 248 170 140 44 'Cancelar'
    $bS.Add_Click({ $d.DialogResult = 'OK'; $d.Close() }); $bC.Add_Click({ $d.Close() })
    $d.AcceptButton = $bS; $d.CancelButton = $bC
    $d.ShowDialog($f) -eq 'OK'
}

# Tela de entrada sem convite. Devolve 'aberto', 'convite' ou '' (agora não).
function Show-Entrada {
    $d = New-Object System.Windows.Forms.Form; $d.Text = 'GTA VI — entrar na fila de testes'; $d.Font = $f.Font; $d.AutoScaleMode = 'Dpi'
    $d.ClientSize = New-Object System.Drawing.Size(560, 420); $d.FormBorderStyle = 'FixedDialog'; $d.MaximizeBox = $false; $d.MinimizeBox = $false; $d.StartPosition = 'CenterParent'
    $t = New-Ctl Label $d 16 12 528 30 $TxtAbertoTitulo; $t.Font = New-Object System.Drawing.Font('Segoe UI', 13, [System.Drawing.FontStyle]::Bold)
    New-Ctl Label $d 16 48 528 300 $TxtAberto | Out-Null
    $bP = New-Ctl Button $d 16 360 180 44 'Participar'; $bP.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
    $bP.BackColor = [System.Drawing.Color]::FromArgb(30, 140, 60); $bP.ForeColor = [System.Drawing.Color]::White; $bP.FlatStyle = 'Flat'
    $bC = New-Ctl Button $d 208 360 170 44 'Tenho um convite'
    $bN = New-Ctl Button $d 390 360 154 44 'Agora não'
    $script:EntradaEscolha = ''
    $bP.Add_Click({ $script:EntradaEscolha = 'aberto'; $d.Close() }); $bC.Add_Click({ $script:EntradaEscolha = 'convite'; $d.Close() }); $bN.Add_Click({ $d.Close() })
    $d.AcceptButton = $bP; $d.CancelButton = $bN
    [void]$d.ShowDialog($f); $script:EntradaEscolha
}
# Pasta do jogo para a primeira inscrição (só quando o kit ainda não tem). Devolve a pasta, ou '' se a pessoa desistiu.
function Select-PastaJogo {
    while ($true) {
        $fb = New-Object System.Windows.Forms.FolderBrowserDialog; $fb.ShowNewFolderButton = $false
        $fb.Description = "Escolha a pasta onde o GTA VI está instalado (a que tem o $JogoExe)."
        if ($fb.ShowDialog($f) -ne 'OK') { return '' }
        if (Test-Path -LiteralPath (Join-Path $fb.SelectedPath $JogoExe)) { return $fb.SelectedPath }
        $ok = [System.Windows.Forms.MessageBox]::Show("Essa pasta não tem o ${JogoExe}:`r`n$($fb.SelectedPath)`r`n`r`nEscolher outra?", 'GTA VI', 'YesNo', 'Warning')
        if ($ok -ne 'Yes') { return '' }
    }
}

$bJ.Add_Click({
    if ((Get-ModoAba) -eq 'componentes') { $tabs.SelectedTab = $tJ; return }
    # aviso de requisitos (uma vez por abertura): antes de Jogar, Multiplayer ou Entrar na fila; não bloqueia
    $modoR = Get-ModoAba
    if (-not $script:ReqAceito -and ($modoR -in 'jogar', 'multiplayer' -or ($modoR -eq 'ajudar' -and (Get-EstadoAjuda).Acao -eq 'entrar'))) {
        $av = Get-AvisoRequisitos
        if ($av) { if (-not (Show-AvisoRequisitos $av $(if ($modoR -eq 'ajudar') { 'Entrar mesmo assim' } else { 'Jogar mesmo assim' }))) { $lSt.Text = 'Nada foi aberto.'; return }; $script:ReqAceito = $true }
    }
    $r = Resolve-Opcoes (Get-DaJanela); Save-Prefs $r.Opcoes
    if ($L.Tipo -eq 'local' -and $r.Opcoes.Modo -in 'jogar', 'multiplayer') {
        $cc = Get-Chamada $r.Opcoes; $pe = Get-Preparo $cc.Exe $cc.Build
        if ($pe.Pode -and -not $pe.Feito -and -not $pe.Recusado) {
            $ok = [System.Windows.Forms.MessageBox]::Show("$(Get-TextoPreparo $pe)`r`n`r`nSim: preparar agora (recomendado).`r`nNão: jogar assim mesmo (não pergunto de novo para esta versão).", 'GTA VI — preparar o jogo', 'YesNoCancel', 'Question')
            if ($ok -eq 'Cancel') { return }
            if ($ok -eq 'Yes') { Show-Preparar; return }
            Add-Recusado $pe
        }
    }
    if ($r.Opcoes.Modo -eq 'ajudar') {
        $script:EstadoCache = $null; $e = Get-EstadoAjuda
        if ($e.Disponivel -and $e.Acao -eq 'entrar' -and $e.Novo) {
            if ($script:ProcAbrir -and -not $script:ProcAbrir.HasExited) { $lSt.Text = 'Inscrição em andamento; espere alguns segundos.'; return }
            $esc = Show-Entrada; if (-not $esc) { return }
            $o = Get-DaJanela; $o.Participar = $esc
            if ($esc -eq 'aberto' -and -not $e.Pastas) { $o.Jogo = Select-PastaJogo; if (-not $o.Jogo) { return } }
            $m = Start-Acao $o; $script:EstadoCache = $null
            if ($m) { $lSt.Text = 'Nada foi feito.'; [void][System.Windows.Forms.MessageBox]::Show($m, 'GTA VI', 'OK', 'Warning'); return }
            $lSt.Text = if ($esc -eq 'aberto') { 'Inscrevendo este PC no servidor de testes...' } else { 'Abri a janela do kit: siga as perguntas dela (pastas e convite).' }
            Update-Janela $null; return
        }
    }
    if ($r.Opcoes.Modo -eq 'multiplayer') {
        if ($L.Tipo -eq 'local' -and $r.Opcoes.MpModo -eq 'bot') {
            $ok = [System.Windows.Forms.MessageBox]::Show("$TxtRedeMpBot`r`n`r`nO jogo abre; quando o mundo carregar, o multiplayer de teste liga sozinho e o bot ($(Get-TextoBot $r.Opcoes.MpBot)) aparece perto de você.`r`n`r`nTestar como '$($r.Opcoes.Nome)'?", 'GTA VI — multiplayer: teste neste PC', 'YesNo', 'Question')
        } else {
            $ok = [System.Windows.Forms.MessageBox]::Show("$TxtRedeMp`r`n`r`nEntrar no multiplayer como '$($r.Opcoes.Nome)'?", 'GTA VI — multiplayer usa a rede', 'YesNo', 'Warning')
        }
        if ($ok -ne 'Yes') { return }
    }
    if ($r.Opcoes.Modo -eq 'ajudar') { $script:EstadoCache = $null }   # decide com o estado mais novo
    $m = Start-Acao $r.Opcoes
    $script:EstadoCache = $null
    if ($m) { $lSt.Text = 'Nada foi aberto.'; [void][System.Windows.Forms.MessageBox]::Show($m, 'GTA VI', 'OK', 'Warning'); return }
    if ($r.Opcoes.Modo -eq 'ajudar') { $lSt.Text = 'Pedido enviado ao kit; o estado atualiza em alguns segundos.'; Update-Janela $null; return }
    $f.Close()
})

$bPa.Add_Click({
    $script:EstadoCache = $null; $e = Get-EstadoAjuda
    if (-not $e.PodePararAgora) { Update-Janela $null; return }
    $ok = [System.Windows.Forms.MessageBox]::Show("Parar agora fecha o jogo da medição na hora: isso descarta a medição em andamento ($($e.Texto)) e a tarefa volta para a fila.`r`n`r`n'Sair da fila' espera ela terminar e não perde nada.`r`n`r`nParar agora mesmo assim?", 'GTA VI — parar agora', 'YesNo', 'Warning')
    if ($ok -ne 'Yes') { return }
    $o = Get-DaJanela; $o.PararAgora = $true
    $m = Start-Acao $o; $script:EstadoCache = $null
    $lSt.Text = if ($m) { $m } else { 'Pedido enviado ao kit; o estado atualiza em alguns segundos.' }
    Update-Janela $null
})

# Primeira abertura (PC local): oferece preparar o jogo se o exe escolhido ainda não foi preparado.
$f.Add_Shown({
    if ($L.Tipo -ne 'local' -or $env:LAUNCHER_SEM_PERGUNTA) { return }
    $cc = Get-Chamada (Resolve-Opcoes (Get-DaJanela)).Opcoes; $pe = Get-Preparo $cc.Exe $cc.Build
    if (-not $pe.Pode -or $pe.Feito -or $pe.Recusado) { return }
    $ok = [System.Windows.Forms.MessageBox]::Show("$(Get-TextoPreparo $pe)`r`n`r`nPreparar agora?", 'GTA VI — preparar o jogo', 'YesNo', 'Question')
    if ($ok -eq 'Yes') { Show-Preparar } else { Add-Recusado $pe; Update-Janela $null }
})
[void]$f.ShowDialog()
