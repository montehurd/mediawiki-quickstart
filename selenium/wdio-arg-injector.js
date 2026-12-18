// Inject arguments into wdio or Cypress processes
//
// We might later want to rename this script something like
// testing-arg-injector.js - and WDIO_INJECTION_ARGS too.
// 
// Injection is needed because we can't rely on npm's built-in argument
// forwarding (npm run selenium-test -- args). This is because many
// package.json selenium-test scripts don't pass through arguments -
// they might use && chains, wrapper scripts, or hardcoded wdio calls
//
// Even worse, some scripts call other npm run scripts
//   (e.g., "selenium-test": "npm run test:selenium")
// which breaks npm's -- forwarding entirely
//
// Since we don't control these package.json files in MediaWiki
// core/extensions/skins, we use NODE_OPTIONS to require this injector
// script before the test runner starts, which then injects our arguments
// directly into process.argv regardless of how deeply nested or how the
// npm script is structured
//
// The WDIO_INJECTION_ARGS env var also provides a clean way to pass
// arguments from the host across the container boundary without having
// to worry about shell escaping complexities.

'use strict';

const isWdio = process.argv[1] && (
  process.argv[1].endsWith('/wdio') ||
  process.argv[1].includes('@wdio/cli')
);

const isCypress = process.argv[1] && (
  process.argv[1].endsWith('/cypress')
);

// cypress-parallel starts several Cypress workers and gives each a share of the spec files
const isCypressParallel = process.argv[1] && /\/cypress-parallel(\/cli\.js)?$/.test(process.argv[1]);

// With --wait-for-debugger the wdio worker pauses here until a debugger attaches.
// An --inspect-brk in NODE_OPTIONS would also pause every helper process wdio starts
const isWdioWorker = process.argv[1] && process.argv[1].includes('@wdio/local-runner');
if (isWdioWorker && process.env.WDIO_WAIT_FOR_DEBUGGER) {
  require('inspector').open(9229, '0.0.0.0', true);
}

// console.log(`Injection candidate process: ${process.argv[1]}`)
if (!isWdio && !isCypress && !isCypressParallel) {
  return;
}

// Cypress: use shared cache location, inject --headed when DISPLAY is set
const isCypressOpen = isCypress && process.argv.includes('open');
const isCypressRun = isCypress && process.argv.includes('run');
// cypress-parallel's concurrent runs (CYPRESS_THREAD) stay headless: headed windows
// on one display steal focus from each other, so ':focus'-gated widgets never open
const isParallelThread = Boolean(process.env.CYPRESS_THREAD);

// Reporter names built into Cypress. A package of the same name, such as
// 'progress' in core's node_modules, must not replace one
const cypressOwnReporters = [
  'teamcity', 'junit', 'base', 'dot', 'doc', 'tap', 'json', 'html', 'list', 'min',
  'spec', 'nyan', 'xunit', 'markdown', 'progress', 'landing', 'json-stream', 'jsonstream'
];

// Cypress only looks for a reporter package in the project's own node_modules,
// but npm workspaces hoist it to MediaWiki core's. Pass the path Node resolves
function useHoistedReporter(argv) {
  const fs = require('fs');
  const path = require('path');
  const index = argv.findIndex(arg => arg === '--reporter' || arg === '-r');
  const name = index === -1 ? undefined : argv[index + 1];
  if (!name || path.isAbsolute(name) || cypressOwnReporters.includes(name.toLowerCase())) {
    return;
  }
  const cwd = process.cwd();
  if (fs.existsSync(path.resolve(cwd, name)) || fs.existsSync(path.resolve(cwd, 'node_modules', name))) {
    return;
  }
  try {
    argv[index + 1] = require.resolve(name, { paths: [cwd] });
    console.error(`Injecting Cypress reporter path: ${argv[index + 1]}`);
  } catch (e) {
    // Not installed anywhere, so leave the name for Cypress to report
  }
}

if (isCypress) {
  delete process.env.CYPRESS_CACHE_FOLDER;
  if (isCypressRun && process.env.DISPLAY && !isParallelThread && !process.argv.includes('--headed')) {
    console.error('Injecting Cypress arg: --headed (DISPLAY is set)');
    process.argv.push('--headed');
  }
  useHoistedReporter(process.argv);
}

if (!process.env.WDIO_INJECTION_ARGS) {
  return;
}

// Decode and split on null bytes
const decoded = Buffer.from(process.env.WDIO_INJECTION_ARGS, 'base64').toString().trim();
if (decoded === '\0' || decoded === '') {
  return;
}

const args = decoded.split('\0').filter(arg => arg);
// console.error('Decoded args:', args)
const firstFlagIndex = args.findIndex(arg => arg.startsWith('--'));
if (firstFlagIndex === -1) {
  return;
}

let extraArgs = args.slice(firstFlagIndex);

// Handle --wait-for-debugger (wdio only - doesn't work with Cypress/Electron)
if (isWdio) {
  const waitIndex = extraArgs.indexOf('--wait-for-debugger');
  if (waitIndex !== -1) {
    process.env.WDIO_WAIT_FOR_DEBUGGER = '1';
    extraArgs.splice(waitIndex, 1);

    const maxIndex = extraArgs.indexOf('--maxInstances');
    if (maxIndex !== -1) extraArgs.splice(maxIndex, 2);
    extraArgs.push('--maxInstances', '1');

    // A test paused on a breakpoint would otherwise fail at Mocha's time limit.
    // An hour, since wdio fails every hook when the limit is turned off with 0
    if (!extraArgs.some(arg => arg.startsWith('--mochaOpts.timeout'))) {
      extraArgs.push('--mochaOpts.timeout', '3600000');
    }

    setTimeout(() => console.error(`
\x1b[32mWaiting for debugger attachment ("--wait-for-debugger" flag detected)...\x1b[0m
\x1b[33m
- 1: In VSCode, open the 'mediawiki-quickstart' folder
- 2: In VSCode, find your Selenium test file within 'mediawiki-quickstart/mediawiki' and set needed breakpoint(s)
- 3: Use Ctrl+Shift+D (Shift+Command+D on MacOS) to show VSCode debug panel
- 4: Click \x1b[32m\u25B6\uFE0F\x1b[0m Attach to Selenium WDIO Worker \x1b[33mnear the top of the VSCode debug panel to continue execution with debugging\x1b[0m
    `), 5000);
  }
}

// Handle --spec (convert relative to absolute path) - not supported by cypress open
const specIndex = extraArgs.indexOf('--spec');
if (specIndex !== -1) {
  if (isCypressOpen) {
    // Remove --spec and its value for cypress open (not supported)
    extraArgs.splice(specIndex, 2);
  } else if (specIndex + 1 < extraArgs.length) {
    const specPath = extraArgs[specIndex + 1];
    if (!specPath.startsWith('/')) {
      extraArgs[specIndex + 1] = process.cwd() + '/' + specPath;
    }
  }
}

// cypress-parallel takes --spec itself, as the list of files to share out. A worker
// given it too would run every one of those files, not only its share
if (isCypressParallel) {
  if (specIndex !== -1 && specIndex + 1 < extraArgs.length) {
    const [, pattern] = extraArgs.splice(specIndex, 2);
    const files = require('fs').globSync(pattern);
    const specArgs = ['--spec', ...(files.length ? files : [pattern])];
    console.error('Injecting cypress-parallel args:', specArgs);
    process.argv.push(...specArgs);
  }
  // The workers inherit the remaining args
  process.env.WDIO_INJECTION_ARGS = Buffer.from(extraArgs.join('\0')).toString('base64');
  return;
}

if (isCypress) {
  useHoistedReporter(extraArgs);
}

const runner = isWdio ? 'wdio' : 'Cypress';
console.error(`Injecting ${runner} args:`, extraArgs);

process.argv.push(...extraArgs);

// (async () => {
//   const module = await import('/var/www/html/w/tests/selenium/wdio.conf.js')
//   const config = module.config
//   console.log('Effective WDIO Config:', JSON.stringify(config, null, 2))
// })()
