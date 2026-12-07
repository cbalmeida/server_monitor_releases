# =============================================================================
#  instalar_visualizador.ps1 - visualizador dos relatorios do Server Monitor (Windows)
#
#  No PowerShell (baixa sem seguir redirecionamento e so entao executa; RT-FINAL N7-P2):
#    $u="https://raw.githubusercontent.com/cbalmeida/server_monitor_releases/master/instalar_visualizador.ps1"; $f="$env:TEMP\instalar_visualizador.ps1"; [Net.ServicePointManager]::SecurityProtocol=3072; $r=[Net.WebRequest]::Create($u); $r.AllowAutoRedirect=$false; $s=$r.GetResponse(); if ([int]$s.StatusCode -ne 200 -or $s.ResponseUri.Scheme -ne "https") { throw "recusado: HTTP $([int]$s.StatusCode) $($s.ResponseUri)" }; $m=New-Object IO.MemoryStream; $s.GetResponseStream().CopyTo($m); $s.Close(); [IO.File]::WriteAllBytes($f, $m.ToArray()); powershell -NoProfile -ExecutionPolicy Bypass -File $f
#
#  Instala Python (se faltar) e windows-curses, baixa o programa, guarda o token
#  (somente leitura) e cria o atalho "Server Monitor - Relatorios" na Area de Trabalho.
#  Rodar de novo atualiza o programa.
#  (Mensagens sem acento de proposito: o PowerShell 5 le scripts baixados como ANSI.)
# =============================================================================
# Assinatura das releases (docs/ASSINATURA_RELEASES.md): o usage_monitor.py so e usado se a assinatura ECDSA P-256
# conferir com uma das chaves publicas do verificador abaixo (as mesmas do RELEASE_KEYS do agente).
# ---- VERIFICADOR (gerado por tools/assinar/embutir_chaves.py; nao editar a mao) ----
$VerificadorPy = @'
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
'@
# ---- fim VERIFICADOR ----
$AtualizarPs1 = @'
# atualizar.ps1 - gerado pelo instalar_visualizador.ps1 (nao editar). Baixa o instalar_visualizador.ps1 sem seguir
# redirecionamento para fora do https, confere a assinatura das releases e so entao executa (RT-FINAL N7-P2).
$ErrorActionPreference = "Stop"
$Dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Py = "__PY__"
$Url = "https://raw.githubusercontent.com/cbalmeida/server_monitor_releases/master/instalar_visualizador.ps1"
$Inst = Join-Path $Dir "instalar_visualizador.ps1"
$Novo = "$Inst.novo"
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072

function Get-HttpsBytes($url) {
    for ($i = 0; $i -lt 6; $i++) {
        if (-not $url.StartsWith("https://")) { throw "redirecionamento para fora do https recusado ($url)" }
        $r = [Net.WebRequest]::Create($url)
        $r.AllowAutoRedirect = $false
        $r.UserAgent = "c2-server-monitor-instalador"
        try { $resp = $r.GetResponse() } catch [Net.WebException] {
            $resp = $_.Exception.Response
            if (-not $resp) { throw }
        }
        $code = [int]$resp.StatusCode
        if ($code -ge 300 -and $code -lt 400) {
            $loc = $resp.Headers["Location"]
            $resp.Close()
            if (-not $loc) { throw "HTTP $code sem Location" }
            $url = (New-Object Uri((New-Object Uri($url)), $loc)).AbsoluteUri
            continue
        }
        try {
            if ($code -ne 200) { throw "HTTP $code" }
            if ($resp.ResponseUri.Scheme -ne "https") { throw "resposta fora do https recusada" }
            $ms = New-Object IO.MemoryStream
            $resp.GetResponseStream().CopyTo($ms)
            return ,$ms.ToArray()
        } finally { $resp.Close() }
    }
    throw "redirecionamentos demais"
}

try { [IO.File]::WriteAllBytes($Novo, (Get-HttpsBytes $Url)) } catch {
    Write-Host "[ERRO] falha no download do instalador: $($_.Exception.Message)"; exit 1
}
$a = @("-I", (Join-Path $Dir "verificar_release.py"), "instalar_visualizador.ps1", $Novo)
if (Test-Path $Inst) { $a += $Inst }
$chk = "$(& $Py @a 2>&1)"
if ($LASTEXITCODE -ne 0 -or -not $chk.StartsWith("ok ")) {
    try { [IO.File]::Delete($Novo) } catch { }
    Write-Host "[ERRO] instalador baixado RECUSADO ($chk): corrompido ou nao assinado pela C2; nada foi executado."
    exit 1
}
Move-Item -Force $Novo $Inst
Write-Host "[ok] instalador conferido ($($chk.Substring(3)))"
& $Inst
'@

function Install-ServerMonitorViewer {
    $Repo = "cbalmeida/server_monitor_dados"
    $Url = "https://api.github.com/repos/cbalmeida/server_monitor_releases/contents/usage_monitor.py"
    $Dir = Join-Path $env:USERPROFILE "server_monitor_viewer"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    Write-Host "=================================================="
    Write-Host "   SERVER MONITOR - visualizador de relatorios"
    Write-Host "=================================================="
    Write-Host "Pasta: $Dir`n"

    # 1. Python 3.8+ ----------------------------------------------------------
    Write-Host "1. Python"
    function Find-Python {
        foreach ($c in @("py", "python", "python3")) {
            if (Get-Command $c -ErrorAction SilentlyContinue) {
                $ok = & $c -c "import sys; print(sys.version_info >= (3, 8))" 2>$null
                if ($ok -eq "True") { return $c }
            }
        }
        return $null
    }
    $Py = Find-Python
    if (-not $Py) {
        if (Get-Command winget -ErrorAction SilentlyContinue) {
            Write-Host "   instalando Python 3.12 (winget)..."
            winget install -e --id Python.Python.3.12 --scope user --accept-source-agreements --accept-package-agreements | Out-Null
            $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
            $Py = Find-Python
        }
        if (-not $Py) {
            Write-Host "   [ERRO] Instale o Python 3 em https://www.python.org/downloads/"
            Write-Host "          (marque 'Add python.exe to PATH') e rode este script de novo."
            return
        }
    }
    Write-Host "   [ok] $(& $Py --version)"

    # 2. curses para Windows ----------------------------------------------------
    Write-Host "2. Biblioteca de tela (windows-curses)"
    & $Py -m pip install --user --quiet --disable-pip-version-check windows-curses
    $ok = & $Py -c "import curses; print('ok')" 2>$null
    if ($ok -ne "ok") { Write-Host "   [ERRO] falha ao instalar windows-curses."; return }
    Write-Host "   [ok]"

    # 3. Programa ---------------------------------------------------------------
    Write-Host "3. Baixando o programa"
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    $Prog = Join-Path $Dir "usage_monitor.py"
    try {
        # API em JSON + base64: sem cabecalho especial (o PowerShell 5.1 restringe o Accept) e sem cache antigo
        $j = Invoke-RestMethod -UseBasicParsing -MaximumRedirection 0 -Uri $Url    # sem redirecionamento (N7)
        [IO.File]::WriteAllBytes("$Prog.novo", [Convert]::FromBase64String(($j.content -replace "\s", "")))
    } catch { Write-Host "   [ERRO] falha no download: $_"; return }
    $vf = Join-Path $Dir "verificar_release.py"
    [IO.File]::WriteAllText($vf, $VerificadorPy, [Text.Encoding]::ASCII)
    $a = @("-I", $vf, "usage_monitor.py", "$Prog.novo")
    if (Test-Path $Prog) { $a += $Prog }
    $chk = "$(& $Py @a 2>&1)"
    $rc = $LASTEXITCODE
    if ($rc -ne 0 -or -not $chk.StartsWith("ok ")) {
        try { [IO.File]::Delete("$Prog.novo") } catch { }
        Write-Host "   [ERRO] programa baixado RECUSADO ($chk): corrompido ou nao assinado pela C2; nada foi alterado."
        return
    }
    Write-Host "   [ok] assinatura conferida ($($chk.Substring(3)))"
    Move-Item -Force "$Prog.novo" $Prog
    Write-Host "   [ok] $(& $Py $Prog --version)"

    # 4. Acesso ao repositorio privado dos relatorios ---------------------------
    Write-Host "4. Acesso aos relatorios ($Repo)"
    [IO.File]::WriteAllText((Join-Path $Dir "server_monitor.json"), "{`"cloud_repo`": `"$Repo`"}`n")
    $TokFile = Join-Path $Dir "server_monitor.token"
    if (Test-Path $TokFile) {
        Write-Host "   [ok] token ja configurado (para trocar, apague $TokFile e rode de novo)"
    } else {
        Write-Host "   Cole o token do GitHub (somente leitura). Ele nao aparece na tela."
        $sec = Read-Host "   Token" -AsSecureString
        $tok = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
        if (-not $tok) { Write-Host "   [ERRO] token vazio."; return }
        [IO.File]::WriteAllText($TokFile, $tok.Trim())
        icacls $TokFile /inheritance:r /grant:r "$($env:USERNAME):(R,W)" | Out-Null   # so este usuario le
        Write-Host "   [ok] token salvo (acesso so deste usuario)"
    }

    # 5. Atalhos ----------------------------------------------------------------
    Write-Host "5. Atalhos"
    $Bat = Join-Path $Dir "ver_relatorios.bat"
    [IO.File]::WriteAllText($Bat, "@echo off`r`ncd /d `"%~dp0`"`r`nset PYTHONUTF8=1`r`n$Py usage_monitor.py --cloud %*`r`necho.`r`npause`r`n")
    # Atualizar (RT-FINAL N7-P2): nada de irm | iex. O atualizar.ps1 baixa o instalar_visualizador.ps1 sem
    # redirecionamento automatico (cada salto conferido, fora do https = recusa), confere a assinatura com o
    # verificar_release.py desta pasta (mesmas chaves do agente, anti-rollback contra o guardado) e so entao executa.
    [IO.File]::WriteAllText((Join-Path $Dir "atualizar.ps1"), $AtualizarPs1.Replace("__PY__", $Py), [Text.Encoding]::ASCII)
    $Upd = Join-Path $Dir "atualizar.bat"
    [IO.File]::WriteAllText($Upd, "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0atualizar.ps1`"`r`npause`r`n")
    $Lnk = Join-Path ([Environment]::GetFolderPath("Desktop")) "Server Monitor - Relatorios.lnk"
    $sh = (New-Object -ComObject WScript.Shell).CreateShortcut($Lnk)
    $sh.TargetPath = $Bat; $sh.WorkingDirectory = $Dir; $sh.Save()
    Write-Host "   [ok] atalho na Area de Trabalho: Server Monitor - Relatorios"

    Write-Host "`n=================================================="
    Write-Host " Pronto. Para ver os relatorios: duplo clique no atalho da Area de Trabalho"
    Write-Host " (ou $Bat). Para atualizar: $Upd"
    Write-Host " Dica: use o 'Terminal do Windows' para a melhor aparencia; se aparecerem"
    Write-Host " quadrados nos graficos, abra o painel com --compat."
    Write-Host "=================================================="
    $r = Read-Host "Abrir agora? [S/n]"
    if ($r -notmatch '^[nN]') {
        Push-Location $Dir
        $env:PYTHONUTF8 = "1"
        & $Py usage_monitor.py --cloud
        Pop-Location
    }
}
Install-ServerMonitorViewer
# c2sig:v1:c2rel-m-69b53421e63eacf1:2.37.1:20261207T194528Z:33TmexErP1LTRcuYWhuN22GthDee215mc2uN9oqoWAYKRKHpMgvI7APw6rrAwBzOp1RmBg8eaAjHcgmMh4KSsA==
