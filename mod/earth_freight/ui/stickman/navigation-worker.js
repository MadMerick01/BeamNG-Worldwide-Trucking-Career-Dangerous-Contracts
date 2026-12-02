import { Telemetry } from './telemetry.js';
import { ValhallaRoutes } from './valhalla.js';

const telemetry = new Telemetry({ base: self.location.origin, request: self.fetch.bind(self), jobPath: '/navigation/job' });
let service;
let telemetryLease;

async function makeService() {
  const response = await fetch('./config', { signal: AbortSignal.timeout(2000) });
  if (!response.ok) throw new Error('Configuration unavailable');
  const { freeRouting, endpoint, clientId, publicEnabled } = await response.json();
  return new ValhallaRoutes({ endpoint: freeRouting ? endpoint : undefined, clientId, publicEnabled, browser: true, request: self.fetch.bind(self) });
}

self.onconnect = ({ ports: [port] }) => {
  port.onmessage = async ({ data: { id, type, input } }) => {
    let result;
    if (type === 'telemetry') {
      telemetry.start();
      clearTimeout(telemetryLease);
      telemetryLease = setTimeout(() => telemetry.stop(), 15_000);
      result = telemetry.snapshot();
    } else if (type === 'route') {
      try {
        service ??= makeService();
        result = await (await service).calculate(input);
      } catch {
        service = null;
        result = { status: 502, body: { error: { code: 'configuration-failed',
          message: 'The WW Trucking routing configuration did not respond.' } } };
      }
    } else return;
    port.postMessage({ id, result });
  };
};
