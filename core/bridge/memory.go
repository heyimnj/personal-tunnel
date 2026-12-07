package ptbridge

import (
	"fmt"
	"math"
	"runtime"
	"runtime/debug"
)

// SetGCPercent sets how much the Go heap may grow between collections. The
// extension passes its own memory limit to the core, and then the core leaves
// this at Go's default of 100 (it lowers it to 50 only when it picks the limit
// itself): a burst of traffic could double the heap before a collection, on a
// process the system ends at about 50 MiB. Returns the previous setting.
func SetGCPercent(percent int) int {
	return debug.SetGCPercent(percent)
}

// FreeMemory collects garbage and returns free memory to the system at once,
// for when the extension is close to its limit.
func FreeMemory() {
	debug.FreeOSMemory()
}

// RuntimeStats describes the Go runtime for the extension's hourly line (3.13.1,
// battery): collections so far, the live heap, what the runtime holds from the
// system, the soft limit and the share of processor time spent collecting since
// the start. A heap that sits at the limit makes Go collect without a pause.
func RuntimeStats() string {
	var stats runtime.MemStats
	runtime.ReadMemStats(&stats)
	const mib = 1024.0 * 1024.0
	limit := debug.SetMemoryLimit(-1)
	limitText := "none"
	if limit > 0 && limit < math.MaxInt64 {
		limitText = fmt.Sprintf("%.1f", float64(limit)/mib)
	}
	return fmt.Sprintf("gc=%d heap=%.1f next=%.1f sys=%.1f limit=%s gccpu=%.1f%% goroutines=%d",
		stats.NumGC, float64(stats.HeapAlloc)/mib, float64(stats.NextGC)/mib, float64(stats.Sys-stats.HeapReleased)/mib,
		limitText, stats.GCCPUFraction*100, runtime.NumGoroutine())
}
