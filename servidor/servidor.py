#!/usr/bin/env python3
"""Servidor de tarefas do kit de testes do victory.

Um arquivo só, Python 3.8+ e apenas a biblioteca padrão. Guarda tudo em disco (pasta --dados):
fila de tarefas, executáveis, saves, fichas das máquinas e resultados.

  python3 servidor.py --dados /srv/kit servir --porta 8443 --cert cert.pem --key key.pem
  python3 servidor.py --dados /srv/kit token pc-joao --url https://IP:8443 --cert cert.pem
  python3 servidor.py --dados /srv/kit token orquestrador --admin --url https://IP:8443 --cert cert.pem
  python3 servidor.py --dados /srv/kit listar
  python3 servidor.py --dados /srv/kit revogar pc-joao

Cada máquina tem o seu token (só o hash fica no disco). O token de trabalhador só deixa:
registrar a máquina, pegar tarefa, baixar executável/save e enviar resultado. O token --admin
(orquestrador) publica executáveis, cria tarefas e baixa resultados.
"""
import argparse
import base64
import hashlib
import io
import json
import os
import re
import secrets
import ssl
import sys
import threading
import time
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

RE_NOME = re.compile(r"^[a-z0-9-]{1,32}$")
RE_SHA = re.compile(r"^[0-9a-f]{64}$")
RE_ID = re.compile(r"^[A-Za-z0-9._-]{1,64}$")
RE_TAREFA_NOME = re.compile(r"^[A-Za-z0-9._-]{1,48}$")
RE_VAR = re.compile(r"^VICTORY_[A-Z0-9_]{1,60}$")
RE_VALOR = re.compile(r"^[A-Za-z0-9_.,:=+-]{0,256}$")
RE_ACOMPANHA = re.compile(r"^D3D12/[A-Za-z0-9][A-Za-z0-9._-]{0,63}\.dll$")   # lista fechada de pastas ao lado do exe
MAX_JSON = 512 * 1024
MAX_EXE = 96 * 1024 * 1024
MAX_SAVE = 50 * 1024 * 1024
MAX_RESULTADO = 96 * 1024 * 1024
MAX_SESSAO = 32 * 1024 * 1024    # log de uma sessão de jogo (compactado)
FOLGA_CONCESSAO = 900          # segundos além da duração antes de a tarefa voltar para a fila
MAX_FALHAS = 2                 # execuções sem resultado útil antes de desistir da tarefa numa máquina
MAX_CHAVES = 60                # padrões de linha-chave (o trabalhador guarda a última linha do log com cada um)
# ---- Kit 18: máquinas "abertas" (auto-registro, sem convite). Dado não confiável: limites e saneamento estritos. ----
MAX_RESULTADO_ABERTA = 2 * 1024 * 1024      # zip de resultado de máquina aberta
MAX_FICHA_ABERTA = 16 * 1024                # corpo do /api/abrir e do registrar de máquina aberta
MAX_JSON_RESULTADO_ABERTA = 1024 * 1024     # resultado.json dentro do zip
MAX_JPG_ABERTA = 600 * 1024                 # cada print
LIM_ENVIOS_DIA = 30                         # resultados por máquina aberta por dia
LIM_BYTES_DIA = 50 * 1024 * 1024            # bytes enviados por máquina aberta por dia
LIM_REQ_MIN = int(os.environ.get("KIT_LIM_REQ_MIN") or 120)   # requisições por minuto por IP (anônimos e abertas) e por máquina aberta; env só no teste
GRAVAR_MAQ_ABERTA_S = 30                    # sinais de vida de máquina aberta: maquinas.json gravado no máximo a cada 30 s
LIM_REGISTROS_IP_DIA = 3                    # máquinas abertas novas por IP por dia
COTA_ABERTAS = int(os.environ.get("KIT_COTA_ABERTAS") or 10 * 1024 ** 3)   # disco total dos resultados abertos (apaga os mais antigos); env só no teste
ABERTA_ATIVA_S = 7 * 86400                  # conta no teto quem falou com o servidor nesse prazo
ABERTA_SUMIDA_S = 30 * 86400                # máquina aberta sem contato por esse prazo é removida
ESPERA_VALIDADE_S = 2 * 3600                # lugar na fila de espera some se o pedido não voltar nesse prazo
TIMEOUT_ABERTA = 30                         # segundos por operação de socket de máquina aberta
RE_NOME_ARQ_ABERTO = re.compile(r"^(resultado\.json|print-\d{1,5}\.jpg)$")
RE_PEDIDO = re.compile(r"^[A-Za-z0-9_-]{16,64}$")
RE_CHAVE_NUM = re.compile(r"^[A-Za-z0-9_]{1,40}$")
ABERTAS_PADRAO = {"ativo": False, "teto": 50, "n": 2, "espera": [], "bloqueados_ip": {}}
LINHAS_CHAVE_PADRAO = [
    "critical path per frame", "preparing per frame, in slices", "the write watch asked ahead, by part",
    "the submission's kernel askings by the span", "the refreshes' flushes per frame", "heap slots made beside other threads",
    "refreshes' copies split", "view memory asked of the guards once", "title copies at submission",
    "the pass over the title's view heap by part", "the title's threads inside our list calls", "the relay per frame",
    "submissions that stood for flights", "device removed",
]


def validar_chaves(lista):
    """Padrões de busca literal no log: texto curto, sem controle; mesma regra do trabalhador."""
    if not isinstance(lista, list):
        raise ValueError("linhas_chave deve ser uma lista")
    saida = []
    for c in lista:
        c = str(c)
        if not 3 <= len(c) <= 160 or any(ord(x) < 32 or ord(x) == 127 for x in c):
            raise ValueError("padrão de linha-chave inválido: " + c[:40])
        if c not in saida:
            saida.append(c)
    if len(saida) > MAX_CHAVES:
        raise ValueError("padrões de linha-chave demais")
    return saida


def agora():
    return int(time.time())


class Limites:
    """Janelas deslizantes em memória (zeram quando o servidor reinicia; servem contra abuso, não para cobrança)."""

    def __init__(self):
        self.trava = threading.Lock()
        self.janelas = {}
        self.chamadas = 0

    def contar(self, chave, janela_s, maximo, peso=1):
        """Conta o pedido e diz se ainda cabia (False = estourou; nada é contado)."""
        with self.trava:
            t = time.time()
            self.chamadas += 1
            if self.chamadas % 2000 == 0:   # faxina das chaves vencidas
                for k in [k for k, (j, f) in self.janelas.items() if not f or f[-1][0] < t - j]:
                    del self.janelas[k]
            j, fila = self.janelas.setdefault(chave, (janela_s, []))
            while fila and fila[0][0] < t - janela_s:
                fila.pop(0)
            if sum(p for _, p in fila) + peso > maximo:
                return False
            fila.append((t, peso))
            return True


def texto_seguro(v, n=80):
    """Texto vindo de máquina aberta: só um alfabeto curto (nunca vira caminho, comando ou marcação)."""
    s = re.sub(r"[^A-Za-z0-9 ._()+\-/:,@#]", "", str(v if v is not None else ""))
    while ".." in s:
        s = s.replace("..", ".")
    return s.strip()[:n]


def inteiro(v, minimo=-(2 ** 31), maximo=2 ** 31):
    try:
        x = int(v)
    except (TypeError, ValueError, OverflowError):
        return None
    return x if minimo <= x <= maximo else None


def numero(v):
    if isinstance(v, bool) or not isinstance(v, (int, float)):
        return None
    if v != v or v in (float("inf"), float("-inf")) or abs(v) > 1e12:
        return None
    return v


def dados_numericos(v, prof=0):
    """Só números, booleanos, nulos e textos curtos seguros; até 3 níveis, listas de até 120, até 60 chaves."""
    if v is None or isinstance(v, bool):
        return v
    if isinstance(v, (int, float)):
        return numero(v)
    if isinstance(v, str):
        return texto_seguro(v, 40)
    if prof >= 3:
        return None
    if isinstance(v, list):
        return [dados_numericos(x, prof + 1) for x in v[:120]]
    if isinstance(v, dict):
        saida = {}
        for k, x in list(v.items())[:60]:
            if isinstance(k, str) and RE_CHAVE_NUM.match(k):
                saida[k] = dados_numericos(x, prof + 1)
        return saida
    return None


def limpar_ficha(f, nome=""):
    """Ficha da máquina aberta: só campos conhecidos (placa, CPU, RAM, Windows, driver...)."""
    f = f if isinstance(f, dict) else {}
    saida = {"nome": nome, "kit": inteiro(f.get("kit"), 0, 100000) or 0}
    for k in ("gpu", "fabricante", "driver", "driver_data", "cpu", "windows", "disco_trabalho", "tela"):
        saida[k] = texto_seguro(f.get(k), 80)
    for k, mx in (("vram_mb", 1 << 22), ("nucleos", 4096), ("threads", 8192), ("ram_gb", 1 << 16)):
        saida[k] = inteiro(f.get(k), 0, mx) or 0
    saida["livre_gb"] = numero(f.get("livre_gb")) or 0
    placas = []
    for p in (f.get("placas") or [])[:4] if isinstance(f.get("placas"), list) else []:
        if isinstance(p, dict):
            placas.append({"nome": texto_seguro(p.get("nome"), 80), "vram_mb": inteiro(p.get("vram_mb"), 0, 1 << 22) or 0,
                           "driver": texto_seguro(p.get("driver"), 40), "driver_data": texto_seguro(p.get("driver_data"), 20)})
    saida["placas"] = placas
    return saida


def sanear_resultado_aberto(b, tarefa, nome):
    """Zip de resultado de máquina aberta: lido só na memória, nunca extraído. Devolve (zip novo, resumo limpo).
    O zip novo tem um resultado.json REFEITO (só campos conhecidos, sem texto livre do log) e os prints conferidos."""
    with zipfile.ZipFile(io.BytesIO(b)) as z:
        infos = z.infolist()
        if not 1 <= len(infos) <= 13:
            raise ValueError("número de arquivos")
        conteudo = {}
        for i in infos:
            n = i.filename
            if not RE_NOME_ARQ_ABERTO.match(n) or n in conteudo or i.is_dir() or i.flag_bits & 0x1:
                raise ValueError("nome fora da lista: " + n[:40])
            lim = MAX_JSON_RESULTADO_ABERTA if n == "resultado.json" else MAX_JPG_ABERTA
            if i.file_size > lim:
                raise ValueError("arquivo grande demais")
            with z.open(i) as f:
                c = f.read(lim + 1)
            if len(c) > lim:
                raise ValueError("arquivo grande demais")
            conteudo[n] = c
    if "resultado.json" not in conteudo:
        raise ValueError("falta resultado.json")
    for n, c in conteudo.items():
        if n.endswith(".jpg") and not (len(c) > 64 and c[:3] == b"\xff\xd8\xff" and c[-2:] == b"\xff\xd9"):
            raise ValueError("print não é JPEG")
    j = json.loads(conteudo["resultado.json"].decode("utf-8-sig"))
    if not isinstance(j, dict):
        raise ValueError("resultado.json não é objeto")
    ex = str(j.get("exec") or "")
    log = j.get("log") if isinstance(j.get("log"), dict) else {}
    ini = str(j.get("inicio_utc") or "")
    prints = []
    for p in (j.get("prints") or [])[:12] if isinstance(j.get("prints"), list) else []:
        if isinstance(p, dict):
            arq = str(p.get("arquivo") or "")
            prints.append({"s": inteiro(p.get("s"), 0, 100000), "arquivo": arq if arq in conteudo and arq != "resultado.json" else "",
                           "janela": texto_seguro(p.get("janela"), 60)})
    limpo = {
        "kit": inteiro(j.get("kit"), 0, 100000), "classe": "aberta", "nao_verificado": True,
        "exec": ex if re.match(r"^[A-Za-z0-9._-]{1,80}$", ex) else "exec",
        "tarefa": {k: tarefa.get(k) for k in ("id", "nome", "exe", "perfil", "segundos", "prints", "env", "save", "acompanha", "descricao")},
        "maquina": limpar_ficha(j.get("maquina"), nome),
        "aquecimento": bool(j.get("aquecimento")),
        "inicio_utc": ini if re.match(r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$", ini) else "",
        "durou_s": numero(j.get("durou_s")), "saida": texto_seguro(j.get("saida"), 20), "codigo_saida": inteiro(j.get("codigo_saida")),
        "saiu_aos_s": numero(j.get("saiu_aos_s")), "segundos_com_uso_do_pc": numero(j.get("segundos_com_uso_do_pc")),
        "resumo": dados_numericos(j.get("resumo")), "resumo_sem_filtro": dados_numericos(j.get("resumo_sem_filtro")),
        "host_mediana": dados_numericos(j.get("host_mediana")), "fg": dados_numericos(j.get("fg")),
        "registros_fps": inteiro(j.get("registros_fps"), 0), "registros_mundo": inteiro(j.get("registros_mundo"), 0),
        "criterio_resumo": texto_seguro(j.get("criterio_resumo"), 80), "sem_cena_mundo": bool(j.get("sem_cena_mundo")),
        "serie_ultimas": dados_numericos(j.get("serie_ultimas")),
        "log": {k: inteiro(log.get(k), 0) for k in ("linhas", "bytes", "erros", "avisos", "panicos")},
        "prints": prints,
    }
    if not isinstance(limpo["resumo"], dict):
        limpo["resumo"] = {}
    saida = io.BytesIO()
    with zipfile.ZipFile(saida, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("resultado.json", json.dumps(limpo, ensure_ascii=True, indent=1))
        for n in sorted(conteudo):
            if n != "resultado.json" and any(p["arquivo"] == n for p in prints):
                z.writestr(n, conteudo[n], compress_type=zipfile.ZIP_STORED)
    return saida.getvalue(), limpo


class Dados:
    """Estado em disco, protegido por uma trava só (são poucas máquinas)."""

    def __init__(self, pasta):
        self.pasta = os.path.abspath(pasta)
        self.trava = threading.RLock()
        for d in ("", "exes", "saves", "resultados", "resultados-abertos"):
            os.makedirs(os.path.join(self.pasta, d), exist_ok=True)
        # Kit 18: máquinas abertas. O IP só entra como hash com sal secreto (limites e bloqueio), nunca em claro.
        self.abertas = dict(ABERTAS_PADRAO, **self._ler("abertas.json", {}))
        sal = self.caminho("sal_ip.bin")
        if not os.path.isfile(sal):
            with open(sal, "wb") as f:
                f.write(secrets.token_bytes(32))
            os.chmod(sal, 0o600)
        with open(sal, "rb") as f:
            self.sal_ip = f.read()
        self.limites = Limites()
        self.seq_aberto = self._contar_indice(("resultados-abertos", "indice.jsonl"))
        self.save_padrao = self._ler("save_padrao.json", None)   # kit 18: save do prólogo entregue pelo servidor (o kit público não traz save)
        self.maq_gravada = 0.0
        self.bytes_abertos = sum(e.stat().st_size for d in os.scandir(self.caminho("resultados-abertos")) if d.is_dir()
                                 for e in os.scandir(d.path) if e.is_file())
        self.tokens = self._ler("tokens.json", {})
        self.maquinas = self._ler("maquinas.json", {})
        self.fila = self._ler("tarefas.json", {"seq": 0, "tarefas": []})
        self.kit = self._ler("kit.json", None)      # versão do kit anunciada aos trabalhadores
        self.linhas_chave = self._ler("linhas_chave.json", list(LINHAS_CHAVE_PADRAO))   # vale para tarefas sem lista própria
        self.jogavel = self._ler("jogavel.json", None)   # build marcada para os amigos JOGAREM (jogar.cmd)
        self.jogavel_maq = self._ler("jogavel_maquinas.json", {})   # jogável alternativa de UMA máquina (substitui a padrão só nela)
        self.seq_resultado = self._contar_indice()

    def caminho(self, *partes):
        return os.path.join(self.pasta, *partes)

    def _ler(self, nome, padrao):
        try:
            with open(self.caminho(nome), encoding="utf-8") as f:
                return json.load(f)
        except FileNotFoundError:
            return padrao

    def gravar(self, nome, objeto):
        tmp = self.caminho(nome + ".tmp")
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(objeto, f, ensure_ascii=False, indent=1)
        os.replace(tmp, self.caminho(nome))

    def _contar_indice(self, onde=("resultados", "indice.jsonl")):
        n = 0
        try:
            with open(self.caminho(*onde), encoding="utf-8") as f:
                for linha in f:
                    if linha.strip():
                        n = max(n, json.loads(linha).get("seq", 0))
        except FileNotFoundError:
            pass
        return n

    def ip_hash(self, ip):
        return hashlib.sha256(self.sal_ip + str(ip).encode()).hexdigest()[:32]

    def gravar_tokens(self):
        self.gravar("tokens.json", self.tokens)
        os.chmod(self.caminho("tokens.json"), 0o600)
        self._tokens_mt = os.path.getmtime(self.caminho("tokens.json"))

    def abertas_ativas(self):
        """Máquinas abertas não bloqueadas com contato (ou criadas) nos últimos ABERTA_ATIVA_S."""
        lim = agora() - ABERTA_ATIVA_S
        n = 0
        for q in self.tokens.values():
            if q.get("classe") == "aberta" and not q.get("bloqueada"):
                m = self.maquinas.get(q["nome"]) or {}
                if max(int(m.get("vista") or 0), int(q.get("criado") or 0)) >= lim:
                    n += 1
        return n

    def limpar_abertas(self):
        """Remove máquinas abertas (não bloqueadas) sem contato há ABERTA_SUMIDA_S. Bloqueadas ficam (o bloqueio vale)."""
        lim = agora() - ABERTA_SUMIDA_S
        mudou = False
        for h, q in list(self.tokens.items()):
            if q.get("classe") == "aberta" and not q.get("bloqueada"):
                m = self.maquinas.get(q["nome"]) or {}
                if max(int(m.get("vista") or 0), int(q.get("criado") or 0)) < lim:
                    del self.tokens[h]
                    self.maquinas.pop(q["nome"], None)
                    mudou = True
        if mudou:
            self.gravar_tokens()
            self.gravar("maquinas.json", self.maquinas)

    def indice(self, depois=0, onde=("resultados", "indice.jsonl")):
        saida = []
        try:
            with open(self.caminho(*onde), encoding="utf-8") as f:
                for linha in f:
                    if linha.strip():
                        e = json.loads(linha)
                        if e.get("seq", 0) > depois:
                            saida.append(e)
        except FileNotFoundError:
            pass
        return saida

    def quem(self, token):
        if not token:
            return None
        with self.trava:   # tokens emitidos/revogados com o servidor no ar valem na hora
            try:
                mt = os.path.getmtime(self.caminho("tokens.json"))
            except OSError:
                mt = 0
            if mt != getattr(self, "_tokens_mt", None):
                self.tokens = self._ler("tokens.json", {})
                self._tokens_mt = mt
            return self.tokens.get(hashlib.sha256(token.encode()).hexdigest())


def casa_filtro(filtro, nome, info):
    """A tarefa serve para esta máquina? Filtro vazio = todas."""
    filtro = filtro or {}
    if filtro.get("maquinas") and nome not in filtro["maquinas"]:
        return False
    info = info or {}
    vram = info.get("vram_mb") or 0
    if filtro.get("vram_max_gb") is not None:
        if not vram or vram > filtro["vram_max_gb"] * 1024 + 256:
            return False
    if filtro.get("vram_min_gb") is not None:
        if not vram or vram < filtro["vram_min_gb"] * 1024 - 256:
            return False
    if filtro.get("gpu"):
        try:
            if not re.search(filtro["gpu"], info.get("gpu") or "", re.I):
                return False
        except re.error:
            return False
    return True


def progresso(tarefa, maquina):
    return tarefa.setdefault("por_maquina", {}).setdefault(
        maquina, {"validas": 0, "aquecimentos": 0, "falhas": 0, "concessao": None})


def limpar_descricao(v):
    """Texto informativo (o que a build testa), só para mostrar a quem roda: sem controle, até 200 caracteres."""
    v = "".join(c for c in str(v or "") if ord(c) >= 32 and ord(c) != 127).strip()
    return v[:200]


def validar_jogavel(j, dados):
    """A build "jogável": executável (e acompanhantes) já publicados, assinaturas e variáveis VICTORY_*."""
    exe = str(j.get("exe", ""))
    if not RE_SHA.match(exe) or not os.path.isfile(dados.caminho("exes", exe + ".exe")):
        raise ValueError("executável não publicado")
    perfil = str(j.get("perfil", "s")).lower()
    if perfil not in ("x", "s"):
        raise ValueError("perfil inválido")
    env = {}
    for k, v in (j.get("env") or {}).items():
        if not RE_VAR.match(k) or not RE_VALOR.match(str(v)) or ".." in str(v):
            raise ValueError("variável recusada: " + k)
        env[k] = str(v)
    acompanha = []
    for a in (j.get("acompanha") or []):
        caminho, sha = str(a.get("caminho", "")).replace("\\", "/"), str(a.get("sha256", ""))
        if not RE_ACOMPANHA.match(caminho) or not RE_SHA.match(sha) or not os.path.isfile(dados.caminho("exes", sha + ".exe")):
            raise ValueError("acompanhante recusado: " + caminho)
        acompanha.append({"caminho": caminho, "sha256": sha})
    nome = str(j.get("nome", ""))[:48]
    if not RE_TAREFA_NOME.match(nome):
        raise ValueError("nome inválido")
    return {"nome": nome, "exe": exe, "exe_assinatura": str(j.get("exe_assinatura", ""))[:1024], "perfil": perfil, "env": env,
            "acompanha": acompanha[:8], "acompanha_assinatura": str(j.get("acompanha_assinatura", ""))[:1024], "marcado": agora(),
            "descricao": limpar_descricao(j.get("descricao"))}


ACOES_PREPARAR = {"streamline", "fidelityfx"}
ROTEIROS = {"cidade-andar"}   # kit 19: roteiros de teclas da lista fechada do comum.ps1 (o servidor só escolhe o nome)   # streamline: baixa o Streamline SDK oficial da NVIDIA (preparar-streamline.ps1 do kit)


def validar_tarefa(t, dados):
    """Confere uma tarefa criada pelo orquestrador; devolve a versão normalizada."""
    tipo = t.get("tipo", "medir")
    filtro = t.get("filtro") or {}
    f = {}
    if filtro.get("maquinas"):
        f["maquinas"] = [m for m in filtro["maquinas"] if RE_NOME.match(str(m))]
    for k in ("vram_max_gb", "vram_min_gb"):
        if filtro.get(k) is not None:
            f[k] = float(filtro[k])
    if filtro.get("gpu"):
        re.compile(str(filtro["gpu"]))
        f["gpu"] = str(filtro["gpu"])[:100]
    aberta = bool(t.get("aberta"))
    if aberta:
        # Kit 18: tarefa para máquinas abertas = só medição padrão (sem downloads, sem pastas locais, sem máquina escolhida).
        if tipo != "medir":
            raise ValueError("tarefa aberta só pode ser de medição")
        if f.get("maquinas"):
            raise ValueError("tarefa aberta não escolhe máquinas")
        if any(str(k).endswith("_DIR") for k in (t.get("env") or {})):
            raise ValueError("tarefa aberta não aceita variáveis *_DIR")
        if t.get("save") or t.get("roteiro"):
            raise ValueError("tarefa aberta não aceita save próprio nem roteiro (só a cena padrão)")
    if tipo == "log":
        de = str(t.get("de", ""))
        if not re.match(r"^[A-Za-z0-9._-]{1,120}$", de) or not f.get("maquinas"):
            raise ValueError("pedido de log precisa de 'de' e de uma máquina")
        return {"tipo": "log", "de": de, "nome": "log", "filtro": f, "repeticoes": 1, "segundos": 60}
    if tipo == "jogo":
        if not f.get("maquinas"):
            raise ValueError("pedido de sessão de jogo precisa de uma máquina")
        return {"tipo": "jogo", "nome": "jogo", "filtro": f, "repeticoes": 1, "segundos": 60}
    if tipo == "preparar":
        # Kit 13: o trabalhador roda um script FIXO do próprio pacote assinado (lista fechada de ações).
        acao = str(t.get("acao", ""))
        if acao not in ACOES_PREPARAR:
            raise ValueError("ação de preparo desconhecida (conhecidas: %s)" % ", ".join(sorted(ACOES_PREPARAR)))
        return {"tipo": "preparar", "acao": acao, "nome": "preparar-" + acao, "filtro": f, "repeticoes": 1, "segundos": 2400}
    if tipo != "medir":
        raise ValueError("tipo desconhecido")
    nome = str(t.get("nome", ""))
    if not RE_TAREFA_NOME.match(nome):
        raise ValueError("nome inválido")
    exe = str(t.get("exe", ""))
    if not RE_SHA.match(exe) or not os.path.isfile(dados.caminho("exes", exe + ".exe")):
        raise ValueError("executável não publicado: " + exe[:12])
    perfil = str(t.get("perfil", "x")).lower()
    if perfil not in ("x", "s"):
        raise ValueError("perfil inválido")
    seg = int(t.get("segundos", 300))
    if not 20 <= seg <= 14400:
        raise ValueError("duração inválida")
    prints = sorted(int(p) for p in (t.get("prints") or []))
    if len(prints) > 12 or any(p < 1 or p > seg for p in prints):
        raise ValueError("prints inválidos")
    tk = t.get("teclas") or {}
    teclas = {"de": int(tk.get("de", 10)), "ate": int(tk.get("ate", 150)), "cada": int(tk.get("cada", 3))}
    if teclas["cada"] < 1 or teclas["de"] < 0 or teclas["ate"] > seg:
        raise ValueError("teclas inválidas")
    env = {}
    for k, v in (t.get("env") or {}).items():
        if not RE_VAR.match(k) or not RE_VALOR.match(str(v)) or ".." in str(v):
            raise ValueError("variável recusada: " + k)
        env[k] = str(v)
    save = str(t.get("save") or "")
    if save and (not RE_SHA.match(save) or not os.path.isfile(dados.caminho("saves", save + ".zip"))):
        raise ValueError("save não publicado")
    acompanha = []
    for a in (t.get("acompanha") or []):
        caminho, sha = str(a.get("caminho", "")).replace("\\", "/"), str(a.get("sha256", ""))
        if not RE_ACOMPANHA.match(caminho) or ".." in caminho or not RE_SHA.match(sha):
            raise ValueError("acompanhante recusado: " + caminho)
        if not os.path.isfile(dados.caminho("exes", sha + ".exe")):
            raise ValueError("acompanhante não publicado: " + caminho)
        acompanha.append({"caminho": caminho, "sha256": sha})
    if len(acompanha) > 8:
        raise ValueError("acompanhantes demais")
    rep = int(t.get("repeticoes", 1))
    if not 1 <= rep <= 50:
        raise ValueError("repetições inválidas")
    extra = {"aberta": True} if aberta else {}
    roteiro = str(t.get("roteiro") or "")
    if roteiro:
        if roteiro not in ROTEIROS:
            raise ValueError("roteiro desconhecido (conhecidos: %s)" % ", ".join(sorted(ROTEIROS)))
        extra["roteiro"] = roteiro
    if t.get("linhas_chave"):
        extra["linhas_chave"] = validar_chaves(t["linhas_chave"])   # lista própria da tarefa; senão vale a do servidor
    return {**extra,"tipo": "medir", "nome": nome, "exe": exe, "exe_assinatura": str(t.get("exe_assinatura", ""))[:1024],
            "perfil": perfil, "segundos": seg, "prints": prints, "teclas": teclas, "env": env,
            "save": save, "save_assinatura": str(t.get("save_assinatura", ""))[:1024],
            "acompanha": acompanha, "acompanha_assinatura": str(t.get("acompanha_assinatura", ""))[:1024],
            "filtro": f, "repeticoes": rep, "descricao": limpar_descricao(t.get("descricao"))}


class Pedido(BaseHTTPRequestHandler):
    server_version = "kit-victory/1"
    protocol_version = "HTTP/1.1"
    dados = None  # preenchido em servir()

    # ---- utilidades ----
    def log_message(self, formato, *args):
        # Nunca grava o IP em claro (nem de convidadas nem de abertas/anônimos): só um hash curto com sal, para
        # distinguir origens e depurar o limite por IP. O IP real só vive em memória, o tempo do pedido.
        try:
            origem = "ip#" + self.dados.ip_hash(self.client_address[0])[:12]
        except Exception:
            origem = "ip#?"
        sys.stderr.write("%s %s %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), origem, formato % args))

    def setup(self):
        super().setup()
        self.connection.settimeout(60)   # por operação de socket (um envio grande segue valendo); abertas: TIMEOUT_ABERTA

    def drenar(self):
        """Lê o corpo ainda não lido (até 1 MB) antes de responder cedo (401/403/429...): sem isso, fechar o socket com
        dados pendentes vira RST no Windows e o cliente vê "conexão fechada" em vez da resposta."""
        if getattr(self, "_corpo_lido", False):
            return
        self._corpo_lido = True
        try:
            n = int(self.headers.get("Content-Length", "0"))
        except (ValueError, AttributeError):
            return
        if 0 < n <= 1024 * 1024:
            try:
                self.rfile.read(n)
            except OSError:
                pass

    def responder(self, status, objeto=None, corpo=None, tipo="application/json"):
        if status >= 400:
            self.drenar()
        if corpo is None:
            corpo = b"" if objeto is None else json.dumps(objeto, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", tipo)
        self.send_header("Content-Length", str(len(corpo)))
        self.send_header("Connection", "close")
        self.end_headers()
        if corpo:
            self.wfile.write(corpo)
        self.close_connection = True

    def enviar_arquivo(self, caminho):
        try:
            tam = os.path.getsize(caminho)
            f = open(caminho, "rb")
        except OSError:
            return self.responder(404, {"erro": "não encontrado"})
        with f:
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", str(tam))
            self.send_header("Connection", "close")
            self.end_headers()
            while True:
                bloco = f.read(256 * 1024)
                if not bloco:
                    break
                self.wfile.write(bloco)
        self.close_connection = True

    def corpo(self, limite):
        try:
            n = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            n = -1
        if n < 0 or n > limite:
            self._corpo_lido = True      # não drena um corpo grande demais
            self.responder(413, {"erro": "corpo grande demais"})
            return None
        self._corpo_lido = True
        return self.rfile.read(n) if n else b""

    def corpo_json(self):
        b = self.corpo(MAX_JSON)
        if b is None:
            return None
        try:
            j = json.loads(b.decode("utf-8") or "{}")
            return j if isinstance(j, dict) else {}
        except (ValueError, UnicodeDecodeError):
            self.responder(400, {"erro": "JSON inválido"})
            return None

    def ip_ok(self):
        """Limite por IP (anônimos e máquinas abertas). False = já respondeu 429."""
        if self.dados.limites.contar(("ip", self.dados.ip_hash(self.client_address[0])), 60, LIM_REQ_MIN):
            return True
        self.responder(429, {"erro": "pedidos demais; tente mais tarde"})
        return False

    def autenticar(self):
        cab = self.headers.get("Authorization", "")
        quem = self.dados.quem(cab[7:].strip()) if cab.startswith("Bearer ") else None
        if not quem:
            if not self.ip_ok():
                return None
            time.sleep(0.5)
            self.responder(401, {"erro": "token inválido"})
            return None
        if quem.get("bloqueada"):
            self.responder(403, {"erro": "máquina bloqueada", "bloqueada": True})
            return None
        return quem

    # ---- rotas ----
    def do_GET(self):
        self.rota("GET")

    def do_POST(self):
        self.rota("POST")

    def rota(self, metodo):
        try:
            u = urlparse(self.path)
            partes = [p for p in u.path.split("/") if p]
            if partes[:1] != ["api"]:
                return self.responder(404, {"erro": "não encontrado"})
            if partes[1:] == ["abrir"] and metodo == "POST":
                return self.abrir()      # kit 18: auto-registro, sem token
            if partes[1:] in (["kit"], ["kit", "pacote"]) and metodo == "GET":
                return self.kit_anonimo(partes[2:])   # kit 21: "há atualização?" do launcher, sem token (só leitura)
            quem = self.autenticar()
            if not quem:
                return
            p = partes[1:]
            if p[:1] == ["admin"]:
                if not quem.get("admin"):
                    return self.responder(403, {"erro": "só o orquestrador"})
                return self.admin(metodo, p[1:], parse_qs(u.query))
            if quem.get("admin"):
                return self.responder(403, {"erro": "token de orquestrador não roda tarefas"})
            if quem.get("classe") == "aberta":
                return self.trabalhador_aberto(metodo, p, quem["nome"])
            return self.trabalhador(metodo, p, quem["nome"])
        except (BrokenPipeError, ConnectionError, TimeoutError, ssl.SSLError):
            self.close_connection = True
        except Exception as e:  # nunca derruba o servidor por causa de um pedido
            sys.stderr.write("erro interno: %r\n" % (e,))
            try:
                self.responder(500, {"erro": "erro interno"})
            except Exception:
                pass

    # ---- trabalhador ----
    def trabalhador(self, metodo, p, nome):
        d = self.dados
        if metodo == "POST" and p == ["registrar"]:
            info = self.corpo_json()
            if info is None:
                return
            info["nome"] = nome
            with d.trava:
                m = d.maquinas.setdefault(nome, {"registrada": agora()})
                m.update({"info": info, "vista": agora(), "estado": "livre"})
                d.gravar("maquinas.json", d.maquinas)
            return self.responder(200, {"nome": nome, "kit": d.kit})

        if metodo == "POST" and p == ["pulso"]:
            j = self.corpo_json()
            if j is None:
                return
            with d.trava:
                m = d.maquinas.setdefault(nome, {"registrada": agora()})
                m.update({"vista": agora(), "estado": str(j.get("estado", "?"))[:20], "motivo": str(j.get("motivo", ""))[:40]})
                med = j.get("medicao")
                if isinstance(med, dict):   # kit 12: pulso durante a medição
                    def num(v):
                        try:
                            return None if v is None else int(v)
                        except (TypeError, ValueError):
                            return None
                    m["medicao"] = {"tarefa": str(med.get("tarefa", ""))[:16], "nome": str(med.get("nome", ""))[:48], "fase": str(med.get("fase", ""))[:40],
                                    "decorrido_s": num(med.get("decorrido_s")), "segundos": num(med.get("segundos")), "vivo": bool(med.get("vivo")),
                                    "janela": bool(med.get("janela")), "cpu_s": num(med.get("cpu_s")), "codigo": num(med.get("codigo")), "em": agora()}
                elif m.get("estado") != "rodando":
                    m.pop("medicao", None)
                d.gravar("maquinas.json", d.maquinas)
            return self.responder(200, {})

        if metodo == "POST" and p == ["tarefa", "pegar"]:
            if self.corpo_json() is None:
                return
            with d.trava:
                m = d.maquinas.setdefault(nome, {"registrada": agora()})
                info = m.get("info")
                escolhida = None
                for t in d.fila["tarefas"]:
                    if t.get("cancelada") or t.get("aberta") or not casa_filtro(t.get("filtro"), nome, info):
                        continue      # tarefas abertas são um conjunto à parte, só das máquinas abertas
                    if t.get("acompanha") and int((info or {}).get("kit") or 0) < 2:
                        continue      # trabalhador antigo não sabe levar arquivos acompanhantes
                    if t.get("tipo") == "jogo" and int((info or {}).get("kit") or 0) < 7:
                        continue      # só o kit 7 sabe juntar a sessão de jogo
                    if (t.get("tipo") == "preparar" or (t.get("env") or {}).get("VICTORY_STREAMLINE_DIR")) and int((info or {}).get("kit") or 0) < 13:
                        continue      # só o kit 13 sabe preparar o Streamline e apontar o VICTORY_STREAMLINE_DIR
                    if ((t.get("tipo") == "preparar" and t.get("acao") == "fidelityfx") or (t.get("env") or {}).get("VICTORY_FIDELITYFX_DIR")) and int((info or {}).get("kit") or 0) < 17:
                        continue      # só o kit 17 sabe preparar o FidelityFX e apontar o VICTORY_FIDELITYFX_DIR
                    if t.get("roteiro") and int((info or {}).get("kit") or 0) < 19:
                        continue      # só o kit 19 conhece os roteiros de teclas
                    pr = progresso(t, nome)
                    if pr["validas"] >= t["repeticoes"] or pr["falhas"] >= MAX_FALHAS:
                        continue
                    if pr["concessao"] and pr["concessao"] + t["segundos"] + FOLGA_CONCESSAO > agora():
                        continue
                    # a que tem menos execuções válidas primeiro: variantes A/B saem intercaladas
                    chave = (pr["validas"], t["criada"], t["id"])
                    if escolhida is None or chave < escolhida[0]:
                        escolhida = (chave, t)
                m.update({"vista": agora(), "estado": "rodando" if escolhida else "livre", "motivo": ""})
                if escolhida:
                    t = escolhida[1]
                    progresso(t, nome)["concessao"] = agora()
                    m["tarefa"] = t["id"]
                    d.gravar("tarefas.json", d.fila)
                d.gravar("maquinas.json", d.maquinas)
            if not escolhida:
                return self.responder(200, {"tarefa": None, "kit": d.kit})
            envio = {k: v for k, v in escolhida[1].items() if k not in ("por_maquina", "filtro", "criada", "cancelada", "repeticoes")}
            if envio.get("tipo", "medir") == "medir" and "linhas_chave" not in envio:
                envio["linhas_chave"] = list(d.linhas_chave)
            return self.responder(200, {"tarefa": envio, "kit": d.kit})

        if metodo == "POST" and len(p) == 3 and p[0] == "tarefa" and p[1] in ("devolver", "recusar") and RE_ID.match(p[2]):
            j = self.corpo_json()
            if j is None:
                return
            with d.trava:
                for t in d.fila["tarefas"]:
                    if t["id"] == p[2]:
                        pr = progresso(t, nome)
                        pr["concessao"] = None
                        if p[1] == "recusar":
                            pr["falhas"] = MAX_FALHAS
                            pr["recusa"] = str(j.get("motivo", ""))[:200]
                        d.gravar("tarefas.json", d.fila)
            return self.responder(200, {})

        if metodo == "GET" and p == ["jogavel"]:
            jm = d.jogavel_maq.get(nome)
            kit_maq = int(((d.maquinas.get(nome) or {}).get("info") or {}).get("kit") or 0)
            if jm and (kit_maq >= 13 or not (jm.get("env") or {}).get("VICTORY_STREAMLINE_DIR")) and (kit_maq >= 17 or not (jm.get("env") or {}).get("VICTORY_FIDELITYFX_DIR")):
                return self.responder(200, {"jogavel": jm})   # alternativa desta máquina (Streamline só com kit 13+)
            if not d.jogavel:
                return self.responder(404, {"erro": "nenhuma build jogável marcada"})
            return self.responder(200, {"jogavel": d.jogavel})

        if metodo == "GET" and len(p) == 2 and p[0] in ("exe", "save") and RE_SHA.match(p[1]):
            return self.enviar_arquivo(d.caminho("exes", p[1] + ".exe") if p[0] == "exe" else d.caminho("saves", p[1] + ".zip"))

        if metodo == "GET" and p == ["mp"]:
            # Kit 18: segredo do relay do multiplayer só para máquinas convidadas (sai do comum.ps1, que vai a pacote público).
            # mp_segredo.txt (uma linha, gravada pela sessão do relay na troca) vale sobre o mp.json; relay: mp.json ou o padrão.
            mp = d._ler("mp.json", None)
            mp = mp if isinstance(mp, dict) else {}
            try:
                with open(d.caminho("mp_segredo.txt"), encoding="utf-8") as f:
                    mp["segredo"] = f.read().strip()
            except OSError:
                pass
            relay = str(mp.get("relay") or "131.196.198.65:30160")
            if not re.match(r"^[A-Za-z0-9]{8,64}$", str(mp.get("segredo", ""))) or not re.match(r"^[0-9A-Za-z.-]{1,64}:\d{1,5}$", relay):
                return self.responder(404, {"erro": "multiplayer não configurado no servidor"})
            pacote = d._ler("mp_pacote.json", None)   # kit 18: zip assinado (cliente + script que o carrega), baixado por /api/exe/<sha>
            if not isinstance(pacote, dict) or not RE_SHA.match(str(pacote.get("sha256", ""))):
                pacote = None
            return self.responder(200, {"relay": relay, "segredo": mp["segredo"],
                                        "pacote": {"sha256": pacote["sha256"], "assinatura": pacote.get("assinatura", "")} if pacote else None})

        if metodo == "GET" and p == ["save-padrao"]:
            return self.responder_save_padrao()

        if metodo == "POST" and p == ["jogo", "sessao"]:
            return self.receber_sessao(nome)

        if metodo == "POST" and len(p) == 2 and p[0] == "resultado" and RE_ID.match(p[1]):
            return self.receber_resultado(nome, p[1])
        return self.responder(404, {"erro": "não encontrado"})

    # ---- kit 18: máquinas abertas ----
    def corpo_json_limite(self, limite):
        b = self.corpo(limite)
        if b is None:
            return None
        try:
            j = json.loads(b.decode("utf-8") or "{}")
            return j if isinstance(j, dict) else {}
        except (ValueError, UnicodeDecodeError):
            self.responder(400, {"erro": "JSON inválido"})
            return None

    def kit_anonimo(self, resto):
        """Kit 21: versão anunciada do kit (com a assinatura do orquestrador) e o pacote DESSA versão, sem token.
        Só leitura: não registra nada nem recebe nada além do pedido. Limite por IP como os outros anônimos."""
        d = self.dados
        self.connection.settimeout(TIMEOUT_ABERTA)
        if not self.ip_ok():
            return
        kit = d.kit
        if not isinstance(kit, dict) or not RE_SHA.match(str(kit.get("sha256", ""))):
            return self.responder(404, {"erro": "nenhuma versão do kit anunciada"})
        if not resto:
            return self.responder(200, {"kit": {"versao": kit.get("versao"), "sha256": kit["sha256"], "assinatura": kit.get("assinatura", "")}})
        if not d.limites.contar(("kitpacote", d.ip_hash(self.client_address[0])), 3600, 30):
            return self.responder(429, {"erro": "downloads demais; tente mais tarde"})
        return self.enviar_arquivo(d.caminho("exes", kit["sha256"] + ".exe"))

    def abrir(self):
        """Auto-registro sem convite. Corpo: {pedido: id aleatório do cliente (guarda o lugar na espera), ficha: {...}}."""
        d = self.dados
        self.connection.settimeout(TIMEOUT_ABERTA)
        if not self.ip_ok():
            return
        iph = d.ip_hash(self.client_address[0])
        j = self.corpo_json_limite(MAX_FICHA_ABERTA)
        if j is None:
            return
        pedido = str(j.get("pedido") or "")
        if not RE_PEDIDO.match(pedido):
            return self.responder(400, {"erro": "pedido inválido"})
        with d.trava:
            cfg = d.abertas
            if not cfg.get("ativo"):
                return self.responder(403, {"erro": "a participação sem convite está fechada agora", "fechado": True})
            if iph in (cfg.get("bloqueados_ip") or {}):
                return self.responder(403, {"erro": "participação bloqueada", "bloqueada": True})
            d.tokens = d._ler("tokens.json", {})      # pode ter mudado por fora (comando token/revogar)
            d.limpar_abertas()
            ag = agora()
            espera = [e for e in (cfg.get("espera") or []) if ag - int(e.get("visto") or 0) < ESPERA_VALIDADE_S]
            pos = next((i for i, e in enumerate(espera) if e.get("id") == pedido), None)
            if pos is None:
                if len(espera) >= 2000:
                    return self.responder(503, {"erro": "fila de espera cheia; tente mais tarde"})
                espera.append({"id": pedido, "desde": ag, "visto": ag})
                pos = len(espera) - 1
            else:
                espera[pos]["visto"] = ag
            vagas = int(cfg.get("teto") or 0) - d.abertas_ativas()
            if pos >= vagas:
                cfg["espera"] = espera
                d.gravar("abertas.json", cfg)
                return self.responder(200, {"espera": pos - max(vagas, 0) + 1})
            if not d.limites.contar(("registro", iph), 86400, LIM_REGISTROS_IP_DIA):
                cfg["espera"] = espera
                d.gravar("abertas.json", cfg)
                return self.responder(429, {"erro": "registros demais deste endereço hoje; tente amanhã"})
            del espera[pos]
            cfg["espera"] = espera
            d.gravar("abertas.json", cfg)
            nomes = {q["nome"] for q in d.tokens.values()} | set(d.maquinas)
            nome = "ab-" + secrets.token_hex(4)
            while nome in nomes:
                nome = "ab-" + secrets.token_hex(4)
            token = secrets.token_urlsafe(32)
            d.tokens[hashlib.sha256(token.encode()).hexdigest()] = {"nome": nome, "admin": False, "classe": "aberta", "criado": ag}
            d.gravar_tokens()
            d.maquinas[nome] = {"registrada": ag, "classe": "aberta", "info": limpar_ficha(j.get("ficha"), nome), "vista": ag,
                                "estado": "livre", "ip_h": iph}
            d.gravar("maquinas.json", d.maquinas)
        return self.responder(200, {"nome": nome, "token": token})

    def gravar_maquinas_aberta(self):
        """Sinal de vida de máquina aberta: com dezenas delas, gravar maquinas.json a cada pedido é desperdício (chame com a trava)."""
        d = self.dados
        if time.time() - d.maq_gravada >= GRAVAR_MAQ_ABERTA_S:
            d.gravar("maquinas.json", d.maquinas)
            d.maq_gravada = time.time()

    def responder_save_padrao(self):
        sp = self.dados.save_padrao
        if not isinstance(sp, dict) or not RE_SHA.match(str(sp.get("sha256", ""))):
            return self.responder(404, {"erro": "sem save padrão no servidor"})
        return self.responder(200, {"sha256": sp["sha256"], "assinatura": sp.get("assinatura", "")})

    def exe_permitido_aberta(self, tipo, sha):
        """Máquina aberta só baixa o que uma tarefa aberta, a jogável global ou a atualização do kit usam."""
        d = self.dados
        if tipo == "exe" and d.kit and d.kit.get("sha256") == sha:
            return True
        if tipo == "save" and isinstance(d.save_padrao, dict) and d.save_padrao.get("sha256") == sha:
            return True
        j = self.jogavel_aberta()
        if tipo == "exe" and j and (j.get("exe") == sha or any(a.get("sha256") == sha for a in j.get("acompanha") or [])):
            return True
        for t in d.fila["tarefas"]:
            if t.get("aberta") and not t.get("cancelada"):
                if tipo == "exe" and (t.get("exe") == sha or any(a.get("sha256") == sha for a in t.get("acompanha") or [])):
                    return True
                if tipo == "save" and t.get("save") == sha:
                    return True
        return False

    def jogavel_aberta(self):
        """A jogável global, se ela servir a uma máquina aberta (nada de pastas preparadas na máquina)."""
        j = self.dados.jogavel
        if not j or any(str(k).endswith("_DIR") for k in (j.get("env") or {})):
            return None
        return j

    def trabalhador_aberto(self, metodo, p, nome):
        d = self.dados
        self.connection.settimeout(TIMEOUT_ABERTA)
        if not self.ip_ok():
            return
        if not d.limites.contar(("maq", nome), 60, LIM_REQ_MIN):
            return self.responder(429, {"erro": "pedidos demais; tente mais tarde"})
        iph = d.ip_hash(self.client_address[0])

        if metodo == "POST" and p == ["registrar"]:
            info = self.corpo_json_limite(MAX_FICHA_ABERTA)
            if info is None:
                return
            with d.trava:
                m = d.maquinas.setdefault(nome, {"registrada": agora(), "classe": "aberta"})
                m.update({"info": limpar_ficha(info, nome), "vista": agora(), "estado": "livre", "ip_h": iph, "classe": "aberta"})
                d.gravar("maquinas.json", d.maquinas)
            return self.responder(200, {"nome": nome, "kit": d.kit, "classe": "aberta"})

        if metodo == "POST" and p == ["pulso"]:
            j = self.corpo_json_limite(4096)
            if j is None:
                return
            with d.trava:
                m = d.maquinas.setdefault(nome, {"registrada": agora(), "classe": "aberta"})
                m.update({"vista": agora(), "estado": texto_seguro(j.get("estado"), 20), "motivo": texto_seguro(j.get("motivo"), 40), "ip_h": iph})
                m.pop("medicao", None)
                self.gravar_maquinas_aberta()
            return self.responder(200, {})

        if metodo == "POST" and p == ["tarefa", "pegar"]:
            if self.corpo_json_limite(4096) is None:
                return
            with d.trava:
                m = d.maquinas.setdefault(nome, {"registrada": agora(), "classe": "aberta"})
                info = m.get("info")
                n_max = max(1, min(10, int(d.abertas.get("n") or 2)))
                escolhida = None
                if int((info or {}).get("kit") or 0) >= 18:
                    for t in d.fila["tarefas"]:
                        if not t.get("aberta") or t.get("cancelada") or t.get("tipo") != "medir" or not casa_filtro(t.get("filtro"), nome, info):
                            continue
                        pr = progresso(t, nome)
                        if pr["validas"] >= n_max or pr["falhas"] >= MAX_FALHAS:
                            continue
                        if pr["concessao"] and pr["concessao"] + t["segundos"] + FOLGA_CONCESSAO > agora():
                            continue
                        chave = (pr["validas"], t["criada"], t["id"])
                        if escolhida is None or chave < escolhida[0]:
                            escolhida = (chave, t)
                m.update({"vista": agora(), "estado": "rodando" if escolhida else "livre", "motivo": "", "ip_h": iph})
                if escolhida:
                    progresso(escolhida[1], nome)["concessao"] = agora()
                    m["tarefa"] = escolhida[1]["id"]
                    d.gravar("tarefas.json", d.fila)
                self.gravar_maquinas_aberta()
            if not escolhida:
                return self.responder(200, {"tarefa": None, "kit": d.kit})
            envio = {k: v for k, v in escolhida[1].items() if k not in ("por_maquina", "filtro", "criada", "cancelada", "repeticoes", "aberta", "redistribuida")}
            if "linhas_chave" not in envio:
                envio["linhas_chave"] = list(d.linhas_chave)
            return self.responder(200, {"tarefa": envio, "kit": d.kit})

        if metodo == "POST" and len(p) == 3 and p[0] == "tarefa" and p[1] in ("devolver", "recusar") and RE_ID.match(p[2]):
            j = self.corpo_json_limite(4096)
            if j is None:
                return
            with d.trava:
                for t in d.fila["tarefas"]:
                    if t["id"] == p[2] and t.get("aberta"):
                        pr = progresso(t, nome)
                        pr["concessao"] = None
                        if p[1] == "recusar":
                            pr["falhas"] = MAX_FALHAS
                            pr["recusa"] = texto_seguro(j.get("motivo"), 120)
                        d.gravar("tarefas.json", d.fila)
            return self.responder(200, {})

        if metodo == "GET" and p == ["save-padrao"]:
            return self.responder_save_padrao()

        if metodo == "GET" and p == ["jogavel"]:
            j = self.jogavel_aberta()
            if not j:
                return self.responder(404, {"erro": "nenhuma build jogável para este kit"})
            return self.responder(200, {"jogavel": j})

        if metodo == "GET" and len(p) == 2 and p[0] in ("exe", "save") and RE_SHA.match(p[1]):
            with d.trava:
                ok = self.exe_permitido_aberta(p[0], p[1])
            if not ok:
                return self.responder(403, {"erro": "arquivo não liberado para esta máquina"})
            return self.enviar_arquivo(d.caminho("exes", p[1] + ".exe") if p[0] == "exe" else d.caminho("saves", p[1] + ".zip"))

        if metodo == "POST" and len(p) == 2 and p[0] == "resultado" and RE_ID.match(p[1]):
            return self.receber_resultado_aberto(nome, p[1])
        return self.responder(403, {"erro": "não disponível para máquinas abertas"})

    def receber_resultado_aberto(self, nome, tarefa_id):
        d = self.dados
        try:
            n = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            n = -1
        if n <= 0 or n > MAX_RESULTADO_ABERTA:
            self._corpo_lido = True
            return self.responder(413, {"erro": "resultado grande demais"})
        if not d.limites.contar(("envios", nome), 86400, LIM_ENVIOS_DIA) or not d.limites.contar(("bytes", nome), 86400, LIM_BYTES_DIA, n):
            return self.responder(429, {"erro": "cota diária de envios atingida"})
        self._corpo_lido = True
        b = self.rfile.read(n)
        with d.trava:
            t = next((x for x in d.fila["tarefas"] if x["id"] == tarefa_id and x.get("aberta")), None)
        if t is None:
            return self.responder(404, {"erro": "tarefa desconhecida para esta máquina"})
        try:
            zipnovo, limpo = sanear_resultado_aberto(b, t, nome)
        except Exception:
            return self.responder(400, {"erro": "zip de resultado inválido"})
        with d.trava:
            pr = progresso(t, nome)
            pr["concessao"] = None
            r = limpo["resumo"]
            aquec = limpo["aquecimento"]
            valida = not aquec and bool(r.get("n"))
            if aquec:
                pr["aquecimentos"] += 1
                if not r.get("n") and limpo["saida"] == "saiu":
                    pr["falhas"] += 1
            elif valida:
                pr["validas"] += 1
            else:
                pr["falhas"] += 1
            d.seq_aberto += 1
            seq = d.seq_aberto
            pasta = d.caminho("resultados-abertos", nome)
            os.makedirs(pasta, exist_ok=True)
            arquivo = "%06d__%s.zip" % (seq, t["id"])
            with open(os.path.join(pasta, arquivo), "wb") as f:
                f.write(zipnovo)
            d.bytes_abertos += len(zipnovo)
            mq = limpo["maquina"]
            entrada = {"seq": seq, "maquina": nome, "classe": "aberta", "nao_verificado": True, "tarefa": t["id"], "nome": t.get("nome"),
                       "tipo": "medir", "exe": t.get("exe"), "perfil": t.get("perfil"), "env": t.get("env"), "arquivo": arquivo,
                       "recebido": agora(), "aquecimento": aquec, "valida": valida, "ms": numero(r.get("ms")), "gpu_ms": numero(r.get("gpu")),
                       "placa": mq.get("gpu"), "vram_mb": mq.get("vram_mb"), "cpu": mq.get("cpu"), "ram_gb": mq.get("ram_gb"),
                       "windows": mq.get("windows"), "driver": mq.get("driver"), "saida": limpo["saida"], "uso_pc_s": limpo["segundos_com_uso_do_pc"],
                       "bytes": len(zipnovo)}
            with open(d.caminho("resultados-abertos", "indice.jsonl"), "a", encoding="utf-8") as f:
                f.write(json.dumps(entrada, ensure_ascii=True) + "\n")
            m = d.maquinas.setdefault(nome, {"registrada": agora(), "classe": "aberta"})
            m.update({"vista": agora(), "estado": "livre"})
            d.gravar("tarefas.json", d.fila)
            d.gravar("maquinas.json", d.maquinas)
            if d.bytes_abertos > COTA_ABERTAS:
                self.aplicar_cota()
        return self.responder(200, {"seq": seq})

    def aplicar_cota(self):
        """Apaga os resultados abertos mais antigos (pelo número de sequência) até caber na cota."""
        d = self.dados
        arqs = []
        for pd in os.scandir(d.caminho("resultados-abertos")):
            if pd.is_dir():
                for e in os.scandir(pd.path):
                    if e.is_file() and re.match(r"^\d{6,}__", e.name):
                        arqs.append((int(e.name.split("__")[0]), e.path, e.stat().st_size))
        total = sum(a[2] for a in arqs)
        for _, caminho, tam in sorted(arqs):
            if total <= COTA_ABERTAS * 0.95:
                break
            try:
                os.remove(caminho)
                total -= tam
            except OSError:
                pass
        d.bytes_abertos = total

    def receber_resultado(self, nome, tarefa_id):
        d = self.dados
        b = self.corpo(MAX_RESULTADO)
        if b is None:
            return
        resumo = {}
        try:
            with zipfile.ZipFile(io.BytesIO(b)) as z:
                inf = z.getinfo("resultado.json")
                if inf.file_size > 2 * 1024 * 1024:
                    raise ValueError("resultado.json grande demais")
                resumo = json.loads(z.read(inf).decode("utf-8-sig"))
        except Exception:
            return self.responder(400, {"erro": "zip de resultado inválido"})
        with d.trava:
            t = next((x for x in d.fila["tarefas"] if x["id"] == tarefa_id), None)
            if t is None or not casa_filtro(t.get("filtro"), nome, d.maquinas.get(nome, {}).get("info")):
                return self.responder(404, {"erro": "tarefa desconhecida para esta máquina"})
            pr = progresso(t, nome)
            pr["concessao"] = None
            r = resumo.get("resumo") or {}
            aquec = bool(resumo.get("aquecimento"))
            valida = t["tipo"] in ("log", "jogo") or (t["tipo"] == "preparar" and resumo.get("ok") is True) or (t["tipo"] == "medir" and not aquec and bool(r.get("n")))
            if aquec:
                pr["aquecimentos"] += 1
                if not r.get("n") and resumo.get("saida") == "saiu":
                    pr["falhas"] += 1     # nem o aquecimento chegou à cena: conta como falha
            elif valida:
                pr["validas"] += 1
            else:
                pr["falhas"] += 1
            d.seq_resultado += 1
            seq = d.seq_resultado
            pasta = d.caminho("resultados", nome)
            os.makedirs(pasta, exist_ok=True)
            arquivo = "%06d__%s.zip" % (seq, tarefa_id)
            with open(os.path.join(pasta, arquivo), "wb") as f:
                f.write(b)
            entrada = {"seq": seq, "maquina": nome, "tarefa": tarefa_id, "nome": t.get("nome"), "tipo": t["tipo"],
                       "arquivo": arquivo, "recebido": agora(), "aquecimento": aquec, "valida": valida,
                       "ms": r.get("ms"), "gpu": r.get("gpu"), "saida": resumo.get("saida"), "exec": resumo.get("exec"),
                       "bytes": len(b)}
            if t["tipo"] == "preparar":
                entrada["linha"] = re.sub(r"[\x00-\x1f\x7f]", "", str(resumo.get("linha") or ""))[:300]
                entrada["codigo"] = resumo.get("codigo")
            with open(d.caminho("resultados", "indice.jsonl"), "a", encoding="utf-8") as f:
                f.write(json.dumps(entrada, ensure_ascii=False) + "\n")
            m = d.maquinas.setdefault(nome, {"registrada": agora()})
            m.update({"vista": agora(), "estado": "livre"}); m.pop("medicao", None)
            d.gravar("tarefas.json", d.fila)
            d.gravar("maquinas.json", d.maquinas)
        return self.responder(200, {"seq": seq})

    def receber_sessao(self, nome):
        d = self.dados
        b = self.corpo(MAX_SESSAO)
        if b is None:
            return
        try:
            with zipfile.ZipFile(io.BytesIO(b)) as z:
                inf = z.getinfo("resultado.json")
                if inf.file_size > 2 * 1024 * 1024:
                    raise ValueError("resultado.json grande demais")
                resumo = json.loads(z.read(inf).decode("utf-8-sig"))
            if resumo.get("tipo") != "jogo":
                raise ValueError("não é uma sessão de jogo")
        except Exception:
            return self.responder(400, {"erro": "zip de sessão inválido"})
        sessao = {k: resumo.get(k) for k in ("exec", "build", "inicio_utc", "duracao_s", "fps", "draws", "codigo_saida", "fechou_sozinho", "saida")}
        pj = resumo.get("pasta_jogo")
        if isinstance(pj, dict):
            sessao["pasta_jogo"] = {"ok": bool(pj.get("ok")), "faltam": [str(x)[:60] for x in (pj.get("faltam") or [])][:12]}
        with d.trava:
            d.seq_resultado += 1
            seq = d.seq_resultado
            pasta = d.caminho("resultados", nome)
            os.makedirs(pasta, exist_ok=True)
            arquivo = "%06d__sessao-jogo.zip" % seq
            with open(os.path.join(pasta, arquivo), "wb") as f:
                f.write(b)
            entrada = {"seq": seq, "maquina": nome, "tarefa": "sessao-jogo", "nome": str(resumo.get("exec") or "jogo")[:60], "tipo": "jogo",
                       "arquivo": arquivo, "recebido": agora(), "aquecimento": False, "valida": True,
                       "ms": None, "gpu": None, "saida": resumo.get("saida"), "exec": resumo.get("exec"), "bytes": len(b)}
            with open(d.caminho("resultados", "indice.jsonl"), "a", encoding="utf-8") as f:
                f.write(json.dumps(entrada, ensure_ascii=False) + "\n")
            m = d.maquinas.setdefault(nome, {"registrada": agora()})
            m["ultimo_jogo"] = dict(sessao, recebido=agora())
            d.gravar("maquinas.json", d.maquinas)
        return self.responder(200, {"seq": seq})

    # ---- orquestrador ----
    def admin(self, metodo, p, consulta):
        d = self.dados
        if metodo == "GET" and p == ["estado"]:
            with d.trava:
                return self.responder(200, {"agora": agora(), "maquinas": d.maquinas, "tarefas": d.fila["tarefas"], "kit": d.kit, "jogavel": d.jogavel, "jogavel_maquinas": d.jogavel_maq})

        if metodo == "GET" and len(p) == 2 and p[0] in ("exe", "save") and RE_SHA.match(p[1]):
            arq = d.caminho("exes", p[1] + ".exe") if p[0] == "exe" else d.caminho("saves", p[1] + ".zip")
            return self.responder(200 if os.path.isfile(arq) else 404, {"existe": os.path.isfile(arq)})

        if metodo == "POST" and p in (["exe"], ["save"]):
            b = self.corpo(MAX_EXE if p == ["exe"] else MAX_SAVE)
            if b is None:
                return
            if not b:
                return self.responder(400, {"erro": "vazio"})
            sha = hashlib.sha256(b).hexdigest()
            arq = d.caminho("exes", sha + ".exe") if p == ["exe"] else d.caminho("saves", sha + ".zip")
            if not os.path.isfile(arq):
                with open(arq + ".tmp", "wb") as f:
                    f.write(b)
                os.replace(arq + ".tmp", arq)
            return self.responder(200, {"sha256": sha, "bytes": len(b)})

        if p == ["jogavel"] and metodo in ("GET", "POST"):
            if metodo == "POST":
                j = self.corpo_json()
                if j is None:
                    return
                maq = j.get("maquina")
                if maq is not None and not RE_NOME.match(str(maq)):
                    return self.responder(400, {"erro": "nome de máquina inválido"})
                if maq is not None and j.get("remover"):
                    with d.trava:
                        d.jogavel_maq.pop(str(maq), None)
                        d.gravar("jogavel_maquinas.json", d.jogavel_maq)
                    return self.responder(200, {"jogavel": d.jogavel, "jogavel_maquinas": d.jogavel_maq})
                try:
                    novo = validar_jogavel(j, d)
                except (ValueError, TypeError, AttributeError) as e:
                    return self.responder(400, {"erro": str(e)})
                with d.trava:
                    if maq is not None:
                        d.jogavel_maq[str(maq)] = novo
                        d.gravar("jogavel_maquinas.json", d.jogavel_maq)
                    else:
                        d.jogavel = novo
                        d.gravar("jogavel.json", d.jogavel)
            return self.responder(200, {"jogavel": d.jogavel, "jogavel_maquinas": d.jogavel_maq})

        if p == ["linhas_chave"] and metodo in ("GET", "POST"):
            if metodo == "POST":
                j = self.corpo_json()
                if j is None:
                    return
                try:
                    nova = validar_chaves(j.get("linhas_chave"))
                except ValueError as e:
                    return self.responder(400, {"erro": str(e)})
                with d.trava:
                    d.linhas_chave = nova
                    d.gravar("linhas_chave.json", d.linhas_chave)
            return self.responder(200, {"linhas_chave": d.linhas_chave})

        if metodo == "POST" and p == ["kit"]:
            j = self.corpo_json()
            if j is None:
                return
            try:
                versao, sha = int(j.get("versao")), str(j.get("sha256", ""))
            except (TypeError, ValueError):
                return self.responder(400, {"erro": "versão inválida"})
            if not 1 <= versao <= 1000000 or not RE_SHA.match(sha) or not os.path.isfile(d.caminho("exes", sha + ".exe")):
                return self.responder(400, {"erro": "kit não publicado"})
            with d.trava:
                d.kit = {"versao": versao, "sha256": sha, "assinatura": str(j.get("assinatura", ""))[:1024], "publicado": agora()}
                d.gravar("kit.json", d.kit)
            return self.responder(200, {"kit": d.kit})

        if metodo == "POST" and p == ["tarefas"]:
            j = self.corpo_json()
            if j is None:
                return
            criadas = []
            with d.trava:
                try:
                    novas = [validar_tarefa(t, d) for t in (j.get("tarefas") or [])]
                except (ValueError, TypeError, re.error) as e:
                    return self.responder(400, {"erro": str(e)})
                for t in novas:
                    d.fila["seq"] += 1
                    t["id"] = "t%05d" % d.fila["seq"]
                    t["criada"] = agora()
                    t["por_maquina"] = {}
                    d.fila["tarefas"].append(t)
                    criadas.append({"id": t["id"], "nome": t["nome"],
                                    "maquinas": ["(máquinas abertas)"] if t.get("aberta") else
                                    [n for n, m in d.maquinas.items() if m.get("classe") != "aberta" and casa_filtro(t["filtro"], n, m.get("info"))]})
                d.gravar("tarefas.json", d.fila)
            return self.responder(200, {"criadas": criadas})

        if metodo == "POST" and p == ["descrever"]:
            j = self.corpo_json()
            if j is None:
                return
            ids = set(str(x) for x in (j.get("ids") or []))
            desc = limpar_descricao(j.get("descricao"))
            n = 0
            with d.trava:
                for t in d.fila["tarefas"]:
                    if t["id"] in ids and t.get("tipo", "medir") == "medir":
                        t["descricao"] = desc
                        n += 1
                d.gravar("tarefas.json", d.fila)
            return self.responder(200, {"descritas": n})

        if metodo == "POST" and p == ["redistribuir"]:
            # Lotes pendentes de máquinas sem contato vão, INTEIROS (referência junto), para outra máquina.
            # Lote = tarefas com o mesmo prefixo de nome antes do primeiro "-" (o -Variantes do enfileirar cria Nome-a, Nome-b...).
            j = self.corpo_json()
            if j is None:
                return
            try:
                limite = max(60, int(float(j.get("minutos", 5)) * 60))
            except (TypeError, ValueError):
                return self.responder(400, {"erro": "minutos inválido"})
            de_pedido = [str(x) for x in (j.get("de") or [])]
            para = str(j.get("para") or "")
            simular = bool(j.get("simular"))
            with d.trava:
                ag = agora()
                # O trabalhador não dá sinal de vida DURANTE uma medição: quem tem concessão em vigor
                # (pegou a tarefa e ainda está dentro de duração + 5 min) conta como medindo, não como sumida.
                medindo = set()
                for t in d.fila["tarefas"]:
                    for n, pr in (t.get("por_maquina") or {}).items():
                        c = pr.get("concessao")
                        if c and int(c) + int(t.get("segundos") or 0) + 300 > ag:
                            medindo.add(n)
                com_contato = [n for n, m in d.maquinas.items() if ag - int(m.get("vista") or 0) <= limite or n in medindo]
                sem_contato = [n for n in d.maquinas if n not in com_contato]
                if de_pedido:
                    errados = [n for n in de_pedido if n not in sem_contato]
                    if errados:
                        return self.responder(400, {"erro": "estas máquinas têm contato (ou não existem): " + ", ".join(errados)})
                    origem = de_pedido
                else:
                    origem = sem_contato
                if para and para not in com_contato:
                    return self.responder(400, {"erro": "a máquina de destino precisa ter contato nos últimos %d min: %s" % (limite // 60, para)})
                ativas = [t for t in d.fila["tarefas"] if not t.get("cancelada")]

                def pendente(t, n):
                    pr = (t.get("por_maquina") or {}).get(n) or {}
                    return int(pr.get("validas") or 0) < int(t.get("repeticoes") or 1) and int(pr.get("falhas") or 0) < MAX_FALHAS

                def carga(n):
                    return sum(1 for t in ativas if n in ((t.get("filtro") or {}).get("maquinas") or []) and pendente(t, n))

                movidas = []
                for n in origem:
                    def lote_de(t):
                        return str(t.get("nome", "")).split("-", 1)[0]
                    lotes = {lote_de(t) for t in ativas if n in ((t.get("filtro") or {}).get("maquinas") or []) and pendente(t, n)}
                    if not lotes:
                        continue
                    alvo = para or min((x for x in com_contato), key=carga, default="")
                    if not alvo:
                        return self.responder(409, {"erro": "nenhuma máquina com contato para receber os lotes"})
                    for t in ativas:
                        f = t.get("filtro") or {}
                        maqs = f.get("maquinas") or []
                        if n not in maqs or lote_de(t) not in lotes:
                            continue
                        nova = [alvo if x == n else x for x in maqs]
                        nova = list(dict.fromkeys(nova))
                        movidas.append({"id": t["id"], "nome": t.get("nome"), "de": n, "para": alvo, "lote": lote_de(t)})
                        if not simular:
                            f["maquinas"] = nova
                            t["filtro"] = f
                            pr = (t.get("por_maquina") or {}).get(n)
                            if pr:
                                pr["concessao"] = None
                            t.setdefault("redistribuida", []).append({"de": n, "para": alvo, "em": ag})
                if movidas and not simular:
                    d.gravar("tarefas.json", d.fila)
            return self.responder(200, {"movidas": movidas, "sem_contato": sem_contato, "simulado": simular})

        if metodo == "POST" and p == ["cancelar"]:
            j = self.corpo_json()
            if j is None:
                return
            n = 0
            with d.trava:
                for t in d.fila["tarefas"]:
                    if not t.get("cancelada") and (j.get("todas") or t["id"] in (j.get("ids") or []) or t.get("nome") in (j.get("nomes") or [])):
                        t["cancelada"] = True
                        n += 1
                d.gravar("tarefas.json", d.fila)
            return self.responder(200, {"canceladas": n})

        if metodo == "POST" and p == ["mp-pacote"]:
            # Kit 18: pacote do multiplayer (zip publicado em exes/ e assinado pelo orquestrador); só convidadas o recebem.
            j = self.corpo_json()
            if j is None:
                return
            sha = str(j.get("sha256", ""))
            if not RE_SHA.match(sha) or not os.path.isfile(d.caminho("exes", sha + ".exe")):
                return self.responder(400, {"erro": "pacote não publicado"})
            with d.trava:
                d.gravar("mp_pacote.json", {"sha256": sha, "assinatura": str(j.get("assinatura", ""))[:1024], "marcado": agora()})
            return self.responder(200, {"sha256": sha})

        if metodo == "POST" and p == ["save-padrao"]:
            # Kit 18: o save do prólogo que vale para tarefas sem save próprio quando o kit não traz a pasta save\ (kit público).
            j = self.corpo_json()
            if j is None:
                return
            sha = str(j.get("sha256", ""))
            if not RE_SHA.match(sha) or not os.path.isfile(d.caminho("saves", sha + ".zip")):
                return self.responder(400, {"erro": "save não publicado"})
            with d.trava:
                d.save_padrao = {"sha256": sha, "assinatura": str(j.get("assinatura", ""))[:1024], "marcado": agora()}
                d.gravar("save_padrao.json", d.save_padrao)
            return self.responder(200, {"save_padrao": d.save_padrao})

        if p == ["abertas"] and metodo in ("GET", "POST"):
            # Kit 18: liga/desliga o auto-registro, teto, N por tarefa, bloqueio de máquina (e do hash do IP dela).
            if metodo == "POST":
                j = self.corpo_json()
                if j is None:
                    return
                with d.trava:
                    cfg = d.abertas
                    if "ativo" in j:
                        cfg["ativo"] = bool(j["ativo"])
                    if "teto" in j:
                        teto = inteiro(j["teto"], 0, 10000)
                        if teto is None:
                            return self.responder(400, {"erro": "teto inválido"})
                        cfg["teto"] = teto
                    if "n" in j:
                        n = inteiro(j["n"], 1, 10)
                        if n is None:
                            return self.responder(400, {"erro": "n inválido (1 a 10)"})
                        cfg["n"] = n
                    for chave, bloquear in (("bloquear", True), ("desbloquear", False)):
                        alvo = j.get(chave)
                        if alvo is None:
                            continue
                        d.tokens = d._ler("tokens.json", {})
                        q = next((q for q in d.tokens.values() if q["nome"] == str(alvo) and q.get("classe") == "aberta"), None)
                        if q is None:
                            return self.responder(404, {"erro": "máquina aberta desconhecida: " + str(alvo)[:40]})
                        m = d.maquinas.get(q["nome"]) or {}
                        if bloquear:
                            q["bloqueada"] = True
                            q["motivo"] = limpar_descricao(j.get("motivo"))
                            if m.get("ip_h"):
                                cfg.setdefault("bloqueados_ip", {})[m["ip_h"]] = {"maquina": q["nome"], "em": agora()}
                        else:
                            q.pop("bloqueada", None)
                            q.pop("motivo", None)
                            cfg["bloqueados_ip"] = {h: v for h, v in (cfg.get("bloqueados_ip") or {}).items() if v.get("maquina") != q["nome"]}
                        m["bloqueada"] = bloquear
                        d.gravar_tokens()
                        d.gravar("maquinas.json", d.maquinas)
                    d.gravar("abertas.json", cfg)
            with d.trava:
                cfg = d.abertas
                lista = [{"nome": q["nome"], "bloqueada": bool(q.get("bloqueada")), "motivo": q.get("motivo", ""), "criado": q.get("criado")}
                         for q in d.tokens.values() if q.get("classe") == "aberta"]
                return self.responder(200, {"ativo": bool(cfg.get("ativo")), "teto": cfg.get("teto"), "n": cfg.get("n"), "ativas": d.abertas_ativas(),
                                            "espera": len([e for e in cfg.get("espera") or [] if agora() - int(e.get("visto") or 0) < ESPERA_VALIDADE_S]),
                                            "ips_bloqueados": len(cfg.get("bloqueados_ip") or {}), "maquinas": lista,
                                            "disco_resultados_mb": round(d.bytes_abertos / 1048576, 1)})

        aberta_q = (consulta.get("classe") or [""])[0] == "aberta"
        onde = ("resultados-abertos", "indice.jsonl") if aberta_q else ("resultados", "indice.jsonl")
        if metodo == "GET" and p == ["resultados"]:
            try:
                depois = int((consulta.get("depois") or ["0"])[0])
            except ValueError:
                depois = 0
            with d.trava:
                return self.responder(200, {"resultados": d.indice(depois, onde)})

        if metodo == "GET" and len(p) == 2 and p[0] == "resultado" and p[1].isdigit():
            with d.trava:
                e = next((x for x in d.indice(int(p[1]) - 1, onde) if x["seq"] == int(p[1])), None)
            if not e or not RE_NOME.match(e["maquina"]) or not re.match(r"^\d{6,}__[A-Za-z0-9._-]+\.zip$", e["arquivo"]):
                return self.responder(404, {"erro": "não encontrado"})
            return self.enviar_arquivo(d.caminho(onde[0], e["maquina"], e["arquivo"]))
        return self.responder(404, {"erro": "não encontrado"})


def impressao_digital(cert):
    with open(cert, encoding="ascii") as f:
        der = ssl.PEM_cert_to_DER_cert(f.read().split("-----END CERTIFICATE-----")[0] + "-----END CERTIFICATE-----\n")
    return hashlib.sha256(der).hexdigest()


def servir(args):
    Pedido.dados = Dados(args.dados)
    local = args.endereco in ("127.0.0.1", "localhost", "::1")
    if not args.cert and not local:
        sys.exit("Sem --cert/--key só escuto em 127.0.0.1 (ponha um proxy HTTPS na frente, ex.: Caddy).")
    srv = ThreadingHTTPServer((args.endereco, args.porta), Pedido)
    srv.daemon_threads = True
    if args.cert:
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.minimum_version = ssl.TLSVersion.TLSv1_2
        ctx.load_cert_chain(args.cert, args.key)
        srv.socket = ctx.wrap_socket(srv.socket, server_side=True, do_handshake_on_connect=False)
        print("HTTPS em %s:%d  impressão digital do certificado (sha256): %s" % (args.endereco, args.porta, impressao_digital(args.cert)), flush=True)
    else:
        print("HTTP (sem TLS) em %s:%d - só para proxy local ou teste" % (args.endereco, args.porta), flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


def cmd_token(args):
    if not RE_NOME.match(args.nome):
        sys.exit("nome: só letras minúsculas, números e hífen (até 32)")
    d = Dados(args.dados)
    for h, q in list(d.tokens.items()):
        if q["nome"] == args.nome:
            del d.tokens[h]          # um token por máquina: emitir de novo revoga o anterior
    token = secrets.token_urlsafe(32)
    d.tokens[hashlib.sha256(token.encode()).hexdigest()] = {"nome": args.nome, "admin": bool(args.admin), "criado": agora()}
    d.gravar("tokens.json", d.tokens)
    os.chmod(d.caminho("tokens.json"), 0o600)
    print("máquina:", args.nome, "(orquestrador)" if args.admin else "")
    print("token:  ", token)
    if args.url:
        convite = {"url": args.url.rstrip("/"), "token": token, "pin": impressao_digital(args.cert) if args.cert else ""}
        print("convite: KV1." + base64.b64encode(json.dumps(convite).encode()).decode())
    print("(o token não fica guardado em claro; anote agora)")


def cmd_listar(args):
    d = Dados(args.dados)
    for q in sorted(d.tokens.values(), key=lambda q: q["nome"]):
        m = d.maquinas.get(q["nome"], {})
        info = m.get("info") or {}
        visto = time.strftime("%Y-%m-%d %H:%M", time.localtime(m["vista"])) if m.get("vista") else "nunca"
        print("%-20s %-13s visto %-16s %s %s MB" % (q["nome"], "orquestrador" if q.get("admin") else "trabalhador", visto, info.get("gpu", ""), info.get("vram_mb", "")))


def cmd_revogar(args):
    d = Dados(args.dados)
    antes = len(d.tokens)
    d.tokens = {h: q for h, q in d.tokens.items() if q["nome"] != args.nome}
    d.gravar("tokens.json", d.tokens)
    print("revogados:", antes - len(d.tokens))


def cmd_abertas(args):
    """Kit 18, na própria VPS: mostra/liga/desliga o auto-registro (o servidor lê abertas.json só ao iniciar: reinicie)."""
    d = Dados(args.dados)
    if args.ativar or args.desativar or args.teto is not None:
        if args.ativar:
            d.abertas["ativo"] = True
        if args.desativar:
            d.abertas["ativo"] = False
        if args.teto is not None:
            d.abertas["teto"] = args.teto
        d.gravar("abertas.json", d.abertas)
        print("gravado; reinicie o serviço para valer (ou use a API de admin, que vale na hora)")
    print("auto-registro:", "LIGADO" if d.abertas.get("ativo") else "desligado", "| teto", d.abertas.get("teto"), "| n", d.abertas.get("n"),
          "| ativas", d.abertas_ativas(), "| ips bloqueados", len(d.abertas.get("bloqueados_ip") or {}))


def cmd_mp(args):
    """Kit 18: grava relay e segredo do multiplayer (entregues por GET /api/mp só às máquinas convidadas). Vale na hora."""
    d = Dados(args.dados)
    segredo = sys.stdin.readline().strip() if args.segredo == "-" else args.segredo
    if not re.match(r"^[A-Za-z0-9]{8,64}$", segredo or "") or not re.match(r"^[0-9A-Za-z.-]{1,64}:\d{1,5}$", args.relay):
        sys.exit("segredo: 8 a 64 letras/números; relay: host:porta")
    d.gravar("mp.json", {"relay": args.relay, "segredo": segredo, "gravado": agora()})
    os.chmod(d.caminho("mp.json"), 0o600)
    print("mp.json gravado (relay %s, segredo de %d caracteres)" % (args.relay, len(segredo)))


def main():
    ap = argparse.ArgumentParser(description="Servidor de tarefas do kit de testes do victory")
    ap.add_argument("--dados", required=True, help="pasta onde ficam fila, executáveis e resultados")
    sub = ap.add_subparsers(dest="comando", required=True)
    s = sub.add_parser("servir")
    s.add_argument("--endereco", default="127.0.0.1")
    s.add_argument("--porta", type=int, default=8443)
    s.add_argument("--cert")
    s.add_argument("--key")
    s.set_defaults(f=servir)
    t = sub.add_parser("token")
    t.add_argument("nome")
    t.add_argument("--admin", action="store_true")
    t.add_argument("--url", help="URL pública do servidor, para imprimir o convite pronto")
    t.add_argument("--cert", help="certificado do servidor, para fixar no convite (autoassinado)")
    t.set_defaults(f=cmd_token)
    sub.add_parser("listar").set_defaults(f=cmd_listar)
    r = sub.add_parser("revogar")
    r.add_argument("nome")
    r.set_defaults(f=cmd_revogar)
    a = sub.add_parser("abertas")
    a.add_argument("--ativar", action="store_true")
    a.add_argument("--desativar", action="store_true")
    a.add_argument("--teto", type=int)
    a.set_defaults(f=cmd_abertas)
    m = sub.add_parser("mp")
    m.add_argument("--relay", default="131.196.198.65:30160")
    m.add_argument("--segredo", required=True, help="o segredo, ou - para ler da entrada padrão (não fica no histórico)")
    m.set_defaults(f=cmd_mp)
    args = ap.parse_args()
    args.f(args)


if __name__ == "__main__":
    main()
