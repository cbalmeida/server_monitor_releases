# =============================================================================
#  instalar.ps1 - instala ou atualiza o usage_monitor num servidor WINDOWS
#                 (Windows 7 / Server 2008 R2 ou mais novo; PowerShell 2.0+)
#
#  No PowerShell COMO ADMINISTRADOR (uma linha; funciona no PowerShell 2.0):
#    $u = "https://api.github.com/repos/cbalmeida/server_monitor_releases/contents/instalar.ps1"; $f = "$env:TEMP\instalar.ps1"; try { [IO.File]::Delete($f) } catch { }; try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072; $w = New-Object Net.WebClient; $w.Headers.Add("User-Agent", "c2"); $w.Headers.Add("Accept", "application/vnd.github.raw"); $w.DownloadFile($u, $f) } catch { foreach ($p in "WinHttp.WinHttpRequest.5.1", "Msxml2.XMLHTTP.6.0") { try { $x = New-Object -ComObject $p; if ($p -like "WinHttp*") { [void]$x.GetType().InvokeMember("Option", "SetProperty", $null, $x, @(9, 2720)) }; $x.Open("GET", $u, $false); $x.SetRequestHeader("Accept", "application/vnd.github.raw"); $x.Send(); if ($x.Status -eq 200) { [IO.File]::WriteAllBytes($f, [byte[]]$x.ResponseBody); break } } catch { } } }; if (Test-Path $f) { powershell -NoProfile -ExecutionPolicy Bypass -File $f } else { Write-Host "Sem TLS 1.2 neste Windows: instale o KB3154518 ou o .NET Framework 4.8 com o WMF 5.1 e rode de novo." -ForegroundColor Red }
#
#  Opcoes:  -Dir C:\outra\pasta   (padrao C:\c2\server_monitor)
#           -Parar                (para o monitor e a tarefa agendada; nao remove nada)
#           -Desinstalar          (para e remove a tarefa agendada; a pasta com relatorio e configuracao fica)
#
#  So instala e dispara: baixa o Python 3.8.10 "embeddable" oficial (confere o SHA-256), baixa o
#  usage_monitor.py, abre o proprio monitor no console para ele perguntar o que faltar (JSON de
#  configuracao: empresa, nome, Firebase) e registra a tarefa agendada
#  "C2 Server Monitor" (ao iniciar o Windows, como SYSTEM, sem limite de tempo, reinicia em falha) que
#  roda: python.exe -X utf8 usage_monitor.py --service --no-bench
#  O instalador NAO faz perguntas. Rodar de novo atualiza (configuracao e historico ficam).
#  Antes de tudo se autoatualiza (versao publicada diferente = troca o proprio arquivo e se reexecuta).
#  Opcional: $env:USAGE_MONITOR_CONFIG = arquivo JSON (comando unico antigo da central): aplicado com
#  --config-json antes do --configurar e apagado. $env:USAGE_MONITOR_CONFIG_TEXT = o mesmo JSON sem arquivo (desde a
#  2.28, comando unico com token de instalacao de uso unico): entregue pela entrada padrao (--config-json -). Modelos dos comandos da central: instalacao/comandos.json
#  (mudou o instalador? atualize os modelos).
#  (Sem acentos de proposito: o PowerShell le scripts baixados como ANSI.)
# =============================================================================
param([string]$Dir = "C:\C2Tecnologia\ServerMonitor", [switch]$Parar, [switch]$Desinstalar)

# "Continue": com "Stop", qualquer linha no stderr de um programa (2>&1) viraria erro fatal no PowerShell 2-5;
# os erros que importam sao tratados com try/catch e $LASTEXITCODE.
$ErrorActionPreference = "Continue"
$Self = $MyInvocation.MyCommand.Path                  # vazio quando rodado por "iex" (sem arquivo)
# Comando unico com token de instalacao (docs/TOKEN_INSTALACAO.md): o texto vem em USAGE_MONITOR_CONFIG_TEXT (sem
# arquivo em disco). Guardado aqui e limpo do ambiente ja: nenhum programa chamado depois o herda (so a versao nova
# deste instalador, se ele se atualizar); o monitor recebe pela entrada padrao (--config-json -).
$CfgText = $env:USAGE_MONITOR_CONFIG_TEXT
$env:USAGE_MONITOR_CONFIG_TEXT = $null
$ApiBase = "https://api.github.com/repos/cbalmeida/server_monitor_releases/contents"
$ProgUrl = $ApiBase + "/usage_monitor.py"
if ($env:USAGE_MONITOR_URL) { $ProgUrl = $env:USAGE_MONITOR_URL }
$InstUrl = $ApiBase + "/instalar.ps1"
if ($env:INSTALADOR_URL) { $InstUrl = $env:INSTALADOR_URL }
# Origem (SNT-SMON-0013): as variaveis so trocam por outra https:// (a assinatura continua obrigatoria em qualquer
# origem). $UrlTeste = $true so numa copia deste arquivo feita pelos testes (tests/relsign.py), nunca por ambiente.
$UrlTeste = $false
foreach ($u in @($ProgUrl, $InstUrl)) {
    if (-not $UrlTeste -and -not ($u.StartsWith("https://") -and $u.Length -gt 8)) {
        Write-Host "  [ERRO] URL de download recusada ($u): so https://." -ForegroundColor Red
        exit 1
    }
}
$TaskName = "C2 Server Monitor"
$PyVersion = "3.8.10"
# SHA-256 dos pacotes oficiais (python.org/ftp/python/3.8.10/), conferidos em 2026-11-08 contra a assinatura
# GPG do release manager do Windows (Steve Dower, 7ED10B6531D7C8E1BC296021FC624643487034E5).
$PyHash = @{
    "amd64" = "abbe314e9b41603dde0a823b76f5bbbe17b3de3e5ac4ef06b759da5466711271";
    "win32" = "760dc79bcb434ee80b1001a30bb6f798287881851bac6d8137867894d40ef1fc"
}

# Assinatura das releases (docs/ASSINATURA_RELEASES.md): o instalador novo e o usage_monitor.py so sao usados se a
# assinatura ECDSA P-256 conferir com uma das chaves publicas do verificador abaixo (as mesmas do RELEASE_KEYS do
# agente). O verificador e gravado dentro da pasta protegida e roda no Python embeddable (conferido por SHA-256).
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

function Ok($m)    { Write-Host "  [ok] $m" }
function Aviso($m) { Write-Host "  [aviso] $m" -ForegroundColor Yellow }
function Erro($m)  { Write-Host "  [ERRO] $m" -ForegroundColor Red; exit 1 }
# Remove-Item falha com o %TEMP% em nome curto (C:\Users\NOMECO~1, usuario com espaco) mesmo com
# SilentlyContinue: o arquivo (com segredo, no caso da configuracao) ficava para tras. DeleteFile aceita o nome curto.
function Apagar($p) { if ($p) { try { [IO.File]::Delete($p) } catch { } } }

$script:DotNetTls = $false
function Set-Tls12 {
    # TLS 1.2 (GitHub e python.org recusam TLS 1.0). 3072 = Tls12, mesmo no .NET 3.5 do PowerShell 2.0,
    # desde que o Windows tenha o KB3154518 (7/2008 R2) ou o .NET 4.5+ (com WMF 3.0+). Sem isso, Get-Bytes usa
    # os downloads do proprio Windows (WinHTTP/WinINet).
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072
        $script:DotNetTls = $true
    } catch {
        $script:DotNetTls = $false
    }
    return $script:DotNetTls
}

function Test-RedirectFailed($e) {
    # ERROR_WINHTTP_REDIRECT_FAILED na cadeia de excecoes (o PowerShell embrulha a COMException do Send)
    while ($e) {
        if (($e -is [Runtime.InteropServices.COMException]) -and ($e.ErrorCode -eq -2147012740)) { return $true }
        if ("$($e.Message)" -match "80072F7C|12156") { return $true }
        $e = $e.InnerException
    }
    return $false
}

function Get-Bytes($url, $accept) {
    # Download em 3 tentativas: o .NET (quando fala TLS 1.2); o WinHTTP do Windows com TLS 1.2 pedido explicitamente
    # (Option 9 = SecureProtocols, 2720 = TLS 1.0|1.1|1.2); o WinINet, o mesmo do Internet Explorer (IE 11 ja vem com
    # TLS 1.2). Windows 7/2008 R2 sem o KB3154518: o .NET do PowerShell 2.0 nao tem TLS 1.2, o Windows pode ter
    # (Cadis-Windows, 2026-11-23).
    # RT-FINAL N7-P1: a trava do https vale para todos os meios. Redirecionamento recusado pelo .NET ou pelo WinHTTP
    # = erro na hora (relancado), nunca uma nova tentativa pelo WinINet (Msxml2, que segue redirecionamento sem
    # trava). O WinINet so entra quando os outros nao conseguem nem falar TLS 1.2, e o conteudo baixado e sempre
    # conferido por quem chama (assinatura das releases ou SHA-256 fixo do Python).
    $errs = @()
    if ($script:DotNetTls) {
        try {
            if ($url.StartsWith("https://")) { return ,(Get-HttpsBytes $url $accept) }
            $w = New-Web                                  # so a copia dos testes ($UrlTeste) chega aqui (file://)
            if ($accept) { $w.Headers.Add("Accept", $accept) }
            return ,$w.DownloadData($url)
        } catch {
            if ($_.Exception.Message -match $script:HttpsRecusa) { throw }
            $errs += ".NET: $($_.Exception.Message)"
        }
    }
    foreach ($p in @("WinHttp.WinHttpRequest.5.1", "Msxml2.XMLHTTP.6.0", "Msxml2.XMLHTTP")) {
        try {
            $x = New-Object -ComObject $p
            # WinHTTP: Option 9 = TLS 1.0-1.2; Option 12 (EnableHttpsToHttpRedirects) = $false: nunca https -> http
            if ($p -like "WinHttp*") {
                [void]$x.GetType().InvokeMember("Option", "SetProperty", $null, $x, @(9, 2720))
                [void]$x.GetType().InvokeMember("Option", "SetProperty", $null, $x, @(12, $false))
            }
            $x.Open("GET", $url, $false)
            $x.SetRequestHeader("User-Agent", "c2-server-monitor-instalador")
            if ($accept) { $x.SetRequestHeader("Accept", $accept) }
            try { $x.Send() } catch {
                # RT-FINAL2 N7-a: com a Option 12 desligada o WinHTTP nao segue https -> http e falha com
                # ERROR_WINHTTP_REDIRECT_FAILED (12156, 0x80072F7C; mensagem traduzida pelo Windows): recusa definitiva
                if (($p -like "WinHttp*") -and (Test-RedirectFailed $_.Exception)) {
                    throw "redirecionamento para fora do https recusado (WinHTTP)"
                }
                throw
            }
            if ($p -like "WinHttp*") {
                # N7-a: 3xx devolvido (redirecionamento nao seguido) = recusa definitiva, nunca o WinINet
                if (($x.Status -ge 300) -and ($x.Status -lt 400)) {
                    throw "redirecionamento para fora do https recusado (HTTP $($x.Status))"
                }
                # Option 1 = URL final (depois dos redirecionamentos): fora do https = recusa, sem cair no WinINet
                $fin = [string]$x.GetType().InvokeMember("Option", "GetProperty", $null, $x, @(1))
                if ($url.StartsWith("https://") -and -not $fin.StartsWith("https://")) {
                    throw "redirecionamento para fora do https recusado ($fin)"
                }
            }
            if ($x.Status -ne 200) { throw "HTTP $($x.Status)" }
            return ,([byte[]]$x.ResponseBody)
        } catch {
            if ($_.Exception.Message -match $script:HttpsRecusa) { throw }
            $errs += "${p}: $($_.Exception.Message)"
        }
    }
    throw ("nenhum meio de download com TLS 1.2 neste Windows (" + ($errs -join "; ") + "). Instale o KB3154518 " +
           "ou o .NET Framework 4.8 com o WMF 5.1 e rode de novo.")
}

$script:HttpsRecusa = "fora do https recusad|redirecionamentos demais|sem Location"

function Get-HttpsBytes($url, $accept) {
    # .NET sem redirecionamento automatico (RT-SMON-0001-r2 N7: o WebClient seguia https -> http): ate 5 saltos, cada
    # um conferido; destino fora do https = erro. PowerShell 2.0: HttpWebRequest + leitura em blocos (sem CopyTo).
    for ($i = 0; $i -lt 6; $i++) {
        if (-not $url.StartsWith("https://")) { throw "redirecionamento para fora do https recusado ($url)" }
        $r = [Net.WebRequest]::Create($url)
        $r.AllowAutoRedirect = $false
        $r.UserAgent = "c2-server-monitor-instalador"
        if ($accept) { $r.Accept = $accept }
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
            $st = $resp.GetResponseStream()
            $ms = New-Object IO.MemoryStream
            $buf = New-Object byte[] 65536
            while (($n = $st.Read($buf, 0, $buf.Length)) -gt 0) { $ms.Write($buf, 0, $n) }
            return ,$ms.ToArray()
        } finally { $resp.Close() }
    }
    throw "redirecionamentos demais"
}

function New-Web {
    $w = New-Object Net.WebClient
    $w.Headers.Add("User-Agent", "c2-server-monitor-instalador")
    return $w
}

function Get-GitHubFile($url, $dest) {
    # API "contents": pede o arquivo cru (Accept raw), como o comando da central. Se vier o JSON (proxy que ignore o
    # Accept), recusa em vez de decodificar o campo "content": essa decodificacao, junto com a checagem de
    # administrador, fazia o Defender/AMSI marcar o instalador como suspeito (2.37.2; docs/ASSINATURA_RELEASES.md 3.1).
    $bytes = Get-Bytes $url "application/vnd.github.raw"
    $ini = [Text.Encoding]::UTF8.GetString($bytes, 0, [Math]::Min(64, $bytes.Length)).TrimStart()
    if ($ini.StartsWith("{")) { throw "o GitHub devolveu JSON em vez do arquivo (proxy ignorou o Accept)" }
    [IO.File]::WriteAllBytes($dest, $bytes)
}

function Get-Sha256($path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $fs = [IO.File]::OpenRead($path)
    try { $h = $sha.ComputeHash($fs) } finally { $fs.Close() }
    return ([BitConverter]::ToString($h) -replace "-", "").ToLower()
}

function Expand-Zip($zip, $dest) {
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem           # .NET 4.5+
        $z = [IO.Compression.ZipFile]::OpenRead($zip)
        try {
            foreach ($e in $z.Entries) {
                $t = Join-Path $dest $e.FullName
                if ($e.Name -eq "") { New-Item -ItemType Directory -Force -Path $t | Out-Null; continue }
                New-Item -ItemType Directory -Force -Path (Split-Path $t) | Out-Null
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $t, $true)
            }
        } finally { $z.Dispose() }
    } catch {
        $shell = New-Object -ComObject Shell.Application                  # Windows 7 com .NET 3.5
        $items = $shell.NameSpace($zip).Items()
        $shell.NameSpace($dest).CopyHere($items, 0x14)                     # sem janela, sobrescreve
        for ($i = 0; $i -lt 60 -and -not (Test-Path (Join-Path $dest "python.exe")); $i++) { Start-Sleep -Seconds 1 }
    }
}

function Find-Python {
    $p = Join-Path $Dir "python\python.exe"
    if (Test-Path $p) { return $p }
    return $null
}

function Test-Release($py, $nome, $arq, $instalado) {
    # Confere a assinatura de $arq (nome publicado $nome). -> "ok <keyid> <versao> <issued_at>" ou "<motivo>: <frase>".
    $vf = Join-Path $Dir "verificar_release.py"
    try {
        [IO.File]::WriteAllText($vf, $VerificadorPy, [Text.Encoding]::ASCII)
        $a = @("-I", $vf, $nome, $arq)
        if ($instalado -and (Test-Path $instalado)) { $a += $instalado }
        $out = "$(& $py @a 2>&1)"
        if ($LASTEXITCODE -ne 0 -and $out.StartsWith("ok ")) { $out = "erro: $out" }
        if (-not $out) { $out = "erro: o verificador nao respondeu" }
        return $out
    } catch {
        return "erro: $($_.Exception.Message)"
    } finally {
        Apagar $vf
    }
}

function Test-PyRuns($py) {
    if (-not $py) { return $false }
    $o = & $py -c "print('py-ok')" 2>$null
    return ("$o" -eq "py-ok")
}

function Test-VerifierReady($py) {
    # Este instalador confere a assinatura do programa? (verificador embutido e funcionando: arquivo sem assinatura
    # tem de dar "sem_assinatura"). Condicao para seguir com ele quando o instalador publicado e recusado.
    if (-not $VerificadorPy) { return $false }
    $t = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($t, "VERSION = `"0`"`n", [Text.Encoding]::ASCII)
        return (Test-Release $py "usage_monitor.py" $t $null).StartsWith("sem_assinatura:")
    } finally { Apagar $t }
}

# Alerta do instalador (docs/ASSINATURA_RELEASES.md par. 4.1): server_monitor_instalador.alerta na pasta, lido pelo
# agente (status.install_alert). InstAlerta = 1a linha do verificador (recusado); InstOk = instalador publicado
# conferido (ou igual a este): o alerta antigo e apagado. Sem saber (sem internet, iex): o arquivo fica como esta.
$script:InstAlerta = ""
$script:InstAlertaSha = ""
$script:InstOk = [bool]$env:INSTALADOR_ATUALIZADO
function Write-InstAlert {
    $f = Join-Path $Dir "server_monitor_instalador.alerta"
    if ($script:InstAlerta) {
        $code = $script:InstAlerta
        $msg = ""
        $i = $code.IndexOf(":")
        if ($i -gt 0) { $msg = $code.Substring($i + 1).Trim(); $code = $code.Substring(0, $i) }
        $msg = ($msg -replace "[\r\n]", " ")
        if ($msg.Length -gt 200) { $msg = $msg.Substring(0, 200) }
        $at = [DateTime]::UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ", [Globalization.CultureInfo]::InvariantCulture)
        $txt = "c2-instalador-alerta-v1`nat=$at`nfile=instalar.ps1`ncode=$code`nsha256=$($script:InstAlertaSha)`nmessage=$msg`n"
        try {
            [IO.File]::WriteAllText("$f.novo", $txt, [Text.Encoding]::ASCII)
            Apagar $f
            [IO.File]::Move("$f.novo", $f)
        } catch { Aviso "nao consegui gravar o alerta em $f." }
    } elseif ($script:InstOk) {
        Apagar $f
    }
}

$script:SelfChecked = $false
function Update-Self($py) {
    # Autoatualizacao: uma vez por execucao (INSTALADOR_ATUALIZADO evita laco). Sem internet: segue com esta versao.
    # Versao nova com assinatura invalida (decisao do usuario): avisa, grava o alerta para a central e segue com ESTE
    # instalador, desde que ele confira a assinatura do programa (Test-VerifierReady); senao para, sem instalar nada.
    if ($script:SelfChecked -or -not $Self -or $env:INSTALADOR_ATUALIZADO) { return }
    $script:SelfChecked = $true
    $novo = [IO.Path]::GetTempFileName()
    try {
        try {
            Get-GitHubFile $InstUrl $novo
        } catch {
            Aviso "nao consegui verificar atualizacao do instalador ($($_.Exception.Message)); seguindo com esta versao."
            return
        }
        $txt = [IO.File]::ReadAllText($novo)
        $errs = $null
        [void][Management.Automation.PSParser]::Tokenize($txt, [ref]$errs)
        if ($txt.Length -eq 0 -or $errs.Count -ne 0) {
            Aviso "o instalador publicado veio incompleto; seguindo com esta versao."
            return
        }
        if ($txt -ceq [IO.File]::ReadAllText($Self)) { $script:InstOk = $true; return }
        $chk = Test-Release $py "instalar.ps1" $novo $Self          # $Self: anti-rollback do instalador (D4)
        if (-not $chk.StartsWith("ok ")) {
            if (-not (Test-VerifierReady $py)) {
                Erro "o instalador publicado foi RECUSADO ($chk) e este instalador nao confere a assinatura do programa. Nada foi instalado nem alterado; avise a C2."
            }
            $script:InstAlerta = $chk
            $script:InstAlertaSha = Get-Sha256 $novo
            Aviso "o instalador publicado foi RECUSADO ($chk)."
            Aviso "seguindo com este instalador (o programa so e instalado com assinatura valida); avise a C2."
            return
        }
        Copy-Item -Force $novo $Self
        Ok "instalador atualizado (assinatura conferida); reiniciando com a versao nova..."
        $env:INSTALADOR_ATUALIZADO = "1"
        $a = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $Self, "-Dir", $Dir)
        if ($Parar) { $a += "-Parar" }
        if ($Desinstalar) { $a += "-Desinstalar" }
        $env:USAGE_MONITOR_CONFIG_TEXT = $CfgText
        & powershell @a
        $env:USAGE_MONITOR_CONFIG_TEXT = $null
        exit $LASTEXITCODE
    } finally {
        Apagar $novo
    }
}

function Stop-Monitor($py) {
    # pedido de parada normal (grava a janela parcial e avisa a central), depois encerra a tarefa
    $prog = Join-Path $Dir "usage_monitor.py"
    if ($py -and (Test-Path $prog)) {
        & $py -X utf8 $prog --parar 2>&1 | ForEach-Object { Write-Host "  $_" }
    }
    cmd /c "schtasks /End /TN `"$TaskName`" >nul 2>&1" | Out-Null
}

function Update-Roots {
    # O Python le os certificados raiz do repositorio do Windows, mas nao baixa os que faltam; o .NET (CryptoAPI)
    # baixa. Uma conexao HTTPS pelo .NET a cada servico usado instala as raizes num Windows 7/2008 R2 sem
    # atualizacoes (resposta 401/404 nao importa: o que conta e o TLS).
    foreach ($u in @("https://c2-server-monitor-default-rtdb.firebaseio.com/.json",
                     "https://identitytoolkit.googleapis.com/", "https://securetoken.googleapis.com/",
                     "https://api.github.com/")) {
        try { [void](Get-Bytes $u $null) } catch { }
    }
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    # Grupo Administradores pelo SID (S-1-5-32-544): mesma conferencia do token (com UAC, so elevado). Pelo SID e nao
    # pelo nome do papel: ver Get-GitHubFile (Defender/AMSI, 2.37.2).
    $adm = New-Object Security.Principal.SecurityIdentifier("S-1-5-32-544")
    return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole($adm)
}

Write-Host "=================================================="
Write-Host "   SERVER MONITOR (Windows) - instalacao"
Write-Host "=================================================="
if (-not (Test-Admin)) { Erro "rode no PowerShell como Administrador (botao direito > Executar como administrador)." }
if (-not (Set-Tls12)) {
    Aviso "o .NET deste PowerShell nao fala TLS 1.2: os downloads vao pelo proprio Windows (WinHTTP/Internet Explorer)."
}

# 0. Autoatualizacao ------------------------------------------------------------
# A assinatura do instalador novo e conferida pelo Python da pasta: com ele ja instalado (atualizacao), aqui; numa
# instalacao nova, logo depois do passo 2 (Python baixado e conferido por SHA-256).
$PyInicial = Find-Python
if (Test-PyRuns $PyInicial) { Update-Self $PyInicial }

# Instalacao antiga (padrao ate a 2.8.1: C:\c2\server_monitor): sem -Dir explicito, parar/desinstalar agem nela
# e a instalacao/atualizacao a move para a pasta nova (mesma maquina: configuracao, historico e Python vao juntos).
$OldDir = "C:\c2\server_monitor"
if (-not $PSBoundParameters.ContainsKey("Dir") -and -not (Test-Path (Join-Path $Dir "usage_monitor.py")) -and
    (Test-Path (Join-Path $OldDir "usage_monitor.py"))) {
    if ($Parar -or $Desinstalar) {
        $Dir = $OldDir
    } else {
        Write-Host "Instalacao antiga em $OldDir`: movendo para $Dir ..."
        $novoDir = $Dir; $Dir = $OldDir
        Stop-Monitor (Find-Python)
        $Dir = $novoDir
        $pai = Split-Path $Dir -Parent
        if (-not (Test-Path $pai)) { New-Item -ItemType Directory -Force -Path $pai | Out-Null }
        $movido = $false
        for ($i = 0; $i -lt 15 -and -not $movido; $i++) {
            try { Move-Item -Path $OldDir -Destination $Dir -ErrorAction Stop; $movido = $true }
            catch { Start-Sleep -Seconds 2 }                  # o monitor ainda fechando arquivos
        }
        if (-not $movido) { Erro "nao consegui mover $OldDir para $Dir (arquivo em uso?). Pare o monitor e rode de novo." }
        Ok "instalacao movida para $Dir"
    }
}
Write-Host "Pasta: $Dir`n"
$Py = Find-Python

if ($Parar -or $Desinstalar) {
    Write-Host "Parando o monitor..."
    Stop-Monitor $Py
    if ($Desinstalar) {
        cmd /c "schtasks /Delete /TN `"$TaskName`" /F >nul 2>&1" | Out-Null
        Ok "tarefa agendada '$TaskName' removida."
        Write-Host "  A pasta $Dir foi mantida (relatorio, configuracao, Python). Para remover tudo, apague-a."
        Write-Host "  O servidor continua cadastrado no Firebase (a central o mostra como OFFLINE/parado)."
    } else {
        Ok "monitor parado (a tarefa continua registrada e volta no proximo boot; para iniciar ja: schtasks /Run /TN `"$TaskName`")."
    }
    exit 0
}

# 1. Requisitos -----------------------------------------------------------------
Write-Host "1. Verificando requisitos"
$v = [Environment]::OSVersion.Version
if ($v.Major -lt 6 -or ($v.Major -eq 6 -and $v.Minor -lt 1)) { Erro "Windows $v nao suportado (minimo: Windows 7 / Server 2008 R2)." }
$arch = "win32"
if ($env:PROCESSOR_ARCHITECTURE -eq "AMD64" -or $env:PROCESSOR_ARCHITEW6432 -eq "AMD64") { $arch = "amd64" }
Ok "Windows $v ($arch), PowerShell $($PSVersionTable.PSVersion)"
# Universal C Runtime (o Python 3.8 precisa; vem no Windows 10/2016+; no 7/2008 R2/8.1/2012 e o KB2999226)
$sys32 = Join-Path $env:windir "System32"
if ((Test-Path (Join-Path $env:windir "Sysnative")) -and $arch -eq "amd64") { $sys32 = Join-Path $env:windir "Sysnative" }
# No Windows 10/2016+ o UCRT faz parte do sistema (ucrtbase.dll; as api-ms-win-crt-* sao "API sets" virtuais,
# sem arquivo em System32). So no 7/2008 R2/8/8.1/2012 ele pode faltar: confere o ucrtbase.dll (ou a DLL antiga).
$temUcrt = ($v.Major -ge 10) -or (Test-Path (Join-Path $sys32 "ucrtbase.dll")) -or
           (Test-Path (Join-Path $sys32 "api-ms-win-crt-runtime-l1-1-0.dll"))
if (-not $temUcrt) {
    Erro ("falta o Universal C Runtime (api-ms-win-crt-runtime-l1-1-0.dll). Instale a atualizacao KB2999226 " +
          "(Windows 7/2008 R2 precisam do Service Pack 1, KB976932) pelo Windows Update ou pelo Catalogo do " +
          "Microsoft Update, reinicie e rode este instalador de novo.")
}
Ok "Universal C Runtime"
Update-Roots
Ok "certificados raiz (Firebase, Google, GitHub) verificados pelo Windows"

# 2. Python 3.8.10 embeddable (dentro da pasta; nao mexe em outro Python da maquina) ---------------
Write-Host "2. Python $PyVersion ($arch, embeddable)"
New-Item -ItemType Directory -Force -Path $Dir | Out-Null
# so SYSTEM e Administradores acessam a pasta (segredos: server_monitor.live, .agentkey, .token; o Python e o
# verificador da assinatura). SIDs em vez de nomes: funciona em Windows de qualquer idioma
cmd /c "icacls `"$Dir`" /inheritance:r /grant:r *S-1-5-18:(OI)(CI)F *S-1-5-32-544:(OI)(CI)F >nul 2>&1" | Out-Null
if ($LASTEXITCODE -ne 0) { Aviso "nao consegui restringir as permissoes de $Dir (icacls)." } else { Ok "permissoes: so SYSTEM e Administradores" }
$pyOk = $false
if ($Py) {
    $out = & $Py -c "import sys; print('%d.%d.%d' % sys.version_info[:3])" 2>$null
    if ($out -eq $PyVersion) { $pyOk = $true; Ok "ja instalado ($Py)" }
}
if (-not $pyOk) {
    $zipName = "python-$PyVersion-embed-$arch.zip"
    $zip = Join-Path $Dir $zipName
    if (-not (Test-Path $zip)) {
        try {
            [IO.File]::WriteAllBytes($zip, (Get-Bytes "https://www.python.org/ftp/python/$PyVersion/$zipName" $null))
        } catch {
            Erro ("falha ao baixar o Python ($($_.Exception.Message)). Sem TLS 1.2/internet: baixe " +
                  "https://www.python.org/ftp/python/$PyVersion/$zipName em outra maquina, copie para $Dir e rode de novo.")
        }
    }
    $h = Get-Sha256 $zip
    if ($h -ne $PyHash[$arch]) {
        Remove-Item -Force $zip
        Erro "o arquivo do Python nao confere (SHA-256 $h). Download corrompido ou adulterado; rode de novo."
    }
    Ok "SHA-256 conferido"
    $pdir = Join-Path $Dir "python"
    if (Test-Path $pdir) { Remove-Item -Recurse -Force $pdir }
    Expand-Zip $zip $pdir
    Remove-Item -Force $zip
    $Py = Find-Python
    if (-not $Py) { Erro "nao consegui extrair o Python em $pdir." }
}
$out = & $Py -c "import sys, ctypes, ssl, sqlite3; print('python-ok')" 2>&1
if ("$out" -notmatch "python-ok") {
    Erro ("o Python nao executa neste Windows ($out). No Windows 7/2008 R2: instale o Service Pack 1 (KB976932), " +
          "o KB2533623 (ou o KB3063858, que o substitui) e o KB2999226 (Universal C Runtime), reinicie e rode de novo.")
}
Ok "Python executa ($Py)"
Update-Self $Py                                             # instalacao nova: autoatualizacao com o Python pronto

# 3. Programa ---------------------------------------------------------------------
Write-Host "3. Baixando o programa"
$Prog = Join-Path $Dir "usage_monitor.py"
$atualizacao = Test-Path $Prog
Write-InstAlert                                             # alerta do instalador recusado (ou apaga o antigo)
try { Get-GitHubFile $ProgUrl "$Prog.novo" } catch { Erro "falha no download do programa ($($_.Exception.Message))." }
# assinatura (e versao, emissao nao anterior a instalada, programa completo) ANTES de parar o monitor
$chk = Test-Release $Py "usage_monitor.py" "$Prog.novo" $Prog
if (-not $chk.StartsWith("ok ")) {
    Apagar "$Prog.novo"
    Erro "programa baixado RECUSADO ($chk): corrompido ou nao assinado pela C2; tente de novo. O monitor instalado nao foi alterado."
}
Ok "assinatura conferida ($($chk.Substring(3)))"
Stop-Monitor $Py                                            # coletor em execucao: para antes de trocar
Move-Item -Force "$Prog.novo" $Prog
Ok "$(& $Py -X utf8 $Prog --version) em $Dir"
$inst = Join-Path $Dir "instalar.ps1"
if ($Self) {
    if ($Self -ne $inst) { Copy-Item -Force $Self $inst }
} else {
    # rodado sem arquivo (iex): guarda o instalador publicado so se a assinatura conferir
    try {
        Get-GitHubFile $InstUrl "$inst.novo"
        $chk = Test-Release $Py "instalar.ps1" "$inst.novo" $inst
        if ($chk.StartsWith("ok ")) { Move-Item -Force "$inst.novo" $inst }
        else { Aviso "instalador publicado recusado ($chk): nao guardado em $inst." }
    } catch { Aviso "nao consegui guardar o instalador em $inst." }
    Apagar "$inst.novo"
}

# 4. Configuracao (quem pergunta e o monitor) -------------------------------------------
Write-Host "4. Configuracao (o monitor pergunta o que faltar; cole o JSON de configuracao)"
Push-Location $Dir
try {
    # Configuracao pronta (comando unico gerado pela central em "Instalar agente"): USAGE_MONITOR_CONFIG = arquivo
    # com o JSON de configuracao (o mesmo do --config-json). Aplicada e apagada; o --configurar a seguir so
    # pergunta o que ainda faltar. Sem a variavel nada muda.
    $cfg = $env:USAGE_MONITOR_CONFIG
    if ($cfg) {
        if (Test-Path $cfg) {
            Write-Host "  aplicando a configuracao recebida (empresa, nome, Firebase)..."
            & $Py -X utf8 $Prog --config-json $cfg
            if ($LASTEXITCODE -eq 0) { Ok "configuracao aplicada" } else { Aviso "configuracao incompleta: o monitor pergunta o que faltar." }
            Apagar $cfg
        } else {
            Aviso "arquivo de configuracao nao encontrado ($cfg): o monitor pergunta o que faltar."
        }
        $env:USAGE_MONITOR_CONFIG = $null
    }
    if ($CfgText) {
        Write-Host "  resgatando a configuracao pelo codigo de instalacao (uso unico)..."
        $CfgText | & $Py -X utf8 $Prog --config-json -
        if ($LASTEXITCODE -eq 0) { Ok "configuracao aplicada" } else { Aviso "configuracao incompleta: o monitor pergunta o que faltar." }
        $CfgText = $null
    }
    & $Py -X utf8 $Prog --configurar
} finally { Pop-Location }
if ($LASTEXITCODE -ne 0) {
    Aviso "configuracao incompleta: o monitor roda assim mesmo; para completar: `"$Py`" -X utf8 `"$Prog`" --configurar"
}

# 5. Tarefa agendada (XML: sem limite de 72 h do schtasks, reinicia em falha, nao para na bateria) -----
Write-Host "5. Tarefa agendada '$TaskName'"
$e = [Security.SecurityElement]
$xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>C2 Server Monitor: coleta de CPU, memoria e espaco, envio a central e acesso ao banco.</Description></RegistrationInfo>
  <Triggers><BootTrigger><Enabled>true</Enabled><Delay>PT30S</Delay></BootTrigger></Triggers>
  <Principals><Principal id="Author"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings><StopOnIdleEnd>false</StopOnIdleEnd><RestartOnIdle>false</RestartOnIdle></IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
    <Priority>7</Priority>
    <RestartOnFailure><Interval>PT1M</Interval><Count>999</Count></RestartOnFailure>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>$($e::Escape($Py))</Command>
      <Arguments>-X utf8 "$($e::Escape($Prog))" --service --no-bench</Arguments>
      <WorkingDirectory>$($e::Escape($Dir))</WorkingDirectory>
    </Exec>
  </Actions>
</Task>
"@
$xf = Join-Path $env:TEMP "c2_server_monitor_task.xml"
[IO.File]::WriteAllText($xf, $xml, [Text.Encoding]::Unicode)       # schtasks /XML espera UTF-16
$r = cmd /c "schtasks /Create /TN `"$TaskName`" /XML `"$xf`" /F 2>&1"
$rc = $LASTEXITCODE
Apagar $xf
if ($rc -ne 0) { Erro "falha ao registrar a tarefa agendada: $r" }
Ok "registrada (ao iniciar o Windows, como SYSTEM)"
$r = cmd /c "schtasks /Run /TN `"$TaskName`" 2>&1"
if ($LASTEXITCODE -ne 0) { Erro "falha ao iniciar a tarefa: $r" }
Start-Sleep -Seconds 8
$log = Join-Path $Dir "server_monitor_servico.log"
if (Test-Path $log) { Get-Content -Encoding UTF8 $log | Select-Object -Last 5 | ForEach-Object { Write-Host "    $_" } }
Ok "monitor rodando em segundo plano"

Write-Host @"

==================================================
 Pronto. Comandos uteis (PowerShell como Administrador):
   diagnostico ......... & "$Py" -X utf8 "$Prog" --diagnostico
   configurar .......... & "$Py" -X utf8 "$Prog" --configurar
   saida do servico .... Get-Content -Encoding UTF8 "$log" | Select-Object -Last 30
   parar ............... powershell -ExecutionPolicy Bypass -File "$Dir\instalar.ps1" -Parar
   iniciar ............. schtasks /Run /TN "$TaskName"
   desinstalar ......... powershell -ExecutionPolicy Bypass -File "$Dir\instalar.ps1" -Desinstalar
   atualizar ........... powershell -ExecutionPolicy Bypass -File "$Dir\instalar.ps1"
 O monitor se atualiza sozinho (verifica a cada 10 min).
==================================================
"@
# c2sig:v1:c2rel-m-69b53421e63eacf1:2.38.0:20261208T172508Z:SlbB1Chej7T2+y8T0XdoBC+pu68TMAwDE3EdIkB7RDFnLu7maB6CmJRwjXpc+94HlGouLh3q3YGfSL3pw2L3jQ==
