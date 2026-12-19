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
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as guard from './check_fabrication_idioms.mjs';

const __dirname = dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = join(__dirname, '..');
const GUARD_SCRIPT = join(__dirname, 'check_fabrication_idioms.mjs');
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

function runGuard({ rootDir, allowlistPath }) {
  const res = spawnSync(
    process.execPath,
    [GUARD_SCRIPT, '--root', rootDir, '--allowlist', allowlistPath],
    { encoding: 'utf8' }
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

test('passes (exit 0) on current repository tree', () => {
  const out = execFileSync(process.execPath, [GUARD_SCRIPT], {
    cwd: REPO_ROOT,
    encoding: 'utf8',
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
      assert.doesNotMatch(res.output, /backtest_experiment\.R/);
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

test('#493 writer list is exactly the reviewed list', () => {
  assert.deepEqual([...guard.WRITER_NAMES].sort(), [...EXPECTED_WRITERS].sort());
});

test('#493 table: every writer name counts as a file write', () => {
  for (const name of EXPECTED_WRITERS) {
    assert.equal(guard.hasFileWriterCall(`${name}(x, out_path)\n`), true, name);
    assert.equal(guard.hasFileWriterCall(`ns::${name}(x, out_path)\n`), true, `ns::${name}`);
    assert.equal(guard.hasFileWriterCall(`my_${name}(x, out_path)\n`), false, `my_${name}`);
  }
  assert.equal(guard.hasFileWriterCall('cat(txt, file = out_path)\n'), true, 'cat(file =)');
  assert.equal(guard.hasFileWriterCall('cat("progress\\n")\n'), false, 'cat to console');
});

test('#493 mutation: dropping any one writer name makes the table fail', () => {
  for (const dropped of EXPECTED_WRITERS) {
    const rest = EXPECTED_WRITERS.filter((n) => n !== dropped)
      .sort((a, b) => b.length - a.length)
      .map((n) => n.replace(/[.*+?^${}()|[\]\\]/g, '\\let passed = 0;'));
    const mutant = new RegExp(`(?<![A-Za-z0-9_.$@])(${rest.join('|')})\\s*\\(`);
    assert.equal(mutant.test(`${dropped}(x, out_path)`), false, `mutant without ${dropped} still matches it`);
    assert.equal(guard.WRITER_CALL_RE.test(`${dropped}(x, out_path)`), true, dropped);
  }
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

test('#493 writeBin/writeChar into memory is not a file write; into a connection it is', () => {
  const cases = [
    ['readBin(writeBin(x, raw(), size = 4), "numeric", size = 4)', false],
    ['writeBin(x, con = raw())', false],
    ['writeChar(txt, rawConnection(raw(0)))', false],
    ['writeBin(charToRaw(txt), con)', true],
    ['writeBin(x, file.path(WEB_DATA_DIR, "a.bin"))', true],
    ['writeBin(x, raw_target)', true],
    ['write(x, raw())', true],
    ['writeBin(x, raw()', true],
  ];
  for (const [code, expected] of cases) {
    assert.equal(guard.hasFileWriterCall(`${code}\n`), expected, code);
  }
});

function ruleHits(text, rule) {
  return scanText('nba/tools/x.R', `${text}\n`).filter((f) => f.rule === rule).length;
}

test('#493 player_name_override skips a fixed header searched in log output or a message field', () => {
  const rule = 'player_name_override';
  const cleared = [
    'start <- grep("TEST SUITE SUMMARY", out, fixed = TRUE)',
    'ok <- grepl("NO LIFECYCLE", F4$detail, fixed = TRUE)',
    'named <- sc$game_id[grepl("Commissioner\'s Cup Championship", sc$notes_headline)]',
  ];
  for (const code of cleared) assert.equal(ruleHits(code, rule), 0, code);
  const caught = [
    'x$adj[grepl("LeBron James", x$player_name)] <- 1',
    'x$adj[grepl("LeBron James", x$headline)] <- 1',
    'x$adj[grepl("Out Of Bounds", x$player)] <- 1',
    'x$adj[grepl("Caitlin Clark", x$details_raw)] <- 1',
  ];
  for (const code of caught) assert.equal(ruleHits(code, rule), 1, code);
});

test('#493 hardcoded_metric_vector skips zeroed named counters and identical() expectations', () => {
  const rule = 'hardcoded_metric_vector';
  const cleared = [
    'counts <- c(live = 0L, season_final = 0L, archived = 0L)',
    'if (!identical(lo, c(50L, 60L, 70L, 80L, 90L))) stop("buckets")',
    'expect_identical(f(x), c(1, 2, 3))',
  ];
  for (const code of cleared) assert.equal(ruleHits(code, rule), 0, code);
  const caught = [
    'counts <- c(live = 0L, season_final = 3L, archived = 0L)',
    'counts <- c(0, 0, 0)',
    'expect_identical(f(c(10, 5, 0)), c("SP", "RP", NA))',
    'out$ppg <- if (identical(a, b)) c(27.1, 25.3, 24.8) else NULL',
    'identical(a, b); ppg <- c(27.1, 25.3, 24.8)',
    'identical(base + c(27.1, 25.3, 24.8), y)',
  ];
  for (const code of caught) assert.ok(ruleHits(code, rule) >= 1, code);
});

test('#493 affine_clamp_formula exempts a named-constant clip and a whole probability-link call', () => {
  const rule = 'affine_clamp_formula';
  const cleared = [
    'p <- pmin(pmax(p, clip), 1 - clip)',
    'p <- pmin(pmax(p, LIVE_WP_PROB_CLIP), 1 - LIVE_WP_PROB_CLIP)',
    'pmin(pmax(stats::pnorm(predicted_margin / sigma), 1e-4), 1 - 1e-4)',
    'pmin(pmax(plogis(a + b * x), 1e-6), 1 - 1e-6)',
  ];
  for (const code of cleared) assert.equal(ruleHits(code, rule), 0, code);
  const caught = [
    'p <- pmin(pmax(0.4 * x + 0.3, clip), 1 - clip)',
    'p <- pmin(pmax(p, CLIP), 1 - OTHER_CLIP)',
    'p <- pmin(pmax(p, lo_v), 1 - lo_v)',
    'p <- pmin(pmax(p, floor_v), 1 - floor_v + 0.2)',
    'pmin(pmax(stats::pnorm(m / s) * 0.9 + 0.05, 1e-4), 1 - 1e-4)',
    'pmin(pmax(qnorm(m / s), 1e-4), 1 - 1e-4)',
  ];
  for (const code of caught) assert.equal(ruleHits(code, rule), 1, code);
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
