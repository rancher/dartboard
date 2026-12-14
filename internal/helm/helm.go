/*
Copyright © 2024 SUSE LLC

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
*/

package helm

import (
	"encoding/json"
	"fmt"
	"os"
	"strings"
	"time"

	"github.com/sirupsen/logrus"

	"github.com/rancher/dartboard/internal/vendored"
)

const installAttempts = 3

// isTransient reports whether a helm error is a dropped API connection worth retrying.
func isTransient(errMsg string) bool {
	for _, s := range []string{"http2: client connection lost", "connection reset by peer", "unexpected EOF", "i/o timeout"} {
		if strings.Contains(errMsg, s) {
			return true
		}
	}

	return false
}

func Install(kubecfg, chartLocation, releaseName, namespace string, vals map[string]any, extraArgs ...string) error {
	args := []string{
		"--kubeconfig=" + kubecfg,
		"upgrade",
		"--install",
		"--namespace=" + namespace,
		releaseName,
		chartLocation,
		"--create-namespace",
	}

	if vals != nil {
		valueString := ""

		for k, v := range vals {
			jsonVal, err := json.Marshal(v)
			if err != nil {
				return err
			}

			valueString += k + "=" + string(jsonVal) + ","
		}

		args = append(args, "--set-json="+valueString)
	}

	args = append(args, extraArgs...)

	for attempt := 1; ; attempt++ {
		cmd := vendored.Command("helm", args...)

		var errStream strings.Builder

		cmd.Stdout = os.Stdout

		cmd.Stderr = &errStream
		if err := cmd.Run(); err != nil {
			if attempt < installAttempts && isTransient(errStream.String()) {
				logrus.Warnf("helm install of %q lost its API connection (attempt %d/%d), retrying", releaseName, attempt, installAttempts)
				time.Sleep(10 * time.Second)

				continue
			}

			return fmt.Errorf("%v", errStream.String())
		}

		return nil
	}
}

// UninstallIfPresent removes a Helm release from the given namespace.
// If the release does not exist, it returns nil without error.
func UninstallIfPresent(kubecfg, releaseName, namespace string) error {
	args := []string{
		"--kubeconfig=" + kubecfg,
		"uninstall",
		releaseName,
		"--namespace=" + namespace,
	}

	cmd := vendored.Command("helm", args...)

	var errStream strings.Builder

	cmd.Stdout = os.Stdout

	cmd.Stderr = &errStream
	if err := cmd.Run(); err != nil {
		errMsg := strings.TrimSpace(strings.ToLower(errStream.String()))
		if strings.Contains(errMsg, "release: not found") || strings.Contains(errMsg, "release not loaded") {
			return nil
		}

		if errMsg == "" {
			return fmt.Errorf("failed to uninstall Helm release %q in namespace %q: %v", releaseName, namespace, err)
		}

		return fmt.Errorf("failed to uninstall Helm release %q in namespace %q: %s", releaseName, namespace, errMsg)
	}

	return nil
}
