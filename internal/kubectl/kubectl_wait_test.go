package kubectl

import "testing"

func TestIsConnectionError(t *testing.T) {
	for msg, want := range map[string]bool{
		"Unable to connect to the server: net/http: TLS handshake timeout":           true,
		`Patch "https://1.2.3.4:6443/...": http2: client connection lost`:            true,
		`error: timed out waiting for the condition on deployments/fleet-controller`: false,
		`Error from server (Forbidden): deployments.apps "rancher" is forbidden`:     false,
	} {
		if got := isConnectionError(msg); got != want {
			t.Errorf("isConnectionError(%q) = %t, want %t", msg, got, want)
		}
	}
}
