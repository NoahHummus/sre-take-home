package main

import (
	"fmt"
	"log"
	"net/http"
	"strconv"
	"time"

	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promhttp"
)

// Define some simple prometheus metrics tracking http requests
var (
	httpRequestsTotal = prometheus.NewCounterVec(
		prometheus.CounterOpts{
			Name: "http_requests_total",
			Help: "Total number of HTTP requests.",
		},
		[]string{"method", "path", "status"},
	)

	httpRequestDuration = prometheus.NewHistogramVec(
		prometheus.HistogramOpts{
			Name:    "http_request_duration_seconds",
			Help:    "Duration of HTTP requests in seconds.",
			Buckets: prometheus.DefBuckets,
		},
		[]string{"method", "path"},
	)
)

func init() {
	prometheus.MustRegister(httpRequestsTotal, httpRequestDuration)
}

// statusRecorder wraps http.ResponseWriter to capture the status code.
type statusRecorder struct {
	http.ResponseWriter
	status int
}

func (r *statusRecorder) WriteHeader(code int) {
	r.status = code
	r.ResponseWriter.WriteHeader(code)
}

// instrument wraps a handler and records request count and duration.
// route is used as the "path" label instead of r.URL.Path so that arbitrary
// URLs hitting a catch-all handler don't create unbounded label cardinality.
func instrument(route string, next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		rec := &statusRecorder{ResponseWriter: w, status: http.StatusOK}

		next(rec, r)

		httpRequestDuration.WithLabelValues(r.Method, route).Observe(time.Since(start).Seconds())
		httpRequestsTotal.WithLabelValues(r.Method, route, strconv.Itoa(rec.status)).Inc()
	}
}

const (
	bgColor     = "thisShouldFail"
	appAddr     = ":8080"
	metricsAddr = ":9091"
)

// newAppMux serves the public site. It deliberately has no /metrics route.
func newAppMux() *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("/", instrument("/", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintf(w, `<!DOCTYPE html>
<html>
<head><title>Welcome!</title></head>
<body style="background:%s; color:white; font-family:sans-serif; text-align:center; padding-top:20vh;">
  <h1>Welcome! This is a fully functional web application full of many wonderful features and functionality! Look at the colored background!</h1>
</body>
</html>`, bgColor)
	}))
	return mux
}

// newMetricsMux serves Prometheus metrics on the internal port.
func newMetricsMux() *http.ServeMux {
	mux := http.NewServeMux()
	mux.Handle("/metrics", promhttp.Handler())
	return mux
}

func main() {
	// If either server stops, exit so the container restarts instead of running half-broken.
	go func() {
		log.Fatal(http.ListenAndServe(metricsAddr, newMetricsMux()))
	}()
	log.Fatal(http.ListenAndServe(appAddr, newAppMux()))
}
