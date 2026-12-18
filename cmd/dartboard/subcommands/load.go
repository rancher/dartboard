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

package subcommands

import (
	"context"
	"errors"
	"fmt"
	"log"
	"os"
	"strconv"
	"strings"

	"github.com/rancher/dartboard/internal/dart"
	"github.com/rancher/dartboard/internal/kubectl"
	"github.com/rancher/dartboard/internal/tofu"
	cli "github.com/urfave/cli/v3"
)

// thresholdsExitError implements cli.ExitCoder so that urfave/cli propagates the exit code.
type thresholdsExitError struct {
	message string
	code    int
}

func (e *thresholdsExitError) Error() string { return e.message }
func (e *thresholdsExitError) ExitCode() int { return e.code }

// TODO: Make this command idempotent. Get count (# of resources) matching some unique identifier.
// Then rerun the appropriate script, passing in the index to leave off on.
// * Scripts need to support this type of idempotency, they currently do not
func Load(ctx context.Context, cli *cli.Command) error {
	tf, r, err := prepare(ctx, cli)
	if err != nil {
		return err
	}

	clusters, _, err := tf.ParseOutputs()
	if err != nil {
		return err
	}

	// Loading requires the kubeconfigs recorded in the deployment's tofu outputs.
	// Empty paths happen when the workspace state/config was not restored locally.
	for _, name := range []string{"tester", "upstream"} {
		cluster, ok := clusters[name]
		if !ok || cluster.Kubeconfig == "" {
			return fmt.Errorf("%s cluster output has no kubeconfig: restore the deployment's tfstate and config artifacts into the DART workspace (tofu_main_directory/terraform.tfstate.d/<workspace> and <workspace>_config), or prepare them with scripts/download-deployment-artifacts.sh", name)
		}

		if _, err := os.Stat(cluster.Kubeconfig); err != nil {
			return fmt.Errorf("%s kubeconfig %q is not readable: %w (deploy-host paths may need --rewrite-paths or a /dartboard mount)", name, cluster.Kubeconfig, err)
		}
	}

	// Refresh k6 files
	tester := clusters["tester"]
	if err := chartInstall(tester.Kubeconfig, chart{"k6-files", "tester", "k6-files"}, nil); err != nil {
		return err
	}

	var thresholdsCrossed bool

	// Create ConfigMaps and Secrets on Rancher and all the downstream clusters
	for clusterName, clusterData := range clusters {
		// NOTE: we may change the condition with 'cluster == "tester"', but better to stay on the safe side
		if clusterName != "upstream" && !strings.HasPrefix(clusterName, "downstream") {
			continue
		}

		if err := loadConfigMapAndSecrets(r, tester.Kubeconfig, clusterName, clusterData); err != nil {
			if errors.Is(err, kubectl.ErrK6ThresholdsCrossed) {
				thresholdsCrossed = true
			} else {
				return err
			}
		}
	}

	// Create Users and Roles
	if err := loadRolesAndUsers(r, tester.Kubeconfig, "upstream", clusters["upstream"]); err != nil {
		if errors.Is(err, kubectl.ErrK6ThresholdsCrossed) {
			thresholdsCrossed = true
		} else {
			return err
		}
	}
	// Create Projects
	if err := loadProjects(r, tester.Kubeconfig, "upstream", clusters["upstream"]); err != nil {
		if errors.Is(err, kubectl.ErrK6ThresholdsCrossed) {
			thresholdsCrossed = true
		} else {
			return err
		}
	}

	if thresholdsCrossed {
		return &thresholdsExitError{
			message: "WARNING: k6 thresholds were crossed, but all iterations completed",
			code:    kubectl.K6ThresholdsHaveFailed,
		}
	}

	return nil
}

func loadConfigMapAndSecrets(r *dart.Dart, kubeconfig string, clusterName string, clusterData tofu.Cluster) error {
	configMapCount := strconv.Itoa(r.TestVariables.TestConfigMaps)
	secretCount := strconv.Itoa(r.TestVariables.TestSecrets)

	envVars := map[string]string{
		"BASE_URL":         clusterData.KubernetesAddresses.Private,
		"KUBECONFIG":       clusterData.Kubeconfig,
		"CONTEXT":          clusterData.Context,
		"CONFIG_MAP_COUNT": configMapCount,
		"SECRET_COUNT":     secretCount,
	}
	tags := map[string]string{
		"cluster":    clusterName,
		"test":       "create_k8s_resources.js",
		"ConfigMaps": configMapCount,
		"Secrets":    secretCount,
	}

	log.Printf("Load resources on cluster %q (#ConfigMaps: %s, #Secrets: %s)\n", clusterName, configMapCount, secretCount)

	if err := kubectl.K6run(kubeconfig, "generic/create_k8s_resources.js", envVars, tags, true, clusterData.KubernetesAddresses.Tunnel, false); err != nil {
		return fmt.Errorf("failed loading ConfigMaps and Secrets on cluster %q: %w", clusterName, err)
	}

	return nil
}

func loadRolesAndUsers(r *dart.Dart, kubeconfig string, clusterName string, clusterData tofu.Cluster) error {
	roleCount := strconv.Itoa(r.TestVariables.TestRoles)
	userCount := strconv.Itoa(r.TestVariables.TestUsers)

	clusterAdd, err := getAppAddressFor(clusterData)
	if err != nil {
		return fmt.Errorf("failed loading Roles and Users on cluster %q: %w", clusterName, err)
	}

	envVars := map[string]string{
		"BASE_URL":      clusterAdd.Public.HTTPSURL,
		"USERNAME":      "admin",
		"PASSWORD":      r.ChartVariables.AdminPassword,
		"USER_PASSWORD": r.ChartVariables.UserPassword,
		"ROLE_COUNT":    roleCount,
		"USER_COUNT":    userCount,
	}
	tags := map[string]string{
		"cluster": clusterName,
		"test":    "create_roles_users.mjs",
		"Roles":   roleCount,
		"Users":   userCount,
	}

	log.Printf("Load resources on cluster %q (#Roles: %s, #Users: %s)\n", clusterName, roleCount, userCount)

	if err := kubectl.K6run(kubeconfig, "generic/create_roles_users.js", envVars, tags, true, clusterAdd.Local.HTTPSURL, false); err != nil {
		return fmt.Errorf("failed loading Roles and Users on cluster %q: %w", clusterName, err)
	}

	return nil
}

func loadProjects(r *dart.Dart, kubeconfig string, clusterName string, clusterData tofu.Cluster) error {
	projectCount := strconv.Itoa(r.TestVariables.TestProjects)

	clusterAdd, err := getAppAddressFor(clusterData)
	if err != nil {
		return fmt.Errorf("failed loading Projects on cluster %q: %w", clusterName, err)
	}

	envVars := map[string]string{
		"BASE_URL":      clusterAdd.Public.HTTPSURL,
		"USERNAME":      "admin",
		"PASSWORD":      r.ChartVariables.AdminPassword,
		"PROJECT_COUNT": projectCount,
	}
	tags := map[string]string{
		"cluster":  clusterName,
		"test":     "create_projects.mjs",
		"Projects": projectCount,
	}

	log.Printf("Load resources on cluster %q (#Projects: %s)\n", clusterName, projectCount)

	if err := kubectl.K6run(kubeconfig, "generic/create_projects.js", envVars, tags, true, clusterAdd.Local.HTTPSURL, false); err != nil {
		return fmt.Errorf("failed loading Projects on cluster %q: %w", clusterName, err)
	}

	return nil
}
