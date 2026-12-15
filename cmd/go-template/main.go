// Command go-template is the entrypoint for the CLI.
package main

import (
	"context"
	"os"
	"os/signal"
	"syscall"

	"github.com/justanotherspy/go-template/internal/cli"
)

// Build information. Populated at release time via -ldflags by GoReleaser
// (see .goreleaser.yaml); `just build` sets only the version. Left at their
// zero values, the version command falls back to the module build info.
var (
	version string
	commit  string
	date    string
)

func main() {
	os.Exit(run())
}

// run is main without os.Exit, so that deferred calls run before the process
// exits.
func run() int {
	// Cancel the root context on Ctrl-C / SIGTERM so long-running commands can
	// shut down cleanly; stop() restores the default signal behavior. On
	// Windows, os.Interrupt covers Ctrl-C and Ctrl-Break, and closing the
	// console, logging off or shutting down arrive as SIGTERM.
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	return cli.Execute(ctx, cli.BuildInfo{Version: version, Commit: commit, Date: date})
}
