package dart

import (
	"os"
	"path/filepath"
	"testing"
)

func TestRancherDevSettingsDefault(t *testing.T) {
	for content, want := range map[string]bool{
		"chart_variables: {}\n":                             true,
		"chart_variables:\n  rancher_dev_settings: false\n": false,
	} {
		path := filepath.Join(t.TempDir(), "dart.yaml")
		if err := os.WriteFile(path, []byte(content), 0o600); err != nil {
			t.Fatal(err)
		}

		d, err := Parse(path)
		if err != nil {
			t.Fatal(err)
		}

		if d.ChartVariables.RancherDevSettings != want {
			t.Errorf("%q: RancherDevSettings = %v, want %v", content, d.ChartVariables.RancherDevSettings, want)
		}
	}
}
