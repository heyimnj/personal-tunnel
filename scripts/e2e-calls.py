#!/usr/bin/env python3
"""Звонок через TUN закреплённого ядра с правилами приложения (5.0 beta 2; голосовой режим Claude, 27.12).

    swift run --package-path Packages/TunnelCore tunnelcore-fixtures build/fixtures "$PWD/PacketTunnel/Rules"
    unshare -n python3 scripts/e2e-calls.py build/sing-box-check build/fixtures/e2e-local-rules.json

«Телефон» и «интернет» — в разных сетевых пространствах, между ними провод из двух TUN. В «интернете» сервер
VLESS и медиасерверы, которые отвечают, с какого адреса к ним пришли: видно, прошёл пакет через VPN или мимо.
Звонок держит один сокет и шлёт с него на разные адреса: частный адрес собеседника, российский, ретранслятор.
Адреса серверов — из блоков AS112: они общедоступны, а учебные (203.0.113.0/24) для ядра и серверов служебные.
Служебный адрес первым пакетом сервер Xray встречает так: глушит весь сеанс. Поэтому у ретранслятора свой сеанс —
его видно по порту, с которого сервер пришёл к ретранслятору.
Последние проверки — «IPv6, которого у сервера нет». IPv6 может не быть и на этой машине, поэтому его место занимает
сеть IPv4 (LIKE_IPV6): она подставляется в правило приложения вместо 2000::/3, а сервер в неё не ходит.
STACK=gvisor (так работает Kill Switch) | mixed; без него — как в конфигурации.
XRAY=<программа Xray-core>: сервером будет он, как у большинства подписок."""
import fcntl, json, os, socket, struct, subprocess, sys, tempfile, threading, time

VPN, PHONE = "192.0.2.1", "10.99.0.2"
RELAY, RELAY2, OTHER = ("192.31.196.10", 443), ("192.175.48.20", 50000), ("192.175.48.20", 443)
PRIVATE, RUSSIAN, SHARED = ("10.1.2.3", 443), ("77.88.55.88", 3478), ("100.64.1.1", 3478)
STUN, STUN53 = (RELAY[0], 3478), (RELAY[0], 53)
MEDIA = [RELAY, RELAY2, OTHER, PRIVATE, RUSSIAN, SHARED, STUN, STUN53]
LIKE_IPV6 = "198.51.100.0/24"
UUID, XRAY = "11111111-2222-3333-4444-555555555555", os.environ.get("XRAY")

def address(value): return struct.pack("HH4s8x", socket.AF_INET, 0, socket.inet_aton(value))
def control(): return socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
def up(name, ip=None, mask=None):
    link = control()
    request = lambda payload: struct.pack("16s", name.encode()) + payload.ljust(24, b"\0")
    if ip:
        fcntl.ioctl(link, 0x8916, request(address(ip)))
        fcntl.ioctl(link, 0x891C, request(address(mask)))
    flags = struct.unpack("H", fcntl.ioctl(link, 0x8913, request(b""))[16:18])[0]
    fcntl.ioctl(link, 0x8914, request(struct.pack("H", flags | 1)))

def wire(name, ip, gateway, link):
    """TUN, который отдаёт свои пакеты в другое сетевое пространство через сокет, и маршрут по умолчанию через него."""
    fd = os.open("/dev/net/tun", os.O_RDWR)
    fcntl.ioctl(fd, 0x400454CA, struct.pack("16sH22x", name.encode(), 0x0001 | 0x1000))
    up("lo"); up(name, ip, "255.255.255.0")
    fcntl.ioctl(control(), 0x890B, struct.pack("L16s16s16sH", 0, address("0.0.0.0"), address(gateway), address("0.0.0.0"), 3).ljust(128, b"\0"))
    def out():
        while True: link.send(os.read(fd, 4096))
    def back():
        while True:
            packet = link.recv(4096)
            try: os.write(fd, packet)
            except OSError: pass
    for work in (out, back): threading.Thread(target=work, daemon=True).start()

def internet(core, work, link):
    wire("wire1", "10.99.0.1", PHONE, link)
    for index, ip in enumerate([VPN] + sorted({ip for ip, _ in MEDIA})): up(f"lo:{index + 1}", ip, "255.255.255.255")
    def media(at):
        server = control(); server.bind(at)
        while True:
            data, who = server.recvfrom(4096)
            server.sendto(f"{who[0]}|{who[1]}|".encode() + data[:1000], who)
    for at in MEDIA: threading.Thread(target=media, args=(at,), daemon=True).start()
    path = os.path.join(work, "server.json")
    ours = {"log": {"level": "info"}, "inbounds": [{"type": "vless", "listen": VPN, "listen_port": 30001, "users": [{"uuid": UUID}]}],
            "outbounds": [{"type": "direct", "tag": "direct"}], "route": {"rules": [{"ip_cidr": [LIKE_IPV6], "action": "reject"}]}}
    xray = {"log": {"loglevel": "info"}, "inbounds": [{"protocol": "vless", "listen": VPN, "port": 30001, "settings": {"clients": [{"id": UUID}], "decryption": "none"}}],
            "outbounds": [{"protocol": "freedom"}]}
    json.dump(xray if XRAY else ours, open(path, "w"))
    subprocess.Popen([XRAY, "run", "-c", path] if XRAY else [core, "run", "-c", path, "-D", work], stdout=open(path + ".log", "w"), stderr=subprocess.STDOUT)
    print("готов", flush=True); time.sleep(120)

def stun(): return struct.pack("!HHI12s", 1, 0, 0x2112A442, os.urandom(12))
def voice(size=160): return struct.pack("!BBHII", 0x80, 111, 7, 960, 1) + os.urandom(size)
def dtls(): return bytes([22, 254, 253, 0, 0, 0, 0, 0, 0, 0, 0, 0, 60, 1]) + os.urandom(59)

def connect(to):
    """Что видит программа, которая пошла на адрес, до которого сервер не достаёт."""
    link = socket.socket(); link.settimeout(3)
    try: link.connect(to)
    except ConnectionRefusedError: return "отказ сразу"
    except OSError as error: return f"нет соединения: {error}"
    try:
        link.sendall(bytes([22, 3, 1, 0, 80, 1, 0, 0, 76]) + os.urandom(76))
        return "принято и оборвано" if not link.recv(100) else "ответ"
    except OSError: return "принято и оборвано"
def send(to):
    link = control(); link.connect(to); link.settimeout(1.5)
    try:
        link.send(stun()); return "ответ" if link.recv(4096) else "пусто"
    except ConnectionRefusedError: return "отказ сразу"
    except OSError: return "тишина"
def addresses6(name, server=("172.19.0.2", 53)):
    """Ответ DNS туннеля на вопрос об адресе IPv6: код и число записей."""
    link = control(); link.settimeout(2)
    link.sendto(struct.pack("!6H", 7, 0x0100, 1, 0, 0, 0) + b"".join(bytes([len(part)]) + part.encode() for part in name.split(".")) + b"\0" + struct.pack("!2H", 28, 1), server)
    try: _, flags, _, count, _, _ = struct.unpack("!6H", link.recv(512)[:12])
    except OSError: return "нет ответа"
    return f"код {flags & 15}, адресов {count}"

class Call:
    def __init__(self): self.socket, self.port = control(), None
    def ask(self, to, data=None, tries=3):
        """Какой дорогой пришёл ответ: «VPN», «мимо» или «нет ответа»."""
        for _ in range(tries):
            self.socket.sendto(data or stun(), to)
            self.socket.settimeout(0.5)
            try:
                while True:
                    answer, who = self.socket.recvfrom(4096)
                    if who == to:
                        came, port, _ = answer.split(b"|", 2)
                        self.port = int(port)
                        return "мимо" if came == PHONE.encode() else "VPN"
            except OSError: pass
        return "нет ответа"

def main(core, fixture):
    work = tempfile.mkdtemp(prefix="e2e-calls-")
    here, there = socket.socketpair(socket.AF_UNIX, socket.SOCK_DGRAM)
    net = subprocess.Popen(["unshare", "-n", sys.executable, "-I", os.path.abspath(__file__), core, work, "--internet", str(there.fileno())],
                           pass_fds=[there.fileno()], stdout=subprocess.PIPE, text=True)
    wire("wire0", PHONE, "10.99.0.1", here); net.stdout.readline()
    config = json.load(open(fixture))
    config["log"] = {"level": "debug", "timestamp": True}
    tun = config["inbounds"][0]
    tun["address"] = [value for value in tun["address"] if ":" not in value]
    tun["stack"] = os.environ.get("STACK", tun["stack"])
    # Правила владельца из образца — для e2e-rules.py; здесь остаются свои правила приложения.
    ours = lambda rule: not any(mark in str(rule) for mark in ("rule.example", "gone.example", "203.0.113."))
    config["route"]["rules"] = list(filter(ours, config["route"]["rules"]))
    config["dns"]["rules"] = list(filter(ours, config["dns"].get("rules", [])))
    config = json.loads(json.dumps(config).replace("2000::/3", LIKE_IPV6))
    for outbound in config["outbounds"]:
        if outbound["type"] == "vless": outbound.update(server=VPN, server_port=30001)
    path, log = os.path.join(work, "client.json"), os.path.join(work, "client.log")
    json.dump(config, open(path, "w"))
    client = subprocess.Popen([core, "run", "-c", path, "-D", work], stdout=open(log, "w"), stderr=subprocess.STDOUT)
    time.sleep(2.5)
    if client.poll() is not None: sys.exit("ядро не запустилось: " + open(log).read()[-900:])

    wrong = 0
    def check(what, got, want):
        nonlocal wrong
        wrong += got != want
        print(f"{'✓' if got == want else '✗'} {what:<78} {got}" + ("" if got == want else f", нужно {want}"), flush=True)
    for what, to, data in [("STUN на 3478", STUN, stun()), ("STUN на 443", RELAY, stun()), ("STUN на 53", STUN53, stun()),
                           ("DTLS сразу на 443", RELAY, dtls()), ("голос сразу на 443", RELAY, voice()), ("голос сразу на 50000", RELAY2, voice())]:
        check(what, Call().ask(to, data), "VPN")
    for what, first in [("частного адреса", PRIVATE), ("российского адреса", RUSSIAN)]:
        call = Call()
        check(f"звонок начат с {what}", call.ask(first), "мимо")
        check("   тот же сокет: ретранслятор на 443", call.ask(RELAY), "VPN")
        check("   тот же сокет: другой ретранслятор", call.ask(RELAY2), "VPN")
        check("   тот же сокет: снова первый адрес", call.ask(first), "мимо")
    call = Call()
    check("звонок начат со служебного адреса (100.64.x.x)", call.ask(SHARED), "нет ответа" if XRAY else "VPN")
    taken = call.port
    check("   тот же сокет: ретранслятор", call.ask(STUN), "VPN")
    check("   у ретранслятора свой сеанс", "да" if call.port != taken else "нет", "да")
    call = Call()
    check("звонок начат с ретранслятора", call.ask(RELAY), "VPN")
    check("   тот же сокет: российский адрес (путь первого пакета)", call.ask(RUSSIAN), "VPN")
    call = Call(); call.socket.sendto(stun(), PRIVATE); call.ask(RELAY); returned = [0]
    def read():
        call.socket.settimeout(1)
        try:
            while True: returned[0] += not call.socket.recvfrom(4096)[0].startswith(PHONE.encode() + b"|")
        except OSError: pass
    reader = threading.Thread(target=read); reader.start()
    for index in range(200): call.socket.sendto(voice(90 + index % 900), RELAY); time.sleep(0.02)
    reader.join()
    check("разговор 4 с после частного адреса: пакетов вернулось через VPN", returned[0], 200)
    check("«IPv6», до которого сервер не достаёт: TCP", connect(("198.51.100.7", 443)), "отказ сразу")
    check("   UDP", send(("198.51.100.7", 443)), "отказ сразу")
    check("   адрес IPv6 у имени", addresses6("claude.example"), "код 0, адресов 0")
    client.terminate(); net.terminate()
    print("журнал ядра:", log)
    sys.exit(wrong and 1)

if "--internet" in sys.argv: internet(sys.argv[1], sys.argv[2], socket.socket(fileno=int(sys.argv[4])))
else: main(sys.argv[1], sys.argv[2])
