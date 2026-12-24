#!/usr/bin/env python3
"""Живой трафик через «Правила» (4.1): TUN закреплённого ядра с конфигурацией приложения (образец
e2e-local-rules) и два локальных сервера VLESS, каждый отвечает от своего имени. Проверяет, что сайты
правила и их имена идут через сервер правила, остальные — через сервер подключения, а при отказе или
пропаже сервера правила его сайты не уходят на другой.

Нужен root (TUN в отдельном сетевом пространстве):
  bash scripts/build-check-core.sh
  swift run --package-path Packages/TunnelCore tunnelcore-fixtures build/fixtures "$PWD/PacketTunnel/Rules"
  unshare -n python3 scripts/e2e-rules.py build/sing-box-check build/fixtures/e2e-local-rules.json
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
        "route": {"rules": [to(53, 5300 + which), to(80, 8080 + which)]},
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
    try:
        for name, which in (("site.example", 1), ("rule.example", 2), ("www.rule.example", 2), ("own.rule.example", 1)):
            ip = resolve(name)
            expect(f"{name}: адрес", ip, f"198.51.100.{which}")
            expect(f"{name}: сайт", get(ip, name), f"server{which}")
        expect("203.0.113.9 по адресу", get("203.0.113.9", "203.0.113.9"), "server2")
        expect("gone.example, сервера правила нет", get("198.51.100.1", "gone.example"), elsewhere)
        expect("имена правила у сервера подключения не спрошены", [name for name in asked[1] if name in ("rule.example", "www.rule.example")], [])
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


main()
