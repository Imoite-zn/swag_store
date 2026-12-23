package api

import (
	"sync"
	"time"
)

// limiter counts attempts per key in fixed windows. Counts are per process, so
// running several servers multiplies the limits.
type limiter struct {
	mu     sync.Mutex
	window time.Duration
	start  time.Time
	counts map[string]int
}

func newLimiter(window time.Duration) *limiter {
	return &limiter{window: window, start: time.Now(), counts: map[string]int{}}
}

// take records an attempt and reports whether it's within max.
func (l *limiter) take(key string, max int) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	if time.Since(l.start) > l.window {
		l.start = time.Now()
		clear(l.counts)
	}
	l.counts[key]++
	return l.counts[key] <= max
}

func (l *limiter) reset(key string) {
	l.mu.Lock()
	defer l.mu.Unlock()
	delete(l.counts, key)
}
