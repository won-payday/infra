import http from 'k6/http';
import { Counter, Rate, Trend } from 'k6/metrics';

const profile = __ENV.PROFILE || 'smoke';
const target = __ENV.TARGET || 'placeholder';
const baseUrl = (__ENV.BASE_URL || '').replace(/\/$/, '');
if (!/^https?:\/\/(?:[A-Za-z0-9.-]+|\[[A-Fa-f0-9:]+\])(?::[0-9]{1,5})?$/.test(baseUrl)) {
  throw new Error('BASE_URL must be an HTTP(S) origin with no path, query, or credentials.');
}
if (!['web', 'placeholder', 'service'].includes(target)) {
  throw new Error('TARGET must be web, placeholder, or service.');
}
const servicePath = __ENV.SERVICE_PATH || '';
if (target === 'service' &&
    (__ENV.SERVICE_READ_ONLY !== 'YES' || !/^\/api\/[A-Za-z0-9_-]+(?:\/[A-Za-z0-9_-]+)*$/.test(servicePath) ||
     servicePath === '/api/health')) {
  throw new Error('Service mode needs an approved read-only SERVICE_PATH under /api/ and SERVICE_READ_ONLY=YES.');
}
if (profile === 'stress' && __ENV.RUN_STRESS !== 'YES') {
  throw new Error('Stress requires an approved window and RUN_STRESS=YES.');
}

function constant(rate, duration, preAllocatedVUs, maxVUs) {
  return { executor: 'constant-arrival-rate', rate, duration, preAllocatedVUs, maxVUs,
    timeUnit: '1s', gracefulStop: '5s' };
}

function ramp(startRate, stages, preAllocatedVUs, maxVUs) {
  return { executor: 'ramping-arrival-rate', startRate, stages, preAllocatedVUs, maxVUs,
    timeUnit: '1s', gracefulStop: '5s' };
}

const profiles = {
  smoke: constant(1, '30s', 2, 4),
  load: constant(3, '3m', 4, 12),
  stress: ramp(1, [
    { target: 3, duration: '30s' }, { target: 3, duration: '30s' },
    { target: 5, duration: '30s' }, { target: 5, duration: '30s' },
    { target: 10, duration: '30s' }, { target: 10, duration: '30s' },
    { target: 0, duration: '30s' },
  ], 6, 16),
  failover: constant(1, '10m', 4, 8),
};
if (!Object.prototype.hasOwnProperty.call(profiles, profile)) throw new Error('Unknown PROFILE.');

const errorRate = new Rate('wlp_request_error');
const successCount = new Counter('wlp_successful_requests');
const elapsed = new Trend('wlp_elapsed_ms', true);
const thresholds = {
  smoke: { wlp_request_error: ['rate==0'], dropped_iterations: ['count==0'] },
  load: { wlp_request_error: [{ threshold: 'rate<0.01', abortOnFail: true, delayAbortEval: '30s' }] },
  stress: { wlp_request_error: [{ threshold: 'rate<0.05', abortOnFail: true, delayAbortEval: '30s' }] },
  failover: {},
};
export const options = {
  scenarios: { observed_requests: profiles[profile] },
  summaryTrendStats: ['avg', 'med', 'p(50)', 'p(95)', 'p(99)', 'max'],
  thresholds: thresholds[profile],
  discardResponseBodies: target === 'service',
  tags: { wlp_profile: profile, wlp_target: target },
  maxRedirects: 0,
};

const path = target === 'web' ? '/' : target === 'placeholder' ? '/api/health' : servicePath;

export default function () {
  const started = Date.now();
  const response = http.get(baseUrl + path, { timeout: '3s', tags: { name: target } });
  let ok = response.status >= 200 && response.status < 300;
  if (ok && target === 'placeholder') {
    try {
      ok = response.json().service === 'wlp-was-placeholder';
    } catch (_) {
      ok = false;
    }
  }
  // A public probe counts exactly one attempted transaction, without client retries.
  errorRate.add(!ok);
  successCount.add(ok ? 1 : 0);
  elapsed.add(Date.now() - started);
}
