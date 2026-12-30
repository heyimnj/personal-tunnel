#!/usr/bin/env python3
"""Живой трафик через «Цепочку серверов» и «Режим трафика» (5.0 beta 8): TUN закреплённого ядра с конфигурацией
приложения и локальные серверы — VLESS (первый и второй), Hysteria 2 и WireGuard, каждый отвечает от своего имени.
Вместо Wi-Fi — интерфейс, с которого видно каждый пакет, ушедший мимо серверов. Проверяет, что второй сервер
достаётся только через первый: его имя спрашивают через первый, мимо не уходит ни одного пакета, а без первого сервера сайты
не открываются. В режимах — что «Всё через VPN» не слушает правил «Напрямую», а «Всё напрямую» серверы не трогает; блокировка
остаётся в обоих.

Нужен root (TUN в отдельном сетевом пространстве). Файл — любой из e2e-local-chain*.json и e2e-local-mode-*.json:
  swift run --package-path Packages/TunnelCore tunnelcore-fixtures build/fixtures "$PWD/PacketTunnel/Rules"
  unshare -n python3 scripts/e2e-ways.py build/sing-box-check build/fixtures/e2e-local-chain.json
"""
import http.server
import importlib.util
import json
import os
import signal
import socket
import struct
import subprocess
import sys
import threading
import time

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("e2e_rules", os.path.join(os.path.dirname(os.path.abspath(__file__)), "e2e-rules.py"))
net = importlib.util.module_from_spec(spec)
spec.loader.exec_module(net)
expect, get, resolve = net.expect, net.get, net.resolve

CASE = os.path.basename(net.FIXTURE).removeprefix("e2e-local-").removesuffix(".json")
SERVERS = (1, 2, 3, 4)  # первый; VLESS; Hysteria 2; WireGuard
elsewhere = lambda text: "server" not in text
refused = lambda text: "server" not in text and not text.startswith("Timeout") and (" через " not in text or float(text.split()[2]) < 1)

# --- Всё, что ушло в сеть мимо серверов ------------------------------------------------------------

passed = []


def watch(wire):
    """Отвечает за любой адрес (ARP), чтобы ядро отправляло пакеты, и записывает, куда они шли."""
    while True:
        try:
            frame = os.read(wire, 4096)
        except OSError:
            return
        kind = frame[12:14]
        if kind == b"\x08\x06" and frame[20:22] == b"\0\1":
            mac = b"\2\0\0\0\0\1"
            os.write(wire, frame[6:12] + mac + kind + frame[14:20] + b"\0\2" + mac + frame[38:42] + frame[22:28] + frame[28:32])
        elif kind == b"\x08\0" and frame[23] in (6, 17):
            at = 14 + (frame[14] & 15) * 4
            address = socket.inet_ntoa(frame[30:34])
            if not 224 <= frame[30] <= 239 and frame[30:34] != b"\xff\xff\xff\xff" and address != "10.99.0.255":
                passed.append(({6: "tcp", 17: "udp"}[frame[23]], address, struct.unpack("!H", frame[at + 2:at + 4])[0]))


# --- Серверы ------------------------------------------------------------------------------------


def generated(*what):
    return subprocess.run([net.CORE, "generate", *what], capture_output=True, text=True, check=True).stdout


def keys():
    return {line.split(":")[0]: line.split(": ")[1] for line in generated("wg-keypair").strip().split("\n")}


def certificate():
    pair = generated("tls-keypair", "local.example")
    split = pair.index("-----BEGIN CERTIFICATE")
    return {"enabled": True, "server_name": "local.example", "key": pair[:split].strip().split("\n"), "certificate": pair[split:].strip().split("\n")}


guard, phone, tls = keys(), keys(), certificate()


def start(which):
    to = lambda port, local: {"port": port, "action": "route", "outbound": "direct", "override_address": "127.0.0.1", "override_port": local}
    config = {
        "log": {"level": "error"},
        "outbounds": [{"type": "direct", "tag": "direct"}],
        # За первым сервером — остальные: их адреса ведут только через него.
        "route": {"rules": [to(53, 5300 + which), to(80, 8080 + which)] + [to(30000 + other, 30000 + other) for other in SERVERS[1:] if which == 1]},
    }
    if which < 3:
        config["inbounds"] = [{"type": "vless", "listen": "127.0.0.1", "listen_port": 30000 + which, "users": [{"uuid": net.UUID}]}]
        # Без TLS клиент не ждёт ответа второго сервера: отказ видит уже соединение, а не группа.
        if which == 2:
            config["inbounds"][0]["tls"] = tls
    elif which == 3:
        config["inbounds"] = [{"type": "hysteria2", "listen": "127.0.0.1", "listen_port": 30003, "users": [{"password": "secret"}], "tls": tls}]
    else:
        config["endpoints"] = [{"type": "wireguard", "tag": "in", "address": ["10.7.0.1/24"], "private_key": guard["PrivateKey"], "listen_port": 30004,
                                "peers": [{"public_key": phone["PublicKey"], "allowed_ips": ["10.7.0.2/32"]}]}]
    return net.run(f"server{which}", config)


names = 0


def held(timeout=4):
    """Чей ответ получает новый сайт, имени которого ядро ещё не спрашивало."""
    global names
    names += 1
    name = f"n{names}.example"
    ip = resolve(name, timeout)
    return get(ip, name, timeout) if ip[:1].isdigit() else f"имя не найдено: {ip}"


def soon(wanted, limit=20):
    until = time.time() + limit
    while (reply := held(2)) != wanted and time.time() < until:
        time.sleep(0.5)
    return reply


def chain(servers, has):
    second = {"chain": "server2", "chain-udp": "server3", "chain-guard": "server4"}.get(CASE)
    expect("сайт", held(), second or (lambda text: text in ("server2", "server3")))
    own = {"server2": "exit.example", "server3": "udp.example", "server4": "guard.example"}
    if second:
        expect("имя второго сервера спросили через первый", own[second] in net.asked[1], True)
    expect("имена сайтов первому серверу не видны", [name for name in net.asked[1] if name not in own.values()], [])
    expect("сайт правила через первый сервер сам по себе", get(resolve("near.example"), "near.example"), "server1")
    expect("сайт правила, чей сервер тоже за первым (Hysteria 2)", get(resolve("udp.rule.example"), "udp.rule.example"), "server3")
    if has("shut.example"):
        expect("сайт правила, у чьего сервера первого больше нет: имя", resolve("shut.example"), "0.0.0.0")
        expect("сайт правила, у чьего сервера первого больше нет: сайт", get("198.51.100.1", "shut.example"), refused)
    expect("мимо серверов", passed, [])
    if CASE == "chain-group":
        answers = {held() for _ in range(3)}
        expect("группа держит один сервер", len(answers), 1)
        which = int(answers.pop()[-1])
        # Замолчал, а не отказал: отказ группа провайдера смертью сервера не считает (так в ядре и без цепочки).
        servers[which].send_signal(signal.SIGSTOP)
        other = f"server{5 - which}"
        expect("этот сервер группы замолчал: другой, тоже за первым", soon(other, 40), other)
        servers[which].send_signal(signal.SIGCONT)
    servers[1].kill()
    servers[1].wait()
    for _ in range(3):
        expect("первый сервер упал: сайт", held(3), elsewhere)
    expect("первый сервер упал: сайт по адресу", get("198.51.100.9", "late.example", 3), elsewhere)
    expect("мимо серверов", passed, [])
    servers[1] = start(1)
    expect("первый сервер вернулся: сайт", soon(second) if second else soon(other), second or other)
    if second:
        which = int(second[-1])
        servers[which].kill()
        servers[which].wait()
        expect("второй сервер упал: сайт не идёт через один первый", held(3), elsewhere)
    expect("мимо серверов", passed, [])


def everything_through(servers, has):
    for name in ("site.example", "bank.example", "rule.example", "open.shut.example", "yandex.ru", "gosuslugi.ru"):
        ip = resolve(name)
        expect(f"{name}: имя через сервер подключения", ip, "198.51.100.1")
        expect(f"{name}: сайт", get(ip, name), "server1")
    expect("второй сервер, из правила, не тронут", net.asked[2], [])
    expect("мимо серверов", passed, [])


def everything_past(servers, has):
    for number, name in enumerate(("site.example", "bank.example", "rule.example", "open.shut.example", "yandex.ru")):
        resolve(name, 1)
        get(f"198.51.100.{20 + number}", name, 1)
        expect(f"{name}: пакеты ушли к нему самому", ("tcp", f"198.51.100.{20 + number}", 80) in passed, True)
    expect("имена спрашивают напрямую", {address for _, address, port in passed if port in (53, 443)} <= {"1.1.1.1", "8.8.8.8", "77.88.8.8"} and len(passed) > 5, True)
    expect("серверы не тронуты", [name for which in SERVERS for name in net.asked[which]], [])


def blocked(what):
    expect(f"{what}: имя заблокированного сайта", resolve("shut.example"), "0.0.0.0")
    expect(f"{what}: заблокированный сайт", get("198.51.100.1", "www.shut.example"), refused)
    expect(f"{what}: реклама", resolve("tpc.googlesyndication.com"), "0.0.0.0")


def main():
    wire = net.physical_network()
    threading.Thread(target=watch, args=(wire,), daemon=True).start()
    net.asked.update({which: [] for which in SERVERS})
    for which in SERVERS:
        threading.Thread(target=net.serve_dns, args=(which,), daemon=True).start()
        site = http.server.ThreadingHTTPServer(("127.0.0.1", 8080 + which), net.Site)
        site.which = which
        threading.Thread(target=site.serve_forever, daemon=True).start()
    with open(net.FIXTURE) as file:
        config = json.load(file)
    # В контейнере нет IPv6.
    tun = config["inbounds"][0]
    tun["address"] = [value for value in tun["address"] if ":" not in value]
    for endpoint in config.get("endpoints", []):
        endpoint["private_key"] = phone["PrivateKey"]
        endpoint["peers"][0]["public_key"] = guard["PublicKey"]
        endpoint["peers"][0].pop("pre_shared_key", None)
    # Проверку группы (https) здесь некому принять.
    for outbound in config["outbounds"]:
        if outbound["type"] == "urltest":
            outbound["url"] = "http://www.gstatic.com/generate_204"
    servers = {which: start(which) for which in SERVERS}
    time.sleep(1)
    client = net.run("client", config)
    time.sleep(3)
    if client.poll() is not None:
        sys.exit("ядро не запустилось: " + open(os.path.join(net.WORK, "client.log")).read()[-400:])
    has = lambda site: any(site in rule.get("domain_suffix", []) for rule in config["route"]["rules"])
    try:
        if CASE.startswith("chain"):
            chain(servers, has)
        else:
            (everything_through if CASE == "mode-vpn" else everything_past)(servers, has)
            blocked("блокировка остаётся")
    finally:
        client.terminate()
        client.wait()
        for process in servers.values():
            process.terminate()
        os.close(wire)
    print("не сошлось: " + ", ".join(net.failed) if net.failed else f"всё верно; журналы ядер — {net.WORK}")
    sys.exit(bool(net.failed))


if __name__ == "__main__":
    main()
