# comum.ps1 - funções partilhadas pelo trabalhador (worker.ps1), pelo modo sem servidor
# (rodar-lote.ps1) e pelos scripts do orquestrador. PowerShell 5.1 puro.
# Este arquivo precisa estar em UTF-8 COM BOM (o PowerShell 5.1 lê sem BOM como ANSI).

$ErrorActionPreference = 'Stop'
$script:KitVersao   = 18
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
    return [ordered]@{ id = $id; tipo = 'medir'; nome = $nome; exe = $exe; perfil = $perfil; segundos = $seg
                       prints = @($prints | Sort-Object); teclas = $teclas; env = $env; save = $save; acompanha = $acomp; linhas_chave = $chaves; descricao = (Get-DescricaoLimpa $T.descricao) }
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
                             acompanha = @($Tarefa.acompanha | ForEach-Object { [ordered]@{ caminho = $_.caminho; sha256 = $_.sha256 } }) }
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

function Invoke-Jogar {
    param($Cfg, [switch]$Online, [string]$NomeOnline = '')
    [IO.File]::WriteAllText($script:ArquivoJogando, [string]$PID)
    $p = $null
    try {
        if (Test-MedicaoRodando $Cfg) {
            Write-Kit 'Há uma medição rodando agora. Esperando ela terminar (até uns 6 minutos); o kit não começa outra.' 'Yellow'
            while (Test-MedicaoRodando $Cfg) { Start-Sleep -Seconds 3 }
            Start-Sleep -Seconds 3
        }
        $r = Invoke-Api $Cfg 'GET' '/api/jogavel' -TimeoutS 30
        if ($r.status -eq 404) { throw 'ainda não há nenhuma versão marcada para jogar. Avise quem organiza os testes.' }
        if ($r.status -ne 200) { throw "o servidor não respondeu (HTTP $($r.status))" }
        $j = $r.json.jogavel
        # Mesmas conferências de uma tarefa: hash, assinatura do exe e dos acompanhantes, só variáveis VICTORY_*.
        $t = ConvertTo-TarefaValida ([pscustomobject]@{ id = 'jogar'; nome = 'jogar'; exe = $j.exe; exe_assinatura = $j.exe_assinatura; perfil = $j.perfil; segundos = 60
                                                        env = $j.env; acompanha = $j.acompanha; acompanha_assinatura = $j.acompanha_assinatura })
        Write-Kit "Versão para jogar: '$($j.nome)' (exe $($t.exe.Substring(0, 8)))" 'Cyan'
        $descJ = Get-DescricaoLimpa $j.descricao; if ($descJ) { Write-Kit "  O que esta versão traz: $descJ" 'Gray' }
        $exe = Get-Executavel $Cfg $t ''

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
        $dados = Join-Path $base 'data'; $cache = Join-Path $base 'cache'
        New-Item -ItemType Directory -Force $base | Out-Null
        if (-not (Test-Path -LiteralPath $dados)) {
            # Primeira vez: começa do ponto do prólogo (o mesmo save da medição). Depois disso o jogo é dele.
            New-Item -ItemType Directory -Force $dados | Out-Null
            Copy-Item -Path (Join-Path (Get-PastaSave $Cfg $t '') $script:TituloId) -Destination $dados -Recurse -Force
            Write-Kit "Saves do jogo: $dados (começa no prólogo; separado dos testes)."
        }
        if (-not (Test-Path -LiteralPath $cache)) {
            $origem = Join-Path $Cfg.trabalho 'cache'
            $tam = 0; if (Test-Path -LiteralPath $origem) { $tam = (Get-ChildItem -LiteralPath $origem -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum }
            $livre = 0; try { $livre = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($base)))).AvailableFreeSpace } catch {}
            if ($tam -gt 0 -and $livre -gt ($tam + 5GB)) {
                Write-Kit "Copiando o cache de shaders dos testes ($([Math]::Round($tam / 1GB, 1)) GB) para o jogo não recompilar tudo. Só na primeira vez..." 'Cyan'
                Copy-Item -LiteralPath $origem -Destination $cache -Recurse -Force
            } else { New-Item -ItemType Directory -Force $cache | Out-Null; if ($tam -gt 0) { Write-Kit 'Pouco espaço livre: o jogo monta o cache dele do zero (a primeira vez fica mais lenta).' 'Yellow' } }
        }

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
        while (-not $p.HasExited) {
            Start-Sleep -Seconds 2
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
$script:LauncherSha256 = '3ad5e5e85aaa78ecf2ec152c7c4751285047c2cc1a2dbe7cf5051a934ef6a31c'
$script:LauncherCmdSha256 = '3df5b38ba2d90bee8a47a01b8ffdf2a99db90302b10b5ba66c98e151c56a2a0f'
function Get-LauncherBase64 { return '77u/IyBMYXVuY2hlciBkbyBHVEEgVkkgKHZpY3RvcnkpOiB1bWEgamFuZWxhIGNvbSB0csOqcyBtb2RvcyDigJQgSm9nYXIsIEVudHJhciBuYSBmaWxhIGRlIHRlc3RlcyBlIE11bHRpcGxheWVyLgojIEZ1bmNpb25hIGVtIGRvaXMgbHVnYXJlcyAobyAibGF5b3V0IiDDqSBkZXNjb2JlcnRvIG5hIHBhcnRpZGEsIGVtIEdldC1MYXlvdXQpOgojICAga2l0ICAgIGxhdW5jaGVyLnBzMSBuYSBwYXN0YSBkbyBraXQgKGFvIGxhZG8gZGUgd29ya2VyLnBzMSBlIGNvbXVtLnBzMSk6IHPDsyBjaGFtYSBvIHdvcmtlci5wczEgZG8ga2l0CiMgICAgICAgICAgKC1Kb2dhciwgLUFnZW50ZSwgLUNvbXBvbmVudGVzLy1CYWl4YXIpIGUgbyBpbmljaWFyLmNtZDsgbmFkYSBkZSBjYW1pbmhvLCBzZXJ2aWRvciBvdSBzZWdyZWRvIGFxdWkuCiMgICBsb2NhbCAgUEMgZGUgcXVlbSBvcmdhbml6YTogVE9ET1Mgb3MgY2FtaW5ob3MgdsOqbSBkZSBsYXVuY2hlci5sb2NhbC5qc29uIGFvIGxhZG8gZG8gbGF1bmNoZXIgKG7Do28gw6kgcHVibGljYWRvKTsKIyAgICAgICAgICBtZXNtYSBjaGFtYWRhIGRvcyBqb2dhci0qLnBzMSAocmVjZWl0YSBkYSB6MzIgKyBvcMOnw7VlcykgZSBvIG1lc21vIHRyaW5jbyBkYSBwbGFjYS4KIyAgIG5lbmh1bSBmb3JhIGRvIGtpdCBlIHNlbSBsYXVuY2hlci5sb2NhbC5qc29uOiBzw7MgYXZpc2EgcGFyYSBhYnJpciBvIGxhdW5jaGVyIGRlIGRlbnRybyBkYSBwYXN0YSBkbyBraXQuCiMgVXNvOgojICAgSm9nYXIuY21kIChkdXBsbyBjbGlxdWUpICAgICAgICAgICAgICAgICAgICAgYWJyZSBhIGphbmVsYQojICAgcG93ZXJzaGVsbCAtRmlsZSBsYXVuY2hlci5wczEgLVNpbXVsYXIgWy1Nb2RvIGpvZ2FyfGFqdWRhcnxtdWx0aXBsYXllcl0gW29ww6fDtWVzXSAgIHPDsyBtb3N0cmEgbyBxdWUgZmFyaWEKIyAgIG9ww6fDtWVzOiAtQ29uc29sZSBTfFggLVJUIDB8MSAtVXBzY2FsaW5nIHByb3ByaWF8Y2hlaWF8cXVhbGl0eXxiYWxhbmNlZHxwZXJmb3JtYW5jZSAtRkcgMHwxIC1GR0RlYnVnIDB8MQojICAgICAgICAgICAtU29tIDB8MSAtQnVpbGQgam9nYXZlbHxkbHNzIC1DaGFvIDB8MSAtTW5rIDB8MSAtTm9tZSA8bm9tZSBubyBtdWx0aXBsYXllcj4KIyAgICAgICAgICAgLUFqdWRhIGVudHJhcnxzYWlyfGNvbnRpbnVhcnxwYXJhci1hZ29yYXxwYXJ0aWNpcGFyfGNvbnZpdGUgWy1Kb2dvIDxwYXN0YSBkbyBqb2dvPl0KIyAgICAgICAgICAgKHBhcnRpY2lwYXIgPSBlbnRyYXIgc2VtIGNvbnZpdGUsIGtpdCAxODogd29ya2VyIC1BZ2VudGUgYWJyaXI7IGNvbnZpdGUgPSBpbmljaWFyLmNtZCkKIyAgIC1TaW11bGFyIC1Nb2RvIGNvbXBvbmVudGVzIFstUGFjb3RlIHN0cmVhbWxpbmV8ZmlkZWxpdHlmeF0gICBlc3RhZG8gZGFzIERMTHMgZG9zIGZhYnJpY2FudGVzIGUgbyBxdWUgYmFpeGFyaWEgKHNlbSByZWRlKQojICAgLVNpbXVsYXIgLU1vZG8gcHJlcGFyYXIgW29ww6fDtWVzXSAgIG8gcXVlICJQcmVwYXJhciBvIGpvZ28iIGZhcmlhIHBhcmEgbyBleGUgZGVzc2FzIG9ww6fDtWVzIChzZW0gcm9kYXIgbmFkYSkKIyAgIC1QcmVwYXJhciBbb3DDp8O1ZXNdIFstTGltaXRlV2FybSBOXSAgcHJlcGFyYSBubyBjb25zb2xlICh0cmFkdXogc2hhZGVyczsgYXF1ZWNlIHBpcGVsaW5lcyBzZSBob3V2ZXIgaGlzdMOzcmljbyk7IHPDsyBQQyBsb2NhbAojICAgICAgICAgICAoLU1vZG8gYWp1ZGFyID0gIkVudHJhciBuYSBmaWxhIGRlIHRlc3RlcyIsIG8gbWVzbW8gZG8gaW5pY2lhci5jbWQgZG8ga2l0KQojICAgICAgICAgICAobyBxdWUgbsOjbyBmb3IgcGFzc2FkbyB2ZW0gZGFzIHByZWZlcsOqbmNpYXMgc2FsdmFzOyBzZW7Do28gZG8gcGFkcsOjbykKIyAgICAgICAgICAgLVBsYWNhRmluZ2lkYSAnPG5vbWU+JyAtSGFnc0ZpbmdpZG8gMHwxfDIgc2ltdWxhbSBvdXRyYSBwbGFjYSAoc8OzIGNvbSAtU2ltdWxhcikKcGFyYW0oCiAgICBbc3dpdGNoXSRTaW11bGFyLCBbc3dpdGNoXSRFeGVjdXRhciwgW3N3aXRjaF0kSW5qZXRhck1wLCBbc3RyaW5nXSRUb2tlbiA9ICcnLAogICAgW1ZhbGlkYXRlU2V0KCdqb2dhcicsJ2FqdWRhcicsJ211bHRpcGxheWVyJywnY29tcG9uZW50ZXMnLCdwcmVwYXJhcicpXVtzdHJpbmddJE1vZG8sCiAgICBbc3dpdGNoXSRQcmVwYXJhciwgW2ludF0kTGltaXRlV2FybSA9IDAsCiAgICBbVmFsaWRhdGVTZXQoJ3N0cmVhbWxpbmUnLCdmaWRlbGl0eWZ4JyldW3N0cmluZ10kUGFjb3RlLAogICAgW1ZhbGlkYXRlU2V0KCdTJywnWCcpXVtzdHJpbmddJENvbnNvbGUsCiAgICBbVmFsaWRhdGVTZXQoJzAnLCcxJyldW3N0cmluZ10kUlQsCiAgICBbVmFsaWRhdGVTZXQoJ3Byb3ByaWEnLCdjaGVpYScsJ3F1YWxpdHknLCdiYWxhbmNlZCcsJ3BlcmZvcm1hbmNlJyldW3N0cmluZ10kVXBzY2FsaW5nLAogICAgW1ZhbGlkYXRlU2V0KCcwJywnMScpXVtzdHJpbmddJEZHLAogICAgW1ZhbGlkYXRlU2V0KCcwJywnMScpXVtzdHJpbmddJEZHRGVidWcsCiAgICBbVmFsaWRhdGVTZXQoJzAnLCcxJyldW3N0cmluZ10kU29tLAogICAgW1ZhbGlkYXRlU2V0KCdqb2dhdmVsJywnZGxzcycpXVtzdHJpbmddJEJ1aWxkLAogICAgW1ZhbGlkYXRlU2V0KCcwJywnMScpXVtzdHJpbmddJENoYW8sCiAgICBbVmFsaWRhdGVTZXQoJzAnLCcxJyldW3N0cmluZ10kTW5rLAogICAgW3N0cmluZ10kTm9tZSwKICAgIFtWYWxpZGF0ZVNldCgnZW50cmFyJywnc2FpcicsJ2NvbnRpbnVhcicsJ3BhcmFyLWFnb3JhJywncGFydGljaXBhcicsJ2NvbnZpdGUnKV1bc3RyaW5nXSRBanVkYSwKICAgIFtzdHJpbmddJEpvZ28sCiAgICBbc3RyaW5nXSRQbGFjYUZpbmdpZGEsIFtzdHJpbmddJEhhZ3NGaW5naWRvCikKCiRQYXN0YSA9IFNwbGl0LVBhdGggLVBhcmVudCAkTXlJbnZvY2F0aW9uLk15Q29tbWFuZC5QYXRoCiRQYWRyYW8gPSBbb3JkZXJlZF1AeyBNb2RvPSdqb2dhcic7IENvbnNvbGU9J1MnOyBSVD0nMCc7IFVwc2NhbGluZz0ncHJvcHJpYSc7IEZHPScwJzsgRkdEZWJ1Zz0nMSc7IFNvbT0nMSc7IEJ1aWxkPSdqb2dhdmVsJzsgQ2hhbz0nMCc7IE1uaz0nMCc7IE5vbWU9JycgfQokVXJsQ29tb1VzYXIgPSAnaHR0cHM6Ly9naXRodWIuY29tL0xlb25hcmRvUzExL1ZpdG9yaWEtQkJIJyAgICMgcmVwb3NpdMOzcmlvIHDDumJsaWNvIGRvIGtpdCAoQ09NTy1VU0FSLm1kKQokUmVnZXhOb21lID0gJ15bQS1aYS16MC05IF8tXXsxLDI0fSQnICAgIyBvIG1lc21vIHF1ZSBvIGtpdCBhY2VpdGEgKEluaXRpYWxpemUtTXVsdGlwbGF5ZXIpCgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gbGF5b3V0IChvIMOaTklDTyBsdWdhciBjb20gY2FtaW5ob3MpCmZ1bmN0aW9uIEdldC1MYXlvdXQgewogICAgJHdvcmtlciA9IEpvaW4tUGF0aCAkUGFzdGEgJ3dvcmtlci5wczEnOyAkY29tdW0gPSBKb2luLVBhdGggJFBhc3RhICdjb211bS5wczEnCiAgICBpZiAoKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJHdvcmtlcikgLWFuZCAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkY29tdW0pKSB7CiAgICAgICAgIyBDb250cmF0byBkbyBraXQgMTcgKG5vdGEga2l0LWxheW91dC1wYXJhLWxhdW5jaGVyLm1kKTogbyBsYXVuY2hlciBzw7MgY2hhbWEgbyB3b3JrZXIucHMxOyBleGUsIHZhcmnDoXZlaXMgZQogICAgICAgICMgcGVyZmlsIHbDqm0gYXNzaW5hZG9zIGRvIHNlcnZpZG9yIGRvIGtpdC4gY29uZmlnLmpzb24gZGVzdGEgcGFzdGEgw6kgZG8ga2l0OiBhcyBwcmVmZXLDqm5jaWFzIHbDo28gZW0gbGF1bmNoZXIuanNvbi4KICAgICAgICAkTCA9IFtvcmRlcmVkXUB7IFRpcG8gPSAna2l0JzsgUmFpeiA9ICRQYXN0YTsgUHJlZnMgPSAoSm9pbi1QYXRoICRQYXN0YSAnbGF1bmNoZXIuanNvbicpCiAgICAgICAgICAgIFdvcmtlciA9ICR3b3JrZXI7IENtZEluaWNpYXIgPSAoSm9pbi1QYXRoICRQYXN0YSAnaW5pY2lhci5jbWQnKTsgVmVyc2FvID0gJyc7IFRlbUFnZW50ZSA9ICRmYWxzZTsgVGVtTm9tZU9ubGluZSA9ICRmYWxzZTsgVGVtQWJyaXIgPSAkZmFsc2U7IFRlbUNvbXBvbmVudGVzID0gJGZhbHNlIH0KICAgICAgICB0cnkgeyAkbSA9IFtyZWdleF06Ok1hdGNoKFtJTy5GaWxlXTo6UmVhZEFsbFRleHQoJGNvbXVtKSwgJyg/bSleXCRzY3JpcHQ6S2l0VmVyc2FvXHMqPVxzKihcZCspJyk7IGlmICgkbS5TdWNjZXNzKSB7ICRMLlZlcnNhbyA9ICRtLkdyb3Vwc1sxXS5WYWx1ZSB9IH0gY2F0Y2gge30KICAgICAgICB0cnkgeyAkdyA9IFtJTy5GaWxlXTo6UmVhZEFsbFRleHQoJHdvcmtlcik7ICRMLlRlbUFnZW50ZSA9ICR3IC1tYXRjaCAnXCRBZ2VudGVcYic7ICRMLlRlbU5vbWVPbmxpbmUgPSAkdyAtbWF0Y2ggJ1wkTm9tZU9ubGluZVxiJzsgJEwuVGVtQWJyaXIgPSAkdyAtbWF0Y2ggIidhYnJpciciOyAkTC5UZW1Db21wb25lbnRlcyA9ICR3IC1tYXRjaCAnXCRDb21wb25lbnRlc1xiJyB9IGNhdGNoIHt9CiAgICAgICAgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF0kTAogICAgfQogICAgIyBQQyBkZSBxdWVtIG9yZ2FuaXphOiBvIGxheW91dCBpbnRlaXJvIHZlbSBkZSBsYXVuY2hlci5sb2NhbC5qc29uIChuw6NvIHB1YmxpY2FkbykuIENhbXBvczoKICAgICMgICBUZXN0YXIgRXhlSm9nYXZlbCBOb21lSm9nYXZlbCB8IEV4ZURsc3MgTm9tZURsc3MgRGxzc0ZzciAodmVyc8OjbyBjb20gRExTUyBGSVhBLCBzZW0gZXNjb2xoZXIgYSBtYWlzIG5vdmEpCiAgICAjICAgRXhlVW5pY28gTm9tZVVuaWNvIFVuaWNvRnNyIChzZSBFeGVVbmljbyB2aWVyIHByZWVuY2hpZG8sIGVsZSDDqSBvIMO6bmljbyBleGU6IGFzIG9ww6fDtWVzIHZpcmFtIHPDsyB2YXJpw6F2ZWlzKQogICAgIyAgIE1ua0luaSBTdHJlYW1saW5lIEZpZGVsaXR5RlggQmFpeGFyU3RyZWFtbGluZSBCYWl4YXJGaWRlbGl0eUZYIENhY2hlRGlyIERhdGFEaXIgVHJpbmNvIE1wU2NyaXB0IE1wUHJlY2lzb1tdCiAgICAkYXJxID0gSm9pbi1QYXRoICRQYXN0YSAnbGF1bmNoZXIubG9jYWwuanNvbicKICAgIGlmICgtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRhcnEpKSB7IHJldHVybiBbcHNjdXN0b21vYmplY3RdQHsgVGlwbyA9ICduZW5odW0nOyBFcnJvID0gJycgfSB9CiAgICB0cnkgeyAkaiA9IEdldC1Db250ZW50IC1MaXRlcmFsUGF0aCAkYXJxIC1SYXcgLUVuY29kaW5nIFVURjggfCBDb252ZXJ0RnJvbS1Kc29uIC1FcnJvckFjdGlvbiBTdG9wIH0KICAgIGNhdGNoIHsgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF1AeyBUaXBvID0gJ25lbmh1bSc7IEVycm8gPSAibGF1bmNoZXIubG9jYWwuanNvbiBpbnbDoWxpZG86ICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIiB9IH0KICAgICRMID0gW29yZGVyZWRdQHsgVGlwbyA9ICdsb2NhbCc7IFByZWZzID0gKEpvaW4tUGF0aCAkUGFzdGEgJ2NvbmZpZy5qc29uJyk7IE1wTG9nID0gKEpvaW4tUGF0aCAkUGFzdGEgJ211bHRpcGxheWVyLmxvZycpIH0KICAgIGZvcmVhY2ggKCRrIGluICdUZXN0YXInLCAnR2FtZURpcicsICdFeGVKb2dhdmVsJywgJ05vbWVKb2dhdmVsJywgJ0V4ZURsc3MnLCAnTm9tZURsc3MnLCAnRXhlVW5pY28nLCAnTm9tZVVuaWNvJywgJ01ua0luaScsICdTdHJlYW1saW5lJywgJ0ZpZGVsaXR5RlgnLAogICAgICAgICAgICAgICAgICAgJ0JhaXhhclN0cmVhbWxpbmUnLCAnQmFpeGFyRmlkZWxpdHlGWCcsICdDYWNoZURpcicsICdEYXRhRGlyJywgJ1RyaW5jbycsICdNcFNjcmlwdCcpIHsgJExbJGtdID0gW3N0cmluZ10kai4kayB9CiAgICAkTC5EbHNzRnNyID0gW2Jvb2xdJGouRGxzc0ZzcjsgJEwuVW5pY29Gc3IgPSBbYm9vbF0kai5Vbmljb0ZzcjsgJEwuTXBQcmVjaXNvID0gQCgkai5NcFByZWNpc28gfCBXaGVyZS1PYmplY3QgeyAkXyB9IHwgRm9yRWFjaC1PYmplY3QgeyBbc3RyaW5nXSRfIH0pCiAgICBpZiAoLW5vdCAkTC5Ob21lSm9nYXZlbCkgeyAkTC5Ob21lSm9nYXZlbCA9ICdqb2fDoXZlbCcgfTsgaWYgKC1ub3QgJEwuTm9tZVVuaWNvKSB7ICRMLk5vbWVVbmljbyA9ICfDum5pY2EnIH0KICAgICRmYWx0YSA9IEAoJ1Rlc3RhcicsICdFeGVKb2dhdmVsJywgJ0NhY2hlRGlyJywgJ0RhdGFEaXInLCAnVHJpbmNvJywgJ1N0cmVhbWxpbmUnLCAnRmlkZWxpdHlGWCcgfCBXaGVyZS1PYmplY3QgeyAtbm90ICRMWyRfXSB9KQogICAgaWYgKCRmYWx0YSkgeyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XUB7IFRpcG8gPSAnbmVuaHVtJzsgRXJybyA9ICJsYXVuY2hlci5sb2NhbC5qc29uIHNlbTogJCgkZmFsdGEgLWpvaW4gJywgJykiIH0gfQogICAgJEwuUmFpeiA9IFNwbGl0LVBhdGggJEwuVGVzdGFyIC1QYXJlbnQKICAgIFtwc2N1c3RvbW9iamVjdF0kTAp9CiRMID0gR2V0LUxheW91dAokTWFyY2EgPSAndXN1YXJpbyBqb2dhbmRvIChsYXVuY2hlciknCmlmICgkTC5UaXBvIC1lcSAnbmVuaHVtJykgewogICAgJGNvbW9Vc2FyID0gSm9pbi1QYXRoICRQYXN0YSAnQ09NTy1VU0FSLm1kJwogICAgJG1zZyA9ICJBYnJhIG8gbGF1bmNoZXIgZGUgZGVudHJvIGRhIHBhc3RhIGRvIGtpdCBkZSB0ZXN0ZXM6IGTDqiBkb2lzIGNsaXF1ZXMgZW0gJ2xhdW5jaGVyLmNtZCcgbMOhLmByYG5gcmBuQ29tbyB1c2FyOiAkKGlmIChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRjb21vVXNhcikgeydDT01PLVVTQVIubWQsIG5lc3RhIHBhc3RhLCBvdSAnfSkkVXJsQ29tb1VzYXIiCiAgICBpZiAoJEwuRXJybykgeyAkbXNnID0gIiQoJEwuRXJybylgcmBuYHJgbiRtc2ciIH0KICAgIGlmICgkU2ltdWxhcikgeyAnTGF5b3V0OiAgIG5lbmh1bSc7ICRtc2c7IHJldHVybiB9CiAgICBpZiAoJEV4ZWN1dGFyIC1vciAkSW5qZXRhck1wKSB7IHJldHVybiB9CiAgICBBZGQtVHlwZSAtQXNzZW1ibHlOYW1lIFN5c3RlbS5XaW5kb3dzLkZvcm1zCiAgICBpZiAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkY29tb1VzYXIpIHsKICAgICAgICBpZiAoW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCIkbXNnYHJgbmByYG5BYnJpciBvIENPTU8tVVNBUiBhZ29yYT8iLCAnR1RBIFZJIOKAlCB2aWN0b3J5JywgJ1llc05vJywgJ0luZm9ybWF0aW9uJykgLWVxICdZZXMnKSB7IFN0YXJ0LVByb2Nlc3MgJGNvbW9Vc2FyIH0KICAgIH0gZWxzZSB7IFt2b2lkXVtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygkbXNnLCAnR1RBIFZJIOKAlCB2aWN0b3J5JywgJ09LJywgJ0luZm9ybWF0aW9uJykgfQogICAgcmV0dXJuCn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBkZXRlY8Onw6NvIChwbGFjYSwgYnVpbGRzLCBtdWx0aXBsYXllciwgYWp1ZGEpCmZ1bmN0aW9uIEdldC1CdWlsZERsc3MgewogICAgIyBWZXJzw6NvIGNvbSBETFNTIEZJWEEgbm8gbGF1bmNoZXIubG9jYWwuanNvbiAoaG9qZSBhIGQ0LCBhIHRlc3RhZGEgbm8gb2xobyk7IG51bmNhICJhIG1haXMgbm92YSIuIENvbSBleGUgw7puaWNvLCBuw6NvIGjDoSB0cm9jYS4KICAgIGlmICgkTC5UaXBvIC1uZSAnbG9jYWwnIC1vciAkTC5FeGVVbmljbyAtb3IgLW5vdCAkTC5FeGVEbHNzIC1vciAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRMLkV4ZURsc3MpKSB7IHJldHVybiAkbnVsbCB9CiAgICBbcHNjdXN0b21vYmplY3RdQHsgTm9tZSA9ICQoaWYgKCRMLk5vbWVEbHNzKSB7ICRMLk5vbWVEbHNzIH0gZWxzZSB7ICdjb20gRExTUycgfSk7IEV4ZSA9ICRMLkV4ZURsc3M7IEZzciA9ICRMLkRsc3NGc3IgfQp9CiMgTyBleGUgcXVlIHZhaSByb2RhciB0ZW0gYSBnZXJhw6fDo28gZGUgcXVhZHJvcyBGU1IgMyBkYSBBTUQ/CmZ1bmN0aW9uIFRlc3QtRXhlRnNyIHsgaWYgKCRMLkV4ZVVuaWNvKSB7ICRMLlVuaWNvRnNyIH0gZWxzZSB7IFtib29sXSgkc2NyaXB0OkRsc3MgLWFuZCAkc2NyaXB0OkRsc3MuRnNyKSB9IH0KIyBNb3VzZSBlIHRlY2xhZG86ICcnIHNlIGTDoSBwYXJhIGxpZ2FyLCBzZW7Do28gbyBtb3Rpdm8uIFPDsyBubyBleGUgw7puaWNvIChhcyBidWlsZHMgejMyL2Q0IG7Do28gdMOqbSkuCmZ1bmN0aW9uIEdldC1NbmtGYWx0YSB7CiAgICBpZiAoJEwuVGlwbyAtbmUgJ2xvY2FsJykgeyByZXR1cm4gJ25vIGtpdCwgcXVlbSBlc2NvbGhlIMOpIHF1ZW0gb3JnYW5pemEgb3MgdGVzdGVzJyB9CiAgICBpZiAoLW5vdCAkTC5FeGVVbmljbykgeyByZXR1cm4gJ3PDsyBuYSB2ZXJzw6NvIMO6bmljYSBkbyBqb2dvIChhaW5kYSBuw6NvIGjDoSB1bWEpJyB9CiAgICBpZiAoLW5vdCAkTC5NbmtJbmkgLW9yIC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJEwuTW5rSW5pKSkgeyByZXR1cm4gJ2ZhbHRhIG8gYXJxdWl2byBkZSB0ZWNsYXMgKE1ua0luaSknIH0KICAgICcnCn0KCmZ1bmN0aW9uIEdldC1QbGFjYSB7CiAgICBpZiAoJFBsYWNhRmluZ2lkYSkgeyAkbm9tZXMgPSBAKCRQbGFjYUZpbmdpZGEpIH0KICAgIGVsc2UgeyAkbm9tZXMgPSBAKEdldC1DaW1JbnN0YW5jZSBXaW4zMl9WaWRlb0NvbnRyb2xsZXIgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfCBGb3JFYWNoLU9iamVjdCB7ICRfLk5hbWUgfSkgfQogICAgJG52ID0gJG5vbWVzIHwgV2hlcmUtT2JqZWN0IHsgJF8gLW1hdGNoICdOVklESUEnIH0gfCBTZWxlY3QtT2JqZWN0IC1GaXJzdCAxCiAgICBpZiAoJEhhZ3NGaW5naWRvIC1uZSAnJykgeyAkaGFncyA9ICRIYWdzRmluZ2lkbyB9CiAgICBlbHNlIHsgJGhhZ3MgPSBbc3RyaW5nXShHZXQtSXRlbVByb3BlcnR5ICdIS0xNOlxTWVNURU1cQ3VycmVudENvbnRyb2xTZXRcQ29udHJvbFxHcmFwaGljc0RyaXZlcnMnIC1OYW1lIEh3U2NoTW9kZSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSkuSHdTY2hNb2RlIH0KICAgIFtwc2N1c3RvbW9iamVjdF1AewogICAgICAgIE5vbWUgICAgPSAkKGlmICgkbnYpIHsgJG52IH0gZWxzZWlmICgkbm9tZXMpIHsgJG5vbWVzWzBdIH0gZWxzZSB7ICcobsOjbyBlbmNvbnRyYWRhKScgfSkKICAgICAgICBSdHggICAgID0gW2Jvb2xdKCRudiAtYW5kICRudiAtbWF0Y2ggJ1JUWCcpCiAgICAgICAgUnR4NDA1MCA9IFtib29sXSgkbnYgLWFuZCAkbnYgLW1hdGNoICdSVFhccytbNDVdMFs1LTldMCcpCiAgICAgICAgSGFncyAgICA9ICRoYWdzICAgIyAnMicgbGlnYWRvLCAnMScgZGVzbGlnYWRvLCAnJyBuw6NvIGluZm9ybWFkbwogICAgfQp9CiRzY3JpcHQ6UGxhY2EgPSBHZXQtUGxhY2EKJHNjcmlwdDpEbHNzICA9IEdldC1CdWlsZERsc3MKCmZ1bmN0aW9uIEdldC1TdXBvcnRlIHsKICAgICRwID0gJHNjcmlwdDpQbGFjYTsgJGQgPSAkc2NyaXB0OkRsc3MKICAgICRzID0gW29yZGVyZWRdQHsgRGxzcyA9ICR0cnVlOyBEbHNzUG9ycXVlID0gJyc7IEZnID0gJHRydWU7IEZnUG9ycXVlID0gJyc7IEZnVGlwbyA9ICcnIH0KICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgICAgICAgICAgIHsgJHMuRGxzcyA9ICRmYWxzZTsgJHMuRGxzc1BvcnF1ZSA9ICdubyBraXQsIHF1ZW0gZXNjb2xoZSDDqSBxdWVtIG9yZ2FuaXphIG9zIHRlc3RlcycgfQogICAgZWxzZWlmICgtbm90ICRwLlJ0eCkgICAgICAgICAgICAgeyAkcy5EbHNzID0gJGZhbHNlOyAkcy5EbHNzUG9ycXVlID0gJ3ByZWNpc2EgZGUgcGxhY2EgTlZJRElBIFJUWCcgfQogICAgZWxzZWlmICgtbm90ICRkIC1hbmQgLW5vdCAkTC5FeGVVbmljbykgeyAkcy5EbHNzID0gJGZhbHNlOyAkcy5EbHNzUG9ycXVlID0gJ2EgdmVyc8OjbyBjb20gRExTUyBkZXN0ZSBQQyBuw6NvIGZvaSBlbmNvbnRyYWRhJyB9CiAgICBlbHNlaWYgKC1ub3QgKFRlc3QtUGF0aCAoSm9pbi1QYXRoICRMLlN0cmVhbWxpbmUgJ3NsLmludGVycG9zZXIuZGxsJykpKSB7ICRzLkRsc3MgPSAkZmFsc2U7ICRzLkRsc3NQb3JxdWUgPSAnZmFsdGFtIGFzIERMTHMgZGEgTlZJRElBOiBiYWl4ZSBuYSBhYmEgQ29tcG9uZW50ZXMgb3BjaW9uYWlzJyB9CiAgICAkZnNyRXhlID0gVGVzdC1FeGVGc3IKICAgICR0ZW1Gc3IgPSAkZnNyRXhlIC1hbmQgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJEwuRmlkZWxpdHlGWCkKICAgIGlmICgtbm90ICRzLkRsc3MpIHsgJHMuRmcgPSAkZmFsc2U7ICRzLkZnUG9ycXVlID0gJChpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsgJHMuRGxzc1BvcnF1ZSB9IGVsc2UgeyAncHJlY2lzYSBkbyBETFNTJyB9KSB9CiAgICBlbHNlaWYgKCRwLlJ0eDQwNTAgLWFuZCAkcC5IYWdzIC1lcSAnMicpIHsgJHMuRmdUaXBvID0gJ0RMU1MgRnJhbWUgR2VuZXJhdGlvbiAoTlZJRElBKScgfQogICAgZWxzZWlmICgkdGVtRnNyKSB7CiAgICAgICAgJHMuRmdUaXBvID0gaWYgKCRwLlJ0eDQwNTAgLWFuZCAkcC5IYWdzIC1lcSAnJykgeyAnRExTUyBGcmFtZSBHZW5lcmF0aW9uIHNlIG8gV2luZG93cyBkZWl4YXIgKGFnZW5kYW1lbnRvIGRlIEdQVSBwb3IgaGFyZHdhcmUpOyBzZW7Do28gRlNSIDMgZGEgQU1EJyB9CiAgICAgICAgICAgICAgICAgICAgZWxzZWlmICgkcC5SdHg0MDUwKSB7ICdGU1IgMyBkYSBBTUQgKG8gZGEgTlZJRElBIHBlZGUgbyBhZ2VuZGFtZW50byBkZSBHUFUgcG9yIGhhcmR3YXJlIGxpZ2FkbyBubyBXaW5kb3dzKScgfQogICAgICAgICAgICAgICAgICAgIGVsc2UgeyAnRlNSIDMgZGEgQU1EIChvIGRhIE5WSURJQSBzw7MgZXhpc3RlIG5hcyBSVFggNDAvNTApJyB9CiAgICB9CiAgICBlbHNlaWYgKC1ub3QgJGZzckV4ZSkgeyAkcy5GZyA9ICRmYWxzZTsgJHMuRmdQb3JxdWUgPSAkKGlmICgkcC5SdHg0MDUwKSB7ICdsaWd1ZSBvIGFnZW5kYW1lbnRvIGRlIEdQVSBwb3IgaGFyZHdhcmUgbm8gV2luZG93cyAoQ29uZmlndXJhw6fDtWVzID4gVGVsYSA+IEdyw6FmaWNvcyknIH0gZWxzZSB7ICdhIGRhIE5WSURJQSBzw7MgZXhpc3RlIG5hcyBSVFggNDAvNTAgZSBlc3RhIHZlcnPDo28gZG8gam9nbyBuw6NvIHRlbSBhIGRhIEFNRCcgfSkgfQogICAgZWxzZWlmICgkcC5SdHg0MDUwKSB7ICRzLkZnID0gJGZhbHNlOyAkcy5GZ1BvcnF1ZSA9ICdsaWd1ZSBvIGFnZW5kYW1lbnRvIGRlIEdQVSBwb3IgaGFyZHdhcmUgbm8gV2luZG93cyAoQ29uZmlndXJhw6fDtWVzID4gVGVsYSA+IEdyw6FmaWNvcyksIG91IGJhaXhlIG8gRmlkZWxpdHlGWCBkYSBBTUQgbmEgYWJhIENvbXBvbmVudGVzIG9wY2lvbmFpcycgfQogICAgZWxzZSB7ICRzLkZnID0gJGZhbHNlOyAkcy5GZ1BvcnF1ZSA9ICdhIGRhIE5WSURJQSBzw7MgZXhpc3RlIG5hcyBSVFggNDAvNTA7IHBhcmEgYSBkYSBBTUQsIGJhaXhlIG8gRmlkZWxpdHlGWCBuYSBhYmEgQ29tcG9uZW50ZXMgb3BjaW9uYWlzJyB9CiAgICBbcHNjdXN0b21vYmplY3RdJHMKfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IGNvbXBvbmVudGVzIG9wY2lvbmFpcyAoRExMcyBkb3MgZmFicmljYW50ZXMpCiMgTsOjbyB2w6ptIG5vIGtpdCBuZW0gbm8gcmVwb3NpdMOzcmlvIChsaWNlbsOnYSBkb3MgZmFicmljYW50ZXMpOiBjYWRhIFBDIGJhaXhhIGEgc3VhIGPDs3BpYSwgc8OzIHBvciBjbGlxdWUgZGEgcGVzc29hIGUgZGVwb2lzCiMgZG8gYWNlaXRlIGRhIGxpY2Vuw6dhLiBPIGRvd25sb2FkIMOpIFNFTVBSRSBvIGNhbWluaG8gZml4YWRvIChvcmlnZW0gb2ZpY2lhbCwgdmVyc8OjbyBmaXhhLCBTSEEtMjU2IGRvIHppcCBlIGRhcyBETExzLAojIEF1dGhlbnRpY29kZSBkbyBmYWJyaWNhbnRlOyBzZSBhbGdvIGZhbGhhciwgYXBhZ2EpOiBiYWl4YXItc3RyZWFtbGluZS9maWRlbGl0eWZ4LnBzMSBubyBQQyBsb2NhbCwgIndvcmtlci5wczEgLUJhaXhhciIgbm8ga2l0LgokUGFjb3RlcyA9IFtvcmRlcmVkXUB7CiAgICBzdHJlYW1saW5lID0gW3BzY3VzdG9tb2JqZWN0XUB7IElkID0gJ3N0cmVhbWxpbmUnOyBDdXJ0byA9ICdETFNTIChOVklESUEgU3RyZWFtbGluZSknOyBGYWJyaWNhbnRlID0gJ05WSURJQScKICAgICAgICBOb21lID0gJ05WSURJQSBTdHJlYW1saW5lIFNESyc7IFZlcnNhbyA9ICcyLjE0LjE2IChETFNTIDMxMC45LjE2KSc7IFRhbWFuaG8gPSAnMjYzIE1CIHBhcmEgYmFpeGFyOyBmaWNhbSA4IERMTHMgKDY3IE1CKScKICAgICAgICBPcmlnZW0gPSAnZ2l0aHViLmNvbS9OVklESUEtUlRYL1N0cmVhbWxpbmUsIHJlbGVhc2UgdjIuMTQuMTYgKGNvbnRhIG9maWNpYWwgZGEgTlZJRElBIG5vIEdpdEh1YiknCiAgICAgICAgTGljZW5jYSA9ICdOVklESUEgUlRYIFNES3MgTGljZW5zZSc7IExpY2VuY2FVcmwgPSAnaHR0cHM6Ly9naXRodWIuY29tL05WSURJQS1SVFgvU3RyZWFtbGluZS9ibG9iL3YyLjE0LjE2L2xpY2Vuc2UudHh0JwogICAgICAgIEFzc2luYW50ZSA9ICdOVklESUEgQ29ycG9yYXRpb24nOyBTZXJ2ZSA9ICdMaWJlcmEgbyBETFNTIChRdWFsaWRhZGUsIEVxdWlsaWJyYWRvLCBEZXNlbXBlbmhvKSBlIGEgZ2VyYcOnw6NvIGRlIHF1YWRyb3MgZGEgTlZJRElBIChSVFggNDAvNTApLicgfQogICAgZmlkZWxpdHlmeCA9IFtwc2N1c3RvbW9iamVjdF1AeyBJZCA9ICdmaWRlbGl0eWZ4JzsgQ3VydG8gPSAnRlNSIDMgKEFNRCBGaWRlbGl0eUZYKSc7IEZhYnJpY2FudGUgPSAnQU1EJwogICAgICAgIE5vbWUgPSAnQU1EIEZpZGVsaXR5RlggU0RLJzsgVmVyc2FvID0gJzIuNC4wJzsgVGFtYW5obyA9ICcyOCBNQiAoMiBETExzKScKICAgICAgICBPcmlnZW0gPSAnZ2l0aHViLmNvbS9HUFVPcGVuLUxpYnJhcmllc0FuZFNES3MvRmlkZWxpdHlGWC1TREssIHZlcnPDo28gdjIuNC4wIChjb250YSBvZmljaWFsIGRhIEFNRCBubyBHaXRIdWIpJwogICAgICAgIExpY2VuY2EgPSAnbGljZW7Dp2EgZG8gQU1EIEZpZGVsaXR5RlggU0RLJzsgTGljZW5jYVVybCA9ICdodHRwczovL2dpdGh1Yi5jb20vR1BVT3Blbi1MaWJyYXJpZXNBbmRTREtzL0ZpZGVsaXR5RlgtU0RLL2Jsb2IvdjIuNC4wL0tpdHMvRmlkZWxpdHlGWC9kb2NzL2xpY2Vuc2UubWQnCiAgICAgICAgQXNzaW5hbnRlID0gJ0FkdmFuY2VkIE1pY3JvIERldmljZXMnOyBTZXJ2ZSA9ICdHZXJhw6fDo28gZGUgcXVhZHJvcyBGU1IgMyBuYXMgcGxhY2FzIFJUWCBzZW0gYSBkYSBOVklESUEgKFJUWCAyMC8zMCwgb3UgNDAvNTAgc2VtIG8gYWdlbmRhbWVudG8gZGUgR1BVIHBvciBoYXJkd2FyZSkuIEZ1bmNpb25hIGp1bnRvIGNvbSBvIERMU1MuJyB9Cn0KIyAnJyBzZSBvIHBhY290ZSBzZXJ2ZSBwYXJhIGVzdGEgcGxhY2EsIHNlbsOjbyBvIG1vdGl2by4KZnVuY3Rpb24gR2V0LUFwbGljYVBhY290ZShbc3RyaW5nXSRpZCkgewogICAgaWYgKC1ub3QgJHNjcmlwdDpQbGFjYS5SdHgpIHsgcmV0dXJuICQoaWYgKCRpZCAtZXEgJ3N0cmVhbWxpbmUnKSB7ICdvIERMU1MgcHJlY2lzYSBkZSBwbGFjYSBOVklESUEgUlRYJyB9IGVsc2UgeyAnYSBnZXJhw6fDo28gZGUgcXVhZHJvcyBmdW5jaW9uYSBqdW50byBjb20gbyBETFNTLCBxdWUgcHJlY2lzYSBkZSBwbGFjYSBOVklESUEgUlRYJyB9KSB9CiAgICAnJwp9CiMgQ29uZmVyw6puY2lhIHNlbSByZWRlLCBubyBQQyBsb2NhbDogb3MgbWVzbW9zIFNIQS0yNTYgZml4YWRvcyBubyBzY3JpcHQgZGUgZG93bmxvYWQgKGxpZG9zIGRlIGzDoTogdW1hIGZvbnRlIHPDsykgZSBhIGFzc2luYXR1cmEuCmZ1bmN0aW9uIFRlc3QtUGFjb3RlTG9jYWwoJHBhYywgW3N0cmluZ10kYmluLCBbc3RyaW5nXSRzY3JpcHQpIHsKICAgICRlc3AgPSBAe30KICAgIGZvcmVhY2ggKCRtIGluIFtyZWdleF06Ok1hdGNoZXMoW0lPLkZpbGVdOjpSZWFkQWxsVGV4dCgkc2NyaXB0KSwgIicoW1x3Ll0rXC5kbGwpJ1xzKj1ccyonKFswLTlhLWZdezY0fSknIikpIHsgJGVzcFskbS5Hcm91cHNbMV0uVmFsdWVdID0gJG0uR3JvdXBzWzJdLlZhbHVlIH0KICAgICR0ZW0gPSBAKEdldC1DaGlsZEl0ZW0gLUxpdGVyYWxQYXRoICRiaW4gLUZpbGUgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlKQogICAgaWYgKC1ub3QgJHRlbS5Db3VudCkgeyByZXR1cm4gJ2ZhbHRhJyB9CiAgICBpZiAoLW5vdCAkZXNwLkNvdW50IC1vciAkdGVtLkNvdW50IC1uZSAkZXNwLkNvdW50KSB7IHJldHVybiAnaW52YWxpZG8nIH0KICAgIGZvcmVhY2ggKCRmIGluICR0ZW0pIHsKICAgICAgICBpZiAoLW5vdCAkZXNwLkNvbnRhaW5zS2V5KCRmLk5hbWUpKSB7IHJldHVybiAnaW52YWxpZG8nIH0KICAgICAgICBpZiAoKEdldC1GaWxlSGFzaCAtTGl0ZXJhbFBhdGggJGYuRnVsbE5hbWUgLUFsZ29yaXRobSBTSEEyNTYpLkhhc2guVG9Mb3dlcigpIC1uZSAkZXNwWyRmLk5hbWVdKSB7IHJldHVybiAnaW52YWxpZG8nIH0KICAgICAgICAkYSA9IEdldC1BdXRoZW50aWNvZGVTaWduYXR1cmUgLUxpdGVyYWxQYXRoICRmLkZ1bGxOYW1lCiAgICAgICAgaWYgKCRhLlN0YXR1cyAtbmUgJ1ZhbGlkJyAtb3IgJGEuU2lnbmVyQ2VydGlmaWNhdGUuU3ViamVjdCAtbm90bWF0Y2ggIkNOPSQoW3JlZ2V4XTo6RXNjYXBlKCRwYWMuQXNzaW5hbnRlKSkiKSB7IHJldHVybiAnaW52YWxpZG8nIH0KICAgIH0KICAgICdvaycKfQojIEVzdGFkbyBkZSBjYWRhIHBhY290ZSAoZ3VhcmRhZG8gYXTDqSBhIHByw7N4aW1hIGludmFsaWRhw6fDo286IGNvbmZlcmlyIGFzc2luYXR1cmFzIGN1c3RhIH4xIHMpLgojIEVzdGFkbzogb2sgfCBmYWx0YSB8IGludmFsaWRvIHwgJycgKG7Do28gZGV1IHBhcmEgc2FiZXIpLiBQb2RlID0gZMOhIHBhcmEgYmFpeGFyIHBvciBhcXVpLgpmdW5jdGlvbiBHZXQtRXN0YWRvUGFjb3RlcyB7CiAgICBpZiAoJHNjcmlwdDpQYWNDYWNoZSkgeyByZXR1cm4gJHNjcmlwdDpQYWNDYWNoZSB9CiAgICAkciA9IFtvcmRlcmVkXUB7fQogICAgJGtpdEogPSAkbnVsbDsgJGtpdFBvcnF1ZSA9ICcnCiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsKICAgICAgICBpZiAoJGVudjpMQVVOQ0hFUl9DT01QT05FTlRFU19GSU5HSURPKSB7ICRraXRKID0gJGVudjpMQVVOQ0hFUl9DT01QT05FTlRFU19GSU5HSURPIHwgQ29udmVydEZyb20tSnNvbiB9CiAgICAgICAgZWxzZWlmICgtbm90ICRMLlRlbUNvbXBvbmVudGVzKSB7ICRraXRQb3JxdWUgPSAnZXN0ZSBraXQgYWluZGEgbsOjbyBiYWl4YSBjb21wb25lbnRlcyBwZWxvIGxhdW5jaGVyIChjaGVnYSBudW1hIGF0dWFsaXphw6fDo28gZG8ga2l0KScgfQogICAgICAgIGVsc2UgewogICAgICAgICAgICB0cnkgewogICAgICAgICAgICAgICAgJHNhaWRhID0gJiBwb3dlcnNoZWxsLmV4ZSAtTm9Qcm9maWxlIC1FeGVjdXRpb25Qb2xpY3kgQnlwYXNzIC1GaWxlICRMLldvcmtlciAtQ29tcG9uZW50ZXMgMj4kbnVsbAogICAgICAgICAgICAgICAgJGogPSBAKCRzYWlkYSkgfCBXaGVyZS1PYmplY3QgeyAiJF8iLlRyaW1TdGFydCgpLlN0YXJ0c1dpdGgoJ3snKSB9IHwgU2VsZWN0LU9iamVjdCAtTGFzdCAxCiAgICAgICAgICAgICAgICBpZiAoJGopIHsgJGtpdEogPSAkaiB8IENvbnZlcnRGcm9tLUpzb24gfQogICAgICAgICAgICB9IGNhdGNoIHt9CiAgICAgICAgICAgIGlmICgtbm90ICRraXRKKSB7ICRraXRQb3JxdWUgPSAnbsOjbyBjb25zZWd1aSBsZXIgbyBlc3RhZG8gZG9zIGNvbXBvbmVudGVzIG5vIGtpdCcgfQogICAgICAgIH0KICAgICAgICBpZiAoJGtpdEogLWFuZCAtbm90ICRraXRKLmNvbmZpZ3VyYWRvKSB7ICRraXRQb3JxdWUgPSAnbyBraXQgYWluZGEgbsOjbyB0ZW0gcGFzdGEgZGUgdHJhYmFsaG86IGVudHJlIG5hIGZpbGEgZGUgdGVzdGVzIHVtYSB2ZXogKG91IGFicmEgbyBpbmljaWFyLmNtZCknIH0KICAgIH0KICAgIGZvcmVhY2ggKCRwYWMgaW4gJFBhY290ZXMuVmFsdWVzKSB7CiAgICAgICAgJGUgPSBbb3JkZXJlZF1AeyBFc3RhZG8gPSAnJzsgQmluID0gJyc7IERlc3Rpbm8gPSAnJzsgQXBsaWNhID0gKEdldC1BcGxpY2FQYWNvdGUgJHBhYy5JZCk7IFBvZGUgPSAkZmFsc2U7IFBvcnF1ZSA9ICcnOyBDb21hbmRvID0gJycgfQogICAgICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgewogICAgICAgICAgICBpZiAoJGtpdEopIHsgJGsgPSAka2l0Si4oJHBhYy5JZCk7IGlmICgkaykgeyAkZS5Fc3RhZG8gPSBbc3RyaW5nXSRrLmVzdGFkbzsgJGUuQmluID0gW3N0cmluZ10kay5wYXN0YTsgaWYgKCRlLkJpbikgeyAkZS5EZXN0aW5vID0gU3BsaXQtUGF0aCAkZS5CaW4gLVBhcmVudCB9IH0gfQogICAgICAgICAgICAkZS5Qb2RlID0gLW5vdCAka2l0UG9ycXVlOyAkZS5Qb3JxdWUgPSAka2l0UG9ycXVlCiAgICAgICAgICAgIGlmICgtbm90ICRlLkRlc3Rpbm8pIHsgJGUuRGVzdGlubyA9ICdwYXN0YSBkZSB0cmFiYWxobyBkbyBraXQnIH0KICAgICAgICAgICAgJGUuQ29tYW5kbyA9ICJwb3dlcnNoZWxsIC1Ob1Byb2ZpbGUgLUV4ZWN1dGlvblBvbGljeSBCeXBhc3MgLUZpbGUgJyQoJEwuV29ya2VyKScgLUJhaXhhciAkKCRwYWMuSWQpIC1BY2VpdG9MaWNlbmNhIgogICAgICAgIH0gZWxzZSB7CiAgICAgICAgICAgICRlLkJpbiA9IGlmICgkcGFjLklkIC1lcSAnc3RyZWFtbGluZScpIHsgJEwuU3RyZWFtbGluZSB9IGVsc2UgeyAkTC5GaWRlbGl0eUZYIH0KICAgICAgICAgICAgJGUuRGVzdGlubyA9IFNwbGl0LVBhdGggJGUuQmluIC1QYXJlbnQKICAgICAgICAgICAgJHNjciA9IGlmICgkcGFjLklkIC1lcSAnc3RyZWFtbGluZScpIHsgJEwuQmFpeGFyU3RyZWFtbGluZSB9IGVsc2UgeyAkTC5CYWl4YXJGaWRlbGl0eUZYIH0KICAgICAgICAgICAgaWYgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJHNjcikgeyAkZS5Fc3RhZG8gPSBUZXN0LVBhY290ZUxvY2FsICRwYWMgJGUuQmluICRzY3I7ICRlLlBvZGUgPSAkdHJ1ZTsgJGUuQ29tYW5kbyA9ICJwb3dlcnNoZWxsIC1Ob1Byb2ZpbGUgLUV4ZWN1dGlvblBvbGljeSBCeXBhc3MgLUZpbGUgJyRzY3InIC1EZXN0aW5vICckKCRlLkRlc3Rpbm8pJyIgfQogICAgICAgICAgICBlbHNlIHsgJGUuUG9ycXVlID0gIm7Do28gYWNoZWkgbyBzY3JpcHQgZGUgZG93bmxvYWQgKCRzY3IpIiB9CiAgICAgICAgfQogICAgICAgICRyWyRwYWMuSWRdID0gW3BzY3VzdG9tb2JqZWN0XSRlCiAgICB9CiAgICAkc2NyaXB0OlBhY0NhY2hlID0gJHI7ICRyCn0KZnVuY3Rpb24gR2V0LVRleHRvUGFjb3RlKCRwYWMsICRlKSB7CiAgICBpZiAoJHNjcmlwdDpCYWl4YW5kbyAtYW5kICRzY3JpcHQ6QmFpeGFuZG8uSWQgLWVxICRwYWMuSWQpIHsgcmV0dXJuICdCYWl4YW5kbyBlIGNvbmZlcmluZG8uLi4gKHBvZGUgbGV2YXIgYWxndW5zIG1pbnV0b3MpJyB9CiAgICAkdCA9IHN3aXRjaCAoJGUuRXN0YWRvKSB7ICdvaycgeyAnSW5zdGFsYWRvIGUgY29uZmVyaWRvJyB9ICdmYWx0YScgeyAnRmFsdGFuZG8nIH0gJ2ludmFsaWRvJyB7ICdJbnN0YWxhZG8sIG1hcyBuw6NvIHBhc3NvdSBuYSBjb25mZXLDqm5jaWE6IGJhaXhlIGRlIG5vdm8nIH0gZGVmYXVsdCB7ICdFc3RhZG8gZGVzY29uaGVjaWRvJyB9IH0KICAgIGlmICgkZS5BcGxpY2EpIHsgJHQgPSAiTsOjbyBzZSBhcGxpY2EgYSBlc3RhIHBsYWNhOiAkKCRlLkFwbGljYSkkKGlmICgkZS5Fc3RhZG8gLWVxICdvaycpIHsnIChlc3TDoSBpbnN0YWxhZG8pJ30pIiB9CiAgICBlbHNlaWYgKC1ub3QgJGUuUG9kZSAtYW5kICRlLkVzdGFkbyAtbmUgJ29rJykgeyAkdCArPSAiIMK3ICQoJGUuUG9ycXVlKSIgfQogICAgJHQKfQoKIyBNdWx0aXBsYXllciBkaXNwb27DrXZlbCBhcXVpPyBEZXZvbHZlICcnIHNlIHNpbSwgc2Vuw6NvIG8gbW90aXZvLgpmdW5jdGlvbiBHZXQtTXBGYWx0YSB7CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsKICAgICAgICBpZiAoLW5vdCAkTC5UZW1Ob21lT25saW5lKSB7IHJldHVybiAnZXN0ZSBraXQgw6kgYW50aWdvIHBhcmEgbyBsYXVuY2hlciAoZW50cmUgbmEgZmlsYSBkZSB0ZXN0ZXMgdW1hIHZleiBwYXJhIGVsZSBzZSBhdHVhbGl6YXIpJyB9CiAgICAgICAgaWYgKCRMLlRlbUFicmlyKSB7ICRhID0gR2V0LUVzdGFkb0FnZW50ZTsgaWYgKCRhIC1hbmQgJGEuY2xhc3NlIC1lcSAnYWJlcnRhJykgeyByZXR1cm4gJ211bHRpcGxheWVyIHPDsyBwYXJhIGNvbnZpZGFkb3MgcG9yIGVucXVhbnRvJyB9IH0KICAgICAgICByZXR1cm4gJycKICAgIH0KICAgIGlmICgtbm90ICRMLk1wU2NyaXB0KSB7IHJldHVybiAnbyBtdWx0aXBsYXllciBuw6NvIGVzdMOhIGNvbmZpZ3VyYWRvIG5lc3RlIFBDJyB9CiAgICAkZiA9IEAoQCgkTC5NcFNjcmlwdCkgKyAkTC5NcFByZWNpc28gfCBXaGVyZS1PYmplY3QgeyAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRfKSB9IHwgU2VsZWN0LU9iamVjdCAtVW5pcXVlKQogICAgaWYgKCRmKSB7IHJldHVybiAiZmFsdGFtIGFycXVpdm9zIGRvIG11bHRpcGxheWVyOiAkKCRmIC1qb2luICcsICcpIiB9CiAgICAnJwp9CgojIEZpbGEgZGUgdGVzdGVzID0gbyBhZ2VudGUgZG8ga2l0IChvIG1lc21vIGRvIGluaWNpYXIuY21kKS4gU8OzIGV4aXN0ZSBubyBsYXlvdXQga2l0OyBvIGVzdGFkbyB2ZW0gZGUKIyAid29ya2VyLnBzMSAtQWdlbnRlIGVzdGFkbyIgKHVtYSBsaW5oYSBKU09OLCBzZW0gcmVkZSkuICRlbnY6TEFVTkNIRVJfRVNUQURPX0ZJTkdJRE8gKEpTT04pIHPDsyBwYXJhIC1TaW11bGFyL3Rlc3Rlcy4KZnVuY3Rpb24gR2V0LUVzdGFkb0FnZW50ZSB7CiAgICBpZiAoJGVudjpMQVVOQ0hFUl9FU1RBRE9fRklOR0lETykgeyByZXR1cm4gKCRlbnY6TEFVTkNIRVJfRVNUQURPX0ZJTkdJRE8gfCBDb252ZXJ0RnJvbS1Kc29uKSB9CiAgICAjIENhZGEgY29uc3VsdGEgYWJyZSB1bSBwb3dlcnNoZWxsICh+MCw14oCTMSBzKTogZ3VhcmRhIG8gcmVzdWx0YWRvIHBvciAzIHMgcGFyYSBhIGphbmVsYSBuw6NvIHRyYXZhci4KICAgIGlmICgkc2NyaXB0OkVzdGFkb0NhY2hlIC1hbmQgKChHZXQtRGF0ZSkgLSAkc2NyaXB0OkVzdGFkb0NhY2hlRW0pLlRvdGFsU2Vjb25kcyAtbHQgMykgeyByZXR1cm4gJHNjcmlwdDpFc3RhZG9DYWNoZSB9CiAgICAkciA9ICRudWxsCiAgICB0cnkgewogICAgICAgICRzYWlkYSA9ICYgcG93ZXJzaGVsbC5leGUgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtRmlsZSAkTC5Xb3JrZXIgLUFnZW50ZSBlc3RhZG8gMj4kbnVsbAogICAgICAgICRqID0gQCgkc2FpZGEpIHwgV2hlcmUtT2JqZWN0IHsgIiRfIi5UcmltU3RhcnQoKS5TdGFydHNXaXRoKCd7JykgfSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMQogICAgICAgIGlmICgkaikgeyAkciA9ICRqIHwgQ29udmVydEZyb20tSnNvbiB9CiAgICB9IGNhdGNoIHt9CiAgICAkc2NyaXB0OkVzdGFkb0NhY2hlID0gJHI7ICRzY3JpcHQ6RXN0YWRvQ2FjaGVFbSA9IEdldC1EYXRlCiAgICAkcgp9CgpmdW5jdGlvbiBHZXQtRXN0YWRvQWp1ZGEgewogICAgIyBBZ2VudGU6IGRlc2xpZ2FkbyB8IGxpZ2FkbyB8IHNhaW5kbyAodGVybWluYSBhIG1lZGnDp8OjbyBlIHNhaSkgfCBwYXJhbmRvIChwYXJhci1hZ29yYSAvIHBhcmFyLmNtZCkuCiAgICAjIEFjYW8gPSBvIHF1ZSBvIGJvdMOjbyBwcmluY2lwYWwgZmF6OiBlbnRyYXIgKC1BZ2VudGUgbGlnYXIpLCBzYWlyICgtQWdlbnRlIGRlc2xpZ2FyKSwgY29udGludWFyICgtQWdlbnRlIGxpZ2FyLCBjYW5jZWxhIGEgc2HDrWRhKSwgJycgKGVzcGVyYXIpLgogICAgJGUgPSBbb3JkZXJlZF1AeyBEaXNwb25pdmVsID0gJGZhbHNlOyBQb3JxdWUgPSAnJzsgQWdlbnRlID0gJyc7IEFjYW8gPSAnJzsgUG9kZVBhcmFyQWdvcmEgPSAkZmFsc2U7IE1lZGluZG8gPSAkZmFsc2U7IEpvZ2FuZG8gPSAkZmFsc2U7IENvbmZpZ3VyYWRvID0gJHRydWU7IFRleHRvID0gJyc7IEVycm8gPSAnJwogICAgICAgICAgICAgICAgICAgICBDbGFzc2UgPSAnJzsgTm92byA9ICRmYWxzZTsgRXNwZXJhID0gMDsgUGFzdGFzID0gJHRydWUgfQogICAgaWYgKCRMLlRpcG8gLW5lICdraXQnKSB7ICRlLlBvcnF1ZSA9ICduZXN0ZSBQQyBuw6NvIGjDoSBvIGtpdCBkZSB0ZXN0ZXMgaW5zdGFsYWRvIChhcXVpIMOpIG9uZGUgYXMgbWVkacOnw7VlcyBzw6NvIG9yZ2FuaXphZGFzKSc7IHJldHVybiBbcHNjdXN0b21vYmplY3RdJGUgfQogICAgaWYgKC1ub3QgJEwuVGVtQWdlbnRlKSB7ICRlLlBvcnF1ZSA9ICdlc3RlIGtpdCDDqSBhbnRpZ28gcGFyYSBvIGxhdW5jaGVyOyBhYnJhIG8gaW5pY2lhci5jbWQgdW1hIHZleiBwYXJhIGVsZSBzZSBhdHVhbGl6YXInOyByZXR1cm4gW3BzY3VzdG9tb2JqZWN0XSRlIH0KICAgICRhID0gR2V0LUVzdGFkb0FnZW50ZQogICAgaWYgKC1ub3QgJGEpIHsgJGUuUG9ycXVlID0gJ27Do28gY29uc2VndWkgbGVyIG8gZXN0YWRvIGRvIGtpdCc7IHJldHVybiBbcHNjdXN0b21vYmplY3RdJGUgfQogICAgJGUuRGlzcG9uaXZlbCA9ICR0cnVlOyAkZS5Db25maWd1cmFkbyA9IFtib29sXSRhLmNvbmZpZ3VyYWRvOyAkZS5Kb2dhbmRvID0gW2Jvb2xdJGEuam9nYW5kbwogICAgJGUuQWdlbnRlID0gW3N0cmluZ10kYS5hZ2VudGU7ICRlLk1lZGluZG8gPSAkYS5zaXR1YWNhbyAtZXEgJ21lZGluZG8nCiAgICAjIEtpdCAxOCAobW9kbyBhYmVydG8pOiBjbGFzc2UgJycgPSBlc3RlIFBDIGFpbmRhIG7Do28gcGFydGljaXBhIChzZW0gdG9rZW4pIC0+IG9mZXJlY2VyICJQYXJ0aWNpcGFyIHNlbSBjb252aXRlIi4KICAgICRlLkNsYXNzZSA9IFtzdHJpbmddJGEuY2xhc3NlOyAkZS5Ob3ZvID0gJEwuVGVtQWJyaXIgLWFuZCAkZS5DbGFzc2UgLWVxICcnCiAgICB0cnkgeyAkZS5Fc3BlcmEgPSBbaW50XSRhLmVzcGVyYSB9IGNhdGNoIHt9CiAgICAjIEtpdCAxODogcGFzdGFzID0gam9nbyAoY29tIG8gZXhlKSBlIHRyYWJhbGhvIG9rLiBTZW0gZWxhcywgIlBhcnRpY2lwYXIiIHBlZGUgYSBwYXN0YSBkbyBqb2dvIGFudGVzIGRvIGFicmlyLgogICAgJGUuUGFzdGFzID0gaWYgKCRudWxsIC1uZSAkYS5wYXN0YXMpIHsgW2Jvb2xdJGEucGFzdGFzIH0gZWxzZSB7ICRlLkNvbmZpZ3VyYWRvIH0KICAgICRlLkFjYW8gPSBzd2l0Y2ggKCRlLkFnZW50ZSkgeyAnZGVzbGlnYWRvJyB7ICdlbnRyYXInIH0gJ2xpZ2FkbycgeyAnc2FpcicgfSAnc2FpbmRvJyB7ICdjb250aW51YXInIH0gZGVmYXVsdCB7ICcnIH0gfQogICAgJGUuUG9kZVBhcmFyQWdvcmEgPSAkZS5BZ2VudGUgLWVxICdzYWluZG8nIC1vciAoJGUuQWdlbnRlIC1lcSAnbGlnYWRvJyAtYW5kICRlLk1lZGluZG8pCiAgICAkZGV0ID0gW3N0cmluZ10kYS5kZXRhbGhlCiAgICAkZGVzZGUgPSAnJzsgdHJ5IHsgaWYgKCRhLmRlc2RlKSB7ICRkZXNkZSA9IChbZGF0ZXRpbWVdJGEuZGVzZGUpLlRvU3RyaW5nKCdISDptbScpIH0gfSBjYXRjaCB7fQogICAgJGUuVGV4dG8gPSBzd2l0Y2ggKCRlLkFnZW50ZSkgewogICAgICAgICdwYXJhbmRvJyB7ICdQYXJhbmRvOiBmZWNoYW5kbyBvIGpvZ28gZSBzYWluZG8gZGEgZmlsYS4uLicgfQogICAgICAgICdzYWluZG8nICB7ICJTYWluZG8gZGEgZmlsYSBhbyBmaW0gZGEgdGFyZWZhIGF0dWFsJChpZiAoJGRldCkgeyI6ICRkZXQifSkiIH0KICAgICAgICAnbGlnYWRvJyAgewogICAgICAgICAgICBzd2l0Y2ggKCRhLnNpdHVhY2FvKSB7CiAgICAgICAgICAgICAgICAnbWVkaW5kbycgICAgeyAiUm9kYW5kbyB0YXJlZmE6ICRkZXQkKGlmICgkZGVzZGUpIHsiIChkZXNkZSAkZGVzZGUpIn0pIiB9CiAgICAgICAgICAgICAgICAnZXNwZXJhbmRvJyAgeyAnTmEgZmlsYSwgYWd1YXJkYW5kbyB0YXJlZmEnIH0KICAgICAgICAgICAgICAgICdwYXVzYWRvJyAgICB7IGlmICgkZS5Kb2dhbmRvKSB7ICdOYSBmaWxhLCBlbSBwYXVzYSBlbnF1YW50byB2b2PDqiBqb2dhJyB9IGVsc2UgeyAiTmEgZmlsYSwgZW0gcGF1c2EkKGlmICgkZGV0KSB7IjogJGRldCJ9KSIgfSB9CiAgICAgICAgICAgICAgICAncHJlcGFyYW5kbycgeyAiTmEgZmlsYSwgcHJlcGFyYW5kbyQoaWYgKCRkZXQpIHsiOiAkZGV0In0pIiB9CiAgICAgICAgICAgICAgICAnZW52aWFuZG8nICAgeyAnTmEgZmlsYSwgZW52aWFuZG8gcmVzdWx0YWRvcycgfQogICAgICAgICAgICAgICAgJ2luaWNpYW5kbycgIHsgIkVudHJhbmRvIG5hIGZpbGEkKGlmICgkZGV0KSB7IjogJGRldCJ9IGVsc2UgeycuLi4nfSkiIH0KICAgICAgICAgICAgICAgICdsb3RlJyAgICAgICB7ICdSb2RhbmRvIHVtIGxvdGUgZGUgdGVzdGVzJyB9CiAgICAgICAgICAgICAgICAnZmlsYSBkZSBlc3BlcmEnIHsgIk5hIGxpc3RhIGRlIGVzcGVyYSBwYXJhIHBhcnRpY2lwYXIkKGlmICgkZS5Fc3BlcmEgLWd0IDApIHsiOiBwb3Npw6fDo28gJCgkZS5Fc3BlcmEpIn0gZWxzZWlmICgkZGV0KSB7IjogJGRldCJ9KS4gTyBraXQgdGVudGEgZGUgbm92byBzb3ppbmhvIGEgY2FkYSAzMCBtaW51dG9zLiIgfQogICAgICAgICAgICAgICAgZGVmYXVsdCAgICAgIHsgIk5hIGZpbGEkKGlmICgkZGV0KSB7IjogJGRldCJ9KSIgfQogICAgICAgICAgICB9CiAgICAgICAgfQogICAgICAgIGRlZmF1bHQgICB7ICdGb3JhIGRhIGZpbGEnIH0KICAgIH0KICAgIGlmICgkYS5hZ2VudGUgLWVxICdkZXNsaWdhZG8nIC1hbmQgJGEuZXJybykgeyAkZS5FcnJvID0gW3N0cmluZ10kYS5lcnJvIH0KICAgIFtwc2N1c3RvbW9iamVjdF0kZQp9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gcHJlZmVyw6puY2lhcwpmdW5jdGlvbiBSZWFkLVByZWZzIHsKICAgICRvID0gW29yZGVyZWRdQHt9OyBmb3JlYWNoICgkayBpbiAkUGFkcmFvLktleXMpIHsgJG9bJGtdID0gJFBhZHJhb1ska10gfQogICAgdHJ5IHsKICAgICAgICBpZiAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkTC5QcmVmcykgewogICAgICAgICAgICAkaiA9IEdldC1Db250ZW50IC1MaXRlcmFsUGF0aCAkTC5QcmVmcyAtUmF3IC1FbmNvZGluZyBVVEY4IHwgQ29udmVydEZyb20tSnNvbgogICAgICAgICAgICBmb3JlYWNoICgkayBpbiAkUGFkcmFvLktleXMpIHsgaWYgKCRudWxsIC1uZSAkai4kayAtYW5kICIkKCRqLiRrKSIgLW5lICcnKSB7ICRvWyRrXSA9IFtzdHJpbmddJGouJGsgfSB9CiAgICAgICAgfQogICAgfSBjYXRjaCB7fQogICAgJG8KfQpmdW5jdGlvbiBTYXZlLVByZWZzKCRvKSB7IHRyeSB7IChbcHNjdXN0b21vYmplY3RdJG8gfCBDb252ZXJ0VG8tSnNvbikgfCBTZXQtQ29udGVudCAtTGl0ZXJhbFBhdGggJEwuUHJlZnMgLUVuY29kaW5nIFVURjggfSBjYXRjaCB7fSB9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gb3DDp8O1ZXMgLT4gY2hhbWFkYSAobW9kbyBqb2dhci9tdWx0aXBsYXllciBsb2NhbCkKZnVuY3Rpb24gUmVzb2x2ZS1PcGNvZXMoJGVudHJhZGEpIHsKICAgICRvID0gW29yZGVyZWRdQHt9OyBmb3JlYWNoICgkayBpbiAkUGFkcmFvLktleXMpIHsgJG9bJGtdID0gW3N0cmluZ10kZW50cmFkYVska10gfQogICAgJHMgPSBHZXQtU3Vwb3J0ZTsgJG5vdGFzID0gQCgpCiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF1AeyBPcGNvZXMgPSAkbzsgTm90YXMgPSAkbm90YXM7IFN1cG9ydGUgPSAkcyB9IH0KICAgICRlaERsc3MgPSAkby5VcHNjYWxpbmcgLWluICdxdWFsaXR5JywnYmFsYW5jZWQnLCdwZXJmb3JtYW5jZScKICAgIGlmICgkZWhEbHNzIC1hbmQgLW5vdCAkcy5EbHNzKSB7ICRub3RhcyArPSAiRExTUyBkZXNsaWdhZG86ICQoJHMuRGxzc1BvcnF1ZSkuIjsgJG8uVXBzY2FsaW5nID0gJ3Byb3ByaWEnOyAkZWhEbHNzID0gJGZhbHNlIH0KICAgIGlmICgkTC5FeGVVbmljbykgeyAkby5CdWlsZCA9ICdqb2dhdmVsJyB9ICAgIyB1bSBleGUgc8OzOiBhcyBvcMOnw7VlcyB2aXJhbSBzw7MgdmFyacOhdmVpcwogICAgZWxzZSB7CiAgICAgICAgaWYgKCRlaERsc3MpIHsgJG8uQnVpbGQgPSAnZGxzcycgfQogICAgICAgIGlmICgkby5CdWlsZCAtZXEgJ2Rsc3MnIC1hbmQgLW5vdCAkc2NyaXB0OkRsc3MpIHsgJG5vdGFzICs9ICdWZXJzw6NvIGNvbSBETFNTIG7Do28gZW5jb250cmFkYTogdXNhbmRvIGEgam9nw6F2ZWwuJzsgJG8uQnVpbGQgPSAnam9nYXZlbCcgfQogICAgfQogICAgaWYgKCRvLkZHIC1lcSAnMScgLWFuZCAtbm90ICRlaERsc3MpIHsgaWYgKCRzLkRsc3MpIHsgJG5vdGFzICs9ICdHZXJhw6fDo28gZGUgcXVhZHJvcyBzw7MgZnVuY2lvbmEgY29tIERMU1MgbGlnYWRvOiBkZXNsaWdhZGEuJyB9OyAkby5GRyA9ICcwJyB9CiAgICBpZiAoJG8uRkcgLWVxICcxJyAtYW5kIC1ub3QgJHMuRmcpIHsgJG5vdGFzICs9ICJHZXJhw6fDo28gZGUgcXVhZHJvcyBkZXNsaWdhZGE6ICQoJHMuRmdQb3JxdWUpLiI7ICRvLkZHID0gJzAnIH0KICAgIGlmICgkby5DaGFvIC1lcSAnMScgLWFuZCAkby5CdWlsZCAtbmUgJ2Rsc3MnIC1hbmQgLW5vdCAkTC5FeGVVbmljbykgeyAkby5DaGFvID0gJzAnIH0KICAgIGlmICgkby5DaGFvIC1lcSAnMScpIHsgJG5vdGFzICs9ICdDaMOjbyBhbHRlcm5hdGl2byDDqSBFWFBFUklNRU5UQUw6IHJpc2NvIG1lZGlkbyBkZSBwZXJkZXIgYSBwbGFjYSBuYSBlbnRyYWRhIGRvIG11bmRvIGUgZGVjYWxxdWVzIHBpc2NhbmRvLicgfQogICAgaWYgKCRvLk1uayAtZXEgJzEnKSB7ICRtZiA9IEdldC1NbmtGYWx0YTsgaWYgKCRtZikgeyAkbm90YXMgKz0gIk1vdXNlIGUgdGVjbGFkbyBkZXNsaWdhZG86ICRtZi4iOyAkby5NbmsgPSAnMCcgfSB9CiAgICBbcHNjdXN0b21vYmplY3RdQHsgT3Bjb2VzID0gJG87IE5vdGFzID0gJG5vdGFzOyBTdXBvcnRlID0gJHMgfQp9CgpmdW5jdGlvbiBHZXQtQ2hhbWFkYSgkbykgewogICAgIyBSZWNlaXRhIGRhIHozMiAoaWd1YWwgZW0gam9nYXItejMyL2QyL2Q0KSwgc2VtIGFzIGNoYXZlcyBkZSB1cHNjYWxpbmcsIHF1ZSBkZXBlbmRlbSBkYSBlc2NvbGhhLgogICAgJHogPSBAeyBWSUNUT1JZX0NBQ0hFX0RJUj0kTC5DYWNoZURpcjsgVklDVE9SWV9EQVRBX0RJUj0kTC5EYXRhRGlyCiAgICAgICAgICAgIFZJQ1RPUllfVEVYVFVSRV9OT19XQUlUPScwJzsgVklDVE9SWV9SRUxBWT0nMic7IFZJQ1RPUllfV0lERV9CQUNLPScxJzsgVklDVE9SWV9DQVJEX1JFSEFTSF9SVU5TPScxJzsgVklDVE9SWV9KT0lOX0NPUElFUz0nMScKICAgICAgICAgICAgVklDVE9SWV9JTkRJUkVDVF9XSU5ET1c9JzEnOyBWSUNUT1JZX1JFTEFZX0NPUFk9JzEnOyBWSUNUT1JZX0NBUkRfU1RFUFM9JzEnOyBWSUNUT1JZX0lORElSRUNUX0JBVENIPScyJzsgVklDVE9SWV9NQVBfVEhSRUFEUz0nMScKICAgICAgICAgICAgVklDVE9SWV9USVRMRV9QUklPUklUSUVTPScwJzsgVklDVE9SWV9DQVJEX0FXQUtFPScxJzsgVklDVE9SWV9TSE9XX0FGVEVSPScxJzsgVklDVE9SWV9BTUJJRU5UPScwLjgnOyBWSUNUT1JZX0QzRDEyX0RSRUQ9J2xpZ2h0JwogICAgICAgICAgICBWSUNUT1JZX1NLSVBfUElQRUxJTkVTPSdydF9vZmYnOyBWSUNUT1JZX1RISU49JzEnOyBWSUNUT1JZX0pPSU5fUEFSVFM9JzgnOyBWSUNUT1JZX1VQTE9BRF9BSEVBRD0nMSc7IFZJQ1RPUllfUElQRUxJTkVfV0FJVF9NUz0nMTAwMDAnCiAgICAgICAgICAgIFZJQ1RPUllfRFlOQU1JQ19TTE9UUz0nNTI0Mjg4JzsgVklDVE9SWV9CVkhfTUlTUz0nMScKICAgICAgICAgICAgVklDVE9SWV9DQVJEX0JVRkZFUlNfTUlOX0tCPSc2NCc7IFZJQ1RPUllfQ0FSRF9CVUZGRVJTX01CPScxNTM2JzsgVklDVE9SWV9DT01QT1NFPScxJzsgVklDVE9SWV9WSUVXX0JZVEVTPScwJwogICAgICAgICAgICBWSUNUT1JZX0VBUkxZX1RBQkxFUz0nMTYnOyBWSUNUT1JZX1NVQk1JVF9GUkFNRVM9JzInOyBWSUNUT1JZX1BJUEVMSU5FX0JPT0s9JzEnOyBWSUNUT1JZX0ZJTExfRk9SV0FSRD0nMSc7IFZJQ1RPUllfQ0FSRF9TVEVQU19MRUFSTj0nMCc7IFZJQ1RPUllfUExBQ0VEX09SREVSPScxJzsgVklDVE9SWV9QT1JUX0RFU0NSSVBUT1JTPScxJzsgVklDVE9SWV9QT1JUX0dVQVJEPScxJzsgVklDVE9SWV9QT1JUX0pPVVJOQUw9JzEnOyBWSUNUT1JZX0JBS0VfU09VUkNFUz0nMSc7IFZJQ1RPUllfU0tJUF9XQ19CQUNLPScxJzsgVklDVE9SWV9BTUJJRU5UX1NQRUNVTEFSPScwLjUnIH0KICAgIHN3aXRjaCAoJG8uVXBzY2FsaW5nKSB7CiAgICAgICAgJ3Byb3ByaWEnIHsgJHouVklDVE9SWV9PV05fVVBTQ0FMRVIgPSAnMSc7ICR6LlZJQ1RPUllfUkVOREVSX1NDQUxFID0gJzAuNjY2NycgfSAgICMgejMyIC8gZCogLVNlbURsc3MKICAgICAgICAnY2hlaWEnICAgeyAkei5WSUNUT1JZX09XTl9VUFNDQUxFUiA9ICcxJyB9ICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIyB6MzIgLVJlc29sdWNhb0NoZWlhCiAgICAgICAgZGVmYXVsdCAgIHsgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICMgZCogLU1vZG8gPHg+IFstR2VyYXJRdWFkcm9zXQogICAgICAgICAgICAkei5WSUNUT1JZX1NUUkVBTUxJTkVfRElSID0gJEwuU3RyZWFtbGluZTsgJHouVklDVE9SWV9ETFNTID0gJG8uVXBzY2FsaW5nCiAgICAgICAgICAgIGlmICgkby5GRyAtZXEgJzEnKSB7CiAgICAgICAgICAgICAgICAkei5WSUNUT1JZX0ZSQU1FR0VOID0gJzEnCiAgICAgICAgICAgICAgICBpZiAoVGVzdC1FeGVGc3IpIHsgJHouVklDVE9SWV9GU1JfRlJBTUVHRU4gPSAnMSc7ICR6LlZJQ1RPUllfRklERUxJVFlGWF9ESVIgPSAkTC5GaWRlbGl0eUZYIH0KICAgICAgICAgICAgICAgIGlmICgkby5GR0RlYnVnIC1lcSAnMCcpIHsgJHouVklDVE9SWV9GR19ERUJVRyA9ICcwJyB9ICAgIyBsaWdhZG8gc296aW5obyBuYXMgYnVpbGRzIGRpYWcKICAgICAgICAgICAgfQogICAgICAgIH0KICAgIH0KICAgIGlmICgkby5SVCAtZXEgJzEnKSAgIHsgJHouVklDVE9SWV9TS0lQX1BJUEVMSU5FUyA9ICdub25lJyB9ICAgIyBzZW0gbyBjb3J0ZSBkb3Mgc2hhZGVycyBkZSByYXkgdHJhY2luZwogICAgaWYgKCRvLkNoYW8gLWVxICcxJykgeyAkei5WSUNUT1JZX1JFTUFQX1NZTkMgPSAnMCcgfSAgICAgICAgICAjIGQqIC1TZW1SZW1hcFN5bmMKICAgIGlmICgkby5NbmsgLWVxICcxJykgIHsgJHouVklDVE9SWV9NTktfQklORElOR1MgPSAkTC5NbmtJbmkgfSAgICMgam9nYXItbW5rOiB0ZWNsYXMgZG8gYXJxdWl2bzsgY3Vyc29yIHByZXNvLCBBbHQtVGFiIHNvbHRhCiAgICBpZiAoJEwuRXhlVW5pY28pIHsgJGV4ZSA9ICRMLkV4ZVVuaWNvOyAkbmIgPSAkTC5Ob21lVW5pY28gfQogICAgZWxzZWlmICgkby5CdWlsZCAtZXEgJ2Rsc3MnKSB7ICRleGUgPSAkc2NyaXB0OkRsc3MuRXhlOyAkbmIgPSAkc2NyaXB0OkRsc3MuTm9tZSB9CiAgICBlbHNlIHsgJGV4ZSA9ICRMLkV4ZUpvZ2F2ZWw7ICRuYiA9ICRMLk5vbWVKb2dhdmVsIH0KICAgIFtwc2N1c3RvbW9iamVjdF1AewogICAgICAgIEV4ZSA9ICRleGU7IEJ1aWxkID0gJG5iCiAgICAgICAgQ29uc29sZSA9ICQoaWYgKCRvLkNvbnNvbGUgLWVxICdYJykgeyAnc2VyaWVzLXgnIH0gZWxzZSB7ICdzZXJpZXMtcycgfSk7IENvbVNvbSA9ICgkby5Tb20gLWVxICcxJyk7IEV4dHJhID0gJHoKICAgIH0KfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IHByZXBhcmFyIG8gam9nbyAoUEMgbG9jYWw7IG5vIGtpdCBzZXLDoSBvIC1QcmVwYXJhckpvZ28gZG8gd29ya2VyKQojIDEpICJ2aWN0b3J5IHNoYWRlcnMgPGpvZ28+IjogdHJhZHV6IHRvZG9zIG9zIHNoYWRlcnMgcGFyYSBvIGNhY2hlICh1bnMgMiBtaW47IHVtYSB2ZXogcG9yIHZlcnPDo28gZG8gdHJhZHV0b3IpLgojIDIpICJ2aWN0b3J5IHdhcm0gLS11c2VkIjogY3JpYSBvcyBwaXBlbGluZXMgcXVlIHBhcnRpZGFzIGFudGVyaW9yZXMgdXNhcmFtIOKAlCBzw7MgcXVhbmRvIG8gY2FjaGUgdGVtIGhpc3TDs3JpY28KIyAgICAocGlwZWxpbmVzXGtub3duLXBpcGVsaW5lcy5iaW4pLiBOYWRhIGRlIGxpc3RhIGRpc3RyaWJ1w61kYTogcHLDqS1wb3B1bGFyIGEgcGFydGlyIGRlIGxpc3RhIHBpb3JvdSBvIHBpb3IgcXVhZHJvLgojIFBhdXNhciA9IGVuY2VycmFyIG8gcHJvY2Vzc28gKGUgb3MgZmlsaG9zKTsgY29udGludWFyID0gcm9kYXIgZGUgbm92bzogbyBjYWNoZSBlIG8gd2FybS1kb25lLnR4dCBwdWxhbSBvIHF1ZSBqw6EgZm9pIGZlaXRvLgojIEEgbWFyY2EgInByZXBhcmFkbyIgw6kgcG9yIFNIQS0yNTYgZG8gZXhlLCBlbSBwcmVwYXJhZG8uanNvbiBhbyBsYWRvIGRvIGxhdW5jaGVyOiBleGUgbm92byA9PiBwcmVwYXJhciBkZSBub3ZvLgokQXJxUHJlcGFyYWRvID0gSm9pbi1QYXRoICRQYXN0YSAncHJlcGFyYWRvLmpzb24nCmZ1bmN0aW9uIEdldC1TaGFFeGUoW3N0cmluZ10kZXhlKSB7CiAgICBpZiAoLW5vdCAkZXhlIC1vciAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoICRleGUpKSB7IHJldHVybiAnJyB9CiAgICAkaSA9IEdldC1JdGVtIC1MaXRlcmFsUGF0aCAkZXhlOyAkayA9ICIkZXhlfCQoJGkuTGVuZ3RoKXwkKCRpLkxhc3RXcml0ZVRpbWVVdGMuVGlja3MpIgogICAgaWYgKC1ub3QgJHNjcmlwdDpTaGFDYWNoZSkgeyAkc2NyaXB0OlNoYUNhY2hlID0gQHt9IH0KICAgIGlmICgtbm90ICRzY3JpcHQ6U2hhQ2FjaGUuQ29udGFpbnNLZXkoJGspKSB7ICRzY3JpcHQ6U2hhQ2FjaGVbJGtdID0gKEdldC1GaWxlSGFzaCAtTGl0ZXJhbFBhdGggJGV4ZSAtQWxnb3JpdGhtIFNIQTI1NikuSGFzaC5Ub0xvd2VyKCkgfQogICAgJHNjcmlwdDpTaGFDYWNoZVska10KfQpmdW5jdGlvbiBSZWFkLVByZXBhcmFkbyB7CiAgICB0cnkgeyBpZiAoVGVzdC1QYXRoIC1MaXRlcmFsUGF0aCAkQXJxUHJlcGFyYWRvKSB7ICRwID0gR2V0LUNvbnRlbnQgLUxpdGVyYWxQYXRoICRBcnFQcmVwYXJhZG8gLVJhdyAtRW5jb2RpbmcgVVRGOCB8IENvbnZlcnRGcm9tLUpzb247IHJldHVybiBbcHNjdXN0b21vYmplY3RdQHsgZmVpdG9zID0gQCgkcC5mZWl0b3MgfCBXaGVyZS1PYmplY3QgeyAkXyB9KTsgcmVjdXNhZG8gPSBAKCRwLnJlY3VzYWRvIHwgV2hlcmUtT2JqZWN0IHsgJF8gfSkgfSB9IH0gY2F0Y2gge30KICAgIFtwc2N1c3RvbW9iamVjdF1AeyBmZWl0b3MgPSBAKCk7IHJlY3VzYWRvID0gQCgpIH0KfQpmdW5jdGlvbiBTYXZlLVByZXBhcmFkbygkcCkgeyB0cnkgeyAoW3BzY3VzdG9tb2JqZWN0XUB7IGZlaXRvcyA9IEAoJHAuZmVpdG9zKTsgcmVjdXNhZG8gPSBAKCRwLnJlY3VzYWRvKSB9IHwgQ29udmVydFRvLUpzb24gLURlcHRoIDUpIHwgU2V0LUNvbnRlbnQgLUxpdGVyYWxQYXRoICRBcnFQcmVwYXJhZG8gLUVuY29kaW5nIFVURjggfSBjYXRjaCB7fSB9CiMgRXN0YWRvIGRvIHByZXBhcm8gcGFyYSB1bSBleGU6IEZlaXRvIChyZWdpc3RybykgfCBNdWRvdSAoYSBtZXNtYSB2ZXJzw6NvIGRlIG5vbWUgasOhIGZvaSBwcmVwYXJhZGEgY29tIG91dHJvIGV4ZSkgfCBIaXN0b3JpY28uCmZ1bmN0aW9uIEdldC1QcmVwYXJvKFtzdHJpbmddJGV4ZSwgW3N0cmluZ10kbm9tZSkgewogICAgJGUgPSBbb3JkZXJlZF1AeyBFeGUgPSAkZXhlOyBOb21lID0gJG5vbWU7IFNoYSA9ICcnOyBGZWl0byA9ICRudWxsOyBNdWRvdSA9ICRmYWxzZTsgSGlzdG9yaWNvID0gJGZhbHNlOyBUb3RhbFNoYWRlcnMgPSAyNTgwMDsgUG9kZSA9ICR0cnVlOyBQb3JxdWUgPSAnJzsgUmVjdXNhZG8gPSAkZmFsc2UgfQogICAgaWYgKCRMLlRpcG8gLW5lICdsb2NhbCcpIHsgJGUuUG9kZSA9ICRmYWxzZTsgJGUuUG9ycXVlID0gJ25vIGtpdCwgcXVlbSBwcmVwYXJhIMOpIG8gcHLDs3ByaW8ga2l0JzsgcmV0dXJuIFtwc2N1c3RvbW9iamVjdF0kZSB9CiAgICAkZS5TaGEgPSBHZXQtU2hhRXhlICRleGUKICAgIGlmICgtbm90ICRlLlNoYSkgeyAkZS5Qb2RlID0gJGZhbHNlOyAkZS5Qb3JxdWUgPSAibsOjbyBhY2hlaSBvIGpvZ28gZW0gJGV4ZSIgfQogICAgZWxzZWlmICgtbm90ICRMLkdhbWVEaXIgLW9yIC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJEwuR2FtZURpcikpIHsgJGUuUG9kZSA9ICRmYWxzZTsgJGUuUG9ycXVlID0gJ2ZhbHRhIGEgcGFzdGEgZG8gam9nbyAoR2FtZURpciBubyBsYXVuY2hlci5sb2NhbC5qc29uKScgfQogICAgJHAgPSBSZWFkLVByZXBhcmFkbwogICAgJGUuRmVpdG8gPSAkcC5mZWl0b3MgfCBXaGVyZS1PYmplY3QgeyAkXy5zaGEgLWVxICRlLlNoYSAtYW5kICRfLmNhY2hlIC1lcSAkTC5DYWNoZURpciB9IHwgU2VsZWN0LU9iamVjdCAtTGFzdCAxCiAgICAkZS5NdWRvdSA9ICgtbm90ICRlLkZlaXRvKSAtYW5kIFtib29sXSgkcC5mZWl0b3MgfCBXaGVyZS1PYmplY3QgeyAkXy5ub21lIC1lcSAkbm9tZSAtYW5kICRfLmNhY2hlIC1lcSAkTC5DYWNoZURpciB9KQogICAgJHQgPSAkcC5mZWl0b3MgfCBXaGVyZS1PYmplY3QgeyBbaW50XSRfLnNoYWRlcnMgLWd0IDAgfSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMTsgaWYgKCR0KSB7ICRlLlRvdGFsU2hhZGVycyA9IFtpbnRdJHQuc2hhZGVycyB9CiAgICAkZS5IaXN0b3JpY28gPSBUZXN0LVBhdGggLUxpdGVyYWxQYXRoIChKb2luLVBhdGggJEwuQ2FjaGVEaXIgJ3BpcGVsaW5lc1xrbm93bi1waXBlbGluZXMuYmluJykKICAgICRlLlJlY3VzYWRvID0gJGUuU2hhIC1hbmQgKEAoJHAucmVjdXNhZG8pIC1jb250YWlucyAkZS5TaGEpCiAgICBbcHNjdXN0b21vYmplY3RdJGUKfQpmdW5jdGlvbiBHZXQtVGV4dG9QcmVwYXJvKCRlKSB7CiAgICBpZiAoLW5vdCAkZS5Qb2RlKSB7IHJldHVybiAiUHJlcGFyYXIgbyBqb2dvOiBpbmRpc3BvbsOtdmVsICgkKCRlLlBvcnF1ZSkpLiIgfQogICAgaWYgKCRlLkZlaXRvKSB7IHJldHVybiAiSm9nbyBwcmVwYXJhZG8gcGFyYSBlc3RhIHZlcnPDo28gKCQoJGUuTm9tZSkpIGVtICQoKFtkYXRldGltZV0kZS5GZWl0by5xdWFuZG8pLlRvU3RyaW5nKCdkZC9NTSBISDptbScpKS4iIH0KICAgIGlmICgkZS5NdWRvdSkgeyByZXR1cm4gIkEgdmVyc8OjbyBkbyBqb2dvICgkKCRlLk5vbWUpKSBtdWRvdSBkZXNkZSBhIMO6bHRpbWEgcHJlcGFyYcOnw6NvOiBwcmVwYXJlIGRlIG5vdm8gcGFyYSBldml0YXIgdHJhdmFkYXMuIiB9CiAgICAiSm9nbyBuw6NvIHByZXBhcmFkbyAoJCgkZS5Ob21lKSk6IGEgcHJpbWVpcmEgcGFydGlkYSBwb2RlIHRyYXZhciBlbnF1YW50byBjb21waWxhLiBQcmVwYXJlIGFudGVzICh1bnMgbWludXRvcykuIgp9CmZ1bmN0aW9uIEFkZC1QcmVwYXJhZG8oJGUsICRyZXMpIHsKICAgICRwID0gUmVhZC1QcmVwYXJhZG8KICAgICRwLmZlaXRvcyA9IEAoJHAuZmVpdG9zIHwgV2hlcmUtT2JqZWN0IHsgLW5vdCAoJF8uc2hhIC1lcSAkZS5TaGEgLWFuZCAkXy5jYWNoZSAtZXEgJEwuQ2FjaGVEaXIpIH0pCiAgICAkcC5mZWl0b3MgKz0gW3BzY3VzdG9tb2JqZWN0XUB7IHNoYSA9ICRlLlNoYTsgZXhlID0gJGUuRXhlOyBub21lID0gJGUuTm9tZTsgY2FjaGUgPSAkTC5DYWNoZURpcjsgcXVhbmRvID0gKEdldC1EYXRlIC1Gb3JtYXQgcykKICAgICAgICBzaGFkZXJzID0gW2ludF0kcmVzLnNoYWRlcnMuRmVpdG9zOyBzaGFkZXJzX3MgPSBbaW50XSRyZXMuc2hhZGVycy5TZWc7IHdhcm0gPSAkKGlmICgkcmVzLndhcm0pIHsgW2ludF0kcmVzLndhcm0uRmVpdG9zIH0gZWxzZSB7IDAgfSk7IHdhcm1fcyA9ICQoaWYgKCRyZXMud2FybSkgeyBbaW50XSRyZXMud2FybS5TZWcgfSBlbHNlIHsgMCB9KSB9CiAgICAkcC5mZWl0b3MgPSBAKCRwLmZlaXRvcyB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMzApOyBTYXZlLVByZXBhcmFkbyAkcAp9CmZ1bmN0aW9uIEFkZC1SZWN1c2FkbygkZSkgeyBpZiAoLW5vdCAkZS5TaGEpIHsgcmV0dXJuIH07ICRwID0gUmVhZC1QcmVwYXJhZG87IGlmIChAKCRwLnJlY3VzYWRvKSAtbm90Y29udGFpbnMgJGUuU2hhKSB7ICRwLnJlY3VzYWRvID0gQChAKCRwLnJlY3VzYWRvKSArICRlLlNoYSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMzApOyBTYXZlLVByZXBhcmFkbyAkcCB9IH0KZnVuY3Rpb24gR2V0LVBsYW5vUHJlcGFybygkZSkgeyBpZiAoJGUuSGlzdG9yaWNvKSB7IEAoJ3NoYWRlcnMnLCAnd2FybScpIH0gZWxzZSB7IEAoJ3NoYWRlcnMnKSB9IH0KZnVuY3Rpb24gR2V0LUFyZ3NFdGFwYShbc3RyaW5nXSRldGFwYSkgewogICAgaWYgKCRldGFwYSAtZXEgJ3NoYWRlcnMnKSB7IHJldHVybiBAKCdzaGFkZXJzJywgImAiJCgkTC5HYW1lRGlyKWAiIikgfQogICAgJGEgPSBAKCd3YXJtJywgJy0tdXNlZCcpOyBpZiAoJExpbWl0ZVdhcm0gLWd0IDApIHsgJGEgKz0gQCgnLS1saW1pdCcsICIkTGltaXRlV2FybSIpIH07ICRhCn0KIyBBbWJpZW50ZSBsaW1wbzogc8OzIFZJQ1RPUllfQ0FDSEVfRElSIGUgVklDVE9SWV9HQU1FX0RJUiwgbmFkYSBoZXJkYWRvLiBQcmlvcmlkYWRlIGFiYWl4byBkbyBub3JtYWwgKG9zIGZpbGhvcyBoZXJkYW0pLgpmdW5jdGlvbiBTdGFydC1FdGFwYSgkZSwgW3N0cmluZ10kZXRhcGEpIHsKICAgICRiYXNlID0gSm9pbi1QYXRoICRlbnY6VEVNUCAibGF1bmNoZXItcHJlcGFyby0kZXRhcGEiOyBSZW1vdmUtSXRlbSAiJGJhc2Uub3V0IiwgIiRiYXNlLmVyciIgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUKICAgIEdldC1DaGlsZEl0ZW0gZW52OlZJQ1RPUllfKiAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSB8IEZvckVhY2gtT2JqZWN0IHsgUmVtb3ZlLUl0ZW0gImVudjokKCRfLk5hbWUpIiB9CiAgICAkZW52OlZJQ1RPUllfQ0FDSEVfRElSID0gJEwuQ2FjaGVEaXI7ICRlbnY6VklDVE9SWV9HQU1FX0RJUiA9ICRMLkdhbWVEaXIKICAgIHRyeSB7ICRwID0gU3RhcnQtUHJvY2VzcyAtRmlsZVBhdGggJGUuRXhlIC1Bcmd1bWVudExpc3QgKEdldC1BcmdzRXRhcGEgJGV0YXBhKSAtV29ya2luZ0RpcmVjdG9yeSAoU3BsaXQtUGF0aCAkZS5FeGUgLVBhcmVudCkgLVdpbmRvd1N0eWxlIEhpZGRlbiAtUmVkaXJlY3RTdGFuZGFyZE91dHB1dCAiJGJhc2Uub3V0IiAtUmVkaXJlY3RTdGFuZGFyZEVycm9yICIkYmFzZS5lcnIiIC1QYXNzVGhydSAtRXJyb3JBY3Rpb24gU3RvcCB9CiAgICBmaW5hbGx5IHsgUmVtb3ZlLUl0ZW0gZW52OlZJQ1RPUllfQ0FDSEVfRElSLCBlbnY6VklDVE9SWV9HQU1FX0RJUiAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSB9CiAgICB0cnkgeyBbdm9pZF0kcC5IYW5kbGUgfSBjYXRjaCB7fQogICAgdHJ5IHsgJHAuUHJpb3JpdHlDbGFzcyA9ICdCZWxvd05vcm1hbCcgfSBjYXRjaCB7fQogICAgW3BzY3VzdG9tb2JqZWN0XUB7IEV0YXBhID0gJGV0YXBhOyBQcm9jID0gJHA7IE91dCA9ICIkYmFzZS5vdXQiOyBFcnIgPSAiJGJhc2UuZXJyIjsgSW5pY2lvID0gKEdldC1EYXRlKSB9Cn0KZnVuY3Rpb24gUmVhZC1FdGFwYSgkaiwgJGUpIHsKICAgICR0eHQgPSAnJwogICAgZm9yZWFjaCAoJGYgaW4gJGouT3V0LCAkai5FcnIpIHsgdHJ5IHsgJGZzID0gW0lPLkZpbGVdOjpPcGVuKCRmLCAnT3BlbicsICdSZWFkJywgJ1JlYWRXcml0ZScpOyB0cnkgeyAkdHh0ICs9IChOZXctT2JqZWN0IElPLlN0cmVhbVJlYWRlcigkZnMpKS5SZWFkVG9FbmQoKSArICJgbiIgfSBmaW5hbGx5IHsgJGZzLkRpc3Bvc2UoKSB9IH0gY2F0Y2gge30gfQogICAgJHIgPSBbb3JkZXJlZF1AeyBFdGFwYSA9ICRqLkV0YXBhOyBGZWl0b3MgPSAwOyBUb3RhbCA9IDA7IFNlZyA9IFtpbnRdKChHZXQtRGF0ZSkgLSAkai5JbmljaW8pLlRvdGFsU2Vjb25kczsgRmltID0gJGouUHJvYy5IYXNFeGl0ZWQ7IENvZGlnbyA9ICRudWxsOyBSZXN1bW8gPSAnJzsgTmFkYSA9ICRmYWxzZTsgVWx0aW1hID0gJycgfQogICAgaWYgKCRqLkV0YXBhIC1lcSAnc2hhZGVycycpIHsKICAgICAgICAkci5Ub3RhbCA9ICRlLlRvdGFsU2hhZGVycwogICAgICAgICRtID0gW3JlZ2V4XTo6TWF0Y2hlcygkdHh0LCAnKFxkKykgc2hhZGVycyBpbiB0aGUgY2FjaGUoLCAoXGQrKSBkbyBub3QgdHJhbnNsYXRlKT8sIChcZCspIHMnKQogICAgICAgIGlmICgkbS5Db3VudCkgeyAkdSA9ICRtWyRtLkNvdW50IC0gMV07ICRyLkZlaXRvcyA9IFtpbnRdJHUuR3JvdXBzWzFdLlZhbHVlCiAgICAgICAgICAgIGlmICgkdS5Hcm91cHNbMl0uU3VjY2VzcykgeyAkci5Ub3RhbCA9ICRyLkZlaXRvczsgJHIuUmVzdW1vID0gIiQoJHIuRmVpdG9zKSBzaGFkZXJzIG5vIGNhY2hlICgkKCR1Lkdyb3Vwc1szXS5WYWx1ZSkgbsOjbyB0cmFkdXplbSksICQoJHUuR3JvdXBzWzRdLlZhbHVlKSBzIiB9IH0KICAgICAgICBpZiAoJHIuRmVpdG9zIC1ndCAkci5Ub3RhbCkgeyAkci5Ub3RhbCA9ICRyLkZlaXRvcyB9CiAgICB9IGVsc2UgewogICAgICAgICRtID0gW3JlZ2V4XTo6TWF0Y2goJHR4dCwgJyhcZCspIHRvIG1ha2UnKTsgaWYgKCRtLlN1Y2Nlc3MpIHsgJHIuVG90YWwgPSBbaW50XSRtLkdyb3Vwc1sxXS5WYWx1ZTsgaWYgKCRyLlRvdGFsIC1lcSAwKSB7ICRyLk5hZGEgPSAkdHJ1ZTsgJHIuUmVzdW1vID0gJ25hZGEgYSBhcXVlY2VyJyB9IH0KICAgICAgICAkbSA9IFtyZWdleF06Ok1hdGNoZXMoJHR4dCwgJyhcZCspIG9mIChcZCspLCAoXGQrKSBzJyk7IGlmICgkbS5Db3VudCkgeyAkdSA9ICRtWyRtLkNvdW50IC0gMV07ICRyLkZlaXRvcyA9IFtpbnRdJHUuR3JvdXBzWzFdLlZhbHVlOyAkci5Ub3RhbCA9IFtpbnRdJHUuR3JvdXBzWzJdLlZhbHVlIH0KICAgICAgICAkbSA9IFtyZWdleF06Ok1hdGNoKCR0eHQsICcoXGQrKSBtYWRlIGluIChcZCspIHMnKTsgaWYgKCRtLlN1Y2Nlc3MpIHsgJHIuRmVpdG9zID0gW2ludF0kbS5Hcm91cHNbMV0uVmFsdWU7ICRyLlJlc3VtbyA9ICIkKCRtLkdyb3Vwc1sxXS5WYWx1ZSkgcGlwZWxpbmVzIGNyaWFkb3MgZW0gJCgkbS5Hcm91cHNbMl0uVmFsdWUpIHMiIH0KICAgIH0KICAgIGlmICgkci5GaW0pIHsgJHIuQ29kaWdvID0gJGouUHJvYy5FeGl0Q29kZSB9CiAgICAkci5VbHRpbWEgPSBAKCR0eHQgLXNwbGl0ICJgcj9gbiIgfCBXaGVyZS1PYmplY3QgeyAkXy5UcmltKCkgLWFuZCAkXyAtbm90bWF0Y2ggJ15ccyooXCt8Tm8gfEF0ICknIH0pIHwgU2VsZWN0LU9iamVjdCAtTGFzdCAxCiAgICBbcHNjdXN0b21vYmplY3RdJHIKfQpmdW5jdGlvbiBUZXN0LUV0YXBhT2soJHIpIHsgW2Jvb2xdKCRyLkZpbSAtYW5kICgkci5SZXN1bW8gLW9yICRyLk5hZGEpIC1hbmQgKCRyLkNvZGlnbyAtZXEgMCAtb3IgJG51bGwgLWVxICRyLkNvZGlnbykpIH0KZnVuY3Rpb24gU3RvcC1FdGFwYSgkaikgeyBpZiAoJGogLWFuZCAkai5Qcm9jIC1hbmQgLW5vdCAkai5Qcm9jLkhhc0V4aXRlZCkgeyAmIHRhc2traWxsLmV4ZSAvUElEICRqLlByb2MuSWQgL1QgL0YgMj4mMSB8IE91dC1OdWxsIH0gfQpmdW5jdGlvbiBGb3JtYXQtRXRhKCRyKSB7CiAgICBpZiAoJHIuRmVpdG9zIC1sZSAwIC1vciAkci5Ub3RhbCAtbGUgMCAtb3IgJHIuRmVpdG9zIC1nZSAkci5Ub3RhbCkgeyByZXR1cm4gJycgfQogICAgJHMgPSBbaW50XSgkci5TZWcgLyAkci5GZWl0b3MgKiAoJHIuVG90YWwgLSAkci5GZWl0b3MpKTsgaWYgKCRzIC1sdCA2MCkgeyAiZmFsdGEgfiRzIHMiIH0gZWxzZSB7ICJmYWx0YSB+JChbbWF0aF06OkNlaWxpbmcoJHMgLyA2MCkpIG1pbiIgfQp9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gcGVyZmlsIHN1Z2VyaWRvIChzw7Mgc3VnZXN0w6NvOyBudW5jYSB0cm9jYSBzb3ppbmhvKQpmdW5jdGlvbiBHZXQtTWVtb3JpYXMgewogICAgJHJhbSA9IDA7IHRyeSB7ICRyYW0gPSBbbWF0aF06OlJvdW5kKChHZXQtQ2ltSW5zdGFuY2UgV2luMzJfQ29tcHV0ZXJTeXN0ZW0gLUVycm9yQWN0aW9uIFN0b3ApLlRvdGFsUGh5c2ljYWxNZW1vcnkgLyAxR0IsIDEpIH0gY2F0Y2gge30KICAgICR2cmFtID0gMAogICAgR2V0LUNoaWxkSXRlbSAnSEtMTTpcU1lTVEVNXEN1cnJlbnRDb250cm9sU2V0XENvbnRyb2xcQ2xhc3NcezRkMzZlOTY4LWUzMjUtMTFjZS1iZmMxLTA4MDAyYmUxMDMxOH0nIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlIHwgRm9yRWFjaC1PYmplY3QgewogICAgICAgICR2ID0gKEdldC1JdGVtUHJvcGVydHkgLUxpdGVyYWxQYXRoICRfLlBTUGF0aCAtTmFtZSAnSGFyZHdhcmVJbmZvcm1hdGlvbi5xd01lbW9yeVNpemUnIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlKS4nSGFyZHdhcmVJbmZvcm1hdGlvbi5xd01lbW9yeVNpemUnCiAgICAgICAgaWYgKCR2IC1pcyBbYnl0ZVtdXSkgeyAkYiA9IE5ldy1PYmplY3QgYnl0ZVtdIDg7IFtBcnJheV06OkNvcHkoJHYsICRiLCBbTWF0aF06Ok1pbig4LCAkdi5MZW5ndGgpKTsgJHYgPSBbQml0Q29udmVydGVyXTo6VG9VSW50NjQoJGIsIDApIH0KICAgICAgICBpZiAoJHYpIHsgJGcgPSBbbWF0aF06OlJvdW5kKFtkb3VibGVdJHYgLyAxR0IsIDEpOyBpZiAoJGcgLWd0ICR2cmFtKSB7ICR2cmFtID0gJGcgfSB9IH0KICAgIFtwc2N1c3RvbW9iamVjdF1AeyBSYW1HQiA9ICRyYW07IFZyYW1HQiA9ICR2cmFtIH0KfQpmdW5jdGlvbiBHZXQtVGV4dG9QZXJmaWwgewogICAgaWYgKC1ub3QgJHNjcmlwdDpNZW0pIHsgJHNjcmlwdDpNZW0gPSBHZXQtTWVtb3JpYXMgfQogICAgJG0gPSAkc2NyaXB0Ok1lbTsgJHRlbSA9ICIkKFttYXRoXTo6Um91bmQoJG0uVnJhbUdCKSkgR0IgZGUgdsOtZGVvLCAkKFttYXRoXTo6Um91bmQoJG0uUmFtR0IpKSBHQiBkZSBSQU0iCiAgICBpZiAoJG0uVnJhbUdCIC1nZSAxMS41IC1hbmQgJG0uUmFtR0IgLWdlIDMwKSB7IHJldHVybiAiU3VnZXJpZG86IFNlcmllcyBTLiBYIHBvc3PDrXZlbCBhcXVpICgkdGVtKSwgbWFzIGhvamUgYmVtIG1haXMgbGVudG8uIiB9CiAgICAiU3VnZXJpZG86IFNlcmllcyBTLiBPIFggcGVkZSAxMiBHQiBkZSB2w61kZW8gZSAzMiBHQiBkZSBSQU0gKGFxdWk6ICR0ZW0pLiIKfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IHRleHRvcwokVHh0UmVkZU1wID0gJ0VzdGUgw6kgbyDDum5pY28gbW9kbyBxdWUgdXNhIGEgcmVkZTogZW5xdWFudG8gbyBqb2dvIGVzdGl2ZXIgYWJlcnRvLCBvIHNldSBub21lIGUgYSBwb3Npw6fDo28vdmVsb2NpZGFkZSBkbyBzZXUgcGVyc29uYWdlbSAoMTAgdmV6ZXMgcG9yIHNlZ3VuZG8pIHbDo28gcGFyYSBvIHNlcnZpZG9yIGRvIG11bHRpcGxheWVyIGRvIHByb2pldG8sIHF1ZSBzw7MgcmVwYXNzYSBhb3Mgb3V0cm9zIGpvZ2Fkb3Jlcy4gRW0gSm9nYXIgZSBuYSBmaWxhIGRlIHRlc3RlcyBvIGpvZ28gcm9kYSBzZW0gcmVkZS4nCiRUeHRLaXRTZXJ2aWRvciA9ICdPIGtpdCwgZW0gcXVhbHF1ZXIgbW9kbywgZmFsYSBjb20gbyBzZXJ2aWRvciBkZSB0ZXN0ZXMgZG8gcHJvamV0bzogcGVnYSBhIHZlcnPDo28gYSB1c2FyIGUsIHF1YW5kbyBvIGpvZ28gZmVjaGEsIG1hbmRhIG8gcmVnaXN0cm8gZGEgc2Vzc8OjbyAoc2VtIGFycXVpdm9zIHNldXMpLicKJFR4dEZpbGFBcG9pbyA9ICdFbXByZXN0YSBlc3RlIFBDIHBhcmEgcm9kYXIgbWVkacOnw7VlcyBkbyBwcm9qZXRvIGVucXVhbnRvIHZvY8OqIG7Do28gam9nYS4nCiRUeHRBanVkYSA9ICdOYSBmaWxhLCBlc3RlIFBDIHBlZ2EgbWVkacOnw7VlcyBkbyBwcm9qZXRvIChvIG1lc21vIHF1ZSBvIGluaWNpYXIuY21kIGRvIGtpdCk6IGFicmUgbyBqb2dvIHNvemluaG8gbnVtYSBjZW5hIGZpeGEsIG1lZGUgcG9yIHVucyA1IG1pbnV0b3MgZSBmZWNoYSwgc2VtIHNvbS4gRW5xdWFudG8gbWVkZSwgbyBQQyBmaWNhIG9jdXBhZG87IHNlIHZvY8OqIGFicmlyIG8gam9nbywgZWxlIGVzcGVyYSBhIG1lZGnDp8OjbyBhY2FiYXIgKGF0w6kgdW5zIDYgbWludXRvcykgZSBhcyBtZWRpw6fDtWVzIGZpY2FtIGVtIHBhdXNhIGVucXVhbnRvIHZvY8OqIGpvZ2EuJwokVHh0QWp1ZGFFbnZpbyA9ICdPIHF1ZSDDqSBlbnZpYWRvLCBwb3IgbWVkacOnw6NvOiBuw7ptZXJvcyBkZSBkZXNlbXBlbmhvIChtcyBwb3IgcXVhZHJvLCB0ZW1wbyBkZSBHUFUpLCBhcyDDumx0aW1hcyBsaW5oYXMgZG8gbG9nLCB0csOqcyBwcmludHMgc8OzIGRhIGphbmVsYSBkbyBqb2dvLCBhIGNvbmZpZ3VyYcOnw6NvIGRvIHRlc3RlIGUgYSBmaWNoYSBkYSBtw6FxdWluYSAocGxhY2EsIG1lbcOzcmlhIGRlIHbDrWRlbywgZHJpdmVyLCBwcm9jZXNzYWRvciwgUkFNLCB2ZXJzw6NvIGRvIFdpbmRvd3MsIHRpcG8gZGUgZGlzY28gZSByZXNvbHXDp8OjbykuIE7Do28gc2FpIG5lbmh1bSBhcnF1aXZvIHNldSBuZW0gZG8gam9nbywgbmVtIG8gbm9tZSBkZSB1c3XDoXJpbyBvdSBkbyBjb21wdXRhZG9yLicKCiMgVGVsYSBkZSBlbnRyYWRhIHNlbSBjb252aXRlIChraXQgMTg7IHRleHRvIGNvbWJpbmFkbyBjb20gbyBraXQsIGtpdC1tb2RvLWFiZXJ0by1wcm9wb3N0YS5tZCBpdGVtIDYpCiRUeHRBYmVydG9UaXR1bG8gPSAnQWp1ZGFyIGEgb3RpbWl6YXIgbyBHVEEgVkkgbm8gUEMnCiRUeHRBYmVydG8gPSAiRW5xdWFudG8gZXN0YSBvcMOnw6NvIGVzdGl2ZXIgbGlnYWRhLCBvIHNldSBQQyByb2RhIG1lZGnDp8O1ZXMgYXV0b23DoXRpY2FzIGRvIGpvZ28gZSBtYW5kYSBvcyBuw7ptZXJvcyBwYXJhIG8gbm9zc28gc2Vydmlkb3IuYHJgbmByYG4iICsKICAgICJPIHF1ZSDDqSBlbnZpYWRvOiBtb2RlbG8gZGEgcGxhY2EgZGUgdsOtZGVvLCBkbyBwcm9jZXNzYWRvciBlIHF1YW50aWRhZGUgZGUgbWVtw7NyaWE7IHZlcnPDo28gZG8gV2luZG93cyBlIGRvIGRyaXZlciBkZSB2w61kZW87IG9zIG7Dum1lcm9zIGRlIGRlc2VtcGVuaG8gZGUgY2FkYSBtZWRpw6fDo287IHRyw6pzIGltYWdlbnMgc8OzIGRhIGphbmVsYSBkbyBqb2dvLCByZWR1emlkYXMuYHJgbmByYG4iICsKICAgICJPIHF1ZSBuw6NvIMOpIGVudmlhZG86IHNldSBub21lLCBub21lIGRlIHVzdcOhcmlvIGRvIFdpbmRvd3MsIG5vbWUgZG8gY29tcHV0YWRvciwgc2V1cyBhcnF1aXZvcywgY2FtaW5ob3MgZGUgcGFzdGFzLiBPIHNldSBQQyDDqSBpZGVudGlmaWNhZG8gc8OzIHBvciB1bSBjw7NkaWdvIGFsZWF0w7NyaW8gY3JpYWRvIGFnb3JhLmByYG5gcmBuIiArCiAgICAiVm9jw6ogcG9kZSBzYWlyIGEgcXVhbHF1ZXIgbW9tZW50byBubyBib3TDo28gU2FpciBkYSBmaWxhOiBhIG1lZGnDp8OjbyBlbSBhbmRhbWVudG8gdGVybWluYSBlIG5hZGEgbWFpcyDDqSBlbnZpYWRvLiIKJEpvZ29FeGUgPSAnZ2FtZV9zY2FybGV0dF9tYXN0ZXIuZXhlJwojIEPDs2RpZ29zIGRlIHNhw61kYSBkZSAid29ya2VyLnBzMSAtQWdlbnRlIGFicmlyIiAoY29udHJhdG8gZG8ga2l0IDE4KS4KZnVuY3Rpb24gR2V0LVRleHRvQWJyaXIoW2ludF0kYykgewogICAgc3dpdGNoICgkYykgewogICAgICAgIDAgeyAnUHJvbnRvOiBvIGtpdCBsaWdvdSBlIGVzdMOhIHBlZGluZG8gbyBjw7NkaWdvIGRlc3RlIFBDIGFvIHNlcnZpZG9yLiBBY29tcGFuaGUgbyBlc3RhZG8gbmVzdGEgYWJhLicgfQogICAgICAgIDMgeyAiRmFsdGEgYSBwYXN0YSBkbyBqb2dvIChhIHF1ZSB0ZW0gbyAkSm9nb0V4ZSkuIENsaXF1ZSBlbSBFbnRyYXIgbmEgZmlsYSBkZSBub3ZvIGUgZXNjb2xoYSBhIHBhc3RhLiIgfQogICAgICAgICMgNCBlIDUgbsOjbyB2w6ptIGRvIGtpdCAxOCAoZmVjaGFkby9lc3BlcmEgY2hlZ2FtIHBlbG8gZXN0YWRvKTsgZmljYW0gcG9yIHNlZ3VyYW7Dp2EuCiAgICAgICAgNCB7ICdBcyBpbnNjcmnDp8O1ZXMgc2VtIGNvbnZpdGUgZXN0w6NvIGZlY2hhZGFzIGFnb3JhLiBUZW50ZSBtYWlzIHRhcmRlLCBvdSBlbnRyZSBjb20gdW0gY29udml0ZS4nIH0KICAgICAgICA1IHsgJ011aXRhIGdlbnRlIHBhcnRpY2lwYW5kbyBhZ29yYTogZXN0ZSBQQyBmaWNvdSBuYSBsaXN0YSBkZSBlc3BlcmEgZSBvIGtpdCB0ZW50YSBkZSBub3ZvIHNvemluaG8gYSBjYWRhIDMwIG1pbnV0b3MuJyB9CiAgICAgICAgZGVmYXVsdCB7ICJPIGtpdCBuw6NvIGNvbnNlZ3VpdSBpbnNjcmV2ZXIgZXN0ZSBQQyAoY8OzZGlnbyAkYykuIFRlbnRlIGRlIG5vdm8gbWFpcyB0YXJkZS4iIH0KICAgIH0KfQoKZnVuY3Rpb24gR2V0LVJlc3VtbygkcikgewogICAgJG8gPSAkci5PcGNvZXMKICAgIGlmICgkby5Nb2RvIC1lcSAnY29tcG9uZW50ZXMnKSB7CiAgICAgICAgJHBzID0gR2V0LUVzdGFkb1BhY290ZXMKICAgICAgICByZXR1cm4gKCgkUGFjb3Rlcy5WYWx1ZXMgfCBGb3JFYWNoLU9iamVjdCB7ICIkKCRfLkN1cnRvKTogJChHZXQtVGV4dG9QYWNvdGUgJF8gJHBzWyRfLklkXSkiIH0pIC1qb2luICJgcmBuIikgKwogICAgICAgICAgICAiYHJgblPDsyBiYWl4YSBxdWFuZG8gdm9jw6ogY2xpY2EgZW0gQmFpeGFyIGUgYWNlaXRhIGEgbGljZW7Dp2EgZG8gZmFicmljYW50ZS4iCiAgICB9CiAgICBpZiAoJG8uTW9kbyAtZXEgJ2FqdWRhcicpIHsKICAgICAgICAkZSA9IEdldC1Fc3RhZG9BanVkYQogICAgICAgIGlmICgtbm90ICRlLkRpc3Bvbml2ZWwpIHsgcmV0dXJuICJGaWxhIGRlIHRlc3RlcyBpbmRpc3BvbsOtdmVsOiAkKCRlLlBvcnF1ZSkuIiB9CiAgICAgICAgJHQgPSAkZS5UZXh0bwogICAgICAgIGlmICgkZS5BY2FvIC1lcSAnc2FpcicgLWFuZCAkZS5NZWRpbmRvKSB7ICR0ICs9ICJgcmBuTyBQQyBlc3TDoSBvY3VwYWRvIGNvbSBhIG1lZGnDp8Ojby4gU2FpciBkYSBmaWxhIGVzcGVyYSBlbGEgdGVybWluYXIgKGF0w6kgdW5zIDYgbWludXRvcykgZSBuw6NvIHBlcmRlIG5hZGEuIiB9CiAgICAgICAgaWYgKCRlLk5vdm8pIHsgJHQgKz0gImByYG5QcmltZWlyYSB2ZXo6IEVudHJhciBuYSBmaWxhIG1vc3RyYSBvIHF1ZSDDqSBlbnZpYWRvIGUgcGVyZ3VudGEgc2Ugdm9jw6ogcXVlciBwYXJ0aWNpcGFyIChzZW0gY29udml0ZSwgb3UgY29tIHVtIGNvbnZpdGUpLiIgfQogICAgICAgIGVsc2VpZiAoLW5vdCAkZS5Db25maWd1cmFkbykgeyAkdCArPSAiYHJgblByaW1laXJhIHZlejogYSBqYW5lbGEgZG8ga2l0IHZhaSBwZWRpciBhIHBhc3RhIGRvIGpvZ28sIGEgcGFzdGEgZGUgdHJhYmFsaG8gZSBvIGNvbnZpdGUuIiB9CiAgICAgICAgaWYgKCRlLkVycm8pIHsgJHQgKz0gImByYG7Dmmx0aW1vIGVycm86ICQoJGUuRXJybykiIH0KICAgICAgICByZXR1cm4gJHQKICAgIH0KICAgIGlmICgkTC5UaXBvIC1lcSAna2l0JykgewogICAgICAgICR0ID0gaWYgKCRvLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsgIk11bHRpcGxheWVyIGNvbW8gJyQoJG8uTm9tZSknIiB9IGVsc2UgeyAnSm9nYXInIH0KICAgICAgICAkdCArPSAnOiB2ZXJzw6NvIHBhcmEgam9nYXIgZGVmaW5pZGEgcG9yIHF1ZW0gb3JnYW5pemEgb3MgdGVzdGVzIChvIGtpdCBiYWl4YSBlIGNvbmZlcmUgc296aW5obykuJwogICAgICAgICR0ICs9ICJgcmBuU2UgdW1hIG1lZGnDp8OjbyBlc3RpdmVyIHJvZGFuZG8sIG8gam9nbyBhYnJlIHF1YW5kbyBlbGEgYWNhYmFyIChhdMOpIHVucyA2IG1pbnV0b3MpLiIKICAgICAgICByZXR1cm4gJHQKICAgIH0KICAgICRjID0gR2V0LUNoYW1hZGEgJG8KICAgICRpbWcgPSBzd2l0Y2ggKCRvLlVwc2NhbGluZykgeyAncHJvcHJpYScgeyAnZXNjYWxhIHByw7NwcmlhIDIvMycgfSAnY2hlaWEnIHsgJ3Jlc29sdcOnw6NvIGNoZWlhJyB9ICdxdWFsaXR5JyB7ICdETFNTIFF1YWxpZGFkZScgfSAnYmFsYW5jZWQnIHsgJ0RMU1MgRXF1aWxpYnJhZG8nIH0gJ3BlcmZvcm1hbmNlJyB7ICdETFNTIERlc2VtcGVuaG8nIH0gfQogICAgJHQgPSAiJChpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgeyJNVUxUSVBMQVlFUiBjb21vICckKCRvLk5vbWUpJyDCtyAifSlTZXJpZXMgJCgkby5Db25zb2xlKSDCtyAkaW1nIMK3IHJheSB0cmFjaW5nICQoaWYgKCRvLlJUIC1lcSAnMScpIHsnTElHQURPJ30gZWxzZSB7J2Rlc2xpZ2Fkbyd9KSDCtyBzb20gJChpZiAoJGMuQ29tU29tKSB7J2xpZ2Fkbyd9IGVsc2UgeydtdWRvJ30pIgogICAgaWYgKCRvLkZHIC1lcSAnMScpIHsgJHQgKz0gImByYG5HZXJhw6fDo28gZGUgcXVhZHJvcyAyeDogJCgkci5TdXBvcnRlLkZnVGlwbykkKGlmICgkby5GR0RlYnVnIC1lcSAnMScpIHsnIMK3IGZwcyByZWFsIMOXIGdlcmFkbyBubyB0w610dWxvJ30pIiB9CiAgICBpZiAoJG8uQ2hhbyAtZXEgJzEnKSB7ICR0ICs9ICcgwrcgQ0jDg08gQUxURVJOQVRJVk8gKGV4cGVyaW1lbnRhbDogcmlzY28gZGUgcGVyZGVyIGEgcGxhY2EgbmEgZW50cmFkYSBkbyBtdW5kbyknIH0KICAgIGlmICgkby5NbmsgLWVxICcxJykgeyAkdCArPSAnIMK3IG1vdXNlIGUgdGVjbGFkbyAoY3Vyc29yIHByZXNvOyBBbHQtVGFiIHNvbHRhKScgfQogICAgJHQgKz0gImByYG5WZXJzw6NvOiAkKCRjLkJ1aWxkKSAgKCQoJGMuRXhlKSkiCiAgICBpZiAoJHIuTm90YXMpIHsgJHQgKz0gImByYG4iICsgKCRyLk5vdGFzIC1qb2luICcgJykgfQogICAgJHQKfQoKZnVuY3Rpb24gRm9ybWF0LVNpbXVsYWNhbygkcikgewogICAgJG8gPSAkci5PcGNvZXMKICAgICRsaW5oYXMgPSBAKCJMYXlvdXQ6ICAgJCgkTC5UaXBvKSQoaWYgKCRMLlRpcG8gLWVxICdraXQnKSB7IiAoa2l0ICQoJEwuVmVyc2FvKSwgcGFzdGEgJCgkTC5SYWl6KSkifSkiLCAiTW9kbzogICAgICQoJG8uTW9kbykiKQogICAgaWYgKCRvLk1vZG8gLWVxICdjb21wb25lbnRlcycpIHsKICAgICAgICAkcHMgPSBHZXQtRXN0YWRvUGFjb3RlcwogICAgICAgIGZvcmVhY2ggKCRwYWMgaW4gJFBhY290ZXMuVmFsdWVzKSB7CiAgICAgICAgICAgIGlmICgkUGFjb3RlIC1hbmQgJFBhY290ZSAtbmUgJHBhYy5JZCkgeyBjb250aW51ZSB9CiAgICAgICAgICAgICRlID0gJHBzWyRwYWMuSWRdCiAgICAgICAgICAgICRsaW5oYXMgKz0gIlBhY290ZTogICAkKCRwYWMuTm9tZSkgJCgkcGFjLlZlcnNhbykgKCQoJHBhYy5GYWJyaWNhbnRlKSkg4oCUICQoJHBhYy5TZXJ2ZSkiCiAgICAgICAgICAgICRsaW5oYXMgKz0gIiAgRXN0YWRvOiAgJChHZXQtVGV4dG9QYWNvdGUgJHBhYyAkZSkiCiAgICAgICAgICAgICRsaW5oYXMgKz0gIiAgUGFzdGE6ICAgJChpZiAoJGUuQmluKSB7JGUuQmlufSBlbHNlIHskZS5EZXN0aW5vfSkiCiAgICAgICAgICAgIGlmICgkZS5BcGxpY2EpIHsgJGxpbmhhcyArPSAnICBCb3TDo286ICAgQmFpeGFyIGRlc2xpZ2FkbyAobsOjbyBzZSBhcGxpY2EgYSBlc3RhIHBsYWNhKSc7IGNvbnRpbnVlIH0KICAgICAgICAgICAgaWYgKC1ub3QgJGUuUG9kZSkgeyAkbGluaGFzICs9ICIgIEJvdMOjbzogICBCYWl4YXIgZGVzbGlnYWRvICgkKCRlLlBvcnF1ZSkpIjsgY29udGludWUgfQogICAgICAgICAgICAkbGluaGFzICs9ICIgIEJvdMOjbzogICAnJChpZiAoJGUuRXN0YWRvIC1lcSAnb2snKSB7J0luc3RhbGFkbyd9IGVsc2VpZiAoJGUuRXN0YWRvIC1lcSAnaW52YWxpZG8nKSB7J0JhaXhhciBkZSBub3ZvJ30gZWxzZSB7J0JhaXhhcid9KSckKGlmICgkZS5Fc3RhZG8gLWVxICdvaycpIHsnIChkZXNsaWdhZG8pJ30pIgogICAgICAgICAgICAkbGluaGFzICs9ICIgIEFudGVzOiAgIHRlbGEgZGUgY29uc2VudGltZW50bzogZmFicmljYW50ZSAkKCRwYWMuRmFicmljYW50ZSk7ICQoJHBhYy5Ob21lKSAkKCRwYWMuVmVyc2FvKTsgJCgkcGFjLlRhbWFuaG8pOyBvcmlnZW0gJCgkcGFjLk9yaWdlbSk7IGRlc3Rpbm8gJCgkZS5EZXN0aW5vKTsiCiAgICAgICAgICAgICRsaW5oYXMgKz0gIiAgICAgICAgICAgbGljZW7Dp2EgJyQoJHBhYy5MaWNlbmNhKScgKCQoJHBhYy5MaWNlbmNhVXJsKSkgZSBhIGNhaXhhICdMaSBlIGFjZWl0bycuIFNlbSBvIGFjZWl0ZSwgbsOjbyBiYWl4YS4iCiAgICAgICAgICAgICRsaW5oYXMgKz0gIiAgQmFpeGFyaWE6ICQoJGUuQ29tYW5kbykgICAob2N1bHRvOyBzYcOtZGEgbnVtIHJlZ2lzdHJvIHRlbXBvcsOhcmlvKSIKICAgICAgICAgICAgJGxpbmhhcyArPSAiICBDb25mZXJlOiBTSEEtMjU2IGZpeG8kKGlmICgkcGFjLklkIC1lcSAnc3RyZWFtbGluZScpIHsnIGRvIHppcCBlJ30pIGRlIGNhZGEgRExMICsgYXNzaW5hdHVyYSBBdXRoZW50aWNvZGUgZGUgJyQoJHBhYy5Bc3NpbmFudGUpJzsgc2UgZmFsaGFyLCBvIHNjcmlwdCBhcGFnYSBhIHBhc3RhIGJpbiQoaWYgKCRMLlRpcG8gLWVxICdsb2NhbCcpIHsnIGUgbyBsYXVuY2hlciBhcGFnYSBvIHppcCBiYWl4YWRvJ30pIGUgbW9zdHJhIG8gZXJyby4iCiAgICAgICAgfQogICAgICAgICRsaW5oYXMgKz0gJ1JlZGU6ICAgICBuZW5odW1hIG5lc3RhIHNpbXVsYcOnw6NvOyBvIGRvd25sb2FkIHPDsyBhY29udGVjZSBwZWxvIGJvdMOjbywgZGVwb2lzIGRvIGFjZWl0ZS4nCiAgICAgICAgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iCiAgICB9CiAgICBpZiAoJG8uTW9kbyAtZXEgJ3ByZXBhcmFyJykgewogICAgICAgIGlmICgkTC5UaXBvIC1uZSAnbG9jYWwnKSB7ICRsaW5oYXMgKz0gJ1ByZXBhcmFyOiBubyBraXQsIHF1ZW0gcHJlcGFyYSDDqSBvIHByw7NwcmlvIGtpdCAod29ya2VyIC1QcmVwYXJhckpvZ28sIGtpdCAxOSkuJzsgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iIH0KICAgICAgICAkYyA9IEdldC1DaGFtYWRhICRvOyAkZSA9IEdldC1QcmVwYXJvICRjLkV4ZSAkYy5CdWlsZAogICAgICAgICRsaW5oYXMgKz0gIkV4ZTogICAgICAkKCRjLkV4ZSkgICgkKCRjLkJ1aWxkKTsgU0hBLTI1NiAkKGlmICgkZS5TaGEpIHskZS5TaGEuU3Vic3RyaW5nKDAsIDE2KSArICfigKYnfSBlbHNlIHsnPyd9KSkiCiAgICAgICAgJGxpbmhhcyArPSAiRXN0YWRvOiAgICQoR2V0LVRleHRvUHJlcGFybyAkZSkiCiAgICAgICAgaWYgKC1ub3QgJGUuUG9kZSkgeyByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIgfQogICAgICAgICRsaW5oYXMgKz0gIkNhY2hlOiAgICAkKCRMLkNhY2hlRGlyKSAgIChoaXN0w7NyaWNvIGRlIHBhcnRpZGFzOiAkKGlmICgkZS5IaXN0b3JpY28pIHsnc2ltJ30gZWxzZSB7J27Do28nfSkpIgogICAgICAgICRsaW5oYXMgKz0gIlRyaW5jbzogICBwZWdhICQoJEwuVHJpbmNvKSBhbnRlcyAoc8OzIHNlIGxpdnJlIGUgc2VtIHZpY3RvcnkuZXhlIHZpdm8pOyBzb2x0YSBhbyB0ZXJtaW5hciBvdSBwYXVzYXIiCiAgICAgICAgJGxpbmhhcyArPSAnQW1iaWVudGU6IHPDsyBWSUNUT1JZX0NBQ0hFX0RJUiBlIFZJQ1RPUllfR0FNRV9ESVIgKG5lbmh1bWEgVklDVE9SWV8qIGhlcmRhZGEpOyBwcmlvcmlkYWRlIGFiYWl4byBkbyBub3JtYWwnCiAgICAgICAgJG4gPSAxCiAgICAgICAgZm9yZWFjaCAoJGV0IGluIEdldC1QbGFub1ByZXBhcm8gJGUpIHsKICAgICAgICAgICAgJGxpbmhhcyArPSAiRXRhcGEgJHtufTogICYgJyQoJGMuRXhlKScgJCgoR2V0LUFyZ3NFdGFwYSAkZXQpIC1qb2luICcgJykgICAkKGlmICgkZXQgLWVxICdzaGFkZXJzJykgeyIodHJhZHV6IH4kKCRlLlRvdGFsU2hhZGVycykgc2hhZGVyczsgfjIgbWluIGFxdWkpIn0gZWxzZSB7JyhwaXBlbGluZXMgcXVlIHBhcnRpZGFzIGFudGVyaW9yZXMgdXNhcmFtKSd9KSI7ICRuKysKICAgICAgICB9CiAgICAgICAgaWYgKC1ub3QgJGUuSGlzdG9yaWNvKSB7ICRsaW5oYXMgKz0gJ1B1bGE6ICAgICB3YXJtIC0tdXNlZCAobyBjYWNoZSBhaW5kYSBuw6NvIHRlbSBwYXJ0aWRhczsgZmljYSBwYXJhIGRlcG9pcyBkZSBqb2dhciknIH0KICAgICAgICAkbGluaGFzICs9ICJNYXJjYTogICAgJEFycVByZXBhcmFkbyAgKHNoYSBkbyBleGUgKyBjYWNoZTsgZXhlIG5vdm8gPSBwcmVwYXJhciBkZSBub3ZvKSIKICAgICAgICAkbGluaGFzICs9ICdQYXVzYXI6ICAgZW5jZXJyYSBvIHByb2Nlc3NvIChlIG9zIGZpbGhvcykgZSBzb2x0YSBvIHRyaW5jbzsgQ29udGludWFyIHJvZGEgYSBldGFwYSBkZSBub3ZvLCBwdWxhbmRvIG8gcXVlIG8gY2FjaGUgasOhIHRlbScKICAgICAgICByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIKICAgIH0KICAgIGlmICgkby5Nb2RvIC1lcSAnYWp1ZGFyJykgewogICAgICAgICRlID0gR2V0LUVzdGFkb0FqdWRhCiAgICAgICAgaWYgKC1ub3QgJGUuRGlzcG9uaXZlbCkgeyAkbGluaGFzICs9ICJJbmRpc3BvbsOtdmVsOiAkKCRlLlBvcnF1ZSkuIjsgcmV0dXJuICRsaW5oYXMgLWpvaW4gImByYG4iIH0KICAgICAgICAkbGluaGFzICs9ICJFc3RhZG86ICAgJCgkZS5UZXh0bykkKGlmICgkZS5FcnJvKSB7IiAow7psdGltbyBlcnJvOiAkKCRlLkVycm8pKSJ9KSIKICAgICAgICAkYWNhbyA9IGlmICgkQWp1ZGEpIHsgJEFqdWRhIH0gZWxzZSB7ICRlLkFjYW8gfQogICAgICAgIGlmICgkYWNhbyAtZXEgJ2VudHJhcicgLWFuZCAkZS5Ob3ZvKSB7CiAgICAgICAgICAgICRsaW5oYXMgKz0gIkNsYXNzZTogICBlc3RlIFBDIGFpbmRhIG7Do28gcGFydGljaXBhIChzZW0gdG9rZW4pLiAnRW50cmFyIG5hIGZpbGEnIGFicmUgYSB0ZWxhICckVHh0QWJlcnRvVGl0dWxvJyBjb20gW1BhcnRpY2lwYXJdIFtUZW5obyB1bSBjb252aXRlXSBbQWdvcmEgbsOjb10uIgogICAgICAgICAgICAkbGluaGFzICs9ICgkVHh0QWJlcnRvIC1zcGxpdCAiYHJgbiIgfCBXaGVyZS1PYmplY3QgeyAkXyB9IHwgRm9yRWFjaC1PYmplY3QgeyAiICB8ICRfIiB9KQogICAgICAgICAgICAkYWNhbyA9ICdwYXJ0aWNpcGFyJwogICAgICAgIH0KICAgICAgICBzd2l0Y2ggKCRhY2FvKSB7CiAgICAgICAgICAgICdwYXJ0aWNpcGFyJyAgewogICAgICAgICAgICAgICAgaWYgKC1ub3QgJEwuVGVtQWJyaXIpIHsgJGxpbmhhcyArPSAnUGFydGljaXBhcjogZXN0ZSBraXQgbsOjbyB0ZW0gbyBtb2RvIHNlbSBjb252aXRlIChwcmVjaXNhIGRvIGtpdCAxOCkuJzsgYnJlYWsgfQogICAgICAgICAgICAgICAgJGxpbmhhcyArPSAiUGFzdGFzOiAgICQoaWYgKCRlLlBhc3Rhcykgeydqb2dvIGUgdHJhYmFsaG8gasOhIGNvbmZpZ3VyYWRvcyBubyBraXQnfSBlbHNlIHsnZmFsdGFtOiBhIGphbmVsYSBwZWRlIGEgcGFzdGEgZG8gam9nbyBhbnRlcyAodHJhYmFsaG8gPSBwYWRyw6NvIGRvIGtpdCknfSkiCiAgICAgICAgICAgICAgICAkcGogPSBpZiAoJEpvZ28pIHsgJEpvZ28gfSBlbHNlaWYgKCRlLlBhc3RhcykgeyAnJyB9IGVsc2UgeyAnPHBhc3RhIGVzY29saGlkYSBuYSBqYW5lbGE+JyB9CiAgICAgICAgICAgICAgICBpZiAoJEpvZ28gLWFuZCAtbm90IChUZXN0LVBhdGggLUxpdGVyYWxQYXRoIChKb2luLVBhdGggJEpvZ28gJEpvZ29FeGUpKSkgeyAkbGluaGFzICs9ICJQYXJ0aWNpcGFyOiByZWN1c2FkbyBhbnRlcyBkZSBjaGFtYXIgbyBraXQ6ICckSm9nbycgbsOjbyB0ZW0gbyAkSm9nb0V4ZS4iOyBicmVhayB9CiAgICAgICAgICAgICAgICAkbGluaGFzICs9ICJQYXJ0aWNpcGFyOiBwb3dlcnNoZWxsIC1GaWxlICckKCRMLldvcmtlciknIC1BZ2VudGUgYWJyaXIkKGlmICgkcGopIHsiIC1Kb2dvICckcGonIn0pICAgKG9jdWx0bzsgJChpZiAoJHBqKSB7Im8gbGF1bmNoZXIgY29uZmVyZSBvICRKb2dvRXhlIG5hIHBhc3RhOyAifSlzZW0gLVRyYWJhbGhvID0gcGFkcsOjbyBkbyBraXQpIgogICAgICAgICAgICAgICAgJGxpbmhhcyArPSAnUmVzdWx0YWRvOiBzYcOtZGEgMCA9IG5hIGZpbGE7IDMgPSBmYWx0YSBhIHBhc3RhIGRvIGpvZ287IDQgPSBpbnNjcmnDp8O1ZXMgc2VtIGNvbnZpdGUgZmVjaGFkYXM7IDUgPSBsaXN0YSBkZSBlc3BlcmEgKG8ga2l0IHRlbnRhIGRlIG5vdm8gYSBjYWRhIDMwIG1pbiknCiAgICAgICAgICAgICAgICAkbGluaGFzICs9ICJDb252aXRlOiAgYm90w6NvICdUZW5obyB1bSBjb252aXRlJyA9IFN0YXJ0LVByb2Nlc3MgJyQoJEwuQ21kSW5pY2lhciknIgogICAgICAgICAgICB9CiAgICAgICAgICAgICdjb252aXRlJyAgICAgeyAkbGluaGFzICs9ICJDb252aXRlOiAgU3RhcnQtUHJvY2VzcyAnJCgkTC5DbWRJbmljaWFyKScgICAoY29uc29sZSBkbyBraXQ6IHBhc3RhcyBlIGNvbnZpdGUpIiB9CiAgICAgICAgICAgICdlbnRyYXInICAgICAgeyBpZiAoLW5vdCAkZS5Db25maWd1cmFkbykgeyAkbGluaGFzICs9ICJFbnRyYXI6ICAgU3RhcnQtUHJvY2VzcyAnJCgkTC5DbWRJbmljaWFyKScgICAocHJpbWVpcmEgY29uZmlndXJhw6fDo28gbm8gY29uc29sZSBkbyBraXQpIiB9CiAgICAgICAgICAgICAgICAgICAgICAgICAgICBlbHNlIHsgJGxpbmhhcyArPSAiRW50cmFyOiAgIHBvd2Vyc2hlbGwgLUZpbGUgJyQoJEwuV29ya2VyKScgLUFnZW50ZSBsaWdhciAgIChvIGtpdCBhYnJlIG8gYWdlbnRlIG1pbmltaXphZG8sIGlndWFsIGFvIGluaWNpYXIuY21kKSIgfSB9CiAgICAgICAgICAgICdzYWlyJyAgICAgICAgeyAkbGluaGFzICs9ICJTYWlyOiAgICAgcG93ZXJzaGVsbCAtRmlsZSAnJCgkTC5Xb3JrZXIpJyAtQWdlbnRlIGRlc2xpZ2FyICAgKGxpbXBvOiAkKGlmICgkZS5NZWRpbmRvKSB7J3Rlcm1pbmEgYSBtZWRpw6fDo28gYXR1YWwsIGVudmlhIG8gcmVzdWx0YWRvIGUgc2FpIHNvemluaG8nfSBlbHNlIHsnc2FpIGVtIH4xIHMnfSkpIiB9CiAgICAgICAgICAgICdjb250aW51YXInICAgeyAkbGluaGFzICs9ICJDb250aW51YXI6IHBvd2Vyc2hlbGwgLUZpbGUgJyQoJEwuV29ya2VyKScgLUFnZW50ZSBsaWdhciAgIChjYW5jZWxhIGEgc2HDrWRhOyBzZWd1ZSBuYSBmaWxhKSIgfQogICAgICAgICAgICAncGFyYXItYWdvcmEnIHsgJGxpbmhhcyArPSAiUGFyYXIgYWdvcmE6IHBvd2Vyc2hlbGwgLUZpbGUgJyQoJEwuV29ya2VyKScgLUFnZW50ZSBwYXJhci1hZ29yYSAgIChzw7MgY29tIGNvbmZpcm1hw6fDo286IGZlY2hhIG8gam9nbywgYSBtZWRpw6fDo28gZW0gYW5kYW1lbnRvIMOpIGRlc2NhcnRhZGEgZSBhIHRhcmVmYSB2b2x0YSBwYXJhIGEgZmlsYSkiIH0KICAgICAgICAgICAgZGVmYXVsdCAgICAgICB7ICRsaW5oYXMgKz0gJ0JvdMOjbzogICAgYWd1YXJkYW5kbyBvIGtpdCB0ZXJtaW5hciBkZSBwYXJhcicgfQogICAgICAgIH0KICAgICAgICBpZiAoJGUuUG9kZVBhcmFyQWdvcmEgLWFuZCAkYWNhbyAtbmUgJ3BhcmFyLWFnb3JhJykgeyAkbGluaGFzICs9ICJUYW1iw6ltOiAgIGJvdMOjbyAnUGFyYXIgYWdvcmEnID0gLUFnZW50ZSBwYXJhci1hZ29yYSAoY29tIGNvbmZpcm1hw6fDo287IGRlc2NhcnRhIGEgbWVkacOnw6NvIGVtIGFuZGFtZW50bykiIH0KICAgICAgICByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIKICAgIH0KICAgIGlmICgkby5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7CiAgICAgICAgJGYgPSBHZXQtTXBGYWx0YTsgaWYgKCRmKSB7ICRsaW5oYXMgKz0gIkluZGlzcG9uw612ZWw6ICRmLiI7IHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIiB9CiAgICAgICAgaWYgKCRvLk5vbWUgLW5vdG1hdGNoICRSZWdleE5vbWUpIHsgJGxpbmhhcyArPSAiTm9tZSBpbnbDoWxpZG86ICckKCRvLk5vbWUpJyAoMSBhIDI0IGxldHJhcyBzZW0gYWNlbnRvLCBuw7ptZXJvcywgZXNwYcOnbywgXyBvdSAtKS4iOyByZXR1cm4gJGxpbmhhcyAtam9pbiAiYHJgbiIgfQogICAgICAgICRsaW5oYXMgKz0gIk5vbWU6ICAgICAkKCRvLk5vbWUpIjsgJGxpbmhhcyArPSAiQXZpc286ICAgICRUeHRSZWRlTXAiCiAgICB9CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsKICAgICAgICAkbGluaGFzICs9ICJBYnJlOiAgICAgcG93ZXJzaGVsbCAtTm9Qcm9maWxlIC1FeGVjdXRpb25Qb2xpY3kgQnlwYXNzIC1GaWxlICckKCRMLldvcmtlciknIC1Kb2dhciQoaWYgKCRvLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsiIC1PbmxpbmUgLU5vbWVPbmxpbmUgJyQoJG8uTm9tZSknIn0pICAgKGphbmVsYSBkZSBjb25zb2xlIGRvIGtpdCkiCiAgICAgICAgJGxpbmhhcyArPSAnVmVyc8Ojby9vcMOnw7VlczogYXMgbWFyY2FkYXMgcGFyYSBqb2dhciBubyBzZXJ2aWRvciBkbyBraXQgKC9hcGkvam9nYXZlbCksIGNvbmZlcmlkYXMgcG9yIGhhc2ggZSBhc3NpbmF0dXJhLicKICAgICAgICAkbGluaGFzICs9ICJSZWRlOiAgICAgJFR4dEtpdFNlcnZpZG9yIgogICAgICAgIHJldHVybiAkbGluaGFzIC1qb2luICJgcmBuIgogICAgfQogICAgJGMgPSBHZXQtQ2hhbWFkYSAkbwogICAgJGxpbmhhcyArPSBAKCJFeGU6ICAgICAgJCgkYy5FeGUpIiwgIkJ1aWxkOiAgICAkKCRjLkJ1aWxkKSIsICJDb25zb2xlOiAgJCgkYy5Db25zb2xlKSIsICJTb206ICAgICAgJChpZiAoJGMuQ29tU29tKSB7J2xpZ2FkbyAoLUNvbVNvbSknfSBlbHNlIHsnbXVkbyd9KSIpCiAgICAkbGluaGFzICs9ICJDb21hbmRvOiAgJiAkKCRMLlRlc3RhcikgLVNlbVRlY2xhcyQoaWYgKCRjLkNvbVNvbSkgeycgLUNvbVNvbSd9KSAtU2VndW5kb3MgMTQ0MDAgLU5vbWUgJ2pvZ28tdXN1YXJpby1sYXVuY2hlcicgLUNvbnNvbGUgJyQoJGMuQ29uc29sZSknIC1FeGUgJyQoJGMuRXhlKScgLUV4dHJhIGAkeiAtUHJpbnQgQCgpIgogICAgaWYgKCRvLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsgJGxpbmhhcyArPSAiRGVwb2lzOiAgIHF1YW5kbyBvIHZpY3RvcnkuZXhlIGNhcnJlZ2FyIGEgaW1hZ2VtIGRvIGpvZ286ICYgJyQoJEwuTXBTY3JpcHQpJyAtTm9tZSAnJCgkby5Ob21lKScgICAoc2VncmVkbyBsaWRvIHBlbG8gcHLDs3ByaW8gc2NyaXB0OyBsb2cgZW0gJCgkTC5NcExvZykpIiB9CiAgICBmb3JlYWNoICgkbiBpbiAkci5Ob3RhcykgeyAkbGluaGFzICs9ICJBanVzdGU6ICAgJG4iIH0KICAgICRsaW5oYXMgKz0gIlZhcmnDoXZlaXMgKCQoJGMuRXh0cmEuQ291bnQpKToiCiAgICAkbGluaGFzICs9ICgkYy5FeHRyYS5LZXlzIHwgU29ydC1PYmplY3QgfCBGb3JFYWNoLU9iamVjdCB7ICIgICRfPSQoJGMuRXh0cmFbJF9dKSIgfSkKICAgICRsaW5oYXMgLWpvaW4gImByYG4iCn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSB0cmluY28gKGxheW91dCBsb2NhbCkKZnVuY3Rpb24gR2V0LUV4ZWN1dG9yIHsKICAgIEAoR2V0LUNpbUluc3RhbmNlIFdpbjMyX1Byb2Nlc3MgLUZpbHRlciAiTmFtZT0ncG93ZXJzaGVsbC5leGUnIiAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSB8CiAgICAgICAgV2hlcmUtT2JqZWN0IHsgJF8uQ29tbWFuZExpbmUgLWxpa2UgJypsYXVuY2hlci5wczEqLUV4ZWN1dGFyKicgLWFuZCAkXy5Qcm9jZXNzSWQgLW5lICRQSUQgfSkKfQojIFRyaW5jbyBxdWUgZXN0ZSBsYXVuY2hlciBkZWl4b3UgcGFyYSB0csOhcyAoamFuZWxhIGZlY2hhZGEgbm8gWCk6IHNlbSBqb2dvIGUgc2VtIGV4ZWN1dG9yIHZpdm9zLCDDqSBub3NzbyBlIHBvZGUgc2Fpci4KZnVuY3Rpb24gQ2xlYXItVHJpbmNvVmVsaG8gewogICAgJHQgPSBHZXQtQ29udGVudCAkTC5UcmluY28gLVJhdyAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZQogICAgaWYgKCR0IC1saWtlICIkTWFyY2EqIiAtYW5kIC1ub3QgKEdldC1Qcm9jZXNzIHZpY3RvcnkgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpIC1hbmQgLW5vdCAoR2V0LUV4ZWN1dG9yKSkgeyBSZW1vdmUtSXRlbSAkTC5UcmluY28gLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfQp9CiMgRGV2b2x2ZSAnJyBzZSBwZWdvdSBvIHRyaW5jbyAoY29tIG8gdG9rZW4gZGVudHJvKSwgc2Vuw6NvIG8gbW90aXZvLgpmdW5jdGlvbiBMb2NrLVBsYWNhKCR0b2spIHsKICAgIENsZWFyLVRyaW5jb1ZlbGhvCiAgICBpZiAoR2V0LVByb2Nlc3MgdmljdG9yeSAtRXJyb3JBY3Rpb24gU2lsZW50bHlDb250aW51ZSkgeyByZXR1cm4gJ08gam9nbyAodmljdG9yeS5leGUpIGrDoSBlc3TDoSBhYmVydG8g4oCUIHBvZGUgc2VyIHZvY8OqIGpvZ2FuZG8gb3UgdW0gdGVzdGUgZGUgb3V0cmEgc2Vzc8Ojby4gRmVjaGUtbyBvdSBlc3BlcmUgdGVybWluYXIuJyB9CiAgICBpZiAoVGVzdC1QYXRoICRMLlRyaW5jbykgeyByZXR1cm4gIkEgcGxhY2EgZXN0w6EgcmVzZXJ2YWRhIHBvciBvdXRybyB0ZXN0ZTpgcmBuJCgoR2V0LUNvbnRlbnQgJEwuVHJpbmNvIC1SYXcgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpLlRyaW0oKSlgcmBuRXNwZXJlIHRlcm1pbmFyIGUgdGVudGUgZGUgbm92by4iIH0KICAgIHRyeSB7IE5ldy1JdGVtIC1JdGVtVHlwZSBGaWxlICRMLlRyaW5jbyAtVmFsdWUgIiRNYXJjYSBkZXNkZSAkKEdldC1EYXRlIC1Gb3JtYXQgJ2RkL01NIEhIOm1tJykgWyR0b2tdIiAtRXJyb3JBY3Rpb24gU3RvcCB8IE91dC1OdWxsOyByZXR1cm4gJycgfQogICAgY2F0Y2ggeyByZXR1cm4gJ091dHJhIHNlc3PDo28gcmVzZXJ2b3UgYSBwbGFjYSBhZ29yYSBtZXNtby4gVGVudGUgZGUgbm92byBlbSBpbnN0YW50ZXMuJyB9Cn0KZnVuY3Rpb24gVGVzdC1UcmluY29NZXUoJHRvaykgeyAkdCA9IEdldC1Db250ZW50ICRMLlRyaW5jbyAtUmF3IC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlOyBbYm9vbF0oJHQgLWFuZCAkdC5TdGFydHNXaXRoKCRNYXJjYSkgLWFuZCAkdC5Db250YWlucygiWyR0b2tdIikpIH0gICAjIENvbnRhaW5zOiAnWycgw6kgY3VyaW5nYSBubyAtbGlrZQpmdW5jdGlvbiBVbmxvY2stUGxhY2EoJHRvaykgeyBpZiAoVGVzdC1UcmluY29NZXUgJHRvaykgeyBSZW1vdmUtSXRlbSAkTC5UcmluY28gLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfSB9CgojID09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0gZG93bmxvYWQgZGUgY29tcG9uZW50ZSAoc8OzIGRlcG9pcyBkbyBhY2VpdGUgbmEgamFuZWxhKQojIERldm9sdmUgJycgc2UgaW5pY2lvdSAobyByZWzDs2dpbyBkYSBqYW5lbGEgYWNvbXBhbmhhICRzY3JpcHQ6QmFpeGFuZG8pLCBzZW7Do28gYSBtZW5zYWdlbS4KZnVuY3Rpb24gU3RhcnQtQmFpeGFyKFtzdHJpbmddJGlkKSB7CiAgICBpZiAoJHNjcmlwdDpCYWl4YW5kbykgeyByZXR1cm4gJ0rDoSB0ZW0gdW0gZG93bmxvYWQgZW0gYW5kYW1lbnRvOyBlc3BlcmUgZWxlIHRlcm1pbmFyLicgfQogICAgJHNjcmlwdDpQYWNDYWNoZSA9ICRudWxsOyAkZSA9IChHZXQtRXN0YWRvUGFjb3RlcylbJGlkXQogICAgaWYgKCRlLkFwbGljYSkgeyByZXR1cm4gIk7Do28gc2UgYXBsaWNhIGEgZXN0YSBwbGFjYTogJCgkZS5BcGxpY2EpLiIgfQogICAgaWYgKC1ub3QgJGUuUG9kZSkgeyByZXR1cm4gIkluZGlzcG9uw612ZWw6ICQoJGUuUG9ycXVlKS4iIH0KICAgICRsb2cgPSBKb2luLVBhdGggJGVudjpURU1QICJsYXVuY2hlci1iYWl4YXItJGlkLmxvZyI7IFJlbW92ZS1JdGVtIC1MaXRlcmFsUGF0aCAkbG9nIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsgJGEgPSBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJCgkTC5Xb3JrZXIpYCIiLCAnLUJhaXhhcicsICRpZCwgJy1BY2VpdG9MaWNlbmNhJykgfQogICAgZWxzZSB7CiAgICAgICAgJHNjciA9IGlmICgkaWQgLWVxICdzdHJlYW1saW5lJykgeyAkTC5CYWl4YXJTdHJlYW1saW5lIH0gZWxzZSB7ICRMLkJhaXhhckZpZGVsaXR5RlggfQogICAgICAgICRhID0gQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiRzY3JgIiIsICctRGVzdGlubycsICJgIiQoJGUuRGVzdGlubylgIiIpCiAgICB9CiAgICB0cnkgeyAkcCA9IFN0YXJ0LVByb2Nlc3MgcG93ZXJzaGVsbC5leGUgLVdpbmRvd1N0eWxlIEhpZGRlbiAtV29ya2luZ0RpcmVjdG9yeSAkZW52OlRFTVAgLUFyZ3VtZW50TGlzdCAkYSAtUmVkaXJlY3RTdGFuZGFyZE91dHB1dCAkbG9nIC1QYXNzVGhydSAtRXJyb3JBY3Rpb24gU3RvcCB9CiAgICBjYXRjaCB7IHJldHVybiAiRmFsaG91IGFvIGluaWNpYXIgbyBkb3dubG9hZDogJCgkXy5FeGNlcHRpb24uTWVzc2FnZSkiIH0KICAgIHRyeSB7IFt2b2lkXSRwLkhhbmRsZSB9IGNhdGNoIHt9ICAgIyBzZW0gZ3VhcmRhciBvIEhhbmRsZSBvIFBTIDUuMSBwZXJkZSBvIEV4aXRDb2RlCiAgICAkc2NyaXB0OkJhaXhhbmRvID0gW3BzY3VzdG9tb2JqZWN0XUB7IElkID0gJGlkOyBQcm9jID0gJHA7IExvZyA9ICRsb2c7IERlc3Rpbm8gPSAkZS5EZXN0aW5vIH0KICAgICcnCn0KIyBDaGFtYWRvIHF1YW5kbyBvIHByb2Nlc3NvIGRvIGRvd25sb2FkIHRlcm1pbmEuIERldm9sdmUgYSBtZW5zYWdlbSBmaW5hbCAob2sgb3UgbyBlcnJvKS4KZnVuY3Rpb24gQ29tcGxldGUtQmFpeGFyIHsKICAgICRiID0gJHNjcmlwdDpCYWl4YW5kbzsgJHNjcmlwdDpCYWl4YW5kbyA9ICRudWxsOyAkc2NyaXB0OlBhY0NhY2hlID0gJG51bGwKICAgICRwYWMgPSAkUGFjb3Rlc1skYi5JZF07ICRjID0gJGIuUHJvYy5FeGl0Q29kZQogICAgJG9lbSA9IFtUZXh0LkVuY29kaW5nXTo6R2V0RW5jb2RpbmcoW0dsb2JhbGl6YXRpb24uQ3VsdHVyZUluZm9dOjpDdXJyZW50Q3VsdHVyZS5UZXh0SW5mby5PRU1Db2RlUGFnZSkKICAgICR1bHQgPSAnJzsgdHJ5IHsgJHVsdCA9IEAoW0lPLkZpbGVdOjpSZWFkQWxsTGluZXMoJGIuTG9nLCAkb2VtKSB8IFdoZXJlLU9iamVjdCB7ICRfLlRyaW0oKSB9KSB8IFNlbGVjdC1PYmplY3QgLUxhc3QgMSB9IGNhdGNoIHt9CiAgICBSZW1vdmUtSXRlbSAtTGl0ZXJhbFBhdGggJGIuTG9nIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICBpZiAoJGMgLWVxIDApIHsKICAgICAgICAkZSA9IChHZXQtRXN0YWRvUGFjb3RlcylbJGIuSWRdCiAgICAgICAgaWYgKCRlLkVzdGFkbyAtZXEgJ29rJykgeyByZXR1cm4gIiQoJHBhYy5Ob21lKSAkKCRwYWMuVmVyc2FvKSBpbnN0YWxhZG8gZSBjb25mZXJpZG8uIiB9CiAgICAgICAgcmV0dXJuICJPIGRvd25sb2FkIHRlcm1pbm91LCBtYXMgYSBjb25mZXLDqm5jaWEgZG8gbGF1bmNoZXIgbsOjbyBwYXNzb3UgKCQoJGUuRXN0YWRvKSkuIFRlbnRlIGRlIG5vdm8uIgogICAgfQogICAgaWYgKCRMLlRpcG8gLWVxICdsb2NhbCcpIHsKICAgICAgICAjIE8gc2NyaXB0IGrDoSBhcGFnYSBhIHBhc3RhIGJpbiBxdWFuZG8gYWxnbyBuw6NvIGJhdGU7IGFxdWkgc29tZSB0YW1iw6ltIG8gemlwIHF1ZSBwb3NzYSB0ZXIgZmljYWRvIHBlbGEgbWV0YWRlLgogICAgICAgIEdldC1DaGlsZEl0ZW0gLUxpdGVyYWxQYXRoICRiLkRlc3Rpbm8gLUZpbHRlciAnc3RyZWFtbGluZS1zZGstKi56aXAnIC1GaWxlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlIHwgUmVtb3ZlLUl0ZW0gLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlCiAgICAgICAgJGJpbiA9IEpvaW4tUGF0aCAkYi5EZXN0aW5vICdiaW4nOyBpZiAoKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggJGJpbikgLWFuZCAoR2V0LUVzdGFkb1BhY290ZXMpWyRiLklkXS5Fc3RhZG8gLW5lICdvaycpIHsgUmVtb3ZlLUl0ZW0gLUxpdGVyYWxQYXRoICRiaW4gLVJlY3Vyc2UgLUZvcmNlIC1FcnJvckFjdGlvbiBTaWxlbnRseUNvbnRpbnVlOyAkc2NyaXB0OlBhY0NhY2hlID0gJG51bGwgfQogICAgfQogICAgc3dpdGNoICgkYykgewogICAgICAgIDIgeyAnTyBraXQgYWluZGEgbsOjbyB0ZW0gcGFzdGEgZGUgdHJhYmFsaG86IGVudHJlIG5hIGZpbGEgZGUgdGVzdGVzIHVtYSB2ZXogKG91IGFicmEgbyBpbmljaWFyLmNtZCkgZSB0ZW50ZSBkZSBub3ZvLicgfQogICAgICAgIGRlZmF1bHQgeyAiTsOjbyBkZXUgY2VydG8sIGUgbmFkYSBmaWNvdSBpbnN0YWxhZG8uYHJgbiQoaWYgKCR1bHQpIHskdWx0fSBlbHNlIHsiKGPDs2RpZ28gJGMpIn0pIiB9CiAgICB9Cn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBhw6fDtWVzCiMgRGV2b2x2ZSAnJyBzZSBpbmljaW91LCBzZW7Do28gYSBtZW5zYWdlbSBwYXJhIGEgcGVzc29hLgpmdW5jdGlvbiBTdGFydC1BY2FvKCRvKSB7CiAgICBpZiAoJG8uTW9kbyAtZXEgJ2FqdWRhcicpIHsKICAgICAgICAkZSA9IEdldC1Fc3RhZG9BanVkYQogICAgICAgIGlmICgtbm90ICRlLkRpc3Bvbml2ZWwpIHsgcmV0dXJuICJJbmRpc3BvbsOtdmVsOiAkKCRlLlBvcnF1ZSkuIiB9CiAgICAgICAgaWYgKCRvLlBhcmFyQWdvcmEpIHsgaWYgKC1ub3QgJGUuUG9kZVBhcmFyQWdvcmEpIHsgcmV0dXJuICdOw6NvIGjDoSBtZWRpw6fDo28gcGFyYSBwYXJhciBhZ29yYS4nIH07ICRhY2FvID0gJ3BhcmFyLWFnb3JhJyB9CiAgICAgICAgZWxzZWlmICgkby5QYXJ0aWNpcGFyIC1lcSAnY29udml0ZScpIHsgU3RhcnQtUHJvY2VzcyAtRmlsZVBhdGggJEwuQ21kSW5pY2lhciAtV29ya2luZ0RpcmVjdG9yeSAkTC5SYWl6IHwgT3V0LU51bGw7IHJldHVybiAnJyB9CiAgICAgICAgZWxzZWlmICgkby5QYXJ0aWNpcGFyIC1lcSAnYWJlcnRvJykgewogICAgICAgICAgICAjIEtpdCAxODogaW5zY3JldmUgZXN0ZSBQQyBzZW0gY29udml0ZSBlIGxpZ2EgbyBhZ2VudGUuIFJvZGEgb2N1bHRvOyBvIHJlbMOzZ2lvIGRhIGphbmVsYSBsw6ogbyBjw7NkaWdvIGRlIHNhw61kYS4KICAgICAgICAgICAgaWYgKC1ub3QgJEwuVGVtQWJyaXIpIHsgcmV0dXJuICdFc3RlIGtpdCBuw6NvIHRlbSBhIGVudHJhZGEgc2VtIGNvbnZpdGUuIFVzZSB1bSBjb252aXRlIChpbmljaWFyLmNtZCkuJyB9CiAgICAgICAgICAgICRhID0gQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiQoJEwuV29ya2VyKWAiIiwgJy1BZ2VudGUnLCAnYWJyaXInKQogICAgICAgICAgICBpZiAoJG8uSm9nbykgewogICAgICAgICAgICAgICAgaWYgKC1ub3QgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggKEpvaW4tUGF0aCAkby5Kb2dvICRKb2dvRXhlKSkpIHsgcmV0dXJuICJFc3NhIHBhc3RhIG7Do28gdGVtIG8gJHtKb2dvRXhlfTpgcmBuJCgkby5Kb2dvKWByYG5Fc2NvbGhhIGEgcGFzdGEgb25kZSBvIGpvZ28gZXN0w6EgaW5zdGFsYWRvLiIgfQogICAgICAgICAgICAgICAgJHBqID0gJG8uSm9nbzsgaWYgKCRwai5FbmRzV2l0aCgnXCcpKSB7ICRwaiArPSAnLicgfSAgICMgIkM6XCIgYW50ZXMgZGEgYXNwYXMgZXNjYXBhcmlhIGEgYXNwYXMKICAgICAgICAgICAgICAgICRhICs9IEAoJy1Kb2dvJywgImAiJHBqYCIiKQogICAgICAgICAgICB9CiAgICAgICAgICAgICRzY3JpcHQ6UHJvY0FicmlyID0gU3RhcnQtUHJvY2VzcyBwb3dlcnNoZWxsLmV4ZSAtV2luZG93U3R5bGUgSGlkZGVuIC1Xb3JraW5nRGlyZWN0b3J5ICRMLlJhaXogLUFyZ3VtZW50TGlzdCAkYSAtUGFzc1RocnUKICAgICAgICAgICAgdHJ5IHsgW3ZvaWRdJHNjcmlwdDpQcm9jQWJyaXIuSGFuZGxlIH0gY2F0Y2gge30gICAjIHNlbSBndWFyZGFyIG8gSGFuZGxlIG8gUFMgNS4xIHBlcmRlIG8gRXhpdENvZGUKICAgICAgICAgICAgcmV0dXJuICcnCiAgICAgICAgfQogICAgICAgIGVsc2UgewogICAgICAgICAgICBpZiAoJGUuQWNhbyAtZXEgJ2VudHJhcicgLWFuZCAtbm90ICRlLkNvbmZpZ3VyYWRvKSB7IFN0YXJ0LVByb2Nlc3MgLUZpbGVQYXRoICRMLkNtZEluaWNpYXIgLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiB8IE91dC1OdWxsOyByZXR1cm4gJycgfSAgICMgcHJpbWVpcmEgY29uZmlndXJhw6fDo28gbm8gY29uc29sZQogICAgICAgICAgICAkYWNhbyA9IHN3aXRjaCAoJGUuQWNhbykgeyAnZW50cmFyJyB7ICdsaWdhcicgfSAnY29udGludWFyJyB7ICdsaWdhcicgfSAnc2FpcicgeyAnZGVzbGlnYXInIH0gZGVmYXVsdCB7ICcnIH0gfQogICAgICAgICAgICBpZiAoLW5vdCAkYWNhbykgeyByZXR1cm4gJ08ga2l0IGVzdMOhIHRlcm1pbmFuZG8gZGUgcGFyYXI7IGVzcGVyZSBhbGd1bnMgc2VndW5kb3MuJyB9CiAgICAgICAgfQogICAgICAgIFN0YXJ0LVByb2Nlc3MgcG93ZXJzaGVsbC5leGUgLVdpbmRvd1N0eWxlIEhpZGRlbiAtV29ya2luZ0RpcmVjdG9yeSAkTC5SYWl6IC1Bcmd1bWVudExpc3QgQCgnLU5vUHJvZmlsZScsICctRXhlY3V0aW9uUG9saWN5JywgJ0J5cGFzcycsICctRmlsZScsICJgIiQoJEwuV29ya2VyKWAiIiwgJy1BZ2VudGUnLCAkYWNhbykgfCBPdXQtTnVsbAogICAgICAgIHJldHVybiAnJwogICAgfQogICAgaWYgKCRvLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsKICAgICAgICAkZiA9IEdldC1NcEZhbHRhOyBpZiAoJGYpIHsgcmV0dXJuICJNdWx0aXBsYXllciBpbmRpc3BvbsOtdmVsOiAkZi4iIH0KICAgICAgICBpZiAoJG8uTm9tZSAtbm90bWF0Y2ggJFJlZ2V4Tm9tZSkgeyByZXR1cm4gJ0VzY29saGEgdW0gbm9tZSBkZSAxIGEgMjQgY2FyYWN0ZXJlczogbGV0cmFzIHNlbSBhY2VudG8sIG7Dum1lcm9zLCBlc3Bhw6dvLCBfIG91IC0uJyB9CiAgICB9CiAgICBpZiAoJEwuVGlwbyAtZXEgJ2tpdCcpIHsKICAgICAgICAjIE8gd29ya2VyIGNvbmZlcmUgc2UgbyBqb2dvIGrDoSBlc3TDoSBhYmVydG8gZSBlc3BlcmEgYSBtZWRpw6fDo28gZW0gY3Vyc287IGEgamFuZWxhIGRlIGNvbnNvbGUgZGVsZSBtb3N0cmEgbyBwcm9ncmVzc28uCiAgICAgICAgJGEgPSBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJCgkTC5Xb3JrZXIpYCIiLCAnLUpvZ2FyJykKICAgICAgICBpZiAoJG8uTW9kbyAtZXEgJ211bHRpcGxheWVyJykgeyAkYSArPSBAKCctT25saW5lJywgJy1Ob21lT25saW5lJywgImAiJCgkby5Ob21lKWAiIikgfQogICAgICAgIFN0YXJ0LVByb2Nlc3MgcG93ZXJzaGVsbC5leGUgLVdvcmtpbmdEaXJlY3RvcnkgJEwuUmFpeiAtQXJndW1lbnRMaXN0ICRhIHwgT3V0LU51bGwKICAgICAgICByZXR1cm4gJycKICAgIH0KICAgICRjID0gR2V0LUNoYW1hZGEgJG8KICAgIGlmICgtbm90IChUZXN0LVBhdGggJGMuRXhlKSkgeyByZXR1cm4gIk7Do28gYWNoZWkgbyBqb2dvIGVtOmByYG4kKCRjLkV4ZSkiIH0KICAgICR0b2sgPSBbZ3VpZF06Ok5ld0d1aWQoKS5Ub1N0cmluZygnTicpLlN1YnN0cmluZygwLCA4KQogICAgJG0gPSBMb2NrLVBsYWNhICR0b2s7IGlmICgkbSkgeyByZXR1cm4gJG0gfQogICAgJGEgPSBAKCctTm9Qcm9maWxlJywgJy1FeGVjdXRpb25Qb2xpY3knLCAnQnlwYXNzJywgJy1GaWxlJywgImAiJFBTQ29tbWFuZFBhdGhgIiIsICctRXhlY3V0YXInLCAnLVRva2VuJywgJHRvaykKICAgIGZvcmVhY2ggKCRrIGluICRQYWRyYW8uS2V5cykgeyBpZiAoJGsgLW5lICdOb21lJykgeyAkYSArPSBAKCItJGsiLCAkb1ska10pIH0gfQogICAgaWYgKCRvLk1vZG8gLWVxICdtdWx0aXBsYXllcicpIHsgJGEgKz0gQCgnLU5vbWUnLCAiYCIkKCRvLk5vbWUpYCIiKSB9CiAgICB0cnkgeyBTdGFydC1Qcm9jZXNzIHBvd2Vyc2hlbGwuZXhlIC1Bcmd1bWVudExpc3QgJGEgLVdpbmRvd1N0eWxlIE1pbmltaXplZCAtRXJyb3JBY3Rpb24gU3RvcCB8IE91dC1OdWxsIH0KICAgIGNhdGNoIHsgVW5sb2NrLVBsYWNhICR0b2s7IHJldHVybiAiRmFsaG91IGFvIGFicmlyOiAkKCRfLkV4Y2VwdGlvbi5NZXNzYWdlKSIgfQogICAgJycKfQoKIyA9PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09IGxpbmhhIGRlIGNvbWFuZG8KJGVudHJhZGEgPSBSZWFkLVByZWZzCmZvcmVhY2ggKCRrIGluICRQYWRyYW8uS2V5cykgeyBpZiAoJFBTQm91bmRQYXJhbWV0ZXJzLkNvbnRhaW5zS2V5KCRrKSkgeyAkZW50cmFkYVska10gPSBbc3RyaW5nXSRQU0JvdW5kUGFyYW1ldGVyc1ska10gfSB9CgppZiAoJFNpbXVsYXIpIHsKICAgICRyID0gUmVzb2x2ZS1PcGNvZXMgJGVudHJhZGEKICAgICJQbGFjYTogICAgJCgkc2NyaXB0OlBsYWNhLk5vbWUpIChSVFg6ICQoJHNjcmlwdDpQbGFjYS5SdHgpLCBSVFggNDAvNTA6ICQoJHNjcmlwdDpQbGFjYS5SdHg0MDUwKSwgSEFHUzogJChpZiAoJHNjcmlwdDpQbGFjYS5IYWdzKSB7JHNjcmlwdDpQbGFjYS5IYWdzfSBlbHNlIHsnbsOjbyBpbmZvcm1hZG8nfSkpIgogICAgRm9ybWF0LVNpbXVsYWNhbyAkcgogICAgcmV0dXJuCn0KCmlmICgkUHJlcGFyYXIpIHsKICAgICMgIlByZXBhcmFyIG8gam9nbyIgbm8gY29uc29sZSAobyBtZXNtbyBkYSBqYW5lbGEpLiBTYWkgMCA9IHByZXBhcmFkbzsgMSA9IGZhbGhvdTsgMiA9IHBsYWNhIG9jdXBhZGE7IDMgPSBpbmRpc3BvbsOtdmVsLgogICAgaWYgKCRMLlRpcG8gLW5lICdsb2NhbCcpIHsgJ05vIGtpdCwgcXVlbSBwcmVwYXJhIMOpIG8gcHLDs3ByaW8ga2l0Lic7IGV4aXQgMyB9CiAgICAkciA9IFJlc29sdmUtT3Bjb2VzICRlbnRyYWRhOyAkYyA9IEdldC1DaGFtYWRhICRyLk9wY29lczsgJGUgPSBHZXQtUHJlcGFybyAkYy5FeGUgJGMuQnVpbGQKICAgICJQcmVwYXJhciAkKCRlLk5vbWUpICgkKCRlLkV4ZSkpLCBjYWNoZSAkKCRMLkNhY2hlRGlyKSIKICAgIGlmICgtbm90ICRlLlBvZGUpIHsgIkluZGlzcG9uw612ZWw6ICQoJGUuUG9ycXVlKS4iOyBleGl0IDMgfQogICAgJHRvayA9IFtndWlkXTo6TmV3R3VpZCgpLlRvU3RyaW5nKCdOJykuU3Vic3RyaW5nKDAsIDgpCiAgICAkbSA9IExvY2stUGxhY2EgJHRvazsgaWYgKCRtKSB7ICRtOyBleGl0IDIgfQogICAgJGogPSAkbnVsbDsgJHJlcyA9IEB7fTsgJGNvZCA9IDAKICAgIHRyeSB7CiAgICAgICAgZm9yZWFjaCAoJGV0IGluIEdldC1QbGFub1ByZXBhcm8gJGUpIHsKICAgICAgICAgICAgJGogPSBTdGFydC1FdGFwYSAkZSAkZXQKICAgICAgICAgICAgd2hpbGUgKC1ub3QgJGouUHJvYy5IYXNFeGl0ZWQpIHsgU3RhcnQtU2xlZXAgLVNlY29uZHMgMjsgJHAgPSBSZWFkLUV0YXBhICRqICRlOyBXcml0ZS1Ib3N0IC1Ob05ld2xpbmUgKCJgcnswfTogezF9IGRlIHsyfSwgezN9IHMgezR9ICAgICAgICAgICIgLWYgJGV0LCAkcC5GZWl0b3MsICRwLlRvdGFsLCAkcC5TZWcsIChGb3JtYXQtRXRhICRwKSkgfQogICAgICAgICAgICBTdGFydC1TbGVlcCAtTWlsbGlzZWNvbmRzIDMwMDsgJHAgPSBSZWFkLUV0YXBhICRqICRlOyAnJwogICAgICAgICAgICBpZiAoLW5vdCAoVGVzdC1FdGFwYU9rICRwKSkgeyAiJGV0IGZhbGhvdSAoY8OzZGlnbyAkKCRwLkNvZGlnbykpOiAkKCRwLlVsdGltYSkiOyAkY29kID0gMTsgYnJlYWsgfQogICAgICAgICAgICAiJHtldH06ICQoJHAuUmVzdW1vKSI7ICRyZXNbJGV0XSA9ICRwCiAgICAgICAgfQogICAgICAgIGlmICgkY29kIC1lcSAwKSB7CiAgICAgICAgICAgIGlmICgkTGltaXRlV2FybSAtZ3QgMCkgeyAnVGVzdGUgY29tIC1MaW1pdGVXYXJtOiBuw6NvIG1hcnF1ZWkgY29tbyBwcmVwYXJhZG8uJyB9CiAgICAgICAgICAgIGVsc2UgeyBBZGQtUHJlcGFyYWRvICRlICRyZXM7ICJQcmVwYXJhZG86ICQoJGUuTm9tZSkgKGV4ZSAkKCRlLlNoYS5TdWJzdHJpbmcoMCwgMTYpKeKApikiIH0KICAgICAgICB9CiAgICB9IGZpbmFsbHkgeyBTdG9wLUV0YXBhICRqOyBVbmxvY2stUGxhY2EgJHRvayB9CiAgICBleGl0ICRjb2QKfQoKaWYgKCRJbmpldGFyTXApIHsKICAgICMgTXVsdGlwbGF5ZXIgbG9jYWw6IGVzcGVyYSBvIGpvZ28gREVTVEUgbGF1bmNoZXIgY2FycmVnYXIgYSBpbWFnZW0gKG1lc21hIHJlZ3JhIGRvIGtpdCkgZSBjaGFtYSBvIHNjcmlwdCBkbyBtdWx0aXBsYXllci4KICAgIGZ1bmN0aW9uIFdyaXRlLU1wKCR0KSB7IEFkZC1Db250ZW50IC1MaXRlcmFsUGF0aCAkTC5NcExvZyAtVmFsdWUgIiQoR2V0LURhdGUgLUZvcm1hdCAnZGQvTU0gSEg6bW06c3MnKSAkdCIgLUVuY29kaW5nIFVURjggfQogICAgV3JpdGUtTXAgImVzcGVyYW5kbyBvIGpvZ28gY2FycmVnYXIgcGFyYSBlbnRyYXIgY29tbyAnJE5vbWUnIgogICAgJGF0ZSA9IChHZXQtRGF0ZSkuQWRkTWludXRlcygxMCkKICAgIHdoaWxlICgoR2V0LURhdGUpIC1sdCAkYXRlIC1hbmQgKFRlc3QtVHJpbmNvTWV1ICRUb2tlbikpIHsKICAgICAgICAkcSA9IEdldC1Qcm9jZXNzIHZpY3RvcnkgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUgfCBTZWxlY3QtT2JqZWN0IC1GaXJzdCAxCiAgICAgICAgJG9rID0gJGZhbHNlOyBpZiAoJHEpIHsgdHJ5IHsgJG9rID0gW2Jvb2xdKEAoJHEuTW9kdWxlcykgfCBXaGVyZS1PYmplY3QgeyAkXy5Nb2R1bGVOYW1lIC1saWtlICd2aWN0b3J5LWltYWdlKicgfSkgfSBjYXRjaCB7fSB9CiAgICAgICAgaWYgKCRvaykgewogICAgICAgICAgICB0cnkgeyAmICRMLk1wU2NyaXB0IC1Ob21lICROb21lICo+JjEgfCBGb3JFYWNoLU9iamVjdCB7IFdyaXRlLU1wICRfIH0gfSBjYXRjaCB7IFdyaXRlLU1wICJmYWxob3U6ICQoJF8uRXhjZXB0aW9uLk1lc3NhZ2UpIiB9CiAgICAgICAgICAgIHJldHVybgogICAgICAgIH0KICAgICAgICBTdGFydC1TbGVlcCAtU2Vjb25kcyAyCiAgICB9CiAgICBXcml0ZS1NcCAnbyBqb2dvIG7Do28gY2FycmVnb3UgZW0gMTAgbWludXRvcyAob3UgZmVjaG91KTsgbXVsdGlwbGF5ZXIgbsOjbyBlbnRyb3UgbmVzdGEgc2Vzc8Ojby4nCiAgICByZXR1cm4KfQoKaWYgKCRFeGVjdXRhcikgewogICAgJEhvc3QuVUkuUmF3VUkuV2luZG93VGl0bGUgPSAnR1RBIFZJICh2aWN0b3J5KSDigJQgZGVpeGUgZXN0YSBqYW5lbGEgYWJlcnRhIGVucXVhbnRvIGpvZ2EnCiAgICAkciA9IFJlc29sdmUtT3Bjb2VzICRlbnRyYWRhOyAkYyA9IEdldC1DaGFtYWRhICRyLk9wY29lcwogICAgaWYgKC1ub3QgJFRva2VuKSB7ICRUb2tlbiA9IFtndWlkXTo6TmV3R3VpZCgpLlRvU3RyaW5nKCdOJykuU3Vic3RyaW5nKDAsIDgpOyAkbSA9IExvY2stUGxhY2EgJFRva2VuOyBpZiAoJG0pIHsgJG07IFJlYWQtSG9zdCAnRW50ZXIgcGFyYSBmZWNoYXInOyByZXR1cm4gfSB9CiAgICAkaW5pY2lvID0gR2V0LURhdGUKICAgIHRyeSB7CiAgICAgICAgaWYgKEdldC1Qcm9jZXNzIHZpY3RvcnkgLUVycm9yQWN0aW9uIFNpbGVudGx5Q29udGludWUpIHsgJ091dHJvIHZpY3RvcnkuZXhlIGFicml1IGFnb3JhOiBuw6NvIGFicm8gcG9yIGNpbWEuJzsgUmVhZC1Ib3N0ICdFbnRlciBwYXJhIGZlY2hhcic7IHJldHVybiB9CiAgICAgICAgRm9ybWF0LVNpbXVsYWNhbyAkcgogICAgICAgICcnCiAgICAgICAgaWYgKCRyLk9wY29lcy5Nb2RvIC1lcSAnbXVsdGlwbGF5ZXInKSB7CiAgICAgICAgICAgIFN0YXJ0LVByb2Nlc3MgcG93ZXJzaGVsbC5leGUgLVdpbmRvd1N0eWxlIEhpZGRlbiAtQXJndW1lbnRMaXN0IEAoJy1Ob1Byb2ZpbGUnLCAnLUV4ZWN1dGlvblBvbGljeScsICdCeXBhc3MnLCAnLUZpbGUnLCAiYCIkUFNDb21tYW5kUGF0aGAiIiwgJy1JbmpldGFyTXAnLCAnLVRva2VuJywgJFRva2VuLCAnLU5vbWUnLCAiYCIkKCRyLk9wY29lcy5Ob21lKWAiIikgfCBPdXQtTnVsbAogICAgICAgICAgICAiTXVsdGlwbGF5ZXI6IGVudHJhIHNvemluaG8gcXVhbmRvIG8gam9nbyBjYXJyZWdhciAocmVnaXN0cm8gZW0gJCgkTC5NcExvZykpLiIKICAgICAgICB9CiAgICAgICAgJHAgPSBAeyBTZW1UZWNsYXMgPSAkdHJ1ZTsgQ29tU29tID0gJGMuQ29tU29tOyBTZWd1bmRvcyA9IDE0NDAwOyBOb21lID0gJ2pvZ28tdXN1YXJpby1sYXVuY2hlcic7IENvbnNvbGUgPSAkYy5Db25zb2xlOyBFeGUgPSAkYy5FeGU7IEV4dHJhID0gJGMuRXh0cmE7IFByaW50ID0gQCgpIH0KICAgICAgICAmICRMLlRlc3RhciBAcAogICAgfSBmaW5hbGx5IHsgVW5sb2NrLVBsYWNhICRUb2tlbiB9CiAgICBpZiAoKChHZXQtRGF0ZSkgLSAkaW5pY2lvKS5Ub3RhbFNlY29uZHMgLWx0IDkwKSB7ICcnOyAnTyBqb2dvIGZlY2hvdSByw6FwaWRvIGRlbWFpcyDigJQgdmVqYSBhcyBtZW5zYWdlbnMgYWNpbWEuJzsgUmVhZC1Ib3N0ICdFbnRlciBwYXJhIGZlY2hhcicgfQogICAgcmV0dXJuCn0KCiMgPT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PSBqYW5lbGEKQWRkLVR5cGUgLUFzc2VtYmx5TmFtZSBTeXN0ZW0uV2luZG93cy5Gb3JtcywgU3lzdGVtLkRyYXdpbmcKW1N5c3RlbS5XaW5kb3dzLkZvcm1zLkFwcGxpY2F0aW9uXTo6RW5hYmxlVmlzdWFsU3R5bGVzKCkKJGNpbnphID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTEwLCAxMTAsIDExMCkKJGYgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkZvcm0KJGYuVGV4dCA9ICdHVEEgVkkg4oCUIHZpY3RvcnknOyAkZi5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDEwKTsgJGYuQXV0b1NjYWxlTW9kZSA9ICdEcGknCiRmLkNsaWVudFNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoNjAwLCA4MDApOyAkZi5Gb3JtQm9yZGVyU3R5bGUgPSAnRml4ZWRTaW5nbGUnOyAkZi5NYXhpbWl6ZUJveCA9ICRmYWxzZTsgJGYuU3RhcnRQb3NpdGlvbiA9ICdDZW50ZXJTY3JlZW4nCgpmdW5jdGlvbiBOZXctQ3RsKCR0aXBvLCAkcGFpLCAkeCwgJHksICR3LCAkaCwgJHRleHRvKSB7CiAgICAkYyA9IE5ldy1PYmplY3QgIlN5c3RlbS5XaW5kb3dzLkZvcm1zLiR0aXBvIjsgJGMuTG9jYXRpb24gPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlBvaW50KCR4LCAkeSkKICAgICRjLlNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoJHcsICRoKTsgaWYgKCRudWxsIC1uZSAkdGV4dG8pIHsgJGMuVGV4dCA9ICR0ZXh0byB9OyAkcGFpLkNvbnRyb2xzLkFkZCgkYyk7ICRjCn0KZnVuY3Rpb24gTmV3LURpY2EoJHBhaSwgJHgsICR5LCAkdywgJGggPSAyMCkgeyAkZCA9IE5ldy1DdGwgTGFiZWwgJHBhaSAkeCAkeSAkdyAkaCAnJzsgJGQuRm9yZUNvbG9yID0gJGNpbnphOyAkZC5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDguNSk7ICRkIH0KCiR0aXQgPSBOZXctQ3RsIExhYmVsICRmIDE2IDggNTYwIDM0ICdHVEEgVkkg4oCUIHZpY3RvcnknOyAkdGl0LkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTYsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQokbFBsYWNhID0gTmV3LUN0bCBMYWJlbCAkZiAxNiA0NCA1NzAgNDAgJyc7ICRsUGxhY2EuRm9yZUNvbG9yID0gJGNpbnphCiRzMCA9IEdldC1TdXBvcnRlCiRsUGxhY2EuVGV4dCA9IGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyAiUGxhY2EgZGUgdsOtZGVvOiAkKCRzY3JpcHQ6UGxhY2EuTm9tZSlgcmBuS2l0IGRlIHRlc3RlcyBkbyBwcm9qZXRvJChpZiAoJEwuVmVyc2FvKSB7IiwgdmVyc8OjbyAkKCRMLlZlcnNhbykifSkiIH0KICAgICAgICAgICAgICAgZWxzZSB7ICJQbGFjYSBkZSB2w61kZW86ICQoJHNjcmlwdDpQbGFjYS5Ob21lKWByYG5ETFNTOiAkKGlmICgkczAuRGxzcykgeydkaXNwb27DrXZlbCd9IGVsc2Ugeyduw6NvIOKAlCAnICsgJHMwLkRsc3NQb3JxdWV9KSAgwrcgIEdlcmHDp8OjbyBkZSBxdWFkcm9zOiAkKGlmICgkczAuRmcpIHskczAuRmdUaXBvfSBlbHNlIHsnbsOjbyDigJQgJyArICRzMC5GZ1BvcnF1ZX0pIiB9CgokdGFicyA9IE5ldy1DdGwgVGFiQ29udHJvbCAkZiAxMCA4OCA1ODAgNTM2ICRudWxsCiR0SiA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGFiUGFnZSAnSm9nYXInOyAkdEEgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlRhYlBhZ2UgJ0VudHJhciBuYSBmaWxhIGRlIHRlc3Rlcyc7ICR0TSA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGFiUGFnZSAnTXVsdGlwbGF5ZXInCiR0Q28gPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlRhYlBhZ2UgJ0NvbXBvbmVudGVzIG9wY2lvbmFpcycKJHRhYnMuVGFiUGFnZXMuQWRkUmFuZ2UoQCgkdEosICR0QSwgJHRNLCAkdENvKSk7IGZvcmVhY2ggKCR0IGluICR0SiwgJHRBLCAkdE0sICR0Q28pIHsgJHQuVXNlVmlzdWFsU3R5bGVCYWNrQ29sb3IgPSAkdHJ1ZSB9CiMgRGljYSBxdWUgdmlyYSBsaW5rIHBhcmEgYSBhYmEgQ29tcG9uZW50ZXMgb3BjaW9uYWlzIHF1YW5kbyBvIHRleHRvIGZhbGEgZGVsYS4KZnVuY3Rpb24gTmV3LURpY2FMaW5rKCRwYWksICR4LCAkeSwgJHcsICRoID0gMjApIHsKICAgICRkID0gTmV3LUN0bCBMaW5rTGFiZWwgJHBhaSAkeCAkeSAkdyAkaCAnJzsgJGQuRm9yZUNvbG9yID0gJGNpbnphOyAkZC5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDguNSkKICAgICRkLkFkZF9MaW5rQ2xpY2tlZCh7ICR0YWJzLlNlbGVjdGVkVGFiID0gJHRDbyB9KTsgJGQKfQpmdW5jdGlvbiBTZXQtRGljYUxpbmsoJGQsIFtzdHJpbmddJHQpIHsKICAgICRkLlRleHQgPSAkdDsgJGkgPSAkdC5JbmRleE9mKCdDb21wb25lbnRlcyBvcGNpb25haXMnKQogICAgaWYgKCRpIC1nZSAwKSB7ICRkLkxpbmtBcmVhID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5MaW5rQXJlYSgkaSwgMjEpIH0gZWxzZSB7ICRkLkxpbmtBcmVhID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5MaW5rQXJlYSgwLCAwKSB9Cn0KCiMgLS0tLSBhYmEgSm9nYXIgKG9ww6fDtWVzOyB2YWxlbSB0YW1iw6ltIHBhcmEgbyBtdWx0aXBsYXllciBubyBQQyBsb2NhbCkKJHBhaW5lbCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuUGFuZWw7ICRwYWluZWwuTG9jYXRpb24gPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlBvaW50KDAsIDApOyAkcGFpbmVsLlNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoNTcyLCA1MDQpOyAkdEouQ29udHJvbHMuQWRkKCRwYWluZWwpCiRkS2l0ID0gTmV3LURpY2EgJHBhaW5lbCA4IDQgNTU2IDM0CiMgTGluaGEgZG8gIlByZXBhcmFyIG8gam9nbyIgKHPDsyBQQyBsb2NhbCk6IGVzdGFkbyBkYSBtYXJjYSBwb3IgaGFzaCBkbyBleGUgKyBsaW5rIHF1ZSBhYnJlIGEgamFuZWxhIGRlIHByZXBhcm8uCiRkUHJlcCA9IE5ldy1DdGwgTGlua0xhYmVsICRwYWluZWwgOCAyIDU1NiAzNCAnJzsgJGRQcmVwLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgOC41KTsgJGRQcmVwLlZpc2libGUgPSAkTC5UaXBvIC1lcSAnbG9jYWwnCiRkUHJlcC5BZGRfTGlua0NsaWNrZWQoeyBTaG93LVByZXBhcmFyIH0pCiRkS2l0LlZpc2libGUgPSAkTC5UaXBvIC1lcSAna2l0JzsgJGRQcmVwLkJyaW5nVG9Gcm9udCgpCiRnQyA9IE5ldy1DdGwgR3JvdXBCb3ggJHBhaW5lbCA0IDM2IDU2MiAxMDIgJ0NvbnNvbGUgZSBjb250cm9sZXMnCiRyUyA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdDIDEyIDIyIDI1MCAyNCAnWGJveCBTZXJpZXMgUyDigJQgbWFpcyBsZXZlJwokclggPSBOZXctQ3RsIFJhZGlvQnV0dG9uICRnQyAyODAgMjIgMjcwIDI0ICdYYm94IFNlcmllcyBYIOKAlCBtYWlzIHBlc2FkbycKJGNNbmsgPSBOZXctQ3RsIENoZWNrQm94ICRnQyAxMiA0OCA1NDAgMjQgJ01vdXNlIGUgdGVjbGFkbycKJGRQZXJmaWwgPSBOZXctRGljYSAkZ0MgMTIgNzYgNTQwCiRnSSA9IE5ldy1DdGwgR3JvdXBCb3ggJHBhaW5lbCA0IDE0MiA1NjIgMTQ0ICdJbWFnZW0nCiRyUHIgPSBOZXctQ3RsIFJhZGlvQnV0dG9uICRnSSAxMiAyMiAyNzAgMjQgJ0VzY2FsYSBwcsOzcHJpYSAyLzMgKHJlY29tZW5kYWRvKScKJHJDaCA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdJIDEyIDQ4IDI3MCAyNCAnUmVzb2x1w6fDo28gY2hlaWEgKG1haXMgbsOtdGlkbyknCiRyUSAgPSBOZXctQ3RsIFJhZGlvQnV0dG9uICRnSSAyOTAgMjIgMjYyIDI0ICdETFNTIFF1YWxpZGFkZSAoTlZJRElBKScKJHJCICA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdJIDI5MCA0OCAyNjIgMjQgJ0RMU1MgRXF1aWxpYnJhZG8nCiRyRCAgPSBOZXctQ3RsIFJhZGlvQnV0dG9uICRnSSAyOTAgNzQgMjYyIDI0ICdETFNTIERlc2VtcGVuaG8gKG1haXMgZnBzKScKJGREbHNzID0gTmV3LURpY2FMaW5rICRnSSAxMiA5OCA1NDAKJGNSVCA9IE5ldy1DdGwgQ2hlY2tCb3ggJGdJIDEyIDExNiA1NDAgMjQgJ1JheSB0cmFjaW5nIOKAlCByZWZsZXhvcyBlIGx1eiBtYWlzIHJlYWxpc3RhcyAoYmVtIG1haXMgcGVzYWRvKScKJGdGID0gTmV3LUN0bCBHcm91cEJveCAkcGFpbmVsIDQgMjkwIDU2MiAxMDAgJ0dlcmHDp8OjbyBkZSBxdWFkcm9zJwokY0ZHID0gTmV3LUN0bCBDaGVja0JveCAkZ0YgMTIgMjIgNTQwIDI0ICdHZXJhciBxdWFkcm9zIDJ4IOKAlCBpbWFnZW0gbWFpcyBmbHVpZGEgKG8gY29udHJvbGUgc2VndWUgbm8gZnBzIHJlYWwpJwokY0ZEID0gTmV3LUN0bCBDaGVja0JveCAkZ0YgMzIgNDggNTIwIDI0ICdNb3N0cmFyIG5vIHTDrXR1bG8gZGEgamFuZWxhIG8gZnBzIHJlYWwgw5cgbyBmcHMgZ2VyYWRvJwokZEZHID0gTmV3LURpY2FMaW5rICRnRiAzMiA3MCA1MjAgMjgKJGdWID0gTmV3LUN0bCBHcm91cEJveCAkcGFpbmVsIDQgMzk0IDU2MiAxMDggJ1ZlcnPDo28gZG8gam9nbyBlIG91dHJvcycKJHJKICA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdWIDEyIDIyIDU0MCAyNCAkKGlmICgkTC5FeGVVbmljbykgeyAiVmVyc8OjbyDDum5pY2EgKCQoJEwuTm9tZVVuaWNvKSkg4oCUIHRvZGFzIGFzIG9ww6fDtWVzIG5vIG1lc21vIGpvZ28iIH0gZWxzZSB7ICJKb2fDoXZlbCAoJCgkTC5Ob21lSm9nYXZlbCkpIOKAlCBhIG1haXMgdGVzdGFkYSIgfSkKJHJEbCA9IE5ldy1DdGwgUmFkaW9CdXR0b24gJGdWIDEyIDQ4IDU0MCAyNCAkKGlmICgkTC5UaXBvIC1lcSAna2l0JykgeyAnQ29tIERMU1Mg4oCUIGV4cGVyaW1lbnRhbCcgfSBlbHNlaWYgKCRMLkV4ZVVuaWNvKSB7ICdDb20gRExTUzogbsOjbyBwcmVjaXNhLCBhIHZlcnPDo28gw7puaWNhIGrDoSB0ZW0nIH0gZWxzZSB7ICJDb20gRExTUyAoJChpZiAoJHNjcmlwdDpEbHNzKSB7JHNjcmlwdDpEbHNzLk5vbWV9IGVsc2Ugeyduw6NvIGVuY29udHJhZGEnfSkpIOKAlCBleHBlcmltZW50YWw7IGVzY29saGVyIERMU1MgdHJvY2Egc296aW5obyIgfSkKJGNDaCA9IE5ldy1DdGwgQ2hlY2tCb3ggJGdWIDEyIDc2IDI3MCAyNCAnQ2jDo28gYWx0ZXJuYXRpdm8gKGV4cGVyaW1lbnRhbCknCiRjQ2guRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkKJGNTb20gPSBOZXctQ3RsIENoZWNrQm94ICRnViAyOTAgNzYgMjYwIDI0ICdTb20gbGlnYWRvJwoKIyAtLS0tIGFiYSBBanVkYXIKJGxBakFwbyA9IE5ldy1DdGwgTGFiZWwgJHRBIDEwIDEwIDU1MiAyNCAkVHh0RmlsYUFwb2lvOyAkbEFqQXBvLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTAuNSwgW1N5c3RlbS5EcmF3aW5nLkZvbnRTdHlsZV06OkJvbGQpCiRsQWpUeHQgPSBOZXctQ3RsIExhYmVsICR0QSAxMCAzOCA1NTIgODAgJFR4dEFqdWRhCiRsQWpFbnYgPSBOZXctQ3RsIExhYmVsICR0QSAxMCAxMjIgNTUyIDEwMCAkVHh0QWp1ZGFFbnZpbzsgJGxBakVudi5Gb3JlQ29sb3IgPSAkY2luemEKJGJQYSA9IE5ldy1DdGwgQnV0dG9uICR0QSAxMCA0NDAgMjYwIDM0ICdQYXJhciBhZ29yYSAoZGVzY2FydGEgYSBtZWRpw6fDo28pJzsgJGJQYS5WaXNpYmxlID0gJGZhbHNlCiRsQWpLaXQgPSBOZXctQ3RsIExhYmVsICR0QSAxMCAyMjIgNTUyIDQ0ICRUeHRLaXRTZXJ2aWRvcjsgJGxBaktpdC5Gb3JlQ29sb3IgPSAkY2luemEKJGxBakVzdCA9IE5ldy1DdGwgTGFiZWwgJHRBIDEwIDI3NCA1NTIgMTIwICcnOyAkbEFqRXN0LkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTAsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQoKIyAtLS0tIGFiYSBNdWx0aXBsYXllcgpOZXctQ3RsIExhYmVsICR0TSAxMCAxNCAxNDAgMjQgJ1NldSBub21lIG5vIGpvZ286JyB8IE91dC1OdWxsCiR0Tm9tZSA9IE5ldy1DdGwgVGV4dEJveCAkdE0gMTUwIDExIDI1MCAyNiAnJzsgJHROb21lLk1heExlbmd0aCA9IDI0CiRkTm9tZSA9IE5ldy1EaWNhICR0TSAxNTAgNDAgNDAwCiRsTXBBdiA9IE5ldy1DdGwgTGFiZWwgJHRNIDEwIDY4IDU1MiA5NiAkVHh0UmVkZU1wOyAkbE1wQXYuRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkKJGxNcEV4ID0gTmV3LUN0bCBMYWJlbCAkdE0gMTAgMTcwIDU1MiA2NCAnRXhwZXJpbWVudGFsOiBvIG91dHJvIGpvZ2Fkb3IgYXBhcmVjZSBwYXJhIHZvY8OqIGNvbW8gbyBOUEMgbWFpcyBwcsOzeGltbywgZGVzbGl6YW5kbyBhdMOpIGEgcG9zacOnw6NvIHJlY2ViaWRhLCBzZW0gYW5pbWHDp8OjbyBwcsOzcHJpYS4gT3MgZG9pcyBwcmVjaXNhbSBlc3RhciBqb2dhbmRvIGFvIG1lc21vIHRlbXBvLicKJGxNcE9wID0gTmV3LUN0bCBMYWJlbCAkdE0gMTAgMjQwIDU1MiA2MCAnJzsgJGxNcE9wLkZvcmVDb2xvciA9ICRjaW56YQoKIyAtLS0tIGFiYSBDb21wb25lbnRlcyBvcGNpb25haXMKTmV3LUN0bCBMYWJlbCAkdENvIDEwIDggNTUyIDc4ICdQZcOnYXMgZG9zIGZhYnJpY2FudGVzIGRlIHBsYWNhIGRlIHbDrWRlbyBxdWUgbyBqb2dvIHVzYSBwYXJhIERMU1MgZSBnZXJhw6fDo28gZGUgcXVhZHJvcy4gRWxhcyBuw6NvIHbDqm0gY29tIG8gcHJvamV0bzogY2FkYSBQQyBiYWl4YSBhIHN1YSBjw7NwaWEgZGlyZXRvIGRhIGNvbnRhIG9maWNpYWwgZG8gZmFicmljYW50ZSwgc8OzIHF1YW5kbyB2b2PDqiBjbGljYSBlbSBCYWl4YXIgZSBhY2VpdGEgYSBsaWNlbsOnYSBkZWxlLiBBIHZlcnPDo28gw6kgZml4YTsgbyBhcnF1aXZvIGUgYSBhc3NpbmF0dXJhIGRpZ2l0YWwgc8OjbyBjb25mZXJpZG9zIGUsIHNlIGFsZ28gbsOjbyBiYXRlciwgbmFkYSBmaWNhIGluc3RhbGFkby4nIHwgT3V0LU51bGwKJENvVWkgPSBAe30KJHlDbyA9IDkwCmZvcmVhY2ggKCRwYWMgaW4gJFBhY290ZXMuVmFsdWVzKSB7CiAgICAkZyA9IE5ldy1DdGwgR3JvdXBCb3ggJHRDbyA0ICR5Q28gNTYyIDE2OCAiJCgkcGFjLk5vbWUpIOKAlCAkKCRwYWMuRmFicmljYW50ZSkiCiAgICAkbHMgPSBOZXctQ3RsIExhYmVsICRnIDEyIDI0IDUzOCA0MCAkcGFjLlNlcnZlCiAgICAkbGkgPSBOZXctQ3RsIExhYmVsICRnIDEyIDY2IDUzOCAyMiAiVmVyc8OjbyAkKCRwYWMuVmVyc2FvKSDCtyAkKCRwYWMuVGFtYW5obykiOyAkbGkuRm9yZUNvbG9yID0gJGNpbnphCiAgICAkbGUgPSBOZXctQ3RsIExhYmVsICRnIDEyIDkyIDM4MCA2NiAnJzsgJGxlLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgOS41LCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKICAgICRiYiA9IE5ldy1DdGwgQnV0dG9uICRnIDQwNCAxMTIgMTQ2IDQwICdCYWl4YXIuLi4nOyAkYmIuVGFnID0gJHBhYy5JZAogICAgJGJiLkFkZF9DbGljayh7IHBhcmFtKCRzLCAkZXYpIEludm9rZS1Cb3Rhb0JhaXhhciAkcy5UYWcgfSkKICAgICRDb1VpWyRwYWMuSWRdID0gQHsgRXN0YWRvID0gJGxlOyBCb3RhbyA9ICRiYiB9CiAgICAkeUNvICs9IDE3Ngp9CiRsQ29TdCA9IE5ldy1DdGwgTGFiZWwgJHRDbyAxMCA0NDQgNTUyIDQ4ICcnOyAkbENvU3QuRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkKCiMgVGVsYSBkZSBjb25zZW50aW1lbnRvIHBvciBwYWNvdGUuIERldm9sdmUgJHRydWUgc8OzIGNvbSAiTGkgZSBhY2VpdG8iIG1hcmNhZG8gZSBCYWl4YXIgY2xpY2Fkby4KZnVuY3Rpb24gU2hvdy1MaWNlbmNhKCRwYWMsICRlKSB7CiAgICAkZCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuRm9ybTsgJGQuVGV4dCA9ICJCYWl4YXIgJCgkcGFjLk5vbWUpIjsgJGQuRm9udCA9ICRmLkZvbnQ7ICRkLkF1dG9TY2FsZU1vZGUgPSAnRHBpJwogICAgJGQuQ2xpZW50U2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg1ODAsIDQzMCk7ICRkLkZvcm1Cb3JkZXJTdHlsZSA9ICdGaXhlZERpYWxvZyc7ICRkLk1heGltaXplQm94ID0gJGZhbHNlOyAkZC5NaW5pbWl6ZUJveCA9ICRmYWxzZTsgJGQuU3RhcnRQb3NpdGlvbiA9ICdDZW50ZXJQYXJlbnQnCiAgICAkdCA9IE5ldy1DdGwgTGFiZWwgJGQgMTYgMTIgNTQ4IDMwICJCYWl4YXIgY29tcG9uZW50ZSBkYSAkKCRwYWMuRmFicmljYW50ZSkiOyAkdC5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDEzLCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKICAgICR0eHQgPSAiRmFicmljYW50ZTogJCgkcGFjLkZhYnJpY2FudGUpYHJgbk8gcXVlIHNlcsOhIGJhaXhhZG86ICQoJHBhYy5Ob21lKSwgdmVyc8OjbyAkKCRwYWMuVmVyc2FvKWByYG5UYW1hbmhvOiAkKCRwYWMuVGFtYW5obylgcmBuRGUgb25kZTogJCgkcGFjLk9yaWdlbSlgcmBuUGFyYSBvbmRlOiAkKCRlLkRlc3Rpbm8pYHJgbmByYG4iICsKICAgICAgICAgICAiRXN0ZSBjb21wb25lbnRlIMOpIGRhICQoJHBhYy5GYWJyaWNhbnRlKSBlIHZlbSBjb20gYSBsaWNlbsOnYSBkZWxhLiBRdWVtIGFjZWl0YSBhIGxpY2Vuw6dhIMOpIHZvY8OqLCBwYXJhIG8gc2V1IFBDOyBvIHByb2pldG8gbsOjbyBhIGFjZWl0YSBwb3Igdm9jw6ogbmVtIHJlZGlzdHJpYnVpIGVzdGVzIGFycXVpdm9zLiIKICAgIE5ldy1DdGwgTGFiZWwgJGQgMTYgNDggNTQ4IDIwMCAkdHh0IHwgT3V0LU51bGwKICAgICRsbCA9IE5ldy1DdGwgTGlua0xhYmVsICRkIDE2IDI1NCA1NDggMjQgIkxlciBhIGxpY2Vuw6dhOiAkKCRwYWMuTGljZW5jYSkiCiAgICAkbGwuTGlua0FyZWEgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkxpbmtBcmVhKDE1LCAkcGFjLkxpY2VuY2EuTGVuZ3RoKQogICAgJGxsLkFkZF9MaW5rQ2xpY2tlZCh7IHRyeSB7IFN0YXJ0LVByb2Nlc3MgJHBhYy5MaWNlbmNhVXJsIH0gY2F0Y2gge30gfS5HZXROZXdDbG9zdXJlKCkpCiAgICAkbHUgPSBOZXctQ3RsIExhYmVsICRkIDE2IDI3OCA1NDggMzYgJHBhYy5MaWNlbmNhVXJsOyAkbHUuRm9yZUNvbG9yID0gJGNpbnphOyAkbHUuRm9udCA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuRm9udCgnU2Vnb2UgVUknLCA4LjUpCiAgICAkY2sgPSBOZXctQ3RsIENoZWNrQm94ICRkIDE2IDMxOCA1NDggNDAgIkxpIGUgYWNlaXRvIGEgJCgkcGFjLkxpY2VuY2EpIgogICAgJGJPayA9IE5ldy1DdGwgQnV0dG9uICRkIDE2IDM3MiAyMDAgNDQgJ0JhaXhhcic7ICRiT2suRW5hYmxlZCA9ICRmYWxzZQogICAgJGJObyA9IE5ldy1DdGwgQnV0dG9uICRkIDIyOCAzNzIgMTUwIDQ0ICdDYW5jZWxhcicKICAgICRjay5BZGRfQ2hlY2tlZENoYW5nZWQoeyAkYk9rLkVuYWJsZWQgPSAkY2suQ2hlY2tlZCB9LkdldE5ld0Nsb3N1cmUoKSkKICAgICRiT2suQWRkX0NsaWNrKHsgJGQuRGlhbG9nUmVzdWx0ID0gJ09LJzsgJGQuQ2xvc2UoKSB9LkdldE5ld0Nsb3N1cmUoKSk7ICRiTm8uQWRkX0NsaWNrKHsgJGQuQ2xvc2UoKSB9LkdldE5ld0Nsb3N1cmUoKSkKICAgICRkLkNhbmNlbEJ1dHRvbiA9ICRiTm8KICAgICgkZC5TaG93RGlhbG9nKCRmKSAtZXEgJ09LJykgLWFuZCAkY2suQ2hlY2tlZAp9CmZ1bmN0aW9uIEludm9rZS1Cb3Rhb0JhaXhhcihbc3RyaW5nXSRpZCkgewogICAgJHNjcmlwdDpQYWNDYWNoZSA9ICRudWxsOyAkZSA9IChHZXQtRXN0YWRvUGFjb3RlcylbJGlkXTsgJHBhYyA9ICRQYWNvdGVzWyRpZF0KICAgIGlmICgkZS5BcGxpY2EgLW9yIC1ub3QgJGUuUG9kZSAtb3IgJHNjcmlwdDpCYWl4YW5kbykgeyBVcGRhdGUtSmFuZWxhICRudWxsOyByZXR1cm4gfQogICAgaWYgKC1ub3QgKFNob3ctTGljZW5jYSAkcGFjICRlKSkgeyAkbENvU3QuVGV4dCA9ICdOYWRhIGZvaSBiYWl4YWRvIChsaWNlbsOnYSBuw6NvIGFjZWl0YSkuJzsgcmV0dXJuIH0KICAgICRtID0gU3RhcnQtQmFpeGFyICRpZAogICAgJGxDb1N0LlRleHQgPSBpZiAoJG0pIHsgJG0gfSBlbHNlIHsgIkJhaXhhbmRvICQoJHBhYy5Ob21lKSBkZSAkKCRwYWMuT3JpZ2VtLlNwbGl0KCcsJylbMF0pLi4uIiB9CiAgICBVcGRhdGUtSmFuZWxhICRudWxsCn0KCiRsUmVzID0gTmV3LUN0bCBMYWJlbCAkZiAxNiA2MzAgNTcwIDg0ICcnOyAkbFJlcy5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYig0MCwgNDAsIDQwKQokYkogPSBOZXctQ3RsIEJ1dHRvbiAkZiAxNiA3MTggNDAwIDUyICdKT0dBUic7ICRiSi5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDE1LCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKJGJKLkJhY2tDb2xvciA9IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDMwLCAxNDAsIDYwKTsgJGJKLkZvcmVDb2xvciA9IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OldoaXRlOyAkYkouRmxhdFN0eWxlID0gJ0ZsYXQnCiRiUyA9IE5ldy1DdGwgQnV0dG9uICRmIDQyOCA3MTggMTU2IDUyICdTw7MgbW9zdHJhciBvIGNvbWFuZG8nCiRsU3QgPSBOZXctQ3RsIExhYmVsICRmIDE2IDc3NCA1NzAgMjIgJyc7ICRsU3QuRm9yZUNvbG9yID0gW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkKCiR0dCA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVG9vbFRpcDsgJHR0LkF1dG9Qb3BEZWxheSA9IDE1MDAwCiR0dC5TZXRUb29sVGlwKCRyUHIsICdPIHVwc2NhbGVyIGRvIHByw7NwcmlvIGpvZ28gZGVzZW5oYSBhIDIvMyBkYSByZXNvbHXDp8OjbyBlIGFtcGxpYS4gw4kgbyBwYWRyw6NvIGRhIGpvZ8OhdmVsLicpCiR0dC5TZXRUb29sVGlwKCRyQ2gsICdTZW0gcmVkdcOnw6NvIGRlIGVzY2FsYTogaW1hZ2VtIG1haXMgbsOtdGlkYSwgZnBzIG1lbm9yLicpCiR0dC5TZXRUb29sVGlwKCRyUSwgJ0RMU1MgZGEgTlZJRElBIGRlc2VuaGFuZG8gYSAyLzMgZGEgcmVzb2x1w6fDo28uIFVzYSBhIHZlcnPDo28gY29tIERMU1MgKGV4cGVyaW1lbnRhbCkuJykKJHR0LlNldFRvb2xUaXAoJHJCLCAnRExTUyBkZXNlbmhhbmRvIGEgfjU4JSBkYSByZXNvbHXDp8Ojby4nKQokdHQuU2V0VG9vbFRpcCgkckQsICdETFNTIGRlc2VuaGFuZG8gYSAxLzIgZGEgcmVzb2x1w6fDo286IG1haXMgZnBzLCBpbWFnZW0gbWFpcyBtb2xlLicpCiR0dC5TZXRUb29sVGlwKCRjUlQsICdMaWdhIG9zIHNoYWRlcnMgZGUgcmF5IHRyYWNpbmcgcXVlIGEgcmVjZWl0YSBub3JtYWwgY29ydGEuIE11aXRvIG1haXMgcGVzYWRvLicpCiR0dC5TZXRUb29sVGlwKCRjRkcsICdDcmlhIHVtIHF1YWRybyBleHRyYSBlbnRyZSBjYWRhIGRvaXM6IGRvYnJhIG8gZnBzIG1vc3RyYWRvLiBSVFggNDAvNTA6IG8gZGEgTlZJRElBOyBvdXRyYXMgUlRYOiBvIEZTUiAzIGRhIEFNRC4nKQokdHQuU2V0VG9vbFRpcCgkY0NoLCAnRVhQRVJJTUVOVEFMLCBzw7MgbmVzdGUgUEMgKG51bmNhIG5vIGtpdCk6IFZJQ1RPUllfUkVNQVBfU1lOQz0wLCBwYXJhIG8gY2jDo28gcXVlIHNvbWUgYW8gYW5kYXIgbXVpdG8uIFJpc2NvIG1lZGlkbzogcG9kZSBwZXJkZXIgYSBwbGFjYSBkZSB2w61kZW8gbmEgZW50cmFkYSBkbyBtdW5kbyAoMzQgZGUgMTE1IHZlemVzIHNlbSBvIHN5bmMsIGVtIG91dHJvIGZvcmspIGUgZmF6IGRlY2FscXVlcyBwaXNjYXJlbS4gRGVpeGUgZGVzbGlnYWRvLiBBIGNvcnJlw6fDo28gZGVmaW5pdGl2YSAoVklDVE9SWV9SRU1BUF9TWU5DX01TKSB2aXJhIHBhZHLDo28gcXVhbmRvIGVudHJhciBuYSBidWlsZCDDum5pY2EuJykKJHR0LlNldFRvb2xUaXAoJGNNbmssICdKb2dhIGNvbSBtb3VzZSBlIHRlY2xhZG8gZW0gdmV6IGRlIGNvbnRyb2xlICh0ZWNsYXMgbm8gYXJxdWl2byBkZSB0ZWNsYXMgZGVzdGUgUEMpLiBDb20gaXN0byBsaWdhZG8gbyBjdXJzb3IgZmljYSBwcmVzbyBuYSBqYW5lbGEgZG8gam9nbzsgQWx0LVRhYiBzb2x0YS4nKQokdHQuU2V0VG9vbFRpcCgkY1NvbSwgJ0Rlc2xpZ2FkbzogbyBqb2dvIGFicmUgbXVkbyAoc8OzIGVsZSwgbm8gbWl4ZXIgZG8gV2luZG93cykuJykKCiRzY3JpcHQ6b2N1cGFkbyA9ICRmYWxzZQpmdW5jdGlvbiBHZXQtTW9kb0FiYSB7IHN3aXRjaCAoJHRhYnMuU2VsZWN0ZWRJbmRleCkgeyAxIHsgJ2FqdWRhcicgfSAyIHsgJ211bHRpcGxheWVyJyB9IDMgeyAnY29tcG9uZW50ZXMnIH0gZGVmYXVsdCB7ICdqb2dhcicgfSB9IH0KZnVuY3Rpb24gR2V0LURhSmFuZWxhIHsKICAgICRvID0gW29yZGVyZWRdQHt9CiAgICAkby5Nb2RvID0gR2V0LU1vZG9BYmEKICAgICRvLkNvbnNvbGUgPSBpZiAoJHJYLkNoZWNrZWQpIHsgJ1gnIH0gZWxzZSB7ICdTJyB9CiAgICAkby5SVCA9IGlmICgkY1JULkNoZWNrZWQpIHsgJzEnIH0gZWxzZSB7ICcwJyB9CiAgICAkby5VcHNjYWxpbmcgPSBpZiAoJHJDaC5DaGVja2VkKSB7ICdjaGVpYScgfSBlbHNlaWYgKCRyUS5DaGVja2VkKSB7ICdxdWFsaXR5JyB9IGVsc2VpZiAoJHJCLkNoZWNrZWQpIHsgJ2JhbGFuY2VkJyB9IGVsc2VpZiAoJHJELkNoZWNrZWQpIHsgJ3BlcmZvcm1hbmNlJyB9IGVsc2UgeyAncHJvcHJpYScgfQogICAgJG8uRkcgPSBpZiAoJGNGRy5DaGVja2VkKSB7ICcxJyB9IGVsc2UgeyAnMCcgfQogICAgJG8uRkdEZWJ1ZyA9IGlmICgkY0ZELkNoZWNrZWQpIHsgJzEnIH0gZWxzZSB7ICcwJyB9CiAgICAkby5Tb20gPSBpZiAoJGNTb20uQ2hlY2tlZCkgeyAnMScgfSBlbHNlIHsgJzAnIH0KICAgICRvLkJ1aWxkID0gaWYgKCRyRGwuQ2hlY2tlZCkgeyAnZGxzcycgfSBlbHNlIHsgJ2pvZ2F2ZWwnIH0KICAgICRvLkNoYW8gPSBpZiAoJGNDaC5DaGVja2VkKSB7ICcxJyB9IGVsc2UgeyAnMCcgfQogICAgJG8uTW5rID0gaWYgKCRjTW5rLkNoZWNrZWQpIHsgJzEnIH0gZWxzZSB7ICcwJyB9CiAgICAkby5Ob21lID0gJHROb21lLlRleHQuVHJpbSgpCiAgICAkbwp9CmZ1bmN0aW9uIFNldC1OYUphbmVsYSgkbykgewogICAgJHJTLkNoZWNrZWQgPSAkby5Db25zb2xlIC1uZSAnWCc7ICRyWC5DaGVja2VkID0gJG8uQ29uc29sZSAtZXEgJ1gnOyAkY1JULkNoZWNrZWQgPSAkby5SVCAtZXEgJzEnCiAgICAkclByLkNoZWNrZWQgPSAkby5VcHNjYWxpbmcgLWVxICdwcm9wcmlhJzsgJHJDaC5DaGVja2VkID0gJG8uVXBzY2FsaW5nIC1lcSAnY2hlaWEnCiAgICAkclEuQ2hlY2tlZCA9ICRvLlVwc2NhbGluZyAtZXEgJ3F1YWxpdHknOyAkckIuQ2hlY2tlZCA9ICRvLlVwc2NhbGluZyAtZXEgJ2JhbGFuY2VkJzsgJHJELkNoZWNrZWQgPSAkby5VcHNjYWxpbmcgLWVxICdwZXJmb3JtYW5jZScKICAgICRjRkcuQ2hlY2tlZCA9ICRvLkZHIC1lcSAnMSc7ICRjRkQuQ2hlY2tlZCA9ICRvLkZHRGVidWcgLWVxICcxJzsgJGNTb20uQ2hlY2tlZCA9ICRvLlNvbSAtZXEgJzEnCiAgICAkckouQ2hlY2tlZCA9ICRvLkJ1aWxkIC1uZSAnZGxzcyc7ICRyRGwuQ2hlY2tlZCA9ICRvLkJ1aWxkIC1lcSAnZGxzcyc7ICRjQ2guQ2hlY2tlZCA9ICRvLkNoYW8gLWVxICcxJwogICAgJGNNbmsuQ2hlY2tlZCA9ICRvLk1uayAtZXEgJzEnCn0KZnVuY3Rpb24gVXBkYXRlLUphbmVsYSgkcXVlbSkgewogICAgaWYgKCRzY3JpcHQ6b2N1cGFkbykgeyByZXR1cm4gfTsgJHNjcmlwdDpvY3VwYWRvID0gJHRydWUKICAgIHRyeSB7CiAgICAgICAgJHMgPSBHZXQtU3Vwb3J0ZQogICAgICAgIGlmICgkcXVlbSAtZXEgJHJKIC1hbmQgJHJKLkNoZWNrZWQgLWFuZCAoJHJRLkNoZWNrZWQgLW9yICRyQi5DaGVja2VkIC1vciAkckQuQ2hlY2tlZCkpIHsgJHJQci5DaGVja2VkID0gJHRydWUgfSAgICMgejMyIG7Do28gdGVtIERMU1MKICAgICAgICAkciA9IFJlc29sdmUtT3Bjb2VzIChHZXQtRGFKYW5lbGEpCiAgICAgICAgU2V0LU5hSmFuZWxhICRyLk9wY29lcwogICAgICAgICRraXQgPSAkTC5UaXBvIC1lcSAna2l0JwogICAgICAgIGZvcmVhY2ggKCRnIGluICRnQywgJGdJLCAkZ0YsICRnVikgeyAkZy5WaXNpYmxlID0gLW5vdCAka2l0IH0gICAjIG5vIGtpdCBhIGJ1aWxkIGUgYXMgdmFyacOhdmVpcyB2w6ptIGRvIHNlcnZpZG9yCiAgICAgICAgJGRLaXQuVGV4dCA9IGlmICgka2l0KSB7ICJWZXJzw6NvIHBhcmEgam9nYXI6IGRlZmluaWRhIHBvciBxdWVtIG9yZ2FuaXphIG9zIHRlc3Rlcy4gTyBraXQgYmFpeGEsIGNvbmZlcmUgKGhhc2ggZSBhc3NpbmF0dXJhKSBlIGFicmUgY29tIGFzIGNvbmZpZ3VyYcOnw7VlcyBjZXJ0YXMgcGFyYSBlc3RlIFBDLmByYG5gcmBuJFR4dEtpdFNlcnZpZG9yIiB9IGVsc2UgeyAnJyB9CiAgICAgICAgaWYgKCRraXQpIHsgJGRLaXQuU2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg1NTYsIDIwMCk7ICRkS2l0LkZvbnQgPSAkZi5Gb250OyAkZEtpdC5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYig0MCwgNDAsIDQwKSB9CiAgICAgICAgZm9yZWFjaCAoJGMgaW4gJHJRLCAkckIsICRyRCkgeyAkYy5FbmFibGVkID0gJHMuRGxzcyB9CiAgICAgICAgU2V0LURpY2FMaW5rICRkRGxzcyAkKGlmICgkcy5EbHNzIC1vciAka2l0KSB7ICcnIH0gZWxzZSB7ICJETFNTIGluZGlzcG9uw612ZWw6ICQoJHMuRGxzc1BvcnF1ZSkuIiB9KQogICAgICAgICRyRGwuRW5hYmxlZCA9IFtib29sXSRzY3JpcHQ6RGxzcyAtYW5kIC1ub3QgJEwuRXhlVW5pY28KICAgICAgICAkbWYgPSBHZXQtTW5rRmFsdGEKICAgICAgICAkY01uay5FbmFibGVkID0gLW5vdCAkbWYKICAgICAgICAkY01uay5UZXh0ID0gaWYgKCRtZikgeyAiTW91c2UgZSB0ZWNsYWRvIOKAlCAkbWYiIH0gZWxzZSB7ICdNb3VzZSBlIHRlY2xhZG8gKG8gY3Vyc29yIGZpY2EgcHJlc28gbm8gam9nbzsgQWx0LVRhYiBzb2x0YSknIH0KICAgICAgICAkZWhEbHNzID0gJHIuT3Bjb2VzLlVwc2NhbGluZyAtaW4gJ3F1YWxpdHknLCdiYWxhbmNlZCcsJ3BlcmZvcm1hbmNlJwogICAgICAgICRjRkcuRW5hYmxlZCA9ICRzLkZnIC1hbmQgJGVoRGxzcwogICAgICAgICRjRkQuRW5hYmxlZCA9ICRjRkcuRW5hYmxlZCAtYW5kICRjRkcuQ2hlY2tlZAogICAgICAgIFNldC1EaWNhTGluayAkZEZHICQoaWYgKCRraXQpIHsgJycgfSBlbHNlaWYgKC1ub3QgJHMuRmcpIHsgIkluZGlzcG9uw612ZWw6ICQoJHMuRmdQb3JxdWUpLiIgfSBlbHNlaWYgKC1ub3QgJGVoRGxzcykgeyAnRXNjb2xoYSB1bSBtb2RvIERMU1MgcGFyYSBsaWJlcmFyLicgfSBlbHNlIHsgIk5lc3RhIHBsYWNhOiAkKCRzLkZnVGlwbykiIH0pCiAgICAgICAgJGNDaC5FbmFibGVkID0gJHIuT3Bjb2VzLkJ1aWxkIC1lcSAnZGxzcycgLW9yIFtib29sXSRMLkV4ZVVuaWNvCiAgICAgICAgaWYgKCRMLlRpcG8gLWVxICdsb2NhbCcpIHsKICAgICAgICAgICAgIyBwcmVwYXJvIGRvIGV4ZSBxdWUgdmFpIHJvZGFyIGNvbSBlc3RhcyBvcMOnw7VlcyAobWFyY2EgcG9yIGhhc2gpICsgcGVyZmlsIHN1Z2VyaWRvCiAgICAgICAgICAgICRjYyA9IEdldC1DaGFtYWRhICRyLk9wY29lczsgJHBlID0gR2V0LVByZXBhcm8gJGNjLkV4ZSAkY2MuQnVpbGQKICAgICAgICAgICAgJHRwID0gR2V0LVRleHRvUHJlcGFybyAkcGU7ICRsayA9IGlmICgtbm90ICRwZS5Qb2RlKSB7ICcnIH0gZWxzZWlmICgkcGUuRmVpdG8pIHsgJ1ByZXBhcmFyIGRlIG5vdm8nIH0gZWxzZSB7ICdQcmVwYXJhciBvIGpvZ28uLi4nIH0KICAgICAgICAgICAgJGRQcmVwLlRleHQgPSBpZiAoJGxrKSB7ICIkdHAgICRsayIgfSBlbHNlIHsgJHRwIH0KICAgICAgICAgICAgJGRQcmVwLkxpbmtBcmVhID0gaWYgKCRsaykgeyBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkxpbmtBcmVhKCgkdHAuTGVuZ3RoICsgMiksICRsay5MZW5ndGgpIH0gZWxzZSB7IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuTGlua0FyZWEoMCwgMCkgfQogICAgICAgICAgICAkZFByZXAuRm9yZUNvbG9yID0gaWYgKCRwZS5GZWl0bykgeyBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigzMCwgMTIwLCA1MCkgfSBlbHNlIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkgfQogICAgICAgICAgICAkZFBlcmZpbC5UZXh0ID0gR2V0LVRleHRvUGVyZmlsCiAgICAgICAgfQogICAgICAgICMgbXVsdGlwbGF5ZXIKICAgICAgICAkbXBGYWx0YSA9IEdldC1NcEZhbHRhCiAgICAgICAgJHROb21lLkVuYWJsZWQgPSAtbm90ICRtcEZhbHRhCiAgICAgICAgJGROb21lLlRleHQgPSBpZiAoJG1wRmFsdGEpIHsgIkluZGlzcG9uw612ZWw6ICRtcEZhbHRhLiIgfSBlbHNlaWYgKCRyLk9wY29lcy5Ob21lIC1ub3RtYXRjaCAkUmVnZXhOb21lKSB7ICdMZXRyYXMgc2VtIGFjZW50bywgbsO6bWVyb3MsIGVzcGHDp28sIF8gb3UgLSAoYXTDqSAyNCkuJyB9IGVsc2UgeyAnw4kgbyBub21lIHF1ZSBvcyBvdXRyb3Mgam9nYWRvcmVzIHZlZW0uJyB9CiAgICAgICAgJGxNcE9wLlRleHQgPSBpZiAoJGtpdCkgeyAkVHh0S2l0U2Vydmlkb3IgfSBlbHNlIHsgJ1VzYSBhIHZlcnPDo28gZSBhcyBvcMOnw7VlcyBlc2NvbGhpZGFzIG5hIGFiYSBKb2dhci4nIH0KICAgICAgICAjIGFqdWRhcgogICAgICAgICRlID0gR2V0LUVzdGFkb0FqdWRhCiAgICAgICAgJGxBakVzdC5UZXh0ID0gaWYgKC1ub3QgJGUuRGlzcG9uaXZlbCkgeyAiSW5kaXNwb27DrXZlbCBuZXN0ZSBQQzogJCgkZS5Qb3JxdWUpLiIgfSBlbHNlIHsgIkFnb3JhOiAkKCRlLlRleHRvKSIgfQogICAgICAgICRiUGEuVmlzaWJsZSA9ICRlLkRpc3Bvbml2ZWwgLWFuZCAkZS5Qb2RlUGFyYXJBZ29yYQogICAgICAgICMgY29tcG9uZW50ZXMgKGEgY29uZmVyw6puY2lhIGN1c3RhIH4xIHM6IHPDsyBxdWFuZG8gYSBhYmEgZXN0w6EgYWJlcnRhIG91IGrDoSBow6EgZXN0YWRvIGd1YXJkYWRvKQogICAgICAgIGlmICgkci5PcGNvZXMuTW9kbyAtZXEgJ2NvbXBvbmVudGVzJyAtb3IgJHNjcmlwdDpQYWNDYWNoZSkgewogICAgICAgICAgICAkcHMgPSBHZXQtRXN0YWRvUGFjb3RlcwogICAgICAgICAgICBmb3JlYWNoICgkcGFjIGluICRQYWNvdGVzLlZhbHVlcykgewogICAgICAgICAgICAgICAgJHBlID0gJHBzWyRwYWMuSWRdOyAkdSA9ICRDb1VpWyRwYWMuSWRdCiAgICAgICAgICAgICAgICAkdS5Fc3RhZG8uVGV4dCA9IEdldC1UZXh0b1BhY290ZSAkcGFjICRwZQogICAgICAgICAgICAgICAgJHUuRXN0YWRvLkZvcmVDb2xvciA9IGlmICgkcGUuRXN0YWRvIC1lcSAnb2snIC1hbmQgLW5vdCAkcGUuQXBsaWNhKSB7IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDMwLCAxMjAsIDUwKSB9IGVsc2VpZiAoJHBlLkFwbGljYSkgeyAkY2luemEgfSBlbHNlIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMTcwLCA2MCwgMCkgfQogICAgICAgICAgICAgICAgJHUuQm90YW8uVGV4dCA9IGlmICgkc2NyaXB0OkJhaXhhbmRvIC1hbmQgJHNjcmlwdDpCYWl4YW5kby5JZCAtZXEgJHBhYy5JZCkgeyAnQmFpeGFuZG8uLi4nIH0gZWxzZWlmICgkcGUuRXN0YWRvIC1lcSAnb2snKSB7ICdJbnN0YWxhZG8nIH0gZWxzZWlmICgkcGUuRXN0YWRvIC1lcSAnaW52YWxpZG8nKSB7ICdCYWl4YXIgZGUgbm92by4uLicgfSBlbHNlIHsgJ0JhaXhhci4uLicgfQogICAgICAgICAgICAgICAgJHUuQm90YW8uRW5hYmxlZCA9ICgtbm90ICRzY3JpcHQ6QmFpeGFuZG8pIC1hbmQgKC1ub3QgJHBlLkFwbGljYSkgLWFuZCAkcGUuUG9kZSAtYW5kICRwZS5Fc3RhZG8gLW5lICdvaycKICAgICAgICAgICAgfQogICAgICAgIH0KICAgICAgICAjIGJvdMOjbyBlIHJlc3VtbwogICAgICAgIHN3aXRjaCAoJHIuT3Bjb2VzLk1vZG8pIHsKICAgICAgICAgICAgJ2FqdWRhcicgICAgICB7ICRiSi5UZXh0ID0gaWYgKC1ub3QgJGUuRGlzcG9uaXZlbCkgeyAnSU5ESVNQT07DjVZFTCcgfSBlbHNlIHsgc3dpdGNoICgkZS5BY2FvKSB7ICdlbnRyYXInIHsgJ0VOVFJBUiBOQSBGSUxBJyB9ICdzYWlyJyB7ICdTQUlSIERBIEZJTEEnIH0gJ2NvbnRpbnVhcicgeyAnQ09OVElOVUFSIE5BIEZJTEEnIH0gZGVmYXVsdCB7ICdQQVJBTkRPLi4uJyB9IH0gfQogICAgICAgICAgICAgICAgICAgICAgICAgICAgJGJKLkVuYWJsZWQgPSAkZS5EaXNwb25pdmVsIC1hbmQgW2Jvb2xdJGUuQWNhbyB9CiAgICAgICAgICAgICdtdWx0aXBsYXllcicgeyAkYkouVGV4dCA9ICdFTlRSQVIgTk8gTVVMVElQTEFZRVInOyAkYkouRW5hYmxlZCA9ICgtbm90ICRtcEZhbHRhKSAtYW5kICgkci5PcGNvZXMuTm9tZSAtbWF0Y2ggJFJlZ2V4Tm9tZSkgfQogICAgICAgICAgICAnY29tcG9uZW50ZXMnIHsgJGJKLlRleHQgPSAnVk9MVEFSIFBBUkEgSk9HQVInOyAkYkouRW5hYmxlZCA9ICR0cnVlIH0KICAgICAgICAgICAgZGVmYXVsdCAgICAgICB7ICRiSi5UZXh0ID0gJ0pPR0FSJzsgJGJKLkVuYWJsZWQgPSAkdHJ1ZSB9CiAgICAgICAgfQogICAgICAgICRiSi5CYWNrQ29sb3IgPSBpZiAoJGJKLkVuYWJsZWQpIHsgW1N5c3RlbS5EcmF3aW5nLkNvbG9yXTo6RnJvbUFyZ2IoMzAsIDE0MCwgNjApIH0gZWxzZSB7IFtTeXN0ZW0uRHJhd2luZy5Db2xvcl06OkZyb21BcmdiKDE1MCwgMTUwLCAxNTApIH0KICAgICAgICAkbFJlcy5UZXh0ID0gR2V0LVJlc3VtbyAkcgogICAgfSBmaW5hbGx5IHsgJHNjcmlwdDpvY3VwYWRvID0gJGZhbHNlIH0KfQoKU2V0LU5hSmFuZWxhICRlbnRyYWRhOyAkdE5vbWUuVGV4dCA9ICRlbnRyYWRhLk5vbWUKJHRhYnMuU2VsZWN0ZWRJbmRleCA9IHN3aXRjaCAoJGVudHJhZGEuTW9kbykgeyAnYWp1ZGFyJyB7IDEgfSAnbXVsdGlwbGF5ZXInIHsgMiB9ICdjb21wb25lbnRlcycgeyAzIH0gZGVmYXVsdCB7IDAgfSB9CmZvcmVhY2ggKCRjIGluICRyUywgJHJYLCAkclByLCAkckNoLCAkclEsICRyQiwgJHJELCAkckosICRyRGwpIHsgJGMuQWRkX0NoZWNrZWRDaGFuZ2VkKHsgcGFyYW0oJHMsICRlKSBpZiAoJHMuQ2hlY2tlZCkgeyBVcGRhdGUtSmFuZWxhICRzIH0gfSkgfQpmb3JlYWNoICgkYyBpbiAkY1JULCAkY0ZHLCAkY0ZELCAkY0NoLCAkY1NvbSwgJGNNbmspIHsgJGMuQWRkX0NoZWNrZWRDaGFuZ2VkKHsgcGFyYW0oJHMsICRlKSBVcGRhdGUtSmFuZWxhICRzIH0pIH0KJHROb21lLkFkZF9UZXh0Q2hhbmdlZCh7IFVwZGF0ZS1KYW5lbGEgJHROb21lIH0pCiR0YWJzLkFkZF9TZWxlY3RlZEluZGV4Q2hhbmdlZCh7ICRsU3QuVGV4dCA9ICcnOyBpZiAoKEdldC1Nb2RvQWJhKSAtZXEgJ2NvbXBvbmVudGVzJyAtYW5kIC1ub3QgJHNjcmlwdDpCYWl4YW5kbykgeyAkc2NyaXB0OlBhY0NhY2hlID0gJG51bGwgfTsgVXBkYXRlLUphbmVsYSAkdGFicyB9KQokcmVsb2dpbyA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGltZXI7ICRyZWxvZ2lvLkludGVydmFsID0gNDAwMAokc2NyaXB0OlByb2NBYnJpciA9ICRudWxsOyAkc2NyaXB0OkJhaXhhbmRvID0gJG51bGw7ICRzY3JpcHQ6UGFjQ2FjaGUgPSAkbnVsbAokcmVsb2dpby5BZGRfVGljayh7CiAgICBpZiAoJHNjcmlwdDpCYWl4YW5kbyAtYW5kICRzY3JpcHQ6QmFpeGFuZG8uUHJvYy5IYXNFeGl0ZWQpIHsgICAjIGZpbSBkbyBkb3dubG9hZCBkZSB1bSBjb21wb25lbnRlCiAgICAgICAgJG0gPSBDb21wbGV0ZS1CYWl4YXI7ICRsQ29TdC5UZXh0ID0gJG07IFVwZGF0ZS1KYW5lbGEgJG51bGwKICAgICAgICAkb2sgPSAkbSAtbGlrZSAnKmluc3RhbGFkbyBlIGNvbmZlcmlkbyonCiAgICAgICAgW3ZvaWRdW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCRtLCAnR1RBIFZJIOKAlCBjb21wb25lbnRlcyBvcGNpb25haXMnLCAnT0snLCAkKGlmICgkb2spIHsnSW5mb3JtYXRpb24nfSBlbHNlIHsnV2FybmluZyd9KSkKICAgICAgICByZXR1cm4KICAgIH0KICAgIGlmICgkc2NyaXB0OlByb2NBYnJpciAtYW5kICRzY3JpcHQ6UHJvY0FicmlyLkhhc0V4aXRlZCkgeyAgICMgcmVzdWx0YWRvIGRhIGluc2NyacOnw6NvIHNlbSBjb252aXRlCiAgICAgICAgJGMgPSAkc2NyaXB0OlByb2NBYnJpci5FeGl0Q29kZTsgJHNjcmlwdDpQcm9jQWJyaXIgPSAkbnVsbDsgJHNjcmlwdDpFc3RhZG9DYWNoZSA9ICRudWxsCiAgICAgICAgJGxTdC5UZXh0ID0gR2V0LVRleHRvQWJyaXIgJGM7IFVwZGF0ZS1KYW5lbGEgJG51bGwKICAgICAgICBpZiAoJGMgLW5lIDApIHsgW3ZvaWRdW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KChHZXQtVGV4dG9BYnJpciAkYyksICdHVEEgVkkg4oCUIGZpbGEgZGUgdGVzdGVzJywgJ09LJywgJChpZiAoJGMgLWVxIDUpIHsnSW5mb3JtYXRpb24nfSBlbHNlIHsnV2FybmluZyd9KSkgfQogICAgICAgIHJldHVybgogICAgfQogICAgaWYgKChHZXQtTW9kb0FiYSkgLWVxICdhanVkYXInIC1hbmQgJEwuVGlwbyAtZXEgJ2tpdCcpIHsgVXBkYXRlLUphbmVsYSAkbnVsbCB9Cn0pOyAkcmVsb2dpby5TdGFydCgpClVwZGF0ZS1KYW5lbGEgJG51bGwKCiRiUy5BZGRfQ2xpY2soewogICAgJHIgPSBSZXNvbHZlLU9wY29lcyAoR2V0LURhSmFuZWxhKQogICAgJHYgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkZvcm07ICR2LlRleHQgPSAnTyBxdWUgdmFpIHNlciBmZWl0byc7ICR2LkNsaWVudFNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoODYwLCA1NjApOyAkdi5TdGFydFBvc2l0aW9uID0gJ0NlbnRlclBhcmVudCcKICAgICR0YiA9IE5ldy1PYmplY3QgU3lzdGVtLldpbmRvd3MuRm9ybXMuVGV4dEJveDsgJHRiLk11bHRpbGluZSA9ICR0cnVlOyAkdGIuUmVhZE9ubHkgPSAkdHJ1ZTsgJHRiLlNjcm9sbEJhcnMgPSAnQm90aCc7ICR0Yi5Xb3JkV3JhcCA9ICRmYWxzZQogICAgJHRiLkRvY2sgPSAnRmlsbCc7ICR0Yi5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdDb25zb2xhcycsIDkuNSk7ICR0Yi5UZXh0ID0gRm9ybWF0LVNpbXVsYWNhbyAkcjsgJHYuQ29udHJvbHMuQWRkKCR0YikKICAgICR2LkFkZF9TaG93bih7ICR0Yi5TZWxlY3Rpb25TdGFydCA9IDA7ICR0Yi5TZWxlY3Rpb25MZW5ndGggPSAwIH0pCiAgICBbdm9pZF0kdi5TaG93RGlhbG9nKCRmKQp9KQoKIyAtLS0tIGphbmVsYSAiUHJlcGFyYXIgbyBqb2dvIiAoUEMgbG9jYWwpLiBFdGFwYXMgZW0gZmlsYTsgcGF1c2FyIHNvbHRhIGEgcGxhY2E7IGNvbnRpbnVhciByZXRvbWEgcGVsbyBjYWNoZS4KZnVuY3Rpb24gU3RhcnQtUHJlcEV0YXBhIHsKICAgICRwID0gJHNjcmlwdDpQcmVwOyAkdSA9ICRzY3JpcHQ6UHJlcFVpCiAgICBpZiAoLW5vdCAkcC5Ub2spIHsgJHRvayA9IFtndWlkXTo6TmV3R3VpZCgpLlRvU3RyaW5nKCdOJykuU3Vic3RyaW5nKDAsIDgpOyAkbSA9IExvY2stUGxhY2EgJHRvazsgaWYgKCRtKSB7ICR1LlN0LlRleHQgPSAkbTsgcmV0dXJuIH07ICRwLlRvayA9ICR0b2sgfQogICAgdHJ5IHsgJHAuSm9iID0gU3RhcnQtRXRhcGEgJHAuRSAkcC5QbGFub1skcC5JZHhdIH0gY2F0Y2ggeyBVbmxvY2stUGxhY2EgJHAuVG9rOyAkcC5Ub2sgPSAnJzsgJHUuU3QuVGV4dCA9ICJOw6NvIGNvbnNlZ3VpIGFicmlyIG8gcHJlcGFybzogJCgkXy5FeGNlcHRpb24uTWVzc2FnZSkiOyByZXR1cm4gfQogICAgJHUuSW5pLkVuYWJsZWQgPSAkZmFsc2U7ICR1LlBhdS5FbmFibGVkID0gJHRydWU7ICR1LlN0LlRleHQgPSAnQ29tZcOnYW5kby4uLicKfQpmdW5jdGlvbiBTdXNwZW5kLVByZXAgewogICAgJHAgPSAkc2NyaXB0OlByZXA7ICR1ID0gJHNjcmlwdDpQcmVwVWkKICAgIFN0b3AtRXRhcGEgJHAuSm9iOyAkcC5Kb2IgPSAkbnVsbDsgaWYgKCRwLlRvaykgeyBVbmxvY2stUGxhY2EgJHAuVG9rOyAkcC5Ub2sgPSAnJyB9CiAgICAkdS5JbmkuVGV4dCA9ICdDb250aW51YXInOyAkdS5JbmkuRW5hYmxlZCA9ICR0cnVlOyAkdS5QYXUuRW5hYmxlZCA9ICRmYWxzZQogICAgJHUuU3QuVGV4dCA9ICdQYXVzYWRvLiBPIHF1ZSBqw6EgZm9pIGZlaXRvIGZpY2Egbm8gY2FjaGU7IENvbnRpbnVhciByZXRvbWEgZGUgb25kZSBwYXJvdS4nCn0KZnVuY3Rpb24gVXBkYXRlLVByZXAgewogICAgJHAgPSAkc2NyaXB0OlByZXA7ICR1ID0gJHNjcmlwdDpQcmVwVWk7IGlmICgtbm90ICRwIC1vciAtbm90ICRwLkpvYikgeyByZXR1cm4gfQogICAgJHIgPSBSZWFkLUV0YXBhICRwLkpvYiAkcC5FCiAgICAkc2ggPSAkci5FdGFwYSAtZXEgJ3NoYWRlcnMnOyAkcGIgPSBpZiAoJHNoKSB7ICR1LlBiMSB9IGVsc2UgeyAkdS5QYjIgfTsgJGxiID0gaWYgKCRzaCkgeyAkdS5MMSB9IGVsc2UgeyAkdS5MMiB9CiAgICAkbm9tZUV0ID0gaWYgKCRzaCkgeyAnVHJhZHV6aW5kbyBzaGFkZXJzJyB9IGVsc2UgeyAnQXF1ZWNlbmRvIHBpcGVsaW5lcycgfQogICAgaWYgKCRyLlRvdGFsIC1ndCAwKSB7ICRwYi5NYXhpbXVtID0gJHIuVG90YWw7ICRwYi5WYWx1ZSA9IFtNYXRoXTo6TWluKCRyLkZlaXRvcywgJHIuVG90YWwpIH0KICAgICR1LlN0LlRleHQgPSAiJHtub21lRXR9OiAkKCRyLkZlaXRvcykgZGUgJChpZiAoJHNoIC1hbmQgLW5vdCAkci5SZXN1bW8pIHsnfid9KSQoJHIuVG90YWwpIMK3ICQoJHIuU2VnKSBzIMK3ICQoRm9ybWF0LUV0YSAkcikiCiAgICBpZiAoLW5vdCAkci5GaW0pIHsgcmV0dXJuIH0KICAgIFN0YXJ0LVNsZWVwIC1NaWxsaXNlY29uZHMgMzAwOyAkciA9IFJlYWQtRXRhcGEgJHAuSm9iICRwLkU7ICRwLkpvYiA9ICRudWxsCiAgICBpZiAoLW5vdCAoVGVzdC1FdGFwYU9rICRyKSkgewogICAgICAgIGlmICgkcC5Ub2spIHsgVW5sb2NrLVBsYWNhICRwLlRvazsgJHAuVG9rID0gJycgfQogICAgICAgICR1LkluaS5UZXh0ID0gJ1RlbnRhciBkZSBub3ZvJzsgJHUuSW5pLkVuYWJsZWQgPSAkdHJ1ZTsgJHUuUGF1LkVuYWJsZWQgPSAkZmFsc2UKICAgICAgICAkdS5TdC5UZXh0ID0gIkZhbGhvdSBlbSAke25vbWVFdH0gKGPDs2RpZ28gJCgkci5Db2RpZ28pKTogJCgkci5VbHRpbWEpIjsgcmV0dXJuCiAgICB9CiAgICAkcC5SZXNbJHIuRXRhcGFdID0gJHI7ICRwYi5NYXhpbXVtID0gW01hdGhdOjpNYXgoMSwgJHBiLk1heGltdW0pOyAkcGIuVmFsdWUgPSAkcGIuTWF4aW11bTsgJGxiLlRleHQgKz0gIiAg4oCUIGZlaXRvOiAkKCRyLlJlc3VtbykiCiAgICAkcC5JZHgrKwogICAgaWYgKCRwLklkeCAtbHQgJHAuUGxhbm8uQ291bnQpIHsgU3RhcnQtUHJlcEV0YXBhOyByZXR1cm4gfQogICAgaWYgKCRwLlRvaykgeyBVbmxvY2stUGxhY2EgJHAuVG9rOyAkcC5Ub2sgPSAnJyB9CiAgICBBZGQtUHJlcGFyYWRvICRwLkUgJHAuUmVzOyAkcC5GaW0gPSAkdHJ1ZQogICAgJHUuSW5pLlRleHQgPSAnUHJvbnRvJzsgJHUuSW5pLkVuYWJsZWQgPSAkZmFsc2U7ICR1LlBhdS5FbmFibGVkID0gJGZhbHNlCiAgICAkdS5TdC5UZXh0ID0gIlByb250bzogam9nbyBwcmVwYXJhZG8gcGFyYSAkKCRwLkUuTm9tZSkuIFBvZGUgZmVjaGFyIGUgam9nYXIuIgp9CmZ1bmN0aW9uIFNob3ctUHJlcGFyYXIgewogICAgJGNjID0gR2V0LUNoYW1hZGEgKFJlc29sdmUtT3Bjb2VzIChHZXQtRGFKYW5lbGEpKS5PcGNvZXM7ICRlID0gR2V0LVByZXBhcm8gJGNjLkV4ZSAkY2MuQnVpbGQKICAgIGlmICgtbm90ICRlLlBvZGUpIHsgW3ZvaWRdW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KChHZXQtVGV4dG9QcmVwYXJvICRlKSwgJ0dUQSBWSScsICdPSycsICdJbmZvcm1hdGlvbicpOyByZXR1cm4gfQogICAgJHNjcmlwdDpQcmVwID0gW3BzY3VzdG9tb2JqZWN0XUB7IEUgPSAkZTsgUGxhbm8gPSBAKEdldC1QbGFub1ByZXBhcm8gJGUpOyBJZHggPSAwOyBKb2IgPSAkbnVsbDsgVG9rID0gJyc7IFJlcyA9IEB7fTsgRmltID0gJGZhbHNlIH0KICAgICRkID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5Gb3JtOyAkZC5UZXh0ID0gJ1ByZXBhcmFyIG8gam9nbyc7ICRkLkZvbnQgPSAkZi5Gb250OyAkZC5BdXRvU2NhbGVNb2RlID0gJ0RwaScKICAgICRkLkNsaWVudFNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoNTYwLCAzNjApOyAkZC5Gb3JtQm9yZGVyU3R5bGUgPSAnRml4ZWREaWFsb2cnOyAkZC5NYXhpbWl6ZUJveCA9ICRmYWxzZTsgJGQuTWluaW1pemVCb3ggPSAkZmFsc2U7ICRkLlN0YXJ0UG9zaXRpb24gPSAnQ2VudGVyUGFyZW50JwogICAgJHQgPSBOZXctQ3RsIExhYmVsICRkIDE2IDEwIDUyOCAzMCAiUHJlcGFyYXIgbyBqb2dvICgkKCRlLk5vbWUpKSI7ICR0LkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTMsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQogICAgTmV3LUN0bCBMYWJlbCAkZCAxNiA0NCA1MjggNzIgJ1RyYWR1eiBvcyBzaGFkZXJzIGRvIGpvZ28gZSwgc2Ugdm9jw6ogasOhIGpvZ291IG5lc3RlIFBDLCBhcXVlY2Ugb3MgcGlwZWxpbmVzIHF1ZSBhcyBzdWFzIHBhcnRpZGFzIHVzYXJhbTogYSBwcsOzeGltYSBwYXJ0aWRhIHRyYXZhIG1lbm9zLiBMZXZhIGFsZ3VucyBtaW51dG9zIGUgdXNhIGJhc3RhbnRlIG8gcHJvY2Vzc2Fkb3IuIETDoSBwYXJhIHBhdXNhciBlIGNvbnRpbnVhciBkZXBvaXMgc2VtIHBlcmRlciBvIHF1ZSBqw6EgZm9pIGZlaXRvLiBVbWEgdmV6IHBvciB2ZXJzw6NvIGRvIGpvZ28uJyB8IE91dC1OdWxsCiAgICAkbDEgPSBOZXctQ3RsIExhYmVsICRkIDE2IDEyMCA1MjggMjIgJ0V0YXBhIDE6IHRyYWR1emlyIG9zIHNoYWRlcnMnCiAgICAkcDEgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlByb2dyZXNzQmFyOyAkcDEuTG9jYXRpb24gPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlBvaW50KDE2LCAxNDQpOyAkcDEuU2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg1MjgsIDE4KTsgJGQuQ29udHJvbHMuQWRkKCRwMSkKICAgICRsMiA9IE5ldy1DdGwgTGFiZWwgJGQgMTYgMTcwIDUyOCAyMiAkKGlmICgkZS5IaXN0b3JpY28pIHsgJ0V0YXBhIDI6IGFxdWVjZXIgb3MgcGlwZWxpbmVzIGRhcyBzdWFzIHBhcnRpZGFzJyB9IGVsc2UgeyAnRXRhcGEgMjogYXF1ZWNlciBwaXBlbGluZXMg4oCUIHB1bGFkYSAoYWluZGEgbsOjbyBow6EgcGFydGlkYXMgbmVzdGUgUEM7IGZpY2EgcGFyYSBkZXBvaXMgZGUgam9nYXIpJyB9KQogICAgJHAyID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5Qcm9ncmVzc0JhcjsgJHAyLkxvY2F0aW9uID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Qb2ludCgxNiwgMTk0KTsgJHAyLlNpemUgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLlNpemUoNTI4LCAxOCk7ICRwMi5FbmFibGVkID0gJGUuSGlzdG9yaWNvOyAkZC5Db250cm9scy5BZGQoJHAyKQogICAgJGxTID0gTmV3LUN0bCBMYWJlbCAkZCAxNiAyMjIgNTI4IDY0ICQoaWYgKCRlLk11ZG91KSB7ICdBIHZlcnPDo28gZG8gam9nbyBtdWRvdSBkZXNkZSBhIMO6bHRpbWEgcHJlcGFyYcOnw6NvLicgfSBlbHNlIHsgJycgfSkKICAgICRiSSA9IE5ldy1DdGwgQnV0dG9uICRkIDE2IDI5OCAxODAgNDQgJ0NvbWXDp2FyJzsgJGJJLkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTEsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQogICAgJGJQID0gTmV3LUN0bCBCdXR0b24gJGQgMjA4IDI5OCAxNTAgNDQgJ1BhdXNhcic7ICRiUC5FbmFibGVkID0gJGZhbHNlCiAgICAkYkYgPSBOZXctQ3RsIEJ1dHRvbiAkZCAzNzAgMjk4IDE3NCA0NCAnRmVjaGFyJwogICAgJHNjcmlwdDpQcmVwVWkgPSBAeyBMMSA9ICRsMTsgTDIgPSAkbDI7IFBiMSA9ICRwMTsgUGIyID0gJHAyOyBTdCA9ICRsUzsgSW5pID0gJGJJOyBQYXUgPSAkYlAgfQogICAgJGJJLkFkZF9DbGljayh7IFN0YXJ0LVByZXBFdGFwYSB9KTsgJGJQLkFkZF9DbGljayh7IFN1c3BlbmQtUHJlcCB9KTsgJGJGLkFkZF9DbGljayh7ICRkLkNsb3NlKCkgfSkKICAgICRyZWwgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLlRpbWVyOyAkcmVsLkludGVydmFsID0gMTAwMDsgJHJlbC5BZGRfVGljayh7IFVwZGF0ZS1QcmVwIH0pOyAkcmVsLlN0YXJ0KCkKICAgICRkLkFkZF9Gb3JtQ2xvc2luZyh7IHBhcmFtKCRzLCAkZXYpCiAgICAgICAgaWYgKCRzY3JpcHQ6UHJlcC5Kb2IpIHsKICAgICAgICAgICAgJG9rID0gW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCdPIHByZXBhcm8gZXN0w6Egcm9kYW5kby4gUGF1c2FyIGUgZmVjaGFyPyBPIHF1ZSBqw6EgZm9pIGZlaXRvIGZpY2Egbm8gY2FjaGUuJywgJ1ByZXBhcmFyIG8gam9nbycsICdZZXNObycsICdRdWVzdGlvbicpCiAgICAgICAgICAgIGlmICgkb2sgLW5lICdZZXMnKSB7ICRldi5DYW5jZWwgPSAkdHJ1ZTsgcmV0dXJuIH0KICAgICAgICAgICAgU3VzcGVuZC1QcmVwCiAgICAgICAgfSB9KQogICAgW3ZvaWRdJGQuU2hvd0RpYWxvZygkZik7ICRyZWwuU3RvcCgpOyAkcmVsLkRpc3Bvc2UoKQogICAgaWYgKCRzY3JpcHQ6UHJlcC5Ub2spIHsgVW5sb2NrLVBsYWNhICRzY3JpcHQ6UHJlcC5Ub2sgfQogICAgVXBkYXRlLUphbmVsYSAkbnVsbAp9CgojIFRlbGEgZGUgZW50cmFkYSBzZW0gY29udml0ZS4gRGV2b2x2ZSAnYWJlcnRvJywgJ2NvbnZpdGUnIG91ICcnIChhZ29yYSBuw6NvKS4KZnVuY3Rpb24gU2hvdy1FbnRyYWRhIHsKICAgICRkID0gTmV3LU9iamVjdCBTeXN0ZW0uV2luZG93cy5Gb3Jtcy5Gb3JtOyAkZC5UZXh0ID0gJ0dUQSBWSSDigJQgZW50cmFyIG5hIGZpbGEgZGUgdGVzdGVzJzsgJGQuRm9udCA9ICRmLkZvbnQ7ICRkLkF1dG9TY2FsZU1vZGUgPSAnRHBpJwogICAgJGQuQ2xpZW50U2l6ZSA9IE5ldy1PYmplY3QgU3lzdGVtLkRyYXdpbmcuU2l6ZSg1NjAsIDQyMCk7ICRkLkZvcm1Cb3JkZXJTdHlsZSA9ICdGaXhlZERpYWxvZyc7ICRkLk1heGltaXplQm94ID0gJGZhbHNlOyAkZC5NaW5pbWl6ZUJveCA9ICRmYWxzZTsgJGQuU3RhcnRQb3NpdGlvbiA9ICdDZW50ZXJQYXJlbnQnCiAgICAkdCA9IE5ldy1DdGwgTGFiZWwgJGQgMTYgMTIgNTI4IDMwICRUeHRBYmVydG9UaXR1bG87ICR0LkZvbnQgPSBOZXctT2JqZWN0IFN5c3RlbS5EcmF3aW5nLkZvbnQoJ1NlZ29lIFVJJywgMTMsIFtTeXN0ZW0uRHJhd2luZy5Gb250U3R5bGVdOjpCb2xkKQogICAgTmV3LUN0bCBMYWJlbCAkZCAxNiA0OCA1MjggMzAwICRUeHRBYmVydG8gfCBPdXQtTnVsbAogICAgJGJQID0gTmV3LUN0bCBCdXR0b24gJGQgMTYgMzYwIDE4MCA0NCAnUGFydGljaXBhcic7ICRiUC5Gb250ID0gTmV3LU9iamVjdCBTeXN0ZW0uRHJhd2luZy5Gb250KCdTZWdvZSBVSScsIDExLCBbU3lzdGVtLkRyYXdpbmcuRm9udFN0eWxlXTo6Qm9sZCkKICAgICRiUC5CYWNrQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpGcm9tQXJnYigzMCwgMTQwLCA2MCk7ICRiUC5Gb3JlQ29sb3IgPSBbU3lzdGVtLkRyYXdpbmcuQ29sb3JdOjpXaGl0ZTsgJGJQLkZsYXRTdHlsZSA9ICdGbGF0JwogICAgJGJDID0gTmV3LUN0bCBCdXR0b24gJGQgMjA4IDM2MCAxNzAgNDQgJ1RlbmhvIHVtIGNvbnZpdGUnCiAgICAkYk4gPSBOZXctQ3RsIEJ1dHRvbiAkZCAzOTAgMzYwIDE1NCA0NCAnQWdvcmEgbsOjbycKICAgICRzY3JpcHQ6RW50cmFkYUVzY29saGEgPSAnJwogICAgJGJQLkFkZF9DbGljayh7ICRzY3JpcHQ6RW50cmFkYUVzY29saGEgPSAnYWJlcnRvJzsgJGQuQ2xvc2UoKSB9KTsgJGJDLkFkZF9DbGljayh7ICRzY3JpcHQ6RW50cmFkYUVzY29saGEgPSAnY29udml0ZSc7ICRkLkNsb3NlKCkgfSk7ICRiTi5BZGRfQ2xpY2soeyAkZC5DbG9zZSgpIH0pCiAgICAkZC5BY2NlcHRCdXR0b24gPSAkYlA7ICRkLkNhbmNlbEJ1dHRvbiA9ICRiTgogICAgW3ZvaWRdJGQuU2hvd0RpYWxvZygkZik7ICRzY3JpcHQ6RW50cmFkYUVzY29saGEKfQojIFBhc3RhIGRvIGpvZ28gcGFyYSBhIHByaW1laXJhIGluc2NyacOnw6NvIChzw7MgcXVhbmRvIG8ga2l0IGFpbmRhIG7Do28gdGVtKS4gRGV2b2x2ZSBhIHBhc3RhLCBvdSAnJyBzZSBhIHBlc3NvYSBkZXNpc3RpdS4KZnVuY3Rpb24gU2VsZWN0LVBhc3RhSm9nbyB7CiAgICB3aGlsZSAoJHRydWUpIHsKICAgICAgICAkZmIgPSBOZXctT2JqZWN0IFN5c3RlbS5XaW5kb3dzLkZvcm1zLkZvbGRlckJyb3dzZXJEaWFsb2c7ICRmYi5TaG93TmV3Rm9sZGVyQnV0dG9uID0gJGZhbHNlCiAgICAgICAgJGZiLkRlc2NyaXB0aW9uID0gIkVzY29saGEgYSBwYXN0YSBvbmRlIG8gR1RBIFZJIGVzdMOhIGluc3RhbGFkbyAoYSBxdWUgdGVtIG8gJEpvZ29FeGUpLiIKICAgICAgICBpZiAoJGZiLlNob3dEaWFsb2coJGYpIC1uZSAnT0snKSB7IHJldHVybiAnJyB9CiAgICAgICAgaWYgKFRlc3QtUGF0aCAtTGl0ZXJhbFBhdGggKEpvaW4tUGF0aCAkZmIuU2VsZWN0ZWRQYXRoICRKb2dvRXhlKSkgeyByZXR1cm4gJGZiLlNlbGVjdGVkUGF0aCB9CiAgICAgICAgJG9rID0gW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCJFc3NhIHBhc3RhIG7Do28gdGVtIG8gJHtKb2dvRXhlfTpgcmBuJCgkZmIuU2VsZWN0ZWRQYXRoKWByYG5gcmBuRXNjb2xoZXIgb3V0cmE/IiwgJ0dUQSBWSScsICdZZXNObycsICdXYXJuaW5nJykKICAgICAgICBpZiAoJG9rIC1uZSAnWWVzJykgeyByZXR1cm4gJycgfQogICAgfQp9CgokYkouQWRkX0NsaWNrKHsKICAgIGlmICgoR2V0LU1vZG9BYmEpIC1lcSAnY29tcG9uZW50ZXMnKSB7ICR0YWJzLlNlbGVjdGVkVGFiID0gJHRKOyByZXR1cm4gfQogICAgJHIgPSBSZXNvbHZlLU9wY29lcyAoR2V0LURhSmFuZWxhKTsgU2F2ZS1QcmVmcyAkci5PcGNvZXMKICAgIGlmICgkTC5UaXBvIC1lcSAnbG9jYWwnIC1hbmQgJHIuT3Bjb2VzLk1vZG8gLWluICdqb2dhcicsICdtdWx0aXBsYXllcicpIHsKICAgICAgICAkY2MgPSBHZXQtQ2hhbWFkYSAkci5PcGNvZXM7ICRwZSA9IEdldC1QcmVwYXJvICRjYy5FeGUgJGNjLkJ1aWxkCiAgICAgICAgaWYgKCRwZS5Qb2RlIC1hbmQgLW5vdCAkcGUuRmVpdG8gLWFuZCAtbm90ICRwZS5SZWN1c2FkbykgewogICAgICAgICAgICAkb2sgPSBbU3lzdGVtLldpbmRvd3MuRm9ybXMuTWVzc2FnZUJveF06OlNob3coIiQoR2V0LVRleHRvUHJlcGFybyAkcGUpYHJgbmByYG5TaW06IHByZXBhcmFyIGFnb3JhIChyZWNvbWVuZGFkbykuYHJgbk7Do286IGpvZ2FyIGFzc2ltIG1lc21vIChuw6NvIHBlcmd1bnRvIGRlIG5vdm8gcGFyYSBlc3RhIHZlcnPDo28pLiIsICdHVEEgVkkg4oCUIHByZXBhcmFyIG8gam9nbycsICdZZXNOb0NhbmNlbCcsICdRdWVzdGlvbicpCiAgICAgICAgICAgIGlmICgkb2sgLWVxICdDYW5jZWwnKSB7IHJldHVybiB9CiAgICAgICAgICAgIGlmICgkb2sgLWVxICdZZXMnKSB7IFNob3ctUHJlcGFyYXI7IHJldHVybiB9CiAgICAgICAgICAgIEFkZC1SZWN1c2FkbyAkcGUKICAgICAgICB9CiAgICB9CiAgICBpZiAoJHIuT3Bjb2VzLk1vZG8gLWVxICdhanVkYXInKSB7CiAgICAgICAgJHNjcmlwdDpFc3RhZG9DYWNoZSA9ICRudWxsOyAkZSA9IEdldC1Fc3RhZG9BanVkYQogICAgICAgIGlmICgkZS5EaXNwb25pdmVsIC1hbmQgJGUuQWNhbyAtZXEgJ2VudHJhcicgLWFuZCAkZS5Ob3ZvKSB7CiAgICAgICAgICAgIGlmICgkc2NyaXB0OlByb2NBYnJpciAtYW5kIC1ub3QgJHNjcmlwdDpQcm9jQWJyaXIuSGFzRXhpdGVkKSB7ICRsU3QuVGV4dCA9ICdJbnNjcmnDp8OjbyBlbSBhbmRhbWVudG87IGVzcGVyZSBhbGd1bnMgc2VndW5kb3MuJzsgcmV0dXJuIH0KICAgICAgICAgICAgJGVzYyA9IFNob3ctRW50cmFkYTsgaWYgKC1ub3QgJGVzYykgeyByZXR1cm4gfQogICAgICAgICAgICAkbyA9IEdldC1EYUphbmVsYTsgJG8uUGFydGljaXBhciA9ICRlc2MKICAgICAgICAgICAgaWYgKCRlc2MgLWVxICdhYmVydG8nIC1hbmQgLW5vdCAkZS5QYXN0YXMpIHsgJG8uSm9nbyA9IFNlbGVjdC1QYXN0YUpvZ287IGlmICgtbm90ICRvLkpvZ28pIHsgcmV0dXJuIH0gfQogICAgICAgICAgICAkbSA9IFN0YXJ0LUFjYW8gJG87ICRzY3JpcHQ6RXN0YWRvQ2FjaGUgPSAkbnVsbAogICAgICAgICAgICBpZiAoJG0pIHsgJGxTdC5UZXh0ID0gJ05hZGEgZm9pIGZlaXRvLic7IFt2b2lkXVtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygkbSwgJ0dUQSBWSScsICdPSycsICdXYXJuaW5nJyk7IHJldHVybiB9CiAgICAgICAgICAgICRsU3QuVGV4dCA9IGlmICgkZXNjIC1lcSAnYWJlcnRvJykgeyAnSW5zY3JldmVuZG8gZXN0ZSBQQyBubyBzZXJ2aWRvciBkZSB0ZXN0ZXMuLi4nIH0gZWxzZSB7ICdBYnJpIGEgamFuZWxhIGRvIGtpdDogc2lnYSBhcyBwZXJndW50YXMgZGVsYSAocGFzdGFzIGUgY29udml0ZSkuJyB9CiAgICAgICAgICAgIFVwZGF0ZS1KYW5lbGEgJG51bGw7IHJldHVybgogICAgICAgIH0KICAgIH0KICAgIGlmICgkci5PcGNvZXMuTW9kbyAtZXEgJ211bHRpcGxheWVyJykgewogICAgICAgICRvayA9IFtTeXN0ZW0uV2luZG93cy5Gb3Jtcy5NZXNzYWdlQm94XTo6U2hvdygiJFR4dFJlZGVNcGByYG5gcmBuRW50cmFyIG5vIG11bHRpcGxheWVyIGNvbW8gJyQoJHIuT3Bjb2VzLk5vbWUpJz8iLCAnR1RBIFZJIOKAlCBtdWx0aXBsYXllciB1c2EgYSByZWRlJywgJ1llc05vJywgJ1dhcm5pbmcnKQogICAgICAgIGlmICgkb2sgLW5lICdZZXMnKSB7IHJldHVybiB9CiAgICB9CiAgICBpZiAoJHIuT3Bjb2VzLk1vZG8gLWVxICdhanVkYXInKSB7ICRzY3JpcHQ6RXN0YWRvQ2FjaGUgPSAkbnVsbCB9ICAgIyBkZWNpZGUgY29tIG8gZXN0YWRvIG1haXMgbm92bwogICAgJG0gPSBTdGFydC1BY2FvICRyLk9wY29lcwogICAgJHNjcmlwdDpFc3RhZG9DYWNoZSA9ICRudWxsCiAgICBpZiAoJG0pIHsgJGxTdC5UZXh0ID0gJ05hZGEgZm9pIGFiZXJ0by4nOyBbdm9pZF1bU3lzdGVtLldpbmRvd3MuRm9ybXMuTWVzc2FnZUJveF06OlNob3coJG0sICdHVEEgVkknLCAnT0snLCAnV2FybmluZycpOyByZXR1cm4gfQogICAgaWYgKCRyLk9wY29lcy5Nb2RvIC1lcSAnYWp1ZGFyJykgeyAkbFN0LlRleHQgPSAnUGVkaWRvIGVudmlhZG8gYW8ga2l0OyBvIGVzdGFkbyBhdHVhbGl6YSBlbSBhbGd1bnMgc2VndW5kb3MuJzsgVXBkYXRlLUphbmVsYSAkbnVsbDsgcmV0dXJuIH0KICAgICRmLkNsb3NlKCkKfSkKCiRiUGEuQWRkX0NsaWNrKHsKICAgICRzY3JpcHQ6RXN0YWRvQ2FjaGUgPSAkbnVsbDsgJGUgPSBHZXQtRXN0YWRvQWp1ZGEKICAgIGlmICgtbm90ICRlLlBvZGVQYXJhckFnb3JhKSB7IFVwZGF0ZS1KYW5lbGEgJG51bGw7IHJldHVybiB9CiAgICAkb2sgPSBbU3lzdGVtLldpbmRvd3MuRm9ybXMuTWVzc2FnZUJveF06OlNob3coIlBhcmFyIGFnb3JhIGZlY2hhIG8gam9nbyBkYSBtZWRpw6fDo28gbmEgaG9yYTogaXNzbyBkZXNjYXJ0YSBhIG1lZGnDp8OjbyBlbSBhbmRhbWVudG8gKCQoJGUuVGV4dG8pKSBlIGEgdGFyZWZhIHZvbHRhIHBhcmEgYSBmaWxhLmByYG5gcmBuJ1NhaXIgZGEgZmlsYScgZXNwZXJhIGVsYSB0ZXJtaW5hciBlIG7Do28gcGVyZGUgbmFkYS5gcmBuYHJgblBhcmFyIGFnb3JhIG1lc21vIGFzc2ltPyIsICdHVEEgVkkg4oCUIHBhcmFyIGFnb3JhJywgJ1llc05vJywgJ1dhcm5pbmcnKQogICAgaWYgKCRvayAtbmUgJ1llcycpIHsgcmV0dXJuIH0KICAgICRvID0gR2V0LURhSmFuZWxhOyAkby5QYXJhckFnb3JhID0gJHRydWUKICAgICRtID0gU3RhcnQtQWNhbyAkbzsgJHNjcmlwdDpFc3RhZG9DYWNoZSA9ICRudWxsCiAgICAkbFN0LlRleHQgPSBpZiAoJG0pIHsgJG0gfSBlbHNlIHsgJ1BlZGlkbyBlbnZpYWRvIGFvIGtpdDsgbyBlc3RhZG8gYXR1YWxpemEgZW0gYWxndW5zIHNlZ3VuZG9zLicgfQogICAgVXBkYXRlLUphbmVsYSAkbnVsbAp9KQoKIyBQcmltZWlyYSBhYmVydHVyYSAoUEMgbG9jYWwpOiBvZmVyZWNlIHByZXBhcmFyIG8gam9nbyBzZSBvIGV4ZSBlc2NvbGhpZG8gYWluZGEgbsOjbyBmb2kgcHJlcGFyYWRvLgokZi5BZGRfU2hvd24oewogICAgaWYgKCRMLlRpcG8gLW5lICdsb2NhbCcgLW9yICRlbnY6TEFVTkNIRVJfU0VNX1BFUkdVTlRBKSB7IHJldHVybiB9CiAgICAkY2MgPSBHZXQtQ2hhbWFkYSAoUmVzb2x2ZS1PcGNvZXMgKEdldC1EYUphbmVsYSkpLk9wY29lczsgJHBlID0gR2V0LVByZXBhcm8gJGNjLkV4ZSAkY2MuQnVpbGQKICAgIGlmICgtbm90ICRwZS5Qb2RlIC1vciAkcGUuRmVpdG8gLW9yICRwZS5SZWN1c2FkbykgeyByZXR1cm4gfQogICAgJG9rID0gW1N5c3RlbS5XaW5kb3dzLkZvcm1zLk1lc3NhZ2VCb3hdOjpTaG93KCIkKEdldC1UZXh0b1ByZXBhcm8gJHBlKWByYG5gcmBuUHJlcGFyYXIgYWdvcmE/IiwgJ0dUQSBWSSDigJQgcHJlcGFyYXIgbyBqb2dvJywgJ1llc05vJywgJ1F1ZXN0aW9uJykKICAgIGlmICgkb2sgLWVxICdZZXMnKSB7IFNob3ctUHJlcGFyYXIgfSBlbHNlIHsgQWRkLVJlY3VzYWRvICRwZTsgVXBkYXRlLUphbmVsYSAkbnVsbCB9Cn0pClt2b2lkXSRmLlNob3dEaWFsb2coKQo=' }
function Get-LauncherCmdBase64 { return 'QGVjaG8gb2ZmCnJlbSBBYnJlIG8gbGF1bmNoZXIgZG8gR1RBIFZJICh2aWN0b3J5KSBzZW0gZGVpeGFyIGphbmVsYSBkZSBjb25zb2xlIGFiZXJ0YS4Kc3RhcnQgIiIgcG93ZXJzaGVsbC5leGUgLU5vUHJvZmlsZSAtRXhlY3V0aW9uUG9saWN5IEJ5cGFzcyAtV2luZG93U3R5bGUgSGlkZGVuIC1GaWxlICIlfmRwMGxhdW5jaGVyLnBzMSIK' }
# <<< launcher embutido
