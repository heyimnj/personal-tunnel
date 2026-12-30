#!/usr/bin/env python3
"""Живой трафик через «Автовыбор» в туннеле (5.0 beta 8): TUN закреплённого ядра с конфигурацией приложения и четыре
локальных сервера — VLESS и Hysteria 2, каждый отвечает от своего имени. Серверы убиваются (отказ сразу), останавливаются
(молчание) и все вместе (нет интернета). Проверяет, что при упавшем сервере VPN сам переходит на другой, соединение, которое
это обнаружило, не теряется, имена и новые соединения идут через новый сервер, сайты правила — только через свой, а без
интернета сервер не меняется.

Нужен root (TUN в отдельном сетевом пространстве). Ядро — с типом pt-auto (core/bridge/autogroup):
  swift run --package-path Packages/TunnelCore tunnelcore-fixtures build/fixtures "$PWD/PacketTunnel/Rules"
  unshare -n python3 scripts/e2e-auto.py <ядро> build/fixtures/e2e-local-auto.json
  unshare -n python3 scripts/e2e-auto.py <ядро> build/fixtures/e2e-local-auto-group.json
"""
import http.server
import importlib.util
import json
import os
import signal
import socket
import subprocess
import sys
import threading
import time

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("e2e_rules", os.path.join(os.path.dirname(os.path.abspath(__file__)), "e2e-rules.py"))
net = importlib.util.module_from_spec(spec)
spec.loader.exec_module(net)
expect, get, resolve = net.expect, net.get, net.resolve

SERVERS = (1, 2, 3, 4)
SITE = "198.51.100.77"  # любой адрес: сервер отвечает своим именем


def start(which):
    if which != 3:
        return net.server(which)
    pair = subprocess.run([net.CORE, "generate", "tls-keypair", "local.example"], capture_output=True, text=True, check=True).stdout
    split = pair.index("-----BEGIN CERTIFICATE")
    to = lambda port, local: {"port": port, "action": "route", "outbound": "direct", "override_address": "127.0.0.1", "override_port": local}
    return net.run("server3", {
        "log": {"level": "error"},
        "inbounds": [{"type": "hysteria2", "listen": "127.0.0.1", "listen_port": 30003, "users": [{"password": "secret"}],
                      "tls": {"enabled": True, "server_name": "local.example", "key": pair[:split].strip().split("\n"), "certificate": pair[split:].strip().split("\n")}}],
        "outbounds": [{"type": "direct", "tag": "direct"}],
        "route": {"rules": [to(53, 5303), to(80, 8083), to(443, 4433)]},
    })


def log():
    with open(os.path.join(net.WORK, "client.log")) as file:
        return file.read()


def moves():
    return [line.split("over to ")[1].split(",")[0] for line in log().split("\n") if "over to " in line]


names = 0


def fresh():
    """Имя, которого ядро ещё не спрашивало."""
    global names
    names += 1
    return f"n{names}.example"


def held():
    """Через какой сервер идут сайты сейчас."""
    return get(SITE, fresh())


def until(limit, timeout=4, every=1.0):
    """Приложение, которое раз в секунду открывает сайт, пока он не откроется: чей ответ и через сколько секунд."""
    began, found = time.time(), []

    def one():
        reply = get(SITE, fresh(), timeout)
        if reply.startswith("server"):
            found.append((reply, time.time() - began))

    while time.time() - began < limit and not found:
        threading.Thread(target=one, daemon=True).start()
        time.sleep(every)
    return min(found, key=lambda it: it[1]) if found else (None, time.time() - began)


def soon(reply, wanted, limit):
    who, took = reply
    expect(f"  за {took:.1f} с (не дольше {limit})", who, lambda who: who in wanted and took <= limit)
    return who or "никто"


def single(servers, client):
    """Сервер в работе — первый; запасные 2, 3 (Hysteria 2) и 4; у rule.example свой сервер — тоже первый."""
    expect("сайт", held(), "server1")
    expect("имя", resolve(fresh()), "198.51.100.1")
    expect("сайт правила", get(resolve("rule.example"), "rule.example"), "server1")

    print("— сервер упал: соединения отвергаются")
    servers[1].kill()
    servers[1].wait()
    began = time.time()
    who = get(SITE, fresh(), timeout=10)
    expect(f"то самое соединение открылось, за {time.time() - began:.1f} с", who, lambda who: who in ("server2", "server3", "server4"))
    expect("переход один", len(moves()), 1)
    now = int(who[-1])
    expect("имя — у нового сервера", resolve(fresh()), f"198.51.100.{now}")
    expect("сайт правила на чужой сервер не ушёл", get(SITE, "rule.example"), lambda text: "server" not in text)
    servers[1] = start(1)
    time.sleep(1)
    expect("сервер вернулся: сайт правила", get(SITE, "rule.example"), "server1")
    expect("сервер вернулся: остальные остаются на новом", held(), who)

    # Первый уже падал: его спрашивают последним, — отвечает из остальных один.
    next = 2 if now == 4 else 4
    print(f"— сервер молчит: соединения принимает, ничего не отдаёт; отвечает только server{next}")
    silent = [which for which in (2, 3, 4) if which != next]
    for which in silent:
        servers[which].send_signal(signal.SIGSTOP)
    soon(until(40, timeout=20), [f"server{next}"], 25)
    expect("переходов два", len(moves()), 2)
    expect("имя — у нового сервера", resolve(fresh()), f"198.51.100.{next}")
    for which in silent:
        servers[which].send_signal(signal.SIGCONT)

    print("— нет интернета: молчат все")
    for process in servers.values():
        process.send_signal(signal.SIGSTOP)
    who, took = until(35, timeout=6)
    expect(f"сайты не открываются ({took:.0f} с)", who, None)
    for process in servers.values():
        process.send_signal(signal.SIGCONT)
    soon(until(20), [f"server{next}"], 12)
    expect("сервер не менялся", len(moves()), 2)

    print("— живой только Hysteria 2, потом замолкает и он")
    for which in (1, 2, 4):
        servers[which].kill()
        servers[which].wait()
    soon(until(20, timeout=12), ["server3"], 14)
    for which in (1, 2, 4):
        servers[which] = start(which)
    time.sleep(1)
    expect("на нём и остаётся", held(), "server3")
    servers[3].send_signal(signal.SIGSTOP)
    who, took = until(30, timeout=25)
    expect("четвёртый раз за десять минут: дело не в серверах, перехода нет", (who, len(moves()), "the fourth within minutes" in log()), (None, 3, True))
    servers[3].send_signal(signal.SIGCONT)
    soon(until(20), ["server3"], 12)
    expect("ядро работает", client.poll(), None)


def group(servers, client):
    """Сервер в работе — группа провайдера из 1 (VLESS) и 3 (Hysteria 2); запасные — они же по одному, 2 и 4."""
    first = held()
    expect("сайт", first, lambda who: who in ("server1", "server3"))
    one = int(first[-1])
    other = 4 - one
    print("— один сервер группы упал")
    servers[one].kill()
    servers[one].wait()
    soon(until(20, timeout=12), [f"server{other}"], 14)
    expect("чужой сервер не понадобился", all(tag.startswith("rule:1:Local") and not tag.endswith("Local 2") for tag in moves()), True)
    print("— упал и второй")
    servers[other].kill()
    servers[other].wait()
    soon(until(30, timeout=20), ["server2", "server4"], 14)
    expect("ядро работает", client.poll(), None)


def main():
    wire = net.physical_network()
    for which in SERVERS:
        net.asked.setdefault(which, [])
        threading.Thread(target=net.serve_dns, args=(which,), daemon=True).start()
        site = http.server.ThreadingHTTPServer(("127.0.0.1", 8080 + which), net.Site)
        site.which = which
        threading.Thread(target=site.serve_forever, daemon=True).start()
    with open(net.FIXTURE) as file:
        config = json.load(file)
    # В контейнере нет IPv6, а у локального сайта — настоящего сертификата.
    tun = config["inbounds"][0]
    tun["address"] = [value for value in tun["address"] if ":" not in value]
    auto = config["outbounds"][0]
    auto["url"] = auto["url"].replace("https:", "http:")
    config["log"]["level"] = "info"
    # В приложении соединения считает служба ядра (libbox), в отдельном ядре — только с ней: по ним видно, что сервер молчит.
    config["services"] = [{"type": "api", "listen": "127.0.0.1", "listen_port": 9191}]
    servers = {which: start(which) for which in SERVERS}
    time.sleep(1)
    client = net.run("client", config)
    time.sleep(3)
    if client.poll() is not None:
        sys.exit("ядро не запустилось: " + log()[-400:])
    try:
        (group if "near" in auto else single)(servers, client)
    finally:
        client.terminate()
        client.wait()
        for process in servers.values():
            process.send_signal(signal.SIGCONT)
            process.kill()
        os.close(wire)
        print("\n".join("    " + line[-150:] for line in log().split("\n") if "pt-auto" in line and any(word in line for word in ("over ", "stays"))))
    print("не сошлось: " + ", ".join(net.failed) if net.failed else f"всё верно; журналы ядер — {net.WORK}")
    sys.exit(bool(net.failed))


main()
