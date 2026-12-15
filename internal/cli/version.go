package cli

import (
	"fmt"
	"runtime"
	"runtime/debug"

	"github.com/spf13/cobra"
)

func newVersionCmd(info BuildInfo) *cobra.Command {
	return &cobra.Command{
		Use:   "version",
		Short: "Print version information",
		Args:  cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			bi, _ := debug.ReadBuildInfo()
			resolved := resolveBuildInfo(info, bi)
			loggerFrom(cmd.Context()).Debug("printing version information", "version", resolved.Version)

			out := cmd.OutOrStdout()
			fmt.Fprintf(out, "%s %s\n", appName, resolved.Version)
			fmt.Fprintf(out, "  commit:  %s\n", resolved.Commit)
			fmt.Fprintf(out, "  built:   %s\n", resolved.Date)
			fmt.Fprintf(out, "  go:      %s\n", runtime.Version())
			fmt.Fprintf(out, "  os/arch: %s/%s\n", runtime.GOOS, runtime.GOARCH)
			return nil
		},
	}
}

// resolveBuildInfo fills in whatever -ldflags left unset from the module build
// info embedded by the Go toolchain. A release build sets every field with
// -ldflags and passes through untouched. A `go build` in a checkout (what
// `just build` runs) embeds the VCS revision and time, and from Go 1.24 a
// version derived from the tag; `go install …@v1.2.3` embeds only the module
// version, so commit and date stay "none" and "unknown".
func resolveBuildInfo(info BuildInfo, bi *debug.BuildInfo) BuildInfo {
	if info.Version == "" {
		info.Version = "dev"
	}
	if info.Commit == "" {
		info.Commit = "none"
	}
	if info.Date == "" {
		info.Date = "unknown"
	}
	if bi == nil {
		return info
	}

	if info.Version == "dev" && bi.Main.Version != "" && bi.Main.Version != "(devel)" {
		info.Version = bi.Main.Version
	}
	for _, s := range bi.Settings {
		switch s.Key {
		case "vcs.revision":
			if info.Commit == "none" && s.Value != "" {
				info.Commit = s.Value[:min(len(s.Value), 12)]
			}
		case "vcs.time":
			if info.Date == "unknown" && s.Value != "" {
				info.Date = s.Value
			}
		}
	}
	return info
}
