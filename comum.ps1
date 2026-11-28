# comum.ps1 - funções partilhadas pelo trabalhador (worker.ps1), pelo modo sem servidor
# (rodar-lote.ps1) e pelos scripts do orquestrador. PowerShell 5.1 puro.
# Este arquivo precisa estar em UTF-8 COM BOM (o PowerShell 5.1 lê sem BOM como ANSI).

$ErrorActionPreference = 'Stop'
$script:KitVersao   = 20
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
            if ($mp -and -not $mp.injetado) { Invoke-MultiplayerNoJogo $mp $p }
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
    $dll = Join-Path $pasta 'g6mp_client.dll'; $inj = Join-Path $pasta 'injetar.ps1'; $man = Join-Path $pasta 'hashes.json'
    $okPasta = $false
    if ((Test-Path -LiteralPath $man) -and (Test-Path -LiteralPath $dll) -and (Test-Path -LiteralPath $inj)) {
        $h = Read-Json $man; $okPasta = ($h.pacote -eq $shaP -and (Get-Sha256 $dll) -eq $h.dll -and (Get-Sha256 $inj) -eq $h.injetar)
    }
    if (-not $okPasta) {
        $zip = Join-Path $dir "pacote-$shaP.zip"
        Get-Blob $Cfg $shaP $zip '' 'o pacote do multiplayer'
        if (Test-Path -LiteralPath $pasta) { Remove-Item -LiteralPath $pasta -Recurse -Force }
        [void](Expand-ZipSeguro $zip $pasta '^(g6mp_client\.dll|injetar\.ps1)$' 8MB)
        Remove-Item -LiteralPath $zip -Force
        if (-not (Test-Path -LiteralPath $dll) -or -not (Test-Path -LiteralPath $inj)) { Remove-Item -LiteralPath $pasta -Recurse -Force; throw 'o pacote do multiplayer veio incompleto' }
        Write-Json $man ([ordered]@{ pacote = $shaP; dll = (Get-Sha256 $dll); injetar = (Get-Sha256 $inj) })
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
    return [pscustomobject]@{ dll = $dll; sha = $sha; injetar = $inj; sha_injetar = [string]$hm.injetar; injetado = $false; desde = Get-Date }
}

# Chamado a cada 2 s enquanto o jogo roda: injeta quando a imagem do jogo já está carregada.
function Invoke-MultiplayerNoJogo($Mp, $Processo) {
    $carregado = $false
    try { $Processo.Refresh(); $carregado = [bool](@($Processo.Modules) | Where-Object { $_.ModuleName -like 'victory-image*' }) } catch {}
    if (-not $carregado) {
        if (((Get-Date) - $Mp.desde).TotalMinutes -gt 10) { $Mp.injetado = $true; Write-Kit 'Multiplayer: o jogo não carregou em 10 minutos; desisti nesta sessão.' 'Yellow' }
        return
    }
    $Mp.injetado = $true
    if ((Get-Sha256 $Mp.dll) -ne $Mp.sha -or (Get-Sha256 $Mp.injetar) -ne $Mp.sha_injetar) { Write-Kit 'Multiplayer: o pacote mudou no disco; não vou usar.' 'Red'; return }
    $erro = [string](& $Mp.injetar -ProcId $Processo.Id -Dll $Mp.dll)
    if ($erro) { Write-Kit "Multiplayer: não consegui carregar o cliente no jogo ($erro)." 'Yellow' }
    else { Write-Kit 'Multiplayer: cliente carregado no jogo. Ele conecta sozinho quando você estiver no mundo.' 'Green' }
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
$script:LauncherSha256 = 'ad428a43db0f15966b2c9cef97cfdc7384a191b060f0f8cdea496e45d94bf9e8'
$script:LauncherCmdSha256 = '3df5b38ba2d90bee8a47a01b8ffdf2a99db90302b10b5ba66c98e151c56a2a0f'
function Get-LauncherBase64 { return '77u/IyBMYXVuY2hlciBkbyBHVEEgVkkgKHZpY3RvcnkpOiB1bWEgamFuZWxhIGNvbSB0csOqcyBtb2RvcyDigJQgSm9nYXIsIEVudHJhciBuYSBmaWxhIGRlIHRlc3RlcyBlIE11bHRpcGxheWVyLgojIEZ1bmNpb25hIGVtIGRvaXMgbHVnYXJlcyAobyAibGF5b3V0IiDDqSBkZXNjb2JlcnRvIG5hIHBhcnRpZGEsIGVtIEdldC1MYXlvdXQpOgojICAga2l0ICAgIGxhdW5jaGVyLnBzMSBuYSBwYXN0YSBkbyBraXQgKGFvIGxhZG8gZGUgd29ya2VyLnBzMSBlIGNvbXVtLnBzMSk6IHPDsyBjaGFtYSBvIHdvcmtlci5wczEgZG8ga2l0CiMgICAgICAgICAgKC1Kb2dhciwgLUFnZW50ZSwgLUNvbXBvbmVudGVzLy1CYWl4YXIpIGUgbyBpbmljaWFyLmNtZDsgbmFkYSBkZSBjYW1pbmhvLCBzZXJ2aWRvciBvdSBzZWdyZWRvIGFxdWkuCiMgICBsb2NhbCAgUEMgZGUgcXVlbSBvcmdhbml6YTogVE9ET1Mgb3MgY2FtaW5ob3MgdsOqbSBkZSBsYXVuY2hlci5sb2NhbC5qc29uIGFvIGxhZG8gZG8gbGF1bmNoZXIgKG7Do28gw6kgcHVibGljYWRvKTsKIyAgICAgICAgICBtZXNtYSBjaGFtYWRhIGRvcyBqb2dhci0qLnBzMSAocmVjZWl0YSBkYSB6MzIgKyBvcMOnw7VlcykgZSBvIG1lc21vIHRyaW5jbyBkYSBwbGFjYS4KIyAgIG5lbmh1bSBmb3JhIGRvIGtpdCBlIHNlbSBsYXVuY2hlci5sb2NhbC5qc29uOiBzw7MgYXZpc2EgcGFyYSBhYnJpciBvIGxhdW5jaGVyIGRlIGRlbnRybyBkYSBwYXN0YSBkbyBraXQuCiMgVXNvOgojICAgSm9nYXIuY21kIChkdXBsbyBjbGlxdWUpICAgICAgICAgICAgICAgICAgICAgYWJyZSBhIGphbmVsYQojICAgcG93ZXJzaGVsbCAtRmlsZSBsYXVuY2hlci5wczEgLVNpbXVsYXIgWy1Nb2RvIGpvZ2FyfGFqdWRhcnxtdWx0aXBsYXllcl0gW29ww6fDtWVzXSAgIHPDsyBtb3N0cmEgbyBxdWUgZmFyaWEKIyAgIG9ww6fDtWVzOiAtQ29uc29sZSBTfFggLVJUIDB8MSAtVXBzY2FsaW5nIHByb3ByaWF8Y2hlaWF8cXVhbGl0eXxiYWxhbmNlZHxwZXJmb3JtYW5jZSAtRkcgMHwxIC1GR0RlYnVnIDB8MQojICAgICAgICAgICAtU29tIDB8MSAtQnVpbGQgam9nYXZlbHxkbHNzIC1DaGFvIDB8MSAtTW5rIDB8MSAtTm9tZSA8bm9tZSBubyBtdWx0aXBsYXllcj4KIyAgICAgICAgICAgLUFqdWRhIGVudHJhcnxzYWlyfGNvbnRpbnVhcnxwYXJhci1hZ29yYXxwYXJ0aWNpcGFyfGNvbnZpdGUgWy1Kb2dvIDxwYXN0YSBkbyBqb2dvPl0KIyAgICAgICAgICAgKHBhcnRpY2lwYXIgPSBlbnRyYXIgc2VtIGNvbnZpdGUsIGtpdCAxODogd29ya2VyIC1BZ2VudGUgYWJyaXI7IGNvbnZpdGUgPSBpbmljaWFyLmNtZCkKIyAgIC1TaW11bGFyIC1Nb2RvIGNvbXBvbmVudGVzIFstUGFjb3RlIHN0cmVhbWxpbmV8ZmlkZWxpdHlmeF0gICBlc3RhZG8gZGFzIERMTHMgZG9zIGZhYnJpY2FudGVzIGUgbyBxdWUgYmFpeGFyaWEgKHNlbSByZWRlKQojICAgLVNpbXVsYXIgLU1vZG8gcHJlcGFyYXIgW29ww6fDtWVzXSAgIG8gcXVlICJQcmVwYXJhciBvIGpvZ28iIGZhcmlhIHBhcmEgbyBleGUgZGVzc2FzIG9ww6fDtWVzIChzZW0gcm9kYXIgbmFkYSkKIyAgIC1QcmVwYXJhciBbb3DDp8O1ZXNdIFstTGltaXRlV2FybSBOXSAgcHJlcGFyYSBubyBjb25zb2xlICh0cmFkdXogc2hhZGVyczsgYXF1ZWNlIHBpcGVsaW5lcyBzZSBob3V2ZXIgaGlzdMOzcmljbyk7IHPDsyBQQyBsb2NhbAojICAgICAgICAgICAoLU1vZG8gYWp1ZGFyID0gIkVudHJhciBuYSBmaWxhIGRlIHRlc3RlcyIsIG8gbWVzbW8gZG8gaW5pY2lhci5jbWQgZG8ga2l0KQojICAgICAgICAgICAobyBxdWUgbsOjbyBmb3IgcGFzc2FkbyB2ZW0gZGFzIHByZWZlcsOqbmNpYXMgc2FsdmFzOyBzZW7Do28gZG8gcGFkcsOjbykKIyAgICAgICAgICAgLVBsYWNhRmluZ2lkYSAnPG5vbWU+JyAtSGFnc0ZpbmdpZG8gMHwxfDIgc2ltdWxhbSBvdXRyYSBwbGFjYSAoc8OzIGNvbSAtU2ltdWxhcikKcGFyYW0oCiAgICBbc3dpdGNoXSRTaW11bGFyLCBbc3dpdGNoXSRFeGVjdXRhciwgW3N3aXRjaF0kSW5qZXRhck1wLCBbc3RyaW5nXSRUb2tlbiA9ICcnLAogICAgW1ZhbGlkYXRlU2V0KCdqb2dhcicsJ2FqdWRhcicsJ211bHRpcGxheWVyJywnY29tcG9uZW50ZXMnLCdwcmVwYXJhcicpXVtzdHJpbmddJE1vZG8sCiAgICBbc3dpdGNoXSRQcmVwYXJhciwgW2ludF0kTGltaXRlV2FybSA9IDAsCiAgICBbVmFsaWRhdGVTZXQoJ3N0cmVhbWxpbmUnLCdmaWRlbGl0eWZ4JyldW3N0cmluZ10kUGFjb3RlLAogICAgW1ZhbGlkYXRlU2V0KCdTJywnWCcpXVtzdHJpbmddJENvbnNvbGUsCiAgICBbVmFsaWRhdGVTZXQoJzAnLCcxJyldW3N0cmluZ10kUlQsCiAgICBbVmFsaWRhdGVTZXQoJ3Byb3ByaWEnLCdjaGVpYScsJ3F1YWxpdHknLCdiYWxhbmNlZCcsJ3BlcmZvcm1hbmNlJyldW3N0cmluZ10kVXBzY2FsaW5nLAogICAgW1ZhbGlkYXRlU2V0KCcwJywnMScpXVtzdHJpbmddJEZHLAogICAgW1ZhbGlkYXRlU2V0KCcwJywnMScpXVtzdHJpbmddJEZHRGVidWcsCiAgICBbVmFsaWRhdGVTZXQoJzAnLCcxJyldW3N0cmluZ10kU29tLAogICAgW1ZhbGlkYXRlU2V0KCdqb2dhdmVsJywnZGxzcycpXVtzdHJpbmddJEJ1aWxkLAogICAgW1ZhbGlkYXRlU2V0KCcwJywnMScpXVtzdHJpbmddJENoYW8sCiAgICBbVmFsaWRhdGVTZXQoJzAnLCcxJyldW3N0cmluZ10kTW5rLAogICAgW3N0cmluZ10kTm9tZSwKICAgIFtWYWxpZGF0ZVNldCgnZW50cmFyJywnc2FpcicsJ2NvbnRpbnVhcicsJ3BhcmFyLWFnb3JhJywncGFydGljaXBhcicsJ2NvbnZpdGUnKV1bc3RyaW5nXSRBanVkYSwKICAgIFtzdHJpbmddJEpvZ28sCiAgICBbc3RyaW5nXSRQbGFjYUZpbmdpZGEsIFtzdHJpbmddJEhhZ3NGaW5naWRvCikKCiRQYXN0YSA9IFNwbGl0LVBhdGggLVBhcmVudCAkTXlJbnZvY2F0aW9uLk15Q29tbWFuZC5QYXRoCiRQYWRyYW8gPSBbb3JkZXJlZF1AeyBNb2RvPSdqb2dhcic7IENvbnNvbGU9J1MnOyBSVD0nMCc7IFVwc2NhbGluZz0ncHJvcHJpYSc7IEZHPScwJzsgRkdEZWJ1Zz0nMSc7IFNvbT0nMSc7IEJ1aWxkPSdqb2dhdmVsJzsgQ2hhbz0nMCc7IE1uaz0nMCc7IE5vbWU9JycgfQokVXJsQ29tb1VzYXIgPSAnaHR0cHM6Ly9naXRodWIuY29tL0xlb25hcmRvUzExL1ZpdG9yaWEtQkJIJyAgICMgcmVwb3NpdMOzcmlvIHDDumJsaWNvIGRvIGtpdCAoQ09NTy1VU0FSLm1kKQokUmVnZXhOb21lID0gJ15bQS1aYS16MC05IF8tXXsxLDI0fSQnICAgIyBvIG1lc21vIHF1ZSBvIGtpdCBhY2VpdGEgKEluaXRpYWxpemUtTXVsdGlwbGF5ZXIpCgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gbGF5b3V0IChvIMOaTklDTyBsdWdhciBjb20gY2FtaW5ob3MpCmZ1bmN0aW9uIEdldC1MYXlvdXQgewogICAgJHdvcmtlciA9IEpvaW4tUGF0aCAkUGFzdGEgJ3dvcmtlci5wczEnOyAkY29tdW0gPSBKb2luLVBhdGggJFBhc3RhICdjb211bS5wczEnCiAgICBpZiAoKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJHdvcmtlcikgLWFuZCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkY29tdW0pKSB7CiAgICAgICAgIyBDb250cmF0byBkbyBraXQgMTcgKG5vdGEga2l0LWxheW91dC1wYXJhLWxhdW5jaGVyLm1kKTogbyBsYXVuY2hlciBzw7MgY2hhbWEgbyB3b3JrZXIucHMxOyBleGUsIHZhcmnDoXZlaXMgZQogICAgICAgICMgcGVyZmlsIHbDqm0gYXNzaW5hZG9zIGRvIHNlcnZpZG9yIGRvIGtpdC4gY29uZmlnLmpzb24gZGVzdGEgcGFzdGEgw6kgZG8ga2l0OiBhcyBwcmVmZXLDqm5jaWFzIHbDo28gZW0gbGF1bmNoZXIuanNvbi4KICAgICAgICAkTCA9IFtvcmRlcmVkXUB7IFRpcG8gPSAna2l0JzsgUmFpeiA9ICRQYXN0YTsgUHJlZnMgPSAoSm9pbi1QYXRoICRQYXN0YSAnbGF1bmNoZXIuanNvbicpCiAgICAgICAgICAgIFdvcmtlciA9ICR3b3JrZXI7IENtZEluaWNpYXIgPSAoSm9pbi1QYXRoICRQYXN0YSAnaW5pY2lhci5jbWQnKTsgVmVyc2FvID0gJyc7IFRlbUFnZW50ZSA9ICRmYWxzZTsgVGVtTm9tZU9ubGluZSA9ICRmYWxzZTsgVGVtQWJyaXIgPSAkZmFsc2U7IFRlbUNvbXBvbmVudGVzID0gJGZhbHNlOyBUZW1QcmVwYXJhciA9ICRmYWxzZTsgVGVtT3Bjb2VzID0gJGZhbHNlIH0KICAgICAgICB0cnkgeyAkbSA9IFtyZWdleF06Ok1hdGNoKFtJTy5GaWxlXTo6UmVhZEFsbFRleHQoJGNvbXVtKSwgJyg/bSleXCRzY3JpcHQ6S2l0VmVyc2FvXHMqPVxzKihcZCspJyk7IGlmICgkbS5TdWNjZXNzKSB7ICRMLlZlcnNhbyA9ICRtLkdyb3Vwc1sxXS5WYWx1ZSB9IH0gY2F0Y2gge30KICAgICAgICB0cnkgeyAkdyA9IFtJTy5GaWxlXTo6UmVhZEFsbFRleHQoJHdvcmtlcik7ICRMLlRlbUFnZW50ZSA9ICR3IC1tYXRjaCAnXCRBZ2VudGVcYic7ICRMLlRlbU5vbWVPbmxpbmUgPSAkdyAtbWF0Y2ggJ1wkTm9tZU9ubGluZVxiJzsgJEwuVGVtQWJyaXIgPSAkdyAtbWF0Y2ggIidhYnJpciciOyAkTC5UZW1Db21wb25lbnRlcyA9ICR3IC1tYXRjaCAnXCRDb21wb25lbnRlc1xiJzsgJEwuVGVtUHJlcGFyYXIgPSAkdyAtbWF0Y2ggJ1wkUHJlcGFyYXJKb2dvXGInOyAkTC5UZW1PcGNvZXMgPSAkdyAtbWF0Y2ggJ1wkSm9nYXJPcGNvZXNcYicgfSBjYXRjaCB7fQogICAgICAgIHJldHVybiBbcHNjdXN0b21vYmplY3RdJEwKICAgIH0KICAgICMgUEMgZGUgcXVlbSBvcmdhbml6YTogbyBsYXlvdXQgaW50ZWlybyB2ZW0gZGUgbGF1bmNoZXIubG9jYWwuanNvbiAobsOjbyBwdWJsaWNhZG8pLiBDYW1wb3M6CiAgICAjICAgVGVzdGFyIEV4ZUpvZ2F2ZWwgTm9tZUpvZ2F2ZWwgfCBFeGVEbHNzIE5vbWVEbHNzIERsc3NGc3IgKHZlcnPDo28gY29tIERMU1MgRklYQSwgc2VtIGVzY29saGVyIGEgbWFpcyBub3ZhKQogICAgIyAgIEV4ZVVuaWNvIE5vbWVVbmljbyBVbmljb0ZzciBVbmljb1ZhcnN7fSAoc2UgRXhlVW5pY28gdmllciBwcmVlbmNoaWRvLCBlbGUgw6kgbyDDum5pY28gZXhlOiBhcyBvcMOnw7VlcyB2aXJhbSBzw7MgdmFyacOhdmVpczsKICAgICMgICBVbmljb1ZhcnMgc8OjbyBhcyBWSUNUT1JZXyogcXVlIGEgcmVjZWl0YSBkZWxlIHNvbWEgw6AgZGEgejMyIOKAlCB6NDA6IEdQVV9ST19TS0lQPTEsIFJFTUFQX1NZTkNfTVM9OCDigJQgZSBvICJDaMOjbyIgc29tZSkKICAgICMgICBNbmtJbmkgU3RyZWFtbGluZSBGaWRlbGl0eUZYIEJhaXhhclN0cmVhbWxpbmUgQmFpeGFyRmlkZWxpdHlGWCBDYWNoZURpciBEYXRhRGlyIFRyaW5jbyBNcFNjcmlwdCBNcFByZWNpc29bXQogICAgJGFycSA9IEpvaW4tUGF0aCAkUGFzdGEgJ2xhdW5jaGVyLmxvY2FsLmpzb24nCiAgICBpZiAoLW5vdCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkYXJxKSkgeyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XUB7IFRpcG8gPSAnbmVuaHVtJzsgRXJybyA9ICcnIH0gfQogICAgdHJ5IHsgJGogPSBHZXQtQ29udGVudCAtTGl0ZXJhbFBhdGggJGFycSAtUmF3IC1FbmNvZGluZyBVVEY4IHwgQ29udmVydEZyb20tSnNvbiAtRXJyb3JBY3Rpb24gU3RvcCB9CiAgICBjYXRjaCB7IHJldHVybiBbcHNjdXN0b21vYmplY3RdQHsgVGlwbyA9ICduZW5odW0nOyBFcnJvID0gImxhdW5jaGVyLmxvY2FsLmpzb24gaW52w6FsaWRvOiAkKCRfLkV4Y2VwdGlvbi5NZXNzYWdlKSIgfSB9CiAgICAkTCA9IFtvcmRlcmVkXUB7IFRpcG8gPSAnbG9jYWwnOyBQcmVmcyA9IChKb2luLVBhdGggJFBhc3RhICdjb25maWcuanNvbicpOyBNcExvZyA9IChKb2luLVBhdGggJFBhc3RhICdtdWx0aXBsYXllci5sb2cnKSB9CiAgICBmb3JlYWNoICgkayBpbiAnVGVzdGFyJywgJ0dhbWVEaXInLCAnRXhlSm9nYXZlbCcsICdOb21lSm9nYXZlbCcsICdFeGVEbHNzJywgJ05vbWVEbHNzJywgJ0V4ZVVuaWNvJywgJ05vbWVVbmljbycsICdNbmtJbmknLCAnU3RyZWFtbGluZScsICdGaWRlbGl0eUZYJywKICAgICAgICAgICAgICAgICAgICdCYWl4YXJTdHJlYW1saW5lJywgJ0JhaXhhckZpZGVsaXR5RlgnLCAnQ2FjaGVEaXInLCAnRGF0YURpcicsICdUcmluY28nLCAnTXBTY3JpcHQnKSB7ICRMWyRrXSA9IFtzdHJpbmddJGouJGsgfQogICAgJEwuVW5pY29WYXJzID0gW29yZGVyZWRdQHt9OyBpZiAoJGouVW5pY29WYXJzKSB7IGZvcmVhY2ggKCRwciBpbiAkai5Vbmljb1ZhcnMuUFNPYmplY3QuUHJvcGVydGllcykgeyBpZiAoJHByLk5hbWUgLWxpa2UgJ1ZJQ1RPUllfKicpIHsgJEwuVW5pY29WYXJzWyRwci5OYW1lXSA9IFtzdHJpbmddJHByLlZhbHVlIH0gfSB9CiAgICAkTC5EbHNzRnNyID0gW2Jvb2xdJGouRGxzc0ZzcjsgJEwuVW5pY29Gc3IgPSBbYm9vbF0kai5Vbmljb0ZzcjsgJEwuTXBQcmVjaXNvID0gQCgkai5NcFByZWNpc28gfCBXaGVyZS1PYmplY3QgeyAkXyB9IHwgRm9yRWFjaC1PYmplY3QgeyBbc3RyaW5nXSRfIH0pCiAgICBpZiAoLW5vdCAkTC5Ob21lSm9nYXZlbCkgeyAkTC5Ob21lSm9nYXZlbCA9ICdqb2fDoXZlbCcgfTsgaWYgKC1ub3QgJEwuTm9tZVVuaWNvKSB7ICRMLk5vbWVVbmljbyA9ICfDum5pY2EnIH0KICAgICRmYWx0YSA9IEAoJ1Rlc3RhcicsICdFeGVKb2dhdmVsJywgJ0NhY2hlRGlyJywgJ0RhdGFEaXInLCAnVHJpbmNvJywgJ1N0cmVhbWxpbmUnLCAnRmlkZWxpdHlGWCcgfCBXaGVyZS1PYmplY3QgeyAtbm90ICRMWyRfXSB9KQogICAgaWYgKCRmYWx0YSkgeyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XUB7IFRpcG8gPSAnbmVuaHVtJzsgRXJybyA9ICJsYXVuY2hlci5sb2NhbC5qc29uIHNlbTogJCgkZmFsdGEgLWpvaW4gJywgJykiIH0gfQogICAgJEwuUmFpeiA9IFNwbGl0LVBhdGggJEwuVGVzdGFyIC1QYXJlbnQKICAgIFtwc2N1c3RvbW9iamVjdF0kTAp9CiRMID0gR2V0LUxheW91dAokTWFyY2EgPSAndXN1YXJpbyBqb2dhbmRvIChsYXVuY2hlciknCmlmICgkTC5UaXBvIC1lcSAnbmVuaHVtJykgewogICAgJGNvbW9Vc2FyID0gSm9pbi1QYXRoICRQYXN0YSAnQ09NTy1VU0FSLm1kJwogICAgJG1zZyA9ICJBYnJhIG8gbGF1bmNoZXIgZGUgZGVudHJvIGRhIHBhc3RhIGRvIGtpdCBkZSB0ZXN0ZXM6IGTDqiBkb2lzIGNsaXF1ZXMgZW0gJ2xhdW5jaGVyLmNtZCcgbMOhLmByYG5gcmBuQ29tbyB1c2FyOiAkKGlmIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRjb21vVXNhcikgeydDT01PLVVTQVIubWQsIG5lc3RhIHBhc3RhLCBvdSAnfSkkVXJsQ29tb1VzYXIiCiAgICBpZiAoJEwuRXJybykgeyAkbXNnID0gIiQoJEwuRXJybylgcmBuYHJgbiRtc2ciIH0KICAgIGlmICgkU2ltdWxhcikgeyAnTGF5b3V0OiAgIG5lbmh1bSc7ICRtc2c7IHJldHVybiB9CiAgICBpZiAoJEV4ZWN1dGFyIC1vciAkSW5qZXRhck1wKSB7IHJldHVybiB9CiAgICBBZGQtVHlwZSAtQXNzZW1ibHlOYW1lIFN5c3RlbS5XaW5kb3dzLkZvcm1zCiAgICBpZiAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkY29tb1VzYXIpIHsKICAgICAgICBpZiAoW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCIkbXNnYHJgbmByYG5BYnJpciBvIENPTU8tVVNBUiBhZ29yYT8iLCAnR1RBIFZJIOKAlCB2aWN0b3J5JywgJ1llc05vJywgJ0luZm9ybWF0aW9uJykgLWVxICdZZXMnKSB7IFN0YXJ0LVByb2Nlc3MgJGNvbW9Vc2FyIH0KICAgIH0gZWxzZSB7IFt2b2lkXVtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygkbXNnLCAnR1RBIFZJIOKAlCB2aWN0b3J5JywgJ09LJywgJ0luZm9ybWF0aW9uJykgfQogICAgcmV0dXJuCn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBkZXRlY8Onw6NvIChwbGFjYSwgYnVpbGRzLCBtdWx0aXBsYXllciwgYWp1ZGEpCmZ1bmN0aW9uIEdldC1CdWlsZERsc3MgewogICAgIyBWZXJzw6NvIGNvbSBETFNTIEZJWEEgbm8gbGF1bmNoZXIubG9jYWwuanNvbiAoaG9qZSBhIGQ0LCBhIHRlc3RhZGEgbm8gb2xobyk7IG51bmNhICJhIG1haXMgbm92YSIuIENvbSBleGUgw7puaWNvLCBuw6NvIGjDoSB0cm9jYS4KICAgIGlmICgkTC5UaXBvIC1uZSAnbG9jYWwnIC1vciAkTC5FeGVVbmljbyAtb3IgLW5vdCAkTC5FeGVEbHNzIC1vciAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLkV4ZURsc3MpKSB7IHJldHVybiAkbnVsbCB9CiAgICBbcHNjdXN0b21vYmplY3RdQHsgTm9tZSA9ICQoaWYgKCRMLk5vbWVEbHNzKSB7ICRMLk5vbWVEbHNzIH0gZWxzZSB7ICdjb20gRExTUycgfSk7IEV4ZSA9ICRMLkV4ZURsc3M7IEZzciA9ICRMLkRsc3NGc3IgfQp9CiMgTyBleGUgcXVlIHZhaSByb2RhciB0ZW0gYSBnZXJhw6fDo28gZGUgcXVhZHJvcyBGU1IgMyBkYSBBTUQ/CmZ1bmN0aW9uIFRlc3QtRXhlRnNyIHsgaWYgKCRMLkV4ZVVuaWNvKSB7ICRMLlVuaWNvRnNyIH0gZWxzZSB7IFtib29sXSgkc2NyaXB0OkRsc3MgLWFuZCAkc2NyaXB0OkRsc3MuRnNyKSB9IH0KIyBNb3VzZSBlIHRlY2xhZG86ICcnIHNlIGTDoSBwYXJhIGxpZ2FyLCBzZW7Do28gbyBtb3Rpdm8uIFPDsyBubyBleGUgw7puaWNvIChhcyBidWlsZHMgejMyL2Q0IG7Do28gdMOqbSkuCmZ1bmN0aW9uIEdldC1NbmtGYWx0YSB7CiAgICBpZiAoVGVzdC1LaXRPcGNvZXMpIHsgJGsgPSBHZXQtT3Bjb2VzS2l0OyBpZiAoJGsuYWNlaXRhLm1uaykgeyByZXR1cm4gJycgfTsgcmV0dXJuICQoaWYgKCRrLnBvcnF1ZS5tbmspIHsgW3N0cmluZ10kay5wb3JxdWUubW5rIH0gZWxzZSB7ICdlc3RhIHZlcnPDo28gZG8gam9nbyBuw6NvIHRlbScgfSkgfQogICAgaWYgKCRMLlRpcG8gLW5lICdsb2NhbCcpIHsgcmV0dXJuICdubyBraXQsIHF1ZW0gZXNjb2xoZSDDqSBxdWVtIG9yZ2FuaXphIG9zIHRlc3RlcycgfQogICAgaWYgKC1ub3QgJEwuRXhlVW5pY28pIHsgcmV0dXJuICdzw7MgbmEgdmVyc8OjbyDDum5pY2EgZG8gam9nbyAoYWluZGEgbsOjbyBow6EgdW1hKScgfQogICAgaWYgKC1ub3QgJEwuTW5rSW5pIC1vciAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLk1ua0luaSkpIHsgcmV0dXJuICdmYWx0YSBvIGFycXVpdm8gZGUgdGVjbGFzIChNbmtJbmkpJyB9CiAgICAnJwp9CgpmdW5jdGlvbiBHZXQtUGxhY2EgewogICAgaWYgKCRQbGFjYUZpbmdpZGEpIHsgJG5vbWVzID0gQCgkUGxhY2FGaW5naWRhKSB9CiAgICBlbHNlIHsgJG5vbWVzID0gQChHZXQtQ2ltSW5zdGFuY2UgV2luMzJfVmlkZW9Db250cm9sbGVyIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlIHwgRm9yRWFjaC1PYmplY3QgeyAkXy5OYW1lIH0pIH0KICAgICRudiA9ICRub21lcyB8IFdoZXJlLU9iamVjdCB7ICRfIC1tYXRjaCAnTlZJRElBJyB9IHwgU2VsZWN0LU9iamVjdCAtRmlyc3QgMQogICAgaWYgKCRIYWdzRmluZ2lkbyAtbmUgJycpIHsgJGhhZ3MgPSAkSGFnc0ZpbmdpZG8gfQogICAgZWxzZSB7ICRoYWdzID0gW3N0cmluZ10oR2V0LUl0ZW1Qcm9wZXJ0eSAnSEtMTTpcU1lTVEVNXEN1cnJlbnRDb250cm9sU2V0XENvbnRyb2xcR3JhcGhpY3NEcml2ZXJzJyAtTmFtZSBId1NjaE1vZGUgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpLkh3U2NoTW9kZSB9CiAgICBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICBOb21lICAgID0gJChpZiAoJG52KSB7ICRudiB9IGVsc2VpZiAoJG5vbWVzKSB7ICRub21lc1swXSB9IGVsc2UgeyAnKG7Do28gZW5jb250cmFkYSknIH0pCiAgICAgICAgUnR4ICAgICA9IFtib29sXSgkbnYgLWFuZCAkbnYgLW1hdGNoICdSVFgnKQogICAgICAgIFJ0eDQwNTAgPSBbYm9vbF0oJG52IC1hbmQgJG52IC1tYXRjaCAnUlRYXHMrWzQ1XTBbNS05XTAnKQogICAgICAgIEhhZ3MgICAgPSAkaGFncyAgICMgJzInIGxpZ2FkbywgJzEnIGRlc2xpZ2FkbywgJycgbsOjbyBpbmZvcm1hZG8KICAgIH0KfQokc2NyaXB0OlBsYWNhID0gR2V0LVBsYWNhCiRzY3JpcHQ6RGxzcyAgPSBHZXQtQnVpbGREbHNzCgojIEtpdCAyMDogIndvcmtlci5wczEgLUpvZ2FyT3Bjb2VzIiAoY29udHJhdG8gZGEgc2Vzc8OjbyBkbyBraXQpIGRpeiBvIHF1ZSBFU1RFIFBDICsgbyBleGUgZG8gc2Vydmlkb3IgYWNlaXRhbToKIyAgIHtjb25maWd1cmFkbywgZXhle25vbWUsc2hhLG9yaWdlbSxwZXJmaWx9LCBvcGNvZXN7cGVyZmlse3ZhbG9yZXMsb2t9LCBydHtva30sIHVwc2NhbGluZ3t2YWxvcmVzLGRsc3Nfb2sscG9ycXVlfSwKIyAgICBmZ3t2YWxvcmVzLG52aWRpYV9vayxmc3Jfb2sscG9ycXVlfSwgZmdkZWJ1Z3tva30sIHNvbXtva30sIG1ua3tvayxwb3JxdWV9fSwgZGlzY297dGlwbyxoZGQsYXZpc299fQojIEFxdWkgdmlyYSBvIGZvcm1hdG8gaW50ZXJubyAoYWNlaXRhL3BvcnF1ZS9mZ21vZG8vZGlzY28pLiAkZW52OkxBVU5DSEVSX09QQ09FU19GSU5HSURPIChKU09OIGRvIGtpdCkgc8OzIHBhcmEgdGVzdGVzLgpmdW5jdGlvbiBDb252ZXJ0RnJvbS1Kb2dhck9wY29lcygkaikgewogICAgaWYgKC1ub3QgJGogLW9yIC1ub3QgJGouY29uZmlndXJhZG8pIHsgcmV0dXJuICRudWxsIH0KICAgICRvcCA9ICRqLm9wY29lcwogICAgJHVwID0gQCgkb3AudXBzY2FsaW5nLnZhbG9yZXMgfCBXaGVyZS1PYmplY3QgeyAkXyAtbm90aW4gJ3F1YWxpdHknLCAnYmFsYW5jZWQnLCAncGVyZm9ybWFuY2UnIC1vciAkb3AudXBzY2FsaW5nLmRsc3Nfb2sgfSkKICAgICRmZ01vZG8gPSBpZiAoJG9wLmZnLm52aWRpYV9vaykgeyAnbnZpZGlhJyB9IGVsc2VpZiAoJG9wLmZnLmZzcl9vaykgeyAnZnNyJyB9IGVsc2UgeyAnb2ZmJyB9CiAgICBbcHNjdXN0b21vYmplY3RdQHsKICAgICAgICBleGUgPSBbc3RyaW5nXSRqLmV4ZS5ub21lOyB0cmFiYWxobyA9ICcnCiAgICAgICAgYWNlaXRhID0gW3BzY3VzdG9tb2JqZWN0XUB7IGNvbnNvbGUgPSBAKCQoaWYgKCRvcC5wZXJmaWwub2spIHsgQCgkb3AucGVyZmlsLnZhbG9yZXMpIH0gZWxzZSB7IEAoJ1MnKSB9KSB8IEZvckVhY2gtT2JqZWN0IHsgKFtzdHJpbmddJF8pLlRvVXBwZXIoKSB9KQogICAgICAgICAgICBydCA9IFtib29sXSRvcC5ydC5vazsgdXBzY2FsaW5nID0gJHVwOyBmZyA9ICRmZ01vZG8gLW5lICdvZmYnOyBmZ2RlYnVnID0gW2Jvb2xdJG9wLmZnZGVidWcub2s7IHNvbSA9IFtib29sXSRvcC5zb20ub2s7IG1uayA9IFtib29sXSRvcC5tbmsub2sgfQogICAgICAgIHBvcnF1ZSA9IFtwc2N1c3RvbW9iamVjdF1AeyBkbHNzID0gW3N0cmluZ10kb3AudXBzY2FsaW5nLnBvcnF1ZTsgZmcgPSBbc3RyaW5nXSRvcC5mZy5wb3JxdWU7IG1uayA9IFtzdHJpbmddJG9wLm1uay5wb3JxdWUgfQogICAgICAgIGZnbW9kbyA9ICRmZ01vZG87IGZndGlwbyA9ICQoc3dpdGNoICgkZmdNb2RvKSB7ICdudmlkaWEnIHsgJ0RMU1MgRnJhbWUgR2VuZXJhdGlvbiAoTlZJRElBKScgfSAnZnNyJyB7ICdGU1IgMyBkYSBBTUQnIH0gZGVmYXVsdCB7ICcnIH0gfSkKICAgICAgICBkaXNjbyA9ICRqLmRpc2NvCiAgICAgICAgIyBwYWRyYW8gZG8ga2l0IChub21lcyBkbyAtSm9nYXIpIG5vIGZvcm1hdG8gZGFzIG9ww6fDtWVzIGRvIGxhdW5jaGVyOyAkbnVsbCBzZSBvIGtpdCBuw6NvIG1hbmRvdQogICAgICAgIHBhZHJhbyA9ICQoaWYgKCRqLnBhZHJhbykgeyAkcCA9ICRqLnBhZHJhbzsgW29yZGVyZWRdQHsgQ29uc29sZSA9IChbc3RyaW5nXSRwLlBlcmZpbCkuVG9VcHBlcigpOyBSVCA9IFtzdHJpbmddJHAuUlQ7IFVwc2NhbGluZyA9IFtzdHJpbmddJHAuVXBzY2FsaW5nCiAgICAgICAgICAgICAgICAgICAgRkcgPSAkKGlmICgkcC5GRyAtYW5kICRwLkZHIC1uZSAnb2ZmJykgeyAnMScgfSBlbHNlIHsgJzAnIH0pOyBGR0RlYnVnID0gW3N0cmluZ10kcC5GR0RlYnVnOyBTb20gPSBbc3RyaW5nXSRwLlNvbTsgTW5rID0gW3N0cmluZ10kcC5NbmsgfSB9IGVsc2UgeyAkbnVsbCB9KQogICAgfQp9CiMgTyAtSm9nYXJPcGNvZXMgdXNhIHJlZGUgKGzDqiBhIGpvZ8OhdmVsIGUgYSBiYWl4YSBzZSBmYWx0YXIpOiBudW5jYSBlbSBsb29wLiBOYSBqYW5lbGEgcm9kYSBlbSBzZWd1bmRvIHBsYW5vIOKAlCB1bWEgdmV6IGFvCiMgYWJyaXIsIGRlIG5vdm8gYW8gdm9sdGFyIHBhcmEgYSBhYmEgSm9nYXIgZSBkZXBvaXMgZGUgYmFpeGFyIHVtIGNvbXBvbmVudGUgKFJlcXVlc3QtT3Bjb2VzS2l0KTsgZm9yYSBkYSBqYW5lbGEsIGRpcmV0by4KZnVuY3Rpb24gUmVhZC1Kb2dhck9wY29lcyhbc3RyaW5nW11dJGxpbmhhcykgewogICAgJGogPSBAKCRsaW5oYXMpIHwgV2hlcmUtT2JqZWN0IHsgIiRfIi5UcmltU3RhcnQoKS5TdGFydHNXaXRoKCd7JykgfSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMQogICAgaWYgKC1ub3QgJGopIHsgJHNjcmlwdDpPcGNFcnJvID0gJ28ga2l0IG7Do28gcmVzcG9uZGV1IHNvYnJlIGFzIG9ww6fDtWVzJzsgcmV0dXJuICRudWxsIH0KICAgIHRyeSB7ICRvID0gJGogfCBDb252ZXJ0RnJvbS1Kc29uIH0gY2F0Y2ggeyAkc2NyaXB0Ok9wY0Vycm8gPSAncmVzcG9zdGEgZG8ga2l0IGlsZWfDrXZlbCc7IHJldHVybiAkbnVsbCB9CiAgICAkc2NyaXB0Ok9wY0Vycm8gPSBbc3RyaW5nXSRvLmVycm8KICAgIENvbnZlcnRGcm9tLUpvZ2FyT3Bjb2VzICRvCn0KZnVuY3Rpb24gUmVxdWVzdC1PcGNvZXNLaXQgewogICAgaWYgKCRMLlRpcG8gLW5lICdraXQnIC1vciAtbm90ICRMLlRlbU9wY29lcyAtb3IgJGVudjpMQVVOQ0hFUl9PUENPRVNfRklOR0lETykgeyByZXR1cm4gfQogICAgaWYgKCRzY3JpcHQ6T3BjSm9iIC1hbmQgLW5vdCAkc2NyaXB0Ok9wY0pvYi5Qcm9jLkhhc0V4aXRlZCkgeyByZXR1cm4gfQogICAgJGYgPSBKb2luLVBhdGggJGVudjpURU1QICJsYXVuY2hlci1qb2dhcm9wY29lcy0kUElELnR4dCI7IFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkZiAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgdHJ5IHsgJHAgPSBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1XaW5kb3dTdHlsZSBIaWRkZW4gLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiAtUmVkaXJlY3RTdGFuZGFyZE91dHB1dCAkZiAtUGFzc1RocnUgLUVycm9yQWN0aW9uIFN0b3AgLUFyZ3VtZW50TGlzdCBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJCgkTC5Xb3JrZXIpYCIiLCAnLUpvZ2FyT3Bjb2VzJykKICAgICAgICAgIHRyeSB7IFt2b2lkXSRwLkhhbmRsZSB9IGNhdGNoIHt9OyAkc2NyaXB0Ok9wY0pvYiA9IFtwc2N1c3RvbW9iamVjdF1AeyBQcm9jID0gJHA7IEFycSA9ICRmIH0gfSBjYXRjaCB7ICRzY3JpcHQ6T3BjRXJybyA9ICJuw6NvIGNvbnNlZ3VpIHBlcmd1bnRhciBhbyBraXQ6ICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIiB9Cn0KIyBEZXZvbHZlICR0cnVlIHF1YW5kbyB1bWEgY29uc3VsdGEgZW0gc2VndW5kbyBwbGFubyBhY2Fib3UgZGUgY2hlZ2FyIChhIGphbmVsYSBlbnTDo28gc2UgcmVkZXNlbmhhKS4KZnVuY3Rpb24gUmVjZWl2ZS1PcGNvZXNLaXQgewogICAgJGpiID0gJHNjcmlwdDpPcGNKb2I7IGlmICgtbm90ICRqYiAtb3IgLW5vdCAkamIuUHJvYy5IYXNFeGl0ZWQpIHsgcmV0dXJuICRmYWxzZSB9CiAgICAkc2NyaXB0Ok9wY0pvYiA9ICRudWxsCiAgICAjIGEgc2HDrWRhIHJlZGlyZWNpb25hZGEgZGUgdW0gcG93ZXJzaGVsbCBmaWxobyB2ZW0gbmEgcMOhZ2luYSBkZSBjw7NkaWdvIGRvIGNvbnNvbGUgKE9FTSksIHNhbHZvIHNlIG8gd29ya2VyIHVzYXIgVVRGLTgKICAgICR0eHQgPSBAKCkKICAgIHRyeSB7ICRiID0gW0lPLkZpbGVdOjpSZWFkQWxsQnl0ZXMoJGpiLkFycSkKICAgICAgICAgICRzID0gdHJ5IHsgKE5ldy1PYmplY3QgVGV4dC5VVEY4RW5jb2RpbmcoJGZhbHNlLCAkdHJ1ZSkpLkdldFN0cmluZygkYikgfSBjYXRjaCB7IFtUZXh0LkVuY29kaW5nXTo6R2V0RW5jb2RpbmcoW0dsb2JhbGl6YXRpb24uQ3VsdHVyZUluZm9dOjpDdXJyZW50Q3VsdHVyZS5UZXh0SW5mby5PRU1Db2RlUGFnZSkuR2V0U3RyaW5nKCRiKSB9CiAgICAgICAgICAkdHh0ID0gJHMgLXNwbGl0ICJgcj9gbiIgfSBjYXRjaCB7fQogICAgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICRqYi5BcnEgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUKICAgICRzY3JpcHQ6T3BjQ2FjaGUgPSBSZWFkLUpvZ2FyT3Bjb2VzICR0eHQ7ICRzY3JpcHQ6T3BjUHJvbnRvID0gJHRydWU7ICR0cnVlCn0KZnVuY3Rpb24gR2V0LU9wY29lc0tpdCB7CiAgICBpZiAoJEwuVGlwbyAtbmUgJ2tpdCcgLW9yIC1ub3QgJEwuVGVtT3Bjb2VzKSB7IHJldHVybiAkbnVsbCB9CiAgICBpZiAoJGVudjpMQVVOQ0hFUl9PUENPRVNfRklOR0lETykgeyByZXR1cm4gKENvbnZlcnRGcm9tLUpvZ2FyT3Bjb2VzICgkZW52OkxBVU5DSEVSX09QQ09FU19GSU5HSURPIHwgQ29udmVydEZyb20tSnNvbikpIH0KICAgIGlmICgkc2NyaXB0Ok9wY1Byb250bykgeyByZXR1cm4gJHNjcmlwdDpPcGNDYWNoZSB9CiAgICBpZiAoJHNjcmlwdDpOYUphbmVsYSkgeyBbdm9pZF0oUmVjZWl2ZS1PcGNvZXNLaXQpOyBpZiAoJHNjcmlwdDpPcGNQcm9udG8pIHsgcmV0dXJuICRzY3JpcHQ6T3BjQ2FjaGUgfTsgUmVxdWVzdC1PcGNvZXNLaXQ7IHJldHVybiAkbnVsbCB9CiAgICAjIGZvcmEgZGEgamFuZWxhICgtU2ltdWxhcik6IHBlcmd1bnRhIGRpcmV0bywgdW1hIHZlegogICAgJHMgPSBAKCk7IHRyeSB7ICRzID0gJiBwb3dlcnNoZWxsLmV4ZSAtTm9Qcm9maWxlIC1FeGVjdXRpb25Qb2xpY3kgQnlwYXNzIC1GaWxlICRMLldvcmtlciAtSm9nYXJPcGNvZXMgMj4kbnVsbCB9IGNhdGNoIHt9CiAgICAkc2NyaXB0Ok9wY0NhY2hlID0gUmVhZC1Kb2dhck9wY29lcyAkczsgJHNjcmlwdDpPcGNQcm9udG8gPSAkdHJ1ZTsgJHNjcmlwdDpPcGNDYWNoZQp9CiMgQXMgb3DDp8O1ZXMgcXVlIHbDo28gYW8gIndvcmtlci5wczEgLUpvZ2FyIiAobGlzdGEgZmVjaGFkYTsgbyBraXQgdmFsaWRhIGRlIG5vdm8pLgpmdW5jdGlvbiBHZXQtQXJnc09wY29lc0tpdCgkbykgewogICAgJGsgPSBHZXQtT3Bjb2VzS2l0OyAkZmcgPSBpZiAoJG8uRkcgLWVxICcxJyAtYW5kICRrIC1hbmQgJGsuZmdtb2RvIC1uZSAnb2ZmJykgeyAkay5mZ21vZG8gfSBlbHNlIHsgJ29mZicgfQogICAgQCgnLVBlcmZpbCcsICRvLkNvbnNvbGUsICctUlQnLCAkby5SVCwgJy1VcHNjYWxpbmcnLCAkby5VcHNjYWxpbmcsICctRkcnLCAkZmcsICctRkdEZWJ1ZycsICRvLkZHRGVidWcsICctU29tJywgJG8uU29tLCAnLU1uaycsICRvLk1uaykKfQojIFRpcG8gZGUgbcOtZGlhIGRvIGRpc2NvIGRlIHVtYSBwYXN0YTogJ0hERCcgfCAnU1NEJyB8ICcnIChuYSBkw7p2aWRhLCAnJyDigJQgZSBhw60gbsOjbyBzZSBhdmlzYSBuYWRhKS4KZnVuY3Rpb24gR2V0LVRpcG9EaXNjbyhbc3RyaW5nXSRwYXN0YSkgewogICAgaWYgKC1ub3QgJHBhc3RhKSB7IHJldHVybiAnJyB9CiAgICB0cnkgeyAkbGV0cmEgPSAoW0lPLlBhdGhdOjpHZXRQYXRoUm9vdChbSU8uUGF0aF06OkdldEZ1bGxQYXRoKCRwYXN0YSkpKS5TdWJzdHJpbmcoMCwgMSkgfSBjYXRjaCB7IHJldHVybiAnJyB9CiAgICBpZiAoLW5vdCAkc2NyaXB0OkRpc2NvQ2FjaGUpIHsgJHNjcmlwdDpEaXNjb0NhY2hlID0gQHt9IH0KICAgIGlmICgkc2NyaXB0OkRpc2NvQ2FjaGUuQ29udGFpbnNLZXkoJGxldHJhKSkgeyByZXR1cm4gJHNjcmlwdDpEaXNjb0NhY2hlWyRsZXRyYV0gfQogICAgJHQgPSAnJwogICAgdHJ5IHsKICAgICAgICAkbiA9IChHZXQtUGFydGl0aW9uIC1Ecml2ZUxldHRlciAkbGV0cmEgLUVycm9yQWN0aW9uIFN0b3ApLkRpc2tOdW1iZXIKICAgICAgICAkbSA9IFtzdHJpbmddKEdldC1QaHlzaWNhbERpc2sgLUVycm9yQWN0aW9uIFN0b3AgfCBXaGVyZS1PYmplY3QgeyBbc3RyaW5nXSRfLkRldmljZUlkIC1lcSBbc3RyaW5nXSRuIH0gfCBTZWxlY3QtT2JqZWN0IC1GaXJzdCAxKS5NZWRpYVR5cGUKICAgICAgICBpZiAoJG0gLWVxICdIREQnKSB7ICR0ID0gJ0hERCcgfSBlbHNlaWYgKCRtIC1lcSAnU1NEJykgeyAkdCA9ICdTU0QnIH0KICAgIH0gY2F0Y2gge30KICAgICRzY3JpcHQ6RGlzY29DYWNoZVskbGV0cmFdID0gJHQ7ICR0Cn0KIyBBdmlzbyAobsOjbyBibG9xdWVpYSkgcXVhbmRvIG8gY2FjaGUgZG8gam9nbyAvIGEgcGFzdGEgZGUgdHJhYmFsaG8gZG8ga2l0IGVzdMOhIG51bSBkaXNjbyBtZWPDom5pY28uCmZ1bmN0aW9uIEdldC1Bdmlzb0hkZCB7CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsgICAjIG5vIGtpdCwgcXVlbSBkZXRlY3RhIG8gZGlzY28gZGEgcGFzdGEgZGUgdHJhYmFsaG8gw6kgbyB3b3JrZXIgKGNhbXBvIGRpc2NvIGRvIC1Kb2dhck9wY29lcykKICAgICAgICAkayA9IEdldC1PcGNvZXNLaXQ7IGlmICgkayAtYW5kICRrLmRpc2NvIC1hbmQgJGsuZGlzY28uaGRkKSB7IHJldHVybiAiQXRlbsOnw6NvOiAkKGlmICgkay5kaXNjby5hdmlzbykgeyRrLmRpc2NvLmF2aXNvfSBlbHNlIHsnYSBwYXN0YSBkZSB0cmFiYWxobyBkbyBraXQgZXN0w6EgbnVtIEhEOiBvIGpvZ28gY2FycmVnYSBtYWlzIGRldmFnYXI7IHByZWZpcmEgdW0gU1NEJ30pLiIgLXJlcGxhY2UgJ1wuXC4kJywgJy4nIH0KICAgICAgICByZXR1cm4gJycKICAgIH0KICAgICRwID0gJEwuQ2FjaGVEaXIKICAgIGlmICgoR2V0LVRpcG9EaXNjbyAkcCkgLW5lICdIREQnKSB7IHJldHVybiAnJyB9CiAgICAiQXRlbsOnw6NvOiAkKGlmICgkTC5UaXBvIC1lcSAna2l0JykgeydhIHBhc3RhIGRlIHRyYWJhbGhvIGRvIGtpdCd9IGVsc2UgeydvIGNhY2hlIGRvIGpvZ28nfSkgKCRwKSBlc3TDoSBudW0gSEQgKGRpc2NvIG1lY8Oibmljbyk6IG8gam9nbyBjYXJyZWdhIGJlbSBtYWlzIGRldmFnYXIgZSB0cmF2YSBtYWlzLiBTZSBwdWRlciwgdXNlIHVtIFNTRC4iCn0KIyBLaXQgY29tIG9ww6fDtWVzOiBhIGFiYSBKb2dhciDDqSBhIG1lc21hIGRvIFBDIGxvY2FsLCBoYWJpbGl0YWRhIHBlbG8gcXVlIG8gd29ya2VyIGFjZWl0YS4KZnVuY3Rpb24gVGVzdC1LaXRPcGNvZXMgeyBbYm9vbF0oJEwuVGlwbyAtZXEgJ2tpdCcgLWFuZCAkTC5UZW1PcGNvZXMgLWFuZCAoR2V0LU9wY29lc0tpdCkpIH0KZnVuY3Rpb24gR2V0LVN1cG9ydGUgewogICAgJHAgPSAkc2NyaXB0OlBsYWNhOyAkZCA9ICRzY3JpcHQ6RGxzcwogICAgJHMgPSBbb3JkZXJlZF1AeyBEbHNzID0gJHRydWU7IERsc3NQb3JxdWUgPSAnJzsgRmcgPSAkdHJ1ZTsgRmdQb3JxdWUgPSAnJzsgRmdUaXBvID0gJycgfQogICAgaWYgKFRlc3QtS2l0T3Bjb2VzKSB7CiAgICAgICAgJGsgPSBHZXQtT3Bjb2VzS2l0OyAkdXAgPSBAKCRrLmFjZWl0YS51cHNjYWxpbmcpCiAgICAgICAgJHMuRGxzcyA9IFtib29sXSgkdXAgfCBXaGVyZS1PYmplY3QgeyAkXyAtaW4gJ3F1YWxpdHknLCAnYmFsYW5jZWQnLCAncGVyZm9ybWFuY2UnIH0pOyBpZiAoLW5vdCAkcy5EbHNzKSB7ICRzLkRsc3NQb3JxdWUgPSAkKGlmICgkay5wb3JxdWUuZGxzcykgeyBbc3RyaW5nXSRrLnBvcnF1ZS5kbHNzIH0gZWxzZSB7ICdlc3RhIHZlcnPDo28gb3UgZXN0YSBwbGFjYSBuw6NvIHRlbSBETFNTJyB9KSB9CiAgICAgICAgJHMuRmcgPSBbYm9vbF0kay5hY2VpdGEuZmc7IGlmICgtbm90ICRzLkZnKSB7ICRzLkZnUG9ycXVlID0gJChpZiAoJGsucG9ycXVlLmZnKSB7IFtzdHJpbmddJGsucG9ycXVlLmZnIH0gZWxzZSB7ICduw6NvIGRpc3BvbsOtdmVsIG5lc3RlIFBDJyB9KSB9IGVsc2UgeyAkcy5GZ1RpcG8gPSBbc3RyaW5nXSRrLmZndGlwbyB9CiAgICAgICAgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF0kcwogICAgfQogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSAgICAgICAgICAgeyAkcy5EbHNzID0gJGZhbHNlOyAkcy5EbHNzUG9ycXVlID0gJ25vIGtpdCwgcXVlbSBlc2NvbGhlIMOpIHF1ZW0gb3JnYW5pemEgb3MgdGVzdGVzJyB9CiAgICBlbHNlaWYgKC1ub3QgJHAuUnR4KSAgICAgICAgICAgICB7ICRzLkRsc3MgPSAkZmFsc2U7ICRzLkRsc3NQb3JxdWUgPSAncHJlY2lzYSBkZSBwbGFjYSBOVklESUEgUlRYJyB9CiAgICBlbHNlaWYgKC1ub3QgJGQgLWFuZCAtbm90ICRMLkV4ZVVuaWNvKSB7ICRzLkRsc3MgPSAkZmFsc2U7ICRzLkRsc3NQb3JxdWUgPSAnYSB2ZXJzw6NvIGNvbSBETFNTIGRlc3RlIFBDIG7Do28gZm9pIGVuY29udHJhZGEnIH0KICAgIGVsc2VpZiAoLW5vdCAoVGVzdC1QYXRoIChKb2luLVBhdGggJEwuU3RyZWFtbGluZSAnc2wuaW50ZXJwb3Nlci5kbGwnKSkpIHsgJHMuRGxzcyA9ICRmYWxzZTsgJHMuRGxzc1BvcnF1ZSA9ICdmYWx0YW0gYXMgRExMcyBkYSBOVklESUE6IGJhaXhlIG5hIGFiYSBDb21wb25lbnRlcyBvcGNpb25haXMnIH0KICAgICRmc3JFeGUgPSBUZXN0LUV4ZUZzcgogICAgJHRlbUZzciA9ICRmc3JFeGUgLWFuZCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkTC5GaWRlbGl0eUZYKQogICAgaWYgKC1ub3QgJHMuRGxzcykgeyAkcy5GZyA9ICRmYWxzZTsgJHMuRmdQb3JxdWUgPSAkKGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyAkcy5EbHNzUG9ycXVlIH0gZWxzZSB7ICdwcmVjaXNhIGRvIERMU1MnIH0pIH0KICAgIGVsc2VpZiAoJHAuUnR4NDA1MCAtYW5kICRwLkhhZ3MgLWVxICcyJykgeyAkcy5GZ1RpcG8gPSAnRExTUyBGcmFtZSBHZW5lcmF0aW9uIChOVklESUEpJyB9CiAgICBlbHNlaWYgKCR0ZW1Gc3IpIHsKICAgICAgICAkcy5GZ1RpcG8gPSBpZiAoJHAuUnR4NDA1MCAtYW5kICRwLkhhZ3MgLWVxICcnKSB7ICdETFNTIEZyYW1lIEdlbmVyYXRpb24gc2UgbyBXaW5kb3dzIGRlaXhhciAoYWdlbmRhbWVudG8gZGUgR1BVIHBvciBoYXJkd2FyZSk7IHNlbsOjbyBGU1IgMyBkYSBBTUQnIH0KICAgICAgICAgICAgICAgICAgICBlbHNlaWYgKCRwLlJ0eDQwNTApIHsgJ0ZTUiAzIGRhIEFNRCAobyBkYSBOVklESUEgcGVkZSBvIGFnZW5kYW1lbnRvIGRlIEdQVSBwb3IgaGFyZHdhcmUgbGlnYWRvIG5vIFdpbmRvd3MpJyB9CiAgICAgICAgICAgICAgICAgICAgZWxzZSB7ICdGU1IgMyBkYSBBTUQgKG8gZGEgTlZJRElBIHPDsyBleGlzdGUgbmFzIFJUWCA0MC81MCknIH0KICAgIH0KICAgIGVsc2VpZiAoLW5vdCAkZnNyRXhlKSB7ICRzLkZnID0gJGZhbHNlOyAkcy5GZ1BvcnF1ZSA9ICQoaWYgKCRwLlJ0eDQwNTApIHsgJ2xpZ3VlIG8gYWdlbmRhbWVudG8gZGUgR1BVIHBvciBoYXJkd2FyZSBubyBXaW5kb3dzIChDb25maWd1cmHDp8O1ZXMgPiBUZWxhID4gR3LDoWZpY29zKScgfSBlbHNlIHsgJ2EgZGEgTlZJRElBIHPDsyBleGlzdGUgbmFzIFJUWCA0MC81MCBlIGVzdGEgdmVyc8OjbyBkbyBqb2dvIG7Do28gdGVtIGEgZGEgQU1EJyB9KSB9CiAgICBlbHNlaWYgKCRwLlJ0eDQwNTApIHsgJHMuRmcgPSAkZmFsc2U7ICRzLkZnUG9ycXVlID0gJ2xpZ3VlIG8gYWdlbmRhbWVudG8gZGUgR1BVIHBvciBoYXJkd2FyZSBubyBXaW5kb3dzIChDb25maWd1cmHDp8O1ZXMgPiBUZWxhID4gR3LDoWZpY29zKSwgb3UgYmFpeGUgbyBGaWRlbGl0eUZYIGRhIEFNRCBuYSBhYmEgQ29tcG9uZW50ZXMgb3BjaW9uYWlzJyB9CiAgICBlbHNlIHsgJHMuRmcgPSAkZmFsc2U7ICRzLkZnUG9ycXVlID0gJ2EgZGEgTlZJRElBIHPDsyBleGlzdGUgbmFzIFJUWCA0MC81MDsgcGFyYSBhIGRhIEFNRCwgYmFpeGUgbyBGaWRlbGl0eUZYIG5hIGFiYSBDb21wb25lbnRlcyBvcGNpb25haXMnIH0KICAgIFtwc2N1c3RvbW9iamVjdF0kcwp9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gY29tcG9uZW50ZXMgb3BjaW9uYWlzIChETExzIGRvcyBmYWJyaWNhbnRlcykKIyBOw6NvIHbDqm0gbm8ga2l0IG5lbSBubyByZXBvc2l0w7NyaW8gKGxpY2Vuw6dhIGRvcyBmYWJyaWNhbnRlcyk6IGNhZGEgUEMgYmFpeGEgYSBzdWEgY8OzcGlhLCBzw7MgcG9yIGNsaXF1ZSBkYSBwZXNzb2EgZSBkZXBvaXMKIyBkbyBhY2VpdGUgZGEgbGljZW7Dp2EuIE8gZG93bmxvYWQgw6kgU0VNUFJFIG8gY2FtaW5obyBmaXhhZG8gKG9yaWdlbSBvZmljaWFsLCB2ZXJzw6NvIGZpeGEsIFNIQS0yNTYgZG8gemlwIGUgZGFzIERMTHMsCiMgQXV0aGVudGljb2RlIGRvIGZhYnJpY2FudGU7IHNlIGFsZ28gZmFsaGFyLCBhcGFnYSk6IGJhaXhhci1zdHJlYW1saW5lL2ZpZGVsaXR5ZngucHMxIG5vIFBDIGxvY2FsLCAid29ya2VyLnBzMSAtQmFpeGFyIiBubyBraXQuCiRQYWNvdGVzID0gW29yZGVyZWRdQHsKICAgIHN0cmVhbWxpbmUgPSBbcHNjdXN0b21vYmplY3RdQHsgSWQgPSAnc3RyZWFtbGluZSc7IEN1cnRvID0gJ0RMU1MgKE5WSURJQSBTdHJlYW1saW5lKSc7IEZhYnJpY2FudGUgPSAnTlZJRElBJwogICAgICAgIE5vbWUgPSAnTlZJRElBIFN0cmVhbWxpbmUgU0RLJzsgVmVyc2FvID0gJzIuMTQuMTYgKERMU1MgMzEwLjkuMTYpJzsgVGFtYW5obyA9ICcyNjMgTUIgcGFyYSBiYWl4YXI7IGZpY2FtIDggRExMcyAoNjcgTUIpJwogICAgICAgIE9yaWdlbSA9ICdnaXRodWIuY29tL05WSURJQS1SVFgvU3RyZWFtbGluZSwgcmVsZWFzZSB2Mi4xNC4xNiAoY29udGEgb2ZpY2lhbCBkYSBOVklESUEgbm8gR2l0SHViKScKICAgICAgICBMaWNlbmNhID0gJ05WSURJQSBSVFggU0RLcyBMaWNlbnNlJzsgTGljZW5jYVVybCA9ICdodHRwczovL2dpdGh1Yi5jb20vTlZJRElBLVJUWC9TdHJlYW1saW5lL2Jsb2IvdjIuMTQuMTYvbGljZW5zZS50eHQnCiAgICAgICAgQXNzaW5hbnRlID0gJ05WSURJQSBDb3Jwb3JhdGlvbic7IFNlcnZlID0gJ0xpYmVyYSBvIERMU1MgKFF1YWxpZGFkZSwgRXF1aWxpYnJhZG8sIERlc2VtcGVuaG8pIGUgYSBnZXJhw6fDo28gZGUgcXVhZHJvcyBkYSBOVklESUEgKFJUWCA0MC81MCkuJyB9CiAgICBmaWRlbGl0eWZ4ID0gW3BzY3VzdG9tb2JqZWN0XUB7IElkID0gJ2ZpZGVsaXR5ZngnOyBDdXJ0byA9ICdGU1IgMyAoQU1EIEZpZGVsaXR5RlgpJzsgRmFicmljYW50ZSA9ICdBTUQnCiAgICAgICAgTm9tZSA9ICdBTUQgRmlkZWxpdHlGWCBTREsnOyBWZXJzYW8gPSAnMi40LjAnOyBUYW1hbmhvID0gJzI4IE1CICgyIERMTHMpJwogICAgICAgIE9yaWdlbSA9ICdnaXRodWIuY29tL0dQVU9wZW4tTGlicmFyaWVzQW5kU0RLcy9GaWRlbGl0eUZYLVNESywgdmVyc8OjbyB2Mi40LjAgKGNvbnRhIG9maWNpYWwgZGEgQU1EIG5vIEdpdEh1YiknCiAgICAgICAgTGljZW5jYSA9ICdsaWNlbsOnYSBkbyBBTUQgRmlkZWxpdHlGWCBTREsnOyBMaWNlbmNhVXJsID0gJ2h0dHBzOi8vZ2l0aHViLmNvbS9HUFVPcGVuLUxpYnJhcmllc0FuZFNES3MvRmlkZWxpdHlGWC1TREsvYmxvYi92Mi40LjAvS2l0cy9GaWRlbGl0eUZYL2RvY3MvbGljZW5zZS5tZCcKICAgICAgICBBc3NpbmFudGUgPSAnQWR2YW5jZWQgTWljcm8gRGV2aWNlcyc7IFNlcnZlID0gJ0dlcmHDp8OjbyBkZSBxdWFkcm9zIEZTUiAzIG5hcyBwbGFjYXMgUlRYIHNlbSBhIGRhIE5WSURJQSAoUlRYIDIwLzMwLCBvdSA0MC81MCBzZW0gbyBhZ2VuZGFtZW50byBkZSBHUFUgcG9yIGhhcmR3YXJlKS4gRnVuY2lvbmEganVudG8gY29tIG8gRExTUy4nIH0KfQojICcnIHNlIG8gcGFjb3RlIHNlcnZlIHBhcmEgZXN0YSBwbGFjYSwgc2Vuw6NvIG8gbW90aXZvLgpmdW5jdGlvbiBHZXQtQXBsaWNhUGFjb3RlKFtzdHJpbmddJGlkKSB7CiAgICBpZiAoLW5vdCAkc2NyaXB0OlBsYWNhLlJ0eCkgeyByZXR1cm4gJChpZiAoJGlkIC1lcSAnc3RyZWFtbGluZScpIHsgJ28gRExTUyBwcmVjaXNhIGRlIHBsYWNhIE5WSURJQSBSVFgnIH0gZWxzZSB7ICdhIGdlcmHDp8OjbyBkZSBxdWFkcm9zIGZ1bmNpb25hIGp1bnRvIGNvbSBvIERMU1MsIHF1ZSBwcmVjaXNhIGRlIHBsYWNhIE5WSURJQSBSVFgnIH0pIH0KICAgICcnCn0KIyBDb25mZXLDqm5jaWEgc2VtIHJlZGUsIG5vIFBDIGxvY2FsOiBvcyBtZXNtb3MgU0hBLTI1NiBmaXhhZG9zIG5vIHNjcmlwdCBkZSBkb3dubG9hZCAobGlkb3MgZGUgbMOhOiB1bWEgZm9udGUgc8OzKSBlIGEgYXNzaW5hdHVyYS4KZnVuY3Rpb24gVGVzdC1QYWNvdGVMb2NhbCgkcGFjLCBbc3RyaW5nXSRiaW4sIFtzdHJpbmddJHNjcmlwdCkgewogICAgJGVzcCA9IEB7fQogICAgZm9yZWFjaCAoJG0gaW4gW3JlZ2V4XTo6TWF0Y2hlcyhbSU8uRmlsZV06OlJlYWRBbGxUZXh0KCRzY3JpcHQpLCAiJyhbXHcuXStcLmRsbCknXHMqPVxzKicoWzAtOWEtZl17NjR9KSciKSkgeyAkZXNwWyRtLkdyb3Vwc1sxXS5WYWx1ZV0gPSAkbS5Hcm91cHNbMl0uVmFsdWUgfQogICAgJHRlbSA9IEAoR2V0LUNoaWxkSXRlbSAtTGl0ZXJhbFBhdGggJGJpbiAtRmlsZSAtRm9yY2UgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpCiAgICBpZiAoLW5vdCAkdGVtLkNvdW50KSB7IHJldHVybiAnZmFsdGEnIH0KICAgIGlmICgtbm90ICRlc3AuQ291bnQgLW9yICR0ZW0uQ291bnQgLW5lICRlc3AuQ291bnQpIHsgcmV0dXJuICdpbnZhbGlkbycgfQogICAgZm9yZWFjaCAoJGYgaW4gJHRlbSkgewogICAgICAgIGlmICgtbm90ICRlc3AuQ29udGFpbnNLZXkoJGYuTmFtZSkpIHsgcmV0dXJuICdpbnZhbGlkbycgfQogICAgICAgIGlmICgoR2V0LUZpbGVIYXNoIC1MaXRlcmFsUGF0aCAkZi5GdWxsTmFtZSAtQWxnb3JpdGhtIFNIQTI1NikuSGFzaC5Ub0xvd2VyKCkgLW5lICRlc3BbJGYuTmFtZV0pIHsgcmV0dXJuICdpbnZhbGlkbycgfQogICAgICAgICRhID0gR2V0LUF1dGhlbnRpY29kZVNpZ25hdHVyZSAtTGl0ZXJhbFBhdGggJGYuRnVsbE5hbWUKICAgICAgICBpZiAoJGEuU3RhdHVzIC1uZSAnVmFsaWQnIC1vciAkYS5TaWduZXJDZXJ0aWZpY2F0ZS5TdWJqZWN0IC1ub3RtYXRjaCAiQ049JChbcmVnZXhdOjpFc2NhcGUoJHBhYy5Bc3NpbmFudGUpKSIpIHsgcmV0dXJuICdpbnZhbGlkbycgfQogICAgfQogICAgJ29rJwp9CiMgRXN0YWRvIGRlIGNhZGEgcGFjb3RlIChndWFyZGFkbyBhdMOpIGEgcHLDs3hpbWEgaW52YWxpZGHDp8OjbzogY29uZmVyaXIgYXNzaW5hdHVyYXMgY3VzdGEgfjEgcykuCiMgRXN0YWRvOiBvayB8IGZhbHRhIHwgaW52YWxpZG8gfCAnJyAobsOjbyBkZXUgcGFyYSBzYWJlcikuIFBvZGUgPSBkw6EgcGFyYSBiYWl4YXIgcG9yIGFxdWkuCmZ1bmN0aW9uIEdldC1Fc3RhZG9QYWNvdGVzIHsKICAgIGlmICgkc2NyaXB0OlBhY0NhY2hlKSB7IHJldHVybiAkc2NyaXB0OlBhY0NhY2hlIH0KICAgICRyID0gW29yZGVyZWRdQHt9CiAgICAka2l0SiA9ICRudWxsOyAka2l0UG9ycXVlID0gJycKICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgewogICAgICAgIGlmICgkZW52OkxBVU5DSEVSX0NPTVBPTkVOVEVTX0ZJTkdJRE8pIHsgJGtpdEogPSAkZW52OkxBVU5DSEVSX0NPTVBPTkVOVEVTX0ZJTkdJRE8gfCBDb252ZXJ0RnJvbS1Kc29uIH0KICAgICAgICBlbHNlaWYgKC1ub3QgJEwuVGVtQ29tcG9uZW50ZXMpIHsgJGtpdFBvcnF1ZSA9ICdlc3RlIGtpdCBhaW5kYSBuw6NvIGJhaXhhIGNvbXBvbmVudGVzIHBlbG8gbGF1bmNoZXIgKGNoZWdhIG51bWEgYXR1YWxpemHDp8OjbyBkbyBraXQpJyB9CiAgICAgICAgZWxzZSB7CiAgICAgICAgICAgIHRyeSB7CiAgICAgICAgICAgICAgICAkc2FpZGEgPSAmIHBvd2Vyc2hlbGwuZXhlIC1Ob1Byb2ZpbGUgLUV4ZWN1dGlvblBvbGljeSBCeXBhc3MgLUZpbGUgJEwuV29ya2VyIC1Db21wb25lbnRlcyAyPiRudWxsCiAgICAgICAgICAgICAgICAkaiA9IEAoJHNhaWRhKSB8IFdoZXJlLU9iamVjdCB7ICIkXyIuVHJpbVN0YXJ0KCkuU3RhcnRzV2l0aCgneycpIH0gfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDEKICAgICAgICAgICAgICAgIGlmICgkaikgeyAka2l0SiA9ICRqIHwgQ29udmVydEZyb20tSnNvbiB9CiAgICAgICAgICAgIH0gY2F0Y2gge30KICAgICAgICAgICAgaWYgKC1ub3QgJGtpdEopIHsgJGtpdFBvcnF1ZSA9ICduw6NvIGNvbnNlZ3VpIGxlciBvIGVzdGFkbyBkb3MgY29tcG9uZW50ZXMgbm8ga2l0JyB9CiAgICAgICAgfQogICAgICAgIGlmICgka2l0SiAtYW5kIC1ub3QgJGtpdEouY29uZmlndXJhZG8pIHsgJGtpdFBvcnF1ZSA9ICdvIGtpdCBhaW5kYSBuw6NvIHRlbSBwYXN0YSBkZSB0cmFiYWxobzogZW50cmUgbmEgZmlsYSBkZSB0ZXN0ZXMgdW1hIHZleiAob3UgYWJyYSBvIGluaWNpYXIuY21kKScgfQogICAgfQogICAgZm9yZWFjaCAoJHBhYyBpbiAkUGFjb3Rlcy5WYWx1ZXMpIHsKICAgICAgICAkZSA9IFtvcmRlcmVkXUB7IEVzdGFkbyA9ICcnOyBCaW4gPSAnJzsgRGVzdGlubyA9ICcnOyBBcGxpY2EgPSAoR2V0LUFwbGljYVBhY290ZSAkcGFjLklkKTsgUG9kZSA9ICRmYWxzZTsgUG9ycXVlID0gJyc7IENvbWFuZG8gPSAnJyB9CiAgICAgICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7CiAgICAgICAgICAgIGlmICgka2l0SikgeyAkayA9ICRraXRKLigkcGFjLklkKTsgaWYgKCRrKSB7ICRlLkVzdGFkbyA9IFtzdHJpbmddJGsuZXN0YWRvOyAkZS5CaW4gPSBbc3RyaW5nXSRrLnBhc3RhOyBpZiAoJGUuQmluKSB7ICRlLkRlc3Rpbm8gPSBTcGxpdC1QYXRoICRlLkJpbiAtUGFyZW50IH0gfSB9CiAgICAgICAgICAgICRlLlBvZGUgPSAtbm90ICRraXRQb3JxdWU7ICRlLlBvcnF1ZSA9ICRraXRQb3JxdWUKICAgICAgICAgICAgaWYgKC1ub3QgJGUuRGVzdGlubykgeyAkZS5EZXN0aW5vID0gJ3Bhc3RhIGRlIHRyYWJhbGhvIGRvIGtpdCcgfQogICAgICAgICAgICAkZS5Db21hbmRvID0gInBvd2Vyc2hlbGwgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtQmFpeGFyICQoJHBhYy5JZCkgLUFjZWl0b0xpY2VuY2EiCiAgICAgICAgfSBlbHNlIHsKICAgICAgICAgICAgJGUuQmluID0gaWYgKCRwYWMuSWQgLWVxICdzdHJlYW1saW5lJykgeyAkTC5TdHJlYW1saW5lIH0gZWxzZSB7ICRMLkZpZGVsaXR5RlggfQogICAgICAgICAgICAkZS5EZXN0aW5vID0gU3BsaXQtUGF0aCAkZS5CaW4gLVBhcmVudAogICAgICAgICAgICAkc2NyID0gaWYgKCRwYWMuSWQgLWVxICdzdHJlYW1saW5lJykgeyAkTC5CYWl4YXJTdHJlYW1saW5lIH0gZWxzZSB7ICRMLkJhaXhhckZpZGVsaXR5RlggfQogICAgICAgICAgICBpZiAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkc2NyKSB7ICRlLkVzdGFkbyA9IFRlc3QtUGFjb3RlTG9jYWwgJHBhYyAkZS5CaW4gJHNjcjsgJGUuUG9kZSA9ICR0cnVlOyAkZS5Db21hbmRvID0gInBvd2Vyc2hlbGwgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtRmlsZSAnJHNjcicgLURlc3Rpbm8gJyQoJGUuRGVzdGlubyknIiB9CiAgICAgICAgICAgIGVsc2UgeyAkZS5Qb3JxdWUgPSAibsOjbyBhY2hlaSBvIHNjcmlwdCBkZSBkb3dubG9hZCAoJHNjcikiIH0KICAgICAgICB9CiAgICAgICAgJHJbJHBhYy5JZF0gPSBbcHNjdXN0b21vYmplY3RdJGUKICAgIH0KICAgICRzY3JpcHQ6UGFjQ2FjaGUgPSAkcjsgJHIKfQpmdW5jdGlvbiBHZXQtVGV4dG9QYWNvdGUoJHBhYywgJGUpIHsKICAgIGlmICgkc2NyaXB0OkJhaXhhbmRvIC1hbmQgJHNjcmlwdDpCYWl4YW5kby5JZCAtZXEgJHBhYy5JZCkgeyByZXR1cm4gJ0JhaXhhbmRvIGUgY29uZmVyaW5kby4uLiAocG9kZSBsZXZhciBhbGd1bnMgbWludXRvcyknIH0KICAgICR0ID0gc3dpdGNoICgkZS5Fc3RhZG8pIHsgJ29rJyB7ICdJbnN0YWxhZG8gZSBjb25mZXJpZG8nIH0gJ2ZhbHRhJyB7ICdGYWx0YW5kbycgfSAnaW52YWxpZG8nIHsgJ0luc3RhbGFkbywgbWFzIG7Do28gcGFzc291IG5hIGNvbmZlcsOqbmNpYTogYmFpeGUgZGUgbm92bycgfSBkZWZhdWx0IHsgJ0VzdGFkbyBkZXNjb25oZWNpZG8nIH0gfQogICAgaWYgKCRlLkFwbGljYSkgeyAkdCA9ICJOw6NvIHNlIGFwbGljYSBhIGVzdGEgcGxhY2E6ICQoJGUuQXBsaWNhKSQoaWYgKCRlLkVzdGFkbyAtZXEgJ29rJykgeycgKGVzdMOhIGluc3RhbGFkbyknfSkiIH0KICAgIGVsc2VpZiAoLW5vdCAkZS5Qb2RlIC1hbmQgJGUuRXN0YWRvIC1uZSAnb2snKSB7ICR0ICs9ICIgwrcgJCgkZS5Qb3JxdWUpIiB9CiAgICAkdAp9CgojIE11bHRpcGxheWVyIGRpc3BvbsOtdmVsIGFxdWk/IERldm9sdmUgJycgc2Ugc2ltLCBzZW7Do28gbyBtb3Rpdm8uCmZ1bmN0aW9uIEdldC1NcEZhbHRhIHsKICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgewogICAgICAgIGlmICgtbm90ICRMLlRlbU5vbWVPbmxpbmUpIHsgcmV0dXJuICdlc3RlIGtpdCDDqSBhbnRpZ28gcGFyYSBvIGxhdW5jaGVyIChlbnRyZSBuYSBmaWxhIGRlIHRlc3RlcyB1bWEgdmV6IHBhcmEgZWxlIHNlIGF0dWFsaXphciknIH0KICAgICAgICBpZiAoJEwuVGVtQWJyaXIpIHsgJGEgPSBHZXQtRXN0YWRvQWdlbnRlOyBpZiAoJGEgLWFuZCAkYS5jbGFzc2UgLWVxICdhYmVydGEnKSB7IHJldHVybiAnbXVsdGlwbGF5ZXIgc8OzIHBhcmEgY29udmlkYWRvcyBwb3IgZW5xdWFudG8nIH0gfQogICAgICAgIHJldHVybiAnJwogICAgfQogICAgaWYgKC1ub3QgJEwuTXBTY3JpcHQpIHsgcmV0dXJuICdvIG11bHRpcGxheWVyIG7Do28gZXN0w6EgY29uZmlndXJhZG8gbmVzdGUgUEMnIH0KICAgICRmID0gQChAKCRMLk1wU2NyaXB0KSArICRMLk1wUHJlY2lzbyB8IFdoZXJlLU9iamVjdCB7IC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJF8pIH0gfCBTZWxlY3QtT2JqZWN0IC1VbmlxdWUpCiAgICBpZiAoJGYpIHsgcmV0dXJuICJmYWx0YW0gYXJxdWl2b3MgZG8gbXVsdGlwbGF5ZXI6ICQoJGYgLWpvaW4gJywgJykiIH0KICAgICcnCn0KCiMgRmlsYSBkZSB0ZXN0ZXMgPSBvIGFnZW50ZSBkbyBraXQgKG8gbWVzbW8gZG8gaW5pY2lhci5jbWQpLiBTw7MgZXhpc3RlIG5vIGxheW91dCBraXQ7IG8gZXN0YWRvIHZlbSBkZQojICJ3b3JrZXIucHMxIC1BZ2VudGUgZXN0YWRvIiAodW1hIGxpbmhhIEpTT04sIHNlbSByZWRlKS4gJGVudjpMQVVOQ0hFUl9FU1RBRE9fRklOR0lETyAoSlNPTikgc8OzIHBhcmEgLVNpbXVsYXIvdGVzdGVzLgpmdW5jdGlvbiBHZXQtRXN0YWRvQWdlbnRlIHsKICAgIGlmICgkZW52OkxBVU5DSEVSX0VTVEFET19GSU5HSURPKSB7IHJldHVybiAoJGVudjpMQVVOQ0hFUl9FU1RBRE9fRklOR0lETyB8IENvbnZlcnRGcm9tLUpzb24pIH0KICAgICMgQ2FkYSBjb25zdWx0YSBhYnJlIHVtIHBvd2Vyc2hlbGwgKH4wLDXigJMxIHMpOiBndWFyZGEgbyByZXN1bHRhZG8gcG9yIDMgcyBwYXJhIGEgamFuZWxhIG7Do28gdHJhdmFyLgogICAgaWYgKCRzY3JpcHQ6RXN0YWRvQ2FjaGUgLWFuZCAoKEdldC1EYXRlKSAtICRzY3JpcHQ6RXN0YWRvQ2FjaGVFbSkuVG90YWxTZWNvbmRzIC1sdCAzKSB7IHJldHVybiAkc2NyaXB0OkVzdGFkb0NhY2hlIH0KICAgICRyID0gJG51bGwKICAgIHRyeSB7CiAgICAgICAgJHNhaWRhID0gJiBwb3dlcnNoZWxsLmV4ZSAtTm9Qcm9maWxlIC1FeGVjdXRpb25Qb2xpY3kgQnlwYXNzIC1GaWxlICRMLldvcmtlciAtQWdlbnRlIGVzdGFkbyAyPiRudWxsCiAgICAgICAgJGogPSBAKCRzYWlkYSkgfCBXaGVyZS1PYmplY3QgeyAiJF8iLlRyaW1TdGFydCgpLlN0YXJ0c1dpdGgoJ3snKSB9IHwgU2VsZWN0LU9iamVjdCAtTGFzdCAxCiAgICAgICAgaWYgKCRqKSB7ICRyID0gJGogfCBDb252ZXJ0RnJvbS1Kc29uIH0KICAgIH0gY2F0Y2gge30KICAgICRzY3JpcHQ6RXN0YWRvQ2FjaGUgPSAkcjsgJHNjcmlwdDpFc3RhZG9DYWNoZUVtID0gR2V0LURhdGUKICAgICRyCn0KCmZ1bmN0aW9uIEdldC1Fc3RhZG9BanVkYSB7CiAgICAjIEFnZW50ZTogZGVzbGlnYWRvIHwgbGlnYWRvIHwgc2FpbmRvICh0ZXJtaW5hIGEgbWVkacOnw6NvIGUgc2FpKSB8IHBhcmFuZG8gKHBhcmFyLWFnb3JhIC8gcGFyYXIuY21kKS4KICAgICMgQWNhbyA9IG8gcXVlIG8gYm90w6NvIHByaW5jaXBhbCBmYXo6IGVudHJhciAoLUFnZW50ZSBsaWdhciksIHNhaXIgKC1BZ2VudGUgZGVzbGlnYXIpLCBjb250aW51YXIgKC1BZ2VudGUgbGlnYXIsIGNhbmNlbGEgYSBzYcOtZGEpLCAnJyAoZXNwZXJhcikuCiAgICAkZSA9IFtvcmRlcmVkXUB7IERpc3Bvbml2ZWwgPSAkZmFsc2U7IFBvcnF1ZSA9ICcnOyBBZ2VudGUgPSAnJzsgQWNhbyA9ICcnOyBQb2RlUGFyYXJBZ29yYSA9ICRmYWxzZTsgTWVkaW5kbyA9ICRmYWxzZTsgSm9nYW5kbyA9ICRmYWxzZTsgQ29uZmlndXJhZG8gPSAkdHJ1ZTsgVGV4dG8gPSAnJzsgRXJybyA9ICcnCiAgICAgICAgICAgICAgICAgICAgIENsYXNzZSA9ICcnOyBOb3ZvID0gJGZhbHNlOyBFc3BlcmEgPSAwOyBQYXN0YXMgPSAkdHJ1ZSB9CiAgICBpZiAoJEwuVGlwbyAtbmUgJ2tpdCcpIHsgJGUuUG9ycXVlID0gJ25lc3RlIFBDIG7Do28gaMOhIG8ga2l0IGRlIHRlc3RlcyBpbnN0YWxhZG8gKGFxdWkgw6kgb25kZSBhcyBtZWRpw6fDtWVzIHPDo28gb3JnYW5pemFkYXMpJzsgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF0kZSB9CiAgICBpZiAoLW5vdCAkTC5UZW1BZ2VudGUpIHsgJGUuUG9ycXVlID0gJ2VzdGUga2l0IMOpIGFudGlnbyBwYXJhIG8gbGF1bmNoZXI7IGFicmEgbyBpbmljaWFyLmNtZCB1bWEgdmV6IHBhcmEgZWxlIHNlIGF0dWFsaXphcic7IHJldHVybiBbcHNjdXN0b21vYmplY3RdJGUgfQogICAgJGEgPSBHZXQtRXN0YWRvQWdlbnRlCiAgICBpZiAoLW5vdCAkYSkgeyAkZS5Qb3JxdWUgPSAnbsOjbyBjb25zZWd1aSBsZXIgbyBlc3RhZG8gZG8ga2l0JzsgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF0kZSB9CiAgICAkZS5EaXNwb25pdmVsID0gJHRydWU7ICRlLkNvbmZpZ3VyYWRvID0gW2Jvb2xdJGEuY29uZmlndXJhZG87ICRlLkpvZ2FuZG8gPSBbYm9vbF0kYS5qb2dhbmRvCiAgICAkZS5BZ2VudGUgPSBbc3RyaW5nXSRhLmFnZW50ZTsgJGUuTWVkaW5kbyA9ICRhLnNpdHVhY2FvIC1lcSAnbWVkaW5kbycKICAgICMgS2l0IDE4IChtb2RvIGFiZXJ0byk6IGNsYXNzZSAnJyA9IGVzdGUgUEMgYWluZGEgbsOjbyBwYXJ0aWNpcGEgKHNlbSB0b2tlbikgLT4gb2ZlcmVjZXIgIlBhcnRpY2lwYXIgc2VtIGNvbnZpdGUiLgogICAgJGUuQ2xhc3NlID0gW3N0cmluZ10kYS5jbGFzc2U7ICRlLk5vdm8gPSAkTC5UZW1BYnJpciAtYW5kICRlLkNsYXNzZSAtZXEgJycKICAgIHRyeSB7ICRlLkVzcGVyYSA9IFtpbnRdJGEuZXNwZXJhIH0gY2F0Y2gge30KICAgICMgS2l0IDE4OiBwYXN0YXMgPSBqb2dvIChjb20gbyBleGUpIGUgdHJhYmFsaG8gb2suIFNlbSBlbGFzLCAiUGFydGljaXBhciIgcGVkZSBhIHBhc3RhIGRvIGpvZ28gYW50ZXMgZG8gYWJyaXIuCiAgICAkZS5QYXN0YXMgPSBpZiAoJG51bGwgLW5lICRhLnBhc3RhcykgeyBbYm9vbF0kYS5wYXN0YXMgfSBlbHNlIHsgJGUuQ29uZmlndXJhZG8gfQogICAgJGUuQWNhbyA9IHN3aXRjaCAoJGUuQWdlbnRlKSB7ICdkZXNsaWdhZG8nIHsgJ2VudHJhcicgfSAnbGlnYWRvJyB7ICdzYWlyJyB9ICdzYWluZG8nIHsgJ2NvbnRpbnVhcicgfSBkZWZhdWx0IHsgJycgfSB9CiAgICAkZS5Qb2RlUGFyYXJBZ29yYSA9ICRlLkFnZW50ZSAtZXEgJ3NhaW5kbycgLW9yICgkZS5BZ2VudGUgLWVxICdsaWdhZG8nIC1hbmQgJGUuTWVkaW5kbykKICAgICRkZXQgPSBbc3RyaW5nXSRhLmRldGFsaGUKICAgICRkZXNkZSA9ICcnOyB0cnkgeyBpZiAoJGEuZGVzZGUpIHsgJGRlc2RlID0gKFtkYXRldGltZV0kYS5kZXNkZSkuVG9TdHJpbmcoJ0hIOm1tJykgfSB9IGNhdGNoIHt9CiAgICAkZS5UZXh0byA9IHN3aXRjaCAoJGUuQWdlbnRlKSB7CiAgICAgICAgJ3BhcmFuZG8nIHsgJ1BhcmFuZG86IGZlY2hhbmRvIG8gam9nbyBlIHNhaW5kbyBkYSBmaWxhLi4uJyB9CiAgICAgICAgJ3NhaW5kbycgIHsgIlNhaW5kbyBkYSBmaWxhIGFvIGZpbSBkYSB0YXJlZmEgYXR1YWwkKGlmICgkZGV0KSB7IjogJGRldCJ9KSIgfQogICAgICAgICdsaWdhZG8nICB7CiAgICAgICAgICAgIHN3aXRjaCAoJGEuc2l0dWFjYW8pIHsKICAgICAgICAgICAgICAgICdtZWRpbmRvJyAgICB7ICJSb2RhbmRvIHRhcmVmYTogJGRldCQoaWYgKCRkZXNkZSkgeyIgKGRlc2RlICRkZXNkZSkifSkiIH0KICAgICAgICAgICAgICAgICdlc3BlcmFuZG8nICB7ICdOYSBmaWxhLCBhZ3VhcmRhbmRvIHRhcmVmYScgfQogICAgICAgICAgICAgICAgJ3BhdXNhZG8nICAgIHsgaWYgKCRlLkpvZ2FuZG8pIHsgJ05hIGZpbGEsIGVtIHBhdXNhIGVucXVhbnRvIHZvY8OqIGpvZ2EnIH0gZWxzZSB7ICJOYSBmaWxhLCBlbSBwYXVzYSQoaWYgKCRkZXQpIHsiOiAkZGV0In0pIiB9IH0KICAgICAgICAgICAgICAgICdwcmVwYXJhbmRvJyB7ICJOYSBmaWxhLCBwcmVwYXJhbmRvJChpZiAoJGRldCkgeyI6ICRkZXQifSkiIH0KICAgICAgICAgICAgICAgICdlbnZpYW5kbycgICB7ICdOYSBmaWxhLCBlbnZpYW5kbyByZXN1bHRhZG9zJyB9CiAgICAgICAgICAgICAgICAnaW5pY2lhbmRvJyAgeyAiRW50cmFuZG8gbmEgZmlsYSQoaWYgKCRkZXQpIHsiOiAkZGV0In0gZWxzZSB7Jy4uLid9KSIgfQogICAgICAgICAgICAgICAgJ2xvdGUnICAgICAgIHsgJ1JvZGFuZG8gdW0gbG90ZSBkZSB0ZXN0ZXMnIH0KICAgICAgICAgICAgICAgICdmaWxhIGRlIGVzcGVyYScgeyAiTmEgbGlzdGEgZGUgZXNwZXJhIHBhcmEgcGFydGljaXBhciQoaWYgKCRlLkVzcGVyYSAtZ3QgMCkgeyI6IHBvc2nDp8OjbyAkKCRlLkVzcGVyYSkifSBlbHNlaWYgKCRkZXQpIHsiOiAkZGV0In0pLiBPIGtpdCB0ZW50YSBkZSBub3ZvIHNvemluaG8gYSBjYWRhIDMwIG1pbnV0b3MuIiB9CiAgICAgICAgICAgICAgICBkZWZhdWx0ICAgICAgeyAiTmEgZmlsYSQoaWYgKCRkZXQpIHsiOiAkZGV0In0pIiB9CiAgICAgICAgICAgIH0KICAgICAgICB9CiAgICAgICAgZGVmYXVsdCAgIHsgJ0ZvcmEgZGEgZmlsYScgfQogICAgfQogICAgaWYgKCRhLmFnZW50ZSAtZXEgJ2Rlc2xpZ2FkbycgLWFuZCAkYS5lcnJvKSB7ICRlLkVycm8gPSBbc3RyaW5nXSRhLmVycm8gfQogICAgW3BzY3VzdG9tb2JqZWN0XSRlCn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBwcmVmZXLDqm5jaWFzCmZ1bmN0aW9uIFJlYWQtUHJlZnMgewogICAgJG8gPSBbb3JkZXJlZF1Ae307IGZvcmVhY2ggKCRrIGluICRQYWRyYW8uS2V5cykgeyAkb1ska10gPSAkUGFkcmFvWyRrXSB9CiAgICB0cnkgewogICAgICAgIGlmIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLlByZWZzKSB7CiAgICAgICAgICAgICRqID0gR2V0LUNvbnRlbnQgLUxpdGVyYWxQYXRoICRMLlByZWZzIC1SYXcgLUVuY29kaW5nIFVURjggfCBDb252ZXJ0RnJvbS1Kc29uCiAgICAgICAgICAgIGZvcmVhY2ggKCRrIGluICRQYWRyYW8uS2V5cykgeyBpZiAoJG51bGwgLW5lICRqLiRrIC1hbmQgIiQoJGouJGspIiAtbmUgJycpIHsgJG9bJGtdID0gW3N0cmluZ10kai4kayB9IH0KICAgICAgICB9CiAgICB9IGNhdGNoIHt9CiAgICAkbwp9CmZ1bmN0aW9uIFNhdmUtUHJlZnMoJG8pIHsgdHJ5IHsgKFtwc2N1c3RvbW9iamVjdF0kbyB8IENvbnZlcnRUby1Kc29uKSB8IFNldC1Db250ZW50IC1MaXRlcmFsUGF0aCAkTC5QcmVmcyAtRW5jb2RpbmcgVVRGOCB9IGNhdGNoIHt9IH0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBvcMOnw7VlcyAtPiBjaGFtYWRhIChtb2RvIGpvZ2FyL211bHRpcGxheWVyIGxvY2FsKQpmdW5jdGlvbiBSZXNvbHZlLU9wY29lcygkZW50cmFkYSkgewogICAgJG8gPSBbb3JkZXJlZF1Ae307IGZvcmVhY2ggKCRrIGluICRQYWRyYW8uS2V5cykgeyAkb1ska10gPSBbc3RyaW5nXSRlbnRyYWRhWyRrXSB9CiAgICAkcyA9IEdldC1TdXBvcnRlOyAkbm90YXMgPSBAKCkKICAgIGlmIChUZXN0LUtpdE9wY29lcykgewogICAgICAgICMgbWVzbWEgdmFsaWRhw6fDo28gZG8gUEMgbG9jYWwsIG1hcyBwZWxhIGxpc3RhIGZlY2hhZGEgcXVlIG8gd29ya2VyIGFjZWl0YTsgdmVyc8OjbyBlICJDaMOjbyIgbsOjbyBleGlzdGVtIG5vIGtpdAogICAgICAgICRrID0gR2V0LU9wY29lc0tpdDsgJG8uQnVpbGQgPSAnam9nYXZlbCc7ICRvLkNoYW8gPSAnMCcKICAgICAgICBpZiAoJG8uQ29uc29sZSAtbm90aW4gQCgkay5hY2VpdGEuY29uc29sZSkpIHsgJG5vdGFzICs9ICJTZXJpZXMgJCgkby5Db25zb2xlKSBuw6NvIGRpc3BvbsOtdmVsIG5lc3RlIFBDOiBTZXJpZXMgJChAKCRrLmFjZWl0YS5jb25zb2xlKVswXSkuIjsgJG8uQ29uc29sZSA9IFtzdHJpbmddQCgkay5hY2VpdGEuY29uc29sZSlbMF0gfQogICAgICAgIGlmICgkby5SVCAtZXEgJzEnIC1hbmQgLW5vdCAkay5hY2VpdGEucnQpIHsgJG5vdGFzICs9ICdSYXkgdHJhY2luZyBuw6NvIGRpc3BvbsOtdmVsIG5lc3RlIFBDOiBkZXNsaWdhZG8uJzsgJG8uUlQgPSAnMCcgfQogICAgICAgIGlmICgkby5VcHNjYWxpbmcgLW5vdGluIEAoJGsuYWNlaXRhLnVwc2NhbGluZykpIHsgJG5vdGFzICs9ICIkKGlmICgkby5VcHNjYWxpbmcgLWluICdxdWFsaXR5JywnYmFsYW5jZWQnLCdwZXJmb3JtYW5jZScpIHsiRExTUyBkZXNsaWdhZG86ICQoJHMuRGxzc1BvcnF1ZSkuIn0gZWxzZSB7J01vZG8gZGUgaW1hZ2VtIG7Do28gZGlzcG9uw612ZWw6IGVzY2FsYSBwcsOzcHJpYS4nfSkiOyAkby5VcHNjYWxpbmcgPSAkKGlmICgncHJvcHJpYScgLWluIEAoJGsuYWNlaXRhLnVwc2NhbGluZykpIHsgJ3Byb3ByaWEnIH0gZWxzZSB7IFtzdHJpbmddQCgkay5hY2VpdGEudXBzY2FsaW5nKVswXSB9KSB9CiAgICAgICAgJGVoRGxzcyA9ICRvLlVwc2NhbGluZyAtaW4gJ3F1YWxpdHknLCAnYmFsYW5jZWQnLCAncGVyZm9ybWFuY2UnCiAgICAgICAgaWYgKCRvLkZHIC1lcSAnMScgLWFuZCAoLW5vdCAkZWhEbHNzIC1vciAtbm90ICRzLkZnKSkgeyBpZiAoJHMuRmcgLWFuZCAtbm90ICRlaERsc3MpIHsgJG5vdGFzICs9ICdHZXJhw6fDo28gZGUgcXVhZHJvcyBzw7MgZnVuY2lvbmEgY29tIERMU1MgbGlnYWRvOiBkZXNsaWdhZGEuJyB9IGVsc2VpZiAoLW5vdCAkcy5GZykgeyAkbm90YXMgKz0gIkdlcmHDp8OjbyBkZSBxdWFkcm9zIGRlc2xpZ2FkYTogJCgkcy5GZ1BvcnF1ZSkuIiB9OyAkby5GRyA9ICcwJyB9CiAgICAgICAgaWYgKCRvLkZHRGVidWcgLWVxICcxJyAtYW5kIC1ub3QgJGsuYWNlaXRhLmZnZGVidWcpIHsgJG8uRkdEZWJ1ZyA9ICcwJyB9CiAgICAgICAgaWYgKCRvLlNvbSAtZXEgJzAnIC1hbmQgJGsuYWNlaXRhLnNvbSAtZXEgJGZhbHNlKSB7ICRvLlNvbSA9ICcxJyB9CiAgICAgICAgaWYgKCRvLk1uayAtZXEgJzEnKSB7ICRtZiA9IEdldC1NbmtGYWx0YTsgaWYgKCRtZikgeyAkbm90YXMgKz0gIk1vdXNlIGUgdGVjbGFkbyBkZXNsaWdhZG86ICRtZi4iOyAkby5NbmsgPSAnMCcgfSB9CiAgICAgICAgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF1AeyBPcGNvZXMgPSAkbzsgTm90YXMgPSAkbm90YXM7IFN1cG9ydGUgPSAkcyB9CiAgICB9CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF1AeyBPcGNvZXMgPSAkbzsgTm90YXMgPSAkbm90YXM7IFN1cG9ydGUgPSAkcyB9IH0KICAgICRlaERsc3MgPSAkby5VcHNjYWxpbmcgLWluICdxdWFsaXR5JywnYmFsYW5jZWQnLCdwZXJmb3JtYW5jZScKICAgIGlmICgkZWhEbHNzIC1hbmQgLW5vdCAkcy5EbHNzKSB7ICRub3RhcyArPSAiRExTUyBkZXNsaWdhZG86ICQoJHMuRGxzc1BvcnF1ZSkuIjsgJG8uVXBzY2FsaW5nID0gJ3Byb3ByaWEnOyAkZWhEbHNzID0gJGZhbHNlIH0KICAgIGlmICgkTC5FeGVVbmljbykgeyAkby5CdWlsZCA9ICdqb2dhdmVsJyB9ICAgIyB1bSBleGUgc8OzOiBhcyBvcMOnw7VlcyB2aXJhbSBzw7MgdmFyacOhdmVpcwogICAgZWxzZSB7CiAgICAgICAgaWYgKCRlaERsc3MpIHsgJG8uQnVpbGQgPSAnZGxzcycgfQogICAgICAgIGlmICgkby5CdWlsZCAtZXEgJ2Rsc3MnIC1hbmQgLW5vdCAkc2NyaXB0OkRsc3MpIHsgJG5vdGFzICs9ICdWZXJzw6NvIGNvbSBETFNTIG7Do28gZW5jb250cmFkYTogdXNhbmRvIGEgam9nw6F2ZWwuJzsgJG8uQnVpbGQgPSAnam9nYXZlbCcgfQogICAgfQogICAgaWYgKCRvLkZHIC1lcSAnMScgLWFuZCAtbm90ICRlaERsc3MpIHsgaWYgKCRzLkRsc3MpIHsgJG5vdGFzICs9ICdHZXJhw6fDo28gZGUgcXVhZHJvcyBzw7MgZnVuY2lvbmEgY29tIERMU1MgbGlnYWRvOiBkZXNsaWdhZGEuJyB9OyAkby5GRyA9ICcwJyB9CiAgICBpZiAoJG8uRkcgLWVxICcxJyAtYW5kIC1ub3QgJHMuRmcpIHsgJG5vdGFzICs9ICJHZXJhw6fDo28gZGUgcXVhZHJvcyBkZXNsaWdhZGE6ICQoJHMuRmdQb3JxdWUpLiI7ICRvLkZHID0gJzAnIH0KICAgIGlmICgkby5DaGFvIC1lcSAnMScgLWFuZCAoJG8uQnVpbGQgLW5lICdkbHNzJyAtb3IgJEwuRXhlVW5pY28pKSB7ICRvLkNoYW8gPSAnMCcgfSAgICMgY29tIGV4ZSDDum5pY28gbyB0ZXRvIGRvIHJlbWFwIMOpIHBhZHLDo28gZGEgcmVjZWl0YQogICAgaWYgKCRvLkNoYW8gLWVxICcxJykgeyAkbm90YXMgKz0gJ0Now6NvIGFsdGVybmF0aXZvIMOpIEVYUEVSSU1FTlRBTDogcmlzY28gbWVkaWRvIGRlIHBlcmRlciBhIHBsYWNhIG5hIGVudHJhZGEgZG8gbXVuZG8gZSBkZWNhbHF1ZXMgcGlzY2FuZG8uJyB9CiAgICBpZiAoJG8uTW5rIC1lcSAnMScpIHsgJG1mID0gR2V0LU1ua0ZhbHRhOyBpZiAoJG1mKSB7ICRub3RhcyArPSAiTW91c2UgZSB0ZWNsYWRvIGRlc2xpZ2FkbzogJG1mLiI7ICRvLk1uayA9ICcwJyB9IH0KICAgIFtwc2N1c3RvbW9iamVjdF1AeyBPcGNvZXMgPSAkbzsgTm90YXMgPSAkbm90YXM7IFN1cG9ydGUgPSAkcyB9Cn0KCmZ1bmN0aW9uIEdldC1DaGFtYWRhKCRvKSB7CiAgICAjIFJlY2VpdGEgZGEgejMyIChpZ3VhbCBlbSBqb2dhci16MzIvZDIvZDQpLCBzZW0gYXMgY2hhdmVzIGRlIHVwc2NhbGluZywgcXVlIGRlcGVuZGVtIGRhIGVzY29saGEuCiAgICAkeiA9IEB7IFZJQ1RPUllfQ0FDSEVfRElSPSRMLkNhY2hlRGlyOyBWSUNUT1JZX0RBVEFfRElSPSRMLkRhdGFEaXIKICAgICAgICAgICAgVklDVE9SWV9URVhUVVJFX05PX1dBSVQ9JzAnOyBWSUNUT1JZX1JFTEFZPScyJzsgVklDVE9SWV9XSURFX0JBQ0s9JzEnOyBWSUNUT1JZX0NBUkRfUkVIQVNIX1JVTlM9JzEnOyBWSUNUT1JZX0pPSU5fQ09QSUVTPScxJwogICAgICAgICAgICBWSUNUT1JZX0lORElSRUNUX1dJTkRPVz0nMSc7IFZJQ1RPUllfUkVMQVlfQ09QWT0nMSc7IFZJQ1RPUllfQ0FSRF9TVEVQUz0nMSc7IFZJQ1RPUllfSU5ESVJFQ1RfQkFUQ0g9JzInOyBWSUNUT1JZX01BUF9USFJFQURTPScxJwogICAgICAgICAgICBWSUNUT1JZX1RJVExFX1BSSU9SSVRJRVM9JzAnOyBWSUNUT1JZX0NBUkRfQVdBS0U9JzEnOyBWSUNUT1JZX1NIT1dfQUZURVI9JzEnOyBWSUNUT1JZX0FNQklFTlQ9JzAuOCc7IFZJQ1RPUllfRDNEMTJfRFJFRD0nbGlnaHQnCiAgICAgICAgICAgIFZJQ1RPUllfU0tJUF9QSVBFTElORVM9J3J0X29mZic7IFZJQ1RPUllfVEhJTj0nMSc7IFZJQ1RPUllfSk9JTl9QQVJUUz0nOCc7IFZJQ1RPUllfVVBMT0FEX0FIRUFEPScxJzsgVklDVE9SWV9QSVBFTElORV9XQUlUX01TPScxMDAwMCcKICAgICAgICAgICAgVklDVE9SWV9EWU5BTUlDX1NMT1RTPSc1MjQyODgnOyBWSUNUT1JZX0JWSF9NSVNTPScxJwogICAgICAgICAgICBWSUNUT1JZX0NBUkRfQlVGRkVSU19NSU5fS0I9JzY0JzsgVklDVE9SWV9DQVJEX0JVRkZFUlNfTUI9JzE1MzYnOyBWSUNUT1JZX0NPTVBPU0U9JzEnOyBWSUNUT1JZX1ZJRVdfQllURVM9JzAnCiAgICAgICAgICAgIFZJQ1RPUllfRUFSTFlfVEFCTEVTPScxNic7IFZJQ1RPUllfU1VCTUlUX0ZSQU1FUz0nMic7IFZJQ1RPUllfUElQRUxJTkVfQk9PSz0nMSc7IFZJQ1RPUllfRklMTF9GT1JXQVJEPScxJzsgVklDVE9SWV9DQVJEX1NURVBTX0xFQVJOPScwJzsgVklDVE9SWV9QTEFDRURfT1JERVI9JzEnOyBWSUNUT1JZX1BPUlRfREVTQ1JJUFRPUlM9JzEnOyBWSUNUT1JZX1BPUlRfR1VBUkQ9JzEnOyBWSUNUT1JZX1BPUlRfSk9VUk5BTD0nMSc7IFZJQ1RPUllfQkFLRV9TT1VSQ0VTPScxJzsgVklDVE9SWV9TS0lQX1dDX0JBQ0s9JzEnOyBWSUNUT1JZX0FNQklFTlRfU1BFQ1VMQVI9JzAuNScgfQogICAgc3dpdGNoICgkby5VcHNjYWxpbmcpIHsKICAgICAgICAncHJvcHJpYScgeyAkei5WSUNUT1JZX09XTl9VUFNDQUxFUiA9ICcxJzsgJHouVklDVE9SWV9SRU5ERVJfU0NBTEUgPSAnMC42NjY3JyB9ICAgIyB6MzIgLyBkKiAtU2VtRGxzcwogICAgICAgICdjaGVpYScgICB7ICR6LlZJQ1RPUllfT1dOX1VQU0NBTEVSID0gJzEnIH0gICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAjIHozMiAtUmVzb2x1Y2FvQ2hlaWEKICAgICAgICBkZWZhdWx0ICAgeyAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIyBkKiAtTW9kbyA8eD4gWy1HZXJhclF1YWRyb3NdCiAgICAgICAgICAgICR6LlZJQ1RPUllfU1RSRUFNTElORV9ESVIgPSAkTC5TdHJlYW1saW5lOyAkei5WSUNUT1JZX0RMU1MgPSAkby5VcHNjYWxpbmcKICAgICAgICAgICAgaWYgKCRvLkZHIC1lcSAnMScpIHsKICAgICAgICAgICAgICAgICR6LlZJQ1RPUllfRlJBTUVHRU4gPSAnMScKICAgICAgICAgICAgICAgIGlmIChUZXN0LUV4ZUZzcikgeyAkei5WSUNUT1JZX0ZTUl9GUkFNRUdFTiA9ICcxJzsgJHouVklDVE9SWV9GSURFTElUWUZYX0RJUiA9ICRMLkZpZGVsaXR5RlggfQogICAgICAgICAgICAgICAgaWYgKCRvLkZHRGVidWcgLWVxICcwJykgeyAkei5WSUNUT1JZX0ZHX0RFQlVHID0gJzAnIH0gICAjIGxpZ2FkbyBzb3ppbmhvIG5hcyBidWlsZHMgZGlhZwogICAgICAgICAgICB9CiAgICAgICAgfQogICAgfQogICAgaWYgKCRMLkV4ZVVuaWNvKSB7IGZvcmVhY2ggKCRrIGluICRMLlVuaWNvVmFycy5LZXlzKSB7ICR6WyRrXSA9ICRMLlVuaWNvVmFyc1ska10gfSB9ICAgIyBvIHF1ZSBhIHJlY2VpdGEgZG8gZXhlIMO6bmljbyBzb21hIMOgIGRhIHozMgogICAgaWYgKCRvLlJUIC1lcSAnMScpICAgeyAkei5WSUNUT1JZX1NLSVBfUElQRUxJTkVTID0gJ25vbmUnIH0gICAjIHNlbSBvIGNvcnRlIGRvcyBzaGFkZXJzIGRlIHJheSB0cmFjaW5nCiAgICBpZiAoJG8uQ2hhbyAtZXEgJzEnKSB7ICR6LlZJQ1RPUllfUkVNQVBfU1lOQyA9ICcwJyB9ICAgICAgICAgICMgZCogLVNlbVJlbWFwU3luYwogICAgaWYgKCRvLk1uayAtZXEgJzEnKSAgeyAkei5WSUNUT1JZX01OS19CSU5ESU5HUyA9ICRMLk1ua0luaSB9ICAgIyBqb2dhci1tbms6IHRlY2xhcyBkbyBhcnF1aXZvOyBjdXJzb3IgcHJlc28sIEFsdC1UYWIgc29sdGEKICAgIGlmICgkTC5FeGVVbmljbykgeyAkZXhlID0gJEwuRXhlVW5pY287ICRuYiA9ICRMLk5vbWVVbmljbyB9CiAgICBlbHNlaWYgKCRvLkJ1aWxkIC1lcSAnZGxzcycpIHsgJGV4ZSA9ICRzY3JpcHQ6RGxzcy5FeGU7ICRuYiA9ICRzY3JpcHQ6RGxzcy5Ob21lIH0KICAgIGVsc2UgeyAkZXhlID0gJEwuRXhlSm9nYXZlbDsgJG5iID0gJEwuTm9tZUpvZ2F2ZWwgfQogICAgW3BzY3VzdG9tb2JqZWN0XUB7CiAgICAgICAgRXhlID0gJGV4ZTsgQnVpbGQgPSAkbmIKICAgICAgICBDb25zb2xlID0gJChpZiAoJG8uQ29uc29sZSAtZXEgJ1gnKSB7ICdzZXJpZXMteCcgfSBlbHNlIHsgJ3Nlcmllcy1zJyB9KTsgQ29tU29tID0gKCRvLlNvbSAtZXEgJzEnKTsgRXh0cmEgPSAkegogICAgfQp9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gcHJlcGFyYXIgbyBqb2dvIChQQyBsb2NhbDsgbm8ga2l0IHNlcsOhIG8gLVByZXBhcmFySm9nbyBkbyB3b3JrZXIpCiMgMSkgInZpY3Rvcnkgc2hhZGVycyA8am9nbz4iOiB0cmFkdXogdG9kb3Mgb3Mgc2hhZGVycyBwYXJhIG8gY2FjaGUgKHVucyAyIG1pbjsgdW1hIHZleiBwb3IgdmVyc8OjbyBkbyB0cmFkdXRvcikuCiMgMikgInZpY3Rvcnkgd2FybSAtLXVzZWQiOiBjcmlhIG9zIHBpcGVsaW5lcyBxdWUgcGFydGlkYXMgYW50ZXJpb3JlcyB1c2FyYW0g4oCUIHPDsyBxdWFuZG8gbyBjYWNoZSB0ZW0gaGlzdMOzcmljbwojICAgIChwaXBlbGluZXNca25vd24tcGlwZWxpbmVzLmJpbikuIE5hZGEgZGUgbGlzdGEgZGlzdHJpYnXDrWRhOiBwcsOpLXBvcHVsYXIgYSBwYXJ0aXIgZGUgbGlzdGEgcGlvcm91IG8gcGlvciBxdWFkcm8uCiMgUGF1c2FyID0gZW5jZXJyYXIgbyBwcm9jZXNzbyAoZSBvcyBmaWxob3MpOyBjb250aW51YXIgPSByb2RhciBkZSBub3ZvOiBvIGNhY2hlIGUgbyB3YXJtLWRvbmUudHh0IHB1bGFtIG8gcXVlIGrDoSBmb2kgZmVpdG8uCiMgQSBtYXJjYSAicHJlcGFyYWRvIiDDqSBwb3IgU0hBLTI1NiBkbyBleGUsIGVtIHByZXBhcmFkby5qc29uIGFvIGxhZG8gZG8gbGF1bmNoZXI6IGV4ZSBub3ZvID0+IHByZXBhcmFyIGRlIG5vdm8uCiRBcnFQcmVwYXJhZG8gPSBKb2luLVBhdGggJFBhc3RhICdwcmVwYXJhZG8uanNvbicKZnVuY3Rpb24gR2V0LVNoYUV4ZShbc3RyaW5nXSRleGUpIHsKICAgIGlmICgtbm90ICRleGUgLW9yIC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJGV4ZSkpIHsgcmV0dXJuICcnIH0KICAgICRpID0gR2V0LUl0ZW0gLUxpdGVyYWxQYXRoICRleGU7ICRrID0gIiRleGV8JCgkaS5MZW5ndGgpfCQoJGkuTGFzdFdyaXRlVGltZVV0Yy5UaWNrcykiCiAgICBpZiAoLW5vdCAkc2NyaXB0OlNoYUNhY2hlKSB7ICRzY3JpcHQ6U2hhQ2FjaGUgPSBAe30gfQogICAgaWYgKC1ub3QgJHNjcmlwdDpTaGFDYWNoZS5Db250YWluc0tleSgkaykpIHsgJHNjcmlwdDpTaGFDYWNoZVska10gPSAoR2V0LUZpbGVIYXNoIC1MaXRlcmFsUGF0aCAkZXhlIC1BbGdvcml0aG0gU0hBMjU2KS5IYXNoLlRvTG93ZXIoKSB9CiAgICAkc2NyaXB0OlNoYUNhY2hlWyRrXQp9CmZ1bmN0aW9uIFJlYWQtUHJlcGFyYWRvIHsKICAgIHRyeSB7IGlmIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRBcnFQcmVwYXJhZG8pIHsgJHAgPSBHZXQtQ29udGVudCAtTGl0ZXJhbFBhdGggJEFycVByZXBhcmFkbyAtUmF3IC1FbmNvZGluZyBVVEY4IHwgQ29udmVydEZyb20tSnNvbjsgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF1AeyBmZWl0b3MgPSBAKCRwLmZlaXRvcyB8IFdoZXJlLU9iamVjdCB7ICRfIH0pOyByZWN1c2FkbyA9IEAoJHAucmVjdXNhZG8gfCBXaGVyZS1PYmplY3QgeyAkXyB9KSB9IH0gfSBjYXRjaCB7fQogICAgW3BzY3VzdG9tb2JqZWN0XUB7IGZlaXRvcyA9IEAoKTsgcmVjdXNhZG8gPSBAKCkgfQp9CmZ1bmN0aW9uIFNhdmUtUHJlcGFyYWRvKCRwKSB7IHRyeSB7IChbcHNjdXN0b21vYmplY3RdQHsgZmVpdG9zID0gQCgkcC5mZWl0b3MpOyByZWN1c2FkbyA9IEAoJHAucmVjdXNhZG8pIH0gfCBDb252ZXJ0VG8tSnNvbiAtRGVwdGggNSkgfCBTZXQtQ29udGVudCAtTGl0ZXJhbFBhdGggJEFycVByZXBhcmFkbyAtRW5jb2RpbmcgVVRGOCB9IGNhdGNoIHt9IH0KIyBLaXQgMjA6ICJ3b3JrZXIucHMxIC1QcmVwYXJhckpvZ28gZXN0YWRvIiAodW1hIGxpbmhhIEpTT04sIHNlbSByZWRlKS4gJGVudjpMQVVOQ0hFUl9QUkVQQVJPX0ZJTkdJRE8gKEpTT04pIHPDsyBwYXJhIHRlc3Rlcy4KZnVuY3Rpb24gR2V0LUVzdGFkb1ByZXBhcm9LaXQoW3N3aXRjaF0kQWdvcmEpIHsKICAgIGlmICgkZW52OkxBVU5DSEVSX1BSRVBBUk9fRklOR0lETykgeyByZXR1cm4gKCRlbnY6TEFVTkNIRVJfUFJFUEFST19GSU5HSURPIHwgQ29udmVydEZyb20tSnNvbikgfQogICAgaWYgKC1ub3QgJEFnb3JhIC1hbmQgJHNjcmlwdDpQcmVwS2l0Q2FjaGUgLWFuZCAoKEdldC1EYXRlKSAtICRzY3JpcHQ6UHJlcEtpdEVtKS5Ub3RhbFNlY29uZHMgLWx0IDIpIHsgcmV0dXJuICRzY3JpcHQ6UHJlcEtpdENhY2hlIH0KICAgICRyID0gJG51bGwKICAgIHRyeSB7ICRzID0gJiBwb3dlcnNoZWxsLmV4ZSAtTm9Qcm9maWxlIC1FeGVjdXRpb25Qb2xpY3kgQnlwYXNzIC1GaWxlICRMLldvcmtlciAtUHJlcGFyYXJKb2dvIGVzdGFkbyAyPiRudWxsCiAgICAgICAgICAkaiA9IEAoJHMpIHwgV2hlcmUtT2JqZWN0IHsgIiRfIi5UcmltU3RhcnQoKS5TdGFydHNXaXRoKCd7JykgfSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMTsgaWYgKCRqKSB7ICRyID0gJGogfCBDb252ZXJ0RnJvbS1Kc29uIH0gfSBjYXRjaCB7fQogICAgJHNjcmlwdDpQcmVwS2l0Q2FjaGUgPSAkcjsgJHNjcmlwdDpQcmVwS2l0RW0gPSBHZXQtRGF0ZTsgJHIKfQojIEVzdGFkbyBkbyBwcmVwYXJvIHBhcmEgdW0gZXhlOiBGZWl0byAocmVnaXN0cm8pIHwgTXVkb3UgKGEgbWVzbWEgdmVyc8OjbyBkZSBub21lIGrDoSBmb2kgcHJlcGFyYWRhIGNvbSBvdXRybyBleGUpIHwgSGlzdG9yaWNvLgojIE5vIGtpdCwgbyBleGUsIG8gY2FjaGUgZSBhcyBldGFwYXMgc8OjbyBkbyB3b3JrZXI6IHR1ZG8gdmVtIGRvIC1QcmVwYXJhckpvZ28gZXN0YWRvIChLaXQgPSBvIEpTT04pLgpmdW5jdGlvbiBHZXQtUHJlcGFybyhbc3RyaW5nXSRleGUsIFtzdHJpbmddJG5vbWUsIFtzd2l0Y2hdJEFnb3JhKSB7CiAgICAkZSA9IFtvcmRlcmVkXUB7IEV4ZSA9ICRleGU7IE5vbWUgPSAkbm9tZTsgU2hhID0gJyc7IEZlaXRvID0gJG51bGw7IE11ZG91ID0gJGZhbHNlOyBIaXN0b3JpY28gPSAkZmFsc2U7IFRvdGFsU2hhZGVycyA9IDI1ODAwOyBQb2RlID0gJHRydWU7IFBvcnF1ZSA9ICcnOyBSZWN1c2FkbyA9ICRmYWxzZTsgS2l0ID0gJG51bGwgfQogICAgaWYgKCRMLlRpcG8gLW5lICdsb2NhbCcpIHsKICAgICAgICBpZiAoLW5vdCAkTC5UZW1QcmVwYXJhcikgeyAkZS5Qb2RlID0gJGZhbHNlOyAkZS5Qb3JxdWUgPSAnZXN0ZSBraXQgYWluZGEgbsOjbyBwcmVwYXJhIG8gam9nbyBwZWxvIGxhdW5jaGVyIChjaGVnYSBubyBraXQgMjApJzsgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF0kZSB9CiAgICAgICAgJGsgPSBHZXQtRXN0YWRvUHJlcGFyb0tpdCAtQWdvcmE6JEFnb3JhCiAgICAgICAgaWYgKC1ub3QgJGspIHsgJGUuUG9kZSA9ICRmYWxzZTsgJGUuUG9ycXVlID0gJ27Do28gY29uc2VndWkgbGVyIG8gZXN0YWRvIGRvIHByZXBhcm8gbm8ga2l0JzsgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF0kZSB9CiAgICAgICAgJGUuS2l0ID0gJGs7ICRlLlBvZGUgPSBbYm9vbF0kay5kaXNwb25pdmVsOyAkZS5Qb3JxdWUgPSBbc3RyaW5nXSRrLnBvcnF1ZTsgJGUuTm9tZSA9IFtzdHJpbmddJGsubm9tZTsgJGUuU2hhID0gW3N0cmluZ10kay5leGVfc2hhCiAgICAgICAgaWYgKCRrLnByZXBhcmFkbykgeyAkZS5GZWl0byA9IFtwc2N1c3RvbW9iamVjdF1AeyBxdWFuZG8gPSBbc3RyaW5nXSRrLnF1YW5kbyB9IH0KICAgICAgICAkZS5NdWRvdSA9IFtib29sXSRrLm11ZG91OyAkZS5IaXN0b3JpY28gPSBbYm9vbF0kay5oaXN0b3JpY287ICRlLlJlY3VzYWRvID0gJHRydWUgICAjIG5vIGtpdCBuw6NvIHBlcmd1bnRhOiBvIC1Kb2dhciBqw6EgcHLDqS1jYXJyZWdhCiAgICAgICAgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF0kZQogICAgfQogICAgJGUuU2hhID0gR2V0LVNoYUV4ZSAkZXhlCiAgICBpZiAoLW5vdCAkZS5TaGEpIHsgJGUuUG9kZSA9ICRmYWxzZTsgJGUuUG9ycXVlID0gIm7Do28gYWNoZWkgbyBqb2dvIGVtICRleGUiIH0KICAgIGVsc2VpZiAoLW5vdCAkTC5HYW1lRGlyIC1vciAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLkdhbWVEaXIpKSB7ICRlLlBvZGUgPSAkZmFsc2U7ICRlLlBvcnF1ZSA9ICdmYWx0YSBhIHBhc3RhIGRvIGpvZ28gKEdhbWVEaXIgbm8gbGF1bmNoZXIubG9jYWwuanNvbiknIH0KICAgICRwID0gUmVhZC1QcmVwYXJhZG8KICAgICRlLkZlaXRvID0gJHAuZmVpdG9zIHwgV2hlcmUtT2JqZWN0IHsgJF8uc2hhIC1lcSAkZS5TaGEgLWFuZCAkXy5jYWNoZSAtZXEgJEwuQ2FjaGVEaXIgfSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMQogICAgJGUuTXVkb3UgPSAoLW5vdCAkZS5GZWl0bykgLWFuZCBbYm9vbF0oJHAuZmVpdG9zIHwgV2hlcmUtT2JqZWN0IHsgJF8ubm9tZSAtZXEgJG5vbWUgLWFuZCAkXy5jYWNoZSAtZXEgJEwuQ2FjaGVEaXIgfSkKICAgICR0ID0gJHAuZmVpdG9zIHwgV2hlcmUtT2JqZWN0IHsgW2ludF0kXy5zaGFkZXJzIC1ndCAwIH0gfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDE7IGlmICgkdCkgeyAkZS5Ub3RhbFNoYWRlcnMgPSBbaW50XSR0LnNoYWRlcnMgfQogICAgJGUuSGlzdG9yaWNvID0gVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAoSm9pbi1QYXRoICRMLkNhY2hlRGlyICdwaXBlbGluZXNca25vd24tcGlwZWxpbmVzLmJpbicpCiAgICAkZS5SZWN1c2FkbyA9ICRlLlNoYSAtYW5kIChAKCRwLnJlY3VzYWRvKSAtY29udGFpbnMgJGUuU2hhKQogICAgW3BzY3VzdG9tb2JqZWN0XSRlCn0KZnVuY3Rpb24gR2V0LVRleHRvUHJlcGFybygkZSkgewogICAgaWYgKC1ub3QgJGUuUG9kZSkgeyByZXR1cm4gIlByZXBhcmFyIG8gam9nbzogaW5kaXNwb27DrXZlbCAoJCgkZS5Qb3JxdWUpKS4iIH0KICAgIGlmICgkZS5LaXQgLWFuZCAkZS5LaXQucm9kYW5kbykgeyByZXR1cm4gIlByZXBhcmFuZG8gbyBqb2dvICgkKCRlLk5vbWUpKTogJChpZiAoJGUuS2l0LmV0YXBhIC1lcSAnd2FybScpIHsnYXF1ZWNlbmRvIHBpcGVsaW5lcyd9IGVsc2Ugeyd0cmFkdXppbmRvIHNoYWRlcnMnfSkgJCgkZS5LaXQuZmVpdG9zKSBkZSAkKCRlLktpdC50b3RhbCkuIiB9CiAgICBpZiAoJGUuRmVpdG8pIHsgJHEgPSAnJzsgdHJ5IHsgaWYgKCRlLkZlaXRvLnF1YW5kbykgeyAkcSA9ICIgZW0gJCgoW2RhdGV0aW1lXSRlLkZlaXRvLnF1YW5kbykuVG9TdHJpbmcoJ2RkL01NIEhIOm1tJykpIiB9IH0gY2F0Y2gge307IHJldHVybiAiSm9nbyBwcmVwYXJhZG8gcGFyYSBlc3RhIHZlcnPDo28gKCQoJGUuTm9tZSkpJHEuIiB9CiAgICBpZiAoJGUuTXVkb3UpIHsgcmV0dXJuICJBIHZlcnPDo28gZG8gam9nbyAoJCgkZS5Ob21lKSkgbXVkb3UgZGVzZGUgYSDDumx0aW1hIHByZXBhcmHDp8OjbzogcHJlcGFyZSBkZSBub3ZvIHBhcmEgZXZpdGFyIHRyYXZhZGFzLiIgfQogICAgIkpvZ28gbsOjbyBwcmVwYXJhZG8gKCQoJGUuTm9tZSkpOiBhIHByaW1laXJhIHBhcnRpZGEgcG9kZSB0cmF2YXIgZW5xdWFudG8gY29tcGlsYS4gUHJlcGFyZSBhbnRlcyAodW5zIG1pbnV0b3MpLiIKfQpmdW5jdGlvbiBBZGQtUHJlcGFyYWRvKCRlLCAkcmVzKSB7CiAgICAkcCA9IFJlYWQtUHJlcGFyYWRvCiAgICAkcC5mZWl0b3MgPSBAKCRwLmZlaXRvcyB8IFdoZXJlLU9iamVjdCB7IC1ub3QgKCRfLnNoYSAtZXEgJGUuU2hhIC1hbmQgJF8uY2FjaGUgLWVxICRMLkNhY2hlRGlyKSB9KQogICAgJHAuZmVpdG9zICs9IFtwc2N1c3RvbW9iamVjdF1AeyBzaGEgPSAkZS5TaGE7IGV4ZSA9ICRlLkV4ZTsgbm9tZSA9ICRlLk5vbWU7IGNhY2hlID0gJEwuQ2FjaGVEaXI7IHF1YW5kbyA9IChHZXQtRGF0ZSAtRm9ybWF0IHMpCiAgICAgICAgc2hhZGVycyA9IFtpbnRdJHJlcy5zaGFkZXJzLkZlaXRvczsgc2hhZGVyc19zID0gW2ludF0kcmVzLnNoYWRlcnMuU2VnOyB3YXJtID0gJChpZiAoJHJlcy53YXJtKSB7IFtpbnRdJHJlcy53YXJtLkZlaXRvcyB9IGVsc2UgeyAwIH0pOyB3YXJtX3MgPSAkKGlmICgkcmVzLndhcm0pIHsgW2ludF0kcmVzLndhcm0uU2VnIH0gZWxzZSB7IDAgfSkgfQogICAgJHAuZmVpdG9zID0gQCgkcC5mZWl0b3MgfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDMwKTsgU2F2ZS1QcmVwYXJhZG8gJHAKfQpmdW5jdGlvbiBBZGQtUmVjdXNhZG8oJGUpIHsgaWYgKC1ub3QgJGUuU2hhKSB7IHJldHVybiB9OyAkcCA9IFJlYWQtUHJlcGFyYWRvOyBpZiAoQCgkcC5yZWN1c2FkbykgLW5vdGNvbnRhaW5zICRlLlNoYSkgeyAkcC5yZWN1c2FkbyA9IEAoQCgkcC5yZWN1c2FkbykgKyAkZS5TaGEgfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDMwKTsgU2F2ZS1QcmVwYXJhZG8gJHAgfSB9CmZ1bmN0aW9uIEdldC1QbGFub1ByZXBhcm8oJGUpIHsgaWYgKCRlLkhpc3RvcmljbykgeyBAKCdzaGFkZXJzJywgJ3dhcm0nKSB9IGVsc2UgeyBAKCdzaGFkZXJzJykgfSB9CmZ1bmN0aW9uIEdldC1BcmdzRXRhcGEoW3N0cmluZ10kZXRhcGEpIHsKICAgIGlmICgkZXRhcGEgLWVxICdzaGFkZXJzJykgeyByZXR1cm4gQCgnc2hhZGVycycsICJgIiQoJEwuR2FtZURpcilgIiIpIH0KICAgICRhID0gQCgnd2FybScsICctLXVzZWQnKTsgaWYgKCRMaW1pdGVXYXJtIC1ndCAwKSB7ICRhICs9IEAoJy0tbGltaXQnLCAiJExpbWl0ZVdhcm0iKSB9OyAkYQp9CiMgQW1iaWVudGUgbGltcG86IHPDsyBWSUNUT1JZX0NBQ0hFX0RJUiBlIFZJQ1RPUllfR0FNRV9ESVIsIG5hZGEgaGVyZGFkby4gUHJpb3JpZGFkZSBhYmFpeG8gZG8gbm9ybWFsIChvcyBmaWxob3MgaGVyZGFtKS4KZnVuY3Rpb24gU3RhcnQtRXRhcGEoJGUsIFtzdHJpbmddJGV0YXBhKSB7CiAgICAkYmFzZSA9IEpvaW4tUGF0aCAkZW52OlRFTVAgImxhdW5jaGVyLXByZXBhcm8tJGV0YXBhIjsgUmVtb3ZlLUl0ZW0gIiRiYXNlLm91dCIsICIkYmFzZS5lcnIiIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICBHZXQtQ2hpbGRJdGVtIGVudjpWSUNUT1JZXyogLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfCBGb3JFYWNoLU9iamVjdCB7IFJlbW92ZS1JdGVtICJlbnY6JCgkXy5OYW1lKSIgfQogICAgJGVudjpWSUNUT1JZX0NBQ0hFX0RJUiA9ICRMLkNhY2hlRGlyOyAkZW52OlZJQ1RPUllfR0FNRV9ESVIgPSAkTC5HYW1lRGlyCiAgICB0cnkgeyAkcCA9IFN0YXJ0LVByb2Nlc3MgLUZpbGVQYXRoICRlLkV4ZSAtQXJndW1lbnRMaXN0IChHZXQtQXJnc0V0YXBhICRldGFwYSkgLVdvcmtpbmdEaXJlY3RvcnkgKFNwbGl0LVBhdGggJGUuRXhlIC1QYXJlbnQpIC1XaW5kb3dTdHlsZSBIaWRkZW4gLVJlZGlyZWN0U3RhbmRhcmRPdXRwdXQgIiRiYXNlLm91dCIgLVJlZGlyZWN0U3RhbmRhcmRFcnJvciAiJGJhc2UuZXJyIiAtUGFzc1RocnUgLUVycm9yQWN0aW9uIFN0b3AgfQogICAgZmluYWxseSB7IFJlbW92ZS1JdGVtIGVudjpWSUNUT1JZX0NBQ0hFX0RJUiwgZW52OlZJQ1RPUllfR0FNRV9ESVIgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfQogICAgdHJ5IHsgW3ZvaWRdJHAuSGFuZGxlIH0gY2F0Y2gge30KICAgIHRyeSB7ICRwLlByaW9yaXR5Q2xhc3MgPSAnQmVsb3dOb3JtYWwnIH0gY2F0Y2gge30KICAgIFtwc2N1c3RvbW9iamVjdF1AeyBFdGFwYSA9ICRldGFwYTsgUHJvYyA9ICRwOyBPdXQgPSAiJGJhc2Uub3V0IjsgRXJyID0gIiRiYXNlLmVyciI7IEluaWNpbyA9IChHZXQtRGF0ZSk7IFQxID0gJG51bGw7IE4xID0gMCB9Cn0KZnVuY3Rpb24gUmVhZC1FdGFwYSgkaiwgJGUpIHsKICAgICR0eHQgPSAnJwogICAgZm9yZWFjaCAoJGYgaW4gJGouT3V0LCAkai5FcnIpIHsgdHJ5IHsgJGZzID0gW0lPLkZpbGVdOjpPcGVuKCRmLCAnT3BlbicsICdSZWFkJywgJ1JlYWRXcml0ZScpOyB0cnkgeyAkdHh0ICs9IChOZXctT2JqZWN0IElPLlN0cmVhbVJlYWRlcigkZnMpKS5SZWFkVG9FbmQoKSArICJgbiIgfSBmaW5hbGx5IHsgJGZzLkRpc3Bvc2UoKSB9IH0gY2F0Y2gge30gfQogICAgJHIgPSBbb3JkZXJlZF1AeyBFdGFwYSA9ICRqLkV0YXBhOyBGZWl0b3MgPSAwOyBUb3RhbCA9IDA7IFNlZyA9IFtpbnRdKChHZXQtRGF0ZSkgLSAkai5JbmljaW8pLlRvdGFsU2Vjb25kczsgRmltID0gJGouUHJvYy5IYXNFeGl0ZWQ7IENvZGlnbyA9ICRudWxsOyBSZXN1bW8gPSAnJzsgTmFkYSA9ICRmYWxzZTsgVWx0aW1hID0gJycgfQogICAgaWYgKCRqLkV0YXBhIC1lcSAnc2hhZGVycycpIHsKICAgICAgICAkci5Ub3RhbCA9ICRlLlRvdGFsU2hhZGVycwogICAgICAgICRtID0gW3JlZ2V4XTo6TWF0Y2hlcygkdHh0LCAnKFxkKykgc2hhZGVycyBpbiB0aGUgY2FjaGUoLCAoXGQrKSBkbyBub3QgdHJhbnNsYXRlKT8sIChcZCspIHMnKQogICAgICAgIGlmICgkbS5Db3VudCkgeyAkdSA9ICRtWyRtLkNvdW50IC0gMV07ICRyLkZlaXRvcyA9IFtpbnRdJHUuR3JvdXBzWzFdLlZhbHVlCiAgICAgICAgICAgIGlmICgkdS5Hcm91cHNbMl0uU3VjY2VzcykgeyAkci5Ub3RhbCA9ICRyLkZlaXRvczsgJHIuUmVzdW1vID0gIiQoJHIuRmVpdG9zKSBzaGFkZXJzIG5vIGNhY2hlICgkKCR1Lkdyb3Vwc1szXS5WYWx1ZSkgbsOjbyB0cmFkdXplbSksICQoJHUuR3JvdXBzWzRdLlZhbHVlKSBzIiB9IH0KICAgICAgICBpZiAoJHIuRmVpdG9zIC1ndCAkci5Ub3RhbCkgeyAkci5Ub3RhbCA9ICRyLkZlaXRvcyB9CiAgICB9IGVsc2UgewogICAgICAgICRtID0gW3JlZ2V4XTo6TWF0Y2goJHR4dCwgJyhcZCspIHRvIG1ha2UnKTsgaWYgKCRtLlN1Y2Nlc3MpIHsgJHIuVG90YWwgPSBbaW50XSRtLkdyb3Vwc1sxXS5WYWx1ZTsgaWYgKCRyLlRvdGFsIC1lcSAwKSB7ICRyLk5hZGEgPSAkdHJ1ZTsgJHIuUmVzdW1vID0gJ25hZGEgYSBhcXVlY2VyJyB9IH0KICAgICAgICAkbSA9IFtyZWdleF06Ok1hdGNoZXMoJHR4dCwgJyhcZCspIG9mIChcZCspLCAoXGQrKSBzJyk7IGlmICgkbS5Db3VudCkgeyAkdSA9ICRtWyRtLkNvdW50IC0gMV07ICRyLkZlaXRvcyA9IFtpbnRdJHUuR3JvdXBzWzFdLlZhbHVlOyAkci5Ub3RhbCA9IFtpbnRdJHUuR3JvdXBzWzJdLlZhbHVlIH0KICAgICAgICAkbSA9IFtyZWdleF06Ok1hdGNoKCR0eHQsICcoXGQrKSBtYWRlIGluIChcZCspIHMnKQogICAgICAgIGlmICgkbS5TdWNjZXNzKSB7CiAgICAgICAgICAgICRyLkZlaXRvcyA9IFtpbnRdJG0uR3JvdXBzWzFdLlZhbHVlCiAgICAgICAgICAgICMgYXF1ZWNlciDDqSBvIG1lbGhvciBwb3Nzw612ZWw6IHNlIG5hZGEgc2FpdSwgYXZpc2Egc2VtIHRyYXRhciBjb21vIGZhbGhhIChhIHBhcnRpZGEgY29tcGlsYSBvIHF1ZSBmYWx0YXIpCiAgICAgICAgICAgICRyLlJlc3VtbyA9IGlmICgkci5Ub3RhbCAtZ3QgMCAtYW5kICRyLkZlaXRvcyAtZXEgMCkgeyAibmVuaHVtIGRvcyAkKCRyLlRvdGFsKSBwaXBlbGluZXMgZm9pIGFxdWVjaWRvIChhIHBhcnRpZGEgY29tcGlsYSBuYSBob3JhIG8gcXVlIHByZWNpc2FyKSIgfQogICAgICAgICAgICAgICAgICAgICAgICBlbHNlIHsgIiQoJHIuRmVpdG9zKSBkZSAkKCRyLlRvdGFsKSBwaXBlbGluZXMgY3JpYWRvcyBlbSAkKCRtLkdyb3Vwc1syXS5WYWx1ZSkgcyIgfQogICAgICAgIH0KICAgIH0KICAgIGlmICgkci5GaW0pIHsgJHIuQ29kaWdvID0gJGouUHJvYy5FeGl0Q29kZSB9CiAgICAjIG8gdGVtcG8gcXVlIGZhbHRhIGNvbnRhIGRvIHByaW1laXJvIHByb2dyZXNzbzogYW50ZXMgZGlzc28gbyBzaGFkZXJzIHBhc3NhIH40NSBzIGxlbmRvIG9zIGFycXVpdm9zIGRvIGpvZ28KICAgIGlmICgkci5GZWl0b3MgLWd0IDAgLWFuZCAkbnVsbCAtZXEgJGouVDEpIHsgJGouVDEgPSAkci5TZWc7ICRqLk4xID0gJHIuRmVpdG9zIH0KICAgICRyLlQxID0gJGouVDE7ICRyLk4xID0gJGouTjEKICAgICRyLlVsdGltYSA9IEAoJHR4dCAtc3BsaXQgImByP2BuIiB8IFdoZXJlLU9iamVjdCB7ICRfLlRyaW0oKSAtYW5kICRfIC1ub3RtYXRjaCAnXlxzKihcK3xObyB8QXQgKScgfSkgfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDEKICAgIFtwc2N1c3RvbW9iamVjdF0kcgp9CmZ1bmN0aW9uIFRlc3QtRXRhcGFPaygkcikgeyBbYm9vbF0oJHIuRmltIC1hbmQgKCRyLlJlc3VtbyAtb3IgJHIuTmFkYSkgLWFuZCAoJHIuQ29kaWdvIC1lcSAwIC1vciAkbnVsbCAtZXEgJHIuQ29kaWdvKSkgfQpmdW5jdGlvbiBTdG9wLUV0YXBhKCRqKSB7IGlmICgkaiAtYW5kICRqLlByb2MgLWFuZCAtbm90ICRqLlByb2MuSGFzRXhpdGVkKSB7ICYgdGFza2tpbGwuZXhlIC9QSUQgJGouUHJvYy5JZCAvVCAvRiAyPiYxIHwgT3V0LU51bGwgfSB9CmZ1bmN0aW9uIEZvcm1hdC1FdGEoJHIpIHsKICAgIGlmICgkci5GZWl0b3MgLWxlIDApIHsgcmV0dXJuICQoaWYgKCRyLkV0YXBhIC1lcSAnc2hhZGVycycpIHsgJ2xlbmRvIG9zIGFycXVpdm9zIGRvIGpvZ28uLi4nIH0gZWxzZSB7ICcnIH0pIH0KICAgIGlmICgkci5Ub3RhbCAtbGUgMCAtb3IgJHIuRmVpdG9zIC1nZSAkci5Ub3RhbCAtb3IgJG51bGwgLWVxICRyLlQxIC1vciAoJHIuU2VnIC0gJHIuVDEpIC1sdCA2IC1vciAkci5GZWl0b3MgLWxlICRyLk4xKSB7IHJldHVybiAnJyB9CiAgICAkcyA9IFtpbnRdKCgkci5TZWcgLSAkci5UMSkgLyAoJHIuRmVpdG9zIC0gJHIuTjEpICogKCRyLlRvdGFsIC0gJHIuRmVpdG9zKSk7IGlmICgkcyAtbHQgNjApIHsgImZhbHRhIH4kcyBzIiB9IGVsc2UgeyAiZmFsdGEgfiQoW21hdGhdOjpDZWlsaW5nKCRzIC8gNjApKSBtaW4iIH0KfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IG1vdXNlIGUgdGVjbGFkbzogdmVsb2NpZGFkZSBkYSBjw6JtZXJhIChQQyBsb2NhbCkKIyBTw7MgYSBsaW5oYSAiU2Vuc2l0aXZpdHkgPSA8bj4iIGRvIGFycXVpdm8gZGUgdGVjbGFzIChNbmtJbmkpIMOpIHRyb2NhZGE7IG8gcmVzdG8gKGNvbWVudMOhcmlvcywgdGVjbGFzLCBjYW1wb3MgcXVlIG91dHJhcwojIHNlc3PDtWVzIGFjcmVzY2VudGFyZW0pIMOpIHJlZ3JhdmFkbyBjb21vIGVzdGF2YSwgbmEgbWVzbWEgY29kaWZpY2HDp8Ojby4gQ8OzcGlhIC5iYWsgYW50ZXMgZGEgMcKqIGFsdGVyYcOnw6NvLiBPIGpvZ28gbMOqIG8KIyBhcnF1aXZvIGFvIGFicmlyOiB2YWxlIG5hIHByw7N4aW1hIHZlei4gTsOjbyBncmF2YSBjb20gbyBqb2dvIERBIFBFU1NPQSBhYmVydG8gKG1lZGnDp8O1ZXMgZGFzIHNlc3PDtWVzIG7Do28gY29udGFtKS4KJFNlbnNQYWRyYW8gPSAwLjEzNTsgJFNlbnNNaW4gPSAwLjAzOyAkU2Vuc01heCA9IDAuNDA7ICRTZW5zUGFzc28gPSAwLjAwNQokUmVnZXhTZW5zID0gJyg/bSleKFsgXHRdKlNlbnNpdGl2aXR5WyBcdF0qPVsgXHRdKikoWzAtOV0qXC4/WzAtOV0rKScKZnVuY3Rpb24gR2V0LVNlbnNNbmsgewogICAgaWYgKC1ub3QgJEwuTW5rSW5pIC1vciAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLk1ua0luaSkpIHsgcmV0dXJuICRudWxsIH0KICAgIHRyeSB7ICRtID0gW3JlZ2V4XTo6TWF0Y2goW0lPLkZpbGVdOjpSZWFkQWxsVGV4dCgkTC5NbmtJbmksIFtUZXh0LkVuY29kaW5nXTo6VVRGOCksICRSZWdleFNlbnMpCiAgICAgICAgICBpZiAoJG0uU3VjY2VzcykgeyByZXR1cm4gW2RvdWJsZV06OlBhcnNlKCRtLkdyb3Vwc1syXS5WYWx1ZSwgW0dsb2JhbGl6YXRpb24uQ3VsdHVyZUluZm9dOjpJbnZhcmlhbnRDdWx0dXJlKSB9IH0gY2F0Y2gge30KICAgICRudWxsCn0KIyBWYWxpZGHDp8OjbyBkbyBhcnF1aXZvIGRlIHRlY2xhcyAoZm9ybWF0byBkYSBzZXNzw6NvIGRvIE1uSyk6ICJOb21lID0gdGVjbGEsIHRlY2xhIiwgIiMiIGNvbWVudGEsIG5vbWVzIHNlbSBkaXN0aW7Dp8OjbyBkZQojIG1hacO6c2N1bGFzLiBVbSBub21lIG91IHRlY2xhIGRlc2NvbmhlY2lkb3MgZmF6ZW0gbyBqb2dvIHJlY3VzYXIgbyBhcnF1aXZvIElOVEVJUk8gKG1vdXNlIGUgdGVjbGFkbyBkZXNsaWdhZG8pLCBlbnTDo28gYQojIHRlbGEgYXZpc2EuIE1vZG8gdmXDrWN1bG8gKFZlaGljbGUuKiwgVmVoaWNsZVRvZ2dsZSwgVmVoaWNsZVN3aXRjaCwgQ2Fwc0xvY2spIHPDsyBuYXMgYnVpbGRzIHF1ZSBvIGNvbmhlY2VtIChrMispLgokTW5rQ2FtcG9zID0gQCgnTW92ZVVwJywgJ01vdmVEb3duJywgJ01vdmVMZWZ0JywgJ01vdmVSaWdodCcsICdSVCcsICdMVCcsICdBJywgJ0InLCAnWCcsICdZJywgJ0xCJywgJ1JCJywgJ0xTJywgJ1JTJywgJ01lbnUnLCAnVmlldycsICdEcGFkVXAnLCAnRHBhZERvd24nLCAnRHBhZExlZnQnLCAnRHBhZFJpZ2h0JykKJE1ua05vbWVzVGVjbGEgPSBAKCdNb3VzZTEnLCAnTW91c2UyJywgJ01vdXNlMycsICdNb3VzZTQnLCAnTW91c2U1JywgJ1NoaWZ0JywgJ0N0cmwnLCAnQWx0JywgJ0VudGVyJywgJ0VzYycsICdTcGFjZScsICdUYWInLCAnQmFja3NwYWNlJywgJ1VwJywgJ0Rvd24nLCAnTGVmdCcsICdSaWdodCcpCmZ1bmN0aW9uIFRlc3QtRXhlVmVpY3Vsbyhbc3RyaW5nXSRleGUpIHsKICAgICRzaGEgPSBHZXQtU2hhRXhlICRleGU7IGlmICgtbm90ICRzaGEpIHsgcmV0dXJuICRmYWxzZSB9CiAgICBpZiAoLW5vdCAkc2NyaXB0OlZlaWNDYWNoZSkgeyAkc2NyaXB0OlZlaWNDYWNoZSA9IEB7fSB9CiAgICBpZiAoLW5vdCAkc2NyaXB0OlZlaWNDYWNoZS5Db250YWluc0tleSgkc2hhKSkgeyAkb2sgPSAkZmFsc2U7IHRyeSB7ICRvayA9IFtUZXh0LkVuY29kaW5nXTo6QVNDSUkuR2V0U3RyaW5nKFtJTy5GaWxlXTo6UmVhZEFsbEJ5dGVzKCRleGUpKS5Db250YWlucygnVmVoaWNsZVRvZ2dsZScpIH0gY2F0Y2gge307ICRzY3JpcHQ6VmVpY0NhY2hlWyRzaGFdID0gJG9rIH0KICAgICRzY3JpcHQ6VmVpY0NhY2hlWyRzaGFdCn0KIyBEZXZvbHZlIHtPaywgRXJybywgQ2Fycm99OiBFcnJvID0gJycgb3UgImxpbmhhIE46IG1vdGl2byI7IENhcnJvID0gcmVzdW1vIGRvIG1vZG8gdmXDrWN1bG8gKCcnIHNlIG7Do28gaG91dmVyKS4KZnVuY3Rpb24gVGVzdC1BcnF1aXZvVGVjbGFzKFtzdHJpbmddJGluaSwgW2Jvb2xdJHRlbVZlaWN1bG8pIHsKICAgICRyID0gW29yZGVyZWRdQHsgT2sgPSAkdHJ1ZTsgRXJybyA9ICcnOyBDYXJybyA9ICcnIH0KICAgIGlmICgtbm90ICRpbmkgLW9yIC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJGluaSkpIHsgJHIuT2sgPSAkZmFsc2U7ICRyLkVycm8gPSAnYXJxdWl2byBkZSB0ZWNsYXMgbsOjbyBlbmNvbnRyYWRvJzsgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF0kciB9CiAgICAkbGluaGFzID0gW0lPLkZpbGVdOjpSZWFkQWxsVGV4dCgkaW5pLCBbVGV4dC5FbmNvZGluZ106OlVURjgpIC1zcGxpdCAiYHI/YG4iOyAkdiA9IEB7fQogICAgZm9yICgkaSA9IDA7ICRpIC1sdCAkbGluaGFzLkNvdW50OyAkaSsrKSB7CiAgICAgICAgJHMgPSAoJGxpbmhhc1skaV0gLXJlcGxhY2UgJyMuKiQnLCAnJykuVHJpbSgpOyBpZiAoLW5vdCAkcykgeyBjb250aW51ZSB9CiAgICAgICAgJG4gPSAkaSArIDE7ICRwID0gJHMuSW5kZXhPZignPScpCiAgICAgICAgaWYgKCRwIC1sdCAxKSB7ICRyLk9rID0gJGZhbHNlOyAkci5FcnJvID0gImxpbmhhICR7bn06IGZhbHRhIG8gJz0nIjsgYnJlYWsgfQogICAgICAgICRub21lID0gJHMuU3Vic3RyaW5nKDAsICRwKS5UcmltKCk7ICR2YWwgPSAkcy5TdWJzdHJpbmcoJHAgKyAxKS5UcmltKCkKICAgICAgICAkdmVpYyA9ICRub21lIC1saWtlICdWZWhpY2xlKicKICAgICAgICAkbm9tZU9rID0gKCRub21lIC1lcSAnU2Vuc2l0aXZpdHknKSAtb3IgKCRNbmtDYW1wb3MgLWNvbnRhaW5zICRub21lKSAtb3IgKCRub21lIC1pbiAnVmVoaWNsZVRvZ2dsZScsICdWZWhpY2xlU3dpdGNoJywgJ1ZlaGljbGUuRnJlZScpIC1vcgogICAgICAgICAgICAgICAgICAoJG5vbWUgLWxpa2UgJ1ZlaGljbGUuKicgLWFuZCAkTW5rQ2FtcG9zIC1jb250YWlucyAkbm9tZS5TdWJzdHJpbmcoOCkpCiAgICAgICAgaWYgKC1ub3QgJG5vbWVPaykgeyAkci5PayA9ICRmYWxzZTsgJHIuRXJybyA9ICJsaW5oYSAke259OiBub21lIGRlc2NvbmhlY2lkbyAnJG5vbWUnIjsgYnJlYWsgfQogICAgICAgIGlmICgkdmVpYyAtYW5kIC1ub3QgJHRlbVZlaWN1bG8pIHsgJHIuT2sgPSAkZmFsc2U7ICRyLkVycm8gPSAibGluaGEgJHtufTogJyRub21lJyDDqSBkbyBtb2RvIHZlw61jdWxvLCBxdWUgZXN0YSB2ZXJzw6NvIGRvIGpvZ28gbsOjbyBjb25oZWNlIjsgYnJlYWsgfQogICAgICAgIGlmICgkbm9tZSAtZXEgJ1NlbnNpdGl2aXR5JykgewogICAgICAgICAgICAkZCA9IDAuMDsgaWYgKC1ub3QgW2RvdWJsZV06OlRyeVBhcnNlKCR2YWwsIFtHbG9iYWxpemF0aW9uLk51bWJlclN0eWxlc106OkZsb2F0LCBbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkludmFyaWFudEN1bHR1cmUsIFtyZWZdJGQpIC1vciAkZCAtbGUgMCkgeyAkci5PayA9ICRmYWxzZTsgJHIuRXJybyA9ICJsaW5oYSAke259OiBTZW5zaXRpdml0eSBwcmVjaXNhIHNlciB1bSBuw7ptZXJvIG1haW9yIHF1ZSB6ZXJvIChjb20gcG9udG8pIjsgYnJlYWsgfQogICAgICAgICAgICBjb250aW51ZQogICAgICAgIH0KICAgICAgICBmb3JlYWNoICgkdCBpbiBAKCR2YWwgLXNwbGl0ICcsJyB8IEZvckVhY2gtT2JqZWN0IHsgJF8uVHJpbSgpIH0gfCBXaGVyZS1PYmplY3QgeyAkXyB9KSkgewogICAgICAgICAgICAkdE9rID0gKCR0IC1tYXRjaCAnXltBLVphLXowLTldJCcpIC1vciAoJHQgLW1hdGNoICdeMFt4WF1bMC05QS1GYS1mXXsxLDJ9JCcpIC1vciAoJE1ua05vbWVzVGVjbGEgLWNvbnRhaW5zICR0KSAtb3IgKCR0IC1lcSAnQ2Fwc0xvY2snIC1hbmQgJHRlbVZlaWN1bG8pCiAgICAgICAgICAgIGlmICgtbm90ICR0T2spIHsgJHIuT2sgPSAkZmFsc2U7ICRyLkVycm8gPSAibGluaGEgJHtufTogdGVjbGEgZGVzY29uaGVjaWRhICckdCckKGlmICgkdCAtZXEgJ0NhcHNMb2NrJykgeycgKHPDsyBuYXMgdmVyc8O1ZXMgY29tIG1vZG8gdmXDrWN1bG8pJ30pIjsgYnJlYWsgfQogICAgICAgIH0KICAgICAgICBpZiAoLW5vdCAkci5PaykgeyBicmVhayB9CiAgICAgICAgJHZbJG5vbWUuVG9Mb3dlcigpXSA9ICgkdmFsIC1zcGxpdCAnLCcgfCBGb3JFYWNoLU9iamVjdCB7ICRfLlRyaW0oKSB9IHwgV2hlcmUtT2JqZWN0IHsgJF8gfSkgLWpvaW4gJy8nCiAgICB9CiAgICBpZiAoJHIuT2sgLWFuZCAoJHYuS2V5cyB8IFdoZXJlLU9iamVjdCB7ICRfIC1saWtlICd2ZWhpY2xlLionIH0pKSB7CiAgICAgICAgJHBhcnRlcyA9IEAoKQogICAgICAgIGlmICgkdlsndmVoaWNsZS5ydCddKSB7ICRwYXJ0ZXMgKz0gIiQoJHZbJ3ZlaGljbGUucnQnXSkgYWNlbGVyYSIgfTsgaWYgKCR2Wyd2ZWhpY2xlLmx0J10pIHsgJHBhcnRlcyArPSAiJCgkdlsndmVoaWNsZS5sdCddKSBmcmVpYSIgfQogICAgICAgICRjID0gaWYgKCRwYXJ0ZXMpIHsgIk5vIGNhcnJvOiAkKCRwYXJ0ZXMgLWpvaW4gJywgJykiIH0gZWxzZSB7ICdObyBjYXJybzogbW9kbyB2ZcOtY3VsbyBjb25maWd1cmFkbycgfQogICAgICAgIGlmICgkdlsndmVoaWNsZXRvZ2dsZSddKSB7ICRjICs9ICI7ICQoJHZbJ3ZlaGljbGV0b2dnbGUnXSkgZW50cmEvc2FpIGUgdHJvY2EgbyBtb2RvIiB9OyBpZiAoJHZbJ3ZlaGljbGVzd2l0Y2gnXSkgeyAkYyArPSAiOyAkKCR2Wyd2ZWhpY2xlc3dpdGNoJ10pIGNvcnJpZ2UgbyBtb2RvIiB9CiAgICAgICAgJHIuQ2Fycm8gPSAkYyArICcuJwogICAgfQogICAgW3BzY3VzdG9tb2JqZWN0XSRyCn0KCiMgRGV2b2x2ZSAnJyBzZSBncmF2b3UsIHNlbsOjbyBvIG1vdGl2by4KZnVuY3Rpb24gU2V0LVNlbnNNbmsoW2RvdWJsZV0kdikgewogICAgaWYgKC1ub3QgJEwuTW5rSW5pIC1vciAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLk1ua0luaSkpIHsgcmV0dXJuICduw6NvIGFjaGVpIG8gYXJxdWl2byBkZSB0ZWNsYXMnIH0KICAgICMgc8OzIG8gam9nbyBkYSBwZXNzb2EgbMOqIG8gYXJxdWl2byBkZSB0ZWNsYXMgKGFzIG1lZGnDp8O1ZXMgbsOjbyB1c2FtIG1vdXNlIGUgdGVjbGFkbyk6IHJlY3VzYSBzw7MgcXVhbmRvIMOpIGVsYSBqb2dhbmRvCiAgICAjICh0cmluY28gInVzdWFyaW8gam9nYW5kb+KApiIsIHF1ZSBvIGxhdW5jaGVyIGUgb3Mgam9nYXItKi5wczEgZ3JhdmFtKQogICAgJHRyID0gaWYgKCRMLlRyaW5jbykgeyBHZXQtQ29udGVudCAtTGl0ZXJhbFBhdGggJEwuVHJpbmNvIC1SYXcgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfSBlbHNlIHsgJycgfQogICAgaWYgKCR0ciAtYW5kICR0ci5TdGFydHNXaXRoKCd1c3VhcmlvIGpvZ2FuZG8nKSAtYW5kIChHZXQtUHJvY2VzcyB2aWN0b3J5IC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlKSkgeyByZXR1cm4gJ28gam9nbyBlc3TDoSBhYmVydG86IGZlY2hlLW8gcGFyYSBncmF2YXIgKG8gYXJxdWl2byDDqSBsaWRvIGFvIGFicmlyKScgfQogICAgJHYgPSBbTWF0aF06Ok1pbigkU2Vuc01heCwgW01hdGhdOjpNYXgoJFNlbnNNaW4sIFtNYXRoXTo6Um91bmQoJHYgLyAkU2Vuc1Bhc3NvKSAqICRTZW5zUGFzc28pKQogICAgJHR4dFYgPSAkdi5Ub1N0cmluZygnMC4jIyMnLCBbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkludmFyaWFudEN1bHR1cmUpCiAgICB0cnkgewogICAgICAgICRiID0gW0lPLkZpbGVdOjpSZWFkQWxsQnl0ZXMoJEwuTW5rSW5pKQogICAgICAgICRib20gPSAkYi5MZW5ndGggLWdlIDMgLWFuZCAkYlswXSAtZXEgMHhFRiAtYW5kICRiWzFdIC1lcSAweEJCIC1hbmQgJGJbMl0gLWVxIDB4QkYKICAgICAgICAkdCA9IChOZXctT2JqZWN0IFRleHQuVVRGOEVuY29kaW5nKCRmYWxzZSwgJHRydWUpKS5HZXRTdHJpbmcoJGIsICQoaWYgKCRib20pIHsgMyB9IGVsc2UgeyAwIH0pLCAkYi5MZW5ndGggLSAkKGlmICgkYm9tKSB7IDMgfSBlbHNlIHsgMCB9KSkKICAgICAgICAkbmwgPSBpZiAoJHQuQ29udGFpbnMoImByYG4iKSkgeyAiYHJgbiIgfSBlbHNlIHsgImBuIiB9CiAgICAgICAgJG5vdm8gPSBpZiAoW3JlZ2V4XTo6SXNNYXRjaCgkdCwgJFJlZ2V4U2VucykpIHsgW3JlZ2V4XTo6UmVwbGFjZSgkdCwgJFJlZ2V4U2VucywgeyBwYXJhbSgkbSkgJG0uR3JvdXBzWzFdLlZhbHVlICsgJHR4dFYgfSwgJ05vbmUnKSB9CiAgICAgICAgICAgICAgICBlbHNlIHsgJHQuVHJpbUVuZCgiYHIiLCAiYG4iKSArICIkbmwke25sfVNlbnNpdGl2aXR5ID0gJHR4dFYkbmwiIH0KICAgICAgICBpZiAoJG5vdm8gLWNlcSAkdCkgeyByZXR1cm4gJycgfQogICAgICAgICRiYWsgPSAiJCgkTC5NbmtJbmkpLmJhayI7IGlmICgtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRiYWspKSB7IENvcHktSXRlbSAtTGl0ZXJhbFBhdGggJEwuTW5rSW5pIC1EZXN0aW5hdGlvbiAkYmFrIH0KICAgICAgICBbSU8uRmlsZV06OldyaXRlQWxsVGV4dCgkTC5NbmtJbmksICRub3ZvLCAoTmV3LU9iamVjdCBUZXh0LlVURjhFbmNvZGluZygkYm9tKSkpCiAgICAgICAgJycKICAgIH0gY2F0Y2ggeyAibsOjbyBjb25zZWd1aSBncmF2YXI6ICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIiB9Cn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBwZXJmaWwgc3VnZXJpZG8gKHPDsyBzdWdlc3TDo287IG51bmNhIHRyb2NhIHNvemluaG8pCmZ1bmN0aW9uIEdldC1NZW1vcmlhcyB7CiAgICAkcmFtID0gMDsgdHJ5IHsgJHJhbSA9IFttYXRoXTo6Um91bmQoKEdldC1DaW1JbnN0YW5jZSBXaW4zMl9Db21wdXRlclN5c3RlbSAtRXJyb3JBY3Rpb24gU3RvcCkuVG90YWxQaHlzaWNhbE1lbW9yeSAvIDFHQiwgMSkgfSBjYXRjaCB7fQogICAgJHZyYW0gPSAwCiAgICBHZXQtQ2hpbGRJdGVtICdIS0xNOlxTWVNURU1cQ3VycmVudENvbnRyb2xTZXRcQ29udHJvbFxDbGFzc1x7NGQzNmU5NjgtZTMyNS0xMWNlLWJmYzEtMDgwMDJiZTEwMzE4fScgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfCBGb3JFYWNoLU9iamVjdCB7CiAgICAgICAgJHYgPSAoR2V0LUl0ZW1Qcm9wZXJ0eSAtTGl0ZXJhbFBhdGggJF8uUFNQYXRoIC1OYW1lICdIYXJkd2FyZUluZm9ybWF0aW9uLnF3TWVtb3J5U2l6ZScgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpLidIYXJkd2FyZUluZm9ybWF0aW9uLnF3TWVtb3J5U2l6ZScKICAgICAgICBpZiAoJHYgLWlzIFtieXRlW11dKSB7ICRiID0gTmV3LU9iamVjdCBieXRlW10gODsgW0FycmF5XTo6Q29weSgkdiwgJGIsIFtNYXRoXTo6TWluKDgsICR2Lkxlbmd0aCkpOyAkdiA9IFtCaXRDb252ZXJ0ZXJdOjpUb1VJbnQ2NCgkYiwgMCkgfQogICAgICAgIGlmICgkdikgeyAkZyA9IFttYXRoXTo6Um91bmQoW2RvdWJsZV0kdiAvIDFHQiwgMSk7IGlmICgkZyAtZ3QgJHZyYW0pIHsgJHZyYW0gPSAkZyB9IH0gfQogICAgW3BzY3VzdG9tb2JqZWN0XUB7IFJhbUdCID0gJHJhbTsgVnJhbUdCID0gJHZyYW0gfQp9CmZ1bmN0aW9uIEdldC1UZXh0b1BlcmZpbCB7CiAgICBpZiAoLW5vdCAkc2NyaXB0Ok1lbSkgeyAkc2NyaXB0Ok1lbSA9IEdldC1NZW1vcmlhcyB9CiAgICAkbSA9ICRzY3JpcHQ6TWVtOyAkdGVtID0gIiQoW21hdGhdOjpSb3VuZCgkbS5WcmFtR0IpKSBHQiBkZSB2w61kZW8sICQoW21hdGhdOjpSb3VuZCgkbS5SYW1HQikpIEdCIGRlIFJBTSIKICAgIGlmICgkbS5WcmFtR0IgLWdlIDExLjUgLWFuZCAkbS5SYW1HQiAtZ2UgMzApIHsgcmV0dXJuICJTdWdlcmlkbzogU2VyaWVzIFMuIFggcG9zc8OtdmVsIGFxdWkgKCR0ZW0pLCBtYXMgaG9qZSBiZW0gbWFpcyBsZW50by4iIH0KICAgICJTdWdlcmlkbzogU2VyaWVzIFMuIE8gWCBwZWRlIDEyIEdCIGRlIHbDrWRlbyBlIDMyIEdCIGRlIFJBTSAoYXF1aTogJHRlbSkuIgp9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gdGV4dG9zCiRUeHRSZWRlTXAgPSAnRXN0ZSDDqSBvIMO6bmljbyBtb2RvIHF1ZSB1c2EgYSByZWRlOiBlbnF1YW50byBvIGpvZ28gZXN0aXZlciBhYmVydG8sIG8gc2V1IG5vbWUgZSBhIHBvc2nDp8Ojby92ZWxvY2lkYWRlIGRvIHNldSBwZXJzb25hZ2VtICgxMCB2ZXplcyBwb3Igc2VndW5kbykgdsOjbyBwYXJhIG8gc2Vydmlkb3IgZG8gbXVsdGlwbGF5ZXIgZG8gcHJvamV0bywgcXVlIHPDsyByZXBhc3NhIGFvcyBvdXRyb3Mgam9nYWRvcmVzLiBFbSBKb2dhciBlIG5hIGZpbGEgZGUgdGVzdGVzIG8gam9nbyByb2RhIHNlbSByZWRlLicKJFR4dEtpdFNlcnZpZG9yID0gJ08ga2l0LCBlbSBxdWFscXVlciBtb2RvLCBmYWxhIGNvbSBvIHNlcnZpZG9yIGRlIHRlc3RlcyBkbyBwcm9qZXRvOiBwZWdhIGEgdmVyc8OjbyBhIHVzYXIgZSwgcXVhbmRvIG8gam9nbyBmZWNoYSwgbWFuZGEgbyByZWdpc3RybyBkYSBzZXNzw6NvIChzZW0gYXJxdWl2b3Mgc2V1cykuJwokVHh0RmlsYUFwb2lvID0gJ0VtcHJlc3RhIGVzdGUgUEMgcGFyYSByb2RhciBtZWRpw6fDtWVzIGRvIHByb2pldG8gZW5xdWFudG8gdm9jw6ogbsOjbyBqb2dhLicKJFR4dEFqdWRhID0gJ05hIGZpbGEsIGVzdGUgUEMgcGVnYSBtZWRpw6fDtWVzIGRvIHByb2pldG8gKG8gbWVzbW8gcXVlIG8gaW5pY2lhci5jbWQgZG8ga2l0KTogYWJyZSBvIGpvZ28gc296aW5obyBudW1hIGNlbmEgZml4YSwgbWVkZSBwb3IgdW5zIDUgbWludXRvcyBlIGZlY2hhLCBzZW0gc29tLiBFbnF1YW50byBtZWRlLCBvIFBDIGZpY2Egb2N1cGFkbzsgc2Ugdm9jw6ogYWJyaXIgbyBqb2dvLCBlbGUgZXNwZXJhIGEgbWVkacOnw6NvIGFjYWJhciAoYXTDqSB1bnMgNiBtaW51dG9zKSBlIGFzIG1lZGnDp8O1ZXMgZmljYW0gZW0gcGF1c2EgZW5xdWFudG8gdm9jw6ogam9nYS4nCiRUeHRBanVkYUVudmlvID0gJ08gcXVlIMOpIGVudmlhZG8sIHBvciBtZWRpw6fDo286IG7Dum1lcm9zIGRlIGRlc2VtcGVuaG8gKG1zIHBvciBxdWFkcm8sIHRlbXBvIGRlIEdQVSksIGFzIMO6bHRpbWFzIGxpbmhhcyBkbyBsb2csIHRyw6pzIHByaW50cyBzw7MgZGEgamFuZWxhIGRvIGpvZ28sIGEgY29uZmlndXJhw6fDo28gZG8gdGVzdGUgZSBhIGZpY2hhIGRhIG3DoXF1aW5hIChwbGFjYSwgbWVtw7NyaWEgZGUgdsOtZGVvLCBkcml2ZXIsIHByb2Nlc3NhZG9yLCBSQU0sIHZlcnPDo28gZG8gV2luZG93cywgdGlwbyBkZSBkaXNjbyBlIHJlc29sdcOnw6NvKS4gTsOjbyBzYWkgbmVuaHVtIGFycXVpdm8gc2V1IG5lbSBkbyBqb2dvLCBuZW0gbyBub21lIGRlIHVzdcOhcmlvIG91IGRvIGNvbXB1dGFkb3IuJwoKIyBUZWxhIGRlIGVudHJhZGEgc2VtIGNvbnZpdGUgKGtpdCAxODsgdGV4dG8gY29tYmluYWRvIGNvbSBvIGtpdCwga2l0LW1vZG8tYWJlcnRvLXByb3Bvc3RhLm1kIGl0ZW0gNikKJFR4dEFiZXJ0b1RpdHVsbyA9ICdBanVkYXIgYSBvdGltaXphciBvIEdUQSBWSSBubyBQQycKJFR4dEFiZXJ0byA9ICJFbnF1YW50byBlc3RhIG9ww6fDo28gZXN0aXZlciBsaWdhZGEsIG8gc2V1IFBDIHJvZGEgbWVkacOnw7VlcyBhdXRvbcOhdGljYXMgZG8gam9nbyBlIG1hbmRhIG9zIG7Dum1lcm9zIHBhcmEgbyBub3NzbyBzZXJ2aWRvci5gcmBuYHJgbiIgKwogICAgIk8gcXVlIMOpIGVudmlhZG86IG1vZGVsbyBkYSBwbGFjYSBkZSB2w61kZW8sIGRvIHByb2Nlc3NhZG9yIGUgcXVhbnRpZGFkZSBkZSBtZW3Ds3JpYTsgdmVyc8OjbyBkbyBXaW5kb3dzIGUgZG8gZHJpdmVyIGRlIHbDrWRlbzsgb3MgbsO6bWVyb3MgZGUgZGVzZW1wZW5obyBkZSBjYWRhIG1lZGnDp8OjbzsgdHLDqnMgaW1hZ2VucyBzw7MgZGEgamFuZWxhIGRvIGpvZ28sIHJlZHV6aWRhcy5gcmBuYHJgbiIgKwogICAgIk8gcXVlIG7Do28gw6kgZW52aWFkbzogc2V1IG5vbWUsIG5vbWUgZGUgdXN1w6FyaW8gZG8gV2luZG93cywgbm9tZSBkbyBjb21wdXRhZG9yLCBzZXVzIGFycXVpdm9zLCBjYW1pbmhvcyBkZSBwYXN0YXMuIE8gc2V1IFBDIMOpIGlkZW50aWZpY2FkbyBzw7MgcG9yIHVtIGPDs2RpZ28gYWxlYXTDs3JpbyBjcmlhZG8gYWdvcmEuYHJgbmByYG4iICsKICAgICJWb2PDqiBwb2RlIHNhaXIgYSBxdWFscXVlciBtb21lbnRvIG5vIGJvdMOjbyBTYWlyIGRhIGZpbGE6IGEgbWVkacOnw6NvIGVtIGFuZGFtZW50byB0ZXJtaW5hIGUgbmFkYSBtYWlzIMOpIGVudmlhZG8uIgokSm9nb0V4ZSA9ICdnYW1lX3NjYXJsZXR0X21hc3Rlci5leGUnCiMgQ8OzZGlnb3MgZGUgc2HDrWRhIGRlICJ3b3JrZXIucHMxIC1BZ2VudGUgYWJyaXIiIChjb250cmF0byBkbyBraXQgMTgpLgpmdW5jdGlvbiBHZXQtVGV4dG9BYnJpcihbaW50XSRjKSB7CiAgICBzd2l0Y2ggKCRjKSB7CiAgICAgICAgMCB7ICdQcm9udG86IG8ga2l0IGxpZ291IGUgZXN0w6EgcGVkaW5kbyBvIGPDs2RpZ28gZGVzdGUgUEMgYW8gc2Vydmlkb3IuIEFjb21wYW5oZSBvIGVzdGFkbyBuZXN0YSBhYmEuJyB9CiAgICAgICAgMyB7ICJGYWx0YSBhIHBhc3RhIGRvIGpvZ28gKGEgcXVlIHRlbSBvICRKb2dvRXhlKS4gQ2xpcXVlIGVtIEVudHJhciBuYSBmaWxhIGRlIG5vdm8gZSBlc2NvbGhhIGEgcGFzdGEuIiB9CiAgICAgICAgIyA0IGUgNSBuw6NvIHbDqm0gZG8ga2l0IDE4IChmZWNoYWRvL2VzcGVyYSBjaGVnYW0gcGVsbyBlc3RhZG8pOyBmaWNhbSBwb3Igc2VndXJhbsOnYS4KICAgICAgICA0IHsgJ0FzIGluc2NyacOnw7VlcyBzZW0gY29udml0ZSBlc3TDo28gZmVjaGFkYXMgYWdvcmEuIFRlbnRlIG1haXMgdGFyZGUsIG91IGVudHJlIGNvbSB1bSBjb252aXRlLicgfQogICAgICAgIDUgeyAnTXVpdGEgZ2VudGUgcGFydGljaXBhbmRvIGFnb3JhOiBlc3RlIFBDIGZpY291IG5hIGxpc3RhIGRlIGVzcGVyYSBlIG8ga2l0IHRlbnRhIGRlIG5vdm8gc296aW5obyBhIGNhZGEgMzAgbWludXRvcy4nIH0KICAgICAgICBkZWZhdWx0IHsgIk8ga2l0IG7Do28gY29uc2VndWl1IGluc2NyZXZlciBlc3RlIFBDIChjw7NkaWdvICRjKS4gVGVudGUgZGUgbm92byBtYWlzIHRhcmRlLiIgfQogICAgfQp9CgpmdW5jdGlvbiBHZXQtUmVzdW1vKCRyKSB7CiAgICAkbyA9ICRyLk9wY29lcwogICAgaWYgKCRvLk1vZG8gLWVxICdjb21wb25lbnRlcycpIHsKICAgICAgICAkcHMgPSBHZXQtRXN0YWRvUGFjb3RlcwogICAgICAgIHJldHVybiAoKCRQYWNvdGVzLlZhbHVlcyB8IEZvckVhY2gtT2JqZWN0IHsgIiQoJF8uQ3VydG8pOiAkKEdldC1UZXh0b1BhY290ZSAkXyAkcHNbJF8uSWRdKSIgfSkgLWpvaW4gImByYG4iKSArCiAgICAgICAgICAgICJgcmBuU8OzIGJhaXhhIHF1YW5kbyB2b2PDqiBjbGljYSBlbSBCYWl4YXIgZSBhY2VpdGEgYSBsaWNlbsOnYSBkbyBmYWJyaWNhbnRlLiIKICAgIH0KICAgIGlmICgkby5Nb2RvIC1lcSAnYWp1ZGFyJykgewogICAgICAgICRlID0gR2V0LUVzdGFkb0FqdWRhCiAgICAgICAgaWYgKC1ub3QgJGUuRGlzcG9uaXZlbCkgeyByZXR1cm4gIkZpbGEgZGUgdGVzdGVzIGluZGlzcG9uw612ZWw6ICQoJGUuUG9ycXVlKS4iIH0KICAgICAgICAkdCA9ICRlLlRleHRvCiAgICAgICAgaWYgKCRlLkFjYW8gLWVxICdzYWlyJyAtYW5kICRlLk1lZGluZG8pIHsgJHQgKz0gImByYG5PIFBDIGVzdMOhIG9jdXBhZG8gY29tIGEgbWVkacOnw6NvLiBTYWlyIGRhIGZpbGEgZXNwZXJhIGVsYSB0ZXJtaW5hciAoYXTDqSB1bnMgNiBtaW51dG9zKSBlIG7Do28gcGVyZGUgbmFkYS4iIH0KICAgICAgICBpZiAoJGUuTm92bykgeyAkdCArPSAiYHJgblByaW1laXJhIHZlejogRW50cmFyIG5hIGZpbGEgbW9zdHJhIG8gcXVlIMOpIGVudmlhZG8gZSBwZXJndW50YSBzZSB2b2PDqiBxdWVyIHBhcnRpY2lwYXIgKHNlbSBjb252aXRlLCBvdSBjb20gdW0gY29udml0ZSkuIiB9CiAgICAgICAgZWxzZWlmICgtbm90ICRlLkNvbmZpZ3VyYWRvKSB7ICR0ICs9ICJgcmBuUHJpbWVpcmEgdmV6OiBhIGphbmVsYSBkbyBraXQgdmFpIHBlZGlyIGEgcGFzdGEgZG8gam9nbywgYSBwYXN0YSBkZSB0cmFiYWxobyBlIG8gY29udml0ZS4iIH0KICAgICAgICBpZiAoJGUuRXJybykgeyAkdCArPSAiYHJgbsOabHRpbW8gZXJybzogJCgkZS5FcnJvKSIgfQogICAgICAgIHJldHVybiAkdAogICAgfQogICAgaWYgKFRlc3QtS2l0T3Bjb2VzKSB7CiAgICAgICAgJGsgPSBHZXQtT3Bjb2VzS2l0CiAgICAgICAgJGltZyA9IHN3aXRjaCAoJG8uVXBzY2FsaW5nKSB7ICdwcm9wcmlhJyB7ICdlc2NhbGEgcHLDs3ByaWEgMi8zJyB9ICdjaGVpYScgeyAncmVzb2x1w6fDo28gY2hlaWEnIH0gJ3F1YWxpdHknIHsgJ0RMU1MgUXVhbGlkYWRlJyB9ICdiYWxhbmNlZCcgeyAnRExTUyBFcXVpbGlicmFkbycgfSAncGVyZm9ybWFuY2UnIHsgJ0RMU1MgRGVzZW1wZW5obycgfSB9CiAgICAgICAgJHQgPSAiJChpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgeyJNVUxUSVBMQVlFUiBjb21vICckKCRvLk5vbWUpJyDCtyAifSlTZXJpZXMgJCgkby5Db25zb2xlKSDCtyAkaW1nIMK3IHJheSB0cmFjaW5nICQoaWYgKCRvLlJUIC1lcSAnMScpIHsnTElHQURPJ30gZWxzZSB7J2Rlc2xpZ2Fkbyd9KSDCtyBzb20gJChpZiAoJG8uU29tIC1lcSAnMScpIHsnbGlnYWRvJ30gZWxzZSB7J211ZG8nfSkiCiAgICAgICAgaWYgKCRvLkZHIC1lcSAnMScpIHsgJHQgKz0gIiDCtyBnZXJhciBxdWFkcm9zIDJ4JChpZiAoJG8uRkdEZWJ1ZyAtZXEgJzEnKSB7JyAoZnBzIG5vIHTDrXR1bG8pJ30pIiB9CiAgICAgICAgaWYgKCRvLk1uayAtZXEgJzEnKSB7ICR0ICs9ICcgwrcgbW91c2UgZSB0ZWNsYWRvJyB9CiAgICAgICAgJHQgKz0gImByYG5WZXJzw6NvOiAkKCRrLmV4ZSksIGRlZmluaWRhIHBvciBxdWVtIG9yZ2FuaXphIG9zIHRlc3RlcyAobyBraXQgYmFpeGEgZSBjb25mZXJlIHNvemluaG8pLiIKICAgICAgICBpZiAoJHIuTm90YXMpIHsgJHQgKz0gImByYG4iICsgKCRyLk5vdGFzIC1qb2luICcgJykgfQogICAgICAgICRhdiA9IEdldC1Bdmlzb0hkZDsgaWYgKCRhdikgeyAkdCArPSAiYHJgbiRhdiIgfQogICAgICAgIHJldHVybiAkdAogICAgfQogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7CiAgICAgICAgJHQgPSBpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgeyAiTXVsdGlwbGF5ZXIgY29tbyAnJCgkby5Ob21lKSciIH0gZWxzZSB7ICdKb2dhcicgfQogICAgICAgICR0ICs9ICc6IHZlcnPDo28gcGFyYSBqb2dhciBkZWZpbmlkYSBwb3IgcXVlbSBvcmdhbml6YSBvcyB0ZXN0ZXMgKG8ga2l0IGJhaXhhIGUgY29uZmVyZSBzb3ppbmhvKS4nCiAgICAgICAgJHQgKz0gImByYG5TZSB1bWEgbWVkacOnw6NvIGVzdGl2ZXIgcm9kYW5kbywgbyBqb2dvIGFicmUgcXVhbmRvIGVsYSBhY2FiYXIgKGF0w6kgdW5zIDYgbWludXRvcykuIgogICAgICAgIHJldHVybiAkdAogICAgfQogICAgJGMgPSBHZXQtQ2hhbWFkYSAkbwogICAgJGltZyA9IHN3aXRjaCAoJG8uVXBzY2FsaW5nKSB7ICdwcm9wcmlhJyB7ICdlc2NhbGEgcHLDs3ByaWEgMi8zJyB9ICdjaGVpYScgeyAncmVzb2x1w6fDo28gY2hlaWEnIH0gJ3F1YWxpdHknIHsgJ0RMU1MgUXVhbGlkYWRlJyB9ICdiYWxhbmNlZCcgeyAnRExTUyBFcXVpbGlicmFkbycgfSAncGVyZm9ybWFuY2UnIHsgJ0RMU1MgRGVzZW1wZW5obycgfSB9CiAgICAkdCA9ICIkKGlmICgkby5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7Ik1VTFRJUExBWUVSIGNvbW8gJyQoJG8uTm9tZSknIMK3ICJ9KVNlcmllcyAkKCRvLkNvbnNvbGUpIMK3ICRpbWcgwrcgcmF5IHRyYWNpbmcgJChpZiAoJG8uUlQgLWVxICcxJykgeydMSUdBRE8nfSBlbHNlIHsnZGVzbGlnYWRvJ30pIMK3IHNvbSAkKGlmICgkYy5Db21Tb20pIHsnbGlnYWRvJ30gZWxzZSB7J211ZG8nfSkiCiAgICBpZiAoJG8uRkcgLWVxICcxJykgeyAkdCArPSAiYHJgbkdlcmHDp8OjbyBkZSBxdWFkcm9zIDJ4OiAkKCRyLlN1cG9ydGUuRmdUaXBvKSQoaWYgKCRvLkZHRGVidWcgLWVxICcxJykgeycgwrcgZnBzIHJlYWwgw5cgZ2VyYWRvIG5vIHTDrXR1bG8nfSkiIH0KICAgIGlmICgkby5DaGFvIC1lcSAnMScpIHsgJHQgKz0gJyDCtyBDSMODTyBBTFRFUk5BVElWTyAoZXhwZXJpbWVudGFsOiByaXNjbyBkZSBwZXJkZXIgYSBwbGFjYSBuYSBlbnRyYWRhIGRvIG11bmRvKScgfQogICAgaWYgKCRvLk1uayAtZXEgJzEnKSB7ICR0ICs9ICcgwrcgbW91c2UgZSB0ZWNsYWRvIChjdXJzb3IgcHJlc287IEFsdC1UYWIgc29sdGEpJyB9CiAgICAkdCArPSAiYHJgblZlcnPDo286ICQoJGMuQnVpbGQpICAoJCgkYy5FeGUpKSIKICAgIGlmICgkci5Ob3RhcykgeyAkdCArPSAiYHJgbiIgKyAoJHIuTm90YXMgLWpvaW4gJyAnKSB9CiAgICAkYXYgPSBHZXQtQXZpc29IZGQ7IGlmICgkYXYpIHsgJHQgKz0gImByYG4kYXYiIH0KICAgICR0Cn0KCmZ1bmN0aW9uIEZvcm1hdC1TaW11bGFjYW8oJHIpIHsKICAgICRvID0gJHIuT3Bjb2VzCiAgICAkbGluaGFzID0gQCgiTGF5b3V0OiAgICQoJEwuVGlwbykkKGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyIgKGtpdCAkKCRMLlZlcnNhbyksIHBhc3RhICQoJEwuUmFpeikpIn0pIiwgIk1vZG86ICAgICAkKCRvLk1vZG8pIikKICAgIGlmICgkby5Nb2RvIC1lcSAnY29tcG9uZW50ZXMnKSB7CiAgICAgICAgJHBzID0gR2V0LUVzdGFkb1BhY290ZXMKICAgICAgICBmb3JlYWNoICgkcGFjIGluICRQYWNvdGVzLlZhbHVlcykgewogICAgICAgICAgICBpZiAoJFBhY290ZSAtYW5kICRQYWNvdGUgLW5lICRwYWMuSWQpIHsgY29udGludWUgfQogICAgICAgICAgICAkZSA9ICRwc1skcGFjLklkXQogICAgICAgICAgICAkbGluaGFzICs9ICJQYWNvdGU6ICAgJCgkcGFjLk5vbWUpICQoJHBhYy5WZXJzYW8pICgkKCRwYWMuRmFicmljYW50ZSkpIOKAlCAkKCRwYWMuU2VydmUpIgogICAgICAgICAgICAkbGluaGFzICs9ICIgIEVzdGFkbzogICQoR2V0LVRleHRvUGFjb3RlICRwYWMgJGUpIgogICAgICAgICAgICAkbGluaGFzICs9ICIgIFBhc3RhOiAgICQoaWYgKCRlLkJpbikgeyRlLkJpbn0gZWxzZSB7JGUuRGVzdGlub30pIgogICAgICAgICAgICBpZiAoJGUuQXBsaWNhKSB7ICRsaW5oYXMgKz0gJyAgQm90w6NvOiAgIEJhaXhhciBkZXNsaWdhZG8gKG7Do28gc2UgYXBsaWNhIGEgZXN0YSBwbGFjYSknOyBjb250aW51ZSB9CiAgICAgICAgICAgIGlmICgtbm90ICRlLlBvZGUpIHsgJGxpbmhhcyArPSAiICBCb3TDo286ICAgQmFpeGFyIGRlc2xpZ2FkbyAoJCgkZS5Qb3JxdWUpKSI7IGNvbnRpbnVlIH0KICAgICAgICAgICAgJGxpbmhhcyArPSAiICBCb3TDo286ICAgJyQoaWYgKCRlLkVzdGFkbyAtZXEgJ29rJykgeydJbnN0YWxhZG8nfSBlbHNlaWYgKCRlLkVzdGFkbyAtZXEgJ2ludmFsaWRvJykgeydCYWl4YXIgZGUgbm92byd9IGVsc2UgeydCYWl4YXInfSknJChpZiAoJGUuRXN0YWRvIC1lcSAnb2snKSB7JyAoZGVzbGlnYWRvKSd9KSIKICAgICAgICAgICAgJGxpbmhhcyArPSAiICBBbnRlczogICB0ZWxhIGRlIGNvbnNlbnRpbWVudG86IGZhYnJpY2FudGUgJCgkcGFjLkZhYnJpY2FudGUpOyAkKCRwYWMuTm9tZSkgJCgkcGFjLlZlcnNhbyk7ICQoJHBhYy5UYW1hbmhvKTsgb3JpZ2VtICQoJHBhYy5PcmlnZW0pOyBkZXN0aW5vICQoJGUuRGVzdGlubyk7IgogICAgICAgICAgICAkbGluaGFzICs9ICIgICAgICAgICAgIGxpY2Vuw6dhICckKCRwYWMuTGljZW5jYSknICgkKCRwYWMuTGljZW5jYVVybCkpIGUgYSBjYWl4YSAnTGkgZSBhY2VpdG8nLiBTZW0gbyBhY2VpdGUsIG7Do28gYmFpeGEuIgogICAgICAgICAgICAkbGluaGFzICs9ICIgIEJhaXhhcmlhOiAkKCRlLkNvbWFuZG8pICAgKG9jdWx0bzsgc2HDrWRhIG51bSByZWdpc3RybyB0ZW1wb3LDoXJpbykiCiAgICAgICAgICAgICRsaW5oYXMgKz0gIiAgQ29uZmVyZTogU0hBLTI1NiBmaXhvJChpZiAoJHBhYy5JZCAtZXEgJ3N0cmVhbWxpbmUnKSB7JyBkbyB6aXAgZSd9KSBkZSBjYWRhIERMTCArIGFzc2luYXR1cmEgQXV0aGVudGljb2RlIGRlICckKCRwYWMuQXNzaW5hbnRlKSc7IHNlIGZhbGhhciwgbyBzY3JpcHQgYXBhZ2EgYSBwYXN0YSBiaW4kKGlmICgkTC5UaXBvIC1lcSAnbG9jYWwnKSB7JyBlIG8gbGF1bmNoZXIgYXBhZ2EgbyB6aXAgYmFpeGFkbyd9KSBlIG1vc3RyYSBvIGVycm8uIgogICAgICAgIH0KICAgICAgICAkbGluaGFzICs9ICdSZWRlOiAgICAgbmVuaHVtYSBuZXN0YSBzaW11bGHDp8OjbzsgbyBkb3dubG9hZCBzw7MgYWNvbnRlY2UgcGVsbyBib3TDo28sIGRlcG9pcyBkbyBhY2VpdGUuJwogICAgICAgIHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIgogICAgfQogICAgaWYgKCRvLk1vZG8gLWVxICdwcmVwYXJhcicpIHsKICAgICAgICBpZiAoJEwuVGlwbyAtbmUgJ2xvY2FsJykgewogICAgICAgICAgICAkZSA9IEdldC1QcmVwYXJvICcnICcnCiAgICAgICAgICAgICRsaW5oYXMgKz0gIkVzdGFkbzogICAkKEdldC1UZXh0b1ByZXBhcm8gJGUpIgogICAgICAgICAgICBpZiAoLW5vdCAkTC5UZW1QcmVwYXJhciAtb3IgLW5vdCAkZS5Qb2RlKSB7IHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIiB9CiAgICAgICAgICAgICRsaW5oYXMgKz0gIkJvdMOjbzogICAgcG93ZXJzaGVsbCAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtUHJlcGFyYXJKb2dvIGluaWNpYXIgICAob2N1bHRvOyAwIGNvbWXDp291LCAzIHNlbSBwYXN0YXMsIDQgbWVkacOnw6NvL2pvZ28sIDUgasOhIHJvZGFuZG8pIgogICAgICAgICAgICAkbGluaGFzICs9ICJQYXVzYXI6ICAgcG93ZXJzaGVsbCAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtUHJlcGFyYXJKb2dvIHBhdXNhciIKICAgICAgICAgICAgJGxpbmhhcyArPSAiSmFuZWxhOiAgIGFjb21wYW5oYSAnLVByZXBhcmFySm9nbyBlc3RhZG8nIGEgY2FkYSB+MiBzIChldGFwYSwgZmVpdG9zL3RvdGFsLCB0ZW1wbyk7IG8gbGF1bmNoZXIgbsOjbyByb2RhIG8gZXhlIG5lbSBtZXhlIG5vIGNhY2hlIGRvIGtpdCIKICAgICAgICAgICAgJGxpbmhhcyArPSAiRXRhcGFzOiAgIHNoYWRlcnMkKGlmICgkZS5IaXN0b3JpY28pIHsnICsgd2FybSAtLXVzZWQgKGjDoSBoaXN0w7NyaWNvKSd9IGVsc2UgeycgKHdhcm0gc8OzIHF1YW5kbyBob3V2ZXIgcGFydGlkYXMpJ30pOyBleGUgJCgkZS5Ob21lKSAkKGlmICgkZS5TaGEpIHskZS5TaGEuU3Vic3RyaW5nKDAsIFtNYXRoXTo6TWluKDE2LCAkZS5TaGEuTGVuZ3RoKSkgKyAn4oCmJ30pIgogICAgICAgICAgICByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIKICAgICAgICB9CiAgICAgICAgJGMgPSBHZXQtQ2hhbWFkYSAkbzsgJGUgPSBHZXQtUHJlcGFybyAkYy5FeGUgJGMuQnVpbGQKICAgICAgICAkbGluaGFzICs9ICJFeGU6ICAgICAgJCgkYy5FeGUpICAoJCgkYy5CdWlsZCk7IFNIQS0yNTYgJChpZiAoJGUuU2hhKSB7JGUuU2hhLlN1YnN0cmluZygwLCAxNikgKyAn4oCmJ30gZWxzZSB7Jz8nfSkpIgogICAgICAgICRsaW5oYXMgKz0gIkVzdGFkbzogICAkKEdldC1UZXh0b1ByZXBhcm8gJGUpIgogICAgICAgIGlmICgtbm90ICRlLlBvZGUpIHsgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iIH0KICAgICAgICAkbGluaGFzICs9ICJDYWNoZTogICAgJCgkTC5DYWNoZURpcikgICAoaGlzdMOzcmljbyBkZSBwYXJ0aWRhczogJChpZiAoJGUuSGlzdG9yaWNvKSB7J3NpbSd9IGVsc2Ugeyduw6NvJ30pKSIKICAgICAgICAkbGluaGFzICs9ICJUcmluY286ICAgcGVnYSAkKCRMLlRyaW5jbykgYW50ZXMgKHPDsyBzZSBsaXZyZSBlIHNlbSB2aWN0b3J5LmV4ZSB2aXZvKTsgc29sdGEgYW8gdGVybWluYXIgb3UgcGF1c2FyIgogICAgICAgICRsaW5oYXMgKz0gJ0FtYmllbnRlOiBzw7MgVklDVE9SWV9DQUNIRV9ESVIgZSBWSUNUT1JZX0dBTUVfRElSIChuZW5odW1hIFZJQ1RPUllfKiBoZXJkYWRhKTsgcHJpb3JpZGFkZSBhYmFpeG8gZG8gbm9ybWFsJwogICAgICAgICRuID0gMQogICAgICAgIGZvcmVhY2ggKCRldCBpbiBHZXQtUGxhbm9QcmVwYXJvICRlKSB7CiAgICAgICAgICAgICRsaW5oYXMgKz0gIkV0YXBhICR7bn06ICAmICckKCRjLkV4ZSknICQoKEdldC1BcmdzRXRhcGEgJGV0KSAtam9pbiAnICcpICAgJChpZiAoJGV0IC1lcSAnc2hhZGVycycpIHsiKHRyYWR1eiB+JCgkZS5Ub3RhbFNoYWRlcnMpIHNoYWRlcnM7IH4yIG1pbiBhcXVpKSJ9IGVsc2UgeycocGlwZWxpbmVzIHF1ZSBwYXJ0aWRhcyBhbnRlcmlvcmVzIHVzYXJhbSknfSkiOyAkbisrCiAgICAgICAgfQogICAgICAgIGlmICgtbm90ICRlLkhpc3RvcmljbykgeyAkbGluaGFzICs9ICdQdWxhOiAgICAgd2FybSAtLXVzZWQgKG8gY2FjaGUgYWluZGEgbsOjbyB0ZW0gcGFydGlkYXM7IGZpY2EgcGFyYSBkZXBvaXMgZGUgam9nYXIpJyB9CiAgICAgICAgJGxpbmhhcyArPSAiTWFyY2E6ICAgICRBcnFQcmVwYXJhZG8gIChzaGEgZG8gZXhlICsgY2FjaGU7IGV4ZSBub3ZvID0gcHJlcGFyYXIgZGUgbm92bykiCiAgICAgICAgJGxpbmhhcyArPSAnUGF1c2FyOiAgIGVuY2VycmEgbyBwcm9jZXNzbyAoZSBvcyBmaWxob3MpIGUgc29sdGEgbyB0cmluY287IENvbnRpbnVhciByb2RhIGEgZXRhcGEgZGUgbm92bywgcHVsYW5kbyBvIHF1ZSBvIGNhY2hlIGrDoSB0ZW0nCiAgICAgICAgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iCiAgICB9CiAgICBpZiAoJG8uTW9kbyAtZXEgJ2FqdWRhcicpIHsKICAgICAgICAkZSA9IEdldC1Fc3RhZG9BanVkYQogICAgICAgIGlmICgtbm90ICRlLkRpc3Bvbml2ZWwpIHsgJGxpbmhhcyArPSAiSW5kaXNwb27DrXZlbDogJCgkZS5Qb3JxdWUpLiI7IHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIiB9CiAgICAgICAgJGxpbmhhcyArPSAiRXN0YWRvOiAgICQoJGUuVGV4dG8pJChpZiAoJGUuRXJybykgeyIgKMO6bHRpbW8gZXJybzogJCgkZS5FcnJvKSkifSkiCiAgICAgICAgJGFjYW8gPSBpZiAoJEFqdWRhKSB7ICRBanVkYSB9IGVsc2UgeyAkZS5BY2FvIH0KICAgICAgICBpZiAoJGFjYW8gLWVxICdlbnRyYXInIC1hbmQgJGUuTm92bykgewogICAgICAgICAgICAkbGluaGFzICs9ICJDbGFzc2U6ICAgZXN0ZSBQQyBhaW5kYSBuw6NvIHBhcnRpY2lwYSAoc2VtIHRva2VuKS4gJ0VudHJhciBuYSBmaWxhJyBhYnJlIGEgdGVsYSAnJFR4dEFiZXJ0b1RpdHVsbycgY29tIFtQYXJ0aWNpcGFyXSBbVGVuaG8gdW0gY29udml0ZV0gW0Fnb3JhIG7Do29dLiIKICAgICAgICAgICAgJGxpbmhhcyArPSAoJFR4dEFiZXJ0byAtc3BsaXQgImByYG4iIHwgV2hlcmUtT2JqZWN0IHsgJF8gfSB8IEZvckVhY2gtT2JqZWN0IHsgIiAgfCAkXyIgfSkKICAgICAgICAgICAgJGFjYW8gPSAncGFydGljaXBhcicKICAgICAgICB9CiAgICAgICAgc3dpdGNoICgkYWNhbykgewogICAgICAgICAgICAncGFydGljaXBhcicgIHsKICAgICAgICAgICAgICAgIGlmICgtbm90ICRMLlRlbUFicmlyKSB7ICRsaW5oYXMgKz0gJ1BhcnRpY2lwYXI6IGVzdGUga2l0IG7Do28gdGVtIG8gbW9kbyBzZW0gY29udml0ZSAocHJlY2lzYSBkbyBraXQgMTgpLic7IGJyZWFrIH0KICAgICAgICAgICAgICAgICRsaW5oYXMgKz0gIlBhc3RhczogICAkKGlmICgkZS5QYXN0YXMpIHsnam9nbyBlIHRyYWJhbGhvIGrDoSBjb25maWd1cmFkb3Mgbm8ga2l0J30gZWxzZSB7J2ZhbHRhbTogYSBqYW5lbGEgcGVkZSBhIHBhc3RhIGRvIGpvZ28gYW50ZXMgKHRyYWJhbGhvID0gcGFkcsOjbyBkbyBraXQpJ30pIgogICAgICAgICAgICAgICAgJHBqID0gaWYgKCRKb2dvKSB7ICRKb2dvIH0gZWxzZWlmICgkZS5QYXN0YXMpIHsgJycgfSBlbHNlIHsgJzxwYXN0YSBlc2NvbGhpZGEgbmEgamFuZWxhPicgfQogICAgICAgICAgICAgICAgaWYgKCRKb2dvIC1hbmQgLW5vdCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAoSm9pbi1QYXRoICRKb2dvICRKb2dvRXhlKSkpIHsgJGxpbmhhcyArPSAiUGFydGljaXBhcjogcmVjdXNhZG8gYW50ZXMgZGUgY2hhbWFyIG8ga2l0OiAnJEpvZ28nIG7Do28gdGVtIG8gJEpvZ29FeGUuIjsgYnJlYWsgfQogICAgICAgICAgICAgICAgJGxpbmhhcyArPSAiUGFydGljaXBhcjogcG93ZXJzaGVsbCAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtQWdlbnRlIGFicmlyJChpZiAoJHBqKSB7IiAtSm9nbyAnJHBqJyJ9KSAgIChvY3VsdG87ICQoaWYgKCRwaikgeyJvIGxhdW5jaGVyIGNvbmZlcmUgbyAkSm9nb0V4ZSBuYSBwYXN0YTsgIn0pc2VtIC1UcmFiYWxobyA9IHBhZHLDo28gZG8ga2l0KSIKICAgICAgICAgICAgICAgICRsaW5oYXMgKz0gJ1Jlc3VsdGFkbzogc2HDrWRhIDAgPSBuYSBmaWxhOyAzID0gZmFsdGEgYSBwYXN0YSBkbyBqb2dvOyA0ID0gaW5zY3Jpw6fDtWVzIHNlbSBjb252aXRlIGZlY2hhZGFzOyA1ID0gbGlzdGEgZGUgZXNwZXJhIChvIGtpdCB0ZW50YSBkZSBub3ZvIGEgY2FkYSAzMCBtaW4pJwogICAgICAgICAgICAgICAgJGxpbmhhcyArPSAiQ29udml0ZTogIGJvdMOjbyAnVGVuaG8gdW0gY29udml0ZScgPSBTdGFydC1Qcm9jZXNzICckKCRMLkNtZEluaWNpYXIpJyIKICAgICAgICAgICAgfQogICAgICAgICAgICAnY29udml0ZScgICAgIHsgJGxpbmhhcyArPSAiQ29udml0ZTogIFN0YXJ0LVByb2Nlc3MgJyQoJEwuQ21kSW5pY2lhciknICAgKGNvbnNvbGUgZG8ga2l0OiBwYXN0YXMgZSBjb252aXRlKSIgfQogICAgICAgICAgICAnZW50cmFyJyAgICAgIHsgaWYgKC1ub3QgJGUuQ29uZmlndXJhZG8pIHsgJGxpbmhhcyArPSAiRW50cmFyOiAgIFN0YXJ0LVByb2Nlc3MgJyQoJEwuQ21kSW5pY2lhciknICAgKHByaW1laXJhIGNvbmZpZ3VyYcOnw6NvIG5vIGNvbnNvbGUgZG8ga2l0KSIgfQogICAgICAgICAgICAgICAgICAgICAgICAgICAgZWxzZSB7ICRsaW5oYXMgKz0gIkVudHJhcjogICBwb3dlcnNoZWxsIC1GaWxlICckKCRMLldvcmtlciknIC1BZ2VudGUgbGlnYXIgICAobyBraXQgYWJyZSBvIGFnZW50ZSBtaW5pbWl6YWRvLCBpZ3VhbCBhbyBpbmljaWFyLmNtZCkiIH0gfQogICAgICAgICAgICAnc2FpcicgICAgICAgIHsgJGxpbmhhcyArPSAiU2FpcjogICAgIHBvd2Vyc2hlbGwgLUZpbGUgJyQoJEwuV29ya2VyKScgLUFnZW50ZSBkZXNsaWdhciAgIChsaW1wbzogJChpZiAoJGUuTWVkaW5kbykgeyd0ZXJtaW5hIGEgbWVkacOnw6NvIGF0dWFsLCBlbnZpYSBvIHJlc3VsdGFkbyBlIHNhaSBzb3ppbmhvJ30gZWxzZSB7J3NhaSBlbSB+MSBzJ30pKSIgfQogICAgICAgICAgICAnY29udGludWFyJyAgIHsgJGxpbmhhcyArPSAiQ29udGludWFyOiBwb3dlcnNoZWxsIC1GaWxlICckKCRMLldvcmtlciknIC1BZ2VudGUgbGlnYXIgICAoY2FuY2VsYSBhIHNhw61kYTsgc2VndWUgbmEgZmlsYSkiIH0KICAgICAgICAgICAgJ3BhcmFyLWFnb3JhJyB7ICRsaW5oYXMgKz0gIlBhcmFyIGFnb3JhOiBwb3dlcnNoZWxsIC1GaWxlICckKCRMLldvcmtlciknIC1BZ2VudGUgcGFyYXItYWdvcmEgICAoc8OzIGNvbSBjb25maXJtYcOnw6NvOiBmZWNoYSBvIGpvZ28sIGEgbWVkacOnw6NvIGVtIGFuZGFtZW50byDDqSBkZXNjYXJ0YWRhIGUgYSB0YXJlZmEgdm9sdGEgcGFyYSBhIGZpbGEpIiB9CiAgICAgICAgICAgIGRlZmF1bHQgICAgICAgeyAkbGluaGFzICs9ICdCb3TDo286ICAgIGFndWFyZGFuZG8gbyBraXQgdGVybWluYXIgZGUgcGFyYXInIH0KICAgICAgICB9CiAgICAgICAgaWYgKCRlLlBvZGVQYXJhckFnb3JhIC1hbmQgJGFjYW8gLW5lICdwYXJhci1hZ29yYScpIHsgJGxpbmhhcyArPSAiVGFtYsOpbTogICBib3TDo28gJ1BhcmFyIGFnb3JhJyA9IC1BZ2VudGUgcGFyYXItYWdvcmEgKGNvbSBjb25maXJtYcOnw6NvOyBkZXNjYXJ0YSBhIG1lZGnDp8OjbyBlbSBhbmRhbWVudG8pIiB9CiAgICAgICAgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iCiAgICB9CiAgICBpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgewogICAgICAgICRmID0gR2V0LU1wRmFsdGE7IGlmICgkZikgeyAkbGluaGFzICs9ICJJbmRpc3BvbsOtdmVsOiAkZi4iOyByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIgfQogICAgICAgIGlmICgkby5Ob21lIC1ub3RtYXRjaCAkUmVnZXhOb21lKSB7ICRsaW5oYXMgKz0gIk5vbWUgaW52w6FsaWRvOiAnJCgkby5Ob21lKScgKDEgYSAyNCBsZXRyYXMgc2VtIGFjZW50bywgbsO6bWVyb3MsIGVzcGHDp28sIF8gb3UgLSkuIjsgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iIH0KICAgICAgICAkbGluaGFzICs9ICJOb21lOiAgICAgJCgkby5Ob21lKSI7ICRsaW5oYXMgKz0gIkF2aXNvOiAgICAkVHh0UmVkZU1wIgogICAgfQogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7CiAgICAgICAgJGtvID0gVGVzdC1LaXRPcGNvZXMKICAgICAgICAkbGluaGFzICs9ICJBYnJlOiAgICAgcG93ZXJzaGVsbCAtTm9Qcm9maWxlIC1FeGVjdXRpb25Qb2xpY3kgQnlwYXNzIC1GaWxlICckKCRMLldvcmtlciknIC1Kb2dhciQoaWYgKCRvLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsiIC1PbmxpbmUgLU5vbWVPbmxpbmUgJyQoJG8uTm9tZSknIn0pJChpZiAoJGtvKSB7JyAnICsgKChHZXQtQXJnc09wY29lc0tpdCAkbykgLWpvaW4gJyAnKX0pICAgKGphbmVsYSBkZSBjb25zb2xlIGRvIGtpdCkiCiAgICAgICAgaWYgKCRrbykgewogICAgICAgICAgICAkayA9IEdldC1PcGNvZXNLaXQKICAgICAgICAgICAgJGxpbmhhcyArPSAiVmVyc8OjbzogICAkKCRrLmV4ZSkgKHZlbSBkbyBzZXJ2aWRvciBkbyBraXQsIGNvbmZlcmlkYSBwb3IgaGFzaCBlIGFzc2luYXR1cmEpOyBvcMOnw7VlcyBlc2NvbGhpZGFzIGFxdWksIHZhbGlkYWRhcyBkZSBub3ZvIHBlbG8ga2l0IgogICAgICAgICAgICAkbGluaGFzICs9ICJBY2VpdGE6ICAgY29uc29sZSAkKEAoJGsuYWNlaXRhLmNvbnNvbGUpIC1qb2luICcvJyk7IGltYWdlbSAkKEAoJGsuYWNlaXRhLnVwc2NhbGluZykgLWpvaW4gJy8nKTsgUlQgJChpZiAoJGsuYWNlaXRhLnJ0KSB7J3NpbSd9IGVsc2Ugeyduw6NvJ30pOyBGRyAkKGlmICgkay5hY2VpdGEuZmcpIHsnc2ltJ30gZWxzZSB7J27Do28nfSk7IG1vdXNlIGUgdGVjbGFkbyAkKGlmICgkay5hY2VpdGEubW5rKSB7J3NpbSd9IGVsc2Ugeyduw6NvJ30pIgogICAgICAgICAgICBmb3JlYWNoICgkbiBpbiAkci5Ob3RhcykgeyAkbGluaGFzICs9ICJBanVzdGU6ICAgJG4iIH0KICAgICAgICB9IGVsc2UgeyAkbGluaGFzICs9ICdWZXJzw6NvL29ww6fDtWVzOiBhcyBtYXJjYWRhcyBwYXJhIGpvZ2FyIG5vIHNlcnZpZG9yIGRvIGtpdCAoL2FwaS9qb2dhdmVsKSwgY29uZmVyaWRhcyBwb3IgaGFzaCBlIGFzc2luYXR1cmEuJyB9CiAgICAgICAgJGF2ID0gR2V0LUF2aXNvSGRkOyBpZiAoJGF2KSB7ICRsaW5oYXMgKz0gIkF2aXNvOiAgICAkYXYiIH0KICAgICAgICAkbGluaGFzICs9ICJSZWRlOiAgICAgJFR4dEtpdFNlcnZpZG9yIgogICAgICAgIHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIgogICAgfQogICAgJGMgPSBHZXQtQ2hhbWFkYSAkbwogICAgJGxpbmhhcyArPSBAKCJFeGU6ICAgICAgJCgkYy5FeGUpIiwgIkJ1aWxkOiAgICAkKCRjLkJ1aWxkKSIsICJDb25zb2xlOiAgJCgkYy5Db25zb2xlKSIsICJTb206ICAgICAgJChpZiAoJGMuQ29tU29tKSB7J2xpZ2FkbyAoLUNvbVNvbSknfSBlbHNlIHsnbXVkbyd9KSIpCiAgICAkbGluaGFzICs9ICJDb21hbmRvOiAgJiAkKCRMLlRlc3RhcikgLVNlbVRlY2xhcyQoaWYgKCRjLkNvbVNvbSkgeycgLUNvbVNvbSd9KSAtU2VndW5kb3MgMTQ0MDAgLU5vbWUgJ2pvZ28tdXN1YXJpby1sYXVuY2hlcicgLUNvbnNvbGUgJyQoJGMuQ29uc29sZSknIC1FeGUgJyQoJGMuRXhlKScgLUV4dHJhIGAkeiAtUHJpbnQgQCgpIgogICAgaWYgKCRvLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsgJGxpbmhhcyArPSAiRGVwb2lzOiAgIHF1YW5kbyBvIHZpY3RvcnkuZXhlIGNhcnJlZ2FyIGEgaW1hZ2VtIGRvIGpvZ286ICYgJyQoJEwuTXBTY3JpcHQpJyAtTm9tZSAnJCgkby5Ob21lKScgICAoc2VncmVkbyBsaWRvIHBlbG8gcHLDs3ByaW8gc2NyaXB0OyBsb2cgZW0gJCgkTC5NcExvZykpIiB9CiAgICBmb3JlYWNoICgkbiBpbiAkci5Ob3RhcykgeyAkbGluaGFzICs9ICJBanVzdGU6ICAgJG4iIH0KICAgICRhdiA9IEdldC1Bdmlzb0hkZDsgaWYgKCRhdikgeyAkbGluaGFzICs9ICJBdmlzbzogICAgJGF2IiB9CiAgICAkbGluaGFzICs9ICJWYXJpw6F2ZWlzICgkKCRjLkV4dHJhLkNvdW50KSk6IgogICAgJGxpbmhhcyArPSAoJGMuRXh0cmEuS2V5cyB8IFNvcnQtT2JqZWN0IHwgRm9yRWFjaC1PYmplY3QgeyAiICAkXz0kKCRjLkV4dHJhWyRfXSkiIH0pCiAgICAkbGluaGFzIC1qb2luICJgcmBuIgp9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gdHJpbmNvIChsYXlvdXQgbG9jYWwpCmZ1bmN0aW9uIEdldC1FeGVjdXRvciB7CiAgICBAKEdldC1DaW1JbnN0YW5jZSBXaW4zMl9Qcm9jZXNzIC1GaWx0ZXIgIk5hbWU9J3Bvd2Vyc2hlbGwuZXhlJyIgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfAogICAgICAgIFdoZXJlLU9iamVjdCB7ICRfLkNvbW1hbmRMaW5lIC1saWtlICcqbGF1bmNoZXIucHMxKi1FeGVjdXRhcionIC1hbmQgJF8uUHJvY2Vzc0lkIC1uZSAkUElEIH0pCn0KIyBUcmluY28gcXVlIGVzdGUgbGF1bmNoZXIgZGVpeG91IHBhcmEgdHLDoXMgKGphbmVsYSBmZWNoYWRhIG5vIFgpOiBzZW0gam9nbyBlIHNlbSBleGVjdXRvciB2aXZvcywgw6kgbm9zc28gZSBwb2RlIHNhaXIuCmZ1bmN0aW9uIENsZWFyLVRyaW5jb1ZlbGhvIHsKICAgICR0ID0gR2V0LUNvbnRlbnQgJEwuVHJpbmNvIC1SYXcgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUKICAgIGlmICgkdCAtbGlrZSAiJE1hcmNhKiIgLWFuZCAtbm90IChHZXQtUHJvY2VzcyB2aWN0b3J5IC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlKSAtYW5kIC1ub3QgKEdldC1FeGVjdXRvcikpIHsgUmVtb3ZlLUl0ZW0gJEwuVHJpbmNvIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlIH0KfQojIERldm9sdmUgJycgc2UgcGVnb3UgbyB0cmluY28gKGNvbSBvIHRva2VuIGRlbnRybyksIHNlbsOjbyBvIG1vdGl2by4KZnVuY3Rpb24gTG9jay1QbGFjYSgkdG9rKSB7CiAgICBDbGVhci1UcmluY29WZWxobwogICAgaWYgKEdldC1Qcm9jZXNzIHZpY3RvcnkgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpIHsgcmV0dXJuICdPIGpvZ28gKHZpY3RvcnkuZXhlKSBqw6EgZXN0w6EgYWJlcnRvIOKAlCBwb2RlIHNlciB2b2PDqiBqb2dhbmRvIG91IHVtIHRlc3RlIGRlIG91dHJhIHNlc3PDo28uIEZlY2hlLW8gb3UgZXNwZXJlIHRlcm1pbmFyLicgfQogICAgaWYgKFRlc3QtUGF0aCAkTC5UcmluY28pIHsgcmV0dXJuICJBIHBsYWNhIGVzdMOhIHJlc2VydmFkYSBwb3Igb3V0cm8gdGVzdGU6YHJgbiQoKEdldC1Db250ZW50ICRMLlRyaW5jbyAtUmF3IC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlKS5UcmltKCkpYHJgbkVzcGVyZSB0ZXJtaW5hciBlIHRlbnRlIGRlIG5vdm8uIiB9CiAgICB0cnkgeyBOZXctSXRlbSAtSXRlbVR5cGUgRmlsZSAkTC5UcmluY28gLVZhbHVlICIkTWFyY2EgZGVzZGUgJChHZXQtRGF0ZSAtRm9ybWF0ICdkZC9NTSBISDptbScpIFskdG9rXSIgLUVycm9yQWN0aW9uIFN0b3AgfCBPdXQtTnVsbDsgcmV0dXJuICcnIH0KICAgIGNhdGNoIHsgcmV0dXJuICdPdXRyYSBzZXNzw6NvIHJlc2Vydm91IGEgcGxhY2EgYWdvcmEgbWVzbW8uIFRlbnRlIGRlIG5vdm8gZW0gaW5zdGFudGVzLicgfQp9CmZ1bmN0aW9uIFRlc3QtVHJpbmNvTWV1KCR0b2spIHsgJHQgPSBHZXQtQ29udGVudCAkTC5UcmluY28gLVJhdyAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZTsgW2Jvb2xdKCR0IC1hbmQgJHQuU3RhcnRzV2l0aCgkTWFyY2EpIC1hbmQgJHQuQ29udGFpbnMoIlskdG9rXSIpKSB9ICAgIyBDb250YWluczogJ1snIMOpIGN1cmluZ2Egbm8gLWxpa2UKZnVuY3Rpb24gVW5sb2NrLVBsYWNhKCR0b2spIHsgaWYgKFRlc3QtVHJpbmNvTWV1ICR0b2spIHsgUmVtb3ZlLUl0ZW0gJEwuVHJpbmNvIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlIH0gfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IGRvd25sb2FkIGRlIGNvbXBvbmVudGUgKHPDsyBkZXBvaXMgZG8gYWNlaXRlIG5hIGphbmVsYSkKIyBEZXZvbHZlICcnIHNlIGluaWNpb3UgKG8gcmVsw7NnaW8gZGEgamFuZWxhIGFjb21wYW5oYSAkc2NyaXB0OkJhaXhhbmRvKSwgc2Vuw6NvIGEgbWVuc2FnZW0uCmZ1bmN0aW9uIFN0YXJ0LUJhaXhhcihbc3RyaW5nXSRpZCkgewogICAgaWYgKCRzY3JpcHQ6QmFpeGFuZG8pIHsgcmV0dXJuICdKw6EgdGVtIHVtIGRvd25sb2FkIGVtIGFuZGFtZW50bzsgZXNwZXJlIGVsZSB0ZXJtaW5hci4nIH0KICAgICRzY3JpcHQ6UGFjQ2FjaGUgPSAkbnVsbDsgJGUgPSAoR2V0LUVzdGFkb1BhY290ZXMpWyRpZF0KICAgIGlmICgkZS5BcGxpY2EpIHsgcmV0dXJuICJOw6NvIHNlIGFwbGljYSBhIGVzdGEgcGxhY2E6ICQoJGUuQXBsaWNhKS4iIH0KICAgIGlmICgtbm90ICRlLlBvZGUpIHsgcmV0dXJuICJJbmRpc3BvbsOtdmVsOiAkKCRlLlBvcnF1ZSkuIiB9CiAgICAkbG9nID0gSm9pbi1QYXRoICRlbnY6VEVNUCAibGF1bmNoZXItYmFpeGFyLSRpZC5sb2ciOyBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJGxvZyAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7ICRhID0gQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiQoJEwuV29ya2VyKWAiIiwgJy1CYWl4YXInLCAkaWQsICctQWNlaXRvTGljZW5jYScpIH0KICAgIGVsc2UgewogICAgICAgICRzY3IgPSBpZiAoJGlkIC1lcSAnc3RyZWFtbGluZScpIHsgJEwuQmFpeGFyU3RyZWFtbGluZSB9IGVsc2UgeyAkTC5CYWl4YXJGaWRlbGl0eUZYIH0KICAgICAgICAkYSA9IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkc2NyYCIiLCAnLURlc3Rpbm8nLCAiYCIkKCRlLkRlc3Rpbm8pYCIiKQogICAgfQogICAgdHJ5IHsgJHAgPSBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1XaW5kb3dTdHlsZSBIaWRkZW4gLVdvcmtpbmdEaXJlY3RvcnkgJGVudjpURU1QIC1Bcmd1bWVudExpc3QgJGEgLVJlZGlyZWN0U3RhbmRhcmRPdXRwdXQgJGxvZyAtUGFzc1RocnUgLUVycm9yQWN0aW9uIFN0b3AgfQogICAgY2F0Y2ggeyByZXR1cm4gIkZhbGhvdSBhbyBpbmljaWFyIG8gZG93bmxvYWQ6ICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIiB9CiAgICB0cnkgeyBbdm9pZF0kcC5IYW5kbGUgfSBjYXRjaCB7fSAgICMgc2VtIGd1YXJkYXIgbyBIYW5kbGUgbyBQUyA1LjEgcGVyZGUgbyBFeGl0Q29kZQogICAgJHNjcmlwdDpCYWl4YW5kbyA9IFtwc2N1c3RvbW9iamVjdF1AeyBJZCA9ICRpZDsgUHJvYyA9ICRwOyBMb2cgPSAkbG9nOyBEZXN0aW5vID0gJGUuRGVzdGlubyB9CiAgICAnJwp9CiMgQ2hhbWFkbyBxdWFuZG8gbyBwcm9jZXNzbyBkbyBkb3dubG9hZCB0ZXJtaW5hLiBEZXZvbHZlIGEgbWVuc2FnZW0gZmluYWwgKG9rIG91IG8gZXJybykuCmZ1bmN0aW9uIENvbXBsZXRlLUJhaXhhciB7CiAgICAkYiA9ICRzY3JpcHQ6QmFpeGFuZG87ICRzY3JpcHQ6QmFpeGFuZG8gPSAkbnVsbDsgJHNjcmlwdDpQYWNDYWNoZSA9ICRudWxsCiAgICBSZXF1ZXN0LU9wY29lc0tpdCAgICMgdW0gY29tcG9uZW50ZSBub3ZvIHBvZGUgbGliZXJhciBETFNTL0ZHOiBvIGtpdCByZWZheiBhIGxpc3RhIGRlIG9ww6fDtWVzCiAgICAkcGFjID0gJFBhY290ZXNbJGIuSWRdOyAkYyA9ICRiLlByb2MuRXhpdENvZGUKICAgICRvZW0gPSBbVGV4dC5FbmNvZGluZ106OkdldEVuY29kaW5nKFtHbG9iYWxpemF0aW9uLkN1bHR1cmVJbmZvXTo6Q3VycmVudEN1bHR1cmUuVGV4dEluZm8uT0VNQ29kZVBhZ2UpCiAgICAkdWx0ID0gJyc7IHRyeSB7ICR1bHQgPSBAKFtJTy5GaWxlXTo6UmVhZEFsbExpbmVzKCRiLkxvZywgJG9lbSkgfCBXaGVyZS1PYmplY3QgeyAkXy5UcmltKCkgfSkgfCBTZWxlY3QtT2JqZWN0IC1MYXN0IDEgfSBjYXRjaCB7fQogICAgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICRiLkxvZyAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgaWYgKCRjIC1lcSAwKSB7CiAgICAgICAgJGUgPSAoR2V0LUVzdGFkb1BhY290ZXMpWyRiLklkXQogICAgICAgIGlmICgkZS5Fc3RhZG8gLWVxICdvaycpIHsgcmV0dXJuICIkKCRwYWMuTm9tZSkgJCgkcGFjLlZlcnNhbykgaW5zdGFsYWRvIGUgY29uZmVyaWRvLiIgfQogICAgICAgIHJldHVybiAiTyBkb3dubG9hZCB0ZXJtaW5vdSwgbWFzIGEgY29uZmVyw6puY2lhIGRvIGxhdW5jaGVyIG7Do28gcGFzc291ICgkKCRlLkVzdGFkbykpLiBUZW50ZSBkZSBub3ZvLiIKICAgIH0KICAgIGlmICgkTC5UaXBvIC1lcSAnbG9jYWwnKSB7CiAgICAgICAgIyBPIHNjcmlwdCBqw6EgYXBhZ2EgYSBwYXN0YSBiaW4gcXVhbmRvIGFsZ28gbsOjbyBiYXRlOyBhcXVpIHNvbWUgdGFtYsOpbSBvIHppcCBxdWUgcG9zc2EgdGVyIGZpY2FkbyBwZWxhIG1ldGFkZS4KICAgICAgICBHZXQtQ2hpbGRJdGVtIC1MaXRlcmFsUGF0aCAkYi5EZXN0aW5vIC1GaWx0ZXIgJ3N0cmVhbWxpbmUtc2RrLSouemlwJyAtRmlsZSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSB8IFJlbW92ZS1JdGVtIC1Gb3JjZSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgICAgICRiaW4gPSBKb2luLVBhdGggJGIuRGVzdGlubyAnYmluJzsgaWYgKChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRiaW4pIC1hbmQgKEdldC1Fc3RhZG9QYWNvdGVzKVskYi5JZF0uRXN0YWRvIC1uZSAnb2snKSB7IFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkYmluIC1SZWN1cnNlIC1Gb3JjZSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZTsgJHNjcmlwdDpQYWNDYWNoZSA9ICRudWxsIH0KICAgIH0KICAgIHN3aXRjaCAoJGMpIHsKICAgICAgICAyIHsgJ08ga2l0IGFpbmRhIG7Do28gdGVtIHBhc3RhIGRlIHRyYWJhbGhvOiBlbnRyZSBuYSBmaWxhIGRlIHRlc3RlcyB1bWEgdmV6IChvdSBhYnJhIG8gaW5pY2lhci5jbWQpIGUgdGVudGUgZGUgbm92by4nIH0KICAgICAgICBkZWZhdWx0IHsgIk7Do28gZGV1IGNlcnRvLCBlIG5hZGEgZmljb3UgaW5zdGFsYWRvLmByYG4kKGlmICgkdWx0KSB7JHVsdH0gZWxzZSB7Iihjw7NkaWdvICRjKSJ9KSIgfQogICAgfQp9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gYcOnw7VlcwojIERldm9sdmUgJycgc2UgaW5pY2lvdSwgc2Vuw6NvIGEgbWVuc2FnZW0gcGFyYSBhIHBlc3NvYS4KZnVuY3Rpb24gU3RhcnQtQWNhbygkbykgewogICAgaWYgKCRvLk1vZG8gLWVxICdhanVkYXInKSB7CiAgICAgICAgJGUgPSBHZXQtRXN0YWRvQWp1ZGEKICAgICAgICBpZiAoLW5vdCAkZS5EaXNwb25pdmVsKSB7IHJldHVybiAiSW5kaXNwb27DrXZlbDogJCgkZS5Qb3JxdWUpLiIgfQogICAgICAgIGlmICgkby5QYXJhckFnb3JhKSB7IGlmICgtbm90ICRlLlBvZGVQYXJhckFnb3JhKSB7IHJldHVybiAnTsOjbyBow6EgbWVkacOnw6NvIHBhcmEgcGFyYXIgYWdvcmEuJyB9OyAkYWNhbyA9ICdwYXJhci1hZ29yYScgfQogICAgICAgIGVsc2VpZiAoJG8uUGFydGljaXBhciAtZXEgJ2NvbnZpdGUnKSB7IFN0YXJ0LVByb2Nlc3MgLUZpbGVQYXRoICRMLkNtZEluaWNpYXIgLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiB8IE91dC1OdWxsOyByZXR1cm4gJycgfQogICAgICAgIGVsc2VpZiAoJG8uUGFydGljaXBhciAtZXEgJ2FiZXJ0bycpIHsKICAgICAgICAgICAgIyBLaXQgMTg6IGluc2NyZXZlIGVzdGUgUEMgc2VtIGNvbnZpdGUgZSBsaWdhIG8gYWdlbnRlLiBSb2RhIG9jdWx0bzsgbyByZWzDs2dpbyBkYSBqYW5lbGEgbMOqIG8gY8OzZGlnbyBkZSBzYcOtZGEuCiAgICAgICAgICAgIGlmICgtbm90ICRMLlRlbUFicmlyKSB7IHJldHVybiAnRXN0ZSBraXQgbsOjbyB0ZW0gYSBlbnRyYWRhIHNlbSBjb252aXRlLiBVc2UgdW0gY29udml0ZSAoaW5pY2lhci5jbWQpLicgfQogICAgICAgICAgICAkYSA9IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkKCRMLldvcmtlcilgIiIsICctQWdlbnRlJywgJ2FicmlyJykKICAgICAgICAgICAgaWYgKCRvLkpvZ28pIHsKICAgICAgICAgICAgICAgIGlmICgtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoIChKb2luLVBhdGggJG8uSm9nbyAkSm9nb0V4ZSkpKSB7IHJldHVybiAiRXNzYSBwYXN0YSBuw6NvIHRlbSBvICR7Sm9nb0V4ZX06YHJgbiQoJG8uSm9nbylgcmBuRXNjb2xoYSBhIHBhc3RhIG9uZGUgbyBqb2dvIGVzdMOhIGluc3RhbGFkby4iIH0KICAgICAgICAgICAgICAgICRwaiA9ICRvLkpvZ287IGlmICgkcGouRW5kc1dpdGgoJ1wnKSkgeyAkcGogKz0gJy4nIH0gICAjICJDOlwiIGFudGVzIGRhIGFzcGFzIGVzY2FwYXJpYSBhIGFzcGFzCiAgICAgICAgICAgICAgICAkYSArPSBAKCctSm9nbycsICJgIiRwamAiIikKICAgICAgICAgICAgfQogICAgICAgICAgICAkc2NyaXB0OlByb2NBYnJpciA9IFN0YXJ0LVByb2Nlc3MgcG93ZXJzaGVsbC5leGUgLVdpbmRvd1N0eWxlIEhpZGRlbiAtV29ya2luZ0RpcmVjdG9yeSAkTC5SYWl6IC1Bcmd1bWVudExpc3QgJGEgLVBhc3NUaHJ1CiAgICAgICAgICAgIHRyeSB7IFt2b2lkXSRzY3JpcHQ6UHJvY0FicmlyLkhhbmRsZSB9IGNhdGNoIHt9ICAgIyBzZW0gZ3VhcmRhciBvIEhhbmRsZSBvIFBTIDUuMSBwZXJkZSBvIEV4aXRDb2RlCiAgICAgICAgICAgIHJldHVybiAnJwogICAgICAgIH0KICAgICAgICBlbHNlIHsKICAgICAgICAgICAgaWYgKCRlLkFjYW8gLWVxICdlbnRyYXInIC1hbmQgLW5vdCAkZS5Db25maWd1cmFkbykgeyBTdGFydC1Qcm9jZXNzIC1GaWxlUGF0aCAkTC5DbWRJbmljaWFyIC1Xb3JraW5nRGlyZWN0b3J5ICRMLlJhaXogfCBPdXQtTnVsbDsgcmV0dXJuICcnIH0gICAjIHByaW1laXJhIGNvbmZpZ3VyYcOnw6NvIG5vIGNvbnNvbGUKICAgICAgICAgICAgJGFjYW8gPSBzd2l0Y2ggKCRlLkFjYW8pIHsgJ2VudHJhcicgeyAnbGlnYXInIH0gJ2NvbnRpbnVhcicgeyAnbGlnYXInIH0gJ3NhaXInIHsgJ2Rlc2xpZ2FyJyB9IGRlZmF1bHQgeyAnJyB9IH0KICAgICAgICAgICAgaWYgKC1ub3QgJGFjYW8pIHsgcmV0dXJuICdPIGtpdCBlc3TDoSB0ZXJtaW5hbmRvIGRlIHBhcmFyOyBlc3BlcmUgYWxndW5zIHNlZ3VuZG9zLicgfQogICAgICAgIH0KICAgICAgICBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1XaW5kb3dTdHlsZSBIaWRkZW4gLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiAtQXJndW1lbnRMaXN0IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkKCRMLldvcmtlcilgIiIsICctQWdlbnRlJywgJGFjYW8pIHwgT3V0LU51bGwKICAgICAgICByZXR1cm4gJycKICAgIH0KICAgIGlmICgkby5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7CiAgICAgICAgJGYgPSBHZXQtTXBGYWx0YTsgaWYgKCRmKSB7IHJldHVybiAiTXVsdGlwbGF5ZXIgaW5kaXNwb27DrXZlbDogJGYuIiB9CiAgICAgICAgaWYgKCRvLk5vbWUgLW5vdG1hdGNoICRSZWdleE5vbWUpIHsgcmV0dXJuICdFc2NvbGhhIHVtIG5vbWUgZGUgMSBhIDI0IGNhcmFjdGVyZXM6IGxldHJhcyBzZW0gYWNlbnRvLCBuw7ptZXJvcywgZXNwYcOnbywgXyBvdSAtLicgfQogICAgfQogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7CiAgICAgICAgIyBPIHdvcmtlciBjb25mZXJlIHNlIG8gam9nbyBqw6EgZXN0w6EgYWJlcnRvIGUgZXNwZXJhIGEgbWVkacOnw6NvIGVtIGN1cnNvOyBhIGphbmVsYSBkZSBjb25zb2xlIGRlbGUgbW9zdHJhIG8gcHJvZ3Jlc3NvLgogICAgICAgICRhID0gQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiQoJEwuV29ya2VyKWAiIiwgJy1Kb2dhcicpCiAgICAgICAgaWYgKCRvLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsgJGEgKz0gQCgnLU9ubGluZScsICctTm9tZU9ubGluZScsICJgIiQoJG8uTm9tZSlgIiIpIH0KICAgICAgICBpZiAoVGVzdC1LaXRPcGNvZXMpIHsgJGEgKz0gR2V0LUFyZ3NPcGNvZXNLaXQgJG8gfQogICAgICAgIFN0YXJ0LVByb2Nlc3MgcG93ZXJzaGVsbC5leGUgLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiAtQXJndW1lbnRMaXN0ICRhIHwgT3V0LU51bGwKICAgICAgICByZXR1cm4gJycKICAgIH0KICAgICRjID0gR2V0LUNoYW1hZGEgJG8KICAgIGlmICgtbm90IChUZXN0LVBhdGggJGMuRXhlKSkgeyByZXR1cm4gIk7Do28gYWNoZWkgbyBqb2dvIGVtOmByYG4kKCRjLkV4ZSkiIH0KICAgICR0b2sgPSBbZ3VpZF06Ok5ld0d1aWQoKS5Ub1N0cmluZygnTicpLlN1YnN0cmluZygwLCA4KQogICAgJG0gPSBMb2NrLVBsYWNhICR0b2s7IGlmICgkbSkgeyByZXR1cm4gJG0gfQogICAgJGEgPSBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJFBTQ29tbWFuZFBhdGhgIiIsICctRXhlY3V0YXInLCAnLVRva2VuJywgJHRvaykKICAgIGZvcmVhY2ggKCRrIGluICRQYWRyYW8uS2V5cykgeyBpZiAoJGsgLW5lICdOb21lJykgeyAkYSArPSBAKCItJGsiLCAkb1ska10pIH0gfQogICAgaWYgKCRvLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsgJGEgKz0gQCgnLU5vbWUnLCAiYCIkKCRvLk5vbWUpYCIiKSB9CiAgICB0cnkgeyBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1Bcmd1bWVudExpc3QgJGEgLVdpbmRvd1N0eWxlIE1pbmltaXplZCAtRXJyb3JBY3Rpb24gU3RvcCB8IE91dC1OdWxsIH0KICAgIGNhdGNoIHsgVW5sb2NrLVBsYWNhICR0b2s7IHJldHVybiAiRmFsaG91IGFvIGFicmlyOiAkKCRfLkV4Y2VwdGlvbi5NZXNzYWdlKSIgfQogICAgJycKfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IGxpbmhhIGRlIGNvbWFuZG8KJHNjcmlwdDpTZW1QcmVmcyA9IC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJEwuUHJlZnMpICAgIyBraXQ6IHNlbSBwcmVmZXLDqm5jaWFzIHNhbHZhcywgY29tZcOnYSBwZWxvIHBhZHJhbyBkbyAtSm9nYXJPcGNvZXMKJGVudHJhZGEgPSBSZWFkLVByZWZzCmZvcmVhY2ggKCRrIGluICRQYWRyYW8uS2V5cykgeyBpZiAoJFBTQm91bmRQYXJhbWV0ZXJzLkNvbnRhaW5zS2V5KCRrKSkgeyAkZW50cmFkYVska10gPSBbc3RyaW5nXSRQU0JvdW5kUGFyYW1ldGVyc1ska10gfSB9CgppZiAoJFNpbXVsYXIpIHsKICAgICRyID0gUmVzb2x2ZS1PcGNvZXMgJGVudHJhZGEKICAgICJQbGFjYTogICAgJCgkc2NyaXB0OlBsYWNhLk5vbWUpIChSVFg6ICQoJHNjcmlwdDpQbGFjYS5SdHgpLCBSVFggNDAvNTA6ICQoJHNjcmlwdDpQbGFjYS5SdHg0MDUwKSwgSEFHUzogJChpZiAoJHNjcmlwdDpQbGFjYS5IYWdzKSB7JHNjcmlwdDpQbGFjYS5IYWdzfSBlbHNlIHsnbsOjbyBpbmZvcm1hZG8nfSkpIgogICAgRm9ybWF0LVNpbXVsYWNhbyAkcgogICAgcmV0dXJuCn0KCmlmICgkUHJlcGFyYXIpIHsKICAgICMgIlByZXBhcmFyIG8gam9nbyIgbm8gY29uc29sZSAobyBtZXNtbyBkYSBqYW5lbGEpLiBTYWkgMCA9IHByZXBhcmFkbzsgMSA9IGZhbGhvdTsgMiA9IHBsYWNhIG9jdXBhZGE7IDMgPSBpbmRpc3BvbsOtdmVsLgogICAgaWYgKCRMLlRpcG8gLW5lICdsb2NhbCcpIHsgIk5vIGtpdCwgcXVlbSBwcmVwYXJhIMOpIG8gcHLDs3ByaW8ga2l0JChpZiAoJEwuVGVtUHJlcGFyYXIpIHsiOiB3b3JrZXIucHMxIC1QcmVwYXJhckpvZ28gaW5pY2lhciJ9KS4iOyBleGl0IDMgfQogICAgJHIgPSBSZXNvbHZlLU9wY29lcyAkZW50cmFkYTsgJGMgPSBHZXQtQ2hhbWFkYSAkci5PcGNvZXM7ICRlID0gR2V0LVByZXBhcm8gJGMuRXhlICRjLkJ1aWxkCiAgICAiUHJlcGFyYXIgJCgkZS5Ob21lKSAoJCgkZS5FeGUpKSwgY2FjaGUgJCgkTC5DYWNoZURpcikiCiAgICBpZiAoLW5vdCAkZS5Qb2RlKSB7ICJJbmRpc3BvbsOtdmVsOiAkKCRlLlBvcnF1ZSkuIjsgZXhpdCAzIH0KICAgICR0b2sgPSBbZ3VpZF06Ok5ld0d1aWQoKS5Ub1N0cmluZygnTicpLlN1YnN0cmluZygwLCA4KQogICAgJG0gPSBMb2NrLVBsYWNhICR0b2s7IGlmICgkbSkgeyAkbTsgZXhpdCAyIH0KICAgICRqID0gJG51bGw7ICRyZXMgPSBAe307ICRjb2QgPSAwCiAgICB0cnkgewogICAgICAgIGZvcmVhY2ggKCRldCBpbiBHZXQtUGxhbm9QcmVwYXJvICRlKSB7CiAgICAgICAgICAgICRqID0gU3RhcnQtRXRhcGEgJGUgJGV0CiAgICAgICAgICAgIHdoaWxlICgtbm90ICRqLlByb2MuSGFzRXhpdGVkKSB7IFN0YXJ0LVNsZWVwIC1TZWNvbmRzIDI7ICRwID0gUmVhZC1FdGFwYSAkaiAkZTsgV3JpdGUtSG9zdCAtTm9OZXdsaW5lICgiYHJ7MH06IHsxfSBkZSB7Mn0sIHszfSBzIHs0fSAgICAgICAgICAiIC1mICRldCwgJHAuRmVpdG9zLCAkcC5Ub3RhbCwgJHAuU2VnLCAoRm9ybWF0LUV0YSAkcCkpIH0KICAgICAgICAgICAgU3RhcnQtU2xlZXAgLU1pbGxpc2Vjb25kcyAzMDA7ICRwID0gUmVhZC1FdGFwYSAkaiAkZTsgJycKICAgICAgICAgICAgaWYgKC1ub3QgKFRlc3QtRXRhcGFPayAkcCkpIHsgIiRldCBmYWxob3UgKGPDs2RpZ28gJCgkcC5Db2RpZ28pKTogJCgkcC5VbHRpbWEpIjsgJGNvZCA9IDE7IGJyZWFrIH0KICAgICAgICAgICAgIiR7ZXR9OiAkKCRwLlJlc3VtbykiOyAkcmVzWyRldF0gPSAkcAogICAgICAgIH0KICAgICAgICBpZiAoJGNvZCAtZXEgMCkgewogICAgICAgICAgICBpZiAoJExpbWl0ZVdhcm0gLWd0IDApIHsgJ1Rlc3RlIGNvbSAtTGltaXRlV2FybTogbsOjbyBtYXJxdWVpIGNvbW8gcHJlcGFyYWRvLicgfQogICAgICAgICAgICBlbHNlIHsgQWRkLVByZXBhcmFkbyAkZSAkcmVzOyAiUHJlcGFyYWRvOiAkKCRlLk5vbWUpIChleGUgJCgkZS5TaGEuU3Vic3RyaW5nKDAsIDE2KSnigKYpIiB9CiAgICAgICAgfQogICAgfSBmaW5hbGx5IHsgU3RvcC1FdGFwYSAkajsgVW5sb2NrLVBsYWNhICR0b2sgfQogICAgZXhpdCAkY29kCn0KCmlmICgkSW5qZXRhck1wKSB7CiAgICAjIE11bHRpcGxheWVyIGxvY2FsOiBlc3BlcmEgbyBqb2dvIERFU1RFIGxhdW5jaGVyIGNhcnJlZ2FyIGEgaW1hZ2VtIChtZXNtYSByZWdyYSBkbyBraXQpIGUgY2hhbWEgbyBzY3JpcHQgZG8gbXVsdGlwbGF5ZXIuCiAgICBmdW5jdGlvbiBXcml0ZS1NcCgkdCkgeyBBZGQtQ29udGVudCAtTGl0ZXJhbFBhdGggJEwuTXBMb2cgLVZhbHVlICIkKEdldC1EYXRlIC1Gb3JtYXQgJ2RkL01NIEhIOm1tOnNzJykgJHQiIC1FbmNvZGluZyBVVEY4IH0KICAgIFdyaXRlLU1wICJlc3BlcmFuZG8gbyBqb2dvIGNhcnJlZ2FyIHBhcmEgZW50cmFyIGNvbW8gJyROb21lJyIKICAgICRhdGUgPSAoR2V0LURhdGUpLkFkZE1pbnV0ZXMoMTApCiAgICB3aGlsZSAoKEdldC1EYXRlKSAtbHQgJGF0ZSAtYW5kIChUZXN0LVRyaW5jb01ldSAkVG9rZW4pKSB7CiAgICAgICAgJHEgPSBHZXQtUHJvY2VzcyB2aWN0b3J5IC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlIHwgU2VsZWN0LU9iamVjdCAtRmlyc3QgMQogICAgICAgICRvayA9ICRmYWxzZTsgaWYgKCRxKSB7IHRyeSB7ICRvayA9IFtib29sXShAKCRxLk1vZHVsZXMpIHwgV2hlcmUtT2JqZWN0IHsgJF8uTW9kdWxlTmFtZSAtbGlrZSAndmljdG9yeS1pbWFnZSonIH0pIH0gY2F0Y2gge30gfQogICAgICAgIGlmICgkb2spIHsKICAgICAgICAgICAgdHJ5IHsgJiAkTC5NcFNjcmlwdCAtTm9tZSAkTm9tZSAqPiYxIHwgRm9yRWFjaC1PYmplY3QgeyBXcml0ZS1NcCAkXyB9IH0gY2F0Y2ggeyBXcml0ZS1NcCAiZmFsaG91OiAkKCRfLkV4Y2VwdGlvbi5NZXNzYWdlKSIgfQogICAgICAgICAgICByZXR1cm4KICAgICAgICB9CiAgICAgICAgU3RhcnQtU2xlZXAgLVNlY29uZHMgMgogICAgfQogICAgV3JpdGUtTXAgJ28gam9nbyBuw6NvIGNhcnJlZ291IGVtIDEwIG1pbnV0b3MgKG91IGZlY2hvdSk7IG11bHRpcGxheWVyIG7Do28gZW50cm91IG5lc3RhIHNlc3PDo28uJwogICAgcmV0dXJuCn0KCmlmICgkRXhlY3V0YXIpIHsKICAgICRIb3N0LlVJLlJhd1VJLldpbmRvd1RpdGxlID0gJ0dUQSBWSSAodmljdG9yeSkg4oCUIGRlaXhlIGVzdGEgamFuZWxhIGFiZXJ0YSBlbnF1YW50byBqb2dhJwogICAgJHIgPSBSZXNvbHZlLU9wY29lcyAkZW50cmFkYTsgJGMgPSBHZXQtQ2hhbWFkYSAkci5PcGNvZXMKICAgIGlmICgtbm90ICRUb2tlbikgeyAkVG9rZW4gPSBbZ3VpZF06Ok5ld0d1aWQoKS5Ub1N0cmluZygnTicpLlN1YnN0cmluZygwLCA4KTsgJG0gPSBMb2NrLVBsYWNhICRUb2tlbjsgaWYgKCRtKSB7ICRtOyBSZWFkLUhvc3QgJ0VudGVyIHBhcmEgZmVjaGFyJzsgcmV0dXJuIH0gfQogICAgJGluaWNpbyA9IEdldC1EYXRlCiAgICB0cnkgewogICAgICAgIGlmIChHZXQtUHJvY2VzcyB2aWN0b3J5IC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlKSB7ICdPdXRybyB2aWN0b3J5LmV4ZSBhYnJpdSBhZ29yYTogbsOjbyBhYnJvIHBvciBjaW1hLic7IFJlYWQtSG9zdCAnRW50ZXIgcGFyYSBmZWNoYXInOyByZXR1cm4gfQogICAgICAgIEZvcm1hdC1TaW11bGFjYW8gJHIKICAgICAgICAnJwogICAgICAgIGlmICgkci5PcGNvZXMuTW9kbyAtZXEgJ211bHRpcGxheWVyJykgewogICAgICAgICAgICBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1XaW5kb3dTdHlsZSBIaWRkZW4gLUFyZ3VtZW50TGlzdCBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJFBTQ29tbWFuZFBhdGhgIiIsICctSW5qZXRhck1wJywgJy1Ub2tlbicsICRUb2tlbiwgJy1Ob21lJywgImAiJCgkci5PcGNvZXMuTm9tZSlgIiIpIHwgT3V0LU51bGwKICAgICAgICAgICAgIk11bHRpcGxheWVyOiBlbnRyYSBzb3ppbmhvIHF1YW5kbyBvIGpvZ28gY2FycmVnYXIgKHJlZ2lzdHJvIGVtICQoJEwuTXBMb2cpKS4iCiAgICAgICAgfQogICAgICAgICRwID0gQHsgU2VtVGVjbGFzID0gJHRydWU7IENvbVNvbSA9ICRjLkNvbVNvbTsgU2VndW5kb3MgPSAxNDQwMDsgTm9tZSA9ICdqb2dvLXVzdWFyaW8tbGF1bmNoZXInOyBDb25zb2xlID0gJGMuQ29uc29sZTsgRXhlID0gJGMuRXhlOyBFeHRyYSA9ICRjLkV4dHJhOyBQcmludCA9IEAoKSB9CiAgICAgICAgJiAkTC5UZXN0YXIgQHAKICAgIH0gZmluYWxseSB7IFVubG9jay1QbGFjYSAkVG9rZW4gfQogICAgaWYgKCgoR2V0LURhdGUpIC0gJGluaWNpbykuVG90YWxTZWNvbmRzIC1sdCA5MCkgeyAnJzsgJ08gam9nbyBmZWNob3UgcsOhcGlkbyBkZW1haXMg4oCUIHZlamEgYXMgbWVuc2FnZW5zIGFjaW1hLic7IFJlYWQtSG9zdCAnRW50ZXIgcGFyYSBmZWNoYXInIH0KICAgIHJldHVybgp9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gamFuZWxhCkFkZC1UeXBlIC1Bc3NlbWJseU5hbWUgU3lzdGVtLldpbmRvd3MuRm9ybXMsIFN5c3RlbS5EcmF3aW5nCltTeXN0ZW0uV2luZG93cy5Gb3Jtcy5BcHBsaWNhdGlvbl06OkVuYWJsZVZpc3VhbFN0eWxlcygpCiRzY3JpcHQ6TmFKYW5lbGEgPSAkdHJ1ZSAgICMgZGFxdWkgZW0gZGlhbnRlIG8gLUpvZ2FyT3Bjb2VzIGRvIGtpdCByb2RhIGVtIHNlZ3VuZG8gcGxhbm8KUmVxdWVzdC1PcGNvZXNLaXQKJGNpbnphID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTEwLCAxMTAsIDExMCkKJGYgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkZvcm0KJGYuVGV4dCA9ICdHVEEgVkkg4oCUIHZpY3RvcnknOyAkZi5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDEwKTsgJGYuQXV0b1NjYWxlTW9kZSA9ICdEcGknCiRmLkNsaWVudFNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoNjAwLCA4NDgpOyAkZi5Gb3JtQm9yZGVyU3R5bGUgPSAnRml4ZWRTaW5nbGUnOyAkZi5NYXhpbWl6ZUJveCA9ICRmYWxzZTsgJGYuU3RhcnRQb3NpdGlvbiA9ICdDZW50ZXJTY3JlZW4nCgpmdW5jdGlvbiBOZXctQ3RsKCR0aXBvLCAkcGFpLCAkeCwgJHksICR3LCAkaCwgJHRleHRvKSB7CiAgICAkYyA9IE5ldy1PYmplY3QgIlN5c3RlbS5XaW5kb3dzLkZvcm1zLiR0aXBvIjsgJGMuTG9jYXRpb24gPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlBvaW50KCR4LCAkeSkKICAgICRjLlNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoJHcsICRoKTsgaWYgKCRudWxsIC1uZSAkdGV4dG8pIHsgJGMuVGV4dCA9ICR0ZXh0byB9OyAkcGFpLkNvbnRyb2xzLkFkZCgkYyk7ICRjCn0KZnVuY3Rpb24gTmV3LURpY2EoJHBhaSwgJHgsICR5LCAkdywgJGggPSAyMCkgeyAkZCA9IE5ldy1DdGwgTGFiZWwgJHBhaSAkeCAkeSAkdyAkaCAnJzsgJGQuRm9yZUNvbG9yID0gJGNpbnphOyAkZC5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDguNSk7ICRkIH0KCiR0aXQgPSBOZXctQ3RsIExhYmVsICRmIDE2IDggNTYwIDM0ICdHVEEgVkkg4oCUIHZpY3RvcnknOyAkdGl0LkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTYsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQokbFBsYWNhID0gTmV3LUN0bCBMYWJlbCAkZiAxNiA0NCA1NzAgNDAgJyc7ICRsUGxhY2EuRm9yZUNvbG9yID0gJGNpbnphCiRzMCA9IEdldC1TdXBvcnRlCiRsUGxhY2EuVGV4dCA9IGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyAiUGxhY2EgZGUgdsOtZGVvOiAkKCRzY3JpcHQ6UGxhY2EuTm9tZSlgcmBuS2l0IGRlIHRlc3RlcyBkbyBwcm9qZXRvJChpZiAoJEwuVmVyc2FvKSB7IiwgdmVyc8OjbyAkKCRMLlZlcnNhbykifSkiIH0KICAgICAgICAgICAgICAgZWxzZSB7ICJQbGFjYSBkZSB2w61kZW86ICQoJHNjcmlwdDpQbGFjYS5Ob21lKWByYG5ETFNTOiAkKGlmICgkczAuRGxzcykgeydkaXNwb27DrXZlbCd9IGVsc2Ugeyduw6NvIOKAlCAnICsgJHMwLkRsc3NQb3JxdWV9KSAgwrcgIEdlcmHDp8OjbyBkZSBxdWFkcm9zOiAkKGlmICgkczAuRmcpIHskczAuRmdUaXBvfSBlbHNlIHsnbsOjbyDigJQgJyArICRzMC5GZ1BvcnF1ZX0pIiB9CgokdGFicyA9IE5ldy1DdGwgVGFiQ29udHJvbCAkZiAxMCA4OCA1ODAgNTg0ICRudWxsCiR0SiA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGFiUGFnZSAnSm9nYXInOyAkdEEgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlRhYlBhZ2UgJ0VudHJhciBuYSBmaWxhIGRlIHRlc3Rlcyc7ICR0TSA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGFiUGFnZSAnTXVsdGlwbGF5ZXInCiR0Q28gPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlRhYlBhZ2UgJ0NvbXBvbmVudGVzIG9wY2lvbmFpcycKJHRhYnMuVGFiUGFnZXMuQWRkUmFuZ2UoQCgkdEosICR0QSwgJHRNLCAkdENvKSk7IGZvcmVhY2ggKCR0IGluICR0SiwgJHRBLCAkdE0sICR0Q28pIHsgJHQuVXNlVmlzdWFsU3R5bGVCYWNrQ29sb3IgPSAkdHJ1ZSB9CiMgRGljYSBxdWUgdmlyYSBsaW5rIHBhcmEgYSBhYmEgQ29tcG9uZW50ZXMgb3BjaW9uYWlzIHF1YW5kbyBvIHRleHRvIGZhbGEgZGVsYS4KZnVuY3Rpb24gTmV3LURpY2FMaW5rKCRwYWksICR4LCAkeSwgJHcsICRoID0gMjApIHsKICAgICRkID0gTmV3LUN0bCBMaW5rTGFiZWwgJHBhaSAkeCAkeSAkdyAkaCAnJzsgJGQuRm9yZUNvbG9yID0gJGNpbnphOyAkZC5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDguNSkKICAgICRkLkFkZF9MaW5rQ2xpY2tlZCh7ICR0YWJzLlNlbGVjdGVkVGFiID0gJHRDbyB9KTsgJGQKfQpmdW5jdGlvbiBTZXQtRGljYUxpbmsoJGQsIFtzdHJpbmddJHQpIHsKICAgICRkLlRleHQgPSAkdDsgJGkgPSAkdC5JbmRleE9mKCdDb21wb25lbnRlcyBvcGNpb25haXMnKQogICAgaWYgKCRpIC1nZSAwKSB7ICRkLkxpbmtBcmVhID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5MaW5rQXJlYSgkaSwgMjEpIH0gZWxzZSB7ICRkLkxpbmtBcmVhID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5MaW5rQXJlYSgwLCAwKSB9Cn0KCiMgLS0tLSBhYmEgSm9nYXIgKG9ww6fDtWVzOyB2YWxlbSB0YW1iw6ltIHBhcmEgbyBtdWx0aXBsYXllciBubyBQQyBsb2NhbCkKJHBhaW5lbCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuUGFuZWw7ICRwYWluZWwuTG9jYXRpb24gPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlBvaW50KDAsIDApOyAkcGFpbmVsLlNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoNTcyLCA1NTIpOyAkdEouQ29udHJvbHMuQWRkKCRwYWluZWwpCiRkS2l0ID0gTmV3LURpY2EgJHBhaW5lbCA4IDQgNTU2IDM0CiMgTGluaGEgZG8gIlByZXBhcmFyIG8gam9nbyIgKHPDsyBQQyBsb2NhbCk6IGVzdGFkbyBkYSBtYXJjYSBwb3IgaGFzaCBkbyBleGUgKyBsaW5rIHF1ZSBhYnJlIGEgamFuZWxhIGRlIHByZXBhcm8uCiRkUHJlcCA9IE5ldy1DdGwgTGlua0xhYmVsICRwYWluZWwgOCAkKGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyAyMTQgfSBlbHNlIHsgMiB9KSA1NTYgMzQgJyc7ICRkUHJlcC5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDguNSkKJGRQcmVwLlZpc2libGUgPSAkTC5UaXBvIC1lcSAnbG9jYWwnIC1vciAkTC5UZW1QcmVwYXJhciAgICMgbm8ga2l0IGZpY2EgYWJhaXhvIGRvIHRleHRvICJWZXJzw6NvIHBhcmEgam9nYXLigKYiCiRkUHJlcC5BZGRfTGlua0NsaWNrZWQoeyBTaG93LVByZXBhcmFyIH0pCiRkS2l0LlZpc2libGUgPSAkTC5UaXBvIC1lcSAna2l0JzsgJGRQcmVwLkJyaW5nVG9Gcm9udCgpCiRnQyA9IE5ldy1DdGwgR3JvdXBCb3ggJHBhaW5lbCA0IDM2IDU2MiAxNTAgJ0NvbnNvbGUgZSBjb250cm9sZXMnCiRyUyA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdDIDEyIDIyIDI1MCAyNCAnWGJveCBTZXJpZXMgUyDigJQgbWFpcyBsZXZlJwokclggPSBOZXctQ3RsIFJhZGlvQnV0dG9uICRnQyAyODAgMjIgMjcwIDI0ICdYYm94IFNlcmllcyBYIOKAlCBtYWlzIHBlc2FkbycKJGNNbmsgPSBOZXctQ3RsIENoZWNrQm94ICRnQyAxMiA0OCA1NDAgMjQgJ01vdXNlIGUgdGVjbGFkbycKIyB2ZWxvY2lkYWRlIGRhIGPDom1lcmEgZG8gbW91c2UgKGxpbmhhIFNlbnNpdGl2aXR5IGRvIGFycXVpdm8gZGUgdGVjbGFzKSArIGVkaXRhciB0ZWNsYXMgKyByZXN0YXVyYXIgcGFkcsOjbwokbFNlbnMgPSBOZXctQ3RsIExhYmVsICRnQyAxMiA3OSAxNDYgMjAgJ1ZlbG9jaWRhZGUgZGEgY8OibWVyYTonOyAkbFNlbnMuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCA5KQokdGJTZW5zID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5UcmFja0JhcjsgJHRiU2Vucy5BdXRvU2l6ZSA9ICRmYWxzZTsgJHRiU2Vucy5Mb2NhdGlvbiA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuUG9pbnQoMTUyLCA3Nik7ICR0YlNlbnMuU2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSgxNTAsIDI2KQokdGJTZW5zLkJhY2tDb2xvciA9IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDI0OSwgMjQ5LCAyNDkpICAgIyBvIGZ1bmRvIGRhIGFiYSAoZXN0aWxvIHZpc3VhbCk7IGEgVHJhY2tCYXIgbsOjbyDDqSB0cmFuc3BhcmVudGUKJHRiU2Vucy5NaW5pbXVtID0gW2ludF1bTWF0aF06OlJvdW5kKCRTZW5zTWluIC8gJFNlbnNQYXNzbyk7ICR0YlNlbnMuTWF4aW11bSA9IFtpbnRdW01hdGhdOjpSb3VuZCgkU2Vuc01heCAvICRTZW5zUGFzc28pOyAkdGJTZW5zLlRpY2tTdHlsZSA9ICdOb25lJzsgJHRiU2Vucy5TbWFsbENoYW5nZSA9IDE7ICR0YlNlbnMuTGFyZ2VDaGFuZ2UgPSA0OyAkZ0MuQ29udHJvbHMuQWRkKCR0YlNlbnMpCiRsU2Vuc1YgPSBOZXctQ3RsIExhYmVsICRnQyAzMDQgNzkgNDQgMjAgJyc7ICRsU2Vuc1YuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCA5LCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKJGJUZWMgPSBOZXctQ3RsIEJ1dHRvbiAkZ0MgMzUwIDc1IDkyIDI2ICdFZGl0YXIgdGVjbGFzJzsgJGJUZWMuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCA4LjUpCiRiU2Vuc1AgPSBOZXctQ3RsIEJ1dHRvbiAkZ0MgNDQ0IDc1IDExMiAyNiAnUmVzdGF1cmFyIHBhZHLDo28nOyAkYlNlbnNQLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgOC41KQokZFNlbnMgPSBOZXctRGljYSAkZ0MgMTIgMTA0IDU0MAokZFBlcmZpbCA9IE5ldy1EaWNhICRnQyAxMiAxMjQgNTQwCiRnSSA9IE5ldy1DdGwgR3JvdXBCb3ggJHBhaW5lbCA0IDE5MCA1NjIgMTQ0ICdJbWFnZW0nCiRyUHIgPSBOZXctQ3RsIFJhZGlvQnV0dG9uICRnSSAxMiAyMiAyNzAgMjQgJ0VzY2FsYSBwcsOzcHJpYSAyLzMgKHJlY29tZW5kYWRvKScKJHJDaCA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdJIDEyIDQ4IDI3MCAyNCAnUmVzb2x1w6fDo28gY2hlaWEgKG1haXMgbsOtdGlkbyknCiRyUSAgPSBOZXctQ3RsIFJhZGlvQnV0dG9uICRnSSAyOTAgMjIgMjYyIDI0ICdETFNTIFF1YWxpZGFkZSAoTlZJRElBKScKJHJCICA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdJIDI5MCA0OCAyNjIgMjQgJ0RMU1MgRXF1aWxpYnJhZG8nCiRyRCAgPSBOZXctQ3RsIFJhZGlvQnV0dG9uICRnSSAyOTAgNzQgMjYyIDI0ICdETFNTIERlc2VtcGVuaG8gKG1haXMgZnBzKScKJGREbHNzID0gTmV3LURpY2FMaW5rICRnSSAxMiA5OCA1NDAKJGNSVCA9IE5ldy1DdGwgQ2hlY2tCb3ggJGdJIDEyIDExNiA1NDAgMjQgJ1JheSB0cmFjaW5nIOKAlCByZWZsZXhvcyBlIGx1eiBtYWlzIHJlYWxpc3RhcyAoYmVtIG1haXMgcGVzYWRvKScKJGdGID0gTmV3LUN0bCBHcm91cEJveCAkcGFpbmVsIDQgMzM4IDU2MiAxMDAgJ0dlcmHDp8OjbyBkZSBxdWFkcm9zJwokY0ZHID0gTmV3LUN0bCBDaGVja0JveCAkZ0YgMTIgMjIgNTQwIDI0ICdHZXJhciBxdWFkcm9zIDJ4IOKAlCBpbWFnZW0gbWFpcyBmbHVpZGEgKG8gY29udHJvbGUgc2VndWUgbm8gZnBzIHJlYWwpJwokY0ZEID0gTmV3LUN0bCBDaGVja0JveCAkZ0YgMzIgNDggNTIwIDI0ICdNb3N0cmFyIG5vIHTDrXR1bG8gZGEgamFuZWxhIG8gZnBzIHJlYWwgw5cgbyBmcHMgZ2VyYWRvJwokZEZHID0gTmV3LURpY2FMaW5rICRnRiAzMiA3MCA1MjAgMjgKJGdWID0gTmV3LUN0bCBHcm91cEJveCAkcGFpbmVsIDQgNDQyIDU2MiAxMDggJ1ZlcnPDo28gZG8gam9nbyBlIG91dHJvcycKJHJKICA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdWIDEyIDIyIDU0MCAyNCAkKGlmICgkTC5FeGVVbmljbykgeyAiVmVyc8OjbyDDum5pY2EgKCQoJEwuTm9tZVVuaWNvKSkg4oCUIHRvZGFzIGFzIG9ww6fDtWVzIG5vIG1lc21vIGpvZ28iIH0gZWxzZSB7ICJKb2fDoXZlbCAoJCgkTC5Ob21lSm9nYXZlbCkpIOKAlCBhIG1haXMgdGVzdGFkYSIgfSkKJHJEbCA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdWIDEyIDQ4IDU0MCAyNCAkKGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyAnQ29tIERMU1Mg4oCUIGV4cGVyaW1lbnRhbCcgfSBlbHNlaWYgKCRMLkV4ZVVuaWNvKSB7ICdDb20gRExTUzogbsOjbyBwcmVjaXNhLCBhIHZlcnPDo28gw7puaWNhIGrDoSB0ZW0nIH0gZWxzZSB7ICJDb20gRExTUyAoJChpZiAoJHNjcmlwdDpEbHNzKSB7JHNjcmlwdDpEbHNzLk5vbWV9IGVsc2Ugeyduw6NvIGVuY29udHJhZGEnfSkpIOKAlCBleHBlcmltZW50YWw7IGVzY29saGVyIERMU1MgdHJvY2Egc296aW5obyIgfSkKJGNDaCA9IE5ldy1DdGwgQ2hlY2tCb3ggJGdWIDEyIDc2IDI3MCAyNCAnQ2jDo28gYWx0ZXJuYXRpdm8gKGV4cGVyaW1lbnRhbCknCiRjQ2guRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkKJGNTb20gPSBOZXctQ3RsIENoZWNrQm94ICRnViAyOTAgNzYgMjYwIDI0ICdTb20gbGlnYWRvJwoKIyAtLS0tIGFiYSBBanVkYXIKJGxBakFwbyA9IE5ldy1DdGwgTGFiZWwgJHRBIDEwIDEwIDU1MiAyNCAkVHh0RmlsYUFwb2lvOyAkbEFqQXBvLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTAuNSwgW1N5c3RlbS5EcmF3aW5nLkZvbnRTdHlsZV06OkJvbGQpCiRsQWpUeHQgPSBOZXctQ3RsIExhYmVsICR0QSAxMCAzOCA1NTIgODAgJFR4dEFqdWRhCiRsQWpFbnYgPSBOZXctQ3RsIExhYmVsICR0QSAxMCAxMjIgNTUyIDEwMCAkVHh0QWp1ZGFFbnZpbzsgJGxBakVudi5Gb3JlQ29sb3IgPSAkY2luemEKJGJQYSA9IE5ldy1DdGwgQnV0dG9uICR0QSAxMCA0NDAgMjYwIDM0ICdQYXJhciBhZ29yYSAoZGVzY2FydGEgYSBtZWRpw6fDo28pJzsgJGJQYS5WaXNpYmxlID0gJGZhbHNlCiRsQWpLaXQgPSBOZXctQ3RsIExhYmVsICR0QSAxMCAyMjIgNTUyIDQ0ICRUeHRLaXRTZXJ2aWRvcjsgJGxBaktpdC5Gb3JlQ29sb3IgPSAkY2luemEKJGxBakVzdCA9IE5ldy1DdGwgTGFiZWwgJHRBIDEwIDI3NCA1NTIgMTIwICcnOyAkbEFqRXN0LkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTAsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQoKIyAtLS0tIGFiYSBNdWx0aXBsYXllcgpOZXctQ3RsIExhYmVsICR0TSAxMCAxNCAxNDAgMjQgJ1NldSBub21lIG5vIGpvZ286JyB8IE91dC1OdWxsCiR0Tm9tZSA9IE5ldy1DdGwgVGV4dEJveCAkdE0gMTUwIDExIDI1MCAyNiAnJzsgJHROb21lLk1heExlbmd0aCA9IDI0CiRkTm9tZSA9IE5ldy1EaWNhICR0TSAxNTAgNDAgNDAwCiRsTXBBdiA9IE5ldy1DdGwgTGFiZWwgJHRNIDEwIDY4IDU1MiA5NiAkVHh0UmVkZU1wOyAkbE1wQXYuRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkKJGxNcEV4ID0gTmV3LUN0bCBMYWJlbCAkdE0gMTAgMTcwIDU1MiA2NCAnRXhwZXJpbWVudGFsOiBvIG91dHJvIGpvZ2Fkb3IgYXBhcmVjZSBwYXJhIHZvY8OqIGNvbW8gbyBOUEMgbWFpcyBwcsOzeGltbywgZGVzbGl6YW5kbyBhdMOpIGEgcG9zacOnw6NvIHJlY2ViaWRhLCBzZW0gYW5pbWHDp8OjbyBwcsOzcHJpYS4gT3MgZG9pcyBwcmVjaXNhbSBlc3RhciBqb2dhbmRvIGFvIG1lc21vIHRlbXBvLicKJGxNcE9wID0gTmV3LUN0bCBMYWJlbCAkdE0gMTAgMjQwIDU1MiA2MCAnJzsgJGxNcE9wLkZvcmVDb2xvciA9ICRjaW56YQoKIyAtLS0tIGFiYSBDb21wb25lbnRlcyBvcGNpb25haXMKTmV3LUN0bCBMYWJlbCAkdENvIDEwIDggNTUyIDc4ICdQZcOnYXMgZG9zIGZhYnJpY2FudGVzIGRlIHBsYWNhIGRlIHbDrWRlbyBxdWUgbyBqb2dvIHVzYSBwYXJhIERMU1MgZSBnZXJhw6fDo28gZGUgcXVhZHJvcy4gRWxhcyBuw6NvIHbDqm0gY29tIG8gcHJvamV0bzogY2FkYSBQQyBiYWl4YSBhIHN1YSBjw7NwaWEgZGlyZXRvIGRhIGNvbnRhIG9maWNpYWwgZG8gZmFicmljYW50ZSwgc8OzIHF1YW5kbyB2b2PDqiBjbGljYSBlbSBCYWl4YXIgZSBhY2VpdGEgYSBsaWNlbsOnYSBkZWxlLiBBIHZlcnPDo28gw6kgZml4YTsgbyBhcnF1aXZvIGUgYSBhc3NpbmF0dXJhIGRpZ2l0YWwgc8OjbyBjb25mZXJpZG9zIGUsIHNlIGFsZ28gbsOjbyBiYXRlciwgbmFkYSBmaWNhIGluc3RhbGFkby4nIHwgT3V0LU51bGwKJENvVWkgPSBAe30KJHlDbyA9IDkwCmZvcmVhY2ggKCRwYWMgaW4gJFBhY290ZXMuVmFsdWVzKSB7CiAgICAkZyA9IE5ldy1DdGwgR3JvdXBCb3ggJHRDbyA0ICR5Q28gNTYyIDE2OCAiJCgkcGFjLk5vbWUpIOKAlCAkKCRwYWMuRmFicmljYW50ZSkiCiAgICAkbHMgPSBOZXctQ3RsIExhYmVsICRnIDEyIDI0IDUzOCA0MCAkcGFjLlNlcnZlCiAgICAkbGkgPSBOZXctQ3RsIExhYmVsICRnIDEyIDY2IDUzOCAyMiAiVmVyc8OjbyAkKCRwYWMuVmVyc2FvKSDCtyAkKCRwYWMuVGFtYW5obykiOyAkbGkuRm9yZUNvbG9yID0gJGNpbnphCiAgICAkbGUgPSBOZXctQ3RsIExhYmVsICRnIDEyIDkyIDM4MCA2NiAnJzsgJGxlLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgOS41LCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKICAgICRiYiA9IE5ldy1DdGwgQnV0dG9uICRnIDQwNCAxMTIgMTQ2IDQwICdCYWl4YXIuLi4nOyAkYmIuVGFnID0gJHBhYy5JZAogICAgJGJiLkFkZF9DbGljayh7IHBhcmFtKCRzLCAkZXYpIEludm9rZS1Cb3Rhb0JhaXhhciAkcy5UYWcgfSkKICAgICRDb1VpWyRwYWMuSWRdID0gQHsgRXN0YWRvID0gJGxlOyBCb3RhbyA9ICRiYiB9CiAgICAkeUNvICs9IDE3Ngp9CiRsQ29TdCA9IE5ldy1DdGwgTGFiZWwgJHRDbyAxMCA0NDQgNTUyIDQ4ICcnOyAkbENvU3QuRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkKCiMgVGVsYSBkZSBjb25zZW50aW1lbnRvIHBvciBwYWNvdGUuIERldm9sdmUgJHRydWUgc8OzIGNvbSAiTGkgZSBhY2VpdG8iIG1hcmNhZG8gZSBCYWl4YXIgY2xpY2Fkby4KZnVuY3Rpb24gU2hvdy1MaWNlbmNhKCRwYWMsICRlKSB7CiAgICAkZCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuRm9ybTsgJGQuVGV4dCA9ICJCYWl4YXIgJCgkcGFjLk5vbWUpIjsgJGQuRm9udCA9ICRmLkZvbnQ7ICRkLkF1dG9TY2FsZU1vZGUgPSAnRHBpJwogICAgJGQuQ2xpZW50U2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg1ODAsIDQzMCk7ICRkLkZvcm1Cb3JkZXJTdHlsZSA9ICdGaXhlZERpYWxvZyc7ICRkLk1heGltaXplQm94ID0gJGZhbHNlOyAkZC5NaW5pbWl6ZUJveCA9ICRmYWxzZTsgJGQuU3RhcnRQb3NpdGlvbiA9ICdDZW50ZXJQYXJlbnQnCiAgICAkdCA9IE5ldy1DdGwgTGFiZWwgJGQgMTYgMTIgNTQ4IDMwICJCYWl4YXIgY29tcG9uZW50ZSBkYSAkKCRwYWMuRmFicmljYW50ZSkiOyAkdC5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDEzLCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKICAgICR0eHQgPSAiRmFicmljYW50ZTogJCgkcGFjLkZhYnJpY2FudGUpYHJgbk8gcXVlIHNlcsOhIGJhaXhhZG86ICQoJHBhYy5Ob21lKSwgdmVyc8OjbyAkKCRwYWMuVmVyc2FvKWByYG5UYW1hbmhvOiAkKCRwYWMuVGFtYW5obylgcmBuRGUgb25kZTogJCgkcGFjLk9yaWdlbSlgcmBuUGFyYSBvbmRlOiAkKCRlLkRlc3Rpbm8pYHJgbmByYG4iICsKICAgICAgICAgICAiRXN0ZSBjb21wb25lbnRlIMOpIGRhICQoJHBhYy5GYWJyaWNhbnRlKSBlIHZlbSBjb20gYSBsaWNlbsOnYSBkZWxhLiBRdWVtIGFjZWl0YSBhIGxpY2Vuw6dhIMOpIHZvY8OqLCBwYXJhIG8gc2V1IFBDOyBvIHByb2pldG8gbsOjbyBhIGFjZWl0YSBwb3Igdm9jw6ogbmVtIHJlZGlzdHJpYnVpIGVzdGVzIGFycXVpdm9zLiIKICAgIE5ldy1DdGwgTGFiZWwgJGQgMTYgNDggNTQ4IDIwMCAkdHh0IHwgT3V0LU51bGwKICAgICRsbCA9IE5ldy1DdGwgTGlua0xhYmVsICRkIDE2IDI1NCA1NDggMjQgIkxlciBhIGxpY2Vuw6dhOiAkKCRwYWMuTGljZW5jYSkiCiAgICAkbGwuTGlua0FyZWEgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkxpbmtBcmVhKDE1LCAkcGFjLkxpY2VuY2EuTGVuZ3RoKQogICAgJGxsLkFkZF9MaW5rQ2xpY2tlZCh7IHRyeSB7IFN0YXJ0LVByb2Nlc3MgJHBhYy5MaWNlbmNhVXJsIH0gY2F0Y2gge30gfS5HZXROZXdDbG9zdXJlKCkpCiAgICAkbHUgPSBOZXctQ3RsIExhYmVsICRkIDE2IDI3OCA1NDggMzYgJHBhYy5MaWNlbmNhVXJsOyAkbHUuRm9yZUNvbG9yID0gJGNpbnphOyAkbHUuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCA4LjUpCiAgICAkY2sgPSBOZXctQ3RsIENoZWNrQm94ICRkIDE2IDMxOCA1NDggNDAgIkxpIGUgYWNlaXRvIGEgJCgkcGFjLkxpY2VuY2EpIgogICAgJGJPayA9IE5ldy1DdGwgQnV0dG9uICRkIDE2IDM3MiAyMDAgNDQgJ0JhaXhhcic7ICRiT2suRW5hYmxlZCA9ICRmYWxzZQogICAgJGJObyA9IE5ldy1DdGwgQnV0dG9uICRkIDIyOCAzNzIgMTUwIDQ0ICdDYW5jZWxhcicKICAgICRjay5BZGRfQ2hlY2tlZENoYW5nZWQoeyAkYk9rLkVuYWJsZWQgPSAkY2suQ2hlY2tlZCB9LkdldE5ld0Nsb3N1cmUoKSkKICAgICRiT2suQWRkX0NsaWNrKHsgJGQuRGlhbG9nUmVzdWx0ID0gJ09LJzsgJGQuQ2xvc2UoKSB9LkdldE5ld0Nsb3N1cmUoKSk7ICRiTm8uQWRkX0NsaWNrKHsgJGQuQ2xvc2UoKSB9LkdldE5ld0Nsb3N1cmUoKSkKICAgICRkLkNhbmNlbEJ1dHRvbiA9ICRiTm8KICAgICgkZC5TaG93RGlhbG9nKCRmKSAtZXEgJ09LJykgLWFuZCAkY2suQ2hlY2tlZAp9CmZ1bmN0aW9uIEludm9rZS1Cb3Rhb0JhaXhhcihbc3RyaW5nXSRpZCkgewogICAgJHNjcmlwdDpQYWNDYWNoZSA9ICRudWxsOyAkZSA9IChHZXQtRXN0YWRvUGFjb3RlcylbJGlkXTsgJHBhYyA9ICRQYWNvdGVzWyRpZF0KICAgIGlmICgkZS5BcGxpY2EgLW9yIC1ub3QgJGUuUG9kZSAtb3IgJHNjcmlwdDpCYWl4YW5kbykgeyBVcGRhdGUtSmFuZWxhICRudWxsOyByZXR1cm4gfQogICAgaWYgKC1ub3QgKFNob3ctTGljZW5jYSAkcGFjICRlKSkgeyAkbENvU3QuVGV4dCA9ICdOYWRhIGZvaSBiYWl4YWRvIChsaWNlbsOnYSBuw6NvIGFjZWl0YSkuJzsgcmV0dXJuIH0KICAgICRtID0gU3RhcnQtQmFpeGFyICRpZAogICAgJGxDb1N0LlRleHQgPSBpZiAoJG0pIHsgJG0gfSBlbHNlIHsgIkJhaXhhbmRvICQoJHBhYy5Ob21lKSBkZSAkKCRwYWMuT3JpZ2VtLlNwbGl0KCcsJylbMF0pLi4uIiB9CiAgICBVcGRhdGUtSmFuZWxhICRudWxsCn0KCiRsUmVzID0gTmV3LUN0bCBMYWJlbCAkZiAxNiA2NzggNTcwIDg0ICcnOyAkbFJlcy5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYig0MCwgNDAsIDQwKQokYkogPSBOZXctQ3RsIEJ1dHRvbiAkZiAxNiA3NjYgNDAwIDUyICdKT0dBUic7ICRiSi5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDE1LCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKJGJKLkJhY2tDb2xvciA9IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDMwLCAxNDAsIDYwKTsgJGJKLkZvcmVDb2xvciA9IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OldoaXRlOyAkYkouRmxhdFN0eWxlID0gJ0ZsYXQnCiRiUyA9IE5ldy1DdGwgQnV0dG9uICRmIDQyOCA3NjYgMTU2IDUyICdTw7MgbW9zdHJhciBvIGNvbWFuZG8nCiRsU3QgPSBOZXctQ3RsIExhYmVsICRmIDE2IDgyMiA1NzAgMjIgJyc7ICRsU3QuRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkKIyBObyBraXQgbsOjbyBow6EgYSBsaW5oYSBkYSB2ZWxvY2lkYWRlIGRhIGPDom1lcmEgKG8gYXJxdWl2byBkZSB0ZWNsYXMgw6kgZGVzdGUgUEMpOiBmZWNoYSBvIHbDo28gZGUgNDggcHguCmlmICgkTC5UaXBvIC1lcSAna2l0JykgewogICAgJGR5ID0gNDgKICAgICRnQy5IZWlnaHQgLT0gJGR5OyAkZFBlcmZpbC5Ub3AgPSA3NgogICAgZm9yZWFjaCAoJGMgaW4gJGdJLCAkZ0YsICRnVikgeyAkYy5Ub3AgLT0gJGR5IH0KICAgICRwYWluZWwuSGVpZ2h0IC09ICRkeTsgJHRhYnMuSGVpZ2h0IC09ICRkeTsgJGYuQ2xpZW50U2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSgkZi5DbGllbnRTaXplLldpZHRoLCAoJGYuQ2xpZW50U2l6ZS5IZWlnaHQgLSAkZHkpKQogICAgZm9yZWFjaCAoJGMgaW4gJGxSZXMsICRiSiwgJGJTLCAkbFN0KSB7ICRjLlRvcCAtPSAkZHkgfQp9CgokdHQgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlRvb2xUaXA7ICR0dC5BdXRvUG9wRGVsYXkgPSAxNTAwMAokdHQuU2V0VG9vbFRpcCgkclByLCAnTyB1cHNjYWxlciBkbyBwcsOzcHJpbyBqb2dvIGRlc2VuaGEgYSAyLzMgZGEgcmVzb2x1w6fDo28gZSBhbXBsaWEuIMOJIG8gcGFkcsOjbyBkYSBqb2fDoXZlbC4nKQokdHQuU2V0VG9vbFRpcCgkckNoLCAnU2VtIHJlZHXDp8OjbyBkZSBlc2NhbGE6IGltYWdlbSBtYWlzIG7DrXRpZGEsIGZwcyBtZW5vci4nKQokdHQuU2V0VG9vbFRpcCgkclEsICdETFNTIGRhIE5WSURJQSBkZXNlbmhhbmRvIGEgMi8zIGRhIHJlc29sdcOnw6NvLiBVc2EgYSB2ZXJzw6NvIGNvbSBETFNTIChleHBlcmltZW50YWwpLicpCiR0dC5TZXRUb29sVGlwKCRyQiwgJ0RMU1MgZGVzZW5oYW5kbyBhIH41OCUgZGEgcmVzb2x1w6fDo28uJykKJHR0LlNldFRvb2xUaXAoJHJELCAnRExTUyBkZXNlbmhhbmRvIGEgMS8yIGRhIHJlc29sdcOnw6NvOiBtYWlzIGZwcywgaW1hZ2VtIG1haXMgbW9sZS4nKQokdHQuU2V0VG9vbFRpcCgkY1JULCAnTGlnYSBvcyBzaGFkZXJzIGRlIHJheSB0cmFjaW5nIHF1ZSBhIHJlY2VpdGEgbm9ybWFsIGNvcnRhLiBNdWl0byBtYWlzIHBlc2Fkby4nKQokdHQuU2V0VG9vbFRpcCgkY0ZHLCAnQ3JpYSB1bSBxdWFkcm8gZXh0cmEgZW50cmUgY2FkYSBkb2lzOiBkb2JyYSBvIGZwcyBtb3N0cmFkby4gUlRYIDQwLzUwOiBvIGRhIE5WSURJQTsgb3V0cmFzIFJUWDogbyBGU1IgMyBkYSBBTUQuJykKJHR0LlNldFRvb2xUaXAoJGNDaCwgJ0VYUEVSSU1FTlRBTCwgc8OzIG5lc3RlIFBDIChudW5jYSBubyBraXQpOiBWSUNUT1JZX1JFTUFQX1NZTkM9MCwgcGFyYSBvIGNow6NvIHF1ZSBzb21lIGFvIGFuZGFyIG11aXRvLiBSaXNjbyBtZWRpZG86IHBvZGUgcGVyZGVyIGEgcGxhY2EgZGUgdsOtZGVvIG5hIGVudHJhZGEgZG8gbXVuZG8gKDM0IGRlIDExNSB2ZXplcyBzZW0gbyBzeW5jLCBlbSBvdXRybyBmb3JrKSBlIGZheiBkZWNhbHF1ZXMgcGlzY2FyZW0uIERlaXhlIGRlc2xpZ2Fkby4gQSBjb3JyZcOnw6NvIGRlZmluaXRpdmEgKFZJQ1RPUllfUkVNQVBfU1lOQ19NUykgdmlyYSBwYWRyw6NvIHF1YW5kbyBlbnRyYXIgbmEgYnVpbGQgw7puaWNhLicpCiR0dC5TZXRUb29sVGlwKCRjTW5rLCAnSm9nYSBjb20gbW91c2UgZSB0ZWNsYWRvIGVtIHZleiBkZSBjb250cm9sZSAodGVjbGFzIG5vIGFycXVpdm8gZGUgdGVjbGFzIGRlc3RlIFBDKS4gQ29tIGlzdG8gbGlnYWRvIG8gY3Vyc29yIGZpY2EgcHJlc28gbmEgamFuZWxhIGRvIGpvZ287IEFsdC1UYWIgc29sdGEuJykKJHR0LlNldFRvb2xUaXAoJHRiU2VucywgJ1F1YW50byBhIGPDom1lcmEgZ2lyYSBwb3IgbW92aW1lbnRvIGRvIG1vdXNlIChsaW5oYSBTZW5zaXRpdml0eSBkbyBhcnF1aXZvIGRlIHRlY2xhcykuIEdyYXZhIHNvemluaG8gYW8gc29sdGFyIG8gY29udHJvbGU7IHZhbGUgbmEgcHLDs3hpbWEgdmV6IHF1ZSBhYnJpciBvIGpvZ28uJykKJHR0LlNldFRvb2xUaXAoJGJUZWMsICdBYnJlIG8gYXJxdWl2byBkZSB0ZWNsYXMgbm8gQmxvY28gZGUgTm90YXMuIEVkaXRlIGNvbSBvIGpvZ28gZmVjaGFkby4nKQokdHQuU2V0VG9vbFRpcCgkYlNlbnNQLCAiVm9sdGEgYSB2ZWxvY2lkYWRlIGRhIGPDom1lcmEgcGFyYSAkU2Vuc1BhZHJhbyAobsOjbyBtZXhlIG5hcyB0ZWNsYXMpLiIpCiR0dC5TZXRUb29sVGlwKCRjU29tLCAnRGVzbGlnYWRvOiBvIGpvZ28gYWJyZSBtdWRvIChzw7MgZWxlLCBubyBtaXhlciBkbyBXaW5kb3dzKS4nKQoKJHNjcmlwdDpvY3VwYWRvID0gJGZhbHNlCmZ1bmN0aW9uIEdldC1Nb2RvQWJhIHsgc3dpdGNoICgkdGFicy5TZWxlY3RlZEluZGV4KSB7IDEgeyAnYWp1ZGFyJyB9IDIgeyAnbXVsdGlwbGF5ZXInIH0gMyB7ICdjb21wb25lbnRlcycgfSBkZWZhdWx0IHsgJ2pvZ2FyJyB9IH0gfQpmdW5jdGlvbiBHZXQtRGFKYW5lbGEgewogICAgJG8gPSBbb3JkZXJlZF1Ae30KICAgICRvLk1vZG8gPSBHZXQtTW9kb0FiYQogICAgJG8uQ29uc29sZSA9IGlmICgkclguQ2hlY2tlZCkgeyAnWCcgfSBlbHNlIHsgJ1MnIH0KICAgICRvLlJUID0gaWYgKCRjUlQuQ2hlY2tlZCkgeyAnMScgfSBlbHNlIHsgJzAnIH0KICAgICRvLlVwc2NhbGluZyA9IGlmICgkckNoLkNoZWNrZWQpIHsgJ2NoZWlhJyB9IGVsc2VpZiAoJHJRLkNoZWNrZWQpIHsgJ3F1YWxpdHknIH0gZWxzZWlmICgkckIuQ2hlY2tlZCkgeyAnYmFsYW5jZWQnIH0gZWxzZWlmICgkckQuQ2hlY2tlZCkgeyAncGVyZm9ybWFuY2UnIH0gZWxzZSB7ICdwcm9wcmlhJyB9CiAgICAkby5GRyA9IGlmICgkY0ZHLkNoZWNrZWQpIHsgJzEnIH0gZWxzZSB7ICcwJyB9CiAgICAkby5GR0RlYnVnID0gaWYgKCRjRkQuQ2hlY2tlZCkgeyAnMScgfSBlbHNlIHsgJzAnIH0KICAgICRvLlNvbSA9IGlmICgkY1NvbS5DaGVja2VkKSB7ICcxJyB9IGVsc2UgeyAnMCcgfQogICAgJG8uQnVpbGQgPSBpZiAoJHJEbC5DaGVja2VkKSB7ICdkbHNzJyB9IGVsc2UgeyAnam9nYXZlbCcgfQogICAgJG8uQ2hhbyA9IGlmICgkY0NoLkNoZWNrZWQpIHsgJzEnIH0gZWxzZSB7ICcwJyB9CiAgICAkby5NbmsgPSBpZiAoJGNNbmsuQ2hlY2tlZCkgeyAnMScgfSBlbHNlIHsgJzAnIH0KICAgICRvLk5vbWUgPSAkdE5vbWUuVGV4dC5UcmltKCkKICAgICRvCn0KZnVuY3Rpb24gU2V0LU5hSmFuZWxhKCRvKSB7CiAgICAkclMuQ2hlY2tlZCA9ICRvLkNvbnNvbGUgLW5lICdYJzsgJHJYLkNoZWNrZWQgPSAkby5Db25zb2xlIC1lcSAnWCc7ICRjUlQuQ2hlY2tlZCA9ICRvLlJUIC1lcSAnMScKICAgICRyUHIuQ2hlY2tlZCA9ICRvLlVwc2NhbGluZyAtZXEgJ3Byb3ByaWEnOyAkckNoLkNoZWNrZWQgPSAkby5VcHNjYWxpbmcgLWVxICdjaGVpYScKICAgICRyUS5DaGVja2VkID0gJG8uVXBzY2FsaW5nIC1lcSAncXVhbGl0eSc7ICRyQi5DaGVja2VkID0gJG8uVXBzY2FsaW5nIC1lcSAnYmFsYW5jZWQnOyAkckQuQ2hlY2tlZCA9ICRvLlVwc2NhbGluZyAtZXEgJ3BlcmZvcm1hbmNlJwogICAgJGNGRy5DaGVja2VkID0gJG8uRkcgLWVxICcxJzsgJGNGRC5DaGVja2VkID0gJG8uRkdEZWJ1ZyAtZXEgJzEnOyAkY1NvbS5DaGVja2VkID0gJG8uU29tIC1lcSAnMScKICAgICRySi5DaGVja2VkID0gJG8uQnVpbGQgLW5lICdkbHNzJzsgJHJEbC5DaGVja2VkID0gJG8uQnVpbGQgLWVxICdkbHNzJzsgJGNDaC5DaGVja2VkID0gJG8uQ2hhbyAtZXEgJzEnCiAgICAkY01uay5DaGVja2VkID0gJG8uTW5rIC1lcSAnMScKfQpmdW5jdGlvbiBVcGRhdGUtSmFuZWxhKCRxdWVtKSB7CiAgICBpZiAoJHNjcmlwdDpvY3VwYWRvKSB7IHJldHVybiB9OyAkc2NyaXB0Om9jdXBhZG8gPSAkdHJ1ZQogICAgdHJ5IHsKICAgICAgICAkcyA9IEdldC1TdXBvcnRlCiAgICAgICAgaWYgKCRxdWVtIC1lcSAkckogLWFuZCAkckouQ2hlY2tlZCAtYW5kICgkclEuQ2hlY2tlZCAtb3IgJHJCLkNoZWNrZWQgLW9yICRyRC5DaGVja2VkKSkgeyAkclByLkNoZWNrZWQgPSAkdHJ1ZSB9ICAgIyB6MzIgbsOjbyB0ZW0gRExTUwogICAgICAgICRyID0gUmVzb2x2ZS1PcGNvZXMgKEdldC1EYUphbmVsYSkKICAgICAgICBTZXQtTmFKYW5lbGEgJHIuT3Bjb2VzCiAgICAgICAgJGtpdCA9ICRMLlRpcG8gLWVxICdraXQnOyAka28gPSBUZXN0LUtpdE9wY29lcwogICAgICAgICMgS2l0IDIwIGNvbSAtT3Bjb2VzOiBhIE1FU01BIGFiYSBkbyBQQyBsb2NhbCAodmVyc8OjbyB2ZW0gZG8gc2Vydmlkb3I7IHNlbSBhIGVzY29saGEgZGUgdmVyc8OjbyBlIHNlbSBvICJDaMOjbyIpLgogICAgICAgICMgS2l0IHNlbSAtT3Bjb2VzOiBhIHRlbGEgZGUgYW50ZXMgKHPDsyBhIHZlcnPDo28gZGVmaW5pZGEgcG9yIHF1ZW0gb3JnYW5pemEpLgogICAgICAgIGZvcmVhY2ggKCRnIGluICRnQywgJGdJLCAkZ0YsICRnVikgeyAkZy5WaXNpYmxlID0gKC1ub3QgJGtpdCkgLW9yICRrbyB9CiAgICAgICAgJGRLaXQuVmlzaWJsZSA9ICRraXQgLWFuZCAtbm90ICRrbwogICAgICAgICRkS2l0LlRleHQgPSBpZiAoJGtpdCAtYW5kIC1ub3QgJGtvKSB7CiAgICAgICAgICAgICRwcmUgPSBpZiAoJEwuVGVtT3Bjb2VzIC1hbmQgJHNjcmlwdDpPcGNKb2IpIHsgIlBlcmd1bnRhbmRvIGFvIGtpdCBxdWFpcyBvcMOnw7VlcyBlc3RlIFBDIGFjZWl0YSAoYWxndW5zIHNlZ3VuZG9zIG5hIHByaW1laXJhIHZleikuLi5gcmBuYHJgbiIgfSBlbHNlaWYgKCRMLlRlbU9wY29lcyAtYW5kICRzY3JpcHQ6T3BjRXJybykgeyAiT3DDp8O1ZXMgaW5kaXNwb27DrXZlaXMgYWdvcmE6ICQoJHNjcmlwdDpPcGNFcnJvKS5gcmBuYHJgbiIgfSBlbHNlIHsgJycgfQogICAgICAgICAgICAiJHtwcmV9VmVyc8OjbyBwYXJhIGpvZ2FyOiBkZWZpbmlkYSBwb3IgcXVlbSBvcmdhbml6YSBvcyB0ZXN0ZXMuIE8ga2l0IGJhaXhhLCBjb25mZXJlIChoYXNoIGUgYXNzaW5hdHVyYSkgZSBhYnJlIGNvbSBhcyBjb25maWd1cmHDp8O1ZXMgY2VydGFzIHBhcmEgZXN0ZSBQQy5gcmBuYHJgbiRUeHRLaXRTZXJ2aWRvciIgfSBlbHNlIHsgJycgfQogICAgICAgIGlmICgka2l0IC1hbmQgLW5vdCAka28pIHsgJGRLaXQuU2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg1NTYsIDIwMCk7ICRkS2l0LkZvbnQgPSAkZi5Gb250OyAkZEtpdC5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYig0MCwgNDAsIDQwKSB9CiAgICAgICAgJGRQcmVwLlRvcCA9IGlmICgka2l0IC1hbmQgLW5vdCAka28pIHsgMjE0IH0gZWxzZSB7IDIgfQogICAgICAgIGlmICgka28pIHsKICAgICAgICAgICAgJGsgPSBHZXQtT3Bjb2VzS2l0OyAkdXAgPSBAKCRrLmFjZWl0YS51cHNjYWxpbmcpCiAgICAgICAgICAgICRySi5UZXh0ID0gIlZlcnPDo28gZG8gam9nbzogJCgkay5leGUpIOKAlCBkZWZpbmlkYSBwb3IgcXVlbSBvcmdhbml6YSBvcyB0ZXN0ZXMiOyAkckouQ2hlY2tlZCA9ICR0cnVlOyAkckouRW5hYmxlZCA9ICRmYWxzZQogICAgICAgICAgICAkckRsLlZpc2libGUgPSAkZmFsc2U7ICRjQ2guVmlzaWJsZSA9ICRmYWxzZTsgJGdWLlRleHQgPSAnVmVyc8OjbyBkbyBqb2dvIGUgb3V0cm9zJwogICAgICAgICAgICAkclMuRW5hYmxlZCA9ICdTJyAtaW4gQCgkay5hY2VpdGEuY29uc29sZSk7ICRyWC5FbmFibGVkID0gJ1gnIC1pbiBAKCRrLmFjZWl0YS5jb25zb2xlKQogICAgICAgICAgICAkclByLkVuYWJsZWQgPSAncHJvcHJpYScgLWluICR1cDsgJHJDaC5FbmFibGVkID0gJ2NoZWlhJyAtaW4gJHVwCiAgICAgICAgICAgICRyUS5FbmFibGVkID0gJ3F1YWxpdHknIC1pbiAkdXA7ICRyQi5FbmFibGVkID0gJ2JhbGFuY2VkJyAtaW4gJHVwOyAkckQuRW5hYmxlZCA9ICdwZXJmb3JtYW5jZScgLWluICR1cAogICAgICAgICAgICAkY1JULkVuYWJsZWQgPSBbYm9vbF0kay5hY2VpdGEucnQ7ICRjU29tLkVuYWJsZWQgPSAkay5hY2VpdGEuc29tIC1uZSAkZmFsc2UKICAgICAgICAgICAgU2V0LURpY2FMaW5rICRkRGxzcyAkKGlmICgkcy5EbHNzKSB7ICcnIH0gZWxzZSB7ICJETFNTIGluZGlzcG9uw612ZWw6ICQoJHMuRGxzc1BvcnF1ZSkuIiB9KQogICAgICAgIH0gZWxzZSB7CiAgICAgICAgICAgIGZvcmVhY2ggKCRjIGluICRyUSwgJHJCLCAkckQpIHsgJGMuRW5hYmxlZCA9ICRzLkRsc3MgfQogICAgICAgICAgICBTZXQtRGljYUxpbmsgJGREbHNzICQoaWYgKCRzLkRsc3MgLW9yICRraXQpIHsgJycgfSBlbHNlIHsgIkRMU1MgaW5kaXNwb27DrXZlbDogJCgkcy5EbHNzUG9ycXVlKS4iIH0pCiAgICAgICAgICAgICRyRGwuRW5hYmxlZCA9IFtib29sXSRzY3JpcHQ6RGxzcyAtYW5kIC1ub3QgJEwuRXhlVW5pY28KICAgICAgICB9CiAgICAgICAgJG1mID0gR2V0LU1ua0ZhbHRhCiAgICAgICAgJGNNbmsuRW5hYmxlZCA9IC1ub3QgJG1mCiAgICAgICAgJGNNbmsuVGV4dCA9IGlmICgkbWYpIHsgIk1vdXNlIGUgdGVjbGFkbyDigJQgJG1mIiB9IGVsc2UgeyAnTW91c2UgZSB0ZWNsYWRvIChvIGN1cnNvciBmaWNhIHByZXNvIG5vIGpvZ287IEFsdC1UYWIgc29sdGEpJyB9CiAgICAgICAgIyB2ZWxvY2lkYWRlIGRhIGPDom1lcmE6IHPDsyBubyBQQyBsb2NhbCwgY29tIG8gYXJxdWl2byBkZSB0ZWNsYXMgZSBvIG1vdXNlIGUgdGVjbGFkbyBkaXNwb27DrXZlbAogICAgICAgICR0ZW1TZW5zID0gJEwuVGlwbyAtZXEgJ2xvY2FsJyAtYW5kIC1ub3QgJG1mCiAgICAgICAgZm9yZWFjaCAoJGMgaW4gJGxTZW5zLCAkdGJTZW5zLCAkbFNlbnNWLCAkYlRlYywgJGJTZW5zUCwgJGRTZW5zKSB7ICRjLlZpc2libGUgPSAkTC5UaXBvIC1lcSAnbG9jYWwnIH0KICAgICAgICBmb3JlYWNoICgkYyBpbiAkbFNlbnMsICR0YlNlbnMsICRsU2Vuc1YsICRiVGVjLCAkYlNlbnNQKSB7ICRjLkVuYWJsZWQgPSAkdGVtU2VucyB9CiAgICAgICAgaWYgKCRMLlRpcG8gLWVxICdsb2NhbCcgLWFuZCAtbm90ICRzY3JpcHQ6U2Vuc01leGVuZG8pIHsKICAgICAgICAgICAgJHN2ID0gR2V0LVNlbnNNbmsKICAgICAgICAgICAgaWYgKCRudWxsIC1uZSAkc3YpIHsgJHNjcmlwdDpTZW5zQ2FycmVnYW5kbyA9ICR0cnVlOyAkdGJTZW5zLlZhbHVlID0gW01hdGhdOjpNaW4oJHRiU2Vucy5NYXhpbXVtLCBbTWF0aF06Ok1heCgkdGJTZW5zLk1pbmltdW0sIFtpbnRdW01hdGhdOjpSb3VuZCgkc3YgLyAkU2Vuc1Bhc3NvKSkpOyAkc2NyaXB0OlNlbnNDYXJyZWdhbmRvID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICRsU2Vuc1YuVGV4dCA9ICRzdi5Ub1N0cmluZygnMC4wMDAnLCBbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkludmFyaWFudEN1bHR1cmUpIH0KICAgICAgICAgICAgIyB2YWxpZGHDp8OjbyBkbyBhcnF1aXZvIHBhcmEgbyBleGUgcXVlIHZhaSByb2RhcjogdW0gbm9tZS90ZWNsYSBkZXNjb25oZWNpZG8gZGVzbGlnYSBvIG1vdXNlIGUgdGVjbGFkbyBubyBqb2dvCiAgICAgICAgICAgICR0diA9IGlmICgkbWYpIHsgJG51bGwgfSBlbHNlIHsgVGVzdC1BcnF1aXZvVGVjbGFzICRMLk1ua0luaSAoVGVzdC1FeGVWZWljdWxvIChHZXQtQ2hhbWFkYSAkci5PcGNvZXMpLkV4ZSkgfQogICAgICAgICAgICBpZiAoJHR2IC1hbmQgLW5vdCAkdHYuT2spIHsKICAgICAgICAgICAgICAgICRkU2Vucy5UZXh0ID0gIkF0ZW7Dp8OjbzogbyBqb2dvIHJlY3VzYXJpYSBvIGFycXVpdm8gZGUgdGVjbGFzICgkKCR0di5FcnJvKSkgZSBvIG1vdXNlIGUgdGVjbGFkbyBmaWNhcmlhIGRlc2xpZ2Fkby4gQ29ycmlqYSBlbSBFZGl0YXIgdGVjbGFzLiIKICAgICAgICAgICAgICAgICRkU2Vucy5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNzAsIDYwLCAwKQogICAgICAgICAgICB9IGVsc2VpZiAoLW5vdCAkc2NyaXB0OlNlbnNNc2cpIHsKICAgICAgICAgICAgICAgICRkU2Vucy5Gb3JlQ29sb3IgPSAkY2luemEKICAgICAgICAgICAgICAgICRkU2Vucy5UZXh0ID0gaWYgKCRtZikgeyAnJyB9IGVsc2VpZiAoJG51bGwgLWVxICRzdikgeyAnTsOjbyBhY2hlaSBhIGxpbmhhIFNlbnNpdGl2aXR5IG5vIGFycXVpdm8gZGUgdGVjbGFzOiBtb3ZlciBvIGNvbnRyb2xlIGFjcmVzY2VudGEuJyB9CiAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIGVsc2VpZiAoJHR2LkNhcnJvKSB7ICIkKCR0di5DYXJybykgVmFsZSBhbyBhYnJpciBvIGpvZ28uIiB9CiAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIGVsc2UgeyAiUGFkcsOjbyAkKCRTZW5zUGFkcmFvLlRvU3RyaW5nKCcwLjAwMCcsIFtHbG9iYWxpemF0aW9uLkN1bHR1cmVJbmZvXTo6SW52YXJpYW50Q3VsdHVyZSkpLiBNYWlvciA9IGdpcmEgbWFpcyByw6FwaWRvLiBWYWxlIG5hIHByw7N4aW1hIHZleiBxdWUgYWJyaXIgbyBqb2dvLiIgfQogICAgICAgICAgICB9CiAgICAgICAgfQogICAgICAgICRlaERsc3MgPSAkci5PcGNvZXMuVXBzY2FsaW5nIC1pbiAncXVhbGl0eScsJ2JhbGFuY2VkJywncGVyZm9ybWFuY2UnCiAgICAgICAgJGNGRy5FbmFibGVkID0gJHMuRmcgLWFuZCAkZWhEbHNzCiAgICAgICAgJGNGRC5FbmFibGVkID0gJGNGRy5FbmFibGVkIC1hbmQgJGNGRy5DaGVja2VkCiAgICAgICAgU2V0LURpY2FMaW5rICRkRkcgJChpZiAoJGtpdCAtYW5kIC1ub3QgJGtvKSB7ICcnIH0gZWxzZWlmICgtbm90ICRzLkZnKSB7ICJJbmRpc3BvbsOtdmVsOiAkKCRzLkZnUG9ycXVlKS4iIH0gZWxzZWlmICgtbm90ICRlaERsc3MpIHsgJ0VzY29saGEgdW0gbW9kbyBETFNTIHBhcmEgbGliZXJhci4nIH0gZWxzZSB7ICJOZXN0YSBwbGFjYTogJCgkcy5GZ1RpcG8pIiB9KQogICAgICAgICRjQ2guRW5hYmxlZCA9ICRyLk9wY29lcy5CdWlsZCAtZXEgJ2Rsc3MnOyAkY0NoLlZpc2libGUgPSAtbm90ICRMLkV4ZVVuaWNvIC1hbmQgLW5vdCAka2l0CiAgICAgICAgaWYgKCRMLlRpcG8gLWVxICdsb2NhbCcpIHsKICAgICAgICAgICAgIyBwcmVwYXJvIGRvIGV4ZSBxdWUgdmFpIHJvZGFyIGNvbSBlc3RhcyBvcMOnw7VlcyAobWFyY2EgcG9yIGhhc2gpICsgcGVyZmlsIHN1Z2VyaWRvCiAgICAgICAgICAgICRjYyA9IEdldC1DaGFtYWRhICRyLk9wY29lczsgJHBlID0gR2V0LVByZXBhcm8gJGNjLkV4ZSAkY2MuQnVpbGQKICAgICAgICAgICAgJHRwID0gR2V0LVRleHRvUHJlcGFybyAkcGU7ICRsayA9IGlmICgtbm90ICRwZS5Qb2RlKSB7ICcnIH0gZWxzZWlmICgkcGUuRmVpdG8pIHsgJ1ByZXBhcmFyIGRlIG5vdm8nIH0gZWxzZSB7ICdQcmVwYXJhciBvIGpvZ28uLi4nIH0KICAgICAgICAgICAgJGRQcmVwLlRleHQgPSBpZiAoJGxrKSB7ICIkdHAgICRsayIgfSBlbHNlIHsgJHRwIH0KICAgICAgICAgICAgJGRQcmVwLkxpbmtBcmVhID0gaWYgKCRsaykgeyBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkxpbmtBcmVhKCgkdHAuTGVuZ3RoICsgMiksICRsay5MZW5ndGgpIH0gZWxzZSB7IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuTGlua0FyZWEoMCwgMCkgfQogICAgICAgICAgICAkZFByZXAuRm9yZUNvbG9yID0gaWYgKCRwZS5GZWl0bykgeyBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigzMCwgMTIwLCA1MCkgfSBlbHNlIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkgfQogICAgICAgICAgICAkZFBlcmZpbC5UZXh0ID0gR2V0LVRleHRvUGVyZmlsCiAgICAgICAgfSBlbHNlaWYgKCRMLlRlbVByZXBhcmFyKSB7CiAgICAgICAgICAgICMga2l0IDIwOiBvIGVzdGFkbyB2ZW0gZG8gd29ya2VyOyBvIC1Kb2dhciBkbyBraXQgasOhIHByw6ktY2FycmVnYSwgZW50w6NvIGFxdWkgc8OzIGluZm9ybWEgZSBvZmVyZWNlIGEgamFuZWxhCiAgICAgICAgICAgICRwZSA9IEdldC1QcmVwYXJvICcnICcnCiAgICAgICAgICAgICR0cCA9IEdldC1UZXh0b1ByZXBhcm8gJHBlOyAkbGsgPSBpZiAoLW5vdCAkcGUuUG9kZSkgeyAnJyB9IGVsc2VpZiAoJHBlLktpdC5yb2RhbmRvKSB7ICdWZXIgbyBwcmVwYXJvJyB9IGVsc2VpZiAoJHBlLkZlaXRvKSB7ICdQcmVwYXJhciBkZSBub3ZvJyB9IGVsc2UgeyAnUHJlcGFyYXIgbyBqb2dvLi4uJyB9CiAgICAgICAgICAgICRkUHJlcC5UZXh0ID0gaWYgKCRsaykgeyAiJHRwICAkbGsiIH0gZWxzZSB7ICR0cCB9CiAgICAgICAgICAgICRkUHJlcC5MaW5rQXJlYSA9IGlmICgkbGspIHsgTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5MaW5rQXJlYSgoJHRwLkxlbmd0aCArIDIpLCAkbGsuTGVuZ3RoKSB9IGVsc2UgeyBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkxpbmtBcmVhKDAsIDApIH0KICAgICAgICAgICAgJGRQcmVwLkZvcmVDb2xvciA9IGlmICgkcGUuRmVpdG8pIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMzAsIDEyMCwgNTApIH0gZWxzZSB7IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDE3MCwgNjAsIDApIH0KICAgICAgICB9CiAgICAgICAgaWYgKCRrbykgeyAkZFBlcmZpbC5UZXh0ID0gR2V0LVRleHRvUGVyZmlsIH0KICAgICAgICAjIG11bHRpcGxheWVyCiAgICAgICAgJG1wRmFsdGEgPSBHZXQtTXBGYWx0YQogICAgICAgICR0Tm9tZS5FbmFibGVkID0gLW5vdCAkbXBGYWx0YQogICAgICAgICRkTm9tZS5UZXh0ID0gaWYgKCRtcEZhbHRhKSB7ICJJbmRpc3BvbsOtdmVsOiAkbXBGYWx0YS4iIH0gZWxzZWlmICgkci5PcGNvZXMuTm9tZSAtbm90bWF0Y2ggJFJlZ2V4Tm9tZSkgeyAnTGV0cmFzIHNlbSBhY2VudG8sIG7Dum1lcm9zLCBlc3Bhw6dvLCBfIG91IC0gKGF0w6kgMjQpLicgfSBlbHNlIHsgJ8OJIG8gbm9tZSBxdWUgb3Mgb3V0cm9zIGpvZ2Fkb3JlcyB2ZWVtLicgfQogICAgICAgICRsTXBPcC5UZXh0ID0gaWYgKCRrbykgeyAiVXNhIGFzIG9ww6fDtWVzIGVzY29saGlkYXMgbmEgYWJhIEpvZ2FyLiAkVHh0S2l0U2Vydmlkb3IiIH0gZWxzZWlmICgka2l0KSB7ICRUeHRLaXRTZXJ2aWRvciB9IGVsc2UgeyAnVXNhIGEgdmVyc8OjbyBlIGFzIG9ww6fDtWVzIGVzY29saGlkYXMgbmEgYWJhIEpvZ2FyLicgfQogICAgICAgICMgYWp1ZGFyCiAgICAgICAgJGUgPSBHZXQtRXN0YWRvQWp1ZGEKICAgICAgICAkbEFqRXN0LlRleHQgPSBpZiAoLW5vdCAkZS5EaXNwb25pdmVsKSB7ICJJbmRpc3BvbsOtdmVsIG5lc3RlIFBDOiAkKCRlLlBvcnF1ZSkuIiB9IGVsc2UgeyAiQWdvcmE6ICQoJGUuVGV4dG8pIiB9CiAgICAgICAgJGJQYS5WaXNpYmxlID0gJGUuRGlzcG9uaXZlbCAtYW5kICRlLlBvZGVQYXJhckFnb3JhCiAgICAgICAgIyBjb21wb25lbnRlcyAoYSBjb25mZXLDqm5jaWEgY3VzdGEgfjEgczogc8OzIHF1YW5kbyBhIGFiYSBlc3TDoSBhYmVydGEgb3UgasOhIGjDoSBlc3RhZG8gZ3VhcmRhZG8pCiAgICAgICAgaWYgKCRyLk9wY29lcy5Nb2RvIC1lcSAnY29tcG9uZW50ZXMnIC1vciAkc2NyaXB0OlBhY0NhY2hlKSB7CiAgICAgICAgICAgICRwcyA9IEdldC1Fc3RhZG9QYWNvdGVzCiAgICAgICAgICAgIGZvcmVhY2ggKCRwYWMgaW4gJFBhY290ZXMuVmFsdWVzKSB7CiAgICAgICAgICAgICAgICAkcGUgPSAkcHNbJHBhYy5JZF07ICR1ID0gJENvVWlbJHBhYy5JZF0KICAgICAgICAgICAgICAgICR1LkVzdGFkby5UZXh0ID0gR2V0LVRleHRvUGFjb3RlICRwYWMgJHBlCiAgICAgICAgICAgICAgICAkdS5Fc3RhZG8uRm9yZUNvbG9yID0gaWYgKCRwZS5Fc3RhZG8gLWVxICdvaycgLWFuZCAtbm90ICRwZS5BcGxpY2EpIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMzAsIDEyMCwgNTApIH0gZWxzZWlmICgkcGUuQXBsaWNhKSB7ICRjaW56YSB9IGVsc2UgeyBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigxNzAsIDYwLCAwKSB9CiAgICAgICAgICAgICAgICAkdS5Cb3Rhby5UZXh0ID0gaWYgKCRzY3JpcHQ6QmFpeGFuZG8gLWFuZCAkc2NyaXB0OkJhaXhhbmRvLklkIC1lcSAkcGFjLklkKSB7ICdCYWl4YW5kby4uLicgfSBlbHNlaWYgKCRwZS5Fc3RhZG8gLWVxICdvaycpIHsgJ0luc3RhbGFkbycgfSBlbHNlaWYgKCRwZS5Fc3RhZG8gLWVxICdpbnZhbGlkbycpIHsgJ0JhaXhhciBkZSBub3ZvLi4uJyB9IGVsc2UgeyAnQmFpeGFyLi4uJyB9CiAgICAgICAgICAgICAgICAkdS5Cb3Rhby5FbmFibGVkID0gKC1ub3QgJHNjcmlwdDpCYWl4YW5kbykgLWFuZCAoLW5vdCAkcGUuQXBsaWNhKSAtYW5kICRwZS5Qb2RlIC1hbmQgJHBlLkVzdGFkbyAtbmUgJ29rJwogICAgICAgICAgICB9CiAgICAgICAgfQogICAgICAgICMgYm90w6NvIGUgcmVzdW1vCiAgICAgICAgc3dpdGNoICgkci5PcGNvZXMuTW9kbykgewogICAgICAgICAgICAnYWp1ZGFyJyAgICAgIHsgJGJKLlRleHQgPSBpZiAoLW5vdCAkZS5EaXNwb25pdmVsKSB7ICdJTkRJU1BPTsONVkVMJyB9IGVsc2UgeyBzd2l0Y2ggKCRlLkFjYW8pIHsgJ2VudHJhcicgeyAnRU5UUkFSIE5BIEZJTEEnIH0gJ3NhaXInIHsgJ1NBSVIgREEgRklMQScgfSAnY29udGludWFyJyB7ICdDT05USU5VQVIgTkEgRklMQScgfSBkZWZhdWx0IHsgJ1BBUkFORE8uLi4nIH0gfSB9CiAgICAgICAgICAgICAgICAgICAgICAgICAgICAkYkouRW5hYmxlZCA9ICRlLkRpc3Bvbml2ZWwgLWFuZCBbYm9vbF0kZS5BY2FvIH0KICAgICAgICAgICAgJ211bHRpcGxheWVyJyB7ICRiSi5UZXh0ID0gJ0VOVFJBUiBOTyBNVUxUSVBMQVlFUic7ICRiSi5FbmFibGVkID0gKC1ub3QgJG1wRmFsdGEpIC1hbmQgKCRyLk9wY29lcy5Ob21lIC1tYXRjaCAkUmVnZXhOb21lKSB9CiAgICAgICAgICAgICdjb21wb25lbnRlcycgeyAkYkouVGV4dCA9ICdWT0xUQVIgUEFSQSBKT0dBUic7ICRiSi5FbmFibGVkID0gJHRydWUgfQogICAgICAgICAgICBkZWZhdWx0ICAgICAgIHsgJGJKLlRleHQgPSAnSk9HQVInOyAkYkouRW5hYmxlZCA9ICR0cnVlIH0KICAgICAgICB9CiAgICAgICAgJGJKLkJhY2tDb2xvciA9IGlmICgkYkouRW5hYmxlZCkgeyBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigzMCwgMTQwLCA2MCkgfSBlbHNlIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTUwLCAxNTAsIDE1MCkgfQogICAgICAgICRsUmVzLlRleHQgPSBHZXQtUmVzdW1vICRyCiAgICB9IGZpbmFsbHkgeyAkc2NyaXB0Om9jdXBhZG8gPSAkZmFsc2UgfQp9CgpTZXQtTmFKYW5lbGEgJGVudHJhZGE7ICR0Tm9tZS5UZXh0ID0gJGVudHJhZGEuTm9tZQokdGFicy5TZWxlY3RlZEluZGV4ID0gc3dpdGNoICgkZW50cmFkYS5Nb2RvKSB7ICdhanVkYXInIHsgMSB9ICdtdWx0aXBsYXllcicgeyAyIH0gJ2NvbXBvbmVudGVzJyB7IDMgfSBkZWZhdWx0IHsgMCB9IH0KZm9yZWFjaCAoJGMgaW4gJHJTLCAkclgsICRyUHIsICRyQ2gsICRyUSwgJHJCLCAkckQsICRySiwgJHJEbCkgeyAkYy5BZGRfQ2hlY2tlZENoYW5nZWQoeyBwYXJhbSgkcywgJGUpIGlmICgkcy5DaGVja2VkKSB7IFVwZGF0ZS1KYW5lbGEgJHMgfSB9KSB9CmZvcmVhY2ggKCRjIGluICRjUlQsICRjRkcsICRjRkQsICRjQ2gsICRjU29tLCAkY01uaykgeyAkYy5BZGRfQ2hlY2tlZENoYW5nZWQoeyBwYXJhbSgkcywgJGUpIFVwZGF0ZS1KYW5lbGEgJHMgfSkgfQokdE5vbWUuQWRkX1RleHRDaGFuZ2VkKHsgVXBkYXRlLUphbmVsYSAkdE5vbWUgfSkKIyBQcmltZWlyYSB2ZXogbm8ga2l0IChzZW0gbGF1bmNoZXIuanNvbik6IGFzIG9ww6fDtWVzIGNvbWXDp2FtIHBlbG8gcGFkcmFvIGRhIHZlcnPDo28gcGFyYSBqb2dhciAodW1hIHZleiBzw7MpLgpmdW5jdGlvbiBVc2UtUGFkcmFvS2l0IHsKICAgIGlmICgtbm90ICRzY3JpcHQ6U2VtUHJlZnMgLW9yICRzY3JpcHQ6UGFkcmFvQXBsaWNhZG8pIHsgcmV0dXJuIH0KICAgICRrID0gR2V0LU9wY29lc0tpdDsgaWYgKC1ub3QgJGsgLW9yIC1ub3QgJGsucGFkcmFvKSB7IHJldHVybiB9CiAgICAkbyA9IEdldC1EYUphbmVsYTsgZm9yZWFjaCAoJGMgaW4gJGsucGFkcmFvLktleXMpIHsgaWYgKCRrLnBhZHJhb1skY10pIHsgJG9bJGNdID0gJGsucGFkcmFvWyRjXSB9IH0KICAgICRzY3JpcHQ6b2N1cGFkbyA9ICR0cnVlOyB0cnkgeyBTZXQtTmFKYW5lbGEgJG8gfSBmaW5hbGx5IHsgJHNjcmlwdDpvY3VwYWRvID0gJGZhbHNlIH0KICAgICRzY3JpcHQ6UGFkcmFvQXBsaWNhZG8gPSAkdHJ1ZQp9ClVzZS1QYWRyYW9LaXQgICAjIGNvbSByZXNwb3N0YSBqw6EgZGlzcG9uw612ZWwgKHRlc3RlcyksIGFwbGljYSBuYSBob3JhCiMgdmVsb2NpZGFkZSBkYSBjw6JtZXJhOiBncmF2YSAwLDcgcyBkZXBvaXMgZGUgcGFyYXIgZGUgbWV4ZXIgKG7Do28gYSBjYWRhIHBhc3NvIGRvIGNvbnRyb2xlKQokcmVsU2VucyA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGltZXI7ICRyZWxTZW5zLkludGVydmFsID0gNzAwCiRyZWxTZW5zLkFkZF9UaWNrKHsKICAgICRyZWxTZW5zLlN0b3AoKQogICAgJHYgPSAkdGJTZW5zLlZhbHVlICogJFNlbnNQYXNzbzsgJG0gPSBTZXQtU2Vuc01uayAkdjsgJHNjcmlwdDpTZW5zTWV4ZW5kbyA9ICRmYWxzZQogICAgJHNjcmlwdDpTZW5zTXNnID0gW2Jvb2xdJG0KICAgICRkU2Vucy5UZXh0ID0gaWYgKCRtKSB7ICJOw6NvIGdyYXZlaTogJG0uIiB9IGVsc2UgeyAiR3JhdmFkbzogJCgkdi5Ub1N0cmluZygnMC4wMDAnLCBbR2xvYmFsaXphdGlvbi5DdWx0dXJlSW5mb106OkludmFyaWFudEN1bHR1cmUpKS4gVmFsZSBuYSBwcsOzeGltYSB2ZXogcXVlIGFicmlyIG8gam9nby4iIH0KICAgICRkU2Vucy5Gb3JlQ29sb3IgPSBpZiAoJG0pIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkgfSBlbHNlIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMzAsIDEyMCwgNTApIH0KfSkKJHRiU2Vucy5BZGRfVmFsdWVDaGFuZ2VkKHsKICAgIGlmICgkc2NyaXB0OlNlbnNDYXJyZWdhbmRvKSB7IHJldHVybiB9CiAgICAkbFNlbnNWLlRleHQgPSAoJHRiU2Vucy5WYWx1ZSAqICRTZW5zUGFzc28pLlRvU3RyaW5nKCcwLjAwMCcsIFtHbG9iYWxpemF0aW9uLkN1bHR1cmVJbmZvXTo6SW52YXJpYW50Q3VsdHVyZSkKICAgICRzY3JpcHQ6U2Vuc01leGVuZG8gPSAkdHJ1ZTsgJHJlbFNlbnMuU3RvcCgpOyAkcmVsU2Vucy5TdGFydCgpCn0pCiRiVGVjLkFkZF9DbGljayh7IGlmICgkTC5NbmtJbmkgLWFuZCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkTC5NbmtJbmkpKSB7ICRzY3JpcHQ6UHJvY05vdGVwYWQgPSBTdGFydC1Qcm9jZXNzIG5vdGVwYWQuZXhlIC1Bcmd1bWVudExpc3QgImAiJCgkTC5NbmtJbmkpYCIiIC1QYXNzVGhydSB9IH0pCiRiU2Vuc1AuQWRkX0NsaWNrKHsgJHRiU2Vucy5WYWx1ZSA9IFtpbnRdW01hdGhdOjpSb3VuZCgkU2Vuc1BhZHJhbyAvICRTZW5zUGFzc28pIH0pCiR0YWJzLkFkZF9TZWxlY3RlZEluZGV4Q2hhbmdlZCh7ICRsU3QuVGV4dCA9ICcnOyBpZiAoKEdldC1Nb2RvQWJhKSAtZXEgJ2NvbXBvbmVudGVzJyAtYW5kIC1ub3QgJHNjcmlwdDpCYWl4YW5kbykgeyAkc2NyaXB0OlBhY0NhY2hlID0gJG51bGwgfQogICAgaWYgKChHZXQtTW9kb0FiYSkgLWVxICdqb2dhcicpIHsgUmVxdWVzdC1PcGNvZXNLaXQgfSAgICMgYW8gYWJyaXIgYSBhYmEgKG7Do28gZW0gbG9vcCk7IGEgcmVzcG9zdGEgY2hlZ2EgcGVsbyByZWzDs2dpbwogICAgVXBkYXRlLUphbmVsYSAkdGFicyB9KQokcmVsb2dpbyA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGltZXI7ICRyZWxvZ2lvLkludGVydmFsID0gNDAwMAokc2NyaXB0OlByb2NBYnJpciA9ICRudWxsOyAkc2NyaXB0OkJhaXhhbmRvID0gJG51bGw7ICRzY3JpcHQ6UGFjQ2FjaGUgPSAkbnVsbAokcmVsb2dpby5BZGRfVGljayh7CiAgICBpZiAoUmVjZWl2ZS1PcGNvZXNLaXQpIHsgICAjIGNoZWdvdSBhIHJlc3Bvc3RhIGRvIC1Kb2dhck9wY29lcwogICAgICAgIFVzZS1QYWRyYW9LaXQ7IFVwZGF0ZS1KYW5lbGEgJG51bGw7IHJldHVybgogICAgfQogICAgaWYgKCRzY3JpcHQ6UHJvY05vdGVwYWQgLWFuZCAkc2NyaXB0OlByb2NOb3RlcGFkLkhhc0V4aXRlZCkgeyAkc2NyaXB0OlByb2NOb3RlcGFkID0gJG51bGw7ICRzY3JpcHQ6U2Vuc01zZyA9ICRmYWxzZTsgVXBkYXRlLUphbmVsYSAkbnVsbDsgcmV0dXJuIH0gICAjIHJldmFsaWRhIG8gYXJxdWl2byBkZSB0ZWNsYXMgZGVwb2lzIGRlIGVkaXRhcgogICAgaWYgKCRzY3JpcHQ6QmFpeGFuZG8gLWFuZCAkc2NyaXB0OkJhaXhhbmRvLlByb2MuSGFzRXhpdGVkKSB7ICAgIyBmaW0gZG8gZG93bmxvYWQgZGUgdW0gY29tcG9uZW50ZQogICAgICAgICRtID0gQ29tcGxldGUtQmFpeGFyOyAkbENvU3QuVGV4dCA9ICRtOyBVcGRhdGUtSmFuZWxhICRudWxsCiAgICAgICAgJG9rID0gJG0gLWxpa2UgJyppbnN0YWxhZG8gZSBjb25mZXJpZG8qJwogICAgICAgIFt2b2lkXVtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygkbSwgJ0dUQSBWSSDigJQgY29tcG9uZW50ZXMgb3BjaW9uYWlzJywgJ09LJywgJChpZiAoJG9rKSB7J0luZm9ybWF0aW9uJ30gZWxzZSB7J1dhcm5pbmcnfSkpCiAgICAgICAgcmV0dXJuCiAgICB9CiAgICBpZiAoJHNjcmlwdDpQcm9jQWJyaXIgLWFuZCAkc2NyaXB0OlByb2NBYnJpci5IYXNFeGl0ZWQpIHsgICAjIHJlc3VsdGFkbyBkYSBpbnNjcmnDp8OjbyBzZW0gY29udml0ZQogICAgICAgICRjID0gJHNjcmlwdDpQcm9jQWJyaXIuRXhpdENvZGU7ICRzY3JpcHQ6UHJvY0FicmlyID0gJG51bGw7ICRzY3JpcHQ6RXN0YWRvQ2FjaGUgPSAkbnVsbAogICAgICAgICRsU3QuVGV4dCA9IEdldC1UZXh0b0FicmlyICRjOyBVcGRhdGUtSmFuZWxhICRudWxsCiAgICAgICAgaWYgKCRjIC1uZSAwKSB7IFt2b2lkXVtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygoR2V0LVRleHRvQWJyaXIgJGMpLCAnR1RBIFZJIOKAlCBmaWxhIGRlIHRlc3RlcycsICdPSycsICQoaWYgKCRjIC1lcSA1KSB7J0luZm9ybWF0aW9uJ30gZWxzZSB7J1dhcm5pbmcnfSkpIH0KICAgICAgICByZXR1cm4KICAgIH0KICAgIGlmICgoR2V0LU1vZG9BYmEpIC1lcSAnYWp1ZGFyJyAtYW5kICRMLlRpcG8gLWVxICdraXQnKSB7IFVwZGF0ZS1KYW5lbGEgJG51bGwgfQp9KTsgJHJlbG9naW8uU3RhcnQoKQpVcGRhdGUtSmFuZWxhICRudWxsCgokYlMuQWRkX0NsaWNrKHsKICAgICRyID0gUmVzb2x2ZS1PcGNvZXMgKEdldC1EYUphbmVsYSkKICAgICR2ID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5Gb3JtOyAkdi5UZXh0ID0gJ08gcXVlIHZhaSBzZXIgZmVpdG8nOyAkdi5DbGllbnRTaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDg2MCwgNTYwKTsgJHYuU3RhcnRQb3NpdGlvbiA9ICdDZW50ZXJQYXJlbnQnCiAgICAkdGIgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlRleHRCb3g7ICR0Yi5NdWx0aWxpbmUgPSAkdHJ1ZTsgJHRiLlJlYWRPbmx5ID0gJHRydWU7ICR0Yi5TY3JvbGxCYXJzID0gJ0JvdGgnOyAkdGIuV29yZFdyYXAgPSAkZmFsc2UKICAgICR0Yi5Eb2NrID0gJ0ZpbGwnOyAkdGIuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnQ29uc29sYXMnLCA5LjUpOyAkdGIuVGV4dCA9IEZvcm1hdC1TaW11bGFjYW8gJHI7ICR2LkNvbnRyb2xzLkFkZCgkdGIpCiAgICAkdi5BZGRfU2hvd24oeyAkdGIuU2VsZWN0aW9uU3RhcnQgPSAwOyAkdGIuU2VsZWN0aW9uTGVuZ3RoID0gMCB9KQogICAgW3ZvaWRdJHYuU2hvd0RpYWxvZygkZikKfSkKCiMgLS0tLSBqYW5lbGEgIlByZXBhcmFyIG8gam9nbyIgKFBDIGxvY2FsKS4gRXRhcGFzIGVtIGZpbGE7IHBhdXNhciBzb2x0YSBhIHBsYWNhOyBjb250aW51YXIgcmV0b21hIHBlbG8gY2FjaGUuCmZ1bmN0aW9uIFN0YXJ0LVByZXBFdGFwYSB7CiAgICAkcCA9ICRzY3JpcHQ6UHJlcDsgJHUgPSAkc2NyaXB0OlByZXBVaQogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7ICAgIyBvIGtpdCByb2RhIGFzIGV0YXBhcyBlbSBzZWd1bmRvIHBsYW5vOyBhIGphbmVsYSBzw7MgYWNvbXBhbmhhIHBlbG8gZXN0YWRvCiAgICAgICAgJGtwID0gU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtV2luZG93U3R5bGUgSGlkZGVuIC1Xb3JraW5nRGlyZWN0b3J5ICRMLlJhaXogLVBhc3NUaHJ1IC1Bcmd1bWVudExpc3QgQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiQoJEwuV29ya2VyKWAiIiwgJy1QcmVwYXJhckpvZ28nLCAnaW5pY2lhcicpCiAgICAgICAgdHJ5IHsgW3ZvaWRdJGtwLkhhbmRsZSB9IGNhdGNoIHt9CiAgICAgICAgJHAuS2l0UHJvYyA9ICRrcDsgJHUuSW5pLkVuYWJsZWQgPSAkZmFsc2U7ICR1LlBhdS5FbmFibGVkID0gJHRydWU7ICR1LlN0LlRleHQgPSAnUGVkaW5kbyBhbyBraXQgcGFyYSBwcmVwYXJhci4uLic7IHJldHVybgogICAgfQogICAgaWYgKC1ub3QgJHAuVG9rKSB7ICR0b2sgPSBbZ3VpZF06Ok5ld0d1aWQoKS5Ub1N0cmluZygnTicpLlN1YnN0cmluZygwLCA4KTsgJG0gPSBMb2NrLVBsYWNhICR0b2s7IGlmICgkbSkgeyAkdS5TdC5UZXh0ID0gJG07IHJldHVybiB9OyAkcC5Ub2sgPSAkdG9rIH0KICAgIHRyeSB7ICRwLkpvYiA9IFN0YXJ0LUV0YXBhICRwLkUgJHAuUGxhbm9bJHAuSWR4XSB9IGNhdGNoIHsgVW5sb2NrLVBsYWNhICRwLlRvazsgJHAuVG9rID0gJyc7ICR1LlN0LlRleHQgPSAiTsOjbyBjb25zZWd1aSBhYnJpciBvIHByZXBhcm86ICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIjsgcmV0dXJuIH0KICAgICR1LkluaS5FbmFibGVkID0gJGZhbHNlOyAkdS5QYXUuRW5hYmxlZCA9ICR0cnVlOyAkdS5TdC5UZXh0ID0gJ0NvbWXDp2FuZG8uLi4nCn0KZnVuY3Rpb24gU3VzcGVuZC1QcmVwIHsKICAgICRwID0gJHNjcmlwdDpQcmVwOyAkdSA9ICRzY3JpcHQ6UHJlcFVpCiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsKICAgICAgICBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1XaW5kb3dTdHlsZSBIaWRkZW4gLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiAtQXJndW1lbnRMaXN0IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkKCRMLldvcmtlcilgIiIsICctUHJlcGFyYXJKb2dvJywgJ3BhdXNhcicpIHwgT3V0LU51bGwKICAgICAgICAkcC5LaXRQcm9jID0gJG51bGw7ICRwLktpdFZpc3RvID0gJGZhbHNlCiAgICAgICAgJHUuSW5pLlRleHQgPSAnQ29udGludWFyJzsgJHUuSW5pLkVuYWJsZWQgPSAkdHJ1ZTsgJHUuUGF1LkVuYWJsZWQgPSAkZmFsc2UKICAgICAgICAkdS5TdC5UZXh0ID0gJ1BhdXNhZG8uIE8gcXVlIGrDoSBmb2kgZmVpdG8gZmljYSBubyBjYWNoZSBkbyBraXQ7IENvbnRpbnVhciByZXRvbWEgZGUgb25kZSBwYXJvdS4nOyByZXR1cm4KICAgIH0KICAgIFN0b3AtRXRhcGEgJHAuSm9iOyAkcC5Kb2IgPSAkbnVsbDsgaWYgKCRwLlRvaykgeyBVbmxvY2stUGxhY2EgJHAuVG9rOyAkcC5Ub2sgPSAnJyB9CiAgICAkdS5JbmkuVGV4dCA9ICdDb250aW51YXInOyAkdS5JbmkuRW5hYmxlZCA9ICR0cnVlOyAkdS5QYXUuRW5hYmxlZCA9ICRmYWxzZQogICAgJHUuU3QuVGV4dCA9ICdQYXVzYWRvLiBPIHF1ZSBqw6EgZm9pIGZlaXRvIGZpY2Egbm8gY2FjaGU7IENvbnRpbnVhciByZXRvbWEgZGUgb25kZSBwYXJvdS4nCn0KZnVuY3Rpb24gVXBkYXRlLVByZXBLaXQgewogICAgJHAgPSAkc2NyaXB0OlByZXA7ICR1ID0gJHNjcmlwdDpQcmVwVWkKICAgIGlmICgkcC5LaXRQcm9jIC1hbmQgJHAuS2l0UHJvYy5IYXNFeGl0ZWQpIHsKICAgICAgICAkYyA9ICRwLktpdFByb2MuRXhpdENvZGU7ICRwLktpdFByb2MgPSAkbnVsbAogICAgICAgIGlmICgkYyAtbmUgMCAtYW5kICRjIC1uZSA1KSB7CiAgICAgICAgICAgICR1LlN0LlRleHQgPSBzd2l0Y2ggKCRjKSB7IDMgeyAnTyBraXQgYWluZGEgbsOjbyB0ZW0gYSBwYXN0YSBkbyBqb2dvOiBlbnRyZSBuYSBmaWxhIGRlIHRlc3RlcyBvdSBhYnJhIG8gaW5pY2lhci5jbWQgdW1hIHZlei4nIH0KICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgNCB7ICdBZ29yYSBuw6NvIGTDoTogaMOhIHVtYSBtZWRpw6fDo28gcm9kYW5kbyBvdSBvIGpvZ28gZXN0w6EgYWJlcnRvLiBUZW50ZSBkZSBub3ZvIGRhcXVpIGEgcG91Y28uJyB9CiAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIGRlZmF1bHQgeyAiTyBraXQgbsOjbyBjb25zZWd1aXUgY29tZcOnYXIgKGPDs2RpZ28gJGMpLiIgfSB9CiAgICAgICAgICAgICR1LkluaS5UZXh0ID0gJ1RlbnRhciBkZSBub3ZvJzsgJHUuSW5pLkVuYWJsZWQgPSAkdHJ1ZTsgJHUuUGF1LkVuYWJsZWQgPSAkZmFsc2U7IHJldHVybgogICAgICAgIH0KICAgICAgICAkcC5LaXRWaXN0byA9ICR0cnVlCiAgICB9CiAgICBpZiAoLW5vdCAkcC5LaXRWaXN0byAtYW5kIC1ub3QgJHAuS2l0UHJvYykgeyByZXR1cm4gfQogICAgJGsgPSBHZXQtRXN0YWRvUHJlcGFyb0tpdDsgaWYgKC1ub3QgJGspIHsgcmV0dXJuIH0KICAgIGlmICgkay5yb2RhbmRvKSB7CiAgICAgICAgJHAuS2l0VmlzdG8gPSAkdHJ1ZTsgJHNoID0gJGsuZXRhcGEgLW5lICd3YXJtJwogICAgICAgIGlmICgkcC5FdGFwYSAtbmUgJGsuZXRhcGEpIHsgJHAuRXRhcGEgPSAkay5ldGFwYTsgJHAuVDEgPSAkbnVsbDsgJHAuTjEgPSAwIH0KICAgICAgICBpZiAoW2ludF0kay5mZWl0b3MgLWd0IDAgLWFuZCAkbnVsbCAtZXEgJHAuVDEpIHsgJHAuVDEgPSBbaW50XSRrLnNlZzsgJHAuTjEgPSBbaW50XSRrLmZlaXRvcyB9CiAgICAgICAgJHIgPSBbcHNjdXN0b21vYmplY3RdQHsgRXRhcGEgPSAkKGlmICgkc2gpIHsgJ3NoYWRlcnMnIH0gZWxzZSB7ICd3YXJtJyB9KTsgRmVpdG9zID0gW2ludF0kay5mZWl0b3M7IFRvdGFsID0gW2ludF0kay50b3RhbDsgU2VnID0gW2ludF0kay5zZWc7IFQxID0gJHAuVDE7IE4xID0gJHAuTjEgfQogICAgICAgICRwYiA9IGlmICgkc2gpIHsgJHUuUGIxIH0gZWxzZSB7ICR1LlBiMS5WYWx1ZSA9ICR1LlBiMS5NYXhpbXVtOyAkdS5QYjIgfQogICAgICAgIGlmICgkci5Ub3RhbCAtZ3QgMCkgeyAkcGIuTWF4aW11bSA9ICRyLlRvdGFsOyAkcGIuVmFsdWUgPSBbTWF0aF06Ok1pbigkci5GZWl0b3MsICRyLlRvdGFsKSB9CiAgICAgICAgJHUuU3QuVGV4dCA9ICIkKGlmICgkc2gpIHsnVHJhZHV6aW5kbyBzaGFkZXJzJ30gZWxzZSB7J0FxdWVjZW5kbyBwaXBlbGluZXMnfSk6ICQoJHIuRmVpdG9zKSBkZSAkKCRyLlRvdGFsKSDCtyAkKCRyLlNlZykgcyDCtyAkKEZvcm1hdC1FdGEgJHIpYHJgblBvZGUgZmVjaGFyIGVzdGEgamFuZWxhOiBvIGtpdCBjb250aW51YSBlbSBzZWd1bmRvIHBsYW5vLiIKICAgICAgICAkdS5JbmkuRW5hYmxlZCA9ICRmYWxzZTsgJHUuUGF1LkVuYWJsZWQgPSAkdHJ1ZTsgcmV0dXJuCiAgICB9CiAgICBpZiAoJHAuS2l0UHJvYykgeyByZXR1cm4gfSAgICMgbyBpbmljaWFyIGFpbmRhIG7Do28gcmVzcG9uZGV1CiAgICAkcC5LaXRWaXN0byA9ICRmYWxzZTsgJHUuUGF1LkVuYWJsZWQgPSAkZmFsc2UKICAgIGlmICgkay5wcmVwYXJhZG8pIHsKICAgICAgICBmb3JlYWNoICgkYiBpbiAkdS5QYjEsICR1LlBiMikgeyAkYi5NYXhpbXVtID0gW01hdGhdOjpNYXgoMSwgJGIuTWF4aW11bSk7ICRiLlZhbHVlID0gJGIuTWF4aW11bSB9CiAgICAgICAgJHUuSW5pLlRleHQgPSAnUHJvbnRvJzsgJHUuSW5pLkVuYWJsZWQgPSAkZmFsc2U7ICRwLkZpbSA9ICR0cnVlOyAkdS5TdC5UZXh0ID0gIlByb250bzogam9nbyBwcmVwYXJhZG8gcGFyYSAkKCRrLm5vbWUpLiBQb2RlIGZlY2hhciBlIGpvZ2FyLiIKICAgIH0gZWxzZWlmICgkay5lcnJvKSB7ICR1LkluaS5UZXh0ID0gJ1RlbnRhciBkZSBub3ZvJzsgJHUuSW5pLkVuYWJsZWQgPSAkdHJ1ZTsgJHUuU3QuVGV4dCA9ICJGYWxob3U6ICQoJGsuZXJybykiIH0KICAgIGVsc2UgeyAkdS5JbmkuVGV4dCA9ICdDb250aW51YXInOyAkdS5JbmkuRW5hYmxlZCA9ICR0cnVlOyAkdS5TdC5UZXh0ID0gJ1BhdXNhZG8uIENvbnRpbnVhciByZXRvbWEgZGUgb25kZSBwYXJvdS4nIH0KfQpmdW5jdGlvbiBVcGRhdGUtUHJlcCB7CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsgaWYgKCRzY3JpcHQ6UHJlcCkgeyBVcGRhdGUtUHJlcEtpdCB9OyByZXR1cm4gfQogICAgJHAgPSAkc2NyaXB0OlByZXA7ICR1ID0gJHNjcmlwdDpQcmVwVWk7IGlmICgtbm90ICRwIC1vciAtbm90ICRwLkpvYikgeyByZXR1cm4gfQogICAgJHIgPSBSZWFkLUV0YXBhICRwLkpvYiAkcC5FCiAgICAkc2ggPSAkci5FdGFwYSAtZXEgJ3NoYWRlcnMnOyAkcGIgPSBpZiAoJHNoKSB7ICR1LlBiMSB9IGVsc2UgeyAkdS5QYjIgfTsgJGxiID0gaWYgKCRzaCkgeyAkdS5MMSB9IGVsc2UgeyAkdS5MMiB9CiAgICAkbm9tZUV0ID0gaWYgKCRzaCkgeyAnVHJhZHV6aW5kbyBzaGFkZXJzJyB9IGVsc2UgeyAnQXF1ZWNlbmRvIHBpcGVsaW5lcycgfQogICAgaWYgKCRyLlRvdGFsIC1ndCAwKSB7ICRwYi5NYXhpbXVtID0gJHIuVG90YWw7ICRwYi5WYWx1ZSA9IFtNYXRoXTo6TWluKCRyLkZlaXRvcywgJHIuVG90YWwpIH0KICAgICR1LlN0LlRleHQgPSAiJHtub21lRXR9OiAkKCRyLkZlaXRvcykgZGUgJChpZiAoJHNoIC1hbmQgLW5vdCAkci5SZXN1bW8pIHsnfid9KSQoJHIuVG90YWwpIMK3ICQoJHIuU2VnKSBzIMK3ICQoRm9ybWF0LUV0YSAkcikiCiAgICBpZiAoLW5vdCAkci5GaW0pIHsgcmV0dXJuIH0KICAgIFN0YXJ0LVNsZWVwIC1NaWxsaXNlY29uZHMgMzAwOyAkciA9IFJlYWQtRXRhcGEgJHAuSm9iICRwLkU7ICRwLkpvYiA9ICRudWxsCiAgICBpZiAoLW5vdCAoVGVzdC1FdGFwYU9rICRyKSkgewogICAgICAgIGlmICgkcC5Ub2spIHsgVW5sb2NrLVBsYWNhICRwLlRvazsgJHAuVG9rID0gJycgfQogICAgICAgICR1LkluaS5UZXh0ID0gJ1RlbnRhciBkZSBub3ZvJzsgJHUuSW5pLkVuYWJsZWQgPSAkdHJ1ZTsgJHUuUGF1LkVuYWJsZWQgPSAkZmFsc2UKICAgICAgICAkdS5TdC5UZXh0ID0gIkZhbGhvdSBlbSAke25vbWVFdH0gKGPDs2RpZ28gJCgkci5Db2RpZ28pKTogJCgkci5VbHRpbWEpIjsgcmV0dXJuCiAgICB9CiAgICAkcC5SZXNbJHIuRXRhcGFdID0gJHI7ICRwYi5NYXhpbXVtID0gW01hdGhdOjpNYXgoMSwgJHBiLk1heGltdW0pOyAkcGIuVmFsdWUgPSAkcGIuTWF4aW11bTsgJGxiLlRleHQgKz0gIiAg4oCUIGZlaXRvOiAkKCRyLlJlc3VtbykiCiAgICAkcC5JZHgrKwogICAgaWYgKCRwLklkeCAtbHQgJHAuUGxhbm8uQ291bnQpIHsgU3RhcnQtUHJlcEV0YXBhOyByZXR1cm4gfQogICAgaWYgKCRwLlRvaykgeyBVbmxvY2stUGxhY2EgJHAuVG9rOyAkcC5Ub2sgPSAnJyB9CiAgICBBZGQtUHJlcGFyYWRvICRwLkUgJHAuUmVzOyAkcC5GaW0gPSAkdHJ1ZQogICAgJHUuSW5pLlRleHQgPSAnUHJvbnRvJzsgJHUuSW5pLkVuYWJsZWQgPSAkZmFsc2U7ICR1LlBhdS5FbmFibGVkID0gJGZhbHNlCiAgICAkdS5TdC5UZXh0ID0gIlByb250bzogam9nbyBwcmVwYXJhZG8gcGFyYSAkKCRwLkUuTm9tZSkuIFBvZGUgZmVjaGFyIGUgam9nYXIuIgp9CmZ1bmN0aW9uIFNob3ctUHJlcGFyYXIgewogICAgaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7ICRlID0gR2V0LVByZXBhcm8gJycgJycgLUFnb3JhIH0gZWxzZSB7ICRjYyA9IEdldC1DaGFtYWRhIChSZXNvbHZlLU9wY29lcyAoR2V0LURhSmFuZWxhKSkuT3Bjb2VzOyAkZSA9IEdldC1QcmVwYXJvICRjYy5FeGUgJGNjLkJ1aWxkIH0KICAgIGlmICgtbm90ICRlLlBvZGUpIHsgW3ZvaWRdW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KChHZXQtVGV4dG9QcmVwYXJvICRlKSwgJ0dUQSBWSScsICdPSycsICdJbmZvcm1hdGlvbicpOyByZXR1cm4gfQogICAgJHNjcmlwdDpQcmVwID0gW3BzY3VzdG9tb2JqZWN0XUB7IEUgPSAkZTsgUGxhbm8gPSBAKEdldC1QbGFub1ByZXBhcm8gJGUpOyBJZHggPSAwOyBKb2IgPSAkbnVsbDsgVG9rID0gJyc7IFJlcyA9IEB7fTsgRmltID0gJGZhbHNlCiAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgS2l0UHJvYyA9ICRudWxsOyBLaXRWaXN0byA9IFtib29sXSgkZS5LaXQgLWFuZCAkZS5LaXQucm9kYW5kbyk7IEV0YXBhID0gJyc7IFQxID0gJG51bGw7IE4xID0gMCB9CiAgICAkZCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuRm9ybTsgJGQuVGV4dCA9ICdQcmVwYXJhciBvIGpvZ28nOyAkZC5Gb250ID0gJGYuRm9udDsgJGQuQXV0b1NjYWxlTW9kZSA9ICdEcGknCiAgICAkZC5DbGllbnRTaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDU2MCwgMzYwKTsgJGQuRm9ybUJvcmRlclN0eWxlID0gJ0ZpeGVkRGlhbG9nJzsgJGQuTWF4aW1pemVCb3ggPSAkZmFsc2U7ICRkLk1pbmltaXplQm94ID0gJGZhbHNlOyAkZC5TdGFydFBvc2l0aW9uID0gJ0NlbnRlclBhcmVudCcKICAgICR0ID0gTmV3LUN0bCBMYWJlbCAkZCAxNiAxMCA1MjggMzAgIlByZXBhcmFyIG8gam9nbyAoJCgkZS5Ob21lKSkiOyAkdC5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDEzLCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKICAgIE5ldy1DdGwgTGFiZWwgJGQgMTYgNDQgNTI4IDcyICdUcmFkdXogb3Mgc2hhZGVycyBkbyBqb2dvIGUsIHNlIHZvY8OqIGrDoSBqb2dvdSBuZXN0ZSBQQywgYXF1ZWNlIG9zIHBpcGVsaW5lcyBxdWUgYXMgc3VhcyBwYXJ0aWRhcyB1c2FyYW06IGEgcHLDs3hpbWEgcGFydGlkYSB0cmF2YSBtZW5vcy4gTGV2YSBhbGd1bnMgbWludXRvcyBlIHVzYSBiYXN0YW50ZSBvIHByb2Nlc3NhZG9yLiBEw6EgcGFyYSBwYXVzYXIgZSBjb250aW51YXIgZGVwb2lzIHNlbSBwZXJkZXIgbyBxdWUgasOhIGZvaSBmZWl0by4gVW1hIHZleiBwb3IgdmVyc8OjbyBkbyBqb2dvLicgfCBPdXQtTnVsbAogICAgJGwxID0gTmV3LUN0bCBMYWJlbCAkZCAxNiAxMjAgNTI4IDIyICdFdGFwYSAxOiB0cmFkdXppciBvcyBzaGFkZXJzJwogICAgJHAxID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5Qcm9ncmVzc0JhcjsgJHAxLkxvY2F0aW9uID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Qb2ludCgxNiwgMTQ0KTsgJHAxLlNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoNTI4LCAxOCk7ICRkLkNvbnRyb2xzLkFkZCgkcDEpCiAgICAkbDIgPSBOZXctQ3RsIExhYmVsICRkIDE2IDE3MCA1MjggMjIgJChpZiAoJGUuSGlzdG9yaWNvKSB7ICdFdGFwYSAyOiBhcXVlY2VyIG9zIHBpcGVsaW5lcyBkYXMgc3VhcyBwYXJ0aWRhcycgfSBlbHNlIHsgJ0V0YXBhIDI6IGFxdWVjZXIgcGlwZWxpbmVzIOKAlCBwdWxhZGEgKGFpbmRhIG7Do28gaMOhIHBhcnRpZGFzIG5lc3RlIFBDOyBmaWNhIHBhcmEgZGVwb2lzIGRlIGpvZ2FyKScgfSkKICAgICRwMiA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuUHJvZ3Jlc3NCYXI7ICRwMi5Mb2NhdGlvbiA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuUG9pbnQoMTYsIDE5NCk7ICRwMi5TaXplID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5TaXplKDUyOCwgMTgpOyAkcDIuRW5hYmxlZCA9ICRlLkhpc3RvcmljbzsgJGQuQ29udHJvbHMuQWRkKCRwMikKICAgICRsUyA9IE5ldy1DdGwgTGFiZWwgJGQgMTYgMjIyIDUyOCA2NCAkKGlmICgkZS5NdWRvdSkgeyAnQSB2ZXJzw6NvIGRvIGpvZ28gbXVkb3UgZGVzZGUgYSDDumx0aW1hIHByZXBhcmHDp8Ojby4nIH0gZWxzZSB7ICcnIH0pCiAgICAkYkkgPSBOZXctQ3RsIEJ1dHRvbiAkZCAxNiAyOTggMTgwIDQ0ICdDb21lw6dhcic7ICRiSS5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDExLCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKICAgICRiUCA9IE5ldy1DdGwgQnV0dG9uICRkIDIwOCAyOTggMTUwIDQ0ICdQYXVzYXInOyAkYlAuRW5hYmxlZCA9ICRmYWxzZQogICAgJGJGID0gTmV3LUN0bCBCdXR0b24gJGQgMzcwIDI5OCAxNzQgNDQgJ0ZlY2hhcicKICAgICRzY3JpcHQ6UHJlcFVpID0gQHsgTDEgPSAkbDE7IEwyID0gJGwyOyBQYjEgPSAkcDE7IFBiMiA9ICRwMjsgU3QgPSAkbFM7IEluaSA9ICRiSTsgUGF1ID0gJGJQIH0KICAgICRiSS5BZGRfQ2xpY2soeyBTdGFydC1QcmVwRXRhcGEgfSk7ICRiUC5BZGRfQ2xpY2soeyBTdXNwZW5kLVByZXAgfSk7ICRiRi5BZGRfQ2xpY2soeyAkZC5DbG9zZSgpIH0pCiAgICAkcmVsID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5UaW1lcjsgJHJlbC5JbnRlcnZhbCA9IDEwMDA7ICRyZWwuQWRkX1RpY2soeyBVcGRhdGUtUHJlcCB9KTsgJHJlbC5TdGFydCgpCiAgICAkZC5BZGRfRm9ybUNsb3NpbmcoeyBwYXJhbSgkcywgJGV2KQogICAgICAgIGlmICgkc2NyaXB0OlByZXAuSm9iKSB7CiAgICAgICAgICAgICRvayA9IFtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygnTyBwcmVwYXJvIGVzdMOhIHJvZGFuZG8uIFBhdXNhciBlIGZlY2hhcj8gTyBxdWUgasOhIGZvaSBmZWl0byBmaWNhIG5vIGNhY2hlLicsICdQcmVwYXJhciBvIGpvZ28nLCAnWWVzTm8nLCAnUXVlc3Rpb24nKQogICAgICAgICAgICBpZiAoJG9rIC1uZSAnWWVzJykgeyAkZXYuQ2FuY2VsID0gJHRydWU7IHJldHVybiB9CiAgICAgICAgICAgIFN1c3BlbmQtUHJlcAogICAgICAgIH0gfSkKICAgIFt2b2lkXSRkLlNob3dEaWFsb2coJGYpOyAkcmVsLlN0b3AoKTsgJHJlbC5EaXNwb3NlKCkKICAgIGlmICgkc2NyaXB0OlByZXAuVG9rKSB7IFVubG9jay1QbGFjYSAkc2NyaXB0OlByZXAuVG9rIH0KICAgIFVwZGF0ZS1KYW5lbGEgJG51bGwKfQoKIyBUZWxhIGRlIGVudHJhZGEgc2VtIGNvbnZpdGUuIERldm9sdmUgJ2FiZXJ0bycsICdjb252aXRlJyBvdSAnJyAoYWdvcmEgbsOjbykuCmZ1bmN0aW9uIFNob3ctRW50cmFkYSB7CiAgICAkZCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuRm9ybTsgJGQuVGV4dCA9ICdHVEEgVkkg4oCUIGVudHJhciBuYSBmaWxhIGRlIHRlc3Rlcyc7ICRkLkZvbnQgPSAkZi5Gb250OyAkZC5BdXRvU2NhbGVNb2RlID0gJ0RwaScKICAgICRkLkNsaWVudFNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoNTYwLCA0MjApOyAkZC5Gb3JtQm9yZGVyU3R5bGUgPSAnRml4ZWREaWFsb2cnOyAkZC5NYXhpbWl6ZUJveCA9ICRmYWxzZTsgJGQuTWluaW1pemVCb3ggPSAkZmFsc2U7ICRkLlN0YXJ0UG9zaXRpb24gPSAnQ2VudGVyUGFyZW50JwogICAgJHQgPSBOZXctQ3RsIExhYmVsICRkIDE2IDEyIDUyOCAzMCAkVHh0QWJlcnRvVGl0dWxvOyAkdC5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDEzLCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKICAgIE5ldy1DdGwgTGFiZWwgJGQgMTYgNDggNTI4IDMwMCAkVHh0QWJlcnRvIHwgT3V0LU51bGwKICAgICRiUCA9IE5ldy1DdGwgQnV0dG9uICRkIDE2IDM2MCAxODAgNDQgJ1BhcnRpY2lwYXInOyAkYlAuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCAxMSwgW1N5c3RlbS5EcmF3aW5nLkZvbnRTdHlsZV06OkJvbGQpCiAgICAkYlAuQmFja0NvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMzAsIDE0MCwgNjApOyAkYlAuRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6V2hpdGU7ICRiUC5GbGF0U3R5bGUgPSAnRmxhdCcKICAgICRiQyA9IE5ldy1DdGwgQnV0dG9uICRkIDIwOCAzNjAgMTcwIDQ0ICdUZW5obyB1bSBjb252aXRlJwogICAgJGJOID0gTmV3LUN0bCBCdXR0b24gJGQgMzkwIDM2MCAxNTQgNDQgJ0Fnb3JhIG7Do28nCiAgICAkc2NyaXB0OkVudHJhZGFFc2NvbGhhID0gJycKICAgICRiUC5BZGRfQ2xpY2soeyAkc2NyaXB0OkVudHJhZGFFc2NvbGhhID0gJ2FiZXJ0byc7ICRkLkNsb3NlKCkgfSk7ICRiQy5BZGRfQ2xpY2soeyAkc2NyaXB0OkVudHJhZGFFc2NvbGhhID0gJ2NvbnZpdGUnOyAkZC5DbG9zZSgpIH0pOyAkYk4uQWRkX0NsaWNrKHsgJGQuQ2xvc2UoKSB9KQogICAgJGQuQWNjZXB0QnV0dG9uID0gJGJQOyAkZC5DYW5jZWxCdXR0b24gPSAkYk4KICAgIFt2b2lkXSRkLlNob3dEaWFsb2coJGYpOyAkc2NyaXB0OkVudHJhZGFFc2NvbGhhCn0KIyBQYXN0YSBkbyBqb2dvIHBhcmEgYSBwcmltZWlyYSBpbnNjcmnDp8OjbyAoc8OzIHF1YW5kbyBvIGtpdCBhaW5kYSBuw6NvIHRlbSkuIERldm9sdmUgYSBwYXN0YSwgb3UgJycgc2UgYSBwZXNzb2EgZGVzaXN0aXUuCmZ1bmN0aW9uIFNlbGVjdC1QYXN0YUpvZ28gewogICAgd2hpbGUgKCR0cnVlKSB7CiAgICAgICAgJGZiID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5Gb2xkZXJCcm93c2VyRGlhbG9nOyAkZmIuU2hvd05ld0ZvbGRlckJ1dHRvbiA9ICRmYWxzZQogICAgICAgICRmYi5EZXNjcmlwdGlvbiA9ICJFc2NvbGhhIGEgcGFzdGEgb25kZSBvIEdUQSBWSSBlc3TDoSBpbnN0YWxhZG8gKGEgcXVlIHRlbSBvICRKb2dvRXhlKS4iCiAgICAgICAgaWYgKCRmYi5TaG93RGlhbG9nKCRmKSAtbmUgJ09LJykgeyByZXR1cm4gJycgfQogICAgICAgIGlmIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoIChKb2luLVBhdGggJGZiLlNlbGVjdGVkUGF0aCAkSm9nb0V4ZSkpIHsgcmV0dXJuICRmYi5TZWxlY3RlZFBhdGggfQogICAgICAgICRvayA9IFtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygiRXNzYSBwYXN0YSBuw6NvIHRlbSBvICR7Sm9nb0V4ZX06YHJgbiQoJGZiLlNlbGVjdGVkUGF0aClgcmBuYHJgbkVzY29saGVyIG91dHJhPyIsICdHVEEgVkknLCAnWWVzTm8nLCAnV2FybmluZycpCiAgICAgICAgaWYgKCRvayAtbmUgJ1llcycpIHsgcmV0dXJuICcnIH0KICAgIH0KfQoKJGJKLkFkZF9DbGljayh7CiAgICBpZiAoKEdldC1Nb2RvQWJhKSAtZXEgJ2NvbXBvbmVudGVzJykgeyAkdGFicy5TZWxlY3RlZFRhYiA9ICR0SjsgcmV0dXJuIH0KICAgICRyID0gUmVzb2x2ZS1PcGNvZXMgKEdldC1EYUphbmVsYSk7IFNhdmUtUHJlZnMgJHIuT3Bjb2VzCiAgICBpZiAoJEwuVGlwbyAtZXEgJ2xvY2FsJyAtYW5kICRyLk9wY29lcy5Nb2RvIC1pbiAnam9nYXInLCAnbXVsdGlwbGF5ZXInKSB7CiAgICAgICAgJGNjID0gR2V0LUNoYW1hZGEgJHIuT3Bjb2VzOyAkcGUgPSBHZXQtUHJlcGFybyAkY2MuRXhlICRjYy5CdWlsZAogICAgICAgIGlmICgkcGUuUG9kZSAtYW5kIC1ub3QgJHBlLkZlaXRvIC1hbmQgLW5vdCAkcGUuUmVjdXNhZG8pIHsKICAgICAgICAgICAgJG9rID0gW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCIkKEdldC1UZXh0b1ByZXBhcm8gJHBlKWByYG5gcmBuU2ltOiBwcmVwYXJhciBhZ29yYSAocmVjb21lbmRhZG8pLmByYG5Ow6NvOiBqb2dhciBhc3NpbSBtZXNtbyAobsOjbyBwZXJndW50byBkZSBub3ZvIHBhcmEgZXN0YSB2ZXJzw6NvKS4iLCAnR1RBIFZJIOKAlCBwcmVwYXJhciBvIGpvZ28nLCAnWWVzTm9DYW5jZWwnLCAnUXVlc3Rpb24nKQogICAgICAgICAgICBpZiAoJG9rIC1lcSAnQ2FuY2VsJykgeyByZXR1cm4gfQogICAgICAgICAgICBpZiAoJG9rIC1lcSAnWWVzJykgeyBTaG93LVByZXBhcmFyOyByZXR1cm4gfQogICAgICAgICAgICBBZGQtUmVjdXNhZG8gJHBlCiAgICAgICAgfQogICAgfQogICAgaWYgKCRyLk9wY29lcy5Nb2RvIC1lcSAnYWp1ZGFyJykgewogICAgICAgICRzY3JpcHQ6RXN0YWRvQ2FjaGUgPSAkbnVsbDsgJGUgPSBHZXQtRXN0YWRvQWp1ZGEKICAgICAgICBpZiAoJGUuRGlzcG9uaXZlbCAtYW5kICRlLkFjYW8gLWVxICdlbnRyYXInIC1hbmQgJGUuTm92bykgewogICAgICAgICAgICBpZiAoJHNjcmlwdDpQcm9jQWJyaXIgLWFuZCAtbm90ICRzY3JpcHQ6UHJvY0FicmlyLkhhc0V4aXRlZCkgeyAkbFN0LlRleHQgPSAnSW5zY3Jpw6fDo28gZW0gYW5kYW1lbnRvOyBlc3BlcmUgYWxndW5zIHNlZ3VuZG9zLic7IHJldHVybiB9CiAgICAgICAgICAgICRlc2MgPSBTaG93LUVudHJhZGE7IGlmICgtbm90ICRlc2MpIHsgcmV0dXJuIH0KICAgICAgICAgICAgJG8gPSBHZXQtRGFKYW5lbGE7ICRvLlBhcnRpY2lwYXIgPSAkZXNjCiAgICAgICAgICAgIGlmICgkZXNjIC1lcSAnYWJlcnRvJyAtYW5kIC1ub3QgJGUuUGFzdGFzKSB7ICRvLkpvZ28gPSBTZWxlY3QtUGFzdGFKb2dvOyBpZiAoLW5vdCAkby5Kb2dvKSB7IHJldHVybiB9IH0KICAgICAgICAgICAgJG0gPSBTdGFydC1BY2FvICRvOyAkc2NyaXB0OkVzdGFkb0NhY2hlID0gJG51bGwKICAgICAgICAgICAgaWYgKCRtKSB7ICRsU3QuVGV4dCA9ICdOYWRhIGZvaSBmZWl0by4nOyBbdm9pZF1bU3lzdGVtLldpbmRvd3MuRm9ybXMuTWVzc2FnZUJveF06OlNob3coJG0sICdHVEEgVkknLCAnT0snLCAnV2FybmluZycpOyByZXR1cm4gfQogICAgICAgICAgICAkbFN0LlRleHQgPSBpZiAoJGVzYyAtZXEgJ2FiZXJ0bycpIHsgJ0luc2NyZXZlbmRvIGVzdGUgUEMgbm8gc2Vydmlkb3IgZGUgdGVzdGVzLi4uJyB9IGVsc2UgeyAnQWJyaSBhIGphbmVsYSBkbyBraXQ6IHNpZ2EgYXMgcGVyZ3VudGFzIGRlbGEgKHBhc3RhcyBlIGNvbnZpdGUpLicgfQogICAgICAgICAgICBVcGRhdGUtSmFuZWxhICRudWxsOyByZXR1cm4KICAgICAgICB9CiAgICB9CiAgICBpZiAoJHIuT3Bjb2VzLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsKICAgICAgICAkb2sgPSBbU3lzdGVtLldpbmRvd3MuRm9ybXMuTWVzc2FnZUJveF06OlNob3coIiRUeHRSZWRlTXBgcmBuYHJgbkVudHJhciBubyBtdWx0aXBsYXllciBjb21vICckKCRyLk9wY29lcy5Ob21lKSc/IiwgJ0dUQSBWSSDigJQgbXVsdGlwbGF5ZXIgdXNhIGEgcmVkZScsICdZZXNObycsICdXYXJuaW5nJykKICAgICAgICBpZiAoJG9rIC1uZSAnWWVzJykgeyByZXR1cm4gfQogICAgfQogICAgaWYgKCRyLk9wY29lcy5Nb2RvIC1lcSAnYWp1ZGFyJykgeyAkc2NyaXB0OkVzdGFkb0NhY2hlID0gJG51bGwgfSAgICMgZGVjaWRlIGNvbSBvIGVzdGFkbyBtYWlzIG5vdm8KICAgICRtID0gU3RhcnQtQWNhbyAkci5PcGNvZXMKICAgICRzY3JpcHQ6RXN0YWRvQ2FjaGUgPSAkbnVsbAogICAgaWYgKCRtKSB7ICRsU3QuVGV4dCA9ICdOYWRhIGZvaSBhYmVydG8uJzsgW3ZvaWRdW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCRtLCAnR1RBIFZJJywgJ09LJywgJ1dhcm5pbmcnKTsgcmV0dXJuIH0KICAgIGlmICgkci5PcGNvZXMuTW9kbyAtZXEgJ2FqdWRhcicpIHsgJGxTdC5UZXh0ID0gJ1BlZGlkbyBlbnZpYWRvIGFvIGtpdDsgbyBlc3RhZG8gYXR1YWxpemEgZW0gYWxndW5zIHNlZ3VuZG9zLic7IFVwZGF0ZS1KYW5lbGEgJG51bGw7IHJldHVybiB9CiAgICAkZi5DbG9zZSgpCn0pCgokYlBhLkFkZF9DbGljayh7CiAgICAkc2NyaXB0OkVzdGFkb0NhY2hlID0gJG51bGw7ICRlID0gR2V0LUVzdGFkb0FqdWRhCiAgICBpZiAoLW5vdCAkZS5Qb2RlUGFyYXJBZ29yYSkgeyBVcGRhdGUtSmFuZWxhICRudWxsOyByZXR1cm4gfQogICAgJG9rID0gW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCJQYXJhciBhZ29yYSBmZWNoYSBvIGpvZ28gZGEgbWVkacOnw6NvIG5hIGhvcmE6IGlzc28gZGVzY2FydGEgYSBtZWRpw6fDo28gZW0gYW5kYW1lbnRvICgkKCRlLlRleHRvKSkgZSBhIHRhcmVmYSB2b2x0YSBwYXJhIGEgZmlsYS5gcmBuYHJgbidTYWlyIGRhIGZpbGEnIGVzcGVyYSBlbGEgdGVybWluYXIgZSBuw6NvIHBlcmRlIG5hZGEuYHJgbmByYG5QYXJhciBhZ29yYSBtZXNtbyBhc3NpbT8iLCAnR1RBIFZJIOKAlCBwYXJhciBhZ29yYScsICdZZXNObycsICdXYXJuaW5nJykKICAgIGlmICgkb2sgLW5lICdZZXMnKSB7IHJldHVybiB9CiAgICAkbyA9IEdldC1EYUphbmVsYTsgJG8uUGFyYXJBZ29yYSA9ICR0cnVlCiAgICAkbSA9IFN0YXJ0LUFjYW8gJG87ICRzY3JpcHQ6RXN0YWRvQ2FjaGUgPSAkbnVsbAogICAgJGxTdC5UZXh0ID0gaWYgKCRtKSB7ICRtIH0gZWxzZSB7ICdQZWRpZG8gZW52aWFkbyBhbyBraXQ7IG8gZXN0YWRvIGF0dWFsaXphIGVtIGFsZ3VucyBzZWd1bmRvcy4nIH0KICAgIFVwZGF0ZS1KYW5lbGEgJG51bGwKfSkKCiMgUHJpbWVpcmEgYWJlcnR1cmEgKFBDIGxvY2FsKTogb2ZlcmVjZSBwcmVwYXJhciBvIGpvZ28gc2UgbyBleGUgZXNjb2xoaWRvIGFpbmRhIG7Do28gZm9pIHByZXBhcmFkby4KJGYuQWRkX1Nob3duKHsKICAgIGlmICgkTC5UaXBvIC1uZSAnbG9jYWwnIC1vciAkZW52OkxBVU5DSEVSX1NFTV9QRVJHVU5UQSkgeyByZXR1cm4gfQogICAgJGNjID0gR2V0LUNoYW1hZGEgKFJlc29sdmUtT3Bjb2VzIChHZXQtRGFKYW5lbGEpKS5PcGNvZXM7ICRwZSA9IEdldC1QcmVwYXJvICRjYy5FeGUgJGNjLkJ1aWxkCiAgICBpZiAoLW5vdCAkcGUuUG9kZSAtb3IgJHBlLkZlaXRvIC1vciAkcGUuUmVjdXNhZG8pIHsgcmV0dXJuIH0KICAgICRvayA9IFtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygiJChHZXQtVGV4dG9QcmVwYXJvICRwZSlgcmBuYHJgblByZXBhcmFyIGFnb3JhPyIsICdHVEEgVkkg4oCUIHByZXBhcmFyIG8gam9nbycsICdZZXNObycsICdRdWVzdGlvbicpCiAgICBpZiAoJG9rIC1lcSAnWWVzJykgeyBTaG93LVByZXBhcmFyIH0gZWxzZSB7IEFkZC1SZWN1c2FkbyAkcGU7IFVwZGF0ZS1KYW5lbGEgJG51bGwgfQp9KQpbdm9pZF0kZi5TaG93RGlhbG9nKCkK' }
function Get-LauncherCmdBase64 { return 'QGVjaG8gb2ZmCnJlbSBBYnJlIG8gbGF1bmNoZXIgZG8gR1RBIFZJICh2aWN0b3J5KSBzZW0gZGVpeGFyIGphbmVsYSBkZSBjb25zb2xlIGFiZXJ0YS4Kc3RhcnQgIiIgcG93ZXJzaGVsbC5leGUgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtV2luZG93U3R5bGUgSGlkZGVuIC1GaWxlICIlfmRwMGxhdW5jaGVyLnBzMSIK' }
# <<< launcher embutido
