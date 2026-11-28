# worker.ps1 - trabalhador do kit de testes do victory (GTA VI). PowerShell 5.1 puro.
#
# Pega tarefas de medição no servidor, roda o jogo pelo victory.exe indicado (conferindo hash e
# assinatura), e devolve um resumo pequeno: números de desempenho, últimas linhas do log e
# prints reduzidos. Começa na hora; quem não quiser testar agora fecha a janela. Veja o LEIA-ME.md.
#
#   iniciar.cmd                       modo contínuo (fica esperando tarefas)
#   uma-tarefa.cmd                    roda uma tarefa e sai
#   parar.cmd  (ou fechar a janela)   para
#   jogar.cmd                         abre a versão marcada como jogável para a pessoa JOGAR (pausa as medições)
param(
    [switch]$UmaTarefa,            # roda uma tarefa e sai
    [int]$EsperarOciosoMin = 0,    # 0 (padrão) = começa na hora; N = só mede depois de N minutos sem ninguém mexer no PC
    [switch]$Agora,                # começa na hora mesmo com algo em tela cheia
    [switch]$SairSemTarefas,       # sai quando a fila estiver vazia (em vez de ficar esperando)
    [ValidateSet('abortar', 'marcar')][string]$AoVoltar = 'marcar',   # se alguém mexer no PC durante a medição
    [string]$Convite = '', [string]$Jogo = '', [string]$Trabalho = '',
    [int]$EsperaSegundos = 60,     # intervalo entre consultas quando não há tarefa
    [string]$Config = '',
    [switch]$Jogar,                # modo jogar (jogar.cmd): não mede nada, só abre o jogo
    [switch]$Online,               # com -Jogar: multiplayer (jogar-online.cmd, kit 15)
    [string]$NomeOnline = '',      # com -Online: nome no multiplayer (o launcher passa; sem ele o kit pergunta no console)
    [ValidateSet('', 'estado', 'ligar', 'desligar', 'parar-agora', 'abrir')][string]$Agente = '',  # kit 17: controle do agente para o launcher (imprime 1 linha JSON); abrir = kit 18
    [switch]$Componentes,          # kit 18: estado do Streamline/FidelityFX baixados nesta máquina (1 linha JSON, sem rede)
    [ValidateSet('', 'streamline', 'fidelityfx')][string]$Baixar = '',   # kit 18: baixa por clique no launcher (mesmo script fixo do preparar)
    [switch]$AceitoLicenca         # obrigatório com -Baixar: a pessoa aceitou a licença do fabricante na tela do launcher
)
if (-not $Config) { $Config = Join-Path $PSScriptRoot 'config.json' }
$arquivoParar = Join-Path $PSScriptRoot 'PARAR'
$arquivoSair = Join-Path $PSScriptRoot 'SAIR'     # kit 17: sair da fila sem cortar a medição em curso (termina, envia e sai)
$arquivoAgente = Join-Path $PSScriptRoot 'AGENTE.json'   # situação do agente, gravada por ele mesmo
$arquivoErro = Join-Path $PSScriptRoot 'AGENTE-ERRO.txt'  # último erro que derrubou o agente (some quando ele volta a funcionar)

# ---------------------------------------------------------------------------------------------
# Kit 17: -Agente estado|ligar|desligar. Não carrega o comum.ps1 (é chamado a cada poucos segundos pelo
# launcher) e não usa rede. "Ligado" = existe o mutex do kit (é solto quando o processo sai, mesmo à força).
# ---------------------------------------------------------------------------------------------
function Get-EstadoAgente {
    $kit = 0
    foreach ($l in [IO.File]::ReadLines((Join-Path $PSScriptRoot 'comum.ps1'))) { if ($l -match '^\$script:KitVersao\s*=\s*(\d+)') { $kit = [int]$Matches[1]; break } }
    $c = $null; try { $c = Get-Content -LiteralPath $Config -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch {}
    $pastas = [bool]($c -and $c.trabalho -and $c.jogo -and (Test-Path -LiteralPath (Join-Path ([string]$c.jogo) 'game_scarlett_master.exe')))
    # Kit 18: sem convite também conta como configurado (aberto = a pessoa aceitou a tela de privacidade; o token vem depois).
    $configurado = [bool]($pastas -and (($c.url -and $c.token) -or $c.aberto))
    $classe = ''; if ($c) { if ($c.classe) { $classe = [string]$c.classe } elseif ($c.aberto) { $classe = 'aberta' } elseif ($c.token) { $classe = 'convidada' } }
    $m = $null; $ligado = $false
    try { $ligado = [Threading.Mutex]::TryOpenExisting('Global\KitTestesVictory', [ref]$m) } catch [UnauthorizedAccessException] { $ligado = $true } catch {}
    if ($m) { $m.Dispose() }
    $jogando = $false; $pj = Join-Path $PSScriptRoot 'JOGANDO'
    if (Test-Path -LiteralPath $pj) { $n = 0; try { [void][int]::TryParse(([IO.File]::ReadAllText($pj)).Trim(), [ref]$n) } catch {}; $jogando = ($n -gt 0 -and [bool](Get-Process -Id $n -ErrorAction SilentlyContinue)) }
    $erro = ''; try { if (Test-Path -LiteralPath $arquivoErro) { $erro = ([IO.File]::ReadAllText($arquivoErro)).Trim() } } catch {}
    $e = [ordered]@{ kit = $kit; configurado = $configurado; agente = 'desligado'; pid = $null; situacao = ''; detalhe = ''; desde = ''; jogando = $jogando; maquina = ''; erro = $erro
                     classe = $classe; pastas = $pastas; espera = 0 }
    if ($ligado) {
        $e.agente = $(if (Test-Path -LiteralPath $arquivoParar) { 'parando' } elseif (Test-Path -LiteralPath $arquivoSair) { 'saindo' } else { 'ligado' })
        $a = $null; try { $a = Get-Content -LiteralPath $arquivoAgente -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch {}
        if ($a -and [int]$a.pid -gt 0 -and (Get-Process -Id ([int]$a.pid) -ErrorAction SilentlyContinue)) {
            $e.pid = [int]$a.pid; $e.situacao = [string]$a.situacao; $e.detalhe = [string]$a.detalhe; $e.desde = [string]$a.desde; $e.maquina = [string]$a.maquina
            if ($a.espera) { $e.espera = [int]$a.espera }
        } else {
            # Sem AGENTE.json: um worker desta pasta que acabou de pegar o mutex (ainda não gravou) ou um rodar-lote.
            $raizK = $PSScriptRoot.TrimEnd('\') + '\'
            $novo = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like "*$($raizK)worker.ps1*" -and $_.CommandLine -notmatch '-Agente|-Jogar' })
            if ($novo.Count) { $e.pid = [int]$novo[0].ProcessId; $e.situacao = 'iniciando'; $e.detalhe = 'abrindo o agente' }
            else { $e.situacao = 'lote'; $e.detalhe = 'outro processo do kit (rodar-lote) está com a máquina' }
        }
    }
    return $e
}
if ($Agente -eq 'abrir') {
    # Kit 18: entrar na fila SEM convite (o launcher já mostrou a tela de privacidade e a pessoa aceitou).
    # Grava as pastas (se vierem) e "aberto" no config.json; o agente pede o token ao servidor sozinho e segue como ligar.
    $codigo = 0
    try {
        $c = [ordered]@{}; try { $o = Get-Content -LiteralPath $Config -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json; foreach ($p in $o.PSObject.Properties) { $c[$p.Name] = $p.Value } } catch {}
        if ($Jogo) { $c.jogo = $Jogo.Trim().Trim('"').TrimEnd('\') }
        if ($Trabalho) { $c.trabalho = $Trabalho.Trim().Trim('"').TrimEnd('\') }
        if (-not $c.trabalho) { $c.trabalho = 'C:\victory-kit' }
        if (-not $c.jogo -or -not (Test-Path -LiteralPath (Join-Path ([string]$c.jogo) 'game_scarlett_master.exe'))) { $codigo = 3 }
        else {
            if (-not $c.token) { $c.aberto = $true }
            [IO.File]::WriteAllText($Config, ([pscustomobject]$c | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding($false)))
        }
    } catch { $codigo = 3 }
    if ($codigo -ne 0) {
        try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch {}
        [Console]::Out.WriteLine(([pscustomobject](Get-EstadoAgente) | ConvertTo-Json -Compress)); exit $codigo
    }
    $Agente = 'ligar'
}
if ($Agente) {
    $e = Get-EstadoAgente
    if ($Agente -eq 'ligar' -and $e.agente -eq 'desligado' -and $e.configurado) {
        Remove-Item -LiteralPath $arquivoParar, $arquivoSair, $arquivoErro -Force -ErrorAction SilentlyContinue
        # Igual ao iniciar.cmd, mas sem o "pause" (a janela fecha quando o agente para); erro de partida fica em AGENTE-ERRO.txt.
        $aw = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $PSScriptRoot 'worker.ps1')`"", '-Config', "`"$Config`"")
        Start-Process -FilePath powershell.exe -ArgumentList $aw -WorkingDirectory $PSScriptRoot -WindowStyle Minimized
        for ($i = 0; $i -lt 30 -and $e.agente -eq 'desligado'; $i++) { Start-Sleep -Milliseconds 500; $e = Get-EstadoAgente }
    } elseif ($Agente -eq 'ligar' -and $e.agente -eq 'saindo') {
        Remove-Item -LiteralPath $arquivoSair -Force -ErrorAction SilentlyContinue   # desistiu de sair: continua na fila
        $e = Get-EstadoAgente
    } elseif ($Agente -eq 'desligar' -and $e.agente -eq 'ligado' -and $e.situacao -ne 'lote') {
        [IO.File]::WriteAllText($arquivoSair, 'sair')   # termina o que estiver fazendo, envia e sai
        $e = Get-EstadoAgente
    } elseif ($Agente -eq 'parar-agora' -and $e.agente -in @('ligado', 'saindo') -and $e.situacao -ne 'lote') {
        [IO.File]::WriteAllText($arquivoParar, 'parar')   # = parar.cmd: fecha o jogo já; a medição em curso volta para a fila
        $e = Get-EstadoAgente
    }
    try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch {}
    [Console]::Out.WriteLine(([pscustomobject]$e | ConvertTo-Json -Compress))
    if ($Agente -eq 'ligar' -and -not $e.configurado) { exit 3 }   # falta a primeira configuração: abra o iniciar.cmd
    exit 0
}

. (Join-Path $PSScriptRoot 'comum.ps1')

# jogar.cmd: chega pela atualização automática só a partir da versão 6 (as anteriores não o conhecem); recria se faltar.
$cmdJogar = Join-Path $PSScriptRoot 'jogar.cmd'
if (-not (Test-Path -LiteralPath $cmdJogar)) {
    try { [IO.File]::WriteAllText($cmdJogar, "@echo off`r`ntitle Jogar - victory (teste)`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0worker.ps1`" -Jogar %*`r`npause`r`n", (New-Object Text.ASCIIEncoding)) } catch {}
}

# jogar-online.cmd (kit 15): a atualização automática não traz .cmd novo; o próprio worker cria.
$cmdOnline = Join-Path $PSScriptRoot 'jogar-online.cmd'
if (-not (Test-Path -LiteralPath $cmdOnline)) {
    try { [IO.File]::WriteAllText($cmdOnline, "@echo off`r`ntitle Jogar online - victory (teste)`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0worker.ps1`" -Jogar -Online %*`r`npause`r`n", (New-Object Text.ASCIIEncoding)) } catch {}
}

# Kit 17: o launcher (janela launcher.cmd) vem dentro do comum.ps1 (a atualização automática não traz arquivo novo).
try { Install-Launcher } catch {}

# Kit 18: componentes opcionais pelo launcher. Mesmo script fixo do "preparar" (URL, versão e SHA-256 fixos, assinatura
# Authenticode do fabricante); grava só em <trabalho>\nvidia\ ou <trabalho>\amd\. Não cria tarefa nem manda nada ao servidor.
if ($Componentes -or $Baixar) {
    try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch {}
    $cc = Read-Json $Config
    $trab = if ($cc -and $cc.trabalho) { [string]$cc.trabalho } else { '' }
    if ($Componentes) {
        $e = [ordered]@{ configurado = [bool]$trab }
        foreach ($acao in 'streamline', 'fidelityfx') {
            $st = 'falta'; $pasta = ''
            if ($trab) {
                $prep = Get-Preparo @{ trabalho = $trab } $acao
                $pasta = Join-Path $prep.pasta 'bin'
                if ((Test-Path -LiteralPath $pasta) -or (Test-Path -LiteralPath (Join-Path $prep.pasta 'ORIGEM.txt'))) {
                    $st = $(if ((Invoke-ScriptPreparo @{ trabalho = $trab } $acao 300 -SoConferir).codigo -eq 0) { 'ok' } else { 'invalido' })
                }
            }
            $e[$acao] = [ordered]@{ estado = $st; pasta = $pasta }
        }
        [Console]::Out.WriteLine(([pscustomobject]$e | ConvertTo-Json -Compress -Depth 4)); exit 0
    }
    if (-not $AceitoLicenca) { [Console]::Out.WriteLine('FALHOU: é preciso aceitar a licença do fabricante (-AceitoLicenca).'); exit 1 }
    if (-not $trab) { [Console]::Out.WriteLine('FALHOU: o kit ainda não tem pasta de trabalho (abra o iniciar.cmd uma vez).'); exit 2 }
    New-Item -ItemType Directory -Force $trab | Out-Null
    $script:ArquivoLogKit = Join-Path $trab 'kit.log'
    Write-Kit "Baixando $Baixar (pedido no launcher, licença aceita): download oficial conferido por hash e assinatura." 'Cyan'
    $rb = Invoke-ScriptPreparo @{ trabalho = $trab } $Baixar
    foreach ($l in $rb.linhas) { [Console]::Out.WriteLine($l) }
    Write-Kit "  $($rb.linha)" $(if ($rb.codigo -eq 0) { 'Green' } else { 'Red' })
    exit $(if ($rb.codigo -eq 0) { 0 } else { 1 })
}

if ($Jogar) {
    # Não pega a exclusão do kit (o trabalhador pode estar aberto): só a trava JOGANDO, que o pausa.
    # Não mexe no PARAR: ele é do agente (um pedido de parada pendente continua valendo).
    if (Test-Jogando) { Write-Host 'O jogo já está aberto por outra janela do kit.' -ForegroundColor Yellow; exit 2 }
    try {
        $cfg = Get-KitConfig -Arquivo $Config -Convite $Convite -Jogo $Jogo -Trabalho $Trabalho
        Initialize-Limpeza $cfg
        Invoke-Jogar $cfg -Online:$Online -NomeOnline $NomeOnline
        exit 0
    } catch {
        Write-Kit "ERRO: $($_.Exception.Message)" 'Red'
        exit 1
    }
}

$exclusao = Enter-ExclusaoKit
if (-not $exclusao) { Write-Host 'Já existe um trabalhador (ou um lote) do kit rodando nesta máquina. Saindo.' -ForegroundColor Yellow; exit 2 }
Remove-Item -LiteralPath $arquivoParar, $arquivoSair -Force -ErrorAction SilentlyContinue

# Situação do agente para o launcher (worker.ps1 -Agente estado). Só grava quando muda.
$script:sitAgente = ''
function Set-Situacao([string]$Situacao, [string]$Detalhe = '', [int]$Espera = 0) {
    $chave = "$Situacao|$Detalhe|$Espera"; if ($chave -eq $script:sitAgente) { return }
    $desde = (Get-Date).ToString('s')
    try {
        $velho = Get-Content -LiteralPath $arquivoAgente -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
        if ([int]$velho.pid -eq $PID -and [string]$velho.situacao -eq $Situacao) { $desde = [string]$velho.desde }
    } catch {}
    $script:sitAgente = $chave
    $nome = ''; if ($cfg -and $cfg.nome) { $nome = [string]$cfg.nome }
    try { [IO.File]::WriteAllText($arquivoAgente, (ConvertTo-Json -Compress -InputObject ([pscustomobject][ordered]@{ pid = $PID; situacao = $Situacao; detalhe = (Limit-Texto $Detalhe 160); desde = $desde; maquina = $nome; espera = $Espera })), $script:Utf8SemBom) } catch {}
}
$cfg = $null
Set-Situacao 'iniciando' 'registrando no servidor'

function Send-Pendentes($Cfg) {
    foreach ($z in @(Get-ChildItem -LiteralPath (Join-Path $Cfg.trabalho 'enviar') -Filter '*.zip' | Sort-Object LastWriteTime)) {
        if ($z.BaseName -notmatch '^(.+)-(\d{8}-\d{6}|log)$') { continue }
        $id = $Matches[1]
        try {
            $r = Invoke-Api $Cfg 'POST' "/api/resultado/$id" -ArquivoEnvio $z.FullName -TimeoutS 300
            if ($r.status -eq 200) { Write-Kit "Resultado enviado: $($z.Name) ($([int]($z.Length / 1KB)) KB)" 'Green' }
            elseif ($r.status -in @(404, 410, 413)) { Write-Kit "O servidor recusou $($z.Name) (HTTP $($r.status)); guardado em 'enviados'." 'Yellow' }
            else { Write-Kit "Envio de $($z.Name) falhou (HTTP $($r.status)); tento de novo depois." 'Yellow'; continue }
            Move-Item -LiteralPath $z.FullName -Destination (Join-Path $Cfg.trabalho "enviados\$($z.Name)") -Force
        } catch { Write-Kit "Envio de $($z.Name) falhou ($($_.Exception.Message)); tento de novo depois." 'Yellow' }
    }
    # Sessões de jogo que o jogar.cmd não conseguiu mandar na hora.
    $pj = Join-Path $Cfg.trabalho 'enviar-jogo'
    if (Test-Path -LiteralPath $pj) {
        foreach ($z in @(Get-ChildItem -LiteralPath $pj -Filter 'jogo-*.zip' | Sort-Object LastWriteTime)) {
            try { $r = Invoke-Api $Cfg 'POST' '/api/jogo/sessao' -ArquivoEnvio $z.FullName -TimeoutS 300 } catch { continue }
            if ($r.status -eq 200) { Write-Kit "Sessão de jogo enviada: $($z.Name)" 'Green'; Remove-Item -LiteralPath $z.FullName -Force }
            elseif ($r.status -in @(400, 404, 413)) { Move-Item -LiteralPath $z.FullName -Destination (Join-Path $Cfg.trabalho "enviados\$($z.Name)") -Force }
        }
    }
    Get-ChildItem -LiteralPath (Join-Path $Cfg.trabalho 'enviados') -Filter '*.zip' | Sort-Object LastWriteTime -Descending | Select-Object -Skip 30 | Remove-Item -Force -ErrorAction SilentlyContinue
}

function Wait-Kit([int]$Segundos) {
    $ate = (Get-Date).AddSeconds($Segundos)
    while ((Get-Date) -lt $ate) { if ((Test-Path -LiteralPath $arquivoParar) -or (Test-Path -LiteralPath $arquivoSair)) { return $false }; Start-Sleep -Milliseconds 1000 }
    return $true
}

# Atualização automática do kit: o servidor anuncia {versao, sha256, assinatura}. Só é aceita se a
# versão for MAIOR que a atual e a assinatura (feita com a chave do orquestrador, a mesma dos
# executáveis) conferir. Troca os scripts desta pasta; a chave pública e o config.json não mudam.
$script:kitRecusado = 0
function Test-KitNovo($Kit) { return ($Kit -and ([int]$Kit.versao -gt $script:KitVersao) -and ([int]$Kit.versao -ne $script:kitRecusado)) }
function Update-Kit($Cfg, $Kit) {
    $v = [int]$Kit.versao; $sha = [string]$Kit.sha256
    try {
        if ($sha -cnotmatch '^[0-9a-f]{64}$') { throw 'hash inválido' }
        if (-not (Test-Assinatura 'kit' "$v $sha" ([string]$Kit.assinatura))) { throw 'assinatura não confere' }
        $dir = Join-Path $Cfg.trabalho 'atualizacao'
        if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
        $zip = Join-Path $dir "kit-$v.zip"; $novo = Join-Path $dir 'novo'
        Get-Blob $Cfg $sha $zip '' "a versão $v do kit"
        # ATENÇÃO: só estes arquivos entram numa atualização (e quem extrai é o worker ANTIGO). Arquivo novo no kit
        # não chega aos PCs já instalados: ponha o conteúdo dentro do comum.ps1 (ex.: o script do Streamline, kit 14).
        [void](Expand-ZipSeguro $zip $novo '^(worker\.ps1|rodar-lote\.ps1|comum\.ps1|LEIA-ME\.md|(iniciar|uma-tarefa|rodar-lote|parar|jogar)\.cmd|save/7952987A/(saves|storage)/[A-Za-z0-9._~/-]+)$' 20MB)
        foreach ($f in 'worker.ps1', 'comum.ps1', 'rodar-lote.ps1') {
            $erros = $null; [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $novo $f), [ref]$null, [ref]$erros)
            if ($erros.Count) { throw "$f da versão nova tem erro de sintaxe" }
        }
        if ([IO.File]::ReadAllText((Join-Path $novo 'comum.ps1')) -notmatch ('(?m)^\$script:KitVersao\s*=\s*' + $v + '\s*$')) { throw 'o pacote não é da versão anunciada' }
        if (Test-Path -LiteralPath (Join-Path $novo 'save')) {
            $saveAtual = Join-Path $PSScriptRoot 'save'
            if (Test-Path -LiteralPath $saveAtual) { Remove-Item -LiteralPath $saveAtual -Recurse -Force }
        }
        Copy-Item -Path (Join-Path $novo '*') -Destination $PSScriptRoot -Recurse -Force
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Kit "Kit atualizado da versão $($script:KitVersao) para a $v. Reiniciando..." 'Green'
        return $true
    } catch {
        $script:kitRecusado = $v
        Write-Kit "Atualização do kit para a versão $v recusada ($($_.Exception.Message)); sigo na versão $($script:KitVersao)." 'Yellow'
        return $false
    }
}
$relancar = $false; $kitServidor = $null

try {
    $cfg = Get-KitConfig -Arquivo $Config -Convite $Convite -Jogo $Jogo -Trabalho $Trabalho
    Initialize-Limpeza $cfg
    [void](Initialize-KitNativo)
    $cfg.ocioso_minutos = $EsperarOciosoMin   # vale o parâmetro, não o que ficou gravado no config.json

    # Kit 18: sem convite, pede o código desta máquina ao servidor (pode haver fila de espera).
    if ($cfg.aberto -and -not $cfg.token) {
        Write-Kit 'Participação SEM convite: pedindo um código aleatório para esta máquina ao servidor...' 'Cyan'
        while (-not $cfg.token) {
            if ((Test-Path -LiteralPath $arquivoParar) -or (Test-Path -LiteralPath $arquivoSair)) { break }
            Set-Situacao 'iniciando' 'pedindo o código desta máquina'
            $rg = $null
            try { $rg = Request-RegistroAberto $cfg $Config } catch { Set-Situacao 'esperando' 'servidor fora do ar'; Write-Kit "Servidor fora do ar ($($_.Exception.Message)); tento de novo em 2 min." 'Yellow'; if (-not (Wait-Kit 120)) { break }; continue }
            if ($rg.ok) { Write-Kit "Código desta máquina: $($cfg.nome) (aleatório; não identifica você)." 'Green'; break }
            if ($rg.fim) { throw $rg.fim }
            if ($rg.tarde) { Set-Situacao 'fila de espera' 'servidor cheio agora; tento de novo em 1 h'; Write-Kit 'O servidor está cheio agora; tento de novo em 1 hora.' 'Yellow'; if (-not (Wait-Kit 3600)) { break }; continue }
            Set-Situacao 'fila de espera' "posição $($rg.espera)" $rg.espera
            Write-Kit "Muita gente participando agora: você está na fila de espera, posição $($rg.espera). Tento de novo a cada 30 min (pode deixar a janela aberta)." 'Yellow'
            if (-not (Wait-Kit 1800)) { break }
        }
        if (-not $cfg.token) { Write-Kit 'Saindo.'; exit 0 }
    }

    # Registro: o servidor diz o nome desta máquina (vem do token) e guarda a ficha dela.
    $cfg.nome = ''
    $info = Get-InfoMaquina $cfg
    $r = Invoke-Api $cfg 'POST' '/api/registrar' -Json $info
    if ($r.status -eq 401 -and $cfg.classe -eq 'aberta') {
        # Máquina aberta removida por falta de contato (30 dias): pede um código novo da próxima vez.
        $o = Read-Json $Config; if ($o) { $o.token = ''; $o.nome = ''; Write-Json $Config $o }
        throw 'o código desta máquina expirou (muito tempo sem contato); abra de novo que o kit pede outro'
    }
    if ($r.status -eq 403 -and $r.json.bloqueada) { throw 'esta máquina foi bloqueada no servidor de testes' }
    if ($r.status -eq 401) { throw 'o servidor não reconheceu o token desta máquina (convite errado ou revogado)' }
    if ($r.status -ne 200) { throw "registro falhou (HTTP $($r.status)) $($r.texto)" }
    $cfg.nome = [string]$r.json.nome; $info.nome = $cfg.nome; $kitServidor = $r.json.kit
    if ($r.json.classe -eq 'aberta') { $cfg.classe = 'aberta' }
    Write-Kit "Máquina '$($cfg.nome)': $($info.gpu), $($info.vram_mb) MB, driver $($info.driver); $($info.cpu); $($info.ram_gb) GB RAM" 'Cyan'
    if ($info.livre_gb -lt 20) { Write-Kit "Aviso: só $($info.livre_gb) GB livres na pasta de trabalho (o cache de shaders passa de 6 GB)." 'Yellow' }
    Write-Kit "Para parar: feche esta janela, aperte Ctrl+C ou rode parar.cmd."
    if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'launcher.cmd')) { Write-Kit "Novo no kit 17: launcher.cmd abre uma janela com Jogar, fila de testes e Multiplayer. Se algo nela falhar, os .cmd de sempre continuam valendo." 'Gray' }
    Remove-Item -LiteralPath $arquivoErro -Force -ErrorAction SilentlyContinue
    Set-Situacao 'esperando' ''

    $estadoAnterior = ''
    while ($true) {
        if (Test-Path -LiteralPath $arquivoParar) { Write-Kit 'Pedido de parada recebido.'; break }
        if (Test-Path -LiteralPath $arquivoSair) { Write-Kit 'Saindo da fila de testes (pedido pelo launcher).'; break }
        Send-Pendentes $cfg
        if ((Test-KitNovo $kitServidor) -and (Update-Kit $cfg $kitServidor)) { $relancar = $true; break }

        # 1) sem outro jogo/victory aberto e sem nada em tela cheia (e, se pedido, com o PC parado)
        $motivo = ''
        if (Test-Jogando) { $motivo = 'alguém está JOGANDO pelo jogar.cmd' }
        elseif (Test-OutroJogo $cfg) { $motivo = 'já há um victory/jogo aberto nesta máquina' }
        elseif (-not $Agora) { $l = Test-PcLivre $cfg; if (-not $l.livre) { $motivo = $l.motivo } }
        if ($motivo) {
            Set-Situacao 'pausado' $motivo
            if ($estadoAnterior -ne $motivo.Substring(0, [Math]::Min(12, $motivo.Length))) { Write-Kit "Em pausa: $motivo." 'DarkYellow'; $estadoAnterior = $motivo.Substring(0, [Math]::Min(12, $motivo.Length)) }
            try { [void](Invoke-Api $cfg 'POST' '/api/pulso' -Json @{ estado = $(if ($motivo -match 'JOGANDO') { 'jogando' } else { 'pausado' }); motivo = $(if ($motivo -match 'JOGANDO') { '' } elseif ($motivo -match 'tela cheia') { 'tela cheia' } elseif ($motivo -match 'victory') { 'outro jogo' } else { 'em uso' }) } -TimeoutS 20) } catch {}
            if (-not (Wait-Kit 20)) { break }
            continue
        }
        $estadoAnterior = ''
        Set-Situacao 'esperando' 'procurando tarefa'

        # 2) pega uma tarefa
        $estado = Get-Estado $cfg
        try { $r = Invoke-Api $cfg 'POST' '/api/tarefa/pegar' -Json @{ aquecidos = @($estado.aquecidos) } -TimeoutS 30 }
        catch { Set-Situacao 'esperando' 'servidor fora do ar'; Write-Kit "Servidor fora do ar ($($_.Exception.Message)); tento de novo em $EsperaSegundos s." 'Yellow'; if (-not (Wait-Kit $EsperaSegundos)) { break }; continue }
        if ($r.status -eq 200 -and $r.json.kit) { $kitServidor = $r.json.kit }
        if ($r.status -eq 200 -and $r.json.tarefa -and (Test-KitNovo $kitServidor)) {   # atualiza antes de rodar: devolve a tarefa
            try { [void](Invoke-Api $cfg 'POST' "/api/tarefa/devolver/$([Uri]::EscapeDataString([string]$r.json.tarefa.id))" -TimeoutS 20) } catch {}
            continue
        }
        if ($r.status -eq 204 -or ($r.status -eq 200 -and -not $r.json.tarefa)) {
            if (Test-KitNovo $kitServidor) { continue }
            if ($SairSemTarefas -or $UmaTarefa) { Write-Kit 'Sem tarefas na fila.'; break }
            Set-Situacao 'esperando' 'sem tarefas na fila'
            if (-not (Wait-Kit $EsperaSegundos)) { break }
            continue
        }
        if ($r.status -ne 200) { Write-Kit "O servidor respondeu HTTP $($r.status); tento de novo depois." 'Yellow'; if (-not (Wait-Kit $EsperaSegundos)) { break }; continue }

        # 3) confere a tarefa (formato, hash, assinatura, variáveis) antes de qualquer coisa
        $bruta = $r.json.tarefa
        try {
            $t = ConvertTo-TarefaValida $bruta
            # Kit 18: máquina aberta só roda medição padrão (o servidor já filtra; aqui é a segunda trava).
            if ($cfg.classe -eq 'aberta' -and ($t.tipo -ne 'medir' -or @($t.env.Keys | Where-Object { $_ -like '*_DIR' }).Count)) { throw "tarefa '$($t.tipo)' não é permitida para máquina sem convite" }
        }
        catch {
            Write-Kit "Tarefa recusada: $($_.Exception.Message)" 'Red'
            try { [void](Invoke-Api $cfg 'POST' "/api/tarefa/recusar/$([Uri]::EscapeDataString([string]$bruta.id))" -Json @{ motivo = [string]$_.Exception.Message } -TimeoutS 20) } catch {}
            if ($UmaTarefa) { break }; if (-not (Wait-Kit 10)) { break }; continue
        }

        if ($t.tipo -eq 'jogo') {
            Set-Situacao 'enviando' 'última sessão de jogo (pedido)'
            Write-Kit 'Pedido da última sessão de jogo (log e saves do jogar).'
            $zip = New-ZipDePedidoJogo $cfg $t.id
            if (-not $zip) { Write-Kit 'Não há sessão de jogo nesta máquina.' 'Yellow'; try { [void](Invoke-Api $cfg 'POST' "/api/tarefa/recusar/$($t.id)" -Json @{ motivo = 'sem sessão de jogo' } -TimeoutS 20) } catch {} }
            Send-Pendentes $cfg
            if ($UmaTarefa) { break }; continue
        }
        if ($t.tipo -eq 'preparar') {
            Set-Situacao 'preparando' $t.acao
            Write-Kit "Preparando: $($t.acao) (download oficial conferido por hash; pode levar alguns minutos)." 'Cyan'
            try { $rp = Invoke-Preparar $cfg $t; Write-Kit "  $($rp.linha)" $(if ($rp.codigo -eq 0) { 'Green' } else { 'Red' }) }
            catch {
                Write-Kit "O preparo falhou aqui ($($_.Exception.Message)); aviso o servidor." 'Yellow'
                try { [void](Invoke-Api $cfg 'POST' "/api/tarefa/recusar/$($t.id)" -Json @{ motivo = [string]$_.Exception.Message } -TimeoutS 20) } catch {}
            }
            Send-Pendentes $cfg
            if ($UmaTarefa) { break }; continue
        }
        if ($t.tipo -eq 'log') {
            Set-Situacao 'enviando' "log da execução $($t.de) (pedido)"
            Write-Kit "Pedido do log completo da execução $($t.de)."
            $zip = New-ZipDeLog $cfg $t.de $t.id
            if (-not $zip) { Write-Kit 'Esse log já não está nesta máquina.' 'Yellow'; try { [void](Invoke-Api $cfg 'POST' "/api/tarefa/recusar/$($t.id)" -Json @{ motivo = 'log não encontrado' } -TimeoutS 20) } catch {} }
            Send-Pendentes $cfg
            if ($UmaTarefa) { break }; continue
        }

        try {
            $exe = Get-Executavel $cfg $t
            $save = Get-PastaSave $cfg $t
        } catch {
            Write-Kit "Não consegui preparar a tarefa '$($t.nome)': $($_.Exception.Message)" 'Red'
            try { [void](Invoke-Api $cfg 'POST' "/api/tarefa/recusar/$($t.id)" -Json @{ motivo = [string]$_.Exception.Message } -TimeoutS 20) } catch {}
            if ($UmaTarefa) { break }; if (-not (Wait-Kit 30)) { break }; continue
        }

        # 4) roda
        $aquec = ($estado.aquecidos -notcontains (Get-ChaveAquecimento $t))
        Write-Kit "Tarefa '$($t.nome)' (Series $($t.perfil.ToUpper()), $($t.segundos) s, exe $($t.exe.Substring(0,8)))$(if ($aquec) { ' - AQUECIMENTO do cache (primeira vez deste executável aqui)' })" 'Cyan'
        if ($t.descricao) { Write-Kit "  O que esta versão testa: $($t.descricao)" 'Gray' }
        Set-Situacao 'medindo' "$($t.nome) (Series $($t.perfil.ToUpper()), $($t.segundos) s$(if ($aquec) { ', aquecimento' }))"
        $m = $null
        try { $m = Invoke-Medicao -Cfg $cfg -Tarefa $t -ExePath $exe -PastaSave $save -Aquecimento $aquec -Maquina $info -AoVoltar $AoVoltar -ArquivoParar $arquivoParar }
        catch {
            # Uma medição que deu errado não derruba o trabalhador: a tarefa volta para a fila e ele segue.
            Write-Kit "A medição falhou aqui ($($_.Exception.Message)); aviso o servidor e sigo." 'Yellow'
            try { [void](Invoke-Api $cfg 'POST' "/api/tarefa/recusar/$($t.id)" -Json @{ motivo = [string]$_.Exception.Message } -TimeoutS 20) } catch {}
            if ($UmaTarefa) { break }; if (-not (Wait-Kit 30)) { break }; continue
        }
        if ($m.abortado) {
            Write-Kit "Medição interrompida ($(if ($m.saida -eq 'parado') { 'parada pedida' } else { 'alguém voltou a usar o PC' })); a tarefa volta para a fila." 'DarkYellow'
            try { [void](Invoke-Api $cfg 'POST' "/api/tarefa/devolver/$($t.id)" -TimeoutS 20) } catch {}
            if ($m.saida -eq 'parado' -or $UmaTarefa) { break }
            continue
        }
        if ($aquec -and $m.chegou_ao_fim) { $estado.aquecidos = @($estado.aquecidos) + (Get-ChaveAquecimento $t); Save-Estado $cfg $estado }
        Write-Kit "  $($m.resultado.linha_resumo.Trim())$(if ($m.saida -eq 'saiu') { "  [o jogo saiu sozinho, código $($m.resultado.codigo_saida)]" })" 'White'
        Send-Pendentes $cfg
        if ($UmaTarefa) { break }
        if (-not (Wait-Kit 5)) { break }   # respiro entre execuções
    }
} catch {
    Write-Kit "ERRO: $($_.Exception.Message)" 'Red'
    try { [IO.File]::WriteAllText($arquivoErro, "$((Get-Date).ToString('dd/MM HH:mm')) $(Limit-Texto (Clear-Texto $_.Exception.Message) 300)", $script:Utf8SemBom) } catch {}
    exit 1
} finally {
    Get-ChildItem env:VICTORY_* -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item "env:$($_.Name)" }
    Remove-Item -LiteralPath $arquivoParar, $arquivoSair -Force -ErrorAction SilentlyContinue
    try { $a = Get-Content -LiteralPath $arquivoAgente -Raw -ErrorAction Stop | ConvertFrom-Json; if ([int]$a.pid -eq $PID) { Remove-Item -LiteralPath $arquivoAgente -Force } } catch {}
    try { $exclusao.ReleaseMutex() } catch {}
}

if ($relancar) {
    # Mesma janela, mesmos parâmetros, scripts novos. O convite não é repassado: já está no config.json.
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'worker.ps1'), '-Config', $Config, '-EsperarOciosoMin', $EsperarOciosoMin, '-AoVoltar', $AoVoltar, '-EsperaSegundos', $EsperaSegundos)
    if ($UmaTarefa) { $a += '-UmaTarefa' }; if ($Agora) { $a += '-Agora' }; if ($SairSemTarefas) { $a += '-SairSemTarefas' }
    & powershell.exe @a
    exit $LASTEXITCODE
}
