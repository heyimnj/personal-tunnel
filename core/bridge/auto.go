package ptbridge

// pt-auto (5.0 beta 8): «Автовыбор» inside the tunnel. The outbound type is in package autogroup, TunnelCore writes it
// (AutoStandbys).

import (
	"github.com/sagernet/sing-box/include"

	"personaltunnel/bridge/autogroup"
)

func init() {
	include.ExternalOutbounds = append(include.ExternalOutbounds, autogroup.Register)
}

// AutoListener is told that the tunnel has gone over to another server by itself, and whether the one it left was silent
// (or only slower). Which one it is on by then, AutoHeld says: the word may come late, of a tunnel that is over.
type AutoListener interface {
	Moved(silent bool)
}

// SetAutoListener sets who is told of it; nil: nobody.
func SetAutoListener(listener AutoListener) {
	if listener == nil {
		autogroup.OnMove(nil)
		return
	}
	autogroup.OnMove(func(_ string, _ string, silent bool) { listener.Moved(silent) })
}

// AutoHeld is the tag of the server in use, of those the tunnel chooses among; empty when it does not choose.
func AutoHeld() string { return autogroup.Held() }
