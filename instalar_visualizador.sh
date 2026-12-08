#!/bin/bash
# =============================================================================
#  instalar_visualizador.sh - visualizador dos relatórios do Server Monitor
#  (Mac ou Linux; para Windows use instalar_visualizador.ps1)
#
#    U=https://api.github.com/repos/cbalmeida/server_monitor_releases/contents/instalar_visualizador.sh
#    curl --proto =https --proto-redir =https -fsSL -H "Accept: application/vnd.github.raw" -o instalar_visualizador.sh $U
#    bash instalar_visualizador.sh
#
#  Baixa o programa, guarda o token (somente leitura) e cria o atalho
#  ver_relatorios.sh. Rodar de novo atualiza o programa.
# =============================================================================
set -u
SELF=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")      # caminho absoluto (o script muda de pasta)
REPO=cbalmeida/server_monitor_dados
URL=https://api.github.com/repos/cbalmeida/server_monitor_releases/contents/usage_monitor.py
# curl só fala https e nunca segue redirecionamento para http (RT-SMON-0001-r2 N7). URL_TESTE=1 só numa cópia deste
# arquivo feita pelos testes (tests/relsign.py), que baixa de file://.
URL_TESTE=0
CURL_PROTO="--proto =https --proto-redir =https"
[ "$URL_TESTE" = 1 ] && CURL_PROTO="--proto-redir =https"
DIR=${1:-$HOME/server_monitor_viewer}
erro() { echo "  [ERRO] $*" >&2; exit 1; }
[ -t 0 ] || erro "rode com 'bash instalar_visualizador.sh' (o script faz perguntas)."

echo "=================================================="
echo "   SERVER MONITOR - visualizador de relatórios"
echo "=================================================="
echo "Pasta: $DIR"; echo

echo "1. Python"
PY=$(command -v python3) || erro "instale o Python 3 (Mac: xcode-select --install; Linux: apt-get install python3)."
"$PY" -c 'import sys, curses; sys.exit(sys.version_info < (3, 8))' 2> /dev/null || erro "precisa de Python 3.8 ou mais novo, com curses."
echo "  [ok] $("$PY" --version)"

# Assinatura das releases (docs/ASSINATURA_RELEASES.md): o usage_monitor.py só é usado se a assinatura ECDSA P-256
# conferir com uma das chaves públicas abaixo (as mesmas do RELEASE_KEYS do agente).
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

echo "2. Baixando o programa"
mkdir -p "$DIR" && cd "$DIR" || erro "não consegui criar $DIR"
curl $CURL_PROTO -fsSL -H "Accept: application/vnd.github.raw" -o usage_monitor.py.novo "$URL" || erro "falha no download."
if ! V=$(verificar_release usage_monitor.py usage_monitor.py.novo usage_monitor.py); then
    rm -f usage_monitor.py.novo
    erro "programa baixado RECUSADO ($V): corrompido ou não assinado pela C2; nada foi alterado."
fi
echo "  [ok] assinatura conferida (${V#ok })"
mv usage_monitor.py.novo usage_monitor.py && chmod +x usage_monitor.py
echo "  [ok] $("$PY" usage_monitor.py --version)"

echo "3. Acesso aos relatórios ($REPO)"
umask 077
printf '{"cloud_repo": "%s"}\n' "$REPO" > server_monitor.json
if [ -s server_monitor.token ]; then
    echo "  [ok] token já configurado (para trocar, apague server_monitor.token e rode de novo)"
else
    read -r -s -p "  Cole o token do GitHub (somente leitura; não aparece na tela): " TOKEN; echo
    [ -n "$TOKEN" ] || erro "token vazio."
    printf '%s\n' "$TOKEN" > server_monitor.token
    echo "  [ok] token salvo (permissão 600)"
fi

echo "4. Atalho"
cat > ver_relatorios.sh <<INI
#!/bin/bash
cd "$DIR" && python3 usage_monitor.py --cloud "\$@"
INI
chmod 700 ver_relatorios.sh
if [ "$(uname)" = Darwin ] && [ -d "$HOME/Desktop" ]; then     # duplo clique no Finder
    cp ver_relatorios.sh "$HOME/Desktop/Server Monitor - Relatórios.command"
    echo "  [ok] atalho na Mesa: Server Monitor - Relatórios"
fi
echo "  [ok] $DIR/ver_relatorios.sh"
cat <<FIM

==================================================
 Pronto. Para ver os relatórios:  $DIR/ver_relatorios.sh
 Para atualizar:                   bash $DIR/instalar_visualizador.sh
==================================================
FIM
[ "$SELF" -ef "$DIR/instalar_visualizador.sh" ] || cp "$SELF" "$DIR/instalar_visualizador.sh" 2> /dev/null
read -r -p "Abrir agora? [S/n] " R
case "$R" in n|N) ;; *) exec ./ver_relatorios.sh ;; esac
# c2sig:v1:c2rel-m-69b53421e63eacf1:2.38.0:20261208T172508Z:7h0w9lQQttFUbam4hr2hGHFYjgW8ig43LATzaZf1erkQeo7Ev34bAiu+LbX3I6PzE6inC4qYYNus5op+w4SOeA==
