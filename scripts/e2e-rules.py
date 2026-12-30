#!/usr/bin/env python3
"""Живой трафик через «Правила» (4.1): TUN закреплённого ядра с конфигурацией приложения (образец
e2e-local-rules) и два локальных сервера VLESS, каждый отвечает от своего имени. Проверяет, что сайты
правила и их имена идут через сервер правила, остальные — через сервер подключения, а при отказе или
пропаже сервера правила его сайты не уходят на другой; заблокированные правилом получают отказ сразу. Ещё — «Без QUIC через VPN»: отказ сразу, кроме
серверов Apple, через которые ходит Siri (нужен модуль Python cryptography; без него пропускается).

Нужен root (TUN в отдельном сетевом пространстве):
  bash scripts/build-check-core.sh
  swift run --package-path Packages/TunnelCore tunnelcore-fixtures build/fixtures "$PWD/PacketTunnel/Rules"
  unshare -n python3 scripts/e2e-rules.py build/sing-box-check build/fixtures/e2e-local-rules.json
Так же проверяется e2e-local-rules-closed.json: сервер одного из правил отвергло ядро, и расширение запускает
остальное без него (5.0 beta 5).
"""
import fcntl
import http.server
import json
import os
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time

CORE, FIXTURE = (os.path.abspath(path) for path in sys.argv[1:3])
WORK = tempfile.mkdtemp(prefix="e2e-rules-")
UUID = "11111111-2222-3333-4444-555555555555"
SERVERS = (1, 2)  # 1 — сервер подключения, 2 — сервер правила


# --- Сеть ---------------------------------------------------------------------------------------

def address(value):
    return struct.pack("HH4s8x", socket.AF_INET, 0, socket.inet_aton(value))


def bring_up(name, ip=None, mask=None):
    control = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    request = lambda payload: struct.pack("16s", name.encode()) + payload.ljust(24, b"\0")
    if ip:
        fcntl.ioctl(control, 0x8916, request(address(ip)))  # SIOCSIFADDR
        fcntl.ioctl(control, 0x891C, request(address(mask)))  # SIOCSIFNETMASK
    flags = struct.unpack("H", fcntl.ioctl(control, 0x8913, request(b""))[16:18])[0]
    fcntl.ioctl(control, 0x8914, request(struct.pack("H", flags | 1)))  # IFF_UP


def physical_network():
    """Вместо Wi-Fi: интерфейс с маршрутом по умолчанию, который никуда не ведёт."""
    wire = os.open("/dev/net/tun", os.O_RDWR)
    fcntl.ioctl(wire, 0x400454CA, struct.pack("16sH22x", b"wire0", 0x0002 | 0x1000))  # TAP
    bring_up("lo")
    bring_up("wire0", "10.99.0.2", "255.255.255.0")
    route = struct.pack("L16s16s16sH", 0, address("0.0.0.0"), address("10.99.0.1"), address("0.0.0.0"), 3)
    fcntl.ioctl(socket.socket(socket.AF_INET, socket.SOCK_DGRAM), 0x890B, route.ljust(128, b"\0"))  # SIOCADDRT
    return wire


# --- То, что стоит за каждым сервером: свой DNS и свой сайт ----------------------------------------

asked = {which: [] for which in SERVERS}


def answer_dns(connection, which):
    with connection:
        stream = connection.makefile("rb")
        while head := stream.read(2):
            packet = stream.read(struct.unpack("!H", head)[0])
            labels, at = [], 12
            while packet[at]:
                labels.append(packet[at + 1:at + 1 + packet[at]].decode())
                at += packet[at] + 1
            asked[which].append(".".join(labels))
            is_a = packet[at + 1:at + 3] == b"\0\1"
            body = packet[:2] + struct.pack("!HHHHH", 0x8180, 1, int(is_a), 0, 0) + packet[12:at + 5]
            if is_a:
                body += b"\xc0\x0c" + struct.pack("!HHIH", 1, 1, 60, 4) + socket.inet_aton(f"198.51.100.{which}")
            connection.sendall(struct.pack("!H", len(body)) + body)


def serve_dns(which):
    listener = socket.create_server(("127.0.0.1", 5300 + which))
    while True:
        threading.Thread(target=answer_dns, args=(listener.accept()[0], which), daemon=True).start()


class Site(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = f"server{self.server.which}".encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass

    def handle(self):
        try:
            super().handle()
        except ConnectionError:
            pass  # сервер остановлен посреди ответа (e2e-auto.py)


def serve_quic(which):
    """Вместо сервера QUIC: на любой пакет отвечает своим именем."""
    door = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    door.bind(("127.0.0.1", 4430 + which))
    while True:
        door.sendto(f"server{which}".encode(), door.recvfrom(2048)[1])


# --- Ядро ---------------------------------------------------------------------------------------

def run(name, config):
    path = os.path.join(WORK, name + ".json")
    with open(path, "w") as file:
        json.dump(config, file)
    with open(os.path.join(WORK, name + ".log"), "w") as log:
        return subprocess.Popen([CORE, "run", "-c", path, "-D", WORK], stdout=log, stderr=subprocess.STDOUT)


def server(which):
    def to(port, local):
        return {"port": port, "action": "route", "outbound": "direct", "override_address": "127.0.0.1", "override_port": local}
    return run(f"server{which}", {
        "log": {"level": "error"},
        "inbounds": [{"type": "vless", "listen": "127.0.0.1", "listen_port": 30000 + which, "users": [{"uuid": UUID}]}],
        "outbounds": [{"type": "direct", "tag": "direct"}],
        "route": {"rules": [to(53, 5300 + which), to(80, 8080 + which), to(443, 4430 + which)]},
    })


# --- Приложение на устройстве ----------------------------------------------------------------------

def resolve(name, timeout=4):
    query = struct.pack("!HHHHHH", 7, 0x0100, 1, 0, 0, 0)
    query += b"".join(bytes([len(label)]) + label.encode() for label in name.split(".")) + b"\0\0\1\0\1"
    client = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    client.settimeout(timeout)
    client.sendto(query, ("8.8.4.4", 53))
    try:
        reply = client.recv(2048)
    except OSError as error:
        return type(error).__name__
    return socket.inet_ntoa(reply[-4:]) if reply[6:8] != b"\0\0" else f"пусто, код {reply[3] & 15}"


def get(ip, host, timeout=4):
    started = time.time()
    try:
        with socket.create_connection((ip, 80), timeout=timeout) as client:
            client.sendall(f"GET / HTTP/1.1\r\nHost: {host}\r\nConnection: close\r\n\r\n".encode())
            data = b""
            while part := client.recv(4096):
                data += part
        return data.split(b"\r\n\r\n")[-1].decode() or "закрыто без ответа"
    except OSError as error:
        return f"{type(error).__name__} через {time.time() - started:.1f} с"


def greeting(name, packets):
    """Первые пакеты QUIC v1 (RFC 9001) с приветствием TLS для name. packets = 2 — как у iOS 26 и новее: из-за
    постквантового ключа приветствие не помещается в один пакет."""
    from cryptography.hazmat.primitives import hashes, hmac
    from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM

    def digest(key, data):
        made = hmac.HMAC(key, hashes.SHA256())
        made.update(data)
        return made.finalize()

    def expand(secret, label, length):
        label = b"tls13 " + label
        return digest(secret, struct.pack("!HB", length, len(label)) + label + b"\0\1")[:length]

    def extension(kind, body):
        return struct.pack("!HH", kind, len(body)) + body

    def share(group, size):
        return struct.pack("!HH", group, size) + os.urandom(size)

    host = name.encode()
    shares = (share(0x11EC, 1216) if packets > 1 else b"") + share(0x001D, 32)
    extensions = b"".join((
        extension(0, struct.pack("!HBH", len(host) + 3, 0, len(host)) + host),
        extension(16, b"\0\3\2h3"),
        extension(43, b"\2\3\4"),
        extension(10, b"\0\2\0\x1d"),
        extension(13, b"\0\2\4\3"),
        extension(51, struct.pack("!H", len(shares)) + shares),
        extension(57, b""),
    ))
    body = b"\3\3" + os.urandom(32) + b"\0" + b"\0\2\x13\1" + b"\1\0" + struct.pack("!H", len(extensions)) + extensions
    hello = b"\1" + struct.pack("!I", len(body))[1:] + body

    connection = os.urandom(8)
    secret = expand(digest(bytes.fromhex("38762cf7f55934b34d179ae6a4c80cadccbb7f0a"), connection), b"client in", 32)
    key, iv, mask_key = expand(secret, b"quic key", 16), expand(secret, b"quic iv", 12), expand(secret, b"quic hp", 16)
    size = -(-len(hello) // packets)
    made = []
    for number in range(packets):
        part = hello[number * size:(number + 1) * size]
        frame = b"\6" + struct.pack("!HH", 0x4000 | number * size, 0x4000 | len(part)) + part
        frame = frame.ljust(1200 - 45, b"\0")
        head = b"\xc3\0\0\0\1" + bytes([len(connection)]) + connection + b"\0\0" + struct.pack("!HI", 0x4000 | 4 + len(frame) + 16, number)
        nonce = (int.from_bytes(iv, "big") ^ number).to_bytes(12, "big")
        sealed = AESGCM(key).encrypt(nonce, frame, head)
        mask = Cipher(algorithms.AES(mask_key), modes.ECB()).encryptor().update(sealed[:16])
        first = bytes([head[0] ^ mask[0] & 0x0F])
        made.append(first + head[1:-4] + bytes(a ^ b for a, b in zip(head[-4:], mask[1:5])) + sealed)
    return made


def quic(ip, name, packets=1, timeout=3):
    started = time.time()
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client:
        client.settimeout(timeout)
        client.connect((ip, 443))
        try:
            for packet in greeting(name, packets):
                client.send(packet)
                time.sleep(0.05)
            return client.recv(2048).decode()
        except ConnectionRefusedError:
            return "отказ сразу" if time.time() - started < 1 else "отказ поздно"
        except OSError as error:
            return f"{type(error).__name__} через {time.time() - started:.1f} с"


failed = []


def expect(what, got, wanted):
    good = wanted(got) if callable(wanted) else got == wanted
    print("ok " if good else "BAD", f"{what} → {got}")
    if not good:
        failed.append(what)


def main():
    wire = physical_network()
    for which in SERVERS:
        threading.Thread(target=serve_dns, args=(which,), daemon=True).start()
        threading.Thread(target=serve_quic, args=(which,), daemon=True).start()
        site = http.server.ThreadingHTTPServer(("127.0.0.1", 8080 + which), Site)
        site.which = which
        threading.Thread(target=site.serve_forever, daemon=True).start()
    with open(FIXTURE) as file:
        config = json.load(file)
    # В контейнере нет IPv6.
    tun = config["inbounds"][0]
    tun["address"] = [value for value in tun["address"] if ":" not in value]
    servers = {which: server(which) for which in SERVERS}
    time.sleep(1)
    client = run("client", config)
    time.sleep(3)
    if client.poll() is not None:
        sys.exit("ядро не запустилось: " + open(os.path.join(WORK, "client.log")).read()[-400:])
    elsewhere = lambda text: "server" not in text
    refused_at_once = lambda text: "server" not in text and not text.startswith("Timeout") and (" через " not in text or float(text.split()[2]) < 1)
    blocks = any("shut.example" in rule.get("domain_suffix", []) for rule in config["route"]["rules"])
    try:
        for name, which in (("site.example", 1), ("rule.example", 2), ("www.rule.example", 2), ("own.rule.example", 1)):
            ip = resolve(name)
            expect(f"{name}: адрес", ip, f"198.51.100.{which}")
            expect(f"{name}: сайт", get(ip, name), f"server{which}")
        expect("203.0.113.9 по адресу", get("203.0.113.9", "203.0.113.9"), "server2")
        if blocks:
            for name in ("shut.example", "www.shut.example"):
                expect(f"{name}, заблокирован правилом: имя", resolve(name), "0.0.0.0")
                expect(f"{name}, заблокирован правилом: сайт", get("198.51.100.1", name), refused_at_once)
            ip = resolve("open.shut.example")
            expect("open.shut.example, правило точнее: адрес", ip, "198.51.100.1")
            expect("open.shut.example, правило точнее: сайт", get(ip, "open.shut.example"), "server1")
            expect("notshut.example, правило не о нём: сайт", get(resolve("notshut.example"), "notshut.example"), "server1")
            expect("203.0.113.66, заблокирован по адресу", get("203.0.113.66", "203.0.113.66"), refused_at_once)
            expect("заблокированные имена никому не переданы", [name for which in SERVERS for name in asked[which] if name in ("shut.example", "www.shut.example")], [])
        expect("gone.example, сервера правила нет: имя", resolve("gone.example"), "0.0.0.0")
        expect("gone.example, сервера правила нет: сайт", get("198.51.100.1", "gone.example"), elsewhere)
        expect("имена правил у сервера подключения не спрошены", [name for name in asked[1] if name in ("rule.example", "www.rule.example", "gone.example")], [])
        expect("чужой шифрованный DNS", resolve("doh.dns.apple.com"), "0.0.0.0")
        for name in ("mask.icloud.com", "mask-h2.icloud.com"):
            expect(f"{name}: адреса нет, как просит Apple", resolve(name), "пусто, код 0")
        try:
            import cryptography  # noqa: F401
        except ImportError:
            print("—   QUIC не проверен: нет модуля cryptography")
        else:
            for packets in (1, 2):
                kind = f"QUIC, приветствие в {packets} пак."
                expect(f"{kind}: сайт", quic("198.51.100.1", "site.example", packets), "отказ сразу")
                expect(f"{kind}: сайт правила", quic("198.51.100.2", "rule.example", packets), "отказ сразу")
                expect(f"{kind}: сервер Apple для Siri", quic("198.51.100.1", "apple-relay.cloudflare.com", packets), "server1")
                expect(f"{kind}: он же по адресу из правила", quic("203.0.113.9", "apple-relay.fastly-edge.com", packets), "server2")
                expect(f"{kind}: похожее имя", quic("198.51.100.1", "apple-relay.cloudflare.com.site.example", packets), "отказ сразу")
        servers[2].terminate()
        servers[2].wait()
        expect("сервер правила упал: другой сайт", get(resolve("fresh.example"), "fresh.example"), "server1")
        expect("сервер правила упал: сайт правила", get("198.51.100.2", "rule.example"), elsewhere)
        expect("сервер правила упал: имя из правила", resolve("late.rule.example", timeout=8), lambda text: not text[:1].isdigit())
        servers[2] = server(2)
        time.sleep(1)
        expect("сервер правила вернулся: сайт", get("198.51.100.2", "rule.example"), "server2")
        expect("сервер правила вернулся: имя", resolve("again.rule.example"), "198.51.100.2")
    finally:
        client.terminate()
        client.wait()
        for process in servers.values():
            process.terminate()
        os.close(wire)
    print("не сошлось: " + ", ".join(failed) if failed else f"всё верно; журналы ядер — {WORK}")
    sys.exit(bool(failed))


if __name__ == "__main__":
    main()
