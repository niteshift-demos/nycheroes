// Godot 4.7.2 can leave its startup promise pending after a request, stream,
// or WASM instantiation fails. Propagate those errors to the game shell.
import { readFileSync, writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { patchWebAudio } from './fix_audio_loops.mjs';

const MARKER = '/* NYC web startup errors */';
const STARTUP_PATCHES = [
  [
    'function getTrackedResponse(response, load_status) {',
    `${MARKER}
	class GameDownloadError extends Error {
		constructor(cause) {
			super('Game download failed', { cause });
			this.name = 'GameDownloadError';
		}
	}

	function getTrackedResponse(response, load_status) {`,
  ],
  [
    'controller.close();\n\t\t\t\t});',
    `controller.close();
				}, function (error) {
					load_status.done = true;
					load_status.error = new GameDownloadError(error);
					controller.error(load_status.error);
				});`,
  ],
  [
    'this.animateProgress = animateProgress;',
    `this.animateProgress = animateProgress;
	this.getDownloadError = function (file) {
		return loadingFiles[file]?.error;
	};`,
  ],
  [
    'return retry(loadFetch.bind(null, file, loadingFiles, fileSize, raw), DOWNLOAD_ATTEMPTS_MAX);',
    `return retry(loadFetch.bind(null, file, loadingFiles, fileSize, raw), DOWNLOAD_ATTEMPTS_MAX).catch(function (error) {
			loadingFiles[file].done = true;
			throw new GameDownloadError(error);
		});`,
  ],
  [
    'Config.prototype.getModuleConfig = function (loadPath, response) {',
    'Config.prototype.getModuleConfig = function (loadPath, response, reject) {',
  ],
  [
    'WebAssembly.instantiateStreaming(Promise.resolve(r), imports).then(done);',
    'WebAssembly.instantiateStreaming(Promise.resolve(r), imports).then(done).catch(reject);',
  ],
  [
    'WebAssembly.instantiate(buffer, imports).then(done);\n\t\t\t\t\t});',
    'return WebAssembly.instantiate(buffer, imports).then(done);\n\t\t\t\t\t}).catch(reject);',
  ],
  [
    "Godot(me.config.getModuleConfig(loadPath, cloned)).then(function (module) {",
    `// Streaming compilation can replace a response error with a WASM error.
							const rejectInit = error => reject(preloader.getDownloadError(\`\${loadPath}.wasm\`) ?? error);
							return Godot(me.config.getModuleConfig(loadPath, cloned, rejectInit)).then(function (module) {`,
  ],
  [
    "module['initFS'](paths).then(function (err) {",
    "return module['initFS'](paths).then(function (err) {",
  ],
  [
    'resolve();\n\t\t\t\t\t\t\t\t});\n\t\t\t\t\t\t\t});\n\t\t\t\t\t\t});',
    'resolve();\n\t\t\t\t\t\t\t\t});\n\t\t\t\t\t\t\t});\n\t\t\t\t\t\t}).catch(reject);',
  ],
];

export function patchWebStartup(source) {
  if (source.includes(MARKER) && STARTUP_PATCHES.every(([, after]) => source.includes(after))) return source;
  for (const [before, after] of STARTUP_PATCHES) {
    if (source.split(before).length !== 2) {
      throw new Error('Godot web startup code changed; review the error handling after upgrading Godot.');
    }
    source = source.replace(before, after);
  }
  return source;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const file = process.argv[2];
  if (!file) throw new Error('Usage: node tools/web/patch_web_export.mjs <exported index.js>');
  const original = readFileSync(file, 'utf8');
  const patched = patchWebStartup(patchWebAudio(original));
  if (patched !== original) writeFileSync(file, patched);
  console.log('[web] startup error handling and native audio loop patches verified');
}
