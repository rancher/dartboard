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

	"github.com/rancher/dartboard/internal/vendored"
)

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

	cmd := vendored.Command("helm", args...)

	var errStream strings.Builder

	cmd.Stdout = os.Stdout

	cmd.Stderr = &errStream
	if err := cmd.Run(); err != nil {
		return fmt.Errorf("%v", errStream.String())
	}

	return nil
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

// DeployedChart returns the chart ("name-version") of a release in the given
// namespace, or "" if the release does not exist.
func DeployedChart(kubecfg, releaseName, namespace string) (string, error) {
	cmd := vendored.Command("helm", "--kubeconfig="+kubecfg, "list", "--namespace="+namespace,
		"--filter=^"+releaseName+"$", "--output=json")

	var out, errStream strings.Builder

	cmd.Stdout = &out
	cmd.Stderr = &errStream

	if err := cmd.Run(); err != nil {
		return "", fmt.Errorf("helm list %q: %v: %s", releaseName, err, errStream.String())
	}

	var releases []struct {
		Chart string `json:"chart"`
	}
	if err := json.Unmarshal([]byte(out.String()), &releases); err != nil {
		return "", fmt.Errorf("parsing helm list output: %w", err)
	}

	if len(releases) == 0 {
		return "", nil
	}

	return releases[0].Chart, nil
}
