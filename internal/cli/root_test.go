package cli

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"log/slog"
	"os"
	"path/filepath"
	"runtime/debug"
	"strings"
	"testing"

	"github.com/spf13/cobra"
)

// run executes the CLI in-process with args and returns its exit code and
// captured output.
func run(t *testing.T, info BuildInfo, args ...string) (code int, stdout, stderr string) {
	t.Helper()
	var out, errOut bytes.Buffer
	code = execute(t.Context(), info, args, &out, &errOut)
	return code, out.String(), errOut.String()
}

func TestVersionCommand(t *testing.T) {
	code, out, _ := run(t, BuildInfo{Version: "1.2.3", Commit: "abc1234", Date: "2026-01-01"}, "version")
	if code != 0 {
		t.Fatalf("version exited %d", code)
	}
	for _, want := range []string{"go-template 1.2.3", "abc1234", "2026-01-01"} {
		if !strings.Contains(out, want) {
			t.Errorf("version output missing %q\ngot:\n%s", want, out)
		}
	}
}

func TestRootHelp(t *testing.T) {
	code, out, _ := run(t, BuildInfo{}, "--help")
	if code != 0 {
		t.Fatalf("--help exited %d", code)
	}
	if !strings.Contains(out, "go-template") {
		t.Errorf("help output missing command name\ngot:\n%s", out)
	}
}

func TestUnknownCommandFails(t *testing.T) {
	code, _, errOut := run(t, BuildInfo{}, "definitely-not-a-command")
	if code == 0 {
		t.Fatal("unknown command exited 0")
	}
	if !strings.Contains(errOut, "unknown command") {
		t.Errorf("stderr missing %q\ngot:\n%s", "unknown command", errOut)
	}
}

// isolateConfig keeps the developer's own config file and GO_TEMPLATE_*
// variables out of a test.
func isolateConfig(t *testing.T) {
	t.Helper()
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())
	t.Setenv("GO_TEMPLATE_LOG_LEVEL", "")
	t.Setenv("GO_TEMPLATE_LOG_FORMAT", "")
	t.Setenv("GO_TEMPLATE_VERBOSE", "")
}

func TestCanceledContextReportsAborted(t *testing.T) {
	isolateConfig(t)
	ctx, cancel := context.WithCancel(t.Context())
	cancel()

	// A command that honors cancellation returns the context's error, the
	// way a long-running command does after Ctrl-C.
	root := NewRootCmd(BuildInfo{})
	root.AddCommand(&cobra.Command{
		Use: "wait",
		RunE: func(cmd *cobra.Command, _ []string) error {
			<-cmd.Context().Done()
			return fmt.Errorf("waiting: %w", cmd.Context().Err())
		},
	})

	var out, errOut bytes.Buffer
	code := runCommand(ctx, root, []string{"wait"}, &out, &errOut)
	if code != 1 {
		t.Errorf("exit code = %d, want 1", code)
	}
	if got := errOut.String(); got != "aborted\n" {
		t.Errorf("stderr = %q, want %q", got, "aborted\n")
	}
}

func TestCommandErrorIsReported(t *testing.T) {
	isolateConfig(t)
	root := NewRootCmd(BuildInfo{})
	root.AddCommand(&cobra.Command{
		Use:  "fail",
		RunE: func(*cobra.Command, []string) error { return errors.New("boom") },
	})

	var out, errOut bytes.Buffer
	code := runCommand(t.Context(), root, []string{"fail"}, &out, &errOut)
	if code != 1 {
		t.Errorf("exit code = %d, want 1", code)
	}
	if !strings.Contains(errOut.String(), "error: boom") {
		t.Errorf("stderr = %q, want it to contain %q", errOut.String(), "error: boom")
	}
}

func TestConfigPrecedence(t *testing.T) {
	isolateConfig(t)

	cfg := filepath.Join(t.TempDir(), "config.yaml")
	if err := os.WriteFile(cfg, []byte("log:\n  level: debug\n  format: json\n"), 0o600); err != nil {
		t.Fatal(err)
	}

	tests := []struct {
		name      string
		env       map[string]string
		args      []string
		wantDebug bool
		wantJSON  bool
	}{
		{name: "defaults", args: []string{"version"}},
		{name: "config file", args: []string{"--config", cfg, "version"}, wantDebug: true, wantJSON: true},
		{
			name: "env beats config file",
			env:  map[string]string{"GO_TEMPLATE_LOG_LEVEL": "error"},
			args: []string{"--config", cfg, "version"}, wantJSON: true,
		},
		{
			name: "flag beats env",
			env:  map[string]string{"GO_TEMPLATE_LOG_FORMAT": "json"},
			args: []string{"--log-format", "text", "--log-level", "debug", "version"}, wantDebug: true,
		},
		{name: "verbose forces debug", args: []string{"--verbose", "--log-level", "error", "version"}, wantDebug: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			for k, v := range tt.env {
				t.Setenv(k, v)
			}
			code, _, errOut := run(t, BuildInfo{Version: "test"}, tt.args...)
			if code != 0 {
				t.Fatalf("exited %d\nstderr:\n%s", code, errOut)
			}
			if got := strings.Contains(errOut, "configuration loaded"); got != tt.wantDebug {
				t.Errorf("debug logging = %v, want %v\nstderr:\n%s", got, tt.wantDebug, errOut)
			}
			if tt.wantDebug {
				if got := strings.HasPrefix(errOut, "{"); got != tt.wantJSON {
					t.Errorf("json logging = %v, want %v\nstderr:\n%s", got, tt.wantJSON, errOut)
				}
			}
		})
	}
}

func TestMissingExplicitConfigFails(t *testing.T) {
	code, _, errOut := run(t, BuildInfo{}, "--config", filepath.Join(t.TempDir(), "nope.yaml"), "version")
	if code == 0 {
		t.Fatal("missing --config file exited 0")
	}
	if !strings.Contains(errOut, "read config") {
		t.Errorf("stderr missing %q\ngot:\n%s", "read config", errOut)
	}
}

func TestDefaultConfigFile(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)

	got, err := defaultConfigFile()
	if err != nil {
		t.Fatal(err)
	}
	if want := filepath.Join(dir, "go-template", "config.yaml"); got != want {
		t.Errorf("defaultConfigFile() = %q, want %q", got, want)
	}

	// A relative XDG_CONFIG_HOME is invalid per the XDG spec and is ignored.
	t.Setenv("XDG_CONFIG_HOME", "relative/dir")
	if got, err := defaultConfigFile(); err == nil && strings.HasPrefix(got, "relative") {
		t.Errorf("relative XDG_CONFIG_HOME was honored: %q", got)
	}
}

func TestParseLevel(t *testing.T) {
	tests := []struct {
		in   string
		want slog.Level
	}{
		{"debug", slog.LevelDebug},
		{"  DEBUG\t", slog.LevelDebug},
		{"info", slog.LevelInfo},
		{"warn", slog.LevelWarn},
		{"warning", slog.LevelWarn},
		{"error", slog.LevelError},
		{"", slog.LevelInfo},
		{"bogus", slog.LevelInfo},
	}
	for _, tt := range tests {
		if got := parseLevel(tt.in); got != tt.want {
			t.Errorf("parseLevel(%q) = %v, want %v", tt.in, got, tt.want)
		}
	}
}

func TestResolveBuildInfo(t *testing.T) {
	installed := &debug.BuildInfo{
		Main: debug.Module{Version: "v1.4.0"},
		Settings: []debug.BuildSetting{
			{Key: "vcs.revision", Value: "0123456789abcdef0123"},
			{Key: "vcs.time", Value: "2026-02-03T04:05:06Z"},
		},
	}

	tests := []struct {
		name string
		info BuildInfo
		bi   *debug.BuildInfo
		want BuildInfo
	}{
		{
			name: "ldflags win",
			info: BuildInfo{Version: "1.0.0", Commit: "abc", Date: "2026-01-01"},
			bi:   installed,
			want: BuildInfo{Version: "1.0.0", Commit: "abc", Date: "2026-01-01"},
		},
		{
			name: "a build from a tagged checkout fills the gaps",
			bi:   installed,
			want: BuildInfo{Version: "v1.4.0", Commit: "0123456789ab", Date: "2026-02-03T04:05:06Z"},
		},
		{
			name: "devel build keeps dev",
			bi:   &debug.BuildInfo{Main: debug.Module{Version: "(devel)"}},
			want: BuildInfo{Version: "dev", Commit: "none", Date: "unknown"},
		},
		{
			name: "no build info",
			want: BuildInfo{Version: "dev", Commit: "none", Date: "unknown"},
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := resolveBuildInfo(tt.info, tt.bi); got != tt.want {
				t.Errorf("resolveBuildInfo() = %+v, want %+v", got, tt.want)
			}
		})
	}
}
