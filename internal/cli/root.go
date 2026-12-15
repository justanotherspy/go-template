// Package cli wires up the command tree for the application.
//
// The command tree is built fresh by NewRootCmd: every command closes over its
// own options and its own *viper.Viper, so nothing here is package-level
// mutable state. That keeps commands safe to construct more than once (tests,
// doc generation) and makes configuration precedence easy to reason about.
package cli

import (
	"context"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log/slog"
	"os"
	"path/filepath"
	"strings"

	"github.com/spf13/cobra"
	"github.com/spf13/viper"
)

const (
	// appName is the binary name and the name of the per-user config directory.
	appName = "go-template"
	// envPrefix prefixes every environment variable the CLI reads, e.g.
	// GO_TEMPLATE_LOG_LEVEL for the log.level key.
	envPrefix = "GO_TEMPLATE"
	// configFileName is the file looked up inside the config directory.
	configFileName = "config.yaml"
)

// BuildInfo carries version metadata injected at build time with -ldflags (see
// .goreleaser.yaml, and the justfile's build recipe for the version). Empty or
// "dev" values are filled in from the build info the Go toolchain embeds.
type BuildInfo struct {
	Version string
	Commit  string
	Date    string
}

// rootOptions holds the values bound to the root command's persistent flags.
type rootOptions struct {
	configFile string
	verbose    bool
	logLevel   string
	logFormat  string
}

// NewRootCmd returns the fully wired root command. Execute runs it; cmd/gen-docs
// uses it to render shell completions and man pages.
func NewRootCmd(info BuildInfo) *cobra.Command {
	opts := &rootOptions{}
	v := viper.New()

	cmd := &cobra.Command{
		Use:           appName,
		Short:         "A starter Go CLI",
		Long:          appName + " is a starter template for building Go command-line applications.",
		SilenceUsage:  true,
		SilenceErrors: true,
		PersistentPreRunE: func(cmd *cobra.Command, _ []string) error {
			if err := loadConfig(cmd, v, opts.configFile); err != nil {
				return err
			}

			// Build the logger from the resolved config, make it the process
			// default (so libraries that log through slog follow it), and stash
			// it on the command context so subcommands share it.
			logger := newLogger(cmd.ErrOrStderr(), v)
			slog.SetDefault(logger)
			cmd.SetContext(withLogger(cmd.Context(), logger))

			logger.Debug("configuration loaded",
				"config_file", v.ConfigFileUsed(),
				"log_level", v.GetString("log.level"),
				"log_format", v.GetString("log.format"),
			)
			return nil
		},
		RunE: func(cmd *cobra.Command, _ []string) error {
			return cmd.Help()
		},
	}

	pf := cmd.PersistentFlags()
	pf.StringVar(&opts.configFile, "config", "", "config file (default "+defaultConfigHint()+")")
	pf.BoolVarP(&opts.verbose, "verbose", "v", false, "enable verbose (debug) logging")
	pf.StringVar(&opts.logLevel, "log-level", "info", "log level: debug, info, warn, error")
	pf.StringVar(&opts.logFormat, "log-format", "text", "log format: text or json")

	cmd.AddCommand(newVersionCmd(info))

	return cmd
}

// loadConfig feeds v from, in order of precedence: explicitly set flags,
// GO_TEMPLATE_* environment variables, the config file, and the flag defaults.
// Nested keys map to environment variables with "." and "-" replaced by "_"
// (log.level -> GO_TEMPLATE_LOG_LEVEL).
//
// An explicit --config file must exist. The default file is optional: a
// missing file, or a platform with no user config directory, is not an error.
func loadConfig(cmd *cobra.Command, v *viper.Viper, explicit string) error {
	v.SetEnvPrefix(envPrefix)
	v.SetEnvKeyReplacer(strings.NewReplacer(".", "_", "-", "_"))
	v.AutomaticEnv()

	flags := cmd.Flags()
	for key, flag := range map[string]string{
		"verbose":    "verbose",
		"log.level":  "log-level",
		"log.format": "log-format",
	} {
		if err := v.BindPFlag(key, flags.Lookup(flag)); err != nil {
			return fmt.Errorf("bind --%s: %w", flag, err)
		}
	}

	path := explicit
	if path == "" {
		if path = existingDefaultConfigFile(); path == "" {
			return nil
		}
	}

	v.SetConfigFile(path)
	if err := v.ReadInConfig(); err != nil {
		return fmt.Errorf("read config %s: %w", path, err)
	}
	return nil
}

// existingDefaultConfigFile returns the default config file, or "" when there
// is none to read: no user config directory, or no file in it. Any other stat
// error returns the path, so that reading it reports the real problem.
func existingDefaultConfigFile() string {
	path, err := defaultConfigFile()
	if err != nil {
		return ""
	}
	if _, err := os.Stat(path); errors.Is(err, fs.ErrNotExist) {
		return ""
	}
	return path
}

// defaultConfigFile returns <dir>/go-template/config.yaml, where dir is
// $XDG_CONFIG_HOME when it is set to an absolute path (on every OS, so that
// people who keep dotfiles in ~/.config on macOS get what they expect) and
// os.UserConfigDir otherwise: ~/.config on Linux, ~/Library/Application Support
// on macOS, %AppData% on Windows.
func defaultConfigFile() (string, error) {
	if dir := os.Getenv("XDG_CONFIG_HOME"); dir != "" && filepath.IsAbs(dir) {
		return filepath.Join(dir, appName, configFileName), nil
	}
	dir, err := os.UserConfigDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, appName, configFileName), nil
}

// defaultConfigHint is the default config path as shown in --help. It is kept
// platform-neutral so generated docs do not depend on who ran gen-docs, and
// free of angle brackets, which the man page renderer drops as HTML.
func defaultConfigHint() string {
	return appName + "/" + configFileName + " in the user config directory"
}

// Execute builds the root command, runs it under ctx (which carries OS-signal
// cancellation from main) and returns the process exit code.
func Execute(ctx context.Context, info BuildInfo) int {
	return execute(ctx, info, os.Args[1:], os.Stdout, os.Stderr)
}

// execute is Execute with its inputs and outputs made explicit for tests.
func execute(ctx context.Context, info BuildInfo, args []string, stdout, stderr io.Writer) int {
	return runCommand(ctx, NewRootCmd(info), args, stdout, stderr)
}

// runCommand executes cmd under ctx and maps its error to an exit code. A command
// that returns the context's error after an interrupt is reported as aborted,
// not as a failure with a message.
func runCommand(ctx context.Context, cmd *cobra.Command, args []string, stdout, stderr io.Writer) int {
	cmd.SetArgs(args)
	cmd.SetOut(stdout)
	cmd.SetErr(stderr)

	if err := cmd.ExecuteContext(ctx); err != nil {
		if errors.Is(err, context.Canceled) {
			fmt.Fprintln(stderr, "aborted")
		} else {
			fmt.Fprintln(stderr, "error:", err)
		}
		return 1
	}
	return 0
}
