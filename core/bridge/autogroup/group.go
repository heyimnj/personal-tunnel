// Package autogroup is «Автовыбор» inside the tunnel (Personal Tunnel 5.0 beta 8): it works while the app is closed.
//
// The server in use is kept while it answers. Once it is silent, the likeliest of the others are asked, and the fastest
// of those that answer takes its place. When none of them answers either it is not the server but the network: nothing
// changes. sing-box's own urltest leaves a server at the first connection that timed out (mode failover) or tests all
// of them again and again (least_test): on a phone the first means another address after every lift and every tunnel,
// the second costs the battery.
//
// There is no timer here: everything begins with a connection, so a phone at rest tests nothing.
package autogroup

import (
	"context"
	"errors"
	"io"
	"net"
	"slices"
	"sync"
	"sync/atomic"
	"time"

	"github.com/sagernet/sing-box/adapter"
	"github.com/sagernet/sing-box/adapter/outbound"
	"github.com/sagernet/sing-box/common/interrupt"
	"github.com/sagernet/sing-box/common/lxtrace"
	"github.com/sagernet/sing-box/common/trafficcontrol"
	"github.com/sagernet/sing-box/common/urltest"
	"github.com/sagernet/sing-box/log"
	E "github.com/sagernet/sing/common/exceptions"
	"github.com/sagernet/sing/common/json/badoption"
	M "github.com/sagernet/sing/common/metadata"
	N "github.com/sagernet/sing/common/network"
	"github.com/sagernet/sing/service"
	"github.com/sagernet/sing/service/pause"
)

// Type is the outbound type TunnelCore writes (ConfigBuilder).
const Type = "pt-auto"

// Options: the first of `outbounds` is the server in use, the rest are the others, the likeliest first.
type Options struct {
	Outbounds []string `json:"outbounds" reference:"outbound"`
	URL       string   `json:"url,omitempty"`
	// Interval: how often the server in use is tested while connections go through it.
	Interval badoption.Duration `json:"interval,omitempty"`
	// Faster: it also gives way to a clearly faster one, asked for when it has become slow and on another network.
	Faster bool `json:"faster,omitempty"`
	// Search: with Faster, how often one is looked for besides (5.0 beta 10), as long as the server in use has something to
	// do (searchLeast).
	Search badoption.Duration `json:"search,omitempty"`
	// Near: so many of those after the first belong with it, as the parts of a provider's group do with the group: the same
	// place, and often the same address. When one of them falls silent the others of them are asked before the rest.
	Near int `json:"near,omitempty"`
}

// Register adds the type to sing-box's own.
func Register(registry *outbound.Registry) {
	outbound.Register[Options](registry, Type, New)
}

// Mover is told of every change of server.
type Mover func(from string, to string, silent bool)

var (
	mover atomic.Pointer[Mover]
	// running is the group of the tunnel that runs.
	running atomic.Pointer[Group]
)

// OnMove sets who is told; nil: nobody. The last one set counts.
func OnMove(next Mover) { mover.Store(&next) }

// Held is the server in use now, by its tag; empty when no group runs.
func Held() string {
	if group := running.Load(); group != nil {
		if _, server := group.now(); server != nil {
			return server.Tag()
		}
	}
	return ""
}

// timing is what the checks wait for; the tests run with a shorter one.
type timing struct {
	interval time.Duration // between two tests of the server in use
	search   time.Duration // between two searches for a faster one; 0: there are none
	settle   time.Duration // after a change of network
	alone    time.Duration // the server in use is asked alone
	wave     time.Duration // between some of the others and the next
	grace    time.Duration // after the first answer of another: the server in use has its last word
	again    time.Duration // before it is asked for it once more
	apart    time.Duration // between the last tests of two that are compared
	limit    time.Duration // one test
	stuck    time.Duration // connections that have sent something and got nothing
	gap      time.Duration // after a check that changed nothing, doubled each time…
	gapMost  time.Duration // …up to this
	rest     time.Duration // one left for its silence is asked last
}

var usual = timing{
	interval: 10 * time.Minute, settle: 1500 * time.Millisecond, alone: 2500 * time.Millisecond, wave: 3 * time.Second,
	grace: 2 * time.Second, again: 1500 * time.Millisecond, apart: 300 * time.Millisecond, limit: 10 * time.Second, stuck: 10 * time.Second,
	gap: 30 * time.Second, gapMost: 5 * time.Minute, rest: 10 * time.Minute,
}

const (
	// atOnce: each test is a TLS handshake, and the extension has little memory.
	atOnce = 4
	// most changes for silence within `rest`: with one server after another silent, it is not the servers.
	most = 3
	// leadPart and leadLeast: how far ahead another has to be (AutoChoice.lead): a good server's delay wanders by itself.
	leadPart  = 0.3
	leadLeast = 50 * time.Millisecond
	// rounds: so many times both are asked before the server changes for a faster one.
	rounds = 4
	// slowTimes and slowLeast: the server in use has become slow.
	slowTimes = 2
	slowLeast = 150 * time.Millisecond
	// stuckLeast: so many connections without an answer make a silent server likely.
	stuckLeast = 3
	// busyLeast: a server whose connections receive that much while it is asked is busy, not silent.
	busyLeast = 32 << 10
	// searchLeast: with less received since the last search the phone is at rest, more or less, and there is nothing to make
	// faster: a search is a dozen TLS handshakes.
	searchLeast = 1 << 20
	// loadedLeast: with that much a second on its way through the server in use its answers are late, whatever it is.
	loadedLeast = 1 << 20
)

// reason why a check begins.
type reason int

const (
	routine reason = iota
	suspicion
)

var (
	_ adapter.OutboundGroup           = (*Group)(nil)
	_ adapter.InterfaceUpdateListener = (*Group)(nil)
	_ adapter.Referrer                = (*Group)(nil)
)

// Group holds one server of several.
type Group struct {
	outbound.Adapter
	ctx     context.Context
	cancel  context.CancelFunc
	manager adapter.OutboundManager
	logger  log.ContextLogger
	pauses  pause.Manager
	history *urltest.HistoryStorage
	tags    []string
	servers []adapter.Outbound
	link    string
	faster  bool
	near    int
	timing  timing
	links   *interrupt.Group

	access  sync.Mutex
	started bool
	held    int
	// left is closed once the server in use is left for its silence.
	left    chan struct{}
	running *check
	// tested: when the server in use was asked last; zero on another network.
	tested time.Time
	// usually: its best delay on this network.
	usually time.Duration
	// measured: when the others were last compared with it, and what it had received by then.
	measured time.Time
	counted  int64
	changed  time.Time
	// quiet: no check on a suspicion before that…
	quiet time.Time
	gap   time.Duration
	// …unless nobody answered at the last one (lost) and the server in use has given more than this since: the network is
	// back, and it is another silence.
	lost  bool
	heard int64
	// fallen: those left for their silence, and when.
	fallen  map[int]time.Time
	watched map[*watched]struct{}
	// over: received by those of the server in use that are over.
	over int64
	// seen: received by all of them at the last look, and since when it has not grown.
	seen   int64
	seenAt time.Time
	looked time.Time
}

type check struct {
	cancel context.CancelFunc
	done   chan struct{}
}

// watched is a connection the router has sent through the group.
type watched struct {
	server int
	meta   *trafficcontrol.TrackerMetadata
}

// New is the group's constructor.
func New(ctx context.Context, _ adapter.Router, logger log.ContextLogger, tag string, options Options) (adapter.Outbound, error) {
	if len(options.Outbounds) == 0 {
		return nil, E.New("missing tags")
	}
	for index, tag := range options.Outbounds {
		if slices.Contains(options.Outbounds[:index], tag) {
			return nil, E.New("duplicate tag: ", tag)
		}
	}
	timing := usual
	if options.Interval > 0 {
		timing.interval = time.Duration(options.Interval)
	}
	timing.search = time.Duration(options.Search)
	manager := service.FromContext[adapter.OutboundManager](ctx)
	pauses := service.FromContext[pause.Manager](ctx)
	history := service.PtrFromContext[urltest.HistoryStorage](ctx)
	ctx, cancel := context.WithCancel(ctx)
	return &Group{
		Adapter: outbound.NewAdapter(Type, tag, []string{N.NetworkTCP, N.NetworkUDP}, options.Outbounds),
		ctx:     ctx, cancel: cancel, manager: manager, logger: logger, pauses: pauses, history: history,
		tags: options.Outbounds, link: options.URL, faster: options.Faster, near: min(options.Near, atOnce), timing: timing,
		links: interrupt.NewGroup(), left: make(chan struct{}), fallen: map[int]time.Time{}, watched: map[*watched]struct{}{},
	}, nil
}

// Start finds the servers, then lets the checks begin.
func (g *Group) Start(stage adapter.StartStage, scope *adapter.Scope) error {
	switch stage {
	case adapter.StartStateStart:
		servers := make([]adapter.Outbound, 0, len(g.tags))
		for _, tag := range g.tags {
			server, loaded := g.manager.Outbound(tag)
			if !loaded {
				return E.New("outbound not found: ", tag)
			}
			servers = append(servers, server)
		}
		g.access.Lock()
		g.servers = servers
		g.access.Unlock()
	case adapter.StartStateStarted:
		g.access.Lock()
		g.started = true
		// The app has just chosen the server: nothing is compared with it yet.
		g.measured = time.Now()
		g.access.Unlock()
		running.Store(g)
		scope.Add(g.close)
	}
	return nil
}

func (g *Group) close() error {
	running.CompareAndSwap(g, nil)
	g.access.Lock()
	g.started = false
	g.access.Unlock()
	g.cancel()
	return nil
}

// Network is the server's own.
func (g *Group) Network() []string {
	if _, server := g.now(); server != nil {
		return server.Network()
	}
	return g.Adapter.Network()
}

// All lists the servers.
func (g *Group) All() []string { return g.tags }

// Selected is the server in use.
func (g *Group) Selected(string) adapter.Outbound {
	_, server := g.now()
	if server == nil {
		return nil
	}
	return server
}

// References: only the server in use keeps its idle connections.
func (g *Group) References() (outbounds []string, dnsServers []string) {
	if _, server := g.now(); server != nil {
		return []string{server.Tag()}, nil
	}
	return g.tags[:1], nil
}

// SelectsPerConnectionLx: the router hands each connection to DialContext (route/group_resolve_lx.go).
func (g *Group) SelectsPerConnectionLx() {}

func (g *Group) now() (int, adapter.Outbound) {
	index, server, _ := g.current()
	return index, server
}

func (g *Group) current() (int, adapter.Outbound, <-chan struct{}) {
	g.access.Lock()
	defer g.access.Unlock()
	if len(g.servers) == 0 {
		return 0, nil, g.left
	}
	return g.held, g.servers[g.held], g.left
}

// MARK: Connections

// DialContext goes through the server in use. When that one does not answer, the connection goes on through the server
// that has taken its place.
func (g *Group) DialContext(ctx context.Context, network string, destination M.Socksaddr) (net.Conn, error) {
	return connect(g, ctx, func(server adapter.Outbound) (net.Conn, error) {
		conn, err := server.DialContext(ctx, network, destination)
		if err != nil {
			return nil, err
		}
		return g.links.NewConn(conn, interrupt.IsExternalConnectionFromContext(ctx)), nil
	})
}

// ListenPacket is DialContext for packets.
func (g *Group) ListenPacket(ctx context.Context, destination M.Socksaddr) (net.PacketConn, error) {
	return connect(g, ctx, func(server adapter.Outbound) (net.PacketConn, error) {
		conn, err := server.ListenPacket(ctx, destination)
		if err != nil {
			return nil, err
		}
		return g.links.NewPacketConn(conn, interrupt.IsExternalConnectionFromContext(ctx)), nil
	})
}

type dialled[T io.Closer] struct {
	conn T
	err  error
}

func connect[T io.Closer](g *Group, ctx context.Context, dial func(adapter.Outbound) (T, error)) (T, error) {
	var none T
	index, server, left := g.current()
	if server == nil {
		return none, E.New("no server")
	}
	// The app's own tests of a connection change nothing.
	if lxtrace.IsProbe(ctx) {
		return dial(server)
	}
	g.begins()
	// Apart, so as not to wait for a silent server longer than the others do: its own time is 5 to 15 s.
	result := make(chan dialled[T], 1)
	go func() {
		conn, err := dial(server)
		result <- dialled[T]{conn, err}
	}()
	drop := func() {
		if it := <-result; it.err == nil {
			it.conn.Close()
		}
	}
	late := time.NewTimer(g.timing.alone)
	defer late.Stop()
	for {
		select {
		case it := <-result:
			if it.err == nil {
				select {
				case <-left:
					// It answered at the very moment it was left.
					it.conn.Close()
					_, other := g.now()
					return dial(other)
				default:
					return it.conn, nil
				}
			}
			if errors.Is(ctx.Err(), context.Canceled) {
				return none, it.err
			}
			next, other := g.now()
			if next == index {
				over := g.check(suspicion)
				if over == nil {
					return none, it.err
				}
				select {
				case <-over:
				case <-ctx.Done():
				}
				next, other = g.now()
			}
			if next == index || ctx.Err() != nil {
				return none, it.err
			}
			return dial(other)
		case <-late.C:
			g.check(suspicion)
		case <-left:
			go drop()
			_, other := g.now()
			return dial(other)
		case <-ctx.Done():
			go drop()
			return none, ctx.Err()
		}
	}
}

// AttachConnection is told of every connection the router sends through the group, before it is dialled: what it receives
// says whether the server gives anything back. It is not closed here once the server changes: while it is dialled it goes on
// through the next one, and after that it ends with what was dialled for it. A flow (tun.FlowHandle) is not dialled.
func (g *Group) AttachConnection(closer io.Closer) func() {
	switch closer.(type) {
	case net.Conn, N.PacketConn:
	default:
		return g.links.Add(closer, true)
	}
	tracker, isTracked := closer.(trafficcontrol.Tracker)
	if !isTracked {
		return func() {}
	}
	g.access.Lock()
	item := &watched{server: g.held, meta: tracker.Metadata()}
	g.watched[item] = struct{}{}
	g.access.Unlock()
	return func() {
		g.access.Lock()
		if _, there := g.watched[item]; there {
			delete(g.watched, item)
			if item.server == g.held {
				g.over += item.meta.Download.Load()
			}
		}
		g.access.Unlock()
	}
}

// received by the connections of the server in use so far. `access` is held.
func (g *Group) received() int64 {
	received := g.over
	for item := range g.watched {
		if item.server == g.held {
			received += item.meta.Download.Load()
		}
	}
	return received
}

// InterfaceUpdated: another network. What was known of the server does not hold there, and a check on its way tells of
// the network before. The next connection begins a new one.
func (g *Group) InterfaceUpdated(context.Context) {
	g.access.Lock()
	defer g.access.Unlock()
	g.changed = time.Now()
	g.tested, g.quiet, g.seenAt = time.Time{}, time.Time{}, time.Time{}
	g.usually, g.gap, g.lost = 0, 0, false
	if g.running != nil {
		g.running.cancel()
	}
}

// begins is told of every new connection: it may be time for a test.
func (g *Group) begins() {
	now := time.Now()
	g.access.Lock()
	due := now.Sub(g.tested) >= g.timing.interval || g.searches(now)
	stuck := g.isStuck(now)
	g.access.Unlock()
	if due {
		g.check(routine)
	} else if stuck {
		g.check(suspicion)
	}
}

// searches: it is time to look for a faster one. `access` is held.
func (g *Group) searches(now time.Time) bool {
	return g.faster && g.timing.search > 0 && now.Sub(g.measured) >= g.timing.search && g.received()-g.counted >= searchLeast
}

// compared: the others have just been asked. `access` is held.
func (g *Group) compared(now time.Time) { g.measured, g.counted = now, g.received() }

// isStuck: the server takes connections and gives nothing back. A failed dial never tells of that. `access` is held.
func (g *Group) isStuck(now time.Time) bool {
	if now.Sub(g.looked) < g.timing.stuck/2 {
		return false
	}
	g.looked = now
	if received := g.received(); received != g.seen || g.seenAt.IsZero() {
		g.seen, g.seenAt = received, now
		return false
	}
	if now.Sub(g.seenAt) < g.timing.stuck {
		return false
	}
	waiting := 0
	for item := range g.watched {
		if item.server == g.held && item.meta.Metadata.Network == N.NetworkTCP && item.meta.Download.Load() == 0 &&
			item.meta.Upload.Load() > 0 && now.Sub(item.meta.CreatedAt) >= g.timing.stuck {
			waiting++
		}
	}
	return waiting >= stuckLeast
}

// MARK: The check

// check begins one, or joins the one on its way; the channel is closed once it is over. nil: there is none to wait for.
//
// Not a word of whether the iPhone sleeps: the core is told that it falls asleep and never that it has woken (libbox's
// Wake), so that from the first night on no check would ever begin. Each begins with a connection: it is awake.
func (g *Group) check(why reason) <-chan struct{} {
	g.access.Lock()
	defer g.access.Unlock()
	if g.running != nil {
		return g.running.done
	}
	now := time.Now()
	isBack := g.lost && g.received() > g.heard
	if !g.started || why == suspicion && now.Before(g.quiet) && !isBack || g.pauses != nil && g.pauses.IsNetworkPaused() {
		return nil
	}
	g.lost = false
	ctx, cancel := context.WithCancel(g.ctx)
	running := &check{cancel: cancel, done: make(chan struct{})}
	g.running = running
	g.tested = now
	go func() {
		g.run(ctx, why)
		cancel()
		g.access.Lock()
		g.running = nil
		g.access.Unlock()
		close(running.done)
	}()
	return running.done
}

type answer struct {
	server int
	// word: 0 as the check begins, 1 and 2 for the last word of the server in use.
	word  int
	delay time.Duration
	err   error
}

// run asks the server in use. The others are asked only once it is late or has failed, some at a time, the likeliest
// first. When one of them answers, the network is there, and the server in use has its last word: what it was asked
// before may have been lost with the network.
func (g *Group) run(ctx context.Context, why reason) {
	g.access.Lock()
	held, settle := g.held, time.Until(g.changed.Add(g.timing.settle))
	others, left := g.others(held)
	near := g.nearest(held, others)
	before, began := g.received(), time.Now()
	g.access.Unlock()
	if settle > 0 && !sleep(ctx, settle) {
		return
	}
	answers := make(chan answer)
	ask := func(server int, word int, after time.Duration) {
		go func() {
			if after > 0 && !sleep(ctx, after) {
				return
			}
			delay, err := g.test(ctx, server, g.timing.limit)
			select {
			case answers <- answer{server, word, delay, err}:
			case <-ctx.Done():
			}
		}()
	}
	var (
		best           = answer{server: -1}
		failed         bool
		asked, waiting int
		alone          = time.NewTimer(g.timing.alone)
		wave           = newStopped()
		decision       = newStopped()
	)
	defer alone.Stop()
	defer wave.Stop()
	defer decision.Stop()
	more := func() {
		if asked == len(others) {
			others, left = append(others, left...), nil
		}
		size := atOnce
		if asked == 0 && near > 0 {
			size = near
		}
		next := others[asked:min(asked+size, len(others))]
		for _, server := range next {
			ask(server, 0, 0)
		}
		asked += len(next)
		waiting += len(next)
		wave.Reset(g.timing.wave)
	}
	ask(held, 0, 0)
	for {
		select {
		case <-ctx.Done():
			return
		case <-alone.C:
			if asked == 0 {
				more()
			}
		case <-wave.C:
			if best.server < 0 {
				more()
			}
		case <-decision.C:
			g.fell(held, best, before)
			return
		case it := <-answers:
			switch {
			case it.server == held && it.err == nil:
				g.answered(ctx, held, it.delay, why, before, began)
				return
			case it.server == held:
				g.logger.Debug(g.tags[held], " did not answer: ", it.err)
				switch it.word {
				case 0:
					failed = true
					if asked == 0 {
						more()
					}
				case 1:
					ask(held, 2, g.timing.again)
				case 2:
					g.fell(held, best, before)
					return
				}
			case it.err == nil:
				waiting--
				if best.server < 0 {
					ask(held, 1, 0)
					decision.Reset(g.timing.grace)
				}
				if best.server < 0 || it.delay < best.delay {
					best = it
				}
			default:
				waiting--
				g.logger.Debug(g.tags[it.server], " did not answer either: ", it.err)
				if waiting == 0 && best.server < 0 {
					more()
				}
			}
		}
		if failed && best.server < 0 && waiting == 0 && asked == len(others) && len(left) == 0 {
			g.access.Lock()
			g.lost, g.heard = true, g.received()
			g.access.Unlock()
			g.stays(held, "does not answer, nor do the others")
			return
		}
	}
}

// others in their order, and those left lately, which are asked last: the one left first before the rest. `access` is
// held.
func (g *Group) others(held int) (others []int, left []int) {
	for index := range g.servers {
		if when, fell := g.fallen[index]; index == held {
			continue
		} else if fell && time.Since(when) < g.timing.rest {
			left = append(left, index)
		} else {
			others = append(others, index)
		}
	}
	slices.SortFunc(left, func(a, b int) int { return g.fallen[a].Compare(g.fallen[b]) })
	return others, left
}

// nearest: how many of the others, the first ones, belong with the server in use. `access` is held.
func (g *Group) nearest(held int, others []int) (count int) {
	for _, server := range others {
		if held <= g.near && server <= g.near {
			count++
		}
	}
	return count
}

// test is one request through a server, as the app's own pings are.
func (g *Group) test(ctx context.Context, server int, limit time.Duration) (time.Duration, error) {
	ctx, cancel := context.WithTimeout(ctx, limit)
	defer cancel()
	result := make(chan answer, 1)
	go func() {
		delay, err := urltest.URLTest(ctx, g.link, g.servers[server])
		result <- answer{server: server, delay: time.Duration(delay) * time.Millisecond, err: err}
	}()
	// A dial may not heed its context.
	select {
	case it := <-result:
		return it.delay, it.err
	case <-ctx.Done():
		return 0, ctx.Err()
	}
}

// answered: the server in use is alive, and stays, unless a faster one is wanted. `received`: by its connections when it
// was asked, and when that was.
func (g *Group) answered(ctx context.Context, held int, delay time.Duration, why reason, received int64, asked time.Time) {
	now := time.Now()
	g.access.Lock()
	before := g.usually
	if before == 0 || delay < before {
		g.usually = delay
	}
	g.tested = now
	if why == suspicion {
		g.wait(now)
	}
	elsewhere := before == 0
	// A large download makes every answer late, whatever the server.
	slow := !elsewhere && isSlow(delay, before) && g.received()-received < busyLeast
	due := g.searches(now)
	compare := g.faster && (slow || due || elsewhere && now.Sub(g.measured) >= g.timing.interval)
	others, _ := g.others(held)
	g.access.Unlock()
	if !compare || len(others) == 0 {
		return
	}
	// It has just answered: what it is asked from here on is not waited for long. It may fall silent at this very moment, and
	// no other check begins before this one is over.
	limit := max(g.timing.alone, delay)
	// One late answer is no slowness.
	if again, err := g.test(ctx, held, limit); err == nil && again < delay {
		delay = again
	}
	if slow && !due && !isSlow(delay, before) || ctx.Err() != nil {
		return
	}
	best := g.fastest(ctx, others, limit)
	if ctx.Err() != nil {
		return
	}
	isBetter := best.server >= 0 && isAhead(best.delay, delay)
	if isBetter {
		var answers bool
		best.delay, delay, answers = g.again(ctx, best, held, delay, limit)
		if !answers || ctx.Err() != nil {
			return
		}
		isBetter = isAhead(best.delay, delay)
	}
	g.access.Lock()
	isLoaded := float64(g.received()-received) >= loadedLeast*time.Since(asked).Seconds()
	g.compared(now)
	if !isLoaded {
		// None is better: that is what it takes on this network now.
		g.usually = delay
	}
	g.access.Unlock()
	switch {
	case isBetter && isLoaded:
		g.logger.Info(g.tags[best.server], " answers sooner than ", g.tags[held], ", but that one is busy with a large download: it stays")
	case isBetter:
		g.move(held, best, false)
	default:
		g.logger.Info("none is clearly faster than ", g.tags[held], ", ", delay.Milliseconds(), " ms")
	}
}

// again asks both a few times more, side by side: among ten servers as good as the one in use, one has a good moment at
// almost every search. So its first answer, the soonest of ten, does not count; the best of these does. Of the one in use
// the best of all does, and once it has answered about as soon as the other ever did that is that. False: it does not
// answer any more, which is another matter.
func (g *Group) again(ctx context.Context, best answer, held int, delay, limit time.Duration) (ahead, own time.Duration, answers bool) {
	ahead, own = limit, delay
	for range rounds {
		if !sleep(ctx, g.timing.apart) {
			return
		}
		var (
			tests  sync.WaitGroup
			failed error
		)
		tests.Go(func() {
			if again, err := g.test(ctx, best.server, limit); err == nil {
				ahead = min(ahead, again)
			}
		})
		tests.Go(func() {
			again, err := g.test(ctx, held, limit)
			if failed = err; err == nil {
				own = min(own, again)
			}
		})
		tests.Wait()
		if failed != nil {
			return
		}
		if !isAhead(min(best.delay, ahead), own) {
			break
		}
	}
	return ahead, own, true
}

// fastest of them, if any answers within `limit`.
func (g *Group) fastest(ctx context.Context, servers []int, limit time.Duration) answer {
	var (
		access sync.Mutex
		tests  sync.WaitGroup
		best   = answer{server: -1}
		places = make(chan struct{}, atOnce)
	)
	for _, server := range servers {
		places <- struct{}{}
		tests.Go(func() {
			defer func() { <-places }()
			delay, err := g.test(ctx, server, limit)
			access.Lock()
			defer access.Unlock()
			if err == nil && (best.server < 0 || delay < best.delay) {
				best = answer{server: server, delay: delay}
			}
		})
	}
	tests.Wait()
	return best
}

func isSlow(delay, before time.Duration) bool {
	return delay > slowTimes*before && delay-before >= slowLeast
}

func isAhead(delay, held time.Duration) bool {
	return held-delay >= max(leadLeast, time.Duration(float64(held)*leadPart))
}

// stays: nobody answers, so it is the network, or the server is only busy.
func (g *Group) stays(held int, why string) {
	g.access.Lock()
	g.wait(time.Now())
	g.access.Unlock()
	g.logger.Warn(g.tags[held], " ", why, ": it stays")
}

// wait puts the next check on a suspicion off, longer each time. `access` is held.
func (g *Group) wait(now time.Time) {
	if now.Sub(g.quiet) > g.timing.gapMost {
		g.gap = 0
	}
	g.gap = min(max(2*g.gap, g.timing.gap), g.timing.gapMost)
	g.quiet = now.Add(g.gap)
}

// fell: the server in use has not answered, another one has.
func (g *Group) fell(held int, best answer, before int64) {
	now := time.Now()
	var lately []time.Time
	g.access.Lock()
	busy := g.received()-before >= busyLeast
	for _, when := range g.fallen {
		if now.Sub(when) < g.timing.rest {
			lately = append(lately, when)
		}
	}
	if !busy && len(lately) < most {
		g.fallen[held] = now
	}
	g.access.Unlock()
	switch {
	case busy:
		g.stays(held, "is late, but its connections receive")
	case len(lately) >= most:
		g.stays(held, "does not answer, the fourth within minutes")
		g.access.Lock()
		g.quiet = slices.MinFunc(lately, time.Time.Compare).Add(g.timing.rest)
		g.access.Unlock()
	default:
		g.move(held, best, true)
	}
}

// move goes over to another server. What goes through a silent one is closed; through one that is only slower the apps'
// connections go on to their end, and nothing breaks off.
func (g *Group) move(from int, to answer, silent bool) {
	g.access.Lock()
	g.held = to.server
	if silent {
		for item := range g.watched {
			if item.server == from {
				item.server = to.server
			}
		}
	}
	g.usually = to.delay
	g.tested = time.Now()
	g.compared(g.tested)
	g.quiet, g.seenAt = time.Time{}, time.Time{}
	g.gap, g.lost = 0, false
	left := g.left
	if silent {
		g.left = make(chan struct{})
	}
	g.access.Unlock()
	if silent {
		g.logger.Warn(g.tags[from], " does not answer: over to ", g.tags[to.server], ", ", to.delay.Milliseconds(), " ms")
	} else {
		g.logger.Info("over from ", g.tags[from], " to a faster one, ", g.tags[to.server], ", ", to.delay.Milliseconds(), " ms")
	}
	if g.history != nil {
		g.history.NotifyUpdated()
	}
	if invalidator := service.FromContext[adapter.ReachabilityInvalidator](g.ctx); invalidator != nil {
		invalidator.InvalidateReachability()
	}
	g.links.Interrupt(silent)
	if silent {
		// Those still on their way through it begin again.
		close(left)
	}
	if tell := mover.Load(); tell != nil && *tell != nil {
		(*tell)(g.tags[from], g.tags[to.server], silent)
	}
}

func newStopped() *time.Timer {
	timer := time.NewTimer(time.Hour)
	timer.Stop()
	return timer
}

// sleep is false when the context ended first.
func sleep(ctx context.Context, wait time.Duration) bool {
	timer := time.NewTimer(wait)
	defer timer.Stop()
	select {
	case <-timer.C:
		return true
	case <-ctx.Done():
		return false
	}
}
