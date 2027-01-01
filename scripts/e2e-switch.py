#!/usr/bin/env python3
"""Смена «Режима трафика» при включённом VPN (5.0 beta 9): закреплённое ядро начинает с «Всё напрямую» и
перезапускается на месте, в том же процессе, с «По правилам» — как в расширении. Соединения, открытые напрямую, не
должны пережить возврат: TCP обрывается, а пакетам старого соединения QUIC отказывают сразу (патч 0017), и приложение
открывает новое, уже по правилам. Иначе пакеты идут через VPN, но сайт помнит адрес, с которого соединение началось,
то есть настоящий. Звонки и всё, что QUIC не было, это не трогает.

Нужен root (TUN в отдельном сетевом пространстве) и модуль Python cryptography:
  swift run --package-path Packages/TunnelCore tunnelcore-fixtures build/fixtures "$PWD/PacketTunnel/Rules"
  unshare -n python3 scripts/e2e-switch.py build/sing-box-check build/fixtures/e2e-local-mode-direct.json build/fixtures/e2e-local-rules.json
"""
import http.server
import importlib.util
import json
import os
import signal
import socket
import struct
import sys
import threading
import time

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("e2e_rules", os.path.join(os.path.dirname(os.path.abspath(__file__)), "e2e-rules.py"))
net = importlib.util.module_from_spec(spec)
spec.loader.exec_module(net)
expect = net.expect

SITE, OTHER = "198.51.100.77", "198.51.100.78"  # со вторым соединений QUIC не было
NAME = "whatismyip.example"
REFUSED = "отказ сразу"

# --- Сайт за Wi-Fi: отвечает тому, кто пришёл мимо серверов -----------------------------------------

came = []  # что пришло к сайту напрямую


def checksum(data):
    data += b"\0" * (len(data) % 2)
    total = sum(struct.unpack(f"!{len(data) // 2}H", data))
    while total >> 16:
        total = (total & 0xFFFF) + (total >> 16)
    return ~total & 0xFFFF


def internet(wire):
    me = b"\2\0\0\0\0\1"
    while True:
        try:
            frame = os.read(wire, 4096)
        except OSError:
            return
        kind, home = frame[12:14], frame[6:12]
        if kind == b"\x08\x06" and frame[20:22] == b"\0\1":
            os.write(wire, home + me + kind + frame[14:20] + b"\0\2" + me + frame[38:42] + frame[22:32])
            continue
        if kind != b"\x08\0" or frame[23] not in (6, 17) or socket.inet_ntoa(frame[30:34]) not in (SITE, OTHER):
            continue
        phone, site, at = frame[26:30], frame[30:34], 14 + (frame[14] & 15) * 4
        port, to = struct.unpack("!HH", frame[at:at + 4])

        def reply(protocol, body):
            """body — без контрольной суммы; у TCP она обязательна, место — байты 16–17."""
            if protocol == 6:
                body = body[:16] + struct.pack("!H", checksum(site + phone + struct.pack("!BBH", 0, 6, len(body)) + body)) + body[18:]
            head = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(body), 0, 0, 64, protocol, 0, site, phone)
            os.write(wire, home + me + b"\x08\0" + head[:10] + struct.pack("!H", checksum(head)) + head[12:] + body)

        if frame[23] == 17:
            came.append("QUIC")
            reply(17, struct.pack("!HHHH", to, port, 8 + 6, 0) + b"direct")
            continue
        number, answer, offset, flags = struct.unpack("!IIBB", frame[at + 4:at + 14])
        data = frame[at + (offset >> 4) * 4:14 + struct.unpack("!H", frame[16:18])[0]]
        segment = lambda own, seen, flags, text=b"": struct.pack("!HHIIBBHHH", to, port, own, seen & 0xFFFFFFFF, 0x50, flags, 65535, 0, 0) + text
        if flags & 2:
            reply(6, segment(1000, number + 1, 0x12))
        elif data:
            came.append("TCP")
            reply(6, segment(answer, number + len(data), 0x18, b"direct"))


# --- Приложение: соединения, которые оно держит ------------------------------------------------------

going_on = lambda: b"\x5a" + os.urandom(60)  # пакет уже открытого соединения QUIC: по нему не видно ни сайта, ни QUIC
stun = lambda: b"\0\1\0\0\x21\x12\xa4\x42" + os.urandom(12)  # первый пакет звонка


def web(ip=SITE):
    client = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    client.settimeout(2)
    client.connect((ip, 443))
    return client


def say(client, *packets):
    started = time.time()
    try:
        for packet in packets:
            client.send(packet)
            time.sleep(0.05)
        return client.recv(2048).decode()
    except ConnectionRefusedError:
        return REFUSED if time.time() - started < 1 else "отказ поздно"
    except OSError as error:
        return type(error).__name__


def main():
    wire = net.physical_network()
    threading.Thread(target=internet, args=(wire,), daemon=True).start()
    for which in net.SERVERS:
        threading.Thread(target=net.serve_dns, args=(which,), daemon=True).start()
        threading.Thread(target=net.serve_quic, args=(which,), daemon=True).start()
        site = http.server.ThreadingHTTPServer(("127.0.0.1", 8080 + which), net.Site)
        site.which = which
        threading.Thread(target=site.serve_forever, daemon=True).start()
    configs = []
    for path in (net.FIXTURE, sys.argv[3]):
        with open(path) as file:
            configs.append(json.load(file))
        tun = configs[-1]["inbounds"][0]
        tun["address"] = [value for value in tun["address"] if ":" not in value]  # в контейнере нет IPv6
        tun["stack"] = os.environ.get("STACK", "gvisor")  # как с Kill Switch; без него — mixed
    servers = [net.server(which) for which in net.SERVERS]
    time.sleep(1)
    client = net.run("client", configs[0])
    time.sleep(3)
    if client.poll() is not None:
        sys.exit("ядро не запустилось: " + open(os.path.join(net.WORK, "client.log")).read()[-400:])
    request = f"GET / HTTP/1.1\r\nHost: {NAME}\r\n\r\n".encode()
    try:
        page, call = web(), web()
        expect("«Всё напрямую»: новое соединение QUIC", say(page, *net.greeting(NAME, 1)), "direct")
        expect("оно же дальше", say(page, going_on()), "direct")
        expect("звонок", say(call, stun()), "direct")
        line = socket.create_connection((SITE, 80), timeout=2)
        expect("TCP", say(line, request), "direct")

        with open(os.path.join(net.WORK, "client.json"), "w") as file:
            json.dump(configs[1], file)
        client.send_signal(signal.SIGHUP)
        time.sleep(3)
        came.clear()
        expect("«По правилам»: старое соединение QUIC", say(page, going_on()), REFUSED)
        expect("оно же ещё раз", say(page, going_on()), REFUSED)
        expect("оно же, перенесённое приложением на другой сокет", say(web(), going_on()), REFUSED)
        expect("новое соединение QUIC — отказ по «Без QUIC через VPN»", say(web(), *net.greeting(NAME, 1)), REFUSED)
        expect("старое соединение TCP", say(line, request), "ConnectionResetError")
        expect("новое соединение TCP", net.get(SITE, NAME), "server1")
        expect("звонок продолжается через VPN", say(call, stun()), "server1")
        expect("похожий пакет к сайту, с которым QUIC не было", say(web(OTHER), going_on()), "server1")
        expect("напрямую к сайту не ушло ничего", came, [])
    finally:
        client.terminate()
        client.wait()
        for process in servers:
            process.terminate()
        os.close(wire)
    print("не сошлось: " + ", ".join(net.failed) if net.failed else f"всё верно; журналы ядер — {net.WORK}")
    sys.exit(bool(net.failed))


if __name__ == "__main__":
    main()
