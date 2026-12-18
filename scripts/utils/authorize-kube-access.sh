#!/usr/bin/env bash
# SECURITY WARNING
# This script mutates live AWS EC2 security groups on shared infrastructure.
# It opens the Kubernetes API port to the caller's current public IP and
# requires privileged EC2 permissions. Prefer a VPN or bastion. Always run
# with --dry-run first, keep the search string narrow, and revoke the rule
# when finished (the script prints the exact revoke command).
#
# Usage:
#   authorize-kube-access.sh [OPTIONS] -s <search_string>
#
# Finds the current public IP and grants/revokes access on AWS EC2 Security
# Groups whose 'Name' tag contains the specified string.
#
# Required:
#   -s, --search-string STRING   Substring for the security group 'Name' tag (min 4 chars)
#
# Options:
#   -p, --profile PROFILE        AWS CLI profile (default: $AWS_PROFILE or default)
#   -r, --region REGION          AWS region (default: $AWS_REGION or configured default)
#   --port PORT                  Port to open (default: 6443; allowlisted: 6443, 443)
#   --protocol PROTOCOL          Protocol: tcp or udp (default: tcp)
#   --dry-run                    Show account, CIDR, and matching SGs without changing anything
#   --revoke                     Remove the matching ingress rule instead of adding it
#   --duration TIME              Grant access, then automatically revoke after TIME
#                                (e.g. 30m, 6h, 1d). The script waits, then revokes.
#   --force                      Allow non-allowlisted ports and more than 3 matching SGs
#   --yes                        Do not prompt for confirmation
#   -h, --help                   Show this help text

set -euo pipefail

usage() {
  sed -n '/^# Usage:/,/^#   -h/p' "$0" | sed 's/^# \{0,2\}//'
  exit "${1:-0}"
}

die() { echo "ERROR: $*" >&2; exit 1; }
info() { echo "==> $*"; }

SEARCH_STRING=""
AWS_PROFILE=""
AWS_REGION=""
PORT="6443"
PROTOCOL="tcp"
DRY_RUN=0
REVOKE=0
ASSUME_YES=0
FORCE=0
DURATION=""
DURATION_SECS=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -s|--search-string) SEARCH_STRING="$2"; shift 2 ;;
    -p|--profile)       AWS_PROFILE="$2";   shift 2 ;;
    -r|--region)        AWS_REGION="$2";    shift 2 ;;
    --port)             PORT="$2";          shift 2 ;;
    --protocol)         PROTOCOL="$2";      shift 2 ;;
    --dry-run)          DRY_RUN=1;          shift ;;
    --revoke)           REVOKE=1;           shift ;;
    --duration)         DURATION="$2";      shift 2 ;;
    --force)            FORCE=1;            shift ;;
    --yes)              ASSUME_YES=1;       shift ;;
    -h|--help)          usage 0 ;;
    *)                  die "Unknown argument '$1'" ;;
  esac
done

[[ -n "$SEARCH_STRING" ]] || die "Search string (-s/--search-string) is required."
[[ ${#SEARCH_STRING} -ge 4 ]] || die "Search string must be at least 4 characters."
[[ "$SEARCH_STRING" != "*"* ]] || die "Refusing a leading wildcard; use a project or deployment prefix."
[[ "$PROTOCOL" == "tcp" || "$PROTOCOL" == "udp" ]] || die "Protocol must be tcp or udp."
[[ "$PORT" =~ ^[0-9]+$ ]] || die "Port must be numeric."
case "$PORT" in
  443|6443) ;;
  *) [[ "$FORCE" == "1" ]] || die "Port ${PORT} is not allowlisted. Use --force to override." ;;
esac

if [[ -n "$DURATION" ]]; then
  [[ "$REVOKE" != "1" ]] || die "--duration cannot be combined with --revoke."
  DURATION_LC=$(printf '%s' "$DURATION" | tr '[:upper:]' '[:lower:]')
  [[ "$DURATION_LC" =~ ^([0-9]+)([smhd])$ ]] \
    || die "Invalid --duration '${DURATION}'. Use forms like 30m, 6h, 1d."
  DURATION_VALUE="${BASH_REMATCH[1]}"
  DURATION_UNIT="${BASH_REMATCH[2]}"
  case "$DURATION_UNIT" in
    s) DURATION_MULT=1 ;;
    m) DURATION_MULT=60 ;;
    h) DURATION_MULT=3600 ;;
    d) DURATION_MULT=86400 ;;
  esac
  DURATION_SECS=$((10#$DURATION_VALUE * DURATION_MULT))
  [[ "$DURATION_SECS" -gt 0 ]] || die "--duration must be greater than zero."
  DURATION="$DURATION_LC"
fi

AWS_ARGS=()
[[ -n "$AWS_PROFILE" ]] && AWS_ARGS+=(--profile "$AWS_PROFILE")
[[ -n "$AWS_REGION" ]] && AWS_ARGS+=(--region "$AWS_REGION")

info "Checking AWS identity..."
ACCOUNT_ID=$(aws ${AWS_ARGS[@]+"${AWS_ARGS[@]}"} sts get-caller-identity --query Account --output text)
[[ -n "$ACCOUNT_ID" && "$ACCOUNT_ID" != "None" ]] || die "Could not determine AWS account ID."
info "AWS account: ${ACCOUNT_ID}"
info "AWS profile: ${AWS_PROFILE:-default}  region: ${AWS_REGION:-configured default}"

info "Detecting current public IP address..."
PUBLIC_IP=$(curl -fsS --max-time 10 https://checkip.amazonaws.com | tr -d '[:space:]') \
  || die "Failed to query https://checkip.amazonaws.com."
[[ "$PUBLIC_IP" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]] \
  || die "Failed to obtain a valid public IPv4 address (received: '${PUBLIC_IP}')."

CIDR="${PUBLIC_IP}/32"
info "Public IP: ${PUBLIC_IP} (CIDR: ${CIDR})"

info "Searching security groups with Name containing '*${SEARCH_STRING}*'..."
SG_IDS=()
SG_NAMES=()
while IFS=$'\t' read -r SG_ID SG_NAME; do
  [[ -n "$SG_ID" ]] || continue
  SG_IDS+=("$SG_ID")
  SG_NAMES+=("$SG_NAME")
done < <(aws ${AWS_ARGS[@]+"${AWS_ARGS[@]}"} ec2 describe-security-groups \
  --filters "Name=tag:Name,Values=*${SEARCH_STRING}*" \
  --query "SecurityGroups[].[GroupId,GroupName]" \
  --output text)

if [[ ${#SG_IDS[@]} -eq 0 ]]; then
  info "No security groups found matching '*${SEARCH_STRING}*'."
  exit 0
fi

info "Matched ${#SG_IDS[@]} security group(s):"
for i in "${!SG_IDS[@]}"; do
  echo "  ${SG_IDS[$i]}  ${SG_NAMES[$i]}"
done

if [[ ${#SG_IDS[@]} -gt 3 && "$FORCE" != "1" ]]; then
  if [[ "$DRY_RUN" == "1" ]]; then
    echo "  WARN: more than 3 security groups matched; a real run requires --force." >&2
  else
    die "Refusing to modify more than 3 security groups without --force. Narrow the search string."
  fi
fi

ACTION="grant"
[[ "$REVOKE" == "1" ]] && ACTION="revoke"
PLAN_SUFFIX=""
[[ -n "$DURATION" ]] && PLAN_SUFFIX=", auto-revoke after ${DURATION}"
info "Plan: ${ACTION} ${PROTOCOL}/${PORT} for ${CIDR} on ${#SG_IDS[@]} security group(s)${PLAN_SUFFIX}."

if [[ "$DRY_RUN" == "1" ]]; then
  info "Dry run: no changes made."
  exit 0
fi

if [[ "$ASSUME_YES" != "1" ]]; then
  read -r -p "Proceed with ${ACTION}? [y/N] " REPLY
  [[ "$REPLY" =~ ^[Yy](es)?$ ]] || die "Aborted."
fi

RULE_DESC="Temporary access from ${USER:-dartboard-user}@$(hostname -s 2>/dev/null || echo unknown)"
SAFE_DESC=$(printf '%s' "$RULE_DESC" | LC_ALL=C tr -cd '[:alnum:]@._ -')
RULE_JSON=$(printf '{"IpProtocol":"%s","FromPort":%s,"ToPort":%s,"IpRanges":[{"CidrIp":"%s","Description":"%s"}]}' \
  "$PROTOCOL" "$PORT" "$PORT" "$CIDR" "$SAFE_DESC")

revoke_rule() {
  local sg_id="$1"
  if aws ${AWS_ARGS[@]+"${AWS_ARGS[@]}"} ec2 revoke-security-group-ingress \
    --group-id "$sg_id" --protocol "$PROTOCOL" --port "$PORT" --cidr "$CIDR" >/dev/null 2>&1; then
    info "Revoked rule on ${sg_id}."
  else
    echo "  WARN: rule not found or could not be revoked on ${sg_id}." >&2
  fi
}

ADDED_IDS=()
for SG_ID in "${SG_IDS[@]}"; do
  if [[ "$REVOKE" == "1" ]]; then
    info "Revoking ${PROTOCOL}/${PORT} on ${SG_ID} for ${CIDR}..."
    revoke_rule "$SG_ID"
  else
    info "Authorizing ${PROTOCOL}/${PORT} on ${SG_ID} for ${CIDR}..."
    if aws ${AWS_ARGS[@]+"${AWS_ARGS[@]}"} ec2 authorize-security-group-ingress \
      --group-id "$SG_ID" --ip-permissions "$RULE_JSON" >/dev/null 2>&1; then
      info "Added rule on ${SG_ID}."
      ADDED_IDS+=("$SG_ID")
    else
      echo "  WARN: rule already exists or could not be added on ${SG_ID} (${RULE_DESC})." >&2
    fi
  fi
done

if [[ "$REVOKE" != "1" ]]; then
  echo ""
  info "Done. Revoke this access when finished:"
  echo "  $0 -s '${SEARCH_STRING}'${AWS_PROFILE:+ -p '${AWS_PROFILE}'}${AWS_REGION:+ -r '${AWS_REGION}'} --port ${PORT} --protocol ${PROTOCOL} --revoke --yes"
fi

if [[ -n "$DURATION" ]]; then
  if [[ ${#ADDED_IDS[@]} -eq 0 ]]; then
    info "No new rules were added; nothing to auto-revoke."
  else
    cleanup_duration() {
      if [[ "${RULES_GRANTED:-0}" == "1" ]]; then
        RULES_GRANTED=0
        info "Duration elapsed or interrupted; revoking added rules..."
        for granted_id in "${ADDED_IDS[@]}"; do
          revoke_rule "$granted_id"
        done
      fi
    }

    RULES_GRANTED=1
    trap cleanup_duration EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    info "Auto-revoking ${#ADDED_IDS[@]} added rule(s) after ${DURATION}. Press Ctrl-C to revoke now."
    sleep "$DURATION_SECS"
    cleanup_duration
    trap - EXIT INT TERM
    info "Duration elapsed; access revoked."
  fi
fi
