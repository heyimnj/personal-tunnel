#!/usr/bin/env python3
"""Отвечает ли сервер звонков: STUN по UDP и простое соединение TCP. Запуск: stun-probe.py адрес:порт [ещё…]

У контейнера сессии нет исходящего UDP, у машин CI есть (`lab.yml`, film=stun, base=«адрес:порт …»). Два запроса: обычный
STUN и такой, каким звонок ищет путь к серверу (ICE, с чужим именем): на обычный отвечает сервер STUN/TURN, на второй сервер
конференций, который знает имя, — а многие на незнакомое имя молчат, поэтому тишина сама по себе ещё не отказ.
"""
import hashlib
import hmac
import os
import re
import socket
import ssl
import struct
import subprocess
import sys
import time
import zlib

COOKIE = 0x2112A442


def attribute(kind, value):
    return struct.pack("!HH", kind, len(value)) + value + b"\0" * (-len(value) % 4)


def binding(ice):
    transaction, body = os.urandom(12), b""
    if ice:
        body += attribute(0x0006, b"aaaaaaaa:bbbbbbbb") + attribute(0x0024, struct.pack("!I", 1853824767)) + attribute(0x802A, os.urandom(8))
        head = struct.pack("!HHI", 1, len(body) + 24, COOKIE) + transaction
        body += attribute(0x0008, hmac.new(b"password", head + body, hashlib.sha1).digest())
        head = struct.pack("!HHI", 1, len(body) + 8, COOKIE) + transaction
        body += attribute(0x8028, struct.pack("!I", zlib.crc32(head + body) ^ 0x5354554E))
    return struct.pack("!HHI", 1, len(body), COOKIE) + transaction + body, transaction


def udp(address, ice):
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client:
        client.settimeout(1.5)
        for turn in range(4):
            packet, transaction = binding(ice)
            started = time.time()
            client.sendto(packet, address)
            try:
                data, source = client.recvfrom(2048)
            except OSError as error:
                last = type(error).__name__
                continue
            kind = struct.unpack("!H", data[:2])[0]
            return f"ответ 0x{kind:04x}, {len(data)} байт за {(time.time() - started) * 1000:.0f} мс" + ("" if source == address else " с другого адреса") + \
                ("" if data[8:20] == transaction else ", не наш")
        return f"тишина ({last}, 4 попытки)"


def tcp(address):
    started = time.time()
    try:
        with socket.create_connection(address, timeout=5):
            return f"открыт, {(time.time() - started) * 1000:.0f} мс"
    except OSError as error:
        return f"{type(error).__name__} через {time.time() - started:.1f} с"


def stun_tcp(address):
    """STUN по TCP: как есть (TURN) и с длиной впереди (ICE по TCP, RFC 4571)."""
    said = []
    for name, framed in (("как есть", False), ("ICE", True)):
        packet, transaction = binding(framed)
        try:
            with socket.create_connection(address, timeout=5) as client:
                client.settimeout(3)
                client.sendall((struct.pack("!H", len(packet)) if framed else b"") + packet)
                data = client.recv(2048)
                said.append(f"{name}: " + (f"{len(data)} байт, {'STUN' if transaction in data else data[:24].hex()}" if data else "закрыл"))
        except OSError as error:
            said.append(f"{name}: {type(error).__name__}")
    return "; ".join(said)


def tls(address):
    """Чей сертификат на этом порту. Имя не проверяется: спрашиваем по адресу."""
    context = ssl.create_default_context()
    context.check_hostname = False
    context.verify_mode = ssl.CERT_NONE
    started = time.time()
    try:
        with socket.create_connection(address, timeout=5) as client, context.wrap_socket(client) as secure:
            took = (time.time() - started) * 1000
            text = subprocess.run(["openssl", "x509", "-inform", "DER", "-noout", "-subject", "-issuer", "-ext", "subjectAltName"],
                                  input=secure.getpeercert(True), capture_output=True).stdout.decode(errors="replace")
            return f"{secure.version()} за {took:.0f} мс; " + re.sub(r"\s+", " ", text)[:600]
    except OSError as error:
        return f"{type(error).__name__}: {error}"


for place in sys.argv[1:]:
    host, port = place.rsplit(":", 1)
    address = (socket.gethostbyname(host), int(port))
    print(f"{place}: STUN — {udp(address, False)}; ICE — {udp(address, True)}")
    for other in dict.fromkeys((address[1], 443)):
        state = tcp((address[0], other))
        print(f"{host}:{other}: TCP — {state}")
        if state.startswith("открыт"):
            print(f"{host}:{other}: TLS — {tls((address[0], other))}")
            print(f"{host}:{other}: STUN по TCP — {stun_tcp((address[0], other))}")
