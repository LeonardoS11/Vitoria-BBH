# rodar-lote.ps1 - modo SEM servidor: roda as tarefas de um arquivo local e gera um .zip de
# resultados para você mandar de volta por qualquer meio (WhatsApp, Drive, e-mail...).
#
#   rodar-lote.cmd                              usa a pasta "lote" ao lado deste script
#   powershell -File rodar-lote.ps1 -Lote D:\pasta-do-lote
#
# A pasta do lote tem: tarefas.json e exes\<sha256>.exe (os executáveis de teste).
param(
    [string]$Lote = '',
    [ValidateSet('abortar', 'marcar')][string]$AoVoltar = 'marcar',
    [switch]$EsperarOcioso,        # só começa cada execução com o PC parado (como o modo contínuo)
    [string]$Saida = '',           # pasta onde gravar o zip de resultados (padrão: ao lado do script)
    [string]$Jogo = '', [string]$Trabalho = '', [string]$Nome = '', [string]$Config = ''
)
. (Join-Path $PSScriptRoot 'comum.ps1')
if (-not $Lote) { $Lote = Join-Path $PSScriptRoot 'lote' }
if (-not $Saida) { $Saida = $PSScriptRoot }
if (-not $Config) { $Config = Join-Path $PSScriptRoot 'config.json' }
$arquivoParar = Join-Path $PSScriptRoot 'PARAR'
Remove-Item -LiteralPath $arquivoParar -Force -ErrorAction SilentlyContinue
$arqTarefas = Join-Path $Lote 'tarefas.json'
if (-not (Test-Path -LiteralPath $arqTarefas)) { Write-Host "Não achei $arqTarefas" -ForegroundColor Red; exit 1 }

$exclusao = Enter-ExclusaoKit
if (-not $exclusao) { Write-Host 'Já existe um trabalhador (ou um lote) do kit rodando nesta máquina. Saindo.' -ForegroundColor Yellow; exit 2 }

try {
    $cfg = Get-KitConfig -Arquivo $Config -SemServidor -Jogo $Jogo -Trabalho $Trabalho -Nome $Nome
    Initialize-Limpeza $cfg
    [void](Initialize-KitNativo)
    $info = Get-InfoMaquina $cfg
    Write-Kit "Máquina '$($cfg.nome)': $($info.gpu), $($info.vram_mb) MB, driver $($info.driver); $($info.cpu); $($info.ram_gb) GB RAM" 'Cyan'

    # Confere TODAS as tarefas antes de rodar a primeira.
    $brutas = @((Read-Json $arqTarefas).tarefas)
    $tarefas = @(); $reps = @{}
    foreach ($b in $brutas) {
        $t = ConvertTo-TarefaValida $b
        if ($t.tipo -ne 'medir') { continue }
        $n = 1; [void][int]::TryParse([string]$b.repeticoes, [ref]$n); if ($n -lt 1) { $n = 1 }; if ($n -gt 20) { $n = 20 }
        $tarefas += , $t; $reps[$t.id] = $n
    }
    if ($tarefas.Count -eq 0) { throw 'o lote não tem tarefas' }
    $total = ($reps.Values | Measure-Object -Sum).Sum
    $minutos = [Math]::Ceiling((($tarefas | ForEach-Object { $_.segundos * $reps[$_.id] } | Measure-Object -Sum).Sum) / 60)
    Write-Kit "$($tarefas.Count) tarefa(s), $total execução(ões), cerca de $minutos min (mais o aquecimento). Não use o PC enquanto roda." 'Cyan'
    Write-Kit 'Para parar: feche esta janela, aperte Ctrl+C ou rode parar.cmd.'

    $feitas = @{}; foreach ($t in $tarefas) { $feitas[$t.id] = 0 }
    $falhas = @{}; foreach ($t in $tarefas) { $falhas[$t.id] = 0 }
    $zips = @(); $parou = $false
    # Rodadas intercaladas (A, B, A, B...) para que a deriva da máquina pese igual nas variantes.
    while (-not $parou) {
        $pendentes = @($tarefas | Where-Object { $feitas[$_.id] -lt $reps[$_.id] -and $falhas[$_.id] -lt 2 })
        if ($pendentes.Count -eq 0) { break }
        foreach ($t in $pendentes) {
            if (Test-Path -LiteralPath $arquivoParar) { $parou = $true; break }
            while (Test-OutroJogo $cfg) { Write-Kit 'Há um victory/jogo aberto; espero ele fechar.' 'DarkYellow'; Start-Sleep -Seconds 20 }
            if ($EsperarOcioso) { while (-not (Test-PcLivre $cfg).livre) { if (Test-Path -LiteralPath $arquivoParar) { break }; Start-Sleep -Seconds 15 } }
            $estado = Get-Estado $cfg
            $exe = Get-Executavel $cfg $t (Join-Path $Lote 'exes')
            $save = Get-PastaSave $cfg $t (Join-Path $Lote 'exes')
            $aquec = ($estado.aquecidos -notcontains (Get-ChaveAquecimento $t))
            Write-Kit "Tarefa '$($t.nome)' $($feitas[$t.id] + 1)/$($reps[$t.id]) (Series $($t.perfil.ToUpper()), $($t.segundos) s)$(if ($aquec) { ' - AQUECIMENTO do cache' })" 'Cyan'
            if ($t.descricao) { Write-Kit "  O que esta versão testa: $($t.descricao)" 'Gray' }
            $m = Invoke-Medicao -Cfg $cfg -Tarefa $t -ExePath $exe -PastaSave $save -Aquecimento $aquec -Maquina $info -AoVoltar $AoVoltar -ArquivoParar $arquivoParar
            if ($m.abortado) {
                if ($m.saida -eq 'parado') { $parou = $true; break }
                Write-Kit 'Alguém mexeu no PC: execução descartada; espero 2 min e repito.' 'DarkYellow'; Start-Sleep -Seconds 120; continue
            }
            $zips += $m.zip
            Write-Kit "  $($m.resultado.linha_resumo.Trim())" 'White'
            if ($aquec) { if ($m.chegou_ao_fim) { $estado.aquecidos = @($estado.aquecidos) + (Get-ChaveAquecimento $t); Save-Estado $cfg $estado } else { $falhas[$t.id]++ } }
            elseif ($m.resultado.resumo) { $feitas[$t.id]++ }
            else { $falhas[$t.id]++; $feitas[$t.id]++ }
            Start-Sleep -Seconds 5
        }
    }

    if ($zips.Count -gt 0) {
        $itens = [ordered]@{}; foreach ($z in $zips) { $itens[(Split-Path $z -Leaf)] = $z }
        $final = Join-Path $Saida ("resultados-$($cfg.nome)-" + (Get-Date -Format 'yyyyMMdd-HHmm') + '.zip')
        New-ZipDeArquivos $final $itens
        foreach ($z in $zips) { Move-Item -LiteralPath $z -Destination (Join-Path $cfg.trabalho "enviados\$(Split-Path $z -Leaf)") -Force }
        Write-Host ''
        Write-Kit "PRONTO. Mande este arquivo de volta: $final ($([int]((Get-Item $final).Length / 1KB)) KB)" 'Green'
    } else { Write-Kit 'Nenhuma execução terminou; nada para enviar.' 'Yellow' }
} catch {
    Write-Kit "ERRO: $($_.Exception.Message)" 'Red'
    exit 1
} finally {
    Get-ChildItem env:VICTORY_* -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item "env:$($_.Name)" }
    Remove-Item -LiteralPath $arquivoParar -Force -ErrorAction SilentlyContinue
    try { $exclusao.ReleaseMutex() } catch {}
}
