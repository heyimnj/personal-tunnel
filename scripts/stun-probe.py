#!/usr/bin/env python3
"""Отвечает ли сервер звонков: STUN по UDP и простое соединение TCP. Запуск: stun-probe.py адрес:порт [ещё…]

У контейнера сессии нет исходящего UDP, у машин CI есть (`lab.yml`, film=stun, base=«адрес:порт …»). Два запроса: обычный
STUN и такой, каким звонок ищет путь к серверу (ICE, с чужим именем): на обычный отвечает сервер STUN/TURN, на второй сервер
конференций, который знает имя, — а многие на незнакомое имя молчат, поэтому тишина сама по себе ещё не отказ.
"""
import hashlib
import hmac
import os
import socket
import struct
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


for place in sys.argv[1:]:
    host, port = place.rsplit(":", 1)
    address = (socket.gethostbyname(host), int(port))
    print(f"{place}: STUN — {udp(address, False)}; ICE — {udp(address, True)}")
    for other in dict.fromkeys((address[1], 443)):
        print(f"{host}:{other}: TCP — {tcp((address[0], other))}")
