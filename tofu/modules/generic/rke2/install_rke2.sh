#!/usr/bin/env bash

set -xe

arch=`uname -m | sed -e 's/x86_64/amd64/' -e 's/aarch64/arm64/'`
mkdir -p /tmp/rke2-artifacts

verify_sha256_from_manifest() {
  local archive="$1"
  local checksums_file="$2"
  local expected actual

  expected=$(awk -v archive="$${archive}" '$2 == archive { print $1; exit }' "$${checksums_file}")
  if [ -z "$${expected}" ]; then
    echo "SHA256 verification FAILED for $${archive}: no matching entry in $${checksums_file}" >&2
    exit 1
  fi

  if command -v sha256sum >/dev/null 2>&1; then
    actual=$(sha256sum "$${archive}" | awk '{print $1}')
  elif command -v shasum >/dev/null 2>&1; then
    actual=$(shasum -a 256 "$${archive}" | awk '{print $1}')
  else
    echo "No SHA256 tool found (expected sha256sum or shasum)" >&2
    exit 1
  fi

  if [[ "$${actual}" == "$${expected}" ]]; then
    echo "SHA256 verification succeeded for $${archive}"
  else
    echo "SHA256 verification FAILED for $${archive}" >&2
    exit 1
  fi
}

pushd /tmp/rke2-artifacts
  version=$(echo "${distro_version}" | sed 's/+/%2B/g')
  # bounded so a stalled transfer fails the apply instead of hanging it; -c resumes on retry
  wget_opts="-c --timeout=60 --tries=5 --waitretry=10 --retry-connrefused"
  wget $wget_opts https://prime.ribs.rancher.io/rke2/"$version"/rke2-images-core.linux-"$arch".tar.gz
  wget $wget_opts https://prime.ribs.rancher.io/rke2/"$version"/rke2-images-canal.linux-"$arch".tar.gz
  wget $wget_opts https://prime.ribs.rancher.io/rke2/"$version"/rke2-images-calico.linux-"$arch".tar.gz
  wget $wget_opts https://prime.ribs.rancher.io/rke2/"$version"/rke2.linux-"$arch".tar.gz
  wget $wget_opts https://prime.ribs.rancher.io/rke2/"$version"/sha256sum-"$arch".txt
  verify_sha256_from_manifest "rke2-images-core.linux-$arch.tar.gz" "sha256sum-$arch.txt"
  verify_sha256_from_manifest "rke2-images-canal.linux-$arch.tar.gz" "sha256sum-$arch.txt"
  verify_sha256_from_manifest "rke2-images-calico.linux-$arch.tar.gz" "sha256sum-$arch.txt"
  verify_sha256_from_manifest "rke2.linux-$arch.tar.gz" "sha256sum-$arch.txt"
popd

# use data disk if available (see mount_ephemeral.sh)
if [ -d /data ]; then
  mkdir -p /data/rancher
  ln -sf /data/rancher /var/lib/rancher
fi

# https://docs.rke2.io/known_issues/#networkmanager
if systemctl status NetworkManager; then
  cat >/etc/NetworkManager/conf.d/rke2-canal.conf <<EOF
[keyfile]
unmanaged-devices=interface-name:cali*;interface-name:flannel*
EOF
  systemctl reload NetworkManager
fi

# https://docs.rke2.io/known_issues/#wicked
cat >/etc/sysctl.d/90-rke2.conf <<EOF
net.ipv4.conf.all.forwarding=1
net.ipv6.conf.all.forwarding=1
EOF

# pre-shared secrets
mkdir -p /var/lib/rancher/rke2/server/tls/
cat >/var/lib/rancher/rke2/server/tls/client-ca.key <<EOF
${client_ca_key}
EOF
cat >/var/lib/rancher/rke2/server/tls/client-ca.crt <<EOF
${client_ca_cert}
EOF
cat >/var/lib/rancher/rke2/server/tls/server-ca.key <<EOF
${server_ca_key}
EOF
cat >/var/lib/rancher/rke2/server/tls/server-ca.crt <<EOF
${server_ca_cert}
EOF
cat >/var/lib/rancher/rke2/server/tls/request-header-ca.key <<EOF
${request_header_ca_key}
EOF
cat >/var/lib/rancher/rke2/server/tls/request-header-ca.crt <<EOF
${request_header_ca_cert}
EOF

mkdir -p /etc/rancher/rke2/
cat >/etc/rancher/rke2/config.yaml <<EOF
%{ if server_url != null }
server: ${jsonencode(server_url)}
%{ endif ~}
%{ if token != null }
token: ${jsonencode(token)}
%{ endif ~}
%{ for label in labels ~}
node-label: ${label.key}=${label.value}
%{ endfor ~}
%{ for taint in taints ~}
node-taint: ${taint.key}=${taint.value}:${taint.effect}
%{ endfor ~}
tls-san:
%{ for san in sans ~}
  - ${jsonencode(san)}
%{ endfor ~}
kubelet-arg:
- "--config=/etc/rancher/rke2/kubelet-custom.config"
%{ if datastore_endpoint != null ~}
datastore-endpoint: "${datastore_endpoint}"
%{ endif ~}
kube-controller-manager-arg: "node-cidr-mask-size=${node_cidr_mask_size}"
system-default-registry: registry.rancher.com
EOF

cat > /etc/rancher/rke2/kubelet-custom.config <<EOF
apiVersion: kubelet.config.k8s.io/v1beta1
kind: KubeletConfiguration
maxPods: ${max_pods}
EOF

cat > /etc/sysctl.d/99-neigh.conf <<EOF
net.ipv4.neigh.default.gc_thresh3 = 4096
net.ipv4.neigh.default.gc_thresh2 = 2048
net.ipv4.neigh.default.gc_thresh1 = 1024
EOF
sysctl -p /etc/sysctl.d/99-neigh.conf

cat > /etc/sysctl.d/99-inotify.conf <<EOF
fs.inotify.max_user_instances = 8192
fs.inotify.max_user_watches = 524288
EOF
sysctl -p /etc/sysctl.d/99-inotify.conf

# can be used for longhorn or rancher/local-path-provisioner
if [ -f /etc/os-release ]; then
  . /etc/os-release
fi

if [ "$${ID}" == "sl-micro" ]; then
  if [ -d /data ]; then
    mkdir -p /data/storage
  fi
else
  mkdir -p /data/storage
fi

cat >>/root/.bash_profile <<EOF
export PATH=\$PATH:/var/lib/rancher/rke2/bin/
export KUBECONFIG=/etc/rancher/rke2/rke2.yaml
EOF

cat >>/root/.bashrc <<EOF
export PATH=\$PATH:/var/lib/rancher/rke2/bin/
export KUBECONFIG=/etc/rancher/rke2/rke2.yaml
EOF

if [[ "${distro_version}" == *"+k3s"* ]]; then
  echo "ERROR: distro_version ${distro_version} is a K3s release, but this is the generic/rke2 module."
  echo "Use the generic/k3s module for this cluster (for example, downstream_cluster_distro_module: generic/k3s)."
  exit 1
fi

# installation
export INSTALL_RKE2_VERSION=${distro_version}
export INSTALL_RKE2_TYPE=${type}

# ONLY used for verifying the integrity of the install script
# renovate: datasource=github-tags depName=rancher/rke2
INSTALL_RKE2_SCRIPT_TAG="v1.37.0+rke2r1"
INSTALL_RKE2_COMMIT_HASH=37af8f9f73a0e95c36295142a63fdcb218cd34e2
# renovate: datasource=github-tags depName=rancher/rke2 digestVersion=v1.37.0+rke2r1
INSTALL_RKE2_SHA256=42983c86d1da64a92061d83afb57630cedd69241989f1b0673f3db6c3d92ee6b
verify_sha256() {
	local file="$1"
	local checksum="$2"
	local expected actual

	expected=$(tr -d '\r\n' <<< "$${checksum}")

	if command -v sha256sum >/dev/null 2>&1; then
		actual=$(sha256sum "$${file}" | awk '{print $1}')
	elif command -v shasum >/dev/null 2>&1; then
		actual=$(shasum -a 256 "$${file}" | awk '{print $1}')
	else
		echo "No SHA256 tool found (expected sha256sum or shasum)" >&2
		exit 1
	fi

	if [[ "$${actual}" == "$${expected}" ]]; then
		echo "SHA256 verification succeeded for $${file}"
	else
		echo "SHA256 verification FAILED for $${file}" >&2
		exit 1
	fi
}

MAX_RETRIES=5
RETRY_DELAY=5 # seconds
# Default to a failure status
status=1
for (( i=1; i<=MAX_RETRIES; i++ )); do
  if [ -f "${get_rke2_path}" ]; then
    installer_path="${get_rke2_path}"
    status=$?
  else
      git clone https://github.com/rancher/rke2.git /tmp/rke2
      cd /tmp/rke2
      git checkout "$INSTALL_RKE2_COMMIT_HASH"
      verify_sha256 "/tmp/rke2/install.sh" "$INSTALL_RKE2_SHA256"
      chmod +x "/tmp/rke2/install.sh"
    installer_path="/tmp/rke2/install.sh"
    status=$?
  fi

  sudo env INSTALL_RKE2_ARTIFACT_PATH=/tmp/rke2-artifacts INSTALL_RKE2_VERSION="$${INSTALL_RKE2_VERSION}" INSTALL_RKE2_TYPE="$${INSTALL_RKE2_TYPE}" sh "$${installer_path}"
  status=$?

  if [ $status -eq 0 ]; then
        break # Exit the loop if the script run was successful
  else
      echo "Installation failed. Retrying in $RETRY_DELAY seconds..."
      sleep "$RETRY_DELAY"
  fi
done

if [ $i -gt $MAX_RETRIES ]; then
    echo "Command failed after $MAX_RETRIES attempts."
    exit 1
fi

# Be explicit about service lifecycle. On some distros/images the installer may
# complete without leaving rke2 active even though the unit exists.
systemctl daemon-reload
systemctl enable rke2-${type}.service
systemctl restart rke2-${type}.service

if ! systemctl is-active --quiet rke2-${type}; then
  echo "rke2 service failed to become active after installation"
  systemctl status rke2-${type} --no-pager -l || true
  journalctl -u rke2-${type} --no-pager -n 200 || true
  exit 1
fi

%{ if type == "server" && server_url != null ~}
# A server joining an existing cluster is registered as an etcd learner, and
# etcd allows only one unpromoted learner at a time. OpenTofu installs every
# additional server concurrently, so all but one lose that race. A lost race
# can also leave a half-initialised etcd data directory behind, which stops
# every later attempt from succeeding.
#
# `systemctl is-active` above is not evidence of a join: rke2 reports active
# while it is still trying to reach etcd. Without the check below a server that
# never joins still exits 0, and `tofu apply` reports success for a cluster
# that silently has one control-plane node instead of N.
JOIN_ATTEMPTS=$${JOIN_ATTEMPTS:-5}
JOIN_WAIT=$${JOIN_WAIT:-45}
NODE_NAME="$(hostname)"
KUBECTL_BIN=/var/lib/rancher/rke2/bin/kubectl
KUBECONFIG_PATH=/etc/rancher/rke2/rke2.yaml

node_registered() {
  [ -s "$KUBECONFIG_PATH" ] || return 1
  [ -x "$KUBECTL_BIN" ] || return 1
  "$KUBECTL_BIN" --kubeconfig "$KUBECONFIG_PATH" \
    get node "$NODE_NAME" --request-timeout=5s -o name >/dev/null 2>&1
}

for (( join=1; join<=JOIN_ATTEMPTS; join++ )); do
  waited=0
  while [ "$waited" -lt "$JOIN_WAIT" ]; do
    if node_registered; then
      echo "Node $NODE_NAME joined the cluster after $join attempt(s)."
      exit 0
    fi
    sleep 5
    waited=$(( waited + 5 ))
  done

  echo "Node $NODE_NAME has not joined after $${JOIN_WAIT}s (attempt $join/$JOIN_ATTEMPTS)."
  journalctl -u rke2-${type} --no-pager -n 50 || true

  if [ "$join" -lt "$JOIN_ATTEMPTS" ]; then
    # Clear the partial etcd state and back off by a jittered interval so that
    # concurrently joining servers serialise themselves instead of colliding
    # on the single learner slot again.
    echo "Resetting etcd state and retrying..."
    systemctl stop rke2-${type} || true
    rm -rf /var/lib/rancher/rke2/server/db/etcd
    sleep $(( (RANDOM % 15) + 5 ))
    systemctl start rke2-${type} || true
  fi
done

echo "ERROR: node $NODE_NAME failed to join the cluster at ${server_url} after $JOIN_ATTEMPTS attempts"
journalctl -u rke2-${type} --no-pager -n 200 || true
exit 1
%{ endif ~}
