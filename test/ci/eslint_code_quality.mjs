// An ESLint formatter that writes a GitLab Code Quality report, so a merge
// request lists the findings it adds or fixes (.gitlab-ci.yml, job eslint):
//   npx eslint -f ./test/ci/eslint_code_quality.mjs -o gl-code-quality-eslint.json ...
// Format: https://docs.gitlab.com/ci/testing/code_quality/
import { createHash } from 'node:crypto';
import { relative } from 'node:path';

export default function (results, context) {
  const seen = new Map();
  return JSON.stringify(results.flatMap((result) => {
    const path = relative(context.cwd, result.filePath);
    return result.messages.map((m) => {
      const check = m.ruleId || 'eslint';
      // Unique per finding; GitLab compares them to tell new from fixed findings.
      const base = createHash('sha256').update([path, check, m.message].join('\0')).digest('hex');
      seen.set(base, (seen.get(base) || 0) + 1);
      return {
        description: `${check}: ${m.message}`,
        check_name: check,
        fingerprint: `${base}-${seen.get(base)}`,
        severity: m.fatal ? 'blocker' : m.severity === 2 ? 'major' : 'minor',
        location: { path, lines: { begin: m.line || 1 } }
      };
    });
  }), null, 2);
}
