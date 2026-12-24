package ptbridge

import (
	"fmt"
	"math"
	"runtime"
	"runtime/debug"
	"runtime/metrics"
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

// GCSeconds is the processor time spent collecting garbage since the start, by the
// runtime's own estimate (4.0.5). The extension compares two readings: collections
// that take a fifth of a processor or more mean a heap pressed against the limit,
// which no amount of traffic explains.
func GCSeconds() float64 {
	sample := []metrics.Sample{{Name: gcSecondsMetric}}
	metrics.Read(sample)
	if sample[0].Value.Kind() != metrics.KindFloat64 {
		return 0
	}
	return sample[0].Value.Float64()
}

const gcSecondsMetric = "/cpu/classes/gc/total:cpu-seconds"

// RuntimeStats describes the Go runtime for the extension's hourly line (3.13.1,
// battery): collections so far and the processor time they took, the heap, what the
// runtime holds from the system and the soft limit. A heap that sits at the limit
// makes Go collect without a pause. 4.0.5: also what the difference between the heap
// and the whole is made of — goroutine stacks and memory freed but not given back —
// instead of a share of processor time that always read 0.0 %.
func RuntimeStats() string {
	var stats runtime.MemStats
	runtime.ReadMemStats(&stats)
	const mib = 1024.0 * 1024.0
	limit := debug.SetMemoryLimit(-1)
	limitText := "none"
	if limit > 0 && limit < math.MaxInt64 {
		limitText = fmt.Sprintf("%.1f", float64(limit)/mib)
	}
	return fmt.Sprintf("gc=%d gcsec=%.1f heap=%.1f next=%.1f stack=%.1f idle=%.1f sys=%.1f limit=%s goroutines=%d",
		stats.NumGC, GCSeconds(), float64(stats.HeapAlloc)/mib, float64(stats.NextGC)/mib, float64(stats.StackSys)/mib,
		float64(stats.HeapIdle-stats.HeapReleased)/mib, float64(stats.Sys-stats.HeapReleased)/mib, limitText, runtime.NumGoroutine())
}
