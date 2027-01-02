package autogroup

import (
	"context"
	"errors"
	"io"
	"math/rand/v2"
	"net"
	"net/http"
	"slices"
	"sync"
	"sync/atomic"
	"syscall"
	"testing"
	"testing/synctest"
	"time"

	"github.com/sagernet/sing-box/adapter"
	"github.com/sagernet/sing-box/common/interrupt"
	"github.com/sagernet/sing-box/common/trafficcontrol"
	C "github.com/sagernet/sing-box/constant"
	"github.com/sagernet/sing-box/log"
	M "github.com/sagernet/sing/common/metadata"
	N "github.com/sagernet/sing/common/network"
	"github.com/sagernet/sing/service"
	"github.com/sagernet/sing/service/pause"
)

// The tests run on a pretended clock (testing/synctest) with the group's own times: a day of them takes a moment.

// site answers every test, however it is reached.
type site struct {
	calls  chan net.Conn
	closed chan struct{}
	once   sync.Once
}

func (s *site) Accept() (net.Conn, error) {
	select {
	case conn := <-s.calls:
		return conn, nil
	case <-s.closed:
		return nil, net.ErrClosed
	}
}

func (s *site) Close() error {
	s.once.Do(func() { close(s.closed) })
	return nil
}

func (s *site) Addr() net.Addr { return &net.TCPAddr{} }

func (s *site) dial() (net.Conn, error) {
	near, far := net.Pipe()
	select {
	case s.calls <- far:
		return near, nil
	case <-s.closed:
		return nil, net.ErrClosed
	}
}

// server is an outbound whose state a test sets.
type server struct {
	adapter.Outbound
	tag     string
	site    *site
	latency atomic.Int64
	err     atomic.Pointer[error]
	// mute: takes connections and gives nothing back.
	mute atomic.Bool
	// silent: a dial is not answered. It is repeated after 1 and 3 s, and gives up after 5, as over TCP.
	silent atomic.Bool
	dials  atomic.Int32
	open   atomic.Int32
}

func (s *server) Type() string           { return C.TypeDirect }
func (s *server) Tag() string            { return s.tag }
func (s *server) Network() []string      { return []string{N.NetworkTCP, N.NetworkUDP} }
func (s *server) Dependencies() []string { return nil }

func (s *server) fails(err error) {
	if err == nil {
		s.err.Store(nil)
	} else {
		s.err.Store(&err)
	}
}

func (s *server) late(by time.Duration) { s.latency.Store(int64(by)) }

func (s *server) DialContext(ctx context.Context, _ string, _ M.Socksaddr) (net.Conn, error) {
	s.dials.Add(1)
	if err := s.err.Load(); err != nil {
		return nil, *err
	}
	for _, wait := range []time.Duration{time.Second, 2 * time.Second, 2 * time.Second, 0} {
		if !s.silent.Load() {
			break
		}
		if wait == 0 {
			return nil, syscall.ETIMEDOUT
		}
		if !sleep(ctx, wait) {
			return nil, ctx.Err()
		}
	}
	if s.mute.Load() {
		near, far := net.Pipe()
		go io.Copy(io.Discard, far)
		return near, nil
	}
	if !sleep(ctx, time.Duration(s.latency.Load())) {
		return nil, ctx.Err()
	}
	conn, err := s.site.dial()
	if err != nil {
		return nil, err
	}
	s.open.Add(1)
	return &counted{Conn: conn, open: &s.open}, nil
}

func (s *server) ListenPacket(context.Context, M.Socksaddr) (net.PacketConn, error) {
	if err := s.err.Load(); err != nil {
		return nil, *err
	}
	return packets{}, nil
}

// counted tells when the app's side has closed a connection.
type counted struct {
	net.Conn
	open *atomic.Int32
	once sync.Once
}

func (c *counted) Close() error {
	c.once.Do(func() { c.open.Add(-1) })
	return c.Conn.Close()
}

type packets struct{ net.PacketConn }

func (packets) Close() error { return nil }

type servers map[string]adapter.Outbound

func (s servers) Start(adapter.StartStage, *adapter.Scope) error { return nil }
func (s servers) Close() error                                   { return nil }
func (s servers) Outbounds() []adapter.Outbound                  { return nil }
func (s servers) Default() adapter.Outbound                      { return nil }
func (s servers) Outbound(tag string) (adapter.Outbound, bool) {
	found, there := s[tag]
	return found, there
}

func (s servers) Create(context.Context, adapter.Router, log.ContextLogger, string, string, any) error {
	return errors.ErrUnsupported
}

func (s servers) CreateEndpoint(context.Context, adapter.Router, log.ContextLogger, string, string, any) error {
	return errors.ErrUnsupported
}

// stand is a group of the servers a, b, c… They answer in 50, 60, 70 ms…
type stand struct {
	*Group
	t       *testing.T
	servers []*server
	pauses  pause.Manager
	// each: what a connection of an app's receives.
	each   int64
	access sync.Mutex
	moves  []string
}

func on(t *testing.T, count int, faster bool, test func(t *testing.T, s *stand)) {
	t.Helper()
	synctest.Test(t, func(t *testing.T) {
		site := &site{calls: make(chan net.Conn), closed: make(chan struct{})}
		web := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusNoContent) })}
		go web.Serve(site)
		defer web.Close()
		s := &stand{t: t}
		all, tags := servers{}, []string{}
		for index := range count {
			one := &server{tag: string(rune('a' + index)), site: site}
			one.late(time.Duration(50+index*10) * time.Millisecond)
			s.servers = append(s.servers, one)
			all[one.tag] = one
			tags = append(tags, one.tag)
		}
		ctx, cancel := context.WithCancel(service.ContextWithRegistry(context.Background(), service.NewRegistry()))
		defer cancel()
		ctx = pause.WithDefaultManager(ctx)
		s.pauses = service.FromContext[pause.Manager](ctx)
		service.MustRegister[adapter.OutboundManager](ctx, all)
		made, err := New(ctx, nil, log.NewNOPFactory().NewLogger("auto"), "auto", Options{Outbounds: tags, URL: "http://site/generate_204", Faster: faster})
		if err != nil {
			t.Fatal(err)
		}
		s.Group = made.(*Group)
		began := time.Now()
		OnMove(func(from, to string, silent bool) {
			s.access.Lock()
			defer s.access.Unlock()
			if !silent {
				to += "!"
			}
			s.moves = append(s.moves, from+to)
			t.Log(from+to, "at", time.Since(began).Round(time.Second))
		})
		defer OnMove(nil)
		scope := adapter.NewScope(ctx, log.NewNOPFactory().NewLogger("scope"))
		for _, stage := range []adapter.StartStage{adapter.StartStateInitialize, adapter.StartStateStart, adapter.StartStatePostStart, adapter.StartStateStarted} {
			if err := s.Start(stage, scope); err != nil {
				t.Fatal(err)
			}
		}
		test(t, s)
		s.close()
		// The dials nobody waits for any more come to their end.
		time.Sleep(time.Minute)
	})
}

// dial is a connection of an app's. As the router does it, the group has the app's side of it before anything is dialled.
func (s *stand) dial() error {
	app := newTracked(0, 0)
	defer s.AttachConnection(app)()
	conn, err := s.DialContext(context.Background(), N.NetworkTCP, M.ParseSocksaddr("example.org:443"))
	if err == nil {
		app.meta.Download.Add(s.each)
		conn.Close()
		if app.closed.Load() {
			err = net.ErrClosed
		}
	}
	return err
}

// used is an app that opens a connection every few seconds for so long.
func (s *stand) used(every, long time.Duration) (lost int) {
	for began := time.Now(); time.Since(began) < long; {
		at := time.Now()
		if s.dial() != nil {
			lost++
		}
		time.Sleep(every - min(every, time.Since(at)))
	}
	return lost
}

// tested tells how many times a server has been dialled since.
func (s *stand) tested(index int, since int32) int { return int(s.servers[index].dials.Load() - since) }

func (s *stand) rested() {
	time.Sleep(30 * time.Second)
	synctest.Wait()
}

func (s *stand) on(want string) {
	s.t.Helper()
	if _, now := s.now(); now.Tag() != want {
		s.t.Fatalf("on %s, not on %s", now.Tag(), want)
	}
}

func (s *stand) moved(want ...string) {
	s.t.Helper()
	s.access.Lock()
	defer s.access.Unlock()
	if !slices.Equal(s.moves, want) {
		s.t.Fatalf("moves %v, not %v", s.moves, want)
	}
}

// A day with a server that answers: one test in ten minutes, and the others, faster by now, are never asked.
func TestDay(t *testing.T) {
	on(t, 11, false, func(t *testing.T, s *stand) {
		s.servers[0].late(400 * time.Millisecond)
		const every = 20 * time.Second
		if lost := s.used(every, 24*time.Hour); lost > 0 {
			t.Fatal(lost, " lost")
		}
		s.on("a")
		s.moved()
		connections := int(24 * time.Hour / every)
		if tests := s.tested(0, 0) - connections; tests < 130 || tests > 145 {
			t.Fatal(tests, " tests a day")
		}
		for other := 1; other < 11; other++ {
			if s.tested(other, 0) > 0 {
				t.Fatal("asked for nothing")
			}
		}
	})
}

// Nothing is tested while nothing uses the VPN.
func TestAtRest(t *testing.T) {
	on(t, 3, true, func(t *testing.T, s *stand) {
		s.dial()
		s.rested()
		before := s.servers[0].dials.Load()
		time.Sleep(24 * time.Hour)
		if s.tested(0, before) > 0 {
			t.Fatal("tested at rest")
		}
	})
}

// A server that refuses connections gives way to the fastest of the others, and the connection that found it out goes on
// through the new one.
func TestRefused(t *testing.T) {
	on(t, 4, false, func(t *testing.T, s *stand) {
		s.dial()
		s.rested()
		s.servers[0].fails(syscall.ECONNREFUSED)
		s.servers[1].late(400 * time.Millisecond)
		s.servers[3].fails(syscall.ECONNREFUSED)
		began := time.Now()
		if err := s.dial(); err != nil {
			t.Fatal("the connection was lost: ", err)
		}
		s.on("c")
		s.moved("ac")
		// It is asked once more after 1.5 s, and that is refused as well.
		if took := time.Since(began); took > 2*time.Second {
			t.Fatal("took ", took)
		}
	})
}

// The other parts of a provider's group come before anyone else's servers, however fast those are.
func TestNearFirst(t *testing.T) {
	on(t, 7, false, func(t *testing.T, s *stand) {
		s.near = 2
		s.servers[1].late(300 * time.Millisecond)
		s.servers[2].late(200 * time.Millisecond)
		s.dial()
		s.rested()
		s.servers[0].silent.Store(true)
		if s.dial() != nil {
			t.Fatal("lost")
		}
		s.moved("ac")
		if s.tested(3, 0) > 0 {
			t.Fatal("others were asked")
		}
		// From one of them the way leads to the next one; with none of them left it leads to the rest.
		s.rested()
		s.servers[2].fails(syscall.ECONNREFUSED)
		if s.dial() != nil {
			t.Fatal("lost")
		}
		s.moved("ac", "cb")
		s.rested()
		s.servers[1].silent.Store(true)
		began := time.Now()
		if s.dial() != nil {
			t.Fatal("lost")
		}
		s.moved("ac", "cb", "bd")
		if took := time.Since(began); took > 9*time.Second {
			t.Fatal("took ", took)
		}
		// They are not near to this one.
		s.rested()
		asked := s.servers[5].dials.Load()
		s.servers[3].fails(syscall.ECONNREFUSED)
		s.dial()
		if s.tested(5, asked) == 0 {
			t.Fatal("the rest were not asked at once")
		}
	})
}

// So does one that says nothing at all. No connection waits for its 5 s to end.
func TestSilent(t *testing.T) {
	for _, first := range []bool{true, false} {
		on(t, 3, false, func(t *testing.T, s *stand) {
			if !first {
				s.dial()
				s.rested()
			}
			s.servers[0].silent.Store(true)
			began := time.Now()
			if err := s.dial(); err != nil {
				t.Fatal(err)
			}
			s.on("b")
			s.moved("ab")
			// 2.5 s before the check, unless one was due, 2.5 s for the server alone, 2 s of grace.
			if took := time.Since(began); took > 7500*time.Millisecond {
				t.Fatal("took ", took)
			}
		})
	}
}

// And one that takes connections and gives nothing back: no dial fails there.
func TestMute(t *testing.T) {
	on(t, 3, false, func(t *testing.T, s *stand) {
		s.dial()
		s.rested()
		s.servers[0].mute.Store(true)
		began := time.Now()
		for range 30 {
			defer s.AttachConnection(newTracked(500, 0))()
			s.dial()
			time.Sleep(time.Second)
			if _, now := s.now(); now.Tag() == "b" {
				break
			}
		}
		s.moved("ab")
		if took := time.Since(began); took > 25*time.Second {
			t.Fatal("took ", took)
		}
	})
}

// Connections that wait are no sign while others receive.
func TestWaitingBesideOthers(t *testing.T) {
	on(t, 3, false, func(t *testing.T, s *stand) {
		s.dial()
		s.rested()
		before := s.servers[0].dials.Load()
		for range 5 {
			defer s.AttachConnection(newTracked(500, 0))()
		}
		busy := newTracked(500, 100)
		defer s.AttachConnection(busy)()
		for range 60 {
			s.dial()
			busy.meta.Download.Add(100)
			time.Sleep(5 * time.Second)
		}
		if tests := s.tested(0, before) - 60; tests > 0 {
			t.Fatal(tests, " tests for nothing")
		}
	})
}

// With no answer from anyone it is the network: the server stays, and the checks come ever more rarely.
func TestNoInternet(t *testing.T) {
	on(t, 11, false, func(t *testing.T, s *stand) {
		for _, one := range s.servers {
			one.silent.Store(true)
		}
		s.used(5*time.Second, time.Hour)
		s.on("a")
		s.moved()
		for other := 1; other < 11; other++ {
			if tests := s.tested(other, 0); tests > 16 {
				t.Fatal(tests, " tests an hour")
			}
		}
		for _, one := range s.servers {
			one.silent.Store(false)
		}
		if err := s.dial(); err != nil {
			t.Fatal(err)
		}
		s.on("a")
	})
}

// The network is back in the middle of a check: the others may be the first to answer, the server has its time.
func TestInternetBack(t *testing.T) {
	for after := time.Duration(0); after < 15*time.Second; after += 500 * time.Millisecond {
		on(t, 6, false, func(t *testing.T, s *stand) {
			s.dial()
			s.rested()
			for _, one := range s.servers {
				one.silent.Store(true)
			}
			time.AfterFunc(after, func() {
				for _, one := range s.servers {
					one.silent.Store(false)
				}
			})
			s.used(time.Second, time.Minute)
			s.on("a")
			s.moved()
		})
	}
}

// The network has come back and the server falls right after: that is not put off as another check without the network is.
func TestBackAndGone(t *testing.T) {
	on(t, 6, false, func(t *testing.T, s *stand) {
		for _, one := range s.servers {
			one.silent.Store(true)
		}
		s.used(5*time.Second, 20*time.Minute)
		s.moved()
		for _, one := range s.servers {
			one.silent.Store(false)
		}
		if err := s.dial(); err != nil {
			t.Fatal(err)
		}
		s.AttachConnection(newTracked(500, 3000))()
		s.servers[0].fails(syscall.ECONNREFUSED)
		began := time.Now()
		if err := s.dial(); err != nil {
			t.Fatal(err)
		}
		if took := time.Since(began); took > 5*time.Second {
			t.Fatal("took ", took)
		}
		s.moved("ab")
	})
}

// Without any network nothing is tested.
func TestPaused(t *testing.T) {
	on(t, 3, false, func(t *testing.T, s *stand) {
		s.pauses.NetworkPause()
		s.servers[0].fails(syscall.ENETUNREACH)
		s.used(5*time.Second, 10*time.Minute)
		if s.tested(1, 0) > 0 || s.tested(0, 0) > 120 {
			t.Fatal("tested without a network")
		}
	})
}

// iOS tells the core that the iPhone falls asleep and never that it has woken (libbox's Wake): from the first sleep on it
// is «paused» for good. A connection says that it is awake.
func TestAfterSleep(t *testing.T) {
	on(t, 3, false, func(t *testing.T, s *stand) {
		s.dial()
		s.rested()
		s.pauses.DevicePause()
		tested := s.servers[0].dials.Load()
		connections := int32(20 * time.Minute / (5 * time.Second))
		s.used(5*time.Second, 20*time.Minute)
		if tests := s.tested(0, tested+connections); tests < 1 || tests > 3 {
			t.Fatal(tests, " tests in 20 minutes")
		}
		s.servers[0].silent.Store(true)
		if err := s.dial(); err != nil {
			t.Fatal("the connection was lost: ", err)
		}
		s.moved("ab")
	})
}

// One lost test is no silence.
func TestOneLostTest(t *testing.T) {
	on(t, 3, false, func(t *testing.T, s *stand) {
		s.servers[0].fails(syscall.ECONNRESET)
		time.AfterFunc(time.Second, func() { s.servers[0].fails(nil) })
		s.dial()
		s.rested()
		s.on("a")
		s.moved()
	})
}

// What was asked on the network before does not count; on the new one the server is asked first.
func TestAnotherNetwork(t *testing.T) {
	on(t, 3, false, func(t *testing.T, s *stand) {
		s.servers[0].silent.Store(true)
		go s.dial()
		// The others have answered by then.
		time.Sleep(3 * time.Second)
		s.InterfaceUpdated(context.Background())
		s.servers[0].silent.Store(false)
		s.rested()
		asked := s.servers[1].dials.Load()
		before := s.servers[0].dials.Load()
		s.used(time.Second, time.Minute)
		s.on("a")
		s.moved()
		if s.tested(1, asked) > 0 || s.tested(0, before) > 61 {
			t.Fatal("tests: ", s.tested(1, asked), " of another, ", s.tested(0, before)-60, " of its own")
		}
	})
}

// One left for its silence is returned to only when the others are silent, too, or after ten minutes; after three it stays
// where it is until the first of them is ten minutes old.
func TestOneAfterAnother(t *testing.T) {
	on(t, 6, false, func(t *testing.T, s *stand) {
		for index, want := range []string{"b", "c", "d", "d"} {
			s.servers[index].fails(syscall.ECONNREFUSED)
			if index > 0 {
				// The one before answers again.
				s.servers[index-1].fails(nil)
			}
			s.dial()
			s.on(want)
			s.rested()
		}
		s.moved("ab", "bc", "cd")
		s.used(10*time.Second, 7*time.Minute)
		s.on("d")
		s.used(10*time.Second, 2*time.Minute)
		s.on("a")
		s.moved("ab", "bc", "cd", "da")
	})
}

// With two servers there is nowhere else to go but back.
func TestThereAndBack(t *testing.T) {
	on(t, 2, false, func(t *testing.T, s *stand) {
		s.servers[0].silent.Store(true)
		s.used(time.Second, time.Minute)
		s.on("b")
		s.servers[0].silent.Store(false)
		s.servers[1].silent.Store(true)
		s.used(time.Second, time.Minute)
		s.on("a")
		s.moved("ab", "ba")
	})
}

// A busy server answers late: with a large download on its way it is not left.
func TestBusy(t *testing.T) {
	on(t, 3, false, func(t *testing.T, s *stand) {
		s.dial()
		s.rested()
		s.servers[0].late(12 * time.Second)
		download := newTracked(500, 1<<20)
		defer s.AttachConnection(download)()
		over := make(chan struct{})
		go func() {
			for {
				select {
				case <-over:
					return
				case <-time.After(100 * time.Millisecond):
					download.meta.Download.Add(4 << 10)
				}
			}
		}()
		s.dial()
		s.rested()
		close(over)
		s.on("a")
		s.moved()
	})
}

// What a server left behind still opens later is closed: nobody waits for it.
func TestLateAfterMove(t *testing.T) {
	on(t, 2, false, func(t *testing.T, s *stand) {
		s.dial()
		s.rested()
		s.servers[0].late(9 * time.Second)
		if err := s.dial(); err != nil {
			t.Fatal(err)
		}
		s.on("b")
		s.rested()
		if open := s.servers[0].open.Load(); open != 0 {
			t.Fatal(open, " left open")
		}
	})
}

// A slower server is left only for a clearly faster one, and only when that is wanted.
func TestSlow(t *testing.T) {
	for _, faster := range []bool{false, true} {
		on(t, 3, faster, func(t *testing.T, s *stand) {
			s.used(5*time.Second, time.Minute)
			s.servers[0].late(260 * time.Millisecond)
			s.servers[1].late(210 * time.Millisecond)
			s.servers[2].late(240 * time.Millisecond)
			s.used(5*time.Second, 20*time.Minute)
			s.on("a")
			if !faster {
				s.servers[1].late(10 * time.Millisecond)
				s.used(5*time.Second, 20*time.Minute)
				s.on("a")
				if s.tested(1, 0) > 0 {
					t.Fatal("asked for nothing")
				}
				return
			}
			// None was better: they are asked again only once it has become slower still.
			asked := s.servers[1].dials.Load()
			s.used(5*time.Second, time.Hour)
			if s.tested(1, asked) > 0 {
				t.Fatal("asked again and again")
			}
			s.servers[0].late(700 * time.Millisecond)
			s.used(5*time.Second, 20*time.Minute)
			s.on("b")
			s.moved("ab!")
		})
	}
}

// Another network may have another fastest one. Not at the start: the app has just chosen.
func TestFasterElsewhere(t *testing.T) {
	on(t, 3, true, func(t *testing.T, s *stand) {
		s.servers[0].late(300 * time.Millisecond)
		s.used(5*time.Second, 5*time.Minute)
		s.InterfaceUpdated(context.Background())
		s.used(5*time.Second, 6*time.Minute)
		s.on("a")
		if s.tested(1, 0) > 0 {
			t.Fatal("asked right after the start")
		}
		s.InterfaceUpdated(context.Background())
		s.used(5*time.Second, time.Minute)
		s.on("b")
		s.moved("ab!")
	})
}

// A faster one is looked for at the chosen interval, and one that is not clearly faster changes nothing.
func TestSearch(t *testing.T) {
	for _, interval := range []time.Duration{5 * time.Minute, 10 * time.Minute, 30 * time.Minute, 2 * time.Hour} {
		on(t, 3, true, func(t *testing.T, s *stand) {
			s.timing.search, s.each = interval, 40<<10
			s.servers[0].late(300 * time.Millisecond)
			s.used(5*time.Second, interval-10*time.Second)
			if s.on("a"); s.tested(1, 0) > 0 {
				t.Fatal("asked too soon")
			}
			s.used(5*time.Second, 20*time.Second)
			s.on("b")
			s.moved("ab!")
			asked := s.servers[2].dials.Load()
			s.used(5*time.Second, 24*time.Hour)
			s.on("b")
			s.moved("ab!")
			if searches, want := s.tested(2, asked), int(24*time.Hour/interval); searches > want || searches < want*9/10 {
				t.Fatal(searches, " searches a day, not ", want)
			}
		})
	}
}

// At night the phone only looks for news now and then: nothing is looked for. Nor is it when that is not wanted.
func TestSearchForNothing(t *testing.T) {
	for _, faster := range []bool{true, false} {
		on(t, 3, faster, func(t *testing.T, s *stand) {
			s.timing.search, s.each = 5*time.Minute, 1<<10
			s.servers[0].late(300 * time.Millisecond)
			if !faster {
				s.each = 1 << 20
			}
			s.used(30*time.Second, 8*time.Hour)
			if s.on("a"); s.tested(1, 0) > 0 {
				t.Fatal("asked for nothing")
			}
		})
	}
}

// A large download makes the answers of the server in use late: it is not left for that, but once it is over.
func TestSearchWhileBusy(t *testing.T) {
	on(t, 3, true, func(t *testing.T, s *stand) {
		s.timing.search = 10 * time.Minute
		s.servers[0].late(300 * time.Millisecond)
		download := newTracked(500, 1)
		defer s.AttachConnection(download)()
		over := make(chan struct{})
		go func() {
			for {
				select {
				case <-over:
					return
				case <-time.After(100 * time.Millisecond):
					download.meta.Download.Add(200 << 10)
				}
			}
		}()
		const long = 2 * time.Hour
		s.used(5*time.Second, long)
		s.on("a")
		if searches := s.tested(2, 0); searches > int(long/(10*time.Minute)) {
			t.Fatal(searches, " searches in two hours")
		}
		close(over)
		s.used(5*time.Second, 11*time.Minute)
		s.on("b")
	})
}

// wander lets the servers answer now sooner and now later: `best` at best, 70 ms more as a rule, and in a second now and
// then.
func (s *stand) wander(seed uint64, best func(server int) time.Duration) (over func()) {
	stop := make(chan struct{})
	random := rand.New(rand.NewPCG(seed, 3))
	again := func() {
		for index, one := range s.servers {
			one.late(best(index) + time.Duration(random.ExpFloat64()*70)*time.Millisecond)
			if random.IntN(50) == 0 {
				one.late(time.Second)
			}
		}
	}
	again()
	go func() {
		for {
			select {
			case <-stop:
				return
			case <-time.After(300 * time.Millisecond):
				again()
			}
		}
	}()
	return func() { close(stop) }
}

// It falls silent while it is compared with the others: that is soon noticed all the same.
func TestSearchAndSilent(t *testing.T) {
	for _, after := range []time.Duration{100, 400, 700, 900, 1100, 1500, 2000, 2500} {
		on(t, 11, true, func(t *testing.T, s *stand) {
			s.timing.search, s.each = 10*time.Minute, 40<<10
			s.servers[0].late(300 * time.Millisecond)
			s.used(5*time.Second, 9*time.Minute+58*time.Second)
			for ; s.tested(5, 0) == 0; time.Sleep(50 * time.Millisecond) {
				go s.dial()
			}
			time.Sleep(after * time.Millisecond)
			if _, server := s.now(); server.Tag() != "a" {
				return
			}
			s.servers[0].silent.Store(true)
			began := time.Now()
			for s.used(time.Second, time.Second); time.Since(began) < time.Minute; s.used(time.Second, time.Second) {
				if _, server := s.now(); server.Tag() != "a" {
					break
				}
			}
			t.Log("silent after ", after*time.Millisecond, ", left after ", time.Since(began))
			if took := time.Since(began); took > 20*time.Second {
				t.Fatal("took ", took)
			}
		})
	}
}

// Servers as good as each other: none is left for another because of a good moment of that one.
func TestSearchAmongEquals(t *testing.T) {
	moves, tests := 0, int32(0)
	for seed := range uint64(10) {
		on(t, 11, true, func(t *testing.T, s *stand) {
			s.timing.search, s.each = 10*time.Minute, 40<<10
			defer s.wander(seed, func(int) time.Duration { return 120 * time.Millisecond })()
			s.used(5*time.Second, 16*time.Hour)
			moves += len(s.moves)
			for _, one := range s.servers {
				tests += one.dials.Load()
			}
			// What the app opens itself.
			tests -= int32(16 * time.Hour / (5 * time.Second))
		})
	}
	t.Log(moves, " moves in ten days, ", float64(tests)/(10*16*6), " tests a search")
	if moves > 10 {
		t.Fatal(moves, " moves in ten days")
	}
}

// One that is faster by far is found all the same.
func TestSearchThroughNoise(t *testing.T) {
	late := 0
	for seed := range uint64(40) {
		on(t, 11, true, func(t *testing.T, s *stand) {
			s.timing.search, s.each = 10*time.Minute, 40<<10
			defer s.wander(seed, func(server int) time.Duration {
				if server == 7 {
					return 60 * time.Millisecond
				}
				return 200 * time.Millisecond
			})()
			s.used(5*time.Second, 11*time.Minute)
			if _, server := s.now(); server.Tag() != "h" {
				late++
			}
			s.used(5*time.Second, time.Hour)
			s.on("h")
		})
	}
	t.Log(late, " of 40 not at the first search")
	if late > 15 {
		t.Fatal(late, " of 40 not at the first search")
	}
}

// A server that is slow only because a large download goes through it is not compared with the others.
func TestSlowWhileBusy(t *testing.T) {
	for _, busy := range []bool{true, false} {
		on(t, 3, true, func(t *testing.T, s *stand) {
			s.used(5*time.Second, time.Minute)
			s.servers[0].late(600 * time.Millisecond)
			if busy {
				download := newTracked(500, 1<<20)
				defer s.AttachConnection(download)()
				over := make(chan struct{})
				defer close(over)
				go func() {
					for {
						select {
						case <-over:
							return
						case <-time.After(100 * time.Millisecond):
							download.meta.Download.Add(100 << 10)
						}
					}
				}()
			}
			s.used(5*time.Second, 11*time.Minute)
			if asked := s.tested(1, 0) > 0; asked == busy {
				t.Fatal("asked: ", asked)
			}
		})
	}
}

// Going over to a faster one closes nothing of the apps': what goes through the one before goes on to its end. The core's
// own connections, the DNS server's, are opened again.
func TestFasterCloses(t *testing.T) {
	on(t, 2, true, func(t *testing.T, s *stand) {
		ctx := interrupt.ContextWithIsExternalConnection(context.Background(), true)
		download, err := s.DialContext(ctx, N.NetworkTCP, M.ParseSocksaddr("example.org:443"))
		if err != nil {
			t.Fatal(err)
		}
		inner, err := s.DialContext(context.Background(), N.NetworkTCP, M.ParseSocksaddr("example.org:443"))
		if err != nil {
			t.Fatal(err)
		}
		packets := &flow{}
		defer s.AttachConnection(packets)()
		s.servers[0].late(900 * time.Millisecond)
		s.used(5*time.Second, 11*time.Minute)
		s.on("b")
		s.moved("ab!")
		if _, err := inner.Write([]byte("x")); err == nil {
			t.Fatal("the core's own connection goes on through the one before")
		}
		if _, err := download.Write([]byte("GET / HTTP/1.1\r\nHost: site\r\n\r\n")); err != nil || packets.closed.Load() {
			t.Fatal("broken off: ", err)
		}
		download.Close()
	})
}

// A move to a faster one does not hurry those that are on their way through the one before.
func TestFasterLeavesTheRest(t *testing.T) {
	on(t, 2, true, func(t *testing.T, s *stand) {
		s.dial()
		s.rested()
		s.servers[0].late(1500 * time.Millisecond)
		s.measured = time.Time{}
		s.InterfaceUpdated(context.Background())
		lost := make(chan int)
		go func() { lost <- s.used(100*time.Millisecond, 20*time.Second) }()
		if lost := <-lost; lost > 0 {
			t.Fatal(lost, " lost")
		}
		s.on("b")
	})
}

// Packets tell of a silent server as well.
func TestPackets(t *testing.T) {
	on(t, 2, false, func(t *testing.T, s *stand) {
		s.dial()
		s.rested()
		s.servers[0].fails(syscall.ECONNREFUSED)
		conn, err := s.ListenPacket(context.Background(), M.ParseSocksaddr("1.1.1.1:53"))
		if err != nil {
			t.Fatal(err)
		}
		conn.Close()
		s.on("b")
	})
}

// What went through the server that was left is closed.
func TestCloses(t *testing.T) {
	on(t, 2, false, func(t *testing.T, s *stand) {
		conn, err := s.DialContext(context.Background(), N.NetworkTCP, M.ParseSocksaddr("example.org:443"))
		if err != nil {
			t.Fatal(err)
		}
		defer s.AttachConnection(newTracked(1, 1))()
		flow := &flow{}
		defer s.AttachConnection(flow)()
		s.rested()
		s.servers[0].fails(syscall.ECONNREFUSED)
		s.dial()
		s.on("b")
		if _, err := conn.Write([]byte("x")); err == nil || !flow.closed.Load() {
			t.Fatal("still open")
		}
	})
}

// Many connections at once wait for one check, and none is lost.
func TestTogether(t *testing.T) {
	on(t, 5, false, func(t *testing.T, s *stand) {
		s.dial()
		s.rested()
		before := s.servers[1].dials.Load()
		s.servers[0].silent.Store(true)
		var lost atomic.Int32
		var all sync.WaitGroup
		for index := range 200 {
			all.Go(func() {
				time.Sleep(time.Duration(index) * 20 * time.Millisecond)
				if s.dial() != nil {
					lost.Add(1)
				}
			})
		}
		all.Wait()
		if lost.Load() > 0 {
			t.Fatal(lost.Load(), " connections lost")
		}
		s.moved("ab")
		if tests := s.tested(1, before) - 200; tests != 1 {
			t.Fatal(tests, " tests of the new one")
		}
	})
}

// Hours with a network that comes and goes and servers that fall silent at random: the server in use is left only if it
// was silent itself, and it is left soon.
func TestWorld(t *testing.T) {
	const second = time.Second
	for seed := range uint64(24) {
		on(t, 8, seed%2 == 1, func(t *testing.T, s *stand) {
			s.timing.search, s.each = 10*time.Minute, 40<<10
			var access sync.Mutex
			network, down := true, make([]time.Time, len(s.servers))
			apply := func() {
				for index, one := range s.servers {
					one.silent.Store(!network || !down[index].IsZero())
				}
			}
			over := make(chan struct{})
			var all sync.WaitGroup
			// The network goes for 1 to 60 s every few minutes; half of the time it is another one after that.
			all.Go(func() {
				random := rand.New(rand.NewPCG(seed, 1))
				for {
					select {
					case <-over:
						return
					case <-time.After(second * time.Duration(30+random.IntN(600))):
					}
					access.Lock()
					network = false
					apply()
					access.Unlock()
					time.Sleep(second * time.Duration(1+random.IntN(60)))
					access.Lock()
					network = true
					apply()
					access.Unlock()
					if random.IntN(2) == 0 {
						s.InterfaceUpdated(context.Background())
					}
				}
			})
			// The server in use falls silent for good every now and then; another one is back.
			var fell time.Time
			falls := 0
			all.Go(func() {
				random := rand.New(rand.NewPCG(seed, 2))
				for {
					select {
					case <-over:
						return
					case <-time.After(second * time.Duration(900+random.IntN(1200))):
					}
					held, _ := s.now()
					access.Lock()
					for index := range down {
						down[index] = time.Time{}
					}
					down[held] = time.Now()
					fell = time.Now()
					falls++
					apply()
					access.Unlock()
				}
			})
			moves, since := 0, time.Now()
			for began := time.Now(); time.Since(began) < 6*time.Hour; {
				held, _ := s.now()
				s.dial()
				if next, _ := s.now(); next != held {
					moves++
					access.Lock()
					was := down[held]
					access.Unlock()
					if was.IsZero() {
						t.Errorf("%d: left %s, which answered", seed, s.tags[held])
					}
				}
				access.Lock()
				if held, _ := s.now(); down[held].IsZero() || !network {
					since = time.Now()
				} else if silent := time.Since(since); silent > 5*time.Minute+20*second {
					t.Errorf("%d: silent for %v", seed, silent)
					since = time.Now()
				}
				access.Unlock()
				time.Sleep(4 * second)
			}
			close(over)
			all.Wait()
			t.Logf("%d: %d falls, %d moves, the last fall %v ago", seed, falls, moves, time.Since(fell).Round(second))
		})
	}
}

// tracked is the app's side of a connection, as the router attaches it.
type tracked struct {
	net.Conn
	meta   trafficcontrol.TrackerMetadata
	closed atomic.Bool
}

func newTracked(up, down int64) *tracked {
	t := &tracked{meta: trafficcontrol.TrackerMetadata{CreatedAt: time.Now(), Upload: new(atomic.Int64), Download: new(atomic.Int64)}}
	t.meta.Metadata.Network = N.NetworkTCP
	t.meta.Upload.Store(up)
	t.meta.Download.Store(down)
	return t
}

func (t *tracked) Metadata() *trafficcontrol.TrackerMetadata { return &t.meta }
func (t *tracked) Close() error {
	t.closed.Store(true)
	return nil
}

// flow is what the router attaches for packets that are handed over without a dial.
type flow struct{ closed atomic.Bool }

func (f *flow) Close() error {
	f.closed.Store(true)
	return nil
}
