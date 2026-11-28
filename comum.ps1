# comum.ps1 - funções partilhadas pelo trabalhador (worker.ps1), pelo modo sem servidor
# (rodar-lote.ps1) e pelos scripts do orquestrador. PowerShell 5.1 puro.
# Este arquivo precisa estar em UTF-8 COM BOM (o PowerShell 5.1 lê sem BOM como ANSI).

$ErrorActionPreference = 'Stop'
$script:KitVersao   = 21
$script:KitRaiz     = $PSScriptRoot
# Kit 18: servidor usado por quem entra SEM convite (o endereço e o certificado são públicos de qualquer jeito).
$script:ServidorAberto = [ordered]@{ url = 'https://131.196.198.65:8443'; pin = 'e8f1f98ee4de4c9efeffc9a241476285071939fc715735d8df1ce833647e709d' }
$script:TextoPrivacidade = @(
    'Ajudar a otimizar o GTA VI no PC.'
    'Enquanto a fila de testes estiver ligada, o seu PC roda medições automáticas do jogo e manda os números para o nosso servidor.'
    'O que é enviado: modelo da placa de vídeo, do processador e quantidade de memória; versão do Windows e do driver de vídeo;'
    '  os números de desempenho de cada medição; três imagens só da janela do jogo, reduzidas.'
    'O que NÃO é enviado: seu nome, nome de usuário do Windows, nome do computador, seus arquivos, caminhos de pastas.'
    '  O seu PC é identificado só por um código aleatório criado agora.'
    'O servidor não registra o seu endereço IP: guarda só um código embaralhado, para limitar abuso.'
    'Para sair, feche esta janela ou use "Sair da fila" no launcher.cmd: a medição em andamento termina e nada mais é enviado.'
)
$script:Inv         = [Globalization.CultureInfo]::InvariantCulture
$script:TituloId    = '7952987A'
$script:NomeJogoExe = 'game_scarlett_master.exe'
$script:Utf8SemBom  = New-Object Text.UTF8Encoding($false)
# Variáveis que o kit define sozinho: uma tarefa nunca pode mexer nelas.
$script:VarsReservadas = @('VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR', 'VICTORY_KEYS', 'VICTORY_CONFIG')
$script:ArquivoLogKit = $null
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
try { if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = $script:Utf8SemBom } } catch {}   # saída para arquivo: UTF-8

function Write-Kit {
    param([string]$Texto, [string]$Cor = 'Gray')
    $linha = "$(Get-Date -Format 'HH:mm:ss') $Texto"
    Write-Host $linha -ForegroundColor $Cor
    if ($script:ArquivoLogKit) { try { [IO.File]::AppendAllText($script:ArquivoLogKit, "$(Get-Date -Format 'yyyy-MM-dd') $linha`r`n", $script:Utf8SemBom) } catch {} }
}

function Read-Json([string]$Arquivo) {
    if (-not (Test-Path -LiteralPath $Arquivo)) { return $null }
    return ([IO.File]::ReadAllText($Arquivo, [Text.Encoding]::UTF8) | ConvertFrom-Json)
}

function Write-Json([string]$Arquivo, $Objeto) {
    $txt = ConvertTo-Json -InputObject $Objeto -Depth 12
    $tmp = "$Arquivo.tmp"
    [IO.File]::WriteAllText($tmp, $txt, $script:Utf8SemBom)
    Move-Item -LiteralPath $tmp -Destination $Arquivo -Force
}

function Get-Sha256([string]$Arquivo) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $fs = [IO.File]::OpenRead($Arquivo)
    try { return (-join ($sha.ComputeHash($fs) | ForEach-Object { $_.ToString('x2') })) } finally { $fs.Dispose(); $sha.Dispose() }
}

function Format-Num([double]$Valor, [string]$Formato = '0.0') { return $Valor.ToString($Formato, $script:Inv) }

# ---------------------------------------------------------------------------------------------
# Código nativo: silenciar o áudio do processo, print da janela em JPEG reduzido, detecção de uso
# do PC, manter a máquina acordada e fixação de certificado HTTPS.
# ---------------------------------------------------------------------------------------------
$script:NativoOk = $false
function Initialize-KitNativo {
    if ($script:NativoOk) { return $true }
    if ('KitNativo' -as [type]) { $script:NativoOk = $true; return $true }
    try {
        Add-Type -ErrorAction Stop -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Drawing.Drawing2D; using System.Drawing.Imaging;
using System.Net; using System.Runtime.InteropServices; using System.Security.Cryptography;
public static class KitNativo {
  // ---- áudio: silencia só a sessão do processo do jogo no mixer do Windows ----
  [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class Enumerador {}
  [Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDeviceEnumerator { int _0(); [PreserveSig] int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice dev); }
  [Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDevice { [PreserveSig] int Activate(ref Guid iid, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
  [Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IAudioSessionManager2 { int _0(); int _1(); [PreserveSig] int GetSessionEnumerator(out IAudioSessionEnumerator e); }
  [Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IAudioSessionEnumerator { [PreserveSig] int GetCount(out int n); [PreserveSig] int GetSession(int i, [MarshalAs(UnmanagedType.IUnknown)] out object s); }
  [Guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IAudioSessionControl2 { int _0(); int _1(); int _2(); int _3(); int _4(); int _5(); int _6(); int _7(); int _8(); int _9(); int _10(); [PreserveSig] int GetProcessId(out uint pid); }
  [Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface ISimpleAudioVolume { int _0(); int _1(); [PreserveSig] int SetMute(bool mute, ref Guid ctx); }
  public static bool Silenciar(uint pid) {
    var en = (IMMDeviceEnumerator)(new Enumerador()); IMMDevice dev; if (en.GetDefaultAudioEndpoint(0, 1, out dev) != 0) return false;
    Guid iid = typeof(IAudioSessionManager2).GUID; object o; if (dev.Activate(ref iid, 23, IntPtr.Zero, out o) != 0) return false;
    IAudioSessionEnumerator se; if (((IAudioSessionManager2)o).GetSessionEnumerator(out se) != 0) return false;
    int n; se.GetCount(out n); bool feito = false; Guid ctx = Guid.Empty;
    for (int i = 0; i < n; i++) { object s; if (se.GetSession(i, out s) != 0) continue; uint p; ((IAudioSessionControl2)s).GetProcessId(out p);
      if (p == pid) { ((ISimpleAudioVolume)s).SetMute(true, ref ctx); feito = true; } }
    return feito; }

  // ---- print da janela do jogo (só ela), reduzido e em JPEG ----
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
  public static string SalvarJpeg(uint pid, string arquivo, int larguraMax, long qualidade) {
    SetProcessDPIAware();
    IntPtr melhor = IntPtr.Zero; int area = 0; RECT rr = new RECT();
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid && IsWindowVisible(h)) { RECT r; if (GetClientRect(h, out r)) { int a = (r.R - r.L) * (r.B - r.T); if (a > area) { area = a; melhor = h; rr = r; } } }
      return true; }, IntPtr.Zero);
    string obs = "";
    if (melhor == IntPtr.Zero || area < 10000) {
      // Janela minimizada (alguem apertou Win+D, por exemplo): restaura SEM dar foco e tenta de novo.
      IntPtr mini = IntPtr.Zero;
      EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == pid && IsWindowVisible(h) && IsIconic(h)) mini = h; return true; }, IntPtr.Zero);
      if (mini == IntPtr.Zero) return "ERRO janela do jogo nao encontrada";
      ShowWindow(mini, 4); System.Threading.Thread.Sleep(1500);
      if (!GetClientRect(mini, out rr) || (rr.R - rr.L) * (rr.B - rr.T) < 10000) return "ERRO janela do jogo minimizada";
      melhor = mini; obs = " (estava minimizada)";
    }
    int w = rr.R - rr.L, hgt = rr.B - rr.T;
    using (var b = new Bitmap(w, hgt)) {
      bool ok; using (var g = Graphics.FromImage(b)) { IntPtr dc = g.GetHdc(); ok = PrintWindow(melhor, dc, 3); g.ReleaseHdc(dc); }
      if (!ok) return "ERRO PrintWindow falhou";
      int nw = w, nh = hgt; if (w > larguraMax) { nw = larguraMax; nh = (int)Math.Round(hgt * (double)larguraMax / w); }
      ImageCodecInfo jpeg = null; foreach (var c in ImageCodecInfo.GetImageEncoders()) if (c.FormatID == ImageFormat.Jpeg.Guid) jpeg = c;
      var ps = new EncoderParameters(1); ps.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, qualidade);
      if (nw == w) { b.Save(arquivo, jpeg, ps); }
      else using (var m = new Bitmap(nw, nh)) { using (var g = Graphics.FromImage(m)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.DrawImage(b, 0, 0, nw, nh); } m.Save(arquivo, jpeg, ps); }
    }
    return w + "x" + hgt + obs; }

  // ---- uso do PC ----
  [StructLayout(LayoutKind.Sequential)] struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
  [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO p);
  [DllImport("kernel32.dll")] static extern uint GetTickCount();
  [DllImport("shell32.dll")] static extern int SHQueryUserNotificationState(out int estado);
  [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint f);
  public static double OciosoSegundos() { var i = new LASTINPUTINFO(); i.cbSize = 8; if (!GetLastInputInfo(ref i)) return 0; return unchecked(GetTickCount() - i.dwTime) / 1000.0; }
  // 1 ausente/bloqueado, 2 tela cheia, 3 jogo D3D em tela cheia, 4 apresentação, 5 normal
  public static int EstadoNotificacao() { int e; if (SHQueryUserNotificationState(out e) != 0) return 0; return e; }
  public static void ManterAcordado(bool sim) { SetThreadExecutionState(sim ? 0x80000003u : 0x80000000u); }

  // ---- HTTPS com certificado fixado (para VPS sem domínio, certificado autoassinado) ----
  public static void Fixar(HttpWebRequest req, string sha256Hex) {
    string alvo = sha256Hex.Replace(":", "").Replace(" ", "").ToLowerInvariant();
    req.ServerCertificateValidationCallback = (s, cert, chain, erros) => {
      if (cert == null) return false;
      using (var sha = SHA256.Create()) { string h = BitConverter.ToString(sha.ComputeHash(cert.GetRawCertData())).Replace("-", "").ToLowerInvariant(); return h == alvo; } };
  }
}
'@
        $script:NativoOk = $true
    } catch {
        Write-Kit "Aviso: não consegui preparar as funções nativas ($($_.Exception.Message))." 'Yellow'
        $script:NativoOk = $false
    }
    return $script:NativoOk
}

# ---------------------------------------------------------------------------------------------
# Assinatura: o orquestrador assina o hash de cada executável (e de cada save) com uma chave
# privada que só existe na máquina dele. Assim, nem quem invadir o servidor consegue fazer o
# trabalhador rodar um binário que não foi publicado pelo orquestrador.
# ---------------------------------------------------------------------------------------------
function Test-Assinatura {
    param([string]$Tipo, [string]$Sha256, [string]$AssinaturaB64)
    $pub = Join-Path $script:KitRaiz 'chave-publica.xml'
    if (-not (Test-Path -LiteralPath $pub)) { throw "chave-publica.xml não encontrada ao lado dos scripts: sem ela nenhum executável é aceito." }
    if (-not $AssinaturaB64) { return $false }
    $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
    try {
        $rsa.FromXmlString([IO.File]::ReadAllText($pub))
        $dados = [Text.Encoding]::UTF8.GetBytes("kit-victory $Tipo $Sha256")
        try { $sig = [Convert]::FromBase64String($AssinaturaB64) } catch { return $false }
        return $rsa.VerifyData($dados, 'SHA256', $sig)
    } finally { $rsa.Dispose() }
}

# Confere uma tarefa vinda do servidor (ou de um arquivo de lote) e devolve uma cópia só com os
# campos conhecidos. Qualquer coisa fora do formato derruba a tarefa: o trabalhador só sabe rodar
# "victory.exe run <jogo> --execute [--console series-s]" com variáveis VICTORY_*.
# O que a build testa: texto só informativo, mostrado a quem roda (sem caracteres de controle, até 200).
function Get-DescricaoLimpa($v) { $s = ([string]$v) -replace '[\x00-\x1f\x7f]', ''; $s = $s.Trim(); if ($s.Length -gt 200) { $s = $s.Substring(0, 200) }; return $s }

# Kit 19: roteiros de teclas além do Enter da intro. Lista FECHADA, escrita aqui (arquivo assinado): o servidor só
# escolhe o nome. cidade-andar = o mesmo da fila-CIDADE local (anda W por 15 s e vira J/L, de 200 a 340 s).
$script:Roteiros = [ordered]@{
    'cidade-andar' = ((@(for ($t = 200; $t -lt 340; $t += 20) { "$t-$($t + 14):W"; "$($t + 15)-$($t + 17):$(if (($t / 20) % 2) { 'J' } else { 'L' })" })) -join ',')
}

function ConvertTo-TarefaValida {
    param($T)
    $id = [string]$T.id
    if ($id -cnotmatch '^[A-Za-z0-9._-]{1,64}$') { throw "id de tarefa inválido" }
    $tipo = if ($T.tipo) { [string]$T.tipo } else { 'medir' }
    if ($tipo -eq 'log') {
        $de = [string]$T.de
        if ($de -cnotmatch '^[A-Za-z0-9._-]{1,120}$') { throw "pedido de log com execução inválida" }
        return [ordered]@{ id = $id; tipo = 'log'; de = $de; nome = "log-$de" }
    }
    if ($tipo -eq 'jogo') { return [ordered]@{ id = $id; tipo = 'jogo'; nome = 'jogo' } }   # sessão de jogo mais recente + saves do jogar
    if ($tipo -eq 'preparar') {
        # Kit 13: roda um script FIXO que veio no pacote assinado do kit; do servidor só vem o nome da ação (lista fechada).
        $acao = [string]$T.acao
        if ($script:AcoesPreparar -cnotcontains $acao) { throw "ação de preparo desconhecida: $acao" }
        return [ordered]@{ id = $id; tipo = 'preparar'; acao = $acao; nome = "preparar-$acao" }
    }
    if ($tipo -ne 'medir') { throw "tipo de tarefa desconhecido: $tipo" }
    $nome = [string]$T.nome
    if ($nome -cnotmatch '^[A-Za-z0-9._-]{1,48}$') { throw "nome de tarefa inválido" }
    $exe = [string]$T.exe
    if ($exe -cnotmatch '^[0-9a-f]{64}$') { throw "hash do executável inválido" }
    if (-not (Test-Assinatura 'exe' $exe ([string]$T.exe_assinatura))) { throw "assinatura do executável não confere: tarefa recusada" }
    $perfil = ([string]$T.perfil).ToLowerInvariant()
    if ($perfil -notin @('x', 's')) { throw "perfil inválido (use x ou s)" }
    $seg = 0; if (-not [int]::TryParse([string]$T.segundos, [ref]$seg) -or $seg -lt 20 -or $seg -gt 14400) { throw "duração inválida" }
    $prints = @()
    foreach ($p in @($T.prints)) { if ($null -eq $p) { continue }; $v = 0; if (-not [int]::TryParse([string]$p, [ref]$v) -or $v -lt 1 -or $v -gt $seg) { throw "segundo de print inválido" }; $prints += $v }
    if ($prints.Count -gt 12) { throw "prints demais" }
    $teclas = [ordered]@{ de = 0; ate = -1; cada = 3 }
    if ($T.teclas) {
        foreach ($k in 'de', 'ate', 'cada') { $v = 0; if (-not [int]::TryParse([string]$T.teclas.$k, [ref]$v)) { throw "teclas inválidas" }; $teclas[$k] = $v }
        if ($teclas.cada -lt 1 -or $teclas.de -lt 0 -or $teclas.ate -gt $seg) { throw "teclas inválidas" }
    }
    $env = [ordered]@{}
    if ($T.env) {
        $props = if ($T.env -is [Collections.IDictionary]) { $T.env.GetEnumerator() | ForEach-Object { [pscustomobject]@{ Name = $_.Key; Value = $_.Value } } } else { $T.env.PSObject.Properties }
        foreach ($p in $props) {
            $n = [string]$p.Name; $v = [string]$p.Value
            if ($n -cnotmatch '^VICTORY_[A-Z0-9_]{1,60}$') { throw "variável recusada (só VICTORY_*): $n" }
            if ($script:VarsReservadas -contains $n) { throw "variável reservada do kit: $n" }
            if ($v -cnotmatch '^[A-Za-z0-9_.,:=+-]{0,256}$' -or $v.Contains('..')) { throw "valor recusado para $n" }
            if ($n -ceq 'VICTORY_STREAMLINE_DIR' -and $v -cne 'kit') { throw "VICTORY_STREAMLINE_DIR só aceita o valor 'kit' (a pasta que o preparar streamline baixou nesta máquina)" }
            if ($n -ceq 'VICTORY_FIDELITYFX_DIR' -and $v -cne 'kit') { throw "VICTORY_FIDELITYFX_DIR só aceita o valor 'kit' (a pasta que o preparar fidelityfx baixou nesta máquina)" }
            $env[$n] = $v
        }
        if ($env.Count -gt 64) { throw "variáveis demais" }
    }
    $save = [string]$T.save
    if ($save) {
        if ($save -cnotmatch '^[0-9a-f]{64}$') { throw "hash do save inválido" }
        if (-not (Test-Assinatura 'save' $save ([string]$T.save_assinatura))) { throw "assinatura do save não confere" }
    }
    # Arquivos acompanhantes do executável (ex.: D3D12\D3D12Core.dll do Agility SDK): lista fechada de
    # pastas, só .dll, cada um com SHA-256, e o conjunto inteiro assinado junto com o hash do exe.
    $acomp = @()
    foreach ($a in @($T.acompanha)) {
        if ($null -eq $a) { continue }
        $c = ([string]$a.caminho).Replace('\', '/'); $s = [string]$a.sha256
        if (-not (Test-CaminhoAcompanhante $c)) { throw "arquivo acompanhante recusado: $c" }
        if ($s -cnotmatch '^[0-9a-f]{64}$') { throw "hash de acompanhante inválido" }
        if ($acomp | Where-Object { $_.caminho -ieq $c }) { throw "acompanhante repetido: $c" }
        $acomp += [ordered]@{ caminho = $c; sha256 = $s }
    }
    if ($acomp.Count -gt 8) { throw "acompanhantes demais" }
    $acomp = @($acomp | Sort-Object { $_.caminho })
    if ($acomp.Count -gt 0 -and -not (Test-Assinatura 'conjunto' (Get-TextoConjunto $exe $acomp) ([string]$T.acompanha_assinatura))) { throw "assinatura dos arquivos acompanhantes não confere: tarefa recusada" }
    # Trechos de texto a procurar no log do jogo (busca literal): guarda-se a última linha de cada um.
    # Vêm do servidor; só escolhem linhas do próprio log, que passam pela mesma limpeza de caminhos.
    $chaves = @()
    foreach ($c in @($T.linhas_chave)) {
        if ($null -eq $c) { continue }
        $c = [string]$c
        if ($c.Length -lt 3 -or $c.Length -gt 160 -or $c -match '[\x00-\x1f\x7f]') { throw "padrão de linha-chave inválido" }
        if ($chaves -cnotcontains $c) { $chaves += $c }
    }
    if ($chaves.Count -gt 60) { throw "padrões de linha-chave demais" }
    $roteiro = [string]$T.roteiro
    if ($roteiro -and -not $script:Roteiros.Contains($roteiro)) { throw "roteiro de teclas desconhecido: $roteiro" }
    return [ordered]@{ id = $id; tipo = 'medir'; nome = $nome; exe = $exe; perfil = $perfil; segundos = $seg
                       prints = @($prints | Sort-Object); teclas = $teclas; env = $env; save = $save; acompanha = $acomp; linhas_chave = $chaves; descricao = (Get-DescricaoLimpa $T.descricao)
                       roteiro = $roteiro }
}

# Pastas (ao lado do victory.exe) em que um acompanhante pode ficar. Lista fechada.
$script:PastasAcompanhantes = @('D3D12')
function Test-CaminhoAcompanhante([string]$Caminho) {
    if ($Caminho.Contains('..') -or $Caminho.Contains('\') -or $Caminho.Contains(':')) { return $false }
    $partes = $Caminho.Split('/')
    if ($partes.Count -ne 2) { return $false }
    if ($script:PastasAcompanhantes -cnotcontains $partes[0]) { return $false }
    return ($partes[1] -cmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}\.dll$')
}
function Get-TextoConjunto([string]$Exe, $Lista) {
    return "$Exe " + ((@($Lista) | Sort-Object { $_.caminho } | ForEach-Object { "$($_.caminho)=$($_.sha256)" }) -join ';')
}
function Get-IdConjunto($Tarefa) {
    if (@($Tarefa.acompanha).Count -eq 0) { return $Tarefa.exe }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $h = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes((Get-TextoConjunto $Tarefa.exe $Tarefa.acompanha))) | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
    return "$($Tarefa.exe)-$($h.Substring(0, 12))"
}

# ---------------------------------------------------------------------------------------------
# Identificação da máquina (nada pessoal: placa, memória de vídeo, driver, CPU, RAM, Windows).
# ---------------------------------------------------------------------------------------------
function Get-InfoMaquina {
    param($Cfg)
    $vramReg = @{}
    try {
        $classe = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        foreach ($k in (Get-ChildItem -LiteralPath $classe -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
            $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
            if ($p -and $p.DriverDesc) { $q = $p.'HardwareInformation.qwMemorySize'; if ($q) { $vramReg[[string]$p.DriverDesc] = [int64]$q } }
        }
    } catch {}
    $placas = @()
    foreach ($v in @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)) {
        $bytes = if ($vramReg.ContainsKey([string]$v.Name)) { $vramReg[[string]$v.Name] } else { [int64]$v.AdapterRAM }
        $placas += [ordered]@{ nome = [string]$v.Name; vram_mb = [int][Math]::Round($bytes / 1MB); driver = [string]$v.DriverVersion
                               driver_data = $(if ($v.DriverDate) { ([datetime]$v.DriverDate).ToString('yyyy-MM-dd') } else { '' }) }
    }
    $principal = $placas | Sort-Object { $_.vram_mb } -Descending | Select-Object -First 1
    $cpu = @(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue)[0]
    $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $gpuNome = if ($principal) { $principal.nome } else { '?' }
    $fab = if ($gpuNome -match 'NVIDIA|GeForce|RTX|GTX') { 'nvidia' } elseif ($gpuNome -match 'AMD|Radeon') { 'amd' } elseif ($gpuNome -match 'Intel|Arc') { 'intel' } else { '?' }
    $disco = '?'; $livre = 0
    try {
        $letra = ([IO.Path]::GetPathRoot($Cfg.trabalho)).Substring(0, 1)
        $livre = [Math]::Round((Get-PSDrive $letra).Free / 1GB, 1)
        $num = (Get-Partition -DriveLetter $letra -ErrorAction Stop).DiskNumber
        $pd = Get-PhysicalDisk -ErrorAction Stop | Where-Object { $_.DeviceId -eq "$num" } | Select-Object -First 1
        if ($pd) { $disco = "$($pd.MediaType)/$($pd.BusType)" }
    } catch {}
    $tela = '?'
    try { Add-Type -AssemblyName System.Windows.Forms; $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $tela = "$($b.Width)x$($b.Height)" } catch {}
    return [ordered]@{
        nome = [string]$Cfg.nome; kit = $script:KitVersao
        gpu = $gpuNome; fabricante = $fab; vram_mb = $(if ($principal) { $principal.vram_mb } else { 0 })
        driver = $(if ($principal) { $principal.driver } else { '' }); driver_data = $(if ($principal) { $principal.driver_data } else { '' })
        placas = @($placas)
        cpu = $(if ($cpu) { ([string]$cpu.Name).Trim() } else { '?' }); nucleos = $(if ($cpu) { [int]$cpu.NumberOfCores } else { 0 }); threads = $(if ($cpu) { [int]$cpu.NumberOfLogicalProcessors } else { 0 })
        ram_gb = $(if ($cs) { [int][Math]::Round($cs.TotalPhysicalMemory / 1GB) } else { 0 })
        windows = $(if ($os) { "$($os.Caption) $($os.Version)".Trim() } else { '?' })
        disco_trabalho = $disco; livre_gb = $livre; tela = $tela
    }
}

# ---------------------------------------------------------------------------------------------
# Configuração da máquina (primeira execução pergunta; depois fica em config.json ao lado).
# ---------------------------------------------------------------------------------------------
function Find-PastasJogo {
    $cand = @('C:\Jogos\Jogo')
    foreach ($d in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | Where-Object { $_.Free -ne $null -and $_.Root -match '^[A-Z]:\\$' })) {
        foreach ($n1 in @(Get-ChildItem -LiteralPath $d.Root -Directory -ErrorAction SilentlyContinue)) {
            if ($n1.Name -match '^(Windows|Program Files|ProgramData|\$)') { continue }
            $cand += $n1.FullName
            foreach ($n2 in @(Get-ChildItem -LiteralPath $n1.FullName -Directory -ErrorAction SilentlyContinue | Select-Object -First 200)) {
                $cand += $n2.FullName
                foreach ($n3 in @(Get-ChildItem -LiteralPath $n2.FullName -Directory -ErrorAction SilentlyContinue | Select-Object -First 50)) { $cand += $n3.FullName }
            }
        }
    }
    return @($cand | Where-Object { Test-Path -LiteralPath (Join-Path $_ $script:NomeJogoExe) } | Select-Object -Unique)
}
# A primeira pasta com o pacote COMPLETO; se nenhuma estiver completa, a primeira com o exe.
function Find-PastaJogo {
    $todas = @(Find-PastasJogo)
    foreach ($c in $todas) { if ((Test-PastaJogo $c).ok) { return $c } }
    if ($todas.Count) { return $todas[0] }
    return ''
}

# Arquivos do pacote que o victory carrega junto com o exe. Sem eles o jogo fecha em ~2 s com
# "the title's own DLLs are missing" (caso do pcsophia, kit 10). As .rpf são os dados do jogo:
# a falta delas é só aviso (o nome pode mudar entre versões).
$script:PacoteEssenciais = @('MicrosoftGame.Config', 'XboxBvhBuilder.dll', 'amd_fidelityfx_loader_xbox.dll', 'libHttpClient.GDK.dll', 'Bink2Scarlett.dll')
$script:PacoteDados = @('common.rpf', 'data.rpf', 'levels.rpf', 'audio.rpf', 'anim.rpf', 'script.rpf', 'shaders.rpf', 'textures.rpf', 'packs.rpf', 'navmeshes.rpf', 'movies.rpf')

function Test-PastaJogo([string]$Pasta) {
    $r = [ordered]@{ ok = $false; faltam = @(); faltam_dados = @(); vazios = @() }
    if (-not $Pasta -or -not (Test-Path -LiteralPath $Pasta -PathType Container)) { $r.faltam = @('(a pasta não existe)'); return $r }
    foreach ($n in @($script:NomeJogoExe) + $script:PacoteEssenciais) { if (-not (Test-Path -LiteralPath (Join-Path $Pasta $n) -PathType Leaf)) { $r.faltam += $n } }
    foreach ($n in $script:PacoteDados) {
        $f = Join-Path $Pasta $n
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { $r.faltam_dados += $n } elseif ((Get-Item -LiteralPath $f).Length -eq 0) { $r.vazios += $n }
    }
    $r.ok = ($r.faltam.Count -eq 0)
    return $r
}

# Caminho para mostrar/enviar: sem o nome de usuário do Windows (o resto do caminho fica, é o que interessa aqui).
function Get-CaminhoLimpo([string]$Caminho) {
    $c = [string]$Caminho
    if ($env:USERPROFILE -and $c.StartsWith($env:USERPROFILE, [StringComparison]::OrdinalIgnoreCase)) { $c = '<PERFIL>' + $c.Substring($env:USERPROFILE.Length) }
    $c = [regex]::Replace($c, '([A-Za-z]:\\(?:Users|Usuarios|Usuários)\\)[^\\]+', '$1<USUARIO>', 'IgnoreCase')
    if ($env:USERNAME -and $env:USERNAME.Length -ge 3) { $c = [regex]::Replace($c, '(?<![A-Za-z0-9])' + [regex]::Escape($env:USERNAME) + '(?![A-Za-z0-9])', '<USUARIO>', 'IgnoreCase') }
    return $c
}

# Diagnóstico da pasta do jogo (texto): o que falta, o que tem, e onde mais o jogo aparece no PC.
function Get-DiagnosticoPasta([string]$Pasta, [switch]$ProcurarOutras) {
    $l = New-Object Collections.ArrayList
    $tp = Test-PastaJogo $Pasta
    [void]$l.Add("Pasta do jogo: $(Get-CaminhoLimpo $Pasta)")
    if ($tp.ok) { [void]$l.Add('Arquivos essenciais: todos presentes.') }
    else { [void]$l.Add("FALTAM (o jogo não abre sem eles): $($tp.faltam -join ', ')") }
    if ($tp.faltam_dados.Count) { [void]$l.Add("Dados que não achei: $($tp.faltam_dados -join ', ')") }
    if ($tp.vazios.Count) { [void]$l.Add("Dados com 0 bytes (cópia interrompida?): $($tp.vazios -join ', ')") }
    if (Test-Path -LiteralPath $Pasta -PathType Container) {
        $exe = Join-Path $Pasta $script:NomeJogoExe
        if (Test-Path -LiteralPath $exe) { $fi = Get-Item -LiteralPath $exe; [void]$l.Add("Executável: $($fi.Length) bytes, sha256 $((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.Substring(0, 16).ToLower())") }
        $arqs = @(Get-ChildItem -LiteralPath $Pasta -File -Force -ErrorAction SilentlyContinue)
        $dirs = @(Get-ChildItem -LiteralPath $Pasta -Directory -Force -ErrorAction SilentlyContinue)
        [void]$l.Add("Conteúdo: $($arqs.Count) arquivo(s), $([Math]::Round((($arqs | Measure-Object Length -Sum).Sum) / 1GB, 2)) GB; subpastas: $(@($dirs | ForEach-Object { $_.Name }) -join ', ')")
        foreach ($a in ($arqs | Sort-Object Name | Select-Object -First 80)) { [void]$l.Add("  $($a.Name)  $($a.Length)") }
        # Erro comum: o pacote ficou numa subpasta (zip extraído dentro de outra pasta) ou na pasta de cima.
        foreach ($n in $tp.faltam) {
            if ($n -like '(*') { continue }
            $achou = @(Get-ChildItem -LiteralPath $Pasta -Recurse -Depth 3 -Filter $n -File -Force -ErrorAction SilentlyContinue | Select-Object -First 3)
            $pai = Split-Path -Parent $Pasta; if ($pai -and (Test-Path -LiteralPath (Join-Path $pai $n))) { $achou += Get-Item -LiteralPath (Join-Path $pai $n) }
            foreach ($a in $achou) { [void]$l.Add("  -> $n está em: $(Get-CaminhoLimpo $a.DirectoryName)") }
        }
    }
    if ($ProcurarOutras) {
        $outras = @(Find-PastasJogo | Where-Object { $_.TrimEnd('\') -ne ([string]$Pasta).TrimEnd('\') })
        foreach ($o in $outras) { $t2 = Test-PastaJogo $o; [void]$l.Add("Outra pasta com o jogo: $(Get-CaminhoLimpo $o) -> $(if ($t2.ok) { 'COMPLETA' } else { "faltam $($t2.faltam -join ', ')" })") }
        if (-not $outras.Count) { [void]$l.Add('Nenhuma outra pasta com o jogo nos discos (até 3 níveis).') }
    }
    return @($l)
}

function Read-Convite([string]$Convite) {
    $c = $Convite.Trim()
    if ($c -notmatch '^KV1\.([A-Za-z0-9+/=_-]+)$') { throw "convite inválido (deve começar com KV1.)" }
    $j = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Matches[1])) | ConvertFrom-Json
    return [ordered]@{ url = [string]$j.url; token = [string]$j.token; pin = [string]$j.pin }
}

function Test-UrlSegura([string]$Url) {
    $u = [Uri]$Url
    if ($u.Scheme -eq 'https') { return $true }
    return ($u.Scheme -eq 'http' -and $u.Host -in @('localhost', '127.0.0.1'))   # http só no teste local
}

function Get-KitConfig {
    param([string]$Arquivo, [switch]$SemServidor, [string]$Convite, [string]$Jogo, [string]$Trabalho, [string]$Nome, [switch]$Aberto)
    $cfg = Read-Json $Arquivo
    $h = [ordered]@{ nome = ''; jogo = ''; trabalho = ''; url = ''; token = ''; pin = ''; ocioso_minutos = 0; ignorar_outros_victory = $false; exe_nome = 'victory.exe'; aberto = $false; classe = '' }
    if ($cfg) { foreach ($p in $cfg.PSObject.Properties) { $h[$p.Name] = $p.Value } }
    $mudou = $false
    if ($Jogo) { $h.jogo = $Jogo; $mudou = $true }
    if ($Trabalho) { $h.trabalho = $Trabalho; $mudou = $true }
    if ($Nome) { $h.nome = $Nome; $mudou = $true }
    if ($Convite) { $c = Read-Convite $Convite; $h.url = $c.url; $h.token = $c.token; $h.pin = $c.pin; $h.aberto = $false; $h.classe = 'convidada'; $mudou = $true }
    if ($Aberto -and -not $h.token) { $h.aberto = $true; $mudou = $true }   # kit 18: o launcher já mostrou a tela de privacidade

    $precisaPasta = (-not $h.jogo -or -not (Test-Path -LiteralPath (Join-Path $h.jogo $script:NomeJogoExe)))
    if (-not $precisaPasta -and -not $h.jogo_incompleta_aceita -and -not (Test-PastaJogo $h.jogo).ok) {
        # Kit 11: o exe sozinho não basta (o jogo fecha em 2 s sem as DLLs do pacote). Mostra o que falta e pergunta de novo.
        Write-Host ''; Write-Host 'A pasta do jogo configurada está INCOMPLETA:' -ForegroundColor Yellow
        foreach ($x in (Get-DiagnosticoPasta $h.jogo) | Select-Object -First 4) { Write-Host "  $x" -ForegroundColor Yellow }
        $precisaPasta = $true
    }
    if ($precisaPasta) {
        Write-Host ''; Write-Host 'Procurando a pasta do jogo (com o pacote completo)...'
        $achada = Find-PastaJogo
        while ($true) {
            $r = Read-Host "Pasta do jogo (onde está $($script:NomeJogoExe) e as DLLs do pacote)$(if ($achada) { " [Enter = $achada]" })"
            if (-not $r) { $r = $achada }
            $r = ([string]$r).Trim().Trim('"').TrimEnd('\')
            if ($r -and (Test-Path -LiteralPath (Join-Path $r $script:NomeJogoExe))) {
                $tp = Test-PastaJogo $r
                if ($tp.ok) { $h.jogo = $r; $h.jogo_incompleta_aceita = $false; break }
                Write-Host "Nessa pasta faltam: $($tp.faltam -join ', '). Copie TODOS os arquivos do pacote do jogo para junto do $($script:NomeJogoExe)." -ForegroundColor Yellow
                foreach ($x in (Get-DiagnosticoPasta $r) | Where-Object { $_ -like '  -> *' }) { Write-Host $x -ForegroundColor Yellow }
                if ((Read-Host 'Usar essa pasta assim mesmo? O jogo não vai abrir. (s/N)') -match '^[sS]') { $h.jogo = $r; $h.jogo_incompleta_aceita = $true; break }
                continue
            }
            Write-Host "Não achei $($script:NomeJogoExe) nessa pasta." -ForegroundColor Yellow
        }
        $mudou = $true
    }
    if (-not $h.trabalho) {
        Write-Host ''
        Write-Host 'Pasta de trabalho: guarda o cache de shaders (uns 10 GB), os logs e os executáveis de teste.'
        Write-Host 'Escolha um disco RÁPIDO (SSD/NVMe) com pelo menos 20 GB livres.'
        $sug = 'C:\victory-kit'
        $r = Read-Host "Pasta de trabalho [Enter = $sug]"
        if (-not $r) { $r = $sug }
        $h.trabalho = $r.TrimEnd('\'); $mudou = $true
    }
    if ($SemServidor) {
        if (-not $h.nome) {
            while ($h.nome -cnotmatch '^[a-z0-9-]{1,32}$') { $h.nome = (Read-Host 'Apelido desta máquina (letras minúsculas, números e hífen, ex.: pc-joao)').Trim().ToLowerInvariant() }
            $mudou = $true
        }
    } elseif ((-not $h.url -or -not $h.token) -and -not $h.aberto) {
        # Kit 18: sem convite também vale (máquina "aberta": só medições padrão, resultados marcados como não verificados).
        while ($true) {
            Write-Host ''
            $r = ([string](Read-Host 'Cole o convite que você recebeu (começa com KV1.), ou aperte Enter para participar SEM convite')).Trim()
            if ($r) { $c = Read-Convite $r; $h.url = $c.url; $h.token = $c.token; $h.pin = $c.pin; $h.classe = 'convidada'; break }
            Write-Host ''
            foreach ($l in $script:TextoPrivacidade) { Write-Host $l -ForegroundColor Cyan }
            Write-Host ''
            if ((Read-Host 'Participar? (s/N)') -match '^[sS]') { $h.aberto = $true; break }
        }
        $mudou = $true
    }
    if ($h.aberto -and -not $h.url) { $h.url = $script:ServidorAberto.url; $h.pin = $script:ServidorAberto.pin; $mudou = $true }
    if ($h.aberto -and -not $h.pedido) { $h.pedido = New-IdAleatorio 32; $mudou = $true }   # guarda o lugar na fila de espera
    if (-not $SemServidor -and -not (Test-UrlSegura $h.url)) { throw "o servidor precisa ser https:// (http só é aceito em localhost)" }
    foreach ($d in '', 'cache', 'data', 'exes', 'saves', 'logs', 'enviar', 'enviados', 'exec', 'resultados') { New-Item -ItemType Directory -Force (Join-Path $h.trabalho $d) | Out-Null }
    if ($mudou) { Write-Json $Arquivo $h }
    $script:ArquivoLogKit = Join-Path $h.trabalho 'kit.log'
    return $h
}

function New-IdAleatorio([int]$N = 32) {
    $b = New-Object byte[] $N; $g = [Security.Cryptography.RandomNumberGenerator]::Create(); try { $g.GetBytes($b) } finally { $g.Dispose() }
    $a = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
    return -join ($b | ForEach-Object { $a[$_ % $a.Length] })
}

# Kit 18: máquina sem convite pede um token ao servidor (POST /api/abrir, sem autenticação).
# Devolve @{ ok = $true } (token gravado no config), @{ espera = N } (fila de espera), ou lança erro com .fechado/.bloqueada.
function Request-RegistroAberto($Cfg, [string]$Arquivo) {
    $info = Get-InfoMaquina $Cfg
    $semToken = @{ url = $Cfg.url; token = ''; pin = $Cfg.pin }
    $r = Invoke-Api $semToken 'POST' '/api/abrir' -Json @{ pedido = [string]$Cfg.pedido; ficha = $info } -TimeoutS 30
    if ($r.status -eq 200 -and $r.json.token -and ([string]$r.json.nome) -cmatch '^ab-[0-9a-f]{8}$') {
        $Cfg.token = [string]$r.json.token; $Cfg.nome = [string]$r.json.nome; $Cfg.classe = 'aberta'
        $salvo = [ordered]@{}; foreach ($k in $Cfg.Keys) { $salvo[$k] = $Cfg[$k] }; $salvo.ocioso_minutos = 0
        Write-Json $Arquivo $salvo
        return @{ ok = $true }
    }
    if ($r.status -eq 200 -and $null -ne $r.json.espera) { return @{ espera = [int]$r.json.espera } }
    if ($r.status -eq 403 -and $r.json.fechado) { return @{ fim = 'a participação sem convite está fechada agora (tente mais tarde ou peça um convite)'; fechado = $true } }
    if ($r.status -eq 403) { return @{ fim = 'esta máquina não pode participar sem convite' } }
    if ($r.status -in @(429, 503)) { return @{ espera = 0; tarde = $true } }
    return @{ fim = "o servidor recusou o registro (HTTP $($r.status))" }
}

# Estado local: quais executáveis já aqueceram o cache nesta máquina.
function Get-Estado($Cfg) {
    $e = Read-Json (Join-Path $Cfg.trabalho 'estado.json')
    $h = @{ aquecidos = @(); jogo = $null }
    if ($e) { $h.aquecidos = @($e.aquecidos | Where-Object { $_ }); $h.jogo = $e.jogo }
    return $h
}
function Save-Estado($Cfg, $Estado) { Write-Json (Join-Path $Cfg.trabalho 'estado.json') $Estado }

# ---------------------------------------------------------------------------------------------
# Limpeza de textos: nada que saia da máquina leva caminho com nome de usuário do Windows.
# ---------------------------------------------------------------------------------------------
$script:TrocasLimpeza = $null
function Initialize-Limpeza($Cfg) {
    $t = New-Object Collections.ArrayList
    $pares = @(@($Cfg.jogo, '<JOGO>'), @($Cfg.trabalho, '<TRABALHO>'), @($script:KitRaiz, '<KIT>'), @($env:USERPROFILE, '<PERFIL>'))
    foreach ($par in ($pares | Sort-Object { -([string]$_[0]).Length })) {
        $caminho = [string]$par[0]; if (-not $caminho) { continue }
        # aceita \ ou / (o victory mistura as duas) e \\ (texto escapado)
        $re = ([regex]::Escape($caminho.TrimEnd('\'))) -replace '\\\\', '(?:\\\\|\\|/)'
        [void]$t.Add(@((New-Object regex $re, 'IgnoreCase'), $par[1]))
    }
    [void]$t.Add(@((New-Object regex '([A-Za-z]:(?:\\\\|\\|/)(?:Users|Usuarios|Usuários|Documents and Settings)(?:\\\\|\\|/))[^\\/"''<>|\r\n]+', 'IgnoreCase'), '$1<USUARIO>'))
    foreach ($nome in @($env:USERNAME, $env:COMPUTERNAME)) {
        if ($nome -and $nome.Length -ge 3) { [void]$t.Add(@((New-Object regex ('(?<![A-Za-z0-9])' + [regex]::Escape($nome) + '(?![A-Za-z0-9])'), 'IgnoreCase'), $(if ($nome -eq $env:USERNAME) { '<USUARIO>' } else { '<PC>' }))) }
    }
    $script:TrocasLimpeza = $t
}
function Clear-Texto([string]$Texto) {
    if (-not $Texto) { return $Texto }
    foreach ($par in $script:TrocasLimpeza) { $Texto = $par[0].Replace($Texto, [string]$par[1]) }
    return $Texto
}
function Limit-Texto([string]$Texto, [int]$Max) { if ($Texto.Length -gt $Max) { return $Texto.Substring(0, $Max) + ' [...]' }; return $Texto }

# ---------------------------------------------------------------------------------------------
# Resumo do log: o mesmo cálculo do victory-media.py (média dos últimos 8 registros de fps com
# mais de 100 ms/quadro, que são os da cena parada), mais as últimas linhas de fps e de erro.
# ---------------------------------------------------------------------------------------------
$script:DrawsMundo = 3000
function Get-ResumoLog {
    param([string[]]$Arquivos, [string]$Rotulo = '', [int]$Janela = 8, [string[]]$Chaves = @())
    $chaves = @($Chaves | Where-Object { $_ }); $achadas = @{}
    $reFps = New-Object regex 'host: ([\d.]+) fps, ([\d.]+) ms/frame \(([\d.]+) preparing: copies ([\d.]+) ms ([\d.]+) MB, textures ([\d.]+) ms [\d.]+ MB; ([\d.]+) on the GPU; ([\d.]+) copying back ([\d.]+) MB\), (\d+) draws/frame'
    $reUp = New-Object regex 'per frame: ([\d.]+) MB sent up in (\d+) ranges'
    $reBusy = New-Object regex 'the card about (\d+)% busy'
    $reAnsi = New-Object regex '\x1b\[[0-9;]*m'
    $reErro = New-Object regex 'ERROR|WARN|panick|removed|hung|crash', 'IgnoreCase'
    # Kit 16: FGDEBUG (uma por segundo com VICTORY_FRAMEGEN=1). A última linha engana (pode cair num trecho idle):
    # conta por estado e guarda as medianas das fg=on.
    $reFg = New-Object regex 'FGDEBUG real_fps=([\d.]+) shown_fps=([\d.]+) real_ms=([\d.]+) mult=([\d.]+) fg=(on|idle|off)'
    $fgN = @{ on = 0; idle = 0; off = 0 }; $fgOn = New-Object Collections.Generic.List[double[]]
    $todos = New-Object Collections.Generic.List[double[]]
    $filaFps = New-Object Collections.Generic.Queue[string]
    $filaQuadro = New-Object Collections.Generic.Queue[string]
    $filaErro = New-Object Collections.Generic.Queue[string]
    $up = $null; $busy = $null; $linhas = 0; $nErro = 0; $nWarn = 0; $nPanico = 0
    foreach ($arq in $Arquivos) {
        if (-not (Test-Path -LiteralPath $arq)) { continue }
        $sr = Open-LeituraPartilhada $arq
        try {
            while ($null -ne ($l = $sr.ReadLine())) {
                $linhas++
                if ($l.IndexOf([char]27) -ge 0) { $l = $reAnsi.Replace($l, '') }
                foreach ($c in $chaves) { if ($l.Contains($c)) { $achadas[$c] = $l } }
                if ($l.Contains('FGDEBUG')) {
                    $m = $reFg.Match($l)
                    if ($m.Success) {
                        $fgN[$m.Groups[5].Value]++
                        if ($m.Groups[5].Value -eq 'on') { $fgOn.Add([double[]]@([double]::Parse($m.Groups[4].Value, $script:Inv), [double]::Parse($m.Groups[1].Value, $script:Inv), [double]::Parse($m.Groups[2].Value, $script:Inv))) }
                        continue
                    }
                }
                if ($l.Contains(' fps, ')) {
                    $m = $reFps.Match($l)
                    if ($m.Success) {
                        $v = New-Object double[] 10
                        for ($i = 0; $i -lt 10; $i++) { $v[$i] = [double]::Parse($m.Groups[$i + 1].Value, $script:Inv) }
                        $todos.Add($v)
                        $filaFps.Enqueue($l); if ($filaFps.Count -gt $Janela) { [void]$filaFps.Dequeue() }
                        continue
                    }
                }
                if ($l.Contains('per frame')) {
                    $m = $reUp.Match($l); if ($m.Success) { $up = $m.Groups[1].Value }
                    $m = $reBusy.Match($l); if ($m.Success) { $busy = $m.Groups[1].Value }
                    $filaQuadro.Enqueue($l); if ($filaQuadro.Count -gt 10) { [void]$filaQuadro.Dequeue() }
                }
                if ($l.Contains(' ERROR ')) { $nErro++ } elseif ($l.Contains(' WARN ')) { $nWarn++ }
                if ($l.Contains('panick')) { $nPanico++ }
                if ($reErro.IsMatch($l)) { $filaErro.Enqueue($l); if ($filaErro.Count -gt 25) { [void]$filaErro.Dequeue() } }
            }
        } finally { $sr.Dispose() }
    }
    $calc = {
        param($linhasFps)
        $w = @($linhasFps | Select-Object -Last $Janela)
        if ($w.Count -eq 0) { return $null }
        $a = { param($i) (($w | ForEach-Object { $_[$i] } | Measure-Object -Sum).Sum / $w.Count) }
        $ms = & $a 1
        $msTodos = @($w | ForEach-Object { $_[1] })
        return [ordered]@{
            n = $w.Count; ms = [Math]::Round($ms, 1); fps = [Math]::Round(1000 / $ms, 2)
            ms_min = [Math]::Round(($msTodos | Measure-Object -Minimum).Minimum, 1); ms_max = [Math]::Round(($msTodos | Measure-Object -Maximum).Maximum, 1)
            prep = [Math]::Round((& $a 2), 1); copias_ms = [Math]::Round((& $a 3), 1); copias_mb = [Math]::Round((& $a 4), 1)
            tex_ms = [Math]::Round((& $a 5), 1); gpu = [Math]::Round((& $a 6), 1); volta_ms = [Math]::Round((& $a 7), 1)
            volta_mb = [Math]::Round((& $a 8), 1); draws = [Math]::Round((& $a 9), 0)
            enviado_mb = $(if ($up) { $up } else { '?' }); placa_pct = $(if ($busy) { $busy } else { '?' })
            bruto = @($ms, (& $a 2), (& $a 3), (& $a 4), (& $a 5), (& $a 6), (& $a 7), (& $a 9))   # sem arredondar, para a linha sair igual à do victory-media.py
        }
    }
    # Cena do mundo = muitos draws (mesmo critério do victory-media.py). O corte antigo (>100 ms/quadro)
    # descartava os quadros bons depois que a cena ficou abaixo de 100 ms.
    $mundo = @($todos | Where-Object { $_[9] -gt $script:DrawsMundo })
    $semMundo = ($mundo.Count -eq 0 -and $todos.Count -gt 0)
    $resumo = & $calc $(if ($semMundo) { @($todos) } else { $mundo })   # sem mundo: últimas 8 amostras quaisquer, marcado
    $serie = @($todos | Select-Object -Last 60 | ForEach-Object { , @([Math]::Round($_[1], 1), [int]$_[9]) })
    $semFiltro = & $calc @($todos)
    $linha = "$Rotulo sem registros de mundo"
    if ($resumo) {
        $linha = [string]::Format($script:Inv, '{0,-22} {1,5:0} ms/quadro ({2:0.0} fps)  prep {3,4:0} (copies {4,3:0} ms {5,4:0} MB, tex {6,3:0})  gpu {7,4:0}  back {8,4:0}  draws {9,5:0}  sent up {10} MB  placa {11}%',
            $Rotulo, [Math]::Round($resumo.bruto[0]), [Math]::Round(1000 / $resumo.bruto[0], 1), [Math]::Round($resumo.bruto[1]), [Math]::Round($resumo.bruto[2]), [Math]::Round($resumo.bruto[3]), [Math]::Round($resumo.bruto[4]), [Math]::Round($resumo.bruto[5]), [Math]::Round($resumo.bruto[6]), [Math]::Round($resumo.bruto[7]), $resumo.enviado_mb, $resumo.placa_pct)   # Math.Round: meio para o par, como o %.0f do Python
    }
    if ($resumo) { $resumo.Remove('bruto') }; if ($semFiltro) { $semFiltro.Remove('bruto') }
    $mediana = { param($xs) $o = @($xs | Sort-Object); if ($o.Count -eq 0) { return $null }; $k = [int][Math]::Floor($o.Count / 2); if ($o.Count % 2) { return [double]$o[$k] } else { return ([double]$o[$k - 1] + [double]$o[$k]) / 2 } }
    # Mediana das linhas "host: N fps" da cena do mundo (todas, não só as últimas 8), ao lado da média das últimas.
    $baseMed = $mundo; if ($semMundo) { $baseMed = $todos }   # sem "= if": com uma amostra só, o if desembrulha o double[]
    $hostMed = $null
    $msM = $null; if ($baseMed.Count -gt 0) { $msM = & $mediana @($baseMed | ForEach-Object { $_[1] }) }
    if ($msM -gt 0) { $hostMed = [ordered]@{ n = $baseMed.Count; ms = [Math]::Round($msM, 1); fps = [Math]::Round(1000 / $msM, 2); fps_host = [Math]::Round((& $mediana @($baseMed | ForEach-Object { $_[0] })), 2); sem_cena_mundo = $semMundo } }
    $fg = $null
    if (($fgN.on + $fgN.idle + $fgN.off) -gt 0) {
        $fg = [ordered]@{ on = $fgN.on; idle = $fgN.idle; off = $fgN.off }
        if ($fgOn.Count -gt 0) {
            $fg.mult_mediana = [Math]::Round((& $mediana @($fgOn | ForEach-Object { $_[0] })), 2)
            $fg.real_fps_mediana = [Math]::Round((& $mediana @($fgOn | ForEach-Object { $_[1] })), 2)
            $fg.shown_fps_mediana = [Math]::Round((& $mediana @($fgOn | ForEach-Object { $_[2] })), 2)
        }
    }
    return [ordered]@{
        resumo = $resumo; resumo_sem_filtro = $semFiltro; linha = $linha; host_mediana = $hostMed; fg = $fg
        registros_fps = $todos.Count; registros_mundo = $mundo.Count; linhas = $linhas
        criterio = "draws>$($script:DrawsMundo)"; sem_cena_mundo = $semMundo; serie = $serie
        erros = $nErro; avisos = $nWarn; panicos = $nPanico
        fps_ultimas = @($filaFps.ToArray()); quadro_ultimas = @($filaQuadro.ToArray()); erros_ultimos = @($filaErro.ToArray())
        linhas_chave = $achadas
    }
}

# ---------------------------------------------------------------------------------------------
# O PC está livre? (ninguém mexendo há N minutos e nada em tela cheia)
# ---------------------------------------------------------------------------------------------
function Test-PcLivre {
    param($Cfg)
    if (-not (Initialize-KitNativo)) { return @{ livre = $true; motivo = 'sem detecção de uso' } }
    $ocioso = [KitNativo]::OciosoSegundos(); $est = [KitNativo]::EstadoNotificacao()
    if ($est -in @(2, 3, 4)) { return @{ livre = $false; motivo = 'há um programa em tela cheia' } }
    $min = [double]$Cfg.ocioso_minutos
    if ($min -gt 0 -and $ocioso -lt $min * 60) { return @{ livre = $false; motivo = "PC em uso (último toque há $([int]$ocioso) s; espero $min min parado)" } }
    return @{ livre = $true; motivo = '' }
}

function Test-OutroJogo {
    param($Cfg)
    if ($Cfg.ignorar_outros_victory) { return $false }
    return [bool](Get-Process -Name 'victory', 'game_scarlett_master' -ErrorAction SilentlyContinue)
}

# ---------------------------------------------------------------------------------------------
# Zip: escrita com nomes controlados e extração que só aceita o que conhece.
# ---------------------------------------------------------------------------------------------
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
function New-ZipDeArquivos {
    param([string]$Zip, [Collections.IDictionary]$Arquivos)   # nome dentro do zip -> caminho
    if (Test-Path -LiteralPath $Zip) { Remove-Item -LiteralPath $Zip -Force }
    $z = [IO.Compression.ZipFile]::Open($Zip, 'Create')
    try { foreach ($n in $Arquivos.Keys) { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, [string]$Arquivos[$n], [string]$n, 'Optimal') } } finally { $z.Dispose() }
}

function Expand-ZipSeguro {
    param([string]$Zip, [string]$Destino, [string]$Padrao, [long]$MaxBytes = 50MB)
    $z = [IO.Compression.ZipFile]::OpenRead($Zip); $total = 0; $n = 0
    try {
        foreach ($e in $z.Entries) {
            $nome = $e.FullName.Replace('\', '/')
            if ($nome.EndsWith('/')) { continue }
            if ($nome -notmatch $Padrao -or $nome.Contains('..') -or $nome.StartsWith('/') -or $nome.Contains(':')) { continue }
            $total += $e.Length; if ($total -gt $MaxBytes) { throw "zip grande demais" }
            $alvo = Join-Path $Destino ($nome.Replace('/', '\'))
            New-Item -ItemType Directory -Force (Split-Path $alvo) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $alvo, $true); $n++
        }
    } finally { $z.Dispose() }
    return $n
}

# ---------------------------------------------------------------------------------------------
# Cliente HTTP do servidor de tarefas (token por máquina, HTTPS, certificado fixado opcional).
# ---------------------------------------------------------------------------------------------
function Invoke-Api {
    param($Cfg, [string]$Metodo = 'GET', [string]$Caminho, $Json, [string]$ArquivoEnvio, [string]$ArquivoSaida, [int]$TimeoutS = 120)
    if (-not (Test-UrlSegura $Cfg.url)) { throw "URL do servidor recusada (precisa ser https)" }
    $req = [Net.HttpWebRequest]::Create($Cfg.url.TrimEnd('/') + $Caminho)
    $req.Method = $Metodo; $req.Timeout = $TimeoutS * 1000; $req.ReadWriteTimeout = $TimeoutS * 1000
    $req.UserAgent = "kit-victory/$($script:KitVersao)"; $req.KeepAlive = $false
    $req.Headers['Authorization'] = "Bearer $($Cfg.token)"
    if ($Cfg.pin) {
        if (-not (Initialize-KitNativo)) { throw "não consigo conferir o certificado fixado nesta máquina" }
        [KitNativo]::Fixar($req, [string]$Cfg.pin)
    }
    if ($null -ne $Json) {
        $b = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Json -Depth 12 -Compress))
        $req.ContentType = 'application/json'; $req.ContentLength = $b.Length
        $s = $req.GetRequestStream(); try { $s.Write($b, 0, $b.Length) } finally { $s.Dispose() }
    } elseif ($ArquivoEnvio) {
        $fs = [IO.File]::OpenRead($ArquivoEnvio)
        try {
            $req.ContentType = 'application/octet-stream'; $req.ContentLength = $fs.Length; $req.AllowWriteStreamBuffering = $false
            $s = $req.GetRequestStream(); try { $fs.CopyTo($s) } finally { $s.Dispose() }
        } finally { $fs.Dispose() }
    } elseif ($Metodo -eq 'POST') { $req.ContentLength = 0 }
    $resp = $null
    try { $resp = $req.GetResponse() }
    catch {
        $we = $_.Exception; while ($we -and $we -isnot [Net.WebException]) { $we = $we.InnerException }
        if ($we -and $we.Response) { $resp = $we.Response } else { throw }
    }
    try {
        $status = [int]$resp.StatusCode
        $rs = $resp.GetResponseStream()
        if ($ArquivoSaida -and $status -eq 200) {
            $tmp = "$ArquivoSaida.baixando"
            $fo = [IO.File]::Create($tmp); try { $rs.CopyTo($fo) } finally { $fo.Dispose() }
            Move-Item -LiteralPath $tmp -Destination $ArquivoSaida -Force
            return @{ status = $status; texto = ''; json = $null }
        }
        $sr = New-Object IO.StreamReader($rs, [Text.Encoding]::UTF8); $txt = $sr.ReadToEnd(); $sr.Dispose()
        $j = $null; if ($txt -and $txt.TrimStart().StartsWith('{')) { try { $j = $txt | ConvertFrom-Json } catch {} }
        return @{ status = $status; texto = $txt; json = $j }
    } finally { $resp.Close() }
}

# ---------------------------------------------------------------------------------------------
# Executável de teste: sempre <trabalho>\exes\<sha256>\victory.exe, com o hash conferido na
# chegada e de novo antes de cada execução.
# ---------------------------------------------------------------------------------------------
function Get-Blob {
    param($Cfg, [string]$Sha, [string]$Destino, [string]$PastaLocal, [string]$Rotulo)
    New-Item -ItemType Directory -Force (Split-Path $Destino) | Out-Null
    $tmp = "$Destino.baixado.tmp"
    if ($PastaLocal) {
        $origem = Join-Path $PastaLocal "$Sha.exe"
        if (-not (Test-Path -LiteralPath $origem)) { throw "$Rotulo $($Sha.Substring(0,12)) não veio no lote (exes\$Sha.exe)" }
        Copy-Item -LiteralPath $origem -Destination $tmp -Force
    } else {
        Write-Kit "Baixando $Rotulo $($Sha.Substring(0,12))..."
        $r = Invoke-Api $Cfg 'GET' "/api/exe/$Sha" -ArquivoSaida $tmp -TimeoutS 600
        if ($r.status -ne 200) { throw "o servidor não entregou $Rotulo (HTTP $($r.status))" }
    }
    $h = Get-Sha256 $tmp
    if ($h -ne $Sha) { Remove-Item -LiteralPath $tmp -Force; throw "HASH NÃO CONFERE em $Rotulo (esperado $($Sha.Substring(0,12)), veio $($h.Substring(0,12))): descartado" }
    Move-Item -LiteralPath $tmp -Destination $Destino -Force
    try { Unblock-File -LiteralPath $Destino } catch {}
}

# Pasta do executável: <trabalho>\exes\<sha do exe>[-<id do conjunto>]\ com o victory.exe e, se a
# tarefa trouxer, os acompanhantes nas subpastas permitidas. Tudo conferido por hash.
function Get-Executavel {
    param($Cfg, $Tarefa, [string]$PastaLocal)   # PastaLocal: modo sem servidor (exes\<sha>.exe ao lado do lote)
    $dir = Join-Path $Cfg.trabalho "exes\$(Get-IdConjunto $Tarefa)"
    $nomeExe = if ($Cfg.exe_nome -and ([string]$Cfg.exe_nome) -cmatch '^[a-z0-9-]{1,40}\.exe$') { [string]$Cfg.exe_nome } else { 'victory.exe' }   # outro nome só no teste local
    $exe = Join-Path $dir $nomeExe
    if ((Test-Path -LiteralPath $exe) -and (Get-Sha256 $exe) -ne $Tarefa.exe) {
        Write-Kit "O executável guardado não confere mais com o hash: apagando." 'Yellow'
        Remove-Item -LiteralPath $exe -Force
    }
    if (-not (Test-Path -LiteralPath $exe)) { Get-Blob $Cfg $Tarefa.exe $exe $PastaLocal 'o executável' }
    foreach ($a in @($Tarefa.acompanha)) {
        if (-not (Test-CaminhoAcompanhante $a.caminho)) { throw "arquivo acompanhante recusado: $($a.caminho)" }
        $alvo = Join-Path $dir ($a.caminho.Replace('/', '\'))
        if ((Test-Path -LiteralPath $alvo) -and (Get-Sha256 $alvo) -ne $a.sha256) { Remove-Item -LiteralPath $alvo -Force }
        if (-not (Test-Path -LiteralPath $alvo)) { Get-Blob $Cfg $a.sha256 $alvo $PastaLocal "o acompanhante $($a.caminho)" }
    }
    Assert-ConjuntoIntacto $Tarefa $exe
    return $exe
}

# Antes de cada execução: o exe e cada acompanhante conferem com o hash, e nas pastas de
# acompanhantes não há NENHUM arquivo além dos listados (sem DLL estranha ao lado do exe).
function Assert-ConjuntoIntacto {
    param($Tarefa, [string]$ExePath)
    if ((Get-Sha256 $ExePath) -ne $Tarefa.exe) { throw "o executável mudou no disco desde a conferência: não vou rodar" }
    $dir = Split-Path $ExePath
    $esperados = @{}
    foreach ($a in @($Tarefa.acompanha)) {
        $alvo = Join-Path $dir ($a.caminho.Replace('/', '\'))
        if (-not (Test-Path -LiteralPath $alvo) -or (Get-Sha256 $alvo) -ne $a.sha256) { throw "o acompanhante $($a.caminho) não confere com o hash: não vou rodar" }
        $esperados[$alvo.ToLowerInvariant()] = $true
    }
    foreach ($pasta in $script:PastasAcompanhantes) {
        $p = Join-Path $dir $pasta
        if (-not (Test-Path -LiteralPath $p)) { continue }
        foreach ($f in Get-ChildItem -LiteralPath $p -Recurse -Force -File) { if (-not $esperados.ContainsKey($f.FullName.ToLowerInvariant())) { throw "arquivo inesperado ao lado do executável ($pasta\$($f.Name)): não vou rodar" } }
    }
    foreach ($f in Get-ChildItem -LiteralPath $dir -Force) { if ($f.Name -ine (Split-Path $ExePath -Leaf) -and $script:PastasAcompanhantes -notcontains $f.Name -and ($f.PSIsContainer -or $f.Extension -in @('.dll', '.exe', '.toml'))) { throw "arquivo inesperado na pasta do executável ($($f.Name)): não vou rodar" } }
}

# Save usado na medição: o que vem no kit (save\7952987A) ou um zip assinado indicado pela tarefa.
function Get-PastaSave {
    param($Cfg, $Tarefa, [string]$PastaLocal)
    if (-not $Tarefa.save) {
        $p = Join-Path $script:KitRaiz 'save'
        if (Test-Path -LiteralPath (Join-Path $p "$($script:TituloId)\saves")) { return $p }
        if ($PastaLocal -or -not $Cfg.url) { throw "o save do kit não está em $p" }
        # Kit 18: o kit público não traz a pasta save\; o servidor entrega o save do prólogo, assinado pelo orquestrador.
        $rs = Invoke-Api $Cfg 'GET' '/api/save-padrao' -TimeoutS 30
        if ($rs.status -ne 200) { throw "o save do kit não está em $p e o servidor não tem save padrão (HTTP $($rs.status))" }
        $shaS = [string]$rs.json.sha256
        if ($shaS -cnotmatch '^[0-9a-f]{64}$' -or -not (Test-Assinatura 'save' $shaS ([string]$rs.json.assinatura))) { throw 'o save padrão do servidor não tem assinatura válida: recusado' }
        return (Get-PastaSave $Cfg ([pscustomobject]@{ save = $shaS }) '')
    }
    $dir = Join-Path $Cfg.trabalho "saves\$($Tarefa.save)"
    if (Test-Path -LiteralPath (Join-Path $dir 'ok')) { return $dir }
    $zip = Join-Path $Cfg.trabalho "saves\$($Tarefa.save).zip"
    if ($PastaLocal) { Copy-Item -LiteralPath (Join-Path $PastaLocal "..\saves\$($Tarefa.save).zip") -Destination $zip -Force }
    else { $r = Invoke-Api $Cfg 'GET' "/api/save/$($Tarefa.save)" -ArquivoSaida $zip; if ($r.status -ne 200) { throw "o servidor não entregou o save (HTTP $($r.status))" } }
    if ((Get-Sha256 $zip) -ne $Tarefa.save) { Remove-Item -LiteralPath $zip -Force; throw "HASH NÃO CONFERE no save recebido: descartado" }
    if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
    [void](Expand-ZipSeguro $zip $dir "^$($script:TituloId)/(saves|storage)/[A-Za-z0-9._~/-]+$")
    [IO.File]::WriteAllText((Join-Path $dir 'ok'), 'ok')
    return $dir
}

# ---------------------------------------------------------------------------------------------
# A medição: igual ao testar-victory.ps1 (sobe o victory.exe, Enter automático, sem som, prints,
# encerra no limite), com pasta de dados própria e o save reposto antes de cada execução.
# ---------------------------------------------------------------------------------------------
# Lê um arquivo que outro processo ainda pode estar com aberto para escrita (o log do victory,
# enquanto o processo dele termina de morrer). Tenta algumas vezes antes de desistir.
function Open-LeituraPartilhada {
    param([string]$Arquivo)
    for ($i = 0; ; $i++) {
        try {
            $fs = New-Object IO.FileStream($Arquivo, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
            return (New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8))
        } catch { if ($i -ge 5) { throw }; Start-Sleep -Seconds 2 }
    }
}

# Encerra o que sobrou de uma execução: SÓ processos cujo executável é exatamente o que o kit abriu
# (o caminho fica dentro da pasta de trabalho, então nunca é um victory do dono do PC).
function Stop-RestosDoExe {
    param([string]$ExePath)
    try {
        $alvo = [IO.Path]::GetFullPath($ExePath)
        $nome = [IO.Path]::GetFileNameWithoutExtension($alvo)
        foreach ($q in @(Get-Process -Name $nome -ErrorAction SilentlyContinue)) {
            $caminho = $null; try { $caminho = $q.Path } catch {}
            if ($caminho -and [string]::Equals([IO.Path]::GetFullPath($caminho), $alvo, [StringComparison]::OrdinalIgnoreCase)) {
                try { $q.Kill(); [void]$q.WaitForExit(15000) } catch {}
            }
        }
    } catch {}
}

# O victory.exe sabe apertar as teclas do roteiro (VICTORY_KEYS)? Um exe sem esse texto ignora a
# variável e o jogo fica parado no menu a medição inteira (aconteceu com builds z13/z14).
function Test-ExeTemTeclas([string]$ExePath) {
    $b = [IO.File]::ReadAllBytes($ExePath)
    return ([Text.Encoding]::ASCII.GetString($b).IndexOf('VICTORY_KEYS', [StringComparison]::Ordinal) -ge 0)
}

function Invoke-Medicao {
    param($Cfg, $Tarefa, [string]$ExePath, [string]$PastaSave, [bool]$Aquecimento, $Maquina,
          [string]$AoVoltar = 'abortar', [string]$ArquivoParar = '')
    $exec = "$($Tarefa.id)-" + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss')
    $dirRes = Join-Path $Cfg.trabalho "resultados\$exec"
    New-Item -ItemType Directory -Force $dirRes | Out-Null
    $log = Join-Path $Cfg.trabalho "logs\$exec.txt"
    $jogoExe = Join-Path $Cfg.jogo $script:NomeJogoExe
    if (-not (Test-Path -LiteralPath $jogoExe)) { throw "não achei $jogoExe" }
    $tpJ = Test-PastaJogo $Cfg.jogo
    if (-not $tpJ.ok) { throw "a pasta do jogo está incompleta (faltam: $($tpJ.faltam -join ', ')): o jogo fecharia em 2 s. Feche o kit, copie todos os arquivos do pacote para junto do $($script:NomeJogoExe) e abra de novo (o kit pergunta a pasta outra vez). Tarefa recusada." }
    Assert-ConjuntoIntacto $Tarefa $ExePath
    if ($Tarefa.teclas.ate -ge $Tarefa.teclas.de -and -not (Test-ExeTemTeclas $ExePath)) { throw 'este victory.exe não tem VICTORY_KEYS: as teclas automáticas não funcionariam e o jogo ficaria parado no menu. Tarefa recusada.' }
    $nativo = Initialize-KitNativo

    # Pasta de dados só do kit: o save volta ao ponto do prólogo antes de cada execução.
    $dados = Join-Path $Cfg.trabalho 'data'
    Stop-RestosDoExe $ExePath
    for ($i = 0; (Test-Path -LiteralPath $dados); $i++) { try { Remove-Item -LiteralPath $dados -Recurse -Force; break } catch { if ($i -ge 5) { throw }; Start-Sleep -Seconds 2 } }
    New-Item -ItemType Directory -Force $dados | Out-Null
    Copy-Item -Path (Join-Path $PastaSave $script:TituloId) -Destination $dados -Recurse -Force

    Get-ChildItem env:VICTORY_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
    $env:VICTORY_GAME_DIR = $Cfg.jogo
    $env:VICTORY_CACHE_DIR = Join-Path $Cfg.trabalho 'cache'
    $env:VICTORY_DATA_DIR = $dados
    if ($Tarefa.teclas.ate -ge $Tarefa.teclas.de) {
        $env:VICTORY_KEYS = (($Tarefa.teclas.de..$Tarefa.teclas.ate | Where-Object { ($_ - $Tarefa.teclas.de) % $Tarefa.teclas.cada -eq 0 } | ForEach-Object { "${_}:Enter" }) -join ',')
    }
    if ($Tarefa.roteiro) {   # kit 19: roteiro da lista fechada, depois do Enter da intro
        $rot = [string]$script:Roteiros[[string]$Tarefa.roteiro]
        $env:VICTORY_KEYS = $(if ($env:VICTORY_KEYS) { "$($env:VICTORY_KEYS),$rot" } else { $rot })
    }
    Set-VarsTarefa $Cfg $Tarefa.env

    # Os ÚNICOS argumentos que o trabalhador sabe passar.
    $argumentos = @('run', "`"$jogoExe`"", '--execute')
    if ($Tarefa.perfil -eq 's') { $argumentos += @('--console', 'series-s') }

    $saida = 'limite'; $codigo = $null; $mudo = $false; $segInput = 0; $printsFeitos = @()
    $inicioUtc = [DateTime]::UtcNow; $inicio = Get-Date
    if ($nativo) { [KitNativo]::ManterAcordado($true) }
    $p = $null
    # Kit 12: sinal de vida a cada 60 s DURANTE a medição (tarefa, segundos, jogo vivo?, janela?, CPU), para a
    # regra "sem contato há mais de 5 min = ignorada" não pegar quem está medindo e para ver um jogo travado.
    $comServidor = [bool]$Cfg.url
    $pulsar = {
        param([string]$Fase)
        if (-not $comServidor) { return }
        $vivo = $false; $janela = $false; $cpu = $null; $cod = $null
        if ($p) {
            try { $p.Refresh() } catch {}
            $vivo = -not $p.HasExited
            if ($vivo) { try { $janela = ($p.MainWindowHandle -ne [IntPtr]::Zero) } catch {}; try { $cpu = [Math]::Round($p.TotalProcessorTime.TotalSeconds, 0) } catch {} }
            else { try { $cod = $p.ExitCode } catch {} }
        }
        $dec = [int]((Get-Date) - $inicio).TotalSeconds
        $med = [ordered]@{ tarefa = [string]$Tarefa.id; nome = [string]$Tarefa.nome; fase = $Fase; decorrido_s = $dec; segundos = [int]$Tarefa.segundos; vivo = $vivo; janela = $janela; cpu_s = $cpu; codigo = $cod }
        try { [void](Invoke-Api $Cfg 'POST' '/api/pulso' -Json @{ estado = 'rodando'; motivo = "$($Tarefa.id) $dec s"; medicao = $med } -TimeoutS 10) } catch {}
    }
    try {
        $p = Start-Process -FilePath $ExePath -ArgumentList $argumentos -PassThru -NoNewWindow -WorkingDirectory (Join-Path $Cfg.trabalho 'exec') `
            -RedirectStandardError $log -RedirectStandardOutput "$log.out"
        $null = $p.Handle
        & $pulsar 'jogo aberto'; $ultimoPulso = Get-Date
        $faltam = New-Object 'Collections.Generic.List[int]'; foreach ($x in @($Tarefa.prints)) { $faltam.Add([int]$x) }   # (a conversão direta falhava com UM print só)
        $fim = $inicio.AddSeconds($Tarefa.segundos); $ultimoSeg = -1
        while (-not $p.HasExited -and (Get-Date) -lt $fim) {
            if (((Get-Date) - $ultimoPulso).TotalSeconds -ge 60) { & $pulsar 'medindo'; $ultimoPulso = Get-Date }
            if ($nativo -and -not $mudo) { try { $mudo = [KitNativo]::Silenciar([uint32]$p.Id) } catch {} }
            $t = ((Get-Date) - $inicio).TotalSeconds
            while ($faltam.Count -gt 0 -and $t -ge $faltam[0]) {
                $s = $faltam[0]; $arq = Join-Path $dirRes "print-$s.jpg"; $r = 'ERRO sem funções nativas'
                if ($nativo) { try { $r = [KitNativo]::SalvarJpeg([uint32]$p.Id, $arq, 1280, 85) } catch { $r = "ERRO $($_.Exception.Message)" } }
                Write-Kit "  print aos $s s: $r"
                $printsFeitos += [ordered]@{ s = $s; arquivo = $(if ($r -notmatch '^ERRO') { "print-$s.jpg" } else { '' }); janela = $r }
                $faltam.RemoveAt(0)
            }
            # Alguém voltou a usar o PC? (as teclas automáticas são internas ao victory e não contam)
            if ($nativo -and [int]$t -ne $ultimoSeg) {
                $ultimoSeg = [int]$t
                if ($t -gt 3 -and [KitNativo]::OciosoSegundos() -lt 1.5) { $segInput++ }
                if ($AoVoltar -eq 'abortar' -and $segInput -ge 5) { $saida = 'abortado_usuario'; break }
            }
            if ($ArquivoParar -and (Test-Path -LiteralPath $ArquivoParar)) { $saida = 'parado'; break }
            Start-Sleep -Milliseconds $(if ($mudo) { 1000 } else { 300 })
        }
        if ($p.HasExited) {
            $saida = 'saiu'; $codigo = $p.ExitCode
            $sDec = [int]((Get-Date) - $inicio).TotalSeconds
            if ($sDec -lt [int]$Tarefa.segundos) { Write-Kit "  o jogo saiu aos $sDec s (de $($Tarefa.segundos)), código $codigo; entrego o resultado agora." 'Yellow'; & $pulsar "saiu aos $sDec s, codigo $codigo" }
        }
    } finally {
        if ($p -and -not $p.HasExited) {
            # Encerra SÓ o processo que este script abriu (e os filhos dele), pelo PID.
            # (pelo cmd, com a saída descartada lá: uma mensagem de erro do taskkill não pode derrubar o trabalhador)
            try { & cmd.exe /c "taskkill /PID $($p.Id) /T /F >nul 2>&1" } catch {}
            try { if (-not $p.WaitForExit(5000)) { $p.Kill() } } catch {}
            try { [void]$p.WaitForExit(15000) } catch {}
        }
        Stop-RestosDoExe $ExePath
        if ($nativo) { [KitNativo]::ManterAcordado($false) }
        Get-ChildItem env:VICTORY_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
    }
    $durou = [Math]::Round(((Get-Date) - $inicio).TotalSeconds, 0)
    if ($saida -in @('abortado_usuario', 'parado')) {
        Remove-Item -LiteralPath $dirRes -Recurse -Force -ErrorAction SilentlyContinue
        return @{ abortado = $true; saida = $saida; exec = $exec; durou = $durou }
    }

    Start-Sleep -Milliseconds 500   # o Windows solta os arquivos de log
    $r = Get-ResumoLog -Arquivos @($log) -Rotulo $Tarefa.nome -Chaves @($Tarefa.linhas_chave)
    # O jogo saiu sozinho sem chegar à cena do mundo (queda no carregamento): não há medição para
    # fazer média; os poucos quadros do menu ficam só no resumo_sem_filtro e na série.
    if ($r.sem_cena_mundo -and $saida -eq 'saiu') { $r.resumo = $null; $r.linha = "$($Tarefa.nome) sem registros de mundo (o jogo saiu antes)" }
    $linhasChave = [ordered]@{}   # padrão -> última linha (null se não apareceu)
    foreach ($c in @($Tarefa.linhas_chave)) { if ($c) { $linhasChave[$c] = $(if ($r.linhas_chave.ContainsKey($c)) { Limit-Texto (Clear-Texto $r.linhas_chave[$c]) 1500 } else { $null }) } }
    $cabecalho = @(); if (Test-Path -LiteralPath "$log.out") { $cabecalho = @(Get-Content -LiteralPath "$log.out" -Encoding UTF8 -TotalCount 40) }
    $crashes = @()
    foreach ($c in @((Join-Path $dados 'crashes.log'), (Join-Path $dados "$($script:TituloId)\crashes.log"))) { if (Test-Path -LiteralPath $c) { $crashes += @(Get-Content -LiteralPath $c -Encoding UTF8 -Tail 15) } }
    $tamLog = 0; if (Test-Path -LiteralPath $log) { $tamLog = (Get-Item -LiteralPath $log).Length }
    $envOut = [ordered]@{}; foreach ($k in $Tarefa.env.Keys) { $envOut[$k] = $Tarefa.env[$k] }

    $resultado = [ordered]@{
        kit = $script:KitVersao; exec = $exec
        tarefa = [ordered]@{ id = $Tarefa.id; nome = $Tarefa.nome; descricao = $Tarefa.descricao; exe = $Tarefa.exe; perfil = $Tarefa.perfil; segundos = $Tarefa.segundos
                             prints = @($Tarefa.prints); teclas = $Tarefa.teclas; env = $envOut; save = $(if ($Tarefa.save) { $Tarefa.save } else { 'kit' })
                             acompanha = @($Tarefa.acompanha | ForEach-Object { [ordered]@{ caminho = $_.caminho; sha256 = $_.sha256 } }); roteiro = [string]$Tarefa.roteiro }
        maquina = $Maquina
        aquecimento = $Aquecimento
        inicio_utc = $inicioUtc.ToString('yyyy-MM-ddTHH:mm:ssZ'); durou_s = $durou
        saida = $saida; codigo_saida = $codigo; som = $(if ($mudo) { 'silenciado' } else { 'nao silenciado' })
        saiu_aos_s = $(if ($saida -eq 'saiu') { $durou } else { $null })
        segundos_com_uso_do_pc = $segInput
        resumo = $r.resumo; resumo_sem_filtro = $r.resumo_sem_filtro; linha_resumo = $r.linha; host_mediana = $r.host_mediana; fg = $r.fg
        registros_fps = $r.registros_fps; registros_mundo = $r.registros_mundo
        criterio_resumo = $r.criterio; sem_cena_mundo = $r.sem_cena_mundo
        serie_ultimas = [ordered]@{ campos = @('ms_por_quadro', 'draws'); amostras = @($r.serie) }   # últimas 60 linhas "host: ... fps"
        log = [ordered]@{ linhas = $r.linhas; bytes = $tamLog; erros = $r.erros; avisos = $r.avisos; panicos = $r.panicos }
        fps_ultimas = @($r.fps_ultimas | ForEach-Object { Limit-Texto (Clear-Texto $_) 420 })
        quadro_ultimas = @($r.quadro_ultimas | ForEach-Object { Limit-Texto (Clear-Texto $_) 420 })
        erros_ultimos = @($r.erros_ultimos | ForEach-Object { Limit-Texto (Clear-Texto $_) 420 })
        crashes = @($crashes | ForEach-Object { Limit-Texto (Clear-Texto $_) 420 })
        cabecalho = @($cabecalho | ForEach-Object { Limit-Texto (Clear-Texto $_) 300 })
        linhas_chave = $linhasChave
        prints = @($printsFeitos)
    }
    if ($Cfg.classe -eq 'aberta') {
        # Kit 18: máquina sem convite não manda trecho nenhum do log (só números, ficha e prints).
        foreach ($k in 'fps_ultimas', 'quadro_ultimas', 'erros_ultimos', 'crashes', 'cabecalho') { $resultado[$k] = @() }
        $resultado.linhas_chave = $null
    }
    $json = Join-Path $dirRes 'resultado.json'
    Write-Json $json $resultado
    $itens = [ordered]@{ 'resultado.json' = $json }
    foreach ($pf in $printsFeitos) { if ($pf.arquivo) { $itens[$pf.arquivo] = (Join-Path $dirRes $pf.arquivo) } }
    $zip = Join-Path $Cfg.trabalho "enviar\$exec.zip"
    New-ZipDeArquivos $zip $itens
    Remove-Item -LiteralPath $dirRes -Recurse -Force -ErrorAction SilentlyContinue
    # Guarda só os 30 logs completos mais recentes (ficam nesta máquina, disponíveis sob pedido).
    Get-ChildItem -LiteralPath (Join-Path $Cfg.trabalho 'logs') -Filter '*.txt' | Sort-Object LastWriteTime -Descending | Select-Object -Skip 30 | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath "$($_.FullName).out" -Force -ErrorAction SilentlyContinue }
    $chegouAoFim = ($saida -eq 'limite') -or ($durou -ge 0.6 * $Tarefa.segundos) -or ($r.registros_mundo -gt 0)
    return @{ abortado = $false; saida = $saida; exec = $exec; zip = $zip; resultado = $resultado; chegou_ao_fim = $chegouAoFim; durou = $durou }
}

# Log completo sob pedido: copia limpando os caminhos e compacta.
function New-ZipDeLog {
    param($Cfg, [string]$Exec, [string]$TarefaId)
    $log = Join-Path $Cfg.trabalho "logs\$Exec.txt"
    if (-not (Test-Path -LiteralPath $log)) { return $null }
    $tmp = Join-Path $Cfg.trabalho "resultados\log-$Exec"
    New-Item -ItemType Directory -Force $tmp | Out-Null
    $itens = [ordered]@{}
    foreach ($par in @(@($log, 'log.txt'), @("$log.out", 'log.out.txt'))) {
        if (-not (Test-Path -LiteralPath $par[0])) { continue }
        $dest = Join-Path $tmp $par[1]
        $sr = Open-LeituraPartilhada $par[0]; $sw = New-Object IO.StreamWriter($dest, $false, $script:Utf8SemBom)
        try { while ($null -ne ($l = $sr.ReadLine())) { $sw.WriteLine((Clear-Texto $l)) } } finally { $sr.Dispose(); $sw.Dispose() }
        $itens[$par[1]] = $dest
    }
    $meta = Join-Path $tmp 'resultado.json'
    Write-Json $meta ([ordered]@{ kit = $script:KitVersao; exec = $Exec; tipo = 'log'; tarefa = [ordered]@{ id = $TarefaId; nome = "log-$Exec" }; maquina = [ordered]@{ nome = [string]$Cfg.nome } })
    $itens['resultado.json'] = $meta
    $zip = Join-Path $Cfg.trabalho "enviar\$TarefaId-log.zip"
    New-ZipDeArquivos $zip $itens
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    return $zip
}

# ---- Kit 13: tarefas "preparar" ----
# Cada ação é um script FIXO do pacote assinado do kit (preparar-<ação>.ps1); o servidor só escolhe a ação
# nesta lista. streamline: baixa o Streamline SDK 2.14.16 do GitHub oficial da NVIDIA, confere o SHA-256 do
# zip, de cada uma das 8 DLLs e a assinatura Authenticode da NVIDIA; nada do zip é executado.
# Kit 17: fidelityfx: as 2 DLLs assinadas da AMD (FidelityFX SDK v2.4.0, FSR 3 FG) do GitHub oficial da AMD, mesmo molde.
$script:AcoesPreparar = @('streamline', 'fidelityfx')
function Get-PastaStreamline($Cfg) { return (Join-Path $Cfg.trabalho 'nvidia\streamline-2.14.16') }
$script:DllsStreamline = @('sl.interposer.dll', 'sl.common.dll', 'sl.dlss.dll', 'nvngx_dlss.dll', 'sl.dlss_g.dll', 'nvngx_dlssg.dll', 'sl.reflex.dll', 'sl.pcl.dll')
function Get-PastaFidelityFx($Cfg) { return (Join-Path $Cfg.trabalho 'amd\fidelityfx-2.4.0') }
$script:DllsFidelityFx = @('amd_fidelityfx_loader_dx12.dll', 'amd_fidelityfx_framegeneration_dx12.dll')
# Ação -> pasta, DLLs e a variável 'kit' que aponta para a pasta bin dela.
function Get-Preparo($Cfg, [string]$Acao) {
    switch -CaseSensitive ($Acao) {
        'streamline' { return [pscustomobject]@{ nome = 'Streamline'; pasta = (Get-PastaStreamline $Cfg); dlls = $script:DllsStreamline; var = 'VICTORY_STREAMLINE_DIR'; script = $script:ScriptPrepararStreamline } }
        'fidelityfx' { return [pscustomobject]@{ nome = 'FidelityFX'; pasta = (Get-PastaFidelityFx $Cfg); dlls = $script:DllsFidelityFx; var = 'VICTORY_FIDELITYFX_DIR'; script = $script:ScriptPrepararFidelityFx } }
    }
    throw "ação de preparo desconhecida: $Acao"
}
# Kit 14: o script vai DENTRO do comum.ps1 (a atualização dos kits 12/13 só extrai worker/comum/rodar-lote/LEIA-ME/.cmd).
# É gravado na pasta de trabalho antes de cada uso; vale a mesma assinatura do pacote do kit.
$script:ScriptPrepararStreamline = @'
# Baixa o NVIDIA Streamline SDK 2.14.16 (DLSS 310.9.16) do GitHub OFICIAL da NVIDIA e extrai só as 8 DLLs que o victory carrega.
# Versão fixada: o zip só é aceito com o SHA-256 abaixo, e cada DLL precisa bater com o seu SHA-256 e ter assinatura
# Authenticode válida da "NVIDIA Corporation". Nada do pacote é executado. Não baixa de nenhum outro lugar.
# As DLLs nvngx_* são da NVIDIA (NVIDIA RTX SDKs License): por isso cada PC baixa a sua cópia; não vão no kit nem no repositório.
# Vai no pacote assinado do kit: tarefa "preparar streamline" (kit 13) e botão "Baixar" do launcher (kit 18).
# O kit chama: powershell -File preparar-streamline.ps1 -Destino <trabalho>\nvidia\streamline-2.14.16
# Sai com código 0 e imprime a pasta "bin" (use em VICTORY_STREAMLINE_DIR); qualquer falha sai com código 1 e não deixa DLL para trás.
param([string]$Destino = 'C:\Jogos\victory-data\nvidia\streamline-2.14.16',
      [switch]$SoConferir)   # (kit) antes de cada medição: só confere, nunca baixa nem refaz

try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch {}   # o kit lê a saída em UTF-8
$ErrorActionPreference = 'Stop'
$url = 'https://github.com/NVIDIA-RTX/Streamline/releases/download/v2.14.16/streamline-sdk-v2.14.16.zip'
$zipSha = '32041e51db0cab709a271b72a352281b690c2abbd669a827809401a5dd23956b'
$dlls = [ordered]@{
  'sl.interposer.dll' = 'b1d7395aebd7b9722841d64dcf7433680020b6a8e421f851c16d5ba0c2182edf'
  'sl.common.dll'     = '38eea3b4209afc455636ea372b5933d65fcc13becec6c84d101dcfc4d8648f75'
  'sl.dlss.dll'       = '18871eea87c90345da97d8109faa81ea7d5840e8d99b51b55b0e46cfa177f84e'
  'nvngx_dlss.dll'    = 'd00b5b0ab29c3ca101b70c3a5ecb3a01b7ef33766a3383a28a18623083e6123e'
  'sl.dlss_g.dll'     = '3ed9538df724993bea8a050195a6a78b9c8c8a566d5b05ade477aab3c390e90f'
  'nvngx_dlssg.dll'   = '8d59d49b36410dd6b62fef2503a5871d347415bd85d943fa0848563a95dd50c7'
  'sl.reflex.dll'     = '443577e869352436ff7ec8f4d9c90418d3e95368436ce219261e0f4f07a38122'
  'sl.pcl.dll'        = '5698c38e722318681f215c9fe68e45b9bedd51378acc699d8eee26e961e57770'
}
function Sha([string]$f) { (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash.ToLower() }
$bin = Join-Path $Destino 'bin'
function Confere {
  if (-not (Test-Path $bin)) { return $false }
  $tem = @(Get-ChildItem -LiteralPath $bin -File | ForEach-Object Name)
  if (@($tem | Where-Object { $dlls.Keys -notcontains $_ }).Count) { return $false }   # nada além das 8
  foreach ($n in $dlls.Keys) {
    $f = Join-Path $bin $n
    if (-not (Test-Path -LiteralPath $f) -or (Sha $f) -ne $dlls[$n]) { return $false }
    $a = Get-AuthenticodeSignature -LiteralPath $f
    if ($a.Status -ne 'Valid' -or $a.SignerCertificate.Subject -notmatch 'CN=NVIDIA Corporation') { return $false }
  }
  $true
}
try {
  if (Confere) { "ja estava certo: $bin"; exit 0 }
  if ($SoConferir) { 'FALHOU: a pasta bin nao confere com os SHA-256/assinaturas fixados (enfileire de novo o preparar streamline)'; exit 1 }
  New-Item -ItemType Directory -Force $Destino | Out-Null
  $zip = Join-Path $Destino 'streamline-sdk-v2.14.16.zip'
  if (-not (Test-Path -LiteralPath $zip) -or (Sha $zip) -ne $zipSha) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    "baixando 263 MB de github.com/NVIDIA-RTX/Streamline ..."
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    if (Test-Path $curl) { & $curl -L --fail --silent --show-error -o $zip $url; if ($LASTEXITCODE) { throw "curl saiu com $LASTEXITCODE" } }
    else { $ProgressPreference = 'SilentlyContinue'; Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing }
  }
  $h = Sha $zip
  if ($h -ne $zipSha) { Remove-Item -LiteralPath $zip -Force; throw "o zip baixado tem SHA-256 $h, esperado ${zipSha}: apagado" }
  if (Test-Path $bin) { Remove-Item -LiteralPath $bin -Recurse -Force }
  New-Item -ItemType Directory -Force $bin, (Join-Path $Destino 'licencas') | Out-Null
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $z = [IO.Compression.ZipFile]::OpenRead($zip)
  try {
    foreach ($e in $z.Entries) {
      if ($e.FullName -match '^bin/x64/([^/]+)$' -and $dlls.Contains($Matches[1])) { [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $bin $Matches[1]), $true) }
      elseif ($e.FullName -eq 'license.txt') { [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $Destino 'licencas\streamline-license.txt'), $true) }
      elseif ($e.FullName -match '^bin/x64/([^/]+\.license\.txt)$') { [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $Destino "licencas\$($Matches[1])"), $true) }
    }
  } finally { $z.Dispose() }
  if (-not (Confere)) { Remove-Item -LiteralPath $bin -Recurse -Force; throw 'as DLLs extraídas não bateram com os SHA-256 fixados ou com a assinatura da NVIDIA: pasta bin apagada' }
  $origem = @("NVIDIA Streamline SDK v2.14.16 (DLSS 310.9.16), baixado em $(Get-Date -Format s) pelo kit",
    "Origem: $url", "SHA-256 do zip: $zipSha", 'DLLs (SHA-256):') + @($dlls.Keys | ForEach-Object { "$($dlls[$_])  bin\$_" })
  Set-Content (Join-Path $Destino 'ORIGEM.txt') -Encoding utf8 -Value $origem
  "ok: $bin"; exit 0
} catch { "FALHOU: $($_.Exception.Message)"; exit 1 }
'@

$script:ScriptPrepararFidelityFx = @'
# Baixa as 2 DLLs oficiais da AMD que a geração de quadros FSR 3 do victory carrega (FidelityFX SDK v2.4.0, ~30 MB),
# direto do GitHub OFICIAL da AMD (GPUOpen-LibrariesAndSDKs/FidelityFX-SDK, pasta Kits/FidelityFX/signedbin da tag v2.4.0).
# Versão fixada: cada DLL só é aceita com o SHA-256 abaixo e com assinatura Authenticode válida da "Advanced Micro Devices".
# Nada do pacote é executado. Não baixa de nenhum outro lugar. As DLLs são da AMD: cada PC baixa a sua cópia; não vão no kit.
# Vai no pacote assinado do kit: tarefa "preparar fidelityfx" (kit 17) e botão "Baixar" do launcher (kit 18).
# O kit chama: powershell -File preparar-fidelityfx.ps1 -Destino <trabalho>\amd\fidelityfx-2.4.0
# Sai com código 0 e imprime a pasta "bin" (use em VICTORY_FIDELITYFX_DIR); qualquer falha sai com código 1 e não deixa DLL para trás.
param([string]$Destino = 'C:\Jogos\victory-data\amd\fidelityfx-2.4.0',
      [switch]$SoConferir)   # (kit) antes de cada medição: só confere, nunca baixa nem refaz

try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch {}   # o kit lê a saída em UTF-8
$ErrorActionPreference = 'Stop'
$base = 'https://raw.githubusercontent.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/v2.4.0/Kits/FidelityFX'
$dlls = [ordered]@{
  'amd_fidelityfx_loader_dx12.dll'          = 'e2191d3c0828be45eb8affd4e3ec0378f2293adc345b772a7170edcf3b021ecb'
  'amd_fidelityfx_framegeneration_dx12.dll' = 'e6843252f58b0341a0d80f6a20bc0d840643ee95bc48c22cac08745344577bb6'
}
function Sha([string]$f) { (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash.ToLower() }
$bin = Join-Path $Destino 'bin'
function Confere {
  if (-not (Test-Path $bin)) { return $false }
  $tem = @(Get-ChildItem -LiteralPath $bin -Force | ForEach-Object Name)
  if (@($tem | Where-Object { $dlls.Keys -notcontains $_ }).Count) { return $false }   # nada além das 2
  foreach ($n in $dlls.Keys) {
    $f = Join-Path $bin $n
    if (-not (Test-Path -LiteralPath $f) -or (Sha $f) -ne $dlls[$n]) { return $false }
    $a = Get-AuthenticodeSignature -LiteralPath $f
    if ($a.Status -ne 'Valid' -or $a.SignerCertificate.Subject -notmatch 'CN=Advanced Micro Devices') { return $false }
  }
  $true
}
try {
  if (Confere) { "ja estava certo: $bin"; exit 0 }
  if ($SoConferir) { 'FALHOU: a pasta bin nao confere com os SHA-256/assinaturas fixados (enfileire de novo o preparar fidelityfx)'; exit 1 }
  if (Test-Path $bin) { Remove-Item -LiteralPath $bin -Recurse -Force }
  New-Item -ItemType Directory -Force $bin, (Join-Path $Destino 'licencas') | Out-Null
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
  function Baixa([string]$url, [string]$para) {
    if (Test-Path $curl) { & $curl -L --fail --silent --show-error -o $para $url; if ($LASTEXITCODE) { throw "curl saiu com $LASTEXITCODE em $url" } }
    else { $ProgressPreference = 'SilentlyContinue'; Invoke-WebRequest -Uri $url -OutFile $para -UseBasicParsing }
  }
  "baixando 30 MB de github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK (v2.4.0) ..."
  foreach ($n in $dlls.Keys) { Baixa "$base/signedbin/$n" (Join-Path $bin $n) }
  try { Baixa "$base/docs/license.md" (Join-Path $Destino 'licencas\license.md') } catch { "aviso: a licença não baixou ($($_.Exception.Message))" }
  if (-not (Confere)) { Remove-Item -LiteralPath $bin -Recurse -Force; throw 'as DLLs baixadas não bateram com os SHA-256 fixados ou com a assinatura da AMD: pasta bin apagada' }
  $origem = @("AMD FidelityFX SDK v2.4.0 (geração de quadros FSR), baixado em $(Get-Date -Format s) por preparar-fidelityfx.ps1 (kit)",
    "Origem: $base/signedbin/<arquivo>", 'DLLs (SHA-256):') + @($dlls.Keys | ForEach-Object { "$($dlls[$_])  bin\$_" })
  Set-Content (Join-Path $Destino 'ORIGEM.txt') -Encoding utf8 -Value $origem
  "ok: $bin"; exit 0
} catch { if (Test-Path $bin) { Remove-Item -LiteralPath $bin -Recurse -Force -ErrorAction SilentlyContinue }; "FALHOU: $($_.Exception.Message)"; exit 1 }
'@

# Roda o script da ação num powershell à parte, com prioridade baixa e tempo máximo; devolve código e linhas.
function Invoke-ScriptPreparo {
    param($Cfg, [string]$Acao, [int]$TimeoutS = 2400, [switch]$SoConferir)
    if ($script:AcoesPreparar -cnotcontains $Acao) { throw "ação de preparo desconhecida: $Acao" }
    $prep = Get-Preparo $Cfg $Acao
    $dirScripts = Join-Path $Cfg.trabalho 'scripts-kit'
    New-Item -ItemType Directory -Force $dirScripts | Out-Null
    $arq = Join-Path $dirScripts "preparar-$Acao.ps1"
    [IO.File]::WriteAllText($arq, $prep.script.Replace("`r`n", "`n").Replace("`n", "`r`n") + "`r`n", (New-Object Text.UTF8Encoding($true)))   # sempre o texto desta versão do kit
    $destino = $prep.pasta
    $tmp = Join-Path $Cfg.trabalho 'resultados'
    New-Item -ItemType Directory -Force $tmp | Out-Null
    $out = Join-Path $tmp "preparar-$Acao.out.txt"; $err = Join-Path $tmp "preparar-$Acao.err.txt"
    Remove-Item -LiteralPath $out, $err -Force -ErrorAction SilentlyContinue
    # Caminhos do Windows não têm aspas, então "..." basta. O script escreve em UTF-8 (ele mesmo ajusta o console).
    $p = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList (@('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', "`"$arq`"", '-Destino', "`"$destino`"") + @(if ($SoConferir) { '-SoConferir' })) `
        -RedirectStandardOutput $out -RedirectStandardError $err -WindowStyle Hidden -PassThru
    $null = $p.Handle   # sem guardar o handle já, o ExitCode do Start-Process -PassThru volta vazio
    try { $p.PriorityClass = 'BelowNormal' } catch {}
    $codigo = $null
    if (-not $p.WaitForExit($TimeoutS * 1000)) { & taskkill.exe /PID $p.Id /T /F 2>&1 | Out-Null; $codigo = -1 } else { $p.WaitForExit(); $codigo = $p.ExitCode }
    $linhas = @()
    foreach ($f in @($out, $err)) { if (Test-Path -LiteralPath $f) { $linhas += @([IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8) | Where-Object { $_.Trim() } | ForEach-Object { Clear-Texto ($_ -replace '[\x00-\x1f\x7f]', '') }) } }
    if ($codigo -eq -1) { $linhas += "FALHOU: passou de $TimeoutS s e foi interrompido" }
    Remove-Item -LiteralPath $out, $err -Force -ErrorAction SilentlyContinue
    return [pscustomobject]@{ codigo = $codigo; linhas = @($linhas); linha = $(if ($linhas.Count) { [string]$linhas[-1] } else { '' }) }
}

# Tarefa preparar: roda a ação e deixa o zip do resultado em enviar\ (a última linha do script vai no resultado).
function Invoke-Preparar {
    param($Cfg, $Tarefa)
    $r = Invoke-ScriptPreparo $Cfg $Tarefa.acao
    $quando = Get-Date
    $exec = "preparar-$($Tarefa.acao)-" + $quando.ToString('yyyyMMdd-HHmmss')
    $tmp = Join-Path $Cfg.trabalho "resultados\$exec"
    New-Item -ItemType Directory -Force $tmp | Out-Null
    $meta = Join-Path $tmp 'resultado.json'
    Write-Json $meta ([ordered]@{ kit = $script:KitVersao; tipo = 'preparar'; exec = $exec; acao = $Tarefa.acao; ok = ($r.codigo -eq 0); codigo = $r.codigo
                                  linha = $r.linha; saida = @($r.linhas | Select-Object -Last 15)
                                  tarefa = [ordered]@{ id = $Tarefa.id; nome = $Tarefa.nome }; maquina = [ordered]@{ nome = [string]$Cfg.nome } })
    New-Item -ItemType Directory -Force (Join-Path $Cfg.trabalho 'enviar') | Out-Null
    New-ZipDeArquivos (Join-Path $Cfg.trabalho "enviar\$($Tarefa.id)-$($quando.ToString('yyyyMMdd-HHmmss')).zip") ([ordered]@{ 'resultado.json' = $meta })
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    return $r
}

# Variáveis da tarefa no ambiente do jogo. VICTORY_STREAMLINE_DIR=kit vira a pasta bin do Streamline que o
# preparar baixou AQUI; antes de usar, o mesmo script confere de novo hashes e assinaturas (sem baixar nada).
function Set-VarsTarefa($Cfg, $Vars) {
    foreach ($k in @($Vars.Keys)) {
        $v = [string]$Vars[$k]
        $acaoVar = $null
        if ($k -ceq 'VICTORY_STREAMLINE_DIR') { $acaoVar = 'streamline' } elseif ($k -ceq 'VICTORY_FIDELITYFX_DIR') { $acaoVar = 'fidelityfx' }
        if ($acaoVar) {
            $prep = Get-Preparo $Cfg $acaoVar
            if ($v -cne 'kit') { throw "$k só aceita o valor 'kit'" }
            $base = $prep.pasta; $bin = Join-Path $base 'bin'
            $faltam = @($prep.dlls | Where-Object { -not (Test-Path -LiteralPath (Join-Path $bin $_)) })
            if (-not (Test-Path -LiteralPath (Join-Path $base 'ORIGEM.txt')) -or $faltam.Count) { throw "o $($prep.nome) não está preparado nesta máquina (falta uma tarefa 'preparar $acaoVar' antes desta)" }
            $r = Invoke-ScriptPreparo $Cfg $acaoVar 300 -SoConferir
            if ($r.codigo -ne 0) { throw "o $($prep.nome) desta máquina não passou na conferência: $($r.linha)" }
            $v = $bin
        }
        Set-Item -Path "env:$k" -Value $v
    }
}

function Get-ChaveAquecimento($Tarefa) { return "$(Get-IdConjunto $Tarefa):$($Tarefa.perfil)" }

function Enter-ExclusaoKit {
    $criado = $false
    $m = New-Object Threading.Mutex($false, 'Global\KitTestesVictory')
    try { $ok = $m.WaitOne(0) } catch [Threading.AbandonedMutexException] { $ok = $true }
    if (-not $ok) { return $null }
    return $m
}

# ---------------------------------------------------------------------------------------------
# Modo JOGAR (jogar.cmd): a pessoa joga a build marcada como "jogável" no servidor. Com som, sem
# teclas automáticas, sem limite de tempo, Series S. Saves e cache em <trabalho>\jogar\, separados
# dos da medição. Enquanto o arquivo JOGANDO existir (com o PID de quem joga), o trabalhador não
# pega tarefas.
# ---------------------------------------------------------------------------------------------
$script:ArquivoJogando = Join-Path $script:KitRaiz 'JOGANDO'
function Test-Jogando {
    if (-not (Test-Path -LiteralPath $script:ArquivoJogando)) { return $false }
    $pidJ = 0; try { [void][int]::TryParse(([IO.File]::ReadAllText($script:ArquivoJogando)).Trim(), [ref]$pidJ) } catch {}
    if ($pidJ -gt 0 -and (Get-Process -Id $pidJ -ErrorAction SilentlyContinue)) { return $true }
    Remove-Item -LiteralPath $script:ArquivoJogando -Force -ErrorAction SilentlyContinue   # trava velha (janela fechada à força)
    return $false
}

# Algum victory aberto PELO KIT (medição) está rodando? Caminho dentro de <trabalho>\exes.
function Test-MedicaoRodando($Cfg) {
    $raiz = [IO.Path]::GetFullPath((Join-Path $Cfg.trabalho 'exes')).TrimEnd('\') + '\'
    $nome = [IO.Path]::GetFileNameWithoutExtension($(if ($Cfg.exe_nome) { [string]$Cfg.exe_nome } else { 'victory.exe' }))
    foreach ($q in @(Get-Process -Name $nome -ErrorAction SilentlyContinue)) {
        $c = $null; try { $c = $q.Path } catch {}
        if ($c -and $c.StartsWith($raiz, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# Kit 20: a build jogável do servidor, com as mesmas conferências de uma tarefa (hash, assinaturas, só VICTORY_*),
# já baixada. Guarda nome/exe em <trabalho>\jogar\jogavel-atual.json (o -PrepararJogo estado lê sem rede).
function Get-JogavelValidada($Cfg) {
    $r = Invoke-Api $Cfg 'GET' '/api/jogavel' -TimeoutS 30
    if ($r.status -eq 404) { throw 'ainda não há nenhuma versão marcada para jogar. Avise quem organiza os testes.' }
    if ($r.status -ne 200) { throw "o servidor não respondeu (HTTP $($r.status))" }
    $j = $r.json.jogavel
    $t = ConvertTo-TarefaValida ([pscustomobject]@{ id = 'jogar'; nome = 'jogar'; exe = $j.exe; exe_assinatura = $j.exe_assinatura; perfil = $j.perfil; segundos = 60
                                                    env = $j.env; acompanha = $j.acompanha; acompanha_assinatura = $j.acompanha_assinatura })
    $exe = Get-Executavel $Cfg $t ''
    $base = Join-Path $Cfg.trabalho 'jogar'; New-Item -ItemType Directory -Force $base | Out-Null
    Write-Json (Join-Path $base 'jogavel-atual.json') ([ordered]@{ nome = [string]$j.nome; exe = $t.exe; perfil = $t.perfil; visto = (Get-Date).ToString('s') })
    return [pscustomobject]@{ j = $j; t = $t; exe = $exe }
}

# Cache do jogar: na primeira vez copia o dos testes (se houver espaço) para não recompilar tudo.
function Initialize-CacheJogar($Cfg) {
    $base = Join-Path $Cfg.trabalho 'jogar'; $cache = Join-Path $base 'cache'
    New-Item -ItemType Directory -Force $base | Out-Null
    if (-not (Test-Path -LiteralPath $cache)) {
        $origem = Join-Path $Cfg.trabalho 'cache'
        $tam = 0; if (Test-Path -LiteralPath $origem) { $tam = (Get-ChildItem -LiteralPath $origem -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum }
        $livre = 0; try { $livre = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($base)))).AvailableFreeSpace } catch {}
        if ($tam -gt 0 -and $livre -gt ($tam + 5GB)) {
            Write-Kit "Copiando o cache de shaders dos testes ($([Math]::Round($tam / 1GB, 1)) GB) para o jogo não recompilar tudo. Só na primeira vez..." 'Cyan'
            Copy-Item -LiteralPath $origem -Destination $cache -Recurse -Force
        } else { New-Item -ItemType Directory -Force $cache | Out-Null; if ($tam -gt 0) { Write-Kit 'Pouco espaço livre: o jogo monta o cache dele do zero (a primeira vez fica mais lenta).' 'Yellow' } }
    }
    return $cache
}

# ---- Kit 20: opções do Jogar escolhidas no launcher (lista FECHADA; cada uma vira um conjunto fixo de VICTORY_*) ----
# Valem só para o Jogar do dono do PC, por cima da receita da jogável do servidor. Medições não herdam nada disto.
function Get-TipoDisco([string]$Pasta) {
    try {
        $letra = ([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Pasta))).Substring(0, 1)
        $num = (Get-Partition -DriveLetter $letra -ErrorAction Stop).DiskNumber
        $pd = Get-PhysicalDisk -ErrorAction Stop | Where-Object { $_.DeviceId -eq "$num" } | Select-Object -First 1
        if ($pd) { return "$($pd.MediaType)/$($pd.BusType)" }
    } catch {}
    return '?'
}
function Test-ExeTemTexto([string]$Exe, [string]$Texto) { return ([Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($Exe)).IndexOf($Texto, [StringComparison]::Ordinal) -ge 0) }
function Get-SuporteJogar($Cfg, [string]$Exe, $J) {
    $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.Name })
    $rtxNova = [bool]($gpus | Where-Object { $_ -match 'RTX\s*(40|50)\d\d' })
    $nvidia = [bool]($gpus | Where-Object { $_ -match 'NVIDIA|GeForce|RTX' })
    $comp = { param($acao) $prep = Get-Preparo $Cfg $acao; if (-not (Test-Path -LiteralPath (Join-Path $prep.pasta 'bin'))) { return $false }; return ((Invoke-ScriptPreparo $Cfg $acao 300 -SoConferir).codigo -eq 0) }
    $s = [ordered]@{ nome = [string]$J.nome; dlss = $false; dlss_porque = ''; fg_nvidia = $false; fg_nvidia_porque = ''; fsr = $false; fsr_porque = ''; mnk = $false; mnk_porque = '' }
    if (-not (Test-ExeTemTexto $Exe 'VICTORY_DLSS')) { $s.dlss_porque = "a versão para jogar ($($J.nome)) não tem DLSS; até a candidata única ser promovida, DLSS só aparece onde a versão desta máquina tiver" }
    elseif (-not $nvidia) { $s.dlss_porque = 'DLSS precisa de placa NVIDIA RTX' }
    elseif (-not (& $comp 'streamline')) { $s.dlss_porque = 'baixe o Streamline (NVIDIA) em Componentes opcionais' }
    else { $s.dlss = $true }
    if (-not $s.dlss) { $s.fg_nvidia_porque = 'precisa de DLSS ligado' } elseif (-not $rtxNova) { $s.fg_nvidia_porque = 'geração de quadros da NVIDIA só em placas RTX 40/50' } else { $s.fg_nvidia = $true }
    if (-not $s.dlss) { $s.fsr_porque = 'precisa de DLSS ligado' }
    elseif (-not (Test-ExeTemTexto $Exe 'VICTORY_FSR_FRAMEGEN')) { $s.fsr_porque = "a versão para jogar ($($J.nome)) não tem a geração de quadros FSR" }
    elseif (-not (& $comp 'fidelityfx')) { $s.fsr_porque = 'baixe o FidelityFX (AMD) em Componentes opcionais' }
    else { $s.fsr = $true }
    $s.mnk_porque = 'mouse e teclado ainda não vem no kit'
    return [pscustomobject]$s
}
# Aplica as opções em $T (perfil e env); devolve $true se o jogo deve abrir mudo. Recusa com mensagem o que não é suportado.
function Set-OpcoesJogar($T, [hashtable]$O, $S) {
    $e = $T.env
    $tira = { param([string[]]$ks) foreach ($k in $ks) { if ($e.Contains($k)) { $e.Remove($k) } } }
    if ($O.Perfil) { $T.perfil = ([string]$O.Perfil).ToLowerInvariant() }
    if ($O.RT -eq '1') { $e['VICTORY_SKIP_PIPELINES'] = 'none' } elseif ($O.RT -eq '0') { $e['VICTORY_SKIP_PIPELINES'] = 'rt_off' }
    $up = [string]$O.Upscaling
    if ($up -in @('propria', 'cheia')) {
        & $tira @('VICTORY_DLSS', 'VICTORY_STREAMLINE_DIR', 'VICTORY_FRAMEGEN', 'VICTORY_FSR_FRAMEGEN', 'VICTORY_FIDELITYFX_DIR')
        $e['VICTORY_OWN_UPSCALER'] = '1'
        if ($up -eq 'propria') { $e['VICTORY_RENDER_SCALE'] = '0.6667' } else { & $tira @('VICTORY_RENDER_SCALE') }
    } elseif ($up) {
        if (-not $S.dlss) { throw "DLSS indisponível: $($S.dlss_porque)" }
        & $tira @('VICTORY_OWN_UPSCALER', 'VICTORY_RENDER_SCALE')
        $e['VICTORY_STREAMLINE_DIR'] = 'kit'; $e['VICTORY_DLSS'] = $up
    }
    $fg = [string]$O.FG
    if ($fg -eq 'off') { & $tira @('VICTORY_FRAMEGEN', 'VICTORY_FSR_FRAMEGEN', 'VICTORY_FIDELITYFX_DIR') }
    elseif ($fg) {
        if (-not $e.Contains('VICTORY_DLSS')) { throw 'geração de quadros precisa de um modo DLSS' }
        if ($fg -eq 'nvidia' -and -not $S.fg_nvidia) { throw "geração de quadros NVIDIA indisponível: $($S.fg_nvidia_porque)" }
        if ($fg -eq 'fsr' -and -not $S.fsr) { throw "geração de quadros FSR indisponível: $($S.fsr_porque)" }
        $e['VICTORY_FRAMEGEN'] = '1'
        if ($fg -eq 'fsr') { $e['VICTORY_FSR_FRAMEGEN'] = '1'; $e['VICTORY_FIDELITYFX_DIR'] = 'kit' } else { & $tira @('VICTORY_FSR_FRAMEGEN', 'VICTORY_FIDELITYFX_DIR') }
    }
    if ($O.FGDebug -eq '0') { $e['VICTORY_FG_DEBUG'] = '0' } elseif ($O.FGDebug -eq '1') { & $tira @('VICTORY_FG_DEBUG') }
    if ($O.Mnk -eq '1' -and -not $S.mnk) { throw "mouse e teclado indisponível: $($S.mnk_porque)" }
    return ($O.Som -eq '0')
}

function Invoke-Jogar {
    param($Cfg, [switch]$Online, [string]$NomeOnline = '', [hashtable]$Opcoes = $null)
    [IO.File]::WriteAllText($script:ArquivoJogando, [string]$PID)
    $p = $null
    try {
        if (Test-MedicaoRodando $Cfg) {
            Write-Kit 'Há uma medição rodando agora. Esperando ela terminar (até uns 6 minutos); o kit não começa outra.' 'Yellow'
            while (Test-MedicaoRodando $Cfg) { Start-Sleep -Seconds 3 }
            Start-Sleep -Seconds 3
        }
        $jv = Get-JogavelValidada $Cfg
        $j = $jv.j; $t = $jv.t; $exe = $jv.exe
        Write-Kit "Versão para jogar: '$($j.nome)' (exe $($t.exe.Substring(0, 8)))" 'Cyan'
        $descJ = Get-DescricaoLimpa $j.descricao; if ($descJ) { Write-Kit "  O que esta versão traz: $descJ" 'Gray' }
        $mudoJ = $false
        if ($Opcoes -and @($Opcoes.Values | Where-Object { $_ }).Count) {
            $mudoJ = Set-OpcoesJogar $t $Opcoes (Get-SuporteJogar $Cfg $exe $j)
            Write-Kit "  Opções do launcher: Series $($t.perfil.ToUpper()); $(@($Opcoes.GetEnumerator() | Where-Object { $_.Value } | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ', ')" 'Gray'
            if ($mudoJ) { [void](Initialize-KitNativo) }
        }

        # Kit 11: confere o pacote do jogo antes de abrir. Se faltar algo, mostra e manda o diagnóstico (não abre).
        $tpJ = Test-PastaJogo $Cfg.jogo
        $diagJ = @(Get-DiagnosticoPasta $Cfg.jogo -ProcurarOutras:(-not $tpJ.ok))
        if (-not $tpJ.ok) {
            Write-Kit 'A pasta do jogo está INCOMPLETA; o jogo fecharia logo ao abrir. O que o kit encontrou:' 'Red'
            foreach ($x in ($diagJ | Where-Object { $_ -notlike '  *' -or $_ -like '  -> *' })) { Write-Kit "  $x" 'Yellow' }
            Write-Kit "Copie TODOS os arquivos do pacote do jogo para junto do $($script:NomeJogoExe) (ou escolha a pasta COMPLETA acima)." 'Yellow'
            Write-Kit 'Para escolher outra pasta: feche esta janela e abra o iniciar.cmd ou o jogar.cmd de novo; o kit pergunta a pasta.' 'Yellow'
            $sessao = 'jogo-' + (Get-Date).ToString('yyyyMMdd-HHmm')
            $meta = [ordered]@{ kit = $script:KitVersao; tipo = 'jogo'; exec = $sessao; build = [ordered]@{ nome = [string]$j.nome; exe = $t.exe; env = $t.env }
                                maquina = [ordered]@{ nome = [string]$Cfg.nome }; inicio_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'); duracao_s = 0
                                codigo_saida = -10; fechou_sozinho = $true; saida = 'pasta_incompleta'; fps = $null; draws = $null
                                pasta_jogo = [ordered]@{ ok = $false; faltam = @($tpJ.faltam); faltam_dados = @($tpJ.faltam_dados) } }
            if ($Cfg.classe -eq 'aberta') { return }   # kit 18: máquina aberta não manda log de sessão
            $zip = New-ZipDeJogo $Cfg '' $meta $false -Diagnostico $diagJ
            try { $up = Invoke-Api $Cfg 'POST' '/api/jogo/sessao' -ArquivoEnvio $zip -TimeoutS 120 } catch { $up = $null }
            if ($up -and $up.status -eq 200) { Remove-Item -LiteralPath $zip -Force; Write-Kit 'Diagnóstico enviado a quem organiza os testes.' 'Green' }
            return
        }

        $base = Join-Path $Cfg.trabalho 'jogar'
        $dados = Join-Path $base 'data'
        New-Item -ItemType Directory -Force $base | Out-Null
        if (-not (Test-Path -LiteralPath $dados)) {
            # Primeira vez: começa do ponto do prólogo (o mesmo save da medição). Depois disso o jogo é dele.
            New-Item -ItemType Directory -Force $dados | Out-Null
            Copy-Item -Path (Join-Path (Get-PastaSave $Cfg $t '') $script:TituloId) -Destination $dados -Recurse -Force
            Write-Kit "Saves do jogo: $dados (começa no prólogo; separado dos testes)."
        }
        $cache = Initialize-CacheJogar $Cfg

        Get-ChildItem env:VICTORY_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
        $env:VICTORY_GAME_DIR = $Cfg.jogo; $env:VICTORY_CACHE_DIR = $cache; $env:VICTORY_DATA_DIR = $dados
        Set-VarsTarefa $Cfg $t.env
        $env:VICTORY_PIPELINE_BOOK = '1'   # sempre no jogar: anota as pipelines usadas (o "warm --used" usa esse livro)
        $exec = Join-Path $Cfg.trabalho 'exec'

        # Pré-carga de shaders, com os MESMOS diretórios do jogo. Se falhar, o jogo abre assim mesmo.
        $marcaShaders = Join-Path $base "shaders-$($t.exe.Substring(0, 16)).ok"
        $livro = Join-Path $cache 'pipelines\known-pipelines.bin'   # o livro de pipelines que o "warm --used" lê (o victory o grava com VICTORY_PIPELINE_BOOK=1)
        if (-not (Test-Path -LiteralPath $marcaShaders)) {
            Write-Kit 'Preparando shaders (só na primeira vez e depois de cada atualização; pode levar alguns minutos)...' 'Cyan'
            $c = Invoke-PreCarga $exe @('shaders', "`"$($Cfg.jogo)`"") $exec (Join-Path $base 'preparo-shaders.txt') 3600
            if ($c -eq 0) { [IO.File]::WriteAllText($marcaShaders, (Get-Date).ToString('s')) } else { Write-Kit "A preparação de shaders não terminou bem (código $c); abro o jogo assim mesmo." 'Yellow' }
        }
        if ((Test-Path -LiteralPath $livro) -and (Get-Item -LiteralPath $livro).Length -gt 0) {
            Write-Kit 'Aquecendo as pipelines das últimas sessões...' 'Cyan'
            $c = Invoke-PreCarga $exe @('warm', '--used') $exec (Join-Path $base 'preparo-warm.txt') 1800
            if ($c -ne 0) { Write-Kit "O aquecimento não terminou bem (código $c); abro o jogo assim mesmo." 'Yellow' }
        }

        # Kit 15: jogar-online.cmd - prepara o cliente do multiplayer (DLL embutida neste arquivo, conferida por hash).
        $mp = $null
        if ($Online) {
            try { $mp = Initialize-Multiplayer $Cfg $NomeOnline } catch { Write-Kit "Multiplayer desligado nesta sessão: $($_.Exception.Message)" 'Yellow'; $mp = $null }
        }
        $jogoExe = Join-Path $Cfg.jogo $script:NomeJogoExe
        $argumentos = @('run', "`"$jogoExe`"", '--execute'); if ($t.perfil -eq 's') { $argumentos += @('--console', 'series-s') }
        try { [void](Invoke-Api $Cfg 'POST' '/api/pulso' -Json @{ estado = 'jogando'; motivo = $j.nome } -TimeoutS 20) } catch {}
        Write-Kit 'Abrindo o jogo. É uma versão de TESTE: pode travar ou fechar sozinha. Para sair, feche a janela do jogo.' 'Green'
        $inicio = Get-Date; $inicioUtc = [DateTime]::UtcNow
        $sessao = 'jogo-' + $inicio.ToString('yyyyMMdd-HHmm')
        $log = Join-Path $base "ultimo-$sessao.txt"   # ultimo-jogo-AAAAMMDD-HHMM.txt
        $p = Start-Process -FilePath $exe -ArgumentList $argumentos -PassThru -NoNewWindow -WorkingDirectory $exec -RedirectStandardError $log -RedirectStandardOutput "$log.out"
        $null = $p.Handle
        $ultimoPulso = Get-Date
        $silJ = $false
        while (-not $p.HasExited) {
            Start-Sleep -Seconds 2
            if ($mudoJ -and -not $silJ) { try { $silJ = [KitNativo]::Silenciar([uint32]$p.Id) } catch {} }   # kit 20: "som desligado" no launcher
            if ($mp -and -not $mp.injetado) { try { Invoke-MultiplayerNoJogo $mp $p } catch { $mp.injetado = $true; Write-Kit "Multiplayer desligado nesta sessão ($($_.Exception.Message)); o jogo segue." 'Yellow' } }
            if (((Get-Date) - $ultimoPulso).TotalSeconds -ge 60) { $ultimoPulso = Get-Date; try { [void](Invoke-Api $Cfg 'POST' '/api/pulso' -Json @{ estado = 'jogando'; motivo = $j.nome } -TimeoutS 20) } catch {} }
        }
        $codigo = $p.ExitCode; $durou = [int]((Get-Date) - $inicio).TotalSeconds
        if ($codigo -eq 0) { Write-Kit 'O jogo fechou.' 'Green' } else { Write-Kit "O jogo fechou sozinho, com o código $codigo. Se puder, anote mais ou menos onde estava." 'Yellow' }

        # Guarda só as 5 últimas sessões e manda o log desta ao servidor (compactado, caminhos limpos).
        Get-ChildItem -LiteralPath $base -Filter 'ultimo-jogo-*.txt' | Sort-Object LastWriteTime -Descending | Select-Object -Skip 5 | ForEach-Object { Remove-Item -LiteralPath $_.FullName, "$($_.FullName).out" -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Milliseconds 500
        $rs = Get-ResumoLog -Arquivos @($log) -Rotulo $sessao
        $fps = $null; $draws = $null
        foreach ($x in @($rs.resumo_sem_filtro, $rs.resumo)) { if ($x) { $fps = $x.fps; $draws = $x.draws } }
        $meta = [ordered]@{ kit = $script:KitVersao; tipo = 'jogo'; exec = $sessao; build = [ordered]@{ nome = [string]$j.nome; exe = $t.exe; env = $t.env }
                            maquina = [ordered]@{ nome = [string]$Cfg.nome }; inicio_utc = $inicioUtc.ToString('yyyy-MM-ddTHH:mm:ssZ'); duracao_s = $durou
                            codigo_saida = $codigo; fechou_sozinho = ($codigo -ne 0); saida = $(if ($codigo -ne 0) { 'saiu' } else { 'fechado' })
                            fps = $fps; draws = $draws; registros_fps = $rs.registros_fps; resumo = $rs.resumo; resumo_sem_filtro = $rs.resumo_sem_filtro; host_mediana = $rs.host_mediana; fg = $rs.fg
                            log = [ordered]@{ linhas = $rs.linhas; erros = $rs.erros; avisos = $rs.avisos; panicos = $rs.panicos }
                            erros_ultimos = @($rs.erros_ultimos | ForEach-Object { Limit-Texto (Clear-Texto $_) 420 }) }
        $zip = $null; if ($Cfg.classe -ne 'aberta') { $zip = New-ZipDeJogo $Cfg $log $meta $false -Diagnostico $diagJ }   # kit 18: aberta não manda log de sessão
        if ($zip) {
            try { $up = Invoke-Api $Cfg 'POST' '/api/jogo/sessao' -ArquivoEnvio $zip -TimeoutS 300 } catch { $up = $null }
            if ($up -and $up.status -eq 200) { Remove-Item -LiteralPath $zip -Force; Write-Kit 'Registro da sessão enviado (ajuda a achar os defeitos). Obrigado!' 'Green' }
            else { Write-Kit 'Não consegui enviar o registro da sessão agora; o kit tenta de novo depois.' 'Yellow' }
        }
    } finally {
        Get-ChildItem env:VICTORY_* -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item "env:$($_.Name)" }
        Remove-Item -LiteralPath $script:ArquivoJogando -Force -ErrorAction SilentlyContinue
        try { [void](Invoke-Api $Cfg 'POST' '/api/pulso' -Json @{ estado = 'livre'; motivo = '' } -TimeoutS 20) } catch {}
    }
}

# Roda o victory.exe com um dos subcomandos fixos de pré-carga ("shaders <pasta do jogo>" ou
# "warm --used"), com o ambiente já montado. Devolve o código de saída (ou -1 se passou do limite).
function Invoke-PreCarga {
    param([string]$Exe, [string[]]$Argumentos, [string]$Pasta, [string]$Log, [int]$LimiteS)
    if (@('shaders', 'warm') -cnotcontains $Argumentos[0]) { throw 'pré-carga desconhecida' }
    try {
        $q = Start-Process -FilePath $Exe -ArgumentList $Argumentos -PassThru -NoNewWindow -WorkingDirectory $Pasta -RedirectStandardError $Log -RedirectStandardOutput "$Log.out"
        $null = $q.Handle
        try { $q.PriorityClass = 'BelowNormal' } catch {}
        if (-not $q.WaitForExit($LimiteS * 1000)) { try { & cmd.exe /c "taskkill /PID $($q.Id) /T /F >nul 2>&1" } catch {}; return -1 }
        return $q.ExitCode
    } catch { Write-Kit "pré-carga: $($_.Exception.Message)" 'Yellow'; return -2 }
}

# Zip de uma sessão de jogo: o log (caminhos limpos) e, se pedido, os saves do jogar (sem o cache).
function New-ZipDeJogo {
    param($Cfg, [string]$Log, $Meta, [bool]$ComSaves, [string]$Nome = '', [string[]]$Diagnostico = @())
    $tmp = Join-Path $Cfg.trabalho "resultados\$($Meta.exec)"
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    New-Item -ItemType Directory -Force $tmp | Out-Null
    $itens = [ordered]@{}
    if ($Diagnostico.Count) {
        $dp = Join-Path $tmp 'pasta-jogo.txt'
        [IO.File]::WriteAllLines($dp, [string[]]@($Diagnostico | ForEach-Object { Limit-Texto $_ 400 }), $script:Utf8SemBom)
        $itens['pasta-jogo.txt'] = $dp
    }
    foreach ($par in @(@($Log, 'log.txt'), @("$Log.out", 'log.out.txt'))) {
        if (-not $par[0] -or -not (Test-Path -LiteralPath $par[0])) { continue }
        $dest = Join-Path $tmp $par[1]
        $sr = Open-LeituraPartilhada $par[0]; $sw = New-Object IO.StreamWriter($dest, $false, $script:Utf8SemBom)
        try { while ($null -ne ($l = $sr.ReadLine())) { $sw.WriteLine((Clear-Texto $l)) } } finally { $sr.Dispose(); $sw.Dispose() }
        $itens[$par[1]] = $dest
    }
    if ($ComSaves) {
        # Só os saves e o perfil do jogo (o mesmo tipo de arquivo do save do kit), até 60 MB.
        $raiz = Join-Path $Cfg.trabalho "jogar\data\$($script:TituloId)"
        $total = 0; $lista = @()
        foreach ($sub in 'saves', 'storage\settings') {
            $d = Join-Path $raiz $sub
            if (-not (Test-Path -LiteralPath $d)) { continue }
            foreach ($f in Get-ChildItem -LiteralPath $d -Recurse -File -Force) {
                if ($f.Length -gt 20MB -or ($total + $f.Length) -gt 60MB) { continue }
                $total += $f.Length
                $rel = 'data/' + $script:TituloId + '/' + $f.FullName.Substring($raiz.Length + 1).Replace('\', '/')
                $itens[$rel] = $f.FullName; $lista += $rel
            }
        }
        $Meta['saves'] = @($lista)
    }
    $mj = Join-Path $tmp 'resultado.json'; Write-Json $mj $Meta; $itens['resultado.json'] = $mj
    $pastaEnvio = Join-Path $Cfg.trabalho 'enviar-jogo'
    if (-not $Nome) { $Nome = "$($Meta.exec).zip"; New-Item -ItemType Directory -Force $pastaEnvio | Out-Null; $zip = Join-Path $pastaEnvio $Nome }
    else { $zip = Join-Path $Cfg.trabalho "enviar\$Nome" }
    New-ZipDeArquivos $zip $itens
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    return $zip
}

# Pedido do orquestrador (tarefa "jogo"): a sessão de jogo mais recente desta máquina, com os saves.
function New-ZipDePedidoJogo {
    param($Cfg, [string]$TarefaId)
    $base = Join-Path $Cfg.trabalho 'jogar'
    $ult = Get-ChildItem -LiteralPath $base -Filter 'ultimo-jogo*.txt' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $ult -and -not (Test-Path -LiteralPath (Join-Path $base 'data'))) { return $null }
    $quando = if ($ult) { $ult.LastWriteTime } else { Get-Date }
    $meta = [ordered]@{ kit = $script:KitVersao; tipo = 'jogo'; exec = 'jogo-' + $quando.ToString('yyyyMMdd-HHmm'); tarefa = [ordered]@{ id = $TarefaId; nome = 'jogo' }
                        maquina = [ordered]@{ nome = [string]$Cfg.nome }; log_arquivo = $(if ($ult) { $ult.Name } else { $null }); log_modificado = $quando.ToString('s')
                        sessoes_guardadas = @(Get-ChildItem -LiteralPath $base -Filter 'ultimo-jogo*.txt' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | ForEach-Object { "$($_.Name) $($_.LastWriteTime.ToString('s')) $($_.Length)" }) }
    return (New-ZipDeJogo $Cfg $(if ($ult) { $ult.FullName } else { '' }) $meta $true "$TarefaId-log.zip")
}

# ---------------------------------------------------------------------------------------------
# Multiplayer (jogar-online.cmd), só para máquinas CONVIDADAS. Desde o kit 18 este arquivo não traz nada do cliente:
# o servidor entrega, só a quem tem convite, um zip assinado pelo orquestrador com o cliente (projeto gta6-multiplayer)
# e o script que o carrega no jogo; o kit confere assinatura e SHA-256 antes de extrair e antes de usar. O cliente lê a posição
# do jogador, conversa por UDP com o relay do grupo e mostra o outro jogador como o NPC mais próximo.
# Só sai do PC: o nome escolhido e a posição/velocidade do personagem, para o relay abaixo.
# ---------------------------------------------------------------------------------------------
# Kit 18: relay e segredo NÃO ficam mais aqui (este arquivo vai a pacote público): vêm do servidor, só para
# máquinas convidadas (GET /api/mp, autenticado pelo token), a cada sessão.

function Initialize-Multiplayer($Cfg, [string]$NomeDado = '') {
    if ($Cfg.classe -eq 'aberta' -or $Cfg.aberto) { throw 'o multiplayer é só para quem tem convite, por enquanto' }
    $rm = Invoke-Api $Cfg 'GET' '/api/mp' -TimeoutS 30
    if ($rm.status -ne 200) { throw "o servidor não entregou a configuração do multiplayer (HTTP $($rm.status))" }
    $relay = [string]$rm.json.relay; $segredo = [string]$rm.json.segredo
    if ($relay -cnotmatch '^[0-9A-Za-z.-]{1,64}:\d{1,5}$' -or $segredo -cnotmatch '^[A-Za-z0-9]{8,64}$') { throw 'configuração do multiplayer inválida' }
    $dir = Join-Path $Cfg.trabalho 'jogar\multiplayer'
    New-Item -ItemType Directory -Force $dir | Out-Null
    # Kit 18: o cliente (g6mp_client.dll) e o injetar.ps1 vêm num zip assinado pelo orquestrador, entregue só às
    # convidadas. Assinatura e SHA-256 conferidos antes de extrair; os dois arquivos, de novo antes de usar.
    $shaP = [string]$rm.json.pacote.sha256
    if ($shaP -cnotmatch '^[0-9a-f]{64}$') { throw 'o servidor não tem o pacote do multiplayer' }
    if (-not (Test-Assinatura 'mp' $shaP ([string]$rm.json.pacote.assinatura))) { throw 'o pacote do multiplayer não tem assinatura válida: recusado' }
    $pasta = Join-Path $dir ('pacote-' + $shaP.Substring(0, 12))
    $dll = Join-Path $pasta 'g6mp_client.dll'; $inj = Join-Path $pasta 'injetar.ps1'; $car = Join-Path $pasta 'g6mp-inject.exe'; $man = Join-Path $pasta 'hashes.json'
    $okPasta = $false
    if ((Test-Path -LiteralPath $man) -and (Test-Path -LiteralPath $dll) -and (Test-Path -LiteralPath $inj) -and (Test-Path -LiteralPath $car)) {
        $h = Read-Json $man; $okPasta = ($h.pacote -eq $shaP -and (Get-Sha256 $dll) -eq $h.dll -and (Get-Sha256 $inj) -eq $h.injetar -and (Get-Sha256 $car) -eq $h.carregador)
    }
    if (-not $okPasta) {
        $zip = Join-Path $dir "pacote-$shaP.zip"
        Get-Blob $Cfg $shaP $zip '' 'o pacote do multiplayer'
        if (Test-Path -LiteralPath $pasta) { Remove-Item -LiteralPath $pasta -Recurse -Force }
        [void](Expand-ZipSeguro $zip $pasta '^(g6mp_client\.dll|injetar\.ps1|g6mp-inject\.exe)$' 8MB)
        Remove-Item -LiteralPath $zip -Force
        if (-not (Test-Path -LiteralPath $dll) -or -not (Test-Path -LiteralPath $inj) -or -not (Test-Path -LiteralPath $car)) { Remove-Item -LiteralPath $pasta -Recurse -Force; throw 'o pacote do multiplayer veio incompleto' }
        Write-Json $man ([ordered]@{ pacote = $shaP; dll = (Get-Sha256 $dll); injetar = (Get-Sha256 $inj); carregador = (Get-Sha256 $car) })
    }
    $hm = Read-Json $man; $sha = [string]$hm.dll
    # Nome que os outros veem: pergunta uma vez e guarda.
    $arqNome = Join-Path $dir 'nome.txt'
    $nome = ''; if (Test-Path -LiteralPath $arqNome) { $nome = ([IO.File]::ReadAllText($arqNome)).Trim() }
    if ($NomeDado -and $NomeDado.Trim() -match '^[A-Za-z0-9 _-]{1,24}$') { $nome = $NomeDado.Trim(); [IO.File]::WriteAllText($arqNome, $nome) }   # kit 17: vindo do launcher
    if ($nome -notmatch '^[A-Za-z0-9 _-]{1,24}$') {
        $sug = [string]$Cfg.nome; if ($sug -notmatch '^[A-Za-z0-9 _-]{1,24}$') { $sug = 'jogador' }
        $nome = ([string](Read-Host "Seu nome no multiplayer (letras, números, espaço, _ ou -; Enter = $sug)")).Trim()
        if ($nome -notmatch '^[A-Za-z0-9 _-]{1,24}$') { $nome = $sug }
        [IO.File]::WriteAllText($arqNome, $nome)
    }
    Remove-Item -LiteralPath (Join-Path $dir 'g6mp-ghost.off') -Force -ErrorAction SilentlyContinue
    $cfgTxt = "relay  = $relay`nsecret = $segredo`nname   = $nome`nhz     = 10`nmode   = game`nghost  = on`n"
    [IO.File]::WriteAllText((Join-Path $dir 'g6mp-client.cfg'), $cfgTxt, (New-Object Text.ASCIIEncoding))
    Write-Kit "Multiplayer: você entra como '$nome' no servidor do grupo. O outro jogador aparece como o NPC mais próximo de você." 'Cyan'
    Write-Kit "  (registro do multiplayer: $dir\g6mp-client.log)" 'Gray'
    return [pscustomobject]@{ dll = $dll; sha = $sha; injetar = $inj; sha_injetar = [string]$hm.injetar; carregador = $car; sha_carregador = [string]$hm.carregador; injetado = $false; desde = Get-Date }
}

# Chamado a cada 2 s enquanto o jogo roda: injeta quando a imagem do jogo já está carregada.
function Invoke-MultiplayerNoJogo($Mp, $Processo) {
    $carregado = $false
    try { $Processo.Refresh(); $carregado = [bool](@($Processo.Modules) | Where-Object { $_.ModuleName -like 'victory-image*' }) } catch {}
    if (-not $carregado) {
        if (((Get-Date) - $Mp.desde).TotalMinutes -gt 10) { $Mp.injetado = $true; Write-Kit 'Multiplayer: o jogo não carregou em 10 minutos; desisti nesta sessão.' 'Yellow' }
        return
    }
    $Mp.injetado = $true   # só uma tentativa por sessão: se falhar, vira aviso e o jogo segue
    if ((Get-Sha256 $Mp.dll) -ne $Mp.sha -or (Get-Sha256 $Mp.injetar) -ne $Mp.sha_injetar -or (Get-Sha256 $Mp.carregador) -ne $Mp.sha_carregador) { Write-Kit 'Multiplayer: o pacote mudou no disco; não vou usar.' 'Red'; return }
    # A falha aqui (ex.: antivírus bloqueando o carregador) é só um aviso: o jogo continua normalmente.
    try {
        $erro = [string](& $Mp.injetar -ProcId $Processo.Id -Dll $Mp.dll)
        if ($erro) { Write-Kit "Multiplayer: não consegui ligar o cliente no jogo ($erro). O jogo segue normal, só sem multiplayer nesta sessão." 'Yellow' }
        else { Write-Kit 'Multiplayer: cliente ligado no jogo. Ele conecta sozinho quando você estiver no mundo.' 'Green' }
    } catch {
        Write-Kit "Multiplayer desligado nesta sessão ($($_.Exception.Message)). O jogo segue normal. Se o antivírus tiver avisado, foi o cliente do multiplayer." 'Yellow'
    }
}


# ---------------------------------------------------------------------------------------------
# Kit 17: launcher (janela launcher.cmd: Jogar / Ajudar no desenvolvimento / Multiplayer), da sessão launcher-victory.
# Vem DENTRO deste arquivo (a atualização automática só traz worker/comum/rodar-lote/.cmd antigos), coberto pela
# assinatura do kit; o worker grava launcher.ps1 e launcher.cmd na pasta do kit se faltarem ou mudarem.
# O bloco entre as marcas é gerado por embutir-launcher.ps1 (não edite à mão).
# ---------------------------------------------------------------------------------------------
$script:LauncherCmdNome = 'launcher.cmd'
function Install-Launcher {
    if ([string]$script:LauncherSha256 -cnotmatch '^[0-9a-f]{64}$') { return }
    foreach ($par in @(@('launcher.ps1', $script:LauncherSha256, 'Get-LauncherBase64'), @($script:LauncherCmdNome, $script:LauncherCmdSha256, 'Get-LauncherCmdBase64'))) {
        $dest = Join-Path $script:KitRaiz $par[0]
        if ((Test-Path -LiteralPath $dest) -and (Get-Sha256 $dest) -eq $par[1]) { continue }
        $tmp = "$dest.novo"
        [IO.File]::WriteAllBytes($tmp, [Convert]::FromBase64String((& $par[2])))
        if ((Get-Sha256 $tmp) -ne $par[1]) { Remove-Item -LiteralPath $tmp -Force; throw "o $($par[0]) embutido não confere com o hash" }
        Move-Item -LiteralPath $tmp -Destination $dest -Force
    }
}
# >>> launcher embutido
$script:LauncherSha256 = 'eeb588519753cc1956d51acc679c13690dec9348911870ecb09edf531a3dc682'
$script:LauncherCmdSha256 = '3df5b38ba2d90bee8a47a01b8ffdf2a99db90302b10b5ba66c98e151c56a2a0f'
function Get-LauncherBase64 { return '77u/IyBMYXVuY2hlciBkbyBHVEEgVkkgKHZpY3RvcnkpOiB1bWEgamFuZWxhIGNvbSB0csOqcyBtb2RvcyDigJQgSm9nYXIsIEVudHJhciBuYSBmaWxhIGRlIHRlc3RlcyBlIE11bHRpcGxheWVyLgojIEZ1bmNpb25hIGVtIGRvaXMgbHVnYXJlcyAobyAibGF5b3V0IiDDqSBkZXNjb2JlcnRvIG5hIHBhcnRpZGEsIGVtIEdldC1MYXlvdXQpOgojICAga2l0ICAgIGxhdW5jaGVyLnBzMSBuYSBwYXN0YSBkbyBraXQgKGFvIGxhZG8gZGUgd29ya2VyLnBzMSBlIGNvbXVtLnBzMSk6IHPDsyBjaGFtYSBvIHdvcmtlci5wczEgZG8ga2l0CiMgICAgICAgICAgKC1Kb2dhciwgLUFnZW50ZSwgLUNvbXBvbmVudGVzLy1CYWl4YXIpIGUgbyBpbmljaWFyLmNtZDsgbmFkYSBkZSBjYW1pbmhvLCBzZXJ2aWRvciBvdSBzZWdyZWRvIGFxdWkuCiMgICBsb2NhbCAgUEMgZGUgcXVlbSBvcmdhbml6YTogVE9ET1Mgb3MgY2FtaW5ob3MgdsOqbSBkZSBsYXVuY2hlci5sb2NhbC5qc29uIGFvIGxhZG8gZG8gbGF1bmNoZXIgKG7Do28gw6kgcHVibGljYWRvKTsKIyAgICAgICAgICBtZXNtYSBjaGFtYWRhIGRvcyBqb2dhci0qLnBzMSAocmVjZWl0YSBkYSB6MzIgKyBvcMOnw7VlcykgZSBvIG1lc21vIHRyaW5jbyBkYSBwbGFjYS4KIyAgIG5lbmh1bSBmb3JhIGRvIGtpdCBlIHNlbSBsYXVuY2hlci5sb2NhbC5qc29uOiBzw7MgYXZpc2EgcGFyYSBhYnJpciBvIGxhdW5jaGVyIGRlIGRlbnRybyBkYSBwYXN0YSBkbyBraXQuCiMgVXNvOgojICAgSm9nYXIuY21kIChkdXBsbyBjbGlxdWUpICAgICAgICAgICAgICAgICAgICAgYWJyZSBhIGphbmVsYQojICAgcG93ZXJzaGVsbCAtRmlsZSBsYXVuY2hlci5wczEgLVNpbXVsYXIgWy1Nb2RvIGpvZ2FyfGFqdWRhcnxtdWx0aXBsYXllcl0gW29ww6fDtWVzXSAgIHPDsyBtb3N0cmEgbyBxdWUgZmFyaWEKIyAgIG9ww6fDtWVzOiAtQ29uc29sZSBTfFggLVJUIDB8MSAtVXBzY2FsaW5nIHByb3ByaWF8Y2hlaWF8cXVhbGl0eXxiYWxhbmNlZHxwZXJmb3JtYW5jZSAtRkcgMHwxIC1GR0RlYnVnIDB8MQojICAgICAgICAgICAtU29tIDB8MSAtQnVpbGQgam9nYXZlbHxkbHNzIC1DaGFvIDB8MSAtTW5rIDB8MSAtTm9tZSA8bm9tZSBubyBtdWx0aXBsYXllcj4KIyAgICAgICAgICAgLUFqdWRhIGVudHJhcnxzYWlyfGNvbnRpbnVhcnxwYXJhci1hZ29yYXxwYXJ0aWNpcGFyfGNvbnZpdGUgWy1Kb2dvIDxwYXN0YSBkbyBqb2dvPl0KIyAgICAgICAgICAgKHBhcnRpY2lwYXIgPSBlbnRyYXIgc2VtIGNvbnZpdGUsIGtpdCAxODogd29ya2VyIC1BZ2VudGUgYWJyaXI7IGNvbnZpdGUgPSBpbmljaWFyLmNtZCkKIyAgIC1TaW11bGFyIC1Nb2RvIGNvbXBvbmVudGVzIFstUGFjb3RlIHN0cmVhbWxpbmV8ZmlkZWxpdHlmeF0gICBlc3RhZG8gZGFzIERMTHMgZG9zIGZhYnJpY2FudGVzIGUgbyBxdWUgYmFpeGFyaWEgKHNlbSByZWRlKQojICAgLVNpbXVsYXIgLU1vZG8gcHJlcGFyYXIgW29ww6fDtWVzXSAgIG8gcXVlICJQcmVwYXJhciBvIGpvZ28iIGZhcmlhIHBhcmEgbyBleGUgZGVzc2FzIG9ww6fDtWVzIChzZW0gcm9kYXIgbmFkYSkKIyAgIC1QcmVwYXJhciBbb3DDp8O1ZXNdIFstTGltaXRlV2FybSBOXSAgcHJlcGFyYSBubyBjb25zb2xlICh0cmFkdXogc2hhZGVyczsgYXF1ZWNlIHBpcGVsaW5lcyBzZSBob3V2ZXIgaGlzdMOzcmljbyk7IHPDsyBQQyBsb2NhbAojICAgLVNpbXVsYXIgLU1vZG8gYXR1YWxpemFyICAgbyBxdWUgYSB2ZXJpZmljYcOnw6NvIGRlIGF0dWFsaXphw6fDo28gZG8ga2l0IGZhcmlhIGFvIGFicmlyIChraXQgMjE6IHdvcmtlciAtQXR1YWxpemFyKQojICAgICAgICAgICAoLU1vZG8gYWp1ZGFyID0gIkVudHJhciBuYSBmaWxhIGRlIHRlc3RlcyIsIG8gbWVzbW8gZG8gaW5pY2lhci5jbWQgZG8ga2l0KQojICAgICAgICAgICAobyBxdWUgbsOjbyBmb3IgcGFzc2FkbyB2ZW0gZGFzIHByZWZlcsOqbmNpYXMgc2FsdmFzOyBzZW7Do28gZG8gcGFkcsOjbykKIyAgICAgICAgICAgLVBsYWNhRmluZ2lkYSAnPG5vbWU+JyAtSGFnc0ZpbmdpZG8gMHwxfDIgc2ltdWxhbSBvdXRyYSBwbGFjYSAoc8OzIGNvbSAtU2ltdWxhcikKcGFyYW0oCiAgICBbc3dpdGNoXSRTaW11bGFyLCBbc3dpdGNoXSRFeGVjdXRhciwgW3N3aXRjaF0kSW5qZXRhck1wLCBbc3RyaW5nXSRUb2tlbiA9ICcnLAogICAgW1ZhbGlkYXRlU2V0KCdqb2dhcicsJ2FqdWRhcicsJ211bHRpcGxheWVyJywnY29tcG9uZW50ZXMnLCdwcmVwYXJhcicsJ2F0dWFsaXphcicpXVtzdHJpbmddJE1vZG8sCiAgICBbc3dpdGNoXSRQcmVwYXJhciwgW2ludF0kTGltaXRlV2FybSA9IDAsCiAgICBbVmFsaWRhdGVTZXQoJ3N0cmVhbWxpbmUnLCdmaWRlbGl0eWZ4JyldW3N0cmluZ10kUGFjb3RlLAogICAgW1ZhbGlkYXRlU2V0KCdTJywnWCcpXVtzdHJpbmddJENvbnNvbGUsCiAgICBbVmFsaWRhdGVTZXQoJzAnLCcxJyldW3N0cmluZ10kUlQsCiAgICBbVmFsaWRhdGVTZXQoJ3Byb3ByaWEnLCdjaGVpYScsJ3F1YWxpdHknLCdiYWxhbmNlZCcsJ3BlcmZvcm1hbmNlJyldW3N0cmluZ10kVXBzY2FsaW5nLAogICAgW1ZhbGlkYXRlU2V0KCcwJywnMScpXVtzdHJpbmddJEZHLAogICAgW1ZhbGlkYXRlU2V0KCcwJywnMScpXVtzdHJpbmddJEZHRGVidWcsCiAgICBbVmFsaWRhdGVTZXQoJzAnLCcxJyldW3N0cmluZ10kU29tLAogICAgW1ZhbGlkYXRlU2V0KCdqb2dhdmVsJywnZGxzcycpXVtzdHJpbmddJEJ1aWxkLAogICAgW1ZhbGlkYXRlU2V0KCcwJywnMScpXVtzdHJpbmddJENoYW8sCiAgICBbVmFsaWRhdGVTZXQoJzAnLCcxJyldW3N0cmluZ10kTW5rLAogICAgW3N0cmluZ10kTm9tZSwKICAgIFtWYWxpZGF0ZVNldCgnZW50cmFyJywnc2FpcicsJ2NvbnRpbnVhcicsJ3BhcmFyLWFnb3JhJywncGFydGljaXBhcicsJ2NvbnZpdGUnKV1bc3RyaW5nXSRBanVkYSwKICAgIFtzdHJpbmddJEpvZ28sCiAgICBbc3RyaW5nXSRQbGFjYUZpbmdpZGEsIFtzdHJpbmddJEhhZ3NGaW5naWRvCikKCiRQYXN0YSA9IFNwbGl0LVBhdGggLVBhcmVudCAkTXlJbnZvY2F0aW9uLk15Q29tbWFuZC5QYXRoCiRQYWRyYW8gPSBbb3JkZXJlZF1AeyBNb2RvPSdqb2dhcic7IENvbnNvbGU9J1MnOyBSVD0nMCc7IFVwc2NhbGluZz0ncHJvcHJpYSc7IEZHPScwJzsgRkdEZWJ1Zz0nMSc7IFNvbT0nMSc7IEJ1aWxkPSdqb2dhdmVsJzsgQ2hhbz0nMCc7IE1uaz0nMCc7IE5vbWU9JycgfQokVXJsQ29tb1VzYXIgPSAnaHR0cHM6Ly9naXRodWIuY29tL0xlb25hcmRvUzExL1ZpdG9yaWEtQkJIJyAgICMgcmVwb3NpdMOzcmlvIHDDumJsaWNvIGRvIGtpdCAoQ09NTy1VU0FSLm1kKQokUmVnZXhOb21lID0gJ15bQS1aYS16MC05IF8tXXsxLDI0fSQnICAgIyBvIG1lc21vIHF1ZSBvIGtpdCBhY2VpdGEgKEluaXRpYWxpemUtTXVsdGlwbGF5ZXIpCgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gbGF5b3V0IChvIMOaTklDTyBsdWdhciBjb20gY2FtaW5ob3MpCmZ1bmN0aW9uIEdldC1MYXlvdXQgewogICAgJHdvcmtlciA9IEpvaW4tUGF0aCAkUGFzdGEgJ3dvcmtlci5wczEnOyAkY29tdW0gPSBKb2luLVBhdGggJFBhc3RhICdjb211bS5wczEnCiAgICBpZiAoKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJHdvcmtlcikgLWFuZCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkY29tdW0pKSB7CiAgICAgICAgIyBDb250cmF0byBkbyBraXQgMTcgKG5vdGEga2l0LWxheW91dC1wYXJhLWxhdW5jaGVyLm1kKTogbyBsYXVuY2hlciBzw7MgY2hhbWEgbyB3b3JrZXIucHMxOyBleGUsIHZhcmnDoXZlaXMgZQogICAgICAgICMgcGVyZmlsIHbDqm0gYXNzaW5hZG9zIGRvIHNlcnZpZG9yIGRvIGtpdC4gY29uZmlnLmpzb24gZGVzdGEgcGFzdGEgw6kgZG8ga2l0OiBhcyBwcmVmZXLDqm5jaWFzIHbDo28gZW0gbGF1bmNoZXIuanNvbi4KICAgICAgICAkTCA9IFtvcmRlcmVkXUB7IFRpcG8gPSAna2l0JzsgUmFpeiA9ICRQYXN0YTsgUHJlZnMgPSAoSm9pbi1QYXRoICRQYXN0YSAnbGF1bmNoZXIuanNvbicpCiAgICAgICAgICAgIFdvcmtlciA9ICR3b3JrZXI7IENtZEluaWNpYXIgPSAoSm9pbi1QYXRoICRQYXN0YSAnaW5pY2lhci5jbWQnKTsgVmVyc2FvID0gJyc7IFRlbUFnZW50ZSA9ICRmYWxzZTsgVGVtTm9tZU9ubGluZSA9ICRmYWxzZTsgVGVtQWJyaXIgPSAkZmFsc2U7IFRlbUNvbXBvbmVudGVzID0gJGZhbHNlOyBUZW1QcmVwYXJhciA9ICRmYWxzZTsgVGVtT3Bjb2VzID0gJGZhbHNlOyBUZW1BdHVhbGl6YXIgPSAkZmFsc2UgfQogICAgICAgIHRyeSB7ICRtID0gW3JlZ2V4XTo6TWF0Y2goW0lPLkZpbGVdOjpSZWFkQWxsVGV4dCgkY29tdW0pLCAnKD9tKV5cJHNjcmlwdDpLaXRWZXJzYW9ccyo9XHMqKFxkKyknKTsgaWYgKCRtLlN1Y2Nlc3MpIHsgJEwuVmVyc2FvID0gJG0uR3JvdXBzWzFdLlZhbHVlIH0gfSBjYXRjaCB7fQogICAgICAgIHRyeSB7ICR3ID0gW0lPLkZpbGVdOjpSZWFkQWxsVGV4dCgkd29ya2VyKTsgJEwuVGVtQWdlbnRlID0gJHcgLW1hdGNoICdcJEFnZW50ZVxiJzsgJEwuVGVtTm9tZU9ubGluZSA9ICR3IC1tYXRjaCAnXCROb21lT25saW5lXGInOyAkTC5UZW1BYnJpciA9ICR3IC1tYXRjaCAiJ2FicmlyJyI7ICRMLlRlbUNvbXBvbmVudGVzID0gJHcgLW1hdGNoICdcJENvbXBvbmVudGVzXGInOyAkTC5UZW1QcmVwYXJhciA9ICR3IC1tYXRjaCAnXCRQcmVwYXJhckpvZ29cYic7ICRMLlRlbU9wY29lcyA9ICR3IC1tYXRjaCAnXCRKb2dhck9wY29lc1xiJzsgJEwuVGVtQXR1YWxpemFyID0gJHcgLW1hdGNoICdcJEF0dWFsaXphclxiJyB9IGNhdGNoIHt9CiAgICAgICAgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF0kTAogICAgfQogICAgIyBQQyBkZSBxdWVtIG9yZ2FuaXphOiBvIGxheW91dCBpbnRlaXJvIHZlbSBkZSBsYXVuY2hlci5sb2NhbC5qc29uIChuw6NvIHB1YmxpY2FkbykuIENhbXBvczoKICAgICMgICBUZXN0YXIgRXhlSm9nYXZlbCBOb21lSm9nYXZlbCB8IEV4ZURsc3MgTm9tZURsc3MgRGxzc0ZzciAodmVyc8OjbyBjb20gRExTUyBGSVhBLCBzZW0gZXNjb2xoZXIgYSBtYWlzIG5vdmEpCiAgICAjICAgRXhlVW5pY28gTm9tZVVuaWNvIFVuaWNvRnNyIFVuaWNvVmFyc3t9IChzZSBFeGVVbmljbyB2aWVyIHByZWVuY2hpZG8sIGVsZSDDqSBvIMO6bmljbyBleGU6IGFzIG9ww6fDtWVzIHZpcmFtIHPDsyB2YXJpw6F2ZWlzOwogICAgIyAgIFVuaWNvVmFycyBzw6NvIGFzIFZJQ1RPUllfKiBxdWUgYSByZWNlaXRhIGRlbGUgc29tYSDDoCBkYSB6MzIg4oCUIHo0MDogR1BVX1JPX1NLSVA9MSwgUkVNQVBfU1lOQ19NUz04IOKAlCBlIG8gIkNow6NvIiBzb21lKQogICAgIyAgIE1ua0luaSBTdHJlYW1saW5lIEZpZGVsaXR5RlggQmFpeGFyU3RyZWFtbGluZSBCYWl4YXJGaWRlbGl0eUZYIENhY2hlRGlyIERhdGFEaXIgVHJpbmNvIE1wU2NyaXB0IE1wUHJlY2lzb1tdCiAgICAkYXJxID0gSm9pbi1QYXRoICRQYXN0YSAnbGF1bmNoZXIubG9jYWwuanNvbicKICAgIGlmICgtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRhcnEpKSB7IHJldHVybiBbcHNjdXN0b21vYmplY3RdQHsgVGlwbyA9ICduZW5odW0nOyBFcnJvID0gJycgfSB9CiAgICB0cnkgeyAkaiA9IEdldC1Db250ZW50IC1MaXRlcmFsUGF0aCAkYXJxIC1SYXcgLUVuY29kaW5nIFVURjggfCBDb252ZXJ0RnJvbS1Kc29uIC1FcnJvckFjdGlvbiBTdG9wIH0KICAgIGNhdGNoIHsgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF1AeyBUaXBvID0gJ25lbmh1bSc7IEVycm8gPSAibGF1bmNoZXIubG9jYWwuanNvbiBpbnbDoWxpZG86ICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIiB9IH0KICAgICRMID0gW29yZGVyZWRdQHsgVGlwbyA9ICdsb2NhbCc7IFByZWZzID0gKEpvaW4tUGF0aCAkUGFzdGEgJ2NvbmZpZy5qc29uJyk7IE1wTG9nID0gKEpvaW4tUGF0aCAkUGFzdGEgJ211bHRpcGxheWVyLmxvZycpIH0KICAgIGZvcmVhY2ggKCRrIGluICdUZXN0YXInLCAnR2FtZURpcicsICdFeGVKb2dhdmVsJywgJ05vbWVKb2dhdmVsJywgJ0V4ZURsc3MnLCAnTm9tZURsc3MnLCAnRXhlVW5pY28nLCAnTm9tZVVuaWNvJywgJ01ua0luaScsICdNbmtJbmlWZWljdWxvJywgJ01ua0luaUFudGlnbycsICdTdHJlYW1saW5lJywgJ0ZpZGVsaXR5RlgnLAogICAgICAgICAgICAgICAgICAgJ0JhaXhhclN0cmVhbWxpbmUnLCAnQmFpeGFyRmlkZWxpdHlGWCcsICdDYWNoZURpcicsICdEYXRhRGlyJywgJ1RyaW5jbycsICdNcFNjcmlwdCcpIHsgJExbJGtdID0gW3N0cmluZ10kai4kayB9CiAgICAkTC5Vbmljb1ZhcnMgPSBbb3JkZXJlZF1Ae307IGlmICgkai5Vbmljb1ZhcnMpIHsgZm9yZWFjaCAoJHByIGluICRqLlVuaWNvVmFycy5QU09iamVjdC5Qcm9wZXJ0aWVzKSB7IGlmICgkcHIuTmFtZSAtbGlrZSAnVklDVE9SWV8qJykgeyAkTC5Vbmljb1ZhcnNbJHByLk5hbWVdID0gW3N0cmluZ10kcHIuVmFsdWUgfSB9IH0KICAgICRMLkRsc3NGc3IgPSBbYm9vbF0kai5EbHNzRnNyOyAkTC5Vbmljb0ZzciA9IFtib29sXSRqLlVuaWNvRnNyOyAkTC5NcFByZWNpc28gPSBAKCRqLk1wUHJlY2lzbyB8IFdoZXJlLU9iamVjdCB7ICRfIH0gfCBGb3JFYWNoLU9iamVjdCB7IFtzdHJpbmddJF8gfSkKICAgIGlmICgtbm90ICRMLk5vbWVKb2dhdmVsKSB7ICRMLk5vbWVKb2dhdmVsID0gJ2pvZ8OhdmVsJyB9OyBpZiAoLW5vdCAkTC5Ob21lVW5pY28pIHsgJEwuTm9tZVVuaWNvID0gJ8O6bmljYScgfQogICAgJGZhbHRhID0gQCgnVGVzdGFyJywgJ0V4ZUpvZ2F2ZWwnLCAnQ2FjaGVEaXInLCAnRGF0YURpcicsICdUcmluY28nLCAnU3RyZWFtbGluZScsICdGaWRlbGl0eUZYJyB8IFdoZXJlLU9iamVjdCB7IC1ub3QgJExbJF9dIH0pCiAgICBpZiAoJGZhbHRhKSB7IHJldHVybiBbcHNjdXN0b21vYmplY3RdQHsgVGlwbyA9ICduZW5odW0nOyBFcnJvID0gImxhdW5jaGVyLmxvY2FsLmpzb24gc2VtOiAkKCRmYWx0YSAtam9pbiAnLCAnKSIgfSB9CiAgICAkTC5SYWl6ID0gU3BsaXQtUGF0aCAkTC5UZXN0YXIgLVBhcmVudAogICAgW3BzY3VzdG9tb2JqZWN0XSRMCn0KJEwgPSBHZXQtTGF5b3V0CiRNYXJjYSA9ICd1c3VhcmlvIGpvZ2FuZG8gKGxhdW5jaGVyKScKaWYgKCRMLlRpcG8gLWVxICduZW5odW0nKSB7CiAgICAkY29tb1VzYXIgPSBKb2luLVBhdGggJFBhc3RhICdDT01PLVVTQVIubWQnCiAgICAkbXNnID0gIkFicmEgbyBsYXVuY2hlciBkZSBkZW50cm8gZGEgcGFzdGEgZG8ga2l0IGRlIHRlc3RlczogZMOqIGRvaXMgY2xpcXVlcyBlbSAnbGF1bmNoZXIuY21kJyBsw6EuYHJgbmByYG5Db21vIHVzYXI6ICQoaWYgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJGNvbW9Vc2FyKSB7J0NPTU8tVVNBUi5tZCwgbmVzdGEgcGFzdGEsIG91ICd9KSRVcmxDb21vVXNhciIKICAgIGlmICgkTC5FcnJvKSB7ICRtc2cgPSAiJCgkTC5FcnJvKWByYG5gcmBuJG1zZyIgfQogICAgaWYgKCRTaW11bGFyKSB7ICdMYXlvdXQ6ICAgbmVuaHVtJzsgJG1zZzsgcmV0dXJuIH0KICAgIGlmICgkRXhlY3V0YXIgLW9yICRJbmpldGFyTXApIHsgcmV0dXJuIH0KICAgIEFkZC1UeXBlIC1Bc3NlbWJseU5hbWUgU3lzdGVtLldpbmRvd3MuRm9ybXMKICAgIGlmIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRjb21vVXNhcikgewogICAgICAgIGlmIChbU3lzdGVtLldpbmRvd3MuRm9ybXMuTWVzc2FnZUJveF06OlNob3coIiRtc2dgcmBuYHJgbkFicmlyIG8gQ09NTy1VU0FSIGFnb3JhPyIsICdHVEEgVkkg4oCUIHZpY3RvcnknLCAnWWVzTm8nLCAnSW5mb3JtYXRpb24nKSAtZXEgJ1llcycpIHsgU3RhcnQtUHJvY2VzcyAkY29tb1VzYXIgfQogICAgfSBlbHNlIHsgW3ZvaWRdW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCRtc2csICdHVEEgVkkg4oCUIHZpY3RvcnknLCAnT0snLCAnSW5mb3JtYXRpb24nKSB9CiAgICByZXR1cm4KfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IGRldGVjw6fDo28gKHBsYWNhLCBidWlsZHMsIG11bHRpcGxheWVyLCBhanVkYSkKZnVuY3Rpb24gR2V0LUJ1aWxkRGxzcyB7CiAgICAjIFZlcnPDo28gY29tIERMU1MgRklYQSBubyBsYXVuY2hlci5sb2NhbC5qc29uIChob2plIGEgZDQsIGEgdGVzdGFkYSBubyBvbGhvKTsgbnVuY2EgImEgbWFpcyBub3ZhIi4gQ29tIGV4ZSDDum5pY28sIG7Do28gaMOhIHRyb2NhLgogICAgaWYgKCRMLlRpcG8gLW5lICdsb2NhbCcgLW9yICRMLkV4ZVVuaWNvIC1vciAtbm90ICRMLkV4ZURsc3MgLW9yIC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJEwuRXhlRGxzcykpIHsgcmV0dXJuICRudWxsIH0KICAgIFtwc2N1c3RvbW9iamVjdF1AeyBOb21lID0gJChpZiAoJEwuTm9tZURsc3MpIHsgJEwuTm9tZURsc3MgfSBlbHNlIHsgJ2NvbSBETFNTJyB9KTsgRXhlID0gJEwuRXhlRGxzczsgRnNyID0gJEwuRGxzc0ZzciB9Cn0KIyBPIGV4ZSBxdWUgdmFpIHJvZGFyIHRlbSBhIGdlcmHDp8OjbyBkZSBxdWFkcm9zIEZTUiAzIGRhIEFNRD8KZnVuY3Rpb24gVGVzdC1FeGVGc3IgeyBpZiAoJEwuRXhlVW5pY28pIHsgJEwuVW5pY29Gc3IgfSBlbHNlIHsgW2Jvb2xdKCRzY3JpcHQ6RGxzcyAtYW5kICRzY3JpcHQ6RGxzcy5Gc3IpIH0gfQojIEFycXVpdm8gZGUgdGVjbGFzIHBhcmEgdW0gZXhlLiBEZXNkZSBhIHRyb2NhIGRhIHNlc3PDo28gZG8gTW5LICgyOC8xMSAxNzozMCkgbyBNbmtJbmkgKGJpbmRpbmdzLmluaSkgdGVtIG8gY29udGXDumRvIG5vdm8KIyAobW9kbyB2ZcOtY3VsbyBlIG1lbnUpOiB2YWxlIHBhcmEgb3MgZXhlcyBjb20gbyBtYXJjYWRvciAiVmVoaWNsZVRvZ2dsZSIgKHo0MissIGsyL2szKS4gRXhlcyBzZW0gZWxlIHJlY3VzYXJpYW0gYXMgbGluaGFzCiMgbm92YXM6IHVzYW0gbyBNbmtJbmlBbnRpZ28gKGJpbmRpbmdzLWFudGlnby5pbmkpLCBjb21vIG9zIGpvZ2FyLXo0MC96NDEvbW5rLiBNbmtJbmlWZWljdWxvIChhbnRlcyBkYSB0cm9jYSkgYWluZGEgw6kgYWNlaXRvLgpmdW5jdGlvbiBHZXQtTW5rSW5pUGFyYShbc3RyaW5nXSRleGUpIHsKICAgICR2ZWljID0gJGV4ZSAtYW5kIChUZXN0LUV4ZVRleHRvICRleGUgJ1ZlaGljbGVUb2dnbGUnKQogICAgaWYgKCR2ZWljIC1hbmQgJEwuTW5rSW5pVmVpY3VsbyAtYW5kIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLk1ua0luaVZlaWN1bG8pKSB7IHJldHVybiAkTC5NbmtJbmlWZWljdWxvIH0KICAgIGlmICgtbm90ICR2ZWljIC1hbmQgJEwuTW5rSW5pQW50aWdvIC1hbmQgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJEwuTW5rSW5pQW50aWdvKSkgeyByZXR1cm4gJEwuTW5rSW5pQW50aWdvIH0KICAgICRMLk1ua0luaQp9CiMgTW91c2UgZSB0ZWNsYWRvOiAnJyBzZSBkw6EgcGFyYSBsaWdhciwgc2Vuw6NvIG8gbW90aXZvLiBTw7Mgbm8gZXhlIMO6bmljbyAoYXMgYnVpbGRzIHozMi9kNCBuw6NvIHTDqm0pLgpmdW5jdGlvbiBHZXQtTW5rRmFsdGEgewogICAgaWYgKFRlc3QtS2l0T3Bjb2VzKSB7ICRrID0gR2V0LU9wY29lc0tpdDsgaWYgKCRrLmFjZWl0YS5tbmspIHsgcmV0dXJuICcnIH07IHJldHVybiAkKGlmICgkay5wb3JxdWUubW5rKSB7IFtzdHJpbmddJGsucG9ycXVlLm1uayB9IGVsc2UgeyAnZXN0YSB2ZXJzw6NvIGRvIGpvZ28gbsOjbyB0ZW0nIH0pIH0KICAgIGlmICgkTC5UaXBvIC1uZSAnbG9jYWwnKSB7IHJldHVybiAnbm8ga2l0LCBxdWVtIGVzY29saGUgw6kgcXVlbSBvcmdhbml6YSBvcyB0ZXN0ZXMnIH0KICAgIGlmICgtbm90ICRMLkV4ZVVuaWNvKSB7IHJldHVybiAnc8OzIG5hIHZlcnPDo28gw7puaWNhIGRvIGpvZ28gKGFpbmRhIG7Do28gaMOhIHVtYSknIH0KICAgICRpbmkgPSBHZXQtTW5rSW5pUGFyYSAkTC5FeGVVbmljbzsgaWYgKC1ub3QgJGluaSAtb3IgLW5vdCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkaW5pKSkgeyByZXR1cm4gJ2ZhbHRhIG8gYXJxdWl2byBkZSB0ZWNsYXMgKE1ua0luaSknIH0KICAgICcnCn0KCmZ1bmN0aW9uIEdldC1QbGFjYSB7CiAgICBpZiAoJFBsYWNhRmluZ2lkYSkgeyAkbm9tZXMgPSBAKCRQbGFjYUZpbmdpZGEpIH0KICAgIGVsc2UgeyAkbm9tZXMgPSBAKEdldC1DaW1JbnN0YW5jZSBXaW4zMl9WaWRlb0NvbnRyb2xsZXIgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfCBGb3JFYWNoLU9iamVjdCB7ICRfLk5hbWUgfSkgfQogICAgJG52ID0gJG5vbWVzIHwgV2hlcmUtT2JqZWN0IHsgJF8gLW1hdGNoICdOVklESUEnIH0gfCBTZWxlY3QtT2JqZWN0IC1GaXJzdCAxCiAgICBpZiAoJEhhZ3NGaW5naWRvIC1uZSAnJykgeyAkaGFncyA9ICRIYWdzRmluZ2lkbyB9CiAgICBlbHNlIHsgJGhhZ3MgPSBbc3RyaW5nXShHZXQtSXRlbVByb3BlcnR5ICdIS0xNOlxTWVNURU1cQ3VycmVudENvbnRyb2xTZXRcQ29udHJvbFxHcmFwaGljc0RyaXZlcnMnIC1OYW1lIEh3U2NoTW9kZSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSkuSHdTY2hNb2RlIH0KICAgIFtwc2N1c3RvbW9iamVjdF1AewogICAgICAgIE5vbWUgICAgPSAkKGlmICgkbnYpIHsgJG52IH0gZWxzZWlmICgkbm9tZXMpIHsgJG5vbWVzWzBdIH0gZWxzZSB7ICcobsOjbyBlbmNvbnRyYWRhKScgfSkKICAgICAgICBSdHggICAgID0gW2Jvb2xdKCRudiAtYW5kICRudiAtbWF0Y2ggJ1JUWCcpCiAgICAgICAgUnR4NDA1MCA9IFtib29sXSgkbnYgLWFuZCAkbnYgLW1hdGNoICdSVFhccytbNDVdMFs1LTldMCcpCiAgICAgICAgSGFncyAgICA9ICRoYWdzICAgIyAnMicgbGlnYWRvLCAnMScgZGVzbGlnYWRvLCAnJyBuw6NvIGluZm9ybWFkbwogICAgfQp9CiRzY3JpcHQ6UGxhY2EgPSBHZXQtUGxhY2EKJHNjcmlwdDpEbHNzICA9IEdldC1CdWlsZERsc3MKCiMgS2l0IDIwOiAid29ya2VyLnBzMSAtSm9nYXJPcGNvZXMiIChjb250cmF0byBkYSBzZXNzw6NvIGRvIGtpdCkgZGl6IG8gcXVlIEVTVEUgUEMgKyBvIGV4ZSBkbyBzZXJ2aWRvciBhY2VpdGFtOgojICAge2NvbmZpZ3VyYWRvLCBleGV7bm9tZSxzaGEsb3JpZ2VtLHBlcmZpbH0sIG9wY29lc3twZXJmaWx7dmFsb3Jlcyxva30sIHJ0e29rfSwgdXBzY2FsaW5ne3ZhbG9yZXMsZGxzc19vayxwb3JxdWV9LAojICAgIGZne3ZhbG9yZXMsbnZpZGlhX29rLGZzcl9vayxwb3JxdWV9LCBmZ2RlYnVne29rfSwgc29te29rfSwgbW5re29rLHBvcnF1ZX19LCBkaXNjb3t0aXBvLGhkZCxhdmlzb319CiMgQXF1aSB2aXJhIG8gZm9ybWF0byBpbnRlcm5vIChhY2VpdGEvcG9ycXVlL2ZnbW9kby9kaXNjbykuICRlbnY6TEFVTkNIRVJfT1BDT0VTX0ZJTkdJRE8gKEpTT04gZG8ga2l0KSBzw7MgcGFyYSB0ZXN0ZXMuCmZ1bmN0aW9uIENvbnZlcnRGcm9tLUpvZ2FyT3Bjb2VzKCRqKSB7CiAgICBpZiAoLW5vdCAkaiAtb3IgLW5vdCAkai5jb25maWd1cmFkbykgeyByZXR1cm4gJG51bGwgfQogICAgJG9wID0gJGoub3Bjb2VzCiAgICAkdXAgPSBAKCRvcC51cHNjYWxpbmcudmFsb3JlcyB8IFdoZXJlLU9iamVjdCB7ICRfIC1ub3RpbiAncXVhbGl0eScsICdiYWxhbmNlZCcsICdwZXJmb3JtYW5jZScgLW9yICRvcC51cHNjYWxpbmcuZGxzc19vayB9KQogICAgJGZnTW9kbyA9IGlmICgkb3AuZmcubnZpZGlhX29rKSB7ICdudmlkaWEnIH0gZWxzZWlmICgkb3AuZmcuZnNyX29rKSB7ICdmc3InIH0gZWxzZSB7ICdvZmYnIH0KICAgIFtwc2N1c3RvbW9iamVjdF1AewogICAgICAgIGV4ZSA9IFtzdHJpbmddJGouZXhlLm5vbWU7IHRyYWJhbGhvID0gJycKICAgICAgICBhY2VpdGEgPSBbcHNjdXN0b21vYmplY3RdQHsgY29uc29sZSA9IEAoJChpZiAoJG9wLnBlcmZpbC5vaykgeyBAKCRvcC5wZXJmaWwudmFsb3JlcykgfSBlbHNlIHsgQCgnUycpIH0pIHwgRm9yRWFjaC1PYmplY3QgeyAoW3N0cmluZ10kXykuVG9VcHBlcigpIH0pCiAgICAgICAgICAgIHJ0ID0gW2Jvb2xdJG9wLnJ0Lm9rOyB1cHNjYWxpbmcgPSAkdXA7IGZnID0gJGZnTW9kbyAtbmUgJ29mZic7IGZnZGVidWcgPSBbYm9vbF0kb3AuZmdkZWJ1Zy5vazsgc29tID0gW2Jvb2xdJG9wLnNvbS5vazsgbW5rID0gW2Jvb2xdJG9wLm1uay5vayB9CiAgICAgICAgcG9ycXVlID0gW3BzY3VzdG9tb2JqZWN0XUB7IGRsc3MgPSBbc3RyaW5nXSRvcC51cHNjYWxpbmcucG9ycXVlOyBmZyA9IFtzdHJpbmddJG9wLmZnLnBvcnF1ZTsgbW5rID0gW3N0cmluZ10kb3AubW5rLnBvcnF1ZSB9CiAgICAgICAgZmdtb2RvID0gJGZnTW9kbzsgZmd0aXBvID0gJChzd2l0Y2ggKCRmZ01vZG8pIHsgJ252aWRpYScgeyAnRExTUyBGcmFtZSBHZW5lcmF0aW9uIChOVklESUEpJyB9ICdmc3InIHsgJ0ZTUiAzIGRhIEFNRCcgfSBkZWZhdWx0IHsgJycgfSB9KQogICAgICAgIGRpc2NvID0gJGouZGlzY28KICAgICAgICAjIHBhZHJhbyBkbyBraXQgKG5vbWVzIGRvIC1Kb2dhcikgbm8gZm9ybWF0byBkYXMgb3DDp8O1ZXMgZG8gbGF1bmNoZXI7ICRudWxsIHNlIG8ga2l0IG7Do28gbWFuZG91CiAgICAgICAgcGFkcmFvID0gJChpZiAoJGoucGFkcmFvKSB7ICRwID0gJGoucGFkcmFvOyBbb3JkZXJlZF1AeyBDb25zb2xlID0gKFtzdHJpbmddJHAuUGVyZmlsKS5Ub1VwcGVyKCk7IFJUID0gW3N0cmluZ10kcC5SVDsgVXBzY2FsaW5nID0gW3N0cmluZ10kcC5VcHNjYWxpbmcKICAgICAgICAgICAgICAgICAgICBGRyA9ICQoaWYgKCRwLkZHIC1hbmQgJHAuRkcgLW5lICdvZmYnKSB7ICcxJyB9IGVsc2UgeyAnMCcgfSk7IEZHRGVidWcgPSBbc3RyaW5nXSRwLkZHRGVidWc7IFNvbSA9IFtzdHJpbmddJHAuU29tOyBNbmsgPSBbc3RyaW5nXSRwLk1uayB9IH0gZWxzZSB7ICRudWxsIH0pCiAgICB9Cn0KIyBPIC1Kb2dhck9wY29lcyB1c2EgcmVkZSAobMOqIGEgam9nw6F2ZWwgZSBhIGJhaXhhIHNlIGZhbHRhcik6IG51bmNhIGVtIGxvb3AuIE5hIGphbmVsYSByb2RhIGVtIHNlZ3VuZG8gcGxhbm8g4oCUIHVtYSB2ZXogYW8KIyBhYnJpciwgZGUgbm92byBhbyB2b2x0YXIgcGFyYSBhIGFiYSBKb2dhciBlIGRlcG9pcyBkZSBiYWl4YXIgdW0gY29tcG9uZW50ZSAoUmVxdWVzdC1PcGNvZXNLaXQpOyBmb3JhIGRhIGphbmVsYSwgZGlyZXRvLgpmdW5jdGlvbiBSZWFkLUpvZ2FyT3Bjb2VzKFtzdHJpbmdbXV0kbGluaGFzKSB7CiAgICAkaiA9IEAoJGxpbmhhcykgfCBXaGVyZS1PYmplY3QgeyAiJF8iLlRyaW1TdGFydCgpLlN0YXJ0c1dpdGgoJ3snKSB9IHwgU2VsZWN0LU9iamVjdCAtTGFzdCAxCiAgICBpZiAoLW5vdCAkaikgeyAkc2NyaXB0Ok9wY0Vycm8gPSAnbyBraXQgbsOjbyByZXNwb25kZXUgc29icmUgYXMgb3DDp8O1ZXMnOyByZXR1cm4gJG51bGwgfQogICAgdHJ5IHsgJG8gPSAkaiB8IENvbnZlcnRGcm9tLUpzb24gfSBjYXRjaCB7ICRzY3JpcHQ6T3BjRXJybyA9ICdyZXNwb3N0YSBkbyBraXQgaWxlZ8OtdmVsJzsgcmV0dXJuICRudWxsIH0KICAgICRzY3JpcHQ6T3BjRXJybyA9IFtzdHJpbmddJG8uZXJybwogICAgQ29udmVydEZyb20tSm9nYXJPcGNvZXMgJG8KfQpmdW5jdGlvbiBSZXF1ZXN0LU9wY29lc0tpdCB7CiAgICBpZiAoJEwuVGlwbyAtbmUgJ2tpdCcgLW9yIC1ub3QgJEwuVGVtT3Bjb2VzIC1vciAkZW52OkxBVU5DSEVSX09QQ09FU19GSU5HSURPKSB7IHJldHVybiB9CiAgICBpZiAoJHNjcmlwdDpPcGNKb2IgLWFuZCAtbm90ICRzY3JpcHQ6T3BjSm9iLlByb2MuSGFzRXhpdGVkKSB7IHJldHVybiB9CiAgICAkZiA9IEpvaW4tUGF0aCAkZW52OlRFTVAgImxhdW5jaGVyLWpvZ2Fyb3Bjb2VzLSRQSUQudHh0IjsgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICRmIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICB0cnkgeyAkcCA9IFN0YXJ0LVByb2Nlc3MgcG93ZXJzaGVsbC5leGUgLVdpbmRvd1N0eWxlIEhpZGRlbiAtV29ya2luZ0RpcmVjdG9yeSAkTC5SYWl6IC1SZWRpcmVjdFN0YW5kYXJkT3V0cHV0ICRmIC1QYXNzVGhydSAtRXJyb3JBY3Rpb24gU3RvcCAtQXJndW1lbnRMaXN0IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkKCRMLldvcmtlcilgIiIsICctSm9nYXJPcGNvZXMnKQogICAgICAgICAgdHJ5IHsgW3ZvaWRdJHAuSGFuZGxlIH0gY2F0Y2gge307ICRzY3JpcHQ6T3BjSm9iID0gW3BzY3VzdG9tb2JqZWN0XUB7IFByb2MgPSAkcDsgQXJxID0gJGYgfSB9IGNhdGNoIHsgJHNjcmlwdDpPcGNFcnJvID0gIm7Do28gY29uc2VndWkgcGVyZ3VudGFyIGFvIGtpdDogJCgkXy5FeGNlcHRpb24uTWVzc2FnZSkiIH0KfQojIERldm9sdmUgJHRydWUgcXVhbmRvIHVtYSBjb25zdWx0YSBlbSBzZWd1bmRvIHBsYW5vIGFjYWJvdSBkZSBjaGVnYXIgKGEgamFuZWxhIGVudMOjbyBzZSByZWRlc2VuaGEpLgpmdW5jdGlvbiBSZWNlaXZlLU9wY29lc0tpdCB7CiAgICAkamIgPSAkc2NyaXB0Ok9wY0pvYjsgaWYgKC1ub3QgJGpiIC1vciAtbm90ICRqYi5Qcm9jLkhhc0V4aXRlZCkgeyByZXR1cm4gJGZhbHNlIH0KICAgICRzY3JpcHQ6T3BjSm9iID0gJG51bGwKICAgICMgYSBzYcOtZGEgcmVkaXJlY2lvbmFkYSBkZSB1bSBwb3dlcnNoZWxsIGZpbGhvIHZlbSBuYSBww6FnaW5hIGRlIGPDs2RpZ28gZG8gY29uc29sZSAoT0VNKSwgc2Fsdm8gc2UgbyB3b3JrZXIgdXNhciBVVEYtOAogICAgJHR4dCA9IEAoKQogICAgdHJ5IHsgJGIgPSBbSU8uRmlsZV06OlJlYWRBbGxCeXRlcygkamIuQXJxKQogICAgICAgICAgJHMgPSB0cnkgeyAoTmV3LU9iamVjdCBUZXh0LlVURjhFbmNvZGluZygkZmFsc2UsICR0cnVlKSkuR2V0U3RyaW5nKCRiKSB9IGNhdGNoIHsgW1RleHQuRW5jb2RpbmddOjpHZXRFbmNvZGluZyhbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkN1cnJlbnRDdWx0dXJlLlRleHRJbmZvLk9FTUNvZGVQYWdlKS5HZXRTdHJpbmcoJGIpIH0KICAgICAgICAgICR0eHQgPSAkcyAtc3BsaXQgImByP2BuIiB9IGNhdGNoIHt9CiAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJGpiLkFycSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgJHNjcmlwdDpPcGNDYWNoZSA9IFJlYWQtSm9nYXJPcGNvZXMgJHR4dDsgJHNjcmlwdDpPcGNQcm9udG8gPSAkdHJ1ZTsgJHRydWUKfQpmdW5jdGlvbiBHZXQtT3Bjb2VzS2l0IHsKICAgIGlmICgkTC5UaXBvIC1uZSAna2l0JyAtb3IgLW5vdCAkTC5UZW1PcGNvZXMpIHsgcmV0dXJuICRudWxsIH0KICAgIGlmICgkZW52OkxBVU5DSEVSX09QQ09FU19GSU5HSURPKSB7IHJldHVybiAoQ29udmVydEZyb20tSm9nYXJPcGNvZXMgKCRlbnY6TEFVTkNIRVJfT1BDT0VTX0ZJTkdJRE8gfCBDb252ZXJ0RnJvbS1Kc29uKSkgfQogICAgaWYgKCRzY3JpcHQ6T3BjUHJvbnRvKSB7IHJldHVybiAkc2NyaXB0Ok9wY0NhY2hlIH0KICAgIGlmICgkc2NyaXB0Ok5hSmFuZWxhKSB7IFt2b2lkXShSZWNlaXZlLU9wY29lc0tpdCk7IGlmICgkc2NyaXB0Ok9wY1Byb250bykgeyByZXR1cm4gJHNjcmlwdDpPcGNDYWNoZSB9OyBSZXF1ZXN0LU9wY29lc0tpdDsgcmV0dXJuICRudWxsIH0KICAgICMgZm9yYSBkYSBqYW5lbGEgKC1TaW11bGFyKTogcGVyZ3VudGEgZGlyZXRvLCB1bWEgdmV6CiAgICAkcyA9IEAoKTsgdHJ5IHsgJHMgPSAmIHBvd2Vyc2hlbGwuZXhlIC1Ob1Byb2ZpbGUgLUV4ZWN1dGlvblBvbGljeSBCeXBhc3MgLUZpbGUgJEwuV29ya2VyIC1Kb2dhck9wY29lcyAyPiRudWxsIH0gY2F0Y2gge30KICAgICRzY3JpcHQ6T3BjQ2FjaGUgPSBSZWFkLUpvZ2FyT3Bjb2VzICRzOyAkc2NyaXB0Ok9wY1Byb250byA9ICR0cnVlOyAkc2NyaXB0Ok9wY0NhY2hlCn0KIyAtLS0tIGF0dWFsaXphw6fDo28gZG8ga2l0IGFvIGFicmlyIChraXQgMjE7IGNvbnRyYXRvIGRhIHNlc3PDo28gZG8ga2l0KTogIndvcmtlci5wczEgLUF0dWFsaXphciB2ZXJpZmljYXJ8YXBsaWNhciIuCiMgQXMgZHVhcyBpbXByaW1lbSAxIGxpbmhhIEpTT04ge2luc3RhbGFkYSwgZGlzcG9uaXZlbCwgaGFfbm92YSwgbWVkaW5kbywgYWdlbnRlLCByZXN1bHRhZG8sIGVycm99LgojICAgdmVyaWZpY2FyLnJlc3VsdGFkbzogYXR1YWxpemFkbyB8IGhhX25vdmEgfCBuYW9fdmVyaWZpY2FkbyAoc2VtIHJlZGUvc2Vydmlkb3I7IH41IHMgZGUgcmVkZSwgfjcgcyBjb20gbyBQb3dlclNoZWxsKS4KIyAgIGFwbGljYXIucmVzdWx0YWRvOiAgIGFwbGljYWRhIChzY3JpcHRzIG5vdm9zIGUgbGF1bmNoZXIucHMxLy5jbWQgcmVncmF2YWRvczogcmVhYnJpcikgfCBhZGlhZGEgKG1lZGnDp8OjbyBlbSBjdXJzbykgfAojICAgICAgICAgICAgICAgICAgICAgICAgcGVsb19hZ2VudGUgKGEgZmlsYSBlc3TDoSBsaWdhZGEgZSBvIGFnZW50ZSBhcGxpY2EgZW50cmUgdGFyZWZhcykgfCByZWN1c2FkYSAoYXNzaW5hdHVyYS9oYXNoKSB8CiMgICAgICAgICAgICAgICAgICAgICAgICBhdHVhbGl6YWRvIHwgbmFvX3ZlcmlmaWNhZG8uCiMgQXF1aSB0dWRvIGVtIHNlZ3VuZG8gcGxhbm8sIGNvbSB0ZXRvIGRlICRUZXRvVmVyaWZpY2FyIHMuIFRyb2NhciBvIGxhdW5jaGVyLnBzMSBjb20gZWxlIGFiZXJ0byBuw6NvIGVzdHJhZ2EgZXN0YSBqYW5lbGEKIyAobyBQb3dlclNoZWxsIGrDoSBsZXUgbyBzY3JpcHQpOyBkZXBvaXMgcmVhYnJlIHBlbG8gbGF1bmNoZXIuY21kLiAkZW52OkxBVU5DSEVSX0FUVUFMSVpBUl9GSU5HSURPIChKU09OKSBzw7MgcGFyYSB0ZXN0ZXMuCiRUZXRvVmVyaWZpY2FyID0gMTIKJEFycUF0dWFsaXphZG8gPSBKb2luLVBhdGggJGVudjpURU1QICdsYXVuY2hlci1raXQtYXR1YWxpemFkby5qc29uJyAgICMgYSBqYW5lbGEgcmVhYmVydGEgbW9zdHJhICJhdHVhbGl6YWRvIGFnb3JhIGRlIE4gcGFyYSBNIgpmdW5jdGlvbiBSZWFkLUxpbmhhSnNvbihbc3RyaW5nW11dJGxpbmhhcykgewogICAgJGogPSBAKCRsaW5oYXMpIHwgV2hlcmUtT2JqZWN0IHsgIiRfIi5UcmltU3RhcnQoKS5TdGFydHNXaXRoKCd7JykgfSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMQogICAgaWYgKCRqKSB7IHRyeSB7IHJldHVybiAoJGogfCBDb252ZXJ0RnJvbS1Kc29uKSB9IGNhdGNoIHt9IH0KICAgICRudWxsCn0KZnVuY3Rpb24gUmVhZC1TYWlkYVByb2Nlc3NvKFtzdHJpbmddJGFycSkgeyAgICMgc3Rkb3V0IHJlZGlyZWNpb25hZG8gZGUgdW0gcG93ZXJzaGVsbCBmaWxobzogVVRGLTgsIHNlbsOjbyBPRU0KICAgIHRyeSB7ICRiID0gW0lPLkZpbGVdOjpSZWFkQWxsQnl0ZXMoJGFycSkKICAgICAgICAgICRzID0gdHJ5IHsgKE5ldy1PYmplY3QgVGV4dC5VVEY4RW5jb2RpbmcoJGZhbHNlLCAkdHJ1ZSkpLkdldFN0cmluZygkYikgfSBjYXRjaCB7IFtUZXh0LkVuY29kaW5nXTo6R2V0RW5jb2RpbmcoW0dsb2JhbGl6YXRpb24uQ3VsdHVyZUluZm9dOjpDdXJyZW50Q3VsdHVyZS5UZXh0SW5mby5PRU1Db2RlUGFnZSkuR2V0U3RyaW5nKCRiKSB9CiAgICAgICAgICByZXR1cm4gQCgkcyAtc3BsaXQgImByP2BuIikgfSBjYXRjaCB7IHJldHVybiBAKCkgfQp9CmZ1bmN0aW9uIFN0YXJ0LVByb2NXb3JrZXIoW3N0cmluZ1tdXSRhcmdzVywgW3N0cmluZ10kbm9tZSkgewogICAgJGYgPSBKb2luLVBhdGggJGVudjpURU1QICJsYXVuY2hlci0kbm9tZS0kUElELnR4dCI7IFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZiAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgJHAgPSBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1XaW5kb3dTdHlsZSBIaWRkZW4gLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiAtUmVkaXJlY3RTdGFuZGFyZE91dHB1dCAkZiAtUGFzc1RocnUgLUVycm9yQWN0aW9uIFN0b3AgLUFyZ3VtZW50TGlzdCAoQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiQoJEwuV29ya2VyKWAiIikgKyAkYXJnc1cpCiAgICB0cnkgeyBbdm9pZF0kcC5IYW5kbGUgfSBjYXRjaCB7fQogICAgW3BzY3VzdG9tb2JqZWN0XUB7IFByb2MgPSAkcDsgQXJxID0gJGY7IEluaWNpbyA9IEdldC1EYXRlIH0KfQojIEVzdGFkbzogJycgKHNlbSByZWN1cnNvKSB8IHZlcmlmaWNhbmRvIHwgYXR1YWxpemFkbyB8IGRpc3Bvbml2ZWwtb2N1cGFkbyB8IGF0dWFsaXphbmRvIHwgcmVhYnJpbmRvIHwgZmFsaG91CmZ1bmN0aW9uIFJlcXVlc3QtQXR1YWxpemFjYW8gewogICAgaWYgKCRMLlRpcG8gLW5lICdraXQnIC1vciAtbm90ICRMLlRlbUF0dWFsaXphcikgeyByZXR1cm4gfQogICAgaWYgKCRlbnY6TEFVTkNIRVJfQVRVQUxJWkFSX0ZJTkdJRE8pIHsgJHNjcmlwdDpBdHVJbmZvID0gJGVudjpMQVVOQ0hFUl9BVFVBTElaQVJfRklOR0lETyB8IENvbnZlcnRGcm9tLUpzb247IFNldC1EZWNpc2FvQXR1YWxpemFjYW87IHJldHVybiB9CiAgICB0cnkgeyAkc2NyaXB0OkF0dUpvYiA9IFN0YXJ0LVByb2NXb3JrZXIgQCgnLUF0dWFsaXphcicsICd2ZXJpZmljYXInKSAnYXR1YWxpemFyJzsgJHNjcmlwdDpBdHVFc3RhZG8gPSAndmVyaWZpY2FuZG8nIH0KICAgIGNhdGNoIHsgJHNjcmlwdDpBdHVFc3RhZG8gPSAnZmFsaG91JzsgJHNjcmlwdDpBdHVFcnJvID0gIm7Do28gY29uc2VndWkgcGVyZ3VudGFyIGFvIGtpdDogJCgkXy5FeGNlcHRpb24uTWVzc2FnZSkiIH0KfQpmdW5jdGlvbiBTZXQtRGVjaXNhb0F0dWFsaXphY2FvIHsKICAgICRpID0gJHNjcmlwdDpBdHVJbmZvCiAgICBpZiAoLW5vdCAkaSkgeyAkc2NyaXB0OkF0dUVzdGFkbyA9ICdmYWxob3UnOyBpZiAoLW5vdCAkc2NyaXB0OkF0dUVycm8pIHsgJHNjcmlwdDpBdHVFcnJvID0gJ28ga2l0IG7Do28gcmVzcG9uZGV1JyB9OyByZXR1cm4gfQogICAgc3dpdGNoIChbc3RyaW5nXSRpLnJlc3VsdGFkbykgewogICAgICAgICdhdHVhbGl6YWRvJyB7ICRzY3JpcHQ6QXR1RXN0YWRvID0gJ2F0dWFsaXphZG8nIH0KICAgICAgICAnaGFfbm92YScgICAgeyBpZiAoJGkubWVkaW5kbykgeyAkc2NyaXB0OkF0dUVzdGFkbyA9ICdhdmlzbyc7ICRzY3JpcHQ6QXR1RXJybyA9ICdow6EgbWVkacOnw6NvIGVtIGN1cnNvOiBvIGtpdCBhdHVhbGl6YSBxdWFuZG8gZWxhIHRlcm1pbmFyJyB9IGVsc2UgeyAkc2NyaXB0OkF0dUVzdGFkbyA9ICdhdHVhbGl6YXInIH0gfSAgICMgYSBqYW5lbGEgY29tZcOnYSBvIGFwbGljYXIKICAgICAgICBkZWZhdWx0ICAgICAgeyAkc2NyaXB0OkF0dUVzdGFkbyA9ICdmYWxob3UnOyAkc2NyaXB0OkF0dUVycm8gPSAkKGlmICgkaS5lcnJvKSB7IFtzdHJpbmddJGkuZXJybyB9IGVsc2UgeyAicmVzcG9zdGEgaW5lc3BlcmFkYSBkbyBraXQgKCQoJGkucmVzdWx0YWRvKSkiIH0pIH0KICAgIH0KfQojIFJlc3VsdGFkbyBkbyBhcGxpY2FyIChwZWxvIEpTT047IG8gY8OzZGlnbyBkZSBzYcOtZGEgbsOjbyBpbXBvcnRhKS4KZnVuY3Rpb24gU2V0LVJlc3VsdGFkb0FwbGljYXIoJGkpIHsKICAgIGlmICgkaSkgeyAkc2NyaXB0OkF0dUluZm8gPSAkaSB9CiAgICBzd2l0Y2ggKFtzdHJpbmddJGkucmVzdWx0YWRvKSB7CiAgICAgICAgJ2FwbGljYWRhJyAgICB7ICRzY3JpcHQ6QXR1RXN0YWRvID0gJ3JlYWJyaW5kbycKICAgICAgICAgICAgICAgICAgICAgICAgdHJ5IHsgKFtwc2N1c3RvbW9iamVjdF1AeyBkZSA9IFtzdHJpbmddJHNjcmlwdDpBdHVEZTsgcGFyYSA9IFtzdHJpbmddJGkuaW5zdGFsYWRhOyBxdWFuZG8gPSAoR2V0LURhdGUgLUZvcm1hdCBzKSB9IHwgQ29udmVydFRvLUpzb24gLUNvbXByZXNzKSB8IFNldC1Db250ZW50IC1MaXRlcmFsUGF0aCAkQXJxQXR1YWxpemFkbyAtRW5jb2RpbmcgVVRGOCB9IGNhdGNoIHt9IH0KICAgICAgICAnYWRpYWRhJyAgICAgIHsgJHNjcmlwdDpBdHVFc3RhZG8gPSAnYXZpc28nOyAkc2NyaXB0OkF0dUVycm8gPSAkKGlmICgkaS5lcnJvKSB7IFtzdHJpbmddJGkuZXJybyB9IGVsc2UgeyAnaMOhIG1lZGnDp8OjbyBlbSBjdXJzbzogbyBraXQgYXR1YWxpemEgcXVhbmRvIGVsYSB0ZXJtaW5hcicgfSkgfQogICAgICAgICdwZWxvX2FnZW50ZScgeyAkc2NyaXB0OkF0dUVzdGFkbyA9ICdhdmlzbyc7ICRzY3JpcHQ6QXR1RXJybyA9ICQoaWYgKCRpLmVycm8pIHsgW3N0cmluZ10kaS5lcnJvIH0gZWxzZSB7ICdhIGZpbGEgZGUgdGVzdGVzIGVzdMOhIGxpZ2FkYTogbyBhZ2VudGUgYXR1YWxpemEgbyBraXQgZW50cmUgYXMgdGFyZWZhcycgfSkgfQogICAgICAgICdhdHVhbGl6YWRvJyAgeyAkc2NyaXB0OkF0dUVzdGFkbyA9ICdhdHVhbGl6YWRvJyB9CiAgICAgICAgJ3JlY3VzYWRhJyAgICB7ICRzY3JpcHQ6QXR1RXN0YWRvID0gJ2ZhbGhvdSc7ICRzY3JpcHQ6QXR1RXJybyA9ICJhdHVhbGl6YcOnw6NvIHJlY3VzYWRhOiAkKFtzdHJpbmddJGkuZXJybykiIH0KICAgICAgICBkZWZhdWx0ICAgICAgIHsgJHNjcmlwdDpBdHVFc3RhZG8gPSAnZmFsaG91JzsgJHNjcmlwdDpBdHVFcnJvID0gJChpZiAoJGkgLWFuZCAkaS5lcnJvKSB7IFtzdHJpbmddJGkuZXJybyB9IGVsc2VpZiAoJHNjcmlwdDpBdHVFcnJvKSB7ICRzY3JpcHQ6QXR1RXJybyB9IGVsc2UgeyAnYSBhdHVhbGl6YcOnw6NvIG7Do28gcmVzcG9uZGV1JyB9KSB9CiAgICB9Cn0KZnVuY3Rpb24gU3RhcnQtQXBsaWNhckF0dWFsaXphY2FvIHsKICAgIGlmICgkc2NyaXB0OkF0dUVzdGFkbyAtbmUgJ2F0dWFsaXphcicpIHsgcmV0dXJuIH0KICAgICRzY3JpcHQ6QXR1RGUgPSBpZiAoJHNjcmlwdDpBdHVJbmZvLmluc3RhbGFkYSkgeyAkc2NyaXB0OkF0dUluZm8uaW5zdGFsYWRhIH0gZWxzZSB7ICRMLlZlcnNhbyB9CiAgICBpZiAoJGVudjpMQVVOQ0hFUl9BVFVBTElaQVJfRklOR0lETyAtYW5kIC1ub3QgJGVudjpMQVVOQ0hFUl9BVFVBTElaQVJfQVBMSUNBKSB7ICRzY3JpcHQ6QXR1RXN0YWRvID0gJ2F0dWFsaXphbmRvJzsgcmV0dXJuIH0gICAjIHRlc3RlOiBuw6NvIGFwbGljYQogICAgdHJ5IHsgJHNjcmlwdDpBcGxKb2IgPSBTdGFydC1Qcm9jV29ya2VyIEAoJy1BdHVhbGl6YXInLCAnYXBsaWNhcicpICdhcGxpY2FyJzsgJHNjcmlwdDpBdHVFc3RhZG8gPSAnYXR1YWxpemFuZG8nIH0KICAgIGNhdGNoIHsgJHNjcmlwdDpBdHVFc3RhZG8gPSAnZmFsaG91JzsgJHNjcmlwdDpBdHVFcnJvID0gIm7Do28gY29uc2VndWkgYXR1YWxpemFyOiAkKCRfLkV4Y2VwdGlvbi5NZXNzYWdlKSIgfQp9CiMgQ2hhbWFkbyBwZWxvIHJlbMOzZ2lvLiBEZXZvbHZlICR0cnVlIHF1YW5kbyBvIGVzdGFkbyBtdWRvdSAoYSBqYW5lbGEgc2UgcmVkZXNlbmhhKS4KZnVuY3Rpb24gUmVjZWl2ZS1BdHVhbGl6YWNhbyB7CiAgICAkamIgPSAkc2NyaXB0OkF0dUpvYgogICAgaWYgKCRqYikgewogICAgICAgIGlmICgtbm90ICRqYi5Qcm9jLkhhc0V4aXRlZCAtYW5kICgoR2V0LURhdGUpIC0gJGpiLkluaWNpbykuVG90YWxTZWNvbmRzIC1sdCAkVGV0b1ZlcmlmaWNhcikgeyByZXR1cm4gJGZhbHNlIH0KICAgICAgICAkc2NyaXB0OkF0dUpvYiA9ICRudWxsCiAgICAgICAgaWYgKC1ub3QgJGpiLlByb2MuSGFzRXhpdGVkKSB7ICYgdGFza2tpbGwuZXhlIC9QSUQgJGpiLlByb2MuSWQgL1QgL0YgMj4mMSB8IE91dC1OdWxsOyAkc2NyaXB0OkF0dUluZm8gPSAkbnVsbDsgJHNjcmlwdDpBdHVFcnJvID0gInNlbSByZXNwb3N0YSBlbSAkVGV0b1ZlcmlmaWNhciBzIiB9CiAgICAgICAgZWxzZSB7ICRzY3JpcHQ6QXR1SW5mbyA9IFJlYWQtTGluaGFKc29uIChSZWFkLVNhaWRhUHJvY2Vzc28gJGpiLkFycSkgfQogICAgICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkamIuQXJxIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgU2V0LURlY2lzYW9BdHVhbGl6YWNhbzsgU3RhcnQtQXBsaWNhckF0dWFsaXphY2FvOyByZXR1cm4gJHRydWUKICAgIH0KICAgICRhcCA9ICRzY3JpcHQ6QXBsSm9iCiAgICBpZiAoJGFwIC1hbmQgJGFwLlByb2MuSGFzRXhpdGVkKSB7CiAgICAgICAgJHNjcmlwdDpBcGxKb2IgPSAkbnVsbDsgJHNhaSA9IFJlYWQtU2FpZGFQcm9jZXNzbyAkYXAuQXJxOyBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJGFwLkFycSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgICAgICRqaSA9IFJlYWQtTGluaGFKc29uICRzYWkKICAgICAgICBpZiAoLW5vdCAkamkpIHsgJHNjcmlwdDpBdHVFcnJvID0gImEgYXR1YWxpemHDp8OjbyBuw6NvIHJlc3BvbmRldTogJChAKCRzYWkgfCBXaGVyZS1PYmplY3QgeyAkXy5UcmltKCkgfSkgfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDEpIiB9CiAgICAgICAgU2V0LVJlc3VsdGFkb0FwbGljYXIgJGppCiAgICAgICAgcmV0dXJuICR0cnVlCiAgICB9CiAgICAkZmFsc2UKfQpmdW5jdGlvbiBHZXQtVGV4dG9BdHVhbGl6YWNhbyB7CiAgICAkaSA9ICRzY3JpcHQ6QXR1SW5mbzsgJHYgPSBpZiAoJGkgLWFuZCAkaS5pbnN0YWxhZGEpIHsgJGkuaW5zdGFsYWRhIH0gZWxzZSB7ICRMLlZlcnNhbyB9OyAkbiA9IGlmICgkaSkgeyAkaS5kaXNwb25pdmVsIH0gZWxzZSB7ICcnIH0KICAgIGlmICgkc2NyaXB0OkF0dUFnb3JhIC1hbmQgJHNjcmlwdDpBdHVFc3RhZG8gLWluICcnLCAndmVyaWZpY2FuZG8nLCAnYXR1YWxpemFkbycpIHsgcmV0dXJuICJLaXQgdmVyc8OjbyAkdiDigJQgYXR1YWxpemFkbyBhZ29yYSBkZSAkKCRzY3JpcHQ6QXR1QWdvcmEuZGUpIHBhcmEgJCgkc2NyaXB0OkF0dUFnb3JhLnBhcmEpIiB9CiAgICBzd2l0Y2ggKCRzY3JpcHQ6QXR1RXN0YWRvKSB7CiAgICAgICAgJ3ZlcmlmaWNhbmRvJyB7ICJLaXQgdmVyc8OjbyAkdiDigJQgcHJvY3VyYW5kbyBhdHVhbGl6YcOnw6NvLi4uIiB9CiAgICAgICAgJ2F0dWFsaXphZG8nICB7ICJLaXQgdmVyc8OjbyAkdiDigJQgYXR1YWxpemFkbyIgfQogICAgICAgICdhdHVhbGl6YXInICAgeyAiS2l0IHZlcnPDo28gJHYg4oCUIGF0dWFsaXphbmRvIHBhcmEgJG4uLi4iIH0KICAgICAgICAnYXR1YWxpemFuZG8nIHsgIkF0dWFsaXphbmRvIG8ga2l0IGRlICR2IHBhcmEgJG4uLi4gKGEgamFuZWxhIHJlYWJyZSBzb3ppbmhhKSIgfQogICAgICAgICdyZWFicmluZG8nICAgeyAiS2l0IGF0dWFsaXphZG8gcGFyYSAkKGlmICgkaS5pbnN0YWxhZGEpIHskaS5pbnN0YWxhZGF9IGVsc2UgeyRufSk6IHJlYWJyaW5kby4uLiIgfQogICAgICAgICdhdmlzbycgICAgICAgeyAiS2l0IHZlcnPDo28gJHYkKGlmICgkbiAtYW5kICIkbiIgLW5lICIkdiIpIHsiICh2ZXJzw6NvICRuIGRpc3BvbsOtdmVsKSJ9KSDigJQgJCgkc2NyaXB0OkF0dUVycm8pIiB9CiAgICAgICAgJ2ZhbGhvdScgICAgICB7ICJLaXQgdmVyc8OjbyAkdiDigJQgJChpZiAoJHNjcmlwdDpBdHVFcnJvIC1saWtlICduw6NvIGRldSonIC1vciAkc2NyaXB0OkF0dUVycm8gLWxpa2UgJ2F0dWFsaXphw6fDo28gcmVjdXNhZGEqJykgeyRzY3JpcHQ6QXR1RXJyb30gZWxzZSB7Im7Do28gdmVyaWZpY2FkbyAoJCgkc2NyaXB0OkF0dUVycm8pKSJ9KSIgfQogICAgICAgIGRlZmF1bHQgICAgICAgeyAiS2l0IGRlIHRlc3RlcyBkbyBwcm9qZXRvJChpZiAoJEwuVmVyc2FvKSB7IiwgdmVyc8OjbyAkKCRMLlZlcnNhbykifSkiIH0KICAgIH0KfQojIEphbmVsYSByZWFiZXJ0YSBsb2dvIGRlcG9pcyBkZSB1bSAiYXBsaWNhZGEiOiBtb3N0cmEgImF0dWFsaXphZG8gYWdvcmEgZGUgTiBwYXJhIE0iIChtYXJjYWRvciBkZSBhdMOpIDUgbWluKS4KZnVuY3Rpb24gUmVhZC1BdHVhbGl6YWRvQWdvcmEgewogICAgdHJ5IHsgaWYgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJEFycUF0dWFsaXphZG8pIHsKICAgICAgICAkbSA9IEdldC1Db250ZW50IC1MaXRlcmFsUGF0aCAkQXJxQXR1YWxpemFkbyAtUmF3IC1FbmNvZGluZyBVVEY4IHwgQ29udmVydEZyb20tSnNvbjsgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICRBcnFBdHVhbGl6YWRvIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgaWYgKCgoR2V0LURhdGUpIC0gW2RhdGV0aW1lXSRtLnF1YW5kbykuVG90YWxNaW51dGVzIC1sdCA1KSB7IHJldHVybiAkbSB9IH0gfSBjYXRjaCB7fQogICAgJG51bGwKfQojIFJlYWJyZSBwZWxvIC5jbWQgZG8ga2l0IChxdWUgbyBhcGxpY2FyIHRhbWLDqW0gcmVncmF2b3UpIGUgZmVjaGEgZXN0YSBqYW5lbGEuCmZ1bmN0aW9uIFJlc3RhcnQtTGF1bmNoZXIgewogICAgJGNtZCA9IEpvaW4tUGF0aCAkUGFzdGEgJ2xhdW5jaGVyLmNtZCcKICAgIGlmIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRjbWQpIHsgU3RhcnQtUHJvY2VzcyAtRmlsZVBhdGggJGNtZCAtV29ya2luZ0RpcmVjdG9yeSAkUGFzdGEgfCBPdXQtTnVsbCB9CiAgICBlbHNlIHsgU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtV2luZG93U3R5bGUgSGlkZGVuIC1Xb3JraW5nRGlyZWN0b3J5ICRQYXN0YSAtQXJndW1lbnRMaXN0IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkKEpvaW4tUGF0aCAkUGFzdGEgJ2xhdW5jaGVyLnBzMScpYCIiKSB8IE91dC1OdWxsIH0KfQoKIyBBcyBvcMOnw7VlcyBxdWUgdsOjbyBhbyAid29ya2VyLnBzMSAtSm9nYXIiIChsaXN0YSBmZWNoYWRhOyBvIGtpdCB2YWxpZGEgZGUgbm92bykuCmZ1bmN0aW9uIEdldC1BcmdzT3Bjb2VzS2l0KCRvKSB7CiAgICAkayA9IEdldC1PcGNvZXNLaXQ7ICRmZyA9IGlmICgkby5GRyAtZXEgJzEnIC1hbmQgJGsgLWFuZCAkay5mZ21vZG8gLW5lICdvZmYnKSB7ICRrLmZnbW9kbyB9IGVsc2UgeyAnb2ZmJyB9CiAgICBAKCctUGVyZmlsJywgJG8uQ29uc29sZSwgJy1SVCcsICRvLlJULCAnLVVwc2NhbGluZycsICRvLlVwc2NhbGluZywgJy1GRycsICRmZywgJy1GR0RlYnVnJywgJG8uRkdEZWJ1ZywgJy1Tb20nLCAkby5Tb20sICctTW5rJywgJG8uTW5rKQp9CiMgVGlwbyBkZSBtw61kaWEgZG8gZGlzY28gZGUgdW1hIHBhc3RhOiAnSEREJyB8ICdTU0QnIHwgJycgKG5hIGTDunZpZGEsICcnIOKAlCBlIGHDrSBuw6NvIHNlIGF2aXNhIG5hZGEpLgpmdW5jdGlvbiBHZXQtVGlwb0Rpc2NvKFtzdHJpbmddJHBhc3RhKSB7CiAgICBpZiAoLW5vdCAkcGFzdGEpIHsgcmV0dXJuICcnIH0KICAgIHRyeSB7ICRsZXRyYSA9IChbSU8uUGF0aF06OkdldFBhdGhSb290KFtJTy5QYXRoXTo6R2V0RnVsbFBhdGgoJHBhc3RhKSkpLlN1YnN0cmluZygwLCAxKSB9IGNhdGNoIHsgcmV0dXJuICcnIH0KICAgIGlmICgtbm90ICRzY3JpcHQ6RGlzY29DYWNoZSkgeyAkc2NyaXB0OkRpc2NvQ2FjaGUgPSBAe30gfQogICAgaWYgKCRzY3JpcHQ6RGlzY29DYWNoZS5Db250YWluc0tleSgkbGV0cmEpKSB7IHJldHVybiAkc2NyaXB0OkRpc2NvQ2FjaGVbJGxldHJhXSB9CiAgICAkdCA9ICcnCiAgICB0cnkgewogICAgICAgICRuID0gKEdldC1QYXJ0aXRpb24gLURyaXZlTGV0dGVyICRsZXRyYSAtRXJyb3JBY3Rpb24gU3RvcCkuRGlza051bWJlcgogICAgICAgICRtID0gW3N0cmluZ10oR2V0LVBoeXNpY2FsRGlzayAtRXJyb3JBY3Rpb24gU3RvcCB8IFdoZXJlLU9iamVjdCB7IFtzdHJpbmddJF8uRGV2aWNlSWQgLWVxIFtzdHJpbmddJG4gfSB8IFNlbGVjdC1PYmplY3QgLUZpcnN0IDEpLk1lZGlhVHlwZQogICAgICAgIGlmICgkbSAtZXEgJ0hERCcpIHsgJHQgPSAnSEREJyB9IGVsc2VpZiAoJG0gLWVxICdTU0QnKSB7ICR0ID0gJ1NTRCcgfQogICAgfSBjYXRjaCB7fQogICAgJHNjcmlwdDpEaXNjb0NhY2hlWyRsZXRyYV0gPSAkdDsgJHQKfQojIEF2aXNvIChuw6NvIGJsb3F1ZWlhKSBxdWFuZG8gbyBjYWNoZSBkbyBqb2dvIC8gYSBwYXN0YSBkZSB0cmFiYWxobyBkbyBraXQgZXN0w6EgbnVtIGRpc2NvIG1lY8Oibmljby4KZnVuY3Rpb24gR2V0LUF2aXNvSGRkIHsKICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyAgICMgbm8ga2l0LCBxdWVtIGRldGVjdGEgbyBkaXNjbyBkYSBwYXN0YSBkZSB0cmFiYWxobyDDqSBvIHdvcmtlciAoY2FtcG8gZGlzY28gZG8gLUpvZ2FyT3Bjb2VzKQogICAgICAgICRrID0gR2V0LU9wY29lc0tpdDsgaWYgKCRrIC1hbmQgJGsuZGlzY28gLWFuZCAkay5kaXNjby5oZGQpIHsgcmV0dXJuICJBdGVuw6fDo286ICQoaWYgKCRrLmRpc2NvLmF2aXNvKSB7JGsuZGlzY28uYXZpc299IGVsc2UgeydhIHBhc3RhIGRlIHRyYWJhbGhvIGRvIGtpdCBlc3TDoSBudW0gSEQ6IG8gam9nbyBjYXJyZWdhIG1haXMgZGV2YWdhcjsgcHJlZmlyYSB1bSBTU0QnfSkuIiAtcmVwbGFjZSAnXC5cLiQnLCAnLicgfQogICAgICAgIHJldHVybiAnJwogICAgfQogICAgJHAgPSAkTC5DYWNoZURpcgogICAgaWYgKChHZXQtVGlwb0Rpc2NvICRwKSAtbmUgJ0hERCcpIHsgcmV0dXJuICcnIH0KICAgICJBdGVuw6fDo286ICQoaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7J2EgcGFzdGEgZGUgdHJhYmFsaG8gZG8ga2l0J30gZWxzZSB7J28gY2FjaGUgZG8gam9nbyd9KSAoJHApIGVzdMOhIG51bSBIRCAoZGlzY28gbWVjw6JuaWNvKTogbyBqb2dvIGNhcnJlZ2EgYmVtIG1haXMgZGV2YWdhciBlIHRyYXZhIG1haXMuIFNlIHB1ZGVyLCB1c2UgdW0gU1NELiIKfQojIEtpdCBjb20gb3DDp8O1ZXM6IGEgYWJhIEpvZ2FyIMOpIGEgbWVzbWEgZG8gUEMgbG9jYWwsIGhhYmlsaXRhZGEgcGVsbyBxdWUgbyB3b3JrZXIgYWNlaXRhLgpmdW5jdGlvbiBUZXN0LUtpdE9wY29lcyB7IFtib29sXSgkTC5UaXBvIC1lcSAna2l0JyAtYW5kICRMLlRlbU9wY29lcyAtYW5kIChHZXQtT3Bjb2VzS2l0KSkgfQpmdW5jdGlvbiBHZXQtU3Vwb3J0ZSB7CiAgICAkcCA9ICRzY3JpcHQ6UGxhY2E7ICRkID0gJHNjcmlwdDpEbHNzCiAgICAkcyA9IFtvcmRlcmVkXUB7IERsc3MgPSAkdHJ1ZTsgRGxzc1BvcnF1ZSA9ICcnOyBGZyA9ICR0cnVlOyBGZ1BvcnF1ZSA9ICcnOyBGZ1RpcG8gPSAnJyB9CiAgICBpZiAoVGVzdC1LaXRPcGNvZXMpIHsKICAgICAgICAkayA9IEdldC1PcGNvZXNLaXQ7ICR1cCA9IEAoJGsuYWNlaXRhLnVwc2NhbGluZykKICAgICAgICAkcy5EbHNzID0gW2Jvb2xdKCR1cCB8IFdoZXJlLU9iamVjdCB7ICRfIC1pbiAncXVhbGl0eScsICdiYWxhbmNlZCcsICdwZXJmb3JtYW5jZScgfSk7IGlmICgtbm90ICRzLkRsc3MpIHsgJHMuRGxzc1BvcnF1ZSA9ICQoaWYgKCRrLnBvcnF1ZS5kbHNzKSB7IFtzdHJpbmddJGsucG9ycXVlLmRsc3MgfSBlbHNlIHsgJ2VzdGEgdmVyc8OjbyBvdSBlc3RhIHBsYWNhIG7Do28gdGVtIERMU1MnIH0pIH0KICAgICAgICAkcy5GZyA9IFtib29sXSRrLmFjZWl0YS5mZzsgaWYgKC1ub3QgJHMuRmcpIHsgJHMuRmdQb3JxdWUgPSAkKGlmICgkay5wb3JxdWUuZmcpIHsgW3N0cmluZ10kay5wb3JxdWUuZmcgfSBlbHNlIHsgJ27Do28gZGlzcG9uw612ZWwgbmVzdGUgUEMnIH0pIH0gZWxzZSB7ICRzLkZnVGlwbyA9IFtzdHJpbmddJGsuZmd0aXBvIH0KICAgICAgICByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRzCiAgICB9CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpICAgICAgICAgICB7ICRzLkRsc3MgPSAkZmFsc2U7ICRzLkRsc3NQb3JxdWUgPSAnbm8ga2l0LCBxdWVtIGVzY29saGUgw6kgcXVlbSBvcmdhbml6YSBvcyB0ZXN0ZXMnIH0KICAgIGVsc2VpZiAoLW5vdCAkcC5SdHgpICAgICAgICAgICAgIHsgJHMuRGxzcyA9ICRmYWxzZTsgJHMuRGxzc1BvcnF1ZSA9ICdwcmVjaXNhIGRlIHBsYWNhIE5WSURJQSBSVFgnIH0KICAgIGVsc2VpZiAoLW5vdCAkZCAtYW5kIC1ub3QgJEwuRXhlVW5pY28pIHsgJHMuRGxzcyA9ICRmYWxzZTsgJHMuRGxzc1BvcnF1ZSA9ICdhIHZlcnPDo28gY29tIERMU1MgZGVzdGUgUEMgbsOjbyBmb2kgZW5jb250cmFkYScgfQogICAgZWxzZWlmICgtbm90IChUZXN0LVBhdGggKEpvaW4tUGF0aCAkTC5TdHJlYW1saW5lICdzbC5pbnRlcnBvc2VyLmRsbCcpKSkgeyAkcy5EbHNzID0gJGZhbHNlOyAkcy5EbHNzUG9ycXVlID0gJ2ZhbHRhbSBhcyBETExzIGRhIE5WSURJQTogYmFpeGUgbmEgYWJhIENvbXBvbmVudGVzIG9wY2lvbmFpcycgfQogICAgJGZzckV4ZSA9IFRlc3QtRXhlRnNyCiAgICAkdGVtRnNyID0gJGZzckV4ZSAtYW5kIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLkZpZGVsaXR5RlgpCiAgICBpZiAoLW5vdCAkcy5EbHNzKSB7ICRzLkZnID0gJGZhbHNlOyAkcy5GZ1BvcnF1ZSA9ICQoaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7ICRzLkRsc3NQb3JxdWUgfSBlbHNlIHsgJ3ByZWNpc2EgZG8gRExTUycgfSkgfQogICAgZWxzZWlmICgkcC5SdHg0MDUwIC1hbmQgJHAuSGFncyAtZXEgJzInKSB7ICRzLkZnVGlwbyA9ICdETFNTIEZyYW1lIEdlbmVyYXRpb24gKE5WSURJQSknIH0KICAgIGVsc2VpZiAoJHRlbUZzcikgewogICAgICAgICRzLkZnVGlwbyA9IGlmICgkcC5SdHg0MDUwIC1hbmQgJHAuSGFncyAtZXEgJycpIHsgJ0RMU1MgRnJhbWUgR2VuZXJhdGlvbiBzZSBvIFdpbmRvd3MgZGVpeGFyIChhZ2VuZGFtZW50byBkZSBHUFUgcG9yIGhhcmR3YXJlKTsgc2Vuw6NvIEZTUiAzIGRhIEFNRCcgfQogICAgICAgICAgICAgICAgICAgIGVsc2VpZiAoJHAuUnR4NDA1MCkgeyAnRlNSIDMgZGEgQU1EIChvIGRhIE5WSURJQSBwZWRlIG8gYWdlbmRhbWVudG8gZGUgR1BVIHBvciBoYXJkd2FyZSBsaWdhZG8gbm8gV2luZG93cyknIH0KICAgICAgICAgICAgICAgICAgICBlbHNlIHsgJ0ZTUiAzIGRhIEFNRCAobyBkYSBOVklESUEgc8OzIGV4aXN0ZSBuYXMgUlRYIDQwLzUwKScgfQogICAgfQogICAgZWxzZWlmICgtbm90ICRmc3JFeGUpIHsgJHMuRmcgPSAkZmFsc2U7ICRzLkZnUG9ycXVlID0gJChpZiAoJHAuUnR4NDA1MCkgeyAnbGlndWUgbyBhZ2VuZGFtZW50byBkZSBHUFUgcG9yIGhhcmR3YXJlIG5vIFdpbmRvd3MgKENvbmZpZ3VyYcOnw7VlcyA+IFRlbGEgPiBHcsOhZmljb3MpJyB9IGVsc2UgeyAnYSBkYSBOVklESUEgc8OzIGV4aXN0ZSBuYXMgUlRYIDQwLzUwIGUgZXN0YSB2ZXJzw6NvIGRvIGpvZ28gbsOjbyB0ZW0gYSBkYSBBTUQnIH0pIH0KICAgIGVsc2VpZiAoJHAuUnR4NDA1MCkgeyAkcy5GZyA9ICRmYWxzZTsgJHMuRmdQb3JxdWUgPSAnbGlndWUgbyBhZ2VuZGFtZW50byBkZSBHUFUgcG9yIGhhcmR3YXJlIG5vIFdpbmRvd3MgKENvbmZpZ3VyYcOnw7VlcyA+IFRlbGEgPiBHcsOhZmljb3MpLCBvdSBiYWl4ZSBvIEZpZGVsaXR5RlggZGEgQU1EIG5hIGFiYSBDb21wb25lbnRlcyBvcGNpb25haXMnIH0KICAgIGVsc2UgeyAkcy5GZyA9ICRmYWxzZTsgJHMuRmdQb3JxdWUgPSAnYSBkYSBOVklESUEgc8OzIGV4aXN0ZSBuYXMgUlRYIDQwLzUwOyBwYXJhIGEgZGEgQU1ELCBiYWl4ZSBvIEZpZGVsaXR5RlggbmEgYWJhIENvbXBvbmVudGVzIG9wY2lvbmFpcycgfQogICAgW3BzY3VzdG9tb2JqZWN0XSRzCn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBjb21wb25lbnRlcyBvcGNpb25haXMgKERMTHMgZG9zIGZhYnJpY2FudGVzKQojIE7Do28gdsOqbSBubyBraXQgbmVtIG5vIHJlcG9zaXTDs3JpbyAobGljZW7Dp2EgZG9zIGZhYnJpY2FudGVzKTogY2FkYSBQQyBiYWl4YSBhIHN1YSBjw7NwaWEsIHPDsyBwb3IgY2xpcXVlIGRhIHBlc3NvYSBlIGRlcG9pcwojIGRvIGFjZWl0ZSBkYSBsaWNlbsOnYS4gTyBkb3dubG9hZCDDqSBTRU1QUkUgbyBjYW1pbmhvIGZpeGFkbyAob3JpZ2VtIG9maWNpYWwsIHZlcnPDo28gZml4YSwgU0hBLTI1NiBkbyB6aXAgZSBkYXMgRExMcywKIyBBdXRoZW50aWNvZGUgZG8gZmFicmljYW50ZTsgc2UgYWxnbyBmYWxoYXIsIGFwYWdhKTogYmFpeGFyLXN0cmVhbWxpbmUvZmlkZWxpdHlmeC5wczEgbm8gUEMgbG9jYWwsICJ3b3JrZXIucHMxIC1CYWl4YXIiIG5vIGtpdC4KJFBhY290ZXMgPSBbb3JkZXJlZF1AewogICAgc3RyZWFtbGluZSA9IFtwc2N1c3RvbW9iamVjdF1AeyBJZCA9ICdzdHJlYW1saW5lJzsgQ3VydG8gPSAnRExTUyAoTlZJRElBIFN0cmVhbWxpbmUpJzsgRmFicmljYW50ZSA9ICdOVklESUEnCiAgICAgICAgTm9tZSA9ICdOVklESUEgU3RyZWFtbGluZSBTREsnOyBWZXJzYW8gPSAnMi4xNC4xNiAoRExTUyAzMTAuOS4xNiknOyBUYW1hbmhvID0gJzI2MyBNQiBwYXJhIGJhaXhhcjsgZmljYW0gOCBETExzICg2NyBNQiknCiAgICAgICAgT3JpZ2VtID0gJ2dpdGh1Yi5jb20vTlZJRElBLVJUWC9TdHJlYW1saW5lLCByZWxlYXNlIHYyLjE0LjE2IChjb250YSBvZmljaWFsIGRhIE5WSURJQSBubyBHaXRIdWIpJwogICAgICAgIExpY2VuY2EgPSAnTlZJRElBIFJUWCBTREtzIExpY2Vuc2UnOyBMaWNlbmNhVXJsID0gJ2h0dHBzOi8vZ2l0aHViLmNvbS9OVklESUEtUlRYL1N0cmVhbWxpbmUvYmxvYi92Mi4xNC4xNi9saWNlbnNlLnR4dCcKICAgICAgICBBc3NpbmFudGUgPSAnTlZJRElBIENvcnBvcmF0aW9uJzsgU2VydmUgPSAnTGliZXJhIG8gRExTUyAoUXVhbGlkYWRlLCBFcXVpbGlicmFkbywgRGVzZW1wZW5obykgZSBhIGdlcmHDp8OjbyBkZSBxdWFkcm9zIGRhIE5WSURJQSAoUlRYIDQwLzUwKS4nIH0KICAgIGZpZGVsaXR5ZnggPSBbcHNjdXN0b21vYmplY3RdQHsgSWQgPSAnZmlkZWxpdHlmeCc7IEN1cnRvID0gJ0ZTUiAzIChBTUQgRmlkZWxpdHlGWCknOyBGYWJyaWNhbnRlID0gJ0FNRCcKICAgICAgICBOb21lID0gJ0FNRCBGaWRlbGl0eUZYIFNESyc7IFZlcnNhbyA9ICcyLjQuMCc7IFRhbWFuaG8gPSAnMjggTUIgKDIgRExMcyknCiAgICAgICAgT3JpZ2VtID0gJ2dpdGh1Yi5jb20vR1BVT3Blbi1MaWJyYXJpZXNBbmRTREtzL0ZpZGVsaXR5RlgtU0RLLCB2ZXJzw6NvIHYyLjQuMCAoY29udGEgb2ZpY2lhbCBkYSBBTUQgbm8gR2l0SHViKScKICAgICAgICBMaWNlbmNhID0gJ2xpY2Vuw6dhIGRvIEFNRCBGaWRlbGl0eUZYIFNESyc7IExpY2VuY2FVcmwgPSAnaHR0cHM6Ly9naXRodWIuY29tL0dQVU9wZW4tTGlicmFyaWVzQW5kU0RLcy9GaWRlbGl0eUZYLVNESy9ibG9iL3YyLjQuMC9LaXRzL0ZpZGVsaXR5RlgvZG9jcy9saWNlbnNlLm1kJwogICAgICAgIEFzc2luYW50ZSA9ICdBZHZhbmNlZCBNaWNybyBEZXZpY2VzJzsgU2VydmUgPSAnR2VyYcOnw6NvIGRlIHF1YWRyb3MgRlNSIDMgbmFzIHBsYWNhcyBSVFggc2VtIGEgZGEgTlZJRElBIChSVFggMjAvMzAsIG91IDQwLzUwIHNlbSBvIGFnZW5kYW1lbnRvIGRlIEdQVSBwb3IgaGFyZHdhcmUpLiBGdW5jaW9uYSBqdW50byBjb20gbyBETFNTLicgfQp9CiMgJycgc2UgbyBwYWNvdGUgc2VydmUgcGFyYSBlc3RhIHBsYWNhLCBzZW7Do28gbyBtb3Rpdm8uCmZ1bmN0aW9uIEdldC1BcGxpY2FQYWNvdGUoW3N0cmluZ10kaWQpIHsKICAgIGlmICgtbm90ICRzY3JpcHQ6UGxhY2EuUnR4KSB7IHJldHVybiAkKGlmICgkaWQgLWVxICdzdHJlYW1saW5lJykgeyAnbyBETFNTIHByZWNpc2EgZGUgcGxhY2EgTlZJRElBIFJUWCcgfSBlbHNlIHsgJ2EgZ2VyYcOnw6NvIGRlIHF1YWRyb3MgZnVuY2lvbmEganVudG8gY29tIG8gRExTUywgcXVlIHByZWNpc2EgZGUgcGxhY2EgTlZJRElBIFJUWCcgfSkgfQogICAgJycKfQojIENvbmZlcsOqbmNpYSBzZW0gcmVkZSwgbm8gUEMgbG9jYWw6IG9zIG1lc21vcyBTSEEtMjU2IGZpeGFkb3Mgbm8gc2NyaXB0IGRlIGRvd25sb2FkIChsaWRvcyBkZSBsw6E6IHVtYSBmb250ZSBzw7MpIGUgYSBhc3NpbmF0dXJhLgpmdW5jdGlvbiBUZXN0LVBhY290ZUxvY2FsKCRwYWMsIFtzdHJpbmddJGJpbiwgW3N0cmluZ10kc2NyaXB0KSB7CiAgICAkZXNwID0gQHt9CiAgICBmb3JlYWNoICgkbSBpbiBbcmVnZXhdOjpNYXRjaGVzKFtJTy5GaWxlXTo6UmVhZEFsbFRleHQoJHNjcmlwdCksICInKFtcdy5dK1wuZGxsKSdccyo9XHMqJyhbMC05YS1mXXs2NH0pJyIpKSB7ICRlc3BbJG0uR3JvdXBzWzFdLlZhbHVlXSA9ICRtLkdyb3Vwc1syXS5WYWx1ZSB9CiAgICAkdGVtID0gQChHZXQtQ2hpbGRJdGVtIC1MaXRlcmFsUGF0aCAkYmluIC1GaWxlIC1Gb3JjZSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSkKICAgIGlmICgtbm90ICR0ZW0uQ291bnQpIHsgcmV0dXJuICdmYWx0YScgfQogICAgaWYgKC1ub3QgJGVzcC5Db3VudCAtb3IgJHRlbS5Db3VudCAtbmUgJGVzcC5Db3VudCkgeyByZXR1cm4gJ2ludmFsaWRvJyB9CiAgICBmb3JlYWNoICgkZiBpbiAkdGVtKSB7CiAgICAgICAgaWYgKC1ub3QgJGVzcC5Db250YWluc0tleSgkZi5OYW1lKSkgeyByZXR1cm4gJ2ludmFsaWRvJyB9CiAgICAgICAgaWYgKChHZXQtRmlsZUhhc2ggLUxpdGVyYWxQYXRoICRmLkZ1bGxOYW1lIC1BbGdvcml0aG0gU0hBMjU2KS5IYXNoLlRvTG93ZXIoKSAtbmUgJGVzcFskZi5OYW1lXSkgeyByZXR1cm4gJ2ludmFsaWRvJyB9CiAgICAgICAgJGEgPSBHZXQtQXV0aGVudGljb2RlU2lnbmF0dXJlIC1MaXRlcmFsUGF0aCAkZi5GdWxsTmFtZQogICAgICAgIGlmICgkYS5TdGF0dXMgLW5lICdWYWxpZCcgLW9yICRhLlNpZ25lckNlcnRpZmljYXRlLlN1YmplY3QgLW5vdG1hdGNoICJDTj0kKFtyZWdleF06OkVzY2FwZSgkcGFjLkFzc2luYW50ZSkpIikgeyByZXR1cm4gJ2ludmFsaWRvJyB9CiAgICB9CiAgICAnb2snCn0KIyBFc3RhZG8gZGUgY2FkYSBwYWNvdGUgKGd1YXJkYWRvIGF0w6kgYSBwcsOzeGltYSBpbnZhbGlkYcOnw6NvOiBjb25mZXJpciBhc3NpbmF0dXJhcyBjdXN0YSB+MSBzKS4KIyBFc3RhZG86IG9rIHwgZmFsdGEgfCBpbnZhbGlkbyB8ICcnIChuw6NvIGRldSBwYXJhIHNhYmVyKS4gUG9kZSA9IGTDoSBwYXJhIGJhaXhhciBwb3IgYXF1aS4KZnVuY3Rpb24gR2V0LUVzdGFkb1BhY290ZXMgewogICAgaWYgKCRzY3JpcHQ6UGFjQ2FjaGUpIHsgcmV0dXJuICRzY3JpcHQ6UGFjQ2FjaGUgfQogICAgJHIgPSBbb3JkZXJlZF1Ae30KICAgICRraXRKID0gJG51bGw7ICRraXRQb3JxdWUgPSAnJwogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7CiAgICAgICAgaWYgKCRlbnY6TEFVTkNIRVJfQ09NUE9ORU5URVNfRklOR0lETykgeyAka2l0SiA9ICRlbnY6TEFVTkNIRVJfQ09NUE9ORU5URVNfRklOR0lETyB8IENvbnZlcnRGcm9tLUpzb24gfQogICAgICAgIGVsc2VpZiAoLW5vdCAkTC5UZW1Db21wb25lbnRlcykgeyAka2l0UG9ycXVlID0gJ2VzdGUga2l0IGFpbmRhIG7Do28gYmFpeGEgY29tcG9uZW50ZXMgcGVsbyBsYXVuY2hlciAoY2hlZ2EgbnVtYSBhdHVhbGl6YcOnw6NvIGRvIGtpdCknIH0KICAgICAgICBlbHNlIHsKICAgICAgICAgICAgdHJ5IHsKICAgICAgICAgICAgICAgICRzYWlkYSA9ICYgcG93ZXJzaGVsbC5leGUgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtRmlsZSAkTC5Xb3JrZXIgLUNvbXBvbmVudGVzIDI+JG51bGwKICAgICAgICAgICAgICAgICRqID0gQCgkc2FpZGEpIHwgV2hlcmUtT2JqZWN0IHsgIiRfIi5UcmltU3RhcnQoKS5TdGFydHNXaXRoKCd7JykgfSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMQogICAgICAgICAgICAgICAgaWYgKCRqKSB7ICRraXRKID0gJGogfCBDb252ZXJ0RnJvbS1Kc29uIH0KICAgICAgICAgICAgfSBjYXRjaCB7fQogICAgICAgICAgICBpZiAoLW5vdCAka2l0SikgeyAka2l0UG9ycXVlID0gJ27Do28gY29uc2VndWkgbGVyIG8gZXN0YWRvIGRvcyBjb21wb25lbnRlcyBubyBraXQnIH0KICAgICAgICB9CiAgICAgICAgaWYgKCRraXRKIC1hbmQgLW5vdCAka2l0Si5jb25maWd1cmFkbykgeyAka2l0UG9ycXVlID0gJ28ga2l0IGFpbmRhIG7Do28gdGVtIHBhc3RhIGRlIHRyYWJhbGhvOiBlbnRyZSBuYSBmaWxhIGRlIHRlc3RlcyB1bWEgdmV6IChvdSBhYnJhIG8gaW5pY2lhci5jbWQpJyB9CiAgICB9CiAgICBmb3JlYWNoICgkcGFjIGluICRQYWNvdGVzLlZhbHVlcykgewogICAgICAgICRlID0gW29yZGVyZWRdQHsgRXN0YWRvID0gJyc7IEJpbiA9ICcnOyBEZXN0aW5vID0gJyc7IEFwbGljYSA9IChHZXQtQXBsaWNhUGFjb3RlICRwYWMuSWQpOyBQb2RlID0gJGZhbHNlOyBQb3JxdWUgPSAnJzsgQ29tYW5kbyA9ICcnIH0KICAgICAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsKICAgICAgICAgICAgaWYgKCRraXRKKSB7ICRrID0gJGtpdEouKCRwYWMuSWQpOyBpZiAoJGspIHsgJGUuRXN0YWRvID0gW3N0cmluZ10kay5lc3RhZG87ICRlLkJpbiA9IFtzdHJpbmddJGsucGFzdGE7IGlmICgkZS5CaW4pIHsgJGUuRGVzdGlubyA9IFNwbGl0LVBhdGggJGUuQmluIC1QYXJlbnQgfSB9IH0KICAgICAgICAgICAgJGUuUG9kZSA9IC1ub3QgJGtpdFBvcnF1ZTsgJGUuUG9ycXVlID0gJGtpdFBvcnF1ZQogICAgICAgICAgICBpZiAoLW5vdCAkZS5EZXN0aW5vKSB7ICRlLkRlc3Rpbm8gPSAncGFzdGEgZGUgdHJhYmFsaG8gZG8ga2l0JyB9CiAgICAgICAgICAgICRlLkNvbWFuZG8gPSAicG93ZXJzaGVsbCAtTm9Qcm9maWxlIC1FeGVjdXRpb25Qb2xpY3kgQnlwYXNzIC1GaWxlICckKCRMLldvcmtlciknIC1CYWl4YXIgJCgkcGFjLklkKSAtQWNlaXRvTGljZW5jYSIKICAgICAgICB9IGVsc2UgewogICAgICAgICAgICAkZS5CaW4gPSBpZiAoJHBhYy5JZCAtZXEgJ3N0cmVhbWxpbmUnKSB7ICRMLlN0cmVhbWxpbmUgfSBlbHNlIHsgJEwuRmlkZWxpdHlGWCB9CiAgICAgICAgICAgICRlLkRlc3Rpbm8gPSBTcGxpdC1QYXRoICRlLkJpbiAtUGFyZW50CiAgICAgICAgICAgICRzY3IgPSBpZiAoJHBhYy5JZCAtZXEgJ3N0cmVhbWxpbmUnKSB7ICRMLkJhaXhhclN0cmVhbWxpbmUgfSBlbHNlIHsgJEwuQmFpeGFyRmlkZWxpdHlGWCB9CiAgICAgICAgICAgIGlmIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRzY3IpIHsgJGUuRXN0YWRvID0gVGVzdC1QYWNvdGVMb2NhbCAkcGFjICRlLkJpbiAkc2NyOyAkZS5Qb2RlID0gJHRydWU7ICRlLkNvbWFuZG8gPSAicG93ZXJzaGVsbCAtTm9Qcm9maWxlIC1FeGVjdXRpb25Qb2xpY3kgQnlwYXNzIC1GaWxlICckc2NyJyAtRGVzdGlubyAnJCgkZS5EZXN0aW5vKSciIH0KICAgICAgICAgICAgZWxzZSB7ICRlLlBvcnF1ZSA9ICJuw6NvIGFjaGVpIG8gc2NyaXB0IGRlIGRvd25sb2FkICgkc2NyKSIgfQogICAgICAgIH0KICAgICAgICAkclskcGFjLklkXSA9IFtwc2N1c3RvbW9iamVjdF0kZQogICAgfQogICAgJHNjcmlwdDpQYWNDYWNoZSA9ICRyOyAkcgp9CmZ1bmN0aW9uIEdldC1UZXh0b1BhY290ZSgkcGFjLCAkZSkgewogICAgaWYgKCRzY3JpcHQ6QmFpeGFuZG8gLWFuZCAkc2NyaXB0OkJhaXhhbmRvLklkIC1lcSAkcGFjLklkKSB7IHJldHVybiAnQmFpeGFuZG8gZSBjb25mZXJpbmRvLi4uIChwb2RlIGxldmFyIGFsZ3VucyBtaW51dG9zKScgfQogICAgJHQgPSBzd2l0Y2ggKCRlLkVzdGFkbykgeyAnb2snIHsgJ0luc3RhbGFkbyBlIGNvbmZlcmlkbycgfSAnZmFsdGEnIHsgJ0ZhbHRhbmRvJyB9ICdpbnZhbGlkbycgeyAnSW5zdGFsYWRvLCBtYXMgbsOjbyBwYXNzb3UgbmEgY29uZmVyw6puY2lhOiBiYWl4ZSBkZSBub3ZvJyB9IGRlZmF1bHQgeyAnRXN0YWRvIGRlc2NvbmhlY2lkbycgfSB9CiAgICBpZiAoJGUuQXBsaWNhKSB7ICR0ID0gIk7Do28gc2UgYXBsaWNhIGEgZXN0YSBwbGFjYTogJCgkZS5BcGxpY2EpJChpZiAoJGUuRXN0YWRvIC1lcSAnb2snKSB7JyAoZXN0w6EgaW5zdGFsYWRvKSd9KSIgfQogICAgZWxzZWlmICgtbm90ICRlLlBvZGUgLWFuZCAkZS5Fc3RhZG8gLW5lICdvaycpIHsgJHQgKz0gIiDCtyAkKCRlLlBvcnF1ZSkiIH0KICAgICR0Cn0KCiMgTXVsdGlwbGF5ZXIgZGlzcG9uw612ZWwgYXF1aT8gRGV2b2x2ZSAnJyBzZSBzaW0sIHNlbsOjbyBvIG1vdGl2by4KZnVuY3Rpb24gR2V0LU1wRmFsdGEgewogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7CiAgICAgICAgaWYgKC1ub3QgJEwuVGVtTm9tZU9ubGluZSkgeyByZXR1cm4gJ2VzdGUga2l0IMOpIGFudGlnbyBwYXJhIG8gbGF1bmNoZXIgKGVudHJlIG5hIGZpbGEgZGUgdGVzdGVzIHVtYSB2ZXogcGFyYSBlbGUgc2UgYXR1YWxpemFyKScgfQogICAgICAgIGlmICgkTC5UZW1BYnJpcikgeyAkYSA9IEdldC1Fc3RhZG9BZ2VudGU7IGlmICgkYSAtYW5kICRhLmNsYXNzZSAtZXEgJ2FiZXJ0YScpIHsgcmV0dXJuICdtdWx0aXBsYXllciBzw7MgcGFyYSBjb252aWRhZG9zIHBvciBlbnF1YW50bycgfSB9CiAgICAgICAgcmV0dXJuICcnCiAgICB9CiAgICBpZiAoLW5vdCAkTC5NcFNjcmlwdCkgeyByZXR1cm4gJ28gbXVsdGlwbGF5ZXIgbsOjbyBlc3TDoSBjb25maWd1cmFkbyBuZXN0ZSBQQycgfQogICAgJGYgPSBAKEAoJEwuTXBTY3JpcHQpICsgJEwuTXBQcmVjaXNvIHwgV2hlcmUtT2JqZWN0IHsgLW5vdCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkXykgfSB8IFNlbGVjdC1PYmplY3QgLVVuaXF1ZSkKICAgIGlmICgkZikgeyByZXR1cm4gImZhbHRhbSBhcnF1aXZvcyBkbyBtdWx0aXBsYXllcjogJCgkZiAtam9pbiAnLCAnKSIgfQogICAgJycKfQoKIyBGaWxhIGRlIHRlc3RlcyA9IG8gYWdlbnRlIGRvIGtpdCAobyBtZXNtbyBkbyBpbmljaWFyLmNtZCkuIFPDsyBleGlzdGUgbm8gbGF5b3V0IGtpdDsgbyBlc3RhZG8gdmVtIGRlCiMgIndvcmtlci5wczEgLUFnZW50ZSBlc3RhZG8iICh1bWEgbGluaGEgSlNPTiwgc2VtIHJlZGUpLiAkZW52OkxBVU5DSEVSX0VTVEFET19GSU5HSURPIChKU09OKSBzw7MgcGFyYSAtU2ltdWxhci90ZXN0ZXMuCmZ1bmN0aW9uIEdldC1Fc3RhZG9BZ2VudGUgewogICAgaWYgKCRlbnY6TEFVTkNIRVJfRVNUQURPX0ZJTkdJRE8pIHsgcmV0dXJuICgkZW52OkxBVU5DSEVSX0VTVEFET19GSU5HSURPIHwgQ29udmVydEZyb20tSnNvbikgfQogICAgIyBDYWRhIGNvbnN1bHRhIGFicmUgdW0gcG93ZXJzaGVsbCAofjAsNeKAkzEgcyk6IGd1YXJkYSBvIHJlc3VsdGFkbyBwb3IgMyBzIHBhcmEgYSBqYW5lbGEgbsOjbyB0cmF2YXIuCiAgICBpZiAoJHNjcmlwdDpFc3RhZG9DYWNoZSAtYW5kICgoR2V0LURhdGUpIC0gJHNjcmlwdDpFc3RhZG9DYWNoZUVtKS5Ub3RhbFNlY29uZHMgLWx0IDMpIHsgcmV0dXJuICRzY3JpcHQ6RXN0YWRvQ2FjaGUgfQogICAgJHIgPSAkbnVsbAogICAgdHJ5IHsKICAgICAgICAkc2FpZGEgPSAmIHBvd2Vyc2hlbGwuZXhlIC1Ob1Byb2ZpbGUgLUV4ZWN1dGlvblBvbGljeSBCeXBhc3MgLUZpbGUgJEwuV29ya2VyIC1BZ2VudGUgZXN0YWRvIDI+JG51bGwKICAgICAgICAkaiA9IEAoJHNhaWRhKSB8IFdoZXJlLU9iamVjdCB7ICIkXyIuVHJpbVN0YXJ0KCkuU3RhcnRzV2l0aCgneycpIH0gfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDEKICAgICAgICBpZiAoJGopIHsgJHIgPSAkaiB8IENvbnZlcnRGcm9tLUpzb24gfQogICAgfSBjYXRjaCB7fQogICAgJHNjcmlwdDpFc3RhZG9DYWNoZSA9ICRyOyAkc2NyaXB0OkVzdGFkb0NhY2hlRW0gPSBHZXQtRGF0ZQogICAgJHIKfQoKZnVuY3Rpb24gR2V0LUVzdGFkb0FqdWRhIHsKICAgICMgQWdlbnRlOiBkZXNsaWdhZG8gfCBsaWdhZG8gfCBzYWluZG8gKHRlcm1pbmEgYSBtZWRpw6fDo28gZSBzYWkpIHwgcGFyYW5kbyAocGFyYXItYWdvcmEgLyBwYXJhci5jbWQpLgogICAgIyBBY2FvID0gbyBxdWUgbyBib3TDo28gcHJpbmNpcGFsIGZhejogZW50cmFyICgtQWdlbnRlIGxpZ2FyKSwgc2FpciAoLUFnZW50ZSBkZXNsaWdhciksIGNvbnRpbnVhciAoLUFnZW50ZSBsaWdhciwgY2FuY2VsYSBhIHNhw61kYSksICcnIChlc3BlcmFyKS4KICAgICRlID0gW29yZGVyZWRdQHsgRGlzcG9uaXZlbCA9ICRmYWxzZTsgUG9ycXVlID0gJyc7IEFnZW50ZSA9ICcnOyBBY2FvID0gJyc7IFBvZGVQYXJhckFnb3JhID0gJGZhbHNlOyBNZWRpbmRvID0gJGZhbHNlOyBKb2dhbmRvID0gJGZhbHNlOyBDb25maWd1cmFkbyA9ICR0cnVlOyBUZXh0byA9ICcnOyBFcnJvID0gJycKICAgICAgICAgICAgICAgICAgICAgQ2xhc3NlID0gJyc7IE5vdm8gPSAkZmFsc2U7IEVzcGVyYSA9IDA7IFBhc3RhcyA9ICR0cnVlIH0KICAgIGlmICgkTC5UaXBvIC1uZSAna2l0JykgeyAkZS5Qb3JxdWUgPSAnbmVzdGUgUEMgbsOjbyBow6EgbyBraXQgZGUgdGVzdGVzIGluc3RhbGFkbyAoYXF1aSDDqSBvbmRlIGFzIG1lZGnDp8O1ZXMgc8OjbyBvcmdhbml6YWRhcyknOyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRlIH0KICAgIGlmICgtbm90ICRMLlRlbUFnZW50ZSkgeyAkZS5Qb3JxdWUgPSAnZXN0ZSBraXQgw6kgYW50aWdvIHBhcmEgbyBsYXVuY2hlcjsgYWJyYSBvIGluaWNpYXIuY21kIHVtYSB2ZXogcGFyYSBlbGUgc2UgYXR1YWxpemFyJzsgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF0kZSB9CiAgICAkYSA9IEdldC1Fc3RhZG9BZ2VudGUKICAgIGlmICgtbm90ICRhKSB7ICRlLlBvcnF1ZSA9ICduw6NvIGNvbnNlZ3VpIGxlciBvIGVzdGFkbyBkbyBraXQnOyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRlIH0KICAgICRlLkRpc3Bvbml2ZWwgPSAkdHJ1ZTsgJGUuQ29uZmlndXJhZG8gPSBbYm9vbF0kYS5jb25maWd1cmFkbzsgJGUuSm9nYW5kbyA9IFtib29sXSRhLmpvZ2FuZG8KICAgICRlLkFnZW50ZSA9IFtzdHJpbmddJGEuYWdlbnRlOyAkZS5NZWRpbmRvID0gJGEuc2l0dWFjYW8gLWVxICdtZWRpbmRvJwogICAgIyBLaXQgMTggKG1vZG8gYWJlcnRvKTogY2xhc3NlICcnID0gZXN0ZSBQQyBhaW5kYSBuw6NvIHBhcnRpY2lwYSAoc2VtIHRva2VuKSAtPiBvZmVyZWNlciAiUGFydGljaXBhciBzZW0gY29udml0ZSIuCiAgICAkZS5DbGFzc2UgPSBbc3RyaW5nXSRhLmNsYXNzZTsgJGUuTm92byA9ICRMLlRlbUFicmlyIC1hbmQgJGUuQ2xhc3NlIC1lcSAnJwogICAgdHJ5IHsgJGUuRXNwZXJhID0gW2ludF0kYS5lc3BlcmEgfSBjYXRjaCB7fQogICAgIyBLaXQgMTg6IHBhc3RhcyA9IGpvZ28gKGNvbSBvIGV4ZSkgZSB0cmFiYWxobyBvay4gU2VtIGVsYXMsICJQYXJ0aWNpcGFyIiBwZWRlIGEgcGFzdGEgZG8gam9nbyBhbnRlcyBkbyBhYnJpci4KICAgICRlLlBhc3RhcyA9IGlmICgkbnVsbCAtbmUgJGEucGFzdGFzKSB7IFtib29sXSRhLnBhc3RhcyB9IGVsc2UgeyAkZS5Db25maWd1cmFkbyB9CiAgICAkZS5BY2FvID0gc3dpdGNoICgkZS5BZ2VudGUpIHsgJ2Rlc2xpZ2FkbycgeyAnZW50cmFyJyB9ICdsaWdhZG8nIHsgJ3NhaXInIH0gJ3NhaW5kbycgeyAnY29udGludWFyJyB9IGRlZmF1bHQgeyAnJyB9IH0KICAgICRlLlBvZGVQYXJhckFnb3JhID0gJGUuQWdlbnRlIC1lcSAnc2FpbmRvJyAtb3IgKCRlLkFnZW50ZSAtZXEgJ2xpZ2FkbycgLWFuZCAkZS5NZWRpbmRvKQogICAgJGRldCA9IFtzdHJpbmddJGEuZGV0YWxoZQogICAgJGRlc2RlID0gJyc7IHRyeSB7IGlmICgkYS5kZXNkZSkgeyAkZGVzZGUgPSAoW2RhdGV0aW1lXSRhLmRlc2RlKS5Ub1N0cmluZygnSEg6bW0nKSB9IH0gY2F0Y2gge30KICAgICRlLlRleHRvID0gc3dpdGNoICgkZS5BZ2VudGUpIHsKICAgICAgICAncGFyYW5kbycgeyAnUGFyYW5kbzogZmVjaGFuZG8gbyBqb2dvIGUgc2FpbmRvIGRhIGZpbGEuLi4nIH0KICAgICAgICAnc2FpbmRvJyAgeyAiU2FpbmRvIGRhIGZpbGEgYW8gZmltIGRhIHRhcmVmYSBhdHVhbCQoaWYgKCRkZXQpIHsiOiAkZGV0In0pIiB9CiAgICAgICAgJ2xpZ2FkbycgIHsKICAgICAgICAgICAgc3dpdGNoICgkYS5zaXR1YWNhbykgewogICAgICAgICAgICAgICAgJ21lZGluZG8nICAgIHsgIlJvZGFuZG8gdGFyZWZhOiAkZGV0JChpZiAoJGRlc2RlKSB7IiAoZGVzZGUgJGRlc2RlKSJ9KSIgfQogICAgICAgICAgICAgICAgJ2VzcGVyYW5kbycgIHsgJ05hIGZpbGEsIGFndWFyZGFuZG8gdGFyZWZhJyB9CiAgICAgICAgICAgICAgICAncGF1c2FkbycgICAgeyBpZiAoJGUuSm9nYW5kbykgeyAnTmEgZmlsYSwgZW0gcGF1c2EgZW5xdWFudG8gdm9jw6ogam9nYScgfSBlbHNlIHsgIk5hIGZpbGEsIGVtIHBhdXNhJChpZiAoJGRldCkgeyI6ICRkZXQifSkiIH0gfQogICAgICAgICAgICAgICAgJ3ByZXBhcmFuZG8nIHsgIk5hIGZpbGEsIHByZXBhcmFuZG8kKGlmICgkZGV0KSB7IjogJGRldCJ9KSIgfQogICAgICAgICAgICAgICAgJ2VudmlhbmRvJyAgIHsgJ05hIGZpbGEsIGVudmlhbmRvIHJlc3VsdGFkb3MnIH0KICAgICAgICAgICAgICAgICdpbmljaWFuZG8nICB7ICJFbnRyYW5kbyBuYSBmaWxhJChpZiAoJGRldCkgeyI6ICRkZXQifSBlbHNlIHsnLi4uJ30pIiB9CiAgICAgICAgICAgICAgICAnbG90ZScgICAgICAgeyAnUm9kYW5kbyB1bSBsb3RlIGRlIHRlc3RlcycgfQogICAgICAgICAgICAgICAgJ2ZpbGEgZGUgZXNwZXJhJyB7ICJOYSBsaXN0YSBkZSBlc3BlcmEgcGFyYSBwYXJ0aWNpcGFyJChpZiAoJGUuRXNwZXJhIC1ndCAwKSB7IjogcG9zacOnw6NvICQoJGUuRXNwZXJhKSJ9IGVsc2VpZiAoJGRldCkgeyI6ICRkZXQifSkuIE8ga2l0IHRlbnRhIGRlIG5vdm8gc296aW5obyBhIGNhZGEgMzAgbWludXRvcy4iIH0KICAgICAgICAgICAgICAgIGRlZmF1bHQgICAgICB7ICJOYSBmaWxhJChpZiAoJGRldCkgeyI6ICRkZXQifSkiIH0KICAgICAgICAgICAgfQogICAgICAgIH0KICAgICAgICBkZWZhdWx0ICAgeyAnRm9yYSBkYSBmaWxhJyB9CiAgICB9CiAgICBpZiAoJGEuYWdlbnRlIC1lcSAnZGVzbGlnYWRvJyAtYW5kICRhLmVycm8pIHsgJGUuRXJybyA9IFtzdHJpbmddJGEuZXJybyB9CiAgICBbcHNjdXN0b21vYmplY3RdJGUKfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IHByZWZlcsOqbmNpYXMKZnVuY3Rpb24gUmVhZC1QcmVmcyB7CiAgICAkbyA9IFtvcmRlcmVkXUB7fTsgZm9yZWFjaCAoJGsgaW4gJFBhZHJhby5LZXlzKSB7ICRvWyRrXSA9ICRQYWRyYW9bJGtdIH0KICAgIHRyeSB7CiAgICAgICAgaWYgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJEwuUHJlZnMpIHsKICAgICAgICAgICAgJGogPSBHZXQtQ29udGVudCAtTGl0ZXJhbFBhdGggJEwuUHJlZnMgLVJhdyAtRW5jb2RpbmcgVVRGOCB8IENvbnZlcnRGcm9tLUpzb24KICAgICAgICAgICAgZm9yZWFjaCAoJGsgaW4gJFBhZHJhby5LZXlzKSB7IGlmICgkbnVsbCAtbmUgJGouJGsgLWFuZCAiJCgkai4kaykiIC1uZSAnJykgeyAkb1ska10gPSBbc3RyaW5nXSRqLiRrIH0gfQogICAgICAgIH0KICAgIH0gY2F0Y2gge30KICAgICRvCn0KZnVuY3Rpb24gU2F2ZS1QcmVmcygkbykgeyB0cnkgeyAoW3BzY3VzdG9tb2JqZWN0XSRvIHwgQ29udmVydFRvLUpzb24pIHwgU2V0LUNvbnRlbnQgLUxpdGVyYWxQYXRoICRMLlByZWZzIC1FbmNvZGluZyBVVEY4IH0gY2F0Y2gge30gfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IG9ww6fDtWVzIC0+IGNoYW1hZGEgKG1vZG8gam9nYXIvbXVsdGlwbGF5ZXIgbG9jYWwpCmZ1bmN0aW9uIFJlc29sdmUtT3Bjb2VzKCRlbnRyYWRhKSB7CiAgICAkbyA9IFtvcmRlcmVkXUB7fTsgZm9yZWFjaCAoJGsgaW4gJFBhZHJhby5LZXlzKSB7ICRvWyRrXSA9IFtzdHJpbmddJGVudHJhZGFbJGtdIH0KICAgICRzID0gR2V0LVN1cG9ydGU7ICRub3RhcyA9IEAoKQogICAgaWYgKFRlc3QtS2l0T3Bjb2VzKSB7CiAgICAgICAgIyBtZXNtYSB2YWxpZGHDp8OjbyBkbyBQQyBsb2NhbCwgbWFzIHBlbGEgbGlzdGEgZmVjaGFkYSBxdWUgbyB3b3JrZXIgYWNlaXRhOyB2ZXJzw6NvIGUgIkNow6NvIiBuw6NvIGV4aXN0ZW0gbm8ga2l0CiAgICAgICAgJGsgPSBHZXQtT3Bjb2VzS2l0OyAkby5CdWlsZCA9ICdqb2dhdmVsJzsgJG8uQ2hhbyA9ICcwJwogICAgICAgIGlmICgkby5Db25zb2xlIC1ub3RpbiBAKCRrLmFjZWl0YS5jb25zb2xlKSkgeyAkbm90YXMgKz0gIlNlcmllcyAkKCRvLkNvbnNvbGUpIG7Do28gZGlzcG9uw612ZWwgbmVzdGUgUEM6IFNlcmllcyAkKEAoJGsuYWNlaXRhLmNvbnNvbGUpWzBdKS4iOyAkby5Db25zb2xlID0gW3N0cmluZ11AKCRrLmFjZWl0YS5jb25zb2xlKVswXSB9CiAgICAgICAgaWYgKCRvLlJUIC1lcSAnMScgLWFuZCAtbm90ICRrLmFjZWl0YS5ydCkgeyAkbm90YXMgKz0gJ1JheSB0cmFjaW5nIG7Do28gZGlzcG9uw612ZWwgbmVzdGUgUEM6IGRlc2xpZ2Fkby4nOyAkby5SVCA9ICcwJyB9CiAgICAgICAgaWYgKCRvLlVwc2NhbGluZyAtbm90aW4gQCgkay5hY2VpdGEudXBzY2FsaW5nKSkgeyAkbm90YXMgKz0gIiQoaWYgKCRvLlVwc2NhbGluZyAtaW4gJ3F1YWxpdHknLCdiYWxhbmNlZCcsJ3BlcmZvcm1hbmNlJykgeyJETFNTIGRlc2xpZ2FkbzogJCgkcy5EbHNzUG9ycXVlKS4ifSBlbHNlIHsnTW9kbyBkZSBpbWFnZW0gbsOjbyBkaXNwb27DrXZlbDogZXNjYWxhIHByw7NwcmlhLid9KSI7ICRvLlVwc2NhbGluZyA9ICQoaWYgKCdwcm9wcmlhJyAtaW4gQCgkay5hY2VpdGEudXBzY2FsaW5nKSkgeyAncHJvcHJpYScgfSBlbHNlIHsgW3N0cmluZ11AKCRrLmFjZWl0YS51cHNjYWxpbmcpWzBdIH0pIH0KICAgICAgICAkZWhEbHNzID0gJG8uVXBzY2FsaW5nIC1pbiAncXVhbGl0eScsICdiYWxhbmNlZCcsICdwZXJmb3JtYW5jZScKICAgICAgICBpZiAoJG8uRkcgLWVxICcxJyAtYW5kICgtbm90ICRlaERsc3MgLW9yIC1ub3QgJHMuRmcpKSB7IGlmICgkcy5GZyAtYW5kIC1ub3QgJGVoRGxzcykgeyAkbm90YXMgKz0gJ0dlcmHDp8OjbyBkZSBxdWFkcm9zIHPDsyBmdW5jaW9uYSBjb20gRExTUyBsaWdhZG86IGRlc2xpZ2FkYS4nIH0gZWxzZWlmICgtbm90ICRzLkZnKSB7ICRub3RhcyArPSAiR2VyYcOnw6NvIGRlIHF1YWRyb3MgZGVzbGlnYWRhOiAkKCRzLkZnUG9ycXVlKS4iIH07ICRvLkZHID0gJzAnIH0KICAgICAgICBpZiAoJG8uRkdEZWJ1ZyAtZXEgJzEnIC1hbmQgLW5vdCAkay5hY2VpdGEuZmdkZWJ1ZykgeyAkby5GR0RlYnVnID0gJzAnIH0KICAgICAgICBpZiAoJG8uU29tIC1lcSAnMCcgLWFuZCAkay5hY2VpdGEuc29tIC1lcSAkZmFsc2UpIHsgJG8uU29tID0gJzEnIH0KICAgICAgICBpZiAoJG8uTW5rIC1lcSAnMScpIHsgJG1mID0gR2V0LU1ua0ZhbHRhOyBpZiAoJG1mKSB7ICRub3RhcyArPSAiTW91c2UgZSB0ZWNsYWRvIGRlc2xpZ2FkbzogJG1mLiI7ICRvLk1uayA9ICcwJyB9IH0KICAgICAgICByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XUB7IE9wY29lcyA9ICRvOyBOb3RhcyA9ICRub3RhczsgU3Vwb3J0ZSA9ICRzIH0KICAgIH0KICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XUB7IE9wY29lcyA9ICRvOyBOb3RhcyA9ICRub3RhczsgU3Vwb3J0ZSA9ICRzIH0gfQogICAgJGVoRGxzcyA9ICRvLlVwc2NhbGluZyAtaW4gJ3F1YWxpdHknLCdiYWxhbmNlZCcsJ3BlcmZvcm1hbmNlJwogICAgaWYgKCRlaERsc3MgLWFuZCAtbm90ICRzLkRsc3MpIHsgJG5vdGFzICs9ICJETFNTIGRlc2xpZ2FkbzogJCgkcy5EbHNzUG9ycXVlKS4iOyAkby5VcHNjYWxpbmcgPSAncHJvcHJpYSc7ICRlaERsc3MgPSAkZmFsc2UgfQogICAgaWYgKCRMLkV4ZVVuaWNvKSB7ICRvLkJ1aWxkID0gJ2pvZ2F2ZWwnIH0gICAjIHVtIGV4ZSBzw7M6IGFzIG9ww6fDtWVzIHZpcmFtIHPDsyB2YXJpw6F2ZWlzCiAgICBlbHNlIHsKICAgICAgICBpZiAoJGVoRGxzcykgeyAkby5CdWlsZCA9ICdkbHNzJyB9CiAgICAgICAgaWYgKCRvLkJ1aWxkIC1lcSAnZGxzcycgLWFuZCAtbm90ICRzY3JpcHQ6RGxzcykgeyAkbm90YXMgKz0gJ1ZlcnPDo28gY29tIERMU1MgbsOjbyBlbmNvbnRyYWRhOiB1c2FuZG8gYSBqb2fDoXZlbC4nOyAkby5CdWlsZCA9ICdqb2dhdmVsJyB9CiAgICB9CiAgICBpZiAoJG8uRkcgLWVxICcxJyAtYW5kIC1ub3QgJGVoRGxzcykgeyBpZiAoJHMuRGxzcykgeyAkbm90YXMgKz0gJ0dlcmHDp8OjbyBkZSBxdWFkcm9zIHPDsyBmdW5jaW9uYSBjb20gRExTUyBsaWdhZG86IGRlc2xpZ2FkYS4nIH07ICRvLkZHID0gJzAnIH0KICAgIGlmICgkby5GRyAtZXEgJzEnIC1hbmQgLW5vdCAkcy5GZykgeyAkbm90YXMgKz0gIkdlcmHDp8OjbyBkZSBxdWFkcm9zIGRlc2xpZ2FkYTogJCgkcy5GZ1BvcnF1ZSkuIjsgJG8uRkcgPSAnMCcgfQogICAgaWYgKCRvLkNoYW8gLWVxICcxJyAtYW5kICgkby5CdWlsZCAtbmUgJ2Rsc3MnIC1vciAkTC5FeGVVbmljbykpIHsgJG8uQ2hhbyA9ICcwJyB9ICAgIyBjb20gZXhlIMO6bmljbyBvIHRldG8gZG8gcmVtYXAgw6kgcGFkcsOjbyBkYSByZWNlaXRhCiAgICBpZiAoJG8uQ2hhbyAtZXEgJzEnKSB7ICRub3RhcyArPSAnQ2jDo28gYWx0ZXJuYXRpdm8gw6kgRVhQRVJJTUVOVEFMOiByaXNjbyBtZWRpZG8gZGUgcGVyZGVyIGEgcGxhY2EgbmEgZW50cmFkYSBkbyBtdW5kbyBlIGRlY2FscXVlcyBwaXNjYW5kby4nIH0KICAgIGlmICgkby5NbmsgLWVxICcxJykgeyAkbWYgPSBHZXQtTW5rRmFsdGE7IGlmICgkbWYpIHsgJG5vdGFzICs9ICJNb3VzZSBlIHRlY2xhZG8gZGVzbGlnYWRvOiAkbWYuIjsgJG8uTW5rID0gJzAnIH0gfQogICAgW3BzY3VzdG9tb2JqZWN0XUB7IE9wY29lcyA9ICRvOyBOb3RhcyA9ICRub3RhczsgU3Vwb3J0ZSA9ICRzIH0KfQoKZnVuY3Rpb24gR2V0LUNoYW1hZGEoJG8pIHsKICAgICMgUmVjZWl0YSBkYSB6MzIgKGlndWFsIGVtIGpvZ2FyLXozMi9kMi9kNCksIHNlbSBhcyBjaGF2ZXMgZGUgdXBzY2FsaW5nLCBxdWUgZGVwZW5kZW0gZGEgZXNjb2xoYS4KICAgICR6ID0gQHsgVklDVE9SWV9DQUNIRV9ESVI9JEwuQ2FjaGVEaXI7IFZJQ1RPUllfREFUQV9ESVI9JEwuRGF0YURpcgogICAgICAgICAgICBWSUNUT1JZX1RFWFRVUkVfTk9fV0FJVD0nMCc7IFZJQ1RPUllfUkVMQVk9JzInOyBWSUNUT1JZX1dJREVfQkFDSz0nMSc7IFZJQ1RPUllfQ0FSRF9SRUhBU0hfUlVOUz0nMSc7IFZJQ1RPUllfSk9JTl9DT1BJRVM9JzEnCiAgICAgICAgICAgIFZJQ1RPUllfSU5ESVJFQ1RfV0lORE9XPScxJzsgVklDVE9SWV9SRUxBWV9DT1BZPScxJzsgVklDVE9SWV9DQVJEX1NURVBTPScxJzsgVklDVE9SWV9JTkRJUkVDVF9CQVRDSD0nMic7IFZJQ1RPUllfTUFQX1RIUkVBRFM9JzEnCiAgICAgICAgICAgIFZJQ1RPUllfVElUTEVfUFJJT1JJVElFUz0nMCc7IFZJQ1RPUllfQ0FSRF9BV0FLRT0nMSc7IFZJQ1RPUllfU0hPV19BRlRFUj0nMSc7IFZJQ1RPUllfQU1CSUVOVD0nMC44JzsgVklDVE9SWV9EM0QxMl9EUkVEPSdsaWdodCcKICAgICAgICAgICAgVklDVE9SWV9TS0lQX1BJUEVMSU5FUz0ncnRfb2ZmJzsgVklDVE9SWV9USElOPScxJzsgVklDVE9SWV9KT0lOX1BBUlRTPSc4JzsgVklDVE9SWV9VUExPQURfQUhFQUQ9JzEnOyBWSUNUT1JZX1BJUEVMSU5FX1dBSVRfTVM9JzEwMDAwJwogICAgICAgICAgICBWSUNUT1JZX0RZTkFNSUNfU0xPVFM9JzUyNDI4OCc7IFZJQ1RPUllfQlZIX01JU1M9JzEnCiAgICAgICAgICAgIFZJQ1RPUllfQ0FSRF9CVUZGRVJTX01JTl9LQj0nNjQnOyBWSUNUT1JZX0NBUkRfQlVGRkVSU19NQj0nMTUzNic7IFZJQ1RPUllfQ09NUE9TRT0nMSc7IFZJQ1RPUllfVklFV19CWVRFUz0nMCcKICAgICAgICAgICAgVklDVE9SWV9FQVJMWV9UQUJMRVM9JzE2JzsgVklDVE9SWV9TVUJNSVRfRlJBTUVTPScyJzsgVklDVE9SWV9QSVBFTElORV9CT09LPScxJzsgVklDVE9SWV9GSUxMX0ZPUldBUkQ9JzEnOyBWSUNUT1JZX0NBUkRfU1RFUFNfTEVBUk49JzAnOyBWSUNUT1JZX1BMQUNFRF9PUkRFUj0nMSc7IFZJQ1RPUllfUE9SVF9ERVNDUklQVE9SUz0nMSc7IFZJQ1RPUllfUE9SVF9HVUFSRD0nMSc7IFZJQ1RPUllfUE9SVF9KT1VSTkFMPScxJzsgVklDVE9SWV9CQUtFX1NPVVJDRVM9JzEnOyBWSUNUT1JZX1NLSVBfV0NfQkFDSz0nMSc7IFZJQ1RPUllfQU1CSUVOVF9TUEVDVUxBUj0nMC41JyB9CiAgICBzd2l0Y2ggKCRvLlVwc2NhbGluZykgewogICAgICAgICdwcm9wcmlhJyB7ICR6LlZJQ1RPUllfT1dOX1VQU0NBTEVSID0gJzEnOyAkei5WSUNUT1JZX1JFTkRFUl9TQ0FMRSA9ICcwLjY2NjcnIH0gICAjIHozMiAvIGQqIC1TZW1EbHNzCiAgICAgICAgJ2NoZWlhJyAgIHsgJHouVklDVE9SWV9PV05fVVBTQ0FMRVIgPSAnMScgfSAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICMgejMyIC1SZXNvbHVjYW9DaGVpYQogICAgICAgIGRlZmF1bHQgICB7ICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAjIGQqIC1Nb2RvIDx4PiBbLUdlcmFyUXVhZHJvc10KICAgICAgICAgICAgJHouVklDVE9SWV9TVFJFQU1MSU5FX0RJUiA9ICRMLlN0cmVhbWxpbmU7ICR6LlZJQ1RPUllfRExTUyA9ICRvLlVwc2NhbGluZwogICAgICAgICAgICBpZiAoJG8uRkcgLWVxICcxJykgewogICAgICAgICAgICAgICAgJHouVklDVE9SWV9GUkFNRUdFTiA9ICcxJwogICAgICAgICAgICAgICAgaWYgKFRlc3QtRXhlRnNyKSB7ICR6LlZJQ1RPUllfRlNSX0ZSQU1FR0VOID0gJzEnOyAkei5WSUNUT1JZX0ZJREVMSVRZRlhfRElSID0gJEwuRmlkZWxpdHlGWCB9CiAgICAgICAgICAgICAgICBpZiAoJG8uRkdEZWJ1ZyAtZXEgJzAnKSB7ICR6LlZJQ1RPUllfRkdfREVCVUcgPSAnMCcgfSAgICMgbGlnYWRvIHNvemluaG8gbmFzIGJ1aWxkcyBkaWFnCiAgICAgICAgICAgIH0KICAgICAgICB9CiAgICB9CiAgICBpZiAoJEwuRXhlVW5pY28pIHsgZm9yZWFjaCAoJGsgaW4gJEwuVW5pY29WYXJzLktleXMpIHsgJHpbJGtdID0gJEwuVW5pY29WYXJzWyRrXSB9IH0gICAjIG8gcXVlIGEgcmVjZWl0YSBkbyBleGUgw7puaWNvIHNvbWEgw6AgZGEgejMyCiAgICBpZiAoJG8uUlQgLWVxICcxJykgICB7ICR6LlZJQ1RPUllfU0tJUF9QSVBFTElORVMgPSAnbm9uZScgfSAgICMgc2VtIG8gY29ydGUgZG9zIHNoYWRlcnMgZGUgcmF5IHRyYWNpbmcKICAgIGlmICgkby5DaGFvIC1lcSAnMScpIHsgJHouVklDVE9SWV9SRU1BUF9TWU5DID0gJzAnIH0gICAgICAgICAgIyBkKiAtU2VtUmVtYXBTeW5jCiAgICBpZiAoJEwuRXhlVW5pY28pIHsgJGV4ZSA9ICRMLkV4ZVVuaWNvOyAkbmIgPSAkTC5Ob21lVW5pY28gfQogICAgZWxzZWlmICgkby5CdWlsZCAtZXEgJ2Rsc3MnKSB7ICRleGUgPSAkc2NyaXB0OkRsc3MuRXhlOyAkbmIgPSAkc2NyaXB0OkRsc3MuTm9tZSB9CiAgICBlbHNlIHsgJGV4ZSA9ICRMLkV4ZUpvZ2F2ZWw7ICRuYiA9ICRMLk5vbWVKb2dhdmVsIH0KICAgIGlmICgkby5NbmsgLWVxICcxJykgeyAkei5WSUNUT1JZX01OS19CSU5ESU5HUyA9IEdldC1NbmtJbmlQYXJhICRleGUgfSAgICMgam9nYXItbW5rOiB0ZWNsYXMgZG8gYXJxdWl2bzsgY3Vyc29yIHByZXNvLCBBbHQtVGFiIHNvbHRhCiAgICBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICBFeGUgPSAkZXhlOyBCdWlsZCA9ICRuYgogICAgICAgIENvbnNvbGUgPSAkKGlmICgkby5Db25zb2xlIC1lcSAnWCcpIHsgJ3Nlcmllcy14JyB9IGVsc2UgeyAnc2VyaWVzLXMnIH0pOyBDb21Tb20gPSAoJG8uU29tIC1lcSAnMScpOyBFeHRyYSA9ICR6CiAgICB9Cn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBwcmVwYXJhciBvIGpvZ28gKFBDIGxvY2FsOyBubyBraXQgc2Vyw6EgbyAtUHJlcGFyYXJKb2dvIGRvIHdvcmtlcikKIyAxKSAidmljdG9yeSBzaGFkZXJzIDxqb2dvPiI6IHRyYWR1eiB0b2RvcyBvcyBzaGFkZXJzIHBhcmEgbyBjYWNoZSAodW5zIDIgbWluOyB1bWEgdmV6IHBvciB2ZXJzw6NvIGRvIHRyYWR1dG9yKS4KIyAyKSAidmljdG9yeSB3YXJtIC0tdXNlZCI6IGNyaWEgb3MgcGlwZWxpbmVzIHF1ZSBwYXJ0aWRhcyBhbnRlcmlvcmVzIHVzYXJhbSDigJQgc8OzIHF1YW5kbyBvIGNhY2hlIHRlbSBoaXN0w7NyaWNvCiMgICAgKHBpcGVsaW5lc1xrbm93bi1waXBlbGluZXMuYmluKS4gTmFkYSBkZSBsaXN0YSBkaXN0cmlidcOtZGE6IHByw6ktcG9wdWxhciBhIHBhcnRpciBkZSBsaXN0YSBwaW9yb3UgbyBwaW9yIHF1YWRyby4KIyBQYXVzYXIgPSBlbmNlcnJhciBvIHByb2Nlc3NvIChlIG9zIGZpbGhvcyk7IGNvbnRpbnVhciA9IHJvZGFyIGRlIG5vdm86IG8gY2FjaGUgZSBvIHdhcm0tZG9uZS50eHQgcHVsYW0gbyBxdWUgasOhIGZvaSBmZWl0by4KIyBBIG1hcmNhICJwcmVwYXJhZG8iIMOpIHBvciBTSEEtMjU2IGRvIGV4ZSwgZW0gcHJlcGFyYWRvLmpzb24gYW8gbGFkbyBkbyBsYXVuY2hlcjogZXhlIG5vdm8gPT4gcHJlcGFyYXIgZGUgbm92by4KJEFycVByZXBhcmFkbyA9IEpvaW4tUGF0aCAkUGFzdGEgJ3ByZXBhcmFkby5qc29uJwpmdW5jdGlvbiBHZXQtU2hhRXhlKFtzdHJpbmddJGV4ZSkgewogICAgaWYgKC1ub3QgJGV4ZSAtb3IgLW5vdCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkZXhlKSkgeyByZXR1cm4gJycgfQogICAgJGkgPSBHZXQtSXRlbSAtTGl0ZXJhbFBhdGggJGV4ZTsgJGsgPSAiJGV4ZXwkKCRpLkxlbmd0aCl8JCgkaS5MYXN0V3JpdGVUaW1lVXRjLlRpY2tzKSIKICAgIGlmICgtbm90ICRzY3JpcHQ6U2hhQ2FjaGUpIHsgJHNjcmlwdDpTaGFDYWNoZSA9IEB7fSB9CiAgICBpZiAoLW5vdCAkc2NyaXB0OlNoYUNhY2hlLkNvbnRhaW5zS2V5KCRrKSkgeyAkc2NyaXB0OlNoYUNhY2hlWyRrXSA9IChHZXQtRmlsZUhhc2ggLUxpdGVyYWxQYXRoICRleGUgLUFsZ29yaXRobSBTSEEyNTYpLkhhc2guVG9Mb3dlcigpIH0KICAgICRzY3JpcHQ6U2hhQ2FjaGVbJGtdCn0KZnVuY3Rpb24gUmVhZC1QcmVwYXJhZG8gewogICAgdHJ5IHsgaWYgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJEFycVByZXBhcmFkbykgeyAkcCA9IEdldC1Db250ZW50IC1MaXRlcmFsUGF0aCAkQXJxUHJlcGFyYWRvIC1SYXcgLUVuY29kaW5nIFVURjggfCBDb252ZXJ0RnJvbS1Kc29uOyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XUB7IGZlaXRvcyA9IEAoJHAuZmVpdG9zIHwgV2hlcmUtT2JqZWN0IHsgJF8gfSk7IHJlY3VzYWRvID0gQCgkcC5yZWN1c2FkbyB8IFdoZXJlLU9iamVjdCB7ICRfIH0pOyB1bHRpbW8gPSAkcC51bHRpbW8gfSB9IH0gY2F0Y2gge30KICAgIFtwc2N1c3RvbW9iamVjdF1AeyBmZWl0b3MgPSBAKCk7IHJlY3VzYWRvID0gQCgpOyB1bHRpbW8gPSAkbnVsbCB9Cn0KZnVuY3Rpb24gU2F2ZS1QcmVwYXJhZG8oJHApIHsgdHJ5IHsgKFtwc2N1c3RvbW9iamVjdF1AeyBmZWl0b3MgPSBAKCRwLmZlaXRvcyk7IHJlY3VzYWRvID0gQCgkcC5yZWN1c2Fkbyk7IHVsdGltbyA9ICRwLnVsdGltbyB9IHwgQ29udmVydFRvLUpzb24gLURlcHRoIDUpIHwgU2V0LUNvbnRlbnQgLUxpdGVyYWxQYXRoICRBcnFQcmVwYXJhZG8gLUVuY29kaW5nIFVURjggfSBjYXRjaCB7fSB9CiMgUEMgbG9jYWwsIGFvIGFicmlyOiBvIGV4ZSDDum5pY28gKG91IG8gam9nw6F2ZWwpIG11ZG91IGRlIGhhc2ggZGVzZGUgYSDDumx0aW1hIGFiZXJ0dXJhPyBHdWFyZGEgbyBkZSBhZ29yYSBwYXJhIGEgcHLDs3hpbWEuCmZ1bmN0aW9uIFRlc3QtRXhlTXVkb3VEZXNkZVVsdGltYShbc3dpdGNoXSRTb0xlcikgewogICAgaWYgKCRMLlRpcG8gLW5lICdsb2NhbCcpIHsgcmV0dXJuICRmYWxzZSB9CiAgICAkZXhlID0gaWYgKCRMLkV4ZVVuaWNvKSB7ICRMLkV4ZVVuaWNvIH0gZWxzZSB7ICRMLkV4ZUpvZ2F2ZWwgfTsgJHNoYSA9IEdldC1TaGFFeGUgJGV4ZTsgaWYgKC1ub3QgJHNoYSkgeyByZXR1cm4gJGZhbHNlIH0KICAgICRwID0gUmVhZC1QcmVwYXJhZG87ICR1ID0gJHAudWx0aW1vCiAgICAkbXVkb3UgPSBbYm9vbF0oJHUgLWFuZCAkdS5leGUgLWVxICRleGUgLWFuZCAkdS5zaGEgLWFuZCAkdS5zaGEgLW5lICRzaGEpCiAgICBpZiAoLW5vdCAkU29MZXIgLWFuZCAoLW5vdCAkdSAtb3IgJHUuc2hhIC1uZSAkc2hhIC1vciAkdS5leGUgLW5lICRleGUpKSB7ICRwLnVsdGltbyA9IFtwc2N1c3RvbW9iamVjdF1AeyBleGUgPSAkZXhlOyBzaGEgPSAkc2hhOyBxdWFuZG8gPSAoR2V0LURhdGUgLUZvcm1hdCBzKSB9OyBTYXZlLVByZXBhcmFkbyAkcCB9CiAgICAkbXVkb3UKfQojIEtpdCAyMDogIndvcmtlci5wczEgLVByZXBhcmFySm9nbyBlc3RhZG8iICh1bWEgbGluaGEgSlNPTiwgc2VtIHJlZGUpLiAkZW52OkxBVU5DSEVSX1BSRVBBUk9fRklOR0lETyAoSlNPTikgc8OzIHBhcmEgdGVzdGVzLgpmdW5jdGlvbiBHZXQtRXN0YWRvUHJlcGFyb0tpdChbc3dpdGNoXSRBZ29yYSkgewogICAgaWYgKCRlbnY6TEFVTkNIRVJfUFJFUEFST19GSU5HSURPKSB7IHJldHVybiAoJGVudjpMQVVOQ0hFUl9QUkVQQVJPX0ZJTkdJRE8gfCBDb252ZXJ0RnJvbS1Kc29uKSB9CiAgICBpZiAoLW5vdCAkQWdvcmEgLWFuZCAkc2NyaXB0OlByZXBLaXRDYWNoZSAtYW5kICgoR2V0LURhdGUpIC0gJHNjcmlwdDpQcmVwS2l0RW0pLlRvdGFsU2Vjb25kcyAtbHQgMikgeyByZXR1cm4gJHNjcmlwdDpQcmVwS2l0Q2FjaGUgfQogICAgJHIgPSAkbnVsbAogICAgdHJ5IHsgJHMgPSAmIHBvd2Vyc2hlbGwuZXhlIC1Ob1Byb2ZpbGUgLUV4ZWN1dGlvblBvbGljeSBCeXBhc3MgLUZpbGUgJEwuV29ya2VyIC1QcmVwYXJhckpvZ28gZXN0YWRvIDI+JG51bGwKICAgICAgICAgICRqID0gQCgkcykgfCBXaGVyZS1PYmplY3QgeyAiJF8iLlRyaW1TdGFydCgpLlN0YXJ0c1dpdGgoJ3snKSB9IHwgU2VsZWN0LU9iamVjdCAtTGFzdCAxOyBpZiAoJGopIHsgJHIgPSAkaiB8IENvbnZlcnRGcm9tLUpzb24gfSB9IGNhdGNoIHt9CiAgICAkc2NyaXB0OlByZXBLaXRDYWNoZSA9ICRyOyAkc2NyaXB0OlByZXBLaXRFbSA9IEdldC1EYXRlOyAkcgp9CiMgRXN0YWRvIGRvIHByZXBhcm8gcGFyYSB1bSBleGU6IEZlaXRvIChyZWdpc3RybykgfCBNdWRvdSAoYSBtZXNtYSB2ZXJzw6NvIGRlIG5vbWUgasOhIGZvaSBwcmVwYXJhZGEgY29tIG91dHJvIGV4ZSkgfCBIaXN0b3JpY28uCiMgTm8ga2l0LCBvIGV4ZSwgbyBjYWNoZSBlIGFzIGV0YXBhcyBzw6NvIGRvIHdvcmtlcjogdHVkbyB2ZW0gZG8gLVByZXBhcmFySm9nbyBlc3RhZG8gKEtpdCA9IG8gSlNPTikuCmZ1bmN0aW9uIEdldC1QcmVwYXJvKFtzdHJpbmddJGV4ZSwgW3N0cmluZ10kbm9tZSwgW3N3aXRjaF0kQWdvcmEpIHsKICAgICRlID0gW29yZGVyZWRdQHsgRXhlID0gJGV4ZTsgTm9tZSA9ICRub21lOyBTaGEgPSAnJzsgRmVpdG8gPSAkbnVsbDsgTXVkb3UgPSAkZmFsc2U7IEhpc3RvcmljbyA9ICRmYWxzZTsgVG90YWxTaGFkZXJzID0gMjU4MDA7IFBvZGUgPSAkdHJ1ZTsgUG9ycXVlID0gJyc7IFJlY3VzYWRvID0gJGZhbHNlOyBLaXQgPSAkbnVsbCB9CiAgICBpZiAoJEwuVGlwbyAtbmUgJ2xvY2FsJykgewogICAgICAgIGlmICgtbm90ICRMLlRlbVByZXBhcmFyKSB7ICRlLlBvZGUgPSAkZmFsc2U7ICRlLlBvcnF1ZSA9ICdlc3RlIGtpdCBhaW5kYSBuw6NvIHByZXBhcmEgbyBqb2dvIHBlbG8gbGF1bmNoZXIgKGNoZWdhIG5vIGtpdCAyMCknOyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRlIH0KICAgICAgICAkayA9IEdldC1Fc3RhZG9QcmVwYXJvS2l0IC1BZ29yYTokQWdvcmEKICAgICAgICBpZiAoLW5vdCAkaykgeyAkZS5Qb2RlID0gJGZhbHNlOyAkZS5Qb3JxdWUgPSAnbsOjbyBjb25zZWd1aSBsZXIgbyBlc3RhZG8gZG8gcHJlcGFybyBubyBraXQnOyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRlIH0KICAgICAgICAkZS5LaXQgPSAkazsgJGUuUG9kZSA9IFtib29sXSRrLmRpc3Bvbml2ZWw7ICRlLlBvcnF1ZSA9IFtzdHJpbmddJGsucG9ycXVlOyAkZS5Ob21lID0gW3N0cmluZ10kay5ub21lOyAkZS5TaGEgPSBbc3RyaW5nXSRrLmV4ZV9zaGEKICAgICAgICBpZiAoJGsucHJlcGFyYWRvKSB7ICRlLkZlaXRvID0gW3BzY3VzdG9tb2JqZWN0XUB7IHF1YW5kbyA9IFtzdHJpbmddJGsucXVhbmRvIH0gfQogICAgICAgICRlLk11ZG91ID0gW2Jvb2xdJGsubXVkb3U7ICRlLkhpc3RvcmljbyA9IFtib29sXSRrLmhpc3RvcmljbzsgJGUuUmVjdXNhZG8gPSAkdHJ1ZSAgICMgbm8ga2l0IG7Do28gcGVyZ3VudGE6IG8gLUpvZ2FyIGrDoSBwcsOpLWNhcnJlZ2EKICAgICAgICByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRlCiAgICB9CiAgICAkZS5TaGEgPSBHZXQtU2hhRXhlICRleGUKICAgIGlmICgtbm90ICRlLlNoYSkgeyAkZS5Qb2RlID0gJGZhbHNlOyAkZS5Qb3JxdWUgPSAibsOjbyBhY2hlaSBvIGpvZ28gZW0gJGV4ZSIgfQogICAgZWxzZWlmICgtbm90ICRMLkdhbWVEaXIgLW9yIC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJEwuR2FtZURpcikpIHsgJGUuUG9kZSA9ICRmYWxzZTsgJGUuUG9ycXVlID0gJ2ZhbHRhIGEgcGFzdGEgZG8gam9nbyAoR2FtZURpciBubyBsYXVuY2hlci5sb2NhbC5qc29uKScgfQogICAgJHAgPSBSZWFkLVByZXBhcmFkbwogICAgJGUuRmVpdG8gPSAkcC5mZWl0b3MgfCBXaGVyZS1PYmplY3QgeyAkXy5zaGEgLWVxICRlLlNoYSAtYW5kICRfLmNhY2hlIC1lcSAkTC5DYWNoZURpciB9IHwgU2VsZWN0LU9iamVjdCAtTGFzdCAxCiAgICAkZS5NdWRvdSA9ICgtbm90ICRlLkZlaXRvKSAtYW5kIFtib29sXSgkcC5mZWl0b3MgfCBXaGVyZS1PYmplY3QgeyAkXy5ub21lIC1lcSAkbm9tZSAtYW5kICRfLmNhY2hlIC1lcSAkTC5DYWNoZURpciB9KQogICAgJHQgPSAkcC5mZWl0b3MgfCBXaGVyZS1PYmplY3QgeyBbaW50XSRfLnNoYWRlcnMgLWd0IDAgfSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMTsgaWYgKCR0KSB7ICRlLlRvdGFsU2hhZGVycyA9IFtpbnRdJHQuc2hhZGVycyB9CiAgICAkZS5IaXN0b3JpY28gPSBUZXN0LVBhdGggLUxpdGVyYWxQYXRoIChKb2luLVBhdGggJEwuQ2FjaGVEaXIgJ3BpcGVsaW5lc1xrbm93bi1waXBlbGluZXMuYmluJykKICAgICRlLlJlY3VzYWRvID0gJGUuU2hhIC1hbmQgKEAoJHAucmVjdXNhZG8pIC1jb250YWlucyAkZS5TaGEpCiAgICBbcHNjdXN0b21vYmplY3RdJGUKfQpmdW5jdGlvbiBHZXQtVGV4dG9QcmVwYXJvKCRlKSB7CiAgICBpZiAoLW5vdCAkZS5Qb2RlKSB7IHJldHVybiAiUHJlcGFyYXIgbyBqb2dvOiBpbmRpc3BvbsOtdmVsICgkKCRlLlBvcnF1ZSkpLiIgfQogICAgaWYgKCRlLktpdCAtYW5kICRlLktpdC5yb2RhbmRvKSB7IHJldHVybiAiUHJlcGFyYW5kbyBvIGpvZ28gKCQoJGUuTm9tZSkpOiAkKGlmICgkZS5LaXQuZXRhcGEgLWVxICd3YXJtJykgeydhcXVlY2VuZG8gcGlwZWxpbmVzJ30gZWxzZSB7J3RyYWR1emluZG8gc2hhZGVycyd9KSAkKCRlLktpdC5mZWl0b3MpIGRlICQoJGUuS2l0LnRvdGFsKS4iIH0KICAgIGlmICgkZS5GZWl0bykgeyAkcSA9ICcnOyB0cnkgeyBpZiAoJGUuRmVpdG8ucXVhbmRvKSB7ICRxID0gIiBlbSAkKChbZGF0ZXRpbWVdJGUuRmVpdG8ucXVhbmRvKS5Ub1N0cmluZygnZGQvTU0gSEg6bW0nKSkiIH0gfSBjYXRjaCB7fTsgcmV0dXJuICJKb2dvIHByZXBhcmFkbyBwYXJhIGVzdGEgdmVyc8OjbyAoJCgkZS5Ob21lKSkkcS4iIH0KICAgIGlmICgkZS5NdWRvdSAtb3IgKCRzY3JpcHQ6RXhlTXVkb3UgLWFuZCAkTC5UaXBvIC1lcSAnbG9jYWwnKSkgeyByZXR1cm4gIkEgdmVyc8OjbyBkbyBqb2dvICgkKCRlLk5vbWUpKSBtdWRvdSQoaWYgKCRzY3JpcHQ6RXhlTXVkb3UpIHsnIGRlc2RlIGEgw7psdGltYSBhYmVydHVyYSd9IGVsc2UgeycgZGVzZGUgYSDDumx0aW1hIHByZXBhcmHDp8Ojbyd9KTogcHJlcGFyZSBkZSBub3ZvIHBhcmEgZXZpdGFyIHRyYXZhZGFzLiIgfQogICAgIkpvZ28gbsOjbyBwcmVwYXJhZG8gKCQoJGUuTm9tZSkpOiBhIHByaW1laXJhIHBhcnRpZGEgcG9kZSB0cmF2YXIgZW5xdWFudG8gY29tcGlsYS4gUHJlcGFyZSBhbnRlcyAodW5zIG1pbnV0b3MpLiIKfQpmdW5jdGlvbiBBZGQtUHJlcGFyYWRvKCRlLCAkcmVzKSB7CiAgICAkcCA9IFJlYWQtUHJlcGFyYWRvCiAgICAkcC5mZWl0b3MgPSBAKCRwLmZlaXRvcyB8IFdoZXJlLU9iamVjdCB7IC1ub3QgKCRfLnNoYSAtZXEgJGUuU2hhIC1hbmQgJF8uY2FjaGUgLWVxICRMLkNhY2hlRGlyKSB9KQogICAgJHAuZmVpdG9zICs9IFtwc2N1c3RvbW9iamVjdF1AeyBzaGEgPSAkZS5TaGE7IGV4ZSA9ICRlLkV4ZTsgbm9tZSA9ICRlLk5vbWU7IGNhY2hlID0gJEwuQ2FjaGVEaXI7IHF1YW5kbyA9IChHZXQtRGF0ZSAtRm9ybWF0IHMpCiAgICAgICAgc2hhZGVycyA9IFtpbnRdJHJlcy5zaGFkZXJzLkZlaXRvczsgc2hhZGVyc19zID0gW2ludF0kcmVzLnNoYWRlcnMuU2VnOyB3YXJtID0gJChpZiAoJHJlcy53YXJtKSB7IFtpbnRdJHJlcy53YXJtLkZlaXRvcyB9IGVsc2UgeyAwIH0pOyB3YXJtX3MgPSAkKGlmICgkcmVzLndhcm0pIHsgW2ludF0kcmVzLndhcm0uU2VnIH0gZWxzZSB7IDAgfSkgfQogICAgJHAuZmVpdG9zID0gQCgkcC5mZWl0b3MgfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDMwKTsgU2F2ZS1QcmVwYXJhZG8gJHAKfQpmdW5jdGlvbiBBZGQtUmVjdXNhZG8oJGUpIHsgaWYgKC1ub3QgJGUuU2hhKSB7IHJldHVybiB9OyAkcCA9IFJlYWQtUHJlcGFyYWRvOyBpZiAoQCgkcC5yZWN1c2FkbykgLW5vdGNvbnRhaW5zICRlLlNoYSkgeyAkcC5yZWN1c2FkbyA9IEAoQCgkcC5yZWN1c2FkbykgKyAkZS5TaGEgfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDMwKTsgU2F2ZS1QcmVwYXJhZG8gJHAgfSB9CmZ1bmN0aW9uIEdldC1QbGFub1ByZXBhcm8oJGUpIHsgaWYgKCRlLkhpc3RvcmljbykgeyBAKCdzaGFkZXJzJywgJ3dhcm0nKSB9IGVsc2UgeyBAKCdzaGFkZXJzJykgfSB9CmZ1bmN0aW9uIEdldC1BcmdzRXRhcGEoW3N0cmluZ10kZXRhcGEpIHsKICAgIGlmICgkZXRhcGEgLWVxICdzaGFkZXJzJykgeyByZXR1cm4gQCgnc2hhZGVycycsICJgIiQoJEwuR2FtZURpcilgIiIpIH0KICAgICRhID0gQCgnd2FybScsICctLXVzZWQnKTsgaWYgKCRMaW1pdGVXYXJtIC1ndCAwKSB7ICRhICs9IEAoJy0tbGltaXQnLCAiJExpbWl0ZVdhcm0iKSB9OyAkYQp9CiMgQW1iaWVudGUgbGltcG86IHPDsyBWSUNUT1JZX0NBQ0hFX0RJUiBlIFZJQ1RPUllfR0FNRV9ESVIsIG5hZGEgaGVyZGFkby4gUHJpb3JpZGFkZSBhYmFpeG8gZG8gbm9ybWFsIChvcyBmaWxob3MgaGVyZGFtKS4KZnVuY3Rpb24gU3RhcnQtRXRhcGEoJGUsIFtzdHJpbmddJGV0YXBhKSB7CiAgICAkYmFzZSA9IEpvaW4tUGF0aCAkZW52OlRFTVAgImxhdW5jaGVyLXByZXBhcm8tJGV0YXBhIjsgUmVtb3ZlLUl0ZW0gIiRiYXNlLm91dCIsICIkYmFzZS5lcnIiIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICBHZXQtQ2hpbGRJdGVtIGVudjpWSUNUT1JZXyogLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfCBGb3JFYWNoLU9iamVjdCB7IFJlbW92ZS1JdGVtICJlbnY6JCgkXy5OYW1lKSIgfQogICAgJGVudjpWSUNUT1JZX0NBQ0hFX0RJUiA9ICRMLkNhY2hlRGlyOyAkZW52OlZJQ1RPUllfR0FNRV9ESVIgPSAkTC5HYW1lRGlyCiAgICB0cnkgeyAkcCA9IFN0YXJ0LVByb2Nlc3MgLUZpbGVQYXRoICRlLkV4ZSAtQXJndW1lbnRMaXN0IChHZXQtQXJnc0V0YXBhICRldGFwYSkgLVdvcmtpbmdEaXJlY3RvcnkgKFNwbGl0LVBhdGggJGUuRXhlIC1QYXJlbnQpIC1XaW5kb3dTdHlsZSBIaWRkZW4gLVJlZGlyZWN0U3RhbmRhcmRPdXRwdXQgIiRiYXNlLm91dCIgLVJlZGlyZWN0U3RhbmRhcmRFcnJvciAiJGJhc2UuZXJyIiAtUGFzc1RocnUgLUVycm9yQWN0aW9uIFN0b3AgfQogICAgZmluYWxseSB7IFJlbW92ZS1JdGVtIGVudjpWSUNUT1JZX0NBQ0hFX0RJUiwgZW52OlZJQ1RPUllfR0FNRV9ESVIgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfQogICAgdHJ5IHsgW3ZvaWRdJHAuSGFuZGxlIH0gY2F0Y2gge30KICAgIHRyeSB7ICRwLlByaW9yaXR5Q2xhc3MgPSAnQmVsb3dOb3JtYWwnIH0gY2F0Y2gge30KICAgIFtwc2N1c3RvbW9iamVjdF1AeyBFdGFwYSA9ICRldGFwYTsgUHJvYyA9ICRwOyBPdXQgPSAiJGJhc2Uub3V0IjsgRXJyID0gIiRiYXNlLmVyciI7IEluaWNpbyA9IChHZXQtRGF0ZSk7IFQxID0gJG51bGw7IE4xID0gMCB9Cn0KZnVuY3Rpb24gUmVhZC1FdGFwYSgkaiwgJGUpIHsKICAgICR0eHQgPSAnJwogICAgZm9yZWFjaCAoJGYgaW4gJGouT3V0LCAkai5FcnIpIHsgdHJ5IHsgJGZzID0gW0lPLkZpbGVdOjpPcGVuKCRmLCAnT3BlbicsICdSZWFkJywgJ1JlYWRXcml0ZScpOyB0cnkgeyAkdHh0ICs9IChOZXctT2JqZWN0IElPLlN0cmVhbVJlYWRlcigkZnMpKS5SZWFkVG9FbmQoKSArICJgbiIgfSBmaW5hbGx5IHsgJGZzLkRpc3Bvc2UoKSB9IH0gY2F0Y2gge30gfQogICAgJHIgPSBbb3JkZXJlZF1AeyBFdGFwYSA9ICRqLkV0YXBhOyBGZWl0b3MgPSAwOyBUb3RhbCA9IDA7IFNlZyA9IFtpbnRdKChHZXQtRGF0ZSkgLSAkai5JbmljaW8pLlRvdGFsU2Vjb25kczsgRmltID0gJGouUHJvYy5IYXNFeGl0ZWQ7IENvZGlnbyA9ICRudWxsOyBSZXN1bW8gPSAnJzsgTmFkYSA9ICRmYWxzZTsgVWx0aW1hID0gJycgfQogICAgaWYgKCRqLkV0YXBhIC1lcSAnc2hhZGVycycpIHsKICAgICAgICAkci5Ub3RhbCA9ICRlLlRvdGFsU2hhZGVycwogICAgICAgICRtID0gW3JlZ2V4XTo6TWF0Y2hlcygkdHh0LCAnKFxkKykgc2hhZGVycyBpbiB0aGUgY2FjaGUoLCAoXGQrKSBkbyBub3QgdHJhbnNsYXRlKT8sIChcZCspIHMnKQogICAgICAgIGlmICgkbS5Db3VudCkgeyAkdSA9ICRtWyRtLkNvdW50IC0gMV07ICRyLkZlaXRvcyA9IFtpbnRdJHUuR3JvdXBzWzFdLlZhbHVlCiAgICAgICAgICAgIGlmICgkdS5Hcm91cHNbMl0uU3VjY2VzcykgeyAkci5Ub3RhbCA9ICRyLkZlaXRvczsgJHIuUmVzdW1vID0gIiQoJHIuRmVpdG9zKSBzaGFkZXJzIG5vIGNhY2hlICgkKCR1Lkdyb3Vwc1szXS5WYWx1ZSkgbsOjbyB0cmFkdXplbSksICQoJHUuR3JvdXBzWzRdLlZhbHVlKSBzIiB9IH0KICAgICAgICBpZiAoJHIuRmVpdG9zIC1ndCAkci5Ub3RhbCkgeyAkci5Ub3RhbCA9ICRyLkZlaXRvcyB9CiAgICB9IGVsc2UgewogICAgICAgICRtID0gW3JlZ2V4XTo6TWF0Y2goJHR4dCwgJyhcZCspIHRvIG1ha2UnKTsgaWYgKCRtLlN1Y2Nlc3MpIHsgJHIuVG90YWwgPSBbaW50XSRtLkdyb3Vwc1sxXS5WYWx1ZTsgaWYgKCRyLlRvdGFsIC1lcSAwKSB7ICRyLk5hZGEgPSAkdHJ1ZTsgJHIuUmVzdW1vID0gJ25hZGEgYSBhcXVlY2VyJyB9IH0KICAgICAgICAkbSA9IFtyZWdleF06Ok1hdGNoZXMoJHR4dCwgJyhcZCspIG9mIChcZCspLCAoXGQrKSBzJyk7IGlmICgkbS5Db3VudCkgeyAkdSA9ICRtWyRtLkNvdW50IC0gMV07ICRyLkZlaXRvcyA9IFtpbnRdJHUuR3JvdXBzWzFdLlZhbHVlOyAkci5Ub3RhbCA9IFtpbnRdJHUuR3JvdXBzWzJdLlZhbHVlIH0KICAgICAgICAkbSA9IFtyZWdleF06Ok1hdGNoKCR0eHQsICcoXGQrKSBtYWRlIGluIChcZCspIHMnKQogICAgICAgIGlmICgkbS5TdWNjZXNzKSB7CiAgICAgICAgICAgICRyLkZlaXRvcyA9IFtpbnRdJG0uR3JvdXBzWzFdLlZhbHVlCiAgICAgICAgICAgICMgYXF1ZWNlciDDqSBvIG1lbGhvciBwb3Nzw612ZWw6IHNlIG5hZGEgc2FpdSwgYXZpc2Egc2VtIHRyYXRhciBjb21vIGZhbGhhIChhIHBhcnRpZGEgY29tcGlsYSBvIHF1ZSBmYWx0YXIpCiAgICAgICAgICAgICRyLlJlc3VtbyA9IGlmICgkci5Ub3RhbCAtZ3QgMCAtYW5kICRyLkZlaXRvcyAtZXEgMCkgeyAibmVuaHVtIGRvcyAkKCRyLlRvdGFsKSBwaXBlbGluZXMgZm9pIGFxdWVjaWRvIChhIHBhcnRpZGEgY29tcGlsYSBuYSBob3JhIG8gcXVlIHByZWNpc2FyKSIgfQogICAgICAgICAgICAgICAgICAgICAgICBlbHNlIHsgIiQoJHIuRmVpdG9zKSBkZSAkKCRyLlRvdGFsKSBwaXBlbGluZXMgY3JpYWRvcyBlbSAkKCRtLkdyb3Vwc1syXS5WYWx1ZSkgcyIgfQogICAgICAgIH0KICAgIH0KICAgIGlmICgkci5GaW0pIHsgJHIuQ29kaWdvID0gJGouUHJvYy5FeGl0Q29kZSB9CiAgICAjIG8gdGVtcG8gcXVlIGZhbHRhIGNvbnRhIGRvIHByaW1laXJvIHByb2dyZXNzbzogYW50ZXMgZGlzc28gbyBzaGFkZXJzIHBhc3NhIH40NSBzIGxlbmRvIG9zIGFycXVpdm9zIGRvIGpvZ28KICAgIGlmICgkci5GZWl0b3MgLWd0IDAgLWFuZCAkbnVsbCAtZXEgJGouVDEpIHsgJGouVDEgPSAkci5TZWc7ICRqLk4xID0gJHIuRmVpdG9zIH0KICAgICRyLlQxID0gJGouVDE7ICRyLk4xID0gJGouTjEKICAgICRyLlVsdGltYSA9IEAoJHR4dCAtc3BsaXQgImByP2BuIiB8IFdoZXJlLU9iamVjdCB7ICRfLlRyaW0oKSAtYW5kICRfIC1ub3RtYXRjaCAnXlxzKihcK3xObyB8QXQgKScgfSkgfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDEKICAgIFtwc2N1c3RvbW9iamVjdF0kcgp9CmZ1bmN0aW9uIFRlc3QtRXRhcGFPaygkcikgeyBbYm9vbF0oJHIuRmltIC1hbmQgKCRyLlJlc3VtbyAtb3IgJHIuTmFkYSkgLWFuZCAoJHIuQ29kaWdvIC1lcSAwIC1vciAkbnVsbCAtZXEgJHIuQ29kaWdvKSkgfQpmdW5jdGlvbiBTdG9wLUV0YXBhKCRqKSB7IGlmICgkaiAtYW5kICRqLlByb2MgLWFuZCAtbm90ICRqLlByb2MuSGFzRXhpdGVkKSB7ICYgdGFza2tpbGwuZXhlIC9QSUQgJGouUHJvYy5JZCAvVCAvRiAyPiYxIHwgT3V0LU51bGwgfSB9CmZ1bmN0aW9uIEZvcm1hdC1FdGEoJHIpIHsKICAgIGlmICgkci5GZWl0b3MgLWxlIDApIHsgcmV0dXJuICQoaWYgKCRyLkV0YXBhIC1lcSAnc2hhZGVycycpIHsgJ2xlbmRvIG9zIGFycXVpdm9zIGRvIGpvZ28uLi4nIH0gZWxzZSB7ICcnIH0pIH0KICAgIGlmICgkci5Ub3RhbCAtbGUgMCAtb3IgJHIuRmVpdG9zIC1nZSAkci5Ub3RhbCAtb3IgJG51bGwgLWVxICRyLlQxIC1vciAoJHIuU2VnIC0gJHIuVDEpIC1sdCA2IC1vciAkci5GZWl0b3MgLWxlICRyLk4xKSB7IHJldHVybiAnJyB9CiAgICAkcyA9IFtpbnRdKCgkci5TZWcgLSAkci5UMSkgLyAoJHIuRmVpdG9zIC0gJHIuTjEpICogKCRyLlRvdGFsIC0gJHIuRmVpdG9zKSk7IGlmICgkcyAtbHQgNjApIHsgImZhbHRhIH4kcyBzIiB9IGVsc2UgeyAiZmFsdGEgfiQoW21hdGhdOjpDZWlsaW5nKCRzIC8gNjApKSBtaW4iIH0KfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IG1vdXNlIGUgdGVjbGFkbzogdmVsb2NpZGFkZSBkYSBjw6JtZXJhIChQQyBsb2NhbCkKIyBTw7MgYSBsaW5oYSAiU2Vuc2l0aXZpdHkgPSA8bj4iIGRvIGFycXVpdm8gZGUgdGVjbGFzIChNbmtJbmkpIMOpIHRyb2NhZGE7IG8gcmVzdG8gKGNvbWVudMOhcmlvcywgdGVjbGFzLCBjYW1wb3MgcXVlIG91dHJhcwojIHNlc3PDtWVzIGFjcmVzY2VudGFyZW0pIMOpIHJlZ3JhdmFkbyBjb21vIGVzdGF2YSwgbmEgbWVzbWEgY29kaWZpY2HDp8Ojby4gQ8OzcGlhIC5iYWsgYW50ZXMgZGEgMcKqIGFsdGVyYcOnw6NvLiBPIGpvZ28gbMOqIG8KIyBhcnF1aXZvIGFvIGFicmlyOiB2YWxlIG5hIHByw7N4aW1hIHZlei4gTsOjbyBncmF2YSBjb20gbyBqb2dvIERBIFBFU1NPQSBhYmVydG8gKG1lZGnDp8O1ZXMgZGFzIHNlc3PDtWVzIG7Do28gY29udGFtKS4KJFNlbnNQYWRyYW8gPSAwLjEzNTsgJFNlbnNNaW4gPSAwLjAzOyAkU2Vuc01heCA9IDAuNDA7ICRTZW5zUGFzc28gPSAwLjAwNQokUmVnZXhTZW5zID0gJyg/bSleKFsgXHRdKlNlbnNpdGl2aXR5WyBcdF0qPVsgXHRdKikoWzAtOV0qXC4/WzAtOV0rKScKZnVuY3Rpb24gR2V0LVNlbnNNbmsgewogICAgJGluaSA9IEdldC1NbmtJbmlQYXJhICRMLkV4ZVVuaWNvOyBpZiAoLW5vdCAkaW5pIC1vciAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRpbmkpKSB7IHJldHVybiAkbnVsbCB9CiAgICB0cnkgeyAkbSA9IFtyZWdleF06Ok1hdGNoKFtJTy5GaWxlXTo6UmVhZEFsbFRleHQoJGluaSwgW1RleHQuRW5jb2RpbmddOjpVVEY4KSwgJFJlZ2V4U2VucykKICAgICAgICAgIGlmICgkbS5TdWNjZXNzKSB7IHJldHVybiBbZG91YmxlXTo6UGFyc2UoJG0uR3JvdXBzWzJdLlZhbHVlLCBbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkludmFyaWFudEN1bHR1cmUpIH0gfSBjYXRjaCB7fQogICAgJG51bGwKfQojIFZhbGlkYcOnw6NvIGRvIGFycXVpdm8gZGUgdGVjbGFzIChmb3JtYXRvIGRhIHNlc3PDo28gZG8gTW5LKTogIk5vbWUgPSB0ZWNsYSwgdGVjbGEiLCAiIyIgY29tZW50YSwgbm9tZXMgc2VtIGRpc3RpbsOnw6NvIGRlCiMgbWFpw7pzY3VsYXMuIFVtIG5vbWUgb3UgdGVjbGEgZGVzY29uaGVjaWRvcyBmYXplbSBvIGpvZ28gcmVjdXNhciBvIGFycXVpdm8gSU5URUlSTyAobW91c2UgZSB0ZWNsYWRvIGRlc2xpZ2FkbyksIGVudMOjbyBhCiMgdGVsYSBhdmlzYS4gTW9kbyB2ZcOtY3VsbyAoVmVoaWNsZS4qLCBWZWhpY2xlVG9nZ2xlLCBWZWhpY2xlU3dpdGNoLCBDYXBzTG9jaykgc8OzIG5hcyBidWlsZHMgcXVlIG8gY29uaGVjZW0gKGsyKykuCiRNbmtDYW1wb3MgPSBAKCdNb3ZlVXAnLCAnTW92ZURvd24nLCAnTW92ZUxlZnQnLCAnTW92ZVJpZ2h0JywgJ1JUJywgJ0xUJywgJ0EnLCAnQicsICdYJywgJ1knLCAnTEInLCAnUkInLCAnTFMnLCAnUlMnLCAnTWVudScsICdWaWV3JywgJ0RwYWRVcCcsICdEcGFkRG93bicsICdEcGFkTGVmdCcsICdEcGFkUmlnaHQnKQokTW5rTm9tZXNUZWNsYSA9IEAoJ01vdXNlMScsICdNb3VzZTInLCAnTW91c2UzJywgJ01vdXNlNCcsICdNb3VzZTUnLCAnU2hpZnQnLCAnQ3RybCcsICdBbHQnLCAnRW50ZXInLCAnRXNjJywgJ1NwYWNlJywgJ1RhYicsICdCYWNrc3BhY2UnLCAnVXAnLCAnRG93bicsICdMZWZ0JywgJ1JpZ2h0JykKIyBPIGV4ZSBjb25oZWNlIHVtIHJlY3Vyc28gZG8gTW5LPyBNYXJjYWRvcmVzIGNvbWJpbmFkb3MgY29tIGEgc2Vzc8OjbyBkbyBNbksgKGNvbmZlcmlkb3Mgbm8gYmluw6FyaW8pOiAiVmVoaWNsZVRvZ2dsZSIKIyAobW9kbyB2ZcOtY3VsbywgazIrKSBlLCBwYXJhIG8gbW9kbyBtZW51IChrMyspLCBvIGxvZyAibWVudSBtb2RlIHN3aXRjaGVkIiDigJQgbyBub21lIE1lbnVUb2dnbGUgbsOjbyBmaWNhIGNvbW8gdGV4dG8KIyBjb250w61ndW8gbm8gZXhlLiBHdWFyZGFkbyBwb3IgU0hBIGRvIGV4ZS4KZnVuY3Rpb24gVGVzdC1FeGVUZXh0byhbc3RyaW5nXSRleGUsIFtzdHJpbmddJHRleHRvKSB7CiAgICAkc2hhID0gR2V0LVNoYUV4ZSAkZXhlOyBpZiAoLW5vdCAkc2hhKSB7IHJldHVybiAkZmFsc2UgfQogICAgaWYgKC1ub3QgJHNjcmlwdDpFeGVUeHRDYWNoZSkgeyAkc2NyaXB0OkV4ZVR4dENhY2hlID0gQHt9IH0KICAgIGlmICgtbm90ICRzY3JpcHQ6RXhlVHh0Q2FjaGUuQ29udGFpbnNLZXkoJHNoYSkpIHsgJHQgPSAnJzsgdHJ5IHsgJHQgPSBbVGV4dC5FbmNvZGluZ106OkFTQ0lJLkdldFN0cmluZyhbSU8uRmlsZV06OlJlYWRBbGxCeXRlcygkZXhlKSkgfSBjYXRjaCB7fQogICAgICAgICRzY3JpcHQ6RXhlVHh0Q2FjaGVbJHNoYV0gPSBAeyBWZWhpY2xlVG9nZ2xlID0gJHQuQ29udGFpbnMoJ1ZlaGljbGVUb2dnbGUnKTsgTWVudVRvZ2dsZSA9ICR0LkNvbnRhaW5zKCdtZW51IG1vZGUgc3dpdGNoZWQnKSB9IH0KICAgIFtib29sXSRzY3JpcHQ6RXhlVHh0Q2FjaGVbJHNoYV1bJHRleHRvXQp9CmZ1bmN0aW9uIFRlc3QtRXhlVmVpY3Vsbyhbc3RyaW5nXSRleGUpIHsgVGVzdC1FeGVUZXh0byAkZXhlICdWZWhpY2xlVG9nZ2xlJyB9CiMgRGV2b2x2ZSB7T2ssIEVycm8sIENhcnJvLCBNZW51fTogRXJybyA9ICcnIG91ICJsaW5oYSBOOiBtb3Rpdm8iOyBDYXJyby9NZW51ID0gcmVzdW1vcyAoJycgc2UgbsOjbyBob3V2ZXIpLgpmdW5jdGlvbiBUZXN0LUFycXVpdm9UZWNsYXMoW3N0cmluZ10kaW5pLCBbYm9vbF0kdGVtVmVpY3VsbywgW2Jvb2xdJHRlbU1lbnUgPSAkZmFsc2UpIHsKICAgICRyID0gW29yZGVyZWRdQHsgT2sgPSAkdHJ1ZTsgRXJybyA9ICcnOyBDYXJybyA9ICcnOyBNZW51ID0gJycgfQogICAgaWYgKC1ub3QgJGluaSAtb3IgLW5vdCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkaW5pKSkgeyAkci5PayA9ICRmYWxzZTsgJHIuRXJybyA9ICdhcnF1aXZvIGRlIHRlY2xhcyBuw6NvIGVuY29udHJhZG8nOyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRyIH0KICAgICRsaW5oYXMgPSBbSU8uRmlsZV06OlJlYWRBbGxUZXh0KCRpbmksIFtUZXh0LkVuY29kaW5nXTo6VVRGOCkgLXNwbGl0ICJgcj9gbiI7ICR2ID0gQHt9CiAgICBmb3IgKCRpID0gMDsgJGkgLWx0ICRsaW5oYXMuQ291bnQ7ICRpKyspIHsKICAgICAgICAkcyA9ICgkbGluaGFzWyRpXSAtcmVwbGFjZSAnIy4qJCcsICcnKS5UcmltKCk7IGlmICgtbm90ICRzKSB7IGNvbnRpbnVlIH0KICAgICAgICAkbiA9ICRpICsgMTsgJHAgPSAkcy5JbmRleE9mKCc9JykKICAgICAgICBpZiAoJHAgLWx0IDEpIHsgJHIuT2sgPSAkZmFsc2U7ICRyLkVycm8gPSAibGluaGEgJHtufTogZmFsdGEgbyAnPSciOyBicmVhayB9CiAgICAgICAgJG5vbWUgPSAkcy5TdWJzdHJpbmcoMCwgJHApLlRyaW0oKTsgJHZhbCA9ICRzLlN1YnN0cmluZygkcCArIDEpLlRyaW0oKQogICAgICAgICR2ZWljID0gJG5vbWUgLWxpa2UgJ1ZlaGljbGUqJwogICAgICAgICRtZW51ID0gJG5vbWUgLWluICdNZW51VG9nZ2xlJywgJ01lbnVTdGVwJwogICAgICAgICRub21lT2sgPSAoJG5vbWUgLWVxICdTZW5zaXRpdml0eScpIC1vciAoJE1ua0NhbXBvcyAtY29udGFpbnMgJG5vbWUpIC1vciAoJG5vbWUgLWluICdWZWhpY2xlVG9nZ2xlJywgJ1ZlaGljbGVTd2l0Y2gnLCAnVmVoaWNsZS5GcmVlJykgLW9yICRtZW51IC1vcgogICAgICAgICAgICAgICAgICAoJG5vbWUgLWxpa2UgJ1ZlaGljbGUuKicgLWFuZCAkTW5rQ2FtcG9zIC1jb250YWlucyAkbm9tZS5TdWJzdHJpbmcoOCkpCiAgICAgICAgaWYgKC1ub3QgJG5vbWVPaykgeyAkci5PayA9ICRmYWxzZTsgJHIuRXJybyA9ICJsaW5oYSAke259OiBub21lIGRlc2NvbmhlY2lkbyAnJG5vbWUnIjsgYnJlYWsgfQogICAgICAgIGlmICgkdmVpYyAtYW5kIC1ub3QgJHRlbVZlaWN1bG8pIHsgJHIuT2sgPSAkZmFsc2U7ICRyLkVycm8gPSAibGluaGEgJHtufTogJyRub21lJyDDqSBkbyBtb2RvIHZlw61jdWxvLCBxdWUgZXN0YSB2ZXJzw6NvIGRvIGpvZ28gbsOjbyBjb25oZWNlIjsgYnJlYWsgfQogICAgICAgIGlmICgkbWVudSAtYW5kIC1ub3QgJHRlbU1lbnUpIHsgJHIuT2sgPSAkZmFsc2U7ICRyLkVycm8gPSAibGluaGEgJHtufTogJyRub21lJyDDqSBkbyBtb2RvIG1lbnUsIHF1ZSBlc3RhIHZlcnPDo28gZG8gam9nbyBuw6NvIGNvbmhlY2UiOyBicmVhayB9CiAgICAgICAgaWYgKCRub21lIC1lcSAnTWVudVN0ZXAnKSB7CiAgICAgICAgICAgICRkdiA9IDAuMDsgaWYgKC1ub3QgW2RvdWJsZV06OlRyeVBhcnNlKCR2YWwsIFtHbG9iYWxpemF0aW9uLk51bWJlclN0eWxlc106OkZsb2F0LCBbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkludmFyaWFudEN1bHR1cmUsIFtyZWZdJGR2KSAtb3IgJGR2IC1sdCA4IC1vciAkZHYgLWd0IDQwMCkgeyAkci5PayA9ICRmYWxzZTsgJHIuRXJybyA9ICJsaW5oYSAke259OiBNZW51U3RlcCBwcmVjaXNhIHNlciB1bSBuw7ptZXJvIGRlIDggYSA0MDAgKGNvbSBwb250bykiOyBicmVhayB9CiAgICAgICAgICAgIGNvbnRpbnVlCiAgICAgICAgfQogICAgICAgIGlmICgkbm9tZSAtZXEgJ1NlbnNpdGl2aXR5JykgewogICAgICAgICAgICAkZCA9IDAuMDsgaWYgKC1ub3QgW2RvdWJsZV06OlRyeVBhcnNlKCR2YWwsIFtHbG9iYWxpemF0aW9uLk51bWJlclN0eWxlc106OkZsb2F0LCBbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkludmFyaWFudEN1bHR1cmUsIFtyZWZdJGQpIC1vciAkZCAtbGUgMCkgeyAkci5PayA9ICRmYWxzZTsgJHIuRXJybyA9ICJsaW5oYSAke259OiBTZW5zaXRpdml0eSBwcmVjaXNhIHNlciB1bSBuw7ptZXJvIG1haW9yIHF1ZSB6ZXJvIChjb20gcG9udG8pIjsgYnJlYWsgfQogICAgICAgICAgICBjb250aW51ZQogICAgICAgIH0KICAgICAgICBmb3JlYWNoICgkdCBpbiBAKCR2YWwgLXNwbGl0ICcsJyB8IEZvckVhY2gtT2JqZWN0IHsgJF8uVHJpbSgpIH0gfCBXaGVyZS1PYmplY3QgeyAkXyB9KSkgewogICAgICAgICAgICAkdE9rID0gKCR0IC1tYXRjaCAnXltBLVphLXowLTldJCcpIC1vciAoJHQgLW1hdGNoICdeMFt4WF1bMC05QS1GYS1mXXsxLDJ9JCcpIC1vciAoJE1ua05vbWVzVGVjbGEgLWNvbnRhaW5zICR0KSAtb3IgKCR0IC1lcSAnQ2Fwc0xvY2snIC1hbmQgJHRlbVZlaWN1bG8pCiAgICAgICAgICAgIGlmICgtbm90ICR0T2spIHsgJHIuT2sgPSAkZmFsc2U7ICRyLkVycm8gPSAibGluaGEgJHtufTogdGVjbGEgZGVzY29uaGVjaWRhICckdCckKGlmICgkdCAtZXEgJ0NhcHNMb2NrJykgeycgKHPDsyBuYXMgdmVyc8O1ZXMgY29tIG1vZG8gdmXDrWN1bG8pJ30pIjsgYnJlYWsgfQogICAgICAgIH0KICAgICAgICBpZiAoLW5vdCAkci5PaykgeyBicmVhayB9CiAgICAgICAgJHZbJG5vbWUuVG9Mb3dlcigpXSA9ICgkdmFsIC1zcGxpdCAnLCcgfCBGb3JFYWNoLU9iamVjdCB7ICRfLlRyaW0oKSB9IHwgV2hlcmUtT2JqZWN0IHsgJF8gfSkgLWpvaW4gJy8nCiAgICB9CiAgICBpZiAoJHIuT2sgLWFuZCAoJHYuS2V5cyB8IFdoZXJlLU9iamVjdCB7ICRfIC1saWtlICd2ZWhpY2xlLionIH0pKSB7CiAgICAgICAgJHBhcnRlcyA9IEAoKQogICAgICAgIGlmICgkdlsndmVoaWNsZS5ydCddKSB7ICRwYXJ0ZXMgKz0gIiQoJHZbJ3ZlaGljbGUucnQnXSkgYWNlbGVyYSIgfTsgaWYgKCR2Wyd2ZWhpY2xlLmx0J10pIHsgJHBhcnRlcyArPSAiJCgkdlsndmVoaWNsZS5sdCddKSBmcmVpYSIgfQogICAgICAgICRjID0gaWYgKCRwYXJ0ZXMpIHsgIk5vIGNhcnJvOiAkKCRwYXJ0ZXMgLWpvaW4gJywgJykiIH0gZWxzZSB7ICdObyBjYXJybzogbW9kbyB2ZcOtY3VsbyBjb25maWd1cmFkbycgfQogICAgICAgIGlmICgkdlsndmVoaWNsZXRvZ2dsZSddKSB7ICRjICs9ICI7ICQoJHZbJ3ZlaGljbGV0b2dnbGUnXSkgZW50cmEvc2FpIGUgdHJvY2EgbyBtb2RvIiB9OyBpZiAoJHZbJ3ZlaGljbGVzd2l0Y2gnXSkgeyAkYyArPSAiOyAkKCR2Wyd2ZWhpY2xlc3dpdGNoJ10pIGNvcnJpZ2UgbyBtb2RvIiB9CiAgICAgICAgJHIuQ2Fycm8gPSAkYyArICcuJwogICAgfQogICAgaWYgKCRyLk9rIC1hbmQgJHZbJ21lbnV0b2dnbGUnXSkgeyAkci5NZW51ID0gIk1lbnVzOiAkKCR2WydtZW51dG9nZ2xlJ10pIGxpZ2EvZGVzbGlnYSBvIG1vdXNlIG5vcyBtZW51cy4iIH0KICAgIFtwc2N1c3RvbW9iamVjdF0kcgp9CgojIERldm9sdmUgJycgc2UgZ3Jhdm91LCBzZW7Do28gbyBtb3Rpdm8uCmZ1bmN0aW9uIFNldC1TZW5zTW5rKFtkb3VibGVdJHYpIHsKICAgICRpbmkgPSBHZXQtTW5rSW5pUGFyYSAkTC5FeGVVbmljbzsgaWYgKC1ub3QgJGluaSAtb3IgLW5vdCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkaW5pKSkgeyByZXR1cm4gJ27Do28gYWNoZWkgbyBhcnF1aXZvIGRlIHRlY2xhcycgfQogICAgIyBzw7MgbyBqb2dvIGRhIHBlc3NvYSBsw6ogbyBhcnF1aXZvIGRlIHRlY2xhcyAoYXMgbWVkacOnw7VlcyBuw6NvIHVzYW0gbW91c2UgZSB0ZWNsYWRvKTogcmVjdXNhIHPDsyBxdWFuZG8gw6kgZWxhIGpvZ2FuZG8KICAgICMgKHRyaW5jbyAidXN1YXJpbyBqb2dhbmRv4oCmIiwgcXVlIG8gbGF1bmNoZXIgZSBvcyBqb2dhci0qLnBzMSBncmF2YW0pCiAgICAkdHIgPSBpZiAoJEwuVHJpbmNvKSB7IEdldC1Db250ZW50IC1MaXRlcmFsUGF0aCAkTC5UcmluY28gLVJhdyAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSB9IGVsc2UgeyAnJyB9CiAgICBpZiAoJHRyIC1hbmQgJHRyLlN0YXJ0c1dpdGgoJ3VzdWFyaW8gam9nYW5kbycpIC1hbmQgKEdldC1Qcm9jZXNzIHZpY3RvcnkgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpKSB7IHJldHVybiAnbyBqb2dvIGVzdMOhIGFiZXJ0bzogZmVjaGUtbyBwYXJhIGdyYXZhciAobyBhcnF1aXZvIMOpIGxpZG8gYW8gYWJyaXIpJyB9CiAgICAkdiA9IFtNYXRoXTo6TWluKCRTZW5zTWF4LCBbTWF0aF06Ok1heCgkU2Vuc01pbiwgW01hdGhdOjpSb3VuZCgkdiAvICRTZW5zUGFzc28pICogJFNlbnNQYXNzbykpCiAgICAkdHh0ViA9ICR2LlRvU3RyaW5nKCcwLiMjIycsIFtHbG9iYWxpemF0aW9uLkN1bHR1cmVJbmZvXTo6SW52YXJpYW50Q3VsdHVyZSkKICAgIHRyeSB7CiAgICAgICAgJGIgPSBbSU8uRmlsZV06OlJlYWRBbGxCeXRlcygkaW5pKQogICAgICAgICRib20gPSAkYi5MZW5ndGggLWdlIDMgLWFuZCAkYlswXSAtZXEgMHhFRiAtYW5kICRiWzFdIC1lcSAweEJCIC1hbmQgJGJbMl0gLWVxIDB4QkYKICAgICAgICAkdCA9IChOZXctT2JqZWN0IFRleHQuVVRGOEVuY29kaW5nKCRmYWxzZSwgJHRydWUpKS5HZXRTdHJpbmcoJGIsICQoaWYgKCRib20pIHsgMyB9IGVsc2UgeyAwIH0pLCAkYi5MZW5ndGggLSAkKGlmICgkYm9tKSB7IDMgfSBlbHNlIHsgMCB9KSkKICAgICAgICAkbmwgPSBpZiAoJHQuQ29udGFpbnMoImByYG4iKSkgeyAiYHJgbiIgfSBlbHNlIHsgImBuIiB9CiAgICAgICAgJG5vdm8gPSBpZiAoW3JlZ2V4XTo6SXNNYXRjaCgkdCwgJFJlZ2V4U2VucykpIHsgW3JlZ2V4XTo6UmVwbGFjZSgkdCwgJFJlZ2V4U2VucywgeyBwYXJhbSgkbSkgJG0uR3JvdXBzWzFdLlZhbHVlICsgJHR4dFYgfSwgJ05vbmUnKSB9CiAgICAgICAgICAgICAgICBlbHNlIHsgJHQuVHJpbUVuZCgiYHIiLCAiYG4iKSArICIkbmwke25sfVNlbnNpdGl2aXR5ID0gJHR4dFYkbmwiIH0KICAgICAgICBpZiAoJG5vdm8gLWNlcSAkdCkgeyByZXR1cm4gJycgfQogICAgICAgICRiYWsgPSAiJGluaS5iYWsiOyBpZiAoLW5vdCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkYmFrKSkgeyBDb3B5LUl0ZW0gLUxpdGVyYWxQYXRoICRpbmkgLURlc3RpbmF0aW9uICRiYWsgfQogICAgICAgIFtJTy5GaWxlXTo6V3JpdGVBbGxUZXh0KCRpbmksICRub3ZvLCAoTmV3LU9iamVjdCBUZXh0LlVURjhFbmNvZGluZygkYm9tKSkpCiAgICAgICAgJycKICAgIH0gY2F0Y2ggeyAibsOjbyBjb25zZWd1aSBncmF2YXI6ICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIiB9Cn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBwZXJmaWwgc3VnZXJpZG8gKHPDsyBzdWdlc3TDo287IG51bmNhIHRyb2NhIHNvemluaG8pCmZ1bmN0aW9uIEdldC1NZW1vcmlhcyB7CiAgICAkcmFtID0gMDsgdHJ5IHsgJHJhbSA9IFttYXRoXTo6Um91bmQoKEdldC1DaW1JbnN0YW5jZSBXaW4zMl9Db21wdXRlclN5c3RlbSAtRXJyb3JBY3Rpb24gU3RvcCkuVG90YWxQaHlzaWNhbE1lbW9yeSAvIDFHQiwgMSkgfSBjYXRjaCB7fQogICAgJHZyYW0gPSAwCiAgICBHZXQtQ2hpbGRJdGVtICdIS0xNOlxTWVNURU1cQ3VycmVudENvbnRyb2xTZXRcQ29udHJvbFxDbGFzc1x7NGQzNmU5NjgtZTMyNS0xMWNlLWJmYzEtMDgwMDJiZTEwMzE4fScgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfCBGb3JFYWNoLU9iamVjdCB7CiAgICAgICAgJHYgPSAoR2V0LUl0ZW1Qcm9wZXJ0eSAtTGl0ZXJhbFBhdGggJF8uUFNQYXRoIC1OYW1lICdIYXJkd2FyZUluZm9ybWF0aW9uLnF3TWVtb3J5U2l6ZScgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpLidIYXJkd2FyZUluZm9ybWF0aW9uLnF3TWVtb3J5U2l6ZScKICAgICAgICBpZiAoJHYgLWlzIFtieXRlW11dKSB7ICRiID0gTmV3LU9iamVjdCBieXRlW10gODsgW0FycmF5XTo6Q29weSgkdiwgJGIsIFtNYXRoXTo6TWluKDgsICR2Lkxlbmd0aCkpOyAkdiA9IFtCaXRDb252ZXJ0ZXJdOjpUb1VJbnQ2NCgkYiwgMCkgfQogICAgICAgIGlmICgkdikgeyAkZyA9IFttYXRoXTo6Um91bmQoW2RvdWJsZV0kdiAvIDFHQiwgMSk7IGlmICgkZyAtZ3QgJHZyYW0pIHsgJHZyYW0gPSAkZyB9IH0gfQogICAgW3BzY3VzdG9tb2JqZWN0XUB7IFJhbUdCID0gJHJhbTsgVnJhbUdCID0gJHZyYW0gfQp9CmZ1bmN0aW9uIEdldC1UZXh0b1BlcmZpbCB7CiAgICBpZiAoLW5vdCAkc2NyaXB0Ok1lbSkgeyAkc2NyaXB0Ok1lbSA9IEdldC1NZW1vcmlhcyB9CiAgICAkbSA9ICRzY3JpcHQ6TWVtOyAkdGVtID0gIiQoW21hdGhdOjpSb3VuZCgkbS5WcmFtR0IpKSBHQiBkZSB2w61kZW8sICQoW21hdGhdOjpSb3VuZCgkbS5SYW1HQikpIEdCIGRlIFJBTSIKICAgIGlmICgkbS5WcmFtR0IgLWdlIDExLjUgLWFuZCAkbS5SYW1HQiAtZ2UgMzApIHsgcmV0dXJuICJTdWdlcmlkbzogU2VyaWVzIFMuIFggcG9zc8OtdmVsIGFxdWkgKCR0ZW0pLCBtYXMgaG9qZSBiZW0gbWFpcyBsZW50by4iIH0KICAgICJTdWdlcmlkbzogU2VyaWVzIFMuIE8gWCBwZWRlIDEyIEdCIGRlIHbDrWRlbyBlIDMyIEdCIGRlIFJBTSAoYXF1aTogJHRlbSkuIgp9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gdGV4dG9zCiRUeHRSZWRlTXAgPSAnRXN0ZSDDqSBvIMO6bmljbyBtb2RvIHF1ZSB1c2EgYSByZWRlOiBlbnF1YW50byBvIGpvZ28gZXN0aXZlciBhYmVydG8sIG8gc2V1IG5vbWUgZSBhIHBvc2nDp8Ojby92ZWxvY2lkYWRlIGRvIHNldSBwZXJzb25hZ2VtICgxMCB2ZXplcyBwb3Igc2VndW5kbykgdsOjbyBwYXJhIG8gc2Vydmlkb3IgZG8gbXVsdGlwbGF5ZXIgZG8gcHJvamV0bywgcXVlIHPDsyByZXBhc3NhIGFvcyBvdXRyb3Mgam9nYWRvcmVzLiBFbSBKb2dhciBlIG5hIGZpbGEgZGUgdGVzdGVzIG8gam9nbyByb2RhIHNlbSByZWRlLicKJFR4dEtpdFNlcnZpZG9yID0gJ08ga2l0LCBlbSBxdWFscXVlciBtb2RvLCBmYWxhIGNvbSBvIHNlcnZpZG9yIGRlIHRlc3RlcyBkbyBwcm9qZXRvOiBwZWdhIGEgdmVyc8OjbyBhIHVzYXIgZSwgcXVhbmRvIG8gam9nbyBmZWNoYSwgbWFuZGEgbyByZWdpc3RybyBkYSBzZXNzw6NvIChzZW0gYXJxdWl2b3Mgc2V1cykuJwokVHh0RmlsYUFwb2lvID0gJ0VtcHJlc3RhIGVzdGUgUEMgcGFyYSByb2RhciBtZWRpw6fDtWVzIGRvIHByb2pldG8gZW5xdWFudG8gdm9jw6ogbsOjbyBqb2dhLicKJFR4dEFqdWRhID0gJ05hIGZpbGEsIGVzdGUgUEMgcGVnYSBtZWRpw6fDtWVzIGRvIHByb2pldG8gKG8gbWVzbW8gcXVlIG8gaW5pY2lhci5jbWQgZG8ga2l0KTogYWJyZSBvIGpvZ28gc296aW5obyBudW1hIGNlbmEgZml4YSwgbWVkZSBwb3IgdW5zIDUgbWludXRvcyBlIGZlY2hhLCBzZW0gc29tLiBFbnF1YW50byBtZWRlLCBvIFBDIGZpY2Egb2N1cGFkbzsgc2Ugdm9jw6ogYWJyaXIgbyBqb2dvLCBlbGUgZXNwZXJhIGEgbWVkacOnw6NvIGFjYWJhciAoYXTDqSB1bnMgNiBtaW51dG9zKSBlIGFzIG1lZGnDp8O1ZXMgZmljYW0gZW0gcGF1c2EgZW5xdWFudG8gdm9jw6ogam9nYS4nCiRUeHRBanVkYUVudmlvID0gJ08gcXVlIMOpIGVudmlhZG8sIHBvciBtZWRpw6fDo286IG7Dum1lcm9zIGRlIGRlc2VtcGVuaG8gKG1zIHBvciBxdWFkcm8sIHRlbXBvIGRlIEdQVSksIGFzIMO6bHRpbWFzIGxpbmhhcyBkbyBsb2csIHRyw6pzIHByaW50cyBzw7MgZGEgamFuZWxhIGRvIGpvZ28sIGEgY29uZmlndXJhw6fDo28gZG8gdGVzdGUgZSBhIGZpY2hhIGRhIG3DoXF1aW5hIChwbGFjYSwgbWVtw7NyaWEgZGUgdsOtZGVvLCBkcml2ZXIsIHByb2Nlc3NhZG9yLCBSQU0sIHZlcnPDo28gZG8gV2luZG93cywgdGlwbyBkZSBkaXNjbyBlIHJlc29sdcOnw6NvKS4gTsOjbyBzYWkgbmVuaHVtIGFycXVpdm8gc2V1IG5lbSBkbyBqb2dvLCBuZW0gbyBub21lIGRlIHVzdcOhcmlvIG91IGRvIGNvbXB1dGFkb3IuJwoKIyBUZWxhIGRlIGVudHJhZGEgc2VtIGNvbnZpdGUgKGtpdCAxODsgdGV4dG8gY29tYmluYWRvIGNvbSBvIGtpdCwga2l0LW1vZG8tYWJlcnRvLXByb3Bvc3RhLm1kIGl0ZW0gNikKJFR4dEFiZXJ0b1RpdHVsbyA9ICdBanVkYXIgYSBvdGltaXphciBvIEdUQSBWSSBubyBQQycKJFR4dEFiZXJ0byA9ICJFbnF1YW50byBlc3RhIG9ww6fDo28gZXN0aXZlciBsaWdhZGEsIG8gc2V1IFBDIHJvZGEgbWVkacOnw7VlcyBhdXRvbcOhdGljYXMgZG8gam9nbyBlIG1hbmRhIG9zIG7Dum1lcm9zIHBhcmEgbyBub3NzbyBzZXJ2aWRvci5gcmBuYHJgbiIgKwogICAgIk8gcXVlIMOpIGVudmlhZG86IG1vZGVsbyBkYSBwbGFjYSBkZSB2w61kZW8sIGRvIHByb2Nlc3NhZG9yIGUgcXVhbnRpZGFkZSBkZSBtZW3Ds3JpYTsgdmVyc8OjbyBkbyBXaW5kb3dzIGUgZG8gZHJpdmVyIGRlIHbDrWRlbzsgb3MgbsO6bWVyb3MgZGUgZGVzZW1wZW5obyBkZSBjYWRhIG1lZGnDp8OjbzsgdHLDqnMgaW1hZ2VucyBzw7MgZGEgamFuZWxhIGRvIGpvZ28sIHJlZHV6aWRhcy5gcmBuYHJgbiIgKwogICAgIk8gcXVlIG7Do28gw6kgZW52aWFkbzogc2V1IG5vbWUsIG5vbWUgZGUgdXN1w6FyaW8gZG8gV2luZG93cywgbm9tZSBkbyBjb21wdXRhZG9yLCBzZXVzIGFycXVpdm9zLCBjYW1pbmhvcyBkZSBwYXN0YXMuIE8gc2V1IFBDIMOpIGlkZW50aWZpY2FkbyBzw7MgcG9yIHVtIGPDs2RpZ28gYWxlYXTDs3JpbyBjcmlhZG8gYWdvcmEuYHJgbmByYG4iICsKICAgICJWb2PDqiBwb2RlIHNhaXIgYSBxdWFscXVlciBtb21lbnRvIG5vIGJvdMOjbyBTYWlyIGRhIGZpbGE6IGEgbWVkacOnw6NvIGVtIGFuZGFtZW50byB0ZXJtaW5hIGUgbmFkYSBtYWlzIMOpIGVudmlhZG8uIgokSm9nb0V4ZSA9ICdnYW1lX3NjYXJsZXR0X21hc3Rlci5leGUnCiMgQ8OzZGlnb3MgZGUgc2HDrWRhIGRlICJ3b3JrZXIucHMxIC1BZ2VudGUgYWJyaXIiIChjb250cmF0byBkbyBraXQgMTgpLgpmdW5jdGlvbiBHZXQtVGV4dG9BYnJpcihbaW50XSRjKSB7CiAgICBzd2l0Y2ggKCRjKSB7CiAgICAgICAgMCB7ICdQcm9udG86IG8ga2l0IGxpZ291IGUgZXN0w6EgcGVkaW5kbyBvIGPDs2RpZ28gZGVzdGUgUEMgYW8gc2Vydmlkb3IuIEFjb21wYW5oZSBvIGVzdGFkbyBuZXN0YSBhYmEuJyB9CiAgICAgICAgMyB7ICJGYWx0YSBhIHBhc3RhIGRvIGpvZ28gKGEgcXVlIHRlbSBvICRKb2dvRXhlKS4gQ2xpcXVlIGVtIEVudHJhciBuYSBmaWxhIGRlIG5vdm8gZSBlc2NvbGhhIGEgcGFzdGEuIiB9CiAgICAgICAgIyA0IGUgNSBuw6NvIHbDqm0gZG8ga2l0IDE4IChmZWNoYWRvL2VzcGVyYSBjaGVnYW0gcGVsbyBlc3RhZG8pOyBmaWNhbSBwb3Igc2VndXJhbsOnYS4KICAgICAgICA0IHsgJ0FzIGluc2NyacOnw7VlcyBzZW0gY29udml0ZSBlc3TDo28gZmVjaGFkYXMgYWdvcmEuIFRlbnRlIG1haXMgdGFyZGUsIG91IGVudHJlIGNvbSB1bSBjb252aXRlLicgfQogICAgICAgIDUgeyAnTXVpdGEgZ2VudGUgcGFydGljaXBhbmRvIGFnb3JhOiBlc3RlIFBDIGZpY291IG5hIGxpc3RhIGRlIGVzcGVyYSBlIG8ga2l0IHRlbnRhIGRlIG5vdm8gc296aW5obyBhIGNhZGEgMzAgbWludXRvcy4nIH0KICAgICAgICBkZWZhdWx0IHsgIk8ga2l0IG7Do28gY29uc2VndWl1IGluc2NyZXZlciBlc3RlIFBDIChjw7NkaWdvICRjKS4gVGVudGUgZGUgbm92byBtYWlzIHRhcmRlLiIgfQogICAgfQp9CgpmdW5jdGlvbiBHZXQtUmVzdW1vKCRyKSB7CiAgICAkbyA9ICRyLk9wY29lcwogICAgaWYgKCRvLk1vZG8gLWVxICdjb21wb25lbnRlcycpIHsKICAgICAgICAkcHMgPSBHZXQtRXN0YWRvUGFjb3RlcwogICAgICAgIHJldHVybiAoKCRQYWNvdGVzLlZhbHVlcyB8IEZvckVhY2gtT2JqZWN0IHsgIiQoJF8uQ3VydG8pOiAkKEdldC1UZXh0b1BhY290ZSAkXyAkcHNbJF8uSWRdKSIgfSkgLWpvaW4gImByYG4iKSArCiAgICAgICAgICAgICJgcmBuU8OzIGJhaXhhIHF1YW5kbyB2b2PDqiBjbGljYSBlbSBCYWl4YXIgZSBhY2VpdGEgYSBsaWNlbsOnYSBkbyBmYWJyaWNhbnRlLiIKICAgIH0KICAgIGlmICgkby5Nb2RvIC1lcSAnYWp1ZGFyJykgewogICAgICAgICRlID0gR2V0LUVzdGFkb0FqdWRhCiAgICAgICAgaWYgKC1ub3QgJGUuRGlzcG9uaXZlbCkgeyByZXR1cm4gIkZpbGEgZGUgdGVzdGVzIGluZGlzcG9uw612ZWw6ICQoJGUuUG9ycXVlKS4iIH0KICAgICAgICAkdCA9ICRlLlRleHRvCiAgICAgICAgaWYgKCRlLkFjYW8gLWVxICdzYWlyJyAtYW5kICRlLk1lZGluZG8pIHsgJHQgKz0gImByYG5PIFBDIGVzdMOhIG9jdXBhZG8gY29tIGEgbWVkacOnw6NvLiBTYWlyIGRhIGZpbGEgZXNwZXJhIGVsYSB0ZXJtaW5hciAoYXTDqSB1bnMgNiBtaW51dG9zKSBlIG7Do28gcGVyZGUgbmFkYS4iIH0KICAgICAgICBpZiAoJGUuTm92bykgeyAkdCArPSAiYHJgblByaW1laXJhIHZlejogRW50cmFyIG5hIGZpbGEgbW9zdHJhIG8gcXVlIMOpIGVudmlhZG8gZSBwZXJndW50YSBzZSB2b2PDqiBxdWVyIHBhcnRpY2lwYXIgKHNlbSBjb252aXRlLCBvdSBjb20gdW0gY29udml0ZSkuIiB9CiAgICAgICAgZWxzZWlmICgtbm90ICRlLkNvbmZpZ3VyYWRvKSB7ICR0ICs9ICJgcmBuUHJpbWVpcmEgdmV6OiBhIGphbmVsYSBkbyBraXQgdmFpIHBlZGlyIGEgcGFzdGEgZG8gam9nbywgYSBwYXN0YSBkZSB0cmFiYWxobyBlIG8gY29udml0ZS4iIH0KICAgICAgICBpZiAoJGUuRXJybykgeyAkdCArPSAiYHJgbsOabHRpbW8gZXJybzogJCgkZS5FcnJvKSIgfQogICAgICAgIHJldHVybiAkdAogICAgfQogICAgaWYgKFRlc3QtS2l0T3Bjb2VzKSB7CiAgICAgICAgJGsgPSBHZXQtT3Bjb2VzS2l0CiAgICAgICAgJGltZyA9IHN3aXRjaCAoJG8uVXBzY2FsaW5nKSB7ICdwcm9wcmlhJyB7ICdlc2NhbGEgcHLDs3ByaWEgMi8zJyB9ICdjaGVpYScgeyAncmVzb2x1w6fDo28gY2hlaWEnIH0gJ3F1YWxpdHknIHsgJ0RMU1MgUXVhbGlkYWRlJyB9ICdiYWxhbmNlZCcgeyAnRExTUyBFcXVpbGlicmFkbycgfSAncGVyZm9ybWFuY2UnIHsgJ0RMU1MgRGVzZW1wZW5obycgfSB9CiAgICAgICAgJHQgPSAiJChpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgeyJNVUxUSVBMQVlFUiBjb21vICckKCRvLk5vbWUpJyDCtyAifSlTZXJpZXMgJCgkby5Db25zb2xlKSDCtyAkaW1nIMK3IHJheSB0cmFjaW5nICQoaWYgKCRvLlJUIC1lcSAnMScpIHsnTElHQURPJ30gZWxzZSB7J2Rlc2xpZ2Fkbyd9KSDCtyBzb20gJChpZiAoJG8uU29tIC1lcSAnMScpIHsnbGlnYWRvJ30gZWxzZSB7J211ZG8nfSkiCiAgICAgICAgaWYgKCRvLkZHIC1lcSAnMScpIHsgJHQgKz0gIiDCtyBnZXJhciBxdWFkcm9zIDJ4JChpZiAoJG8uRkdEZWJ1ZyAtZXEgJzEnKSB7JyAoZnBzIG5vIHTDrXR1bG8pJ30pIiB9CiAgICAgICAgaWYgKCRvLk1uayAtZXEgJzEnKSB7ICR0ICs9ICcgwrcgbW91c2UgZSB0ZWNsYWRvJyB9CiAgICAgICAgJHQgKz0gImByYG5WZXJzw6NvOiAkKCRrLmV4ZSksIGRlZmluaWRhIHBvciBxdWVtIG9yZ2FuaXphIG9zIHRlc3RlcyAobyBraXQgYmFpeGEgZSBjb25mZXJlIHNvemluaG8pLiIKICAgICAgICBpZiAoJHIuTm90YXMpIHsgJHQgKz0gImByYG4iICsgKCRyLk5vdGFzIC1qb2luICcgJykgfQogICAgICAgICRhdiA9IEdldC1Bdmlzb0hkZDsgaWYgKCRhdikgeyAkdCArPSAiYHJgbiRhdiIgfQogICAgICAgIHJldHVybiAkdAogICAgfQogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7CiAgICAgICAgJHQgPSBpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgeyAiTXVsdGlwbGF5ZXIgY29tbyAnJCgkby5Ob21lKSciIH0gZWxzZSB7ICdKb2dhcicgfQogICAgICAgICR0ICs9ICc6IHZlcnPDo28gcGFyYSBqb2dhciBkZWZpbmlkYSBwb3IgcXVlbSBvcmdhbml6YSBvcyB0ZXN0ZXMgKG8ga2l0IGJhaXhhIGUgY29uZmVyZSBzb3ppbmhvKS4nCiAgICAgICAgJHQgKz0gImByYG5TZSB1bWEgbWVkacOnw6NvIGVzdGl2ZXIgcm9kYW5kbywgbyBqb2dvIGFicmUgcXVhbmRvIGVsYSBhY2FiYXIgKGF0w6kgdW5zIDYgbWludXRvcykuIgogICAgICAgIHJldHVybiAkdAogICAgfQogICAgJGMgPSBHZXQtQ2hhbWFkYSAkbwogICAgJGltZyA9IHN3aXRjaCAoJG8uVXBzY2FsaW5nKSB7ICdwcm9wcmlhJyB7ICdlc2NhbGEgcHLDs3ByaWEgMi8zJyB9ICdjaGVpYScgeyAncmVzb2x1w6fDo28gY2hlaWEnIH0gJ3F1YWxpdHknIHsgJ0RMU1MgUXVhbGlkYWRlJyB9ICdiYWxhbmNlZCcgeyAnRExTUyBFcXVpbGlicmFkbycgfSAncGVyZm9ybWFuY2UnIHsgJ0RMU1MgRGVzZW1wZW5obycgfSB9CiAgICAkdCA9ICIkKGlmICgkby5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7Ik1VTFRJUExBWUVSIGNvbW8gJyQoJG8uTm9tZSknIMK3ICJ9KVNlcmllcyAkKCRvLkNvbnNvbGUpIMK3ICRpbWcgwrcgcmF5IHRyYWNpbmcgJChpZiAoJG8uUlQgLWVxICcxJykgeydMSUdBRE8nfSBlbHNlIHsnZGVzbGlnYWRvJ30pIMK3IHNvbSAkKGlmICgkYy5Db21Tb20pIHsnbGlnYWRvJ30gZWxzZSB7J211ZG8nfSkiCiAgICBpZiAoJG8uRkcgLWVxICcxJykgeyAkdCArPSAiYHJgbkdlcmHDp8OjbyBkZSBxdWFkcm9zIDJ4OiAkKCRyLlN1cG9ydGUuRmdUaXBvKSQoaWYgKCRvLkZHRGVidWcgLWVxICcxJykgeycgwrcgZnBzIHJlYWwgw5cgZ2VyYWRvIG5vIHTDrXR1bG8nfSkiIH0KICAgIGlmICgkby5DaGFvIC1lcSAnMScpIHsgJHQgKz0gJyDCtyBDSMODTyBBTFRFUk5BVElWTyAoZXhwZXJpbWVudGFsOiByaXNjbyBkZSBwZXJkZXIgYSBwbGFjYSBuYSBlbnRyYWRhIGRvIG11bmRvKScgfQogICAgaWYgKCRvLk1uayAtZXEgJzEnKSB7ICR0ICs9ICcgwrcgbW91c2UgZSB0ZWNsYWRvIChjdXJzb3IgcHJlc287IEFsdC1UYWIgc29sdGEpJyB9CiAgICAkdCArPSAiYHJgblZlcnPDo286ICQoJGMuQnVpbGQpICAoJCgkYy5FeGUpKSIKICAgIGlmICgkci5Ob3RhcykgeyAkdCArPSAiYHJgbiIgKyAoJHIuTm90YXMgLWpvaW4gJyAnKSB9CiAgICAkYXYgPSBHZXQtQXZpc29IZGQ7IGlmICgkYXYpIHsgJHQgKz0gImByYG4kYXYiIH0KICAgICR0Cn0KCmZ1bmN0aW9uIEZvcm1hdC1TaW11bGFjYW8oJHIpIHsKICAgICRvID0gJHIuT3Bjb2VzCiAgICAkbGluaGFzID0gQCgiTGF5b3V0OiAgICQoJEwuVGlwbykkKGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyIgKGtpdCAkKCRMLlZlcnNhbyksIHBhc3RhICQoJEwuUmFpeikpIn0pIiwgIk1vZG86ICAgICAkKCRvLk1vZG8pIikKICAgIGlmICgkby5Nb2RvIC1lcSAnY29tcG9uZW50ZXMnKSB7CiAgICAgICAgJHBzID0gR2V0LUVzdGFkb1BhY290ZXMKICAgICAgICBmb3JlYWNoICgkcGFjIGluICRQYWNvdGVzLlZhbHVlcykgewogICAgICAgICAgICBpZiAoJFBhY290ZSAtYW5kICRQYWNvdGUgLW5lICRwYWMuSWQpIHsgY29udGludWUgfQogICAgICAgICAgICAkZSA9ICRwc1skcGFjLklkXQogICAgICAgICAgICAkbGluaGFzICs9ICJQYWNvdGU6ICAgJCgkcGFjLk5vbWUpICQoJHBhYy5WZXJzYW8pICgkKCRwYWMuRmFicmljYW50ZSkpIOKAlCAkKCRwYWMuU2VydmUpIgogICAgICAgICAgICAkbGluaGFzICs9ICIgIEVzdGFkbzogICQoR2V0LVRleHRvUGFjb3RlICRwYWMgJGUpIgogICAgICAgICAgICAkbGluaGFzICs9ICIgIFBhc3RhOiAgICQoaWYgKCRlLkJpbikgeyRlLkJpbn0gZWxzZSB7JGUuRGVzdGlub30pIgogICAgICAgICAgICBpZiAoJGUuQXBsaWNhKSB7ICRsaW5oYXMgKz0gJyAgQm90w6NvOiAgIEJhaXhhciBkZXNsaWdhZG8gKG7Do28gc2UgYXBsaWNhIGEgZXN0YSBwbGFjYSknOyBjb250aW51ZSB9CiAgICAgICAgICAgIGlmICgtbm90ICRlLlBvZGUpIHsgJGxpbmhhcyArPSAiICBCb3TDo286ICAgQmFpeGFyIGRlc2xpZ2FkbyAoJCgkZS5Qb3JxdWUpKSI7IGNvbnRpbnVlIH0KICAgICAgICAgICAgJGxpbmhhcyArPSAiICBCb3TDo286ICAgJyQoaWYgKCRlLkVzdGFkbyAtZXEgJ29rJykgeydJbnN0YWxhZG8nfSBlbHNlaWYgKCRlLkVzdGFkbyAtZXEgJ2ludmFsaWRvJykgeydCYWl4YXIgZGUgbm92byd9IGVsc2UgeydCYWl4YXInfSknJChpZiAoJGUuRXN0YWRvIC1lcSAnb2snKSB7JyAoZGVzbGlnYWRvKSd9KSIKICAgICAgICAgICAgJGxpbmhhcyArPSAiICBBbnRlczogICB0ZWxhIGRlIGNvbnNlbnRpbWVudG86IGZhYnJpY2FudGUgJCgkcGFjLkZhYnJpY2FudGUpOyAkKCRwYWMuTm9tZSkgJCgkcGFjLlZlcnNhbyk7ICQoJHBhYy5UYW1hbmhvKTsgb3JpZ2VtICQoJHBhYy5PcmlnZW0pOyBkZXN0aW5vICQoJGUuRGVzdGlubyk7IgogICAgICAgICAgICAkbGluaGFzICs9ICIgICAgICAgICAgIGxpY2Vuw6dhICckKCRwYWMuTGljZW5jYSknICgkKCRwYWMuTGljZW5jYVVybCkpIGUgYSBjYWl4YSAnTGkgZSBhY2VpdG8nLiBTZW0gbyBhY2VpdGUsIG7Do28gYmFpeGEuIgogICAgICAgICAgICAkbGluaGFzICs9ICIgIEJhaXhhcmlhOiAkKCRlLkNvbWFuZG8pICAgKG9jdWx0bzsgc2HDrWRhIG51bSByZWdpc3RybyB0ZW1wb3LDoXJpbykiCiAgICAgICAgICAgICRsaW5oYXMgKz0gIiAgQ29uZmVyZTogU0hBLTI1NiBmaXhvJChpZiAoJHBhYy5JZCAtZXEgJ3N0cmVhbWxpbmUnKSB7JyBkbyB6aXAgZSd9KSBkZSBjYWRhIERMTCArIGFzc2luYXR1cmEgQXV0aGVudGljb2RlIGRlICckKCRwYWMuQXNzaW5hbnRlKSc7IHNlIGZhbGhhciwgbyBzY3JpcHQgYXBhZ2EgYSBwYXN0YSBiaW4kKGlmICgkTC5UaXBvIC1lcSAnbG9jYWwnKSB7JyBlIG8gbGF1bmNoZXIgYXBhZ2EgbyB6aXAgYmFpeGFkbyd9KSBlIG1vc3RyYSBvIGVycm8uIgogICAgICAgIH0KICAgICAgICAkbGluaGFzICs9ICdSZWRlOiAgICAgbmVuaHVtYSBuZXN0YSBzaW11bGHDp8OjbzsgbyBkb3dubG9hZCBzw7MgYWNvbnRlY2UgcGVsbyBib3TDo28sIGRlcG9pcyBkbyBhY2VpdGUuJwogICAgICAgIHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIgogICAgfQogICAgaWYgKCRvLk1vZG8gLWVxICdhdHVhbGl6YXInKSB7CiAgICAgICAgaWYgKCRMLlRpcG8gLWVxICdsb2NhbCcpIHsKICAgICAgICAgICAgJGV4ZVYgPSBpZiAoJEwuRXhlVW5pY28pIHsgJEwuRXhlVW5pY28gfSBlbHNlIHsgJEwuRXhlSm9nYXZlbCB9OyAkc2hhViA9IEdldC1TaGFFeGUgJGV4ZVY7ICR1ID0gKFJlYWQtUHJlcGFyYWRvKS51bHRpbW8KICAgICAgICAgICAgJGxpbmhhcyArPSAiTG9jYWw6ICAgIG7Do28gaMOhIGtpdCBwYXJhIGF0dWFsaXphcjsgYSBsaW5oYSBkbyB0b3BvIG1vc3RyYSBhIHZlcnPDo28gZG8gam9nbzogJChpZiAoJEwuRXhlVW5pY28pIHskTC5Ob21lVW5pY299IGVsc2UgeyRMLk5vbWVKb2dhdmVsfSkgKCQoaWYgKCRzaGFWKSB7JHNoYVYuU3Vic3RyaW5nKDAsIDE2KX0pKSIKICAgICAgICAgICAgJGxpbmhhcyArPSAiw5psdGltYTogICAkKGlmICgkdSkgeyIkKCR1LmV4ZSkgKCQoW3N0cmluZ10kdS5zaGEgLXJlcGxhY2UgJ14oLnsxNn0pLiokJywgJyQxJynigKYsICQoJHUucXVhbmRvKSkifSBlbHNlIHsnbmVuaHVtYSBhYmVydHVyYSByZWdpc3RyYWRhJ30pIgogICAgICAgICAgICAkbGluaGFzICs9ICJNdWRvdTogICAgJChpZiAoVGVzdC1FeGVNdWRvdURlc2RlVWx0aW1hIC1Tb0xlcikgeydTSU06IGF2aXNvICJtdWRvdSBkZXNkZSBhIMO6bHRpbWEgYWJlcnR1cmE6IHByZXBhcmUgZGUgbm92byInfSBlbHNlIHsnbsOjbyd9KSAgIChhIGphbmVsYSBncmF2YSBhIGFiZXJ0dXJhIGVtICRBcnFQcmVwYXJhZG87IGVzdGEgc2ltdWxhw6fDo28gbsOjbyBncmF2YSkiCiAgICAgICAgICAgIHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIgogICAgICAgIH0KICAgICAgICBpZiAoLW5vdCAkTC5UZW1BdHVhbGl6YXIpIHsgJGxpbmhhcyArPSAnQXR1YWxpemFyOiBlc3RlIGtpdCBhaW5kYSBuw6NvIHNlIGF0dWFsaXphIHBlbG8gbGF1bmNoZXIgKGNoZWdhIG5vIGtpdCAyMSkuJzsgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iIH0KICAgICAgICBpZiAoJGVudjpMQVVOQ0hFUl9BVFVBTElaQVJfRklOR0lETykgeyAkc2NyaXB0OkF0dUluZm8gPSAkZW52OkxBVU5DSEVSX0FUVUFMSVpBUl9GSU5HSURPIHwgQ29udmVydEZyb20tSnNvbiB9CiAgICAgICAgZWxzZSB7ICRzID0gQCgpOyB0cnkgeyAkcyA9ICYgcG93ZXJzaGVsbC5leGUgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtRmlsZSAkTC5Xb3JrZXIgLUF0dWFsaXphciB2ZXJpZmljYXIgMj4kbnVsbCB9IGNhdGNoIHt9OyAkc2NyaXB0OkF0dUluZm8gPSBSZWFkLUxpbmhhSnNvbiAkcyB9CiAgICAgICAgU2V0LURlY2lzYW9BdHVhbGl6YWNhbwogICAgICAgICRsaW5oYXMgKz0gIlZlcmlmaWNhcjogcG93ZXJzaGVsbCAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtQXR1YWxpemFyIHZlcmlmaWNhciAgIChuYSBqYW5lbGE6IGVtIHNlZ3VuZG8gcGxhbm8sIHRldG8gZGUgJFRldG9WZXJpZmljYXIgcykiCiAgICAgICAgJGxpbmhhcyArPSAiUmVzcG9zdGE6ICQoaWYgKCRzY3JpcHQ6QXR1SW5mbykgeyRzY3JpcHQ6QXR1SW5mbyB8IENvbnZlcnRUby1Kc29uIC1Db21wcmVzc30gZWxzZSB7JyhuZW5odW1hKSd9KSIKICAgICAgICAkbGluaGFzICs9ICJFc3RhZG86ICAgJChHZXQtVGV4dG9BdHVhbGl6YWNhbykiCiAgICAgICAgJGxpbmhhcyArPSBzd2l0Y2ggKCRzY3JpcHQ6QXR1RXN0YWRvKSB7CiAgICAgICAgICAgICdhdHVhbGl6YXInICB7ICJGYXJpYTogICAgcG93ZXJzaGVsbCAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtQXR1YWxpemFyIGFwbGljYXIgKG9jdWx0bzsgbyBib3TDo28gSk9HQVIgZmljYSB0cmF2YWRvKS4gUGVsbyByZXN1bHRhZG86IGFwbGljYWRhID0gcmVhYnJlIHBlbG8gJChKb2luLVBhdGggJEwuUmFpeiAnbGF1bmNoZXIuY21kJykgZSBmZWNoYSBlc3RhIGphbmVsYSAoYSBub3ZhIG1vc3RyYSAnYXR1YWxpemFkbyBhZ29yYSBkZSBOIHBhcmEgTScpOyBhZGlhZGEgLyBwZWxvX2FnZW50ZSA9IG1vc3RyYSBhIGZyYXNlIGRvIGtpdCBlIHNlZ3VlIG5vcm1hbDsgcmVjdXNhZGEgPSBtb3N0cmEgbyBtb3Rpdm8uIiB9CiAgICAgICAgICAgICdhdmlzbycgICAgICB7ICdGYXJpYTogICAgbmFkYSBhZ29yYSAobsOjbyBjb3J0YSBhIG1lZGnDp8Ojbyk7IG1vc3RyYSBhIGZyYXNlIGRvIGtpdCBlIHNlZ3VlIG5vcm1hbC4nIH0KICAgICAgICAgICAgJ2F0dWFsaXphZG8nIHsgJ0ZhcmlhOiAgICBuYWRhLicgfQogICAgICAgICAgICBkZWZhdWx0ICAgICAgeyAnRmFyaWE6ICAgIG5hZGE7IG1vc3RyYSBvIG1vdGl2bywgZGlzY3JldG8sIGUgc2VndWUgY29tIGEgdmVyc8OjbyBhdHVhbC4nIH0KICAgICAgICB9CiAgICAgICAgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iCiAgICB9CiAgICBpZiAoJG8uTW9kbyAtZXEgJ3ByZXBhcmFyJykgewogICAgICAgIGlmICgkTC5UaXBvIC1uZSAnbG9jYWwnKSB7CiAgICAgICAgICAgICRlID0gR2V0LVByZXBhcm8gJycgJycKICAgICAgICAgICAgJGxpbmhhcyArPSAiRXN0YWRvOiAgICQoR2V0LVRleHRvUHJlcGFybyAkZSkiCiAgICAgICAgICAgIGlmICgtbm90ICRMLlRlbVByZXBhcmFyIC1vciAtbm90ICRlLlBvZGUpIHsgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iIH0KICAgICAgICAgICAgJGxpbmhhcyArPSAiQm90w6NvOiAgICBwb3dlcnNoZWxsIC1GaWxlICckKCRMLldvcmtlciknIC1QcmVwYXJhckpvZ28gaW5pY2lhciAgIChvY3VsdG87IDAgY29tZcOnb3UsIDMgc2VtIHBhc3RhcywgNCBtZWRpw6fDo28vam9nbywgNSBqw6Egcm9kYW5kbykiCiAgICAgICAgICAgICRsaW5oYXMgKz0gIlBhdXNhcjogICBwb3dlcnNoZWxsIC1GaWxlICckKCRMLldvcmtlciknIC1QcmVwYXJhckpvZ28gcGF1c2FyIgogICAgICAgICAgICAkbGluaGFzICs9ICJKYW5lbGE6ICAgYWNvbXBhbmhhICctUHJlcGFyYXJKb2dvIGVzdGFkbycgYSBjYWRhIH4yIHMgKGV0YXBhLCBmZWl0b3MvdG90YWwsIHRlbXBvKTsgbyBsYXVuY2hlciBuw6NvIHJvZGEgbyBleGUgbmVtIG1leGUgbm8gY2FjaGUgZG8ga2l0IgogICAgICAgICAgICAkbGluaGFzICs9ICJFdGFwYXM6ICAgc2hhZGVycyQoaWYgKCRlLkhpc3RvcmljbykgeycgKyB3YXJtIC0tdXNlZCAoaMOhIGhpc3TDs3JpY28pJ30gZWxzZSB7JyAod2FybSBzw7MgcXVhbmRvIGhvdXZlciBwYXJ0aWRhcyknfSk7IGV4ZSAkKCRlLk5vbWUpICQoaWYgKCRlLlNoYSkgeyRlLlNoYS5TdWJzdHJpbmcoMCwgW01hdGhdOjpNaW4oMTYsICRlLlNoYS5MZW5ndGgpKSArICfigKYnfSkiCiAgICAgICAgICAgIHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIgogICAgICAgIH0KICAgICAgICAkYyA9IEdldC1DaGFtYWRhICRvOyAkZSA9IEdldC1QcmVwYXJvICRjLkV4ZSAkYy5CdWlsZAogICAgICAgICRsaW5oYXMgKz0gIkV4ZTogICAgICAkKCRjLkV4ZSkgICgkKCRjLkJ1aWxkKTsgU0hBLTI1NiAkKGlmICgkZS5TaGEpIHskZS5TaGEuU3Vic3RyaW5nKDAsIDE2KSArICfigKYnfSBlbHNlIHsnPyd9KSkiCiAgICAgICAgJGxpbmhhcyArPSAiRXN0YWRvOiAgICQoR2V0LVRleHRvUHJlcGFybyAkZSkiCiAgICAgICAgaWYgKC1ub3QgJGUuUG9kZSkgeyByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIgfQogICAgICAgICRsaW5oYXMgKz0gIkNhY2hlOiAgICAkKCRMLkNhY2hlRGlyKSAgIChoaXN0w7NyaWNvIGRlIHBhcnRpZGFzOiAkKGlmICgkZS5IaXN0b3JpY28pIHsnc2ltJ30gZWxzZSB7J27Do28nfSkpIgogICAgICAgICRsaW5oYXMgKz0gIlRyaW5jbzogICBwZWdhICQoJEwuVHJpbmNvKSBhbnRlcyAoc8OzIHNlIGxpdnJlIGUgc2VtIHZpY3RvcnkuZXhlIHZpdm8pOyBzb2x0YSBhbyB0ZXJtaW5hciBvdSBwYXVzYXIiCiAgICAgICAgJGxpbmhhcyArPSAnQW1iaWVudGU6IHPDsyBWSUNUT1JZX0NBQ0hFX0RJUiBlIFZJQ1RPUllfR0FNRV9ESVIgKG5lbmh1bWEgVklDVE9SWV8qIGhlcmRhZGEpOyBwcmlvcmlkYWRlIGFiYWl4byBkbyBub3JtYWwnCiAgICAgICAgJG4gPSAxCiAgICAgICAgZm9yZWFjaCAoJGV0IGluIEdldC1QbGFub1ByZXBhcm8gJGUpIHsKICAgICAgICAgICAgJGxpbmhhcyArPSAiRXRhcGEgJHtufTogICYgJyQoJGMuRXhlKScgJCgoR2V0LUFyZ3NFdGFwYSAkZXQpIC1qb2luICcgJykgICAkKGlmICgkZXQgLWVxICdzaGFkZXJzJykgeyIodHJhZHV6IH4kKCRlLlRvdGFsU2hhZGVycykgc2hhZGVyczsgfjIgbWluIGFxdWkpIn0gZWxzZSB7JyhwaXBlbGluZXMgcXVlIHBhcnRpZGFzIGFudGVyaW9yZXMgdXNhcmFtKSd9KSI7ICRuKysKICAgICAgICB9CiAgICAgICAgaWYgKC1ub3QgJGUuSGlzdG9yaWNvKSB7ICRsaW5oYXMgKz0gJ1B1bGE6ICAgICB3YXJtIC0tdXNlZCAobyBjYWNoZSBhaW5kYSBuw6NvIHRlbSBwYXJ0aWRhczsgZmljYSBwYXJhIGRlcG9pcyBkZSBqb2dhciknIH0KICAgICAgICAkbGluaGFzICs9ICJNYXJjYTogICAgJEFycVByZXBhcmFkbyAgKHNoYSBkbyBleGUgKyBjYWNoZTsgZXhlIG5vdm8gPSBwcmVwYXJhciBkZSBub3ZvKSIKICAgICAgICAkbGluaGFzICs9ICdQYXVzYXI6ICAgZW5jZXJyYSBvIHByb2Nlc3NvIChlIG9zIGZpbGhvcykgZSBzb2x0YSBvIHRyaW5jbzsgQ29udGludWFyIHJvZGEgYSBldGFwYSBkZSBub3ZvLCBwdWxhbmRvIG8gcXVlIG8gY2FjaGUgasOhIHRlbScKICAgICAgICByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIKICAgIH0KICAgIGlmICgkby5Nb2RvIC1lcSAnYWp1ZGFyJykgewogICAgICAgICRlID0gR2V0LUVzdGFkb0FqdWRhCiAgICAgICAgaWYgKC1ub3QgJGUuRGlzcG9uaXZlbCkgeyAkbGluaGFzICs9ICJJbmRpc3BvbsOtdmVsOiAkKCRlLlBvcnF1ZSkuIjsgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iIH0KICAgICAgICAkbGluaGFzICs9ICJFc3RhZG86ICAgJCgkZS5UZXh0bykkKGlmICgkZS5FcnJvKSB7IiAow7psdGltbyBlcnJvOiAkKCRlLkVycm8pKSJ9KSIKICAgICAgICAkYWNhbyA9IGlmICgkQWp1ZGEpIHsgJEFqdWRhIH0gZWxzZSB7ICRlLkFjYW8gfQogICAgICAgIGlmICgkYWNhbyAtZXEgJ2VudHJhcicgLWFuZCAkZS5Ob3ZvKSB7CiAgICAgICAgICAgICRsaW5oYXMgKz0gIkNsYXNzZTogICBlc3RlIFBDIGFpbmRhIG7Do28gcGFydGljaXBhIChzZW0gdG9rZW4pLiAnRW50cmFyIG5hIGZpbGEnIGFicmUgYSB0ZWxhICckVHh0QWJlcnRvVGl0dWxvJyBjb20gW1BhcnRpY2lwYXJdIFtUZW5obyB1bSBjb252aXRlXSBbQWdvcmEgbsOjb10uIgogICAgICAgICAgICAkbGluaGFzICs9ICgkVHh0QWJlcnRvIC1zcGxpdCAiYHJgbiIgfCBXaGVyZS1PYmplY3QgeyAkXyB9IHwgRm9yRWFjaC1PYmplY3QgeyAiICB8ICRfIiB9KQogICAgICAgICAgICAkYWNhbyA9ICdwYXJ0aWNpcGFyJwogICAgICAgIH0KICAgICAgICBzd2l0Y2ggKCRhY2FvKSB7CiAgICAgICAgICAgICdwYXJ0aWNpcGFyJyAgewogICAgICAgICAgICAgICAgaWYgKC1ub3QgJEwuVGVtQWJyaXIpIHsgJGxpbmhhcyArPSAnUGFydGljaXBhcjogZXN0ZSBraXQgbsOjbyB0ZW0gbyBtb2RvIHNlbSBjb252aXRlIChwcmVjaXNhIGRvIGtpdCAxOCkuJzsgYnJlYWsgfQogICAgICAgICAgICAgICAgJGxpbmhhcyArPSAiUGFzdGFzOiAgICQoaWYgKCRlLlBhc3Rhcykgeydqb2dvIGUgdHJhYmFsaG8gasOhIGNvbmZpZ3VyYWRvcyBubyBraXQnfSBlbHNlIHsnZmFsdGFtOiBhIGphbmVsYSBwZWRlIGEgcGFzdGEgZG8gam9nbyBhbnRlcyAodHJhYmFsaG8gPSBwYWRyw6NvIGRvIGtpdCknfSkiCiAgICAgICAgICAgICAgICAkcGogPSBpZiAoJEpvZ28pIHsgJEpvZ28gfSBlbHNlaWYgKCRlLlBhc3RhcykgeyAnJyB9IGVsc2UgeyAnPHBhc3RhIGVzY29saGlkYSBuYSBqYW5lbGE+JyB9CiAgICAgICAgICAgICAgICBpZiAoJEpvZ28gLWFuZCAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoIChKb2luLVBhdGggJEpvZ28gJEpvZ29FeGUpKSkgeyAkbGluaGFzICs9ICJQYXJ0aWNpcGFyOiByZWN1c2FkbyBhbnRlcyBkZSBjaGFtYXIgbyBraXQ6ICckSm9nbycgbsOjbyB0ZW0gbyAkSm9nb0V4ZS4iOyBicmVhayB9CiAgICAgICAgICAgICAgICAkbGluaGFzICs9ICJQYXJ0aWNpcGFyOiBwb3dlcnNoZWxsIC1GaWxlICckKCRMLldvcmtlciknIC1BZ2VudGUgYWJyaXIkKGlmICgkcGopIHsiIC1Kb2dvICckcGonIn0pICAgKG9jdWx0bzsgJChpZiAoJHBqKSB7Im8gbGF1bmNoZXIgY29uZmVyZSBvICRKb2dvRXhlIG5hIHBhc3RhOyAifSlzZW0gLVRyYWJhbGhvID0gcGFkcsOjbyBkbyBraXQpIgogICAgICAgICAgICAgICAgJGxpbmhhcyArPSAnUmVzdWx0YWRvOiBzYcOtZGEgMCA9IG5hIGZpbGE7IDMgPSBmYWx0YSBhIHBhc3RhIGRvIGpvZ287IDQgPSBpbnNjcmnDp8O1ZXMgc2VtIGNvbnZpdGUgZmVjaGFkYXM7IDUgPSBsaXN0YSBkZSBlc3BlcmEgKG8ga2l0IHRlbnRhIGRlIG5vdm8gYSBjYWRhIDMwIG1pbiknCiAgICAgICAgICAgICAgICAkbGluaGFzICs9ICJDb252aXRlOiAgYm90w6NvICdUZW5obyB1bSBjb252aXRlJyA9IFN0YXJ0LVByb2Nlc3MgJyQoJEwuQ21kSW5pY2lhciknIgogICAgICAgICAgICB9CiAgICAgICAgICAgICdjb252aXRlJyAgICAgeyAkbGluaGFzICs9ICJDb252aXRlOiAgU3RhcnQtUHJvY2VzcyAnJCgkTC5DbWRJbmljaWFyKScgICAoY29uc29sZSBkbyBraXQ6IHBhc3RhcyBlIGNvbnZpdGUpIiB9CiAgICAgICAgICAgICdlbnRyYXInICAgICAgeyBpZiAoLW5vdCAkZS5Db25maWd1cmFkbykgeyAkbGluaGFzICs9ICJFbnRyYXI6ICAgU3RhcnQtUHJvY2VzcyAnJCgkTC5DbWRJbmljaWFyKScgICAocHJpbWVpcmEgY29uZmlndXJhw6fDo28gbm8gY29uc29sZSBkbyBraXQpIiB9CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBlbHNlIHsgJGxpbmhhcyArPSAiRW50cmFyOiAgIHBvd2Vyc2hlbGwgLUZpbGUgJyQoJEwuV29ya2VyKScgLUFnZW50ZSBsaWdhciAgIChvIGtpdCBhYnJlIG8gYWdlbnRlIG1pbmltaXphZG8sIGlndWFsIGFvIGluaWNpYXIuY21kKSIgfSB9CiAgICAgICAgICAgICdzYWlyJyAgICAgICAgeyAkbGluaGFzICs9ICJTYWlyOiAgICAgcG93ZXJzaGVsbCAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtQWdlbnRlIGRlc2xpZ2FyICAgKGxpbXBvOiAkKGlmICgkZS5NZWRpbmRvKSB7J3Rlcm1pbmEgYSBtZWRpw6fDo28gYXR1YWwsIGVudmlhIG8gcmVzdWx0YWRvIGUgc2FpIHNvemluaG8nfSBlbHNlIHsnc2FpIGVtIH4xIHMnfSkpIiB9CiAgICAgICAgICAgICdjb250aW51YXInICAgeyAkbGluaGFzICs9ICJDb250aW51YXI6IHBvd2Vyc2hlbGwgLUZpbGUgJyQoJEwuV29ya2VyKScgLUFnZW50ZSBsaWdhciAgIChjYW5jZWxhIGEgc2HDrWRhOyBzZWd1ZSBuYSBmaWxhKSIgfQogICAgICAgICAgICAncGFyYXItYWdvcmEnIHsgJGxpbmhhcyArPSAiUGFyYXIgYWdvcmE6IHBvd2Vyc2hlbGwgLUZpbGUgJyQoJEwuV29ya2VyKScgLUFnZW50ZSBwYXJhci1hZ29yYSAgIChzw7MgY29tIGNvbmZpcm1hw6fDo286IGZlY2hhIG8gam9nbywgYSBtZWRpw6fDo28gZW0gYW5kYW1lbnRvIMOpIGRlc2NhcnRhZGEgZSBhIHRhcmVmYSB2b2x0YSBwYXJhIGEgZmlsYSkiIH0KICAgICAgICAgICAgZGVmYXVsdCAgICAgICB7ICRsaW5oYXMgKz0gJ0JvdMOjbzogICAgYWd1YXJkYW5kbyBvIGtpdCB0ZXJtaW5hciBkZSBwYXJhcicgfQogICAgICAgIH0KICAgICAgICBpZiAoJGUuUG9kZVBhcmFyQWdvcmEgLWFuZCAkYWNhbyAtbmUgJ3BhcmFyLWFnb3JhJykgeyAkbGluaGFzICs9ICJUYW1iw6ltOiAgIGJvdMOjbyAnUGFyYXIgYWdvcmEnID0gLUFnZW50ZSBwYXJhci1hZ29yYSAoY29tIGNvbmZpcm1hw6fDo287IGRlc2NhcnRhIGEgbWVkacOnw6NvIGVtIGFuZGFtZW50bykiIH0KICAgICAgICByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIKICAgIH0KICAgIGlmICgkby5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7CiAgICAgICAgJGYgPSBHZXQtTXBGYWx0YTsgaWYgKCRmKSB7ICRsaW5oYXMgKz0gIkluZGlzcG9uw612ZWw6ICRmLiI7IHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIiB9CiAgICAgICAgaWYgKCRvLk5vbWUgLW5vdG1hdGNoICRSZWdleE5vbWUpIHsgJGxpbmhhcyArPSAiTm9tZSBpbnbDoWxpZG86ICckKCRvLk5vbWUpJyAoMSBhIDI0IGxldHJhcyBzZW0gYWNlbnRvLCBuw7ptZXJvcywgZXNwYcOnbywgXyBvdSAtKS4iOyByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIgfQogICAgICAgICRsaW5oYXMgKz0gIk5vbWU6ICAgICAkKCRvLk5vbWUpIjsgJGxpbmhhcyArPSAiQXZpc286ICAgICRUeHRSZWRlTXAiCiAgICB9CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsKICAgICAgICAka28gPSBUZXN0LUtpdE9wY29lcwogICAgICAgICRsaW5oYXMgKz0gIkFicmU6ICAgICBwb3dlcnNoZWxsIC1Ob1Byb2ZpbGUgLUV4ZWN1dGlvblBvbGljeSBCeXBhc3MgLUZpbGUgJyQoJEwuV29ya2VyKScgLUpvZ2FyJChpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgeyIgLU9ubGluZSAtTm9tZU9ubGluZSAnJCgkby5Ob21lKScifSkkKGlmICgka28pIHsnICcgKyAoKEdldC1BcmdzT3Bjb2VzS2l0ICRvKSAtam9pbiAnICcpfSkgICAoamFuZWxhIGRlIGNvbnNvbGUgZG8ga2l0KSIKICAgICAgICBpZiAoJGtvKSB7CiAgICAgICAgICAgICRrID0gR2V0LU9wY29lc0tpdAogICAgICAgICAgICAkbGluaGFzICs9ICJWZXJzw6NvOiAgICQoJGsuZXhlKSAodmVtIGRvIHNlcnZpZG9yIGRvIGtpdCwgY29uZmVyaWRhIHBvciBoYXNoIGUgYXNzaW5hdHVyYSk7IG9ww6fDtWVzIGVzY29saGlkYXMgYXF1aSwgdmFsaWRhZGFzIGRlIG5vdm8gcGVsbyBraXQiCiAgICAgICAgICAgICRsaW5oYXMgKz0gIkFjZWl0YTogICBjb25zb2xlICQoQCgkay5hY2VpdGEuY29uc29sZSkgLWpvaW4gJy8nKTsgaW1hZ2VtICQoQCgkay5hY2VpdGEudXBzY2FsaW5nKSAtam9pbiAnLycpOyBSVCAkKGlmICgkay5hY2VpdGEucnQpIHsnc2ltJ30gZWxzZSB7J27Do28nfSk7IEZHICQoaWYgKCRrLmFjZWl0YS5mZykgeydzaW0nfSBlbHNlIHsnbsOjbyd9KTsgbW91c2UgZSB0ZWNsYWRvICQoaWYgKCRrLmFjZWl0YS5tbmspIHsnc2ltJ30gZWxzZSB7J27Do28nfSkiCiAgICAgICAgICAgIGZvcmVhY2ggKCRuIGluICRyLk5vdGFzKSB7ICRsaW5oYXMgKz0gIkFqdXN0ZTogICAkbiIgfQogICAgICAgIH0gZWxzZSB7ICRsaW5oYXMgKz0gJ1ZlcnPDo28vb3DDp8O1ZXM6IGFzIG1hcmNhZGFzIHBhcmEgam9nYXIgbm8gc2Vydmlkb3IgZG8ga2l0ICgvYXBpL2pvZ2F2ZWwpLCBjb25mZXJpZGFzIHBvciBoYXNoIGUgYXNzaW5hdHVyYS4nIH0KICAgICAgICAkYXYgPSBHZXQtQXZpc29IZGQ7IGlmICgkYXYpIHsgJGxpbmhhcyArPSAiQXZpc286ICAgICRhdiIgfQogICAgICAgICRsaW5oYXMgKz0gIlJlZGU6ICAgICAkVHh0S2l0U2Vydmlkb3IiCiAgICAgICAgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iCiAgICB9CiAgICAkYyA9IEdldC1DaGFtYWRhICRvCiAgICAkbGluaGFzICs9IEAoIkV4ZTogICAgICAkKCRjLkV4ZSkiLCAiQnVpbGQ6ICAgICQoJGMuQnVpbGQpIiwgIkNvbnNvbGU6ICAkKCRjLkNvbnNvbGUpIiwgIlNvbTogICAgICAkKGlmICgkYy5Db21Tb20pIHsnbGlnYWRvICgtQ29tU29tKSd9IGVsc2UgeydtdWRvJ30pIikKICAgICRsaW5oYXMgKz0gIkNvbWFuZG86ICAmICQoJEwuVGVzdGFyKSAtU2VtVGVjbGFzJChpZiAoJGMuQ29tU29tKSB7JyAtQ29tU29tJ30pIC1TZWd1bmRvcyAxNDQwMCAtTm9tZSAnam9nby11c3VhcmlvLWxhdW5jaGVyJyAtQ29uc29sZSAnJCgkYy5Db25zb2xlKScgLUV4ZSAnJCgkYy5FeGUpJyAtRXh0cmEgYCR6IC1QcmludCBAKCkiCiAgICBpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgeyAkbGluaGFzICs9ICJEZXBvaXM6ICAgcXVhbmRvIG8gdmljdG9yeS5leGUgY2FycmVnYXIgYSBpbWFnZW0gZG8gam9nbzogJiAnJCgkTC5NcFNjcmlwdCknIC1Ob21lICckKCRvLk5vbWUpJyAgIChzZWdyZWRvIGxpZG8gcGVsbyBwcsOzcHJpbyBzY3JpcHQ7IGxvZyBlbSAkKCRMLk1wTG9nKSkiIH0KICAgIGZvcmVhY2ggKCRuIGluICRyLk5vdGFzKSB7ICRsaW5oYXMgKz0gIkFqdXN0ZTogICAkbiIgfQogICAgJGF2ID0gR2V0LUF2aXNvSGRkOyBpZiAoJGF2KSB7ICRsaW5oYXMgKz0gIkF2aXNvOiAgICAkYXYiIH0KICAgICRsaW5oYXMgKz0gIlZhcmnDoXZlaXMgKCQoJGMuRXh0cmEuQ291bnQpKToiCiAgICAkbGluaGFzICs9ICgkYy5FeHRyYS5LZXlzIHwgU29ydC1PYmplY3QgfCBGb3JFYWNoLU9iamVjdCB7ICIgICRfPSQoJGMuRXh0cmFbJF9dKSIgfSkKICAgICRsaW5oYXMgLWpvaW4gImByYG4iCn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSB0cmluY28gKGxheW91dCBsb2NhbCkKZnVuY3Rpb24gR2V0LUV4ZWN1dG9yIHsKICAgIEAoR2V0LUNpbUluc3RhbmNlIFdpbjMyX1Byb2Nlc3MgLUZpbHRlciAiTmFtZT0ncG93ZXJzaGVsbC5leGUnIiAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSB8CiAgICAgICAgV2hlcmUtT2JqZWN0IHsgJF8uQ29tbWFuZExpbmUgLWxpa2UgJypsYXVuY2hlci5wczEqLUV4ZWN1dGFyKicgLWFuZCAkXy5Qcm9jZXNzSWQgLW5lICRQSUQgfSkKfQojIFRyaW5jbyBxdWUgZXN0ZSBsYXVuY2hlciBkZWl4b3UgcGFyYSB0csOhcyAoamFuZWxhIGZlY2hhZGEgbm8gWCk6IHNlbSBqb2dvIGUgc2VtIGV4ZWN1dG9yIHZpdm9zLCDDqSBub3NzbyBlIHBvZGUgc2Fpci4KZnVuY3Rpb24gQ2xlYXItVHJpbmNvVmVsaG8gewogICAgJHQgPSBHZXQtQ29udGVudCAkTC5UcmluY28gLVJhdyAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgaWYgKCR0IC1saWtlICIkTWFyY2EqIiAtYW5kIC1ub3QgKEdldC1Qcm9jZXNzIHZpY3RvcnkgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpIC1hbmQgLW5vdCAoR2V0LUV4ZWN1dG9yKSkgeyBSZW1vdmUtSXRlbSAkTC5UcmluY28gLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfQp9CiMgRGV2b2x2ZSAnJyBzZSBwZWdvdSBvIHRyaW5jbyAoY29tIG8gdG9rZW4gZGVudHJvKSwgc2Vuw6NvIG8gbW90aXZvLgpmdW5jdGlvbiBMb2NrLVBsYWNhKCR0b2spIHsKICAgIENsZWFyLVRyaW5jb1ZlbGhvCiAgICBpZiAoR2V0LVByb2Nlc3MgdmljdG9yeSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSkgeyByZXR1cm4gJ08gam9nbyAodmljdG9yeS5leGUpIGrDoSBlc3TDoSBhYmVydG8g4oCUIHBvZGUgc2VyIHZvY8OqIGpvZ2FuZG8gb3UgdW0gdGVzdGUgZGUgb3V0cmEgc2Vzc8Ojby4gRmVjaGUtbyBvdSBlc3BlcmUgdGVybWluYXIuJyB9CiAgICBpZiAoVGVzdC1QYXRoICRMLlRyaW5jbykgeyByZXR1cm4gIkEgcGxhY2EgZXN0w6EgcmVzZXJ2YWRhIHBvciBvdXRybyB0ZXN0ZTpgcmBuJCgoR2V0LUNvbnRlbnQgJEwuVHJpbmNvIC1SYXcgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpLlRyaW0oKSlgcmBuRXNwZXJlIHRlcm1pbmFyIGUgdGVudGUgZGUgbm92by4iIH0KICAgIHRyeSB7IE5ldy1JdGVtIC1JdGVtVHlwZSBGaWxlICRMLlRyaW5jbyAtVmFsdWUgIiRNYXJjYSBkZXNkZSAkKEdldC1EYXRlIC1Gb3JtYXQgJ2RkL01NIEhIOm1tJykgWyR0b2tdIiAtRXJyb3JBY3Rpb24gU3RvcCB8IE91dC1OdWxsOyByZXR1cm4gJycgfQogICAgY2F0Y2ggeyByZXR1cm4gJ091dHJhIHNlc3PDo28gcmVzZXJ2b3UgYSBwbGFjYSBhZ29yYSBtZXNtby4gVGVudGUgZGUgbm92byBlbSBpbnN0YW50ZXMuJyB9Cn0KZnVuY3Rpb24gVGVzdC1UcmluY29NZXUoJHRvaykgeyAkdCA9IEdldC1Db250ZW50ICRMLlRyaW5jbyAtUmF3IC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlOyBbYm9vbF0oJHQgLWFuZCAkdC5TdGFydHNXaXRoKCRNYXJjYSkgLWFuZCAkdC5Db250YWlucygiWyR0b2tdIikpIH0gICAjIENvbnRhaW5zOiAnWycgw6kgY3VyaW5nYSBubyAtbGlrZQpmdW5jdGlvbiBVbmxvY2stUGxhY2EoJHRvaykgeyBpZiAoVGVzdC1UcmluY29NZXUgJHRvaykgeyBSZW1vdmUtSXRlbSAkTC5UcmluY28gLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfSB9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gZG93bmxvYWQgZGUgY29tcG9uZW50ZSAoc8OzIGRlcG9pcyBkbyBhY2VpdGUgbmEgamFuZWxhKQojIERldm9sdmUgJycgc2UgaW5pY2lvdSAobyByZWzDs2dpbyBkYSBqYW5lbGEgYWNvbXBhbmhhICRzY3JpcHQ6QmFpeGFuZG8pLCBzZW7Do28gYSBtZW5zYWdlbS4KZnVuY3Rpb24gU3RhcnQtQmFpeGFyKFtzdHJpbmddJGlkKSB7CiAgICBpZiAoJHNjcmlwdDpCYWl4YW5kbykgeyByZXR1cm4gJ0rDoSB0ZW0gdW0gZG93bmxvYWQgZW0gYW5kYW1lbnRvOyBlc3BlcmUgZWxlIHRlcm1pbmFyLicgfQogICAgJHNjcmlwdDpQYWNDYWNoZSA9ICRudWxsOyAkZSA9IChHZXQtRXN0YWRvUGFjb3RlcylbJGlkXQogICAgaWYgKCRlLkFwbGljYSkgeyByZXR1cm4gIk7Do28gc2UgYXBsaWNhIGEgZXN0YSBwbGFjYTogJCgkZS5BcGxpY2EpLiIgfQogICAgaWYgKC1ub3QgJGUuUG9kZSkgeyByZXR1cm4gIkluZGlzcG9uw612ZWw6ICQoJGUuUG9ycXVlKS4iIH0KICAgICRsb2cgPSBKb2luLVBhdGggJGVudjpURU1QICJsYXVuY2hlci1iYWl4YXItJGlkLmxvZyI7IFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkbG9nIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsgJGEgPSBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJCgkTC5Xb3JrZXIpYCIiLCAnLUJhaXhhcicsICRpZCwgJy1BY2VpdG9MaWNlbmNhJykgfQogICAgZWxzZSB7CiAgICAgICAgJHNjciA9IGlmICgkaWQgLWVxICdzdHJlYW1saW5lJykgeyAkTC5CYWl4YXJTdHJlYW1saW5lIH0gZWxzZSB7ICRMLkJhaXhhckZpZGVsaXR5RlggfQogICAgICAgICRhID0gQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiRzY3JgIiIsICctRGVzdGlubycsICJgIiQoJGUuRGVzdGlubylgIiIpCiAgICB9CiAgICB0cnkgeyAkcCA9IFN0YXJ0LVByb2Nlc3MgcG93ZXJzaGVsbC5leGUgLVdpbmRvd1N0eWxlIEhpZGRlbiAtV29ya2luZ0RpcmVjdG9yeSAkZW52OlRFTVAgLUFyZ3VtZW50TGlzdCAkYSAtUmVkaXJlY3RTdGFuZGFyZE91dHB1dCAkbG9nIC1QYXNzVGhydSAtRXJyb3JBY3Rpb24gU3RvcCB9CiAgICBjYXRjaCB7IHJldHVybiAiRmFsaG91IGFvIGluaWNpYXIgbyBkb3dubG9hZDogJCgkXy5FeGNlcHRpb24uTWVzc2FnZSkiIH0KICAgIHRyeSB7IFt2b2lkXSRwLkhhbmRsZSB9IGNhdGNoIHt9ICAgIyBzZW0gZ3VhcmRhciBvIEhhbmRsZSBvIFBTIDUuMSBwZXJkZSBvIEV4aXRDb2RlCiAgICAkc2NyaXB0OkJhaXhhbmRvID0gW3BzY3VzdG9tb2JqZWN0XUB7IElkID0gJGlkOyBQcm9jID0gJHA7IExvZyA9ICRsb2c7IERlc3Rpbm8gPSAkZS5EZXN0aW5vIH0KICAgICcnCn0KIyBDaGFtYWRvIHF1YW5kbyBvIHByb2Nlc3NvIGRvIGRvd25sb2FkIHRlcm1pbmEuIERldm9sdmUgYSBtZW5zYWdlbSBmaW5hbCAob2sgb3UgbyBlcnJvKS4KZnVuY3Rpb24gQ29tcGxldGUtQmFpeGFyIHsKICAgICRiID0gJHNjcmlwdDpCYWl4YW5kbzsgJHNjcmlwdDpCYWl4YW5kbyA9ICRudWxsOyAkc2NyaXB0OlBhY0NhY2hlID0gJG51bGwKICAgIFJlcXVlc3QtT3Bjb2VzS2l0ICAgIyB1bSBjb21wb25lbnRlIG5vdm8gcG9kZSBsaWJlcmFyIERMU1MvRkc6IG8ga2l0IHJlZmF6IGEgbGlzdGEgZGUgb3DDp8O1ZXMKICAgICRwYWMgPSAkUGFjb3Rlc1skYi5JZF07ICRjID0gJGIuUHJvYy5FeGl0Q29kZQogICAgJG9lbSA9IFtUZXh0LkVuY29kaW5nXTo6R2V0RW5jb2RpbmcoW0dsb2JhbGl6YXRpb24uQ3VsdHVyZUluZm9dOjpDdXJyZW50Q3VsdHVyZS5UZXh0SW5mby5PRU1Db2RlUGFnZSkKICAgICR1bHQgPSAnJzsgdHJ5IHsgJHVsdCA9IEAoW0lPLkZpbGVdOjpSZWFkQWxsTGluZXMoJGIuTG9nLCAkb2VtKSB8IFdoZXJlLU9iamVjdCB7ICRfLlRyaW0oKSB9KSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMSB9IGNhdGNoIHt9CiAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJGIuTG9nIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICBpZiAoJGMgLWVxIDApIHsKICAgICAgICAkZSA9IChHZXQtRXN0YWRvUGFjb3RlcylbJGIuSWRdCiAgICAgICAgaWYgKCRlLkVzdGFkbyAtZXEgJ29rJykgeyByZXR1cm4gIiQoJHBhYy5Ob21lKSAkKCRwYWMuVmVyc2FvKSBpbnN0YWxhZG8gZSBjb25mZXJpZG8uIiB9CiAgICAgICAgcmV0dXJuICJPIGRvd25sb2FkIHRlcm1pbm91LCBtYXMgYSBjb25mZXLDqm5jaWEgZG8gbGF1bmNoZXIgbsOjbyBwYXNzb3UgKCQoJGUuRXN0YWRvKSkuIFRlbnRlIGRlIG5vdm8uIgogICAgfQogICAgaWYgKCRMLlRpcG8gLWVxICdsb2NhbCcpIHsKICAgICAgICAjIE8gc2NyaXB0IGrDoSBhcGFnYSBhIHBhc3RhIGJpbiBxdWFuZG8gYWxnbyBuw6NvIGJhdGU7IGFxdWkgc29tZSB0YW1iw6ltIG8gemlwIHF1ZSBwb3NzYSB0ZXIgZmljYWRvIHBlbGEgbWV0YWRlLgogICAgICAgIEdldC1DaGlsZEl0ZW0gLUxpdGVyYWxQYXRoICRiLkRlc3Rpbm8gLUZpbHRlciAnc3RyZWFtbGluZS1zZGstKi56aXAnIC1GaWxlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlIHwgUmVtb3ZlLUl0ZW0gLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgJGJpbiA9IEpvaW4tUGF0aCAkYi5EZXN0aW5vICdiaW4nOyBpZiAoKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJGJpbikgLWFuZCAoR2V0LUVzdGFkb1BhY290ZXMpWyRiLklkXS5Fc3RhZG8gLW5lICdvaycpIHsgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICRiaW4gLVJlY3Vyc2UgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlOyAkc2NyaXB0OlBhY0NhY2hlID0gJG51bGwgfQogICAgfQogICAgc3dpdGNoICgkYykgewogICAgICAgIDIgeyAnTyBraXQgYWluZGEgbsOjbyB0ZW0gcGFzdGEgZGUgdHJhYmFsaG86IGVudHJlIG5hIGZpbGEgZGUgdGVzdGVzIHVtYSB2ZXogKG91IGFicmEgbyBpbmljaWFyLmNtZCkgZSB0ZW50ZSBkZSBub3ZvLicgfQogICAgICAgIGRlZmF1bHQgeyAiTsOjbyBkZXUgY2VydG8sIGUgbmFkYSBmaWNvdSBpbnN0YWxhZG8uYHJgbiQoaWYgKCR1bHQpIHskdWx0fSBlbHNlIHsiKGPDs2RpZ28gJGMpIn0pIiB9CiAgICB9Cn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBhw6fDtWVzCiMgRGV2b2x2ZSAnJyBzZSBpbmljaW91LCBzZW7Do28gYSBtZW5zYWdlbSBwYXJhIGEgcGVzc29hLgpmdW5jdGlvbiBTdGFydC1BY2FvKCRvKSB7CiAgICBpZiAoJG8uTW9kbyAtZXEgJ2FqdWRhcicpIHsKICAgICAgICAkZSA9IEdldC1Fc3RhZG9BanVkYQogICAgICAgIGlmICgtbm90ICRlLkRpc3Bvbml2ZWwpIHsgcmV0dXJuICJJbmRpc3BvbsOtdmVsOiAkKCRlLlBvcnF1ZSkuIiB9CiAgICAgICAgaWYgKCRvLlBhcmFyQWdvcmEpIHsgaWYgKC1ub3QgJGUuUG9kZVBhcmFyQWdvcmEpIHsgcmV0dXJuICdOw6NvIGjDoSBtZWRpw6fDo28gcGFyYSBwYXJhciBhZ29yYS4nIH07ICRhY2FvID0gJ3BhcmFyLWFnb3JhJyB9CiAgICAgICAgZWxzZWlmICgkby5QYXJ0aWNpcGFyIC1lcSAnY29udml0ZScpIHsgU3RhcnQtUHJvY2VzcyAtRmlsZVBhdGggJEwuQ21kSW5pY2lhciAtV29ya2luZ0RpcmVjdG9yeSAkTC5SYWl6IHwgT3V0LU51bGw7IHJldHVybiAnJyB9CiAgICAgICAgZWxzZWlmICgkby5QYXJ0aWNpcGFyIC1lcSAnYWJlcnRvJykgewogICAgICAgICAgICAjIEtpdCAxODogaW5zY3JldmUgZXN0ZSBQQyBzZW0gY29udml0ZSBlIGxpZ2EgbyBhZ2VudGUuIFJvZGEgb2N1bHRvOyBvIHJlbMOzZ2lvIGRhIGphbmVsYSBsw6ogbyBjw7NkaWdvIGRlIHNhw61kYS4KICAgICAgICAgICAgaWYgKC1ub3QgJEwuVGVtQWJyaXIpIHsgcmV0dXJuICdFc3RlIGtpdCBuw6NvIHRlbSBhIGVudHJhZGEgc2VtIGNvbnZpdGUuIFVzZSB1bSBjb252aXRlIChpbmljaWFyLmNtZCkuJyB9CiAgICAgICAgICAgICRhID0gQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiQoJEwuV29ya2VyKWAiIiwgJy1BZ2VudGUnLCAnYWJyaXInKQogICAgICAgICAgICBpZiAoJG8uSm9nbykgewogICAgICAgICAgICAgICAgaWYgKC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggKEpvaW4tUGF0aCAkby5Kb2dvICRKb2dvRXhlKSkpIHsgcmV0dXJuICJFc3NhIHBhc3RhIG7Do28gdGVtIG8gJHtKb2dvRXhlfTpgcmBuJCgkby5Kb2dvKWByYG5Fc2NvbGhhIGEgcGFzdGEgb25kZSBvIGpvZ28gZXN0w6EgaW5zdGFsYWRvLiIgfQogICAgICAgICAgICAgICAgJHBqID0gJG8uSm9nbzsgaWYgKCRwai5FbmRzV2l0aCgnXCcpKSB7ICRwaiArPSAnLicgfSAgICMgIkM6XCIgYW50ZXMgZGEgYXNwYXMgZXNjYXBhcmlhIGEgYXNwYXMKICAgICAgICAgICAgICAgICRhICs9IEAoJy1Kb2dvJywgImAiJHBqYCIiKQogICAgICAgICAgICB9CiAgICAgICAgICAgICRzY3JpcHQ6UHJvY0FicmlyID0gU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtV2luZG93U3R5bGUgSGlkZGVuIC1Xb3JraW5nRGlyZWN0b3J5ICRMLlJhaXogLUFyZ3VtZW50TGlzdCAkYSAtUGFzc1RocnUKICAgICAgICAgICAgdHJ5IHsgW3ZvaWRdJHNjcmlwdDpQcm9jQWJyaXIuSGFuZGxlIH0gY2F0Y2gge30gICAjIHNlbSBndWFyZGFyIG8gSGFuZGxlIG8gUFMgNS4xIHBlcmRlIG8gRXhpdENvZGUKICAgICAgICAgICAgcmV0dXJuICcnCiAgICAgICAgfQogICAgICAgIGVsc2UgewogICAgICAgICAgICBpZiAoJGUuQWNhbyAtZXEgJ2VudHJhcicgLWFuZCAtbm90ICRlLkNvbmZpZ3VyYWRvKSB7IFN0YXJ0LVByb2Nlc3MgLUZpbGVQYXRoICRMLkNtZEluaWNpYXIgLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiB8IE91dC1OdWxsOyByZXR1cm4gJycgfSAgICMgcHJpbWVpcmEgY29uZmlndXJhw6fDo28gbm8gY29uc29sZQogICAgICAgICAgICAkYWNhbyA9IHN3aXRjaCAoJGUuQWNhbykgeyAnZW50cmFyJyB7ICdsaWdhcicgfSAnY29udGludWFyJyB7ICdsaWdhcicgfSAnc2FpcicgeyAnZGVzbGlnYXInIH0gZGVmYXVsdCB7ICcnIH0gfQogICAgICAgICAgICBpZiAoLW5vdCAkYWNhbykgeyByZXR1cm4gJ08ga2l0IGVzdMOhIHRlcm1pbmFuZG8gZGUgcGFyYXI7IGVzcGVyZSBhbGd1bnMgc2VndW5kb3MuJyB9CiAgICAgICAgfQogICAgICAgIFN0YXJ0LVByb2Nlc3MgcG93ZXJzaGVsbC5leGUgLVdpbmRvd1N0eWxlIEhpZGRlbiAtV29ya2luZ0RpcmVjdG9yeSAkTC5SYWl6IC1Bcmd1bWVudExpc3QgQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiQoJEwuV29ya2VyKWAiIiwgJy1BZ2VudGUnLCAkYWNhbykgfCBPdXQtTnVsbAogICAgICAgIHJldHVybiAnJwogICAgfQogICAgaWYgKCRvLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsKICAgICAgICAkZiA9IEdldC1NcEZhbHRhOyBpZiAoJGYpIHsgcmV0dXJuICJNdWx0aXBsYXllciBpbmRpc3BvbsOtdmVsOiAkZi4iIH0KICAgICAgICBpZiAoJG8uTm9tZSAtbm90bWF0Y2ggJFJlZ2V4Tm9tZSkgeyByZXR1cm4gJ0VzY29saGEgdW0gbm9tZSBkZSAxIGEgMjQgY2FyYWN0ZXJlczogbGV0cmFzIHNlbSBhY2VudG8sIG7Dum1lcm9zLCBlc3Bhw6dvLCBfIG91IC0uJyB9CiAgICB9CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsKICAgICAgICAjIE8gd29ya2VyIGNvbmZlcmUgc2UgbyBqb2dvIGrDoSBlc3TDoSBhYmVydG8gZSBlc3BlcmEgYSBtZWRpw6fDo28gZW0gY3Vyc287IGEgamFuZWxhIGRlIGNvbnNvbGUgZGVsZSBtb3N0cmEgbyBwcm9ncmVzc28uCiAgICAgICAgJGEgPSBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJCgkTC5Xb3JrZXIpYCIiLCAnLUpvZ2FyJykKICAgICAgICBpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgeyAkYSArPSBAKCctT25saW5lJywgJy1Ob21lT25saW5lJywgImAiJCgkby5Ob21lKWAiIikgfQogICAgICAgIGlmIChUZXN0LUtpdE9wY29lcykgeyAkYSArPSBHZXQtQXJnc09wY29lc0tpdCAkbyB9CiAgICAgICAgU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtV29ya2luZ0RpcmVjdG9yeSAkTC5SYWl6IC1Bcmd1bWVudExpc3QgJGEgfCBPdXQtTnVsbAogICAgICAgIHJldHVybiAnJwogICAgfQogICAgJGMgPSBHZXQtQ2hhbWFkYSAkbwogICAgaWYgKC1ub3QgKFRlc3QtUGF0aCAkYy5FeGUpKSB7IHJldHVybiAiTsOjbyBhY2hlaSBvIGpvZ28gZW06YHJgbiQoJGMuRXhlKSIgfQogICAgJHRvayA9IFtndWlkXTo6TmV3R3VpZCgpLlRvU3RyaW5nKCdOJykuU3Vic3RyaW5nKDAsIDgpCiAgICAkbSA9IExvY2stUGxhY2EgJHRvazsgaWYgKCRtKSB7IHJldHVybiAkbSB9CiAgICAkYSA9IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkUFNDb21tYW5kUGF0aGAiIiwgJy1FeGVjdXRhcicsICctVG9rZW4nLCAkdG9rKQogICAgZm9yZWFjaCAoJGsgaW4gJFBhZHJhby5LZXlzKSB7IGlmICgkayAtbmUgJ05vbWUnKSB7ICRhICs9IEAoIi0kayIsICRvWyRrXSkgfSB9CiAgICBpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgeyAkYSArPSBAKCctTm9tZScsICJgIiQoJG8uTm9tZSlgIiIpIH0KICAgIHRyeSB7IFN0YXJ0LVByb2Nlc3MgcG93ZXJzaGVsbC5leGUgLUFyZ3VtZW50TGlzdCAkYSAtV2luZG93U3R5bGUgTWluaW1pemVkIC1FcnJvckFjdGlvbiBTdG9wIHwgT3V0LU51bGwgfQogICAgY2F0Y2ggeyBVbmxvY2stUGxhY2EgJHRvazsgcmV0dXJuICJGYWxob3UgYW8gYWJyaXI6ICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIiB9CiAgICAnJwp9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gbGluaGEgZGUgY29tYW5kbwokc2NyaXB0OlNlbVByZWZzID0gLW5vdCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkTC5QcmVmcykgICAjIGtpdDogc2VtIHByZWZlcsOqbmNpYXMgc2FsdmFzLCBjb21lw6dhIHBlbG8gcGFkcmFvIGRvIC1Kb2dhck9wY29lcwokZW50cmFkYSA9IFJlYWQtUHJlZnMKZm9yZWFjaCAoJGsgaW4gJFBhZHJhby5LZXlzKSB7IGlmICgkUFNCb3VuZFBhcmFtZXRlcnMuQ29udGFpbnNLZXkoJGspKSB7ICRlbnRyYWRhWyRrXSA9IFtzdHJpbmddJFBTQm91bmRQYXJhbWV0ZXJzWyRrXSB9IH0KCmlmICgkU2ltdWxhcikgewogICAgJHIgPSBSZXNvbHZlLU9wY29lcyAkZW50cmFkYQogICAgIlBsYWNhOiAgICAkKCRzY3JpcHQ6UGxhY2EuTm9tZSkgKFJUWDogJCgkc2NyaXB0OlBsYWNhLlJ0eCksIFJUWCA0MC81MDogJCgkc2NyaXB0OlBsYWNhLlJ0eDQwNTApLCBIQUdTOiAkKGlmICgkc2NyaXB0OlBsYWNhLkhhZ3MpIHskc2NyaXB0OlBsYWNhLkhhZ3N9IGVsc2Ugeyduw6NvIGluZm9ybWFkbyd9KSkiCiAgICBGb3JtYXQtU2ltdWxhY2FvICRyCiAgICByZXR1cm4KfQoKaWYgKCRQcmVwYXJhcikgewogICAgIyAiUHJlcGFyYXIgbyBqb2dvIiBubyBjb25zb2xlIChvIG1lc21vIGRhIGphbmVsYSkuIFNhaSAwID0gcHJlcGFyYWRvOyAxID0gZmFsaG91OyAyID0gcGxhY2Egb2N1cGFkYTsgMyA9IGluZGlzcG9uw612ZWwuCiAgICBpZiAoJEwuVGlwbyAtbmUgJ2xvY2FsJykgeyAiTm8ga2l0LCBxdWVtIHByZXBhcmEgw6kgbyBwcsOzcHJpbyBraXQkKGlmICgkTC5UZW1QcmVwYXJhcikgeyI6IHdvcmtlci5wczEgLVByZXBhcmFySm9nbyBpbmljaWFyIn0pLiI7IGV4aXQgMyB9CiAgICAkciA9IFJlc29sdmUtT3Bjb2VzICRlbnRyYWRhOyAkYyA9IEdldC1DaGFtYWRhICRyLk9wY29lczsgJGUgPSBHZXQtUHJlcGFybyAkYy5FeGUgJGMuQnVpbGQKICAgICJQcmVwYXJhciAkKCRlLk5vbWUpICgkKCRlLkV4ZSkpLCBjYWNoZSAkKCRMLkNhY2hlRGlyKSIKICAgIGlmICgtbm90ICRlLlBvZGUpIHsgIkluZGlzcG9uw612ZWw6ICQoJGUuUG9ycXVlKS4iOyBleGl0IDMgfQogICAgJHRvayA9IFtndWlkXTo6TmV3R3VpZCgpLlRvU3RyaW5nKCdOJykuU3Vic3RyaW5nKDAsIDgpCiAgICAkbSA9IExvY2stUGxhY2EgJHRvazsgaWYgKCRtKSB7ICRtOyBleGl0IDIgfQogICAgJGogPSAkbnVsbDsgJHJlcyA9IEB7fTsgJGNvZCA9IDAKICAgIHRyeSB7CiAgICAgICAgZm9yZWFjaCAoJGV0IGluIEdldC1QbGFub1ByZXBhcm8gJGUpIHsKICAgICAgICAgICAgJGogPSBTdGFydC1FdGFwYSAkZSAkZXQKICAgICAgICAgICAgd2hpbGUgKC1ub3QgJGouUHJvYy5IYXNFeGl0ZWQpIHsgU3RhcnQtU2xlZXAgLVNlY29uZHMgMjsgJHAgPSBSZWFkLUV0YXBhICRqICRlOyBXcml0ZS1Ib3N0IC1Ob05ld2xpbmUgKCJgcnswfTogezF9IGRlIHsyfSwgezN9IHMgezR9ICAgICAgICAgICIgLWYgJGV0LCAkcC5GZWl0b3MsICRwLlRvdGFsLCAkcC5TZWcsIChGb3JtYXQtRXRhICRwKSkgfQogICAgICAgICAgICBTdGFydC1TbGVlcCAtTWlsbGlzZWNvbmRzIDMwMDsgJHAgPSBSZWFkLUV0YXBhICRqICRlOyAnJwogICAgICAgICAgICBpZiAoLW5vdCAoVGVzdC1FdGFwYU9rICRwKSkgeyAiJGV0IGZhbGhvdSAoY8OzZGlnbyAkKCRwLkNvZGlnbykpOiAkKCRwLlVsdGltYSkiOyAkY29kID0gMTsgYnJlYWsgfQogICAgICAgICAgICAiJHtldH06ICQoJHAuUmVzdW1vKSI7ICRyZXNbJGV0XSA9ICRwCiAgICAgICAgfQogICAgICAgIGlmICgkY29kIC1lcSAwKSB7CiAgICAgICAgICAgIGlmICgkTGltaXRlV2FybSAtZ3QgMCkgeyAnVGVzdGUgY29tIC1MaW1pdGVXYXJtOiBuw6NvIG1hcnF1ZWkgY29tbyBwcmVwYXJhZG8uJyB9CiAgICAgICAgICAgIGVsc2UgeyBBZGQtUHJlcGFyYWRvICRlICRyZXM7ICJQcmVwYXJhZG86ICQoJGUuTm9tZSkgKGV4ZSAkKCRlLlNoYS5TdWJzdHJpbmcoMCwgMTYpKeKApikiIH0KICAgICAgICB9CiAgICB9IGZpbmFsbHkgeyBTdG9wLUV0YXBhICRqOyBVbmxvY2stUGxhY2EgJHRvayB9CiAgICBleGl0ICRjb2QKfQoKaWYgKCRJbmpldGFyTXApIHsKICAgICMgTXVsdGlwbGF5ZXIgbG9jYWw6IGVzcGVyYSBvIGpvZ28gREVTVEUgbGF1bmNoZXIgY2FycmVnYXIgYSBpbWFnZW0gKG1lc21hIHJlZ3JhIGRvIGtpdCkgZSBjaGFtYSBvIHNjcmlwdCBkbyBtdWx0aXBsYXllci4KICAgIGZ1bmN0aW9uIFdyaXRlLU1wKCR0KSB7IEFkZC1Db250ZW50IC1MaXRlcmFsUGF0aCAkTC5NcExvZyAtVmFsdWUgIiQoR2V0LURhdGUgLUZvcm1hdCAnZGQvTU0gSEg6bW06c3MnKSAkdCIgLUVuY29kaW5nIFVURjggfQogICAgV3JpdGUtTXAgImVzcGVyYW5kbyBvIGpvZ28gY2FycmVnYXIgcGFyYSBlbnRyYXIgY29tbyAnJE5vbWUnIgogICAgJGF0ZSA9IChHZXQtRGF0ZSkuQWRkTWludXRlcygxMCkKICAgIHdoaWxlICgoR2V0LURhdGUpIC1sdCAkYXRlIC1hbmQgKFRlc3QtVHJpbmNvTWV1ICRUb2tlbikpIHsKICAgICAgICAkcSA9IEdldC1Qcm9jZXNzIHZpY3RvcnkgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfCBTZWxlY3QtT2JqZWN0IC1GaXJzdCAxCiAgICAgICAgJG9rID0gJGZhbHNlOyBpZiAoJHEpIHsgdHJ5IHsgJG9rID0gW2Jvb2xdKEAoJHEuTW9kdWxlcykgfCBXaGVyZS1PYmplY3QgeyAkXy5Nb2R1bGVOYW1lIC1saWtlICd2aWN0b3J5LWltYWdlKicgfSkgfSBjYXRjaCB7fSB9CiAgICAgICAgaWYgKCRvaykgewogICAgICAgICAgICB0cnkgeyAmICRMLk1wU2NyaXB0IC1Ob21lICROb21lICo+JjEgfCBGb3JFYWNoLU9iamVjdCB7IFdyaXRlLU1wICRfIH0gfSBjYXRjaCB7IFdyaXRlLU1wICJmYWxob3U6ICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIiB9CiAgICAgICAgICAgIHJldHVybgogICAgICAgIH0KICAgICAgICBTdGFydC1TbGVlcCAtU2Vjb25kcyAyCiAgICB9CiAgICBXcml0ZS1NcCAnbyBqb2dvIG7Do28gY2FycmVnb3UgZW0gMTAgbWludXRvcyAob3UgZmVjaG91KTsgbXVsdGlwbGF5ZXIgbsOjbyBlbnRyb3UgbmVzdGEgc2Vzc8Ojby4nCiAgICByZXR1cm4KfQoKaWYgKCRFeGVjdXRhcikgewogICAgJEhvc3QuVUkuUmF3VUkuV2luZG93VGl0bGUgPSAnR1RBIFZJICh2aWN0b3J5KSDigJQgZGVpeGUgZXN0YSBqYW5lbGEgYWJlcnRhIGVucXVhbnRvIGpvZ2EnCiAgICAkciA9IFJlc29sdmUtT3Bjb2VzICRlbnRyYWRhOyAkYyA9IEdldC1DaGFtYWRhICRyLk9wY29lcwogICAgaWYgKC1ub3QgJFRva2VuKSB7ICRUb2tlbiA9IFtndWlkXTo6TmV3R3VpZCgpLlRvU3RyaW5nKCdOJykuU3Vic3RyaW5nKDAsIDgpOyAkbSA9IExvY2stUGxhY2EgJFRva2VuOyBpZiAoJG0pIHsgJG07IFJlYWQtSG9zdCAnRW50ZXIgcGFyYSBmZWNoYXInOyByZXR1cm4gfSB9CiAgICAkaW5pY2lvID0gR2V0LURhdGUKICAgIHRyeSB7CiAgICAgICAgaWYgKEdldC1Qcm9jZXNzIHZpY3RvcnkgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpIHsgJ091dHJvIHZpY3RvcnkuZXhlIGFicml1IGFnb3JhOiBuw6NvIGFicm8gcG9yIGNpbWEuJzsgUmVhZC1Ib3N0ICdFbnRlciBwYXJhIGZlY2hhcic7IHJldHVybiB9CiAgICAgICAgRm9ybWF0LVNpbXVsYWNhbyAkcgogICAgICAgICcnCiAgICAgICAgaWYgKCRyLk9wY29lcy5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7CiAgICAgICAgICAgIFN0YXJ0LVByb2Nlc3MgcG93ZXJzaGVsbC5leGUgLVdpbmRvd1N0eWxlIEhpZGRlbiAtQXJndW1lbnRMaXN0IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkUFNDb21tYW5kUGF0aGAiIiwgJy1JbmpldGFyTXAnLCAnLVRva2VuJywgJFRva2VuLCAnLU5vbWUnLCAiYCIkKCRyLk9wY29lcy5Ob21lKWAiIikgfCBPdXQtTnVsbAogICAgICAgICAgICAiTXVsdGlwbGF5ZXI6IGVudHJhIHNvemluaG8gcXVhbmRvIG8gam9nbyBjYXJyZWdhciAocmVnaXN0cm8gZW0gJCgkTC5NcExvZykpLiIKICAgICAgICB9CiAgICAgICAgJHAgPSBAeyBTZW1UZWNsYXMgPSAkdHJ1ZTsgQ29tU29tID0gJGMuQ29tU29tOyBTZWd1bmRvcyA9IDE0NDAwOyBOb21lID0gJ2pvZ28tdXN1YXJpby1sYXVuY2hlcic7IENvbnNvbGUgPSAkYy5Db25zb2xlOyBFeGUgPSAkYy5FeGU7IEV4dHJhID0gJGMuRXh0cmE7IFByaW50ID0gQCgpIH0KICAgICAgICAmICRMLlRlc3RhciBAcAogICAgfSBmaW5hbGx5IHsgVW5sb2NrLVBsYWNhICRUb2tlbiB9CiAgICBpZiAoKChHZXQtRGF0ZSkgLSAkaW5pY2lvKS5Ub3RhbFNlY29uZHMgLWx0IDkwKSB7ICcnOyAnTyBqb2dvIGZlY2hvdSByw6FwaWRvIGRlbWFpcyDigJQgdmVqYSBhcyBtZW5zYWdlbnMgYWNpbWEuJzsgUmVhZC1Ib3N0ICdFbnRlciBwYXJhIGZlY2hhcicgfQogICAgcmV0dXJuCn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBqYW5lbGEKQWRkLVR5cGUgLUFzc2VtYmx5TmFtZSBTeXN0ZW0uV2luZG93cy5Gb3JtcywgU3lzdGVtLkRyYXdpbmcKW1N5c3RlbS5XaW5kb3dzLkZvcm1zLkFwcGxpY2F0aW9uXTo6RW5hYmxlVmlzdWFsU3R5bGVzKCkKJHNjcmlwdDpOYUphbmVsYSA9ICR0cnVlICAgIyBkYXF1aSBlbSBkaWFudGUgbyAtSm9nYXJPcGNvZXMgZG8ga2l0IHJvZGEgZW0gc2VndW5kbyBwbGFubwpSZXF1ZXN0LU9wY29lc0tpdAppZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsgJHNjcmlwdDpBdHVBZ29yYSA9IFJlYWQtQXR1YWxpemFkb0Fnb3JhIH0gICAjIHJlYWJlcnRhIGRlcG9pcyBkZSB1bSAiYXBsaWNhZGEiPwpSZXF1ZXN0LUF0dWFsaXphY2FvOyBTdGFydC1BcGxpY2FyQXR1YWxpemFjYW8gICAjIGtpdCAyMTogcHJvY3VyYSBhdHVhbGl6YcOnw6NvIGFvIGFicmlyIChlbSBzZWd1bmRvIHBsYW5vKQokc2NyaXB0OkV4ZU11ZG91ID0gVGVzdC1FeGVNdWRvdURlc2RlVWx0aW1hICAgICAgIyBQQyBsb2NhbDogbyBleGUgbXVkb3UgZGVzZGUgYSDDumx0aW1hIGFiZXJ0dXJhPwokY2luemEgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxMTAsIDExMCwgMTEwKQokZiA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuRm9ybQokZi5UZXh0ID0gJ0dUQSBWSSDigJQgdmljdG9yeSc7ICRmLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTApOyAkZi5BdXRvU2NhbGVNb2RlID0gJ0RwaScKJGYuQ2xpZW50U2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg2MDAsIDg0OCk7ICRmLkZvcm1Cb3JkZXJTdHlsZSA9ICdGaXhlZFNpbmdsZSc7ICRmLk1heGltaXplQm94ID0gJGZhbHNlOyAkZi5TdGFydFBvc2l0aW9uID0gJ0NlbnRlclNjcmVlbicKCmZ1bmN0aW9uIE5ldy1DdGwoJHRpcG8sICRwYWksICR4LCAkeSwgJHcsICRoLCAkdGV4dG8pIHsKICAgICRjID0gTmV3LU9iamVjdCAiU3lzdGVtLldpbmRvd3MuRm9ybXMuJHRpcG8iOyAkYy5Mb2NhdGlvbiA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuUG9pbnQoJHgsICR5KQogICAgJGMuU2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSgkdywgJGgpOyBpZiAoJG51bGwgLW5lICR0ZXh0bykgeyAkYy5UZXh0ID0gJHRleHRvIH07ICRwYWkuQ29udHJvbHMuQWRkKCRjKTsgJGMKfQpmdW5jdGlvbiBOZXctRGljYSgkcGFpLCAkeCwgJHksICR3LCAkaCA9IDIwKSB7ICRkID0gTmV3LUN0bCBMYWJlbCAkcGFpICR4ICR5ICR3ICRoICcnOyAkZC5Gb3JlQ29sb3IgPSAkY2luemE7ICRkLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgOC41KTsgJGQgfQoKJHRpdCA9IE5ldy1DdGwgTGFiZWwgJGYgMTYgOCA1NjAgMzQgJ0dUQSBWSSDigJQgdmljdG9yeSc7ICR0aXQuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCAxNiwgW1N5c3RlbS5EcmF3aW5nLkZvbnRTdHlsZV06OkJvbGQpCiRsUGxhY2EgPSBOZXctQ3RsIExhYmVsICRmIDE2IDQ0IDU3MCA0MCAnJzsgJGxQbGFjYS5Gb3JlQ29sb3IgPSAkY2luemEKJHMwID0gR2V0LVN1cG9ydGUKIyBMaW5oYSBkbyB0b3BvOiBubyBraXQsIGEgdmVyc8OjbyBlIG8gZXN0YWRvIGRhIGF0dWFsaXphw6fDo287IG5vIFBDIGxvY2FsLCBhIHZlcnPDo28gZG8gam9nbyAoZXhlIMO6bmljbykgZSBvIHN1cG9ydGUuCmZ1bmN0aW9uIFVwZGF0ZS1MaW5oYVRvcG8gewogICAgJGxQbGFjYS5BdXRvRWxsaXBzaXMgPSAkdHJ1ZQogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7ICRsUGxhY2EuVGV4dCA9ICJQbGFjYSBkZSB2w61kZW86ICQoJHNjcmlwdDpQbGFjYS5Ob21lKWByYG4kKEdldC1UZXh0b0F0dWFsaXphY2FvKSI7IGlmICgkdHQpIHsgJHR0LlNldFRvb2xUaXAoJGxQbGFjYSwgJGxQbGFjYS5UZXh0KSB9OyByZXR1cm4gfQogICAgJGV4ZVYgPSBpZiAoJEwuRXhlVW5pY28pIHsgJEwuRXhlVW5pY28gfSBlbHNlIHsgJEwuRXhlSm9nYXZlbCB9OyAkbm9tZVYgPSBpZiAoJEwuRXhlVW5pY28pIHsgJEwuTm9tZVVuaWNvIH0gZWxzZSB7ICRMLk5vbWVKb2dhdmVsIH0KICAgICRzaGFWID0gR2V0LVNoYUV4ZSAkZXhlVgogICAgJGxQbGFjYS5UZXh0ID0gIlBsYWNhIGRlIHbDrWRlbzogJCgkc2NyaXB0OlBsYWNhLk5vbWUpICDCtyAgVmVyc8OjbyBkbyBqb2dvOiAkbm9tZVYkKGlmICgkc2hhVikgeyIgKCQoJHNoYVYuU3Vic3RyaW5nKDAsIDgpKSkifSlgcmBuIiArICAgIyBvICJtdWRvdSBkZXNkZSBhIMO6bHRpbWEgYWJlcnR1cmEiIGZpY2EgbmEgbGluaGEgZG8gUHJlcGFyYXIKICAgICAgICAgICAgICAgICAgICJETFNTOiAkKGlmICgkczAuRGxzcykgeydkaXNwb27DrXZlbCd9IGVsc2Ugeyduw6NvIOKAlCAnICsgJHMwLkRsc3NQb3JxdWV9KSAgwrcgIEdlcmHDp8OjbyBkZSBxdWFkcm9zOiAkKGlmICgkczAuRmcpIHskczAuRmdUaXBvfSBlbHNlIHsnbsOjbyDigJQgJyArICRzMC5GZ1BvcnF1ZX0pIgp9ClVwZGF0ZS1MaW5oYVRvcG8KCiR0YWJzID0gTmV3LUN0bCBUYWJDb250cm9sICRmIDEwIDg4IDU4MCA1ODQgJG51bGwKJHRKID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5UYWJQYWdlICdKb2dhcic7ICR0QSA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGFiUGFnZSAnRW50cmFyIG5hIGZpbGEgZGUgdGVzdGVzJzsgJHRNID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5UYWJQYWdlICdNdWx0aXBsYXllcicKJHRDbyA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGFiUGFnZSAnQ29tcG9uZW50ZXMgb3BjaW9uYWlzJwokdGFicy5UYWJQYWdlcy5BZGRSYW5nZShAKCR0SiwgJHRBLCAkdE0sICR0Q28pKTsgZm9yZWFjaCAoJHQgaW4gJHRKLCAkdEEsICR0TSwgJHRDbykgeyAkdC5Vc2VWaXN1YWxTdHlsZUJhY2tDb2xvciA9ICR0cnVlIH0KIyBEaWNhIHF1ZSB2aXJhIGxpbmsgcGFyYSBhIGFiYSBDb21wb25lbnRlcyBvcGNpb25haXMgcXVhbmRvIG8gdGV4dG8gZmFsYSBkZWxhLgpmdW5jdGlvbiBOZXctRGljYUxpbmsoJHBhaSwgJHgsICR5LCAkdywgJGggPSAyMCkgewogICAgJGQgPSBOZXctQ3RsIExpbmtMYWJlbCAkcGFpICR4ICR5ICR3ICRoICcnOyAkZC5Gb3JlQ29sb3IgPSAkY2luemE7ICRkLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgOC41KQogICAgJGQuQWRkX0xpbmtDbGlja2VkKHsgJHRhYnMuU2VsZWN0ZWRUYWIgPSAkdENvIH0pOyAkZAp9CmZ1bmN0aW9uIFNldC1EaWNhTGluaygkZCwgW3N0cmluZ10kdCkgewogICAgJGQuVGV4dCA9ICR0OyAkaSA9ICR0LkluZGV4T2YoJ0NvbXBvbmVudGVzIG9wY2lvbmFpcycpCiAgICBpZiAoJGkgLWdlIDApIHsgJGQuTGlua0FyZWEgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkxpbmtBcmVhKCRpLCAyMSkgfSBlbHNlIHsgJGQuTGlua0FyZWEgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkxpbmtBcmVhKDAsIDApIH0KfQoKIyAtLS0tIGFiYSBKb2dhciAob3DDp8O1ZXM7IHZhbGVtIHRhbWLDqW0gcGFyYSBvIG11bHRpcGxheWVyIG5vIFBDIGxvY2FsKQokcGFpbmVsID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5QYW5lbDsgJHBhaW5lbC5Mb2NhdGlvbiA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuUG9pbnQoMCwgMCk7ICRwYWluZWwuU2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg1NzIsIDU1Mik7ICR0Si5Db250cm9scy5BZGQoJHBhaW5lbCkKJGRLaXQgPSBOZXctRGljYSAkcGFpbmVsIDggNCA1NTYgMzQKIyBMaW5oYSBkbyAiUHJlcGFyYXIgbyBqb2dvIiAoc8OzIFBDIGxvY2FsKTogZXN0YWRvIGRhIG1hcmNhIHBvciBoYXNoIGRvIGV4ZSArIGxpbmsgcXVlIGFicmUgYSBqYW5lbGEgZGUgcHJlcGFyby4KJGRQcmVwID0gTmV3LUN0bCBMaW5rTGFiZWwgJHBhaW5lbCA4ICQoaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7IDIxNCB9IGVsc2UgeyAyIH0pIDU1NiAzNCAnJzsgJGRQcmVwLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgOC41KQokZFByZXAuVmlzaWJsZSA9ICRMLlRpcG8gLWVxICdsb2NhbCcgLW9yICRMLlRlbVByZXBhcmFyICAgIyBubyBraXQgZmljYSBhYmFpeG8gZG8gdGV4dG8gIlZlcnPDo28gcGFyYSBqb2dhcuKApiIKJGRQcmVwLkFkZF9MaW5rQ2xpY2tlZCh7IFNob3ctUHJlcGFyYXIgfSkKJGRLaXQuVmlzaWJsZSA9ICRMLlRpcG8gLWVxICdraXQnOyAkZFByZXAuQnJpbmdUb0Zyb250KCkKJGdDID0gTmV3LUN0bCBHcm91cEJveCAkcGFpbmVsIDQgMzYgNTYyIDE1MCAnQ29uc29sZSBlIGNvbnRyb2xlcycKJHJTID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkZ0MgMTIgMjIgMjUwIDI0ICdYYm94IFNlcmllcyBTIOKAlCBtYWlzIGxldmUnCiRyWCA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdDIDI4MCAyMiAyNzAgMjQgJ1hib3ggU2VyaWVzIFgg4oCUIG1haXMgcGVzYWRvJwokY01uayA9IE5ldy1DdGwgQ2hlY2tCb3ggJGdDIDEyIDQ4IDU0MCAyNCAnTW91c2UgZSB0ZWNsYWRvJwojIHZlbG9jaWRhZGUgZGEgY8OibWVyYSBkbyBtb3VzZSAobGluaGEgU2Vuc2l0aXZpdHkgZG8gYXJxdWl2byBkZSB0ZWNsYXMpICsgZWRpdGFyIHRlY2xhcyArIHJlc3RhdXJhciBwYWRyw6NvCiRsU2VucyA9IE5ldy1DdGwgTGFiZWwgJGdDIDEyIDc5IDE0NiAyMCAnVmVsb2NpZGFkZSBkYSBjw6JtZXJhOic7ICRsU2Vucy5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDkpCiR0YlNlbnMgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlRyYWNrQmFyOyAkdGJTZW5zLkF1dG9TaXplID0gJGZhbHNlOyAkdGJTZW5zLkxvY2F0aW9uID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Qb2ludCgxNTIsIDc2KTsgJHRiU2Vucy5TaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDE1MCwgMjYpCiR0YlNlbnMuQmFja0NvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMjQ5LCAyNDksIDI0OSkgICAjIG8gZnVuZG8gZGEgYWJhIChlc3RpbG8gdmlzdWFsKTsgYSBUcmFja0JhciBuw6NvIMOpIHRyYW5zcGFyZW50ZQokdGJTZW5zLk1pbmltdW0gPSBbaW50XVtNYXRoXTo6Um91bmQoJFNlbnNNaW4gLyAkU2Vuc1Bhc3NvKTsgJHRiU2Vucy5NYXhpbXVtID0gW2ludF1bTWF0aF06OlJvdW5kKCRTZW5zTWF4IC8gJFNlbnNQYXNzbyk7ICR0YlNlbnMuVGlja1N0eWxlID0gJ05vbmUnOyAkdGJTZW5zLlNtYWxsQ2hhbmdlID0gMTsgJHRiU2Vucy5MYXJnZUNoYW5nZSA9IDQ7ICRnQy5Db250cm9scy5BZGQoJHRiU2VucykKJGxTZW5zViA9IE5ldy1DdGwgTGFiZWwgJGdDIDMwNCA3OSA0NCAyMCAnJzsgJGxTZW5zVi5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDksIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQokYlRlYyA9IE5ldy1DdGwgQnV0dG9uICRnQyAzNTAgNzUgOTIgMjYgJ0VkaXRhciB0ZWNsYXMnOyAkYlRlYy5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDguNSkKJGJTZW5zUCA9IE5ldy1DdGwgQnV0dG9uICRnQyA0NDQgNzUgMTEyIDI2ICdSZXN0YXVyYXIgcGFkcsOjbyc7ICRiU2Vuc1AuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCA4LjUpCiRkU2VucyA9IE5ldy1EaWNhICRnQyAxMiAxMDQgNTQwOyAkZFNlbnMuQXV0b0VsbGlwc2lzID0gJHRydWUgICAjIHRleHRvIGxvbmdvIChjYXJybyArIG1lbnVzKTogY29ydGEgZSBtb3N0cmEgaW50ZWlybyBuYSBkaWNhIGRvIG1vdXNlCiRkUGVyZmlsID0gTmV3LURpY2EgJGdDIDEyIDEyNCA1NDAKJGdJID0gTmV3LUN0bCBHcm91cEJveCAkcGFpbmVsIDQgMTkwIDU2MiAxNDQgJ0ltYWdlbScKJHJQciA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdJIDEyIDIyIDI3MCAyNCAnRXNjYWxhIHByw7NwcmlhIDIvMyAocmVjb21lbmRhZG8pJwokckNoID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkZ0kgMTIgNDggMjcwIDI0ICdSZXNvbHXDp8OjbyBjaGVpYSAobWFpcyBuw610aWRvKScKJHJRICA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdJIDI5MCAyMiAyNjIgMjQgJ0RMU1MgUXVhbGlkYWRlIChOVklESUEpJwokckIgID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkZ0kgMjkwIDQ4IDI2MiAyNCAnRExTUyBFcXVpbGlicmFkbycKJHJEICA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdJIDI5MCA3NCAyNjIgMjQgJ0RMU1MgRGVzZW1wZW5obyAobWFpcyBmcHMpJwokZERsc3MgPSBOZXctRGljYUxpbmsgJGdJIDEyIDk4IDU0MAokY1JUID0gTmV3LUN0bCBDaGVja0JveCAkZ0kgMTIgMTE2IDU0MCAyNCAnUmF5IHRyYWNpbmcg4oCUIHJlZmxleG9zIGUgbHV6IG1haXMgcmVhbGlzdGFzIChiZW0gbWFpcyBwZXNhZG8pJwokZ0YgPSBOZXctQ3RsIEdyb3VwQm94ICRwYWluZWwgNCAzMzggNTYyIDEwMCAnR2VyYcOnw6NvIGRlIHF1YWRyb3MnCiRjRkcgPSBOZXctQ3RsIENoZWNrQm94ICRnRiAxMiAyMiA1NDAgMjQgJ0dlcmFyIHF1YWRyb3MgMngg4oCUIGltYWdlbSBtYWlzIGZsdWlkYSAobyBjb250cm9sZSBzZWd1ZSBubyBmcHMgcmVhbCknCiRjRkQgPSBOZXctQ3RsIENoZWNrQm94ICRnRiAzMiA0OCA1MjAgMjQgJ01vc3RyYXIgbm8gdMOtdHVsbyBkYSBqYW5lbGEgbyBmcHMgcmVhbCDDlyBvIGZwcyBnZXJhZG8nCiRkRkcgPSBOZXctRGljYUxpbmsgJGdGIDMyIDcwIDUyMCAyOAokZ1YgPSBOZXctQ3RsIEdyb3VwQm94ICRwYWluZWwgNCA0NDIgNTYyIDEwOCAnVmVyc8OjbyBkbyBqb2dvIGUgb3V0cm9zJwokckogID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkZ1YgMTIgMjIgNTQwIDI0ICQoaWYgKCRMLkV4ZVVuaWNvKSB7ICJWZXJzw6NvIMO6bmljYSAoJCgkTC5Ob21lVW5pY28pKSDigJQgdG9kYXMgYXMgb3DDp8O1ZXMgbm8gbWVzbW8gam9nbyIgfSBlbHNlIHsgIkpvZ8OhdmVsICgkKCRMLk5vbWVKb2dhdmVsKSkg4oCUIGEgbWFpcyB0ZXN0YWRhIiB9KQokckRsID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkZ1YgMTIgNDggNTQwIDI0ICQoaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7ICdDb20gRExTUyDigJQgZXhwZXJpbWVudGFsJyB9IGVsc2VpZiAoJEwuRXhlVW5pY28pIHsgJ0NvbSBETFNTOiBuw6NvIHByZWNpc2EsIGEgdmVyc8OjbyDDum5pY2EgasOhIHRlbScgfSBlbHNlIHsgIkNvbSBETFNTICgkKGlmICgkc2NyaXB0OkRsc3MpIHskc2NyaXB0OkRsc3MuTm9tZX0gZWxzZSB7J27Do28gZW5jb250cmFkYSd9KSkg4oCUIGV4cGVyaW1lbnRhbDsgZXNjb2xoZXIgRExTUyB0cm9jYSBzb3ppbmhvIiB9KQokY0NoID0gTmV3LUN0bCBDaGVja0JveCAkZ1YgMTIgNzYgMjcwIDI0ICdDaMOjbyBhbHRlcm5hdGl2byAoZXhwZXJpbWVudGFsKScKJGNDaC5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNzAsIDYwLCAwKQokY1NvbSA9IE5ldy1DdGwgQ2hlY2tCb3ggJGdWIDI5MCA3NiAyNjAgMjQgJ1NvbSBsaWdhZG8nCgojIC0tLS0gYWJhIEFqdWRhcgokbEFqQXBvID0gTmV3LUN0bCBMYWJlbCAkdEEgMTAgMTAgNTUyIDI0ICRUeHRGaWxhQXBvaW87ICRsQWpBcG8uRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCAxMC41LCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKJGxBalR4dCA9IE5ldy1DdGwgTGFiZWwgJHRBIDEwIDM4IDU1MiA4MCAkVHh0QWp1ZGEKJGxBakVudiA9IE5ldy1DdGwgTGFiZWwgJHRBIDEwIDEyMiA1NTIgMTAwICRUeHRBanVkYUVudmlvOyAkbEFqRW52LkZvcmVDb2xvciA9ICRjaW56YQokYlBhID0gTmV3LUN0bCBCdXR0b24gJHRBIDEwIDQ0MCAyNjAgMzQgJ1BhcmFyIGFnb3JhIChkZXNjYXJ0YSBhIG1lZGnDp8OjbyknOyAkYlBhLlZpc2libGUgPSAkZmFsc2UKJGxBaktpdCA9IE5ldy1DdGwgTGFiZWwgJHRBIDEwIDIyMiA1NTIgNDQgJFR4dEtpdFNlcnZpZG9yOyAkbEFqS2l0LkZvcmVDb2xvciA9ICRjaW56YQokbEFqRXN0ID0gTmV3LUN0bCBMYWJlbCAkdEEgMTAgMjc0IDU1MiAxMjAgJyc7ICRsQWpFc3QuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCAxMCwgW1N5c3RlbS5EcmF3aW5nLkZvbnRTdHlsZV06OkJvbGQpCgojIC0tLS0gYWJhIE11bHRpcGxheWVyCk5ldy1DdGwgTGFiZWwgJHRNIDEwIDE0IDE0MCAyNCAnU2V1IG5vbWUgbm8gam9nbzonIHwgT3V0LU51bGwKJHROb21lID0gTmV3LUN0bCBUZXh0Qm94ICR0TSAxNTAgMTEgMjUwIDI2ICcnOyAkdE5vbWUuTWF4TGVuZ3RoID0gMjQKJGROb21lID0gTmV3LURpY2EgJHRNIDE1MCA0MCA0MDAKJGxNcEF2ID0gTmV3LUN0bCBMYWJlbCAkdE0gMTAgNjggNTUyIDk2ICRUeHRSZWRlTXA7ICRsTXBBdi5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNzAsIDYwLCAwKQokbE1wRXggPSBOZXctQ3RsIExhYmVsICR0TSAxMCAxNzAgNTUyIDY0ICdFeHBlcmltZW50YWw6IG8gb3V0cm8gam9nYWRvciBhcGFyZWNlIHBhcmEgdm9jw6ogY29tbyBvIE5QQyBtYWlzIHByw7N4aW1vLCBkZXNsaXphbmRvIGF0w6kgYSBwb3Npw6fDo28gcmVjZWJpZGEsIHNlbSBhbmltYcOnw6NvIHByw7NwcmlhLiBPcyBkb2lzIHByZWNpc2FtIGVzdGFyIGpvZ2FuZG8gYW8gbWVzbW8gdGVtcG8uJwokbE1wT3AgPSBOZXctQ3RsIExhYmVsICR0TSAxMCAyNDAgNTUyIDYwICcnOyAkbE1wT3AuRm9yZUNvbG9yID0gJGNpbnphCgojIC0tLS0gYWJhIENvbXBvbmVudGVzIG9wY2lvbmFpcwpOZXctQ3RsIExhYmVsICR0Q28gMTAgOCA1NTIgNzggJ1Blw6dhcyBkb3MgZmFicmljYW50ZXMgZGUgcGxhY2EgZGUgdsOtZGVvIHF1ZSBvIGpvZ28gdXNhIHBhcmEgRExTUyBlIGdlcmHDp8OjbyBkZSBxdWFkcm9zLiBFbGFzIG7Do28gdsOqbSBjb20gbyBwcm9qZXRvOiBjYWRhIFBDIGJhaXhhIGEgc3VhIGPDs3BpYSBkaXJldG8gZGEgY29udGEgb2ZpY2lhbCBkbyBmYWJyaWNhbnRlLCBzw7MgcXVhbmRvIHZvY8OqIGNsaWNhIGVtIEJhaXhhciBlIGFjZWl0YSBhIGxpY2Vuw6dhIGRlbGUuIEEgdmVyc8OjbyDDqSBmaXhhOyBvIGFycXVpdm8gZSBhIGFzc2luYXR1cmEgZGlnaXRhbCBzw6NvIGNvbmZlcmlkb3MgZSwgc2UgYWxnbyBuw6NvIGJhdGVyLCBuYWRhIGZpY2EgaW5zdGFsYWRvLicgfCBPdXQtTnVsbAokQ29VaSA9IEB7fQokeUNvID0gOTAKZm9yZWFjaCAoJHBhYyBpbiAkUGFjb3Rlcy5WYWx1ZXMpIHsKICAgICRnID0gTmV3LUN0bCBHcm91cEJveCAkdENvIDQgJHlDbyA1NjIgMTY4ICIkKCRwYWMuTm9tZSkg4oCUICQoJHBhYy5GYWJyaWNhbnRlKSIKICAgICRscyA9IE5ldy1DdGwgTGFiZWwgJGcgMTIgMjQgNTM4IDQwICRwYWMuU2VydmUKICAgICRsaSA9IE5ldy1DdGwgTGFiZWwgJGcgMTIgNjYgNTM4IDIyICJWZXJzw6NvICQoJHBhYy5WZXJzYW8pIMK3ICQoJHBhYy5UYW1hbmhvKSI7ICRsaS5Gb3JlQ29sb3IgPSAkY2luemEKICAgICRsZSA9IE5ldy1DdGwgTGFiZWwgJGcgMTIgOTIgMzgwIDY2ICcnOyAkbGUuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCA5LjUsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQogICAgJGJiID0gTmV3LUN0bCBCdXR0b24gJGcgNDA0IDExMiAxNDYgNDAgJ0JhaXhhci4uLic7ICRiYi5UYWcgPSAkcGFjLklkCiAgICAkYmIuQWRkX0NsaWNrKHsgcGFyYW0oJHMsICRldikgSW52b2tlLUJvdGFvQmFpeGFyICRzLlRhZyB9KQogICAgJENvVWlbJHBhYy5JZF0gPSBAeyBFc3RhZG8gPSAkbGU7IEJvdGFvID0gJGJiIH0KICAgICR5Q28gKz0gMTc2Cn0KJGxDb1N0ID0gTmV3LUN0bCBMYWJlbCAkdENvIDEwIDQ0NCA1NTIgNDggJyc7ICRsQ29TdC5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNzAsIDYwLCAwKQoKIyBUZWxhIGRlIGNvbnNlbnRpbWVudG8gcG9yIHBhY290ZS4gRGV2b2x2ZSAkdHJ1ZSBzw7MgY29tICJMaSBlIGFjZWl0byIgbWFyY2FkbyBlIEJhaXhhciBjbGljYWRvLgpmdW5jdGlvbiBTaG93LUxpY2VuY2EoJHBhYywgJGUpIHsKICAgICRkID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5Gb3JtOyAkZC5UZXh0ID0gIkJhaXhhciAkKCRwYWMuTm9tZSkiOyAkZC5Gb250ID0gJGYuRm9udDsgJGQuQXV0b1NjYWxlTW9kZSA9ICdEcGknCiAgICAkZC5DbGllbnRTaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDU4MCwgNDMwKTsgJGQuRm9ybUJvcmRlclN0eWxlID0gJ0ZpeGVkRGlhbG9nJzsgJGQuTWF4aW1pemVCb3ggPSAkZmFsc2U7ICRkLk1pbmltaXplQm94ID0gJGZhbHNlOyAkZC5TdGFydFBvc2l0aW9uID0gJ0NlbnRlclBhcmVudCcKICAgICR0ID0gTmV3LUN0bCBMYWJlbCAkZCAxNiAxMiA1NDggMzAgIkJhaXhhciBjb21wb25lbnRlIGRhICQoJHBhYy5GYWJyaWNhbnRlKSI7ICR0LkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTMsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQogICAgJHR4dCA9ICJGYWJyaWNhbnRlOiAkKCRwYWMuRmFicmljYW50ZSlgcmBuTyBxdWUgc2Vyw6EgYmFpeGFkbzogJCgkcGFjLk5vbWUpLCB2ZXJzw6NvICQoJHBhYy5WZXJzYW8pYHJgblRhbWFuaG86ICQoJHBhYy5UYW1hbmhvKWByYG5EZSBvbmRlOiAkKCRwYWMuT3JpZ2VtKWByYG5QYXJhIG9uZGU6ICQoJGUuRGVzdGlubylgcmBuYHJgbiIgKwogICAgICAgICAgICJFc3RlIGNvbXBvbmVudGUgw6kgZGEgJCgkcGFjLkZhYnJpY2FudGUpIGUgdmVtIGNvbSBhIGxpY2Vuw6dhIGRlbGEuIFF1ZW0gYWNlaXRhIGEgbGljZW7Dp2Egw6kgdm9jw6osIHBhcmEgbyBzZXUgUEM7IG8gcHJvamV0byBuw6NvIGEgYWNlaXRhIHBvciB2b2PDqiBuZW0gcmVkaXN0cmlidWkgZXN0ZXMgYXJxdWl2b3MuIgogICAgTmV3LUN0bCBMYWJlbCAkZCAxNiA0OCA1NDggMjAwICR0eHQgfCBPdXQtTnVsbAogICAgJGxsID0gTmV3LUN0bCBMaW5rTGFiZWwgJGQgMTYgMjU0IDU0OCAyNCAiTGVyIGEgbGljZW7Dp2E6ICQoJHBhYy5MaWNlbmNhKSIKICAgICRsbC5MaW5rQXJlYSA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuTGlua0FyZWEoMTUsICRwYWMuTGljZW5jYS5MZW5ndGgpCiAgICAkbGwuQWRkX0xpbmtDbGlja2VkKHsgdHJ5IHsgU3RhcnQtUHJvY2VzcyAkcGFjLkxpY2VuY2FVcmwgfSBjYXRjaCB7fSB9LkdldE5ld0Nsb3N1cmUoKSkKICAgICRsdSA9IE5ldy1DdGwgTGFiZWwgJGQgMTYgMjc4IDU0OCAzNiAkcGFjLkxpY2VuY2FVcmw7ICRsdS5Gb3JlQ29sb3IgPSAkY2luemE7ICRsdS5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDguNSkKICAgICRjayA9IE5ldy1DdGwgQ2hlY2tCb3ggJGQgMTYgMzE4IDU0OCA0MCAiTGkgZSBhY2VpdG8gYSAkKCRwYWMuTGljZW5jYSkiCiAgICAkYk9rID0gTmV3LUN0bCBCdXR0b24gJGQgMTYgMzcyIDIwMCA0NCAnQmFpeGFyJzsgJGJPay5FbmFibGVkID0gJGZhbHNlCiAgICAkYk5vID0gTmV3LUN0bCBCdXR0b24gJGQgMjI4IDM3MiAxNTAgNDQgJ0NhbmNlbGFyJwogICAgJGNrLkFkZF9DaGVja2VkQ2hhbmdlZCh7ICRiT2suRW5hYmxlZCA9ICRjay5DaGVja2VkIH0uR2V0TmV3Q2xvc3VyZSgpKQogICAgJGJPay5BZGRfQ2xpY2soeyAkZC5EaWFsb2dSZXN1bHQgPSAnT0snOyAkZC5DbG9zZSgpIH0uR2V0TmV3Q2xvc3VyZSgpKTsgJGJOby5BZGRfQ2xpY2soeyAkZC5DbG9zZSgpIH0uR2V0TmV3Q2xvc3VyZSgpKQogICAgJGQuQ2FuY2VsQnV0dG9uID0gJGJObwogICAgKCRkLlNob3dEaWFsb2coJGYpIC1lcSAnT0snKSAtYW5kICRjay5DaGVja2VkCn0KZnVuY3Rpb24gSW52b2tlLUJvdGFvQmFpeGFyKFtzdHJpbmddJGlkKSB7CiAgICAkc2NyaXB0OlBhY0NhY2hlID0gJG51bGw7ICRlID0gKEdldC1Fc3RhZG9QYWNvdGVzKVskaWRdOyAkcGFjID0gJFBhY290ZXNbJGlkXQogICAgaWYgKCRlLkFwbGljYSAtb3IgLW5vdCAkZS5Qb2RlIC1vciAkc2NyaXB0OkJhaXhhbmRvKSB7IFVwZGF0ZS1KYW5lbGEgJG51bGw7IHJldHVybiB9CiAgICBpZiAoLW5vdCAoU2hvdy1MaWNlbmNhICRwYWMgJGUpKSB7ICRsQ29TdC5UZXh0ID0gJ05hZGEgZm9pIGJhaXhhZG8gKGxpY2Vuw6dhIG7Do28gYWNlaXRhKS4nOyByZXR1cm4gfQogICAgJG0gPSBTdGFydC1CYWl4YXIgJGlkCiAgICAkbENvU3QuVGV4dCA9IGlmICgkbSkgeyAkbSB9IGVsc2UgeyAiQmFpeGFuZG8gJCgkcGFjLk5vbWUpIGRlICQoJHBhYy5PcmlnZW0uU3BsaXQoJywnKVswXSkuLi4iIH0KICAgIFVwZGF0ZS1KYW5lbGEgJG51bGwKfQoKJGxSZXMgPSBOZXctQ3RsIExhYmVsICRmIDE2IDY3OCA1NzAgODQgJyc7ICRsUmVzLkZvcmVDb2xvciA9IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDQwLCA0MCwgNDApCiRiSiA9IE5ldy1DdGwgQnV0dG9uICRmIDE2IDc2NiA0MDAgNTIgJ0pPR0FSJzsgJGJKLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTUsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQokYkouQmFja0NvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMzAsIDE0MCwgNjApOyAkYkouRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6V2hpdGU7ICRiSi5GbGF0U3R5bGUgPSAnRmxhdCcKJGJTID0gTmV3LUN0bCBCdXR0b24gJGYgNDI4IDc2NiAxNTYgNTIgJ1PDsyBtb3N0cmFyIG8gY29tYW5kbycKJGxTdCA9IE5ldy1DdGwgTGFiZWwgJGYgMTYgODIyIDU3MCAyMiAnJzsgJGxTdC5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNzAsIDYwLCAwKQojIE5vIGtpdCBuw6NvIGjDoSBhIGxpbmhhIGRhIHZlbG9jaWRhZGUgZGEgY8OibWVyYSAobyBhcnF1aXZvIGRlIHRlY2xhcyDDqSBkZXN0ZSBQQyk6IGZlY2hhIG8gdsOjbyBkZSA0OCBweC4KaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7CiAgICAkZHkgPSA0OAogICAgJGdDLkhlaWdodCAtPSAkZHk7ICRkUGVyZmlsLlRvcCA9IDc2CiAgICBmb3JlYWNoICgkYyBpbiAkZ0ksICRnRiwgJGdWKSB7ICRjLlRvcCAtPSAkZHkgfQogICAgJHBhaW5lbC5IZWlnaHQgLT0gJGR5OyAkdGFicy5IZWlnaHQgLT0gJGR5OyAkZi5DbGllbnRTaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKCRmLkNsaWVudFNpemUuV2lkdGgsICgkZi5DbGllbnRTaXplLkhlaWdodCAtICRkeSkpCiAgICBmb3JlYWNoICgkYyBpbiAkbFJlcywgJGJKLCAkYlMsICRsU3QpIHsgJGMuVG9wIC09ICRkeSB9Cn0KCiR0dCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVG9vbFRpcDsgJHR0LkF1dG9Qb3BEZWxheSA9IDE1MDAwCiR0dC5TZXRUb29sVGlwKCRyUHIsICdPIHVwc2NhbGVyIGRvIHByw7NwcmlvIGpvZ28gZGVzZW5oYSBhIDIvMyBkYSByZXNvbHXDp8OjbyBlIGFtcGxpYS4gw4kgbyBwYWRyw6NvIGRhIGpvZ8OhdmVsLicpCiR0dC5TZXRUb29sVGlwKCRyQ2gsICdTZW0gcmVkdcOnw6NvIGRlIGVzY2FsYTogaW1hZ2VtIG1haXMgbsOtdGlkYSwgZnBzIG1lbm9yLicpCiR0dC5TZXRUb29sVGlwKCRyUSwgJ0RMU1MgZGEgTlZJRElBIGRlc2VuaGFuZG8gYSAyLzMgZGEgcmVzb2x1w6fDo28uIFVzYSBhIHZlcnPDo28gY29tIERMU1MgKGV4cGVyaW1lbnRhbCkuJykKJHR0LlNldFRvb2xUaXAoJHJCLCAnRExTUyBkZXNlbmhhbmRvIGEgfjU4JSBkYSByZXNvbHXDp8Ojby4nKQokdHQuU2V0VG9vbFRpcCgkckQsICdETFNTIGRlc2VuaGFuZG8gYSAxLzIgZGEgcmVzb2x1w6fDo286IG1haXMgZnBzLCBpbWFnZW0gbWFpcyBtb2xlLicpCiR0dC5TZXRUb29sVGlwKCRjUlQsICdMaWdhIG9zIHNoYWRlcnMgZGUgcmF5IHRyYWNpbmcgcXVlIGEgcmVjZWl0YSBub3JtYWwgY29ydGEuIE11aXRvIG1haXMgcGVzYWRvLicpCiR0dC5TZXRUb29sVGlwKCRjRkcsICdDcmlhIHVtIHF1YWRybyBleHRyYSBlbnRyZSBjYWRhIGRvaXM6IGRvYnJhIG8gZnBzIG1vc3RyYWRvLiBSVFggNDAvNTA6IG8gZGEgTlZJRElBOyBvdXRyYXMgUlRYOiBvIEZTUiAzIGRhIEFNRC4nKQokdHQuU2V0VG9vbFRpcCgkY0NoLCAnRVhQRVJJTUVOVEFMLCBzw7MgbmVzdGUgUEMgKG51bmNhIG5vIGtpdCk6IFZJQ1RPUllfUkVNQVBfU1lOQz0wLCBwYXJhIG8gY2jDo28gcXVlIHNvbWUgYW8gYW5kYXIgbXVpdG8uIFJpc2NvIG1lZGlkbzogcG9kZSBwZXJkZXIgYSBwbGFjYSBkZSB2w61kZW8gbmEgZW50cmFkYSBkbyBtdW5kbyAoMzQgZGUgMTE1IHZlemVzIHNlbSBvIHN5bmMsIGVtIG91dHJvIGZvcmspIGUgZmF6IGRlY2FscXVlcyBwaXNjYXJlbS4gRGVpeGUgZGVzbGlnYWRvLiBBIGNvcnJlw6fDo28gZGVmaW5pdGl2YSAoVklDVE9SWV9SRU1BUF9TWU5DX01TKSB2aXJhIHBhZHLDo28gcXVhbmRvIGVudHJhciBuYSBidWlsZCDDum5pY2EuJykKJHR0LlNldFRvb2xUaXAoJGNNbmssICdKb2dhIGNvbSBtb3VzZSBlIHRlY2xhZG8gZW0gdmV6IGRlIGNvbnRyb2xlICh0ZWNsYXMgbm8gYXJxdWl2byBkZSB0ZWNsYXMgZGVzdGUgUEMpLiBDb20gaXN0byBsaWdhZG8gbyBjdXJzb3IgZmljYSBwcmVzbyBuYSBqYW5lbGEgZG8gam9nbzsgQWx0LVRhYiBzb2x0YS4nKQokdHQuU2V0VG9vbFRpcCgkdGJTZW5zLCAnUXVhbnRvIGEgY8OibWVyYSBnaXJhIHBvciBtb3ZpbWVudG8gZG8gbW91c2UgKGxpbmhhIFNlbnNpdGl2aXR5IGRvIGFycXVpdm8gZGUgdGVjbGFzKS4gR3JhdmEgc296aW5obyBhbyBzb2x0YXIgbyBjb250cm9sZTsgdmFsZSBuYSBwcsOzeGltYSB2ZXogcXVlIGFicmlyIG8gam9nby4nKQokdHQuU2V0VG9vbFRpcCgkYlRlYywgJ0FicmUgbyBhcnF1aXZvIGRlIHRlY2xhcyBubyBCbG9jbyBkZSBOb3Rhcy4gRWRpdGUgY29tIG8gam9nbyBmZWNoYWRvLicpCiR0dC5TZXRUb29sVGlwKCRiU2Vuc1AsICJWb2x0YSBhIHZlbG9jaWRhZGUgZGEgY8OibWVyYSBwYXJhICRTZW5zUGFkcmFvIChuw6NvIG1leGUgbmFzIHRlY2xhcykuIikKJHR0LlNldFRvb2xUaXAoJGNTb20sICdEZXNsaWdhZG86IG8gam9nbyBhYnJlIG11ZG8gKHPDsyBlbGUsIG5vIG1peGVyIGRvIFdpbmRvd3MpLicpCgokc2NyaXB0Om9jdXBhZG8gPSAkZmFsc2UKZnVuY3Rpb24gR2V0LU1vZG9BYmEgeyBzd2l0Y2ggKCR0YWJzLlNlbGVjdGVkSW5kZXgpIHsgMSB7ICdhanVkYXInIH0gMiB7ICdtdWx0aXBsYXllcicgfSAzIHsgJ2NvbXBvbmVudGVzJyB9IGRlZmF1bHQgeyAnam9nYXInIH0gfSB9CmZ1bmN0aW9uIEdldC1EYUphbmVsYSB7CiAgICAkbyA9IFtvcmRlcmVkXUB7fQogICAgJG8uTW9kbyA9IEdldC1Nb2RvQWJhCiAgICAkby5Db25zb2xlID0gaWYgKCRyWC5DaGVja2VkKSB7ICdYJyB9IGVsc2UgeyAnUycgfQogICAgJG8uUlQgPSBpZiAoJGNSVC5DaGVja2VkKSB7ICcxJyB9IGVsc2UgeyAnMCcgfQogICAgJG8uVXBzY2FsaW5nID0gaWYgKCRyQ2guQ2hlY2tlZCkgeyAnY2hlaWEnIH0gZWxzZWlmICgkclEuQ2hlY2tlZCkgeyAncXVhbGl0eScgfSBlbHNlaWYgKCRyQi5DaGVja2VkKSB7ICdiYWxhbmNlZCcgfSBlbHNlaWYgKCRyRC5DaGVja2VkKSB7ICdwZXJmb3JtYW5jZScgfSBlbHNlIHsgJ3Byb3ByaWEnIH0KICAgICRvLkZHID0gaWYgKCRjRkcuQ2hlY2tlZCkgeyAnMScgfSBlbHNlIHsgJzAnIH0KICAgICRvLkZHRGVidWcgPSBpZiAoJGNGRC5DaGVja2VkKSB7ICcxJyB9IGVsc2UgeyAnMCcgfQogICAgJG8uU29tID0gaWYgKCRjU29tLkNoZWNrZWQpIHsgJzEnIH0gZWxzZSB7ICcwJyB9CiAgICAkby5CdWlsZCA9IGlmICgkckRsLkNoZWNrZWQpIHsgJ2Rsc3MnIH0gZWxzZSB7ICdqb2dhdmVsJyB9CiAgICAkby5DaGFvID0gaWYgKCRjQ2guQ2hlY2tlZCkgeyAnMScgfSBlbHNlIHsgJzAnIH0KICAgICRvLk1uayA9IGlmICgkY01uay5DaGVja2VkKSB7ICcxJyB9IGVsc2UgeyAnMCcgfQogICAgJG8uTm9tZSA9ICR0Tm9tZS5UZXh0LlRyaW0oKQogICAgJG8KfQpmdW5jdGlvbiBTZXQtTmFKYW5lbGEoJG8pIHsKICAgICRyUy5DaGVja2VkID0gJG8uQ29uc29sZSAtbmUgJ1gnOyAkclguQ2hlY2tlZCA9ICRvLkNvbnNvbGUgLWVxICdYJzsgJGNSVC5DaGVja2VkID0gJG8uUlQgLWVxICcxJwogICAgJHJQci5DaGVja2VkID0gJG8uVXBzY2FsaW5nIC1lcSAncHJvcHJpYSc7ICRyQ2guQ2hlY2tlZCA9ICRvLlVwc2NhbGluZyAtZXEgJ2NoZWlhJwogICAgJHJRLkNoZWNrZWQgPSAkby5VcHNjYWxpbmcgLWVxICdxdWFsaXR5JzsgJHJCLkNoZWNrZWQgPSAkby5VcHNjYWxpbmcgLWVxICdiYWxhbmNlZCc7ICRyRC5DaGVja2VkID0gJG8uVXBzY2FsaW5nIC1lcSAncGVyZm9ybWFuY2UnCiAgICAkY0ZHLkNoZWNrZWQgPSAkby5GRyAtZXEgJzEnOyAkY0ZELkNoZWNrZWQgPSAkby5GR0RlYnVnIC1lcSAnMSc7ICRjU29tLkNoZWNrZWQgPSAkby5Tb20gLWVxICcxJwogICAgJHJKLkNoZWNrZWQgPSAkby5CdWlsZCAtbmUgJ2Rsc3MnOyAkckRsLkNoZWNrZWQgPSAkby5CdWlsZCAtZXEgJ2Rsc3MnOyAkY0NoLkNoZWNrZWQgPSAkby5DaGFvIC1lcSAnMScKICAgICRjTW5rLkNoZWNrZWQgPSAkby5NbmsgLWVxICcxJwp9CmZ1bmN0aW9uIFVwZGF0ZS1KYW5lbGEoJHF1ZW0pIHsKICAgIGlmICgkc2NyaXB0Om9jdXBhZG8pIHsgcmV0dXJuIH07ICRzY3JpcHQ6b2N1cGFkbyA9ICR0cnVlCiAgICB0cnkgewogICAgICAgICRzID0gR2V0LVN1cG9ydGUKICAgICAgICBpZiAoJHF1ZW0gLWVxICRySiAtYW5kICRySi5DaGVja2VkIC1hbmQgKCRyUS5DaGVja2VkIC1vciAkckIuQ2hlY2tlZCAtb3IgJHJELkNoZWNrZWQpKSB7ICRyUHIuQ2hlY2tlZCA9ICR0cnVlIH0gICAjIHozMiBuw6NvIHRlbSBETFNTCiAgICAgICAgJHIgPSBSZXNvbHZlLU9wY29lcyAoR2V0LURhSmFuZWxhKQogICAgICAgIFNldC1OYUphbmVsYSAkci5PcGNvZXMKICAgICAgICAka2l0ID0gJEwuVGlwbyAtZXEgJ2tpdCc7ICRrbyA9IFRlc3QtS2l0T3Bjb2VzCiAgICAgICAgIyBLaXQgMjAgY29tIC1PcGNvZXM6IGEgTUVTTUEgYWJhIGRvIFBDIGxvY2FsICh2ZXJzw6NvIHZlbSBkbyBzZXJ2aWRvcjsgc2VtIGEgZXNjb2xoYSBkZSB2ZXJzw6NvIGUgc2VtIG8gIkNow6NvIikuCiAgICAgICAgIyBLaXQgc2VtIC1PcGNvZXM6IGEgdGVsYSBkZSBhbnRlcyAoc8OzIGEgdmVyc8OjbyBkZWZpbmlkYSBwb3IgcXVlbSBvcmdhbml6YSkuCiAgICAgICAgZm9yZWFjaCAoJGcgaW4gJGdDLCAkZ0ksICRnRiwgJGdWKSB7ICRnLlZpc2libGUgPSAoLW5vdCAka2l0KSAtb3IgJGtvIH0KICAgICAgICAkZEtpdC5WaXNpYmxlID0gJGtpdCAtYW5kIC1ub3QgJGtvCiAgICAgICAgJGRLaXQuVGV4dCA9IGlmICgka2l0IC1hbmQgLW5vdCAka28pIHsKICAgICAgICAgICAgJHByZSA9IGlmICgkTC5UZW1PcGNvZXMgLWFuZCAkc2NyaXB0Ok9wY0pvYikgeyAiUGVyZ3VudGFuZG8gYW8ga2l0IHF1YWlzIG9ww6fDtWVzIGVzdGUgUEMgYWNlaXRhIChhbGd1bnMgc2VndW5kb3MgbmEgcHJpbWVpcmEgdmV6KS4uLmByYG5gcmBuIiB9IGVsc2VpZiAoJEwuVGVtT3Bjb2VzIC1hbmQgJHNjcmlwdDpPcGNFcnJvKSB7ICJPcMOnw7VlcyBpbmRpc3BvbsOtdmVpcyBhZ29yYTogJCgkc2NyaXB0Ok9wY0Vycm8pLmByYG5gcmBuIiB9IGVsc2UgeyAnJyB9CiAgICAgICAgICAgICIke3ByZX1WZXJzw6NvIHBhcmEgam9nYXI6IGRlZmluaWRhIHBvciBxdWVtIG9yZ2FuaXphIG9zIHRlc3Rlcy4gTyBraXQgYmFpeGEsIGNvbmZlcmUgKGhhc2ggZSBhc3NpbmF0dXJhKSBlIGFicmUgY29tIGFzIGNvbmZpZ3VyYcOnw7VlcyBjZXJ0YXMgcGFyYSBlc3RlIFBDLmByYG5gcmBuJFR4dEtpdFNlcnZpZG9yIiB9IGVsc2UgeyAnJyB9CiAgICAgICAgaWYgKCRraXQgLWFuZCAtbm90ICRrbykgeyAkZEtpdC5TaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDU1NiwgMjAwKTsgJGRLaXQuRm9udCA9ICRmLkZvbnQ7ICRkS2l0LkZvcmVDb2xvciA9IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDQwLCA0MCwgNDApIH0KICAgICAgICAkZFByZXAuVG9wID0gaWYgKCRraXQgLWFuZCAtbm90ICRrbykgeyAyMTQgfSBlbHNlIHsgMiB9CiAgICAgICAgaWYgKCRrbykgewogICAgICAgICAgICAkayA9IEdldC1PcGNvZXNLaXQ7ICR1cCA9IEAoJGsuYWNlaXRhLnVwc2NhbGluZykKICAgICAgICAgICAgJHJKLlRleHQgPSAiVmVyc8OjbyBkbyBqb2dvOiAkKCRrLmV4ZSkg4oCUIGRlZmluaWRhIHBvciBxdWVtIG9yZ2FuaXphIG9zIHRlc3RlcyI7ICRySi5DaGVja2VkID0gJHRydWU7ICRySi5FbmFibGVkID0gJGZhbHNlCiAgICAgICAgICAgICRyRGwuVmlzaWJsZSA9ICRmYWxzZTsgJGNDaC5WaXNpYmxlID0gJGZhbHNlOyAkZ1YuVGV4dCA9ICdWZXJzw6NvIGRvIGpvZ28gZSBvdXRyb3MnCiAgICAgICAgICAgICRyUy5FbmFibGVkID0gJ1MnIC1pbiBAKCRrLmFjZWl0YS5jb25zb2xlKTsgJHJYLkVuYWJsZWQgPSAnWCcgLWluIEAoJGsuYWNlaXRhLmNvbnNvbGUpCiAgICAgICAgICAgICRyUHIuRW5hYmxlZCA9ICdwcm9wcmlhJyAtaW4gJHVwOyAkckNoLkVuYWJsZWQgPSAnY2hlaWEnIC1pbiAkdXAKICAgICAgICAgICAgJHJRLkVuYWJsZWQgPSAncXVhbGl0eScgLWluICR1cDsgJHJCLkVuYWJsZWQgPSAnYmFsYW5jZWQnIC1pbiAkdXA7ICRyRC5FbmFibGVkID0gJ3BlcmZvcm1hbmNlJyAtaW4gJHVwCiAgICAgICAgICAgICRjUlQuRW5hYmxlZCA9IFtib29sXSRrLmFjZWl0YS5ydDsgJGNTb20uRW5hYmxlZCA9ICRrLmFjZWl0YS5zb20gLW5lICRmYWxzZQogICAgICAgICAgICBTZXQtRGljYUxpbmsgJGREbHNzICQoaWYgKCRzLkRsc3MpIHsgJycgfSBlbHNlIHsgIkRMU1MgaW5kaXNwb27DrXZlbDogJCgkcy5EbHNzUG9ycXVlKS4iIH0pCiAgICAgICAgfSBlbHNlIHsKICAgICAgICAgICAgZm9yZWFjaCAoJGMgaW4gJHJRLCAkckIsICRyRCkgeyAkYy5FbmFibGVkID0gJHMuRGxzcyB9CiAgICAgICAgICAgIFNldC1EaWNhTGluayAkZERsc3MgJChpZiAoJHMuRGxzcyAtb3IgJGtpdCkgeyAnJyB9IGVsc2UgeyAiRExTUyBpbmRpc3BvbsOtdmVsOiAkKCRzLkRsc3NQb3JxdWUpLiIgfSkKICAgICAgICAgICAgJHJEbC5FbmFibGVkID0gW2Jvb2xdJHNjcmlwdDpEbHNzIC1hbmQgLW5vdCAkTC5FeGVVbmljbwogICAgICAgIH0KICAgICAgICAkbWYgPSBHZXQtTW5rRmFsdGEKICAgICAgICAkY01uay5FbmFibGVkID0gLW5vdCAkbWYKICAgICAgICAkY01uay5UZXh0ID0gaWYgKCRtZikgeyAiTW91c2UgZSB0ZWNsYWRvIOKAlCAkbWYiIH0gZWxzZSB7ICdNb3VzZSBlIHRlY2xhZG8gKG8gY3Vyc29yIGZpY2EgcHJlc28gbm8gam9nbzsgQWx0LVRhYiBzb2x0YSknIH0KICAgICAgICAjIHZlbG9jaWRhZGUgZGEgY8OibWVyYTogc8OzIG5vIFBDIGxvY2FsLCBjb20gbyBhcnF1aXZvIGRlIHRlY2xhcyBlIG8gbW91c2UgZSB0ZWNsYWRvIGRpc3BvbsOtdmVsCiAgICAgICAgJHRlbVNlbnMgPSAkTC5UaXBvIC1lcSAnbG9jYWwnIC1hbmQgLW5vdCAkbWYKICAgICAgICBmb3JlYWNoICgkYyBpbiAkbFNlbnMsICR0YlNlbnMsICRsU2Vuc1YsICRiVGVjLCAkYlNlbnNQLCAkZFNlbnMpIHsgJGMuVmlzaWJsZSA9ICRMLlRpcG8gLWVxICdsb2NhbCcgfQogICAgICAgIGZvcmVhY2ggKCRjIGluICRsU2VucywgJHRiU2VucywgJGxTZW5zViwgJGJUZWMsICRiU2Vuc1ApIHsgJGMuRW5hYmxlZCA9ICR0ZW1TZW5zIH0KICAgICAgICBpZiAoJEwuVGlwbyAtZXEgJ2xvY2FsJyAtYW5kIC1ub3QgJHNjcmlwdDpTZW5zTWV4ZW5kbykgewogICAgICAgICAgICAkc3YgPSBHZXQtU2Vuc01uawogICAgICAgICAgICBpZiAoJG51bGwgLW5lICRzdikgeyAkc2NyaXB0OlNlbnNDYXJyZWdhbmRvID0gJHRydWU7ICR0YlNlbnMuVmFsdWUgPSBbTWF0aF06Ok1pbigkdGJTZW5zLk1heGltdW0sIFtNYXRoXTo6TWF4KCR0YlNlbnMuTWluaW11bSwgW2ludF1bTWF0aF06OlJvdW5kKCRzdiAvICRTZW5zUGFzc28pKSk7ICRzY3JpcHQ6U2Vuc0NhcnJlZ2FuZG8gPSAkZmFsc2UKICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgJGxTZW5zVi5UZXh0ID0gJHN2LlRvU3RyaW5nKCcwLjAwMCcsIFtHbG9iYWxpemF0aW9uLkN1bHR1cmVJbmZvXTo6SW52YXJpYW50Q3VsdHVyZSkgfQogICAgICAgICAgICAjIHZhbGlkYcOnw6NvIGRvIGFycXVpdm8gcGFyYSBvIGV4ZSBxdWUgdmFpIHJvZGFyOiB1bSBub21lL3RlY2xhIGRlc2NvbmhlY2lkbyBkZXNsaWdhIG8gbW91c2UgZSB0ZWNsYWRvIG5vIGpvZ28KICAgICAgICAgICAgJGV4ZU1uayA9IChHZXQtQ2hhbWFkYSAkci5PcGNvZXMpLkV4ZQogICAgICAgICAgICAkdHYgPSBpZiAoJG1mKSB7ICRudWxsIH0gZWxzZSB7IFRlc3QtQXJxdWl2b1RlY2xhcyAoR2V0LU1ua0luaVBhcmEgJGV4ZU1uaykgKFRlc3QtRXhlVGV4dG8gJGV4ZU1uayAnVmVoaWNsZVRvZ2dsZScpIChUZXN0LUV4ZVRleHRvICRleGVNbmsgJ01lbnVUb2dnbGUnKSB9CiAgICAgICAgICAgIGlmICgkdHYgLWFuZCAtbm90ICR0di5PaykgewogICAgICAgICAgICAgICAgJGRTZW5zLlRleHQgPSAiQXRlbsOnw6NvOiBvIGpvZ28gcmVjdXNhcmlhIG8gYXJxdWl2byBkZSB0ZWNsYXMgKCQoJHR2LkVycm8pKSBlIG8gbW91c2UgZSB0ZWNsYWRvIGZpY2FyaWEgZGVzbGlnYWRvLiBDb3JyaWphIGVtIEVkaXRhciB0ZWNsYXMuIgogICAgICAgICAgICAgICAgJGRTZW5zLkZvcmVDb2xvciA9IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDE3MCwgNjAsIDApCiAgICAgICAgICAgIH0gZWxzZWlmICgtbm90ICRzY3JpcHQ6U2Vuc01zZykgewogICAgICAgICAgICAgICAgJGRTZW5zLkZvcmVDb2xvciA9ICRjaW56YQogICAgICAgICAgICAgICAgJGRTZW5zLlRleHQgPSBpZiAoJG1mKSB7ICcnIH0gZWxzZWlmICgkbnVsbCAtZXEgJHN2KSB7ICdOw6NvIGFjaGVpIGEgbGluaGEgU2Vuc2l0aXZpdHkgbm8gYXJxdWl2byBkZSB0ZWNsYXM6IG1vdmVyIG8gY29udHJvbGUgYWNyZXNjZW50YS4nIH0KICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgZWxzZWlmICgkdHYuQ2Fycm8gLW9yICR0di5NZW51KSB7IChAKCR0di5DYXJybywgJHR2Lk1lbnUpIHwgV2hlcmUtT2JqZWN0IHsgJF8gfSkgLWpvaW4gJyAnIH0KICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgZWxzZSB7ICJQYWRyw6NvICQoJFNlbnNQYWRyYW8uVG9TdHJpbmcoJzAuMDAwJywgW0dsb2JhbGl6YXRpb24uQ3VsdHVyZUluZm9dOjpJbnZhcmlhbnRDdWx0dXJlKSkuIE1haW9yID0gZ2lyYSBtYWlzIHLDoXBpZG8uIFZhbGUgbmEgcHLDs3hpbWEgdmV6IHF1ZSBhYnJpciBvIGpvZ28uIiB9CiAgICAgICAgICAgIH0KICAgICAgICAgICAgaWYgKCR0dCkgeyAkdHQuU2V0VG9vbFRpcCgkZFNlbnMsICRkU2Vucy5UZXh0KSB9CiAgICAgICAgfQogICAgICAgICRlaERsc3MgPSAkci5PcGNvZXMuVXBzY2FsaW5nIC1pbiAncXVhbGl0eScsJ2JhbGFuY2VkJywncGVyZm9ybWFuY2UnCiAgICAgICAgJGNGRy5FbmFibGVkID0gJHMuRmcgLWFuZCAkZWhEbHNzCiAgICAgICAgJGNGRC5FbmFibGVkID0gJGNGRy5FbmFibGVkIC1hbmQgJGNGRy5DaGVja2VkCiAgICAgICAgU2V0LURpY2FMaW5rICRkRkcgJChpZiAoJGtpdCAtYW5kIC1ub3QgJGtvKSB7ICcnIH0gZWxzZWlmICgtbm90ICRzLkZnKSB7ICJJbmRpc3BvbsOtdmVsOiAkKCRzLkZnUG9ycXVlKS4iIH0gZWxzZWlmICgtbm90ICRlaERsc3MpIHsgJ0VzY29saGEgdW0gbW9kbyBETFNTIHBhcmEgbGliZXJhci4nIH0gZWxzZSB7ICJOZXN0YSBwbGFjYTogJCgkcy5GZ1RpcG8pIiB9KQogICAgICAgICRjQ2guRW5hYmxlZCA9ICRyLk9wY29lcy5CdWlsZCAtZXEgJ2Rsc3MnOyAkY0NoLlZpc2libGUgPSAtbm90ICRMLkV4ZVVuaWNvIC1hbmQgLW5vdCAka2l0CiAgICAgICAgaWYgKCRMLlRpcG8gLWVxICdsb2NhbCcpIHsKICAgICAgICAgICAgIyBwcmVwYXJvIGRvIGV4ZSBxdWUgdmFpIHJvZGFyIGNvbSBlc3RhcyBvcMOnw7VlcyAobWFyY2EgcG9yIGhhc2gpICsgcGVyZmlsIHN1Z2VyaWRvCiAgICAgICAgICAgICRjYyA9IEdldC1DaGFtYWRhICRyLk9wY29lczsgJHBlID0gR2V0LVByZXBhcm8gJGNjLkV4ZSAkY2MuQnVpbGQKICAgICAgICAgICAgJHRwID0gR2V0LVRleHRvUHJlcGFybyAkcGU7ICRsayA9IGlmICgtbm90ICRwZS5Qb2RlKSB7ICcnIH0gZWxzZWlmICgkcGUuRmVpdG8pIHsgJ1ByZXBhcmFyIGRlIG5vdm8nIH0gZWxzZSB7ICdQcmVwYXJhciBvIGpvZ28uLi4nIH0KICAgICAgICAgICAgJGRQcmVwLlRleHQgPSBpZiAoJGxrKSB7ICIkdHAgICRsayIgfSBlbHNlIHsgJHRwIH0KICAgICAgICAgICAgJGRQcmVwLkxpbmtBcmVhID0gaWYgKCRsaykgeyBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkxpbmtBcmVhKCgkdHAuTGVuZ3RoICsgMiksICRsay5MZW5ndGgpIH0gZWxzZSB7IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuTGlua0FyZWEoMCwgMCkgfQogICAgICAgICAgICAkZFByZXAuRm9yZUNvbG9yID0gaWYgKCRwZS5GZWl0bykgeyBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigzMCwgMTIwLCA1MCkgfSBlbHNlIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkgfQogICAgICAgICAgICAkZFBlcmZpbC5UZXh0ID0gR2V0LVRleHRvUGVyZmlsCiAgICAgICAgfSBlbHNlaWYgKCRMLlRlbVByZXBhcmFyKSB7CiAgICAgICAgICAgICMga2l0IDIwOiBvIGVzdGFkbyB2ZW0gZG8gd29ya2VyOyBvIC1Kb2dhciBkbyBraXQgasOhIHByw6ktY2FycmVnYSwgZW50w6NvIGFxdWkgc8OzIGluZm9ybWEgZSBvZmVyZWNlIGEgamFuZWxhCiAgICAgICAgICAgICRwZSA9IEdldC1QcmVwYXJvICcnICcnCiAgICAgICAgICAgICR0cCA9IEdldC1UZXh0b1ByZXBhcm8gJHBlOyAkbGsgPSBpZiAoLW5vdCAkcGUuUG9kZSkgeyAnJyB9IGVsc2VpZiAoJHBlLktpdC5yb2RhbmRvKSB7ICdWZXIgbyBwcmVwYXJvJyB9IGVsc2VpZiAoJHBlLkZlaXRvKSB7ICdQcmVwYXJhciBkZSBub3ZvJyB9IGVsc2UgeyAnUHJlcGFyYXIgbyBqb2dvLi4uJyB9CiAgICAgICAgICAgICRkUHJlcC5UZXh0ID0gaWYgKCRsaykgeyAiJHRwICAkbGsiIH0gZWxzZSB7ICR0cCB9CiAgICAgICAgICAgICRkUHJlcC5MaW5rQXJlYSA9IGlmICgkbGspIHsgTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5MaW5rQXJlYSgoJHRwLkxlbmd0aCArIDIpLCAkbGsuTGVuZ3RoKSB9IGVsc2UgeyBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkxpbmtBcmVhKDAsIDApIH0KICAgICAgICAgICAgJGRQcmVwLkZvcmVDb2xvciA9IGlmICgkcGUuRmVpdG8pIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMzAsIDEyMCwgNTApIH0gZWxzZSB7IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDE3MCwgNjAsIDApIH0KICAgICAgICB9CiAgICAgICAgaWYgKCRrbykgeyAkZFBlcmZpbC5UZXh0ID0gR2V0LVRleHRvUGVyZmlsIH0KICAgICAgICAjIG11bHRpcGxheWVyCiAgICAgICAgJG1wRmFsdGEgPSBHZXQtTXBGYWx0YQogICAgICAgICR0Tm9tZS5FbmFibGVkID0gLW5vdCAkbXBGYWx0YQogICAgICAgICRkTm9tZS5UZXh0ID0gaWYgKCRtcEZhbHRhKSB7ICJJbmRpc3BvbsOtdmVsOiAkbXBGYWx0YS4iIH0gZWxzZWlmICgkci5PcGNvZXMuTm9tZSAtbm90bWF0Y2ggJFJlZ2V4Tm9tZSkgeyAnTGV0cmFzIHNlbSBhY2VudG8sIG7Dum1lcm9zLCBlc3Bhw6dvLCBfIG91IC0gKGF0w6kgMjQpLicgfSBlbHNlIHsgJ8OJIG8gbm9tZSBxdWUgb3Mgb3V0cm9zIGpvZ2Fkb3JlcyB2ZWVtLicgfQogICAgICAgICRsTXBPcC5UZXh0ID0gaWYgKCRrbykgeyAiVXNhIGFzIG9ww6fDtWVzIGVzY29saGlkYXMgbmEgYWJhIEpvZ2FyLiAkVHh0S2l0U2Vydmlkb3IiIH0gZWxzZWlmICgka2l0KSB7ICRUeHRLaXRTZXJ2aWRvciB9IGVsc2UgeyAnVXNhIGEgdmVyc8OjbyBlIGFzIG9ww6fDtWVzIGVzY29saGlkYXMgbmEgYWJhIEpvZ2FyLicgfQogICAgICAgICMgYWp1ZGFyCiAgICAgICAgJGUgPSBHZXQtRXN0YWRvQWp1ZGEKICAgICAgICAkbEFqRXN0LlRleHQgPSBpZiAoLW5vdCAkZS5EaXNwb25pdmVsKSB7ICJJbmRpc3BvbsOtdmVsIG5lc3RlIFBDOiAkKCRlLlBvcnF1ZSkuIiB9IGVsc2UgeyAiQWdvcmE6ICQoJGUuVGV4dG8pIiB9CiAgICAgICAgJGJQYS5WaXNpYmxlID0gJGUuRGlzcG9uaXZlbCAtYW5kICRlLlBvZGVQYXJhckFnb3JhCiAgICAgICAgIyBjb21wb25lbnRlcyAoYSBjb25mZXLDqm5jaWEgY3VzdGEgfjEgczogc8OzIHF1YW5kbyBhIGFiYSBlc3TDoSBhYmVydGEgb3UgasOhIGjDoSBlc3RhZG8gZ3VhcmRhZG8pCiAgICAgICAgaWYgKCRyLk9wY29lcy5Nb2RvIC1lcSAnY29tcG9uZW50ZXMnIC1vciAkc2NyaXB0OlBhY0NhY2hlKSB7CiAgICAgICAgICAgICRwcyA9IEdldC1Fc3RhZG9QYWNvdGVzCiAgICAgICAgICAgIGZvcmVhY2ggKCRwYWMgaW4gJFBhY290ZXMuVmFsdWVzKSB7CiAgICAgICAgICAgICAgICAkcGUgPSAkcHNbJHBhYy5JZF07ICR1ID0gJENvVWlbJHBhYy5JZF0KICAgICAgICAgICAgICAgICR1LkVzdGFkby5UZXh0ID0gR2V0LVRleHRvUGFjb3RlICRwYWMgJHBlCiAgICAgICAgICAgICAgICAkdS5Fc3RhZG8uRm9yZUNvbG9yID0gaWYgKCRwZS5Fc3RhZG8gLWVxICdvaycgLWFuZCAtbm90ICRwZS5BcGxpY2EpIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMzAsIDEyMCwgNTApIH0gZWxzZWlmICgkcGUuQXBsaWNhKSB7ICRjaW56YSB9IGVsc2UgeyBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNzAsIDYwLCAwKSB9CiAgICAgICAgICAgICAgICAkdS5Cb3Rhby5UZXh0ID0gaWYgKCRzY3JpcHQ6QmFpeGFuZG8gLWFuZCAkc2NyaXB0OkJhaXhhbmRvLklkIC1lcSAkcGFjLklkKSB7ICdCYWl4YW5kby4uLicgfSBlbHNlaWYgKCRwZS5Fc3RhZG8gLWVxICdvaycpIHsgJ0luc3RhbGFkbycgfSBlbHNlaWYgKCRwZS5Fc3RhZG8gLWVxICdpbnZhbGlkbycpIHsgJ0JhaXhhciBkZSBub3ZvLi4uJyB9IGVsc2UgeyAnQmFpeGFyLi4uJyB9CiAgICAgICAgICAgICAgICAkdS5Cb3Rhby5FbmFibGVkID0gKC1ub3QgJHNjcmlwdDpCYWl4YW5kbykgLWFuZCAoLW5vdCAkcGUuQXBsaWNhKSAtYW5kICRwZS5Qb2RlIC1hbmQgJHBlLkVzdGFkbyAtbmUgJ29rJwogICAgICAgICAgICB9CiAgICAgICAgfQogICAgICAgICMgYm90w6NvIGUgcmVzdW1vCiAgICAgICAgc3dpdGNoICgkci5PcGNvZXMuTW9kbykgewogICAgICAgICAgICAnYWp1ZGFyJyAgICAgIHsgJGJKLlRleHQgPSBpZiAoLW5vdCAkZS5EaXNwb25pdmVsKSB7ICdJTkRJU1BPTsONVkVMJyB9IGVsc2UgeyBzd2l0Y2ggKCRlLkFjYW8pIHsgJ2VudHJhcicgeyAnRU5UUkFSIE5BIEZJTEEnIH0gJ3NhaXInIHsgJ1NBSVIgREEgRklMQScgfSAnY29udGludWFyJyB7ICdDT05USU5VQVIgTkEgRklMQScgfSBkZWZhdWx0IHsgJ1BBUkFORE8uLi4nIH0gfSB9CiAgICAgICAgICAgICAgICAgICAgICAgICAgICAkYkouRW5hYmxlZCA9ICRlLkRpc3Bvbml2ZWwgLWFuZCBbYm9vbF0kZS5BY2FvIH0KICAgICAgICAgICAgJ211bHRpcGxheWVyJyB7ICRiSi5UZXh0ID0gJ0VOVFJBUiBOTyBNVUxUSVBMQVlFUic7ICRiSi5FbmFibGVkID0gKC1ub3QgJG1wRmFsdGEpIC1hbmQgKCRyLk9wY29lcy5Ob21lIC1tYXRjaCAkUmVnZXhOb21lKSB9CiAgICAgICAgICAgICdjb21wb25lbnRlcycgeyAkYkouVGV4dCA9ICdWT0xUQVIgUEFSQSBKT0dBUic7ICRiSi5FbmFibGVkID0gJHRydWUgfQogICAgICAgICAgICBkZWZhdWx0ICAgICAgIHsgJGJKLlRleHQgPSAnSk9HQVInOyAkYkouRW5hYmxlZCA9ICR0cnVlIH0KICAgICAgICB9CiAgICAgICAgaWYgKCRzY3JpcHQ6QXR1RXN0YWRvIC1pbiAnYXR1YWxpemFyJywgJ2F0dWFsaXphbmRvJywgJ3JlYWJyaW5kbycpIHsgJGJKLlRleHQgPSAnQVRVQUxJWkFORE8uLi4nOyAkYkouRW5hYmxlZCA9ICRmYWxzZSB9ICAgIyBuw6NvIGFicmUgbmFkYSBjb20gbyBraXQgdHJvY2FuZG8gYXJxdWl2b3MKICAgICAgICBVcGRhdGUtTGluaGFUb3BvCiAgICAgICAgJGJKLkJhY2tDb2xvciA9IGlmICgkYkouRW5hYmxlZCkgeyBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigzMCwgMTQwLCA2MCkgfSBlbHNlIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTUwLCAxNTAsIDE1MCkgfQogICAgICAgICRsUmVzLlRleHQgPSBHZXQtUmVzdW1vICRyCiAgICB9IGZpbmFsbHkgeyAkc2NyaXB0Om9jdXBhZG8gPSAkZmFsc2UgfQp9CgpTZXQtTmFKYW5lbGEgJGVudHJhZGE7ICR0Tm9tZS5UZXh0ID0gJGVudHJhZGEuTm9tZQokdGFicy5TZWxlY3RlZEluZGV4ID0gc3dpdGNoICgkZW50cmFkYS5Nb2RvKSB7ICdhanVkYXInIHsgMSB9ICdtdWx0aXBsYXllcicgeyAyIH0gJ2NvbXBvbmVudGVzJyB7IDMgfSBkZWZhdWx0IHsgMCB9IH0KZm9yZWFjaCAoJGMgaW4gJHJTLCAkclgsICRyUHIsICRyQ2gsICRyUSwgJHJCLCAkckQsICRySiwgJHJEbCkgeyAkYy5BZGRfQ2hlY2tlZENoYW5nZWQoeyBwYXJhbSgkcywgJGUpIGlmICgkcy5DaGVja2VkKSB7IFVwZGF0ZS1KYW5lbGEgJHMgfSB9KSB9CmZvcmVhY2ggKCRjIGluICRjUlQsICRjRkcsICRjRkQsICRjQ2gsICRjU29tLCAkY01uaykgeyAkYy5BZGRfQ2hlY2tlZENoYW5nZWQoeyBwYXJhbSgkcywgJGUpIFVwZGF0ZS1KYW5lbGEgJHMgfSkgfQokdE5vbWUuQWRkX1RleHRDaGFuZ2VkKHsgVXBkYXRlLUphbmVsYSAkdE5vbWUgfSkKIyBQcmltZWlyYSB2ZXogbm8ga2l0IChzZW0gbGF1bmNoZXIuanNvbik6IGFzIG9ww6fDtWVzIGNvbWXDp2FtIHBlbG8gcGFkcmFvIGRhIHZlcnPDo28gcGFyYSBqb2dhciAodW1hIHZleiBzw7MpLgpmdW5jdGlvbiBVc2UtUGFkcmFvS2l0IHsKICAgIGlmICgtbm90ICRzY3JpcHQ6U2VtUHJlZnMgLW9yICRzY3JpcHQ6UGFkcmFvQXBsaWNhZG8pIHsgcmV0dXJuIH0KICAgICRrID0gR2V0LU9wY29lc0tpdDsgaWYgKC1ub3QgJGsgLW9yIC1ub3QgJGsucGFkcmFvKSB7IHJldHVybiB9CiAgICAkbyA9IEdldC1EYUphbmVsYTsgZm9yZWFjaCAoJGMgaW4gJGsucGFkcmFvLktleXMpIHsgaWYgKCRrLnBhZHJhb1skY10pIHsgJG9bJGNdID0gJGsucGFkcmFvWyRjXSB9IH0KICAgICRzY3JpcHQ6b2N1cGFkbyA9ICR0cnVlOyB0cnkgeyBTZXQtTmFKYW5lbGEgJG8gfSBmaW5hbGx5IHsgJHNjcmlwdDpvY3VwYWRvID0gJGZhbHNlIH0KICAgICRzY3JpcHQ6UGFkcmFvQXBsaWNhZG8gPSAkdHJ1ZQp9ClVzZS1QYWRyYW9LaXQgICAjIGNvbSByZXNwb3N0YSBqw6EgZGlzcG9uw612ZWwgKHRlc3RlcyksIGFwbGljYSBuYSBob3JhCiMgdmVsb2NpZGFkZSBkYSBjw6JtZXJhOiBncmF2YSAwLDcgcyBkZXBvaXMgZGUgcGFyYXIgZGUgbWV4ZXIgKG7Do28gYSBjYWRhIHBhc3NvIGRvIGNvbnRyb2xlKQokcmVsU2VucyA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGltZXI7ICRyZWxTZW5zLkludGVydmFsID0gNzAwCiRyZWxTZW5zLkFkZF9UaWNrKHsKICAgICRyZWxTZW5zLlN0b3AoKQogICAgJHYgPSAkdGJTZW5zLlZhbHVlICogJFNlbnNQYXNzbzsgJG0gPSBTZXQtU2Vuc01uayAkdjsgJHNjcmlwdDpTZW5zTWV4ZW5kbyA9ICRmYWxzZQogICAgJHNjcmlwdDpTZW5zTXNnID0gW2Jvb2xdJG0KICAgICRkU2Vucy5UZXh0ID0gaWYgKCRtKSB7ICJOw6NvIGdyYXZlaTogJG0uIiB9IGVsc2UgeyAiR3JhdmFkbzogJCgkdi5Ub1N0cmluZygnMC4wMDAnLCBbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkludmFyaWFudEN1bHR1cmUpKS4gVmFsZSBuYSBwcsOzeGltYSB2ZXogcXVlIGFicmlyIG8gam9nby4iIH0KICAgICRkU2Vucy5Gb3JlQ29sb3IgPSBpZiAoJG0pIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkgfSBlbHNlIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMzAsIDEyMCwgNTApIH0KfSkKJHRiU2Vucy5BZGRfVmFsdWVDaGFuZ2VkKHsKICAgIGlmICgkc2NyaXB0OlNlbnNDYXJyZWdhbmRvKSB7IHJldHVybiB9CiAgICAkbFNlbnNWLlRleHQgPSAoJHRiU2Vucy5WYWx1ZSAqICRTZW5zUGFzc28pLlRvU3RyaW5nKCcwLjAwMCcsIFtHbG9iYWxpemF0aW9uLkN1bHR1cmVJbmZvXTo6SW52YXJpYW50Q3VsdHVyZSkKICAgICRzY3JpcHQ6U2Vuc01leGVuZG8gPSAkdHJ1ZTsgJHJlbFNlbnMuU3RvcCgpOyAkcmVsU2Vucy5TdGFydCgpCn0pCiRiVGVjLkFkZF9DbGljayh7ICRpbmkgPSBHZXQtTW5rSW5pUGFyYSAkTC5FeGVVbmljbzsgaWYgKCRpbmkgLWFuZCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkaW5pKSkgeyAkc2NyaXB0OlByb2NOb3RlcGFkID0gU3RhcnQtUHJvY2VzcyBub3RlcGFkLmV4ZSAtQXJndW1lbnRMaXN0ICJgIiRpbmlgIiIgLVBhc3NUaHJ1IH0gfSkKJGJTZW5zUC5BZGRfQ2xpY2soeyAkdGJTZW5zLlZhbHVlID0gW2ludF1bTWF0aF06OlJvdW5kKCRTZW5zUGFkcmFvIC8gJFNlbnNQYXNzbykgfSkKJHRhYnMuQWRkX1NlbGVjdGVkSW5kZXhDaGFuZ2VkKHsgJGxTdC5UZXh0ID0gJyc7IGlmICgoR2V0LU1vZG9BYmEpIC1lcSAnY29tcG9uZW50ZXMnIC1hbmQgLW5vdCAkc2NyaXB0OkJhaXhhbmRvKSB7ICRzY3JpcHQ6UGFjQ2FjaGUgPSAkbnVsbCB9CiAgICBpZiAoKEdldC1Nb2RvQWJhKSAtZXEgJ2pvZ2FyJykgeyBSZXF1ZXN0LU9wY29lc0tpdCB9ICAgIyBhbyBhYnJpciBhIGFiYSAobsOjbyBlbSBsb29wKTsgYSByZXNwb3N0YSBjaGVnYSBwZWxvIHJlbMOzZ2lvCiAgICBVcGRhdGUtSmFuZWxhICR0YWJzIH0pCiRyZWxvZ2lvID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5UaW1lcjsgJHJlbG9naW8uSW50ZXJ2YWwgPSA0MDAwCiRzY3JpcHQ6UHJvY0FicmlyID0gJG51bGw7ICRzY3JpcHQ6QmFpeGFuZG8gPSAkbnVsbDsgJHNjcmlwdDpQYWNDYWNoZSA9ICRudWxsCiRyZWxvZ2lvLkFkZF9UaWNrKHsKICAgIGlmIChSZWNlaXZlLUF0dWFsaXphY2FvKSB7ICAgIyB2ZXJpZmljYXIvYXBsaWNhciBkYSBhdHVhbGl6YcOnw6NvIGRvIGtpdCB0ZXJtaW5vdQogICAgICAgIGlmICgkc2NyaXB0OkF0dUVzdGFkbyAtZXEgJ3JlYWJyaW5kbycpIHsgJHJlbG9naW8uU3RvcCgpOyBSZXN0YXJ0LUxhdW5jaGVyOyAkZi5DbG9zZSgpOyByZXR1cm4gfQogICAgICAgIFVwZGF0ZS1KYW5lbGEgJG51bGw7IHJldHVybgogICAgfQogICAgaWYgKFJlY2VpdmUtT3Bjb2VzS2l0KSB7ICAgIyBjaGVnb3UgYSByZXNwb3N0YSBkbyAtSm9nYXJPcGNvZXMKICAgICAgICBVc2UtUGFkcmFvS2l0OyBVcGRhdGUtSmFuZWxhICRudWxsOyByZXR1cm4KICAgIH0KICAgIGlmICgkc2NyaXB0OlByb2NOb3RlcGFkIC1hbmQgJHNjcmlwdDpQcm9jTm90ZXBhZC5IYXNFeGl0ZWQpIHsgJHNjcmlwdDpQcm9jTm90ZXBhZCA9ICRudWxsOyAkc2NyaXB0OlNlbnNNc2cgPSAkZmFsc2U7IFVwZGF0ZS1KYW5lbGEgJG51bGw7IHJldHVybiB9ICAgIyByZXZhbGlkYSBvIGFycXVpdm8gZGUgdGVjbGFzIGRlcG9pcyBkZSBlZGl0YXIKICAgIGlmICgkc2NyaXB0OkJhaXhhbmRvIC1hbmQgJHNjcmlwdDpCYWl4YW5kby5Qcm9jLkhhc0V4aXRlZCkgeyAgICMgZmltIGRvIGRvd25sb2FkIGRlIHVtIGNvbXBvbmVudGUKICAgICAgICAkbSA9IENvbXBsZXRlLUJhaXhhcjsgJGxDb1N0LlRleHQgPSAkbTsgVXBkYXRlLUphbmVsYSAkbnVsbAogICAgICAgICRvayA9ICRtIC1saWtlICcqaW5zdGFsYWRvIGUgY29uZmVyaWRvKicKICAgICAgICBbdm9pZF1bU3lzdGVtLldpbmRvd3MuRm9ybXMuTWVzc2FnZUJveF06OlNob3coJG0sICdHVEEgVkkg4oCUIGNvbXBvbmVudGVzIG9wY2lvbmFpcycsICdPSycsICQoaWYgKCRvaykgeydJbmZvcm1hdGlvbid9IGVsc2UgeydXYXJuaW5nJ30pKQogICAgICAgIHJldHVybgogICAgfQogICAgaWYgKCRzY3JpcHQ6UHJvY0FicmlyIC1hbmQgJHNjcmlwdDpQcm9jQWJyaXIuSGFzRXhpdGVkKSB7ICAgIyByZXN1bHRhZG8gZGEgaW5zY3Jpw6fDo28gc2VtIGNvbnZpdGUKICAgICAgICAkYyA9ICRzY3JpcHQ6UHJvY0FicmlyLkV4aXRDb2RlOyAkc2NyaXB0OlByb2NBYnJpciA9ICRudWxsOyAkc2NyaXB0OkVzdGFkb0NhY2hlID0gJG51bGwKICAgICAgICAkbFN0LlRleHQgPSBHZXQtVGV4dG9BYnJpciAkYzsgVXBkYXRlLUphbmVsYSAkbnVsbAogICAgICAgIGlmICgkYyAtbmUgMCkgeyBbdm9pZF1bU3lzdGVtLldpbmRvd3MuRm9ybXMuTWVzc2FnZUJveF06OlNob3coKEdldC1UZXh0b0FicmlyICRjKSwgJ0dUQSBWSSDigJQgZmlsYSBkZSB0ZXN0ZXMnLCAnT0snLCAkKGlmICgkYyAtZXEgNSkgeydJbmZvcm1hdGlvbid9IGVsc2UgeydXYXJuaW5nJ30pKSB9CiAgICAgICAgcmV0dXJuCiAgICB9CiAgICBpZiAoKEdldC1Nb2RvQWJhKSAtZXEgJ2FqdWRhcicgLWFuZCAkTC5UaXBvIC1lcSAna2l0JykgeyBVcGRhdGUtSmFuZWxhICRudWxsIH0KfSk7ICRyZWxvZ2lvLlN0YXJ0KCkKVXBkYXRlLUphbmVsYSAkbnVsbAoKJGJTLkFkZF9DbGljayh7CiAgICAkciA9IFJlc29sdmUtT3Bjb2VzIChHZXQtRGFKYW5lbGEpCiAgICAkdiA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuRm9ybTsgJHYuVGV4dCA9ICdPIHF1ZSB2YWkgc2VyIGZlaXRvJzsgJHYuQ2xpZW50U2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg4NjAsIDU2MCk7ICR2LlN0YXJ0UG9zaXRpb24gPSAnQ2VudGVyUGFyZW50JwogICAgJHRiID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5UZXh0Qm94OyAkdGIuTXVsdGlsaW5lID0gJHRydWU7ICR0Yi5SZWFkT25seSA9ICR0cnVlOyAkdGIuU2Nyb2xsQmFycyA9ICdCb3RoJzsgJHRiLldvcmRXcmFwID0gJGZhbHNlCiAgICAkdGIuRG9jayA9ICdGaWxsJzsgJHRiLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ0NvbnNvbGFzJywgOS41KTsgJHRiLlRleHQgPSBGb3JtYXQtU2ltdWxhY2FvICRyOyAkdi5Db250cm9scy5BZGQoJHRiKQogICAgJHYuQWRkX1Nob3duKHsgJHRiLlNlbGVjdGlvblN0YXJ0ID0gMDsgJHRiLlNlbGVjdGlvbkxlbmd0aCA9IDAgfSkKICAgIFt2b2lkXSR2LlNob3dEaWFsb2coJGYpCn0pCgojIC0tLS0gamFuZWxhICJQcmVwYXJhciBvIGpvZ28iIChQQyBsb2NhbCkuIEV0YXBhcyBlbSBmaWxhOyBwYXVzYXIgc29sdGEgYSBwbGFjYTsgY29udGludWFyIHJldG9tYSBwZWxvIGNhY2hlLgpmdW5jdGlvbiBTdGFydC1QcmVwRXRhcGEgewogICAgJHAgPSAkc2NyaXB0OlByZXA7ICR1ID0gJHNjcmlwdDpQcmVwVWkKICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyAgICMgbyBraXQgcm9kYSBhcyBldGFwYXMgZW0gc2VndW5kbyBwbGFubzsgYSBqYW5lbGEgc8OzIGFjb21wYW5oYSBwZWxvIGVzdGFkbwogICAgICAgICRrcCA9IFN0YXJ0LVByb2Nlc3MgcG93ZXJzaGVsbC5leGUgLVdpbmRvd1N0eWxlIEhpZGRlbiAtV29ya2luZ0RpcmVjdG9yeSAkTC5SYWl6IC1QYXNzVGhydSAtQXJndW1lbnRMaXN0IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkKCRMLldvcmtlcilgIiIsICctUHJlcGFyYXJKb2dvJywgJ2luaWNpYXInKQogICAgICAgIHRyeSB7IFt2b2lkXSRrcC5IYW5kbGUgfSBjYXRjaCB7fQogICAgICAgICRwLktpdFByb2MgPSAka3A7ICR1LkluaS5FbmFibGVkID0gJGZhbHNlOyAkdS5QYXUuRW5hYmxlZCA9ICR0cnVlOyAkdS5TdC5UZXh0ID0gJ1BlZGluZG8gYW8ga2l0IHBhcmEgcHJlcGFyYXIuLi4nOyByZXR1cm4KICAgIH0KICAgIGlmICgtbm90ICRwLlRvaykgeyAkdG9rID0gW2d1aWRdOjpOZXdHdWlkKCkuVG9TdHJpbmcoJ04nKS5TdWJzdHJpbmcoMCwgOCk7ICRtID0gTG9jay1QbGFjYSAkdG9rOyBpZiAoJG0pIHsgJHUuU3QuVGV4dCA9ICRtOyByZXR1cm4gfTsgJHAuVG9rID0gJHRvayB9CiAgICB0cnkgeyAkcC5Kb2IgPSBTdGFydC1FdGFwYSAkcC5FICRwLlBsYW5vWyRwLklkeF0gfSBjYXRjaCB7IFVubG9jay1QbGFjYSAkcC5Ub2s7ICRwLlRvayA9ICcnOyAkdS5TdC5UZXh0ID0gIk7Do28gY29uc2VndWkgYWJyaXIgbyBwcmVwYXJvOiAkKCRfLkV4Y2VwdGlvbi5NZXNzYWdlKSI7IHJldHVybiB9CiAgICAkdS5JbmkuRW5hYmxlZCA9ICRmYWxzZTsgJHUuUGF1LkVuYWJsZWQgPSAkdHJ1ZTsgJHUuU3QuVGV4dCA9ICdDb21lw6dhbmRvLi4uJwp9CmZ1bmN0aW9uIFN1c3BlbmQtUHJlcCB7CiAgICAkcCA9ICRzY3JpcHQ6UHJlcDsgJHUgPSAkc2NyaXB0OlByZXBVaQogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7CiAgICAgICAgU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtV2luZG93U3R5bGUgSGlkZGVuIC1Xb3JraW5nRGlyZWN0b3J5ICRMLlJhaXogLUFyZ3VtZW50TGlzdCBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJCgkTC5Xb3JrZXIpYCIiLCAnLVByZXBhcmFySm9nbycsICdwYXVzYXInKSB8IE91dC1OdWxsCiAgICAgICAgJHAuS2l0UHJvYyA9ICRudWxsOyAkcC5LaXRWaXN0byA9ICRmYWxzZQogICAgICAgICR1LkluaS5UZXh0ID0gJ0NvbnRpbnVhcic7ICR1LkluaS5FbmFibGVkID0gJHRydWU7ICR1LlBhdS5FbmFibGVkID0gJGZhbHNlCiAgICAgICAgJHUuU3QuVGV4dCA9ICdQYXVzYWRvLiBPIHF1ZSBqw6EgZm9pIGZlaXRvIGZpY2Egbm8gY2FjaGUgZG8ga2l0OyBDb250aW51YXIgcmV0b21hIGRlIG9uZGUgcGFyb3UuJzsgcmV0dXJuCiAgICB9CiAgICBTdG9wLUV0YXBhICRwLkpvYjsgJHAuSm9iID0gJG51bGw7IGlmICgkcC5Ub2spIHsgVW5sb2NrLVBsYWNhICRwLlRvazsgJHAuVG9rID0gJycgfQogICAgJHUuSW5pLlRleHQgPSAnQ29udGludWFyJzsgJHUuSW5pLkVuYWJsZWQgPSAkdHJ1ZTsgJHUuUGF1LkVuYWJsZWQgPSAkZmFsc2UKICAgICR1LlN0LlRleHQgPSAnUGF1c2Fkby4gTyBxdWUgasOhIGZvaSBmZWl0byBmaWNhIG5vIGNhY2hlOyBDb250aW51YXIgcmV0b21hIGRlIG9uZGUgcGFyb3UuJwp9CmZ1bmN0aW9uIFVwZGF0ZS1QcmVwS2l0IHsKICAgICRwID0gJHNjcmlwdDpQcmVwOyAkdSA9ICRzY3JpcHQ6UHJlcFVpCiAgICBpZiAoJHAuS2l0UHJvYyAtYW5kICRwLktpdFByb2MuSGFzRXhpdGVkKSB7CiAgICAgICAgJGMgPSAkcC5LaXRQcm9jLkV4aXRDb2RlOyAkcC5LaXRQcm9jID0gJG51bGwKICAgICAgICBpZiAoJGMgLW5lIDAgLWFuZCAkYyAtbmUgNSkgewogICAgICAgICAgICAkdS5TdC5UZXh0ID0gc3dpdGNoICgkYykgeyAzIHsgJ08ga2l0IGFpbmRhIG7Do28gdGVtIGEgcGFzdGEgZG8gam9nbzogZW50cmUgbmEgZmlsYSBkZSB0ZXN0ZXMgb3UgYWJyYSBvIGluaWNpYXIuY21kIHVtYSB2ZXouJyB9CiAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIDQgeyAnQWdvcmEgbsOjbyBkw6E6IGjDoSB1bWEgbWVkacOnw6NvIHJvZGFuZG8gb3UgbyBqb2dvIGVzdMOhIGFiZXJ0by4gVGVudGUgZGUgbm92byBkYXF1aSBhIHBvdWNvLicgfQogICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICBkZWZhdWx0IHsgIk8ga2l0IG7Do28gY29uc2VndWl1IGNvbWXDp2FyIChjw7NkaWdvICRjKS4iIH0gfQogICAgICAgICAgICAkdS5JbmkuVGV4dCA9ICdUZW50YXIgZGUgbm92byc7ICR1LkluaS5FbmFibGVkID0gJHRydWU7ICR1LlBhdS5FbmFibGVkID0gJGZhbHNlOyByZXR1cm4KICAgICAgICB9CiAgICAgICAgJHAuS2l0VmlzdG8gPSAkdHJ1ZQogICAgfQogICAgaWYgKC1ub3QgJHAuS2l0VmlzdG8gLWFuZCAtbm90ICRwLktpdFByb2MpIHsgcmV0dXJuIH0KICAgICRrID0gR2V0LUVzdGFkb1ByZXBhcm9LaXQ7IGlmICgtbm90ICRrKSB7IHJldHVybiB9CiAgICBpZiAoJGsucm9kYW5kbykgewogICAgICAgICRwLktpdFZpc3RvID0gJHRydWU7ICRzaCA9ICRrLmV0YXBhIC1uZSAnd2FybScKICAgICAgICBpZiAoJHAuRXRhcGEgLW5lICRrLmV0YXBhKSB7ICRwLkV0YXBhID0gJGsuZXRhcGE7ICRwLlQxID0gJG51bGw7ICRwLk4xID0gMCB9CiAgICAgICAgaWYgKFtpbnRdJGsuZmVpdG9zIC1ndCAwIC1hbmQgJG51bGwgLWVxICRwLlQxKSB7ICRwLlQxID0gW2ludF0kay5zZWc7ICRwLk4xID0gW2ludF0kay5mZWl0b3MgfQogICAgICAgICRyID0gW3BzY3VzdG9tb2JqZWN0XUB7IEV0YXBhID0gJChpZiAoJHNoKSB7ICdzaGFkZXJzJyB9IGVsc2UgeyAnd2FybScgfSk7IEZlaXRvcyA9IFtpbnRdJGsuZmVpdG9zOyBUb3RhbCA9IFtpbnRdJGsudG90YWw7IFNlZyA9IFtpbnRdJGsuc2VnOyBUMSA9ICRwLlQxOyBOMSA9ICRwLk4xIH0KICAgICAgICAkcGIgPSBpZiAoJHNoKSB7ICR1LlBiMSB9IGVsc2UgeyAkdS5QYjEuVmFsdWUgPSAkdS5QYjEuTWF4aW11bTsgJHUuUGIyIH0KICAgICAgICBpZiAoJHIuVG90YWwgLWd0IDApIHsgJHBiLk1heGltdW0gPSAkci5Ub3RhbDsgJHBiLlZhbHVlID0gW01hdGhdOjpNaW4oJHIuRmVpdG9zLCAkci5Ub3RhbCkgfQogICAgICAgICR1LlN0LlRleHQgPSAiJChpZiAoJHNoKSB7J1RyYWR1emluZG8gc2hhZGVycyd9IGVsc2UgeydBcXVlY2VuZG8gcGlwZWxpbmVzJ30pOiAkKCRyLkZlaXRvcykgZGUgJCgkci5Ub3RhbCkgwrcgJCgkci5TZWcpIHMgwrcgJChGb3JtYXQtRXRhICRyKWByYG5Qb2RlIGZlY2hhciBlc3RhIGphbmVsYTogbyBraXQgY29udGludWEgZW0gc2VndW5kbyBwbGFuby4iCiAgICAgICAgJHUuSW5pLkVuYWJsZWQgPSAkZmFsc2U7ICR1LlBhdS5FbmFibGVkID0gJHRydWU7IHJldHVybgogICAgfQogICAgaWYgKCRwLktpdFByb2MpIHsgcmV0dXJuIH0gICAjIG8gaW5pY2lhciBhaW5kYSBuw6NvIHJlc3BvbmRldQogICAgJHAuS2l0VmlzdG8gPSAkZmFsc2U7ICR1LlBhdS5FbmFibGVkID0gJGZhbHNlCiAgICBpZiAoJGsucHJlcGFyYWRvKSB7CiAgICAgICAgZm9yZWFjaCAoJGIgaW4gJHUuUGIxLCAkdS5QYjIpIHsgJGIuTWF4aW11bSA9IFtNYXRoXTo6TWF4KDEsICRiLk1heGltdW0pOyAkYi5WYWx1ZSA9ICRiLk1heGltdW0gfQogICAgICAgICR1LkluaS5UZXh0ID0gJ1Byb250byc7ICR1LkluaS5FbmFibGVkID0gJGZhbHNlOyAkcC5GaW0gPSAkdHJ1ZTsgJHUuU3QuVGV4dCA9ICJQcm9udG86IGpvZ28gcHJlcGFyYWRvIHBhcmEgJCgkay5ub21lKS4gUG9kZSBmZWNoYXIgZSBqb2dhci4iCiAgICB9IGVsc2VpZiAoJGsuZXJybykgeyAkdS5JbmkuVGV4dCA9ICdUZW50YXIgZGUgbm92byc7ICR1LkluaS5FbmFibGVkID0gJHRydWU7ICR1LlN0LlRleHQgPSAiRmFsaG91OiAkKCRrLmVycm8pIiB9CiAgICBlbHNlIHsgJHUuSW5pLlRleHQgPSAnQ29udGludWFyJzsgJHUuSW5pLkVuYWJsZWQgPSAkdHJ1ZTsgJHUuU3QuVGV4dCA9ICdQYXVzYWRvLiBDb250aW51YXIgcmV0b21hIGRlIG9uZGUgcGFyb3UuJyB9Cn0KZnVuY3Rpb24gVXBkYXRlLVByZXAgewogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7IGlmICgkc2NyaXB0OlByZXApIHsgVXBkYXRlLVByZXBLaXQgfTsgcmV0dXJuIH0KICAgICRwID0gJHNjcmlwdDpQcmVwOyAkdSA9ICRzY3JpcHQ6UHJlcFVpOyBpZiAoLW5vdCAkcCAtb3IgLW5vdCAkcC5Kb2IpIHsgcmV0dXJuIH0KICAgICRyID0gUmVhZC1FdGFwYSAkcC5Kb2IgJHAuRQogICAgJHNoID0gJHIuRXRhcGEgLWVxICdzaGFkZXJzJzsgJHBiID0gaWYgKCRzaCkgeyAkdS5QYjEgfSBlbHNlIHsgJHUuUGIyIH07ICRsYiA9IGlmICgkc2gpIHsgJHUuTDEgfSBlbHNlIHsgJHUuTDIgfQogICAgJG5vbWVFdCA9IGlmICgkc2gpIHsgJ1RyYWR1emluZG8gc2hhZGVycycgfSBlbHNlIHsgJ0FxdWVjZW5kbyBwaXBlbGluZXMnIH0KICAgIGlmICgkci5Ub3RhbCAtZ3QgMCkgeyAkcGIuTWF4aW11bSA9ICRyLlRvdGFsOyAkcGIuVmFsdWUgPSBbTWF0aF06Ok1pbigkci5GZWl0b3MsICRyLlRvdGFsKSB9CiAgICAkdS5TdC5UZXh0ID0gIiR7bm9tZUV0fTogJCgkci5GZWl0b3MpIGRlICQoaWYgKCRzaCAtYW5kIC1ub3QgJHIuUmVzdW1vKSB7J34nfSkkKCRyLlRvdGFsKSDCtyAkKCRyLlNlZykgcyDCtyAkKEZvcm1hdC1FdGEgJHIpIgogICAgaWYgKC1ub3QgJHIuRmltKSB7IHJldHVybiB9CiAgICBTdGFydC1TbGVlcCAtTWlsbGlzZWNvbmRzIDMwMDsgJHIgPSBSZWFkLUV0YXBhICRwLkpvYiAkcC5FOyAkcC5Kb2IgPSAkbnVsbAogICAgaWYgKC1ub3QgKFRlc3QtRXRhcGFPayAkcikpIHsKICAgICAgICBpZiAoJHAuVG9rKSB7IFVubG9jay1QbGFjYSAkcC5Ub2s7ICRwLlRvayA9ICcnIH0KICAgICAgICAkdS5JbmkuVGV4dCA9ICdUZW50YXIgZGUgbm92byc7ICR1LkluaS5FbmFibGVkID0gJHRydWU7ICR1LlBhdS5FbmFibGVkID0gJGZhbHNlCiAgICAgICAgJHUuU3QuVGV4dCA9ICJGYWxob3UgZW0gJHtub21lRXR9IChjw7NkaWdvICQoJHIuQ29kaWdvKSk6ICQoJHIuVWx0aW1hKSI7IHJldHVybgogICAgfQogICAgJHAuUmVzWyRyLkV0YXBhXSA9ICRyOyAkcGIuTWF4aW11bSA9IFtNYXRoXTo6TWF4KDEsICRwYi5NYXhpbXVtKTsgJHBiLlZhbHVlID0gJHBiLk1heGltdW07ICRsYi5UZXh0ICs9ICIgIOKAlCBmZWl0bzogJCgkci5SZXN1bW8pIgogICAgJHAuSWR4KysKICAgIGlmICgkcC5JZHggLWx0ICRwLlBsYW5vLkNvdW50KSB7IFN0YXJ0LVByZXBFdGFwYTsgcmV0dXJuIH0KICAgIGlmICgkcC5Ub2spIHsgVW5sb2NrLVBsYWNhICRwLlRvazsgJHAuVG9rID0gJycgfQogICAgQWRkLVByZXBhcmFkbyAkcC5FICRwLlJlczsgJHAuRmltID0gJHRydWUKICAgICR1LkluaS5UZXh0ID0gJ1Byb250byc7ICR1LkluaS5FbmFibGVkID0gJGZhbHNlOyAkdS5QYXUuRW5hYmxlZCA9ICRmYWxzZQogICAgJHUuU3QuVGV4dCA9ICJQcm9udG86IGpvZ28gcHJlcGFyYWRvIHBhcmEgJCgkcC5FLk5vbWUpLiBQb2RlIGZlY2hhciBlIGpvZ2FyLiIKfQpmdW5jdGlvbiBTaG93LVByZXBhcmFyIHsKICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyAkZSA9IEdldC1QcmVwYXJvICcnICcnIC1BZ29yYSB9IGVsc2UgeyAkY2MgPSBHZXQtQ2hhbWFkYSAoUmVzb2x2ZS1PcGNvZXMgKEdldC1EYUphbmVsYSkpLk9wY29lczsgJGUgPSBHZXQtUHJlcGFybyAkY2MuRXhlICRjYy5CdWlsZCB9CiAgICBpZiAoLW5vdCAkZS5Qb2RlKSB7IFt2b2lkXVtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygoR2V0LVRleHRvUHJlcGFybyAkZSksICdHVEEgVkknLCAnT0snLCAnSW5mb3JtYXRpb24nKTsgcmV0dXJuIH0KICAgICRzY3JpcHQ6UHJlcCA9IFtwc2N1c3RvbW9iamVjdF1AeyBFID0gJGU7IFBsYW5vID0gQChHZXQtUGxhbm9QcmVwYXJvICRlKTsgSWR4ID0gMDsgSm9iID0gJG51bGw7IFRvayA9ICcnOyBSZXMgPSBAe307IEZpbSA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIEtpdFByb2MgPSAkbnVsbDsgS2l0VmlzdG8gPSBbYm9vbF0oJGUuS2l0IC1hbmQgJGUuS2l0LnJvZGFuZG8pOyBFdGFwYSA9ICcnOyBUMSA9ICRudWxsOyBOMSA9IDAgfQogICAgJGQgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkZvcm07ICRkLlRleHQgPSAnUHJlcGFyYXIgbyBqb2dvJzsgJGQuRm9udCA9ICRmLkZvbnQ7ICRkLkF1dG9TY2FsZU1vZGUgPSAnRHBpJwogICAgJGQuQ2xpZW50U2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg1NjAsIDM2MCk7ICRkLkZvcm1Cb3JkZXJTdHlsZSA9ICdGaXhlZERpYWxvZyc7ICRkLk1heGltaXplQm94ID0gJGZhbHNlOyAkZC5NaW5pbWl6ZUJveCA9ICRmYWxzZTsgJGQuU3RhcnRQb3NpdGlvbiA9ICdDZW50ZXJQYXJlbnQnCiAgICAkdCA9IE5ldy1DdGwgTGFiZWwgJGQgMTYgMTAgNTI4IDMwICJQcmVwYXJhciBvIGpvZ28gKCQoJGUuTm9tZSkpIjsgJHQuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCAxMywgW1N5c3RlbS5EcmF3aW5nLkZvbnRTdHlsZV06OkJvbGQpCiAgICBOZXctQ3RsIExhYmVsICRkIDE2IDQ0IDUyOCA3MiAnVHJhZHV6IG9zIHNoYWRlcnMgZG8gam9nbyBlLCBzZSB2b2PDqiBqw6Egam9nb3UgbmVzdGUgUEMsIGFxdWVjZSBvcyBwaXBlbGluZXMgcXVlIGFzIHN1YXMgcGFydGlkYXMgdXNhcmFtOiBhIHByw7N4aW1hIHBhcnRpZGEgdHJhdmEgbWVub3MuIExldmEgYWxndW5zIG1pbnV0b3MgZSB1c2EgYmFzdGFudGUgbyBwcm9jZXNzYWRvci4gRMOhIHBhcmEgcGF1c2FyIGUgY29udGludWFyIGRlcG9pcyBzZW0gcGVyZGVyIG8gcXVlIGrDoSBmb2kgZmVpdG8uIFVtYSB2ZXogcG9yIHZlcnPDo28gZG8gam9nby4nIHwgT3V0LU51bGwKICAgICRsMSA9IE5ldy1DdGwgTGFiZWwgJGQgMTYgMTIwIDUyOCAyMiAnRXRhcGEgMTogdHJhZHV6aXIgb3Mgc2hhZGVycycKICAgICRwMSA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuUHJvZ3Jlc3NCYXI7ICRwMS5Mb2NhdGlvbiA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuUG9pbnQoMTYsIDE0NCk7ICRwMS5TaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDUyOCwgMTgpOyAkZC5Db250cm9scy5BZGQoJHAxKQogICAgJGwyID0gTmV3LUN0bCBMYWJlbCAkZCAxNiAxNzAgNTI4IDIyICQoaWYgKCRlLkhpc3RvcmljbykgeyAnRXRhcGEgMjogYXF1ZWNlciBvcyBwaXBlbGluZXMgZGFzIHN1YXMgcGFydGlkYXMnIH0gZWxzZSB7ICdFdGFwYSAyOiBhcXVlY2VyIHBpcGVsaW5lcyDigJQgcHVsYWRhIChhaW5kYSBuw6NvIGjDoSBwYXJ0aWRhcyBuZXN0ZSBQQzsgZmljYSBwYXJhIGRlcG9pcyBkZSBqb2dhciknIH0pCiAgICAkcDIgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlByb2dyZXNzQmFyOyAkcDIuTG9jYXRpb24gPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlBvaW50KDE2LCAxOTQpOyAkcDIuU2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg1MjgsIDE4KTsgJHAyLkVuYWJsZWQgPSAkZS5IaXN0b3JpY287ICRkLkNvbnRyb2xzLkFkZCgkcDIpCiAgICAkbFMgPSBOZXctQ3RsIExhYmVsICRkIDE2IDIyMiA1MjggNjQgJChpZiAoJGUuTXVkb3UpIHsgJ0EgdmVyc8OjbyBkbyBqb2dvIG11ZG91IGRlc2RlIGEgw7psdGltYSBwcmVwYXJhw6fDo28uJyB9IGVsc2UgeyAnJyB9KQogICAgJGJJID0gTmV3LUN0bCBCdXR0b24gJGQgMTYgMjk4IDE4MCA0NCAnQ29tZcOnYXInOyAkYkkuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCAxMSwgW1N5c3RlbS5EcmF3aW5nLkZvbnRTdHlsZV06OkJvbGQpCiAgICAkYlAgPSBOZXctQ3RsIEJ1dHRvbiAkZCAyMDggMjk4IDE1MCA0NCAnUGF1c2FyJzsgJGJQLkVuYWJsZWQgPSAkZmFsc2UKICAgICRiRiA9IE5ldy1DdGwgQnV0dG9uICRkIDM3MCAyOTggMTc0IDQ0ICdGZWNoYXInCiAgICAkc2NyaXB0OlByZXBVaSA9IEB7IEwxID0gJGwxOyBMMiA9ICRsMjsgUGIxID0gJHAxOyBQYjIgPSAkcDI7IFN0ID0gJGxTOyBJbmkgPSAkYkk7IFBhdSA9ICRiUCB9CiAgICAkYkkuQWRkX0NsaWNrKHsgU3RhcnQtUHJlcEV0YXBhIH0pOyAkYlAuQWRkX0NsaWNrKHsgU3VzcGVuZC1QcmVwIH0pOyAkYkYuQWRkX0NsaWNrKHsgJGQuQ2xvc2UoKSB9KQogICAgJHJlbCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGltZXI7ICRyZWwuSW50ZXJ2YWwgPSAxMDAwOyAkcmVsLkFkZF9UaWNrKHsgVXBkYXRlLVByZXAgfSk7ICRyZWwuU3RhcnQoKQogICAgJGQuQWRkX0Zvcm1DbG9zaW5nKHsgcGFyYW0oJHMsICRldikKICAgICAgICBpZiAoJHNjcmlwdDpQcmVwLkpvYikgewogICAgICAgICAgICAkb2sgPSBbU3lzdGVtLldpbmRvd3MuRm9ybXMuTWVzc2FnZUJveF06OlNob3coJ08gcHJlcGFybyBlc3TDoSByb2RhbmRvLiBQYXVzYXIgZSBmZWNoYXI/IE8gcXVlIGrDoSBmb2kgZmVpdG8gZmljYSBubyBjYWNoZS4nLCAnUHJlcGFyYXIgbyBqb2dvJywgJ1llc05vJywgJ1F1ZXN0aW9uJykKICAgICAgICAgICAgaWYgKCRvayAtbmUgJ1llcycpIHsgJGV2LkNhbmNlbCA9ICR0cnVlOyByZXR1cm4gfQogICAgICAgICAgICBTdXNwZW5kLVByZXAKICAgICAgICB9IH0pCiAgICBbdm9pZF0kZC5TaG93RGlhbG9nKCRmKTsgJHJlbC5TdG9wKCk7ICRyZWwuRGlzcG9zZSgpCiAgICBpZiAoJHNjcmlwdDpQcmVwLlRvaykgeyBVbmxvY2stUGxhY2EgJHNjcmlwdDpQcmVwLlRvayB9CiAgICBVcGRhdGUtSmFuZWxhICRudWxsCn0KCiMgVGVsYSBkZSBlbnRyYWRhIHNlbSBjb252aXRlLiBEZXZvbHZlICdhYmVydG8nLCAnY29udml0ZScgb3UgJycgKGFnb3JhIG7Do28pLgpmdW5jdGlvbiBTaG93LUVudHJhZGEgewogICAgJGQgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkZvcm07ICRkLlRleHQgPSAnR1RBIFZJIOKAlCBlbnRyYXIgbmEgZmlsYSBkZSB0ZXN0ZXMnOyAkZC5Gb250ID0gJGYuRm9udDsgJGQuQXV0b1NjYWxlTW9kZSA9ICdEcGknCiAgICAkZC5DbGllbnRTaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDU2MCwgNDIwKTsgJGQuRm9ybUJvcmRlclN0eWxlID0gJ0ZpeGVkRGlhbG9nJzsgJGQuTWF4aW1pemVCb3ggPSAkZmFsc2U7ICRkLk1pbmltaXplQm94ID0gJGZhbHNlOyAkZC5TdGFydFBvc2l0aW9uID0gJ0NlbnRlclBhcmVudCcKICAgICR0ID0gTmV3LUN0bCBMYWJlbCAkZCAxNiAxMiA1MjggMzAgJFR4dEFiZXJ0b1RpdHVsbzsgJHQuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCAxMywgW1N5c3RlbS5EcmF3aW5nLkZvbnRTdHlsZV06OkJvbGQpCiAgICBOZXctQ3RsIExhYmVsICRkIDE2IDQ4IDUyOCAzMDAgJFR4dEFiZXJ0byB8IE91dC1OdWxsCiAgICAkYlAgPSBOZXctQ3RsIEJ1dHRvbiAkZCAxNiAzNjAgMTgwIDQ0ICdQYXJ0aWNpcGFyJzsgJGJQLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTEsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQogICAgJGJQLkJhY2tDb2xvciA9IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDMwLCAxNDAsIDYwKTsgJGJQLkZvcmVDb2xvciA9IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OldoaXRlOyAkYlAuRmxhdFN0eWxlID0gJ0ZsYXQnCiAgICAkYkMgPSBOZXctQ3RsIEJ1dHRvbiAkZCAyMDggMzYwIDE3MCA0NCAnVGVuaG8gdW0gY29udml0ZScKICAgICRiTiA9IE5ldy1DdGwgQnV0dG9uICRkIDM5MCAzNjAgMTU0IDQ0ICdBZ29yYSBuw6NvJwogICAgJHNjcmlwdDpFbnRyYWRhRXNjb2xoYSA9ICcnCiAgICAkYlAuQWRkX0NsaWNrKHsgJHNjcmlwdDpFbnRyYWRhRXNjb2xoYSA9ICdhYmVydG8nOyAkZC5DbG9zZSgpIH0pOyAkYkMuQWRkX0NsaWNrKHsgJHNjcmlwdDpFbnRyYWRhRXNjb2xoYSA9ICdjb252aXRlJzsgJGQuQ2xvc2UoKSB9KTsgJGJOLkFkZF9DbGljayh7ICRkLkNsb3NlKCkgfSkKICAgICRkLkFjY2VwdEJ1dHRvbiA9ICRiUDsgJGQuQ2FuY2VsQnV0dG9uID0gJGJOCiAgICBbdm9pZF0kZC5TaG93RGlhbG9nKCRmKTsgJHNjcmlwdDpFbnRyYWRhRXNjb2xoYQp9CiMgUGFzdGEgZG8gam9nbyBwYXJhIGEgcHJpbWVpcmEgaW5zY3Jpw6fDo28gKHPDsyBxdWFuZG8gbyBraXQgYWluZGEgbsOjbyB0ZW0pLiBEZXZvbHZlIGEgcGFzdGEsIG91ICcnIHNlIGEgcGVzc29hIGRlc2lzdGl1LgpmdW5jdGlvbiBTZWxlY3QtUGFzdGFKb2dvIHsKICAgIHdoaWxlICgkdHJ1ZSkgewogICAgICAgICRmYiA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuRm9sZGVyQnJvd3NlckRpYWxvZzsgJGZiLlNob3dOZXdGb2xkZXJCdXR0b24gPSAkZmFsc2UKICAgICAgICAkZmIuRGVzY3JpcHRpb24gPSAiRXNjb2xoYSBhIHBhc3RhIG9uZGUgbyBHVEEgVkkgZXN0w6EgaW5zdGFsYWRvIChhIHF1ZSB0ZW0gbyAkSm9nb0V4ZSkuIgogICAgICAgIGlmICgkZmIuU2hvd0RpYWxvZygkZikgLW5lICdPSycpIHsgcmV0dXJuICcnIH0KICAgICAgICBpZiAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAoSm9pbi1QYXRoICRmYi5TZWxlY3RlZFBhdGggJEpvZ29FeGUpKSB7IHJldHVybiAkZmIuU2VsZWN0ZWRQYXRoIH0KICAgICAgICAkb2sgPSBbU3lzdGVtLldpbmRvd3MuRm9ybXMuTWVzc2FnZUJveF06OlNob3coIkVzc2EgcGFzdGEgbsOjbyB0ZW0gbyAke0pvZ29FeGV9OmByYG4kKCRmYi5TZWxlY3RlZFBhdGgpYHJgbmByYG5Fc2NvbGhlciBvdXRyYT8iLCAnR1RBIFZJJywgJ1llc05vJywgJ1dhcm5pbmcnKQogICAgICAgIGlmICgkb2sgLW5lICdZZXMnKSB7IHJldHVybiAnJyB9CiAgICB9Cn0KCiRiSi5BZGRfQ2xpY2soewogICAgaWYgKChHZXQtTW9kb0FiYSkgLWVxICdjb21wb25lbnRlcycpIHsgJHRhYnMuU2VsZWN0ZWRUYWIgPSAkdEo7IHJldHVybiB9CiAgICAkciA9IFJlc29sdmUtT3Bjb2VzIChHZXQtRGFKYW5lbGEpOyBTYXZlLVByZWZzICRyLk9wY29lcwogICAgaWYgKCRMLlRpcG8gLWVxICdsb2NhbCcgLWFuZCAkci5PcGNvZXMuTW9kbyAtaW4gJ2pvZ2FyJywgJ211bHRpcGxheWVyJykgewogICAgICAgICRjYyA9IEdldC1DaGFtYWRhICRyLk9wY29lczsgJHBlID0gR2V0LVByZXBhcm8gJGNjLkV4ZSAkY2MuQnVpbGQKICAgICAgICBpZiAoJHBlLlBvZGUgLWFuZCAtbm90ICRwZS5GZWl0byAtYW5kIC1ub3QgJHBlLlJlY3VzYWRvKSB7CiAgICAgICAgICAgICRvayA9IFtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygiJChHZXQtVGV4dG9QcmVwYXJvICRwZSlgcmBuYHJgblNpbTogcHJlcGFyYXIgYWdvcmEgKHJlY29tZW5kYWRvKS5gcmBuTsOjbzogam9nYXIgYXNzaW0gbWVzbW8gKG7Do28gcGVyZ3VudG8gZGUgbm92byBwYXJhIGVzdGEgdmVyc8OjbykuIiwgJ0dUQSBWSSDigJQgcHJlcGFyYXIgbyBqb2dvJywgJ1llc05vQ2FuY2VsJywgJ1F1ZXN0aW9uJykKICAgICAgICAgICAgaWYgKCRvayAtZXEgJ0NhbmNlbCcpIHsgcmV0dXJuIH0KICAgICAgICAgICAgaWYgKCRvayAtZXEgJ1llcycpIHsgU2hvdy1QcmVwYXJhcjsgcmV0dXJuIH0KICAgICAgICAgICAgQWRkLVJlY3VzYWRvICRwZQogICAgICAgIH0KICAgIH0KICAgIGlmICgkci5PcGNvZXMuTW9kbyAtZXEgJ2FqdWRhcicpIHsKICAgICAgICAkc2NyaXB0OkVzdGFkb0NhY2hlID0gJG51bGw7ICRlID0gR2V0LUVzdGFkb0FqdWRhCiAgICAgICAgaWYgKCRlLkRpc3Bvbml2ZWwgLWFuZCAkZS5BY2FvIC1lcSAnZW50cmFyJyAtYW5kICRlLk5vdm8pIHsKICAgICAgICAgICAgaWYgKCRzY3JpcHQ6UHJvY0FicmlyIC1hbmQgLW5vdCAkc2NyaXB0OlByb2NBYnJpci5IYXNFeGl0ZWQpIHsgJGxTdC5UZXh0ID0gJ0luc2NyacOnw6NvIGVtIGFuZGFtZW50bzsgZXNwZXJlIGFsZ3VucyBzZWd1bmRvcy4nOyByZXR1cm4gfQogICAgICAgICAgICAkZXNjID0gU2hvdy1FbnRyYWRhOyBpZiAoLW5vdCAkZXNjKSB7IHJldHVybiB9CiAgICAgICAgICAgICRvID0gR2V0LURhSmFuZWxhOyAkby5QYXJ0aWNpcGFyID0gJGVzYwogICAgICAgICAgICBpZiAoJGVzYyAtZXEgJ2FiZXJ0bycgLWFuZCAtbm90ICRlLlBhc3RhcykgeyAkby5Kb2dvID0gU2VsZWN0LVBhc3RhSm9nbzsgaWYgKC1ub3QgJG8uSm9nbykgeyByZXR1cm4gfSB9CiAgICAgICAgICAgICRtID0gU3RhcnQtQWNhbyAkbzsgJHNjcmlwdDpFc3RhZG9DYWNoZSA9ICRudWxsCiAgICAgICAgICAgIGlmICgkbSkgeyAkbFN0LlRleHQgPSAnTmFkYSBmb2kgZmVpdG8uJzsgW3ZvaWRdW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCRtLCAnR1RBIFZJJywgJ09LJywgJ1dhcm5pbmcnKTsgcmV0dXJuIH0KICAgICAgICAgICAgJGxTdC5UZXh0ID0gaWYgKCRlc2MgLWVxICdhYmVydG8nKSB7ICdJbnNjcmV2ZW5kbyBlc3RlIFBDIG5vIHNlcnZpZG9yIGRlIHRlc3Rlcy4uLicgfSBlbHNlIHsgJ0FicmkgYSBqYW5lbGEgZG8ga2l0OiBzaWdhIGFzIHBlcmd1bnRhcyBkZWxhIChwYXN0YXMgZSBjb252aXRlKS4nIH0KICAgICAgICAgICAgVXBkYXRlLUphbmVsYSAkbnVsbDsgcmV0dXJuCiAgICAgICAgfQogICAgfQogICAgaWYgKCRyLk9wY29lcy5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7CiAgICAgICAgJG9rID0gW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCIkVHh0UmVkZU1wYHJgbmByYG5FbnRyYXIgbm8gbXVsdGlwbGF5ZXIgY29tbyAnJCgkci5PcGNvZXMuTm9tZSknPyIsICdHVEEgVkkg4oCUIG11bHRpcGxheWVyIHVzYSBhIHJlZGUnLCAnWWVzTm8nLCAnV2FybmluZycpCiAgICAgICAgaWYgKCRvayAtbmUgJ1llcycpIHsgcmV0dXJuIH0KICAgIH0KICAgIGlmICgkci5PcGNvZXMuTW9kbyAtZXEgJ2FqdWRhcicpIHsgJHNjcmlwdDpFc3RhZG9DYWNoZSA9ICRudWxsIH0gICAjIGRlY2lkZSBjb20gbyBlc3RhZG8gbWFpcyBub3ZvCiAgICAkbSA9IFN0YXJ0LUFjYW8gJHIuT3Bjb2VzCiAgICAkc2NyaXB0OkVzdGFkb0NhY2hlID0gJG51bGwKICAgIGlmICgkbSkgeyAkbFN0LlRleHQgPSAnTmFkYSBmb2kgYWJlcnRvLic7IFt2b2lkXVtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygkbSwgJ0dUQSBWSScsICdPSycsICdXYXJuaW5nJyk7IHJldHVybiB9CiAgICBpZiAoJHIuT3Bjb2VzLk1vZG8gLWVxICdhanVkYXInKSB7ICRsU3QuVGV4dCA9ICdQZWRpZG8gZW52aWFkbyBhbyBraXQ7IG8gZXN0YWRvIGF0dWFsaXphIGVtIGFsZ3VucyBzZWd1bmRvcy4nOyBVcGRhdGUtSmFuZWxhICRudWxsOyByZXR1cm4gfQogICAgJGYuQ2xvc2UoKQp9KQoKJGJQYS5BZGRfQ2xpY2soewogICAgJHNjcmlwdDpFc3RhZG9DYWNoZSA9ICRudWxsOyAkZSA9IEdldC1Fc3RhZG9BanVkYQogICAgaWYgKC1ub3QgJGUuUG9kZVBhcmFyQWdvcmEpIHsgVXBkYXRlLUphbmVsYSAkbnVsbDsgcmV0dXJuIH0KICAgICRvayA9IFtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygiUGFyYXIgYWdvcmEgZmVjaGEgbyBqb2dvIGRhIG1lZGnDp8OjbyBuYSBob3JhOiBpc3NvIGRlc2NhcnRhIGEgbWVkacOnw6NvIGVtIGFuZGFtZW50byAoJCgkZS5UZXh0bykpIGUgYSB0YXJlZmEgdm9sdGEgcGFyYSBhIGZpbGEuYHJgbmByYG4nU2FpciBkYSBmaWxhJyBlc3BlcmEgZWxhIHRlcm1pbmFyIGUgbsOjbyBwZXJkZSBuYWRhLmByYG5gcmBuUGFyYXIgYWdvcmEgbWVzbW8gYXNzaW0/IiwgJ0dUQSBWSSDigJQgcGFyYXIgYWdvcmEnLCAnWWVzTm8nLCAnV2FybmluZycpCiAgICBpZiAoJG9rIC1uZSAnWWVzJykgeyByZXR1cm4gfQogICAgJG8gPSBHZXQtRGFKYW5lbGE7ICRvLlBhcmFyQWdvcmEgPSAkdHJ1ZQogICAgJG0gPSBTdGFydC1BY2FvICRvOyAkc2NyaXB0OkVzdGFkb0NhY2hlID0gJG51bGwKICAgICRsU3QuVGV4dCA9IGlmICgkbSkgeyAkbSB9IGVsc2UgeyAnUGVkaWRvIGVudmlhZG8gYW8ga2l0OyBvIGVzdGFkbyBhdHVhbGl6YSBlbSBhbGd1bnMgc2VndW5kb3MuJyB9CiAgICBVcGRhdGUtSmFuZWxhICRudWxsCn0pCgojIFByaW1laXJhIGFiZXJ0dXJhIChQQyBsb2NhbCk6IG9mZXJlY2UgcHJlcGFyYXIgbyBqb2dvIHNlIG8gZXhlIGVzY29saGlkbyBhaW5kYSBuw6NvIGZvaSBwcmVwYXJhZG8uCiRmLkFkZF9TaG93bih7CiAgICBpZiAoJEwuVGlwbyAtbmUgJ2xvY2FsJyAtb3IgJGVudjpMQVVOQ0hFUl9TRU1fUEVSR1VOVEEpIHsgcmV0dXJuIH0KICAgICRjYyA9IEdldC1DaGFtYWRhIChSZXNvbHZlLU9wY29lcyAoR2V0LURhSmFuZWxhKSkuT3Bjb2VzOyAkcGUgPSBHZXQtUHJlcGFybyAkY2MuRXhlICRjYy5CdWlsZAogICAgaWYgKC1ub3QgJHBlLlBvZGUgLW9yICRwZS5GZWl0byAtb3IgJHBlLlJlY3VzYWRvKSB7IHJldHVybiB9CiAgICAkb2sgPSBbU3lzdGVtLldpbmRvd3MuRm9ybXMuTWVzc2FnZUJveF06OlNob3coIiQoR2V0LVRleHRvUHJlcGFybyAkcGUpYHJgbmByYG5QcmVwYXJhciBhZ29yYT8iLCAnR1RBIFZJIOKAlCBwcmVwYXJhciBvIGpvZ28nLCAnWWVzTm8nLCAnUXVlc3Rpb24nKQogICAgaWYgKCRvayAtZXEgJ1llcycpIHsgU2hvdy1QcmVwYXJhciB9IGVsc2UgeyBBZGQtUmVjdXNhZG8gJHBlOyBVcGRhdGUtSmFuZWxhICRudWxsIH0KfSkKW3ZvaWRdJGYuU2hvd0RpYWxvZygpCg==' }
function Get-LauncherCmdBase64 { return 'QGVjaG8gb2ZmCnJlbSBBYnJlIG8gbGF1bmNoZXIgZG8gR1RBIFZJICh2aWN0b3J5KSBzZW0gZGVpeGFyIGphbmVsYSBkZSBjb25zb2xlIGFiZXJ0YS4Kc3RhcnQgIiIgcG93ZXJzaGVsbC5leGUgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtV2luZG93U3R5bGUgSGlkZGVuIC1GaWxlICIlfmRwMGxhdW5jaGVyLnBzMSIK' }
# <<< launcher embutido
