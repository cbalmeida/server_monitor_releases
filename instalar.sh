#!/bin/bash
# =============================================================================
#  instalar.sh - instala ou atualiza o usage_monitor neste servidor
#
#  Uso (no servidor, com internet):
#    U=https://api.github.com/repos/cbalmeida/server_monitor_releases/contents/instalar.sh
#    curl --proto =https --proto-redir =https -fsSL -H "Accept: application/vnd.github.raw" -o instalar.sh $U
#    bash instalar.sh
#
#  Só instala e dispara: cria a pasta, baixa o programa, registra o monitor como
#  serviço do sistema (systemd: server-monitor.service, volta sozinho quando o
#  servidor reinicia) e abre o painel numa sessão tmux. NÃO faz perguntas: o próprio
#  usage_monitor.py (--configurar) pergunta o que faltar (empresa, nome, Firebase).
#  Sem systemd (ou se o serviço falhar) o monitor roda na sessão tmux, como antes
#  (e, sem systemd, inicia no boot por um @reboot em /etc/cron.d).
#  Atualização: baixa a versão nova e reinicia; configuração e histórico ficam.
#  Antes de tudo o instalador se autoatualiza: se a versão publicada for
#  diferente desta, troca o próprio arquivo e se reexecuta com os mesmos argumentos.
#  Opcional: USAGE_MONITOR_CONFIG=<arquivo JSON> (comando único da central, "Instalar
#  agente") aplica a configuração com --config-json antes de iniciar e apaga o arquivo.
#  Desde a 2.28 o arquivo (em /dev/shm) leva só o token de instalação de uso único;
#  o monitor resgata a configuração no Firebase (docs/TOKEN_INSTALACAO.md).
#  Modelos dos comandos que a central mostra: instalacao/comandos.json (mudou o
#  instalador? atualize os modelos).
# =============================================================================
set -u
SELF=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")      # caminho absoluto (o script muda de pasta)
REPO_URL=${USAGE_MONITOR_URL:-https://api.github.com/repos/cbalmeida/server_monitor_releases/contents/usage_monitor.py}
INSTALADOR_URL=${INSTALADOR_URL:-https://api.github.com/repos/cbalmeida/server_monitor_releases/contents/instalar.sh}
SESSAO=monitor

ok()   { echo "  [ok] $*"; }
erro() { echo "  [ERRO] $*" >&2; exit 1; }
# Origem (SNT-SMON-0013): USAGE_MONITOR_URL/INSTALADOR_URL só trocam por outra https:// (a assinatura continua
# obrigatória em qualquer origem). URL_TESTE=1 só numa cópia deste arquivo feita pelos testes (tests/relsign.py),
# nunca por variável de ambiente.
URL_TESTE=0
for u in "$REPO_URL" "$INSTALADOR_URL"; do
    case "$u" in https://?*) ;; *) [ "$URL_TESTE" = 1 ] || erro "URL de download recusada ($u): só https://." ;; esac
done
# curl só fala https e nunca segue redirecionamento para http (RT-SMON-0001-r2 N7); a cópia dos testes usa file://
CURL_PROTO="--proto =https --proto-redir =https"
[ "$URL_TESTE" = 1 ] && CURL_PROTO="--proto-redir =https"
SUDO=""
[ "$(id -u)" = 0 ] || SUDO="sudo"
# gerenciador de pacotes: apt-get (Ubuntu/Debian) ou dnf/yum (Rocky/RHEL 8-9)
PM=""
for p in apt-get dnf yum; do command -v "$p" > /dev/null && { PM=$p; break; }; done
instalar_pacote() {                                       # instalar_pacote <pacote>: 0 = instalado
    case "$PM" in
        apt-get) $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$1" > /dev/null ;;
        dnf|yum) $SUDO "$PM" install -y -q "$1" > /dev/null ;;
        *) return 1 ;;
    esac
}

# Python 3.8+ com curses: o python3 do sistema ou, se ele for antigo, um python3.x instalado ao lado
# (ex.: Ubuntu 18.04 com python3.8 do apt) - sem trocar o python3 do sistema, que o apt usa.
# Procurado ANTES da autoatualização: é ele que confere a assinatura do instalador novo e do programa.
PY=""
for c in python3 python3.13 python3.12 python3.11 python3.10 python3.9 python3.8; do
    p=$(command -v "$c" 2> /dev/null) || continue
    if "$p" -c 'import sys, curses; sys.exit(sys.version_info < (3, 8))' 2> /dev/null; then PY=$p; break; fi
done
if [ -z "$PY" ]; then
    case "$PM" in dnf|yum) erro "precisa de Python 3.8 ou mais novo, com curses (Rocky/RHEL 8: sudo $PM install python3.11)." ;; esac
    erro "precisa de Python 3.8 ou mais novo, com curses (veja 'Preparar o Python' na documentação de instalação)."
fi

# Assinatura das releases (docs/ASSINATURA_RELEASES.md): o instalador novo e o usage_monitor.py só são usados se a
# assinatura ECDSA P-256 conferir com uma das chaves públicas abaixo (as mesmas do RELEASE_KEYS do agente).
# ---- VERIFICADOR (gerado por tools/assinar/embutir_chaves.py; não editar à mão) ----
verificar_release() {    # verificar_release <nome> <arquivo> [<instalado>]: 0 = assinatura ok
    "$PY" -I - "$@" <<'C2VERIF'
# c2 verificador de assinatura (docs/ASSINATURA_RELEASES.md) - embutido nos instaladores por embutir_chaves.py
# Uso: python -I verificador.py <nome publicado> <arquivo baixado> [<arquivo instalado>]
# Saida: 1a linha "ok <keyid> <versao> <issued_at>" (codigo 0) ou "<motivo>: <frase>" (codigo 1). So ASCII.
import base64, hashlib, re, sys, time
P = 2 ** 256 - 2 ** 224 + 2 ** 192 + 2 ** 96 - 1
N = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551
B = 0x5AC635D8AA3A93E7B3EBBD55769886BC651D06B0CC53B0F63BCE3C3E27D2604B
G = (0x6B17D1F2E12C4247F8BCE6E563A440F277037D812DEB33A0F4A13945D898C296,
     0x4FE342E2FE1A7F9B8EE7EB4A7C0F9E162BCE33576B315ECECBB6406837BF51F5)
KEYS = {
    "c2rel-2026a": "04046bf9742be8331ae192cc6b9be2698a8d3bbcc4478d9128ff6ac393166efca15729ae448659f0f19d7d44694175849cc86d7973d02b2d7f8b0d33ad3fc70393",   # ativa (secure-enclave)
    "c2res-2026a": "04bf83eb9ece5f1cddd9a124e1f9e33d564e9c89eada31bd1f2f646920b2a34533b8cbbfa4f533d6a6460a60e3cd179bc6999077587e8f4b77512170765f151176",   # reserva (pem-offline)
    "c2rel-m-69b53421e63eacf1": "0487e408c4082d9df71eb1be42888129a7bab0b65f4f1fab013172517944f4ba76bf54815eaed94859500a4df84d820711f6258079454251b89f20dddcca8e4b65",   # ativa (senha-mestra)
}
MARK = b"# c2sig:"
LINE = re.compile(rb"^# c2sig:v1:([a-z0-9][a-z0-9-]{0,31}):([0-9]{1,6}(?:\.[0-9]{1,6}){0,3}):"
                  rb"([0-9]{8}T[0-9]{6}Z):([A-Za-z0-9+/]{86}==)$")


FUTURO = 86400      # s: issued_at do instalado mais a frente do relogio que isso nao conta para o anti-rollback


class Recusa(Exception):
    pass


def versao_t(v):
    t = [int(x) for x in re.findall(r"[0-9]+", v or "")]
    while t and t[-1] == 0:
        t.pop()
    return tuple(t)


def instalado_info(instalado):
    """(issued_at, VERSION) do arquivo instalado, lidos sem verificar; '' se nao tem (ou nao deu para ler)."""
    try:
        with open(instalado, "rb") as f:
            old = f.read()
    except (OSError, TypeError):
        return "", ""
    m = LINE.match(old[:-1].rsplit(b"\n", 1)[-1]) if old.endswith(b"\n") else None
    issued = m.group(3).decode() if m else ""
    if issued > time.strftime("%Y%m%dT%H%M%SZ", time.gmtime(time.time() + FUTURO)):
        issued = ""         # assinado com relogio adiantado: nao trava as releases seguintes (D5)
    v = re.search(rb'^VERSION = "([^"]+)"', old, re.M)
    return issued, (v.group(1).decode("ascii", "replace") if v else "")


def add(a, b):
    if a is None:
        return b
    if b is None:
        return a
    if a[0] == b[0]:
        if (a[1] + b[1]) % P == 0:
            return None
        lam = (3 * a[0] * a[0] - 3) * pow(2 * a[1], -1, P) % P
    else:
        lam = (b[1] - a[1]) * pow(b[0] - a[0], -1, P) % P
    x = (lam * lam - a[0] - b[0]) % P
    return x, (lam * (a[0] - x) - a[1]) % P


def mul(k, pt):
    out = None
    while k:
        if k & 1:
            out = add(out, pt)
        pt, k = add(pt, pt), k >> 1
    return out


def ponto(txt):
    if not isinstance(txt, str) or not re.match(r"^04[0-9a-f]{128}$", txt):
        return None
    x, y = int(txt[2:66], 16), int(txt[66:], 16)
    return (x, y) if x < P and y < P and (y * y - (x * x * x - 3 * x + B)) % P == 0 else None


def marcado(data):
    return data.startswith(MARK) or (b"\n" + MARK) in data


def separar(data):
    if not marcado(data):
        raise Recusa("sem_assinatura", "arquivo sem assinatura")
    if not data.endswith(b"\n"):
        raise Recusa("formato", "assinatura fora do fim do arquivo")
    i = data.rfind(b"\n", 0, len(data) - 1)
    body, m = data[:i + 1], LINE.match(data[i + 1:-1])
    if not m:
        raise Recusa("formato", "ultima linha nao e uma assinatura valida")
    if not body or marcado(body):
        raise Recusa("formato", "assinatura duplicada ou corpo vazio")
    return body, m.group(1).decode(), m.group(2).decode(), m.group(3).decode(), base64.b64decode(m.group(4))


def verificar(nome, data, instalado=None):
    body, keyid, versao, issued, sig = separar(data)
    pub = ponto(KEYS.get(keyid))
    if pub is None:
        raise Recusa("chave_desconhecida", "assinada com a chave %s, que este instalador nao conhece" % keyid)
    msg = b"\n".join((b"c2-release-v1", nome.encode("ascii"), versao.encode(), issued.encode(),
                      hashlib.sha256(body).hexdigest().encode()))
    r, s = int.from_bytes(sig[:32], "big"), int.from_bytes(sig[32:], "big")
    ok = 1 <= r < N and 1 <= s < N
    if ok:
        e = int.from_bytes(hashlib.sha256(msg).digest(), "big")
        w = pow(s, -1, N)
        pt = add(mul(e * w % N, G), mul(r * w % N, pub))
        ok = pt is not None and pt[0] % N == r
    if not ok:
        raise Recusa("assinatura_invalida", "assinatura nao confere (arquivo alterado ou de outro arquivo)")
    # anti-rollback (qualquer arquivo, tambem o proprio instalador): emissao nao anterior a do instalado
    old_issued, old_ver = instalado_info(instalado) if instalado else ("", "")
    if old_issued > issued:
        raise Recusa("emissao_antiga", "assinada em %s, antes da instalada (%s)" % (issued, old_issued))
    if nome == "usage_monitor.py":
        src = body.decode("utf-8")
        m = re.search(r'^VERSION = "([^"]+)"', src, re.M)
        if not m or m.group(1) != versao:
            raise Recusa("versao_divergente", "versao assinada (%s) diferente da do arquivo" % versao)
        if old_ver and versao_t(versao) < versao_t(old_ver):
            raise Recusa("versao_antiga", "versao %s menor que a instalada (%s)" % (versao, old_ver))
        try:
            import ast
            ast.parse(src, feature_version=(3, 8))
            if "\ndef main(" not in src or "__main__" not in src:
                raise ValueError("incompleto")
        except Exception:
            raise Recusa("arquivo_invalido", "programa incompleto ou invalido")
    return keyid, versao, issued


def main(argv):
    if len(argv) not in (2, 3):
        print("uso: verificador.py <nome> <arquivo> [<instalado>]")
        return 2
    try:
        with open(argv[1], "rb") as f:
            data = f.read()
        print("ok %s %s %s" % verificar(argv[0], data, argv[2] if len(argv) > 2 else None))
        return 0
    except Recusa as e:
        print("%s: %s" % e.args)
    except Exception as e:
        print("formato: %s" % type(e).__name__)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
C2VERIF
}
# ---- fim VERIFICADOR ----

# Este instalador confere a assinatura do programa? (verificador embutido e funcionando: arquivo sem assinatura
# tem de dar "sem_assinatura"). Condição para seguir com ele quando o instalador publicado é recusado.
verificador_pronto() {
    local t r
    declare -F verificar_release > /dev/null || return 1
    t=$(mktemp) || return 1
    printf 'VERSION = "0"\n' > "$t"
    r=$(verificar_release usage_monitor.py "$t" 2> /dev/null)
    rm -f "$t"
    case "$r" in sem_assinatura:*) return 0 ;; esac
    return 1
}

# Alerta do instalador (docs/ASSINATURA_RELEASES.md §4.1): server_monitor_instalador.alerta na pasta, lido pelo
# agente (status.install_alert). ALERTA_INST = 1ª linha do verificador (recusado); INST_OK=1 = instalador publicado
# conferido (ou igual a este): o alerta antigo é apagado. Sem saber (sem internet): o arquivo fica como está.
ALERTA_INST=""; ALERTA_SHA=""; INST_OK=""
[ -n "${INSTALADOR_ATUALIZADO:-}" ] && INST_OK=1
gravar_alerta() {                                         # gravar_alerta <pasta>
    local f="$1/server_monitor_instalador.alerta"
    if [ -n "$ALERTA_INST" ]; then
        {
            echo "c2-instalador-alerta-v1"
            echo "at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
            echo "file=instalar.sh"
            echo "code=${ALERTA_INST%%:*}"
            echo "sha256=$ALERTA_SHA"
            echo "message=$(printf '%s' "${ALERTA_INST#*: }" | tr -d '\r\n' | cut -c1-200)"
        } > "$f.novo" && mv -f "$f.novo" "$f" || echo "  [aviso] não consegui gravar o alerta em $f."
    elif [ -n "$INST_OK" ]; then
        rm -f "$f"
    fi
}

# 0. Autoatualização ------------------------------------------------------------
# Uma vez por execução (INSTALADOR_ATUALIZADO evita laço). Sem internet: segue com esta versão.
# Versão nova sem assinatura válida (decisão do usuário): avisa, grava o alerta para a central e segue com ESTE
# instalador, desde que ele confira a assinatura do programa (verificador_pronto); senão para, sem instalar nada.
if [ -z "${INSTALADOR_ATUALIZADO:-}" ] && command -v curl > /dev/null; then
    NOVO=$(mktemp) || NOVO=""
    if [ -n "$NOVO" ] && curl $CURL_PROTO -fsSL -H "Accept: application/vnd.github.raw" -o "$NOVO" "$INSTALADOR_URL" 2> /dev/null \
        && [ -s "$NOVO" ] && bash -n "$NOVO" 2> /dev/null; then
        if cmp -s "$NOVO" "$SELF"; then
            INST_OK=1
        elif ! V=$(verificar_release instalar.sh "$NOVO" "$SELF"); then   # "$SELF": anti-rollback (D4)
            ALERTA_SHA=$("$PY" -I -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$NOVO" 2> /dev/null)
            rm -f "$NOVO"
            verificador_pronto \
                || erro "o instalador publicado foi RECUSADO ($V) e este instalador não confere a assinatura do programa. Nada foi instalado nem alterado; avise a C2."
            ALERTA_INST=${V:-erro: o verificador não respondeu}
            echo "  [aviso] o instalador publicado foi RECUSADO ($ALERTA_INST)."
            echo "  [aviso] seguindo com este instalador (o programa só é instalado com assinatura válida); avise a C2."
        else
            if cat "$NOVO" > "$SELF" 2> /dev/null || $SUDO cp "$NOVO" "$SELF"; then
                rm -f "$NOVO"
                echo "  [ok] instalador atualizado; reiniciando com a versão nova..."
                INSTALADOR_ATUALIZADO=1 exec bash "$SELF" "$@"
            fi
            echo "  [aviso] não consegui gravar $SELF; seguindo com a versão nova sem gravá-la."
            INSTALADOR_ATUALIZADO=1 exec bash "$NOVO" "$@"
        fi
    else
        echo "  [aviso] não consegui verificar atualização do instalador (sem internet?); seguindo com esta versão."
    fi
    rm -f "$NOVO"
fi


# Pasta: a informada; senão uma instalação existente; senão /home/c2/server_monitor (padrão da C2)
if [ $# -ge 1 ]; then
    DIR=$1
else
    ACHADAS=()
    for d in "$PWD" "$HOME/server_monitor" /home/*/server_monitor /opt/server_monitor; do
        [ -f "$d/usage_monitor.py" ] || continue
        d=$(cd "$d" && pwd)
        case " ${ACHADAS[*]-} " in *" $d "*) ;; *) ACHADAS+=("$d") ;; esac
    done
    # a mais usada primeiro (relatório modificado por último)
    if [ ${#ACHADAS[@]} -gt 1 ]; then
        mapfile -t ACHADAS < <(for d in "${ACHADAS[@]}"; do
            echo "$(stat -c %Y "$d"/usage_report_*.log 2> /dev/null | sort -n | tail -1 || echo 0) $d"
        done | sort -rn | cut -d' ' -f2-)
    fi
    if [ ${#ACHADAS[@]} -eq 1 ]; then
        DIR=${ACHADAS[0]}
        echo "Instalação existente encontrada: $DIR (será atualizada)"
    elif [ ${#ACHADAS[@]} -gt 1 ]; then
        DIR=${ACHADAS[0]}                       # a usada por último (sem perguntar)
        echo "Há mais de uma instalação; atualizando a usada por último: $DIR"
        for d in "${ACHADAS[@]:1}"; do echo "  (outra: $d; para ela: bash instalar.sh $d)"; done
    else
        DIR=/home/c2/server_monitor
    fi
fi

echo "=================================================="
echo "        SERVER MONITOR - instalação"
echo "=================================================="
echo "Pasta: $DIR"
echo

# UTF-8 para o tmux e o painel (sem isso, acentos e bordas saem como Ã© / â em servidores com LANG=C)
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) ;; *) export LANG=C.UTF-8 LC_ALL=C.UTF-8 ;; esac

# 1. Requisitos ---------------------------------------------------------------
echo "1. Verificando requisitos"
[ -r /proc/stat ] || erro "este servidor não é Linux."
command -v curl > /dev/null || erro "curl não encontrado (${PM:-apt-get} install curl)."
ok "python $("$PY" -c 'import platform; print(platform.python_version())') ($PY)"
if ! command -v tmux > /dev/null; then
    echo "  instalando tmux..."
    instalar_pacote tmux || erro "falha ao instalar tmux (${PM:-apt-get/dnf não encontrado}; instale o tmux e rode de novo)."
fi
ok "tmux"

# 2. Pasta e download ---------------------------------------------------------
echo "2. Baixando o programa"
mkdir -p "$DIR" && cd "$DIR" || erro "não consegui criar $DIR"
gravar_alerta "$(pwd)"
ATUALIZACAO=0
[ -f usage_monitor.py ] && ATUALIZACAO=1
# baixa e confere ANTES de parar o que está rodando: sem internet (DNS, proxy) o monitor atual segue como estava
MANTIDO=""
[ "$ATUALIZACAO" = 1 ] && MANTIDO=" Nada foi alterado: o monitor instalado segue rodando."
curl $CURL_PROTO -fsSL -H "Accept: application/vnd.github.raw" -o usage_monitor.py.novo "$REPO_URL" \
    || { rm -f usage_monitor.py.novo; erro "falha no download (sem internet?).$MANTIDO"; }
# assinatura (e versão, emissão não anterior à instalada, programa completo) antes de parar ou trocar qualquer coisa
if ! V=$(verificar_release usage_monitor.py usage_monitor.py.novo usage_monitor.py); then
    rm -f usage_monitor.py.novo
    erro "programa baixado RECUSADO ($V): corrompido ou não assinado pela C2; tente de novo.$MANTIDO"
fi
ok "assinatura conferida (${V#ok })"
if tmux has-session -t "$SESSAO" 2> /dev/null; then
    DONO=$(tmux display-message -p -t "$SESSAO" '#{pane_current_path}' 2> /dev/null)
    if [ -n "$DONO" ] && [ "$(cd "$DONO" 2> /dev/null && pwd)" != "$(pwd)" ]; then
        erro "a sessão tmux '$SESSAO' é de outra instalação ($DONO). Rode: bash instalar.sh $DONO"
    fi
    echo "  o monitor está rodando na sessão tmux '$SESSAO': parando para atualizar..."
    tmux send-keys -t "$SESSAO" q; sleep 1; tmux send-keys -t "$SESSAO" q; sleep 3
    tmux send-keys -t "$SESSAO" Enter 2> /dev/null; sleep 1
    tmux kill-session -t "$SESSAO" 2> /dev/null
fi
# serviço systemd desta pasta (v2.13): para antes de trocar o programa (o passo 3 inicia de novo)
UNIDADE=""
if [ -d /run/systemd/system ] && command -v systemctl > /dev/null; then
    for u in /etc/systemd/system/server-monitor*.service; do
        [ -f "$u" ] || continue
        if grep -Fqx "WorkingDirectory=$(pwd)" "$u"; then UNIDADE=$(basename "$u"); break; fi
    done
fi
if [ -n "$UNIDADE" ] && systemctl is-active --quiet "$UNIDADE"; then
    echo "  o monitor está rodando como serviço ($UNIDADE): parando para atualizar..."
    $SUDO systemctl stop "$UNIDADE" || erro "não consegui parar o serviço $UNIDADE (rode com sudo)."
fi
# coletor desta pasta rodando fora do tmux (ex.: num terminal ou nohup): não dá para iniciar outro
for f in usage_report_*.log; do
    [ -f "$f" ] || continue
    if ! "$PY" -c 'import fcntl, sys; fcntl.flock(open(sys.argv[1], "a"), fcntl.LOCK_EX | fcntl.LOCK_NB)' "$f" 2> /dev/null; then
        erro "há um monitor gravando em $DIR/$f fora da sessão tmux '$SESSAO' e do serviço. Pare-o (q duas vezes no painel, ou: pkill -f usage_monitor.py) e rode de novo."
    fi
done
mv usage_monitor.py.novo usage_monitor.py && chmod +x usage_monitor.py
ok "$("$PY" usage_monitor.py --version) em $DIR"
# Configuração pronta (comando único gerado pela central em "Instalar agente"): USAGE_MONITOR_CONFIG = arquivo com
# o JSON de configuração (o mesmo do --config-json). Aplicada antes de iniciar e apagada em seguida; o que faltar
# o monitor pergunta no painel, como sem ela. Sem a variável nada muda.
if [ -n "${USAGE_MONITOR_CONFIG:-}" ]; then
    if [ -f "$USAGE_MONITOR_CONFIG" ]; then
        echo "  aplicando a configuração recebida (empresa, nome, Firebase)..."
        if $SUDO "$PY" usage_monitor.py --config-json "$USAGE_MONITOR_CONFIG"; then
            ok "configuração aplicada"
        else
            echo "  [aviso] configuração incompleta: o monitor pergunta o que faltar no painel."
        fi
        rm -f "$USAGE_MONITOR_CONFIG" 2> /dev/null || $SUDO rm -f "$USAGE_MONITOR_CONFIG"
    else
        echo "  [aviso] arquivo de configuração não encontrado ($USAGE_MONITOR_CONFIG): o monitor pergunta no painel."
    fi
    unset USAGE_MONITOR_CONFIG
fi
# conta de sistema do agente para o C2 Database Bridge (2.41, docs/BRIDGE_TICKET.md): c2monitor-bridge, nologin,
# sem home, no grupo c2bridge-clients; o Bridge recusa root e o agente fala com ele só por um processo filho com ela
if $SUDO "$PY" usage_monitor.py --bridge-usuario > /dev/null 2>&1; then
    ok "conta c2monitor-bridge (C2 Database Bridge)"
else
    echo "  [aviso] conta c2monitor-bridge não criada agora: o monitor tenta de novo quando o C2 Database Bridge existir."
fi

# 3. Iniciar ------------------------------------------------------------------
echo "3. Iniciando o monitor"
# o que faltar configurar o próprio monitor pergunta aqui (o serviço roda sem terminal)
if [ -t 0 ] && [ -t 1 ]; then
    $SUDO "$PY" usage_monitor.py --configurar \
        || echo "  [aviso] configuração incompleta: o monitor roda assim mesmo; para completar: sudo $PY $DIR/usage_monitor.py --configurar"
fi
PRIMEIRA=0
if [ "$ATUALIZACAO" = 0 ] || ! grep -q "^BENCH" usage_report_*.log 2> /dev/null; then
    PRIMEIRA=1                                 # primeira vez: mede a capacidade (1-3 min)
    echo "  primeira execução: o benchmark mede a capacidade do servidor (1 a 3 minutos)."
fi
# iniciar.sh: roda o monitor (ou só o painel, com --view) e, se ele terminar, mantém a mensagem na tela
{ echo '#!/bin/bash'; echo "PY='$PY'"; } > iniciar.sh
cat >> iniciar.sh <<'INI'
cd "$(dirname "$0")" || exit 1
# painel em UTF-8 (acentos, bordas) mesmo em servidor com LANG vazio/C (ex.: Ubuntu 18.04 mínimo)
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) ;; *) export LANG=C.UTF-8 LC_ALL=C.UTF-8 ;; esac
"$PY" usage_monitor.py "$@"
code=$?
echo
case " $* " in
    *" --view "*) echo "Painel fechado (o monitor continua coletando como serviço). Enter fecha esta janela." ;;
    *) echo "Monitor encerrado (código $code). Enter fecha esta janela." ;;
esac
read -r _
INI
chmod +x iniciar.sh
# serviço do sistema: o monitor registra, inicia e espera o serviço assumir a coleta (0 = ok)
SAIDA=$($SUDO "$PY" usage_monitor.py --instalar-servico 2>&1)
RC=$?
echo "$SAIDA" | grep -v '^SERVICO=' | sed 's/^/  /'
UNIDADE=$(echo "$SAIDA" | sed -n 's/^SERVICO=//p' | tail -1)
if [ "$RC" = 0 ] && [ -n "$UNIDADE" ]; then
    ok "serviço $UNIDADE ativo (inicia sozinho com o servidor)"
    tmux -u new-session -d -s "$SESSAO" "$SUDO bash '$DIR/iniciar.sh' --view"
    sleep 1
    PAINEL="sudo tmux -u new-session -A -s $SESSAO \"bash $DIR/iniciar.sh --view\""
    cat <<FIM

==================================================
 Pronto. O monitor roda como serviço ($UNIDADE) e volta
 sozinho se o servidor reiniciar. Comandos úteis:
   ver o painel ............ $PAINEL
   sair do painel .......... q (ou Ctrl+B e depois D); a coleta continua
   situação do serviço ..... systemctl status $UNIDADE
   parar ................... sudo systemctl stop $UNIDADE   (volta no próximo boot)
   iniciar ................. sudo systemctl start $UNIDADE
   saída do serviço ........ sudo journalctl -u $UNIDADE -n 50
   enviar para a nuvem ..... tecla u no painel
   atualizar ............... sudo bash $DIR/instalar.sh
==================================================
FIM
else
    [ "$RC" = 3 ] || echo "  [aviso] não deu para usar o serviço do sistema; o monitor roda na sessão tmux '$SESSAO' (como antes)."
    ARGS="--no-bench"
    [ "$PRIMEIRA" = 1 ] && ARGS=""
    tmux -u new-session -d -s "$SESSAO" "$SUDO bash '$DIR/iniciar.sh' $ARGS"
    sleep 2
    tmux has-session -t "$SESSAO" 2> /dev/null || erro "a sessão tmux não iniciou."
    ok "rodando na sessão tmux '$SESSAO'"
    cat <<FIM

==================================================
 Pronto. Comandos úteis:
   ver o painel ............ tmux -u attach -t $SESSAO
   sair sem parar o monitor  Ctrl+B e depois D
   enviar para a nuvem ..... tecla u no painel
   parar o monitor ......... q duas vezes, no painel
   atualizar ............... bash $DIR/instalar.sh
   iniciar sem tmux ........ $DIR/iniciar.sh --no-bench
==================================================
FIM
fi
[ "$SELF" -ef "$DIR/instalar.sh" ] || cp "$SELF" "$DIR/instalar.sh" 2> /dev/null
# abre o painel (no modo antigo é ali que o monitor pergunta o que faltar)
if [ -t 0 ] && [ -t 1 ] && tmux has-session -t "$SESSAO" 2> /dev/null; then
    exec tmux -u attach -t "$SESSAO"
fi
echo "Abra o painel com: sudo tmux -u attach -t $SESSAO"
# c2sig:v1:c2rel-m-69b53421e63eacf1:2.41.0:20261218T211843Z:MwIMbunNnKv5G+t9eR5K3dR7oA7m3Hj297xTJ4sPCqxk6uPM8N5d7N59ICh8B+fwIwG/CSlL3TMPPIOu1wCpvA==
