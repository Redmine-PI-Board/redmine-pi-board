// JavaScript style: ESLint's recommended rules. The board's scripts
// are plain browser scripts that share window.PiBoard (see CONTRIBUTING.md);
// the load test is a k6 module, the tools of architecture/ are Node scripts. Run from the plugin folder: npm ci && npm run lint
import js from '@eslint/js';
import globals from 'globals';

export default [
  { ignores: ['test/load/results/**', 'node_modules/**'] },
  js.configs.recommended,
  {
    files: ['assets/javascripts/**/*.js'],
    languageOptions: { ecmaVersion: 2022, sourceType: 'script', globals: globals.browser },
    // Modern JavaScript, as the Google JavaScript style guide asks.
    rules: { 'no-var': 'error', 'prefer-const': 'error', 'prefer-arrow-callback': 'error' }
  },
  {
    files: ['test/load/**/*.js'],
    languageOptions: { ecmaVersion: 2022, sourceType: 'module', globals: { __ENV: 'readonly', __VU: 'readonly', __ITER: 'readonly', console: 'readonly' } }
  },
  {
    files: ['architecture/tools/**/*.mjs'],
    languageOptions: { ecmaVersion: 2022, sourceType: 'module', globals: globals.node }
  }
];
