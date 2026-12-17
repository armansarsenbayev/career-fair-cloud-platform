// Steady load test (variant traffic_pattern = steady): a constant arrival rate,
// not ramps or spikes. Run with Docker from the repo root:
//   docker run --rm -i -e BASE_URL=$URL -e RATE=40 -e DURATION=10m \
//     -v "$PWD/loadtest:/scripts" grafana/k6:1.0.0 run /scripts/steady.js
import http from "k6/http";
import { check } from "k6";

const BASE = __ENV.BASE_URL;
const RATE = parseInt(__ENV.RATE || "40", 10); // requests per second

export const options = {
  insecureSkipTLSVerify: true, // self-signed certificate on the ALB
  scenarios: {
    steady: {
      executor: "constant-arrival-rate",
      rate: RATE,
      timeUnit: "1s",
      duration: __ENV.DURATION || "10m",
      preAllocatedVUs: 40,
      maxVUs: 200,
    },
  },
  thresholds: {
    http_req_failed: ["rate<0.01"], // < 1 % errors
    http_req_duration: ["p(95)<500"], // same 0.5 s as the p95 alarm
  },
};

export default function () {
  // every request carries its own id, so any line can be traced in the logs
  const id = `k6-${__VU}-${__ITER}`;
  const res = http.get(`${BASE}/api/items`, { headers: { "X-Request-ID": id } });
  check(res, { "status is 200": (r) => r.status === 200 });
}
