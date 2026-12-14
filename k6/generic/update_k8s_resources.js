import encoding from 'k6/encoding';
import exec from 'k6/execution';
import * as k8s from './k8s.js';
import { customHandleSummary } from './k6_utils.js';

// Continuously updates existing resources of several GVKs, so watchers/informers
// (e.g. Rancher's steve SQL cache) receive a steady stream of MODIFIED events.
//
// setup() creates COUNT objects per kind in NAMESPACE, then the `update` scenario
// merge-PATCHes them round-robin across kinds at RATE updates/s for DURATION.
//
// Example:
//   k6 run -e KUBECONFIG=... -e CONTEXT=... [-e BASE_URL=https://<api-server>] \
//     -e KINDS=configmaps,secrets,deployments -e COUNT=100 -e RATE=20 -e DURATION=1h \
//     generic/update_k8s_resources.js

// Parameters
const namespace = __ENV.NAMESPACE || "scalability-test-update"
const count = Number(__ENV.COUNT || 100)
const dataSize = Number(__ENV.DATA_SIZE || 1024)
const rate = Number(__ENV.RATE || 10)
const duration = __ENV.DURATION || '1h'
const vus = Number(__ENV.VUS || 10)
const kindNames = (__ENV.KINDS || 'configmaps,secrets,deployments').split(',').map(k => k.trim()).filter(k => k)

// Option setting
// defaults to the API server of the kubeconfig context
const baseUrl = __ENV.BASE_URL || k8s.kubeconfig.url

const payload = (tag) => `${tag}-${"a".repeat(Math.max(0, dataSize - tag.length - 1))}`

// One entry per GVK: collection path, body to create object `name`, and a merge patch
// whose content changes every call (identical patches do not produce watch events).
const kinds = {
    // core/v1 ConfigMap
    configmaps: {
        path: `/api/v1/namespaces/${namespace}/configmaps`,
        create: (name) => ({ metadata: { name, namespace }, data: { data: payload('0') } }),
        patch: (tag) => ({ data: { data: payload(tag), updated: tag } }),
    },
    // core/v1 Secret
    secrets: {
        path: `/api/v1/namespaces/${namespace}/secrets`,
        create: (name) => ({ metadata: { name, namespace }, data: { data: encoding.b64encode(payload('0')) } }),
        patch: (tag) => ({ data: { data: encoding.b64encode(payload(tag)), updated: encoding.b64encode(tag) } }),
    },
    // apps/v1 Deployment with 0 replicas; only metadata is patched, so no rollout and no pods
    deployments: {
        path: `/apis/apps/v1/namespaces/${namespace}/deployments`,
        create: (name) => ({
            metadata: { name, namespace },
            spec: {
                replicas: 0,
                selector: { matchLabels: { app: name } },
                template: {
                    metadata: { labels: { app: name } },
                    spec: { containers: [{ name: 'pause', image: 'registry.k8s.io/pause:3.10' }] },
                },
            },
        }),
        // annotations total must stay under 256 KiB, so keep DATA_SIZE well below that
        patch: (tag) => ({ metadata: { annotations: { 'dartboard.cattle.io/data': payload(tag), 'dartboard.cattle.io/updated': tag } } }),
    },
}

for (const k of kindNames) {
    if (!kinds[k]) {
        throw new Error(`Unknown kind '${k}' in KINDS. Supported: ${Object.keys(kinds).join(',')}`)
    }
}
if (!(count > 0) || !(rate > 0)) {
    throw new Error('COUNT and RATE must be positive numbers')
}

export const handleSummary = customHandleSummary;

export const options = {
    insecureSkipTLSVerify: true,
    tlsAuth: [
        {
            cert: k8s.kubeconfig.cert,
            key: k8s.kubeconfig.key,
        },
    ],

    setupTimeout: '1h',
    summaryTrendStats: ['avg', 'min', 'med', 'max', 'p(95)', 'p(99)', 'count'],

    scenarios: {
        update: {
            executor: 'constant-arrival-rate',
            exec: 'update',
            rate: rate,
            timeUnit: '1s',
            duration: duration,
            preAllocatedVUs: vus,
        },
    },
    thresholds: {
        checks: ['rate>0.99'],
        // always-true thresholds, only so the summary shows PATCH latency per kind
        ...Object.fromEntries(kindNames.map(k => [`http_req_duration{kind:${k}}`, ['p(95)>=0']])),
    },
};

// Test functions, in order of execution

export function setup() {
    // delete leftovers, if any
    k8s.del(`${baseUrl}/api/v1/namespaces/${namespace}`)

    // create empty namespace (create() retries on 409 while the old one terminates)
    const ns = k8s.create(`${baseUrl}/api/v1/namespaces`, { metadata: { name: namespace } })
    if (ns.status !== 201) {
        exec.test.abort(`cannot create namespace ${namespace} at ${baseUrl} (status ${ns.status})`)
    }

    for (const k of kindNames) {
        for (let i = 0; i < count; i++) {
            k8s.create(`${baseUrl}${kinds[k].path}`, kinds[k].create(`test-${k}-${i}`))
        }
    }
}

export function update() {
    const iter = exec.scenario.iterationInTest
    const k = kindNames[iter % kindNames.length]
    const i = Math.floor(iter / kindNames.length) % count
    const tag = `${exec.vu.idInTest}-${iter}-${Date.now()}`

    k8s.patch(`${baseUrl}${kinds[k].path}/test-${k}-${i}`, kinds[k].patch(tag), { tags: { kind: k } })
}

export default function() {}
