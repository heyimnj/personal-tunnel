import Foundation
import TunnelCore

setvbuf(stdout, nil, _IOLBF, 0)
func subscription(_ id: Int64, _ names: [String]) -> Subscription {
    let nodes = names.map { try! ShareLink.parse("vless://00000000-0000-4000-8000-000000000001@\($0).example.com:443?security=tls&type=tcp#\($0)") }
    return Subscription(id: id, name: "S\(id)", nodes: NodeAssembler.assemble(nodes))
}
let scene = CommandLine.arguments[1]
let big = scene == "provider"
let one = subscription(1, (1 ... (big ? 30 : 6)).map { "a\($0)" }), two = subscription(2, (1 ... 6).map { "b\($0)" }), three = subscription(3, ["c1", "c2", "c3"])
let net = Net.shared
for (i, n) in one.nodes.enumerated() { net.delays[n.id] = (big ? 40 : 60) + i * (big ? 2 : 10) }
for (i, n) in two.nodes.enumerated() { net.delays[n.id] = 100 + i * 15 }
for (i, n) in three.nodes.enumerated() { net.delays[n.id] = 220 + i * 20 }
var library = Library(subscriptions: [one, two, three], activeSubscriptionID: 1)
library.select(node: "a1", in: 1)
App.shared = App(library)
let app = App.shared!
_ = app.health; _ = app.auto
app.health.state.observe(app) { say("ring: \($0)") }
app.auto.told.observe(app, fireNow: false) { if let r = $0 { say("told: \(r)") } }

func at(_ t: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
var using: String { app.library.activeNode?.id ?? "-" }
func end(_ t: Double, _ checks: @escaping () -> [(String, Bool)]) {
    at(t) {
        let all = checks()
        let bad = all.filter { !$0.1 }.map(\.0)
        print("RESULT \(scene): " + (bad.isEmpty ? "ok" : "FAIL — " + bad.joined(separator: "; ")) + "   (on \(using), changes: \(app.changes.map { String(format: "%.0f s %@", $0.at, $0.to) }.joined(separator: ", ")))")
        exit(bad.isEmpty ? 0 : 1)
    }
}
func start(auto: Bool = true, pinged: Bool = true) {
    if pinged { app.pingAll() }
    at(2) { if auto { app.auto.turn(true) }; app.connect() }
}

var left = false
switch scene {
case "falls":
    start(); at(8) { net.die(["a1"]) }
    end(45) { [("one change", app.changes.count == 1), ("the fastest that answers", using == "a2"), ("the ring is well", app.health.state.value == .ok)] }
case "provider":
    // The whole first subscription is silent, thirty servers with the best old pings.
    start(); at(8) { net.die(one.nodes.map(\.id)) }
    end(50) { [("one change", app.changes.count == 1), ("the fastest of the other provider", using == "b1")] }
case "offline":
    start(); at(8) { net.offline = true }; at(75) { net.offline = false }
    end(100) { [("no change", app.changes.isEmpty), ("on the same", using == "a1"), ("the ring is well", app.health.state.value == .ok)] }
case "offline-fresh":
    // All pinged a moment before the network goes: those answers say nothing of now.
    start(); at(7) { app.pingAll() }; at(8.5) { net.offline = true }; at(60) { net.offline = false }
    end(85) { [("no change", app.changes.isEmpty), ("on the same", using == "a1")] }
case "blip":
    // The network is gone for a quarter of a minute.
    start(); at(8) { net.offline = true }; at(23) { net.offline = false }
    end(50) { [("no change", app.changes.isEmpty), ("the ring is well", app.health.state.value == .ok)] }
case "late":
    // Turned on with a server that has been silent for a while.
    start(auto: false); at(6) { net.die(["a1"]) }; at(35) { say("turned on"); app.auto.turn(true) }
    end(65) { [("one change", app.changes.count == 1), ("the fastest that answers", using == "a2")] }
case "slow":
    // The others do answer, but the app's tests take longer to begin than a search waits.
    start(); at(8) { net.starts = 12; net.die(["a1"]) }
    end(80) { [("one change", app.changes.count == 1), ("the fastest that answers", using == "a2")] }
case "once":
    // Answers one short test in between, and is silent again.
    start(); at(8) { net.answerOnce("a1"); net.die(["a1"]) }
    end(80) { [("one change", app.changes.count == 1), ("the fastest that answers", using == "a2")] }
case "tunnel", "tunnel-unseen":
    // The others answer the app's own tests and are silent in the tunnel.
    app.seesChange = scene == "tunnel"
    start(); at(8) { net.dieInTunnel((one.nodes + two.nodes + three.nodes).map(\.id)) }
    end(150) { [("three changes", app.changes.count == 3), ("all different", Set(app.changes.map(\.to)).count == 3)] }
case "out":
    // Its subscription is taken out while the VPN is on.
    start(); at(8) { say("S1 is out"); app.auto.choice.set(false, for: 1) }
    end(30) { [("one change", app.changes.count == 1), ("the fastest of the rest", using == "b1")] }
case "out-offline":
    start(); at(8) { net.offline = true }; at(9) { say("S1 is out"); app.auto.choice.set(false, for: 1) }; at(40) { net.offline = false }
    end(95) { [("one change", app.changes.count == 1), ("only once the network is back", (app.changes.first?.at ?? 0) > 40), ("the fastest of the rest", using == "b1")] }
case "faster":
    // A ping by hand shows a much faster one; first with «when it does not answer», then with «also when there is a faster one».
    net.delays["a1"] = 300; net.delays["a2"] = 310
    library.select(node: "a1", in: 1)
    app.auto.turn(true); Prefs.autoServer = "1:a1"
    at(1) { app.connect() }; at(4) { app.pingAll() }
    at(12) { say("also when there is a faster one: \(app.changes.count) changes so far"); app.auto.choice.switching = .faster }
    end(30) { [("one change", app.changes.count == 1), ("not before it was asked for", (app.changes.first?.at ?? 0) > 12), ("the fastest", using == "a3")] }
case "same":
    // Pings that wander a little change nothing.
    app.auto.choice.switching = .faster
    start(); at(8) { net.delays["a1"] = 95; app.pingAll() }; at(16) { net.delays["a1"] = 70; app.pingAll() }
    end(25) { [("no change", app.changes.isEmpty)] }
case "untested":
    // Nobody has pinged anything: the server stays; it falls: a few of each are asked.
    start(pinged: false); at(8) { net.die(["a1"]) }
    end(45) { [("one change", app.changes.count == 1), ("one that answers", using == "a2")] }
case "anew":
    // The app was unloaded and is opened anew with the VPN on (the owner, 31.12: the lists have lost their pings then). Of
    // its pings only the last answers are left. The server falls after that.
    start(); at(8) { say("opened anew"); app.latency.results = [:] }; at(10) { net.die(["a1"]) }
    end(45) { [("one change", app.changes.count == 1), ("the fastest that answers", using == "a2"), ("the ring is well", app.health.state.value == .ok)] }
case "anew-off":
    // The same with the VPN off: it connects to the fastest by those answers, with nothing asked again.
    app.store.update { $0.select(node: "b3", in: 2) }
    app.pingAll(); at(3) { say("opened anew"); app.latency.results = [:] }; at(4) { app.auto.turn(true); app.connect() }
    end(12) { [("the fastest", using == "a1"), ("chosen as it connected", app.changes.isEmpty)] }
case "background":
    // The app is closed while the server is silent, and opened again.
    start(); at(8) { net.die(["a1"]) }
    at(10) { say("closed"); NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil) }
    at(30) { say("opened, changes so far: \(app.changes.count)"); NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil) }
    end(75) { [("one change", app.changes.count == 1), ("after it was opened", (app.changes.first?.at ?? 0) > 30), ("the fastest that answers", using == "a2")] }
case "stops":
    // The owner turns the VPN off while others are asked.
    start(); at(8) { net.die(one.nodes.map(\.id)) }
    app.latency.progress.observe(app, fireNow: false) { p in
        if p.running, Date().timeIntervalSince(began) > 9 { at(0.5) { if app.tunnel.state.value == .connected { say("the VPN is turned off"); app.tunnel.state.set(.disconnected) } } }
    }
    end(45) { [("no change", app.changes.isEmpty)] }
case "inside":
    // The tunnel goes over by itself, the app being open: it only takes that server over.
    app.withStandbys(); start(); at(8) { net.die(["a1"]) }
    end(40) { [("the app changed nothing", app.changes.isEmpty && app.reloads == 0), ("the tunnel once", app.standby?.moves == ["a2"]), ("the app knows", using == "a2"), ("the ring is well", app.health.state.value == .ok)] }
case "inside-closed":
    // The same with the app closed: it knows as soon as it is opened, and says nothing of what is long past.
    app.withStandbys(); start(); var said = false
    app.auto.told.observe(app, fireNow: false) { if $0 != nil { said = true } }
    at(8) { say("closed"); app.closed = true; NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil) }
    at(9) { net.die(["a1"]) }; at(20) { net.die(["a2"]) }
    at(50) { say("opened"); app.closed = false; NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil); say("on \(using)") }
    end(75) { [("the app changed nothing", app.changes.isEmpty && app.reloads == 0), ("the tunnel twice", app.standby?.moves == ["a2", "a3"]), ("the app knows", using == "a3"), ("nothing said", !said), ("the ring is well", app.health.state.value == .ok)] }
case "inside-beyond":
    // All that the tunnel was given are silent as well: the app finds another among the rest.
    app.withStandbys(); start()
    at(8) { net.die([using] + (app.runningStandbys?.servers ?? []).compactMap { RuleServers.key(ofTag: $0)?.server }) }
    end(60) { [("the app once", app.changes.count == 1), ("the tunnel never", app.standby?.moves == []), ("one that answers", net.ping(using) != nil), ("the ring is well", app.health.state.value == .ok)] }
case "inside-choice":
    // Who takes part changes with the VPN on. The tunnel is loaded anew only when it has to.
    app.withStandbys(); start(); var reloads: [Int] = []
    at(8) { say("the order of pings changes"); net.delays["b6"] = 61; app.pingAll() }
    at(16) { reloads.append(app.reloads); say("c3 is out: nobody the tunnel knows"); app.auto.choice.pick(false, ["c3"], in: 3) }
    at(22) { reloads.append(app.reloads); say("S2 is out"); app.auto.choice.set(false, for: 2) }
    at(28) { reloads.append(app.reloads); say("turned off"); app.auto.turn(false) }
    at(34) { reloads.append(app.reloads); say("turned on"); app.auto.turn(true) }
    at(40) { reloads.append(app.reloads); say("also when there is a faster one"); app.auto.choice.switching = .faster }
    at(46) { reloads.append(app.reloads); say("looks for one every half an hour"); app.auto.choice.interval = 30 }
    end(52) { [("loaded only when it had to be: \(reloads + [app.reloads])", reloads + [app.reloads] == [0, 0, 1, 2, 3, 4, 5]), ("no change", app.changes.isEmpty)] }
case "chained":
    // The server in use goes through another one: it is not left even when it is silent, until it goes by itself again.
    start(); at(6) { app.chain("a1", after: "b6") }; at(10) { net.die(["a1"]) }
    at(45) { say(app.changes.isEmpty ? "still there" : "LEFT IT"); left = !app.changes.isEmpty; app.chain("a1", after: nil) }
    end(80) { [("not left while it goes through another", !left), ("left once it does not", app.changes.count == 1 && using == "a2")] }
case "chained-next":
    // The fastest of the others goes through another one: the one after it is taken.
    app.withStandbys(); app.chain("a2", after: "b6"); start(); at(8) { net.die(["a1"]) }
    end(45) { [("the next one that goes by itself", using == "a3"), ("nobody in the tunnel goes through another", !(app.runningStandbys?.servers ?? []).contains { RuleServers.key(ofTag: $0)?.server == "a2" })] }
case "shaky":
    // A weak network for three minutes: it comes and goes every few seconds.
    start()
    var t = 8.0
    while t < 180 { let off = Double.random(in: 1 ... 12), on = Double.random(in: 1 ... 12); let a = t; at(a) { net.offline = true }; at(a + off) { net.offline = false }; t += off + on }
    end(200) { [("three changes at most", app.changes.count <= 3)] }
default: fatalError("no such scene")
}
RunLoop.main.run()
