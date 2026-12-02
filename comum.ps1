# comum.ps1 - funções partilhadas pelo trabalhador (worker.ps1), pelo modo sem servidor
# (rodar-lote.ps1) e pelos scripts do orquestrador. PowerShell 5.1 puro.
# Este arquivo precisa estar em UTF-8 COM BOM (o PowerShell 5.1 lê sem BOM como ANSI).

$ErrorActionPreference = 'Stop'
$script:KitVersao   = 22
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
        if ($k -ceq 'VICTORY_MNK_BINDINGS' -and $v -ceq 'kit') { Set-Item -Path "env:$k" -Value (Write-MnkBindings $Cfg); continue }   # kit 22: grava o bindings embutido e aponta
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
# Kit 22: mouse e teclado (Mnk). O arquivo de teclas vai EMBUTIDO aqui (coberto pela assinatura do kit); o kit
# o grava em <trabalho>\jogar\mnk\bindings.ini na 1a vez e NAO sobrescreve depois (preserva ajustes do dono).
# So o Sensitivity e ajustavel pelo launcher (-MnkSensitivity). Com -Jogar -Mnk 1, VICTORY_MNK_BINDINGS aponta para ele.
$script:MnkBindingsSha256 = '88694d39103d323eaf313a6cf8607bfa95c3f5424b2b0fda04466c70ac48ddde'
function Get-MnkBindingsBase64 { return 'IyBNb3VzZSBlIHRlY2xhZG8gZG8gdmljdG9yeSAoVklDVE9SWV9NTktfQklORElOR1MgYXBvbnRhIHBhcmEgZXN0ZSBhcnF1aXZvKS4gVGVjbGFkbyBBQk5UMi4gVmFsZSBwYXJhIGJ1aWxkcyBjb20gbW9kbyB2ZcOtY3VsbyBlIG1vZG8gbWVudSAoejQ0IGVtIGRpYW50ZSkuCiMgRWRpdGUgY29tIG8gam9nbyBmZWNoYWRvOiBvIGFycXVpdm8gw6kgbGlkbyB1bWEgdmV6LCBhbyBhYnJpci4KIyBWw6FyaWFzIHRlY2xhcyBwYXJhIHVtIGJvdMOjbzogc2VwYXJhZGFzIHBvciB2w61yZ3VsYS4gTW91c2UxID0gZXNxdWVyZG8sIE1vdXNlMiA9IGRpcmVpdG8sIE1vdXNlMyA9IHJvZGEsIE1vdXNlNC9Nb3VzZTUgPSBsYXRlcmFpcy4KIyBBY2VpdGEgQS1aLCAwLTksIG9zIG5vbWVzIFNoaWZ0LCBDdHJsLCBBbHQsIEVudGVyLCBFc2MsIFNwYWNlLCBUYWIsIEJhY2tzcGFjZSwgQ2Fwc0xvY2ssIFVwL0Rvd24vTGVmdC9SaWdodAojIG91IG8gY8OzZGlnbyBkZSB0ZWNsYSB2aXJ0dWFsIGRvIFdpbmRvd3MgZW0gaGV4YWRlY2ltYWwgKGV4LjogMHhCQSA9IMOHIG5vIEFCTlQyLCAweEMxID0gYSB0ZWNsYSAvPyBhbyBsYWRvIGRvIFNoaWZ0IGRpcmVpdG8pLgojIEFzIGxldHJhcyB2YWxlbSBwZWxhIGxldHJhIGltcHJlc3NhIG5hIHRlY2xhIChubyBBQk5UMiBzw6NvIGFzIG1lc21hcyBwb3Npw6fDtWVzIGRvIHRlY2xhZG8gYW1lcmljYW5vKS4KIwojIFNlbnNpdGl2aXR5OiBxdWFudG8gbyBhbmFsw7NnaWNvIGRpcmVpdG8gKGPDom1lcmEpIHNlIGluY2xpbmEgcG9yIHBpeGVsIGRlIG1vdXNlIGEgY2FkYSA4IG1zLiBNYWlvciA9IGdpcmEgbWFpcyByw6FwaWRvLgpTZW5zaXRpdml0eSA9IDAuMTM1CgojIEFuZGFyIChhbmFsw7NnaWNvIGVzcXVlcmRvKQpNb3ZlVXAgPSBXCk1vdmVEb3duID0gUwpNb3ZlTGVmdCA9IEEKTW92ZVJpZ2h0ID0gRAoKIyBHYXRpbGhvcyBhIHDDqTogYXRpcmFyIChSVCkgZSBtaXJhciAoTFQpLgpSVCA9IE1vdXNlMQpMVCA9IE1vdXNlMgoKIyBCb3TDtWVzIGRvIGNvbnRyb2xlCkEgPSBTcGFjZSwgRW50ZXIKQiA9IFIsIEJhY2tzcGFjZQpYID0gQ3RybApZID0gRgpMQiA9IFRhYgpSQiA9IFEsIEUKTFMgPSBTaGlmdCwgQwpSUyA9IE1vdXNlMwpNZW51ID0gRXNjClZpZXcgPSBWCkRwYWRVcCA9IFVwLCAxCkRwYWREb3duID0gRG93biwgMgpEcGFkTGVmdCA9IExlZnQsIDMKRHBhZFJpZ2h0ID0gUmlnaHQsIDQKCiMgLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tCiMgTU9ETyBWRcONQ1VMTyAKIyBPIHZpY3RvcnkgbsOjbyBzYWJlIHF1YW5kbyB2b2PDqiBlc3TDoSBubyBjYXJyby4gTyBtb2RvIHZlw61jdWxvIGxpZ2EgZSBkZXNsaWdhIHBvciB0ZWNsYToKIyAgIFZlaGljbGVUb2dnbGU6IHRlY2xhIHF1ZSB0cm9jYSBvIG1vZG8gRSBjb250aW51YSBhcGVydGFuZG8gbyBib3TDo28gZGVsYSAoYSBkZSBlbnRyYXIvc2FpciBkbyBjYXJybykuCiMgICBWZWhpY2xlU3dpdGNoOiB0ZWNsYSBxdWUgU8OTIHRyb2NhIG8gbW9kbywgcGFyYSBjb3JyaWdpciBxdWFuZG8gZWxlIGZpY2FyIHRyb2NhZG8KIyAgICAgICAgICAgICAgICAgIChwb3IgZXhlbXBsbywgc2Ugdm9jw6ogYXBlcnRvdSBGIGEgcMOpIHNlbSBjYXJybyBwb3IgcGVydG8pLgojIENvbSBvIG1vZG8gdmXDrWN1bG8gbGlnYWRvLCBvIHTDrXR1bG8gZGEgamFuZWxhIG1vc3RyYSAiW3ZlaWN1bG86IFcvUyBhY2VsZXJhbV0iLgojCiMgTGluaGFzICJWZWhpY2xlLjxib3TDo28+ID0gPHRlY2xhcz4iOiBvIHF1ZSBlc3NhcyB0ZWNsYXMgZmF6ZW0gZGVudHJvIGRvIGNhcnJvLiBBIHRlY2xhIGNpdGFkYQojIGRlaXhhIGRlIGZhemVyIG8gcXVlIGZhemlhIGEgcMOpIGVucXVhbnRvIG8gbW9kbyB2ZcOtY3VsbyBlc3TDoSBsaWdhZG87IHRvZGFzIGFzIG91dHJhcyB0ZWNsYXMKIyBjb250aW51YW0gY29tbyBuYXMgbGluaGFzIGRlIGNpbWEuICJWZWhpY2xlLkZyZWUiID0gdGVjbGFzIHF1ZSBuw6NvIGZhemVtIG5hZGEgbm8gY2Fycm8uCiMgQXBhZ3VlIHRvZGFzIGFzIGxpbmhhcyAiVmVoaWNsZSIgcGFyYSBuw6NvIHRlciBtb2RvIHZlw61jdWxvIChjb21wb3J0YW1lbnRvIGFudGlnbykuClZlaGljbGUuUlQgPSBXClZlaGljbGUuTFQgPSBTClZlaGljbGUuUkIgPSBNb3VzZTEKVmVoaWNsZS5GcmVlID0gTW91c2UyClZlaGljbGVUb2dnbGUgPSBGClZlaGljbGVTd2l0Y2ggPSBHLCBDYXBzTG9jawoKIyBGUkVJTyBERSBNw4NPOiBhaW5kYSBuw6NvIGFjaGFkby4gTm8gY2Fycm8sIExCIHNhY2EgYSBhcm1hIGUgUkIgYXRpcmE7IEVzcGHDp28gw6kgbyBib3TDo28gQS4KIyBQYXJhIHRlbnRhciBvdXRybyBib3TDo28gbm8gRXNwYcOnbyBkZW50cm8gZG8gY2Fycm8sIHRpcmUgbyAiIyIgZGUgVU1BIGRhcyBsaW5oYXM6CiMgVmVoaWNsZS5YID0gU3BhY2UKIyBWZWhpY2xlLkIgPSBTcGFjZQojIFZlaGljbGUuTFMgPSBTcGFjZQoKIyAtLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0KIyBNT0RPIE1FTlUKIyBPIHZpY3RvcnkgbsOjbyBzYWJlIHF1YW5kbyBvIGpvZ28gZXN0w6EgbnVtIG1lbnUuIEEgdGVjbGEgZGUgTWVudVRvZ2dsZSBsaWdhIGUgZGVzbGlnYSBvIG1vZG8gbWVudTsKIyBjb20gZWxlIGxpZ2FkbyBvIHTDrXR1bG8gZGEgamFuZWxhIG1vc3RyYSAiW21lbnU6IG1vdXNlIG1vdmUgYSBzZWxlY2FvXSIuCiMgTm8gbW9kbyBtZW51OiBtZXhlciBvIG1vdXNlIG1vdmUgYSBzZWxlw6fDo28gKHVtIHRvcXVlIGRvIGRpcmVjaW9uYWwgYSBjYWRhIE1lbnVTdGVwIHBpeGVscyksCiMgYm90w6NvIGVzcXVlcmRvID0gQSAoY29uZmlybWFyKSwgYm90w6NvIGRpcmVpdG8gPSBCICh2b2x0YXIpLCBlIGEgY8OibWVyYSBmaWNhIHBhcmFkYS4KIyBBcGVydGUgYSB0ZWNsYSBkZSBub3ZvIHBhcmEgdm9sdGFyIGEgam9nYXIuIEFwYWd1ZSBhIGxpbmhhIE1lbnVUb2dnbGUgcGFyYSBuw6NvIHRlciBtb2RvIG1lbnUuCiMgTWVudVN0ZXA6IHF1YW50b3MgcGl4ZWxzIGRlIG1vdXNlIHZhbGVtIHVtIHBhc3NvIGRhIHNlbGXDp8OjbyAoOCBhIDQwMCkuIE1lbm9yID0gbWFpcyBzZW5zw612ZWwuCk1lbnVUb2dnbGUgPSBNCk1lbnVTdGVwID0gNDgK' }
function Get-PastaMnk($Cfg) { return (Join-Path $Cfg.trabalho 'jogar\mnk') }
function Get-ArquivoMnk($Cfg) { return (Join-Path (Get-PastaMnk $Cfg) 'bindings.ini') }
function Write-MnkBindings($Cfg) {
    $arq = Get-ArquivoMnk $Cfg
    if (-not (Test-Path -LiteralPath $arq)) {
        New-Item -ItemType Directory -Force (Get-PastaMnk $Cfg) | Out-Null
        $bytes = [Convert]::FromBase64String((Get-MnkBindingsBase64))
        $sha = [Security.Cryptography.SHA256]::Create(); try { $h = -join ($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
        if ($h -ne $script:MnkBindingsSha256) { throw 'o arquivo de teclas embutido nao confere com o hash' }
        [IO.File]::WriteAllBytes($arq, $bytes)
    }
    return $arq
}
function Get-MnkSensitivity($Cfg) {
    $arq = Get-ArquivoMnk $Cfg
    if (-not (Test-Path -LiteralPath $arq)) { return $null }
    # ReadAllText (não ReadLines): ReadLines deixa o arquivo aberto se a gente para antes do fim.
    $m = [regex]::Match([IO.File]::ReadAllText($arq, [Text.Encoding]::UTF8), '(?m)^\s*Sensitivity\s*=\s*([0-9]*\.?[0-9]+)')
    if ($m.Success) { return [double]$m.Groups[1].Value }
    return $null
}
$script:MnkSensMin = 0.03; $script:MnkSensMax = 0.40; $script:MnkSensPasso = 0.005
function Set-MnkSensitivity($Cfg, [double]$Valor) {
    # limita a 0.03–0.40 arredondando a passos de 0.005 (o launcher já manda em passo; aqui é a trava).
    if ($Valor -lt $script:MnkSensMin) { $Valor = $script:MnkSensMin } elseif ($Valor -gt $script:MnkSensMax) { $Valor = $script:MnkSensMax }
    $Valor = [Math]::Round($Valor / $script:MnkSensPasso) * $script:MnkSensPasso
    $arq = Write-MnkBindings $Cfg
    $txt = [IO.File]::ReadAllText($arq, [Text.Encoding]::UTF8)
    $linha = 'Sensitivity = ' + $Valor.ToString('0.###', $script:Inv)
    if ($txt -match '(?m)^\s*Sensitivity\s*=.*$') { $txt = [regex]::Replace($txt, '(?m)^\s*Sensitivity\s*=.*$', $linha) } else { $txt = $linha + "`r`n" + $txt }
    [IO.File]::WriteAllText($arq, $txt, $script:Utf8SemBom)
    return $arq
}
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
    if (-not (Test-ExeTemTexto $Exe 'VICTORY_MNK_BINDINGS')) { $s.mnk_porque = "a versão para jogar ($($J.nome)) não tem mouse e teclado" } else { $s.mnk = $true }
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
    if ($O.Mnk -eq '1') {
        if (-not $S.mnk) { throw "mouse e teclado indisponível: $($S.mnk_porque)" }
        $e['VICTORY_MNK_BINDINGS'] = 'kit'   # Set-VarsTarefa grava o bindings embutido e põe o caminho
    } else { if ($e.Contains('VICTORY_MNK_BINDINGS')) { $e.Remove('VICTORY_MNK_BINDINGS') } }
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
$script:LauncherSha256 = '505f83366267a199a6cf5bee8aa6d1612b78da28bc5e56a4a45a6e11ed970031'
$script:LauncherCmdSha256 = '3df5b38ba2d90bee8a47a01b8ffdf2a99db90302b10b5ba66c98e151c56a2a0f'
function Get-LauncherBase64 { return '77u/IyBMYXVuY2hlciBkbyBHVEEgVkkgKHZpY3RvcnkpOiB1bWEgamFuZWxhIGNvbSB0csOqcyBtb2RvcyDigJQgSm9nYXIsIEVudHJhciBuYSBmaWxhIGRlIHRlc3RlcyBlIE11bHRpcGxheWVyLgojIEZ1bmNpb25hIGVtIGRvaXMgbHVnYXJlcyAobyAibGF5b3V0IiDDqSBkZXNjb2JlcnRvIG5hIHBhcnRpZGEsIGVtIEdldC1MYXlvdXQpOgojICAga2l0ICAgIGxhdW5jaGVyLnBzMSBuYSBwYXN0YSBkbyBraXQgKGFvIGxhZG8gZGUgd29ya2VyLnBzMSBlIGNvbXVtLnBzMSk6IHPDsyBjaGFtYSBvIHdvcmtlci5wczEgZG8ga2l0CiMgICAgICAgICAgKC1Kb2dhciwgLUFnZW50ZSwgLUNvbXBvbmVudGVzLy1CYWl4YXIpIGUgbyBpbmljaWFyLmNtZDsgbmFkYSBkZSBjYW1pbmhvLCBzZXJ2aWRvciBvdSBzZWdyZWRvIGFxdWkuCiMgICBsb2NhbCAgUEMgZGUgcXVlbSBvcmdhbml6YTogVE9ET1Mgb3MgY2FtaW5ob3MgdsOqbSBkZSBsYXVuY2hlci5sb2NhbC5qc29uIGFvIGxhZG8gZG8gbGF1bmNoZXIgKG7Do28gw6kgcHVibGljYWRvKTsKIyAgICAgICAgICBtZXNtYSBjaGFtYWRhIGRvcyBqb2dhci0qLnBzMSAocmVjZWl0YSBkYSB6MzIgKyBvcMOnw7VlcykgZSBvIG1lc21vIHRyaW5jbyBkYSBwbGFjYS4KIyAgIG5lbmh1bSBmb3JhIGRvIGtpdCBlIHNlbSBsYXVuY2hlci5sb2NhbC5qc29uOiBzw7MgYXZpc2EgcGFyYSBhYnJpciBvIGxhdW5jaGVyIGRlIGRlbnRybyBkYSBwYXN0YSBkbyBraXQuCiMgVXNvOgojICAgSm9nYXIuY21kIChkdXBsbyBjbGlxdWUpICAgICAgICAgICAgICAgICAgICAgYWJyZSBhIGphbmVsYQojICAgcG93ZXJzaGVsbCAtRmlsZSBsYXVuY2hlci5wczEgLVNpbXVsYXIgWy1Nb2RvIGpvZ2FyfGFqdWRhcnxtdWx0aXBsYXllcl0gW29ww6fDtWVzXSAgIHPDsyBtb3N0cmEgbyBxdWUgZmFyaWEKIyAgIG9ww6fDtWVzOiAtQ29uc29sZSBTfFggLVJUIDB8MSAtVXBzY2FsaW5nIHByb3ByaWF8Y2hlaWF8cXVhbGl0eXxiYWxhbmNlZHxwZXJmb3JtYW5jZSAtRkcgMHwxIC1GR0RlYnVnIDB8MQojICAgICAgICAgICAtU29tIDB8MSAtQnVpbGQgam9nYXZlbHxkbHNzIC1DaGFvIDB8MSAtTW5rIDB8MSAtTm9tZSA8bm9tZSBubyBtdWx0aXBsYXllcj4KIyAgICAgICAgICAgLUFqdWRhIGVudHJhcnxzYWlyfGNvbnRpbnVhcnxwYXJhci1hZ29yYXxwYXJ0aWNpcGFyfGNvbnZpdGUgWy1Kb2dvIDxwYXN0YSBkbyBqb2dvPl0KIyAgICAgICAgICAgKHBhcnRpY2lwYXIgPSBlbnRyYXIgc2VtIGNvbnZpdGUsIGtpdCAxODogd29ya2VyIC1BZ2VudGUgYWJyaXI7IGNvbnZpdGUgPSBpbmljaWFyLmNtZCkKIyAgIC1TaW11bGFyIC1Nb2RvIGNvbXBvbmVudGVzIFstUGFjb3RlIHN0cmVhbWxpbmV8ZmlkZWxpdHlmeF0gICBlc3RhZG8gZGFzIERMTHMgZG9zIGZhYnJpY2FudGVzIGUgbyBxdWUgYmFpeGFyaWEgKHNlbSByZWRlKQojICAgLVNpbXVsYXIgLU1vZG8gcHJlcGFyYXIgW29ww6fDtWVzXSAgIG8gcXVlICJQcmVwYXJhciBvIGpvZ28iIGZhcmlhIHBhcmEgbyBleGUgZGVzc2FzIG9ww6fDtWVzIChzZW0gcm9kYXIgbmFkYSkKIyAgIC1QcmVwYXJhciBbb3DDp8O1ZXNdIFstTGltaXRlV2FybSBOXSAgcHJlcGFyYSBubyBjb25zb2xlICh0cmFkdXogc2hhZGVyczsgYXF1ZWNlIHBpcGVsaW5lcyBzZSBob3V2ZXIgaGlzdMOzcmljbyk7IHPDsyBQQyBsb2NhbAojICAgLVNpbXVsYXIgLU1vZG8gYXR1YWxpemFyICAgbyBxdWUgYSB2ZXJpZmljYcOnw6NvIGRlIGF0dWFsaXphw6fDo28gZG8ga2l0IGZhcmlhIGFvIGFicmlyIChraXQgMjE6IHdvcmtlciAtQXR1YWxpemFyKQojICAgICAgICAgICAoLU1vZG8gYWp1ZGFyID0gIkVudHJhciBuYSBmaWxhIGRlIHRlc3RlcyIsIG8gbWVzbW8gZG8gaW5pY2lhci5jbWQgZG8ga2l0KQojICAgICAgICAgICAobyBxdWUgbsOjbyBmb3IgcGFzc2FkbyB2ZW0gZGFzIHByZWZlcsOqbmNpYXMgc2FsdmFzOyBzZW7Do28gZG8gcGFkcsOjbykKIyAgICAgICAgICAgLVBsYWNhRmluZ2lkYSAnPG5vbWU+JyAtSGFnc0ZpbmdpZG8gMHwxfDIgc2ltdWxhbSBvdXRyYSBwbGFjYSAoc8OzIGNvbSAtU2ltdWxhcikKcGFyYW0oCiAgICBbc3dpdGNoXSRTaW11bGFyLCBbc3dpdGNoXSRFeGVjdXRhciwgW3N3aXRjaF0kSW5qZXRhck1wLCBbc3RyaW5nXSRUb2tlbiA9ICcnLAogICAgW1ZhbGlkYXRlU2V0KCdqb2dhcicsJ2FqdWRhcicsJ211bHRpcGxheWVyJywnY29tcG9uZW50ZXMnLCdwcmVwYXJhcicsJ2F0dWFsaXphcicpXVtzdHJpbmddJE1vZG8sCiAgICBbc3dpdGNoXSRQcmVwYXJhciwgW2ludF0kTGltaXRlV2FybSA9IDAsCiAgICBbVmFsaWRhdGVTZXQoJ3N0cmVhbWxpbmUnLCdmaWRlbGl0eWZ4JyldW3N0cmluZ10kUGFjb3RlLAogICAgW1ZhbGlkYXRlU2V0KCdTJywnWCcpXVtzdHJpbmddJENvbnNvbGUsCiAgICBbVmFsaWRhdGVTZXQoJzAnLCcxJyldW3N0cmluZ10kUlQsCiAgICBbVmFsaWRhdGVTZXQoJ3Byb3ByaWEnLCdjaGVpYScsJ3F1YWxpdHknLCdiYWxhbmNlZCcsJ3BlcmZvcm1hbmNlJyldW3N0cmluZ10kVXBzY2FsaW5nLAogICAgW1ZhbGlkYXRlU2V0KCcwJywnMScpXVtzdHJpbmddJEZHLAogICAgW1ZhbGlkYXRlU2V0KCcwJywnMScpXVtzdHJpbmddJEZHRGVidWcsCiAgICBbVmFsaWRhdGVTZXQoJzAnLCcxJyldW3N0cmluZ10kU29tLAogICAgW1ZhbGlkYXRlU2V0KCdqb2dhdmVsJywnZGxzcycpXVtzdHJpbmddJEJ1aWxkLAogICAgW1ZhbGlkYXRlU2V0KCcwJywnMScpXVtzdHJpbmddJENoYW8sCiAgICBbVmFsaWRhdGVTZXQoJzAnLCcxJyldW3N0cmluZ10kTW5rLAogICAgW1ZhbGlkYXRlU2V0KCdib3QnLCdvbmxpbmUnKV1bc3RyaW5nXSRNcE1vZG8sICAgICAgICAgICAjIFBDIGxvY2FsOiB0ZXN0ZSBjb20gYm90ICh2MiwgMTI3LjAuMC4xKSBvdSBvbmxpbmUKICAgIFtWYWxpZGF0ZVNldCgncGUnLCdjYXJybycsJ2VudHJhc2FpJyldW3N0cmluZ10kTXBCb3QsICAgIyBvIHF1ZSBvIGJvdCBmYXogbm8gdGVzdGUgY29tIGJvdAogICAgW3N0cmluZ10kUGFyYXJNcCA9ICcnLCAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAjIGludGVybm86IGFycXVpdm8gcXVlIGVuY2VycmEgbyB0ZXN0ZSBjb20gYm90IChvIGpvZ28gZmVjaG91KQogICAgW3N0cmluZ10kTm9tZSwKICAgIFtWYWxpZGF0ZVNldCgnZW50cmFyJywnc2FpcicsJ2NvbnRpbnVhcicsJ3BhcmFyLWFnb3JhJywncGFydGljaXBhcicsJ2NvbnZpdGUnKV1bc3RyaW5nXSRBanVkYSwKICAgIFtzdHJpbmddJEpvZ28sCiAgICBbc3RyaW5nXSRQbGFjYUZpbmdpZGEsIFtzdHJpbmddJEhhZ3NGaW5naWRvCikKCiRQYXN0YSA9IFNwbGl0LVBhdGggLVBhcmVudCAkTXlJbnZvY2F0aW9uLk15Q29tbWFuZC5QYXRoCiRQYWRyYW8gPSBbb3JkZXJlZF1AeyBNb2RvPSdqb2dhcic7IENvbnNvbGU9J1MnOyBSVD0nMCc7IFVwc2NhbGluZz0ncHJvcHJpYSc7IEZHPScwJzsgRkdEZWJ1Zz0nMSc7IFNvbT0nMSc7IEJ1aWxkPSdqb2dhdmVsJzsgQ2hhbz0nMCc7IE1uaz0nMCc7IE1wTW9kbz0nYm90JzsgTXBCb3Q9J3BlJzsgTm9tZT0nJyB9CiRVcmxDb21vVXNhciA9ICdodHRwczovL2dpdGh1Yi5jb20vTGVvbmFyZG9TMTEvVml0b3JpYS1CQkgnICAgIyByZXBvc2l0w7NyaW8gcMO6YmxpY28gZG8ga2l0IChDT01PLVVTQVIubWQpCiRSZWdleE5vbWUgPSAnXltBLVphLXowLTkgXy1dezEsMjR9JCcgICAjIG8gbWVzbW8gcXVlIG8ga2l0IGFjZWl0YSAoSW5pdGlhbGl6ZS1NdWx0aXBsYXllcikKCiMgQ2hhbWFkYSBkaXJldGEgYW8gd29ya2VyIChzYcOtZGEgY2FwdHVyYWRhKTogbyB3b3JrZXIgZXNjcmV2ZSBlbSBVVEYtOCwgZSBvIFBvd2VyU2hlbGwgZGVjb2RpZmljYSBhIHNhw61kYSBkZSB1bSBmaWxobwojIHBlbGEgcMOhZ2luYSBkbyBjb25zb2xlIChPRU0pIOKAlCAibsOjbyIgdmlyYXZhICJu4pScw7pvIi4gVHJvY2EgYSBww6FnaW5hIHPDsyBkdXJhbnRlIGEgY2hhbWFkYS4KZnVuY3Rpb24gSW52b2tlLVdvcmtlclV0ZjgoW3N0cmluZ1tdXSRhKSB7CiAgICAkYW50ID0gJG51bGw7IHRyeSB7ICRhbnQgPSBbQ29uc29sZV06Ok91dHB1dEVuY29kaW5nOyBbQ29uc29sZV06Ok91dHB1dEVuY29kaW5nID0gTmV3LU9iamVjdCBUZXh0LlVURjhFbmNvZGluZygkZmFsc2UpIH0gY2F0Y2gge30KICAgIHRyeSB7ICYgcG93ZXJzaGVsbC5leGUgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtRmlsZSAkTC5Xb3JrZXIgQGEgMj4kbnVsbCB9CiAgICBmaW5hbGx5IHsgaWYgKCRhbnQpIHsgdHJ5IHsgW0NvbnNvbGVdOjpPdXRwdXRFbmNvZGluZyA9ICRhbnQgfSBjYXRjaCB7fSB9IH0KfQojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gbGF5b3V0IChvIMOaTklDTyBsdWdhciBjb20gY2FtaW5ob3MpCmZ1bmN0aW9uIEdldC1MYXlvdXQgewogICAgJHdvcmtlciA9IEpvaW4tUGF0aCAkUGFzdGEgJ3dvcmtlci5wczEnOyAkY29tdW0gPSBKb2luLVBhdGggJFBhc3RhICdjb211bS5wczEnCiAgICBpZiAoKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJHdvcmtlcikgLWFuZCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkY29tdW0pKSB7CiAgICAgICAgIyBDb250cmF0byBkbyBraXQgMTcgKG5vdGEga2l0LWxheW91dC1wYXJhLWxhdW5jaGVyLm1kKTogbyBsYXVuY2hlciBzw7MgY2hhbWEgbyB3b3JrZXIucHMxOyBleGUsIHZhcmnDoXZlaXMgZQogICAgICAgICMgcGVyZmlsIHbDqm0gYXNzaW5hZG9zIGRvIHNlcnZpZG9yIGRvIGtpdC4gY29uZmlnLmpzb24gZGVzdGEgcGFzdGEgw6kgZG8ga2l0OiBhcyBwcmVmZXLDqm5jaWFzIHbDo28gZW0gbGF1bmNoZXIuanNvbi4KICAgICAgICAkTCA9IFtvcmRlcmVkXUB7IFRpcG8gPSAna2l0JzsgUmFpeiA9ICRQYXN0YTsgUHJlZnMgPSAoSm9pbi1QYXRoICRQYXN0YSAnbGF1bmNoZXIuanNvbicpCiAgICAgICAgICAgIFdvcmtlciA9ICR3b3JrZXI7IENtZEluaWNpYXIgPSAoSm9pbi1QYXRoICRQYXN0YSAnaW5pY2lhci5jbWQnKTsgVmVyc2FvID0gJyc7IFRlbUFnZW50ZSA9ICRmYWxzZTsgVGVtTm9tZU9ubGluZSA9ICRmYWxzZTsgVGVtQWJyaXIgPSAkZmFsc2U7IFRlbUNvbXBvbmVudGVzID0gJGZhbHNlOyBUZW1QcmVwYXJhciA9ICRmYWxzZTsgVGVtT3Bjb2VzID0gJGZhbHNlOyBUZW1BdHVhbGl6YXIgPSAkZmFsc2U7IFRlbVNlbnMgPSAkZmFsc2UgfQogICAgICAgIHRyeSB7ICRtID0gW3JlZ2V4XTo6TWF0Y2goW0lPLkZpbGVdOjpSZWFkQWxsVGV4dCgkY29tdW0pLCAnKD9tKV5cJHNjcmlwdDpLaXRWZXJzYW9ccyo9XHMqKFxkKyknKTsgaWYgKCRtLlN1Y2Nlc3MpIHsgJEwuVmVyc2FvID0gJG0uR3JvdXBzWzFdLlZhbHVlIH0gfSBjYXRjaCB7fQogICAgICAgIHRyeSB7ICR3ID0gW0lPLkZpbGVdOjpSZWFkQWxsVGV4dCgkd29ya2VyKTsgJEwuVGVtQWdlbnRlID0gJHcgLW1hdGNoICdcJEFnZW50ZVxiJzsgJEwuVGVtTm9tZU9ubGluZSA9ICR3IC1tYXRjaCAnXCROb21lT25saW5lXGInOyAkTC5UZW1BYnJpciA9ICR3IC1tYXRjaCAiJ2FicmlyJyI7ICRMLlRlbUNvbXBvbmVudGVzID0gJHcgLW1hdGNoICdcJENvbXBvbmVudGVzXGInOyAkTC5UZW1QcmVwYXJhciA9ICR3IC1tYXRjaCAnXCRQcmVwYXJhckpvZ29cYic7ICRMLlRlbU9wY29lcyA9ICR3IC1tYXRjaCAnXCRKb2dhck9wY29lc1xiJzsgJEwuVGVtQXR1YWxpemFyID0gJHcgLW1hdGNoICdcJEF0dWFsaXphclxiJzsgJEwuVGVtU2VucyA9ICR3IC1tYXRjaCAnXCRTZW5zaWJpbGlkYWRlXGInIH0gY2F0Y2gge30KICAgICAgICByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRMCiAgICB9CiAgICAjIFBDIGRlIHF1ZW0gb3JnYW5pemE6IG8gbGF5b3V0IGludGVpcm8gdmVtIGRlIGxhdW5jaGVyLmxvY2FsLmpzb24gKG7Do28gcHVibGljYWRvKS4gQ2FtcG9zOgogICAgIyAgIFRlc3RhciBFeGVKb2dhdmVsIE5vbWVKb2dhdmVsIHwgRXhlRGxzcyBOb21lRGxzcyBEbHNzRnNyICh2ZXJzw6NvIGNvbSBETFNTIEZJWEEsIHNlbSBlc2NvbGhlciBhIG1haXMgbm92YSkKICAgICMgICBFeGVVbmljbyBOb21lVW5pY28gVW5pY29Gc3IgVW5pY29WYXJze30gKHNlIEV4ZVVuaWNvIHZpZXIgcHJlZW5jaGlkbywgZWxlIMOpIG8gw7puaWNvIGV4ZTogYXMgb3DDp8O1ZXMgdmlyYW0gc8OzIHZhcmnDoXZlaXM7CiAgICAjICAgVW5pY29WYXJzIHPDo28gYXMgVklDVE9SWV8qIHF1ZSBhIHJlY2VpdGEgZGVsZSBzb21hIMOgIGRhIHozMiDigJQgejQwOiBHUFVfUk9fU0tJUD0xLCBSRU1BUF9TWU5DX01TPTgg4oCUIGUgbyAiQ2jDo28iIHNvbWUpCiAgICAjICAgTW5rSW5pIFN0cmVhbWxpbmUgRmlkZWxpdHlGWCBCYWl4YXJTdHJlYW1saW5lIEJhaXhhckZpZGVsaXR5RlggQ2FjaGVEaXIgRGF0YURpciBUcmluY28gTXBTY3JpcHQgTXBQcmVjaXNvW10KICAgICMgICBNcFNjcmlwdEJvdCBNcFByZWNpc29Cb3RbXSAodGVzdGUgZG8gbXVsdGlwbGF5ZXIgdjIgY29tIGJvdCBuZXN0ZSBQQykgTXBTZXJ2aWRvclYyIChzZSBleGlzdGlyLCBvIG9ubGluZSDDqSBvIHYyKQogICAgJGFycSA9IEpvaW4tUGF0aCAkUGFzdGEgJ2xhdW5jaGVyLmxvY2FsLmpzb24nCiAgICBpZiAoLW5vdCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkYXJxKSkgeyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XUB7IFRpcG8gPSAnbmVuaHVtJzsgRXJybyA9ICcnIH0gfQogICAgdHJ5IHsgJGogPSBHZXQtQ29udGVudCAtTGl0ZXJhbFBhdGggJGFycSAtUmF3IC1FbmNvZGluZyBVVEY4IHwgQ29udmVydEZyb20tSnNvbiAtRXJyb3JBY3Rpb24gU3RvcCB9CiAgICBjYXRjaCB7IHJldHVybiBbcHNjdXN0b21vYmplY3RdQHsgVGlwbyA9ICduZW5odW0nOyBFcnJvID0gImxhdW5jaGVyLmxvY2FsLmpzb24gaW52w6FsaWRvOiAkKCRfLkV4Y2VwdGlvbi5NZXNzYWdlKSIgfSB9CiAgICAkTCA9IFtvcmRlcmVkXUB7IFRpcG8gPSAnbG9jYWwnOyBQcmVmcyA9IChKb2luLVBhdGggJFBhc3RhICdjb25maWcuanNvbicpOyBNcExvZyA9IChKb2luLVBhdGggJFBhc3RhICdtdWx0aXBsYXllci5sb2cnKSB9CiAgICBmb3JlYWNoICgkayBpbiAnVGVzdGFyJywgJ0dhbWVEaXInLCAnRXhlSm9nYXZlbCcsICdOb21lSm9nYXZlbCcsICdFeGVEbHNzJywgJ05vbWVEbHNzJywgJ0V4ZVVuaWNvJywgJ05vbWVVbmljbycsICdNbmtJbmknLCAnTW5rSW5pVmVpY3VsbycsICdNbmtJbmlBbnRpZ28nLCAnU3RyZWFtbGluZScsICdGaWRlbGl0eUZYJywKICAgICAgICAgICAgICAgICAgICdCYWl4YXJTdHJlYW1saW5lJywgJ0JhaXhhckZpZGVsaXR5RlgnLCAnQ2FjaGVEaXInLCAnRGF0YURpcicsICdUcmluY28nLCAnTXBTY3JpcHQnLCAnTXBTY3JpcHRCb3QnLCAnTXBTZXJ2aWRvclYyJykgeyAkTFska10gPSBbc3RyaW5nXSRqLiRrIH0KICAgICRMLk1wUHJlY2lzb0JvdCA9IEAoJGouTXBQcmVjaXNvQm90IHwgV2hlcmUtT2JqZWN0IHsgJF8gfSB8IEZvckVhY2gtT2JqZWN0IHsgW3N0cmluZ10kXyB9KQogICAgJEwuVW5pY29WYXJzID0gW29yZGVyZWRdQHt9OyBpZiAoJGouVW5pY29WYXJzKSB7IGZvcmVhY2ggKCRwciBpbiAkai5Vbmljb1ZhcnMuUFNPYmplY3QuUHJvcGVydGllcykgeyBpZiAoJHByLk5hbWUgLWxpa2UgJ1ZJQ1RPUllfKicpIHsgJEwuVW5pY29WYXJzWyRwci5OYW1lXSA9IFtzdHJpbmddJHByLlZhbHVlIH0gfSB9CiAgICAkTC5EbHNzRnNyID0gW2Jvb2xdJGouRGxzc0ZzcjsgJEwuVW5pY29Gc3IgPSBbYm9vbF0kai5Vbmljb0ZzcjsgJEwuTXBQcmVjaXNvID0gQCgkai5NcFByZWNpc28gfCBXaGVyZS1PYmplY3QgeyAkXyB9IHwgRm9yRWFjaC1PYmplY3QgeyBbc3RyaW5nXSRfIH0pCiAgICBpZiAoLW5vdCAkTC5Ob21lSm9nYXZlbCkgeyAkTC5Ob21lSm9nYXZlbCA9ICdqb2fDoXZlbCcgfTsgaWYgKC1ub3QgJEwuTm9tZVVuaWNvKSB7ICRMLk5vbWVVbmljbyA9ICfDum5pY2EnIH0KICAgICRmYWx0YSA9IEAoJ1Rlc3RhcicsICdFeGVKb2dhdmVsJywgJ0NhY2hlRGlyJywgJ0RhdGFEaXInLCAnVHJpbmNvJywgJ1N0cmVhbWxpbmUnLCAnRmlkZWxpdHlGWCcgfCBXaGVyZS1PYmplY3QgeyAtbm90ICRMWyRfXSB9KQogICAgaWYgKCRmYWx0YSkgeyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XUB7IFRpcG8gPSAnbmVuaHVtJzsgRXJybyA9ICJsYXVuY2hlci5sb2NhbC5qc29uIHNlbTogJCgkZmFsdGEgLWpvaW4gJywgJykiIH0gfQogICAgJEwuUmFpeiA9IFNwbGl0LVBhdGggJEwuVGVzdGFyIC1QYXJlbnQKICAgIFtwc2N1c3RvbW9iamVjdF0kTAp9CiRMID0gR2V0LUxheW91dAokTWFyY2EgPSAndXN1YXJpbyBqb2dhbmRvIChsYXVuY2hlciknCmlmICgkTC5UaXBvIC1lcSAnbmVuaHVtJykgewogICAgJGNvbW9Vc2FyID0gSm9pbi1QYXRoICRQYXN0YSAnQ09NTy1VU0FSLm1kJwogICAgJG1zZyA9ICJBYnJhIG8gbGF1bmNoZXIgZGUgZGVudHJvIGRhIHBhc3RhIGRvIGtpdCBkZSB0ZXN0ZXM6IGTDqiBkb2lzIGNsaXF1ZXMgZW0gJ2xhdW5jaGVyLmNtZCcgbMOhLmByYG5gcmBuQ29tbyB1c2FyOiAkKGlmIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRjb21vVXNhcikgeydDT01PLVVTQVIubWQsIG5lc3RhIHBhc3RhLCBvdSAnfSkkVXJsQ29tb1VzYXIiCiAgICBpZiAoJEwuRXJybykgeyAkbXNnID0gIiQoJEwuRXJybylgcmBuYHJgbiRtc2ciIH0KICAgIGlmICgkU2ltdWxhcikgeyAnTGF5b3V0OiAgIG5lbmh1bSc7ICRtc2c7IHJldHVybiB9CiAgICBpZiAoJEV4ZWN1dGFyIC1vciAkSW5qZXRhck1wKSB7IHJldHVybiB9CiAgICBBZGQtVHlwZSAtQXNzZW1ibHlOYW1lIFN5c3RlbS5XaW5kb3dzLkZvcm1zCiAgICBpZiAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkY29tb1VzYXIpIHsKICAgICAgICBpZiAoW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCIkbXNnYHJgbmByYG5BYnJpciBvIENPTU8tVVNBUiBhZ29yYT8iLCAnR1RBIFZJIOKAlCB2aWN0b3J5JywgJ1llc05vJywgJ0luZm9ybWF0aW9uJykgLWVxICdZZXMnKSB7IFN0YXJ0LVByb2Nlc3MgJGNvbW9Vc2FyIH0KICAgIH0gZWxzZSB7IFt2b2lkXVtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygkbXNnLCAnR1RBIFZJIOKAlCB2aWN0b3J5JywgJ09LJywgJ0luZm9ybWF0aW9uJykgfQogICAgcmV0dXJuCn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBkZXRlY8Onw6NvIChwbGFjYSwgYnVpbGRzLCBtdWx0aXBsYXllciwgYWp1ZGEpCmZ1bmN0aW9uIEdldC1CdWlsZERsc3MgewogICAgIyBWZXJzw6NvIGNvbSBETFNTIEZJWEEgbm8gbGF1bmNoZXIubG9jYWwuanNvbiAoaG9qZSBhIGQ0LCBhIHRlc3RhZGEgbm8gb2xobyk7IG51bmNhICJhIG1haXMgbm92YSIuIENvbSBleGUgw7puaWNvLCBuw6NvIGjDoSB0cm9jYS4KICAgIGlmICgkTC5UaXBvIC1uZSAnbG9jYWwnIC1vciAkTC5FeGVVbmljbyAtb3IgLW5vdCAkTC5FeGVEbHNzIC1vciAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLkV4ZURsc3MpKSB7IHJldHVybiAkbnVsbCB9CiAgICBbcHNjdXN0b21vYmplY3RdQHsgTm9tZSA9ICQoaWYgKCRMLk5vbWVEbHNzKSB7ICRMLk5vbWVEbHNzIH0gZWxzZSB7ICdjb20gRExTUycgfSk7IEV4ZSA9ICRMLkV4ZURsc3M7IEZzciA9ICRMLkRsc3NGc3IgfQp9CiMgTyBleGUgcXVlIHZhaSByb2RhciB0ZW0gYSBnZXJhw6fDo28gZGUgcXVhZHJvcyBGU1IgMyBkYSBBTUQ/CmZ1bmN0aW9uIFRlc3QtRXhlRnNyIHsgaWYgKCRMLkV4ZVVuaWNvKSB7ICRMLlVuaWNvRnNyIH0gZWxzZSB7IFtib29sXSgkc2NyaXB0OkRsc3MgLWFuZCAkc2NyaXB0OkRsc3MuRnNyKSB9IH0KIyBBcnF1aXZvIGRlIHRlY2xhcyBwYXJhIHVtIGV4ZS4gRGVzZGUgYSB0cm9jYSBkYSBzZXNzw6NvIGRvIE1uSyAoMjgvMTEgMTc6MzApIG8gTW5rSW5pIChiaW5kaW5ncy5pbmkpIHRlbSBvIGNvbnRlw7pkbyBub3ZvCiMgKG1vZG8gdmXDrWN1bG8gZSBtZW51KTogdmFsZSBwYXJhIG9zIGV4ZXMgY29tIG8gbWFyY2Fkb3IgIlZlaGljbGVUb2dnbGUiICh6NDIrLCBrMi9rMykuIEV4ZXMgc2VtIGVsZSByZWN1c2FyaWFtIGFzIGxpbmhhcwojIG5vdmFzOiB1c2FtIG8gTW5rSW5pQW50aWdvIChiaW5kaW5ncy1hbnRpZ28uaW5pKSwgY29tbyBvcyBqb2dhci16NDAvejQxL21uay4gTW5rSW5pVmVpY3VsbyAoYW50ZXMgZGEgdHJvY2EpIGFpbmRhIMOpIGFjZWl0by4KZnVuY3Rpb24gR2V0LU1ua0luaVBhcmEoW3N0cmluZ10kZXhlKSB7CiAgICAkdmVpYyA9ICRleGUgLWFuZCAoVGVzdC1FeGVUZXh0byAkZXhlICdWZWhpY2xlVG9nZ2xlJykKICAgIGlmICgkdmVpYyAtYW5kICRMLk1ua0luaVZlaWN1bG8gLWFuZCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkTC5NbmtJbmlWZWljdWxvKSkgeyByZXR1cm4gJEwuTW5rSW5pVmVpY3VsbyB9CiAgICBpZiAoLW5vdCAkdmVpYyAtYW5kICRMLk1ua0luaUFudGlnbyAtYW5kIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLk1ua0luaUFudGlnbykpIHsgcmV0dXJuICRMLk1ua0luaUFudGlnbyB9CiAgICAkTC5NbmtJbmkKfQojIE1vdXNlIGUgdGVjbGFkbzogJycgc2UgZMOhIHBhcmEgbGlnYXIsIHNlbsOjbyBvIG1vdGl2by4gU8OzIG5vIGV4ZSDDum5pY28gKGFzIGJ1aWxkcyB6MzIvZDQgbsOjbyB0w6ptKS4KZnVuY3Rpb24gR2V0LU1ua0ZhbHRhIHsKICAgIGlmIChUZXN0LUtpdE9wY29lcykgeyAkayA9IEdldC1PcGNvZXNLaXQ7IGlmICgkay5hY2VpdGEubW5rKSB7IHJldHVybiAnJyB9OyByZXR1cm4gJChpZiAoJGsucG9ycXVlLm1uaykgeyBbc3RyaW5nXSRrLnBvcnF1ZS5tbmsgfSBlbHNlIHsgJ2VzdGEgdmVyc8OjbyBkbyBqb2dvIG7Do28gdGVtJyB9KSB9CiAgICBpZiAoJEwuVGlwbyAtbmUgJ2xvY2FsJykgeyByZXR1cm4gJ25vIGtpdCwgcXVlbSBlc2NvbGhlIMOpIHF1ZW0gb3JnYW5pemEgb3MgdGVzdGVzJyB9CiAgICBpZiAoLW5vdCAkTC5FeGVVbmljbykgeyByZXR1cm4gJ3PDsyBuYSB2ZXJzw6NvIMO6bmljYSBkbyBqb2dvIChhaW5kYSBuw6NvIGjDoSB1bWEpJyB9CiAgICAkaW5pID0gR2V0LU1ua0luaVBhcmEgJEwuRXhlVW5pY287IGlmICgtbm90ICRpbmkgLW9yIC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJGluaSkpIHsgcmV0dXJuICdmYWx0YSBvIGFycXVpdm8gZGUgdGVjbGFzIChNbmtJbmkpJyB9CiAgICAnJwp9CgpmdW5jdGlvbiBHZXQtUGxhY2EgewogICAgaWYgKCRQbGFjYUZpbmdpZGEpIHsgJG5vbWVzID0gQCgkUGxhY2FGaW5naWRhKSB9CiAgICBlbHNlIHsgJG5vbWVzID0gQChHZXQtQ2ltSW5zdGFuY2UgV2luMzJfVmlkZW9Db250cm9sbGVyIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlIHwgRm9yRWFjaC1PYmplY3QgeyAkXy5OYW1lIH0pIH0KICAgICRudiA9ICRub21lcyB8IFdoZXJlLU9iamVjdCB7ICRfIC1tYXRjaCAnTlZJRElBJyB9IHwgU2VsZWN0LU9iamVjdCAtRmlyc3QgMQogICAgaWYgKCRIYWdzRmluZ2lkbyAtbmUgJycpIHsgJGhhZ3MgPSAkSGFnc0ZpbmdpZG8gfQogICAgZWxzZSB7ICRoYWdzID0gW3N0cmluZ10oR2V0LUl0ZW1Qcm9wZXJ0eSAnSEtMTTpcU1lTVEVNXEN1cnJlbnRDb250cm9sU2V0XENvbnRyb2xcR3JhcGhpY3NEcml2ZXJzJyAtTmFtZSBId1NjaE1vZGUgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpLkh3U2NoTW9kZSB9CiAgICBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICBOb21lICAgID0gJChpZiAoJG52KSB7ICRudiB9IGVsc2VpZiAoJG5vbWVzKSB7ICRub21lc1swXSB9IGVsc2UgeyAnKG7Do28gZW5jb250cmFkYSknIH0pCiAgICAgICAgUnR4ICAgICA9IFtib29sXSgkbnYgLWFuZCAkbnYgLW1hdGNoICdSVFgnKQogICAgICAgIFJ0eDQwNTAgPSBbYm9vbF0oJG52IC1hbmQgJG52IC1tYXRjaCAnUlRYXHMrWzQ1XTBbNS05XTAnKQogICAgICAgIEhhZ3MgICAgPSAkaGFncyAgICMgJzInIGxpZ2FkbywgJzEnIGRlc2xpZ2FkbywgJycgbsOjbyBpbmZvcm1hZG8KICAgIH0KfQokc2NyaXB0OlBsYWNhID0gR2V0LVBsYWNhCiRzY3JpcHQ6RGxzcyAgPSBHZXQtQnVpbGREbHNzCgojIEtpdCAyMDogIndvcmtlci5wczEgLUpvZ2FyT3Bjb2VzIiAoY29udHJhdG8gZGEgc2Vzc8OjbyBkbyBraXQpIGRpeiBvIHF1ZSBFU1RFIFBDICsgbyBleGUgZG8gc2Vydmlkb3IgYWNlaXRhbToKIyAgIHtjb25maWd1cmFkbywgZXhle25vbWUsc2hhLG9yaWdlbSxwZXJmaWx9LCBvcGNvZXN7cGVyZmlse3ZhbG9yZXMsb2t9LCBydHtva30sIHVwc2NhbGluZ3t2YWxvcmVzLGRsc3Nfb2sscG9ycXVlfSwKIyAgICBmZ3t2YWxvcmVzLG52aWRpYV9vayxmc3Jfb2sscG9ycXVlfSwgZmdkZWJ1Z3tva30sIHNvbXtva30sIG1ua3tvayxwb3JxdWV9fSwgZGlzY297dGlwbyxoZGQsYXZpc299fQojIEFxdWkgdmlyYSBvIGZvcm1hdG8gaW50ZXJubyAoYWNlaXRhL3BvcnF1ZS9mZ21vZG8vZGlzY28pLiAkZW52OkxBVU5DSEVSX09QQ09FU19GSU5HSURPIChKU09OIGRvIGtpdCkgc8OzIHBhcmEgdGVzdGVzLgpmdW5jdGlvbiBDb252ZXJ0RnJvbS1Kb2dhck9wY29lcygkaikgewogICAgaWYgKC1ub3QgJGogLW9yIC1ub3QgJGouY29uZmlndXJhZG8pIHsgcmV0dXJuICRudWxsIH0KICAgICRvcCA9ICRqLm9wY29lcwogICAgJHVwID0gQCgkb3AudXBzY2FsaW5nLnZhbG9yZXMgfCBXaGVyZS1PYmplY3QgeyAkXyAtbm90aW4gJ3F1YWxpdHknLCAnYmFsYW5jZWQnLCAncGVyZm9ybWFuY2UnIC1vciAkb3AudXBzY2FsaW5nLmRsc3Nfb2sgfSkKICAgICRmZ01vZG8gPSBpZiAoJG9wLmZnLm52aWRpYV9vaykgeyAnbnZpZGlhJyB9IGVsc2VpZiAoJG9wLmZnLmZzcl9vaykgeyAnZnNyJyB9IGVsc2UgeyAnb2ZmJyB9CiAgICBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICBleGUgPSBbc3RyaW5nXSRqLmV4ZS5ub21lOyB0cmFiYWxobyA9ICcnCiAgICAgICAgYWNlaXRhID0gW3BzY3VzdG9tb2JqZWN0XUB7IGNvbnNvbGUgPSBAKCQoaWYgKCRvcC5wZXJmaWwub2spIHsgQCgkb3AucGVyZmlsLnZhbG9yZXMpIH0gZWxzZSB7IEAoJ1MnKSB9KSB8IEZvckVhY2gtT2JqZWN0IHsgKFtzdHJpbmddJF8pLlRvVXBwZXIoKSB9KQogICAgICAgICAgICBydCA9IFtib29sXSRvcC5ydC5vazsgdXBzY2FsaW5nID0gJHVwOyBmZyA9ICRmZ01vZG8gLW5lICdvZmYnOyBmZ2RlYnVnID0gW2Jvb2xdJG9wLmZnZGVidWcub2s7IHNvbSA9IFtib29sXSRvcC5zb20ub2s7IG1uayA9IFtib29sXSRvcC5tbmsub2sgfQogICAgICAgIHBvcnF1ZSA9IFtwc2N1c3RvbW9iamVjdF1AeyBkbHNzID0gW3N0cmluZ10kb3AudXBzY2FsaW5nLnBvcnF1ZTsgZmcgPSBbc3RyaW5nXSRvcC5mZy5wb3JxdWU7IG1uayA9IFtzdHJpbmddJG9wLm1uay5wb3JxdWUgfQogICAgICAgICMgbW5rLnNlbnMgKGtpdCBjb20gLVNlbnNpYmlsaWRhZGUpOiB2ZWxvY2lkYWRlIGRhIGPDom1lcmEgYXR1YWwgbm8gYmluZGluZ3MuaW5pIGRvIGtpdDsgJG51bGwgc2VtIGEgbGluaGEKICAgICAgICBzZW5zID0gJChpZiAoJG51bGwgLW5lICRvcC5tbmsuc2VucyAtYW5kICIkKCRvcC5tbmsuc2VucykiIC1uZSAnJykgeyBbZG91YmxlXSRvcC5tbmsuc2VucyB9IGVsc2UgeyAkbnVsbCB9KQogICAgICAgIHNlbnNwYWRyYW8gPSAkKGlmICgkb3AubW5rLnNlbnNfcGFkcmFvKSB7IFtkb3VibGVdJG9wLm1uay5zZW5zX3BhZHJhbyB9IGVsc2UgeyAkbnVsbCB9KQogICAgICAgIGZnbW9kbyA9ICRmZ01vZG87IGZndGlwbyA9ICQoc3dpdGNoICgkZmdNb2RvKSB7ICdudmlkaWEnIHsgJ0RMU1MgRnJhbWUgR2VuZXJhdGlvbiAoTlZJRElBKScgfSAnZnNyJyB7ICdGU1IgMyBkYSBBTUQnIH0gZGVmYXVsdCB7ICcnIH0gfSkKICAgICAgICBkaXNjbyA9ICRqLmRpc2NvOyByZXEgPSAkai5yZXEgICAjIHJlcXt2cmFtX21iLCByYW1fZ2IsIGFiYWl4b19taW4sIGF2aXNvfTogb3BjaW9uYWwgKHNlIG8ga2l0IHVtIGRpYSBtYW5kYXIsIHZhbGUgbyBkZWxlKQogICAgICAgICMgcGFkcmFvIGRvIGtpdCAobm9tZXMgZG8gLUpvZ2FyKSBubyBmb3JtYXRvIGRhcyBvcMOnw7VlcyBkbyBsYXVuY2hlcjsgJG51bGwgc2UgbyBraXQgbsOjbyBtYW5kb3UKICAgICAgICBwYWRyYW8gPSAkKGlmICgkai5wYWRyYW8pIHsgJHAgPSAkai5wYWRyYW87IFtvcmRlcmVkXUB7IENvbnNvbGUgPSAoW3N0cmluZ10kcC5QZXJmaWwpLlRvVXBwZXIoKTsgUlQgPSBbc3RyaW5nXSRwLlJUOyBVcHNjYWxpbmcgPSBbc3RyaW5nXSRwLlVwc2NhbGluZwogICAgICAgICAgICAgICAgICAgIEZHID0gJChpZiAoJHAuRkcgLWFuZCAkcC5GRyAtbmUgJ29mZicpIHsgJzEnIH0gZWxzZSB7ICcwJyB9KTsgRkdEZWJ1ZyA9IFtzdHJpbmddJHAuRkdEZWJ1ZzsgU29tID0gW3N0cmluZ10kcC5Tb207IE1uayA9IFtzdHJpbmddJHAuTW5rIH0gfSBlbHNlIHsgJG51bGwgfSkKICAgIH0KfQojIE8gLUpvZ2FyT3Bjb2VzIHVzYSByZWRlIChsw6ogYSBqb2fDoXZlbCBlIGEgYmFpeGEgc2UgZmFsdGFyKTogbnVuY2EgZW0gbG9vcC4gTmEgamFuZWxhIHJvZGEgZW0gc2VndW5kbyBwbGFubyDigJQgdW1hIHZleiBhbwojIGFicmlyLCBkZSBub3ZvIGFvIHZvbHRhciBwYXJhIGEgYWJhIEpvZ2FyIGUgZGVwb2lzIGRlIGJhaXhhciB1bSBjb21wb25lbnRlIChSZXF1ZXN0LU9wY29lc0tpdCk7IGZvcmEgZGEgamFuZWxhLCBkaXJldG8uCmZ1bmN0aW9uIFJlYWQtSm9nYXJPcGNvZXMoW3N0cmluZ1tdXSRsaW5oYXMpIHsKICAgICRqID0gQCgkbGluaGFzKSB8IFdoZXJlLU9iamVjdCB7ICIkXyIuVHJpbVN0YXJ0KCkuU3RhcnRzV2l0aCgneycpIH0gfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDEKICAgIGlmICgtbm90ICRqKSB7ICRzY3JpcHQ6T3BjRXJybyA9ICdvIGtpdCBuw6NvIHJlc3BvbmRldSBzb2JyZSBhcyBvcMOnw7Vlcyc7IHJldHVybiAkbnVsbCB9CiAgICB0cnkgeyAkbyA9ICRqIHwgQ29udmVydEZyb20tSnNvbiB9IGNhdGNoIHsgJHNjcmlwdDpPcGNFcnJvID0gJ3Jlc3Bvc3RhIGRvIGtpdCBpbGVnw612ZWwnOyByZXR1cm4gJG51bGwgfQogICAgJHNjcmlwdDpPcGNFcnJvID0gW3N0cmluZ10kby5lcnJvCiAgICBDb252ZXJ0RnJvbS1Kb2dhck9wY29lcyAkbwp9CmZ1bmN0aW9uIFJlcXVlc3QtT3Bjb2VzS2l0IHsKICAgIGlmICgkTC5UaXBvIC1uZSAna2l0JyAtb3IgLW5vdCAkTC5UZW1PcGNvZXMgLW9yICRlbnY6TEFVTkNIRVJfT1BDT0VTX0ZJTkdJRE8pIHsgcmV0dXJuIH0KICAgIGlmICgkc2NyaXB0Ok9wY0pvYiAtYW5kIC1ub3QgJHNjcmlwdDpPcGNKb2IuUHJvYy5IYXNFeGl0ZWQpIHsgcmV0dXJuIH0KICAgICRmID0gSm9pbi1QYXRoICRlbnY6VEVNUCAibGF1bmNoZXItam9nYXJvcGNvZXMtJFBJRC50eHQiOyBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJGYgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUKICAgIHRyeSB7ICRwID0gU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtV2luZG93U3R5bGUgSGlkZGVuIC1Xb3JraW5nRGlyZWN0b3J5ICRMLlJhaXogLVJlZGlyZWN0U3RhbmRhcmRPdXRwdXQgJGYgLVBhc3NUaHJ1IC1FcnJvckFjdGlvbiBTdG9wIC1Bcmd1bWVudExpc3QgQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiQoJEwuV29ya2VyKWAiIiwgJy1Kb2dhck9wY29lcycpCiAgICAgICAgICB0cnkgeyBbdm9pZF0kcC5IYW5kbGUgfSBjYXRjaCB7fTsgJHNjcmlwdDpPcGNKb2IgPSBbcHNjdXN0b21vYmplY3RdQHsgUHJvYyA9ICRwOyBBcnEgPSAkZiB9IH0gY2F0Y2ggeyAkc2NyaXB0Ok9wY0Vycm8gPSAibsOjbyBjb25zZWd1aSBwZXJndW50YXIgYW8ga2l0OiAkKCRfLkV4Y2VwdGlvbi5NZXNzYWdlKSIgfQp9CiMgRGV2b2x2ZSAkdHJ1ZSBxdWFuZG8gdW1hIGNvbnN1bHRhIGVtIHNlZ3VuZG8gcGxhbm8gYWNhYm91IGRlIGNoZWdhciAoYSBqYW5lbGEgZW50w6NvIHNlIHJlZGVzZW5oYSkuCmZ1bmN0aW9uIFJlY2VpdmUtT3Bjb2VzS2l0IHsKICAgICRqYiA9ICRzY3JpcHQ6T3BjSm9iOyBpZiAoLW5vdCAkamIgLW9yIC1ub3QgJGpiLlByb2MuSGFzRXhpdGVkKSB7IHJldHVybiAkZmFsc2UgfQogICAgJHNjcmlwdDpPcGNKb2IgPSAkbnVsbAogICAgIyBhIHNhw61kYSByZWRpcmVjaW9uYWRhIGRlIHVtIHBvd2Vyc2hlbGwgZmlsaG8gdmVtIG5hIHDDoWdpbmEgZGUgY8OzZGlnbyBkbyBjb25zb2xlIChPRU0pLCBzYWx2byBzZSBvIHdvcmtlciB1c2FyIFVURi04CiAgICAkdHh0ID0gQCgpCiAgICB0cnkgeyAkYiA9IFtJTy5GaWxlXTo6UmVhZEFsbEJ5dGVzKCRqYi5BcnEpCiAgICAgICAgICAkcyA9IHRyeSB7IChOZXctT2JqZWN0IFRleHQuVVRGOEVuY29kaW5nKCRmYWxzZSwgJHRydWUpKS5HZXRTdHJpbmcoJGIpIH0gY2F0Y2ggeyBbVGV4dC5FbmNvZGluZ106OkdldEVuY29kaW5nKFtHbG9iYWxpemF0aW9uLkN1bHR1cmVJbmZvXTo6Q3VycmVudEN1bHR1cmUuVGV4dEluZm8uT0VNQ29kZVBhZ2UpLkdldFN0cmluZygkYikgfQogICAgICAgICAgJHR4dCA9ICRzIC1zcGxpdCAiYHI/YG4iIH0gY2F0Y2gge30KICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkamIuQXJxIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAkc2NyaXB0Ok9wY0NhY2hlID0gUmVhZC1Kb2dhck9wY29lcyAkdHh0OyAkc2NyaXB0Ok9wY1Byb250byA9ICR0cnVlOyAkdHJ1ZQp9CmZ1bmN0aW9uIEdldC1PcGNvZXNLaXQgewogICAgaWYgKCRMLlRpcG8gLW5lICdraXQnIC1vciAtbm90ICRMLlRlbU9wY29lcykgeyByZXR1cm4gJG51bGwgfQogICAgaWYgKCRlbnY6TEFVTkNIRVJfT1BDT0VTX0ZJTkdJRE8pIHsgcmV0dXJuIChDb252ZXJ0RnJvbS1Kb2dhck9wY29lcyAoJGVudjpMQVVOQ0hFUl9PUENPRVNfRklOR0lETyB8IENvbnZlcnRGcm9tLUpzb24pKSB9CiAgICBpZiAoJHNjcmlwdDpPcGNQcm9udG8pIHsgcmV0dXJuICRzY3JpcHQ6T3BjQ2FjaGUgfQogICAgaWYgKCRzY3JpcHQ6TmFKYW5lbGEpIHsgW3ZvaWRdKFJlY2VpdmUtT3Bjb2VzS2l0KTsgaWYgKCRzY3JpcHQ6T3BjUHJvbnRvKSB7IHJldHVybiAkc2NyaXB0Ok9wY0NhY2hlIH07IFJlcXVlc3QtT3Bjb2VzS2l0OyByZXR1cm4gJG51bGwgfQogICAgIyBmb3JhIGRhIGphbmVsYSAoLVNpbXVsYXIpOiBwZXJndW50YSBkaXJldG8sIHVtYSB2ZXoKICAgICRzID0gQCgpOyB0cnkgeyAkcyA9IEludm9rZS1Xb3JrZXJVdGY4IEAoJy1Kb2dhck9wY29lcycpIH0gY2F0Y2gge30KICAgICRzY3JpcHQ6T3BjQ2FjaGUgPSBSZWFkLUpvZ2FyT3Bjb2VzICRzOyAkc2NyaXB0Ok9wY1Byb250byA9ICR0cnVlOyAkc2NyaXB0Ok9wY0NhY2hlCn0KIyAtLS0tIGF0dWFsaXphw6fDo28gZG8ga2l0IGFvIGFicmlyIChraXQgMjE7IGNvbnRyYXRvIGRhIHNlc3PDo28gZG8ga2l0KTogIndvcmtlci5wczEgLUF0dWFsaXphciB2ZXJpZmljYXJ8YXBsaWNhciIuCiMgQXMgZHVhcyBpbXByaW1lbSAxIGxpbmhhIEpTT04ge2luc3RhbGFkYSwgZGlzcG9uaXZlbCwgaGFfbm92YSwgbWVkaW5kbywgYWdlbnRlLCByZXN1bHRhZG8sIGVycm99LgojICAgdmVyaWZpY2FyLnJlc3VsdGFkbzogYXR1YWxpemFkbyB8IGhhX25vdmEgfCBuYW9fdmVyaWZpY2FkbyAoc2VtIHJlZGUvc2Vydmlkb3I7IH41IHMgZGUgcmVkZSwgfjcgcyBjb20gbyBQb3dlclNoZWxsKS4KIyAgIGFwbGljYXIucmVzdWx0YWRvOiAgIGFwbGljYWRhIChzY3JpcHRzIG5vdm9zIGUgbGF1bmNoZXIucHMxLy5jbWQgcmVncmF2YWRvczogcmVhYnJpcikgfCBhZGlhZGEgKG1lZGnDp8OjbyBlbSBjdXJzbykgfAojICAgICAgICAgICAgICAgICAgICAgICAgcGVsb19hZ2VudGUgKGEgZmlsYSBlc3TDoSBsaWdhZGEgZSBvIGFnZW50ZSBhcGxpY2EgZW50cmUgdGFyZWZhcykgfCByZWN1c2FkYSAoYXNzaW5hdHVyYS9oYXNoKSB8CiMgICAgICAgICAgICAgICAgICAgICAgICBhdHVhbGl6YWRvIHwgbmFvX3ZlcmlmaWNhZG8uCiMgQXF1aSB0dWRvIGVtIHNlZ3VuZG8gcGxhbm8sIGNvbSB0ZXRvIGRlICRUZXRvVmVyaWZpY2FyIHMuIFRyb2NhciBvIGxhdW5jaGVyLnBzMSBjb20gZWxlIGFiZXJ0byBuw6NvIGVzdHJhZ2EgZXN0YSBqYW5lbGEKIyAobyBQb3dlclNoZWxsIGrDoSBsZXUgbyBzY3JpcHQpOyBkZXBvaXMgcmVhYnJlIHBlbG8gbGF1bmNoZXIuY21kLiAkZW52OkxBVU5DSEVSX0FUVUFMSVpBUl9GSU5HSURPIChKU09OKSBzw7MgcGFyYSB0ZXN0ZXMuCiRUZXRvVmVyaWZpY2FyID0gMTIKJEFycUF0dWFsaXphZG8gPSBKb2luLVBhdGggJGVudjpURU1QICdsYXVuY2hlci1raXQtYXR1YWxpemFkby5qc29uJyAgICMgYSBqYW5lbGEgcmVhYmVydGEgbW9zdHJhICJhdHVhbGl6YWRvIGFnb3JhIGRlIE4gcGFyYSBNIgpmdW5jdGlvbiBSZWFkLUxpbmhhSnNvbihbc3RyaW5nW11dJGxpbmhhcykgewogICAgJGogPSBAKCRsaW5oYXMpIHwgV2hlcmUtT2JqZWN0IHsgIiRfIi5UcmltU3RhcnQoKS5TdGFydHNXaXRoKCd7JykgfSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMQogICAgaWYgKCRqKSB7IHRyeSB7IHJldHVybiAoJGogfCBDb252ZXJ0RnJvbS1Kc29uKSB9IGNhdGNoIHt9IH0KICAgICRudWxsCn0KZnVuY3Rpb24gUmVhZC1TYWlkYVByb2Nlc3NvKFtzdHJpbmddJGFycSkgeyAgICMgc3Rkb3V0IHJlZGlyZWNpb25hZG8gZGUgdW0gcG93ZXJzaGVsbCBmaWxobzogVVRGLTgsIHNlbsOjbyBPRU0KICAgIHRyeSB7ICRiID0gW0lPLkZpbGVdOjpSZWFkQWxsQnl0ZXMoJGFycSkKICAgICAgICAgICRzID0gdHJ5IHsgKE5ldy1PYmplY3QgVGV4dC5VVEY4RW5jb2RpbmcoJGZhbHNlLCAkdHJ1ZSkpLkdldFN0cmluZygkYikgfSBjYXRjaCB7IFtUZXh0LkVuY29kaW5nXTo6R2V0RW5jb2RpbmcoW0dsb2JhbGl6YXRpb24uQ3VsdHVyZUluZm9dOjpDdXJyZW50Q3VsdHVyZS5UZXh0SW5mby5PRU1Db2RlUGFnZSkuR2V0U3RyaW5nKCRiKSB9CiAgICAgICAgICByZXR1cm4gQCgkcyAtc3BsaXQgImByP2BuIikgfSBjYXRjaCB7IHJldHVybiBAKCkgfQp9CmZ1bmN0aW9uIFN0YXJ0LVByb2NXb3JrZXIoW3N0cmluZ1tdXSRhcmdzVywgW3N0cmluZ10kbm9tZSkgewogICAgJGYgPSBKb2luLVBhdGggJGVudjpURU1QICJsYXVuY2hlci0kbm9tZS0kUElELnR4dCI7IFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZiAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgJHAgPSBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1XaW5kb3dTdHlsZSBIaWRkZW4gLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiAtUmVkaXJlY3RTdGFuZGFyZE91dHB1dCAkZiAtUGFzc1RocnUgLUVycm9yQWN0aW9uIFN0b3AgLUFyZ3VtZW50TGlzdCAoQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiQoJEwuV29ya2VyKWAiIikgKyAkYXJnc1cpCiAgICB0cnkgeyBbdm9pZF0kcC5IYW5kbGUgfSBjYXRjaCB7fQogICAgW3BzY3VzdG9tb2JqZWN0XUB7IFByb2MgPSAkcDsgQXJxID0gJGY7IEluaWNpbyA9IEdldC1EYXRlIH0KfQojIEVzdGFkbzogJycgKHNlbSByZWN1cnNvKSB8IHZlcmlmaWNhbmRvIHwgYXR1YWxpemFkbyB8IGRpc3Bvbml2ZWwtb2N1cGFkbyB8IGF0dWFsaXphbmRvIHwgcmVhYnJpbmRvIHwgZmFsaG91CmZ1bmN0aW9uIFJlcXVlc3QtQXR1YWxpemFjYW8gewogICAgaWYgKCRMLlRpcG8gLW5lICdraXQnIC1vciAtbm90ICRMLlRlbUF0dWFsaXphcikgeyByZXR1cm4gfQogICAgaWYgKCRlbnY6TEFVTkNIRVJfQVRVQUxJWkFSX0ZJTkdJRE8pIHsgJHNjcmlwdDpBdHVJbmZvID0gJGVudjpMQVVOQ0hFUl9BVFVBTElaQVJfRklOR0lETyB8IENvbnZlcnRGcm9tLUpzb247IFNldC1EZWNpc2FvQXR1YWxpemFjYW87IHJldHVybiB9CiAgICB0cnkgeyAkc2NyaXB0OkF0dUpvYiA9IFN0YXJ0LVByb2NXb3JrZXIgQCgnLUF0dWFsaXphcicsICd2ZXJpZmljYXInKSAnYXR1YWxpemFyJzsgJHNjcmlwdDpBdHVFc3RhZG8gPSAndmVyaWZpY2FuZG8nIH0KICAgIGNhdGNoIHsgJHNjcmlwdDpBdHVFc3RhZG8gPSAnZmFsaG91JzsgJHNjcmlwdDpBdHVFcnJvID0gIm7Do28gY29uc2VndWkgcGVyZ3VudGFyIGFvIGtpdDogJCgkXy5FeGNlcHRpb24uTWVzc2FnZSkiIH0KfQpmdW5jdGlvbiBTZXQtRGVjaXNhb0F0dWFsaXphY2FvIHsKICAgICRpID0gJHNjcmlwdDpBdHVJbmZvCiAgICBpZiAoLW5vdCAkaSkgeyAkc2NyaXB0OkF0dUVzdGFkbyA9ICdmYWxob3UnOyBpZiAoLW5vdCAkc2NyaXB0OkF0dUVycm8pIHsgJHNjcmlwdDpBdHVFcnJvID0gJ28ga2l0IG7Do28gcmVzcG9uZGV1JyB9OyByZXR1cm4gfQogICAgc3dpdGNoIChbc3RyaW5nXSRpLnJlc3VsdGFkbykgewogICAgICAgICdhdHVhbGl6YWRvJyB7ICRzY3JpcHQ6QXR1RXN0YWRvID0gJ2F0dWFsaXphZG8nIH0KICAgICAgICAnaGFfbm92YScgICAgeyBpZiAoJGkubWVkaW5kbykgeyAkc2NyaXB0OkF0dUVzdGFkbyA9ICdhdmlzbyc7ICRzY3JpcHQ6QXR1RXJybyA9ICdow6EgbWVkacOnw6NvIGVtIGN1cnNvOiBvIGtpdCBhdHVhbGl6YSBxdWFuZG8gZWxhIHRlcm1pbmFyJyB9IGVsc2UgeyAkc2NyaXB0OkF0dUVzdGFkbyA9ICdhdHVhbGl6YXInIH0gfSAgICMgYSBqYW5lbGEgY29tZcOnYSBvIGFwbGljYXIKICAgICAgICBkZWZhdWx0ICAgICAgeyAkc2NyaXB0OkF0dUVzdGFkbyA9ICdmYWxob3UnOyAkc2NyaXB0OkF0dUVycm8gPSAkKGlmICgkaS5lcnJvKSB7IFtzdHJpbmddJGkuZXJybyB9IGVsc2UgeyAicmVzcG9zdGEgaW5lc3BlcmFkYSBkbyBraXQgKCQoJGkucmVzdWx0YWRvKSkiIH0pIH0KICAgIH0KfQojIFJlc3VsdGFkbyBkbyBhcGxpY2FyIChwZWxvIEpTT047IG8gY8OzZGlnbyBkZSBzYcOtZGEgbsOjbyBpbXBvcnRhKS4KZnVuY3Rpb24gU2V0LVJlc3VsdGFkb0FwbGljYXIoJGkpIHsKICAgIGlmICgkaSkgeyAkc2NyaXB0OkF0dUluZm8gPSAkaSB9CiAgICBzd2l0Y2ggKFtzdHJpbmddJGkucmVzdWx0YWRvKSB7CiAgICAgICAgJ2FwbGljYWRhJyAgICB7ICRzY3JpcHQ6QXR1RXN0YWRvID0gJ3JlYWJyaW5kbycKICAgICAgICAgICAgICAgICAgICAgICAgdHJ5IHsgKFtwc2N1c3RvbW9iamVjdF1AeyBkZSA9IFtzdHJpbmddJHNjcmlwdDpBdHVEZTsgcGFyYSA9IFtzdHJpbmddJGkuaW5zdGFsYWRhOyBxdWFuZG8gPSAoR2V0LURhdGUgLUZvcm1hdCBzKSB9IHwgQ29udmVydFRvLUpzb24gLUNvbXByZXNzKSB8IFNldC1Db250ZW50IC1MaXRlcmFsUGF0aCAkQXJxQXR1YWxpemFkbyAtRW5jb2RpbmcgVVRGOCB9IGNhdGNoIHt9IH0KICAgICAgICAnYWRpYWRhJyAgICAgIHsgJHNjcmlwdDpBdHVFc3RhZG8gPSAnYXZpc28nOyAkc2NyaXB0OkF0dUVycm8gPSAkKGlmICgkaS5lcnJvKSB7IFtzdHJpbmddJGkuZXJybyB9IGVsc2UgeyAnaMOhIG1lZGnDp8OjbyBlbSBjdXJzbzogbyBraXQgYXR1YWxpemEgcXVhbmRvIGVsYSB0ZXJtaW5hcicgfSkgfQogICAgICAgICdwZWxvX2FnZW50ZScgeyAkc2NyaXB0OkF0dUVzdGFkbyA9ICdhdmlzbyc7ICRzY3JpcHQ6QXR1RXJybyA9ICQoaWYgKCRpLmVycm8pIHsgW3N0cmluZ10kaS5lcnJvIH0gZWxzZSB7ICdhIGZpbGEgZGUgdGVzdGVzIGVzdMOhIGxpZ2FkYTogbyBhZ2VudGUgYXR1YWxpemEgbyBraXQgZW50cmUgYXMgdGFyZWZhcycgfSkgfQogICAgICAgICdhdHVhbGl6YWRvJyAgeyAkc2NyaXB0OkF0dUVzdGFkbyA9ICdhdHVhbGl6YWRvJyB9CiAgICAgICAgJ3JlY3VzYWRhJyAgICB7ICRzY3JpcHQ6QXR1RXN0YWRvID0gJ2ZhbGhvdSc7ICRzY3JpcHQ6QXR1RXJybyA9ICJhdHVhbGl6YcOnw6NvIHJlY3VzYWRhOiAkKFtzdHJpbmddJGkuZXJybykiIH0KICAgICAgICBkZWZhdWx0ICAgICAgIHsgJHNjcmlwdDpBdHVFc3RhZG8gPSAnZmFsaG91JzsgJHNjcmlwdDpBdHVFcnJvID0gJChpZiAoJGkgLWFuZCAkaS5lcnJvKSB7IFtzdHJpbmddJGkuZXJybyB9IGVsc2VpZiAoJHNjcmlwdDpBdHVFcnJvKSB7ICRzY3JpcHQ6QXR1RXJybyB9IGVsc2UgeyAnYSBhdHVhbGl6YcOnw6NvIG7Do28gcmVzcG9uZGV1JyB9KSB9CiAgICB9Cn0KZnVuY3Rpb24gU3RhcnQtQXBsaWNhckF0dWFsaXphY2FvIHsKICAgIGlmICgkc2NyaXB0OkF0dUVzdGFkbyAtbmUgJ2F0dWFsaXphcicpIHsgcmV0dXJuIH0KICAgICRzY3JpcHQ6QXR1RGUgPSBpZiAoJHNjcmlwdDpBdHVJbmZvLmluc3RhbGFkYSkgeyAkc2NyaXB0OkF0dUluZm8uaW5zdGFsYWRhIH0gZWxzZSB7ICRMLlZlcnNhbyB9CiAgICBpZiAoJGVudjpMQVVOQ0hFUl9BVFVBTElaQVJfRklOR0lETyAtYW5kIC1ub3QgJGVudjpMQVVOQ0hFUl9BVFVBTElaQVJfQVBMSUNBKSB7ICRzY3JpcHQ6QXR1RXN0YWRvID0gJ2F0dWFsaXphbmRvJzsgcmV0dXJuIH0gICAjIHRlc3RlOiBuw6NvIGFwbGljYQogICAgdHJ5IHsgJHNjcmlwdDpBcGxKb2IgPSBTdGFydC1Qcm9jV29ya2VyIEAoJy1BdHVhbGl6YXInLCAnYXBsaWNhcicpICdhcGxpY2FyJzsgJHNjcmlwdDpBdHVFc3RhZG8gPSAnYXR1YWxpemFuZG8nIH0KICAgIGNhdGNoIHsgJHNjcmlwdDpBdHVFc3RhZG8gPSAnZmFsaG91JzsgJHNjcmlwdDpBdHVFcnJvID0gIm7Do28gY29uc2VndWkgYXR1YWxpemFyOiAkKCRfLkV4Y2VwdGlvbi5NZXNzYWdlKSIgfQp9CiMgQ2hhbWFkbyBwZWxvIHJlbMOzZ2lvLiBEZXZvbHZlICR0cnVlIHF1YW5kbyBvIGVzdGFkbyBtdWRvdSAoYSBqYW5lbGEgc2UgcmVkZXNlbmhhKS4KZnVuY3Rpb24gUmVjZWl2ZS1BdHVhbGl6YWNhbyB7CiAgICAkamIgPSAkc2NyaXB0OkF0dUpvYgogICAgaWYgKCRqYikgewogICAgICAgIGlmICgtbm90ICRqYi5Qcm9jLkhhc0V4aXRlZCAtYW5kICgoR2V0LURhdGUpIC0gJGpiLkluaWNpbykuVG90YWxTZWNvbmRzIC1sdCAkVGV0b1ZlcmlmaWNhcikgeyByZXR1cm4gJGZhbHNlIH0KICAgICAgICAkc2NyaXB0OkF0dUpvYiA9ICRudWxsCiAgICAgICAgaWYgKC1ub3QgJGpiLlByb2MuSGFzRXhpdGVkKSB7ICYgdGFza2tpbGwuZXhlIC9QSUQgJGpiLlByb2MuSWQgL1QgL0YgMj4mMSB8IE91dC1OdWxsOyAkc2NyaXB0OkF0dUluZm8gPSAkbnVsbDsgJHNjcmlwdDpBdHVFcnJvID0gInNlbSByZXNwb3N0YSBlbSAkVGV0b1ZlcmlmaWNhciBzIiB9CiAgICAgICAgZWxzZSB7ICRzY3JpcHQ6QXR1SW5mbyA9IFJlYWQtTGluaGFKc29uIChSZWFkLVNhaWRhUHJvY2Vzc28gJGpiLkFycSkgfQogICAgICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkamIuQXJxIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgU2V0LURlY2lzYW9BdHVhbGl6YWNhbzsgU3RhcnQtQXBsaWNhckF0dWFsaXphY2FvOyByZXR1cm4gJHRydWUKICAgIH0KICAgICRhcCA9ICRzY3JpcHQ6QXBsSm9iCiAgICBpZiAoJGFwIC1hbmQgJGFwLlByb2MuSGFzRXhpdGVkKSB7CiAgICAgICAgJHNjcmlwdDpBcGxKb2IgPSAkbnVsbDsgJHNhaSA9IFJlYWQtU2FpZGFQcm9jZXNzbyAkYXAuQXJxOyBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJGFwLkFycSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgICAgICRqaSA9IFJlYWQtTGluaGFKc29uICRzYWkKICAgICAgICBpZiAoLW5vdCAkamkpIHsgJHNjcmlwdDpBdHVFcnJvID0gImEgYXR1YWxpemHDp8OjbyBuw6NvIHJlc3BvbmRldTogJChAKCRzYWkgfCBXaGVyZS1PYmplY3QgeyAkXy5UcmltKCkgfSkgfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDEpIiB9CiAgICAgICAgU2V0LVJlc3VsdGFkb0FwbGljYXIgJGppCiAgICAgICAgcmV0dXJuICR0cnVlCiAgICB9CiAgICAkZmFsc2UKfQpmdW5jdGlvbiBHZXQtVGV4dG9BdHVhbGl6YWNhbyB7CiAgICAkaSA9ICRzY3JpcHQ6QXR1SW5mbzsgJHYgPSBpZiAoJGkgLWFuZCAkaS5pbnN0YWxhZGEpIHsgJGkuaW5zdGFsYWRhIH0gZWxzZSB7ICRMLlZlcnNhbyB9OyAkbiA9IGlmICgkaSkgeyAkaS5kaXNwb25pdmVsIH0gZWxzZSB7ICcnIH0KICAgIGlmICgkc2NyaXB0OkF0dUFnb3JhIC1hbmQgJHNjcmlwdDpBdHVFc3RhZG8gLWluICcnLCAndmVyaWZpY2FuZG8nLCAnYXR1YWxpemFkbycpIHsgcmV0dXJuICJLaXQgdmVyc8OjbyAkdiDigJQgYXR1YWxpemFkbyBhZ29yYSBkZSAkKCRzY3JpcHQ6QXR1QWdvcmEuZGUpIHBhcmEgJCgkc2NyaXB0OkF0dUFnb3JhLnBhcmEpIiB9CiAgICBzd2l0Y2ggKCRzY3JpcHQ6QXR1RXN0YWRvKSB7CiAgICAgICAgJ3ZlcmlmaWNhbmRvJyB7ICJLaXQgdmVyc8OjbyAkdiDigJQgcHJvY3VyYW5kbyBhdHVhbGl6YcOnw6NvLi4uIiB9CiAgICAgICAgJ2F0dWFsaXphZG8nICB7ICJLaXQgdmVyc8OjbyAkdiDigJQgYXR1YWxpemFkbyIgfQogICAgICAgICdhdHVhbGl6YXInICAgeyAiS2l0IHZlcnPDo28gJHYg4oCUIGF0dWFsaXphbmRvIHBhcmEgJG4uLi4iIH0KICAgICAgICAnYXR1YWxpemFuZG8nIHsgIkF0dWFsaXphbmRvIG8ga2l0IGRlICR2IHBhcmEgJG4uLi4gKGEgamFuZWxhIHJlYWJyZSBzb3ppbmhhKSIgfQogICAgICAgICdyZWFicmluZG8nICAgeyAiS2l0IGF0dWFsaXphZG8gcGFyYSAkKGlmICgkaS5pbnN0YWxhZGEpIHskaS5pbnN0YWxhZGF9IGVsc2UgeyRufSk6IHJlYWJyaW5kby4uLiIgfQogICAgICAgICdhdmlzbycgICAgICAgeyAiS2l0IHZlcnPDo28gJHYkKGlmICgkbiAtYW5kICIkbiIgLW5lICIkdiIpIHsiICh2ZXJzw6NvICRuIGRpc3BvbsOtdmVsKSJ9KSDigJQgJCgkc2NyaXB0OkF0dUVycm8pIiB9CiAgICAgICAgJ2ZhbGhvdScgICAgICB7ICJLaXQgdmVyc8OjbyAkdiDigJQgJChpZiAoJHNjcmlwdDpBdHVFcnJvIC1saWtlICduw6NvIGRldSonIC1vciAkc2NyaXB0OkF0dUVycm8gLWxpa2UgJ2F0dWFsaXphw6fDo28gcmVjdXNhZGEqJykgeyRzY3JpcHQ6QXR1RXJyb30gZWxzZSB7Im7Do28gdmVyaWZpY2FkbyAoJCgkc2NyaXB0OkF0dUVycm8pKSJ9KSIgfQogICAgICAgIGRlZmF1bHQgICAgICAgeyAiS2l0IGRlIHRlc3RlcyBkbyBwcm9qZXRvJChpZiAoJEwuVmVyc2FvKSB7IiwgdmVyc8OjbyAkKCRMLlZlcnNhbykifSkiIH0KICAgIH0KfQojIEphbmVsYSByZWFiZXJ0YSBsb2dvIGRlcG9pcyBkZSB1bSAiYXBsaWNhZGEiOiBtb3N0cmEgImF0dWFsaXphZG8gYWdvcmEgZGUgTiBwYXJhIE0iIChtYXJjYWRvciBkZSBhdMOpIDUgbWluKS4KZnVuY3Rpb24gUmVhZC1BdHVhbGl6YWRvQWdvcmEgewogICAgdHJ5IHsgaWYgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJEFycUF0dWFsaXphZG8pIHsKICAgICAgICAkbSA9IEdldC1Db250ZW50IC1MaXRlcmFsUGF0aCAkQXJxQXR1YWxpemFkbyAtUmF3IC1FbmNvZGluZyBVVEY4IHwgQ29udmVydEZyb20tSnNvbjsgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICRBcnFBdHVhbGl6YWRvIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgaWYgKCgoR2V0LURhdGUpIC0gW2RhdGV0aW1lXSRtLnF1YW5kbykuVG90YWxNaW51dGVzIC1sdCA1KSB7IHJldHVybiAkbSB9IH0gfSBjYXRjaCB7fQogICAgJG51bGwKfQojIFJlYWJyZSBwZWxvIC5jbWQgZG8ga2l0IChxdWUgbyBhcGxpY2FyIHRhbWLDqW0gcmVncmF2b3UpIGUgZmVjaGEgZXN0YSBqYW5lbGEuCmZ1bmN0aW9uIFJlc3RhcnQtTGF1bmNoZXIgewogICAgJGNtZCA9IEpvaW4tUGF0aCAkUGFzdGEgJ2xhdW5jaGVyLmNtZCcKICAgIGlmIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRjbWQpIHsgU3RhcnQtUHJvY2VzcyAtRmlsZVBhdGggJGNtZCAtV29ya2luZ0RpcmVjdG9yeSAkUGFzdGEgfCBPdXQtTnVsbCB9CiAgICBlbHNlIHsgU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtV2luZG93U3R5bGUgSGlkZGVuIC1Xb3JraW5nRGlyZWN0b3J5ICRQYXN0YSAtQXJndW1lbnRMaXN0IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkKEpvaW4tUGF0aCAkUGFzdGEgJ2xhdW5jaGVyLnBzMScpYCIiKSB8IE91dC1OdWxsIH0KfQoKIyBBcyBvcMOnw7VlcyBxdWUgdsOjbyBhbyAid29ya2VyLnBzMSAtSm9nYXIiIChsaXN0YSBmZWNoYWRhOyBvIGtpdCB2YWxpZGEgZGUgbm92bykuCmZ1bmN0aW9uIEdldC1BcmdzT3Bjb2VzS2l0KCRvKSB7CiAgICAkayA9IEdldC1PcGNvZXNLaXQ7ICRmZyA9IGlmICgkby5GRyAtZXEgJzEnIC1hbmQgJGsgLWFuZCAkay5mZ21vZG8gLW5lICdvZmYnKSB7ICRrLmZnbW9kbyB9IGVsc2UgeyAnb2ZmJyB9CiAgICBAKCctUGVyZmlsJywgJG8uQ29uc29sZSwgJy1SVCcsICRvLlJULCAnLVVwc2NhbGluZycsICRvLlVwc2NhbGluZywgJy1GRycsICRmZywgJy1GR0RlYnVnJywgJG8uRkdEZWJ1ZywgJy1Tb20nLCAkby5Tb20sICctTW5rJywgJG8uTW5rKQp9CiMgVGlwbyBkZSBtw61kaWEgZG8gZGlzY28gZGUgdW1hIHBhc3RhOiAnSEREJyB8ICdTU0QnIHwgJycgKG5hIGTDunZpZGEsICcnIOKAlCBlIGHDrSBuw6NvIHNlIGF2aXNhIG5hZGEpLgpmdW5jdGlvbiBHZXQtVGlwb0Rpc2NvKFtzdHJpbmddJHBhc3RhKSB7CiAgICBpZiAoLW5vdCAkcGFzdGEpIHsgcmV0dXJuICcnIH0KICAgIHRyeSB7ICRsZXRyYSA9IChbSU8uUGF0aF06OkdldFBhdGhSb290KFtJTy5QYXRoXTo6R2V0RnVsbFBhdGgoJHBhc3RhKSkpLlN1YnN0cmluZygwLCAxKSB9IGNhdGNoIHsgcmV0dXJuICcnIH0KICAgIGlmICgtbm90ICRzY3JpcHQ6RGlzY29DYWNoZSkgeyAkc2NyaXB0OkRpc2NvQ2FjaGUgPSBAe30gfQogICAgaWYgKCRzY3JpcHQ6RGlzY29DYWNoZS5Db250YWluc0tleSgkbGV0cmEpKSB7IHJldHVybiAkc2NyaXB0OkRpc2NvQ2FjaGVbJGxldHJhXSB9CiAgICAkdCA9ICcnCiAgICB0cnkgewogICAgICAgICRuID0gKEdldC1QYXJ0aXRpb24gLURyaXZlTGV0dGVyICRsZXRyYSAtRXJyb3JBY3Rpb24gU3RvcCkuRGlza051bWJlcgogICAgICAgICRtID0gW3N0cmluZ10oR2V0LVBoeXNpY2FsRGlzayAtRXJyb3JBY3Rpb24gU3RvcCB8IFdoZXJlLU9iamVjdCB7IFtzdHJpbmddJF8uRGV2aWNlSWQgLWVxIFtzdHJpbmddJG4gfSB8IFNlbGVjdC1PYmplY3QgLUZpcnN0IDEpLk1lZGlhVHlwZQogICAgICAgIGlmICgkbSAtZXEgJ0hERCcpIHsgJHQgPSAnSEREJyB9IGVsc2VpZiAoJG0gLWVxICdTU0QnKSB7ICR0ID0gJ1NTRCcgfQogICAgfSBjYXRjaCB7fQogICAgJHNjcmlwdDpEaXNjb0NhY2hlWyRsZXRyYV0gPSAkdDsgJHQKfQojIEF2aXNvIChuw6NvIGJsb3F1ZWlhKSBxdWFuZG8gbyBjYWNoZSBkbyBqb2dvIC8gYSBwYXN0YSBkZSB0cmFiYWxobyBkbyBraXQgZXN0w6EgbnVtIGRpc2NvIG1lY8Oibmljby4KZnVuY3Rpb24gR2V0LUF2aXNvSGRkIHsKICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyAgICMgbm8ga2l0LCBxdWVtIGRldGVjdGEgbyBkaXNjbyBkYSBwYXN0YSBkZSB0cmFiYWxobyDDqSBvIHdvcmtlciAoY2FtcG8gZGlzY28gZG8gLUpvZ2FyT3Bjb2VzKQogICAgICAgICRrID0gR2V0LU9wY29lc0tpdDsgaWYgKCRrIC1hbmQgJGsuZGlzY28gLWFuZCAkay5kaXNjby5oZGQpIHsgcmV0dXJuICJBdGVuw6fDo286ICQoaWYgKCRrLmRpc2NvLmF2aXNvKSB7JGsuZGlzY28uYXZpc299IGVsc2UgeydhIHBhc3RhIGRlIHRyYWJhbGhvIGRvIGtpdCBlc3TDoSBudW0gSEQ6IG8gam9nbyBjYXJyZWdhIG1haXMgZGV2YWdhcjsgcHJlZmlyYSB1bSBTU0QnfSkuIiAtcmVwbGFjZSAnXC5cLiQnLCAnLicgfQogICAgICAgIHJldHVybiAnJwogICAgfQogICAgJHAgPSAkTC5DYWNoZURpcgogICAgaWYgKChHZXQtVGlwb0Rpc2NvICRwKSAtbmUgJ0hERCcpIHsgcmV0dXJuICcnIH0KICAgICJBdGVuw6fDo286ICQoaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7J2EgcGFzdGEgZGUgdHJhYmFsaG8gZG8ga2l0J30gZWxzZSB7J28gY2FjaGUgZG8gam9nbyd9KSAoJHApIGVzdMOhIG51bSBIRCAoZGlzY28gbWVjw6JuaWNvKTogbyBqb2dvIGNhcnJlZ2EgYmVtIG1haXMgZGV2YWdhciBlIHRyYXZhIG1haXMuIFNlIHB1ZGVyLCB1c2UgdW0gU1NELiIKfQojIEtpdCBjb20gb3DDp8O1ZXM6IGEgYWJhIEpvZ2FyIMOpIGEgbWVzbWEgZG8gUEMgbG9jYWwsIGhhYmlsaXRhZGEgcGVsbyBxdWUgbyB3b3JrZXIgYWNlaXRhLgpmdW5jdGlvbiBUZXN0LUtpdE9wY29lcyB7IFtib29sXSgkTC5UaXBvIC1lcSAna2l0JyAtYW5kICRMLlRlbU9wY29lcyAtYW5kIChHZXQtT3Bjb2VzS2l0KSkgfQpmdW5jdGlvbiBHZXQtU3Vwb3J0ZSB7CiAgICAkcCA9ICRzY3JpcHQ6UGxhY2E7ICRkID0gJHNjcmlwdDpEbHNzCiAgICAkcyA9IFtvcmRlcmVkXUB7IERsc3MgPSAkdHJ1ZTsgRGxzc1BvcnF1ZSA9ICcnOyBGZyA9ICR0cnVlOyBGZ1BvcnF1ZSA9ICcnOyBGZ1RpcG8gPSAnJyB9CiAgICBpZiAoVGVzdC1LaXRPcGNvZXMpIHsKICAgICAgICAkayA9IEdldC1PcGNvZXNLaXQ7ICR1cCA9IEAoJGsuYWNlaXRhLnVwc2NhbGluZykKICAgICAgICAkcy5EbHNzID0gW2Jvb2xdKCR1cCB8IFdoZXJlLU9iamVjdCB7ICRfIC1pbiAncXVhbGl0eScsICdiYWxhbmNlZCcsICdwZXJmb3JtYW5jZScgfSk7IGlmICgtbm90ICRzLkRsc3MpIHsgJHMuRGxzc1BvcnF1ZSA9ICQoaWYgKCRrLnBvcnF1ZS5kbHNzKSB7IFtzdHJpbmddJGsucG9ycXVlLmRsc3MgfSBlbHNlIHsgJ2VzdGEgdmVyc8OjbyBvdSBlc3RhIHBsYWNhIG7Do28gdGVtIERMU1MnIH0pIH0KICAgICAgICAkcy5GZyA9IFtib29sXSRrLmFjZWl0YS5mZzsgaWYgKC1ub3QgJHMuRmcpIHsgJHMuRmdQb3JxdWUgPSAkKGlmICgkay5wb3JxdWUuZmcpIHsgW3N0cmluZ10kay5wb3JxdWUuZmcgfSBlbHNlIHsgJ27Do28gZGlzcG9uw612ZWwgbmVzdGUgUEMnIH0pIH0gZWxzZSB7ICRzLkZnVGlwbyA9IFtzdHJpbmddJGsuZmd0aXBvIH0KICAgICAgICByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRzCiAgICB9CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpICAgICAgICAgICB7ICRzLkRsc3MgPSAkZmFsc2U7ICRzLkRsc3NQb3JxdWUgPSAnbm8ga2l0LCBxdWVtIGVzY29saGUgw6kgcXVlbSBvcmdhbml6YSBvcyB0ZXN0ZXMnIH0KICAgIGVsc2VpZiAoLW5vdCAkcC5SdHgpICAgICAgICAgICAgIHsgJHMuRGxzcyA9ICRmYWxzZTsgJHMuRGxzc1BvcnF1ZSA9ICdwcmVjaXNhIGRlIHBsYWNhIE5WSURJQSBSVFgnIH0KICAgIGVsc2VpZiAoLW5vdCAkZCAtYW5kIC1ub3QgJEwuRXhlVW5pY28pIHsgJHMuRGxzcyA9ICRmYWxzZTsgJHMuRGxzc1BvcnF1ZSA9ICdhIHZlcnPDo28gY29tIERMU1MgZGVzdGUgUEMgbsOjbyBmb2kgZW5jb250cmFkYScgfQogICAgZWxzZWlmICgtbm90IChUZXN0LVBhdGggKEpvaW4tUGF0aCAkTC5TdHJlYW1saW5lICdzbC5pbnRlcnBvc2VyLmRsbCcpKSkgeyAkcy5EbHNzID0gJGZhbHNlOyAkcy5EbHNzUG9ycXVlID0gJ2ZhbHRhbSBhcyBETExzIGRhIE5WSURJQTogYmFpeGUgbmEgYWJhIENvbXBvbmVudGVzIG9wY2lvbmFpcycgfQogICAgJGZzckV4ZSA9IFRlc3QtRXhlRnNyCiAgICAkdGVtRnNyID0gJGZzckV4ZSAtYW5kIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLkZpZGVsaXR5RlgpCiAgICBpZiAoLW5vdCAkcy5EbHNzKSB7ICRzLkZnID0gJGZhbHNlOyAkcy5GZ1BvcnF1ZSA9ICQoaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7ICRzLkRsc3NQb3JxdWUgfSBlbHNlIHsgJ3ByZWNpc2EgZG8gRExTUycgfSkgfQogICAgZWxzZWlmICgkcC5SdHg0MDUwIC1hbmQgJHAuSGFncyAtZXEgJzInKSB7ICRzLkZnVGlwbyA9ICdETFNTIEZyYW1lIEdlbmVyYXRpb24gKE5WSURJQSknIH0KICAgIGVsc2VpZiAoJHRlbUZzcikgewogICAgICAgICRzLkZnVGlwbyA9IGlmICgkcC5SdHg0MDUwIC1hbmQgJHAuSGFncyAtZXEgJycpIHsgJ0RMU1MgRnJhbWUgR2VuZXJhdGlvbiBzZSBvIFdpbmRvd3MgZGVpeGFyIChhZ2VuZGFtZW50byBkZSBHUFUgcG9yIGhhcmR3YXJlKTsgc2Vuw6NvIEZTUiAzIGRhIEFNRCcgfQogICAgICAgICAgICAgICAgICAgIGVsc2VpZiAoJHAuUnR4NDA1MCkgeyAnRlNSIDMgZGEgQU1EIChvIGRhIE5WSURJQSBwZWRlIG8gYWdlbmRhbWVudG8gZGUgR1BVIHBvciBoYXJkd2FyZSBsaWdhZG8gbm8gV2luZG93cyknIH0KICAgICAgICAgICAgICAgICAgICBlbHNlIHsgJ0ZTUiAzIGRhIEFNRCAobyBkYSBOVklESUEgc8OzIGV4aXN0ZSBuYXMgUlRYIDQwLzUwKScgfQogICAgfQogICAgZWxzZWlmICgtbm90ICRmc3JFeGUpIHsgJHMuRmcgPSAkZmFsc2U7ICRzLkZnUG9ycXVlID0gJChpZiAoJHAuUnR4NDA1MCkgeyAnbGlndWUgbyBhZ2VuZGFtZW50byBkZSBHUFUgcG9yIGhhcmR3YXJlIG5vIFdpbmRvd3MgKENvbmZpZ3VyYcOnw7VlcyA+IFRlbGEgPiBHcsOhZmljb3MpJyB9IGVsc2UgeyAnYSBkYSBOVklESUEgc8OzIGV4aXN0ZSBuYXMgUlRYIDQwLzUwIGUgZXN0YSB2ZXJzw6NvIGRvIGpvZ28gbsOjbyB0ZW0gYSBkYSBBTUQnIH0pIH0KICAgIGVsc2VpZiAoJHAuUnR4NDA1MCkgeyAkcy5GZyA9ICRmYWxzZTsgJHMuRmdQb3JxdWUgPSAnbGlndWUgbyBhZ2VuZGFtZW50byBkZSBHUFUgcG9yIGhhcmR3YXJlIG5vIFdpbmRvd3MgKENvbmZpZ3VyYcOnw7VlcyA+IFRlbGEgPiBHcsOhZmljb3MpLCBvdSBiYWl4ZSBvIEZpZGVsaXR5RlggZGEgQU1EIG5hIGFiYSBDb21wb25lbnRlcyBvcGNpb25haXMnIH0KICAgIGVsc2UgeyAkcy5GZyA9ICRmYWxzZTsgJHMuRmdQb3JxdWUgPSAnYSBkYSBOVklESUEgc8OzIGV4aXN0ZSBuYXMgUlRYIDQwLzUwOyBwYXJhIGEgZGEgQU1ELCBiYWl4ZSBvIEZpZGVsaXR5RlggbmEgYWJhIENvbXBvbmVudGVzIG9wY2lvbmFpcycgfQogICAgW3BzY3VzdG9tb2JqZWN0XSRzCn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBjb21wb25lbnRlcyBvcGNpb25haXMgKERMTHMgZG9zIGZhYnJpY2FudGVzKQojIE7Do28gdsOqbSBubyBraXQgbmVtIG5vIHJlcG9zaXTDs3JpbyAobGljZW7Dp2EgZG9zIGZhYnJpY2FudGVzKTogY2FkYSBQQyBiYWl4YSBhIHN1YSBjw7NwaWEsIHPDsyBwb3IgY2xpcXVlIGRhIHBlc3NvYSBlIGRlcG9pcwojIGRvIGFjZWl0ZSBkYSBsaWNlbsOnYS4gTyBkb3dubG9hZCDDqSBTRU1QUkUgbyBjYW1pbmhvIGZpeGFkbyAob3JpZ2VtIG9maWNpYWwsIHZlcnPDo28gZml4YSwgU0hBLTI1NiBkbyB6aXAgZSBkYXMgRExMcywKIyBBdXRoZW50aWNvZGUgZG8gZmFicmljYW50ZTsgc2UgYWxnbyBmYWxoYXIsIGFwYWdhKTogYmFpeGFyLXN0cmVhbWxpbmUvZmlkZWxpdHlmeC5wczEgbm8gUEMgbG9jYWwsICJ3b3JrZXIucHMxIC1CYWl4YXIiIG5vIGtpdC4KJFBhY290ZXMgPSBbb3JkZXJlZF1AewogICAgc3RyZWFtbGluZSA9IFtwc2N1c3RvbW9iamVjdF1AeyBJZCA9ICdzdHJlYW1saW5lJzsgQ3VydG8gPSAnRExTUyAoTlZJRElBIFN0cmVhbWxpbmUpJzsgRmFicmljYW50ZSA9ICdOVklESUEnCiAgICAgICAgTm9tZSA9ICdOVklESUEgU3RyZWFtbGluZSBTREsnOyBWZXJzYW8gPSAnMi4xNC4xNiAoRExTUyAzMTAuOS4xNiknOyBUYW1hbmhvID0gJzI2MyBNQiBwYXJhIGJhaXhhcjsgZmljYW0gOCBETExzICg2NyBNQiknCiAgICAgICAgT3JpZ2VtID0gJ2dpdGh1Yi5jb20vTlZJRElBLVJUWC9TdHJlYW1saW5lLCByZWxlYXNlIHYyLjE0LjE2IChjb250YSBvZmljaWFsIGRhIE5WSURJQSBubyBHaXRIdWIpJwogICAgICAgIExpY2VuY2EgPSAnTlZJRElBIFJUWCBTREtzIExpY2Vuc2UnOyBMaWNlbmNhVXJsID0gJ2h0dHBzOi8vZ2l0aHViLmNvbS9OVklESUEtUlRYL1N0cmVhbWxpbmUvYmxvYi92Mi4xNC4xNi9saWNlbnNlLnR4dCcKICAgICAgICBBc3NpbmFudGUgPSAnTlZJRElBIENvcnBvcmF0aW9uJzsgU2VydmUgPSAnTGliZXJhIG8gRExTUyAoUXVhbGlkYWRlLCBFcXVpbGlicmFkbywgRGVzZW1wZW5obykgZSBhIGdlcmHDp8OjbyBkZSBxdWFkcm9zIGRhIE5WSURJQSAoUlRYIDQwLzUwKS4nIH0KICAgIGZpZGVsaXR5ZnggPSBbcHNjdXN0b21vYmplY3RdQHsgSWQgPSAnZmlkZWxpdHlmeCc7IEN1cnRvID0gJ0ZTUiAzIChBTUQgRmlkZWxpdHlGWCknOyBGYWJyaWNhbnRlID0gJ0FNRCcKICAgICAgICBOb21lID0gJ0FNRCBGaWRlbGl0eUZYIFNESyc7IFZlcnNhbyA9ICcyLjQuMCc7IFRhbWFuaG8gPSAnMjggTUIgKDIgRExMcyknCiAgICAgICAgT3JpZ2VtID0gJ2dpdGh1Yi5jb20vR1BVT3Blbi1MaWJyYXJpZXNBbmRTREtzL0ZpZGVsaXR5RlgtU0RLLCB2ZXJzw6NvIHYyLjQuMCAoY29udGEgb2ZpY2lhbCBkYSBBTUQgbm8gR2l0SHViKScKICAgICAgICBMaWNlbmNhID0gJ2xpY2Vuw6dhIGRvIEFNRCBGaWRlbGl0eUZYIFNESyc7IExpY2VuY2FVcmwgPSAnaHR0cHM6Ly9naXRodWIuY29tL0dQVU9wZW4tTGlicmFyaWVzQW5kU0RLcy9GaWRlbGl0eUZYLVNESy9ibG9iL3YyLjQuMC9LaXRzL0ZpZGVsaXR5RlgvZG9jcy9saWNlbnNlLm1kJwogICAgICAgIEFzc2luYW50ZSA9ICdBZHZhbmNlZCBNaWNybyBEZXZpY2VzJzsgU2VydmUgPSAnR2VyYcOnw6NvIGRlIHF1YWRyb3MgRlNSIDMgbmFzIHBsYWNhcyBSVFggc2VtIGEgZGEgTlZJRElBIChSVFggMjAvMzAsIG91IDQwLzUwIHNlbSBvIGFnZW5kYW1lbnRvIGRlIEdQVSBwb3IgaGFyZHdhcmUpLiBGdW5jaW9uYSBqdW50byBjb20gbyBETFNTLicgfQp9CiMgJycgc2UgbyBwYWNvdGUgc2VydmUgcGFyYSBlc3RhIHBsYWNhLCBzZW7Do28gbyBtb3Rpdm8uCmZ1bmN0aW9uIEdldC1BcGxpY2FQYWNvdGUoW3N0cmluZ10kaWQpIHsKICAgIGlmICgtbm90ICRzY3JpcHQ6UGxhY2EuUnR4KSB7IHJldHVybiAkKGlmICgkaWQgLWVxICdzdHJlYW1saW5lJykgeyAnbyBETFNTIHByZWNpc2EgZGUgcGxhY2EgTlZJRElBIFJUWCcgfSBlbHNlIHsgJ2EgZ2VyYcOnw6NvIGRlIHF1YWRyb3MgZnVuY2lvbmEganVudG8gY29tIG8gRExTUywgcXVlIHByZWNpc2EgZGUgcGxhY2EgTlZJRElBIFJUWCcgfSkgfQogICAgJycKfQojIENvbmZlcsOqbmNpYSBzZW0gcmVkZSwgbm8gUEMgbG9jYWw6IG9zIG1lc21vcyBTSEEtMjU2IGZpeGFkb3Mgbm8gc2NyaXB0IGRlIGRvd25sb2FkIChsaWRvcyBkZSBsw6E6IHVtYSBmb250ZSBzw7MpIGUgYSBhc3NpbmF0dXJhLgpmdW5jdGlvbiBUZXN0LVBhY290ZUxvY2FsKCRwYWMsIFtzdHJpbmddJGJpbiwgW3N0cmluZ10kc2NyaXB0KSB7CiAgICAkZXNwID0gQHt9CiAgICBmb3JlYWNoICgkbSBpbiBbcmVnZXhdOjpNYXRjaGVzKFtJTy5GaWxlXTo6UmVhZEFsbFRleHQoJHNjcmlwdCksICInKFtcdy5dK1wuZGxsKSdccyo9XHMqJyhbMC05YS1mXXs2NH0pJyIpKSB7ICRlc3BbJG0uR3JvdXBzWzFdLlZhbHVlXSA9ICRtLkdyb3Vwc1syXS5WYWx1ZSB9CiAgICAkdGVtID0gQChHZXQtQ2hpbGRJdGVtIC1MaXRlcmFsUGF0aCAkYmluIC1GaWxlIC1Gb3JjZSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSkKICAgIGlmICgtbm90ICR0ZW0uQ291bnQpIHsgcmV0dXJuICdmYWx0YScgfQogICAgaWYgKC1ub3QgJGVzcC5Db3VudCAtb3IgJHRlbS5Db3VudCAtbmUgJGVzcC5Db3VudCkgeyByZXR1cm4gJ2ludmFsaWRvJyB9CiAgICBmb3JlYWNoICgkZiBpbiAkdGVtKSB7CiAgICAgICAgaWYgKC1ub3QgJGVzcC5Db250YWluc0tleSgkZi5OYW1lKSkgeyByZXR1cm4gJ2ludmFsaWRvJyB9CiAgICAgICAgaWYgKChHZXQtRmlsZUhhc2ggLUxpdGVyYWxQYXRoICRmLkZ1bGxOYW1lIC1BbGdvcml0aG0gU0hBMjU2KS5IYXNoLlRvTG93ZXIoKSAtbmUgJGVzcFskZi5OYW1lXSkgeyByZXR1cm4gJ2ludmFsaWRvJyB9CiAgICAgICAgJGEgPSBHZXQtQXV0aGVudGljb2RlU2lnbmF0dXJlIC1MaXRlcmFsUGF0aCAkZi5GdWxsTmFtZQogICAgICAgIGlmICgkYS5TdGF0dXMgLW5lICdWYWxpZCcgLW9yICRhLlNpZ25lckNlcnRpZmljYXRlLlN1YmplY3QgLW5vdG1hdGNoICJDTj0kKFtyZWdleF06OkVzY2FwZSgkcGFjLkFzc2luYW50ZSkpIikgeyByZXR1cm4gJ2ludmFsaWRvJyB9CiAgICB9CiAgICAnb2snCn0KIyBFc3RhZG8gZGUgY2FkYSBwYWNvdGUgKGd1YXJkYWRvIGF0w6kgYSBwcsOzeGltYSBpbnZhbGlkYcOnw6NvOiBjb25mZXJpciBhc3NpbmF0dXJhcyBjdXN0YSB+MSBzKS4KIyBFc3RhZG86IG9rIHwgZmFsdGEgfCBpbnZhbGlkbyB8ICcnIChuw6NvIGRldSBwYXJhIHNhYmVyKS4gUG9kZSA9IGTDoSBwYXJhIGJhaXhhciBwb3IgYXF1aS4KZnVuY3Rpb24gR2V0LUVzdGFkb1BhY290ZXMgewogICAgaWYgKCRzY3JpcHQ6UGFjQ2FjaGUpIHsgcmV0dXJuICRzY3JpcHQ6UGFjQ2FjaGUgfQogICAgJHIgPSBbb3JkZXJlZF1Ae30KICAgICRraXRKID0gJG51bGw7ICRraXRQb3JxdWUgPSAnJwogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7CiAgICAgICAgaWYgKCRlbnY6TEFVTkNIRVJfQ09NUE9ORU5URVNfRklOR0lETykgeyAka2l0SiA9ICRlbnY6TEFVTkNIRVJfQ09NUE9ORU5URVNfRklOR0lETyB8IENvbnZlcnRGcm9tLUpzb24gfQogICAgICAgIGVsc2VpZiAoLW5vdCAkTC5UZW1Db21wb25lbnRlcykgeyAka2l0UG9ycXVlID0gJ2VzdGUga2l0IGFpbmRhIG7Do28gYmFpeGEgY29tcG9uZW50ZXMgcGVsbyBsYXVuY2hlciAoY2hlZ2EgbnVtYSBhdHVhbGl6YcOnw6NvIGRvIGtpdCknIH0KICAgICAgICBlbHNlIHsKICAgICAgICAgICAgdHJ5IHsKICAgICAgICAgICAgICAgICRzYWlkYSA9IEludm9rZS1Xb3JrZXJVdGY4IEAoJy1Db21wb25lbnRlcycpCiAgICAgICAgICAgICAgICAkaiA9IEAoJHNhaWRhKSB8IFdoZXJlLU9iamVjdCB7ICIkXyIuVHJpbVN0YXJ0KCkuU3RhcnRzV2l0aCgneycpIH0gfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDEKICAgICAgICAgICAgICAgIGlmICgkaikgeyAka2l0SiA9ICRqIHwgQ29udmVydEZyb20tSnNvbiB9CiAgICAgICAgICAgIH0gY2F0Y2gge30KICAgICAgICAgICAgaWYgKC1ub3QgJGtpdEopIHsgJGtpdFBvcnF1ZSA9ICduw6NvIGNvbnNlZ3VpIGxlciBvIGVzdGFkbyBkb3MgY29tcG9uZW50ZXMgbm8ga2l0JyB9CiAgICAgICAgfQogICAgICAgIGlmICgka2l0SiAtYW5kIC1ub3QgJGtpdEouY29uZmlndXJhZG8pIHsgJGtpdFBvcnF1ZSA9ICdvIGtpdCBhaW5kYSBuw6NvIHRlbSBwYXN0YSBkZSB0cmFiYWxobzogZW50cmUgbmEgZmlsYSBkZSB0ZXN0ZXMgdW1hIHZleiAob3UgYWJyYSBvIGluaWNpYXIuY21kKScgfQogICAgfQogICAgZm9yZWFjaCAoJHBhYyBpbiAkUGFjb3Rlcy5WYWx1ZXMpIHsKICAgICAgICAkZSA9IFtvcmRlcmVkXUB7IEVzdGFkbyA9ICcnOyBCaW4gPSAnJzsgRGVzdGlubyA9ICcnOyBBcGxpY2EgPSAoR2V0LUFwbGljYVBhY290ZSAkcGFjLklkKTsgUG9kZSA9ICRmYWxzZTsgUG9ycXVlID0gJyc7IENvbWFuZG8gPSAnJyB9CiAgICAgICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7CiAgICAgICAgICAgIGlmICgka2l0SikgeyAkayA9ICRraXRKLigkcGFjLklkKTsgaWYgKCRrKSB7ICRlLkVzdGFkbyA9IFtzdHJpbmddJGsuZXN0YWRvOyAkZS5CaW4gPSBbc3RyaW5nXSRrLnBhc3RhOyBpZiAoJGUuQmluKSB7ICRlLkRlc3Rpbm8gPSBTcGxpdC1QYXRoICRlLkJpbiAtUGFyZW50IH0gfSB9CiAgICAgICAgICAgICRlLlBvZGUgPSAtbm90ICRraXRQb3JxdWU7ICRlLlBvcnF1ZSA9ICRraXRQb3JxdWUKICAgICAgICAgICAgaWYgKC1ub3QgJGUuRGVzdGlubykgeyAkZS5EZXN0aW5vID0gJ3Bhc3RhIGRlIHRyYWJhbGhvIGRvIGtpdCcgfQogICAgICAgICAgICAkZS5Db21hbmRvID0gInBvd2Vyc2hlbGwgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtQmFpeGFyICQoJHBhYy5JZCkgLUFjZWl0b0xpY2VuY2EiCiAgICAgICAgfSBlbHNlIHsKICAgICAgICAgICAgJGUuQmluID0gaWYgKCRwYWMuSWQgLWVxICdzdHJlYW1saW5lJykgeyAkTC5TdHJlYW1saW5lIH0gZWxzZSB7ICRMLkZpZGVsaXR5RlggfQogICAgICAgICAgICAkZS5EZXN0aW5vID0gU3BsaXQtUGF0aCAkZS5CaW4gLVBhcmVudAogICAgICAgICAgICAkc2NyID0gaWYgKCRwYWMuSWQgLWVxICdzdHJlYW1saW5lJykgeyAkTC5CYWl4YXJTdHJlYW1saW5lIH0gZWxzZSB7ICRMLkJhaXhhckZpZGVsaXR5RlggfQogICAgICAgICAgICBpZiAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkc2NyKSB7ICRlLkVzdGFkbyA9IFRlc3QtUGFjb3RlTG9jYWwgJHBhYyAkZS5CaW4gJHNjcjsgJGUuUG9kZSA9ICR0cnVlOyAkZS5Db21hbmRvID0gInBvd2Vyc2hlbGwgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtRmlsZSAnJHNjcicgLURlc3Rpbm8gJyQoJGUuRGVzdGlubyknIiB9CiAgICAgICAgICAgIGVsc2UgeyAkZS5Qb3JxdWUgPSAibsOjbyBhY2hlaSBvIHNjcmlwdCBkZSBkb3dubG9hZCAoJHNjcikiIH0KICAgICAgICB9CiAgICAgICAgJHJbJHBhYy5JZF0gPSBbcHNjdXN0b21vYmplY3RdJGUKICAgIH0KICAgICRzY3JpcHQ6UGFjQ2FjaGUgPSAkcjsgJHIKfQpmdW5jdGlvbiBHZXQtVGV4dG9QYWNvdGUoJHBhYywgJGUpIHsKICAgIGlmICgkc2NyaXB0OkJhaXhhbmRvIC1hbmQgJHNjcmlwdDpCYWl4YW5kby5JZCAtZXEgJHBhYy5JZCkgeyByZXR1cm4gJ0JhaXhhbmRvIGUgY29uZmVyaW5kby4uLiAocG9kZSBsZXZhciBhbGd1bnMgbWludXRvcyknIH0KICAgICR0ID0gc3dpdGNoICgkZS5Fc3RhZG8pIHsgJ29rJyB7ICdJbnN0YWxhZG8gZSBjb25mZXJpZG8nIH0gJ2ZhbHRhJyB7ICdGYWx0YW5kbycgfSAnaW52YWxpZG8nIHsgJ0luc3RhbGFkbywgbWFzIG7Do28gcGFzc291IG5hIGNvbmZlcsOqbmNpYTogYmFpeGUgZGUgbm92bycgfSBkZWZhdWx0IHsgJ0VzdGFkbyBkZXNjb25oZWNpZG8nIH0gfQogICAgaWYgKCRlLkFwbGljYSkgeyAkdCA9ICJOw6NvIHNlIGFwbGljYSBhIGVzdGEgcGxhY2E6ICQoJGUuQXBsaWNhKSQoaWYgKCRlLkVzdGFkbyAtZXEgJ29rJykgeycgKGVzdMOhIGluc3RhbGFkbyknfSkiIH0KICAgIGVsc2VpZiAoLW5vdCAkZS5Qb2RlIC1hbmQgJGUuRXN0YWRvIC1uZSAnb2snKSB7ICR0ICs9ICIgwrcgJCgkZS5Qb3JxdWUpIiB9CiAgICAkdAp9CgojIE11bHRpcGxheWVyIGRpc3BvbsOtdmVsIGFxdWk/IERldm9sdmUgJycgc2Ugc2ltLCBzZW7Do28gbyBtb3Rpdm8uIFBDIGxvY2FsOiAkbW9kbyAnYm90JyAodGVzdGUgdjIgbmVzdGUgUEMpIG91ICdvbmxpbmUnLgpmdW5jdGlvbiBHZXQtTXBGYWx0YShbc3RyaW5nXSRtb2RvID0gJ29ubGluZScpIHsKICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgewogICAgICAgIGlmICgtbm90ICRMLlRlbU5vbWVPbmxpbmUpIHsgcmV0dXJuICdlc3RlIGtpdCDDqSBhbnRpZ28gcGFyYSBvIGxhdW5jaGVyIChlbnRyZSBuYSBmaWxhIGRlIHRlc3RlcyB1bWEgdmV6IHBhcmEgZWxlIHNlIGF0dWFsaXphciknIH0KICAgICAgICBpZiAoJEwuVGVtQWJyaXIpIHsgJGEgPSBHZXQtRXN0YWRvQWdlbnRlOyBpZiAoJGEgLWFuZCAkYS5jbGFzc2UgLWVxICdhYmVydGEnKSB7IHJldHVybiAnbXVsdGlwbGF5ZXIgc8OzIHBhcmEgY29udmlkYWRvcyBwb3IgZW5xdWFudG8nIH0gfQogICAgICAgIHJldHVybiAnJwogICAgfQogICAgaWYgKCRtb2RvIC1lcSAnYm90JykgewogICAgICAgIGlmICgtbm90ICRMLk1wU2NyaXB0Qm90KSB7IHJldHVybiAnbyB0ZXN0ZSBjb20gYm90IG7Do28gZXN0w6EgY29uZmlndXJhZG8gbmVzdGUgUEMgKE1wU2NyaXB0Qm90KScgfQogICAgICAgICRmID0gQChAKCRMLk1wU2NyaXB0Qm90KSArICRMLk1wUHJlY2lzb0JvdCB8IFdoZXJlLU9iamVjdCB7IC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJF8pIH0gfCBTZWxlY3QtT2JqZWN0IC1VbmlxdWUpCiAgICB9IGVsc2UgewogICAgICAgIGlmICgtbm90ICRMLk1wU2NyaXB0KSB7IHJldHVybiAnbyBtdWx0aXBsYXllciBuw6NvIGVzdMOhIGNvbmZpZ3VyYWRvIG5lc3RlIFBDJyB9CiAgICAgICAgJGYgPSBAKEAoJEwuTXBTY3JpcHQpICsgJEwuTXBQcmVjaXNvIHwgV2hlcmUtT2JqZWN0IHsgLW5vdCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkXykgfSB8IFNlbGVjdC1PYmplY3QgLVVuaXF1ZSkKICAgIH0KICAgIGlmICgkZikgeyByZXR1cm4gImZhbHRhbSBhcnF1aXZvcyBkbyBtdWx0aXBsYXllcjogJCgkZiAtam9pbiAnLCAnKSIgfQogICAgJycKfQojIE9ubGluZSBubyBQQyBsb2NhbDogdjIgcXVhbmRvIGV4aXN0aXIgbyBhcnF1aXZvIGRvIHNlcnZpZG9yIHYyIChvIGpvZ2FyLW9ubGluZS5wczEgbMOqIG8gZW5kZXJlw6dvIGRlbGUpLCBzZW7Do28gdjEgKHJlbGF5KS4KZnVuY3Rpb24gVGVzdC1PbmxpbmVWMiB7IFtib29sXSgkTC5NcFNlcnZpZG9yVjIgLWFuZCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkTC5NcFNlcnZpZG9yVjIpKSB9CiMgQXJndW1lbnRvcyBkbyBib3Qgbm8gdGVzdGUgY29tIGJvdCAoc8OzIG9zIHNlZ3Vyb3M6IGEgcMOpLCAtQ2Fycm8sIC1FbnRyYVNhaTsgbmFkYSBkZSAtQ2Fycm9Ob3ZvLy1Ob3ZvLy1Sb3VwYS8tUG9ydGEvLU5hdGl2ZXMpLgpmdW5jdGlvbiBHZXQtQXJnc0JvdChbc3RyaW5nXSRtcEJvdCkgeyBzd2l0Y2ggKCRtcEJvdCkgeyAnY2Fycm8nIHsgQCgnLUNhcnJvJykgfSAnZW50cmFzYWknIHsgQCgnLUVudHJhU2FpJykgfSBkZWZhdWx0IHsgQCgpIH0gfSB9CmZ1bmN0aW9uIEdldC1UZXh0b0JvdChbc3RyaW5nXSRtcEJvdCkgeyBzd2l0Y2ggKCRtcEJvdCkgeyAnY2Fycm8nIHsgJ2RlIGNhcnJvJyB9ICdlbnRyYXNhaScgeyAnZW50cmFuZG8gZSBzYWluZG8gZG8gY2Fycm8nIH0gZGVmYXVsdCB7ICdhIHDDqScgfSB9IH0KCiMgRmlsYSBkZSB0ZXN0ZXMgPSBvIGFnZW50ZSBkbyBraXQgKG8gbWVzbW8gZG8gaW5pY2lhci5jbWQpLiBTw7MgZXhpc3RlIG5vIGxheW91dCBraXQ7IG8gZXN0YWRvIHZlbSBkZQojICJ3b3JrZXIucHMxIC1BZ2VudGUgZXN0YWRvIiAodW1hIGxpbmhhIEpTT04sIHNlbSByZWRlKS4gJGVudjpMQVVOQ0hFUl9FU1RBRE9fRklOR0lETyAoSlNPTikgc8OzIHBhcmEgLVNpbXVsYXIvdGVzdGVzLgpmdW5jdGlvbiBHZXQtRXN0YWRvQWdlbnRlIHsKICAgIGlmICgkZW52OkxBVU5DSEVSX0VTVEFET19GSU5HSURPKSB7IHJldHVybiAoJGVudjpMQVVOQ0hFUl9FU1RBRE9fRklOR0lETyB8IENvbnZlcnRGcm9tLUpzb24pIH0KICAgICMgQ2FkYSBjb25zdWx0YSBhYnJlIHVtIHBvd2Vyc2hlbGwgKH4wLDXigJMxIHMpOiBndWFyZGEgbyByZXN1bHRhZG8gcG9yIDMgcyBwYXJhIGEgamFuZWxhIG7Do28gdHJhdmFyLgogICAgaWYgKCRzY3JpcHQ6RXN0YWRvQ2FjaGUgLWFuZCAoKEdldC1EYXRlKSAtICRzY3JpcHQ6RXN0YWRvQ2FjaGVFbSkuVG90YWxTZWNvbmRzIC1sdCAzKSB7IHJldHVybiAkc2NyaXB0OkVzdGFkb0NhY2hlIH0KICAgICRyID0gJG51bGwKICAgIHRyeSB7CiAgICAgICAgJHNhaWRhID0gSW52b2tlLVdvcmtlclV0ZjggQCgnLUFnZW50ZScsICdlc3RhZG8nKQogICAgICAgICRqID0gQCgkc2FpZGEpIHwgV2hlcmUtT2JqZWN0IHsgIiRfIi5UcmltU3RhcnQoKS5TdGFydHNXaXRoKCd7JykgfSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMQogICAgICAgIGlmICgkaikgeyAkciA9ICRqIHwgQ29udmVydEZyb20tSnNvbiB9CiAgICB9IGNhdGNoIHt9CiAgICAkc2NyaXB0OkVzdGFkb0NhY2hlID0gJHI7ICRzY3JpcHQ6RXN0YWRvQ2FjaGVFbSA9IEdldC1EYXRlCiAgICAkcgp9CgpmdW5jdGlvbiBHZXQtRXN0YWRvQWp1ZGEgewogICAgIyBBZ2VudGU6IGRlc2xpZ2FkbyB8IGxpZ2FkbyB8IHNhaW5kbyAodGVybWluYSBhIG1lZGnDp8OjbyBlIHNhaSkgfCBwYXJhbmRvIChwYXJhci1hZ29yYSAvIHBhcmFyLmNtZCkuCiAgICAjIEFjYW8gPSBvIHF1ZSBvIGJvdMOjbyBwcmluY2lwYWwgZmF6OiBlbnRyYXIgKC1BZ2VudGUgbGlnYXIpLCBzYWlyICgtQWdlbnRlIGRlc2xpZ2FyKSwgY29udGludWFyICgtQWdlbnRlIGxpZ2FyLCBjYW5jZWxhIGEgc2HDrWRhKSwgJycgKGVzcGVyYXIpLgogICAgJGUgPSBbb3JkZXJlZF1AeyBEaXNwb25pdmVsID0gJGZhbHNlOyBQb3JxdWUgPSAnJzsgQWdlbnRlID0gJyc7IEFjYW8gPSAnJzsgUG9kZVBhcmFyQWdvcmEgPSAkZmFsc2U7IE1lZGluZG8gPSAkZmFsc2U7IEpvZ2FuZG8gPSAkZmFsc2U7IENvbmZpZ3VyYWRvID0gJHRydWU7IFRleHRvID0gJyc7IEVycm8gPSAnJwogICAgICAgICAgICAgICAgICAgICBDbGFzc2UgPSAnJzsgTm92byA9ICRmYWxzZTsgRXNwZXJhID0gMDsgUGFzdGFzID0gJHRydWUgfQogICAgaWYgKCRMLlRpcG8gLW5lICdraXQnKSB7ICRlLlBvcnF1ZSA9ICduZXN0ZSBQQyBuw6NvIGjDoSBvIGtpdCBkZSB0ZXN0ZXMgaW5zdGFsYWRvIChhcXVpIMOpIG9uZGUgYXMgbWVkacOnw7VlcyBzw6NvIG9yZ2FuaXphZGFzKSc7IHJldHVybiBbcHNjdXN0b21vYmplY3RdJGUgfQogICAgaWYgKC1ub3QgJEwuVGVtQWdlbnRlKSB7ICRlLlBvcnF1ZSA9ICdlc3RlIGtpdCDDqSBhbnRpZ28gcGFyYSBvIGxhdW5jaGVyOyBhYnJhIG8gaW5pY2lhci5jbWQgdW1hIHZleiBwYXJhIGVsZSBzZSBhdHVhbGl6YXInOyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRlIH0KICAgICRhID0gR2V0LUVzdGFkb0FnZW50ZQogICAgaWYgKC1ub3QgJGEpIHsgJGUuUG9ycXVlID0gJ27Do28gY29uc2VndWkgbGVyIG8gZXN0YWRvIGRvIGtpdCc7IHJldHVybiBbcHNjdXN0b21vYmplY3RdJGUgfQogICAgJGUuRGlzcG9uaXZlbCA9ICR0cnVlOyAkZS5Db25maWd1cmFkbyA9IFtib29sXSRhLmNvbmZpZ3VyYWRvOyAkZS5Kb2dhbmRvID0gW2Jvb2xdJGEuam9nYW5kbwogICAgJGUuQWdlbnRlID0gW3N0cmluZ10kYS5hZ2VudGU7ICRlLk1lZGluZG8gPSAkYS5zaXR1YWNhbyAtZXEgJ21lZGluZG8nCiAgICAjIEtpdCAxOCAobW9kbyBhYmVydG8pOiBjbGFzc2UgJycgPSBlc3RlIFBDIGFpbmRhIG7Do28gcGFydGljaXBhIChzZW0gdG9rZW4pIC0+IG9mZXJlY2VyICJQYXJ0aWNpcGFyIHNlbSBjb252aXRlIi4KICAgICRlLkNsYXNzZSA9IFtzdHJpbmddJGEuY2xhc3NlOyAkZS5Ob3ZvID0gJEwuVGVtQWJyaXIgLWFuZCAkZS5DbGFzc2UgLWVxICcnCiAgICB0cnkgeyAkZS5Fc3BlcmEgPSBbaW50XSRhLmVzcGVyYSB9IGNhdGNoIHt9CiAgICAjIEtpdCAxODogcGFzdGFzID0gam9nbyAoY29tIG8gZXhlKSBlIHRyYWJhbGhvIG9rLiBTZW0gZWxhcywgIlBhcnRpY2lwYXIiIHBlZGUgYSBwYXN0YSBkbyBqb2dvIGFudGVzIGRvIGFicmlyLgogICAgJGUuUGFzdGFzID0gaWYgKCRudWxsIC1uZSAkYS5wYXN0YXMpIHsgW2Jvb2xdJGEucGFzdGFzIH0gZWxzZSB7ICRlLkNvbmZpZ3VyYWRvIH0KICAgICRlLkFjYW8gPSBzd2l0Y2ggKCRlLkFnZW50ZSkgeyAnZGVzbGlnYWRvJyB7ICdlbnRyYXInIH0gJ2xpZ2FkbycgeyAnc2FpcicgfSAnc2FpbmRvJyB7ICdjb250aW51YXInIH0gZGVmYXVsdCB7ICcnIH0gfQogICAgJGUuUG9kZVBhcmFyQWdvcmEgPSAkZS5BZ2VudGUgLWVxICdzYWluZG8nIC1vciAoJGUuQWdlbnRlIC1lcSAnbGlnYWRvJyAtYW5kICRlLk1lZGluZG8pCiAgICAkZGV0ID0gW3N0cmluZ10kYS5kZXRhbGhlCiAgICAkZGVzZGUgPSAnJzsgdHJ5IHsgaWYgKCRhLmRlc2RlKSB7ICRkZXNkZSA9IChbZGF0ZXRpbWVdJGEuZGVzZGUpLlRvU3RyaW5nKCdISDptbScpIH0gfSBjYXRjaCB7fQogICAgJGUuVGV4dG8gPSBzd2l0Y2ggKCRlLkFnZW50ZSkgewogICAgICAgICdwYXJhbmRvJyB7ICdQYXJhbmRvOiBmZWNoYW5kbyBvIGpvZ28gZSBzYWluZG8gZGEgZmlsYS4uLicgfQogICAgICAgICdzYWluZG8nICB7ICJTYWluZG8gZGEgZmlsYSBhbyBmaW0gZGEgdGFyZWZhIGF0dWFsJChpZiAoJGRldCkgeyI6ICRkZXQifSkiIH0KICAgICAgICAnbGlnYWRvJyAgewogICAgICAgICAgICBzd2l0Y2ggKCRhLnNpdHVhY2FvKSB7CiAgICAgICAgICAgICAgICAnbWVkaW5kbycgICAgeyAiUm9kYW5kbyB0YXJlZmE6ICRkZXQkKGlmICgkZGVzZGUpIHsiIChkZXNkZSAkZGVzZGUpIn0pIiB9CiAgICAgICAgICAgICAgICAnZXNwZXJhbmRvJyAgeyAnTmEgZmlsYSwgYWd1YXJkYW5kbyB0YXJlZmEnIH0KICAgICAgICAgICAgICAgICdwYXVzYWRvJyAgICB7IGlmICgkZS5Kb2dhbmRvKSB7ICdOYSBmaWxhLCBlbSBwYXVzYSBlbnF1YW50byB2b2PDqiBqb2dhJyB9IGVsc2UgeyAiTmEgZmlsYSwgZW0gcGF1c2EkKGlmICgkZGV0KSB7IjogJGRldCJ9KSIgfSB9CiAgICAgICAgICAgICAgICAncHJlcGFyYW5kbycgeyAiTmEgZmlsYSwgcHJlcGFyYW5kbyQoaWYgKCRkZXQpIHsiOiAkZGV0In0pIiB9CiAgICAgICAgICAgICAgICAnZW52aWFuZG8nICAgeyAnTmEgZmlsYSwgZW52aWFuZG8gcmVzdWx0YWRvcycgfQogICAgICAgICAgICAgICAgJ2luaWNpYW5kbycgIHsgIkVudHJhbmRvIG5hIGZpbGEkKGlmICgkZGV0KSB7IjogJGRldCJ9IGVsc2UgeycuLi4nfSkiIH0KICAgICAgICAgICAgICAgICdsb3RlJyAgICAgICB7ICdSb2RhbmRvIHVtIGxvdGUgZGUgdGVzdGVzJyB9CiAgICAgICAgICAgICAgICAnZmlsYSBkZSBlc3BlcmEnIHsgIk5hIGxpc3RhIGRlIGVzcGVyYSBwYXJhIHBhcnRpY2lwYXIkKGlmICgkZS5Fc3BlcmEgLWd0IDApIHsiOiBwb3Npw6fDo28gJCgkZS5Fc3BlcmEpIn0gZWxzZWlmICgkZGV0KSB7IjogJGRldCJ9KS4gTyBraXQgdGVudGEgZGUgbm92byBzb3ppbmhvIGEgY2FkYSAzMCBtaW51dG9zLiIgfQogICAgICAgICAgICAgICAgZGVmYXVsdCAgICAgIHsgIk5hIGZpbGEkKGlmICgkZGV0KSB7IjogJGRldCJ9KSIgfQogICAgICAgICAgICB9CiAgICAgICAgfQogICAgICAgIGRlZmF1bHQgICB7ICdGb3JhIGRhIGZpbGEnIH0KICAgIH0KICAgIGlmICgkYS5hZ2VudGUgLWVxICdkZXNsaWdhZG8nIC1hbmQgJGEuZXJybykgeyAkZS5FcnJvID0gW3N0cmluZ10kYS5lcnJvIH0KICAgIFtwc2N1c3RvbW9iamVjdF0kZQp9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gcHJlZmVyw6puY2lhcwpmdW5jdGlvbiBSZWFkLVByZWZzIHsKICAgICRvID0gW29yZGVyZWRdQHt9OyBmb3JlYWNoICgkayBpbiAkUGFkcmFvLktleXMpIHsgJG9bJGtdID0gJFBhZHJhb1ska10gfQogICAgdHJ5IHsKICAgICAgICBpZiAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkTC5QcmVmcykgewogICAgICAgICAgICAkaiA9IEdldC1Db250ZW50IC1MaXRlcmFsUGF0aCAkTC5QcmVmcyAtUmF3IC1FbmNvZGluZyBVVEY4IHwgQ29udmVydEZyb20tSnNvbgogICAgICAgICAgICBmb3JlYWNoICgkayBpbiAkUGFkcmFvLktleXMpIHsgaWYgKCRudWxsIC1uZSAkai4kayAtYW5kICIkKCRqLiRrKSIgLW5lICcnKSB7ICRvWyRrXSA9IFtzdHJpbmddJGouJGsgfSB9CiAgICAgICAgfQogICAgfSBjYXRjaCB7fQogICAgJG8KfQpmdW5jdGlvbiBTYXZlLVByZWZzKCRvKSB7IHRyeSB7IChbcHNjdXN0b21vYmplY3RdJG8gfCBDb252ZXJ0VG8tSnNvbikgfCBTZXQtQ29udGVudCAtTGl0ZXJhbFBhdGggJEwuUHJlZnMgLUVuY29kaW5nIFVURjggfSBjYXRjaCB7fSB9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gb3DDp8O1ZXMgLT4gY2hhbWFkYSAobW9kbyBqb2dhci9tdWx0aXBsYXllciBsb2NhbCkKZnVuY3Rpb24gUmVzb2x2ZS1PcGNvZXMoJGVudHJhZGEpIHsKICAgICRvID0gW29yZGVyZWRdQHt9OyBmb3JlYWNoICgkayBpbiAkUGFkcmFvLktleXMpIHsgJG9bJGtdID0gW3N0cmluZ10kZW50cmFkYVska10gfQogICAgJHMgPSBHZXQtU3Vwb3J0ZTsgJG5vdGFzID0gQCgpCiAgICBpZiAoVGVzdC1LaXRPcGNvZXMpIHsKICAgICAgICAjIG1lc21hIHZhbGlkYcOnw6NvIGRvIFBDIGxvY2FsLCBtYXMgcGVsYSBsaXN0YSBmZWNoYWRhIHF1ZSBvIHdvcmtlciBhY2VpdGE7IHZlcnPDo28gZSAiQ2jDo28iIG7Do28gZXhpc3RlbSBubyBraXQKICAgICAgICAkayA9IEdldC1PcGNvZXNLaXQ7ICRvLkJ1aWxkID0gJ2pvZ2F2ZWwnOyAkby5DaGFvID0gJzAnCiAgICAgICAgaWYgKCRvLkNvbnNvbGUgLW5vdGluIEAoJGsuYWNlaXRhLmNvbnNvbGUpKSB7ICRub3RhcyArPSAiU2VyaWVzICQoJG8uQ29uc29sZSkgbsOjbyBkaXNwb27DrXZlbCBuZXN0ZSBQQzogU2VyaWVzICQoQCgkay5hY2VpdGEuY29uc29sZSlbMF0pLiI7ICRvLkNvbnNvbGUgPSBbc3RyaW5nXUAoJGsuYWNlaXRhLmNvbnNvbGUpWzBdIH0KICAgICAgICBpZiAoJG8uUlQgLWVxICcxJyAtYW5kIC1ub3QgJGsuYWNlaXRhLnJ0KSB7ICRub3RhcyArPSAnUmF5IHRyYWNpbmcgbsOjbyBkaXNwb27DrXZlbCBuZXN0ZSBQQzogZGVzbGlnYWRvLic7ICRvLlJUID0gJzAnIH0KICAgICAgICBpZiAoJG8uVXBzY2FsaW5nIC1ub3RpbiBAKCRrLmFjZWl0YS51cHNjYWxpbmcpKSB7ICRub3RhcyArPSAiJChpZiAoJG8uVXBzY2FsaW5nIC1pbiAncXVhbGl0eScsJ2JhbGFuY2VkJywncGVyZm9ybWFuY2UnKSB7IkRMU1MgZGVzbGlnYWRvOiAkKCRzLkRsc3NQb3JxdWUpLiJ9IGVsc2UgeydNb2RvIGRlIGltYWdlbSBuw6NvIGRpc3BvbsOtdmVsOiBlc2NhbGEgcHLDs3ByaWEuJ30pIjsgJG8uVXBzY2FsaW5nID0gJChpZiAoJ3Byb3ByaWEnIC1pbiBAKCRrLmFjZWl0YS51cHNjYWxpbmcpKSB7ICdwcm9wcmlhJyB9IGVsc2UgeyBbc3RyaW5nXUAoJGsuYWNlaXRhLnVwc2NhbGluZylbMF0gfSkgfQogICAgICAgICRlaERsc3MgPSAkby5VcHNjYWxpbmcgLWluICdxdWFsaXR5JywgJ2JhbGFuY2VkJywgJ3BlcmZvcm1hbmNlJwogICAgICAgIGlmICgkby5GRyAtZXEgJzEnIC1hbmQgKC1ub3QgJGVoRGxzcyAtb3IgLW5vdCAkcy5GZykpIHsgaWYgKCRzLkZnIC1hbmQgLW5vdCAkZWhEbHNzKSB7ICRub3RhcyArPSAnR2VyYcOnw6NvIGRlIHF1YWRyb3Mgc8OzIGZ1bmNpb25hIGNvbSBETFNTIGxpZ2FkbzogZGVzbGlnYWRhLicgfSBlbHNlaWYgKC1ub3QgJHMuRmcpIHsgJG5vdGFzICs9ICJHZXJhw6fDo28gZGUgcXVhZHJvcyBkZXNsaWdhZGE6ICQoJHMuRmdQb3JxdWUpLiIgfTsgJG8uRkcgPSAnMCcgfQogICAgICAgIGlmICgkby5GR0RlYnVnIC1lcSAnMScgLWFuZCAtbm90ICRrLmFjZWl0YS5mZ2RlYnVnKSB7ICRvLkZHRGVidWcgPSAnMCcgfQogICAgICAgIGlmICgkby5Tb20gLWVxICcwJyAtYW5kICRrLmFjZWl0YS5zb20gLWVxICRmYWxzZSkgeyAkby5Tb20gPSAnMScgfQogICAgICAgIGlmICgkby5NbmsgLWVxICcxJykgeyAkbWYgPSBHZXQtTW5rRmFsdGE7IGlmICgkbWYpIHsgJG5vdGFzICs9ICJNb3VzZSBlIHRlY2xhZG8gZGVzbGlnYWRvOiAkbWYuIjsgJG8uTW5rID0gJzAnIH0gfQogICAgICAgIHJldHVybiBbcHNjdXN0b21vYmplY3RdQHsgT3Bjb2VzID0gJG87IE5vdGFzID0gJG5vdGFzOyBTdXBvcnRlID0gJHMgfQogICAgfQogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7IHJldHVybiBbcHNjdXN0b21vYmplY3RdQHsgT3Bjb2VzID0gJG87IE5vdGFzID0gJG5vdGFzOyBTdXBvcnRlID0gJHMgfSB9CiAgICAkZWhEbHNzID0gJG8uVXBzY2FsaW5nIC1pbiAncXVhbGl0eScsJ2JhbGFuY2VkJywncGVyZm9ybWFuY2UnCiAgICBpZiAoJGVoRGxzcyAtYW5kIC1ub3QgJHMuRGxzcykgeyAkbm90YXMgKz0gIkRMU1MgZGVzbGlnYWRvOiAkKCRzLkRsc3NQb3JxdWUpLiI7ICRvLlVwc2NhbGluZyA9ICdwcm9wcmlhJzsgJGVoRGxzcyA9ICRmYWxzZSB9CiAgICBpZiAoJEwuRXhlVW5pY28pIHsgJG8uQnVpbGQgPSAnam9nYXZlbCcgfSAgICMgdW0gZXhlIHPDszogYXMgb3DDp8O1ZXMgdmlyYW0gc8OzIHZhcmnDoXZlaXMKICAgIGVsc2UgewogICAgICAgIGlmICgkZWhEbHNzKSB7ICRvLkJ1aWxkID0gJ2Rsc3MnIH0KICAgICAgICBpZiAoJG8uQnVpbGQgLWVxICdkbHNzJyAtYW5kIC1ub3QgJHNjcmlwdDpEbHNzKSB7ICRub3RhcyArPSAnVmVyc8OjbyBjb20gRExTUyBuw6NvIGVuY29udHJhZGE6IHVzYW5kbyBhIGpvZ8OhdmVsLic7ICRvLkJ1aWxkID0gJ2pvZ2F2ZWwnIH0KICAgIH0KICAgIGlmICgkby5GRyAtZXEgJzEnIC1hbmQgLW5vdCAkZWhEbHNzKSB7IGlmICgkcy5EbHNzKSB7ICRub3RhcyArPSAnR2VyYcOnw6NvIGRlIHF1YWRyb3Mgc8OzIGZ1bmNpb25hIGNvbSBETFNTIGxpZ2FkbzogZGVzbGlnYWRhLicgfTsgJG8uRkcgPSAnMCcgfQogICAgaWYgKCRvLkZHIC1lcSAnMScgLWFuZCAtbm90ICRzLkZnKSB7ICRub3RhcyArPSAiR2VyYcOnw6NvIGRlIHF1YWRyb3MgZGVzbGlnYWRhOiAkKCRzLkZnUG9ycXVlKS4iOyAkby5GRyA9ICcwJyB9CiAgICBpZiAoJG8uQ2hhbyAtZXEgJzEnIC1hbmQgKCRvLkJ1aWxkIC1uZSAnZGxzcycgLW9yICRMLkV4ZVVuaWNvKSkgeyAkby5DaGFvID0gJzAnIH0gICAjIGNvbSBleGUgw7puaWNvIG8gdGV0byBkbyByZW1hcCDDqSBwYWRyw6NvIGRhIHJlY2VpdGEKICAgIGlmICgkby5DaGFvIC1lcSAnMScpIHsgJG5vdGFzICs9ICdDaMOjbyBhbHRlcm5hdGl2byDDqSBFWFBFUklNRU5UQUw6IHJpc2NvIG1lZGlkbyBkZSBwZXJkZXIgYSBwbGFjYSBuYSBlbnRyYWRhIGRvIG11bmRvIGUgZGVjYWxxdWVzIHBpc2NhbmRvLicgfQogICAgaWYgKCRvLk1uayAtZXEgJzEnKSB7ICRtZiA9IEdldC1NbmtGYWx0YTsgaWYgKCRtZikgeyAkbm90YXMgKz0gIk1vdXNlIGUgdGVjbGFkbyBkZXNsaWdhZG86ICRtZi4iOyAkby5NbmsgPSAnMCcgfSB9CiAgICBbcHNjdXN0b21vYmplY3RdQHsgT3Bjb2VzID0gJG87IE5vdGFzID0gJG5vdGFzOyBTdXBvcnRlID0gJHMgfQp9CgpmdW5jdGlvbiBHZXQtQ2hhbWFkYSgkbykgewogICAgIyBSZWNlaXRhIGRhIHozMiAoaWd1YWwgZW0gam9nYXItejMyL2QyL2Q0KSwgc2VtIGFzIGNoYXZlcyBkZSB1cHNjYWxpbmcsIHF1ZSBkZXBlbmRlbSBkYSBlc2NvbGhhLgogICAgJHogPSBAeyBWSUNUT1JZX0NBQ0hFX0RJUj0kTC5DYWNoZURpcjsgVklDVE9SWV9EQVRBX0RJUj0kTC5EYXRhRGlyCiAgICAgICAgICAgIFZJQ1RPUllfVEVYVFVSRV9OT19XQUlUPScwJzsgVklDVE9SWV9SRUxBWT0nMic7IFZJQ1RPUllfV0lERV9CQUNLPScxJzsgVklDVE9SWV9DQVJEX1JFSEFTSF9SVU5TPScxJzsgVklDVE9SWV9KT0lOX0NPUElFUz0nMScKICAgICAgICAgICAgVklDVE9SWV9JTkRJUkVDVF9XSU5ET1c9JzEnOyBWSUNUT1JZX1JFTEFZX0NPUFk9JzEnOyBWSUNUT1JZX0NBUkRfU1RFUFM9JzEnOyBWSUNUT1JZX0lORElSRUNUX0JBVENIPScyJzsgVklDVE9SWV9NQVBfVEhSRUFEUz0nMScKICAgICAgICAgICAgVklDVE9SWV9USVRMRV9QUklPUklUSUVTPScwJzsgVklDVE9SWV9DQVJEX0FXQUtFPScxJzsgVklDVE9SWV9TSE9XX0FGVEVSPScxJzsgVklDVE9SWV9BTUJJRU5UPScwLjgnOyBWSUNUT1JZX0QzRDEyX0RSRUQ9J2xpZ2h0JwogICAgICAgICAgICBWSUNUT1JZX1NLSVBfUElQRUxJTkVTPSdydF9vZmYnOyBWSUNUT1JZX1RISU49JzEnOyBWSUNUT1JZX0pPSU5fUEFSVFM9JzgnOyBWSUNUT1JZX1VQTE9BRF9BSEVBRD0nMSc7IFZJQ1RPUllfUElQRUxJTkVfV0FJVF9NUz0nMTAwMDAnCiAgICAgICAgICAgIFZJQ1RPUllfRFlOQU1JQ19TTE9UUz0nNTI0Mjg4JzsgVklDVE9SWV9CVkhfTUlTUz0nMScKICAgICAgICAgICAgVklDVE9SWV9DQVJEX0JVRkZFUlNfTUlOX0tCPSc2NCc7IFZJQ1RPUllfQ0FSRF9CVUZGRVJTX01CPScxNTM2JzsgVklDVE9SWV9DT01QT1NFPScxJzsgVklDVE9SWV9WSUVXX0JZVEVTPScwJwogICAgICAgICAgICBWSUNUT1JZX0VBUkxZX1RBQkxFUz0nMTYnOyBWSUNUT1JZX1NVQk1JVF9GUkFNRVM9JzInOyBWSUNUT1JZX1BJUEVMSU5FX0JPT0s9JzEnOyBWSUNUT1JZX0ZJTExfRk9SV0FSRD0nMSc7IFZJQ1RPUllfQ0FSRF9TVEVQU19MRUFSTj0nMCc7IFZJQ1RPUllfUExBQ0VEX09SREVSPScxJzsgVklDVE9SWV9QT1JUX0RFU0NSSVBUT1JTPScxJzsgVklDVE9SWV9QT1JUX0dVQVJEPScxJzsgVklDVE9SWV9QT1JUX0pPVVJOQUw9JzEnOyBWSUNUT1JZX0JBS0VfU09VUkNFUz0nMSc7IFZJQ1RPUllfU0tJUF9XQ19CQUNLPScxJzsgVklDVE9SWV9BTUJJRU5UX1NQRUNVTEFSPScwLjUnIH0KICAgIHN3aXRjaCAoJG8uVXBzY2FsaW5nKSB7CiAgICAgICAgJ3Byb3ByaWEnIHsgJHouVklDVE9SWV9PV05fVVBTQ0FMRVIgPSAnMSc7ICR6LlZJQ1RPUllfUkVOREVSX1NDQUxFID0gJzAuNjY2NycgfSAgICMgejMyIC8gZCogLVNlbURsc3MKICAgICAgICAnY2hlaWEnICAgeyAkei5WSUNUT1JZX09XTl9VUFNDQUxFUiA9ICcxJyB9ICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIyB6MzIgLVJlc29sdWNhb0NoZWlhCiAgICAgICAgZGVmYXVsdCAgIHsgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICMgZCogLU1vZG8gPHg+IFstR2VyYXJRdWFkcm9zXQogICAgICAgICAgICAkei5WSUNUT1JZX1NUUkVBTUxJTkVfRElSID0gJEwuU3RyZWFtbGluZTsgJHouVklDVE9SWV9ETFNTID0gJG8uVXBzY2FsaW5nCiAgICAgICAgICAgIGlmICgkby5GRyAtZXEgJzEnKSB7CiAgICAgICAgICAgICAgICAkei5WSUNUT1JZX0ZSQU1FR0VOID0gJzEnCiAgICAgICAgICAgICAgICBpZiAoVGVzdC1FeGVGc3IpIHsgJHouVklDVE9SWV9GU1JfRlJBTUVHRU4gPSAnMSc7ICR6LlZJQ1RPUllfRklERUxJVFlGWF9ESVIgPSAkTC5GaWRlbGl0eUZYIH0KICAgICAgICAgICAgICAgIGlmICgkby5GR0RlYnVnIC1lcSAnMCcpIHsgJHouVklDVE9SWV9GR19ERUJVRyA9ICcwJyB9ICAgIyBsaWdhZG8gc296aW5obyBuYXMgYnVpbGRzIGRpYWcKICAgICAgICAgICAgfQogICAgICAgIH0KICAgIH0KICAgIGlmICgkTC5FeGVVbmljbykgeyBmb3JlYWNoICgkayBpbiAkTC5Vbmljb1ZhcnMuS2V5cykgeyAkelska10gPSAkTC5Vbmljb1ZhcnNbJGtdIH0gfSAgICMgbyBxdWUgYSByZWNlaXRhIGRvIGV4ZSDDum5pY28gc29tYSDDoCBkYSB6MzIKICAgIGlmICgkby5SVCAtZXEgJzEnKSAgIHsgJHouVklDVE9SWV9TS0lQX1BJUEVMSU5FUyA9ICdub25lJyB9ICAgIyBzZW0gbyBjb3J0ZSBkb3Mgc2hhZGVycyBkZSByYXkgdHJhY2luZwogICAgaWYgKCRvLkNoYW8gLWVxICcxJykgeyAkei5WSUNUT1JZX1JFTUFQX1NZTkMgPSAnMCcgfSAgICAgICAgICAjIGQqIC1TZW1SZW1hcFN5bmMKICAgIGlmICgkTC5FeGVVbmljbykgeyAkZXhlID0gJEwuRXhlVW5pY287ICRuYiA9ICRMLk5vbWVVbmljbyB9CiAgICBlbHNlaWYgKCRvLkJ1aWxkIC1lcSAnZGxzcycpIHsgJGV4ZSA9ICRzY3JpcHQ6RGxzcy5FeGU7ICRuYiA9ICRzY3JpcHQ6RGxzcy5Ob21lIH0KICAgIGVsc2UgeyAkZXhlID0gJEwuRXhlSm9nYXZlbDsgJG5iID0gJEwuTm9tZUpvZ2F2ZWwgfQogICAgaWYgKCRvLk1uayAtZXEgJzEnKSB7ICR6LlZJQ1RPUllfTU5LX0JJTkRJTkdTID0gR2V0LU1ua0luaVBhcmEgJGV4ZSB9ICAgIyBqb2dhci1tbms6IHRlY2xhcyBkbyBhcnF1aXZvOyBjdXJzb3IgcHJlc28sIEFsdC1UYWIgc29sdGEKICAgIFtwc2N1c3RvbW9iamVjdF1AewogICAgICAgIEV4ZSA9ICRleGU7IEJ1aWxkID0gJG5iCiAgICAgICAgQ29uc29sZSA9ICQoaWYgKCRvLkNvbnNvbGUgLWVxICdYJykgeyAnc2VyaWVzLXgnIH0gZWxzZSB7ICdzZXJpZXMtcycgfSk7IENvbVNvbSA9ICgkby5Tb20gLWVxICcxJyk7IEV4dHJhID0gJHoKICAgIH0KfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IHByZXBhcmFyIG8gam9nbyAoUEMgbG9jYWw7IG5vIGtpdCBzZXLDoSBvIC1QcmVwYXJhckpvZ28gZG8gd29ya2VyKQojIDEpICJ2aWN0b3J5IHNoYWRlcnMgPGpvZ28+IjogdHJhZHV6IHRvZG9zIG9zIHNoYWRlcnMgcGFyYSBvIGNhY2hlICh1bnMgMiBtaW47IHVtYSB2ZXogcG9yIHZlcnPDo28gZG8gdHJhZHV0b3IpLgojIDIpICJ2aWN0b3J5IHdhcm0gLS11c2VkIjogY3JpYSBvcyBwaXBlbGluZXMgcXVlIHBhcnRpZGFzIGFudGVyaW9yZXMgdXNhcmFtIOKAlCBzw7MgcXVhbmRvIG8gY2FjaGUgdGVtIGhpc3TDs3JpY28KIyAgICAocGlwZWxpbmVzXGtub3duLXBpcGVsaW5lcy5iaW4pLiBOYWRhIGRlIGxpc3RhIGRpc3RyaWJ1w61kYTogcHLDqS1wb3B1bGFyIGEgcGFydGlyIGRlIGxpc3RhIHBpb3JvdSBvIHBpb3IgcXVhZHJvLgojIFBhdXNhciA9IGVuY2VycmFyIG8gcHJvY2Vzc28gKGUgb3MgZmlsaG9zKTsgY29udGludWFyID0gcm9kYXIgZGUgbm92bzogbyBjYWNoZSBlIG8gd2FybS1kb25lLnR4dCBwdWxhbSBvIHF1ZSBqw6EgZm9pIGZlaXRvLgojIEEgbWFyY2EgInByZXBhcmFkbyIgw6kgcG9yIFNIQS0yNTYgZG8gZXhlLCBlbSBwcmVwYXJhZG8uanNvbiBhbyBsYWRvIGRvIGxhdW5jaGVyOiBleGUgbm92byA9PiBwcmVwYXJhciBkZSBub3ZvLgokQXJxUHJlcGFyYWRvID0gSm9pbi1QYXRoICRQYXN0YSAncHJlcGFyYWRvLmpzb24nCmZ1bmN0aW9uIEdldC1TaGFFeGUoW3N0cmluZ10kZXhlKSB7CiAgICBpZiAoLW5vdCAkZXhlIC1vciAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRleGUpKSB7IHJldHVybiAnJyB9CiAgICAkaSA9IEdldC1JdGVtIC1MaXRlcmFsUGF0aCAkZXhlOyAkayA9ICIkZXhlfCQoJGkuTGVuZ3RoKXwkKCRpLkxhc3RXcml0ZVRpbWVVdGMuVGlja3MpIgogICAgaWYgKC1ub3QgJHNjcmlwdDpTaGFDYWNoZSkgeyAkc2NyaXB0OlNoYUNhY2hlID0gQHt9IH0KICAgIGlmICgtbm90ICRzY3JpcHQ6U2hhQ2FjaGUuQ29udGFpbnNLZXkoJGspKSB7ICRzY3JpcHQ6U2hhQ2FjaGVbJGtdID0gKEdldC1GaWxlSGFzaCAtTGl0ZXJhbFBhdGggJGV4ZSAtQWxnb3JpdGhtIFNIQTI1NikuSGFzaC5Ub0xvd2VyKCkgfQogICAgJHNjcmlwdDpTaGFDYWNoZVska10KfQpmdW5jdGlvbiBSZWFkLVByZXBhcmFkbyB7CiAgICB0cnkgeyBpZiAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkQXJxUHJlcGFyYWRvKSB7ICRwID0gR2V0LUNvbnRlbnQgLUxpdGVyYWxQYXRoICRBcnFQcmVwYXJhZG8gLVJhdyAtRW5jb2RpbmcgVVRGOCB8IENvbnZlcnRGcm9tLUpzb247IHJldHVybiBbcHNjdXN0b21vYmplY3RdQHsgZmVpdG9zID0gQCgkcC5mZWl0b3MgfCBXaGVyZS1PYmplY3QgeyAkXyB9KTsgcmVjdXNhZG8gPSBAKCRwLnJlY3VzYWRvIHwgV2hlcmUtT2JqZWN0IHsgJF8gfSk7IHVsdGltbyA9ICRwLnVsdGltbyB9IH0gfSBjYXRjaCB7fQogICAgW3BzY3VzdG9tb2JqZWN0XUB7IGZlaXRvcyA9IEAoKTsgcmVjdXNhZG8gPSBAKCk7IHVsdGltbyA9ICRudWxsIH0KfQpmdW5jdGlvbiBTYXZlLVByZXBhcmFkbygkcCkgeyB0cnkgeyAoW3BzY3VzdG9tb2JqZWN0XUB7IGZlaXRvcyA9IEAoJHAuZmVpdG9zKTsgcmVjdXNhZG8gPSBAKCRwLnJlY3VzYWRvKTsgdWx0aW1vID0gJHAudWx0aW1vIH0gfCBDb252ZXJ0VG8tSnNvbiAtRGVwdGggNSkgfCBTZXQtQ29udGVudCAtTGl0ZXJhbFBhdGggJEFycVByZXBhcmFkbyAtRW5jb2RpbmcgVVRGOCB9IGNhdGNoIHt9IH0KIyBQQyBsb2NhbCwgYW8gYWJyaXI6IG8gZXhlIMO6bmljbyAob3UgbyBqb2fDoXZlbCkgbXVkb3UgZGUgaGFzaCBkZXNkZSBhIMO6bHRpbWEgYWJlcnR1cmE/IEd1YXJkYSBvIGRlIGFnb3JhIHBhcmEgYSBwcsOzeGltYS4KZnVuY3Rpb24gVGVzdC1FeGVNdWRvdURlc2RlVWx0aW1hKFtzd2l0Y2hdJFNvTGVyKSB7CiAgICBpZiAoJEwuVGlwbyAtbmUgJ2xvY2FsJykgeyByZXR1cm4gJGZhbHNlIH0KICAgICRleGUgPSBpZiAoJEwuRXhlVW5pY28pIHsgJEwuRXhlVW5pY28gfSBlbHNlIHsgJEwuRXhlSm9nYXZlbCB9OyAkc2hhID0gR2V0LVNoYUV4ZSAkZXhlOyBpZiAoLW5vdCAkc2hhKSB7IHJldHVybiAkZmFsc2UgfQogICAgJHAgPSBSZWFkLVByZXBhcmFkbzsgJHUgPSAkcC51bHRpbW8KICAgICRtdWRvdSA9IFtib29sXSgkdSAtYW5kICR1LmV4ZSAtZXEgJGV4ZSAtYW5kICR1LnNoYSAtYW5kICR1LnNoYSAtbmUgJHNoYSkKICAgIGlmICgtbm90ICRTb0xlciAtYW5kICgtbm90ICR1IC1vciAkdS5zaGEgLW5lICRzaGEgLW9yICR1LmV4ZSAtbmUgJGV4ZSkpIHsgJHAudWx0aW1vID0gW3BzY3VzdG9tb2JqZWN0XUB7IGV4ZSA9ICRleGU7IHNoYSA9ICRzaGE7IHF1YW5kbyA9IChHZXQtRGF0ZSAtRm9ybWF0IHMpIH07IFNhdmUtUHJlcGFyYWRvICRwIH0KICAgICRtdWRvdQp9CiMgS2l0IDIwOiAid29ya2VyLnBzMSAtUHJlcGFyYXJKb2dvIGVzdGFkbyIgKHVtYSBsaW5oYSBKU09OLCBzZW0gcmVkZSkuICRlbnY6TEFVTkNIRVJfUFJFUEFST19GSU5HSURPIChKU09OKSBzw7MgcGFyYSB0ZXN0ZXMuCmZ1bmN0aW9uIEdldC1Fc3RhZG9QcmVwYXJvS2l0KFtzd2l0Y2hdJEFnb3JhKSB7CiAgICBpZiAoJGVudjpMQVVOQ0hFUl9QUkVQQVJPX0ZJTkdJRE8pIHsgcmV0dXJuICgkZW52OkxBVU5DSEVSX1BSRVBBUk9fRklOR0lETyB8IENvbnZlcnRGcm9tLUpzb24pIH0KICAgIGlmICgtbm90ICRBZ29yYSAtYW5kICRzY3JpcHQ6UHJlcEtpdENhY2hlIC1hbmQgKChHZXQtRGF0ZSkgLSAkc2NyaXB0OlByZXBLaXRFbSkuVG90YWxTZWNvbmRzIC1sdCAyKSB7IHJldHVybiAkc2NyaXB0OlByZXBLaXRDYWNoZSB9CiAgICAkciA9ICRudWxsCiAgICB0cnkgeyAkcyA9IEludm9rZS1Xb3JrZXJVdGY4IEAoJy1QcmVwYXJhckpvZ28nLCAnZXN0YWRvJykKICAgICAgICAgICRqID0gQCgkcykgfCBXaGVyZS1PYmplY3QgeyAiJF8iLlRyaW1TdGFydCgpLlN0YXJ0c1dpdGgoJ3snKSB9IHwgU2VsZWN0LU9iamVjdCAtTGFzdCAxOyBpZiAoJGopIHsgJHIgPSAkaiB8IENvbnZlcnRGcm9tLUpzb24gfSB9IGNhdGNoIHt9CiAgICAkc2NyaXB0OlByZXBLaXRDYWNoZSA9ICRyOyAkc2NyaXB0OlByZXBLaXRFbSA9IEdldC1EYXRlOyAkcgp9CiMgRXN0YWRvIGRvIHByZXBhcm8gcGFyYSB1bSBleGU6IEZlaXRvIChyZWdpc3RybykgfCBNdWRvdSAoYSBtZXNtYSB2ZXJzw6NvIGRlIG5vbWUgasOhIGZvaSBwcmVwYXJhZGEgY29tIG91dHJvIGV4ZSkgfCBIaXN0b3JpY28uCiMgTm8ga2l0LCBvIGV4ZSwgbyBjYWNoZSBlIGFzIGV0YXBhcyBzw6NvIGRvIHdvcmtlcjogdHVkbyB2ZW0gZG8gLVByZXBhcmFySm9nbyBlc3RhZG8gKEtpdCA9IG8gSlNPTikuCmZ1bmN0aW9uIEdldC1QcmVwYXJvKFtzdHJpbmddJGV4ZSwgW3N0cmluZ10kbm9tZSwgW3N3aXRjaF0kQWdvcmEpIHsKICAgICRlID0gW29yZGVyZWRdQHsgRXhlID0gJGV4ZTsgTm9tZSA9ICRub21lOyBTaGEgPSAnJzsgRmVpdG8gPSAkbnVsbDsgTXVkb3UgPSAkZmFsc2U7IEhpc3RvcmljbyA9ICRmYWxzZTsgVG90YWxTaGFkZXJzID0gMjU4MDA7IFBvZGUgPSAkdHJ1ZTsgUG9ycXVlID0gJyc7IFJlY3VzYWRvID0gJGZhbHNlOyBLaXQgPSAkbnVsbCB9CiAgICBpZiAoJEwuVGlwbyAtbmUgJ2xvY2FsJykgewogICAgICAgIGlmICgtbm90ICRMLlRlbVByZXBhcmFyKSB7ICRlLlBvZGUgPSAkZmFsc2U7ICRlLlBvcnF1ZSA9ICdlc3RlIGtpdCBhaW5kYSBuw6NvIHByZXBhcmEgbyBqb2dvIHBlbG8gbGF1bmNoZXIgKGNoZWdhIG5vIGtpdCAyMCknOyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRlIH0KICAgICAgICAkayA9IEdldC1Fc3RhZG9QcmVwYXJvS2l0IC1BZ29yYTokQWdvcmEKICAgICAgICBpZiAoLW5vdCAkaykgeyAkZS5Qb2RlID0gJGZhbHNlOyAkZS5Qb3JxdWUgPSAnbsOjbyBjb25zZWd1aSBsZXIgbyBlc3RhZG8gZG8gcHJlcGFybyBubyBraXQnOyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRlIH0KICAgICAgICAkZS5LaXQgPSAkazsgJGUuUG9kZSA9IFtib29sXSRrLmRpc3Bvbml2ZWw7ICRlLlBvcnF1ZSA9IFtzdHJpbmddJGsucG9ycXVlOyAkZS5Ob21lID0gW3N0cmluZ10kay5ub21lOyAkZS5TaGEgPSBbc3RyaW5nXSRrLmV4ZV9zaGEKICAgICAgICBpZiAoJGsucHJlcGFyYWRvKSB7ICRlLkZlaXRvID0gW3BzY3VzdG9tb2JqZWN0XUB7IHF1YW5kbyA9IFtzdHJpbmddJGsucXVhbmRvIH0gfQogICAgICAgICRlLk11ZG91ID0gW2Jvb2xdJGsubXVkb3U7ICRlLkhpc3RvcmljbyA9IFtib29sXSRrLmhpc3RvcmljbzsgJGUuUmVjdXNhZG8gPSAkdHJ1ZSAgICMgbm8ga2l0IG7Do28gcGVyZ3VudGE6IG8gLUpvZ2FyIGrDoSBwcsOpLWNhcnJlZ2EKICAgICAgICByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRlCiAgICB9CiAgICAkZS5TaGEgPSBHZXQtU2hhRXhlICRleGUKICAgIGlmICgtbm90ICRlLlNoYSkgeyAkZS5Qb2RlID0gJGZhbHNlOyAkZS5Qb3JxdWUgPSAibsOjbyBhY2hlaSBvIGpvZ28gZW0gJGV4ZSIgfQogICAgZWxzZWlmICgtbm90ICRMLkdhbWVEaXIgLW9yIC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJEwuR2FtZURpcikpIHsgJGUuUG9kZSA9ICRmYWxzZTsgJGUuUG9ycXVlID0gJ2ZhbHRhIGEgcGFzdGEgZG8gam9nbyAoR2FtZURpciBubyBsYXVuY2hlci5sb2NhbC5qc29uKScgfQogICAgJHAgPSBSZWFkLVByZXBhcmFkbwogICAgJGUuRmVpdG8gPSAkcC5mZWl0b3MgfCBXaGVyZS1PYmplY3QgeyAkXy5zaGEgLWVxICRlLlNoYSAtYW5kICRfLmNhY2hlIC1lcSAkTC5DYWNoZURpciB9IHwgU2VsZWN0LU9iamVjdCAtTGFzdCAxCiAgICAkZS5NdWRvdSA9ICgtbm90ICRlLkZlaXRvKSAtYW5kIFtib29sXSgkcC5mZWl0b3MgfCBXaGVyZS1PYmplY3QgeyAkXy5ub21lIC1lcSAkbm9tZSAtYW5kICRfLmNhY2hlIC1lcSAkTC5DYWNoZURpciB9KQogICAgJHQgPSAkcC5mZWl0b3MgfCBXaGVyZS1PYmplY3QgeyBbaW50XSRfLnNoYWRlcnMgLWd0IDAgfSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMTsgaWYgKCR0KSB7ICRlLlRvdGFsU2hhZGVycyA9IFtpbnRdJHQuc2hhZGVycyB9CiAgICAkZS5IaXN0b3JpY28gPSBUZXN0LVBhdGggLUxpdGVyYWxQYXRoIChKb2luLVBhdGggJEwuQ2FjaGVEaXIgJ3BpcGVsaW5lc1xrbm93bi1waXBlbGluZXMuYmluJykKICAgICRlLlJlY3VzYWRvID0gJGUuU2hhIC1hbmQgKEAoJHAucmVjdXNhZG8pIC1jb250YWlucyAkZS5TaGEpCiAgICBbcHNjdXN0b21vYmplY3RdJGUKfQpmdW5jdGlvbiBHZXQtVGV4dG9QcmVwYXJvKCRlKSB7CiAgICBpZiAoLW5vdCAkZS5Qb2RlKSB7IHJldHVybiAiUHJlcGFyYXIgbyBqb2dvOiBpbmRpc3BvbsOtdmVsICgkKCRlLlBvcnF1ZSkpLiIgfQogICAgaWYgKCRlLktpdCAtYW5kICRlLktpdC5yb2RhbmRvKSB7IHJldHVybiAiUHJlcGFyYW5kbyBvIGpvZ28gKCQoJGUuTm9tZSkpOiAkKGlmICgkZS5LaXQuZXRhcGEgLWVxICd3YXJtJykgeydhcXVlY2VuZG8gcGlwZWxpbmVzJ30gZWxzZSB7J3RyYWR1emluZG8gc2hhZGVycyd9KSAkKCRlLktpdC5mZWl0b3MpIGRlICQoJGUuS2l0LnRvdGFsKS4iIH0KICAgIGlmICgkZS5GZWl0bykgeyAkcSA9ICcnOyB0cnkgeyBpZiAoJGUuRmVpdG8ucXVhbmRvKSB7ICRxID0gIiBlbSAkKChbZGF0ZXRpbWVdJGUuRmVpdG8ucXVhbmRvKS5Ub1N0cmluZygnZGQvTU0gSEg6bW0nKSkiIH0gfSBjYXRjaCB7fTsgcmV0dXJuICJKb2dvIHByZXBhcmFkbyBwYXJhIGVzdGEgdmVyc8OjbyAoJCgkZS5Ob21lKSkkcS4iIH0KICAgIGlmICgkZS5NdWRvdSAtb3IgKCRzY3JpcHQ6RXhlTXVkb3UgLWFuZCAkTC5UaXBvIC1lcSAnbG9jYWwnKSkgeyByZXR1cm4gIkEgdmVyc8OjbyBkbyBqb2dvICgkKCRlLk5vbWUpKSBtdWRvdSQoaWYgKCRzY3JpcHQ6RXhlTXVkb3UpIHsnIGRlc2RlIGEgw7psdGltYSBhYmVydHVyYSd9IGVsc2UgeycgZGVzZGUgYSDDumx0aW1hIHByZXBhcmHDp8Ojbyd9KTogcHJlcGFyZSBkZSBub3ZvIHBhcmEgZXZpdGFyIHRyYXZhZGFzLiIgfQogICAgIkpvZ28gbsOjbyBwcmVwYXJhZG8gKCQoJGUuTm9tZSkpOiBhIHByaW1laXJhIHBhcnRpZGEgcG9kZSB0cmF2YXIgZW5xdWFudG8gY29tcGlsYS4gUHJlcGFyZSBhbnRlcyAodW5zIG1pbnV0b3MpLiIKfQpmdW5jdGlvbiBBZGQtUHJlcGFyYWRvKCRlLCAkcmVzKSB7CiAgICAkcCA9IFJlYWQtUHJlcGFyYWRvCiAgICAkcC5mZWl0b3MgPSBAKCRwLmZlaXRvcyB8IFdoZXJlLU9iamVjdCB7IC1ub3QgKCRfLnNoYSAtZXEgJGUuU2hhIC1hbmQgJF8uY2FjaGUgLWVxICRMLkNhY2hlRGlyKSB9KQogICAgJHAuZmVpdG9zICs9IFtwc2N1c3RvbW9iamVjdF1AeyBzaGEgPSAkZS5TaGE7IGV4ZSA9ICRlLkV4ZTsgbm9tZSA9ICRlLk5vbWU7IGNhY2hlID0gJEwuQ2FjaGVEaXI7IHF1YW5kbyA9IChHZXQtRGF0ZSAtRm9ybWF0IHMpCiAgICAgICAgc2hhZGVycyA9IFtpbnRdJHJlcy5zaGFkZXJzLkZlaXRvczsgc2hhZGVyc19zID0gW2ludF0kcmVzLnNoYWRlcnMuU2VnOyB3YXJtID0gJChpZiAoJHJlcy53YXJtKSB7IFtpbnRdJHJlcy53YXJtLkZlaXRvcyB9IGVsc2UgeyAwIH0pOyB3YXJtX3MgPSAkKGlmICgkcmVzLndhcm0pIHsgW2ludF0kcmVzLndhcm0uU2VnIH0gZWxzZSB7IDAgfSkgfQogICAgJHAuZmVpdG9zID0gQCgkcC5mZWl0b3MgfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDMwKTsgU2F2ZS1QcmVwYXJhZG8gJHAKfQpmdW5jdGlvbiBBZGQtUmVjdXNhZG8oJGUpIHsgaWYgKC1ub3QgJGUuU2hhKSB7IHJldHVybiB9OyAkcCA9IFJlYWQtUHJlcGFyYWRvOyBpZiAoQCgkcC5yZWN1c2FkbykgLW5vdGNvbnRhaW5zICRlLlNoYSkgeyAkcC5yZWN1c2FkbyA9IEAoQCgkcC5yZWN1c2FkbykgKyAkZS5TaGEgfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDMwKTsgU2F2ZS1QcmVwYXJhZG8gJHAgfSB9CmZ1bmN0aW9uIEdldC1QbGFub1ByZXBhcm8oJGUpIHsgaWYgKCRlLkhpc3RvcmljbykgeyBAKCdzaGFkZXJzJywgJ3dhcm0nKSB9IGVsc2UgeyBAKCdzaGFkZXJzJykgfSB9CmZ1bmN0aW9uIEdldC1BcmdzRXRhcGEoW3N0cmluZ10kZXRhcGEpIHsKICAgIGlmICgkZXRhcGEgLWVxICdzaGFkZXJzJykgeyByZXR1cm4gQCgnc2hhZGVycycsICJgIiQoJEwuR2FtZURpcilgIiIpIH0KICAgICRhID0gQCgnd2FybScsICctLXVzZWQnKTsgaWYgKCRMaW1pdGVXYXJtIC1ndCAwKSB7ICRhICs9IEAoJy0tbGltaXQnLCAiJExpbWl0ZVdhcm0iKSB9OyAkYQp9CiMgQW1iaWVudGUgbGltcG86IHPDsyBWSUNUT1JZX0NBQ0hFX0RJUiBlIFZJQ1RPUllfR0FNRV9ESVIsIG5hZGEgaGVyZGFkby4gUHJpb3JpZGFkZSBhYmFpeG8gZG8gbm9ybWFsIChvcyBmaWxob3MgaGVyZGFtKS4KZnVuY3Rpb24gU3RhcnQtRXRhcGEoJGUsIFtzdHJpbmddJGV0YXBhKSB7CiAgICAkYmFzZSA9IEpvaW4tUGF0aCAkZW52OlRFTVAgImxhdW5jaGVyLXByZXBhcm8tJGV0YXBhIjsgUmVtb3ZlLUl0ZW0gIiRiYXNlLm91dCIsICIkYmFzZS5lcnIiIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICBHZXQtQ2hpbGRJdGVtIGVudjpWSUNUT1JZXyogLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfCBGb3JFYWNoLU9iamVjdCB7IFJlbW92ZS1JdGVtICJlbnY6JCgkXy5OYW1lKSIgfQogICAgJGVudjpWSUNUT1JZX0NBQ0hFX0RJUiA9ICRMLkNhY2hlRGlyOyAkZW52OlZJQ1RPUllfR0FNRV9ESVIgPSAkTC5HYW1lRGlyCiAgICB0cnkgeyAkcCA9IFN0YXJ0LVByb2Nlc3MgLUZpbGVQYXRoICRlLkV4ZSAtQXJndW1lbnRMaXN0IChHZXQtQXJnc0V0YXBhICRldGFwYSkgLVdvcmtpbmdEaXJlY3RvcnkgKFNwbGl0LVBhdGggJGUuRXhlIC1QYXJlbnQpIC1XaW5kb3dTdHlsZSBIaWRkZW4gLVJlZGlyZWN0U3RhbmRhcmRPdXRwdXQgIiRiYXNlLm91dCIgLVJlZGlyZWN0U3RhbmRhcmRFcnJvciAiJGJhc2UuZXJyIiAtUGFzc1RocnUgLUVycm9yQWN0aW9uIFN0b3AgfQogICAgZmluYWxseSB7IFJlbW92ZS1JdGVtIGVudjpWSUNUT1JZX0NBQ0hFX0RJUiwgZW52OlZJQ1RPUllfR0FNRV9ESVIgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfQogICAgdHJ5IHsgW3ZvaWRdJHAuSGFuZGxlIH0gY2F0Y2gge30KICAgIHRyeSB7ICRwLlByaW9yaXR5Q2xhc3MgPSAnQmVsb3dOb3JtYWwnIH0gY2F0Y2gge30KICAgIFtwc2N1c3RvbW9iamVjdF1AeyBFdGFwYSA9ICRldGFwYTsgUHJvYyA9ICRwOyBPdXQgPSAiJGJhc2Uub3V0IjsgRXJyID0gIiRiYXNlLmVyciI7IEluaWNpbyA9IChHZXQtRGF0ZSk7IFQxID0gJG51bGw7IE4xID0gMCB9Cn0KZnVuY3Rpb24gUmVhZC1FdGFwYSgkaiwgJGUpIHsKICAgICR0eHQgPSAnJwogICAgZm9yZWFjaCAoJGYgaW4gJGouT3V0LCAkai5FcnIpIHsgdHJ5IHsgJGZzID0gW0lPLkZpbGVdOjpPcGVuKCRmLCAnT3BlbicsICdSZWFkJywgJ1JlYWRXcml0ZScpOyB0cnkgeyAkdHh0ICs9IChOZXctT2JqZWN0IElPLlN0cmVhbVJlYWRlcigkZnMpKS5SZWFkVG9FbmQoKSArICJgbiIgfSBmaW5hbGx5IHsgJGZzLkRpc3Bvc2UoKSB9IH0gY2F0Y2gge30gfQogICAgJHIgPSBbb3JkZXJlZF1AeyBFdGFwYSA9ICRqLkV0YXBhOyBGZWl0b3MgPSAwOyBUb3RhbCA9IDA7IFNlZyA9IFtpbnRdKChHZXQtRGF0ZSkgLSAkai5JbmljaW8pLlRvdGFsU2Vjb25kczsgRmltID0gJGouUHJvYy5IYXNFeGl0ZWQ7IENvZGlnbyA9ICRudWxsOyBSZXN1bW8gPSAnJzsgTmFkYSA9ICRmYWxzZTsgVWx0aW1hID0gJycgfQogICAgaWYgKCRqLkV0YXBhIC1lcSAnc2hhZGVycycpIHsKICAgICAgICAkci5Ub3RhbCA9ICRlLlRvdGFsU2hhZGVycwogICAgICAgICRtID0gW3JlZ2V4XTo6TWF0Y2hlcygkdHh0LCAnKFxkKykgc2hhZGVycyBpbiB0aGUgY2FjaGUoLCAoXGQrKSBkbyBub3QgdHJhbnNsYXRlKT8sIChcZCspIHMnKQogICAgICAgIGlmICgkbS5Db3VudCkgeyAkdSA9ICRtWyRtLkNvdW50IC0gMV07ICRyLkZlaXRvcyA9IFtpbnRdJHUuR3JvdXBzWzFdLlZhbHVlCiAgICAgICAgICAgIGlmICgkdS5Hcm91cHNbMl0uU3VjY2VzcykgeyAkci5Ub3RhbCA9ICRyLkZlaXRvczsgJHIuUmVzdW1vID0gIiQoJHIuRmVpdG9zKSBzaGFkZXJzIG5vIGNhY2hlICgkKCR1Lkdyb3Vwc1szXS5WYWx1ZSkgbsOjbyB0cmFkdXplbSksICQoJHUuR3JvdXBzWzRdLlZhbHVlKSBzIiB9IH0KICAgICAgICBpZiAoJHIuRmVpdG9zIC1ndCAkci5Ub3RhbCkgeyAkci5Ub3RhbCA9ICRyLkZlaXRvcyB9CiAgICB9IGVsc2UgewogICAgICAgICRtID0gW3JlZ2V4XTo6TWF0Y2goJHR4dCwgJyhcZCspIHRvIG1ha2UnKTsgaWYgKCRtLlN1Y2Nlc3MpIHsgJHIuVG90YWwgPSBbaW50XSRtLkdyb3Vwc1sxXS5WYWx1ZTsgaWYgKCRyLlRvdGFsIC1lcSAwKSB7ICRyLk5hZGEgPSAkdHJ1ZTsgJHIuUmVzdW1vID0gJ25hZGEgYSBhcXVlY2VyJyB9IH0KICAgICAgICAkbSA9IFtyZWdleF06Ok1hdGNoZXMoJHR4dCwgJyhcZCspIG9mIChcZCspLCAoXGQrKSBzJyk7IGlmICgkbS5Db3VudCkgeyAkdSA9ICRtWyRtLkNvdW50IC0gMV07ICRyLkZlaXRvcyA9IFtpbnRdJHUuR3JvdXBzWzFdLlZhbHVlOyAkci5Ub3RhbCA9IFtpbnRdJHUuR3JvdXBzWzJdLlZhbHVlIH0KICAgICAgICAkbSA9IFtyZWdleF06Ok1hdGNoKCR0eHQsICcoXGQrKSBtYWRlIGluIChcZCspIHMnKQogICAgICAgIGlmICgkbS5TdWNjZXNzKSB7CiAgICAgICAgICAgICRyLkZlaXRvcyA9IFtpbnRdJG0uR3JvdXBzWzFdLlZhbHVlCiAgICAgICAgICAgICMgYXF1ZWNlciDDqSBvIG1lbGhvciBwb3Nzw612ZWw6IHNlIG5hZGEgc2FpdSwgYXZpc2Egc2VtIHRyYXRhciBjb21vIGZhbGhhIChhIHBhcnRpZGEgY29tcGlsYSBvIHF1ZSBmYWx0YXIpCiAgICAgICAgICAgICRyLlJlc3VtbyA9IGlmICgkci5Ub3RhbCAtZ3QgMCAtYW5kICRyLkZlaXRvcyAtZXEgMCkgeyAibmVuaHVtIGRvcyAkKCRyLlRvdGFsKSBwaXBlbGluZXMgZm9pIGFxdWVjaWRvIChhIHBhcnRpZGEgY29tcGlsYSBuYSBob3JhIG8gcXVlIHByZWNpc2FyKSIgfQogICAgICAgICAgICAgICAgICAgICAgICBlbHNlIHsgIiQoJHIuRmVpdG9zKSBkZSAkKCRyLlRvdGFsKSBwaXBlbGluZXMgY3JpYWRvcyBlbSAkKCRtLkdyb3Vwc1syXS5WYWx1ZSkgcyIgfQogICAgICAgIH0KICAgIH0KICAgIGlmICgkci5GaW0pIHsgJHIuQ29kaWdvID0gJGouUHJvYy5FeGl0Q29kZSB9CiAgICAjIG8gdGVtcG8gcXVlIGZhbHRhIGNvbnRhIGRvIHByaW1laXJvIHByb2dyZXNzbzogYW50ZXMgZGlzc28gbyBzaGFkZXJzIHBhc3NhIH40NSBzIGxlbmRvIG9zIGFycXVpdm9zIGRvIGpvZ28KICAgIGlmICgkci5GZWl0b3MgLWd0IDAgLWFuZCAkbnVsbCAtZXEgJGouVDEpIHsgJGouVDEgPSAkci5TZWc7ICRqLk4xID0gJHIuRmVpdG9zIH0KICAgICRyLlQxID0gJGouVDE7ICRyLk4xID0gJGouTjEKICAgICRyLlVsdGltYSA9IEAoJHR4dCAtc3BsaXQgImByP2BuIiB8IFdoZXJlLU9iamVjdCB7ICRfLlRyaW0oKSAtYW5kICRfIC1ub3RtYXRjaCAnXlxzKihcK3xObyB8QXQgKScgfSkgfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDEKICAgIFtwc2N1c3RvbW9iamVjdF0kcgp9CmZ1bmN0aW9uIFRlc3QtRXRhcGFPaygkcikgeyBbYm9vbF0oJHIuRmltIC1hbmQgKCRyLlJlc3VtbyAtb3IgJHIuTmFkYSkgLWFuZCAoJHIuQ29kaWdvIC1lcSAwIC1vciAkbnVsbCAtZXEgJHIuQ29kaWdvKSkgfQpmdW5jdGlvbiBTdG9wLUV0YXBhKCRqKSB7IGlmICgkaiAtYW5kICRqLlByb2MgLWFuZCAtbm90ICRqLlByb2MuSGFzRXhpdGVkKSB7ICYgdGFza2tpbGwuZXhlIC9QSUQgJGouUHJvYy5JZCAvVCAvRiAyPiYxIHwgT3V0LU51bGwgfSB9CmZ1bmN0aW9uIEZvcm1hdC1FdGEoJHIpIHsKICAgIGlmICgkci5GZWl0b3MgLWxlIDApIHsgcmV0dXJuICQoaWYgKCRyLkV0YXBhIC1lcSAnc2hhZGVycycpIHsgJ2xlbmRvIG9zIGFycXVpdm9zIGRvIGpvZ28uLi4nIH0gZWxzZSB7ICcnIH0pIH0KICAgIGlmICgkci5Ub3RhbCAtbGUgMCAtb3IgJHIuRmVpdG9zIC1nZSAkci5Ub3RhbCAtb3IgJG51bGwgLWVxICRyLlQxIC1vciAoJHIuU2VnIC0gJHIuVDEpIC1sdCA2IC1vciAkci5GZWl0b3MgLWxlICRyLk4xKSB7IHJldHVybiAnJyB9CiAgICAkcyA9IFtpbnRdKCgkci5TZWcgLSAkci5UMSkgLyAoJHIuRmVpdG9zIC0gJHIuTjEpICogKCRyLlRvdGFsIC0gJHIuRmVpdG9zKSk7IGlmICgkcyAtbHQgNjApIHsgImZhbHRhIH4kcyBzIiB9IGVsc2UgeyAiZmFsdGEgfiQoW21hdGhdOjpDZWlsaW5nKCRzIC8gNjApKSBtaW4iIH0KfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IG1vdXNlIGUgdGVjbGFkbzogdmVsb2NpZGFkZSBkYSBjw6JtZXJhIChQQyBsb2NhbCkKIyBTw7MgYSBsaW5oYSAiU2Vuc2l0aXZpdHkgPSA8bj4iIGRvIGFycXVpdm8gZGUgdGVjbGFzIChNbmtJbmkpIMOpIHRyb2NhZGE7IG8gcmVzdG8gKGNvbWVudMOhcmlvcywgdGVjbGFzLCBjYW1wb3MgcXVlIG91dHJhcwojIHNlc3PDtWVzIGFjcmVzY2VudGFyZW0pIMOpIHJlZ3JhdmFkbyBjb21vIGVzdGF2YSwgbmEgbWVzbWEgY29kaWZpY2HDp8Ojby4gQ8OzcGlhIC5iYWsgYW50ZXMgZGEgMcKqIGFsdGVyYcOnw6NvLiBPIGpvZ28gbMOqIG8KIyBhcnF1aXZvIGFvIGFicmlyOiB2YWxlIG5hIHByw7N4aW1hIHZlei4gTsOjbyBncmF2YSBjb20gbyBqb2dvIERBIFBFU1NPQSBhYmVydG8gKG1lZGnDp8O1ZXMgZGFzIHNlc3PDtWVzIG7Do28gY29udGFtKS4KJFNlbnNQYWRyYW8gPSAwLjEzNTsgJFNlbnNNaW4gPSAwLjAzOyAkU2Vuc01heCA9IDAuNDA7ICRTZW5zUGFzc28gPSAwLjAwNQokUmVnZXhTZW5zID0gJyg/bSleKFsgXHRdKlNlbnNpdGl2aXR5WyBcdF0qPVsgXHRdKikoWzAtOV0qXC4/WzAtOV0rKScKIyBTw7MgYSByZXNwb3N0YSBKw4EgcmVjZWJpZGEgZG8gLUpvZ2FyT3Bjb2VzOiBuw6NvIHJlY29saGUgbmVtIHBlZGUgZGUgbm92byAocXVlbSByZWNvbGhlIMOpIG8gcmVsw7NnaW8sIHF1ZSBlbnTDo28gcmVkZXNlbmhhCiMgYSBqYW5lbGE7IHJlY29saGVyIG5vIG1laW8gZGUgdW0gZGVzZW5obyBkZWl4YXZhIGEgdGVsYSBlbSAibyBraXQgbsOjbyByZXNwb25kZXUiKS4KZnVuY3Rpb24gR2V0LU9wY29lc0tpdFByb250byB7CiAgICBpZiAoJEwuVGlwbyAtbmUgJ2tpdCcgLW9yIC1ub3QgJEwuVGVtT3Bjb2VzKSB7IHJldHVybiAkbnVsbCB9CiAgICBpZiAoJGVudjpMQVVOQ0hFUl9PUENPRVNfRklOR0lETyAtb3IgLW5vdCAkc2NyaXB0Ok5hSmFuZWxhKSB7IHJldHVybiAoR2V0LU9wY29lc0tpdCkgfQogICAgaWYgKCRzY3JpcHQ6T3BjUHJvbnRvKSB7ICRzY3JpcHQ6T3BjQ2FjaGUgfSBlbHNlIHsgJG51bGwgfQp9CmZ1bmN0aW9uIEdldC1TZW5zUGFkcmFvIHsgICAjIG8ga2l0IHBvZGUgbWFuZGFyIG8gcGFkcsOjbyBkZWxlIChtbmsuc2Vuc19wYWRyYW8pOyBzZW7Do28gbyBkbyBsYXVuY2hlcgogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7ICRrID0gR2V0LU9wY29lc0tpdFByb250bzsgaWYgKCRrIC1hbmQgJGsuc2Vuc3BhZHJhbykgeyByZXR1cm4gW2RvdWJsZV0kay5zZW5zcGFkcmFvIH0gfQogICAgJFNlbnNQYWRyYW8KfQpmdW5jdGlvbiBHZXQtU2Vuc01uayB7CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsgICAjIGtpdDogbyBhcnF1aXZvIGRlIHRlY2xhcyDDqSBkbyBraXQ7IG8gdmFsb3IgdmVtIGRvIC1Kb2dhck9wY29lcyAob3UgZGEgw7psdGltYSBncmF2YcOnw6NvKQogICAgICAgIGlmICgkbnVsbCAtbmUgJHNjcmlwdDpTZW5zS2l0R3JhdmFkbykgeyByZXR1cm4gJHNjcmlwdDpTZW5zS2l0R3JhdmFkbyB9CiAgICAgICAgJGsgPSBHZXQtT3Bjb2VzS2l0UHJvbnRvOyBpZiAoJGspIHsgcmV0dXJuICRrLnNlbnMgfTsgcmV0dXJuICRudWxsCiAgICB9CiAgICAkaW5pID0gR2V0LU1ua0luaVBhcmEgJEwuRXhlVW5pY287IGlmICgtbm90ICRpbmkgLW9yIC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJGluaSkpIHsgcmV0dXJuICRudWxsIH0KICAgIHRyeSB7ICRtID0gW3JlZ2V4XTo6TWF0Y2goW0lPLkZpbGVdOjpSZWFkQWxsVGV4dCgkaW5pLCBbVGV4dC5FbmNvZGluZ106OlVURjgpLCAkUmVnZXhTZW5zKQogICAgICAgICAgaWYgKCRtLlN1Y2Nlc3MpIHsgcmV0dXJuIFtkb3VibGVdOjpQYXJzZSgkbS5Hcm91cHNbMl0uVmFsdWUsIFtHbG9iYWxpemF0aW9uLkN1bHR1cmVJbmZvXTo6SW52YXJpYW50Q3VsdHVyZSkgfSB9IGNhdGNoIHt9CiAgICAkbnVsbAp9CiMgVmFsaWRhw6fDo28gZG8gYXJxdWl2byBkZSB0ZWNsYXMgKGZvcm1hdG8gZGEgc2Vzc8OjbyBkbyBNbkspOiAiTm9tZSA9IHRlY2xhLCB0ZWNsYSIsICIjIiBjb21lbnRhLCBub21lcyBzZW0gZGlzdGluw6fDo28gZGUKIyBtYWnDunNjdWxhcy4gVW0gbm9tZSBvdSB0ZWNsYSBkZXNjb25oZWNpZG9zIGZhemVtIG8gam9nbyByZWN1c2FyIG8gYXJxdWl2byBJTlRFSVJPIChtb3VzZSBlIHRlY2xhZG8gZGVzbGlnYWRvKSwgZW50w6NvIGEKIyB0ZWxhIGF2aXNhLiBNb2RvIHZlw61jdWxvIChWZWhpY2xlLiosIFZlaGljbGVUb2dnbGUsIFZlaGljbGVTd2l0Y2gsIENhcHNMb2NrKSBzw7MgbmFzIGJ1aWxkcyBxdWUgbyBjb25oZWNlbSAoazIrKS4KJE1ua0NhbXBvcyA9IEAoJ01vdmVVcCcsICdNb3ZlRG93bicsICdNb3ZlTGVmdCcsICdNb3ZlUmlnaHQnLCAnUlQnLCAnTFQnLCAnQScsICdCJywgJ1gnLCAnWScsICdMQicsICdSQicsICdMUycsICdSUycsICdNZW51JywgJ1ZpZXcnLCAnRHBhZFVwJywgJ0RwYWREb3duJywgJ0RwYWRMZWZ0JywgJ0RwYWRSaWdodCcpCiRNbmtOb21lc1RlY2xhID0gQCgnTW91c2UxJywgJ01vdXNlMicsICdNb3VzZTMnLCAnTW91c2U0JywgJ01vdXNlNScsICdTaGlmdCcsICdDdHJsJywgJ0FsdCcsICdFbnRlcicsICdFc2MnLCAnU3BhY2UnLCAnVGFiJywgJ0JhY2tzcGFjZScsICdVcCcsICdEb3duJywgJ0xlZnQnLCAnUmlnaHQnKQojIE8gZXhlIGNvbmhlY2UgdW0gcmVjdXJzbyBkbyBNbks/IE1hcmNhZG9yZXMgY29tYmluYWRvcyBjb20gYSBzZXNzw6NvIGRvIE1uSyAoY29uZmVyaWRvcyBubyBiaW7DoXJpbyk6ICJWZWhpY2xlVG9nZ2xlIgojIChtb2RvIHZlw61jdWxvLCBrMispIGUsIHBhcmEgbyBtb2RvIG1lbnUgKGszKyksIG8gbG9nICJtZW51IG1vZGUgc3dpdGNoZWQiIOKAlCBvIG5vbWUgTWVudVRvZ2dsZSBuw6NvIGZpY2EgY29tbyB0ZXh0bwojIGNvbnTDrWd1byBubyBleGUuIEd1YXJkYWRvIHBvciBTSEEgZG8gZXhlLgpmdW5jdGlvbiBUZXN0LUV4ZVRleHRvKFtzdHJpbmddJGV4ZSwgW3N0cmluZ10kdGV4dG8pIHsKICAgICRzaGEgPSBHZXQtU2hhRXhlICRleGU7IGlmICgtbm90ICRzaGEpIHsgcmV0dXJuICRmYWxzZSB9CiAgICBpZiAoLW5vdCAkc2NyaXB0OkV4ZVR4dENhY2hlKSB7ICRzY3JpcHQ6RXhlVHh0Q2FjaGUgPSBAe30gfQogICAgaWYgKC1ub3QgJHNjcmlwdDpFeGVUeHRDYWNoZS5Db250YWluc0tleSgkc2hhKSkgeyAkdCA9ICcnOyB0cnkgeyAkdCA9IFtUZXh0LkVuY29kaW5nXTo6QVNDSUkuR2V0U3RyaW5nKFtJTy5GaWxlXTo6UmVhZEFsbEJ5dGVzKCRleGUpKSB9IGNhdGNoIHt9CiAgICAgICAgJHNjcmlwdDpFeGVUeHRDYWNoZVskc2hhXSA9IEB7IFZlaGljbGVUb2dnbGUgPSAkdC5Db250YWlucygnVmVoaWNsZVRvZ2dsZScpOyBNZW51VG9nZ2xlID0gJHQuQ29udGFpbnMoJ21lbnUgbW9kZSBzd2l0Y2hlZCcpIH0gfQogICAgW2Jvb2xdJHNjcmlwdDpFeGVUeHRDYWNoZVskc2hhXVskdGV4dG9dCn0KZnVuY3Rpb24gVGVzdC1FeGVWZWljdWxvKFtzdHJpbmddJGV4ZSkgeyBUZXN0LUV4ZVRleHRvICRleGUgJ1ZlaGljbGVUb2dnbGUnIH0KIyBEZXZvbHZlIHtPaywgRXJybywgQ2Fycm8sIE1lbnV9OiBFcnJvID0gJycgb3UgImxpbmhhIE46IG1vdGl2byI7IENhcnJvL01lbnUgPSByZXN1bW9zICgnJyBzZSBuw6NvIGhvdXZlcikuCmZ1bmN0aW9uIFRlc3QtQXJxdWl2b1RlY2xhcyhbc3RyaW5nXSRpbmksIFtib29sXSR0ZW1WZWljdWxvLCBbYm9vbF0kdGVtTWVudSA9ICRmYWxzZSkgewogICAgJHIgPSBbb3JkZXJlZF1AeyBPayA9ICR0cnVlOyBFcnJvID0gJyc7IENhcnJvID0gJyc7IE1lbnUgPSAnJyB9CiAgICBpZiAoLW5vdCAkaW5pIC1vciAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRpbmkpKSB7ICRyLk9rID0gJGZhbHNlOyAkci5FcnJvID0gJ2FycXVpdm8gZGUgdGVjbGFzIG7Do28gZW5jb250cmFkbyc7IHJldHVybiBbcHNjdXN0b21vYmplY3RdJHIgfQogICAgJGxpbmhhcyA9IFtJTy5GaWxlXTo6UmVhZEFsbFRleHQoJGluaSwgW1RleHQuRW5jb2RpbmddOjpVVEY4KSAtc3BsaXQgImByP2BuIjsgJHYgPSBAe30KICAgIGZvciAoJGkgPSAwOyAkaSAtbHQgJGxpbmhhcy5Db3VudDsgJGkrKykgewogICAgICAgICRzID0gKCRsaW5oYXNbJGldIC1yZXBsYWNlICcjLiokJywgJycpLlRyaW0oKTsgaWYgKC1ub3QgJHMpIHsgY29udGludWUgfQogICAgICAgICRuID0gJGkgKyAxOyAkcCA9ICRzLkluZGV4T2YoJz0nKQogICAgICAgIGlmICgkcCAtbHQgMSkgeyAkci5PayA9ICRmYWxzZTsgJHIuRXJybyA9ICJsaW5oYSAke259OiBmYWx0YSBvICc9JyI7IGJyZWFrIH0KICAgICAgICAkbm9tZSA9ICRzLlN1YnN0cmluZygwLCAkcCkuVHJpbSgpOyAkdmFsID0gJHMuU3Vic3RyaW5nKCRwICsgMSkuVHJpbSgpCiAgICAgICAgJHZlaWMgPSAkbm9tZSAtbGlrZSAnVmVoaWNsZSonCiAgICAgICAgJG1lbnUgPSAkbm9tZSAtaW4gJ01lbnVUb2dnbGUnLCAnTWVudVN0ZXAnCiAgICAgICAgJG5vbWVPayA9ICgkbm9tZSAtZXEgJ1NlbnNpdGl2aXR5JykgLW9yICgkTW5rQ2FtcG9zIC1jb250YWlucyAkbm9tZSkgLW9yICgkbm9tZSAtaW4gJ1ZlaGljbGVUb2dnbGUnLCAnVmVoaWNsZVN3aXRjaCcsICdWZWhpY2xlLkZyZWUnKSAtb3IgJG1lbnUgLW9yCiAgICAgICAgICAgICAgICAgICgkbm9tZSAtbGlrZSAnVmVoaWNsZS4qJyAtYW5kICRNbmtDYW1wb3MgLWNvbnRhaW5zICRub21lLlN1YnN0cmluZyg4KSkKICAgICAgICBpZiAoLW5vdCAkbm9tZU9rKSB7ICRyLk9rID0gJGZhbHNlOyAkci5FcnJvID0gImxpbmhhICR7bn06IG5vbWUgZGVzY29uaGVjaWRvICckbm9tZSciOyBicmVhayB9CiAgICAgICAgaWYgKCR2ZWljIC1hbmQgLW5vdCAkdGVtVmVpY3VsbykgeyAkci5PayA9ICRmYWxzZTsgJHIuRXJybyA9ICJsaW5oYSAke259OiAnJG5vbWUnIMOpIGRvIG1vZG8gdmXDrWN1bG8sIHF1ZSBlc3RhIHZlcnPDo28gZG8gam9nbyBuw6NvIGNvbmhlY2UiOyBicmVhayB9CiAgICAgICAgaWYgKCRtZW51IC1hbmQgLW5vdCAkdGVtTWVudSkgeyAkci5PayA9ICRmYWxzZTsgJHIuRXJybyA9ICJsaW5oYSAke259OiAnJG5vbWUnIMOpIGRvIG1vZG8gbWVudSwgcXVlIGVzdGEgdmVyc8OjbyBkbyBqb2dvIG7Do28gY29uaGVjZSI7IGJyZWFrIH0KICAgICAgICBpZiAoJG5vbWUgLWVxICdNZW51U3RlcCcpIHsKICAgICAgICAgICAgJGR2ID0gMC4wOyBpZiAoLW5vdCBbZG91YmxlXTo6VHJ5UGFyc2UoJHZhbCwgW0dsb2JhbGl6YXRpb24uTnVtYmVyU3R5bGVzXTo6RmxvYXQsIFtHbG9iYWxpemF0aW9uLkN1bHR1cmVJbmZvXTo6SW52YXJpYW50Q3VsdHVyZSwgW3JlZl0kZHYpIC1vciAkZHYgLWx0IDggLW9yICRkdiAtZ3QgNDAwKSB7ICRyLk9rID0gJGZhbHNlOyAkci5FcnJvID0gImxpbmhhICR7bn06IE1lbnVTdGVwIHByZWNpc2Egc2VyIHVtIG7Dum1lcm8gZGUgOCBhIDQwMCAoY29tIHBvbnRvKSI7IGJyZWFrIH0KICAgICAgICAgICAgY29udGludWUKICAgICAgICB9CiAgICAgICAgaWYgKCRub21lIC1lcSAnU2Vuc2l0aXZpdHknKSB7CiAgICAgICAgICAgICRkID0gMC4wOyBpZiAoLW5vdCBbZG91YmxlXTo6VHJ5UGFyc2UoJHZhbCwgW0dsb2JhbGl6YXRpb24uTnVtYmVyU3R5bGVzXTo6RmxvYXQsIFtHbG9iYWxpemF0aW9uLkN1bHR1cmVJbmZvXTo6SW52YXJpYW50Q3VsdHVyZSwgW3JlZl0kZCkgLW9yICRkIC1sZSAwKSB7ICRyLk9rID0gJGZhbHNlOyAkci5FcnJvID0gImxpbmhhICR7bn06IFNlbnNpdGl2aXR5IHByZWNpc2Egc2VyIHVtIG7Dum1lcm8gbWFpb3IgcXVlIHplcm8gKGNvbSBwb250bykiOyBicmVhayB9CiAgICAgICAgICAgIGNvbnRpbnVlCiAgICAgICAgfQogICAgICAgIGZvcmVhY2ggKCR0IGluIEAoJHZhbCAtc3BsaXQgJywnIHwgRm9yRWFjaC1PYmplY3QgeyAkXy5UcmltKCkgfSB8IFdoZXJlLU9iamVjdCB7ICRfIH0pKSB7CiAgICAgICAgICAgICR0T2sgPSAoJHQgLW1hdGNoICdeW0EtWmEtejAtOV0kJykgLW9yICgkdCAtbWF0Y2ggJ14wW3hYXVswLTlBLUZhLWZdezEsMn0kJykgLW9yICgkTW5rTm9tZXNUZWNsYSAtY29udGFpbnMgJHQpIC1vciAoJHQgLWVxICdDYXBzTG9jaycgLWFuZCAkdGVtVmVpY3VsbykKICAgICAgICAgICAgaWYgKC1ub3QgJHRPaykgeyAkci5PayA9ICRmYWxzZTsgJHIuRXJybyA9ICJsaW5oYSAke259OiB0ZWNsYSBkZXNjb25oZWNpZGEgJyR0JyQoaWYgKCR0IC1lcSAnQ2Fwc0xvY2snKSB7JyAoc8OzIG5hcyB2ZXJzw7VlcyBjb20gbW9kbyB2ZcOtY3VsbyknfSkiOyBicmVhayB9CiAgICAgICAgfQogICAgICAgIGlmICgtbm90ICRyLk9rKSB7IGJyZWFrIH0KICAgICAgICAkdlskbm9tZS5Ub0xvd2VyKCldID0gKCR2YWwgLXNwbGl0ICcsJyB8IEZvckVhY2gtT2JqZWN0IHsgJF8uVHJpbSgpIH0gfCBXaGVyZS1PYmplY3QgeyAkXyB9KSAtam9pbiAnLycKICAgIH0KICAgIGlmICgkci5PayAtYW5kICgkdi5LZXlzIHwgV2hlcmUtT2JqZWN0IHsgJF8gLWxpa2UgJ3ZlaGljbGUuKicgfSkpIHsKICAgICAgICAkcGFydGVzID0gQCgpCiAgICAgICAgaWYgKCR2Wyd2ZWhpY2xlLnJ0J10pIHsgJHBhcnRlcyArPSAiJCgkdlsndmVoaWNsZS5ydCddKSBhY2VsZXJhIiB9OyBpZiAoJHZbJ3ZlaGljbGUubHQnXSkgeyAkcGFydGVzICs9ICIkKCR2Wyd2ZWhpY2xlLmx0J10pIGZyZWlhIiB9CiAgICAgICAgJGMgPSBpZiAoJHBhcnRlcykgeyAiTm8gY2Fycm86ICQoJHBhcnRlcyAtam9pbiAnLCAnKSIgfSBlbHNlIHsgJ05vIGNhcnJvOiBtb2RvIHZlw61jdWxvIGNvbmZpZ3VyYWRvJyB9CiAgICAgICAgaWYgKCR2Wyd2ZWhpY2xldG9nZ2xlJ10pIHsgJGMgKz0gIjsgJCgkdlsndmVoaWNsZXRvZ2dsZSddKSBlbnRyYS9zYWkgZSB0cm9jYSBvIG1vZG8iIH07IGlmICgkdlsndmVoaWNsZXN3aXRjaCddKSB7ICRjICs9ICI7ICQoJHZbJ3ZlaGljbGVzd2l0Y2gnXSkgY29ycmlnZSBvIG1vZG8iIH0KICAgICAgICAkci5DYXJybyA9ICRjICsgJy4nCiAgICB9CiAgICBpZiAoJHIuT2sgLWFuZCAkdlsnbWVudXRvZ2dsZSddKSB7ICRyLk1lbnUgPSAiTWVudXM6ICQoJHZbJ21lbnV0b2dnbGUnXSkgbGlnYS9kZXNsaWdhIG8gbW91c2Ugbm9zIG1lbnVzLiIgfQogICAgW3BzY3VzdG9tb2JqZWN0XSRyCn0KCiMgS2l0IGNvbSAid29ya2VyLnBzMSAtU2Vuc2liaWxpZGFkZSA8bj4iIChjb250cmF0byBjb20gYSBzZXNzw6NvIGRvIGtpdCwgMDIvMTIpOiBvIHdvcmtlciB0cm9jYSBzw7MgYSBsaW5oYSBTZW5zaXRpdml0eSBkbwojIGJpbmRpbmdzLmluaSBkbyBraXQsIGxpbWl0YSBhIGZhaXhhLCByZWN1c2EgY29tIG8gam9nbyBhYmVydG8gZSByZXNwb25kZSBVTUEgbGluaGEgSlNPTiB7b2ssIHNlbnN9IHwge29rOmZhbHNlLCBwb3JxdWV9LgojIE5hIGphbmVsYSByb2RhIGVtIHNlZ3VuZG8gcGxhbm8gKFN0YXJ0LVNlbnNLaXQgKyBSZWNlaXZlLVNlbnNLaXQgbm8gcmVsw7NnaW8gY3VydG8pOyBmb3JhIGRlbGEsIGRpcmV0by4KZnVuY3Rpb24gUmVhZC1TZW5zS2l0KFtzdHJpbmdbXV0kbGluaGFzKSB7CiAgICAkaiA9IEAoJGxpbmhhcykgfCBXaGVyZS1PYmplY3QgeyAiJF8iLlRyaW1TdGFydCgpLlN0YXJ0c1dpdGgoJ3snKSB9IHwgU2VsZWN0LU9iamVjdCAtTGFzdCAxCiAgICBpZiAoLW5vdCAkaikgeyByZXR1cm4gJ28ga2l0IG7Do28gcmVzcG9uZGV1JyB9CiAgICB0cnkgeyAkbyA9ICRqIHwgQ29udmVydEZyb20tSnNvbiB9IGNhdGNoIHsgcmV0dXJuICdyZXNwb3N0YSBkbyBraXQgaWxlZ8OtdmVsJyB9CiAgICBpZiAoLW5vdCAkby5vaykgeyByZXR1cm4gJChpZiAoJG8ucG9ycXVlKSB7IFtzdHJpbmddJG8ucG9ycXVlIH0gZWxzZSB7ICdvIGtpdCByZWN1c291JyB9KSB9CiAgICBpZiAoJG51bGwgLW5lICRvLnNlbnMpIHsgJHNjcmlwdDpTZW5zS2l0R3JhdmFkbyA9IFtkb3VibGVdJG8uc2VucyB9CiAgICAnJwp9CmZ1bmN0aW9uIFN0YXJ0LVNlbnNLaXQoW2RvdWJsZV0kdikgewogICAgaWYgKCRzY3JpcHQ6U2Vuc0pvYiAtYW5kIC1ub3QgJHNjcmlwdDpTZW5zSm9iLlByb2MuSGFzRXhpdGVkKSB7ICRzY3JpcHQ6U2Vuc1BlbmRlbnRlID0gJHY7IHJldHVybiAnJyB9ICAgIyBncmF2YSBvIMO6bHRpbW8gZGVwb2lzCiAgICAkdHh0ViA9ICR2LlRvU3RyaW5nKCcwLiMjIycsIFtHbG9iYWxpemF0aW9uLkN1bHR1cmVJbmZvXTo6SW52YXJpYW50Q3VsdHVyZSkKICAgICRmID0gSm9pbi1QYXRoICRlbnY6VEVNUCAibGF1bmNoZXItc2Vucy0kUElELnR4dCI7IFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZiAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgdHJ5IHsgJHAgPSBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1XaW5kb3dTdHlsZSBIaWRkZW4gLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiAtUmVkaXJlY3RTdGFuZGFyZE91dHB1dCAkZiAtUGFzc1RocnUgLUVycm9yQWN0aW9uIFN0b3AgLUFyZ3VtZW50TGlzdCBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJCgkTC5Xb3JrZXIpYCIiLCAnLVNlbnNpYmlsaWRhZGUnLCAkdHh0VikKICAgICAgICAgIHRyeSB7IFt2b2lkXSRwLkhhbmRsZSB9IGNhdGNoIHt9OyAkc2NyaXB0OlNlbnNKb2IgPSBbcHNjdXN0b21vYmplY3RdQHsgUHJvYyA9ICRwOyBBcnEgPSAkZjsgVmFsb3IgPSAkdiB9OyAnJyB9IGNhdGNoIHsgIm7Do28gY29uc2VndWkgY2hhbWFyIG8ga2l0OiAkKCRfLkV4Y2VwdGlvbi5NZXNzYWdlKSIgfQp9CiMgJG51bGwgZW5xdWFudG8gbsOjbyB0ZXJtaW5vdTsgc2Vuw6NvICcnIChncmF2b3UpIG91IG8gbW90aXZvLgpmdW5jdGlvbiBSZWNlaXZlLVNlbnNLaXQgewogICAgJGpiID0gJHNjcmlwdDpTZW5zSm9iOyBpZiAoLW5vdCAkamIgLW9yIC1ub3QgJGpiLlByb2MuSGFzRXhpdGVkKSB7IHJldHVybiAkbnVsbCB9CiAgICAkc2NyaXB0OlNlbnNKb2IgPSAkbnVsbDsgJHR4dCA9IEAoKQogICAgdHJ5IHsgJGIgPSBbSU8uRmlsZV06OlJlYWRBbGxCeXRlcygkamIuQXJxKQogICAgICAgICAgJHMgPSB0cnkgeyAoTmV3LU9iamVjdCBUZXh0LlVURjhFbmNvZGluZygkZmFsc2UsICR0cnVlKSkuR2V0U3RyaW5nKCRiKSB9IGNhdGNoIHsgW1RleHQuRW5jb2RpbmddOjpHZXRFbmNvZGluZyhbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkN1cnJlbnRDdWx0dXJlLlRleHRJbmZvLk9FTUNvZGVQYWdlKS5HZXRTdHJpbmcoJGIpIH0KICAgICAgICAgICR0eHQgPSAkcyAtc3BsaXQgImByP2BuIiB9IGNhdGNoIHt9CiAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJGpiLkFycSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgUmVhZC1TZW5zS2l0ICR0eHQKfQojIERldm9sdmUgJycgc2UgZ3Jhdm91LCBzZW7Do28gbyBtb3Rpdm8uCmZ1bmN0aW9uIFNldC1TZW5zTW5rKFtkb3VibGVdJHYpIHsKICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgewogICAgICAgIGlmICgtbm90ICRMLlRlbVNlbnMpIHsgcmV0dXJuICdlc3RlIGtpdCBhaW5kYSBuw6NvIGdyYXZhIGEgdmVsb2NpZGFkZScgfQogICAgICAgICRzID0gQCgpOyB0cnkgeyAkcyA9IEludm9rZS1Xb3JrZXJVdGY4IEAoJy1TZW5zaWJpbGlkYWRlJywgJHYuVG9TdHJpbmcoJzAuIyMjJywgW0dsb2JhbGl6YXRpb24uQ3VsdHVyZUluZm9dOjpJbnZhcmlhbnRDdWx0dXJlKSkgfSBjYXRjaCB7fQogICAgICAgIHJldHVybiAoUmVhZC1TZW5zS2l0ICRzKQogICAgfQogICAgJGluaSA9IEdldC1NbmtJbmlQYXJhICRMLkV4ZVVuaWNvOyBpZiAoLW5vdCAkaW5pIC1vciAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRpbmkpKSB7IHJldHVybiAnbsOjbyBhY2hlaSBvIGFycXVpdm8gZGUgdGVjbGFzJyB9CiAgICAjIHPDsyBvIGpvZ28gZGEgcGVzc29hIGzDqiBvIGFycXVpdm8gZGUgdGVjbGFzIChhcyBtZWRpw6fDtWVzIG7Do28gdXNhbSBtb3VzZSBlIHRlY2xhZG8pOiByZWN1c2Egc8OzIHF1YW5kbyDDqSBlbGEgam9nYW5kbwogICAgIyAodHJpbmNvICJ1c3VhcmlvIGpvZ2FuZG/igKYiLCBxdWUgbyBsYXVuY2hlciBlIG9zIGpvZ2FyLSoucHMxIGdyYXZhbSkKICAgICR0ciA9IGlmICgkTC5UcmluY28pIHsgR2V0LUNvbnRlbnQgLUxpdGVyYWxQYXRoICRMLlRyaW5jbyAtUmF3IC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlIH0gZWxzZSB7ICcnIH0KICAgIGlmICgkdHIgLWFuZCAkdHIuU3RhcnRzV2l0aCgndXN1YXJpbyBqb2dhbmRvJykgLWFuZCAoR2V0LVByb2Nlc3MgdmljdG9yeSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSkpIHsgcmV0dXJuICdvIGpvZ28gZXN0w6EgYWJlcnRvOiBmZWNoZS1vIHBhcmEgZ3JhdmFyIChvIGFycXVpdm8gw6kgbGlkbyBhbyBhYnJpciknIH0KICAgICR2ID0gW01hdGhdOjpNaW4oJFNlbnNNYXgsIFtNYXRoXTo6TWF4KCRTZW5zTWluLCBbTWF0aF06OlJvdW5kKCR2IC8gJFNlbnNQYXNzbykgKiAkU2Vuc1Bhc3NvKSkKICAgICR0eHRWID0gJHYuVG9TdHJpbmcoJzAuIyMjJywgW0dsb2JhbGl6YXRpb24uQ3VsdHVyZUluZm9dOjpJbnZhcmlhbnRDdWx0dXJlKQogICAgdHJ5IHsKICAgICAgICAkYiA9IFtJTy5GaWxlXTo6UmVhZEFsbEJ5dGVzKCRpbmkpCiAgICAgICAgJGJvbSA9ICRiLkxlbmd0aCAtZ2UgMyAtYW5kICRiWzBdIC1lcSAweEVGIC1hbmQgJGJbMV0gLWVxIDB4QkIgLWFuZCAkYlsyXSAtZXEgMHhCRgogICAgICAgICR0ID0gKE5ldy1PYmplY3QgVGV4dC5VVEY4RW5jb2RpbmcoJGZhbHNlLCAkdHJ1ZSkpLkdldFN0cmluZygkYiwgJChpZiAoJGJvbSkgeyAzIH0gZWxzZSB7IDAgfSksICRiLkxlbmd0aCAtICQoaWYgKCRib20pIHsgMyB9IGVsc2UgeyAwIH0pKQogICAgICAgICRubCA9IGlmICgkdC5Db250YWlucygiYHJgbiIpKSB7ICJgcmBuIiB9IGVsc2UgeyAiYG4iIH0KICAgICAgICAkbm92byA9IGlmIChbcmVnZXhdOjpJc01hdGNoKCR0LCAkUmVnZXhTZW5zKSkgeyBbcmVnZXhdOjpSZXBsYWNlKCR0LCAkUmVnZXhTZW5zLCB7IHBhcmFtKCRtKSAkbS5Hcm91cHNbMV0uVmFsdWUgKyAkdHh0ViB9LCAnTm9uZScpIH0KICAgICAgICAgICAgICAgIGVsc2UgeyAkdC5UcmltRW5kKCJgciIsICJgbiIpICsgIiRubCR7bmx9U2Vuc2l0aXZpdHkgPSAkdHh0ViRubCIgfQogICAgICAgIGlmICgkbm92byAtY2VxICR0KSB7IHJldHVybiAnJyB9CiAgICAgICAgJGJhayA9ICIkaW5pLmJhayI7IGlmICgtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRiYWspKSB7IENvcHktSXRlbSAtTGl0ZXJhbFBhdGggJGluaSAtRGVzdGluYXRpb24gJGJhayB9CiAgICAgICAgW0lPLkZpbGVdOjpXcml0ZUFsbFRleHQoJGluaSwgJG5vdm8sIChOZXctT2JqZWN0IFRleHQuVVRGOEVuY29kaW5nKCRib20pKSkKICAgICAgICAnJwogICAgfSBjYXRjaCB7ICJuw6NvIGNvbnNlZ3VpIGdyYXZhcjogJCgkXy5FeGNlcHRpb24uTWVzc2FnZSkiIH0KfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IHBlcmZpbCBzdWdlcmlkbyAoc8OzIHN1Z2VzdMOjbzsgbnVuY2EgdHJvY2Egc296aW5obykKZnVuY3Rpb24gR2V0LU1lbW9yaWFzIHsKICAgIGlmICgkZW52OkxBVU5DSEVSX01FTV9GSU5HSURBKSB7ICR2ID0gJGVudjpMQVVOQ0hFUl9NRU1fRklOR0lEQSAtc3BsaXQgJywnOyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XUB7IFZyYW1HQiA9IFtkb3VibGVdJHZbMF07IFJhbUdCID0gW2RvdWJsZV0kdlsxXSB9IH0gICAjIHRlc3RlczogInZyYW0scmFtIiBlbSBHQgogICAgJHJhbSA9IDA7IHRyeSB7ICRyYW0gPSBbbWF0aF06OlJvdW5kKChHZXQtQ2ltSW5zdGFuY2UgV2luMzJfQ29tcHV0ZXJTeXN0ZW0gLUVycm9yQWN0aW9uIFN0b3ApLlRvdGFsUGh5c2ljYWxNZW1vcnkgLyAxR0IsIDEpIH0gY2F0Y2gge30KICAgICR2cmFtID0gMAogICAgR2V0LUNoaWxkSXRlbSAnSEtMTTpcU1lTVEVNXEN1cnJlbnRDb250cm9sU2V0XENvbnRyb2xcQ2xhc3NcezRkMzZlOTY4LWUzMjUtMTFjZS1iZmMxLTA4MDAyYmUxMDMxOH0nIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlIHwgRm9yRWFjaC1PYmplY3QgewogICAgICAgICR2ID0gKEdldC1JdGVtUHJvcGVydHkgLUxpdGVyYWxQYXRoICRfLlBTUGF0aCAtTmFtZSAnSGFyZHdhcmVJbmZvcm1hdGlvbi5xd01lbW9yeVNpemUnIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlKS4nSGFyZHdhcmVJbmZvcm1hdGlvbi5xd01lbW9yeVNpemUnCiAgICAgICAgaWYgKCR2IC1pcyBbYnl0ZVtdXSkgeyAkYiA9IE5ldy1PYmplY3QgYnl0ZVtdIDg7IFtBcnJheV06OkNvcHkoJHYsICRiLCBbTWF0aF06Ok1pbig4LCAkdi5MZW5ndGgpKTsgJHYgPSBbQml0Q29udmVydGVyXTo6VG9VSW50NjQoJGIsIDApIH0KICAgICAgICBpZiAoJHYpIHsgJGcgPSBbbWF0aF06OlJvdW5kKFtkb3VibGVdJHYgLyAxR0IsIDEpOyBpZiAoJGcgLWd0ICR2cmFtKSB7ICR2cmFtID0gJGcgfSB9IH0KICAgIFtwc2N1c3RvbW9iamVjdF1AeyBSYW1HQiA9ICRyYW07IFZyYW1HQiA9ICR2cmFtIH0KfQojIEF2aXNvIGRlIHJlcXVpc2l0b3MgKGtpdCAyMiwgY29tYmluYWRvIGNvbSBhIHNlc3PDo28gZG8ga2l0KTogYWJhaXhvIGRvIHF1ZSBqw6EgZm9pIHRlc3RhZG8gKHBsYWNhIGRlIDggR0IsIDMyIEdCIGRlIFJBTSkKIyBvIGpvZ28gcG9kZSBmaWNhciBtdWl0byBsZW50byBvdSBwZXJkZXIgYSBwbGFjYS4gTsOjbyBibG9xdWVpYS4gU2UgbyBraXQgbWFuZGFyIHJlcXthYmFpeG9fbWluLCBhdmlzb30gbm8gLUpvZ2FyT3Bjb2VzLAojIHZhbGUgbyBkZWxlOyBzZW7Do28sIGEgbGVpdHVyYSBkYXF1aSAobWFyZ2VtOiA8IDcsNSBHaUIgZGUgdsOtZGVvIG91IDwgMzAgR2lCIGRlIFJBTTsgVlJBTSBpbGVnw612ZWwgPSBuw6NvIGF2aXNhKS4KZnVuY3Rpb24gR2V0LUF2aXNvUmVxdWlzaXRvcyB7CiAgICAkayA9IEdldC1PcGNvZXNLaXQKICAgIGlmICgkayAtYW5kICRrLnJlcSkgeyBpZiAoJGsucmVxLmFiYWl4b19taW4pIHsgcmV0dXJuICQoaWYgKCRrLnJlcS5hdmlzbykgeyBbc3RyaW5nXSRrLnJlcS5hdmlzbyB9IGVsc2UgeyAnQXRlbsOnw6NvOiBvIHNldSBQQyBlc3TDoSBhYmFpeG8gZG8gcXVlIGrDoSB0ZXN0YW1vcy4nIH0pIH0gZWxzZSB7IHJldHVybiAnJyB9IH0KICAgIGlmICgtbm90ICRzY3JpcHQ6TWVtKSB7ICRzY3JpcHQ6TWVtID0gR2V0LU1lbW9yaWFzIH0KICAgICRtID0gJHNjcmlwdDpNZW0KICAgIGlmICgkbS5WcmFtR0IgLWxlIDApIHsgcmV0dXJuICcnIH0KICAgIGlmICgkbS5WcmFtR0IgLWdlIDcuNSAtYW5kICRtLlJhbUdCIC1nZSAzMCkgeyByZXR1cm4gJycgfQogICAgIkF0ZW7Dp8OjbzogbyBzZXUgUEMgZXN0w6EgYWJhaXhvIGRvIHF1ZSBqw6EgdGVzdGFtb3MgKHBsYWNhIGRlIDggR0IsIDMyIEdCIGRlIFJBTSkuIE8gam9nbyBwb2RlIGZpY2FyIG11aXRvIGxlbnRvIG91IGZlY2hhciBzb3ppbmhvLiBWb2PDqiBwb2RlIHRlbnRhciBtZXNtbyBhc3NpbS5gcmBuRXN0ZSBQQzogJChbbWF0aF06OlJvdW5kKCRtLlZyYW1HQikpIEdCIGRlIHbDrWRlbywgJChbbWF0aF06OlJvdW5kKCRtLlJhbUdCKSkgR0IgZGUgUkFNLiIKfQpmdW5jdGlvbiBHZXQtVGV4dG9QZXJmaWwgewogICAgaWYgKC1ub3QgJHNjcmlwdDpNZW0pIHsgJHNjcmlwdDpNZW0gPSBHZXQtTWVtb3JpYXMgfQogICAgJG0gPSAkc2NyaXB0Ok1lbTsgJHRlbSA9ICIkKFttYXRoXTo6Um91bmQoJG0uVnJhbUdCKSkgR0IgZGUgdsOtZGVvLCAkKFttYXRoXTo6Um91bmQoJG0uUmFtR0IpKSBHQiBkZSBSQU0iCiAgICBpZiAoJG0uVnJhbUdCIC1nZSAxMS41IC1hbmQgJG0uUmFtR0IgLWdlIDMwKSB7IHJldHVybiAiU3VnZXJpZG86IFNlcmllcyBTLiBYIHBvc3PDrXZlbCBhcXVpICgkdGVtKSwgbWFzIGhvamUgYmVtIG1haXMgbGVudG8uIiB9CiAgICAiU3VnZXJpZG86IFNlcmllcyBTLiBPIFggcGVkZSAxMiBHQiBkZSB2w61kZW8gZSAzMiBHQiBkZSBSQU0gKGFxdWk6ICR0ZW0pLiIKfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IHRleHRvcwokVHh0UmVkZU1wQm90ID0gJ1Rlc3RlIG5lc3RlIFBDOiBuYWRhIHNhaSBkZXN0ZSBQQy4gTyBzZXJ2aWRvciBkbyBtdWx0aXBsYXllciBlIG8gYm90IHJvZGFtIGFxdWkgbWVzbW8gKDEyNy4wLjAuMSwgc8OzIGRlbnRybyBkbyBQQyk7IG8gYm90IGFwYXJlY2UgYW8gc2V1IGxhZG8gZSBzZWd1ZSB2b2PDqi4gRmVjaGFyIG8gam9nbyBlbmNlcnJhIG8gc2Vydmlkb3IgZSBvIGJvdC4nCiRUeHRFeE1wQm90ID0gJ0V4cGVyaW1lbnRhbCAobXVsdGlwbGF5ZXIgdjIpOiB1bSBwZXJzb25hZ2VtIGFwYXJlY2UgcGVydG8gKG8gcHJpbWVpcm8gcG9kZSBsZXZhciBhbGd1bnMgc2VndW5kb3MpIGUgYWNvbXBhbmhhIHZvY8OqLiBEZSBjYXJybywgbyBib3QgdXNhIHVtIGNhcnJvIFBBUkFETyBwZXJ0byBkZSB2b2PDqjsgc2UgbsOjbyBob3V2ZXIgbmVuaHVtLCBlbGUgbsOjbyBhcGFyZWNlLicKJFR4dFJlZGVNcCA9ICdFc3RlIMOpIG8gw7puaWNvIG1vZG8gcXVlIHVzYSBhIHJlZGU6IGVucXVhbnRvIG8gam9nbyBlc3RpdmVyIGFiZXJ0bywgbyBzZXUgbm9tZSBlIGEgcG9zacOnw6NvL3ZlbG9jaWRhZGUgZG8gc2V1IHBlcnNvbmFnZW0gKDEwIHZlemVzIHBvciBzZWd1bmRvKSB2w6NvIHBhcmEgbyBzZXJ2aWRvciBkbyBtdWx0aXBsYXllciBkbyBwcm9qZXRvLCBxdWUgc8OzIHJlcGFzc2EgYW9zIG91dHJvcyBqb2dhZG9yZXMuIEVtIEpvZ2FyIGUgbmEgZmlsYSBkZSB0ZXN0ZXMgbyBqb2dvIHJvZGEgc2VtIHJlZGUuJwokVHh0S2l0U2Vydmlkb3IgPSAnTyBraXQsIGVtIHF1YWxxdWVyIG1vZG8sIGZhbGEgY29tIG8gc2Vydmlkb3IgZGUgdGVzdGVzIGRvIHByb2pldG86IHBlZ2EgYSB2ZXJzw6NvIGEgdXNhciBlLCBxdWFuZG8gbyBqb2dvIGZlY2hhLCBtYW5kYSBvIHJlZ2lzdHJvIGRhIHNlc3PDo28gKHNlbSBhcnF1aXZvcyBzZXVzKS4nCiRUeHRGaWxhQXBvaW8gPSAnRW1wcmVzdGEgZXN0ZSBQQyBwYXJhIHJvZGFyIG1lZGnDp8O1ZXMgZG8gcHJvamV0byBlbnF1YW50byB2b2PDqiBuw6NvIGpvZ2EuJwokVHh0QWp1ZGEgPSAnTmEgZmlsYSwgZXN0ZSBQQyBwZWdhIG1lZGnDp8O1ZXMgZG8gcHJvamV0byAobyBtZXNtbyBxdWUgbyBpbmljaWFyLmNtZCBkbyBraXQpOiBhYnJlIG8gam9nbyBzb3ppbmhvIG51bWEgY2VuYSBmaXhhLCBtZWRlIHBvciB1bnMgNSBtaW51dG9zIGUgZmVjaGEsIHNlbSBzb20uIEVucXVhbnRvIG1lZGUsIG8gUEMgZmljYSBvY3VwYWRvOyBzZSB2b2PDqiBhYnJpciBvIGpvZ28sIGVsZSBlc3BlcmEgYSBtZWRpw6fDo28gYWNhYmFyIChhdMOpIHVucyA2IG1pbnV0b3MpIGUgYXMgbWVkacOnw7VlcyBmaWNhbSBlbSBwYXVzYSBlbnF1YW50byB2b2PDqiBqb2dhLicKJFR4dEFqdWRhRW52aW8gPSAnTyBxdWUgw6kgZW52aWFkbywgcG9yIG1lZGnDp8OjbzogbsO6bWVyb3MgZGUgZGVzZW1wZW5obyAobXMgcG9yIHF1YWRybywgdGVtcG8gZGUgR1BVKSwgYXMgw7psdGltYXMgbGluaGFzIGRvIGxvZywgdHLDqnMgcHJpbnRzIHPDsyBkYSBqYW5lbGEgZG8gam9nbywgYSBjb25maWd1cmHDp8OjbyBkbyB0ZXN0ZSBlIGEgZmljaGEgZGEgbcOhcXVpbmEgKHBsYWNhLCBtZW3Ds3JpYSBkZSB2w61kZW8sIGRyaXZlciwgcHJvY2Vzc2Fkb3IsIFJBTSwgdmVyc8OjbyBkbyBXaW5kb3dzLCB0aXBvIGRlIGRpc2NvIGUgcmVzb2x1w6fDo28pLiBOw6NvIHNhaSBuZW5odW0gYXJxdWl2byBzZXUgbmVtIGRvIGpvZ28sIG5lbSBvIG5vbWUgZGUgdXN1w6FyaW8gb3UgZG8gY29tcHV0YWRvci4nCgojIFRlbGEgZGUgZW50cmFkYSBzZW0gY29udml0ZSAoa2l0IDE4OyB0ZXh0byBjb21iaW5hZG8gY29tIG8ga2l0LCBraXQtbW9kby1hYmVydG8tcHJvcG9zdGEubWQgaXRlbSA2KQokVHh0QWJlcnRvVGl0dWxvID0gJ0FqdWRhciBhIG90aW1pemFyIG8gR1RBIFZJIG5vIFBDJwokVHh0QWJlcnRvID0gIkVucXVhbnRvIGVzdGEgb3DDp8OjbyBlc3RpdmVyIGxpZ2FkYSwgbyBzZXUgUEMgcm9kYSBtZWRpw6fDtWVzIGF1dG9tw6F0aWNhcyBkbyBqb2dvIGUgbWFuZGEgb3MgbsO6bWVyb3MgcGFyYSBvIG5vc3NvIHNlcnZpZG9yLmByYG5gcmBuIiArCiAgICAiTyBxdWUgw6kgZW52aWFkbzogbW9kZWxvIGRhIHBsYWNhIGRlIHbDrWRlbywgZG8gcHJvY2Vzc2Fkb3IgZSBxdWFudGlkYWRlIGRlIG1lbcOzcmlhOyB2ZXJzw6NvIGRvIFdpbmRvd3MgZSBkbyBkcml2ZXIgZGUgdsOtZGVvOyBvcyBuw7ptZXJvcyBkZSBkZXNlbXBlbmhvIGRlIGNhZGEgbWVkacOnw6NvOyB0csOqcyBpbWFnZW5zIHPDsyBkYSBqYW5lbGEgZG8gam9nbywgcmVkdXppZGFzLmByYG5gcmBuIiArCiAgICAiTyBxdWUgbsOjbyDDqSBlbnZpYWRvOiBzZXUgbm9tZSwgbm9tZSBkZSB1c3XDoXJpbyBkbyBXaW5kb3dzLCBub21lIGRvIGNvbXB1dGFkb3IsIHNldXMgYXJxdWl2b3MsIGNhbWluaG9zIGRlIHBhc3Rhcy4gTyBzZXUgUEMgw6kgaWRlbnRpZmljYWRvIHPDsyBwb3IgdW0gY8OzZGlnbyBhbGVhdMOzcmlvIGNyaWFkbyBhZ29yYS5gcmBuYHJgbiIgKwogICAgIlZvY8OqIHBvZGUgc2FpciBhIHF1YWxxdWVyIG1vbWVudG8gbm8gYm90w6NvIFNhaXIgZGEgZmlsYTogYSBtZWRpw6fDo28gZW0gYW5kYW1lbnRvIHRlcm1pbmEgZSBuYWRhIG1haXMgw6kgZW52aWFkby4iCiRKb2dvRXhlID0gJ2dhbWVfc2NhcmxldHRfbWFzdGVyLmV4ZScKIyBDw7NkaWdvcyBkZSBzYcOtZGEgZGUgIndvcmtlci5wczEgLUFnZW50ZSBhYnJpciIgKGNvbnRyYXRvIGRvIGtpdCAxOCkuCmZ1bmN0aW9uIEdldC1UZXh0b0FicmlyKFtpbnRdJGMpIHsKICAgIHN3aXRjaCAoJGMpIHsKICAgICAgICAwIHsgJ1Byb250bzogbyBraXQgbGlnb3UgZSBlc3TDoSBwZWRpbmRvIG8gY8OzZGlnbyBkZXN0ZSBQQyBhbyBzZXJ2aWRvci4gQWNvbXBhbmhlIG8gZXN0YWRvIG5lc3RhIGFiYS4nIH0KICAgICAgICAzIHsgIkZhbHRhIGEgcGFzdGEgZG8gam9nbyAoYSBxdWUgdGVtIG8gJEpvZ29FeGUpLiBDbGlxdWUgZW0gRW50cmFyIG5hIGZpbGEgZGUgbm92byBlIGVzY29saGEgYSBwYXN0YS4iIH0KICAgICAgICAjIDQgZSA1IG7Do28gdsOqbSBkbyBraXQgMTggKGZlY2hhZG8vZXNwZXJhIGNoZWdhbSBwZWxvIGVzdGFkbyk7IGZpY2FtIHBvciBzZWd1cmFuw6dhLgogICAgICAgIDQgeyAnQXMgaW5zY3Jpw6fDtWVzIHNlbSBjb252aXRlIGVzdMOjbyBmZWNoYWRhcyBhZ29yYS4gVGVudGUgbWFpcyB0YXJkZSwgb3UgZW50cmUgY29tIHVtIGNvbnZpdGUuJyB9CiAgICAgICAgNSB7ICdNdWl0YSBnZW50ZSBwYXJ0aWNpcGFuZG8gYWdvcmE6IGVzdGUgUEMgZmljb3UgbmEgbGlzdGEgZGUgZXNwZXJhIGUgbyBraXQgdGVudGEgZGUgbm92byBzb3ppbmhvIGEgY2FkYSAzMCBtaW51dG9zLicgfQogICAgICAgIGRlZmF1bHQgeyAiTyBraXQgbsOjbyBjb25zZWd1aXUgaW5zY3JldmVyIGVzdGUgUEMgKGPDs2RpZ28gJGMpLiBUZW50ZSBkZSBub3ZvIG1haXMgdGFyZGUuIiB9CiAgICB9Cn0KCmZ1bmN0aW9uIEdldC1SZXN1bW8oJHIpIHsKICAgICRvID0gJHIuT3Bjb2VzCiAgICBpZiAoJG8uTW9kbyAtZXEgJ2NvbXBvbmVudGVzJykgewogICAgICAgICRwcyA9IEdldC1Fc3RhZG9QYWNvdGVzCiAgICAgICAgcmV0dXJuICgoJFBhY290ZXMuVmFsdWVzIHwgRm9yRWFjaC1PYmplY3QgeyAiJCgkXy5DdXJ0byk6ICQoR2V0LVRleHRvUGFjb3RlICRfICRwc1skXy5JZF0pIiB9KSAtam9pbiAiYHJgbiIpICsKICAgICAgICAgICAgImByYG5Tw7MgYmFpeGEgcXVhbmRvIHZvY8OqIGNsaWNhIGVtIEJhaXhhciBlIGFjZWl0YSBhIGxpY2Vuw6dhIGRvIGZhYnJpY2FudGUuIgogICAgfQogICAgaWYgKCRvLk1vZG8gLWVxICdhanVkYXInKSB7CiAgICAgICAgJGUgPSBHZXQtRXN0YWRvQWp1ZGEKICAgICAgICBpZiAoLW5vdCAkZS5EaXNwb25pdmVsKSB7IHJldHVybiAiRmlsYSBkZSB0ZXN0ZXMgaW5kaXNwb27DrXZlbDogJCgkZS5Qb3JxdWUpLiIgfQogICAgICAgICR0ID0gJGUuVGV4dG8KICAgICAgICBpZiAoJGUuQWNhbyAtZXEgJ3NhaXInIC1hbmQgJGUuTWVkaW5kbykgeyAkdCArPSAiYHJgbk8gUEMgZXN0w6Egb2N1cGFkbyBjb20gYSBtZWRpw6fDo28uIFNhaXIgZGEgZmlsYSBlc3BlcmEgZWxhIHRlcm1pbmFyIChhdMOpIHVucyA2IG1pbnV0b3MpIGUgbsOjbyBwZXJkZSBuYWRhLiIgfQogICAgICAgIGlmICgkZS5Ob3ZvKSB7ICR0ICs9ICJgcmBuUHJpbWVpcmEgdmV6OiBFbnRyYXIgbmEgZmlsYSBtb3N0cmEgbyBxdWUgw6kgZW52aWFkbyBlIHBlcmd1bnRhIHNlIHZvY8OqIHF1ZXIgcGFydGljaXBhciAoc2VtIGNvbnZpdGUsIG91IGNvbSB1bSBjb252aXRlKS4iIH0KICAgICAgICBlbHNlaWYgKC1ub3QgJGUuQ29uZmlndXJhZG8pIHsgJHQgKz0gImByYG5QcmltZWlyYSB2ZXo6IGEgamFuZWxhIGRvIGtpdCB2YWkgcGVkaXIgYSBwYXN0YSBkbyBqb2dvLCBhIHBhc3RhIGRlIHRyYWJhbGhvIGUgbyBjb252aXRlLiIgfQogICAgICAgIGlmICgkZS5FcnJvKSB7ICR0ICs9ICJgcmBuw5psdGltbyBlcnJvOiAkKCRlLkVycm8pIiB9CiAgICAgICAgcmV0dXJuICR0CiAgICB9CiAgICBpZiAoVGVzdC1LaXRPcGNvZXMpIHsKICAgICAgICAkayA9IEdldC1PcGNvZXNLaXQKICAgICAgICAkaW1nID0gc3dpdGNoICgkby5VcHNjYWxpbmcpIHsgJ3Byb3ByaWEnIHsgJ2VzY2FsYSBwcsOzcHJpYSAyLzMnIH0gJ2NoZWlhJyB7ICdyZXNvbHXDp8OjbyBjaGVpYScgfSAncXVhbGl0eScgeyAnRExTUyBRdWFsaWRhZGUnIH0gJ2JhbGFuY2VkJyB7ICdETFNTIEVxdWlsaWJyYWRvJyB9ICdwZXJmb3JtYW5jZScgeyAnRExTUyBEZXNlbXBlbmhvJyB9IH0KICAgICAgICAkdCA9ICIkKGlmICgkby5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7Ik1VTFRJUExBWUVSIGNvbW8gJyQoJG8uTm9tZSknIMK3ICJ9KVNlcmllcyAkKCRvLkNvbnNvbGUpIMK3ICRpbWcgwrcgcmF5IHRyYWNpbmcgJChpZiAoJG8uUlQgLWVxICcxJykgeydMSUdBRE8nfSBlbHNlIHsnZGVzbGlnYWRvJ30pIMK3IHNvbSAkKGlmICgkby5Tb20gLWVxICcxJykgeydsaWdhZG8nfSBlbHNlIHsnbXVkbyd9KSIKICAgICAgICBpZiAoJG8uRkcgLWVxICcxJykgeyAkdCArPSAiIMK3IGdlcmFyIHF1YWRyb3MgMngkKGlmICgkby5GR0RlYnVnIC1lcSAnMScpIHsnIChmcHMgbm8gdMOtdHVsbyknfSkiIH0KICAgICAgICBpZiAoJG8uTW5rIC1lcSAnMScpIHsgJHQgKz0gJyDCtyBtb3VzZSBlIHRlY2xhZG8nIH0KICAgICAgICAkdCArPSAiYHJgblZlcnPDo286ICQoJGsuZXhlKSwgZGVmaW5pZGEgcG9yIHF1ZW0gb3JnYW5pemEgb3MgdGVzdGVzIChvIGtpdCBiYWl4YSBlIGNvbmZlcmUgc296aW5obykuIgogICAgICAgIGlmICgkci5Ob3RhcykgeyAkdCArPSAiYHJgbiIgKyAoJHIuTm90YXMgLWpvaW4gJyAnKSB9CiAgICAgICAgJGF2ID0gR2V0LUF2aXNvSGRkOyBpZiAoJGF2KSB7ICR0ICs9ICJgcmBuJGF2IiB9CiAgICAgICAgcmV0dXJuICR0CiAgICB9CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsKICAgICAgICAkdCA9IGlmICgkby5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7ICJNdWx0aXBsYXllciBjb21vICckKCRvLk5vbWUpJyIgfSBlbHNlIHsgJ0pvZ2FyJyB9CiAgICAgICAgJHQgKz0gJzogdmVyc8OjbyBwYXJhIGpvZ2FyIGRlZmluaWRhIHBvciBxdWVtIG9yZ2FuaXphIG9zIHRlc3RlcyAobyBraXQgYmFpeGEgZSBjb25mZXJlIHNvemluaG8pLicKICAgICAgICAkdCArPSAiYHJgblNlIHVtYSBtZWRpw6fDo28gZXN0aXZlciByb2RhbmRvLCBvIGpvZ28gYWJyZSBxdWFuZG8gZWxhIGFjYWJhciAoYXTDqSB1bnMgNiBtaW51dG9zKS4iCiAgICAgICAgcmV0dXJuICR0CiAgICB9CiAgICAkYyA9IEdldC1DaGFtYWRhICRvCiAgICAkaW1nID0gc3dpdGNoICgkby5VcHNjYWxpbmcpIHsgJ3Byb3ByaWEnIHsgJ2VzY2FsYSBwcsOzcHJpYSAyLzMnIH0gJ2NoZWlhJyB7ICdyZXNvbHXDp8OjbyBjaGVpYScgfSAncXVhbGl0eScgeyAnRExTUyBRdWFsaWRhZGUnIH0gJ2JhbGFuY2VkJyB7ICdETFNTIEVxdWlsaWJyYWRvJyB9ICdwZXJmb3JtYW5jZScgeyAnRExTUyBEZXNlbXBlbmhvJyB9IH0KICAgICRtcFQgPSBpZiAoJG8uTXBNb2RvIC1lcSAnYm90JykgeyAiVEVTVEUgQ09NIEJPVCAoJChHZXQtVGV4dG9Cb3QgJG8uTXBCb3QpKSwgc2VtIHJlZGUiIH0gZWxzZSB7ICJNVUxUSVBMQVlFUiBPTkxJTkUgJChpZiAoVGVzdC1PbmxpbmVWMikgeyd2Mid9IGVsc2Ugeyd2MSd9KSIgfQogICAgJHQgPSAiJChpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgeyIkbXBUIGNvbW8gJyQoJG8uTm9tZSknIMK3ICJ9KVNlcmllcyAkKCRvLkNvbnNvbGUpIMK3ICRpbWcgwrcgcmF5IHRyYWNpbmcgJChpZiAoJG8uUlQgLWVxICcxJykgeydMSUdBRE8nfSBlbHNlIHsnZGVzbGlnYWRvJ30pIMK3IHNvbSAkKGlmICgkYy5Db21Tb20pIHsnbGlnYWRvJ30gZWxzZSB7J211ZG8nfSkiCiAgICBpZiAoJG8uRkcgLWVxICcxJykgeyAkdCArPSAiYHJgbkdlcmHDp8OjbyBkZSBxdWFkcm9zIDJ4OiAkKCRyLlN1cG9ydGUuRmdUaXBvKSQoaWYgKCRvLkZHRGVidWcgLWVxICcxJykgeycgwrcgZnBzIHJlYWwgw5cgZ2VyYWRvIG5vIHTDrXR1bG8nfSkiIH0KICAgIGlmICgkby5DaGFvIC1lcSAnMScpIHsgJHQgKz0gJyDCtyBDSMODTyBBTFRFUk5BVElWTyAoZXhwZXJpbWVudGFsOiByaXNjbyBkZSBwZXJkZXIgYSBwbGFjYSBuYSBlbnRyYWRhIGRvIG11bmRvKScgfQogICAgaWYgKCRvLk1uayAtZXEgJzEnKSB7ICR0ICs9ICcgwrcgbW91c2UgZSB0ZWNsYWRvIChjdXJzb3IgcHJlc287IEFsdC1UYWIgc29sdGEpJyB9CiAgICAkdCArPSAiYHJgblZlcnPDo286ICQoJGMuQnVpbGQpICAoJCgkYy5FeGUpKSIKICAgIGlmICgkci5Ob3RhcykgeyAkdCArPSAiYHJgbiIgKyAoJHIuTm90YXMgLWpvaW4gJyAnKSB9CiAgICAkYXYgPSBHZXQtQXZpc29IZGQ7IGlmICgkYXYpIHsgJHQgKz0gImByYG4kYXYiIH0KICAgICR0Cn0KCmZ1bmN0aW9uIEZvcm1hdC1TaW11bGFjYW8oJHIpIHsKICAgICRvID0gJHIuT3Bjb2VzCiAgICAkbGluaGFzID0gQCgiTGF5b3V0OiAgICQoJEwuVGlwbykkKGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyIgKGtpdCAkKCRMLlZlcnNhbyksIHBhc3RhICQoJEwuUmFpeikpIn0pIiwgIk1vZG86ICAgICAkKCRvLk1vZG8pIikKICAgIGlmICgkby5Nb2RvIC1pbiAnam9nYXInLCAnbXVsdGlwbGF5ZXInLCAnYWp1ZGFyJykgewogICAgICAgICRhdlIgPSBHZXQtQXZpc29SZXF1aXNpdG9zCiAgICAgICAgJGxpbmhhcyArPSAiUmVxdWlzaXRvczogJChpZiAoJGF2UikgeyJBQkFJWE8gZG8gdGVzdGFkbzogYW50ZXMgZGUgJChpZiAoJG8uTW9kbyAtZXEgJ2FqdWRhcicpIHsnZW50cmFyIG5hIGZpbGEnfSBlbHNlIHsnam9nYXInfSkgYSBqYW5lbGEgcGVyZ3VudGEgWyQoaWYgKCRvLk1vZG8gLWVxICdhanVkYXInKSB7J0VudHJhcid9IGVsc2UgeydKb2dhcid9KSBtZXNtbyBhc3NpbSB8IENhbmNlbGFyXSAodW1hIHZleiBwb3IgYWJlcnR1cmEpOiAiICsgKCRhdlIgLXJlcGxhY2UgImByYG4iLCAnICcpfSBlbHNlIHsnb2sgKHNlbSBhdmlzbyknfSkiCiAgICB9CiAgICBpZiAoJG8uTW9kbyAtZXEgJ2NvbXBvbmVudGVzJykgewogICAgICAgICRwcyA9IEdldC1Fc3RhZG9QYWNvdGVzCiAgICAgICAgZm9yZWFjaCAoJHBhYyBpbiAkUGFjb3Rlcy5WYWx1ZXMpIHsKICAgICAgICAgICAgaWYgKCRQYWNvdGUgLWFuZCAkUGFjb3RlIC1uZSAkcGFjLklkKSB7IGNvbnRpbnVlIH0KICAgICAgICAgICAgJGUgPSAkcHNbJHBhYy5JZF0KICAgICAgICAgICAgJGxpbmhhcyArPSAiUGFjb3RlOiAgICQoJHBhYy5Ob21lKSAkKCRwYWMuVmVyc2FvKSAoJCgkcGFjLkZhYnJpY2FudGUpKSDigJQgJCgkcGFjLlNlcnZlKSIKICAgICAgICAgICAgJGxpbmhhcyArPSAiICBFc3RhZG86ICAkKEdldC1UZXh0b1BhY290ZSAkcGFjICRlKSIKICAgICAgICAgICAgJGxpbmhhcyArPSAiICBQYXN0YTogICAkKGlmICgkZS5CaW4pIHskZS5CaW59IGVsc2UgeyRlLkRlc3Rpbm99KSIKICAgICAgICAgICAgaWYgKCRlLkFwbGljYSkgeyAkbGluaGFzICs9ICcgIEJvdMOjbzogICBCYWl4YXIgZGVzbGlnYWRvIChuw6NvIHNlIGFwbGljYSBhIGVzdGEgcGxhY2EpJzsgY29udGludWUgfQogICAgICAgICAgICBpZiAoLW5vdCAkZS5Qb2RlKSB7ICRsaW5oYXMgKz0gIiAgQm90w6NvOiAgIEJhaXhhciBkZXNsaWdhZG8gKCQoJGUuUG9ycXVlKSkiOyBjb250aW51ZSB9CiAgICAgICAgICAgICRsaW5oYXMgKz0gIiAgQm90w6NvOiAgICckKGlmICgkZS5Fc3RhZG8gLWVxICdvaycpIHsnSW5zdGFsYWRvJ30gZWxzZWlmICgkZS5Fc3RhZG8gLWVxICdpbnZhbGlkbycpIHsnQmFpeGFyIGRlIG5vdm8nfSBlbHNlIHsnQmFpeGFyJ30pJyQoaWYgKCRlLkVzdGFkbyAtZXEgJ29rJykgeycgKGRlc2xpZ2FkbyknfSkiCiAgICAgICAgICAgICRsaW5oYXMgKz0gIiAgQW50ZXM6ICAgdGVsYSBkZSBjb25zZW50aW1lbnRvOiBmYWJyaWNhbnRlICQoJHBhYy5GYWJyaWNhbnRlKTsgJCgkcGFjLk5vbWUpICQoJHBhYy5WZXJzYW8pOyAkKCRwYWMuVGFtYW5obyk7IG9yaWdlbSAkKCRwYWMuT3JpZ2VtKTsgZGVzdGlubyAkKCRlLkRlc3Rpbm8pOyIKICAgICAgICAgICAgJGxpbmhhcyArPSAiICAgICAgICAgICBsaWNlbsOnYSAnJCgkcGFjLkxpY2VuY2EpJyAoJCgkcGFjLkxpY2VuY2FVcmwpKSBlIGEgY2FpeGEgJ0xpIGUgYWNlaXRvJy4gU2VtIG8gYWNlaXRlLCBuw6NvIGJhaXhhLiIKICAgICAgICAgICAgJGxpbmhhcyArPSAiICBCYWl4YXJpYTogJCgkZS5Db21hbmRvKSAgIChvY3VsdG87IHNhw61kYSBudW0gcmVnaXN0cm8gdGVtcG9yw6FyaW8pIgogICAgICAgICAgICAkbGluaGFzICs9ICIgIENvbmZlcmU6IFNIQS0yNTYgZml4byQoaWYgKCRwYWMuSWQgLWVxICdzdHJlYW1saW5lJykgeycgZG8gemlwIGUnfSkgZGUgY2FkYSBETEwgKyBhc3NpbmF0dXJhIEF1dGhlbnRpY29kZSBkZSAnJCgkcGFjLkFzc2luYW50ZSknOyBzZSBmYWxoYXIsIG8gc2NyaXB0IGFwYWdhIGEgcGFzdGEgYmluJChpZiAoJEwuVGlwbyAtZXEgJ2xvY2FsJykgeycgZSBvIGxhdW5jaGVyIGFwYWdhIG8gemlwIGJhaXhhZG8nfSkgZSBtb3N0cmEgbyBlcnJvLiIKICAgICAgICB9CiAgICAgICAgJGxpbmhhcyArPSAnUmVkZTogICAgIG5lbmh1bWEgbmVzdGEgc2ltdWxhw6fDo287IG8gZG93bmxvYWQgc8OzIGFjb250ZWNlIHBlbG8gYm90w6NvLCBkZXBvaXMgZG8gYWNlaXRlLicKICAgICAgICByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIKICAgIH0KICAgIGlmICgkby5Nb2RvIC1lcSAnYXR1YWxpemFyJykgewogICAgICAgIGlmICgkTC5UaXBvIC1lcSAnbG9jYWwnKSB7CiAgICAgICAgICAgICRleGVWID0gaWYgKCRMLkV4ZVVuaWNvKSB7ICRMLkV4ZVVuaWNvIH0gZWxzZSB7ICRMLkV4ZUpvZ2F2ZWwgfTsgJHNoYVYgPSBHZXQtU2hhRXhlICRleGVWOyAkdSA9IChSZWFkLVByZXBhcmFkbykudWx0aW1vCiAgICAgICAgICAgICRsaW5oYXMgKz0gIkxvY2FsOiAgICBuw6NvIGjDoSBraXQgcGFyYSBhdHVhbGl6YXI7IGEgbGluaGEgZG8gdG9wbyBtb3N0cmEgYSB2ZXJzw6NvIGRvIGpvZ286ICQoaWYgKCRMLkV4ZVVuaWNvKSB7JEwuTm9tZVVuaWNvfSBlbHNlIHskTC5Ob21lSm9nYXZlbH0pICgkKGlmICgkc2hhVikgeyRzaGFWLlN1YnN0cmluZygwLCAxNil9KSkiCiAgICAgICAgICAgICRsaW5oYXMgKz0gIsOabHRpbWE6ICAgJChpZiAoJHUpIHsiJCgkdS5leGUpICgkKFtzdHJpbmddJHUuc2hhIC1yZXBsYWNlICdeKC57MTZ9KS4qJCcsICckMScp4oCmLCAkKCR1LnF1YW5kbykpIn0gZWxzZSB7J25lbmh1bWEgYWJlcnR1cmEgcmVnaXN0cmFkYSd9KSIKICAgICAgICAgICAgJGxpbmhhcyArPSAiTXVkb3U6ICAgICQoaWYgKFRlc3QtRXhlTXVkb3VEZXNkZVVsdGltYSAtU29MZXIpIHsnU0lNOiBhdmlzbyAibXVkb3UgZGVzZGUgYSDDumx0aW1hIGFiZXJ0dXJhOiBwcmVwYXJlIGRlIG5vdm8iJ30gZWxzZSB7J27Do28nfSkgICAoYSBqYW5lbGEgZ3JhdmEgYSBhYmVydHVyYSBlbSAkQXJxUHJlcGFyYWRvOyBlc3RhIHNpbXVsYcOnw6NvIG7Do28gZ3JhdmEpIgogICAgICAgICAgICByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIKICAgICAgICB9CiAgICAgICAgaWYgKC1ub3QgJEwuVGVtQXR1YWxpemFyKSB7ICRsaW5oYXMgKz0gJ0F0dWFsaXphcjogZXN0ZSBraXQgYWluZGEgbsOjbyBzZSBhdHVhbGl6YSBwZWxvIGxhdW5jaGVyIChjaGVnYSBubyBraXQgMjEpLic7IHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIiB9CiAgICAgICAgaWYgKCRlbnY6TEFVTkNIRVJfQVRVQUxJWkFSX0ZJTkdJRE8pIHsgJHNjcmlwdDpBdHVJbmZvID0gJGVudjpMQVVOQ0hFUl9BVFVBTElaQVJfRklOR0lETyB8IENvbnZlcnRGcm9tLUpzb24gfQogICAgICAgIGVsc2UgeyAkcyA9IEAoKTsgdHJ5IHsgJHMgPSBJbnZva2UtV29ya2VyVXRmOCBAKCctQXR1YWxpemFyJywgJ3ZlcmlmaWNhcicpIH0gY2F0Y2gge307ICRzY3JpcHQ6QXR1SW5mbyA9IFJlYWQtTGluaGFKc29uICRzIH0KICAgICAgICBTZXQtRGVjaXNhb0F0dWFsaXphY2FvCiAgICAgICAgJGxpbmhhcyArPSAiVmVyaWZpY2FyOiBwb3dlcnNoZWxsIC1GaWxlICckKCRMLldvcmtlciknIC1BdHVhbGl6YXIgdmVyaWZpY2FyICAgKG5hIGphbmVsYTogZW0gc2VndW5kbyBwbGFubywgdGV0byBkZSAkVGV0b1ZlcmlmaWNhciBzKSIKICAgICAgICAkbGluaGFzICs9ICJSZXNwb3N0YTogJChpZiAoJHNjcmlwdDpBdHVJbmZvKSB7JHNjcmlwdDpBdHVJbmZvIHwgQ29udmVydFRvLUpzb24gLUNvbXByZXNzfSBlbHNlIHsnKG5lbmh1bWEpJ30pIgogICAgICAgICRsaW5oYXMgKz0gIkVzdGFkbzogICAkKEdldC1UZXh0b0F0dWFsaXphY2FvKSIKICAgICAgICAkbGluaGFzICs9IHN3aXRjaCAoJHNjcmlwdDpBdHVFc3RhZG8pIHsKICAgICAgICAgICAgJ2F0dWFsaXphcicgIHsgIkZhcmlhOiAgICBwb3dlcnNoZWxsIC1GaWxlICckKCRMLldvcmtlciknIC1BdHVhbGl6YXIgYXBsaWNhciAob2N1bHRvOyBvIGJvdMOjbyBKT0dBUiBmaWNhIHRyYXZhZG8pLiBQZWxvIHJlc3VsdGFkbzogYXBsaWNhZGEgPSByZWFicmUgcGVsbyAkKEpvaW4tUGF0aCAkTC5SYWl6ICdsYXVuY2hlci5jbWQnKSBlIGZlY2hhIGVzdGEgamFuZWxhIChhIG5vdmEgbW9zdHJhICdhdHVhbGl6YWRvIGFnb3JhIGRlIE4gcGFyYSBNJyk7IGFkaWFkYSAvIHBlbG9fYWdlbnRlID0gbW9zdHJhIGEgZnJhc2UgZG8ga2l0IGUgc2VndWUgbm9ybWFsOyByZWN1c2FkYSA9IG1vc3RyYSBvIG1vdGl2by4iIH0KICAgICAgICAgICAgJ2F2aXNvJyAgICAgIHsgJ0ZhcmlhOiAgICBuYWRhIGFnb3JhIChuw6NvIGNvcnRhIGEgbWVkacOnw6NvKTsgbW9zdHJhIGEgZnJhc2UgZG8ga2l0IGUgc2VndWUgbm9ybWFsLicgfQogICAgICAgICAgICAnYXR1YWxpemFkbycgeyAnRmFyaWE6ICAgIG5hZGEuJyB9CiAgICAgICAgICAgIGRlZmF1bHQgICAgICB7ICdGYXJpYTogICAgbmFkYTsgbW9zdHJhIG8gbW90aXZvLCBkaXNjcmV0bywgZSBzZWd1ZSBjb20gYSB2ZXJzw6NvIGF0dWFsLicgfQogICAgICAgIH0KICAgICAgICByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIKICAgIH0KICAgIGlmICgkby5Nb2RvIC1lcSAncHJlcGFyYXInKSB7CiAgICAgICAgaWYgKCRMLlRpcG8gLW5lICdsb2NhbCcpIHsKICAgICAgICAgICAgJGUgPSBHZXQtUHJlcGFybyAnJyAnJwogICAgICAgICAgICAkbGluaGFzICs9ICJFc3RhZG86ICAgJChHZXQtVGV4dG9QcmVwYXJvICRlKSIKICAgICAgICAgICAgaWYgKC1ub3QgJEwuVGVtUHJlcGFyYXIgLW9yIC1ub3QgJGUuUG9kZSkgeyByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIgfQogICAgICAgICAgICAkbGluaGFzICs9ICJCb3TDo286ICAgIHBvd2Vyc2hlbGwgLUZpbGUgJyQoJEwuV29ya2VyKScgLVByZXBhcmFySm9nbyBpbmljaWFyICAgKG9jdWx0bzsgMCBjb21lw6dvdSwgMyBzZW0gcGFzdGFzLCA0IG1lZGnDp8Ojby9qb2dvLCA1IGrDoSByb2RhbmRvKSIKICAgICAgICAgICAgJGxpbmhhcyArPSAiUGF1c2FyOiAgIHBvd2Vyc2hlbGwgLUZpbGUgJyQoJEwuV29ya2VyKScgLVByZXBhcmFySm9nbyBwYXVzYXIiCiAgICAgICAgICAgICRsaW5oYXMgKz0gIkphbmVsYTogICBhY29tcGFuaGEgJy1QcmVwYXJhckpvZ28gZXN0YWRvJyBhIGNhZGEgfjIgcyAoZXRhcGEsIGZlaXRvcy90b3RhbCwgdGVtcG8pOyBvIGxhdW5jaGVyIG7Do28gcm9kYSBvIGV4ZSBuZW0gbWV4ZSBubyBjYWNoZSBkbyBraXQiCiAgICAgICAgICAgICRsaW5oYXMgKz0gIkV0YXBhczogICBzaGFkZXJzJChpZiAoJGUuSGlzdG9yaWNvKSB7JyArIHdhcm0gLS11c2VkIChow6EgaGlzdMOzcmljbyknfSBlbHNlIHsnICh3YXJtIHPDsyBxdWFuZG8gaG91dmVyIHBhcnRpZGFzKSd9KTsgZXhlICQoJGUuTm9tZSkgJChpZiAoJGUuU2hhKSB7JGUuU2hhLlN1YnN0cmluZygwLCBbTWF0aF06Ok1pbigxNiwgJGUuU2hhLkxlbmd0aCkpICsgJ+KApid9KSIKICAgICAgICAgICAgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iCiAgICAgICAgfQogICAgICAgICRjID0gR2V0LUNoYW1hZGEgJG87ICRlID0gR2V0LVByZXBhcm8gJGMuRXhlICRjLkJ1aWxkCiAgICAgICAgJGxpbmhhcyArPSAiRXhlOiAgICAgICQoJGMuRXhlKSAgKCQoJGMuQnVpbGQpOyBTSEEtMjU2ICQoaWYgKCRlLlNoYSkgeyRlLlNoYS5TdWJzdHJpbmcoMCwgMTYpICsgJ+KApid9IGVsc2Ugeyc/J30pKSIKICAgICAgICAkbGluaGFzICs9ICJFc3RhZG86ICAgJChHZXQtVGV4dG9QcmVwYXJvICRlKSIKICAgICAgICBpZiAoLW5vdCAkZS5Qb2RlKSB7IHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIiB9CiAgICAgICAgJGxpbmhhcyArPSAiQ2FjaGU6ICAgICQoJEwuQ2FjaGVEaXIpICAgKGhpc3TDs3JpY28gZGUgcGFydGlkYXM6ICQoaWYgKCRlLkhpc3RvcmljbykgeydzaW0nfSBlbHNlIHsnbsOjbyd9KSkiCiAgICAgICAgJGxpbmhhcyArPSAiVHJpbmNvOiAgIHBlZ2EgJCgkTC5UcmluY28pIGFudGVzIChzw7Mgc2UgbGl2cmUgZSBzZW0gdmljdG9yeS5leGUgdml2byk7IHNvbHRhIGFvIHRlcm1pbmFyIG91IHBhdXNhciIKICAgICAgICAkbGluaGFzICs9ICdBbWJpZW50ZTogc8OzIFZJQ1RPUllfQ0FDSEVfRElSIGUgVklDVE9SWV9HQU1FX0RJUiAobmVuaHVtYSBWSUNUT1JZXyogaGVyZGFkYSk7IHByaW9yaWRhZGUgYWJhaXhvIGRvIG5vcm1hbCcKICAgICAgICAkbiA9IDEKICAgICAgICBmb3JlYWNoICgkZXQgaW4gR2V0LVBsYW5vUHJlcGFybyAkZSkgewogICAgICAgICAgICAkbGluaGFzICs9ICJFdGFwYSAke259OiAgJiAnJCgkYy5FeGUpJyAkKChHZXQtQXJnc0V0YXBhICRldCkgLWpvaW4gJyAnKSAgICQoaWYgKCRldCAtZXEgJ3NoYWRlcnMnKSB7Iih0cmFkdXogfiQoJGUuVG90YWxTaGFkZXJzKSBzaGFkZXJzOyB+MiBtaW4gYXF1aSkifSBlbHNlIHsnKHBpcGVsaW5lcyBxdWUgcGFydGlkYXMgYW50ZXJpb3JlcyB1c2FyYW0pJ30pIjsgJG4rKwogICAgICAgIH0KICAgICAgICBpZiAoLW5vdCAkZS5IaXN0b3JpY28pIHsgJGxpbmhhcyArPSAnUHVsYTogICAgIHdhcm0gLS11c2VkIChvIGNhY2hlIGFpbmRhIG7Do28gdGVtIHBhcnRpZGFzOyBmaWNhIHBhcmEgZGVwb2lzIGRlIGpvZ2FyKScgfQogICAgICAgICRsaW5oYXMgKz0gIk1hcmNhOiAgICAkQXJxUHJlcGFyYWRvICAoc2hhIGRvIGV4ZSArIGNhY2hlOyBleGUgbm92byA9IHByZXBhcmFyIGRlIG5vdm8pIgogICAgICAgICRsaW5oYXMgKz0gJ1BhdXNhcjogICBlbmNlcnJhIG8gcHJvY2Vzc28gKGUgb3MgZmlsaG9zKSBlIHNvbHRhIG8gdHJpbmNvOyBDb250aW51YXIgcm9kYSBhIGV0YXBhIGRlIG5vdm8sIHB1bGFuZG8gbyBxdWUgbyBjYWNoZSBqw6EgdGVtJwogICAgICAgIHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIgogICAgfQogICAgaWYgKCRvLk1vZG8gLWVxICdhanVkYXInKSB7CiAgICAgICAgJGUgPSBHZXQtRXN0YWRvQWp1ZGEKICAgICAgICBpZiAoLW5vdCAkZS5EaXNwb25pdmVsKSB7ICRsaW5oYXMgKz0gIkluZGlzcG9uw612ZWw6ICQoJGUuUG9ycXVlKS4iOyByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIgfQogICAgICAgICRsaW5oYXMgKz0gIkVzdGFkbzogICAkKCRlLlRleHRvKSQoaWYgKCRlLkVycm8pIHsiICjDumx0aW1vIGVycm86ICQoJGUuRXJybykpIn0pIgogICAgICAgICRhY2FvID0gaWYgKCRBanVkYSkgeyAkQWp1ZGEgfSBlbHNlIHsgJGUuQWNhbyB9CiAgICAgICAgaWYgKCRhY2FvIC1lcSAnZW50cmFyJyAtYW5kICRlLk5vdm8pIHsKICAgICAgICAgICAgJGxpbmhhcyArPSAiQ2xhc3NlOiAgIGVzdGUgUEMgYWluZGEgbsOjbyBwYXJ0aWNpcGEgKHNlbSB0b2tlbikuICdFbnRyYXIgbmEgZmlsYScgYWJyZSBhIHRlbGEgJyRUeHRBYmVydG9UaXR1bG8nIGNvbSBbUGFydGljaXBhcl0gW1RlbmhvIHVtIGNvbnZpdGVdIFtBZ29yYSBuw6NvXS4iCiAgICAgICAgICAgICRsaW5oYXMgKz0gKCRUeHRBYmVydG8gLXNwbGl0ICJgcmBuIiB8IFdoZXJlLU9iamVjdCB7ICRfIH0gfCBGb3JFYWNoLU9iamVjdCB7ICIgIHwgJF8iIH0pCiAgICAgICAgICAgICRhY2FvID0gJ3BhcnRpY2lwYXInCiAgICAgICAgfQogICAgICAgIHN3aXRjaCAoJGFjYW8pIHsKICAgICAgICAgICAgJ3BhcnRpY2lwYXInICB7CiAgICAgICAgICAgICAgICBpZiAoLW5vdCAkTC5UZW1BYnJpcikgeyAkbGluaGFzICs9ICdQYXJ0aWNpcGFyOiBlc3RlIGtpdCBuw6NvIHRlbSBvIG1vZG8gc2VtIGNvbnZpdGUgKHByZWNpc2EgZG8ga2l0IDE4KS4nOyBicmVhayB9CiAgICAgICAgICAgICAgICAkbGluaGFzICs9ICJQYXN0YXM6ICAgJChpZiAoJGUuUGFzdGFzKSB7J2pvZ28gZSB0cmFiYWxobyBqw6EgY29uZmlndXJhZG9zIG5vIGtpdCd9IGVsc2UgeydmYWx0YW06IGEgamFuZWxhIHBlZGUgYSBwYXN0YSBkbyBqb2dvIGFudGVzICh0cmFiYWxobyA9IHBhZHLDo28gZG8ga2l0KSd9KSIKICAgICAgICAgICAgICAgICRwaiA9IGlmICgkSm9nbykgeyAkSm9nbyB9IGVsc2VpZiAoJGUuUGFzdGFzKSB7ICcnIH0gZWxzZSB7ICc8cGFzdGEgZXNjb2xoaWRhIG5hIGphbmVsYT4nIH0KICAgICAgICAgICAgICAgIGlmICgkSm9nbyAtYW5kIC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggKEpvaW4tUGF0aCAkSm9nbyAkSm9nb0V4ZSkpKSB7ICRsaW5oYXMgKz0gIlBhcnRpY2lwYXI6IHJlY3VzYWRvIGFudGVzIGRlIGNoYW1hciBvIGtpdDogJyRKb2dvJyBuw6NvIHRlbSBvICRKb2dvRXhlLiI7IGJyZWFrIH0KICAgICAgICAgICAgICAgICRsaW5oYXMgKz0gIlBhcnRpY2lwYXI6IHBvd2Vyc2hlbGwgLUZpbGUgJyQoJEwuV29ya2VyKScgLUFnZW50ZSBhYnJpciQoaWYgKCRwaikgeyIgLUpvZ28gJyRwaicifSkgICAob2N1bHRvOyAkKGlmICgkcGopIHsibyBsYXVuY2hlciBjb25mZXJlIG8gJEpvZ29FeGUgbmEgcGFzdGE7ICJ9KXNlbSAtVHJhYmFsaG8gPSBwYWRyw6NvIGRvIGtpdCkiCiAgICAgICAgICAgICAgICAkbGluaGFzICs9ICdSZXN1bHRhZG86IHNhw61kYSAwID0gbmEgZmlsYTsgMyA9IGZhbHRhIGEgcGFzdGEgZG8gam9nbzsgNCA9IGluc2NyacOnw7VlcyBzZW0gY29udml0ZSBmZWNoYWRhczsgNSA9IGxpc3RhIGRlIGVzcGVyYSAobyBraXQgdGVudGEgZGUgbm92byBhIGNhZGEgMzAgbWluKScKICAgICAgICAgICAgICAgICRsaW5oYXMgKz0gIkNvbnZpdGU6ICBib3TDo28gJ1RlbmhvIHVtIGNvbnZpdGUnID0gU3RhcnQtUHJvY2VzcyAnJCgkTC5DbWRJbmljaWFyKSciCiAgICAgICAgICAgIH0KICAgICAgICAgICAgJ2NvbnZpdGUnICAgICB7ICRsaW5oYXMgKz0gIkNvbnZpdGU6ICBTdGFydC1Qcm9jZXNzICckKCRMLkNtZEluaWNpYXIpJyAgIChjb25zb2xlIGRvIGtpdDogcGFzdGFzIGUgY29udml0ZSkiIH0KICAgICAgICAgICAgJ2VudHJhcicgICAgICB7IGlmICgtbm90ICRlLkNvbmZpZ3VyYWRvKSB7ICRsaW5oYXMgKz0gIkVudHJhcjogICBTdGFydC1Qcm9jZXNzICckKCRMLkNtZEluaWNpYXIpJyAgIChwcmltZWlyYSBjb25maWd1cmHDp8OjbyBubyBjb25zb2xlIGRvIGtpdCkiIH0KICAgICAgICAgICAgICAgICAgICAgICAgICAgIGVsc2UgeyAkbGluaGFzICs9ICJFbnRyYXI6ICAgcG93ZXJzaGVsbCAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtQWdlbnRlIGxpZ2FyICAgKG8ga2l0IGFicmUgbyBhZ2VudGUgbWluaW1pemFkbywgaWd1YWwgYW8gaW5pY2lhci5jbWQpIiB9IH0KICAgICAgICAgICAgJ3NhaXInICAgICAgICB7ICRsaW5oYXMgKz0gIlNhaXI6ICAgICBwb3dlcnNoZWxsIC1GaWxlICckKCRMLldvcmtlciknIC1BZ2VudGUgZGVzbGlnYXIgICAobGltcG86ICQoaWYgKCRlLk1lZGluZG8pIHsndGVybWluYSBhIG1lZGnDp8OjbyBhdHVhbCwgZW52aWEgbyByZXN1bHRhZG8gZSBzYWkgc296aW5obyd9IGVsc2UgeydzYWkgZW0gfjEgcyd9KSkiIH0KICAgICAgICAgICAgJ2NvbnRpbnVhcicgICB7ICRsaW5oYXMgKz0gIkNvbnRpbnVhcjogcG93ZXJzaGVsbCAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtQWdlbnRlIGxpZ2FyICAgKGNhbmNlbGEgYSBzYcOtZGE7IHNlZ3VlIG5hIGZpbGEpIiB9CiAgICAgICAgICAgICdwYXJhci1hZ29yYScgeyAkbGluaGFzICs9ICJQYXJhciBhZ29yYTogcG93ZXJzaGVsbCAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtQWdlbnRlIHBhcmFyLWFnb3JhICAgKHPDsyBjb20gY29uZmlybWHDp8OjbzogZmVjaGEgbyBqb2dvLCBhIG1lZGnDp8OjbyBlbSBhbmRhbWVudG8gw6kgZGVzY2FydGFkYSBlIGEgdGFyZWZhIHZvbHRhIHBhcmEgYSBmaWxhKSIgfQogICAgICAgICAgICBkZWZhdWx0ICAgICAgIHsgJGxpbmhhcyArPSAnQm90w6NvOiAgICBhZ3VhcmRhbmRvIG8ga2l0IHRlcm1pbmFyIGRlIHBhcmFyJyB9CiAgICAgICAgfQogICAgICAgIGlmICgkZS5Qb2RlUGFyYXJBZ29yYSAtYW5kICRhY2FvIC1uZSAncGFyYXItYWdvcmEnKSB7ICRsaW5oYXMgKz0gIlRhbWLDqW06ICAgYm90w6NvICdQYXJhciBhZ29yYScgPSAtQWdlbnRlIHBhcmFyLWFnb3JhIChjb20gY29uZmlybWHDp8OjbzsgZGVzY2FydGEgYSBtZWRpw6fDo28gZW0gYW5kYW1lbnRvKSIgfQogICAgICAgIHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIgogICAgfQogICAgaWYgKCRvLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsKICAgICAgICAkYm90ID0gJEwuVGlwbyAtZXEgJ2xvY2FsJyAtYW5kICRvLk1wTW9kbyAtZXEgJ2JvdCcKICAgICAgICAkZiA9IEdldC1NcEZhbHRhICQoaWYgKCRib3QpIHsgJ2JvdCcgfSBlbHNlIHsgJ29ubGluZScgfSk7IGlmICgkZikgeyAkbGluaGFzICs9ICJJbmRpc3BvbsOtdmVsOiAkZi4iOyByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIgfQogICAgICAgIGlmICgkby5Ob21lIC1ub3RtYXRjaCAkUmVnZXhOb21lKSB7ICRsaW5oYXMgKz0gIk5vbWUgaW52w6FsaWRvOiAnJCgkby5Ob21lKScgKDEgYSAyNCBsZXRyYXMgc2VtIGFjZW50bywgbsO6bWVyb3MsIGVzcGHDp28sIF8gb3UgLSkuIjsgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iIH0KICAgICAgICAkbGluaGFzICs9ICJOb21lOiAgICAgJCgkby5Ob21lKSIKICAgICAgICBpZiAoJEwuVGlwbyAtZXEgJ2xvY2FsJykgeyAkbGluaGFzICs9ICJDb21vOiAgICAgJChpZiAoJGJvdCkgeyJ0ZXN0YXIgbmVzdGUgUEMgY29tIGJvdCAoJChHZXQtVGV4dG9Cb3QgJG8uTXBCb3QpKSwgbXVsdGlwbGF5ZXIgdjIifSBlbHNlIHsib25saW5lLCAkKGlmIChUZXN0LU9ubGluZVYyKSB7J3YyIChzZXJ2aWRvciBkbyBhcnF1aXZvIE1wU2Vydmlkb3JWMiknfSBlbHNlIHsndjEgKHJlbGF5OyBhaW5kYSBuw6NvIGjDoSBzZXJ2aWRvciB2MiknfSkifSkiIH0KICAgICAgICAkbGluaGFzICs9ICJBdmlzbzogICAgJChpZiAoJGJvdCkgeyRUeHRSZWRlTXBCb3R9IGVsc2UgeyRUeHRSZWRlTXB9KSIKICAgIH0KICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgewogICAgICAgICRrbyA9IFRlc3QtS2l0T3Bjb2VzCiAgICAgICAgJGxpbmhhcyArPSAiQWJyZTogICAgIHBvd2Vyc2hlbGwgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtSm9nYXIkKGlmICgkby5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7IiAtT25saW5lIC1Ob21lT25saW5lICckKCRvLk5vbWUpJyJ9KSQoaWYgKCRrbykgeycgJyArICgoR2V0LUFyZ3NPcGNvZXNLaXQgJG8pIC1qb2luICcgJyl9KSAgIChqYW5lbGEgZGUgY29uc29sZSBkbyBraXQpIgogICAgICAgIGlmICgka28pIHsKICAgICAgICAgICAgJGsgPSBHZXQtT3Bjb2VzS2l0CiAgICAgICAgICAgICRsaW5oYXMgKz0gIlZlcnPDo286ICAgJCgkay5leGUpICh2ZW0gZG8gc2Vydmlkb3IgZG8ga2l0LCBjb25mZXJpZGEgcG9yIGhhc2ggZSBhc3NpbmF0dXJhKTsgb3DDp8O1ZXMgZXNjb2xoaWRhcyBhcXVpLCB2YWxpZGFkYXMgZGUgbm92byBwZWxvIGtpdCIKICAgICAgICAgICAgJGxpbmhhcyArPSAiQWNlaXRhOiAgIGNvbnNvbGUgJChAKCRrLmFjZWl0YS5jb25zb2xlKSAtam9pbiAnLycpOyBpbWFnZW0gJChAKCRrLmFjZWl0YS51cHNjYWxpbmcpIC1qb2luICcvJyk7IFJUICQoaWYgKCRrLmFjZWl0YS5ydCkgeydzaW0nfSBlbHNlIHsnbsOjbyd9KTsgRkcgJChpZiAoJGsuYWNlaXRhLmZnKSB7J3NpbSd9IGVsc2Ugeyduw6NvJ30pOyBtb3VzZSBlIHRlY2xhZG8gJChpZiAoJGsuYWNlaXRhLm1uaykgeydzaW0nfSBlbHNlIHsnbsOjbyd9KSIKICAgICAgICAgICAgZm9yZWFjaCAoJG4gaW4gJHIuTm90YXMpIHsgJGxpbmhhcyArPSAiQWp1c3RlOiAgICRuIiB9CiAgICAgICAgfSBlbHNlIHsgJGxpbmhhcyArPSAnVmVyc8Ojby9vcMOnw7VlczogYXMgbWFyY2FkYXMgcGFyYSBqb2dhciBubyBzZXJ2aWRvciBkbyBraXQgKC9hcGkvam9nYXZlbCksIGNvbmZlcmlkYXMgcG9yIGhhc2ggZSBhc3NpbmF0dXJhLicgfQogICAgICAgICRhdiA9IEdldC1Bdmlzb0hkZDsgaWYgKCRhdikgeyAkbGluaGFzICs9ICJBdmlzbzogICAgJGF2IiB9CiAgICAgICAgJGxpbmhhcyArPSAiUmVkZTogICAgICRUeHRLaXRTZXJ2aWRvciIKICAgICAgICByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIKICAgIH0KICAgICRjID0gR2V0LUNoYW1hZGEgJG8KICAgICRsaW5oYXMgKz0gQCgiRXhlOiAgICAgICQoJGMuRXhlKSIsICJCdWlsZDogICAgJCgkYy5CdWlsZCkiLCAiQ29uc29sZTogICQoJGMuQ29uc29sZSkiLCAiU29tOiAgICAgICQoaWYgKCRjLkNvbVNvbSkgeydsaWdhZG8gKC1Db21Tb20pJ30gZWxzZSB7J211ZG8nfSkiKQogICAgJGxpbmhhcyArPSAiQ29tYW5kbzogICYgJCgkTC5UZXN0YXIpIC1TZW1UZWNsYXMkKGlmICgkYy5Db21Tb20pIHsnIC1Db21Tb20nfSkgLVNlZ3VuZG9zIDE0NDAwIC1Ob21lICdqb2dvLXVzdWFyaW8tbGF1bmNoZXInIC1Db25zb2xlICckKCRjLkNvbnNvbGUpJyAtRXhlICckKCRjLkV4ZSknIC1FeHRyYSBgJHogLVByaW50IEAoKSIKICAgIGlmICgkby5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7CiAgICAgICAgJGxpbmhhcyArPSAiRGVwb2lzOiAgIHF1YW5kbyBvIHZpY3RvcnkuZXhlIGNhcnJlZ2FyIGEgaW1hZ2VtIGRvIGpvZ28gKG9jdWx0bywgcmVnaXN0cm8gZW0gJCgkTC5NcExvZykpOiIKICAgICAgICBpZiAoJG8uTXBNb2RvIC1lcSAnYm90JykgewogICAgICAgICAgICAkbGluaGFzICs9ICIgICAgICAgICAgJiAnJCgkTC5NcFNjcmlwdEJvdCknIC1Ob21lICckKCRvLk5vbWUpJyQoKChHZXQtQXJnc0JvdCAkby5NcEJvdCkgfCBGb3JFYWNoLU9iamVjdCB7ICIgJF8iIH0pIC1qb2luICcnKSAtUGFyYXIgJzxhcnF1aXZvIGRlIHBhcmFkYT4nIC1Fc3BlcmFQb3MgNjAwIgogICAgICAgICAgICAkbGluaGFzICs9ICcgICAgICAgICAgKHNlcnZpZG9yIHYyIGUgYm90IGxvY2FpczsgbyBib3QgZW50cmEgcXVhbmRvIG8gY2xpZW50ZSBpbmZvcm1hciBhIHN1YSBwb3Npw6fDo287IHNlZ3JlZG8gdGVtcG9yw6FyaW8gbGlkbyBlIGFwYWdhZG8gcGVsbyBwcsOzcHJpbyBzY3JpcHQpJwogICAgICAgICAgICAkbGluaGFzICs9ICdGaW06ICAgICAgYW8gZmVjaGFyIG8gam9nbywgbyBsYXVuY2hlciBjcmlhIG8gYXJxdWl2byBkZSBwYXJhZGEgZSBvIHNjcmlwdCBlbmNlcnJhOiBnNm1wLWdob3N0Lm9mZiwgYm90LCBzZXJ2aWRvciBlIHNlZ3JlZG8gdGVtcG9yw6FyaW8nCiAgICAgICAgfSBlbHNlIHsKICAgICAgICAgICAgJGxpbmhhcyArPSAiICAgICAgICAgICYgJyQoJEwuTXBTY3JpcHQpJyAtTm9tZSAnJCgkby5Ob21lKSckKGlmIChUZXN0LU9ubGluZVYyKSB7JyAtUHJvdG9jb2xvIDInfSkgICAoc2VncmVkbyBlIGVuZGVyZcOnbyBsaWRvcyBwZWxvIHByw7NwcmlvIHNjcmlwdCkiCiAgICAgICAgfQogICAgfQogICAgZm9yZWFjaCAoJG4gaW4gJHIuTm90YXMpIHsgJGxpbmhhcyArPSAiQWp1c3RlOiAgICRuIiB9CiAgICAkYXYgPSBHZXQtQXZpc29IZGQ7IGlmICgkYXYpIHsgJGxpbmhhcyArPSAiQXZpc286ICAgICRhdiIgfQogICAgJGxpbmhhcyArPSAiVmFyacOhdmVpcyAoJCgkYy5FeHRyYS5Db3VudCkpOiIKICAgICRsaW5oYXMgKz0gKCRjLkV4dHJhLktleXMgfCBTb3J0LU9iamVjdCB8IEZvckVhY2gtT2JqZWN0IHsgIiAgJF89JCgkYy5FeHRyYVskX10pIiB9KQogICAgJGxpbmhhcyAtam9pbiAiYHJgbiIKfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IHRyaW5jbyAobGF5b3V0IGxvY2FsKQpmdW5jdGlvbiBHZXQtRXhlY3V0b3IgewogICAgQChHZXQtQ2ltSW5zdGFuY2UgV2luMzJfUHJvY2VzcyAtRmlsdGVyICJOYW1lPSdwb3dlcnNoZWxsLmV4ZSciIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlIHwKICAgICAgICBXaGVyZS1PYmplY3QgeyAkXy5Db21tYW5kTGluZSAtbGlrZSAnKmxhdW5jaGVyLnBzMSotRXhlY3V0YXIqJyAtYW5kICRfLlByb2Nlc3NJZCAtbmUgJFBJRCB9KQp9CiMgVHJpbmNvIHF1ZSBlc3RlIGxhdW5jaGVyIGRlaXhvdSBwYXJhIHRyw6FzIChqYW5lbGEgZmVjaGFkYSBubyBYKTogc2VtIGpvZ28gZSBzZW0gZXhlY3V0b3Igdml2b3MsIMOpIG5vc3NvIGUgcG9kZSBzYWlyLgpmdW5jdGlvbiBDbGVhci1UcmluY29WZWxobyB7CiAgICAkdCA9IEdldC1Db250ZW50ICRMLlRyaW5jbyAtUmF3IC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICBpZiAoJHQgLWxpa2UgIiRNYXJjYSoiIC1hbmQgLW5vdCAoR2V0LVByb2Nlc3MgdmljdG9yeSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSkgLWFuZCAtbm90IChHZXQtRXhlY3V0b3IpKSB7IFJlbW92ZS1JdGVtICRMLlRyaW5jbyAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSB9Cn0KIyBEZXZvbHZlICcnIHNlIHBlZ291IG8gdHJpbmNvIChjb20gbyB0b2tlbiBkZW50cm8pLCBzZW7Do28gbyBtb3Rpdm8uCmZ1bmN0aW9uIExvY2stUGxhY2EoJHRvaykgewogICAgQ2xlYXItVHJpbmNvVmVsaG8KICAgIGlmIChHZXQtUHJvY2VzcyB2aWN0b3J5IC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlKSB7IHJldHVybiAnTyBqb2dvICh2aWN0b3J5LmV4ZSkgasOhIGVzdMOhIGFiZXJ0byDigJQgcG9kZSBzZXIgdm9jw6ogam9nYW5kbyBvdSB1bSB0ZXN0ZSBkZSBvdXRyYSBzZXNzw6NvLiBGZWNoZS1vIG91IGVzcGVyZSB0ZXJtaW5hci4nIH0KICAgIGlmIChUZXN0LVBhdGggJEwuVHJpbmNvKSB7IHJldHVybiAiQSBwbGFjYSBlc3TDoSByZXNlcnZhZGEgcG9yIG91dHJvIHRlc3RlOmByYG4kKChHZXQtQ29udGVudCAkTC5UcmluY28gLVJhdyAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSkuVHJpbSgpKWByYG5Fc3BlcmUgdGVybWluYXIgZSB0ZW50ZSBkZSBub3ZvLiIgfQogICAgdHJ5IHsgTmV3LUl0ZW0gLUl0ZW1UeXBlIEZpbGUgJEwuVHJpbmNvIC1WYWx1ZSAiJE1hcmNhIGRlc2RlICQoR2V0LURhdGUgLUZvcm1hdCAnZGQvTU0gSEg6bW0nKSBbJHRva10iIC1FcnJvckFjdGlvbiBTdG9wIHwgT3V0LU51bGw7IHJldHVybiAnJyB9CiAgICBjYXRjaCB7IHJldHVybiAnT3V0cmEgc2Vzc8OjbyByZXNlcnZvdSBhIHBsYWNhIGFnb3JhIG1lc21vLiBUZW50ZSBkZSBub3ZvIGVtIGluc3RhbnRlcy4nIH0KfQpmdW5jdGlvbiBUZXN0LVRyaW5jb01ldSgkdG9rKSB7ICR0ID0gR2V0LUNvbnRlbnQgJEwuVHJpbmNvIC1SYXcgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWU7IFtib29sXSgkdCAtYW5kICR0LlN0YXJ0c1dpdGgoJE1hcmNhKSAtYW5kICR0LkNvbnRhaW5zKCJbJHRva10iKSkgfSAgICMgQ29udGFpbnM6ICdbJyDDqSBjdXJpbmdhIG5vIC1saWtlCmZ1bmN0aW9uIFVubG9jay1QbGFjYSgkdG9rKSB7IGlmIChUZXN0LVRyaW5jb01ldSAkdG9rKSB7IFJlbW92ZS1JdGVtICRMLlRyaW5jbyAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSB9IH0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBkb3dubG9hZCBkZSBjb21wb25lbnRlIChzw7MgZGVwb2lzIGRvIGFjZWl0ZSBuYSBqYW5lbGEpCiMgRGV2b2x2ZSAnJyBzZSBpbmljaW91IChvIHJlbMOzZ2lvIGRhIGphbmVsYSBhY29tcGFuaGEgJHNjcmlwdDpCYWl4YW5kbyksIHNlbsOjbyBhIG1lbnNhZ2VtLgpmdW5jdGlvbiBTdGFydC1CYWl4YXIoW3N0cmluZ10kaWQpIHsKICAgIGlmICgkc2NyaXB0OkJhaXhhbmRvKSB7IHJldHVybiAnSsOhIHRlbSB1bSBkb3dubG9hZCBlbSBhbmRhbWVudG87IGVzcGVyZSBlbGUgdGVybWluYXIuJyB9CiAgICAkc2NyaXB0OlBhY0NhY2hlID0gJG51bGw7ICRlID0gKEdldC1Fc3RhZG9QYWNvdGVzKVskaWRdCiAgICBpZiAoJGUuQXBsaWNhKSB7IHJldHVybiAiTsOjbyBzZSBhcGxpY2EgYSBlc3RhIHBsYWNhOiAkKCRlLkFwbGljYSkuIiB9CiAgICBpZiAoLW5vdCAkZS5Qb2RlKSB7IHJldHVybiAiSW5kaXNwb27DrXZlbDogJCgkZS5Qb3JxdWUpLiIgfQogICAgJGxvZyA9IEpvaW4tUGF0aCAkZW52OlRFTVAgImxhdW5jaGVyLWJhaXhhci0kaWQubG9nIjsgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICRsb2cgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUKICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyAkYSA9IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkKCRMLldvcmtlcilgIiIsICctQmFpeGFyJywgJGlkLCAnLUFjZWl0b0xpY2VuY2EnKSB9CiAgICBlbHNlIHsKICAgICAgICAkc2NyID0gaWYgKCRpZCAtZXEgJ3N0cmVhbWxpbmUnKSB7ICRMLkJhaXhhclN0cmVhbWxpbmUgfSBlbHNlIHsgJEwuQmFpeGFyRmlkZWxpdHlGWCB9CiAgICAgICAgJGEgPSBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJHNjcmAiIiwgJy1EZXN0aW5vJywgImAiJCgkZS5EZXN0aW5vKWAiIikKICAgIH0KICAgIHRyeSB7ICRwID0gU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtV2luZG93U3R5bGUgSGlkZGVuIC1Xb3JraW5nRGlyZWN0b3J5ICRlbnY6VEVNUCAtQXJndW1lbnRMaXN0ICRhIC1SZWRpcmVjdFN0YW5kYXJkT3V0cHV0ICRsb2cgLVBhc3NUaHJ1IC1FcnJvckFjdGlvbiBTdG9wIH0KICAgIGNhdGNoIHsgcmV0dXJuICJGYWxob3UgYW8gaW5pY2lhciBvIGRvd25sb2FkOiAkKCRfLkV4Y2VwdGlvbi5NZXNzYWdlKSIgfQogICAgdHJ5IHsgW3ZvaWRdJHAuSGFuZGxlIH0gY2F0Y2gge30gICAjIHNlbSBndWFyZGFyIG8gSGFuZGxlIG8gUFMgNS4xIHBlcmRlIG8gRXhpdENvZGUKICAgICRzY3JpcHQ6QmFpeGFuZG8gPSBbcHNjdXN0b21vYmplY3RdQHsgSWQgPSAkaWQ7IFByb2MgPSAkcDsgTG9nID0gJGxvZzsgRGVzdGlubyA9ICRlLkRlc3Rpbm8gfQogICAgJycKfQojIENoYW1hZG8gcXVhbmRvIG8gcHJvY2Vzc28gZG8gZG93bmxvYWQgdGVybWluYS4gRGV2b2x2ZSBhIG1lbnNhZ2VtIGZpbmFsIChvayBvdSBvIGVycm8pLgpmdW5jdGlvbiBDb21wbGV0ZS1CYWl4YXIgewogICAgJGIgPSAkc2NyaXB0OkJhaXhhbmRvOyAkc2NyaXB0OkJhaXhhbmRvID0gJG51bGw7ICRzY3JpcHQ6UGFjQ2FjaGUgPSAkbnVsbAogICAgUmVxdWVzdC1PcGNvZXNLaXQgICAjIHVtIGNvbXBvbmVudGUgbm92byBwb2RlIGxpYmVyYXIgRExTUy9GRzogbyBraXQgcmVmYXogYSBsaXN0YSBkZSBvcMOnw7VlcwogICAgJHBhYyA9ICRQYWNvdGVzWyRiLklkXTsgJGMgPSAkYi5Qcm9jLkV4aXRDb2RlCiAgICAkb2VtID0gW1RleHQuRW5jb2RpbmddOjpHZXRFbmNvZGluZyhbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkN1cnJlbnRDdWx0dXJlLlRleHRJbmZvLk9FTUNvZGVQYWdlKQogICAgJHVsdCA9ICcnOyB0cnkgeyAkdWx0ID0gQChbSU8uRmlsZV06OlJlYWRBbGxMaW5lcygkYi5Mb2csICRvZW0pIHwgV2hlcmUtT2JqZWN0IHsgJF8uVHJpbSgpIH0pIHwgU2VsZWN0LU9iamVjdCAtTGFzdCAxIH0gY2F0Y2gge30KICAgIFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkYi5Mb2cgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUKICAgIGlmICgkYyAtZXEgMCkgewogICAgICAgICRlID0gKEdldC1Fc3RhZG9QYWNvdGVzKVskYi5JZF0KICAgICAgICBpZiAoJGUuRXN0YWRvIC1lcSAnb2snKSB7IHJldHVybiAiJCgkcGFjLk5vbWUpICQoJHBhYy5WZXJzYW8pIGluc3RhbGFkbyBlIGNvbmZlcmlkby4iIH0KICAgICAgICByZXR1cm4gIk8gZG93bmxvYWQgdGVybWlub3UsIG1hcyBhIGNvbmZlcsOqbmNpYSBkbyBsYXVuY2hlciBuw6NvIHBhc3NvdSAoJCgkZS5Fc3RhZG8pKS4gVGVudGUgZGUgbm92by4iCiAgICB9CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2xvY2FsJykgewogICAgICAgICMgTyBzY3JpcHQgasOhIGFwYWdhIGEgcGFzdGEgYmluIHF1YW5kbyBhbGdvIG7Do28gYmF0ZTsgYXF1aSBzb21lIHRhbWLDqW0gbyB6aXAgcXVlIHBvc3NhIHRlciBmaWNhZG8gcGVsYSBtZXRhZGUuCiAgICAgICAgR2V0LUNoaWxkSXRlbSAtTGl0ZXJhbFBhdGggJGIuRGVzdGlubyAtRmlsdGVyICdzdHJlYW1saW5lLXNkay0qLnppcCcgLUZpbGUgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfCBSZW1vdmUtSXRlbSAtRm9yY2UgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUKICAgICAgICAkYmluID0gSm9pbi1QYXRoICRiLkRlc3Rpbm8gJ2Jpbic7IGlmICgoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkYmluKSAtYW5kIChHZXQtRXN0YWRvUGFjb3RlcylbJGIuSWRdLkVzdGFkbyAtbmUgJ29rJykgeyBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJGJpbiAtUmVjdXJzZSAtRm9yY2UgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWU7ICRzY3JpcHQ6UGFjQ2FjaGUgPSAkbnVsbCB9CiAgICB9CiAgICBzd2l0Y2ggKCRjKSB7CiAgICAgICAgMiB7ICdPIGtpdCBhaW5kYSBuw6NvIHRlbSBwYXN0YSBkZSB0cmFiYWxobzogZW50cmUgbmEgZmlsYSBkZSB0ZXN0ZXMgdW1hIHZleiAob3UgYWJyYSBvIGluaWNpYXIuY21kKSBlIHRlbnRlIGRlIG5vdm8uJyB9CiAgICAgICAgZGVmYXVsdCB7ICJOw6NvIGRldSBjZXJ0bywgZSBuYWRhIGZpY291IGluc3RhbGFkby5gcmBuJChpZiAoJHVsdCkgeyR1bHR9IGVsc2UgeyIoY8OzZGlnbyAkYykifSkiIH0KICAgIH0KfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IGHDp8O1ZXMKIyBEZXZvbHZlICcnIHNlIGluaWNpb3UsIHNlbsOjbyBhIG1lbnNhZ2VtIHBhcmEgYSBwZXNzb2EuCmZ1bmN0aW9uIFN0YXJ0LUFjYW8oJG8pIHsKICAgIGlmICgkby5Nb2RvIC1lcSAnYWp1ZGFyJykgewogICAgICAgICRlID0gR2V0LUVzdGFkb0FqdWRhCiAgICAgICAgaWYgKC1ub3QgJGUuRGlzcG9uaXZlbCkgeyByZXR1cm4gIkluZGlzcG9uw612ZWw6ICQoJGUuUG9ycXVlKS4iIH0KICAgICAgICBpZiAoJG8uUGFyYXJBZ29yYSkgeyBpZiAoLW5vdCAkZS5Qb2RlUGFyYXJBZ29yYSkgeyByZXR1cm4gJ07Do28gaMOhIG1lZGnDp8OjbyBwYXJhIHBhcmFyIGFnb3JhLicgfTsgJGFjYW8gPSAncGFyYXItYWdvcmEnIH0KICAgICAgICBlbHNlaWYgKCRvLlBhcnRpY2lwYXIgLWVxICdjb252aXRlJykgeyBTdGFydC1Qcm9jZXNzIC1GaWxlUGF0aCAkTC5DbWRJbmljaWFyIC1Xb3JraW5nRGlyZWN0b3J5ICRMLlJhaXogfCBPdXQtTnVsbDsgcmV0dXJuICcnIH0KICAgICAgICBlbHNlaWYgKCRvLlBhcnRpY2lwYXIgLWVxICdhYmVydG8nKSB7CiAgICAgICAgICAgICMgS2l0IDE4OiBpbnNjcmV2ZSBlc3RlIFBDIHNlbSBjb252aXRlIGUgbGlnYSBvIGFnZW50ZS4gUm9kYSBvY3VsdG87IG8gcmVsw7NnaW8gZGEgamFuZWxhIGzDqiBvIGPDs2RpZ28gZGUgc2HDrWRhLgogICAgICAgICAgICBpZiAoLW5vdCAkTC5UZW1BYnJpcikgeyByZXR1cm4gJ0VzdGUga2l0IG7Do28gdGVtIGEgZW50cmFkYSBzZW0gY29udml0ZS4gVXNlIHVtIGNvbnZpdGUgKGluaWNpYXIuY21kKS4nIH0KICAgICAgICAgICAgJGEgPSBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJCgkTC5Xb3JrZXIpYCIiLCAnLUFnZW50ZScsICdhYnJpcicpCiAgICAgICAgICAgIGlmICgkby5Kb2dvKSB7CiAgICAgICAgICAgICAgICBpZiAoLW5vdCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAoSm9pbi1QYXRoICRvLkpvZ28gJEpvZ29FeGUpKSkgeyByZXR1cm4gIkVzc2EgcGFzdGEgbsOjbyB0ZW0gbyAke0pvZ29FeGV9OmByYG4kKCRvLkpvZ28pYHJgbkVzY29saGEgYSBwYXN0YSBvbmRlIG8gam9nbyBlc3TDoSBpbnN0YWxhZG8uIiB9CiAgICAgICAgICAgICAgICAkcGogPSAkby5Kb2dvOyBpZiAoJHBqLkVuZHNXaXRoKCdcJykpIHsgJHBqICs9ICcuJyB9ICAgIyAiQzpcIiBhbnRlcyBkYSBhc3BhcyBlc2NhcGFyaWEgYSBhc3BhcwogICAgICAgICAgICAgICAgJGEgKz0gQCgnLUpvZ28nLCAiYCIkcGpgIiIpCiAgICAgICAgICAgIH0KICAgICAgICAgICAgJHNjcmlwdDpQcm9jQWJyaXIgPSBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1XaW5kb3dTdHlsZSBIaWRkZW4gLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiAtQXJndW1lbnRMaXN0ICRhIC1QYXNzVGhydQogICAgICAgICAgICB0cnkgeyBbdm9pZF0kc2NyaXB0OlByb2NBYnJpci5IYW5kbGUgfSBjYXRjaCB7fSAgICMgc2VtIGd1YXJkYXIgbyBIYW5kbGUgbyBQUyA1LjEgcGVyZGUgbyBFeGl0Q29kZQogICAgICAgICAgICByZXR1cm4gJycKICAgICAgICB9CiAgICAgICAgZWxzZSB7CiAgICAgICAgICAgIGlmICgkZS5BY2FvIC1lcSAnZW50cmFyJyAtYW5kIC1ub3QgJGUuQ29uZmlndXJhZG8pIHsgU3RhcnQtUHJvY2VzcyAtRmlsZVBhdGggJEwuQ21kSW5pY2lhciAtV29ya2luZ0RpcmVjdG9yeSAkTC5SYWl6IHwgT3V0LU51bGw7IHJldHVybiAnJyB9ICAgIyBwcmltZWlyYSBjb25maWd1cmHDp8OjbyBubyBjb25zb2xlCiAgICAgICAgICAgICRhY2FvID0gc3dpdGNoICgkZS5BY2FvKSB7ICdlbnRyYXInIHsgJ2xpZ2FyJyB9ICdjb250aW51YXInIHsgJ2xpZ2FyJyB9ICdzYWlyJyB7ICdkZXNsaWdhcicgfSBkZWZhdWx0IHsgJycgfSB9CiAgICAgICAgICAgIGlmICgtbm90ICRhY2FvKSB7IHJldHVybiAnTyBraXQgZXN0w6EgdGVybWluYW5kbyBkZSBwYXJhcjsgZXNwZXJlIGFsZ3VucyBzZWd1bmRvcy4nIH0KICAgICAgICB9CiAgICAgICAgU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtV2luZG93U3R5bGUgSGlkZGVuIC1Xb3JraW5nRGlyZWN0b3J5ICRMLlJhaXogLUFyZ3VtZW50TGlzdCBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJCgkTC5Xb3JrZXIpYCIiLCAnLUFnZW50ZScsICRhY2FvKSB8IE91dC1OdWxsCiAgICAgICAgcmV0dXJuICcnCiAgICB9CiAgICBpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgewogICAgICAgICRmID0gR2V0LU1wRmFsdGEgJChpZiAoJEwuVGlwbyAtZXEgJ2xvY2FsJyAtYW5kICRvLk1wTW9kbyAtZXEgJ2JvdCcpIHsgJ2JvdCcgfSBlbHNlIHsgJ29ubGluZScgfSk7IGlmICgkZikgeyByZXR1cm4gIk11bHRpcGxheWVyIGluZGlzcG9uw612ZWw6ICRmLiIgfQogICAgICAgIGlmICgkby5Ob21lIC1ub3RtYXRjaCAkUmVnZXhOb21lKSB7IHJldHVybiAnRXNjb2xoYSB1bSBub21lIGRlIDEgYSAyNCBjYXJhY3RlcmVzOiBsZXRyYXMgc2VtIGFjZW50bywgbsO6bWVyb3MsIGVzcGHDp28sIF8gb3UgLS4nIH0KICAgIH0KICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgewogICAgICAgICMgTyB3b3JrZXIgY29uZmVyZSBzZSBvIGpvZ28gasOhIGVzdMOhIGFiZXJ0byBlIGVzcGVyYSBhIG1lZGnDp8OjbyBlbSBjdXJzbzsgYSBqYW5lbGEgZGUgY29uc29sZSBkZWxlIG1vc3RyYSBvIHByb2dyZXNzby4KICAgICAgICAkYSA9IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkKCRMLldvcmtlcilgIiIsICctSm9nYXInKQogICAgICAgIGlmICgkby5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7ICRhICs9IEAoJy1PbmxpbmUnLCAnLU5vbWVPbmxpbmUnLCAiYCIkKCRvLk5vbWUpYCIiKSB9CiAgICAgICAgaWYgKFRlc3QtS2l0T3Bjb2VzKSB7ICRhICs9IEdldC1BcmdzT3Bjb2VzS2l0ICRvIH0KICAgICAgICBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1Xb3JraW5nRGlyZWN0b3J5ICRMLlJhaXogLUFyZ3VtZW50TGlzdCAkYSB8IE91dC1OdWxsCiAgICAgICAgcmV0dXJuICcnCiAgICB9CiAgICAkYyA9IEdldC1DaGFtYWRhICRvCiAgICBpZiAoLW5vdCAoVGVzdC1QYXRoICRjLkV4ZSkpIHsgcmV0dXJuICJOw6NvIGFjaGVpIG8gam9nbyBlbTpgcmBuJCgkYy5FeGUpIiB9CiAgICAkdG9rID0gW2d1aWRdOjpOZXdHdWlkKCkuVG9TdHJpbmcoJ04nKS5TdWJzdHJpbmcoMCwgOCkKICAgICRtID0gTG9jay1QbGFjYSAkdG9rOyBpZiAoJG0pIHsgcmV0dXJuICRtIH0KICAgICRhID0gQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiRQU0NvbW1hbmRQYXRoYCIiLCAnLUV4ZWN1dGFyJywgJy1Ub2tlbicsICR0b2spCiAgICBmb3JlYWNoICgkayBpbiAkUGFkcmFvLktleXMpIHsgaWYgKCRrIC1uZSAnTm9tZScpIHsgJGEgKz0gQCgiLSRrIiwgJG9bJGtdKSB9IH0KICAgIGlmICgkby5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7ICRhICs9IEAoJy1Ob21lJywgImAiJCgkby5Ob21lKWAiIikgfQogICAgdHJ5IHsgU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtQXJndW1lbnRMaXN0ICRhIC1XaW5kb3dTdHlsZSBNaW5pbWl6ZWQgLUVycm9yQWN0aW9uIFN0b3AgfCBPdXQtTnVsbCB9CiAgICBjYXRjaCB7IFVubG9jay1QbGFjYSAkdG9rOyByZXR1cm4gIkZhbGhvdSBhbyBhYnJpcjogJCgkXy5FeGNlcHRpb24uTWVzc2FnZSkiIH0KICAgICcnCn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBsaW5oYSBkZSBjb21hbmRvCiRzY3JpcHQ6U2VtUHJlZnMgPSAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLlByZWZzKSAgICMga2l0OiBzZW0gcHJlZmVyw6puY2lhcyBzYWx2YXMsIGNvbWXDp2EgcGVsbyBwYWRyYW8gZG8gLUpvZ2FyT3Bjb2VzCiRlbnRyYWRhID0gUmVhZC1QcmVmcwpmb3JlYWNoICgkayBpbiAkUGFkcmFvLktleXMpIHsgaWYgKCRQU0JvdW5kUGFyYW1ldGVycy5Db250YWluc0tleSgkaykpIHsgJGVudHJhZGFbJGtdID0gW3N0cmluZ10kUFNCb3VuZFBhcmFtZXRlcnNbJGtdIH0gfQoKaWYgKCRTaW11bGFyKSB7CiAgICAkciA9IFJlc29sdmUtT3Bjb2VzICRlbnRyYWRhCiAgICAiUGxhY2E6ICAgICQoJHNjcmlwdDpQbGFjYS5Ob21lKSAoUlRYOiAkKCRzY3JpcHQ6UGxhY2EuUnR4KSwgUlRYIDQwLzUwOiAkKCRzY3JpcHQ6UGxhY2EuUnR4NDA1MCksIEhBR1M6ICQoaWYgKCRzY3JpcHQ6UGxhY2EuSGFncykgeyRzY3JpcHQ6UGxhY2EuSGFnc30gZWxzZSB7J27Do28gaW5mb3JtYWRvJ30pKSIKICAgIEZvcm1hdC1TaW11bGFjYW8gJHIKICAgIHJldHVybgp9CgppZiAoJFByZXBhcmFyKSB7CiAgICAjICJQcmVwYXJhciBvIGpvZ28iIG5vIGNvbnNvbGUgKG8gbWVzbW8gZGEgamFuZWxhKS4gU2FpIDAgPSBwcmVwYXJhZG87IDEgPSBmYWxob3U7IDIgPSBwbGFjYSBvY3VwYWRhOyAzID0gaW5kaXNwb27DrXZlbC4KICAgIGlmICgkTC5UaXBvIC1uZSAnbG9jYWwnKSB7ICJObyBraXQsIHF1ZW0gcHJlcGFyYSDDqSBvIHByw7NwcmlvIGtpdCQoaWYgKCRMLlRlbVByZXBhcmFyKSB7Ijogd29ya2VyLnBzMSAtUHJlcGFyYXJKb2dvIGluaWNpYXIifSkuIjsgZXhpdCAzIH0KICAgICRyID0gUmVzb2x2ZS1PcGNvZXMgJGVudHJhZGE7ICRjID0gR2V0LUNoYW1hZGEgJHIuT3Bjb2VzOyAkZSA9IEdldC1QcmVwYXJvICRjLkV4ZSAkYy5CdWlsZAogICAgIlByZXBhcmFyICQoJGUuTm9tZSkgKCQoJGUuRXhlKSksIGNhY2hlICQoJEwuQ2FjaGVEaXIpIgogICAgaWYgKC1ub3QgJGUuUG9kZSkgeyAiSW5kaXNwb27DrXZlbDogJCgkZS5Qb3JxdWUpLiI7IGV4aXQgMyB9CiAgICAkdG9rID0gW2d1aWRdOjpOZXdHdWlkKCkuVG9TdHJpbmcoJ04nKS5TdWJzdHJpbmcoMCwgOCkKICAgICRtID0gTG9jay1QbGFjYSAkdG9rOyBpZiAoJG0pIHsgJG07IGV4aXQgMiB9CiAgICAkaiA9ICRudWxsOyAkcmVzID0gQHt9OyAkY29kID0gMAogICAgdHJ5IHsKICAgICAgICBmb3JlYWNoICgkZXQgaW4gR2V0LVBsYW5vUHJlcGFybyAkZSkgewogICAgICAgICAgICAkaiA9IFN0YXJ0LUV0YXBhICRlICRldAogICAgICAgICAgICB3aGlsZSAoLW5vdCAkai5Qcm9jLkhhc0V4aXRlZCkgeyBTdGFydC1TbGVlcCAtU2Vjb25kcyAyOyAkcCA9IFJlYWQtRXRhcGEgJGogJGU7IFdyaXRlLUhvc3QgLU5vTmV3bGluZSAoImByezB9OiB7MX0gZGUgezJ9LCB7M30gcyB7NH0gICAgICAgICAgIiAtZiAkZXQsICRwLkZlaXRvcywgJHAuVG90YWwsICRwLlNlZywgKEZvcm1hdC1FdGEgJHApKSB9CiAgICAgICAgICAgIFN0YXJ0LVNsZWVwIC1NaWxsaXNlY29uZHMgMzAwOyAkcCA9IFJlYWQtRXRhcGEgJGogJGU7ICcnCiAgICAgICAgICAgIGlmICgtbm90IChUZXN0LUV0YXBhT2sgJHApKSB7ICIkZXQgZmFsaG91IChjw7NkaWdvICQoJHAuQ29kaWdvKSk6ICQoJHAuVWx0aW1hKSI7ICRjb2QgPSAxOyBicmVhayB9CiAgICAgICAgICAgICIke2V0fTogJCgkcC5SZXN1bW8pIjsgJHJlc1skZXRdID0gJHAKICAgICAgICB9CiAgICAgICAgaWYgKCRjb2QgLWVxIDApIHsKICAgICAgICAgICAgaWYgKCRMaW1pdGVXYXJtIC1ndCAwKSB7ICdUZXN0ZSBjb20gLUxpbWl0ZVdhcm06IG7Do28gbWFycXVlaSBjb21vIHByZXBhcmFkby4nIH0KICAgICAgICAgICAgZWxzZSB7IEFkZC1QcmVwYXJhZG8gJGUgJHJlczsgIlByZXBhcmFkbzogJCgkZS5Ob21lKSAoZXhlICQoJGUuU2hhLlN1YnN0cmluZygwLCAxNikp4oCmKSIgfQogICAgICAgIH0KICAgIH0gZmluYWxseSB7IFN0b3AtRXRhcGEgJGo7IFVubG9jay1QbGFjYSAkdG9rIH0KICAgIGV4aXQgJGNvZAp9CgppZiAoJEluamV0YXJNcCkgewogICAgIyBNdWx0aXBsYXllciBsb2NhbDogZXNwZXJhIG8gam9nbyBERVNURSBsYXVuY2hlciBjYXJyZWdhciBhIGltYWdlbSAobWVzbWEgcmVncmEgZG8ga2l0KSBlIGNoYW1hIG8gc2NyaXB0IGRvIG11bHRpcGxheWVyLgogICAgZnVuY3Rpb24gV3JpdGUtTXAoJHQpIHsgQWRkLUNvbnRlbnQgLUxpdGVyYWxQYXRoICRMLk1wTG9nIC1WYWx1ZSAiJChHZXQtRGF0ZSAtRm9ybWF0ICdkZC9NTSBISDptbTpzcycpICR0IiAtRW5jb2RpbmcgVVRGOCB9CiAgICBXcml0ZS1NcCAiZXNwZXJhbmRvIG8gam9nbyBjYXJyZWdhciBwYXJhIGVudHJhciBjb21vICckTm9tZSciCiAgICAkYXRlID0gKEdldC1EYXRlKS5BZGRNaW51dGVzKDEwKQogICAgd2hpbGUgKChHZXQtRGF0ZSkgLWx0ICRhdGUgLWFuZCAoVGVzdC1UcmluY29NZXUgJFRva2VuKSkgewogICAgICAgICRxID0gR2V0LVByb2Nlc3MgdmljdG9yeSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSB8IFNlbGVjdC1PYmplY3QgLUZpcnN0IDEKICAgICAgICAkb2sgPSAkZmFsc2U7IGlmICgkcSkgeyB0cnkgeyAkb2sgPSBbYm9vbF0oQCgkcS5Nb2R1bGVzKSB8IFdoZXJlLU9iamVjdCB7ICRfLk1vZHVsZU5hbWUgLWxpa2UgJ3ZpY3RvcnktaW1hZ2UqJyB9KSB9IGNhdGNoIHt9IH0KICAgICAgICBpZiAoJG9rKSB7CiAgICAgICAgICAgIHRyeSB7CiAgICAgICAgICAgICAgICBpZiAoJE1wTW9kbyAtZXEgJ2JvdCcpIHsKICAgICAgICAgICAgICAgICAgICAjIHRlc3RlIHYyIG5lc3RlIFBDOiBzZXJ2aWRvciBlIGJvdCBsb2NhaXM7IG8gc2NyaXB0IGZpY2Egcm9kYW5kbyBhdMOpIG8gYXJxdWl2byBkZSBwYXJhZGEgKG8gam9nbyBmZWNob3UpCiAgICAgICAgICAgICAgICAgICAgJGFiID0gR2V0LUFyZ3NCb3QgJE1wQm90CiAgICAgICAgICAgICAgICAgICAgV3JpdGUtTXAgInRlc3RlIGNvbSBib3QgKCQoR2V0LVRleHRvQm90ICRNcEJvdCkpOiAkKCRMLk1wU2NyaXB0Qm90KSAkKCRhYiAtam9pbiAnICcpIgogICAgICAgICAgICAgICAgICAgICMgaW5qZXRhIGFpbmRhIG5vIGNhcnJlZ2FtZW50bzogZXNwZXJhIGF0w6kgMTAgbWluIG8gY2xpZW50ZSBpbmZvcm1hciBhIHBvc2nDp8OjbyAoPSBqw6Egbm8gbXVuZG8pIGFudGVzIGRvIGJvdAogICAgICAgICAgICAgICAgICAgICYgJEwuTXBTY3JpcHRCb3QgLU5vbWUgJE5vbWUgQGFiIC1QYXJhciAkUGFyYXJNcCAtRXNwZXJhUG9zIDYwMCAqPiYxIHwgRm9yRWFjaC1PYmplY3QgeyBXcml0ZS1NcCAkXyB9CiAgICAgICAgICAgICAgICB9IGVsc2VpZiAoVGVzdC1PbmxpbmVWMikgeyBXcml0ZS1NcCAnb25saW5lIHYyJzsgJiAkTC5NcFNjcmlwdCAtTm9tZSAkTm9tZSAtUHJvdG9jb2xvIDIgKj4mMSB8IEZvckVhY2gtT2JqZWN0IHsgV3JpdGUtTXAgJF8gfSB9CiAgICAgICAgICAgICAgICBlbHNlIHsgV3JpdGUtTXAgJ29ubGluZSB2MSAocmVsYXkpJzsgJiAkTC5NcFNjcmlwdCAtTm9tZSAkTm9tZSAqPiYxIHwgRm9yRWFjaC1PYmplY3QgeyBXcml0ZS1NcCAkXyB9IH0KICAgICAgICAgICAgfSBjYXRjaCB7IFdyaXRlLU1wICJmYWxob3U6ICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIiB9CiAgICAgICAgICAgIHJldHVybgogICAgICAgIH0KICAgICAgICBTdGFydC1TbGVlcCAtU2Vjb25kcyAyCiAgICB9CiAgICBXcml0ZS1NcCAnbyBqb2dvIG7Do28gY2FycmVnb3UgZW0gMTAgbWludXRvcyAob3UgZmVjaG91KTsgbXVsdGlwbGF5ZXIgbsOjbyBlbnRyb3UgbmVzdGEgc2Vzc8Ojby4nCiAgICByZXR1cm4KfQoKaWYgKCRFeGVjdXRhcikgewogICAgJEhvc3QuVUkuUmF3VUkuV2luZG93VGl0bGUgPSAnR1RBIFZJICh2aWN0b3J5KSDigJQgZGVpeGUgZXN0YSBqYW5lbGEgYWJlcnRhIGVucXVhbnRvIGpvZ2EnCiAgICAkciA9IFJlc29sdmUtT3Bjb2VzICRlbnRyYWRhOyAkYyA9IEdldC1DaGFtYWRhICRyLk9wY29lcwogICAgaWYgKC1ub3QgJFRva2VuKSB7ICRUb2tlbiA9IFtndWlkXTo6TmV3R3VpZCgpLlRvU3RyaW5nKCdOJykuU3Vic3RyaW5nKDAsIDgpOyAkbSA9IExvY2stUGxhY2EgJFRva2VuOyBpZiAoJG0pIHsgJG07IFJlYWQtSG9zdCAnRW50ZXIgcGFyYSBmZWNoYXInOyByZXR1cm4gfSB9CiAgICAkaW5pY2lvID0gR2V0LURhdGUKICAgIHRyeSB7CiAgICAgICAgaWYgKEdldC1Qcm9jZXNzIHZpY3RvcnkgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpIHsgJ091dHJvIHZpY3RvcnkuZXhlIGFicml1IGFnb3JhOiBuw6NvIGFicm8gcG9yIGNpbWEuJzsgUmVhZC1Ib3N0ICdFbnRlciBwYXJhIGZlY2hhcic7IHJldHVybiB9CiAgICAgICAgRm9ybWF0LVNpbXVsYWNhbyAkcgogICAgICAgICcnCiAgICAgICAgJHBhcmFyTXAgPSAnJwogICAgICAgIGlmICgkci5PcGNvZXMuTW9kbyAtZXEgJ211bHRpcGxheWVyJykgewogICAgICAgICAgICAkcGFyYXJNcCA9IEpvaW4tUGF0aCAkZW52OlRFTVAgImxhdW5jaGVyLW1wLXBhcmFyLSRUb2tlbi50eHQiOyBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJHBhcmFyTXAgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUKICAgICAgICAgICAgU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtV2luZG93U3R5bGUgSGlkZGVuIC1Bcmd1bWVudExpc3QgQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiRQU0NvbW1hbmRQYXRoYCIiLCAnLUluamV0YXJNcCcsICctVG9rZW4nLCAkVG9rZW4sCiAgICAgICAgICAgICAgICAnLU5vbWUnLCAiYCIkKCRyLk9wY29lcy5Ob21lKWAiIiwgJy1NcE1vZG8nLCAkci5PcGNvZXMuTXBNb2RvLCAnLU1wQm90JywgJHIuT3Bjb2VzLk1wQm90LCAnLVBhcmFyTXAnLCAiYCIkcGFyYXJNcGAiIikgfCBPdXQtTnVsbAogICAgICAgICAgICAiTXVsdGlwbGF5ZXIgKCQoaWYgKCRyLk9wY29lcy5NcE1vZG8gLWVxICdib3QnKSB7InRlc3RlIG5lc3RlIFBDIGNvbSBib3QgJChHZXQtVGV4dG9Cb3QgJHIuT3Bjb2VzLk1wQm90KSJ9IGVsc2UgeydvbmxpbmUnfSkpOiBlbnRyYSBzb3ppbmhvIHF1YW5kbyBvIGpvZ28gY2FycmVnYXIgKHJlZ2lzdHJvIGVtICQoJEwuTXBMb2cpKS4iCiAgICAgICAgfQogICAgICAgICRwID0gQHsgU2VtVGVjbGFzID0gJHRydWU7IENvbVNvbSA9ICRjLkNvbVNvbTsgU2VndW5kb3MgPSAxNDQwMDsgTm9tZSA9ICdqb2dvLXVzdWFyaW8tbGF1bmNoZXInOyBDb25zb2xlID0gJGMuQ29uc29sZTsgRXhlID0gJGMuRXhlOyBFeHRyYSA9ICRjLkV4dHJhOyBQcmludCA9IEAoKSB9CiAgICAgICAgJiAkTC5UZXN0YXIgQHAKICAgIH0gZmluYWxseSB7CiAgICAgICAgaWYgKCRwYXJhck1wKSB7IHRyeSB7IFNldC1Db250ZW50IC1MaXRlcmFsUGF0aCAkcGFyYXJNcCAtVmFsdWUgKEdldC1EYXRlIC1Gb3JtYXQgcykgfSBjYXRjaCB7fSB9ICAgIyBvIGpvZ28gZmVjaG91OiBlbmNlcnJhIG8gdGVzdGUgY29tIGJvdCAoc2Vydmlkb3IsIGJvdCwgY2xpZW50ZSkKICAgICAgICBVbmxvY2stUGxhY2EgJFRva2VuCiAgICB9CiAgICBpZiAoKChHZXQtRGF0ZSkgLSAkaW5pY2lvKS5Ub3RhbFNlY29uZHMgLWx0IDkwKSB7ICcnOyAnTyBqb2dvIGZlY2hvdSByw6FwaWRvIGRlbWFpcyDigJQgdmVqYSBhcyBtZW5zYWdlbnMgYWNpbWEuJzsgUmVhZC1Ib3N0ICdFbnRlciBwYXJhIGZlY2hhcicgfQogICAgcmV0dXJuCn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBqYW5lbGEKQWRkLVR5cGUgLUFzc2VtYmx5TmFtZSBTeXN0ZW0uV2luZG93cy5Gb3JtcywgU3lzdGVtLkRyYXdpbmcKW1N5c3RlbS5XaW5kb3dzLkZvcm1zLkFwcGxpY2F0aW9uXTo6RW5hYmxlVmlzdWFsU3R5bGVzKCkKJHNjcmlwdDpOYUphbmVsYSA9ICR0cnVlICAgIyBkYXF1aSBlbSBkaWFudGUgbyAtSm9nYXJPcGNvZXMgZG8ga2l0IHJvZGEgZW0gc2VndW5kbyBwbGFubwpSZXF1ZXN0LU9wY29lc0tpdAppZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsgJHNjcmlwdDpBdHVBZ29yYSA9IFJlYWQtQXR1YWxpemFkb0Fnb3JhIH0gICAjIHJlYWJlcnRhIGRlcG9pcyBkZSB1bSAiYXBsaWNhZGEiPwpSZXF1ZXN0LUF0dWFsaXphY2FvOyBTdGFydC1BcGxpY2FyQXR1YWxpemFjYW8gICAjIGtpdCAyMTogcHJvY3VyYSBhdHVhbGl6YcOnw6NvIGFvIGFicmlyIChlbSBzZWd1bmRvIHBsYW5vKQokc2NyaXB0OkV4ZU11ZG91ID0gVGVzdC1FeGVNdWRvdURlc2RlVWx0aW1hICAgICAgIyBQQyBsb2NhbDogbyBleGUgbXVkb3UgZGVzZGUgYSDDumx0aW1hIGFiZXJ0dXJhPwokY2luemEgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxMTAsIDExMCwgMTEwKQokZiA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuRm9ybQokZi5UZXh0ID0gJ0dUQSBWSSDigJQgdmljdG9yeSc7ICRmLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTApOyAkZi5BdXRvU2NhbGVNb2RlID0gJ0RwaScKJGYuQ2xpZW50U2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg2MDAsIDg0OCk7ICRmLkZvcm1Cb3JkZXJTdHlsZSA9ICdGaXhlZFNpbmdsZSc7ICRmLk1heGltaXplQm94ID0gJGZhbHNlOyAkZi5TdGFydFBvc2l0aW9uID0gJ0NlbnRlclNjcmVlbicKCmZ1bmN0aW9uIE5ldy1DdGwoJHRpcG8sICRwYWksICR4LCAkeSwgJHcsICRoLCAkdGV4dG8pIHsKICAgICRjID0gTmV3LU9iamVjdCAiU3lzdGVtLldpbmRvd3MuRm9ybXMuJHRpcG8iOyAkYy5Mb2NhdGlvbiA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuUG9pbnQoJHgsICR5KQogICAgJGMuU2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSgkdywgJGgpOyBpZiAoJG51bGwgLW5lICR0ZXh0bykgeyAkYy5UZXh0ID0gJHRleHRvIH07ICRwYWkuQ29udHJvbHMuQWRkKCRjKTsgJGMKfQpmdW5jdGlvbiBOZXctRGljYSgkcGFpLCAkeCwgJHksICR3LCAkaCA9IDIwKSB7ICRkID0gTmV3LUN0bCBMYWJlbCAkcGFpICR4ICR5ICR3ICRoICcnOyAkZC5Gb3JlQ29sb3IgPSAkY2luemE7ICRkLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgOC41KTsgJGQgfQoKJHRpdCA9IE5ldy1DdGwgTGFiZWwgJGYgMTYgOCA1NjAgMzQgJ0dUQSBWSSDigJQgdmljdG9yeSc7ICR0aXQuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCAxNiwgW1N5c3RlbS5EcmF3aW5nLkZvbnRTdHlsZV06OkJvbGQpCiRsUGxhY2EgPSBOZXctQ3RsIExhYmVsICRmIDE2IDQ0IDU3MCA0MCAnJzsgJGxQbGFjYS5Gb3JlQ29sb3IgPSAkY2luemEKJHMwID0gR2V0LVN1cG9ydGUKIyBMaW5oYSBkbyB0b3BvOiBubyBraXQsIGEgdmVyc8OjbyBlIG8gZXN0YWRvIGRhIGF0dWFsaXphw6fDo287IG5vIFBDIGxvY2FsLCBhIHZlcnPDo28gZG8gam9nbyAoZXhlIMO6bmljbykgZSBvIHN1cG9ydGUuCmZ1bmN0aW9uIFVwZGF0ZS1MaW5oYVRvcG8gewogICAgJGxQbGFjYS5BdXRvRWxsaXBzaXMgPSAkdHJ1ZQogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7ICRsUGxhY2EuVGV4dCA9ICJQbGFjYSBkZSB2w61kZW86ICQoJHNjcmlwdDpQbGFjYS5Ob21lKWByYG4kKEdldC1UZXh0b0F0dWFsaXphY2FvKSI7IGlmICgkdHQpIHsgJHR0LlNldFRvb2xUaXAoJGxQbGFjYSwgJGxQbGFjYS5UZXh0KSB9OyByZXR1cm4gfQogICAgJGV4ZVYgPSBpZiAoJEwuRXhlVW5pY28pIHsgJEwuRXhlVW5pY28gfSBlbHNlIHsgJEwuRXhlSm9nYXZlbCB9OyAkbm9tZVYgPSBpZiAoJEwuRXhlVW5pY28pIHsgJEwuTm9tZVVuaWNvIH0gZWxzZSB7ICRMLk5vbWVKb2dhdmVsIH0KICAgICRzaGFWID0gR2V0LVNoYUV4ZSAkZXhlVgogICAgJGxQbGFjYS5UZXh0ID0gIlBsYWNhIGRlIHbDrWRlbzogJCgkc2NyaXB0OlBsYWNhLk5vbWUpICDCtyAgVmVyc8OjbyBkbyBqb2dvOiAkbm9tZVYkKGlmICgkc2hhVikgeyIgKCQoJHNoYVYuU3Vic3RyaW5nKDAsIDgpKSkifSlgcmBuIiArICAgIyBvICJtdWRvdSBkZXNkZSBhIMO6bHRpbWEgYWJlcnR1cmEiIGZpY2EgbmEgbGluaGEgZG8gUHJlcGFyYXIKICAgICAgICAgICAgICAgICAgICJETFNTOiAkKGlmICgkczAuRGxzcykgeydkaXNwb27DrXZlbCd9IGVsc2Ugeyduw6NvIOKAlCAnICsgJHMwLkRsc3NQb3JxdWV9KSAgwrcgIEdlcmHDp8OjbyBkZSBxdWFkcm9zOiAkKGlmICgkczAuRmcpIHskczAuRmdUaXBvfSBlbHNlIHsnbsOjbyDigJQgJyArICRzMC5GZ1BvcnF1ZX0pIgp9ClVwZGF0ZS1MaW5oYVRvcG8KCiR0YWJzID0gTmV3LUN0bCBUYWJDb250cm9sICRmIDEwIDg4IDU4MCA1ODQgJG51bGwKJHRKID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5UYWJQYWdlICdKb2dhcic7ICR0QSA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGFiUGFnZSAnRW50cmFyIG5hIGZpbGEgZGUgdGVzdGVzJzsgJHRNID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5UYWJQYWdlICdNdWx0aXBsYXllcicKJHRDbyA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGFiUGFnZSAnQ29tcG9uZW50ZXMgb3BjaW9uYWlzJwokdGFicy5UYWJQYWdlcy5BZGRSYW5nZShAKCR0SiwgJHRBLCAkdE0sICR0Q28pKTsgZm9yZWFjaCAoJHQgaW4gJHRKLCAkdEEsICR0TSwgJHRDbykgeyAkdC5Vc2VWaXN1YWxTdHlsZUJhY2tDb2xvciA9ICR0cnVlIH0KIyBEaWNhIHF1ZSB2aXJhIGxpbmsgcGFyYSBhIGFiYSBDb21wb25lbnRlcyBvcGNpb25haXMgcXVhbmRvIG8gdGV4dG8gZmFsYSBkZWxhLgpmdW5jdGlvbiBOZXctRGljYUxpbmsoJHBhaSwgJHgsICR5LCAkdywgJGggPSAyMCkgewogICAgJGQgPSBOZXctQ3RsIExpbmtMYWJlbCAkcGFpICR4ICR5ICR3ICRoICcnOyAkZC5Gb3JlQ29sb3IgPSAkY2luemE7ICRkLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgOC41KQogICAgJGQuQWRkX0xpbmtDbGlja2VkKHsgJHRhYnMuU2VsZWN0ZWRUYWIgPSAkdENvIH0pOyAkZAp9CmZ1bmN0aW9uIFNldC1EaWNhTGluaygkZCwgW3N0cmluZ10kdCkgewogICAgJGQuVGV4dCA9ICR0OyAkaSA9ICR0LkluZGV4T2YoJ0NvbXBvbmVudGVzIG9wY2lvbmFpcycpCiAgICBpZiAoJGkgLWdlIDApIHsgJGQuTGlua0FyZWEgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkxpbmtBcmVhKCRpLCAyMSkgfSBlbHNlIHsgJGQuTGlua0FyZWEgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkxpbmtBcmVhKDAsIDApIH0KfQoKIyAtLS0tIGFiYSBKb2dhciAob3DDp8O1ZXM7IHZhbGVtIHRhbWLDqW0gcGFyYSBvIG11bHRpcGxheWVyIG5vIFBDIGxvY2FsKQokcGFpbmVsID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5QYW5lbDsgJHBhaW5lbC5Mb2NhdGlvbiA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuUG9pbnQoMCwgMCk7ICRwYWluZWwuU2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg1NzIsIDU1Mik7ICR0Si5Db250cm9scy5BZGQoJHBhaW5lbCkKJGRLaXQgPSBOZXctRGljYSAkcGFpbmVsIDggNCA1NTYgMzQKIyBMaW5oYSBkbyAiUHJlcGFyYXIgbyBqb2dvIiAoc8OzIFBDIGxvY2FsKTogZXN0YWRvIGRhIG1hcmNhIHBvciBoYXNoIGRvIGV4ZSArIGxpbmsgcXVlIGFicmUgYSBqYW5lbGEgZGUgcHJlcGFyby4KJGRQcmVwID0gTmV3LUN0bCBMaW5rTGFiZWwgJHBhaW5lbCA4ICQoaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7IDIxNCB9IGVsc2UgeyAyIH0pIDU1NiAzNCAnJzsgJGRQcmVwLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgOC41KQokZFByZXAuVmlzaWJsZSA9ICRMLlRpcG8gLWVxICdsb2NhbCcgLW9yICRMLlRlbVByZXBhcmFyICAgIyBubyBraXQgZmljYSBhYmFpeG8gZG8gdGV4dG8gIlZlcnPDo28gcGFyYSBqb2dhcuKApiIKJGRQcmVwLkFkZF9MaW5rQ2xpY2tlZCh7IFNob3ctUHJlcGFyYXIgfSkKJGRLaXQuVmlzaWJsZSA9ICRMLlRpcG8gLWVxICdraXQnOyAkZFByZXAuQnJpbmdUb0Zyb250KCkKJGdDID0gTmV3LUN0bCBHcm91cEJveCAkcGFpbmVsIDQgMzYgNTYyIDE1MCAnQ29uc29sZSBlIGNvbnRyb2xlcycKJHJTID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkZ0MgMTIgMjIgMjUwIDI0ICdYYm94IFNlcmllcyBTIOKAlCBtYWlzIGxldmUnCiRyWCA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdDIDI4MCAyMiAyNzAgMjQgJ1hib3ggU2VyaWVzIFgg4oCUIG1haXMgcGVzYWRvJwokY01uayA9IE5ldy1DdGwgQ2hlY2tCb3ggJGdDIDEyIDQ4IDU0MCAyNCAnTW91c2UgZSB0ZWNsYWRvJwojIHZlbG9jaWRhZGUgZGEgY8OibWVyYSBkbyBtb3VzZSAobGluaGEgU2Vuc2l0aXZpdHkgZG8gYXJxdWl2byBkZSB0ZWNsYXMpICsgZWRpdGFyIHRlY2xhcyArIHJlc3RhdXJhciBwYWRyw6NvCiRsU2VucyA9IE5ldy1DdGwgTGFiZWwgJGdDIDEyIDc5IDE0NiAyMCAnVmVsb2NpZGFkZSBkYSBjw6JtZXJhOic7ICRsU2Vucy5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDkpCiR0YlNlbnMgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlRyYWNrQmFyOyAkdGJTZW5zLkF1dG9TaXplID0gJGZhbHNlOyAkdGJTZW5zLkxvY2F0aW9uID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Qb2ludCgxNTIsIDc2KTsgJHRiU2Vucy5TaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDE1MCwgMjYpCiR0YlNlbnMuQmFja0NvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMjQ5LCAyNDksIDI0OSkgICAjIG8gZnVuZG8gZGEgYWJhIChlc3RpbG8gdmlzdWFsKTsgYSBUcmFja0JhciBuw6NvIMOpIHRyYW5zcGFyZW50ZQokdGJTZW5zLk1pbmltdW0gPSBbaW50XVtNYXRoXTo6Um91bmQoJFNlbnNNaW4gLyAkU2Vuc1Bhc3NvKTsgJHRiU2Vucy5NYXhpbXVtID0gW2ludF1bTWF0aF06OlJvdW5kKCRTZW5zTWF4IC8gJFNlbnNQYXNzbyk7ICR0YlNlbnMuVGlja1N0eWxlID0gJ05vbmUnOyAkdGJTZW5zLlNtYWxsQ2hhbmdlID0gMTsgJHRiU2Vucy5MYXJnZUNoYW5nZSA9IDQ7ICRnQy5Db250cm9scy5BZGQoJHRiU2VucykKJGxTZW5zViA9IE5ldy1DdGwgTGFiZWwgJGdDIDMwNCA3OSA0NCAyMCAnJzsgJGxTZW5zVi5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDksIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQokYlRlYyA9IE5ldy1DdGwgQnV0dG9uICRnQyAzNTAgNzUgOTIgMjYgJ0VkaXRhciB0ZWNsYXMnOyAkYlRlYy5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDguNSkKJGJTZW5zUCA9IE5ldy1DdGwgQnV0dG9uICRnQyA0NDQgNzUgMTEyIDI2ICdSZXN0YXVyYXIgcGFkcsOjbyc7ICRiU2Vuc1AuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCA4LjUpCiRkU2VucyA9IE5ldy1EaWNhICRnQyAxMiAxMDQgNTQwOyAkZFNlbnMuQXV0b0VsbGlwc2lzID0gJHRydWUgICAjIHRleHRvIGxvbmdvIChjYXJybyArIG1lbnVzKTogY29ydGEgZSBtb3N0cmEgaW50ZWlybyBuYSBkaWNhIGRvIG1vdXNlCiRkUGVyZmlsID0gTmV3LURpY2EgJGdDIDEyIDEyNCA1NDAKJGdJID0gTmV3LUN0bCBHcm91cEJveCAkcGFpbmVsIDQgMTkwIDU2MiAxNDQgJ0ltYWdlbScKJHJQciA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdJIDEyIDIyIDI3MCAyNCAnRXNjYWxhIHByw7NwcmlhIDIvMyAocmVjb21lbmRhZG8pJwokckNoID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkZ0kgMTIgNDggMjcwIDI0ICdSZXNvbHXDp8OjbyBjaGVpYSAobWFpcyBuw610aWRvKScKJHJRICA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdJIDI5MCAyMiAyNjIgMjQgJ0RMU1MgUXVhbGlkYWRlIChOVklESUEpJwokckIgID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkZ0kgMjkwIDQ4IDI2MiAyNCAnRExTUyBFcXVpbGlicmFkbycKJHJEICA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdJIDI5MCA3NCAyNjIgMjQgJ0RMU1MgRGVzZW1wZW5obyAobWFpcyBmcHMpJwokZERsc3MgPSBOZXctRGljYUxpbmsgJGdJIDEyIDk4IDU0MAokY1JUID0gTmV3LUN0bCBDaGVja0JveCAkZ0kgMTIgMTE2IDU0MCAyNCAnUmF5IHRyYWNpbmcg4oCUIHJlZmxleG9zIGUgbHV6IG1haXMgcmVhbGlzdGFzIChiZW0gbWFpcyBwZXNhZG8pJwokZ0YgPSBOZXctQ3RsIEdyb3VwQm94ICRwYWluZWwgNCAzMzggNTYyIDEwMCAnR2VyYcOnw6NvIGRlIHF1YWRyb3MnCiRjRkcgPSBOZXctQ3RsIENoZWNrQm94ICRnRiAxMiAyMiA1NDAgMjQgJ0dlcmFyIHF1YWRyb3MgMngg4oCUIGltYWdlbSBtYWlzIGZsdWlkYSAobyBjb250cm9sZSBzZWd1ZSBubyBmcHMgcmVhbCknCiRjRkQgPSBOZXctQ3RsIENoZWNrQm94ICRnRiAzMiA0OCA1MjAgMjQgJ01vc3RyYXIgbm8gdMOtdHVsbyBkYSBqYW5lbGEgbyBmcHMgcmVhbCDDlyBvIGZwcyBnZXJhZG8nCiRkRkcgPSBOZXctRGljYUxpbmsgJGdGIDMyIDcwIDUyMCAyOAokZ1YgPSBOZXctQ3RsIEdyb3VwQm94ICRwYWluZWwgNCA0NDIgNTYyIDEwOCAnVmVyc8OjbyBkbyBqb2dvIGUgb3V0cm9zJwokckogID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkZ1YgMTIgMjIgNTQwIDI0ICQoaWYgKCRMLkV4ZVVuaWNvKSB7ICJWZXJzw6NvIMO6bmljYSAoJCgkTC5Ob21lVW5pY28pKSDigJQgdG9kYXMgYXMgb3DDp8O1ZXMgbm8gbWVzbW8gam9nbyIgfSBlbHNlIHsgIkpvZ8OhdmVsICgkKCRMLk5vbWVKb2dhdmVsKSkg4oCUIGEgbWFpcyB0ZXN0YWRhIiB9KQokckRsID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkZ1YgMTIgNDggNTQwIDI0ICQoaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7ICdDb20gRExTUyDigJQgZXhwZXJpbWVudGFsJyB9IGVsc2VpZiAoJEwuRXhlVW5pY28pIHsgJ0NvbSBETFNTOiBuw6NvIHByZWNpc2EsIGEgdmVyc8OjbyDDum5pY2EgasOhIHRlbScgfSBlbHNlIHsgIkNvbSBETFNTICgkKGlmICgkc2NyaXB0OkRsc3MpIHskc2NyaXB0OkRsc3MuTm9tZX0gZWxzZSB7J27Do28gZW5jb250cmFkYSd9KSkg4oCUIGV4cGVyaW1lbnRhbDsgZXNjb2xoZXIgRExTUyB0cm9jYSBzb3ppbmhvIiB9KQokY0NoID0gTmV3LUN0bCBDaGVja0JveCAkZ1YgMTIgNzYgMjcwIDI0ICdDaMOjbyBhbHRlcm5hdGl2byAoZXhwZXJpbWVudGFsKScKJGNDaC5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNzAsIDYwLCAwKQokY1NvbSA9IE5ldy1DdGwgQ2hlY2tCb3ggJGdWIDI5MCA3NiAyNjAgMjQgJ1NvbSBsaWdhZG8nCgojIC0tLS0gYWJhIEFqdWRhcgokbEFqQXBvID0gTmV3LUN0bCBMYWJlbCAkdEEgMTAgMTAgNTUyIDI0ICRUeHRGaWxhQXBvaW87ICRsQWpBcG8uRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCAxMC41LCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKJGxBalR4dCA9IE5ldy1DdGwgTGFiZWwgJHRBIDEwIDM4IDU1MiA4MCAkVHh0QWp1ZGEKJGxBakVudiA9IE5ldy1DdGwgTGFiZWwgJHRBIDEwIDEyMiA1NTIgMTAwICRUeHRBanVkYUVudmlvOyAkbEFqRW52LkZvcmVDb2xvciA9ICRjaW56YQokYlBhID0gTmV3LUN0bCBCdXR0b24gJHRBIDEwIDQ0MCAyNjAgMzQgJ1BhcmFyIGFnb3JhIChkZXNjYXJ0YSBhIG1lZGnDp8OjbyknOyAkYlBhLlZpc2libGUgPSAkZmFsc2UKJGxBaktpdCA9IE5ldy1DdGwgTGFiZWwgJHRBIDEwIDIyMiA1NTIgNDQgJFR4dEtpdFNlcnZpZG9yOyAkbEFqS2l0LkZvcmVDb2xvciA9ICRjaW56YQokbEFqRXN0ID0gTmV3LUN0bCBMYWJlbCAkdEEgMTAgMjc0IDU1MiAxMjAgJyc7ICRsQWpFc3QuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCAxMCwgW1N5c3RlbS5EcmF3aW5nLkZvbnRTdHlsZV06OkJvbGQpCgojIC0tLS0gYWJhIE11bHRpcGxheWVyCk5ldy1DdGwgTGFiZWwgJHRNIDEwIDE0IDE0MCAyNCAnU2V1IG5vbWUgbm8gam9nbzonIHwgT3V0LU51bGwKJHROb21lID0gTmV3LUN0bCBUZXh0Qm94ICR0TSAxNTAgMTEgMjUwIDI2ICcnOyAkdE5vbWUuTWF4TGVuZ3RoID0gMjQKJGROb21lID0gTmV3LURpY2EgJHRNIDE1MCA0MCA0MDAKJGxNcEF2ID0gTmV3LUN0bCBMYWJlbCAkdE0gMTAgNjggNTUyIDk2ICRUeHRSZWRlTXA7ICRsTXBBdi5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNzAsIDYwLCAwKQokbE1wRXggPSBOZXctQ3RsIExhYmVsICR0TSAxMCAxNzAgNTUyIDY0ICdFeHBlcmltZW50YWw6IG8gb3V0cm8gam9nYWRvciBhcGFyZWNlIHBhcmEgdm9jw6ogY29tbyBvIE5QQyBtYWlzIHByw7N4aW1vLCBkZXNsaXphbmRvIGF0w6kgYSBwb3Npw6fDo28gcmVjZWJpZGEsIHNlbSBhbmltYcOnw6NvIHByw7NwcmlhLiBPcyBkb2lzIHByZWNpc2FtIGVzdGFyIGpvZ2FuZG8gYW8gbWVzbW8gdGVtcG8uJwokbE1wT3AgPSBOZXctQ3RsIExhYmVsICR0TSAxMCAyNDAgNTUyIDYwICcnOyAkbE1wT3AuRm9yZUNvbG9yID0gJGNpbnphCiMgUEMgbG9jYWw6IGNvbW8gam9nYXIgbyBtdWx0aXBsYXllciAobyBraXQgbsOjbyBtdWRhOiBsw6Egw6kgc2VtcHJlIG8gb25saW5lIGRvIGtpdCkKJGdNcCA9IE5ldy1DdGwgR3JvdXBCb3ggJHRNIDQgNjYgNTYyIDEzMiAnQ29tbyBqb2dhcicKJHJNcEJvdCA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdNcCAxMiAyMiA1NDAgMjQgJ1Rlc3RhciBuZXN0ZSBQQyAoY29tIGJvdCk6IHNlcnZpZG9yIGUgYm90IGFxdWkgbWVzbW8sIHNlbSByZWRlJwokck1wT25sID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkZ01wIDEyIDQ4IDU0MCAyNCAnT25saW5lIChzZXJ2aWRvciBkbyBwcm9qZXRvKScKIyBhcyBvcMOnw7VlcyBkbyBib3QgbnVtIHBhaW5lbCBwcsOzcHJpbzogYm90w7VlcyBkZSBvcMOnw6NvIGRvIG1lc21vIGNvbnTDqmluZXIgc2UgZXhjbHVlbSBlbnRyZSBzaQokcEJvdCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuUGFuZWw7ICRwQm90LkxvY2F0aW9uID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Qb2ludCgyOCwgNzIpOyAkcEJvdC5TaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDUyNiwgMjgpOyAkZ01wLkNvbnRyb2xzLkFkZCgkcEJvdCkKJGxNcEJvdCA9IE5ldy1DdGwgTGFiZWwgJHBCb3QgNCA2IDcwIDIyICdPIGJvdDonCiRyQm90UGUgPSBOZXctQ3RsIFJhZGlvQnV0dG9uICRwQm90IDc2IDQgOTAgMjQgJ2EgcMOpJwokckJvdENhcnJvID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkcEJvdCAxNjggNCAxMTAgMjQgJ2RlIGNhcnJvJwokckJvdEVTID0gTmV3LUN0bCBSYWRpb0J1dHRvbiAkcEJvdCAyODAgNCAyNDAgMjQgJ2VudHJhIGUgc2FpIGRvIGNhcnJvJwokZE1wQm90ID0gTmV3LURpY2EgJGdNcCAzMiAxMDIgNTIwCiRnTXAuVmlzaWJsZSA9ICRMLlRpcG8gLWVxICdsb2NhbCcKaWYgKCRMLlRpcG8gLWVxICdsb2NhbCcpIHsgJGxNcEF2LlRvcCA9IDIwNDsgJGxNcEF2LkhlaWdodCA9IDgwOyAkbE1wRXguVG9wID0gMjg4OyAkbE1wRXguSGVpZ2h0ID0gNTY7ICRsTXBPcC5Ub3AgPSAzNDg7ICRsTXBPcC5IZWlnaHQgPSA0MCB9CgojIC0tLS0gYWJhIENvbXBvbmVudGVzIG9wY2lvbmFpcwpOZXctQ3RsIExhYmVsICR0Q28gMTAgOCA1NTIgNzggJ1Blw6dhcyBkb3MgZmFicmljYW50ZXMgZGUgcGxhY2EgZGUgdsOtZGVvIHF1ZSBvIGpvZ28gdXNhIHBhcmEgRExTUyBlIGdlcmHDp8OjbyBkZSBxdWFkcm9zLiBFbGFzIG7Do28gdsOqbSBjb20gbyBwcm9qZXRvOiBjYWRhIFBDIGJhaXhhIGEgc3VhIGPDs3BpYSBkaXJldG8gZGEgY29udGEgb2ZpY2lhbCBkbyBmYWJyaWNhbnRlLCBzw7MgcXVhbmRvIHZvY8OqIGNsaWNhIGVtIEJhaXhhciBlIGFjZWl0YSBhIGxpY2Vuw6dhIGRlbGUuIEEgdmVyc8OjbyDDqSBmaXhhOyBvIGFycXVpdm8gZSBhIGFzc2luYXR1cmEgZGlnaXRhbCBzw6NvIGNvbmZlcmlkb3MgZSwgc2UgYWxnbyBuw6NvIGJhdGVyLCBuYWRhIGZpY2EgaW5zdGFsYWRvLicgfCBPdXQtTnVsbAokQ29VaSA9IEB7fQokeUNvID0gOTAKZm9yZWFjaCAoJHBhYyBpbiAkUGFjb3Rlcy5WYWx1ZXMpIHsKICAgICRnID0gTmV3LUN0bCBHcm91cEJveCAkdENvIDQgJHlDbyA1NjIgMTY4ICIkKCRwYWMuTm9tZSkg4oCUICQoJHBhYy5GYWJyaWNhbnRlKSIKICAgICRscyA9IE5ldy1DdGwgTGFiZWwgJGcgMTIgMjQgNTM4IDQwICRwYWMuU2VydmUKICAgICRsaSA9IE5ldy1DdGwgTGFiZWwgJGcgMTIgNjYgNTM4IDIyICJWZXJzw6NvICQoJHBhYy5WZXJzYW8pIMK3ICQoJHBhYy5UYW1hbmhvKSI7ICRsaS5Gb3JlQ29sb3IgPSAkY2luemEKICAgICRsZSA9IE5ldy1DdGwgTGFiZWwgJGcgMTIgOTIgMzgwIDY2ICcnOyAkbGUuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCA5LjUsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQogICAgJGJiID0gTmV3LUN0bCBCdXR0b24gJGcgNDA0IDExMiAxNDYgNDAgJ0JhaXhhci4uLic7ICRiYi5UYWcgPSAkcGFjLklkCiAgICAkYmIuQWRkX0NsaWNrKHsgcGFyYW0oJHMsICRldikgSW52b2tlLUJvdGFvQmFpeGFyICRzLlRhZyB9KQogICAgJENvVWlbJHBhYy5JZF0gPSBAeyBFc3RhZG8gPSAkbGU7IEJvdGFvID0gJGJiIH0KICAgICR5Q28gKz0gMTc2Cn0KJGxDb1N0ID0gTmV3LUN0bCBMYWJlbCAkdENvIDEwIDQ0NCA1NTIgNDggJyc7ICRsQ29TdC5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNzAsIDYwLCAwKQoKIyBUZWxhIGRlIGNvbnNlbnRpbWVudG8gcG9yIHBhY290ZS4gRGV2b2x2ZSAkdHJ1ZSBzw7MgY29tICJMaSBlIGFjZWl0byIgbWFyY2FkbyBlIEJhaXhhciBjbGljYWRvLgpmdW5jdGlvbiBTaG93LUxpY2VuY2EoJHBhYywgJGUpIHsKICAgICRkID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5Gb3JtOyAkZC5UZXh0ID0gIkJhaXhhciAkKCRwYWMuTm9tZSkiOyAkZC5Gb250ID0gJGYuRm9udDsgJGQuQXV0b1NjYWxlTW9kZSA9ICdEcGknCiAgICAkZC5DbGllbnRTaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDU4MCwgNDMwKTsgJGQuRm9ybUJvcmRlclN0eWxlID0gJ0ZpeGVkRGlhbG9nJzsgJGQuTWF4aW1pemVCb3ggPSAkZmFsc2U7ICRkLk1pbmltaXplQm94ID0gJGZhbHNlOyAkZC5TdGFydFBvc2l0aW9uID0gJ0NlbnRlclBhcmVudCcKICAgICR0ID0gTmV3LUN0bCBMYWJlbCAkZCAxNiAxMiA1NDggMzAgIkJhaXhhciBjb21wb25lbnRlIGRhICQoJHBhYy5GYWJyaWNhbnRlKSI7ICR0LkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTMsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQogICAgJHR4dCA9ICJGYWJyaWNhbnRlOiAkKCRwYWMuRmFicmljYW50ZSlgcmBuTyBxdWUgc2Vyw6EgYmFpeGFkbzogJCgkcGFjLk5vbWUpLCB2ZXJzw6NvICQoJHBhYy5WZXJzYW8pYHJgblRhbWFuaG86ICQoJHBhYy5UYW1hbmhvKWByYG5EZSBvbmRlOiAkKCRwYWMuT3JpZ2VtKWByYG5QYXJhIG9uZGU6ICQoJGUuRGVzdGlubylgcmBuYHJgbiIgKwogICAgICAgICAgICJFc3RlIGNvbXBvbmVudGUgw6kgZGEgJCgkcGFjLkZhYnJpY2FudGUpIGUgdmVtIGNvbSBhIGxpY2Vuw6dhIGRlbGEuIFF1ZW0gYWNlaXRhIGEgbGljZW7Dp2Egw6kgdm9jw6osIHBhcmEgbyBzZXUgUEM7IG8gcHJvamV0byBuw6NvIGEgYWNlaXRhIHBvciB2b2PDqiBuZW0gcmVkaXN0cmlidWkgZXN0ZXMgYXJxdWl2b3MuIgogICAgTmV3LUN0bCBMYWJlbCAkZCAxNiA0OCA1NDggMjAwICR0eHQgfCBPdXQtTnVsbAogICAgJGxsID0gTmV3LUN0bCBMaW5rTGFiZWwgJGQgMTYgMjU0IDU0OCAyNCAiTGVyIGEgbGljZW7Dp2E6ICQoJHBhYy5MaWNlbmNhKSIKICAgICRsbC5MaW5rQXJlYSA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuTGlua0FyZWEoMTUsICRwYWMuTGljZW5jYS5MZW5ndGgpCiAgICAkbGwuQWRkX0xpbmtDbGlja2VkKHsgdHJ5IHsgU3RhcnQtUHJvY2VzcyAkcGFjLkxpY2VuY2FVcmwgfSBjYXRjaCB7fSB9LkdldE5ld0Nsb3N1cmUoKSkKICAgICRsdSA9IE5ldy1DdGwgTGFiZWwgJGQgMTYgMjc4IDU0OCAzNiAkcGFjLkxpY2VuY2FVcmw7ICRsdS5Gb3JlQ29sb3IgPSAkY2luemE7ICRsdS5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDguNSkKICAgICRjayA9IE5ldy1DdGwgQ2hlY2tCb3ggJGQgMTYgMzE4IDU0OCA0MCAiTGkgZSBhY2VpdG8gYSAkKCRwYWMuTGljZW5jYSkiCiAgICAkYk9rID0gTmV3LUN0bCBCdXR0b24gJGQgMTYgMzcyIDIwMCA0NCAnQmFpeGFyJzsgJGJPay5FbmFibGVkID0gJGZhbHNlCiAgICAkYk5vID0gTmV3LUN0bCBCdXR0b24gJGQgMjI4IDM3MiAxNTAgNDQgJ0NhbmNlbGFyJwogICAgJGNrLkFkZF9DaGVja2VkQ2hhbmdlZCh7ICRiT2suRW5hYmxlZCA9ICRjay5DaGVja2VkIH0uR2V0TmV3Q2xvc3VyZSgpKQogICAgJGJPay5BZGRfQ2xpY2soeyAkZC5EaWFsb2dSZXN1bHQgPSAnT0snOyAkZC5DbG9zZSgpIH0uR2V0TmV3Q2xvc3VyZSgpKTsgJGJOby5BZGRfQ2xpY2soeyAkZC5DbG9zZSgpIH0uR2V0TmV3Q2xvc3VyZSgpKQogICAgJGQuQ2FuY2VsQnV0dG9uID0gJGJObwogICAgKCRkLlNob3dEaWFsb2coJGYpIC1lcSAnT0snKSAtYW5kICRjay5DaGVja2VkCn0KZnVuY3Rpb24gSW52b2tlLUJvdGFvQmFpeGFyKFtzdHJpbmddJGlkKSB7CiAgICAkc2NyaXB0OlBhY0NhY2hlID0gJG51bGw7ICRlID0gKEdldC1Fc3RhZG9QYWNvdGVzKVskaWRdOyAkcGFjID0gJFBhY290ZXNbJGlkXQogICAgaWYgKCRlLkFwbGljYSAtb3IgLW5vdCAkZS5Qb2RlIC1vciAkc2NyaXB0OkJhaXhhbmRvKSB7IFVwZGF0ZS1KYW5lbGEgJG51bGw7IHJldHVybiB9CiAgICBpZiAoLW5vdCAoU2hvdy1MaWNlbmNhICRwYWMgJGUpKSB7ICRsQ29TdC5UZXh0ID0gJ05hZGEgZm9pIGJhaXhhZG8gKGxpY2Vuw6dhIG7Do28gYWNlaXRhKS4nOyByZXR1cm4gfQogICAgJG0gPSBTdGFydC1CYWl4YXIgJGlkCiAgICAkbENvU3QuVGV4dCA9IGlmICgkbSkgeyAkbSB9IGVsc2UgeyAiQmFpeGFuZG8gJCgkcGFjLk5vbWUpIGRlICQoJHBhYy5PcmlnZW0uU3BsaXQoJywnKVswXSkuLi4iIH0KICAgIFVwZGF0ZS1KYW5lbGEgJG51bGwKfQoKJGxSZXMgPSBOZXctQ3RsIExhYmVsICRmIDE2IDY3OCA1NzAgODQgJyc7ICRsUmVzLkZvcmVDb2xvciA9IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDQwLCA0MCwgNDApCiRiSiA9IE5ldy1DdGwgQnV0dG9uICRmIDE2IDc2NiA0MDAgNTIgJ0pPR0FSJzsgJGJKLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTUsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQokYkouQmFja0NvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMzAsIDE0MCwgNjApOyAkYkouRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6V2hpdGU7ICRiSi5GbGF0U3R5bGUgPSAnRmxhdCcKJGJTID0gTmV3LUN0bCBCdXR0b24gJGYgNDI4IDc2NiAxNTYgNTIgJ1PDsyBtb3N0cmFyIG8gY29tYW5kbycKJGxTdCA9IE5ldy1DdGwgTGFiZWwgJGYgMTYgODIyIDU3MCAyMiAnJzsgJGxTdC5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNzAsIDYwLCAwKQojIEtpdCBzZW0gIi1TZW5zaWJpbGlkYWRlIiBubyB3b3JrZXI6IG7Do28gaMOhIGEgbGluaGEgZGEgdmVsb2NpZGFkZSBkYSBjw6JtZXJhOyBmZWNoYSBvIHbDo28gZGUgNDggcHguIENvbSBlbGEsIGEgbGluaGEKIyBmaWNhIChzZW0gIkVkaXRhciB0ZWNsYXMiOiBvIGFycXVpdm8gZGUgdGVjbGFzIMOpIGRvIGtpdCBlIGEgYXR1YWxpemHDp8OjbyBvIHJlcMO1ZSkuCiRzY3JpcHQ6TGluaGFTZW5zID0gJEwuVGlwbyAtZXEgJ2xvY2FsJyAtb3IgKCRMLlRpcG8gLWVxICdraXQnIC1hbmQgJEwuVGVtU2VucykKaWYgKCRMLlRpcG8gLWVxICdraXQnIC1hbmQgJEwuVGVtU2VucykgeyAkYlNlbnNQLkxlZnQgPSAkYlRlYy5MZWZ0OyAkYlRlYy5WaXNpYmxlID0gJGZhbHNlIH0KaWYgKCRMLlRpcG8gLWVxICdraXQnIC1hbmQgLW5vdCAkTC5UZW1TZW5zKSB7CiAgICAkZHkgPSA0OAogICAgJGdDLkhlaWdodCAtPSAkZHk7ICRkUGVyZmlsLlRvcCA9IDc2CiAgICBmb3JlYWNoICgkYyBpbiAkZ0ksICRnRiwgJGdWKSB7ICRjLlRvcCAtPSAkZHkgfQogICAgJHBhaW5lbC5IZWlnaHQgLT0gJGR5OyAkdGFicy5IZWlnaHQgLT0gJGR5OyAkZi5DbGllbnRTaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKCRmLkNsaWVudFNpemUuV2lkdGgsICgkZi5DbGllbnRTaXplLkhlaWdodCAtICRkeSkpCiAgICBmb3JlYWNoICgkYyBpbiAkbFJlcywgJGJKLCAkYlMsICRsU3QpIHsgJGMuVG9wIC09ICRkeSB9Cn0KCiR0dCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVG9vbFRpcDsgJHR0LkF1dG9Qb3BEZWxheSA9IDE1MDAwCiR0dC5TZXRUb29sVGlwKCRyUHIsICdPIHVwc2NhbGVyIGRvIHByw7NwcmlvIGpvZ28gZGVzZW5oYSBhIDIvMyBkYSByZXNvbHXDp8OjbyBlIGFtcGxpYS4gw4kgbyBwYWRyw6NvIGRhIGpvZ8OhdmVsLicpCiR0dC5TZXRUb29sVGlwKCRyQ2gsICdTZW0gcmVkdcOnw6NvIGRlIGVzY2FsYTogaW1hZ2VtIG1haXMgbsOtdGlkYSwgZnBzIG1lbm9yLicpCiR0dC5TZXRUb29sVGlwKCRyUSwgJ0RMU1MgZGEgTlZJRElBIGRlc2VuaGFuZG8gYSAyLzMgZGEgcmVzb2x1w6fDo28uIFVzYSBhIHZlcnPDo28gY29tIERMU1MgKGV4cGVyaW1lbnRhbCkuJykKJHR0LlNldFRvb2xUaXAoJHJCLCAnRExTUyBkZXNlbmhhbmRvIGEgfjU4JSBkYSByZXNvbHXDp8Ojby4nKQokdHQuU2V0VG9vbFRpcCgkckQsICdETFNTIGRlc2VuaGFuZG8gYSAxLzIgZGEgcmVzb2x1w6fDo286IG1haXMgZnBzLCBpbWFnZW0gbWFpcyBtb2xlLicpCiR0dC5TZXRUb29sVGlwKCRjUlQsICdMaWdhIG9zIHNoYWRlcnMgZGUgcmF5IHRyYWNpbmcgcXVlIGEgcmVjZWl0YSBub3JtYWwgY29ydGEuIE11aXRvIG1haXMgcGVzYWRvLicpCiR0dC5TZXRUb29sVGlwKCRjRkcsICdDcmlhIHVtIHF1YWRybyBleHRyYSBlbnRyZSBjYWRhIGRvaXM6IGRvYnJhIG8gZnBzIG1vc3RyYWRvLiBSVFggNDAvNTA6IG8gZGEgTlZJRElBOyBvdXRyYXMgUlRYOiBvIEZTUiAzIGRhIEFNRC4nKQokdHQuU2V0VG9vbFRpcCgkY0NoLCAnRVhQRVJJTUVOVEFMLCBzw7MgbmVzdGUgUEMgKG51bmNhIG5vIGtpdCk6IFZJQ1RPUllfUkVNQVBfU1lOQz0wLCBwYXJhIG8gY2jDo28gcXVlIHNvbWUgYW8gYW5kYXIgbXVpdG8uIFJpc2NvIG1lZGlkbzogcG9kZSBwZXJkZXIgYSBwbGFjYSBkZSB2w61kZW8gbmEgZW50cmFkYSBkbyBtdW5kbyAoMzQgZGUgMTE1IHZlemVzIHNlbSBvIHN5bmMsIGVtIG91dHJvIGZvcmspIGUgZmF6IGRlY2FscXVlcyBwaXNjYXJlbS4gRGVpeGUgZGVzbGlnYWRvLiBBIGNvcnJlw6fDo28gZGVmaW5pdGl2YSAoVklDVE9SWV9SRU1BUF9TWU5DX01TKSB2aXJhIHBhZHLDo28gcXVhbmRvIGVudHJhciBuYSBidWlsZCDDum5pY2EuJykKJHR0LlNldFRvb2xUaXAoJGNNbmssICJKb2dhIGNvbSBtb3VzZSBlIHRlY2xhZG8gZW0gdmV6IGRlIGNvbnRyb2xlICh0ZWNsYXMgbm8gYXJxdWl2byBkZSB0ZWNsYXMgJChpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsgJ2RvIGtpdCcgfSBlbHNlIHsgJ2Rlc3RlIFBDJyB9KSkuIENvbSBpc3RvIGxpZ2FkbyBvIGN1cnNvciBmaWNhIHByZXNvIG5hIGphbmVsYSBkbyBqb2dvOyBBbHQtVGFiIHNvbHRhLiIpCiR0dC5TZXRUb29sVGlwKCR0YlNlbnMsICdRdWFudG8gYSBjw6JtZXJhIGdpcmEgcG9yIG1vdmltZW50byBkbyBtb3VzZSAobGluaGEgU2Vuc2l0aXZpdHkgZG8gYXJxdWl2byBkZSB0ZWNsYXMpLiBHcmF2YSBzb3ppbmhvIGFvIHNvbHRhciBvIGNvbnRyb2xlOyB2YWxlIG5hIHByw7N4aW1hIHZleiBxdWUgYWJyaXIgbyBqb2dvLicpCiR0dC5TZXRUb29sVGlwKCRiVGVjLCAnQWJyZSBvIGFycXVpdm8gZGUgdGVjbGFzIG5vIEJsb2NvIGRlIE5vdGFzLiBFZGl0ZSBjb20gbyBqb2dvIGZlY2hhZG8uJykKJHR0LlNldFRvb2xUaXAoJGJTZW5zUCwgIlZvbHRhIGEgdmVsb2NpZGFkZSBkYSBjw6JtZXJhIHBhcmEgJFNlbnNQYWRyYW8gKG7Do28gbWV4ZSBuYXMgdGVjbGFzKS4iKQokdHQuU2V0VG9vbFRpcCgkY1NvbSwgJ0Rlc2xpZ2FkbzogbyBqb2dvIGFicmUgbXVkbyAoc8OzIGVsZSwgbm8gbWl4ZXIgZG8gV2luZG93cykuJykKCiRzY3JpcHQ6b2N1cGFkbyA9ICRmYWxzZQpmdW5jdGlvbiBHZXQtTW9kb0FiYSB7IHN3aXRjaCAoJHRhYnMuU2VsZWN0ZWRJbmRleCkgeyAxIHsgJ2FqdWRhcicgfSAyIHsgJ211bHRpcGxheWVyJyB9IDMgeyAnY29tcG9uZW50ZXMnIH0gZGVmYXVsdCB7ICdqb2dhcicgfSB9IH0KZnVuY3Rpb24gR2V0LURhSmFuZWxhIHsKICAgICRvID0gW29yZGVyZWRdQHt9CiAgICAkby5Nb2RvID0gR2V0LU1vZG9BYmEKICAgICRvLkNvbnNvbGUgPSBpZiAoJHJYLkNoZWNrZWQpIHsgJ1gnIH0gZWxzZSB7ICdTJyB9CiAgICAkby5SVCA9IGlmICgkY1JULkNoZWNrZWQpIHsgJzEnIH0gZWxzZSB7ICcwJyB9CiAgICAkby5VcHNjYWxpbmcgPSBpZiAoJHJDaC5DaGVja2VkKSB7ICdjaGVpYScgfSBlbHNlaWYgKCRyUS5DaGVja2VkKSB7ICdxdWFsaXR5JyB9IGVsc2VpZiAoJHJCLkNoZWNrZWQpIHsgJ2JhbGFuY2VkJyB9IGVsc2VpZiAoJHJELkNoZWNrZWQpIHsgJ3BlcmZvcm1hbmNlJyB9IGVsc2UgeyAncHJvcHJpYScgfQogICAgJG8uRkcgPSBpZiAoJGNGRy5DaGVja2VkKSB7ICcxJyB9IGVsc2UgeyAnMCcgfQogICAgJG8uRkdEZWJ1ZyA9IGlmICgkY0ZELkNoZWNrZWQpIHsgJzEnIH0gZWxzZSB7ICcwJyB9CiAgICAkby5Tb20gPSBpZiAoJGNTb20uQ2hlY2tlZCkgeyAnMScgfSBlbHNlIHsgJzAnIH0KICAgICRvLkJ1aWxkID0gaWYgKCRyRGwuQ2hlY2tlZCkgeyAnZGxzcycgfSBlbHNlIHsgJ2pvZ2F2ZWwnIH0KICAgICRvLkNoYW8gPSBpZiAoJGNDaC5DaGVja2VkKSB7ICcxJyB9IGVsc2UgeyAnMCcgfQogICAgJG8uTW5rID0gaWYgKCRjTW5rLkNoZWNrZWQpIHsgJzEnIH0gZWxzZSB7ICcwJyB9CiAgICAkby5NcE1vZG8gPSBpZiAoJHJNcE9ubC5DaGVja2VkKSB7ICdvbmxpbmUnIH0gZWxzZSB7ICdib3QnIH0KICAgICRvLk1wQm90ID0gaWYgKCRyQm90Q2Fycm8uQ2hlY2tlZCkgeyAnY2Fycm8nIH0gZWxzZWlmICgkckJvdEVTLkNoZWNrZWQpIHsgJ2VudHJhc2FpJyB9IGVsc2UgeyAncGUnIH0KICAgICRvLk5vbWUgPSAkdE5vbWUuVGV4dC5UcmltKCkKICAgICRvCn0KZnVuY3Rpb24gU2V0LU5hSmFuZWxhKCRvKSB7CiAgICAkclMuQ2hlY2tlZCA9ICRvLkNvbnNvbGUgLW5lICdYJzsgJHJYLkNoZWNrZWQgPSAkby5Db25zb2xlIC1lcSAnWCc7ICRjUlQuQ2hlY2tlZCA9ICRvLlJUIC1lcSAnMScKICAgICRyUHIuQ2hlY2tlZCA9ICRvLlVwc2NhbGluZyAtZXEgJ3Byb3ByaWEnOyAkckNoLkNoZWNrZWQgPSAkby5VcHNjYWxpbmcgLWVxICdjaGVpYScKICAgICRyUS5DaGVja2VkID0gJG8uVXBzY2FsaW5nIC1lcSAncXVhbGl0eSc7ICRyQi5DaGVja2VkID0gJG8uVXBzY2FsaW5nIC1lcSAnYmFsYW5jZWQnOyAkckQuQ2hlY2tlZCA9ICRvLlVwc2NhbGluZyAtZXEgJ3BlcmZvcm1hbmNlJwogICAgJGNGRy5DaGVja2VkID0gJG8uRkcgLWVxICcxJzsgJGNGRC5DaGVja2VkID0gJG8uRkdEZWJ1ZyAtZXEgJzEnOyAkY1NvbS5DaGVja2VkID0gJG8uU29tIC1lcSAnMScKICAgICRySi5DaGVja2VkID0gJG8uQnVpbGQgLW5lICdkbHNzJzsgJHJEbC5DaGVja2VkID0gJG8uQnVpbGQgLWVxICdkbHNzJzsgJGNDaC5DaGVja2VkID0gJG8uQ2hhbyAtZXEgJzEnCiAgICAkY01uay5DaGVja2VkID0gJG8uTW5rIC1lcSAnMScKICAgICRyTXBPbmwuQ2hlY2tlZCA9ICRvLk1wTW9kbyAtZXEgJ29ubGluZSc7ICRyTXBCb3QuQ2hlY2tlZCA9ICRvLk1wTW9kbyAtbmUgJ29ubGluZScKICAgICRyQm90Q2Fycm8uQ2hlY2tlZCA9ICRvLk1wQm90IC1lcSAnY2Fycm8nOyAkckJvdEVTLkNoZWNrZWQgPSAkby5NcEJvdCAtZXEgJ2VudHJhc2FpJzsgJHJCb3RQZS5DaGVja2VkID0gJG8uTXBCb3QgLW5vdGluICdjYXJybycsICdlbnRyYXNhaScKfQpmdW5jdGlvbiBVcGRhdGUtSmFuZWxhKCRxdWVtKSB7CiAgICBpZiAoJHNjcmlwdDpvY3VwYWRvKSB7IHJldHVybiB9OyAkc2NyaXB0Om9jdXBhZG8gPSAkdHJ1ZQogICAgdHJ5IHsKICAgICAgICAkcyA9IEdldC1TdXBvcnRlCiAgICAgICAgaWYgKCRxdWVtIC1lcSAkckogLWFuZCAkckouQ2hlY2tlZCAtYW5kICgkclEuQ2hlY2tlZCAtb3IgJHJCLkNoZWNrZWQgLW9yICRyRC5DaGVja2VkKSkgeyAkclByLkNoZWNrZWQgPSAkdHJ1ZSB9ICAgIyB6MzIgbsOjbyB0ZW0gRExTUwogICAgICAgICRyID0gUmVzb2x2ZS1PcGNvZXMgKEdldC1EYUphbmVsYSkKICAgICAgICBTZXQtTmFKYW5lbGEgJHIuT3Bjb2VzCiAgICAgICAgJGtpdCA9ICRMLlRpcG8gLWVxICdraXQnOyAka28gPSBUZXN0LUtpdE9wY29lcwogICAgICAgICMgS2l0IDIwIGNvbSAtT3Bjb2VzOiBhIE1FU01BIGFiYSBkbyBQQyBsb2NhbCAodmVyc8OjbyB2ZW0gZG8gc2Vydmlkb3I7IHNlbSBhIGVzY29saGEgZGUgdmVyc8OjbyBlIHNlbSBvICJDaMOjbyIpLgogICAgICAgICMgS2l0IHNlbSAtT3Bjb2VzOiBhIHRlbGEgZGUgYW50ZXMgKHPDsyBhIHZlcnPDo28gZGVmaW5pZGEgcG9yIHF1ZW0gb3JnYW5pemEpLgogICAgICAgIGZvcmVhY2ggKCRnIGluICRnQywgJGdJLCAkZ0YsICRnVikgeyAkZy5WaXNpYmxlID0gKC1ub3QgJGtpdCkgLW9yICRrbyB9CiAgICAgICAgJGRLaXQuVmlzaWJsZSA9ICRraXQgLWFuZCAtbm90ICRrbwogICAgICAgICRkS2l0LlRleHQgPSBpZiAoJGtpdCAtYW5kIC1ub3QgJGtvKSB7CiAgICAgICAgICAgICRwcmUgPSBpZiAoJEwuVGVtT3Bjb2VzIC1hbmQgJHNjcmlwdDpPcGNKb2IpIHsgIlBlcmd1bnRhbmRvIGFvIGtpdCBxdWFpcyBvcMOnw7VlcyBlc3RlIFBDIGFjZWl0YSAoYWxndW5zIHNlZ3VuZG9zIG5hIHByaW1laXJhIHZleikuLi5gcmBuYHJgbiIgfSBlbHNlaWYgKCRMLlRlbU9wY29lcyAtYW5kICRzY3JpcHQ6T3BjRXJybykgeyAiT3DDp8O1ZXMgaW5kaXNwb27DrXZlaXMgYWdvcmE6ICQoJHNjcmlwdDpPcGNFcnJvKS5gcmBuYHJgbiIgfSBlbHNlIHsgJycgfQogICAgICAgICAgICAiJHtwcmV9VmVyc8OjbyBwYXJhIGpvZ2FyOiBkZWZpbmlkYSBwb3IgcXVlbSBvcmdhbml6YSBvcyB0ZXN0ZXMuIE8ga2l0IGJhaXhhLCBjb25mZXJlIChoYXNoIGUgYXNzaW5hdHVyYSkgZSBhYnJlIGNvbSBhcyBjb25maWd1cmHDp8O1ZXMgY2VydGFzIHBhcmEgZXN0ZSBQQy5gcmBuYHJgbiRUeHRLaXRTZXJ2aWRvciIgfSBlbHNlIHsgJycgfQogICAgICAgIGlmICgka2l0IC1hbmQgLW5vdCAka28pIHsgJGRLaXQuU2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg1NTYsIDIwMCk7ICRkS2l0LkZvbnQgPSAkZi5Gb250OyAkZEtpdC5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYig0MCwgNDAsIDQwKSB9CiAgICAgICAgJGRQcmVwLlRvcCA9IGlmICgka2l0IC1hbmQgLW5vdCAka28pIHsgMjE0IH0gZWxzZSB7IDIgfQogICAgICAgIGlmICgka28pIHsKICAgICAgICAgICAgJGsgPSBHZXQtT3Bjb2VzS2l0OyAkdXAgPSBAKCRrLmFjZWl0YS51cHNjYWxpbmcpCiAgICAgICAgICAgICRySi5UZXh0ID0gIlZlcnPDo28gZG8gam9nbzogJCgkay5leGUpIOKAlCBkZWZpbmlkYSBwb3IgcXVlbSBvcmdhbml6YSBvcyB0ZXN0ZXMiOyAkckouQ2hlY2tlZCA9ICR0cnVlOyAkckouRW5hYmxlZCA9ICRmYWxzZQogICAgICAgICAgICAkckRsLlZpc2libGUgPSAkZmFsc2U7ICRjQ2guVmlzaWJsZSA9ICRmYWxzZTsgJGdWLlRleHQgPSAnVmVyc8OjbyBkbyBqb2dvIGUgb3V0cm9zJwogICAgICAgICAgICAkclMuRW5hYmxlZCA9ICdTJyAtaW4gQCgkay5hY2VpdGEuY29uc29sZSk7ICRyWC5FbmFibGVkID0gJ1gnIC1pbiBAKCRrLmFjZWl0YS5jb25zb2xlKQogICAgICAgICAgICAkclByLkVuYWJsZWQgPSAncHJvcHJpYScgLWluICR1cDsgJHJDaC5FbmFibGVkID0gJ2NoZWlhJyAtaW4gJHVwCiAgICAgICAgICAgICRyUS5FbmFibGVkID0gJ3F1YWxpdHknIC1pbiAkdXA7ICRyQi5FbmFibGVkID0gJ2JhbGFuY2VkJyAtaW4gJHVwOyAkckQuRW5hYmxlZCA9ICdwZXJmb3JtYW5jZScgLWluICR1cAogICAgICAgICAgICAkY1JULkVuYWJsZWQgPSBbYm9vbF0kay5hY2VpdGEucnQ7ICRjU29tLkVuYWJsZWQgPSAkay5hY2VpdGEuc29tIC1uZSAkZmFsc2UKICAgICAgICAgICAgU2V0LURpY2FMaW5rICRkRGxzcyAkKGlmICgkcy5EbHNzKSB7ICcnIH0gZWxzZSB7ICJETFNTIGluZGlzcG9uw612ZWw6ICQoJHMuRGxzc1BvcnF1ZSkuIiB9KQogICAgICAgIH0gZWxzZSB7CiAgICAgICAgICAgIGZvcmVhY2ggKCRjIGluICRyUSwgJHJCLCAkckQpIHsgJGMuRW5hYmxlZCA9ICRzLkRsc3MgfQogICAgICAgICAgICBTZXQtRGljYUxpbmsgJGREbHNzICQoaWYgKCRzLkRsc3MgLW9yICRraXQpIHsgJycgfSBlbHNlIHsgIkRMU1MgaW5kaXNwb27DrXZlbDogJCgkcy5EbHNzUG9ycXVlKS4iIH0pCiAgICAgICAgICAgICRyRGwuRW5hYmxlZCA9IFtib29sXSRzY3JpcHQ6RGxzcyAtYW5kIC1ub3QgJEwuRXhlVW5pY28KICAgICAgICB9CiAgICAgICAgJG1mID0gR2V0LU1ua0ZhbHRhCiAgICAgICAgJGNNbmsuRW5hYmxlZCA9IC1ub3QgJG1mCiAgICAgICAgJGNNbmsuVGV4dCA9IGlmICgkbWYpIHsgIk1vdXNlIGUgdGVjbGFkbyDigJQgJG1mIiB9IGVsc2UgeyAnTW91c2UgZSB0ZWNsYWRvIChvIGN1cnNvciBmaWNhIHByZXNvIG5vIGpvZ287IEFsdC1UYWIgc29sdGEpJyB9CiAgICAgICAgIyB2ZWxvY2lkYWRlIGRhIGPDom1lcmE6IFBDIGxvY2FsIChhcnF1aXZvIGRlIHRlY2xhcyBkZXN0ZSBQQykgb3Uga2l0IGNvbSAtU2Vuc2liaWxpZGFkZSwgY29tIG8gbW91c2UgZSB0ZWNsYWRvIGRpc3BvbsOtdmVsCiAgICAgICAgJHRlbVNlbnMgPSAkc2NyaXB0OkxpbmhhU2VucyAtYW5kIC1ub3QgJG1mCiAgICAgICAgZm9yZWFjaCAoJGMgaW4gJGxTZW5zLCAkdGJTZW5zLCAkbFNlbnNWLCAkYlNlbnNQLCAkZFNlbnMpIHsgJGMuVmlzaWJsZSA9ICRzY3JpcHQ6TGluaGFTZW5zIH0KICAgICAgICAkYlRlYy5WaXNpYmxlID0gJEwuVGlwbyAtZXEgJ2xvY2FsJwogICAgICAgIGZvcmVhY2ggKCRjIGluICRsU2VucywgJHRiU2VucywgJGxTZW5zViwgJGJUZWMsICRiU2Vuc1ApIHsgJGMuRW5hYmxlZCA9ICR0ZW1TZW5zIH0KICAgICAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcgLWFuZCAkTC5UZW1TZW5zIC1hbmQgLW5vdCAkc2NyaXB0OlNlbnNNZXhlbmRvIC1hbmQgLW5vdCAkc2NyaXB0OlNlbnNNc2cpIHsKICAgICAgICAgICAgJHN2ID0gR2V0LVNlbnNNbmsKICAgICAgICAgICAgaWYgKCRudWxsIC1uZSAkc3YpIHsgJHNjcmlwdDpTZW5zQ2FycmVnYW5kbyA9ICR0cnVlOyAkdGJTZW5zLlZhbHVlID0gW01hdGhdOjpNaW4oJHRiU2Vucy5NYXhpbXVtLCBbTWF0aF06Ok1heCgkdGJTZW5zLk1pbmltdW0sIFtpbnRdW01hdGhdOjpSb3VuZCgkc3YgLyAkU2Vuc1Bhc3NvKSkpOyAkc2NyaXB0OlNlbnNDYXJyZWdhbmRvID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICRsU2Vuc1YuVGV4dCA9ICRzdi5Ub1N0cmluZygnMC4wMDAnLCBbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkludmFyaWFudEN1bHR1cmUpIH0KICAgICAgICAgICAgJGRTZW5zLkZvcmVDb2xvciA9ICRjaW56YQogICAgICAgICAgICAkZFNlbnMuVGV4dCA9IGlmICgkbWYpIHsgJycgfSBlbHNlaWYgKC1ub3QgKEdldC1PcGNvZXNLaXRQcm9udG8pKSB7ICdFc3BlcmFuZG8gbyBraXQgZGl6ZXIgYSB2ZWxvY2lkYWRlIGF0dWFs4oCmJyB9CiAgICAgICAgICAgICAgICAgICAgICAgICAgZWxzZWlmICgkbnVsbCAtZXEgJHN2KSB7ICdPIGFycXVpdm8gZGUgdGVjbGFzIGRvIGtpdCBuw6NvIHRlbSBhIGxpbmhhIFNlbnNpdGl2aXR5OiBtb3ZlciBvIGNvbnRyb2xlIGFjcmVzY2VudGEuJyB9CiAgICAgICAgICAgICAgICAgICAgICAgICAgZWxzZSB7ICJQYWRyw6NvICQoKEdldC1TZW5zUGFkcmFvKS5Ub1N0cmluZygnMC4wMDAnLCBbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkludmFyaWFudEN1bHR1cmUpKS4gTWFpb3IgPSBnaXJhIG1haXMgcsOhcGlkby4gVmFsZSBuYSBwcsOzeGltYSB2ZXogcXVlIGFicmlyIG8gam9nby4iIH0KICAgICAgICAgICAgaWYgKCR0dCkgeyAkdHQuU2V0VG9vbFRpcCgkZFNlbnMsICRkU2Vucy5UZXh0KSB9CiAgICAgICAgfQogICAgICAgIGlmICgkTC5UaXBvIC1lcSAnbG9jYWwnIC1hbmQgLW5vdCAkc2NyaXB0OlNlbnNNZXhlbmRvKSB7CiAgICAgICAgICAgICRzdiA9IEdldC1TZW5zTW5rCiAgICAgICAgICAgIGlmICgkbnVsbCAtbmUgJHN2KSB7ICRzY3JpcHQ6U2Vuc0NhcnJlZ2FuZG8gPSAkdHJ1ZTsgJHRiU2Vucy5WYWx1ZSA9IFtNYXRoXTo6TWluKCR0YlNlbnMuTWF4aW11bSwgW01hdGhdOjpNYXgoJHRiU2Vucy5NaW5pbXVtLCBbaW50XVtNYXRoXTo6Um91bmQoJHN2IC8gJFNlbnNQYXNzbykpKTsgJHNjcmlwdDpTZW5zQ2FycmVnYW5kbyA9ICRmYWxzZQogICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAkbFNlbnNWLlRleHQgPSAkc3YuVG9TdHJpbmcoJzAuMDAwJywgW0dsb2JhbGl6YXRpb24uQ3VsdHVyZUluZm9dOjpJbnZhcmlhbnRDdWx0dXJlKSB9CiAgICAgICAgICAgICMgdmFsaWRhw6fDo28gZG8gYXJxdWl2byBwYXJhIG8gZXhlIHF1ZSB2YWkgcm9kYXI6IHVtIG5vbWUvdGVjbGEgZGVzY29uaGVjaWRvIGRlc2xpZ2EgbyBtb3VzZSBlIHRlY2xhZG8gbm8gam9nbwogICAgICAgICAgICAkZXhlTW5rID0gKEdldC1DaGFtYWRhICRyLk9wY29lcykuRXhlCiAgICAgICAgICAgICR0diA9IGlmICgkbWYpIHsgJG51bGwgfSBlbHNlIHsgVGVzdC1BcnF1aXZvVGVjbGFzIChHZXQtTW5rSW5pUGFyYSAkZXhlTW5rKSAoVGVzdC1FeGVUZXh0byAkZXhlTW5rICdWZWhpY2xlVG9nZ2xlJykgKFRlc3QtRXhlVGV4dG8gJGV4ZU1uayAnTWVudVRvZ2dsZScpIH0KICAgICAgICAgICAgaWYgKCR0diAtYW5kIC1ub3QgJHR2Lk9rKSB7CiAgICAgICAgICAgICAgICAkZFNlbnMuVGV4dCA9ICJBdGVuw6fDo286IG8gam9nbyByZWN1c2FyaWEgbyBhcnF1aXZvIGRlIHRlY2xhcyAoJCgkdHYuRXJybykpIGUgbyBtb3VzZSBlIHRlY2xhZG8gZmljYXJpYSBkZXNsaWdhZG8uIENvcnJpamEgZW0gRWRpdGFyIHRlY2xhcy4iCiAgICAgICAgICAgICAgICAkZFNlbnMuRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkKICAgICAgICAgICAgfSBlbHNlaWYgKC1ub3QgJHNjcmlwdDpTZW5zTXNnKSB7CiAgICAgICAgICAgICAgICAkZFNlbnMuRm9yZUNvbG9yID0gJGNpbnphCiAgICAgICAgICAgICAgICAkZFNlbnMuVGV4dCA9IGlmICgkbWYpIHsgJycgfSBlbHNlaWYgKCRudWxsIC1lcSAkc3YpIHsgJ07Do28gYWNoZWkgYSBsaW5oYSBTZW5zaXRpdml0eSBubyBhcnF1aXZvIGRlIHRlY2xhczogbW92ZXIgbyBjb250cm9sZSBhY3Jlc2NlbnRhLicgfQogICAgICAgICAgICAgICAgICAgICAgICAgICAgICBlbHNlaWYgKCR0di5DYXJybyAtb3IgJHR2Lk1lbnUpIHsgKEAoJHR2LkNhcnJvLCAkdHYuTWVudSkgfCBXaGVyZS1PYmplY3QgeyAkXyB9KSAtam9pbiAnICcgfQogICAgICAgICAgICAgICAgICAgICAgICAgICAgICBlbHNlIHsgIlBhZHLDo28gJCgkU2Vuc1BhZHJhby5Ub1N0cmluZygnMC4wMDAnLCBbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkludmFyaWFudEN1bHR1cmUpKS4gTWFpb3IgPSBnaXJhIG1haXMgcsOhcGlkby4gVmFsZSBuYSBwcsOzeGltYSB2ZXogcXVlIGFicmlyIG8gam9nby4iIH0KICAgICAgICAgICAgfQogICAgICAgICAgICBpZiAoJHR0KSB7ICR0dC5TZXRUb29sVGlwKCRkU2VucywgJGRTZW5zLlRleHQpIH0KICAgICAgICB9CiAgICAgICAgJGVoRGxzcyA9ICRyLk9wY29lcy5VcHNjYWxpbmcgLWluICdxdWFsaXR5JywnYmFsYW5jZWQnLCdwZXJmb3JtYW5jZScKICAgICAgICAkY0ZHLkVuYWJsZWQgPSAkcy5GZyAtYW5kICRlaERsc3MKICAgICAgICAkY0ZELkVuYWJsZWQgPSAkY0ZHLkVuYWJsZWQgLWFuZCAkY0ZHLkNoZWNrZWQKICAgICAgICBTZXQtRGljYUxpbmsgJGRGRyAkKGlmICgka2l0IC1hbmQgLW5vdCAka28pIHsgJycgfSBlbHNlaWYgKC1ub3QgJHMuRmcpIHsgIkluZGlzcG9uw612ZWw6ICQoJHMuRmdQb3JxdWUpLiIgfSBlbHNlaWYgKC1ub3QgJGVoRGxzcykgeyAnRXNjb2xoYSB1bSBtb2RvIERMU1MgcGFyYSBsaWJlcmFyLicgfSBlbHNlIHsgIk5lc3RhIHBsYWNhOiAkKCRzLkZnVGlwbykiIH0pCiAgICAgICAgJGNDaC5FbmFibGVkID0gJHIuT3Bjb2VzLkJ1aWxkIC1lcSAnZGxzcyc7ICRjQ2guVmlzaWJsZSA9IC1ub3QgJEwuRXhlVW5pY28gLWFuZCAtbm90ICRraXQKICAgICAgICBpZiAoJEwuVGlwbyAtZXEgJ2xvY2FsJykgewogICAgICAgICAgICAjIHByZXBhcm8gZG8gZXhlIHF1ZSB2YWkgcm9kYXIgY29tIGVzdGFzIG9ww6fDtWVzIChtYXJjYSBwb3IgaGFzaCkgKyBwZXJmaWwgc3VnZXJpZG8KICAgICAgICAgICAgJGNjID0gR2V0LUNoYW1hZGEgJHIuT3Bjb2VzOyAkcGUgPSBHZXQtUHJlcGFybyAkY2MuRXhlICRjYy5CdWlsZAogICAgICAgICAgICAkdHAgPSBHZXQtVGV4dG9QcmVwYXJvICRwZTsgJGxrID0gaWYgKC1ub3QgJHBlLlBvZGUpIHsgJycgfSBlbHNlaWYgKCRwZS5GZWl0bykgeyAnUHJlcGFyYXIgZGUgbm92bycgfSBlbHNlIHsgJ1ByZXBhcmFyIG8gam9nby4uLicgfQogICAgICAgICAgICAkZFByZXAuVGV4dCA9IGlmICgkbGspIHsgIiR0cCAgJGxrIiB9IGVsc2UgeyAkdHAgfQogICAgICAgICAgICAkZFByZXAuTGlua0FyZWEgPSBpZiAoJGxrKSB7IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuTGlua0FyZWEoKCR0cC5MZW5ndGggKyAyKSwgJGxrLkxlbmd0aCkgfSBlbHNlIHsgTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5MaW5rQXJlYSgwLCAwKSB9CiAgICAgICAgICAgICRkUHJlcC5Gb3JlQ29sb3IgPSBpZiAoJHBlLkZlaXRvKSB7IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDMwLCAxMjAsIDUwKSB9IGVsc2UgeyBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNzAsIDYwLCAwKSB9CiAgICAgICAgICAgICRkUGVyZmlsLlRleHQgPSBHZXQtVGV4dG9QZXJmaWwKICAgICAgICB9IGVsc2VpZiAoJEwuVGVtUHJlcGFyYXIpIHsKICAgICAgICAgICAgIyBraXQgMjA6IG8gZXN0YWRvIHZlbSBkbyB3b3JrZXI7IG8gLUpvZ2FyIGRvIGtpdCBqw6EgcHLDqS1jYXJyZWdhLCBlbnTDo28gYXF1aSBzw7MgaW5mb3JtYSBlIG9mZXJlY2UgYSBqYW5lbGEKICAgICAgICAgICAgJHBlID0gR2V0LVByZXBhcm8gJycgJycKICAgICAgICAgICAgJHRwID0gR2V0LVRleHRvUHJlcGFybyAkcGU7ICRsayA9IGlmICgtbm90ICRwZS5Qb2RlKSB7ICcnIH0gZWxzZWlmICgkcGUuS2l0LnJvZGFuZG8pIHsgJ1ZlciBvIHByZXBhcm8nIH0gZWxzZWlmICgkcGUuRmVpdG8pIHsgJ1ByZXBhcmFyIGRlIG5vdm8nIH0gZWxzZSB7ICdQcmVwYXJhciBvIGpvZ28uLi4nIH0KICAgICAgICAgICAgJGRQcmVwLlRleHQgPSBpZiAoJGxrKSB7ICIkdHAgICRsayIgfSBlbHNlIHsgJHRwIH0KICAgICAgICAgICAgJGRQcmVwLkxpbmtBcmVhID0gaWYgKCRsaykgeyBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkxpbmtBcmVhKCgkdHAuTGVuZ3RoICsgMiksICRsay5MZW5ndGgpIH0gZWxzZSB7IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuTGlua0FyZWEoMCwgMCkgfQogICAgICAgICAgICAkZFByZXAuRm9yZUNvbG9yID0gaWYgKCRwZS5GZWl0bykgeyBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigzMCwgMTIwLCA1MCkgfSBlbHNlIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkgfQogICAgICAgIH0KICAgICAgICBpZiAoJGtvKSB7ICRkUGVyZmlsLlRleHQgPSBHZXQtVGV4dG9QZXJmaWwgfQogICAgICAgICMgbXVsdGlwbGF5ZXIKICAgICAgICAkbXBCb3QgPSAkTC5UaXBvIC1lcSAnbG9jYWwnIC1hbmQgJHIuT3Bjb2VzLk1wTW9kbyAtZXEgJ2JvdCcKICAgICAgICAkbXBGYWx0YSA9IEdldC1NcEZhbHRhICQoaWYgKCRtcEJvdCkgeyAnYm90JyB9IGVsc2UgeyAnb25saW5lJyB9KQogICAgICAgIGlmICgkTC5UaXBvIC1lcSAnbG9jYWwnKSB7CiAgICAgICAgICAgIGZvcmVhY2ggKCRjIGluICRsTXBCb3QsICRyQm90UGUsICRyQm90Q2Fycm8sICRyQm90RVMpIHsgJGMuRW5hYmxlZCA9ICRtcEJvdCB9CiAgICAgICAgICAgICRyTXBPbmwuVGV4dCA9ICJPbmxpbmUgKHNlcnZpZG9yIGRvIHByb2pldG8sICQoaWYgKFRlc3QtT25saW5lVjIpIHsndjInfSBlbHNlIHsndjEnfSkpIgogICAgICAgICAgICAkZE1wQm90LlRleHQgPSBpZiAoLW5vdCAkbXBCb3QpIHsgJycgfSBlbHNlaWYgKCRyLk9wY29lcy5NcEJvdCAtZXEgJ3BlJykgeyAnTyBib3QgYW5kYSBhbyBzZXUgbGFkbyBlIHNlZ3VlIHZvY8OqLicgfSBlbHNlIHsgJ08gYm90IHVzYSB1bSBjYXJybyBQQVJBRE8gcGVydG8gZGUgdm9jw6o7IHNlbSBjYXJybyBwb3IgcGVydG8sIGVsZSBuw6NvIGFwYXJlY2UuJyB9CiAgICAgICAgICAgICRsTXBBdi5UZXh0ID0gaWYgKCRtcEJvdCkgeyAkVHh0UmVkZU1wQm90IH0gZWxzZSB7ICRUeHRSZWRlTXAgfQogICAgICAgICAgICAkbE1wQXYuRm9yZUNvbG9yID0gaWYgKCRtcEJvdCkgeyBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigzMCwgMTIwLCA1MCkgfSBlbHNlIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkgfQogICAgICAgICAgICAkbE1wRXguVGV4dCA9IGlmICgkbXBCb3QpIHsgJFR4dEV4TXBCb3QgfSBlbHNlIHsgJ0V4cGVyaW1lbnRhbDogbyBvdXRybyBqb2dhZG9yIGFwYXJlY2UgcGFyYSB2b2PDqiBjb21vIG8gTlBDIG1haXMgcHLDs3hpbW8sIGRlc2xpemFuZG8gYXTDqSBhIHBvc2nDp8OjbyByZWNlYmlkYSwgc2VtIGFuaW1hw6fDo28gcHLDs3ByaWEuIE9zIGRvaXMgcHJlY2lzYW0gZXN0YXIgam9nYW5kbyBhbyBtZXNtbyB0ZW1wby4nIH0KICAgICAgICB9CiAgICAgICAgJHROb21lLkVuYWJsZWQgPSAtbm90ICRtcEZhbHRhCiAgICAgICAgJGROb21lLlRleHQgPSBpZiAoJG1wRmFsdGEpIHsgIkluZGlzcG9uw612ZWw6ICRtcEZhbHRhLiIgfSBlbHNlaWYgKCRyLk9wY29lcy5Ob21lIC1ub3RtYXRjaCAkUmVnZXhOb21lKSB7ICdMZXRyYXMgc2VtIGFjZW50bywgbsO6bWVyb3MsIGVzcGHDp28sIF8gb3UgLSAoYXTDqSAyNCkuJyB9IGVsc2UgeyAnw4kgbyBub21lIHF1ZSBvcyBvdXRyb3Mgam9nYWRvcmVzIHZlZW0uJyB9CiAgICAgICAgJGxNcE9wLlRleHQgPSBpZiAoJGtvKSB7ICJVc2EgYXMgb3DDp8O1ZXMgZXNjb2xoaWRhcyBuYSBhYmEgSm9nYXIuICRUeHRLaXRTZXJ2aWRvciIgfSBlbHNlaWYgKCRraXQpIHsgJFR4dEtpdFNlcnZpZG9yIH0gZWxzZSB7ICdVc2EgYSB2ZXJzw6NvIGUgYXMgb3DDp8O1ZXMgZXNjb2xoaWRhcyBuYSBhYmEgSm9nYXIuJyB9CiAgICAgICAgIyBhanVkYXIKICAgICAgICAkZSA9IEdldC1Fc3RhZG9BanVkYQogICAgICAgICRsQWpFc3QuVGV4dCA9IGlmICgtbm90ICRlLkRpc3Bvbml2ZWwpIHsgIkluZGlzcG9uw612ZWwgbmVzdGUgUEM6ICQoJGUuUG9ycXVlKS4iIH0gZWxzZSB7ICJBZ29yYTogJCgkZS5UZXh0bykiIH0KICAgICAgICAkYlBhLlZpc2libGUgPSAkZS5EaXNwb25pdmVsIC1hbmQgJGUuUG9kZVBhcmFyQWdvcmEKICAgICAgICAjIGNvbXBvbmVudGVzIChhIGNvbmZlcsOqbmNpYSBjdXN0YSB+MSBzOiBzw7MgcXVhbmRvIGEgYWJhIGVzdMOhIGFiZXJ0YSBvdSBqw6EgaMOhIGVzdGFkbyBndWFyZGFkbykKICAgICAgICBpZiAoJHIuT3Bjb2VzLk1vZG8gLWVxICdjb21wb25lbnRlcycgLW9yICRzY3JpcHQ6UGFjQ2FjaGUpIHsKICAgICAgICAgICAgJHBzID0gR2V0LUVzdGFkb1BhY290ZXMKICAgICAgICAgICAgZm9yZWFjaCAoJHBhYyBpbiAkUGFjb3Rlcy5WYWx1ZXMpIHsKICAgICAgICAgICAgICAgICRwZSA9ICRwc1skcGFjLklkXTsgJHUgPSAkQ29VaVskcGFjLklkXQogICAgICAgICAgICAgICAgJHUuRXN0YWRvLlRleHQgPSBHZXQtVGV4dG9QYWNvdGUgJHBhYyAkcGUKICAgICAgICAgICAgICAgICR1LkVzdGFkby5Gb3JlQ29sb3IgPSBpZiAoJHBlLkVzdGFkbyAtZXEgJ29rJyAtYW5kIC1ub3QgJHBlLkFwbGljYSkgeyBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigzMCwgMTIwLCA1MCkgfSBlbHNlaWYgKCRwZS5BcGxpY2EpIHsgJGNpbnphIH0gZWxzZSB7IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDE3MCwgNjAsIDApIH0KICAgICAgICAgICAgICAgICR1LkJvdGFvLlRleHQgPSBpZiAoJHNjcmlwdDpCYWl4YW5kbyAtYW5kICRzY3JpcHQ6QmFpeGFuZG8uSWQgLWVxICRwYWMuSWQpIHsgJ0JhaXhhbmRvLi4uJyB9IGVsc2VpZiAoJHBlLkVzdGFkbyAtZXEgJ29rJykgeyAnSW5zdGFsYWRvJyB9IGVsc2VpZiAoJHBlLkVzdGFkbyAtZXEgJ2ludmFsaWRvJykgeyAnQmFpeGFyIGRlIG5vdm8uLi4nIH0gZWxzZSB7ICdCYWl4YXIuLi4nIH0KICAgICAgICAgICAgICAgICR1LkJvdGFvLkVuYWJsZWQgPSAoLW5vdCAkc2NyaXB0OkJhaXhhbmRvKSAtYW5kICgtbm90ICRwZS5BcGxpY2EpIC1hbmQgJHBlLlBvZGUgLWFuZCAkcGUuRXN0YWRvIC1uZSAnb2snCiAgICAgICAgICAgIH0KICAgICAgICB9CiAgICAgICAgIyBib3TDo28gZSByZXN1bW8KICAgICAgICBzd2l0Y2ggKCRyLk9wY29lcy5Nb2RvKSB7CiAgICAgICAgICAgICdhanVkYXInICAgICAgeyAkYkouVGV4dCA9IGlmICgtbm90ICRlLkRpc3Bvbml2ZWwpIHsgJ0lORElTUE9Ow41WRUwnIH0gZWxzZSB7IHN3aXRjaCAoJGUuQWNhbykgeyAnZW50cmFyJyB7ICdFTlRSQVIgTkEgRklMQScgfSAnc2FpcicgeyAnU0FJUiBEQSBGSUxBJyB9ICdjb250aW51YXInIHsgJ0NPTlRJTlVBUiBOQSBGSUxBJyB9IGRlZmF1bHQgeyAnUEFSQU5ETy4uLicgfSB9IH0KICAgICAgICAgICAgICAgICAgICAgICAgICAgICRiSi5FbmFibGVkID0gJGUuRGlzcG9uaXZlbCAtYW5kIFtib29sXSRlLkFjYW8gfQogICAgICAgICAgICAnbXVsdGlwbGF5ZXInIHsgJGJKLlRleHQgPSBpZiAoJG1wQm90KSB7ICdURVNUQVIgQ09NIEJPVCcgfSBlbHNlIHsgJ0VOVFJBUiBOTyBNVUxUSVBMQVlFUicgfTsgJGJKLkVuYWJsZWQgPSAoLW5vdCAkbXBGYWx0YSkgLWFuZCAoJHIuT3Bjb2VzLk5vbWUgLW1hdGNoICRSZWdleE5vbWUpIH0KICAgICAgICAgICAgJ2NvbXBvbmVudGVzJyB7ICRiSi5UZXh0ID0gJ1ZPTFRBUiBQQVJBIEpPR0FSJzsgJGJKLkVuYWJsZWQgPSAkdHJ1ZSB9CiAgICAgICAgICAgIGRlZmF1bHQgICAgICAgeyAkYkouVGV4dCA9ICdKT0dBUic7ICRiSi5FbmFibGVkID0gJHRydWUgfQogICAgICAgIH0KICAgICAgICBpZiAoJHNjcmlwdDpBdHVFc3RhZG8gLWluICdhdHVhbGl6YXInLCAnYXR1YWxpemFuZG8nLCAncmVhYnJpbmRvJykgeyAkYkouVGV4dCA9ICdBVFVBTElaQU5ETy4uLic7ICRiSi5FbmFibGVkID0gJGZhbHNlIH0gICAjIG7Do28gYWJyZSBuYWRhIGNvbSBvIGtpdCB0cm9jYW5kbyBhcnF1aXZvcwogICAgICAgIFVwZGF0ZS1MaW5oYVRvcG8KICAgICAgICAkYkouQmFja0NvbG9yID0gaWYgKCRiSi5FbmFibGVkKSB7IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDMwLCAxNDAsIDYwKSB9IGVsc2UgeyBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNTAsIDE1MCwgMTUwKSB9CiAgICAgICAgJGxSZXMuVGV4dCA9IEdldC1SZXN1bW8gJHIKICAgICAgICBpZiAoJHIuT3Bjb2VzLk1vZG8gLWluICdqb2dhcicsICdtdWx0aXBsYXllcicsICdhanVkYXInIC1hbmQgKEdldC1Bdmlzb1JlcXVpc2l0b3MpKSB7ICRsUmVzLlRleHQgKz0gImByYG5BYmFpeG8gZG8gasOhIHRlc3RhZG8gKDggR0IgZGUgdsOtZGVvLCAzMiBHQiBkZSBSQU0pOiBwb2RlIGZpY2FyIGxlbnRvIG91IGZlY2hhci4iIH0KICAgIH0gZmluYWxseSB7ICRzY3JpcHQ6b2N1cGFkbyA9ICRmYWxzZSB9Cn0KClNldC1OYUphbmVsYSAkZW50cmFkYTsgJHROb21lLlRleHQgPSAkZW50cmFkYS5Ob21lCiR0YWJzLlNlbGVjdGVkSW5kZXggPSBzd2l0Y2ggKCRlbnRyYWRhLk1vZG8pIHsgJ2FqdWRhcicgeyAxIH0gJ211bHRpcGxheWVyJyB7IDIgfSAnY29tcG9uZW50ZXMnIHsgMyB9IGRlZmF1bHQgeyAwIH0gfQpmb3JlYWNoICgkYyBpbiAkclMsICRyWCwgJHJQciwgJHJDaCwgJHJRLCAkckIsICRyRCwgJHJKLCAkckRsKSB7ICRjLkFkZF9DaGVja2VkQ2hhbmdlZCh7IHBhcmFtKCRzLCAkZSkgaWYgKCRzLkNoZWNrZWQpIHsgVXBkYXRlLUphbmVsYSAkcyB9IH0pIH0KZm9yZWFjaCAoJGMgaW4gJGNSVCwgJGNGRywgJGNGRCwgJGNDaCwgJGNTb20sICRjTW5rKSB7ICRjLkFkZF9DaGVja2VkQ2hhbmdlZCh7IHBhcmFtKCRzLCAkZSkgVXBkYXRlLUphbmVsYSAkcyB9KSB9CmZvcmVhY2ggKCRjIGluICRyTXBCb3QsICRyTXBPbmwsICRyQm90UGUsICRyQm90Q2Fycm8sICRyQm90RVMpIHsgJGMuQWRkX0NoZWNrZWRDaGFuZ2VkKHsgcGFyYW0oJHMsICRlKSBpZiAoJHMuQ2hlY2tlZCkgeyBVcGRhdGUtSmFuZWxhICRzIH0gfSkgfQokdE5vbWUuQWRkX1RleHRDaGFuZ2VkKHsgVXBkYXRlLUphbmVsYSAkdE5vbWUgfSkKIyBQcmltZWlyYSB2ZXogbm8ga2l0IChzZW0gbGF1bmNoZXIuanNvbik6IGFzIG9ww6fDtWVzIGNvbWXDp2FtIHBlbG8gcGFkcmFvIGRhIHZlcnPDo28gcGFyYSBqb2dhciAodW1hIHZleiBzw7MpLgpmdW5jdGlvbiBVc2UtUGFkcmFvS2l0IHsKICAgIGlmICgtbm90ICRzY3JpcHQ6U2VtUHJlZnMgLW9yICRzY3JpcHQ6UGFkcmFvQXBsaWNhZG8pIHsgcmV0dXJuIH0KICAgICRrID0gR2V0LU9wY29lc0tpdDsgaWYgKC1ub3QgJGsgLW9yIC1ub3QgJGsucGFkcmFvKSB7IHJldHVybiB9CiAgICAkbyA9IEdldC1EYUphbmVsYTsgZm9yZWFjaCAoJGMgaW4gJGsucGFkcmFvLktleXMpIHsgaWYgKCRrLnBhZHJhb1skY10pIHsgJG9bJGNdID0gJGsucGFkcmFvWyRjXSB9IH0KICAgICRzY3JpcHQ6b2N1cGFkbyA9ICR0cnVlOyB0cnkgeyBTZXQtTmFKYW5lbGEgJG8gfSBmaW5hbGx5IHsgJHNjcmlwdDpvY3VwYWRvID0gJGZhbHNlIH0KICAgICRzY3JpcHQ6UGFkcmFvQXBsaWNhZG8gPSAkdHJ1ZQp9ClVzZS1QYWRyYW9LaXQgICAjIGNvbSByZXNwb3N0YSBqw6EgZGlzcG9uw612ZWwgKHRlc3RlcyksIGFwbGljYSBuYSBob3JhCiMgdmVsb2NpZGFkZSBkYSBjw6JtZXJhOiBncmF2YSAwLDcgcyBkZXBvaXMgZGUgcGFyYXIgZGUgbWV4ZXIgKG7Do28gYSBjYWRhIHBhc3NvIGRvIGNvbnRyb2xlKQokcmVsU2VucyA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGltZXI7ICRyZWxTZW5zLkludGVydmFsID0gNzAwCmZ1bmN0aW9uIFNob3ctU2Vuc0dyYXZhZG8oW2RvdWJsZV0kdiwgW3N0cmluZ10kbSkgewogICAgJHNjcmlwdDpTZW5zTWV4ZW5kbyA9ICRmYWxzZTsgJHNjcmlwdDpTZW5zTXNnID0gW2Jvb2xdJG0KICAgICRkU2Vucy5UZXh0ID0gaWYgKCRtKSB7ICJOw6NvIGdyYXZlaTogJG0uIiB9IGVsc2UgeyAiR3JhdmFkbzogJCgkdi5Ub1N0cmluZygnMC4wMDAnLCBbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkludmFyaWFudEN1bHR1cmUpKS4gVmFsZSBuYSBwcsOzeGltYSB2ZXogcXVlIGFicmlyIG8gam9nby4iIH0KICAgICRkU2Vucy5Gb3JlQ29sb3IgPSBpZiAoJG0pIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkgfSBlbHNlIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMzAsIDEyMCwgNTApIH0KICAgIGlmICgkdHQpIHsgJHR0LlNldFRvb2xUaXAoJGRTZW5zLCAkZFNlbnMuVGV4dCkgfQp9CiMga2l0OiBvIHdvcmtlciBncmF2YSBlbSBzZWd1bmRvIHBsYW5vOyBlc3RlIHJlbMOzZ2lvIGN1cnRvIHJlY29saGUgYSByZXNwb3N0YSAoZSBncmF2YSBvIMO6bHRpbW8gdmFsb3Igc2UgbWV4ZXJhbSBubyBtZWlvKQokcmVsU2Vuc0tpdCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGltZXI7ICRyZWxTZW5zS2l0LkludGVydmFsID0gMzAwCiRyZWxTZW5zS2l0LkFkZF9UaWNrKHsKICAgICRtID0gUmVjZWl2ZS1TZW5zS2l0OyBpZiAoJG51bGwgLWVxICRtKSB7IHJldHVybiB9CiAgICAkdiA9ICRzY3JpcHQ6U2Vuc1BlbmRlbnRlCiAgICBpZiAoJG51bGwgLW5lICR2IC1hbmQgLW5vdCAkbSkgeyAkc2NyaXB0OlNlbnNQZW5kZW50ZSA9ICRudWxsOyAkbTIgPSBTdGFydC1TZW5zS2l0ICR2OyBpZiAoLW5vdCAkbTIpIHsgcmV0dXJuIH07ICRtID0gJG0yIH0KICAgICRyZWxTZW5zS2l0LlN0b3AoKQogICAgJHZ2ID0gaWYgKCRudWxsIC1uZSAkc2NyaXB0OlNlbnNLaXRHcmF2YWRvKSB7ICRzY3JpcHQ6U2Vuc0tpdEdyYXZhZG8gfSBlbHNlIHsgJHRiU2Vucy5WYWx1ZSAqICRTZW5zUGFzc28gfQogICAgU2hvdy1TZW5zR3JhdmFkbyAkdnYgJG0KfSkKJHJlbFNlbnMuQWRkX1RpY2soewogICAgJHJlbFNlbnMuU3RvcCgpCiAgICAkdiA9ICR0YlNlbnMuVmFsdWUgKiAkU2Vuc1Bhc3NvCiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsKICAgICAgICAkc2NyaXB0OlNlbnNNc2cgPSAkZmFsc2U7ICRkU2Vucy5Gb3JlQ29sb3IgPSAkY2luemE7ICRkU2Vucy5UZXh0ID0gJ0dyYXZhbmRvIG5vIGtpdOKApicKICAgICAgICAkbSA9IFN0YXJ0LVNlbnNLaXQgJHYKICAgICAgICBpZiAoJG0pIHsgU2hvdy1TZW5zR3JhdmFkbyAkdiAkbSB9IGVsc2UgeyAkcmVsU2Vuc0tpdC5TdGFydCgpIH0KICAgICAgICByZXR1cm4KICAgIH0KICAgICRtID0gU2V0LVNlbnNNbmsgJHY7IFNob3ctU2Vuc0dyYXZhZG8gJHYgJG0KfSkKJHRiU2Vucy5BZGRfVmFsdWVDaGFuZ2VkKHsKICAgIGlmICgkc2NyaXB0OlNlbnNDYXJyZWdhbmRvKSB7IHJldHVybiB9CiAgICAkbFNlbnNWLlRleHQgPSAoJHRiU2Vucy5WYWx1ZSAqICRTZW5zUGFzc28pLlRvU3RyaW5nKCcwLjAwMCcsIFtHbG9iYWxpemF0aW9uLkN1bHR1cmVJbmZvXTo6SW52YXJpYW50Q3VsdHVyZSkKICAgICRzY3JpcHQ6U2Vuc01leGVuZG8gPSAkdHJ1ZTsgJHJlbFNlbnMuU3RvcCgpOyAkcmVsU2Vucy5TdGFydCgpCn0pCiRiVGVjLkFkZF9DbGljayh7ICRpbmkgPSBHZXQtTW5rSW5pUGFyYSAkTC5FeGVVbmljbzsgaWYgKCRpbmkgLWFuZCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkaW5pKSkgeyAkc2NyaXB0OlByb2NOb3RlcGFkID0gU3RhcnQtUHJvY2VzcyBub3RlcGFkLmV4ZSAtQXJndW1lbnRMaXN0ICJgIiRpbmlgIiIgLVBhc3NUaHJ1IH0gfSkKJGJTZW5zUC5BZGRfQ2xpY2soeyAkdGJTZW5zLlZhbHVlID0gW2ludF1bTWF0aF06OlJvdW5kKChHZXQtU2Vuc1BhZHJhbykgLyAkU2Vuc1Bhc3NvKSB9KQokdGFicy5BZGRfU2VsZWN0ZWRJbmRleENoYW5nZWQoeyAkbFN0LlRleHQgPSAnJzsgaWYgKChHZXQtTW9kb0FiYSkgLWVxICdjb21wb25lbnRlcycgLWFuZCAtbm90ICRzY3JpcHQ6QmFpeGFuZG8pIHsgJHNjcmlwdDpQYWNDYWNoZSA9ICRudWxsIH0KICAgIGlmICgoR2V0LU1vZG9BYmEpIC1lcSAnam9nYXInKSB7IFJlcXVlc3QtT3Bjb2VzS2l0IH0gICAjIGFvIGFicmlyIGEgYWJhIChuw6NvIGVtIGxvb3ApOyBhIHJlc3Bvc3RhIGNoZWdhIHBlbG8gcmVsw7NnaW8KICAgIFVwZGF0ZS1KYW5lbGEgJHRhYnMgfSkKJHJlbG9naW8gPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlRpbWVyOyAkcmVsb2dpby5JbnRlcnZhbCA9IDQwMDAKJHNjcmlwdDpQcm9jQWJyaXIgPSAkbnVsbDsgJHNjcmlwdDpCYWl4YW5kbyA9ICRudWxsOyAkc2NyaXB0OlBhY0NhY2hlID0gJG51bGwKJHJlbG9naW8uQWRkX1RpY2soewogICAgaWYgKFJlY2VpdmUtQXR1YWxpemFjYW8pIHsgICAjIHZlcmlmaWNhci9hcGxpY2FyIGRhIGF0dWFsaXphw6fDo28gZG8ga2l0IHRlcm1pbm91CiAgICAgICAgaWYgKCRzY3JpcHQ6QXR1RXN0YWRvIC1lcSAncmVhYnJpbmRvJykgeyAkcmVsb2dpby5TdG9wKCk7IFJlc3RhcnQtTGF1bmNoZXI7ICRmLkNsb3NlKCk7IHJldHVybiB9CiAgICAgICAgVXBkYXRlLUphbmVsYSAkbnVsbDsgcmV0dXJuCiAgICB9CiAgICBpZiAoUmVjZWl2ZS1PcGNvZXNLaXQpIHsgICAjIGNoZWdvdSBhIHJlc3Bvc3RhIGRvIC1Kb2dhck9wY29lcwogICAgICAgIFVzZS1QYWRyYW9LaXQ7IFVwZGF0ZS1KYW5lbGEgJG51bGw7IHJldHVybgogICAgfQogICAgaWYgKCRzY3JpcHQ6UHJvY05vdGVwYWQgLWFuZCAkc2NyaXB0OlByb2NOb3RlcGFkLkhhc0V4aXRlZCkgeyAkc2NyaXB0OlByb2NOb3RlcGFkID0gJG51bGw7ICRzY3JpcHQ6U2Vuc01zZyA9ICRmYWxzZTsgVXBkYXRlLUphbmVsYSAkbnVsbDsgcmV0dXJuIH0gICAjIHJldmFsaWRhIG8gYXJxdWl2byBkZSB0ZWNsYXMgZGVwb2lzIGRlIGVkaXRhcgogICAgaWYgKCRzY3JpcHQ6QmFpeGFuZG8gLWFuZCAkc2NyaXB0OkJhaXhhbmRvLlByb2MuSGFzRXhpdGVkKSB7ICAgIyBmaW0gZG8gZG93bmxvYWQgZGUgdW0gY29tcG9uZW50ZQogICAgICAgICRtID0gQ29tcGxldGUtQmFpeGFyOyAkbENvU3QuVGV4dCA9ICRtOyBVcGRhdGUtSmFuZWxhICRudWxsCiAgICAgICAgJG9rID0gJG0gLWxpa2UgJyppbnN0YWxhZG8gZSBjb25mZXJpZG8qJwogICAgICAgIFt2b2lkXVtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygkbSwgJ0dUQSBWSSDigJQgY29tcG9uZW50ZXMgb3BjaW9uYWlzJywgJ09LJywgJChpZiAoJG9rKSB7J0luZm9ybWF0aW9uJ30gZWxzZSB7J1dhcm5pbmcnfSkpCiAgICAgICAgcmV0dXJuCiAgICB9CiAgICBpZiAoJHNjcmlwdDpQcm9jQWJyaXIgLWFuZCAkc2NyaXB0OlByb2NBYnJpci5IYXNFeGl0ZWQpIHsgICAjIHJlc3VsdGFkbyBkYSBpbnNjcmnDp8OjbyBzZW0gY29udml0ZQogICAgICAgICRjID0gJHNjcmlwdDpQcm9jQWJyaXIuRXhpdENvZGU7ICRzY3JpcHQ6UHJvY0FicmlyID0gJG51bGw7ICRzY3JpcHQ6RXN0YWRvQ2FjaGUgPSAkbnVsbAogICAgICAgICRsU3QuVGV4dCA9IEdldC1UZXh0b0FicmlyICRjOyBVcGRhdGUtSmFuZWxhICRudWxsCiAgICAgICAgaWYgKCRjIC1uZSAwKSB7IFt2b2lkXVtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygoR2V0LVRleHRvQWJyaXIgJGMpLCAnR1RBIFZJIOKAlCBmaWxhIGRlIHRlc3RlcycsICdPSycsICQoaWYgKCRjIC1lcSA1KSB7J0luZm9ybWF0aW9uJ30gZWxzZSB7J1dhcm5pbmcnfSkpIH0KICAgICAgICByZXR1cm4KICAgIH0KICAgIGlmICgoR2V0LU1vZG9BYmEpIC1lcSAnYWp1ZGFyJyAtYW5kICRMLlRpcG8gLWVxICdraXQnKSB7IFVwZGF0ZS1KYW5lbGEgJG51bGwgfQp9KTsgJHJlbG9naW8uU3RhcnQoKQpVcGRhdGUtSmFuZWxhICRudWxsCgokYlMuQWRkX0NsaWNrKHsKICAgICRyID0gUmVzb2x2ZS1PcGNvZXMgKEdldC1EYUphbmVsYSkKICAgICR2ID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5Gb3JtOyAkdi5UZXh0ID0gJ08gcXVlIHZhaSBzZXIgZmVpdG8nOyAkdi5DbGllbnRTaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDg2MCwgNTYwKTsgJHYuU3RhcnRQb3NpdGlvbiA9ICdDZW50ZXJQYXJlbnQnCiAgICAkdGIgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlRleHRCb3g7ICR0Yi5NdWx0aWxpbmUgPSAkdHJ1ZTsgJHRiLlJlYWRPbmx5ID0gJHRydWU7ICR0Yi5TY3JvbGxCYXJzID0gJ0JvdGgnOyAkdGIuV29yZFdyYXAgPSAkZmFsc2UKICAgICR0Yi5Eb2NrID0gJ0ZpbGwnOyAkdGIuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnQ29uc29sYXMnLCA5LjUpOyAkdGIuVGV4dCA9IEZvcm1hdC1TaW11bGFjYW8gJHI7ICR2LkNvbnRyb2xzLkFkZCgkdGIpCiAgICAkdi5BZGRfU2hvd24oeyAkdGIuU2VsZWN0aW9uU3RhcnQgPSAwOyAkdGIuU2VsZWN0aW9uTGVuZ3RoID0gMCB9KQogICAgW3ZvaWRdJHYuU2hvd0RpYWxvZygkZikKfSkKCiMgLS0tLSBqYW5lbGEgIlByZXBhcmFyIG8gam9nbyIgKFBDIGxvY2FsKS4gRXRhcGFzIGVtIGZpbGE7IHBhdXNhciBzb2x0YSBhIHBsYWNhOyBjb250aW51YXIgcmV0b21hIHBlbG8gY2FjaGUuCmZ1bmN0aW9uIFN0YXJ0LVByZXBFdGFwYSB7CiAgICAkcCA9ICRzY3JpcHQ6UHJlcDsgJHUgPSAkc2NyaXB0OlByZXBVaQogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7ICAgIyBvIGtpdCByb2RhIGFzIGV0YXBhcyBlbSBzZWd1bmRvIHBsYW5vOyBhIGphbmVsYSBzw7MgYWNvbXBhbmhhIHBlbG8gZXN0YWRvCiAgICAgICAgJGtwID0gU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtV2luZG93U3R5bGUgSGlkZGVuIC1Xb3JraW5nRGlyZWN0b3J5ICRMLlJhaXogLVBhc3NUaHJ1IC1Bcmd1bWVudExpc3QgQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiQoJEwuV29ya2VyKWAiIiwgJy1QcmVwYXJhckpvZ28nLCAnaW5pY2lhcicpCiAgICAgICAgdHJ5IHsgW3ZvaWRdJGtwLkhhbmRsZSB9IGNhdGNoIHt9CiAgICAgICAgJHAuS2l0UHJvYyA9ICRrcDsgJHUuSW5pLkVuYWJsZWQgPSAkZmFsc2U7ICR1LlBhdS5FbmFibGVkID0gJHRydWU7ICR1LlN0LlRleHQgPSAnUGVkaW5kbyBhbyBraXQgcGFyYSBwcmVwYXJhci4uLic7IHJldHVybgogICAgfQogICAgaWYgKC1ub3QgJHAuVG9rKSB7ICR0b2sgPSBbZ3VpZF06Ok5ld0d1aWQoKS5Ub1N0cmluZygnTicpLlN1YnN0cmluZygwLCA4KTsgJG0gPSBMb2NrLVBsYWNhICR0b2s7IGlmICgkbSkgeyAkdS5TdC5UZXh0ID0gJG07IHJldHVybiB9OyAkcC5Ub2sgPSAkdG9rIH0KICAgIHRyeSB7ICRwLkpvYiA9IFN0YXJ0LUV0YXBhICRwLkUgJHAuUGxhbm9bJHAuSWR4XSB9IGNhdGNoIHsgVW5sb2NrLVBsYWNhICRwLlRvazsgJHAuVG9rID0gJyc7ICR1LlN0LlRleHQgPSAiTsOjbyBjb25zZWd1aSBhYnJpciBvIHByZXBhcm86ICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIjsgcmV0dXJuIH0KICAgICR1LkluaS5FbmFibGVkID0gJGZhbHNlOyAkdS5QYXUuRW5hYmxlZCA9ICR0cnVlOyAkdS5TdC5UZXh0ID0gJ0NvbWXDp2FuZG8uLi4nCn0KZnVuY3Rpb24gU3VzcGVuZC1QcmVwIHsKICAgICRwID0gJHNjcmlwdDpQcmVwOyAkdSA9ICRzY3JpcHQ6UHJlcFVpCiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsKICAgICAgICBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1XaW5kb3dTdHlsZSBIaWRkZW4gLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiAtQXJndW1lbnRMaXN0IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkKCRMLldvcmtlcilgIiIsICctUHJlcGFyYXJKb2dvJywgJ3BhdXNhcicpIHwgT3V0LU51bGwKICAgICAgICAkcC5LaXRQcm9jID0gJG51bGw7ICRwLktpdFZpc3RvID0gJGZhbHNlCiAgICAgICAgJHUuSW5pLlRleHQgPSAnQ29udGludWFyJzsgJHUuSW5pLkVuYWJsZWQgPSAkdHJ1ZTsgJHUuUGF1LkVuYWJsZWQgPSAkZmFsc2UKICAgICAgICAkdS5TdC5UZXh0ID0gJ1BhdXNhZG8uIE8gcXVlIGrDoSBmb2kgZmVpdG8gZmljYSBubyBjYWNoZSBkbyBraXQ7IENvbnRpbnVhciByZXRvbWEgZGUgb25kZSBwYXJvdS4nOyByZXR1cm4KICAgIH0KICAgIFN0b3AtRXRhcGEgJHAuSm9iOyAkcC5Kb2IgPSAkbnVsbDsgaWYgKCRwLlRvaykgeyBVbmxvY2stUGxhY2EgJHAuVG9rOyAkcC5Ub2sgPSAnJyB9CiAgICAkdS5JbmkuVGV4dCA9ICdDb250aW51YXInOyAkdS5JbmkuRW5hYmxlZCA9ICR0cnVlOyAkdS5QYXUuRW5hYmxlZCA9ICRmYWxzZQogICAgJHUuU3QuVGV4dCA9ICdQYXVzYWRvLiBPIHF1ZSBqw6EgZm9pIGZlaXRvIGZpY2Egbm8gY2FjaGU7IENvbnRpbnVhciByZXRvbWEgZGUgb25kZSBwYXJvdS4nCn0KZnVuY3Rpb24gVXBkYXRlLVByZXBLaXQgewogICAgJHAgPSAkc2NyaXB0OlByZXA7ICR1ID0gJHNjcmlwdDpQcmVwVWkKICAgIGlmICgkcC5LaXRQcm9jIC1hbmQgJHAuS2l0UHJvYy5IYXNFeGl0ZWQpIHsKICAgICAgICAkYyA9ICRwLktpdFByb2MuRXhpdENvZGU7ICRwLktpdFByb2MgPSAkbnVsbAogICAgICAgIGlmICgkYyAtbmUgMCAtYW5kICRjIC1uZSA1KSB7CiAgICAgICAgICAgICR1LlN0LlRleHQgPSBzd2l0Y2ggKCRjKSB7IDMgeyAnTyBraXQgYWluZGEgbsOjbyB0ZW0gYSBwYXN0YSBkbyBqb2dvOiBlbnRyZSBuYSBmaWxhIGRlIHRlc3RlcyBvdSBhYnJhIG8gaW5pY2lhci5jbWQgdW1hIHZlei4nIH0KICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgNCB7ICdBZ29yYSBuw6NvIGTDoTogaMOhIHVtYSBtZWRpw6fDo28gcm9kYW5kbyBvdSBvIGpvZ28gZXN0w6EgYWJlcnRvLiBUZW50ZSBkZSBub3ZvIGRhcXVpIGEgcG91Y28uJyB9CiAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIGRlZmF1bHQgeyAiTyBraXQgbsOjbyBjb25zZWd1aXUgY29tZcOnYXIgKGPDs2RpZ28gJGMpLiIgfSB9CiAgICAgICAgICAgICR1LkluaS5UZXh0ID0gJ1RlbnRhciBkZSBub3ZvJzsgJHUuSW5pLkVuYWJsZWQgPSAkdHJ1ZTsgJHUuUGF1LkVuYWJsZWQgPSAkZmFsc2U7IHJldHVybgogICAgICAgIH0KICAgICAgICAkcC5LaXRWaXN0byA9ICR0cnVlCiAgICB9CiAgICBpZiAoLW5vdCAkcC5LaXRWaXN0byAtYW5kIC1ub3QgJHAuS2l0UHJvYykgeyByZXR1cm4gfQogICAgJGsgPSBHZXQtRXN0YWRvUHJlcGFyb0tpdDsgaWYgKC1ub3QgJGspIHsgcmV0dXJuIH0KICAgIGlmICgkay5yb2RhbmRvKSB7CiAgICAgICAgJHAuS2l0VmlzdG8gPSAkdHJ1ZTsgJHNoID0gJGsuZXRhcGEgLW5lICd3YXJtJwogICAgICAgIGlmICgkcC5FdGFwYSAtbmUgJGsuZXRhcGEpIHsgJHAuRXRhcGEgPSAkay5ldGFwYTsgJHAuVDEgPSAkbnVsbDsgJHAuTjEgPSAwIH0KICAgICAgICBpZiAoW2ludF0kay5mZWl0b3MgLWd0IDAgLWFuZCAkbnVsbCAtZXEgJHAuVDEpIHsgJHAuVDEgPSBbaW50XSRrLnNlZzsgJHAuTjEgPSBbaW50XSRrLmZlaXRvcyB9CiAgICAgICAgJHIgPSBbcHNjdXN0b21vYmplY3RdQHsgRXRhcGEgPSAkKGlmICgkc2gpIHsgJ3NoYWRlcnMnIH0gZWxzZSB7ICd3YXJtJyB9KTsgRmVpdG9zID0gW2ludF0kay5mZWl0b3M7IFRvdGFsID0gW2ludF0kay50b3RhbDsgU2VnID0gW2ludF0kay5zZWc7IFQxID0gJHAuVDE7IE4xID0gJHAuTjEgfQogICAgICAgICRwYiA9IGlmICgkc2gpIHsgJHUuUGIxIH0gZWxzZSB7ICR1LlBiMS5WYWx1ZSA9ICR1LlBiMS5NYXhpbXVtOyAkdS5QYjIgfQogICAgICAgIGlmICgkci5Ub3RhbCAtZ3QgMCkgeyAkcGIuTWF4aW11bSA9ICRyLlRvdGFsOyAkcGIuVmFsdWUgPSBbTWF0aF06Ok1pbigkci5GZWl0b3MsICRyLlRvdGFsKSB9CiAgICAgICAgJHUuU3QuVGV4dCA9ICIkKGlmICgkc2gpIHsnVHJhZHV6aW5kbyBzaGFkZXJzJ30gZWxzZSB7J0FxdWVjZW5kbyBwaXBlbGluZXMnfSk6ICQoJHIuRmVpdG9zKSBkZSAkKCRyLlRvdGFsKSDCtyAkKCRyLlNlZykgcyDCtyAkKEZvcm1hdC1FdGEgJHIpYHJgblBvZGUgZmVjaGFyIGVzdGEgamFuZWxhOiBvIGtpdCBjb250aW51YSBlbSBzZWd1bmRvIHBsYW5vLiIKICAgICAgICAkdS5JbmkuRW5hYmxlZCA9ICRmYWxzZTsgJHUuUGF1LkVuYWJsZWQgPSAkdHJ1ZTsgcmV0dXJuCiAgICB9CiAgICBpZiAoJHAuS2l0UHJvYykgeyByZXR1cm4gfSAgICMgbyBpbmljaWFyIGFpbmRhIG7Do28gcmVzcG9uZGV1CiAgICAkcC5LaXRWaXN0byA9ICRmYWxzZTsgJHUuUGF1LkVuYWJsZWQgPSAkZmFsc2UKICAgIGlmICgkay5wcmVwYXJhZG8pIHsKICAgICAgICBmb3JlYWNoICgkYiBpbiAkdS5QYjEsICR1LlBiMikgeyAkYi5NYXhpbXVtID0gW01hdGhdOjpNYXgoMSwgJGIuTWF4aW11bSk7ICRiLlZhbHVlID0gJGIuTWF4aW11bSB9CiAgICAgICAgJHUuSW5pLlRleHQgPSAnUHJvbnRvJzsgJHUuSW5pLkVuYWJsZWQgPSAkZmFsc2U7ICRwLkZpbSA9ICR0cnVlOyAkdS5TdC5UZXh0ID0gIlByb250bzogam9nbyBwcmVwYXJhZG8gcGFyYSAkKCRrLm5vbWUpLiBQb2RlIGZlY2hhciBlIGpvZ2FyLiIKICAgIH0gZWxzZWlmICgkay5lcnJvKSB7ICR1LkluaS5UZXh0ID0gJ1RlbnRhciBkZSBub3ZvJzsgJHUuSW5pLkVuYWJsZWQgPSAkdHJ1ZTsgJHUuU3QuVGV4dCA9ICJGYWxob3U6ICQoJGsuZXJybykiIH0KICAgIGVsc2UgeyAkdS5JbmkuVGV4dCA9ICdDb250aW51YXInOyAkdS5JbmkuRW5hYmxlZCA9ICR0cnVlOyAkdS5TdC5UZXh0ID0gJ1BhdXNhZG8uIENvbnRpbnVhciByZXRvbWEgZGUgb25kZSBwYXJvdS4nIH0KfQpmdW5jdGlvbiBVcGRhdGUtUHJlcCB7CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsgaWYgKCRzY3JpcHQ6UHJlcCkgeyBVcGRhdGUtUHJlcEtpdCB9OyByZXR1cm4gfQogICAgJHAgPSAkc2NyaXB0OlByZXA7ICR1ID0gJHNjcmlwdDpQcmVwVWk7IGlmICgtbm90ICRwIC1vciAtbm90ICRwLkpvYikgeyByZXR1cm4gfQogICAgJHIgPSBSZWFkLUV0YXBhICRwLkpvYiAkcC5FCiAgICAkc2ggPSAkci5FdGFwYSAtZXEgJ3NoYWRlcnMnOyAkcGIgPSBpZiAoJHNoKSB7ICR1LlBiMSB9IGVsc2UgeyAkdS5QYjIgfTsgJGxiID0gaWYgKCRzaCkgeyAkdS5MMSB9IGVsc2UgeyAkdS5MMiB9CiAgICAkbm9tZUV0ID0gaWYgKCRzaCkgeyAnVHJhZHV6aW5kbyBzaGFkZXJzJyB9IGVsc2UgeyAnQXF1ZWNlbmRvIHBpcGVsaW5lcycgfQogICAgaWYgKCRyLlRvdGFsIC1ndCAwKSB7ICRwYi5NYXhpbXVtID0gJHIuVG90YWw7ICRwYi5WYWx1ZSA9IFtNYXRoXTo6TWluKCRyLkZlaXRvcywgJHIuVG90YWwpIH0KICAgICR1LlN0LlRleHQgPSAiJHtub21lRXR9OiAkKCRyLkZlaXRvcykgZGUgJChpZiAoJHNoIC1hbmQgLW5vdCAkci5SZXN1bW8pIHsnfid9KSQoJHIuVG90YWwpIMK3ICQoJHIuU2VnKSBzIMK3ICQoRm9ybWF0LUV0YSAkcikiCiAgICBpZiAoLW5vdCAkci5GaW0pIHsgcmV0dXJuIH0KICAgIFN0YXJ0LVNsZWVwIC1NaWxsaXNlY29uZHMgMzAwOyAkciA9IFJlYWQtRXRhcGEgJHAuSm9iICRwLkU7ICRwLkpvYiA9ICRudWxsCiAgICBpZiAoLW5vdCAoVGVzdC1FdGFwYU9rICRyKSkgewogICAgICAgIGlmICgkcC5Ub2spIHsgVW5sb2NrLVBsYWNhICRwLlRvazsgJHAuVG9rID0gJycgfQogICAgICAgICR1LkluaS5UZXh0ID0gJ1RlbnRhciBkZSBub3ZvJzsgJHUuSW5pLkVuYWJsZWQgPSAkdHJ1ZTsgJHUuUGF1LkVuYWJsZWQgPSAkZmFsc2UKICAgICAgICAkdS5TdC5UZXh0ID0gIkZhbGhvdSBlbSAke25vbWVFdH0gKGPDs2RpZ28gJCgkci5Db2RpZ28pKTogJCgkci5VbHRpbWEpIjsgcmV0dXJuCiAgICB9CiAgICAkcC5SZXNbJHIuRXRhcGFdID0gJHI7ICRwYi5NYXhpbXVtID0gW01hdGhdOjpNYXgoMSwgJHBiLk1heGltdW0pOyAkcGIuVmFsdWUgPSAkcGIuTWF4aW11bTsgJGxiLlRleHQgKz0gIiAg4oCUIGZlaXRvOiAkKCRyLlJlc3VtbykiCiAgICAkcC5JZHgrKwogICAgaWYgKCRwLklkeCAtbHQgJHAuUGxhbm8uQ291bnQpIHsgU3RhcnQtUHJlcEV0YXBhOyByZXR1cm4gfQogICAgaWYgKCRwLlRvaykgeyBVbmxvY2stUGxhY2EgJHAuVG9rOyAkcC5Ub2sgPSAnJyB9CiAgICBBZGQtUHJlcGFyYWRvICRwLkUgJHAuUmVzOyAkcC5GaW0gPSAkdHJ1ZQogICAgJHUuSW5pLlRleHQgPSAnUHJvbnRvJzsgJHUuSW5pLkVuYWJsZWQgPSAkZmFsc2U7ICR1LlBhdS5FbmFibGVkID0gJGZhbHNlCiAgICAkdS5TdC5UZXh0ID0gIlByb250bzogam9nbyBwcmVwYXJhZG8gcGFyYSAkKCRwLkUuTm9tZSkuIFBvZGUgZmVjaGFyIGUgam9nYXIuIgp9CmZ1bmN0aW9uIFNob3ctUHJlcGFyYXIgewogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7ICRlID0gR2V0LVByZXBhcm8gJycgJycgLUFnb3JhIH0gZWxzZSB7ICRjYyA9IEdldC1DaGFtYWRhIChSZXNvbHZlLU9wY29lcyAoR2V0LURhSmFuZWxhKSkuT3Bjb2VzOyAkZSA9IEdldC1QcmVwYXJvICRjYy5FeGUgJGNjLkJ1aWxkIH0KICAgIGlmICgtbm90ICRlLlBvZGUpIHsgW3ZvaWRdW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KChHZXQtVGV4dG9QcmVwYXJvICRlKSwgJ0dUQSBWSScsICdPSycsICdJbmZvcm1hdGlvbicpOyByZXR1cm4gfQogICAgJHNjcmlwdDpQcmVwID0gW3BzY3VzdG9tb2JqZWN0XUB7IEUgPSAkZTsgUGxhbm8gPSBAKEdldC1QbGFub1ByZXBhcm8gJGUpOyBJZHggPSAwOyBKb2IgPSAkbnVsbDsgVG9rID0gJyc7IFJlcyA9IEB7fTsgRmltID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgS2l0UHJvYyA9ICRudWxsOyBLaXRWaXN0byA9IFtib29sXSgkZS5LaXQgLWFuZCAkZS5LaXQucm9kYW5kbyk7IEV0YXBhID0gJyc7IFQxID0gJG51bGw7IE4xID0gMCB9CiAgICAkZCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuRm9ybTsgJGQuVGV4dCA9ICdQcmVwYXJhciBvIGpvZ28nOyAkZC5Gb250ID0gJGYuRm9udDsgJGQuQXV0b1NjYWxlTW9kZSA9ICdEcGknCiAgICAkZC5DbGllbnRTaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDU2MCwgMzYwKTsgJGQuRm9ybUJvcmRlclN0eWxlID0gJ0ZpeGVkRGlhbG9nJzsgJGQuTWF4aW1pemVCb3ggPSAkZmFsc2U7ICRkLk1pbmltaXplQm94ID0gJGZhbHNlOyAkZC5TdGFydFBvc2l0aW9uID0gJ0NlbnRlclBhcmVudCcKICAgICR0ID0gTmV3LUN0bCBMYWJlbCAkZCAxNiAxMCA1MjggMzAgIlByZXBhcmFyIG8gam9nbyAoJCgkZS5Ob21lKSkiOyAkdC5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDEzLCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKICAgIE5ldy1DdGwgTGFiZWwgJGQgMTYgNDQgNTI4IDcyICdUcmFkdXogb3Mgc2hhZGVycyBkbyBqb2dvIGUsIHNlIHZvY8OqIGrDoSBqb2dvdSBuZXN0ZSBQQywgYXF1ZWNlIG9zIHBpcGVsaW5lcyBxdWUgYXMgc3VhcyBwYXJ0aWRhcyB1c2FyYW06IGEgcHLDs3hpbWEgcGFydGlkYSB0cmF2YSBtZW5vcy4gTGV2YSBhbGd1bnMgbWludXRvcyBlIHVzYSBiYXN0YW50ZSBvIHByb2Nlc3NhZG9yLiBEw6EgcGFyYSBwYXVzYXIgZSBjb250aW51YXIgZGVwb2lzIHNlbSBwZXJkZXIgbyBxdWUgasOhIGZvaSBmZWl0by4gVW1hIHZleiBwb3IgdmVyc8OjbyBkbyBqb2dvLicgfCBPdXQtTnVsbAogICAgJGwxID0gTmV3LUN0bCBMYWJlbCAkZCAxNiAxMjAgNTI4IDIyICdFdGFwYSAxOiB0cmFkdXppciBvcyBzaGFkZXJzJwogICAgJHAxID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5Qcm9ncmVzc0JhcjsgJHAxLkxvY2F0aW9uID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Qb2ludCgxNiwgMTQ0KTsgJHAxLlNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoNTI4LCAxOCk7ICRkLkNvbnRyb2xzLkFkZCgkcDEpCiAgICAkbDIgPSBOZXctQ3RsIExhYmVsICRkIDE2IDE3MCA1MjggMjIgJChpZiAoJGUuSGlzdG9yaWNvKSB7ICdFdGFwYSAyOiBhcXVlY2VyIG9zIHBpcGVsaW5lcyBkYXMgc3VhcyBwYXJ0aWRhcycgfSBlbHNlIHsgJ0V0YXBhIDI6IGFxdWVjZXIgcGlwZWxpbmVzIOKAlCBwdWxhZGEgKGFpbmRhIG7Do28gaMOhIHBhcnRpZGFzIG5lc3RlIFBDOyBmaWNhIHBhcmEgZGVwb2lzIGRlIGpvZ2FyKScgfSkKICAgICRwMiA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuUHJvZ3Jlc3NCYXI7ICRwMi5Mb2NhdGlvbiA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuUG9pbnQoMTYsIDE5NCk7ICRwMi5TaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDUyOCwgMTgpOyAkcDIuRW5hYmxlZCA9ICRlLkhpc3RvcmljbzsgJGQuQ29udHJvbHMuQWRkKCRwMikKICAgICRsUyA9IE5ldy1DdGwgTGFiZWwgJGQgMTYgMjIyIDUyOCA2NCAkKGlmICgkZS5NdWRvdSkgeyAnQSB2ZXJzw6NvIGRvIGpvZ28gbXVkb3UgZGVzZGUgYSDDumx0aW1hIHByZXBhcmHDp8Ojby4nIH0gZWxzZSB7ICcnIH0pCiAgICAkYkkgPSBOZXctQ3RsIEJ1dHRvbiAkZCAxNiAyOTggMTgwIDQ0ICdDb21lw6dhcic7ICRiSS5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDExLCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKICAgICRiUCA9IE5ldy1DdGwgQnV0dG9uICRkIDIwOCAyOTggMTUwIDQ0ICdQYXVzYXInOyAkYlAuRW5hYmxlZCA9ICRmYWxzZQogICAgJGJGID0gTmV3LUN0bCBCdXR0b24gJGQgMzcwIDI5OCAxNzQgNDQgJ0ZlY2hhcicKICAgICRzY3JpcHQ6UHJlcFVpID0gQHsgTDEgPSAkbDE7IEwyID0gJGwyOyBQYjEgPSAkcDE7IFBiMiA9ICRwMjsgU3QgPSAkbFM7IEluaSA9ICRiSTsgUGF1ID0gJGJQIH0KICAgICRiSS5BZGRfQ2xpY2soeyBTdGFydC1QcmVwRXRhcGEgfSk7ICRiUC5BZGRfQ2xpY2soeyBTdXNwZW5kLVByZXAgfSk7ICRiRi5BZGRfQ2xpY2soeyAkZC5DbG9zZSgpIH0pCiAgICAkcmVsID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5UaW1lcjsgJHJlbC5JbnRlcnZhbCA9IDEwMDA7ICRyZWwuQWRkX1RpY2soeyBVcGRhdGUtUHJlcCB9KTsgJHJlbC5TdGFydCgpCiAgICAkZC5BZGRfRm9ybUNsb3NpbmcoeyBwYXJhbSgkcywgJGV2KQogICAgICAgIGlmICgkc2NyaXB0OlByZXAuSm9iKSB7CiAgICAgICAgICAgICRvayA9IFtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygnTyBwcmVwYXJvIGVzdMOhIHJvZGFuZG8uIFBhdXNhciBlIGZlY2hhcj8gTyBxdWUgasOhIGZvaSBmZWl0byBmaWNhIG5vIGNhY2hlLicsICdQcmVwYXJhciBvIGpvZ28nLCAnWWVzTm8nLCAnUXVlc3Rpb24nKQogICAgICAgICAgICBpZiAoJG9rIC1uZSAnWWVzJykgeyAkZXYuQ2FuY2VsID0gJHRydWU7IHJldHVybiB9CiAgICAgICAgICAgIFN1c3BlbmQtUHJlcAogICAgICAgIH0gfSkKICAgIFt2b2lkXSRkLlNob3dEaWFsb2coJGYpOyAkcmVsLlN0b3AoKTsgJHJlbC5EaXNwb3NlKCkKICAgIGlmICgkc2NyaXB0OlByZXAuVG9rKSB7IFVubG9jay1QbGFjYSAkc2NyaXB0OlByZXAuVG9rIH0KICAgIFVwZGF0ZS1KYW5lbGEgJG51bGwKfQoKIyBBdmlzbyBkZSByZXF1aXNpdG9zIGFudGVzIGRlIGpvZ2FyL2VudHJhciBuYSBmaWxhLiBEZXZvbHZlICR0cnVlIHNlIGEgcGVzc29hIHF1aXNlciBzZWd1aXIuIE7Do28gYmxvcXVlaWEuCmZ1bmN0aW9uIFNob3ctQXZpc29SZXF1aXNpdG9zKFtzdHJpbmddJHRleHRvLCBbc3RyaW5nXSRib3RhbykgewogICAgJGQgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkZvcm07ICRkLlRleHQgPSAnR1RBIFZJIOKAlCBhbnRlcyBkZSBjb21lw6dhcic7ICRkLkZvbnQgPSAkZi5Gb250OyAkZC5BdXRvU2NhbGVNb2RlID0gJ0RwaScKICAgICRkLkNsaWVudFNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoNTIwLCAyMzApOyAkZC5Gb3JtQm9yZGVyU3R5bGUgPSAnRml4ZWREaWFsb2cnOyAkZC5NYXhpbWl6ZUJveCA9ICRmYWxzZTsgJGQuTWluaW1pemVCb3ggPSAkZmFsc2U7ICRkLlN0YXJ0UG9zaXRpb24gPSAnQ2VudGVyUGFyZW50JwogICAgJHQgPSBOZXctQ3RsIExhYmVsICRkIDE2IDEyIDQ4OCAyOCAnRXN0ZSBQQyBlc3TDoSBhYmFpeG8gZG8gcXVlIGrDoSB0ZXN0YW1vcyc7ICR0LkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTIsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKTsgJHQuRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkKICAgIE5ldy1DdGwgTGFiZWwgJGQgMTYgNDYgNDg4IDExMiAkdGV4dG8gfCBPdXQtTnVsbAogICAgJGJTID0gTmV3LUN0bCBCdXR0b24gJGQgMTYgMTcwIDIyMCA0NCAkYm90YW87ICRiUy5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDEwLjUsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQogICAgJGJDID0gTmV3LUN0bCBCdXR0b24gJGQgMjQ4IDE3MCAxNDAgNDQgJ0NhbmNlbGFyJwogICAgJGJTLkFkZF9DbGljayh7ICRkLkRpYWxvZ1Jlc3VsdCA9ICdPSyc7ICRkLkNsb3NlKCkgfSk7ICRiQy5BZGRfQ2xpY2soeyAkZC5DbG9zZSgpIH0pCiAgICAkZC5BY2NlcHRCdXR0b24gPSAkYlM7ICRkLkNhbmNlbEJ1dHRvbiA9ICRiQwogICAgJGQuU2hvd0RpYWxvZygkZikgLWVxICdPSycKfQoKIyBUZWxhIGRlIGVudHJhZGEgc2VtIGNvbnZpdGUuIERldm9sdmUgJ2FiZXJ0bycsICdjb252aXRlJyBvdSAnJyAoYWdvcmEgbsOjbykuCmZ1bmN0aW9uIFNob3ctRW50cmFkYSB7CiAgICAkZCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuRm9ybTsgJGQuVGV4dCA9ICdHVEEgVkkg4oCUIGVudHJhciBuYSBmaWxhIGRlIHRlc3Rlcyc7ICRkLkZvbnQgPSAkZi5Gb250OyAkZC5BdXRvU2NhbGVNb2RlID0gJ0RwaScKICAgICRkLkNsaWVudFNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoNTYwLCA0MjApOyAkZC5Gb3JtQm9yZGVyU3R5bGUgPSAnRml4ZWREaWFsb2cnOyAkZC5NYXhpbWl6ZUJveCA9ICRmYWxzZTsgJGQuTWluaW1pemVCb3ggPSAkZmFsc2U7ICRkLlN0YXJ0UG9zaXRpb24gPSAnQ2VudGVyUGFyZW50JwogICAgJHQgPSBOZXctQ3RsIExhYmVsICRkIDE2IDEyIDUyOCAzMCAkVHh0QWJlcnRvVGl0dWxvOyAkdC5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDEzLCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKICAgIE5ldy1DdGwgTGFiZWwgJGQgMTYgNDggNTI4IDMwMCAkVHh0QWJlcnRvIHwgT3V0LU51bGwKICAgICRiUCA9IE5ldy1DdGwgQnV0dG9uICRkIDE2IDM2MCAxODAgNDQgJ1BhcnRpY2lwYXInOyAkYlAuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCAxMSwgW1N5c3RlbS5EcmF3aW5nLkZvbnRTdHlsZV06OkJvbGQpCiAgICAkYlAuQmFja0NvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMzAsIDE0MCwgNjApOyAkYlAuRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6V2hpdGU7ICRiUC5GbGF0U3R5bGUgPSAnRmxhdCcKICAgICRiQyA9IE5ldy1DdGwgQnV0dG9uICRkIDIwOCAzNjAgMTcwIDQ0ICdUZW5obyB1bSBjb252aXRlJwogICAgJGJOID0gTmV3LUN0bCBCdXR0b24gJGQgMzkwIDM2MCAxNTQgNDQgJ0Fnb3JhIG7Do28nCiAgICAkc2NyaXB0OkVudHJhZGFFc2NvbGhhID0gJycKICAgICRiUC5BZGRfQ2xpY2soeyAkc2NyaXB0OkVudHJhZGFFc2NvbGhhID0gJ2FiZXJ0byc7ICRkLkNsb3NlKCkgfSk7ICRiQy5BZGRfQ2xpY2soeyAkc2NyaXB0OkVudHJhZGFFc2NvbGhhID0gJ2NvbnZpdGUnOyAkZC5DbG9zZSgpIH0pOyAkYk4uQWRkX0NsaWNrKHsgJGQuQ2xvc2UoKSB9KQogICAgJGQuQWNjZXB0QnV0dG9uID0gJGJQOyAkZC5DYW5jZWxCdXR0b24gPSAkYk4KICAgIFt2b2lkXSRkLlNob3dEaWFsb2coJGYpOyAkc2NyaXB0OkVudHJhZGFFc2NvbGhhCn0KIyBQYXN0YSBkbyBqb2dvIHBhcmEgYSBwcmltZWlyYSBpbnNjcmnDp8OjbyAoc8OzIHF1YW5kbyBvIGtpdCBhaW5kYSBuw6NvIHRlbSkuIERldm9sdmUgYSBwYXN0YSwgb3UgJycgc2UgYSBwZXNzb2EgZGVzaXN0aXUuCmZ1bmN0aW9uIFNlbGVjdC1QYXN0YUpvZ28gewogICAgd2hpbGUgKCR0cnVlKSB7CiAgICAgICAgJGZiID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5Gb2xkZXJCcm93c2VyRGlhbG9nOyAkZmIuU2hvd05ld0ZvbGRlckJ1dHRvbiA9ICRmYWxzZQogICAgICAgICRmYi5EZXNjcmlwdGlvbiA9ICJFc2NvbGhhIGEgcGFzdGEgb25kZSBvIEdUQSBWSSBlc3TDoSBpbnN0YWxhZG8gKGEgcXVlIHRlbSBvICRKb2dvRXhlKS4iCiAgICAgICAgaWYgKCRmYi5TaG93RGlhbG9nKCRmKSAtbmUgJ09LJykgeyByZXR1cm4gJycgfQogICAgICAgIGlmIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoIChKb2luLVBhdGggJGZiLlNlbGVjdGVkUGF0aCAkSm9nb0V4ZSkpIHsgcmV0dXJuICRmYi5TZWxlY3RlZFBhdGggfQogICAgICAgICRvayA9IFtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygiRXNzYSBwYXN0YSBuw6NvIHRlbSBvICR7Sm9nb0V4ZX06YHJgbiQoJGZiLlNlbGVjdGVkUGF0aClgcmBuYHJgbkVzY29saGVyIG91dHJhPyIsICdHVEEgVkknLCAnWWVzTm8nLCAnV2FybmluZycpCiAgICAgICAgaWYgKCRvayAtbmUgJ1llcycpIHsgcmV0dXJuICcnIH0KICAgIH0KfQoKJGJKLkFkZF9DbGljayh7CiAgICBpZiAoKEdldC1Nb2RvQWJhKSAtZXEgJ2NvbXBvbmVudGVzJykgeyAkdGFicy5TZWxlY3RlZFRhYiA9ICR0SjsgcmV0dXJuIH0KICAgICMgYXZpc28gZGUgcmVxdWlzaXRvcyAodW1hIHZleiBwb3IgYWJlcnR1cmEpOiBhbnRlcyBkZSBKb2dhciwgTXVsdGlwbGF5ZXIgb3UgRW50cmFyIG5hIGZpbGE7IG7Do28gYmxvcXVlaWEKICAgICRtb2RvUiA9IEdldC1Nb2RvQWJhCiAgICBpZiAoLW5vdCAkc2NyaXB0OlJlcUFjZWl0byAtYW5kICgkbW9kb1IgLWluICdqb2dhcicsICdtdWx0aXBsYXllcicgLW9yICgkbW9kb1IgLWVxICdhanVkYXInIC1hbmQgKEdldC1Fc3RhZG9BanVkYSkuQWNhbyAtZXEgJ2VudHJhcicpKSkgewogICAgICAgICRhdiA9IEdldC1Bdmlzb1JlcXVpc2l0b3MKICAgICAgICBpZiAoJGF2KSB7IGlmICgtbm90IChTaG93LUF2aXNvUmVxdWlzaXRvcyAkYXYgJChpZiAoJG1vZG9SIC1lcSAnYWp1ZGFyJykgeyAnRW50cmFyIG1lc21vIGFzc2ltJyB9IGVsc2UgeyAnSm9nYXIgbWVzbW8gYXNzaW0nIH0pKSkgeyAkbFN0LlRleHQgPSAnTmFkYSBmb2kgYWJlcnRvLic7IHJldHVybiB9OyAkc2NyaXB0OlJlcUFjZWl0byA9ICR0cnVlIH0KICAgIH0KICAgICRyID0gUmVzb2x2ZS1PcGNvZXMgKEdldC1EYUphbmVsYSk7IFNhdmUtUHJlZnMgJHIuT3Bjb2VzCiAgICBpZiAoJEwuVGlwbyAtZXEgJ2xvY2FsJyAtYW5kICRyLk9wY29lcy5Nb2RvIC1pbiAnam9nYXInLCAnbXVsdGlwbGF5ZXInKSB7CiAgICAgICAgJGNjID0gR2V0LUNoYW1hZGEgJHIuT3Bjb2VzOyAkcGUgPSBHZXQtUHJlcGFybyAkY2MuRXhlICRjYy5CdWlsZAogICAgICAgIGlmICgkcGUuUG9kZSAtYW5kIC1ub3QgJHBlLkZlaXRvIC1hbmQgLW5vdCAkcGUuUmVjdXNhZG8pIHsKICAgICAgICAgICAgJG9rID0gW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCIkKEdldC1UZXh0b1ByZXBhcm8gJHBlKWByYG5gcmBuU2ltOiBwcmVwYXJhciBhZ29yYSAocmVjb21lbmRhZG8pLmByYG5Ow6NvOiBqb2dhciBhc3NpbSBtZXNtbyAobsOjbyBwZXJndW50byBkZSBub3ZvIHBhcmEgZXN0YSB2ZXJzw6NvKS4iLCAnR1RBIFZJIOKAlCBwcmVwYXJhciBvIGpvZ28nLCAnWWVzTm9DYW5jZWwnLCAnUXVlc3Rpb24nKQogICAgICAgICAgICBpZiAoJG9rIC1lcSAnQ2FuY2VsJykgeyByZXR1cm4gfQogICAgICAgICAgICBpZiAoJG9rIC1lcSAnWWVzJykgeyBTaG93LVByZXBhcmFyOyByZXR1cm4gfQogICAgICAgICAgICBBZGQtUmVjdXNhZG8gJHBlCiAgICAgICAgfQogICAgfQogICAgaWYgKCRyLk9wY29lcy5Nb2RvIC1lcSAnYWp1ZGFyJykgewogICAgICAgICRzY3JpcHQ6RXN0YWRvQ2FjaGUgPSAkbnVsbDsgJGUgPSBHZXQtRXN0YWRvQWp1ZGEKICAgICAgICBpZiAoJGUuRGlzcG9uaXZlbCAtYW5kICRlLkFjYW8gLWVxICdlbnRyYXInIC1hbmQgJGUuTm92bykgewogICAgICAgICAgICBpZiAoJHNjcmlwdDpQcm9jQWJyaXIgLWFuZCAtbm90ICRzY3JpcHQ6UHJvY0FicmlyLkhhc0V4aXRlZCkgeyAkbFN0LlRleHQgPSAnSW5zY3Jpw6fDo28gZW0gYW5kYW1lbnRvOyBlc3BlcmUgYWxndW5zIHNlZ3VuZG9zLic7IHJldHVybiB9CiAgICAgICAgICAgICRlc2MgPSBTaG93LUVudHJhZGE7IGlmICgtbm90ICRlc2MpIHsgcmV0dXJuIH0KICAgICAgICAgICAgJG8gPSBHZXQtRGFKYW5lbGE7ICRvLlBhcnRpY2lwYXIgPSAkZXNjCiAgICAgICAgICAgIGlmICgkZXNjIC1lcSAnYWJlcnRvJyAtYW5kIC1ub3QgJGUuUGFzdGFzKSB7ICRvLkpvZ28gPSBTZWxlY3QtUGFzdGFKb2dvOyBpZiAoLW5vdCAkby5Kb2dvKSB7IHJldHVybiB9IH0KICAgICAgICAgICAgJG0gPSBTdGFydC1BY2FvICRvOyAkc2NyaXB0OkVzdGFkb0NhY2hlID0gJG51bGwKICAgICAgICAgICAgaWYgKCRtKSB7ICRsU3QuVGV4dCA9ICdOYWRhIGZvaSBmZWl0by4nOyBbdm9pZF1bU3lzdGVtLldpbmRvd3MuRm9ybXMuTWVzc2FnZUJveF06OlNob3coJG0sICdHVEEgVkknLCAnT0snLCAnV2FybmluZycpOyByZXR1cm4gfQogICAgICAgICAgICAkbFN0LlRleHQgPSBpZiAoJGVzYyAtZXEgJ2FiZXJ0bycpIHsgJ0luc2NyZXZlbmRvIGVzdGUgUEMgbm8gc2Vydmlkb3IgZGUgdGVzdGVzLi4uJyB9IGVsc2UgeyAnQWJyaSBhIGphbmVsYSBkbyBraXQ6IHNpZ2EgYXMgcGVyZ3VudGFzIGRlbGEgKHBhc3RhcyBlIGNvbnZpdGUpLicgfQogICAgICAgICAgICBVcGRhdGUtSmFuZWxhICRudWxsOyByZXR1cm4KICAgICAgICB9CiAgICB9CiAgICBpZiAoJHIuT3Bjb2VzLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsKICAgICAgICBpZiAoJEwuVGlwbyAtZXEgJ2xvY2FsJyAtYW5kICRyLk9wY29lcy5NcE1vZG8gLWVxICdib3QnKSB7CiAgICAgICAgICAgICRvayA9IFtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygiJFR4dFJlZGVNcEJvdGByYG5gcmBuTyBqb2dvIGFicmU7IHF1YW5kbyBvIG11bmRvIGNhcnJlZ2FyLCBvIG11bHRpcGxheWVyIGRlIHRlc3RlIGxpZ2Egc296aW5obyBlIG8gYm90ICgkKEdldC1UZXh0b0JvdCAkci5PcGNvZXMuTXBCb3QpKSBhcGFyZWNlIHBlcnRvIGRlIHZvY8OqLmByYG5gcmBuVGVzdGFyIGNvbW8gJyQoJHIuT3Bjb2VzLk5vbWUpJz8iLCAnR1RBIFZJIOKAlCBtdWx0aXBsYXllcjogdGVzdGUgbmVzdGUgUEMnLCAnWWVzTm8nLCAnUXVlc3Rpb24nKQogICAgICAgIH0gZWxzZSB7CiAgICAgICAgICAgICRvayA9IFtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygiJFR4dFJlZGVNcGByYG5gcmBuRW50cmFyIG5vIG11bHRpcGxheWVyIGNvbW8gJyQoJHIuT3Bjb2VzLk5vbWUpJz8iLCAnR1RBIFZJIOKAlCBtdWx0aXBsYXllciB1c2EgYSByZWRlJywgJ1llc05vJywgJ1dhcm5pbmcnKQogICAgICAgIH0KICAgICAgICBpZiAoJG9rIC1uZSAnWWVzJykgeyByZXR1cm4gfQogICAgfQogICAgaWYgKCRyLk9wY29lcy5Nb2RvIC1lcSAnYWp1ZGFyJykgeyAkc2NyaXB0OkVzdGFkb0NhY2hlID0gJG51bGwgfSAgICMgZGVjaWRlIGNvbSBvIGVzdGFkbyBtYWlzIG5vdm8KICAgICRtID0gU3RhcnQtQWNhbyAkci5PcGNvZXMKICAgICRzY3JpcHQ6RXN0YWRvQ2FjaGUgPSAkbnVsbAogICAgaWYgKCRtKSB7ICRsU3QuVGV4dCA9ICdOYWRhIGZvaSBhYmVydG8uJzsgW3ZvaWRdW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCRtLCAnR1RBIFZJJywgJ09LJywgJ1dhcm5pbmcnKTsgcmV0dXJuIH0KICAgIGlmICgkci5PcGNvZXMuTW9kbyAtZXEgJ2FqdWRhcicpIHsgJGxTdC5UZXh0ID0gJ1BlZGlkbyBlbnZpYWRvIGFvIGtpdDsgbyBlc3RhZG8gYXR1YWxpemEgZW0gYWxndW5zIHNlZ3VuZG9zLic7IFVwZGF0ZS1KYW5lbGEgJG51bGw7IHJldHVybiB9CiAgICAkZi5DbG9zZSgpCn0pCgokYlBhLkFkZF9DbGljayh7CiAgICAkc2NyaXB0OkVzdGFkb0NhY2hlID0gJG51bGw7ICRlID0gR2V0LUVzdGFkb0FqdWRhCiAgICBpZiAoLW5vdCAkZS5Qb2RlUGFyYXJBZ29yYSkgeyBVcGRhdGUtSmFuZWxhICRudWxsOyByZXR1cm4gfQogICAgJG9rID0gW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCJQYXJhciBhZ29yYSBmZWNoYSBvIGpvZ28gZGEgbWVkacOnw6NvIG5hIGhvcmE6IGlzc28gZGVzY2FydGEgYSBtZWRpw6fDo28gZW0gYW5kYW1lbnRvICgkKCRlLlRleHRvKSkgZSBhIHRhcmVmYSB2b2x0YSBwYXJhIGEgZmlsYS5gcmBuYHJgbidTYWlyIGRhIGZpbGEnIGVzcGVyYSBlbGEgdGVybWluYXIgZSBuw6NvIHBlcmRlIG5hZGEuYHJgbmByYG5QYXJhciBhZ29yYSBtZXNtbyBhc3NpbT8iLCAnR1RBIFZJIOKAlCBwYXJhciBhZ29yYScsICdZZXNObycsICdXYXJuaW5nJykKICAgIGlmICgkb2sgLW5lICdZZXMnKSB7IHJldHVybiB9CiAgICAkbyA9IEdldC1EYUphbmVsYTsgJG8uUGFyYXJBZ29yYSA9ICR0cnVlCiAgICAkbSA9IFN0YXJ0LUFjYW8gJG87ICRzY3JpcHQ6RXN0YWRvQ2FjaGUgPSAkbnVsbAogICAgJGxTdC5UZXh0ID0gaWYgKCRtKSB7ICRtIH0gZWxzZSB7ICdQZWRpZG8gZW52aWFkbyBhbyBraXQ7IG8gZXN0YWRvIGF0dWFsaXphIGVtIGFsZ3VucyBzZWd1bmRvcy4nIH0KICAgIFVwZGF0ZS1KYW5lbGEgJG51bGwKfSkKCiMgUHJpbWVpcmEgYWJlcnR1cmEgKFBDIGxvY2FsKTogb2ZlcmVjZSBwcmVwYXJhciBvIGpvZ28gc2UgbyBleGUgZXNjb2xoaWRvIGFpbmRhIG7Do28gZm9pIHByZXBhcmFkby4KJGYuQWRkX1Nob3duKHsKICAgIGlmICgkTC5UaXBvIC1uZSAnbG9jYWwnIC1vciAkZW52OkxBVU5DSEVSX1NFTV9QRVJHVU5UQSkgeyByZXR1cm4gfQogICAgJGNjID0gR2V0LUNoYW1hZGEgKFJlc29sdmUtT3Bjb2VzIChHZXQtRGFKYW5lbGEpKS5PcGNvZXM7ICRwZSA9IEdldC1QcmVwYXJvICRjYy5FeGUgJGNjLkJ1aWxkCiAgICBpZiAoLW5vdCAkcGUuUG9kZSAtb3IgJHBlLkZlaXRvIC1vciAkcGUuUmVjdXNhZG8pIHsgcmV0dXJuIH0KICAgICRvayA9IFtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygiJChHZXQtVGV4dG9QcmVwYXJvICRwZSlgcmBuYHJgblByZXBhcmFyIGFnb3JhPyIsICdHVEEgVkkg4oCUIHByZXBhcmFyIG8gam9nbycsICdZZXNObycsICdRdWVzdGlvbicpCiAgICBpZiAoJG9rIC1lcSAnWWVzJykgeyBTaG93LVByZXBhcmFyIH0gZWxzZSB7IEFkZC1SZWN1c2FkbyAkcGU7IFVwZGF0ZS1KYW5lbGEgJG51bGwgfQp9KQpbdm9pZF0kZi5TaG93RGlhbG9nKCkK' }
function Get-LauncherCmdBase64 { return 'QGVjaG8gb2ZmCnJlbSBBYnJlIG8gbGF1bmNoZXIgZG8gR1RBIFZJICh2aWN0b3J5KSBzZW0gZGVpeGFyIGphbmVsYSBkZSBjb25zb2xlIGFiZXJ0YS4Kc3RhcnQgIiIgcG93ZXJzaGVsbC5leGUgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtV2luZG93U3R5bGUgSGlkZGVuIC1GaWxlICIlfmRwMGxhdW5jaGVyLnBzMSIK' }
# <<< launcher embutido
