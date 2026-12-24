package ptbridge

import (
	"runtime"
	"testing"
)

// The metric's name is Go's: a new version that renames it would silently switch the
// extension's watch over the collector off.
func TestGCSeconds(t *testing.T) {
	before := GCSeconds()
	garbage := make([][]byte, 0, 4096)
	for range 20 {
		garbage = garbage[:0]
		for range 4096 {
			garbage = append(garbage, make([]byte, 1024))
		}
		runtime.GC()
	}
	runtime.KeepAlive(garbage)
	if after := GCSeconds(); after <= before {
		t.Fatalf("collections took no time: %v, then %v", before, after)
	}
}
