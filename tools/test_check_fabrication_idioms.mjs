#!/usr/bin/env node
/**
 * Unit and negative regression tests for tools/check_fabrication_idioms.mjs
 * (front-office#108).
 *
 * Uses plain Node (`node:assert/strict`) and isolated temporary directories so
 * none of the read-only sport subtrees (mlb/, nba/, nfl/, wnba/) are ever
 * modified.
 *
 * Usage:
 *   node tools/test_check_fabrication_idioms.mjs
 */

import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = join(__dirname, '..');
// FAB_GUARD_UNDER_TEST lets tools/test_fabrication_guard_mutants.mjs run this
// suite against a mutated copy of the guard.
const GUARD_SCRIPT = process.env.FAB_GUARD_UNDER_TEST || join(__dirname, 'check_fabrication_idioms.mjs');
const guard = await import(pathToFileURL(GUARD_SCRIPT).href);
const REAL_ALLOWLIST = join(__dirname, 'fabrication_guard_allowlist.json');

const EMPTY_ALLOWLIST = JSON.stringify({ schema_version: '1.0', entries: [] }, null, 2);

function withTempWorkspace(files, fn, allowlistJson = EMPTY_ALLOWLIST) {
  const root = mkdtempSync(join(tmpdir(), 'fo-fab-guard-'));
  try {
    for (const [relPath, contents] of Object.entries(files)) {
      const abs = join(root, relPath);
      mkdirSync(dirname(abs), { recursive: true });
      writeFileSync(abs, contents, 'utf8');
    }
    const allowPath = join(root, 'allowlist.json');
    writeFileSync(allowPath, allowlistJson, 'utf8');
    fn(root, allowPath);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

// Child runs must not append to the real Actions job summary (front-office#491
// part 1): drop GITHUB_STEP_SUMMARY unless a test sets it on purpose.
function childEnv(extra = {}) {
  const env = { ...process.env };
  delete env.GITHUB_STEP_SUMMARY;
  return { ...env, ...extra };
}

function runGuard({ rootDir, allowlistPath, env = childEnv() }) {
  const res = spawnSync(
    process.execPath,
    [GUARD_SCRIPT, '--root', rootDir, '--allowlist', allowlistPath],
    { encoding: 'utf8', env }
  );
  return {
    status: res.status,
    stdout: res.stdout || '',
    stderr: res.stderr || '',
    output: `${res.stdout || ''}\n${res.stderr || ''}`,
  };
}

const tests = [];
function test(name, fn) {
  tests.push({ name, fn });
}

test('childEnv() drops an inherited GITHUB_STEP_SUMMARY, keeps one set on purpose', () => {
  const had = Object.prototype.hasOwnProperty.call(process.env, 'GITHUB_STEP_SUMMARY');
  const saved = process.env.GITHUB_STEP_SUMMARY;
  process.env.GITHUB_STEP_SUMMARY = 'inherited-summary.md';
  try {
    assert.equal('GITHUB_STEP_SUMMARY' in childEnv(), false);
    assert.equal(childEnv({ GITHUB_STEP_SUMMARY: 'mine.md' }).GITHUB_STEP_SUMMARY, 'mine.md');
  } finally {
    if (had) process.env.GITHUB_STEP_SUMMARY = saved;
    else delete process.env.GITHUB_STEP_SUMMARY;
  }
});

test('passes (exit 0) on current repository tree', () => {
  const out = execFileSync(process.execPath, [GUARD_SCRIPT, '--root', REPO_ROOT, '--allowlist', REAL_ALLOWLIST], {
    cwd: REPO_ROOT,
    encoding: 'utf8',
    env: childEnv(),
  });
  assert.match(out, /check_fabrication_idioms: OK/);
  assert.match(out, /0 violations/);
});

test('fails (exit 1) on un-allowlisted runif(', () => {
  withTempWorkspace(
    {
      'nba/build_fake.R': [
        '# legitimate header comment',
        'rating <- runif(10, 0, 1)',
        '',
      ].join('\n'),
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 1);
      assert.match(res.output, /nba\/build_fake\.R:2/);
      assert.match(res.output, /\[unreviewed_rng\]/);
      assert.match(res.output, /runif\(/);
    }
  );
});

test('fails (exit 1) on un-allowlisted rnorm( even with set.seed(', () => {
  withTempWorkspace(
    {
      'nfl/build_fake.R': [
        'set.seed(123)',
        'epa_adj <- rnorm(16, mean = 0, sd = 0.05)',
        '',
      ].join('\n'),
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 1);
      assert.match(res.output, /nfl\/build_fake\.R:2/);
      assert.match(res.output, /\[unreviewed_rng\]/);
      assert.match(res.output, /rnorm\(/);
    }
  );
});

test('fails (exit 1) on un-allowlisted sample(', () => {
  withTempWorkspace(
    {
      'mlb/tools/export_fake.R': [
        'winner <- sample(c("NYY", "LAD"), size = 1)',
        '',
      ].join('\n'),
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 1);
      assert.match(res.output, /mlb\/tools\/export_fake\.R:1/);
      assert.match(res.output, /\[unreviewed_rng\]/);
      assert.match(res.output, /sample\(/);
    }
  );
});

test('fails (exit 1) on player-name literal conditional grepl("LeBron"', () => {
  withTempWorkspace(
    {
      'nba/build_fake.R': [
        'players$score <- ifelse(grepl("LeBron", players$player_name), 99.0, players$raw_score)',
        '',
      ].join('\n'),
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 1);
      assert.match(res.output, /nba\/build_fake\.R:1/);
      assert.match(res.output, /\[player_name_override\]/);
      assert.match(res.output, /LeBron/);
    }
  );
});

test('fails (exit 1) on player_name == literal override', () => {
  withTempWorkspace(
    {
      'wnba/build_fake.R': [
        'df$rating <- ifelse(df$player_name == "A\'ja Wilson", 98.5, df$rating)',
        '',
      ].join('\n'),
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 1);
      assert.match(res.output, /wnba\/build_fake\.R:1/);
      assert.match(res.output, /\[player_name_override\]/);
    }
  );
});

test('fails (exit 1) on affine pmin(pmax( box-score clamp formula', () => {
  withTempWorkspace(
    {
      'nba/build_fake.R': [
        'skill <- pmin(pmax(0.45 * pts_per36 + 0.30 * ast_per36 + 12.0, 40), 99)',
        '',
      ].join('\n'),
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 1);
      assert.match(res.output, /nba\/build_fake\.R:1/);
      assert.match(res.output, /\[affine_clamp_formula\]/);
      assert.match(res.output, /pmin\(pmax\(/);
    }
  );
});

test('fails (exit 1) on clamp( box-score helper call', () => {
  withTempWorkspace(
    {
      'nfl/export_fake.R': [
        'score <- clamp(0.6 * epa + 50, 15, 99)',
        '',
      ].join('\n'),
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 1);
      assert.match(res.output, /nfl\/export_fake\.R:1/);
      assert.match(res.output, /\[affine_clamp_formula\]/);
      assert.match(res.output, /clamp\(/);
    }
  );
});

test('fails (exit 1) on un-allowlisted tribble( and numeric c(...) vectors', () => {
  withTempWorkspace(
    {
      'nba/build_fake.R': [
        'weights <- c(0.41, 0.32, 0.27)',
        'overrides <- tribble(~team, ~boost, "BOS", 4.5)',
        '',
      ].join('\n'),
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 1);
      assert.match(res.output, /nba\/build_fake\.R:1 \[hardcoded_metric_vector\]/);
      assert.match(res.output, /nba\/build_fake\.R:2 \[hardcoded_metric_vector\]/);
    }
  );
});

test('respects R # comments and safe log-loss / PBP / %in% code', () => {
  withTempWorkspace(
    {
      'nba/build_clean.R': [
        '# Purged old fabrication: runif(1); rnorm(5); sample(1:3)',
        '# Never do grepl("LeBron", player_name) or pmin(pmax(pts * 0.5 + 10, 0), 100)',
        '# Nor tribble(~a, 1) or c(1.1, 2.2, 3.3)',
        'hex_palette <- c("#1b9e77", "#d95f02", "#7570b3")',
        'p <- pmin(pmax(raw_prob, 1e-6), 1 - 1e-6)',
        'is_ft <- grepl("Free Throw", type_text, ignore.case = TRUE)',
        'shots <- shots[shots$score_value %in% c(0, 2, 3), ]',
        '',
      ].join('\n'),
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 0, `Expected pass, got:\n${res.output}`);
      assert.match(res.output, /0 violations/);
    }
  );
});

test('fails (exit 1) when an allow-listed RNG file drops set.seed(', () => {
  withTempWorkspace(
    {
      'wnba/export_web_json.R': [
        'sim <- function(p) if (runif(1) < p) 1L else 0L',
        '',
      ].join('\n'),
    },
    (root) => {
      const res = runGuard({ rootDir: root, allowlistPath: REAL_ALLOWLIST });
      assert.equal(res.status, 1);
      assert.match(res.output, /wnba\/export_web_json\.R:1 \[unreviewed_rng\]/);
      assert.match(res.output, /requires set\.seed\(\)/);
    }
  );
});

test('skips archive/ and renv/ directories and non-builder R files', () => {
  withTempWorkspace(
    {
      'nba/build_ok.R': 'x <- 1 + 1\n',
      'nba/archive/build_old.R': 'x <- runif(1)\n',
      'nba/renv/build_pkg.R': 'x <- rnorm(1)\n',
      'nba/helper_utils.R': 'x <- sample(1:5, 1)\n',
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 0, `Expected pass, got:\n${res.output}`);
      assert.match(res.output, /scanned 1 R file\(s\)/);
    }
  );
});

test('reports every skipped R file with its reason, plus scanned/skipped counts (front-office#491 part 1)', () => {
  const allow = JSON.stringify({
    schema_version: '1.0',
    entries: [],
    exclusions: [{ file: 'nba/tests/build_fixture.R', justification: 'Test fixture writer into a temp dir.' }],
  });
  withTempWorkspace(
    {
      'nba/build_ok.R': 'x <- 1 + 1\n',
      'nba/helper_utils.R': 'x <- sample(1:5, 1)\n',
      'nba/tests/build_fixture.R': 'x <- runif(1)\n',
      'nba/archive/build_old.R': 'x <- runif(1)\n',
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 0, `Expected pass, got:\n${res.output}`);
      assert.match(res.output, /\[SKIPPED\] nba\/helper_utils\.R \(reason: no class matched\)/);
      // An excluded file is listed once, as [EXCLUDED], not again as [SKIPPED].
      assert.match(res.output, /\[EXCLUDED\] nba\/tests\/build_fixture\.R .*justification: Test fixture writer/);
      assert.doesNotMatch(res.output, /\[SKIPPED\] nba\/tests\/build_fixture\.R/);
      // Skipped directories (archive/, renv/) are not R scripts the guard considers at all.
      assert.doesNotMatch(res.output, /build_old\.R/);
      assert.match(res.output, /scanned 1 R file\(s\), skipped 2 \(1 no class matched, 1 excluded\)/);
    },
    allow
  );
});

test('writes scanned and skipped lists to the job summary when GITHUB_STEP_SUMMARY is set', () => {
  withTempWorkspace(
    { 'nba/build_ok.R': 'x <- 1\n', 'nba/helper_utils.R': 'x <- 2\n' },
    (root, allowPath) => {
      const summary = join(root, 'summary.md');
      const res = runGuard({ rootDir: root, allowlistPath: allowPath, env: childEnv({ GITHUB_STEP_SUMMARY: summary }) });
      assert.equal(res.status, 0, res.stderr);
      const text = readFileSync(summary, 'utf8');
      assert.match(text, /Scanned: 1/);
      assert.match(text, /Skipped: 1/);
      assert.match(text, /`nba\/helper_utils\.R` \| no class matched/);
    }
  );
});

test('job summary on a failing run: appended, real violation count, every skipped path sorted, excluded included', () => {
  const allow = JSON.stringify({
    schema_version: '1.0',
    entries: [],
    exclusions: [{ file: 'nba/build_aa_fixture.R', justification: 'Test fixture writer into a temp dir.' }],
  });
  const helpers = ['f', 'b', 'e', 'a', 'd', 'c'].map((c) => `nba/helper_${c}.R`);
  withTempWorkspace(
    {
      'nba/build_bad.R': 'x <- runif(1)\ny <- rnorm(1)\n',
      // Sorts before the helpers, so an unsorted (unmatched-then-excluded) list fails.
      'nba/build_aa_fixture.R': 'x <- 1\n',
      ...Object.fromEntries(helpers.map((h) => [h, 'x <- 2\n'])),
    },
    (root, allowPath) => {
      const summary = join(root, 'summary.md');
      writeFileSync(summary, 'EARLIER STEP\n', 'utf8');
      const res = runGuard({ rootDir: root, allowlistPath: allowPath, env: childEnv({ GITHUB_STEP_SUMMARY: summary }) });
      assert.equal(res.status, 1);
      const text = readFileSync(summary, 'utf8');
      assert.match(text, /^EARLIER STEP\n/, 'summary must be appended, not overwritten');
      assert.match(text, /Violations: 2\./);
      assert.match(text, /Skipped: 7 \(6 no class matched, 1 excluded\)/);
      assert.match(text, /`nba\/build_aa_fixture\.R` \| exclusions entry/);
      const listed = [...text.matchAll(/^\| `([^`]+)` \|/gm)].map((m) => m[1]);
      assert.deepEqual(listed, [...helpers, 'nba/build_aa_fixture.R'].sort());
      // Every skipped file is printed to the log too, not a sample.
      for (const h of helpers) assert.match(res.output, new RegExp(`\\[SKIPPED\\] ${h.replace(/[./]/g, '\\$&')} `));
      assert.match(res.output, /FAILED -- 2 unreviewed .* skipped 7 \(6 no class matched, 1 excluded\)/);
    },
    allow
  );
});

test('a job summary that cannot be written never hides violations or crashes a clean run', () => {
  withTempWorkspace(
    { 'nba/build_bad.R': 'x <- runif(1)\n', 'nba/helper_a.R': 'x <- 2\n' },
    (root, allowPath) => {
      // A directory as the summary path makes appendFileSync fail.
      const badSummary = join(root, 'summary_is_a_dir');
      mkdirSync(badSummary);
      const res = runGuard({ rootDir: root, allowlistPath: allowPath, env: childEnv({ GITHUB_STEP_SUMMARY: badSummary }) });
      assert.equal(res.status, 1, res.output);
      assert.match(res.output, /could not write job summary/);
      assert.match(res.output, /build_bad\.R:1 \[unreviewed_rng\]/);
    }
  );
  withTempWorkspace(
    { 'nba/build_ok.R': 'x <- 1\n' },
    (root, allowPath) => {
      const badSummary = join(root, 'summary_is_a_dir');
      mkdirSync(badSummary);
      const res = runGuard({ rootDir: root, allowlistPath: allowPath, env: childEnv({ GITHUB_STEP_SUMMARY: badSummary }) });
      assert.equal(res.status, 0, res.output);
      assert.match(res.output, /check_fabrication_idioms: OK/);
    }
  );
});

test('a real published writer with runif( still fails while skipped files are reported', () => {
  withTempWorkspace(
    {
      'nba/publish_custom_metrics.R': 'p <- list(s = runif(5))\njsonlite::write_json(p, "web/public/data/c.json")\n',
      'nba/helper_utils.R': 'x <- 2\n',
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 1);
      assert.match(res.output, /publish_custom_metrics\.R:1 \[unreviewed_rng\]/);
      assert.match(res.output, /\[SKIPPED\] nba\/helper_utils\.R/);
    }
  );
});

test('flags (exit 1) non-build_ writer to web/public/data with runif(', () => {
  withTempWorkspace(
    {
      'nba/publish_custom_metrics.R': [
        'payload <- list(score = runif(5))',
        'jsonlite::write_json(payload, "web/public/data/custom.json")',
        '',
      ].join('\n'),
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 1);
      assert.match(res.output, /\[SCAN\] nba\/publish_custom_metrics\.R \(reasons: published_writer\)/);
      assert.match(res.output, /nba\/publish_custom_metrics\.R:1 \[unreviewed_rng\]/);
    }
  );
});

test('scans (exit 1) pipeline stage referenced by run_full_pipeline.R', () => {
  withTempWorkspace(
    {
      'nba/run_full_pipeline.R': [
        'run_stage("custom_engine.R", "Run custom engine")',
        '',
      ].join('\n'),
      'nba/custom_engine.R': [
        'val <- rnorm(10)',
        '',
      ].join('\n'),
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 1);
      assert.match(res.output, /\[SCAN\] nba\/custom_engine\.R \(reasons: pipeline_stage\)/);
      assert.match(res.output, /nba\/custom_engine\.R:1 \[unreviewed_rng\]/);
    }
  );
});

test('does not scan research script outside published path or pipeline', () => {
  withTempWorkspace(
    {
      'nba/build_ok.R': 'x <- 1 + 1\n',
      'nba/research/backtest_experiment.R': [
        'sim <- runif(100)',
        'jsonlite::write_json(list(sim = sim), "cache/research_backtest.json")',
        '',
      ].join('\n'),
    },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      assert.equal(res.status, 0, `Expected pass, got:\n${res.output}`);
      assert.match(res.output, /\[SCAN\] nba\/build_ok\.R \(reasons: build_or_export_floor\)/);
      assert.doesNotMatch(res.output, /\[SCAN\] nba\/research\/backtest_experiment\.R/);
      assert.match(res.output, /\[SKIPPED\] nba\/research\/backtest_experiment\.R \(reason: no class matched\)/);
      assert.match(res.output, /scanned 1 R file\(s\)/);
    }
  );
});

test('excluded file requires concrete allowlist justification and passes when justified', () => {
  const files = {
    'nba/build_ok.R': 'x <- 1 + 1\n',
    'nba/tests/test_mock_writer.R': [
      'sim <- runif(3)',
      'jsonlite::write_json(list(sim = sim), file.path(WEB_DATA_DIR, "mock.json"))',
      '',
    ].join('\n'),
  };

  const missingJustAllowlist = JSON.stringify(
    {
      schema_version: '1.0',
      entries: [],
      exclusions: [{ file: 'nba/tests/test_mock_writer.R', justification: 'TODO' }],
    },
    null,
    2
  );
  withTempWorkspace(files, (root, allowPath) => {
    const res = runGuard({ rootDir: root, allowlistPath: allowPath });
    assert.equal(res.status, 1);
    assert.match(res.output, /Allow-list exclusion #0 .* must include a concrete one-line 'justification'/);
  }, missingJustAllowlist);

  const validJustAllowlist = JSON.stringify(
    {
      schema_version: '1.0',
      entries: [],
      exclusions: [
        {
          file: 'nba/tests/test_mock_writer.R',
          justification: 'Unit test fixture writing mock JSON to an isolated temp WEB_DATA_DIR.',
        },
      ],
    },
    null,
    2
  );
  withTempWorkspace(files, (root, allowPath) => {
    const res = runGuard({ rootDir: root, allowlistPath: allowPath });
    assert.equal(res.status, 0, `Expected pass, got:\n${res.output}`);
    assert.match(res.output, /\[EXCLUDED\] nba\/tests\/test_mock_writer\.R/);
    assert.match(res.output, /1 excluded/);
  }, validJustAllowlist);
});

// ---- front-office#493: entry condition covers every file writer ------------

const EXPECTED_WRITERS = [
  'write_json', 'writeLines', 'saveRDS', 'write', 'write.csv', 'write.csv2', 'write.table',
  'write_csv', 'write_lines', 'write_file', 'write_rds', 'fwrite', 'file.copy', 'file.rename',
  'file.append', 'file.symlink', 'file_copy', 'file_move', 'writeBin', 'writeChar', 'ggsave',
  'save', 'write_yaml',
  'write_atomic', 'write_rds_atomic', 'write_json_atomic', 'write_lines_atomic', 'write_csv_atomic',
  'append_csv_rows_atomic', 'write_prediction_log_atomic', 'write_rds_csv_pair_atomic',
];
const ATOMIC_HELPERS = EXPECTED_WRITERS.filter((n) => n.endsWith('_atomic'));
const PUBLISH = 'jsonlite::write_json(payload, file.path(WEB_DATA_DIR, "x.json"))';

function scanText(relPath, text) {
  const root = mkdtempSync(join(tmpdir(), 'fo-fab-guard-'));
  try {
    const abs = join(root, relPath);
    mkdirSync(dirname(abs), { recursive: true });
    writeFileSync(abs, text, 'utf8');
    return guard.scanFile(abs, relPath).findings;
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

function ruleHits(lines, rule) {
  const text = `${[].concat(lines).join('\n')}\n${PUBLISH}\n`;
  return scanText('nba/tools/x.R', text).filter((f) => f.rule === rule).length;
}

test('#493 writer list is exactly the reviewed list', () => {
  assert.deepEqual([...guard.WRITER_NAMES].sort(), [...EXPECTED_WRITERS].sort());
});

test('#493 table: every writer name counts as a file write', () => {
  for (const name of EXPECTED_WRITERS) {
    assert.equal(guard.hasFileWriterCall(`${name}(x, out_path)\n`), true, name);
    assert.equal(guard.hasFileWriterCall(`ns::${name}(x, out_path)\n`), true, `ns::${name}`);
    assert.equal(guard.hasFileWriterCall(`obj$${name}(x, out_path)\n`), true, `obj$${name}`);
    assert.equal(guard.hasFileWriterCall(`my_${name}(x, out_path)\n`), false, `my_${name}`);
  }
  assert.equal(guard.hasFileWriterCall('self$saveRDS(x, out_path)\n'), true, 'self$saveRDS');
  assert.equal(guard.hasFileWriterCall('cat(txt, file = out_path)\n'), true, 'cat(file =)');
  assert.equal(guard.hasFileWriterCall('cat("progress\\n")\n'), false, 'cat to console');
});

test('#493 mutation: the guard regex built without any one writer name misses that name', () => {
  for (const dropped of EXPECTED_WRITERS) {
    const mutant = guard.buildWriterCallRe(EXPECTED_WRITERS.filter((n) => n !== dropped));
    assert.equal(mutant.test(`${dropped}(x, out_path)`), false, `mutant without ${dropped} still matches it`);
    assert.equal(guard.WRITER_CALL_RE.test(`${dropped}(x, out_path)`), true, dropped);
  }
  assert.equal(guard.buildWriterCallRe(EXPECTED_WRITERS).source, guard.WRITER_CALL_RE.source);
});

test('#493 a file writing only through each atomic helper to a published path is selected', () => {
  for (const helper of ATOMIC_HELPERS) {
    withTempWorkspace(
      {
        'nba/tools/publish_thing.R': [
          'payload <- list(score = runif(5))',
          `${helper}(payload, file.path(WEB_DATA_DIR, "thing.json"))`,
          '',
        ].join('\n'),
      },
      (root, allowPath) => {
        const res = runGuard({ rootDir: root, allowlistPath: allowPath });
        assert.equal(res.status, 1, helper);
        assert.match(res.output, /\[SCAN\] nba\/tools\/publish_thing\.R \(reasons: published_writer\)/, helper);
        assert.match(res.output, /publish_thing\.R:1 \[unreviewed_rng\]/, helper);
      }
    );
  }
});

test('#493 A1: writeBin/writeChar into memory is not a file write; into anything else it is', () => {
  const cases = [
    ['readBin(writeBin(x, raw(), size = 4), "numeric", size = 4)', false],
    ['writeBin(x, con = raw())', false],
    ['writeChar(txt, rawConnection(raw(0)))', false],
    ['writeBin(object = v, raw())', true], // named object: target not read, fails closed
    ['writeBin(charToRaw(txt), con)', true],
    ['writeBin(x, file.path(WEB_DATA_DIR, "a.bin"))', true],
    ['writeBin(x, raw_target)', true],
    ['writeBin(v, if (dry) raw() else p_out)', true],
    ['writeBin(con = file(p_out, "wb"), raw(10))', true],
    ['writeBin(v, gzcon(file(p_out, "wb")))', true],
    ['write(x, raw())', true],
    ['writeBin(x, raw()', true],
    // round 2: the target must be one whole raw()/rawConnection() call
    ['writeBin(con = raw(), x)', false],
    ['writeBin(v, raw(0), con = file(p_out, "wb"))', true],
    ['writeBin(x, base::raw(0))', false],
    ['writeBin(v, raw(0) |> open_target(p_out))', true],
    ['writeBin(v, raw(0) %>% { file(p_out, "wb") })', true],
    ['writeBin(v, raw(0) |> (\\(x) file(p_out, "wb"))())', true],
    ['writeBin(v, foo::raw(0))', true],
    ['writeBin(v, rawish(0))', true],
    ['cat(x, file = p', true],
  ];
  for (const [code, expected] of cases) {
    assert.equal(guard.hasFileWriterCall(`${code}\n`), expected, code);
  }
});

test('#493 A2: only the two listed headers, searched with fixed = TRUE in out / <obj>$detail, are cleared', () => {
  const rule = 'player_name_override';
  assert.deepEqual(guard.LOG_HEADERS, ['TEST SUITE SUMMARY', 'NO LIFECYCLE']);
  const cleared = [
    'start <- grep("TEST SUITE SUMMARY", out, fixed = TRUE)',
    'ok <- grepl("NO LIFECYCLE", F4$detail, fixed = TRUE)',
  ];
  for (const code of cleared) assert.equal(ruleHits(code, rule), 0, code);
  const caught = [
    // reviewer regressions (audit review-496 a2_*)
    'df$pts[grepl("Smith", notes)] <- 31.2',
    ['out <- roster$player_name', 'x$adj[grepl("LeBron James", out)] <- 1.15'],
    ['msg <- roster$full_name', 'if (any(grepl("Caitlin Clark", msg))) rating <- 99'],
    'df$war[grepl("Aaron Judge", df$out)] <- 11.2',
    'df$epa[str_detect(log, "Patrick Mahomes")] <- 0.35',
    'pbp$pts[grepl("Nikola Jokic", pbp$detail)] <- 3',
    'df$adj[grepl("Stephen Curry", df[["notes"]])] <- 2',
    'x$adj[grepl("LeBron James", roster$name[out])] <- 1',
    'x$adj[grepl("LeBron James", if (a) nm else out)] <- 1',
    'rating[grep("Shohei Ohtani", messages)] <- 10',
    'x$adj[grepl("LeBron James", x$headline)] <- 1',
    // the cleared shapes, one condition broken at a time
    'start <- grep("TEST SUITE SUMMARY", out)',
    'start <- grep("Test Suite Summary", out, fixed = TRUE)',
    'start <- grep("TEST SUITE SUMMARY", log, fixed = TRUE)',
    'start <- grep("TEST SUITE SUMMARY", x$notes, fixed = TRUE)',
    'start <- grep("TEST SUITE SUMMARY", text, fixed = TRUE)',
    'start <- grep("TEST SUITE SUMMARY", name, fixed = TRUE)',
    'hit <- str_detect(out, "TEST SUITE SUMMARY")',
    'hit <- str_detect(out, "TEST SUITE SUMMARY", fixed = TRUE)',
    'named <- sc$game_id[grepl("Commissioner\'s Cup Championship", sc$notes_headline)]',
    // round 2 (review-496 a2n_*): names in capitals, and the target shapes
    'df$pts[grepl("LEBRON JAMES", out, fixed = TRUE)] <- 31.2',
    'pbp$pts[grepl("NIKOLA JOKIC", pbp$detail, fixed = TRUE)] <- 3',
    'x[grepl("SUMMARY", out, fixed = TRUE)] <- 1',
    'start <- grep("TEST SUITE SUMMARY", detail, fixed = TRUE)',
    'start <- grep("TEST SUITE SUMMARY", res$out, fixed = TRUE)',
    'start <- grep("TEST SUITE SUMMARY", g$box$detail, fixed = TRUE)',
    'start <- grep("TEST SUITE SUMMARY", output_names, fixed = TRUE)',
    'start <- grep("TEST SUITE SUMMARY", out, fixed = T)',
    'ok <- grepl("NO LIFECYCLE", F4$detail_text, fixed = TRUE)',
  ];
  for (const code of caught) assert.equal(ruleHits(code, rule), 1, String(code));
});

test('#493 A3: only an integer 0L counter that the file increments is cleared', () => {
  const rule = 'hardcoded_metric_vector';
  const counter = 'counts <- c(live = 0L, season_final = 0L, archived = 0L)';
  const inc = '  counts[[lc]] <- counts[[lc]] + 1L';
  assert.equal(ruleHits([counter, 'for (lc in x) {', inc, '}'], rule), 0, 'counter');
  const caught = [
    [counter],
    ['counts <- c(live = 0, season_final = 0, archived = 0)', inc.replace(/counts/g, 'counts')],
    ['counts <- c(a = 0.5, b = 0.2, c = 0.3)', 'counts[[k]] <- counts[[k]] + 1L'],
    ['counts <- c(live = 0L, season_final = 3L, archived = 0L)', inc],
    ['counts <- c(0L, 0L, 0L)', 'counts[[k]] <- counts[[k]] + 1L'],
    ['payload$adj <- c(pts = 0L, reb = 0L, ast = 0L) + 4.5', 'payload$adj[[k]] <- payload$adj[[k]] + 1L'],
    ['counts <- c(live = 0L, season_final = 0L, archived = 0L)', 'counts[[lc]] <- counts[[lc]] + 27.5'],
    // reviewer regressions (a3_*)
    ['stats <- c(pts = 0, reb = 0, ast = 0)', 'stats["pts"] <- 27.1'],
    ['payload$adj <- c(pts = 0, reb = 0, ast = 0) + 4.5'],
    ['payload$war <- c(judge = 0, soto = 0, ohtani = 0)'],
    ['s <- c(pts = 0, reb = 0, ast = 0, stl = 0)', 's[1:2] <- c(27.1, 7.4)'],
    ['w <- c(elo = 0, form = 0, rest = 0)', 'payload$pred <- sum(w * feats)'],
    ['payload$w <- c(0, 0, 0)'],
    // round 2 (review-496 a3n_*): typed increments, plain fills, other names
    [counter, 'stats <- counts', 'counts[["live"]] <- counts[["live"]] + 27L'],
    [counter, inc, 'counts[["live"]] <- 31L'],
    [counter, inc, 'counts$archived <- 12L'],
    [counter, inc, 'counts <- replace(counts, 2, 27L)'],
    [counter, 'other[[k]] <- other[[k]] + 1L'],
    ['counts <- c(live = 0L, season_final = 0L, archived = 0L); payload$x <- 1', inc],
    ['payload$counts <- c(live = 0L, season_final = 0L, archived = 0L)', 'payload$counts[[k]] <- payload$counts[[k]] + 1L'],
    // round 3 (review-496 a3r_*): other write forms after one real increment
    [counter, 'counts[["live"]] <- 27L; counts[["live"]] <- counts[["live"]] + 1L'],
    [counter, inc, '27L -> counts[["live"]]'],
    [counter, inc, '27L ->> counts'],
    [counter, 'f <- function() {', inc, '  counts[["live"]] <<- 27L', '}'],
    [counter, inc, 'if (TRUE) counts[["live"]] <- 27L'],
    [counter, inc, 'counts[["live"]][1] <- 27L'],
    [counter, inc, '(counts[["live"]] <- 27L)'],
    [counter, inc, 'assign("counts", counts + 27L)'],
    [counter, inc, 'counts = c(live = 27L, season_final = 0L, archived = 0L)'],
    [counter, inc, 'counts = replace(counts, 1, 27L)'],
    [counter, 'for (i in seq_len(27)) { counts[["live"]] <- counts[["live"]] + 1L }'],
  ];
  for (const code of caught) assert.ok(ruleHits(code, rule) >= 1, code.join(' | '));
});

test('#493 A4: only a literal vector that is the whole 2nd argument of if (!identical()) / expect_identical() is cleared', () => {
  const rule = 'hardcoded_metric_vector';
  const cleared = [
    'if (!identical(lo, c(50L, 60L, 70L, 80L, 90L))) p <- c(p, "buckets")',
    'expect_identical(f(x), c(1, 2, 3))',
  ];
  for (const code of cleared) assert.equal(ruleHits(code, rule), 0, code);
  const caught = [
    'expect_identical(f(c(10, 5, 0)), c("SP", "RP", NA))',
    'out$ppg <- if (identical(a, b)) c(27.1, 25.3, 24.8) else NULL',
    'identical(a, b); ppg <- c(27.1, 25.3, 24.8)',
    'if (!identical(base + c(27.1, 25.3, 24.8), y)) stop()',
    'if (!identical(x, y, c(27.1, 25.3, 24.8))) stop()',
    'if (!identical(x, c(27.1, 25.3, 24.8), num.eq = FALSE)) stop()',
    'y <- if (ok) identical(x, c(27.1, 25.3, 24.8))',
    'y <- expect_identical(x, c(27.1, 25.3, 24.8))',
    'testthat::expect_identical(x, c(27.1, 25.3, 24.8))',
    // lookalikes and other comparers are not exempt
    'if (!my_identical(x, c(27.1, 25.3, 24.8))) stop()',
    'expect_equal(f(x), c(27.1, 25.3, 24.8))',
    'if (!all.equal(x, c(27.1, 25.3, 24.8))) stop()',
    // reviewer regressions (a4_*)
    'identical(x, c(27.1, 25.3, 24.8))',
    ['identical(x, c(27.1, 25.3, 24.8) -> ppg)', 'payload$ppg <- ppg'],
    ['identical(x, c(27.1, 25.3, 24.8) |> assign(x = "ppg"))', 'payload$ppg <- ppg'],
    'payload$ppg <- pick(identical(sep, "("), c(27.1, 25.3, 24.8))',
    'flag <- identical(x, c(27.1, 25.3, 24.8) * k)',
    'identical(x, y = c(27.1, 25.3, 24.8) -> ppg)',
    'expect_identical({ ppg <- c(27.1, 25.3, 24.8); ppg }, y)',
    'if (!identical(x, c(27.1, ppg <- 25.3, 24.8, 22.0))) stop()',
  ];
  for (const code of caught) assert.ok(ruleHits(code, rule) >= 1, String(code));
});

test('#493 A5: only a literal-epsilon clip of a value or a literal-free stats::pnorm() call is cleared', () => {
  const rule = 'affine_clamp_formula';
  const cleared = [
    'pmin(pmax(stats::pnorm(predicted_margin / sigma), 1e-4), 1 - 1e-4)',
    'p <- pmin(pmax(p, 1e-6), 1 - 1e-6)',
    'll <- -mean(y * log(pmin(pmax(p, 1e-6), 1-1e-6)) + (1 - y) * log(1 - pmin(pmax(p, 1e-6), 1-1e-6)))',
    ['p <- pmin(pmax(p, 1e-6), 1 - 1e-6)', '-mean(p)'],
    'p <- pmin(pmax(pnorm(z / s), 1e-6), 1 - 1e-6)',
  ];
  for (const code of cleared) assert.equal(ruleHits(code, rule), 0, String(code));
  const caught = [
    'p <- pmin(pmax(p, clip), 1 - clip)',
    'p <- pmin(pmax(p, LIVE_WP_PROB_CLIP), 1 - LIVE_WP_PROB_CLIP)',
    'p <- pmin(pmax(0.4 * x + 0.3, clip), 1 - clip)',
    'pmin(pmax(stats::pnorm(m / s) * 0.9 + 0.05, 1e-4), 1 - 1e-4)',
    'pmin(pmax(qnorm(m / s), 1e-4), 1 - 1e-4)',
    'pmin(pmax(plogis(a + b * x), 1e-6), 1 - 1e-6)',
    'p <- pmin(pmax(x * 0.3, 1e-6), 1 - 1e-6)',
    // reviewer regressions (a5_*)
    ['PROB_CLIP <- 0.2', 'p <- pmin(pmax(p, PROB_CLIP), 1 - PROB_CLIP)'],
    ['steps <- 0.3', 'p <- pmin(pmax(p, steps), 1 - steps)'],
    'p <- pmin(pmax(plogis(0.31 * elo_diff + 0.12 * rest - 0.4), 1e-6), 1 - 1e-6)',
    'p <- pmin(pmax(stats::pnorm(0.4 * x + 0.3), 1e-6), 1 - 1e-6)',
    'p <- pmin(pmax(p, clip), 1 - clip, 0.4 * x + 0.3)',
    'p <- pmin(pmax(p, 1e-6), 1 - 1e-6, 0.4 * x + 0.3)',
    'p <- pmin(pmax(p, 1e-6, 0.4 * x + 0.3), 1 - 1e-6)',
    'p <- 0.25 + 0.5 * pmin(pmax(p, clip), 1 - clip)',
    'p <- 0.25 + 0.5 * pmin(pmax(p, 1e-6), 1 - 1e-6)',
    'p <- 0.1 + pmin(pmax(p, 1e-6), 1 - 1e-6)',
    'p <- pmin(pmax(p, 1e-6), 1 - 1e-6) - 0.05',
    'p <- pmin(pmax(p, 1e-6), 1 - 1e-6) * 0.5 + 0.25',
    'p <- pmin(pmax(clip_p, 0.3), 1 - clip_p)',
    'p <- pmin(pmax(plogis(-1.1 + 0.8 * home + 0.05 * rest_days), WP_CLIP), 1 - WP_CLIP)',
    'p <- pmin(pmax(p, 1e-6), 1 - 1e-6, stats::pnorm(2.5 * x))',
    'p <- pmin(pmax(stats::pnorm(z), 1e-6, 0.3 * w), 1 - 1e-6)',
    'p <- pmin(pmax(pnorm(0.4 * x + 0.3 * y - 1.2), 1e-6), 1 - 1e-6)',
    // round 2 (review-496 mutants)
    'p <- pmin(pmax(p, 1e-6, 0.4), 1 - 1e-6)',
    'p <- 2.1 - pmin(pmax(p, 1e-6), 1 - 1e-6)',
    'p <- pmin(pmax(stats::pnorm(2 * x), 1e-6), 1 - 1e-6)',
    'p <- pmin(pmax(stats::pnorm(z / .5), 1e-6), 1 - 1e-6)',
    'p <- pmin(pmax(stats::pnorm(z*2), 1e-6), 1 - 1e-6)',
    'p <- pmin(pmax(foo::pnorm(z / s), 1e-6), 1 - 1e-6)',
    'p <- pmin(pmax(1e-6, 0.4 * x + 0.3), 1 - 1e-6)',
    'p <- pmin(pmax(stats::plogis(z / s), 1e-4), 1 - 1e-4)',
    'p <- pmin(pmax(stats::pnorm(z) * k, 1e-4), 1 - 1e-4)',
  ];
  for (const code of caught) assert.equal(ruleHits(code, rule), 1, String(code));
});

// ---- kailot-harris/front-office#502: allow-list entries for research study scripts ----
// These study scripts write only research output, so each of their entries must say
// what the flagged line feeds and that the script writes only under docs/research/
// (and its own cache). A reason left empty, generic or copied from another entry is
// refused here. Study entries made before kailot-harris/front-office#502 keep their
// own wording; add a study script here when its entries are written.
const STUDY_FILES = new Set([
  'nba/tools/q13_forecast_study.R',
  'nba/tools/prior_season_study.R',
  'nba/tools/absence_forecast_study.R',
  'mlb/tools/home_advantage_study.R',
  'nfl/tools/live_wp_playoffs_study.R',
  'wnba/tools/clutch_defense_reliability_study.R',
]);
const STUDY_FILE_RE = { test: (file) => STUDY_FILES.has(file) };
const GENERIC_REASONS = /^(research( only)?|research study|study script|not published|reviewed|safe|ok|n\/a)\.?$/i;

function studyEntryProblems(entries) {
  const problems = [];
  const seen = new Map();
  for (const e of entries) {
    const why = typeof e.justification === 'string' ? e.justification.trim() : '';
    if (seen.has(why)) seen.get(why).push(e.file); else seen.set(why, [e.file]);
    if (!STUDY_FILE_RE.test(e.file)) continue;
    if (why.length < 60) problems.push(`${e.file} [${e.pattern}]: reason shorter than 60 characters`);
    if (GENERIC_REASONS.test(why)) problems.push(`${e.file} [${e.pattern}]: generic reason`);
    if (!/docs\/research\//.test(why)) problems.push(`${e.file} [${e.pattern}]: reason does not say the script writes only under docs/research/`);
  }
  for (const e of entries) {
    if (!STUDY_FILE_RE.test(e.file)) continue;
    if (seen.get(e.justification.trim()).length > 1) problems.push(`${e.file} [${e.pattern}]: reason reused by another entry`);
  }
  return problems;
}

test('kailot-harris/front-office#502: every study-script entry has its own specific reason', () => {
  const entries = JSON.parse(readFileSync(REAL_ALLOWLIST, 'utf8')).entries;
  assert.ok(entries.filter((e) => STUDY_FILE_RE.test(e.file)).length >= 20, 'the study entries are present');
  assert.deepEqual(studyEntryProblems(entries), []);
});

test('kailot-harris/front-office#502: an empty, generic or copied study reason is refused', () => {
  const entries = JSON.parse(readFileSync(REAL_ALLOWLIST, 'utf8')).entries;
  const study = entries.findIndex((e) => STUDY_FILE_RE.test(e.file));
  const other = entries.findIndex((e) => !STUDY_FILE_RE.test(e.file));
  const withReason = (why) => entries.map((e, i) => (i === study ? { ...e, justification: why } : e));
  assert.match(studyEntryProblems(withReason('Research only.')).join('\n'), /generic reason/);
  assert.match(studyEntryProblems(withReason('Seeded bootstrap for an interval, never published data.')).join('\n'), /shorter than 60|docs\/research/);
  assert.match(studyEntryProblems(withReason(entries[other].justification)).join('\n'), /reused by another entry/);
  // an empty reason never loads at all
  withTempWorkspace({}, (root, allowPath) => {
    assert.throws(() => guard.loadAllowlist(allowPath), /justification/);
  }, JSON.stringify({ entries: [{ ...entries[study], justification: '' }] }));
});

test('kailot-harris/front-office#502: study entries clear only their own lines', () => {
  const study = [
    'library(jsonlite)',
    'LEDGER_PATH <- file.path("..", "..", "web", "public", "data", "forecast_ledger.json")',
    'SEED <- 559L',
    'set.seed(SEED)',
    'bk <- replicate(1000, { i <- sample.int(nU, nU, TRUE); i })',
    'samp <- sample(nrow(tg), 600)',
    'for (cl in sum_cols) tg2[[cl]][late] <- tg2[[cl]][late] * runif(sum(late), 0.2, 3) + 1',
    'saveRDS(samp, file.path("cache", "q13", "fit_objects.rds"))',
  ];
  const run = (extra) => withTempWorkspace({ 'nba/tools/q13_forecast_study.R': [...study, ...extra].join('\n') + '\n' }, (root) => {
    const res = runGuard({ rootDir: root, allowlistPath: REAL_ALLOWLIST });
    extra.length === 0
      ? assert.equal(res.status, 0, res.output)
      : (assert.equal(res.status, 1, res.output), assert.match(res.output, /q13_forecast_study\.R:9 \[unreviewed_rng\]/));
  }, '');
  run([]);
  // a new random draw in the same file is not covered by any entry
  run(['noise <- rnorm(30, 0, 1)']);
  // an entry is keyed by the flagged text: an edited draw is flagged again
  run(['samp2 <- sample(nrow(tg), 700)']);
});

let passed = 0;
for (const { name, fn } of tests) {
  try {
    fn();
    passed += 1;
    console.log(`PASS: ${name}`);
  } catch (err) {
    console.error(`FAIL: ${name}`);
    console.error(err);
    process.exitCode = 1;
  }
}

if (process.exitCode) {
  console.error(`\ntest_check_fabrication_idioms: FAILED (${passed}/${tests.length} passed)`);
} else {
  console.log(`\ntest_check_fabrication_idioms: OK (${passed}/${tests.length} tests passed)`);
}
