import assert from 'node:assert/strict';
import childProcess from 'node:child_process';

import z from 'zod';

const SimulatorPlatformSchema = z.literal('iOS Simulator');

const SimulatorDestinationSchema = z.union([
  z.strictObject({ platform: SimulatorPlatformSchema.optional(), id: z.uuid() }),
  z.strictObject({
    platform: SimulatorPlatformSchema,
    OS: z.string().regex(/^\d+(?:\.\d+)+$/),
    name: z.string().nonempty(),
  }),
]);

const SimulatorInventorySchema = z.object({
  devices: z.record(z.string(), z.array(z.object({ name: z.string(), udid: z.uuid(), isAvailable: z.boolean() }))),
});

export function resolveSimulator(destination: string): string {
  const fields = destination.split(',').map(field => {
    const separator = field.indexOf('=');
    assert(separator > 0, 'Invalid iOS Simulator destination.');

    return [field.slice(0, separator), field.slice(separator + 1)];
  });

  const selected = SimulatorDestinationSchema.parse(Object.fromEntries(fields));

  if ('id' in selected) {
    return selected.id;
  }

  const inventory = SimulatorInventorySchema.parse(
    JSON.parse(
      childProcess.execFileSync('xcrun', ['simctl', 'list', 'devices', 'available', '--json'], {
        encoding: 'utf8',
        timeout: 10_000,
      }),
    ),
  );

  const runtime = `com.apple.CoreSimulator.SimRuntime.iOS-${selected.OS.replaceAll('.', '-')}`;

  const matches = (inventory.devices[runtime] ?? []).filter(
    device => device.name === selected.name && device.isAvailable,
  );

  const [simulator] = matches;

  assert(
    matches.length === 1 && simulator,
    `Expected one available ${selected.name} on iOS ${selected.OS}; found ${matches.length}.`,
  );

  return simulator.udid;
}

if (import.meta.main) {
  const destination = process.argv[2];
  assert(destination, 'An iOS Simulator destination is required.');
  console.log(resolveSimulator(destination));
}
