import childProcess from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import { z } from 'zod';

const fixtures: string[] = [];

function invoke(recipe: string, manifest: string) {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'tcg snapshot recipes-'));
  fixtures.push(directory);
  fs.mkdirSync(path.join(directory, 'app'));
  fs.mkdirSync(path.join(directory, 'scripts'));
  fs.copyFileSync('justfile', path.join(directory, 'justfile'));
  fs.copyFileSync('scripts/run-with-xcbeautify.sh', path.join(directory, 'scripts/run-with-xcbeautify.sh'));
  const output = path.join(directory, 'arguments.json');
  fs.writeFileSync(
    path.join(directory, 'scripts/with-ios-simulator-lock'),
    `#!${process.execPath}\nimport fs from 'node:fs';\nfs.writeFileSync(process.env.ARGUMENTS_FILE, JSON.stringify(process.argv.slice(2)));\n`,
    { mode: 0o755 },
  );

  const result = childProcess.spawnSync(
    'just',
    ['--justfile', path.join(directory, 'justfile'), recipe, '-resultBundlePath', '/tmp/results with spaces.xcresult'],
    {
      env: {
        ...process.env,
        TCG_XCODE_RAW_OUTPUT: '1',
        ARGUMENTS_FILE: output,
        TCG_APP_IOS_XCTESTRUN: manifest,
        TCG_APP_SOURCE_PACKAGES: '/tmp/source packages',
        TCG_APP_IOS_TEST_DESTINATION: 'platform=iOS Simulator,OS=27.0,name=iPhone 17',
      },
      encoding: 'utf8',
    },
  );

  return { result, output };
}

function argumentsFrom(output: string): string[] {
  return z.array(z.string()).parse(JSON.parse(fs.readFileSync(output, 'utf8')));
}

afterEach(() => {
  for (const directory of fixtures.splice(0)) {
    fs.rmSync(directory, { recursive: true, force: true });
  }
});

describe('iOS snapshot recipes', () => {
  it('runs a built manifest without project or package resolution arguments', () => {
    const manifest = '/tmp/built tests/TCG_TCG Snapshots iOS_iphonesimulator27.0-arm64.xctestrun';
    const { result, output } = invoke('test-built-snapshots-ios', manifest);

    expect(result.status).toBe(0);
    const args = argumentsFrom(output);
    expect(args.slice(0, 4)).toEqual([
      '-xctestrun',
      manifest,
      '-destination',
      'platform=iOS Simulator,OS=27.0,name=iPhone 17',
    ]);
    expect(args).not.toContain('-project');
    expect(args).not.toContain('-scheme');
    expect(args).not.toContain('-clonedSourcePackagesDirPath');
    expect(args).not.toContain('-testPlan');
    expect(args.some(argument => argument.startsWith('-only-testing'))).toBe(false);
    expect(args.slice(-5)).toEqual([
      '-resultBundlePath',
      '/tmp/results with spaces.xcresult',
      'test-without-building',
      'CODE_SIGNING_ALLOWED=NO',
      'SWIFT_EMIT_LOC_STRINGS=YES',
    ]);
  });

  it.each(['test-snapshots-ios', 'build-snapshots-ios', 'test-built-snapshots-ios'])(
    'selects the iOS snapshot plan for %s without a manifest',
    recipe => {
      const { result, output } = invoke(recipe, '');

      expect(result.status).toBe(0);
      const args = argumentsFrom(output);
      expect(args.slice(0, 8)).toEqual([
        '-clonedSourcePackagesDirPath',
        '/tmp/source packages',
        '-project',
        'TCG.xcodeproj',
        '-scheme',
        'TCG',
        '-testPlan',
        'TCG Snapshots iOS',
      ]);
      expect(args).not.toContain('-xctestrun');
      expect(args.some(argument => argument.startsWith('-only-testing'))).toBe(false);
    },
  );
});

describe('iOS simulator test environment', () => {
  const simulator = '4AD2086B-7B8F-4608-A742-AA422A0B8D74';
  const namedDestination = 'platform=iOS Simulator,OS=27.0,name=iPhone 17';
  const resolvedDestination = `platform=iOS Simulator,id=${simulator}`;

  function runWrapper(action: string, destination: string, exitCode: number) {
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'tcg simulator environment-'));
    fixtures.push(directory);

    const previousSize = 'accessibility-extra-extra-extra-large';
    const sizeFile = path.join(directory, 'size');
    const calls = path.join(directory, 'calls');
    fs.writeFileSync(sizeFile, previousSize);
    fs.writeFileSync(calls, '');

    fs.writeFileSync(
      path.join(directory, 'xcrun'),
      `#!${process.execPath}
import fs from 'node:fs';
const args = process.argv.slice(2);
fs.appendFileSync(process.env.CALLS_FILE, JSON.stringify(args) + '\\n');
if (args[1] === 'list') {
  console.log(JSON.stringify({ devices: {
    'com.apple.CoreSimulator.SimRuntime.iOS-27-0': [{ name: 'iPhone 17', udid: '${simulator}', isAvailable: true }],
    'com.apple.CoreSimulator.SimRuntime.iOS-27-2': [{ name: 'iPhone 17', udid: '911ED209-A435-4461-8DEC-984C4EBF5678', isAvailable: true }],
  } }));
} else if (args[1] === 'ui') {
  if (args[4]) {
    fs.writeFileSync(process.env.SIZE_FILE, args[4]);
  } else {
    console.log(fs.readFileSync(process.env.SIZE_FILE, 'utf8'));
  }
}
`,
      { mode: 0o755 },
    );

    fs.writeFileSync(
      path.join(directory, 'xcodebuild'),
      `#!${process.execPath}
import fs from 'node:fs';
const size = fs.readFileSync(process.env.SIZE_FILE, 'utf8');
fs.appendFileSync(process.env.CALLS_FILE, JSON.stringify(['xcodebuild', size, ...process.argv.slice(2)]) + '\\n');
process.exit(Number(process.env.XCODE_EXIT));
`,
      { mode: 0o755 },
    );

    const result = childProcess.spawnSync(
      'bash',
      ['scripts/with-ios-simulator-lock', '--locked', '-destination', destination, action],
      {
        env: {
          ...process.env,
          PATH: `${directory}:${process.env.PATH ?? ''}`,
          SIZE_FILE: sizeFile,
          CALLS_FILE: calls,
          XCODE_EXIT: String(exitCode),
        },
        encoding: 'utf8',
      },
    );

    return {
      result,
      size: fs.readFileSync(sizeFile, 'utf8'),
      calls: fs
        .readFileSync(calls, 'utf8')
        .trim()
        .split('\n')
        .map(line => z.array(z.string()).parse(JSON.parse(line))),
    };
  }

  it('pins Dynamic Type on the exact named runtime and restores it after a failing test', () => {
    const { result, size, calls } = runWrapper('test', namedDestination, 65);

    expect(result.status).toBe(65);
    expect(size).toBe('accessibility-extra-extra-extra-large');
    expect(calls).toEqual([
      ['simctl', 'list', 'devices', 'available', '--json'],
      ['simctl', 'bootstatus', simulator, '-b'],
      ['simctl', 'ui', simulator, 'content_size'],
      ['simctl', 'ui', simulator, 'content_size', 'large'],
      ['xcodebuild', 'large', '-destination', resolvedDestination, 'test'],
      ['simctl', 'ui', simulator, 'content_size', 'accessibility-extra-extra-extra-large'],
    ]);
  });

  it('restores Dynamic Type after a staged test selected by simulator ID', () => {
    const { result, size, calls } = runWrapper('test-without-building', resolvedDestination, 0);

    expect(result.status).toBe(0);
    expect(size).toBe('accessibility-extra-extra-extra-large');
    expect(calls).toEqual([
      ['simctl', 'bootstatus', simulator, '-b'],
      ['simctl', 'ui', simulator, 'content_size'],
      ['simctl', 'ui', simulator, 'content_size', 'large'],
      ['xcodebuild', 'large', '-destination', resolvedDestination, 'test-without-building'],
      ['simctl', 'ui', simulator, 'content_size', 'accessibility-extra-extra-extra-large'],
    ]);
  });

  it('leaves simulator preferences alone when building the test products', () => {
    const { result, size, calls } = runWrapper('build-for-testing', namedDestination, 0);

    expect(result.status).toBe(0);
    expect(size).toBe('accessibility-extra-extra-extra-large');
    expect(calls).toEqual([
      ['xcodebuild', 'accessibility-extra-extra-extra-large', '-destination', namedDestination, 'build-for-testing'],
    ]);
  });
});
