package subcommands

import (
	"strings"
	"testing"
)

func TestValidateUserPassword(t *testing.T) {
	for _, tc := range []struct {
		pw      string
		wantErr bool
	}{
		{"", true},
		{strings.Repeat("a", 11), true},
		{strings.Repeat("a", 12), false},
	} {
		err := validateUserPassword(tc.pw)
		if (err != nil) != tc.wantErr {
			t.Errorf("len %d: err = %v, wantErr %v", len(tc.pw), err, tc.wantErr)
		}
	}
}
