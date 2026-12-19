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
import {
  classifyPublishedWriter,
  stripRCommentsPreserveLines,
  PUBLISHED_TARGET_RE,
  WRITER_CALL_RE,
} from './check_fabrication_idioms.mjs';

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

// ---------------------------------------------------------------------------
// published_writer is decided by the write TARGET (front-office#492)
// ---------------------------------------------------------------------------

/** Runs the guard on one R file (plus a clean build_ floor file) and reports whether it was scanned. */
const SOURCED_STUBS = {
  'nba/pbp_cache_utils.R': 'pbp_ok <- TRUE\n',
  'nba/tools/build_forecast_ledger.R': 'ledger_ok <- TRUE\n',
};

function scanOneFile(relPath, lines) {
  let result;
  withTempWorkspace(
    // helper files the study shapes source: code from a file that is not in the repo keeps a file scanned
    { 'nba/build_ok.R': 'x <- 1 + 1\n', ...SOURCED_STUBS, [relPath]: `${lines.join('\n')}\n` },
    (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      const esc = relPath.replace(/[.*+?^${}()|[\]\\/]/g, '\\$&');
      result = {
        ...res,
        scanned: new RegExp(`\\[SCAN\\] ${esc} \\(reasons: published_writer\\)`).test(res.output),
      };
    }
  );
  return result;
}

function assertNotScanned(relPath, lines) {
  const res = scanOneFile(relPath, lines);
  assert.equal(res.scanned, false, `expected ${relPath} not to be scanned:\n${res.output}`);
  assert.equal(res.status, 0, `expected pass:\n${res.output}`);
}

function assertScannedAndFails(relPath, lines) {
  const res = scanOneFile(relPath, lines);
  assert.equal(res.scanned, true, `expected ${relPath} to be scanned as published_writer:\n${res.output}`);
  assert.equal(res.status, 1, `expected the RNG call to fail:\n${res.output}`);
  assert.match(res.output, /\[unreviewed_rng\]/);
}

test('script that only reads the published folder (and writes to cache/) is not scanned', () => {
  assertNotScanned('nba/tools/reader_only.R', [
    'led <- jsonlite::fromJSON("web/public/data/forecast_ledger.json")',
    'saveRDS(led, file.path("cache", "ledger_copy.rds"))',
    'if (file.exists(file.path(WEB_DATA_DIR, "teams.json"))) x <- readRDS("cache/a.rds")',
    'boot <- sample(nrow(led), replace = TRUE)',
    'print(mean(boot))',
  ]);
});

test('script that reads the ledger and writes elsewhere is not scanned', () => {
  assertNotScanned('nba/tools/ledger_study.R', [
    'LEDGER_PATH <- Sys.getenv("X_LEDGER", file.path("..", "..", "web", "public", "data", "forecast_ledger.json"))',
    'OUT <- file.path("docs", "research")',
    'led <- jsonlite::fromJSON(LEDGER_PATH, simplifyVector = TRUE)',
    'res <- list(boot = sample(10, replace = TRUE), ledger = list(file = LEDGER_PATH, md5 = unname(tools::md5sum(LEDGER_PATH))))',
    'jsonlite::write_json(res, file.path(OUT, "ledger_study.json"))',
    'saveRDS(res, file.path("cache", "ledger_study.rds"))',
    'writeLines("done")',
  ]);
});

test('direct writer to the published folder is scanned and fails on RNG', () => {
  assertScannedAndFails('nba/tools/direct_writer.R', [
    'x <- sample(10)',
    'saveRDS(x, "web/public/data/direct.rds")',
  ]);
});

test('writer through one variable hop is scanned', () => {
  assertScannedAndFails('nba/tools/one_hop.R', [
    'out <- "web/public/data/one_hop.json"',
    'writeLines(jsonlite::toJSON(list(x = runif(3))), out)',
  ]);
});

test('writer through two variable hops is scanned', () => {
  assertScannedAndFails('nba/tools/two_hops.R', [
    'base <- file.path("web", "public", "data")',
    'games_dir <- file.path(base, "games")',
    'target <- file.path(games_dir, "g1.json")',
    'jsonlite::write_json(list(x = rnorm(3)), path = target)',
  ]);
});

test('file.path(WEB_DATA_DIR, ...) writer is scanned', () => {
  assertScannedAndFails('nba/tools/web_data_dir_writer.R', [
    'payload <- list(x = sample(5))',
    'jsonlite::write_json(payload, file.path(WEB_DATA_DIR, "board.json"))',
  ]);
});

test('unresolvable writer target in a file naming the folder is scanned (fail closed)', () => {
  assertScannedAndFails('nba/tools/unresolved_target.R', [
    'led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "forecast_ledger.json"))',
    'out_dir <- resolve_output_dir()',
    'jsonlite::write_json(list(x = sample(3)), file.path(out_dir, "a.json"))',
  ]);
  assertScannedAndFails('nba/tools/unresolved_param.R', [
    'led <- jsonlite::fromJSON("web/public/data/forecast_ledger.json")',
    'save_it <- function(x, path) saveRDS(x, path)',
    'boot <- sample(10)',
  ]);
});

test('one published and one non-published write is scanned', () => {
  assertScannedAndFails('nba/tools/mixed_writes.R', [
    'x <- sample(10)',
    'saveRDS(x, file.path("cache", "x.rds"))',
    'jsonlite::write_json(x, file.path("web", "public", "data", "x.json"))',
  ]);
});

test('published path handed to an unknown helper is scanned (fail closed)', () => {
  assertScannedAndFails('nba/tools/helper_writer.R', [
    'source("R/atomic_io.R")',
    'x <- sample(10)',
    'saveRDS(x, file.path("cache", "x.rds"))',
    'write_json_atomic(list(x = x), file.path(WEB_DATA_DIR, "x.json"))',
  ]);
});

test('temp file renamed into the published folder is scanned', () => {
  assertScannedAndFails('nba/tools/atomic_rename.R', [
    'final <- file.path(WEB_DATA_DIR, "x.json")',
    'tmp <- tempfile(tmpdir = dirname(final))',
    'writeLines(jsonlite::toJSON(list(x = sample(3))), tmp)',
    'file.rename(tmp, final)',
  ]);
});

test('local wrapper is followed through its call sites', () => {
  assertScannedAndFails('nba/tools/wrapper_published.R', [
    'wj <- function(x, path) writeLines(jsonlite::toJSON(x), path)',
    'wj(list(a = sample(3)), file.path("docs", "research", "a.json"))',
    'wj(list(b = 1), file.path(WEB_DATA_DIR, "b.json"))',
  ]);
  assertNotScanned('nba/tools/wrapper_research.R', [
    'led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "forecast_ledger.json"))',
    'wj <- function(x, path) writeLines(jsonlite::toJSON(x), path)',
    'wj(list(a = sample(3)), file.path("docs", "research", "a.json"))',
  ]);
});

// Shapes of the four NBA_analytics research scripts that read the forecast
// ledger and write only under docs/research/ and their own cache
// (NBA_analytics#560, #571, #572, #573). Abridged fixtures, not the files.
const STUDY_SHAPES = {
  'nba/tools/q13_shape_study.R': [
    'source("pbp_cache_utils.R")',
    'LEDGER_FNS <- new.env()',
    'sys.source("tools/build_forecast_ledger.R", envir = LEDGER_FNS)',
    'set.seed(559)',
    'PBP_DIR <- Sys.getenv("Q13_PBP_DIR", file.path("..", "fourth-quarter-556", "cache", "q4"))',
    'SHARED <- Sys.getenv("Q13_SHARED_CACHE", file.path("..", "..", "cache"))',
    'LEDGER_PATH <- Sys.getenv("Q13_LEDGER", file.path("..", "..", "web", "public", "data", "forecast_ledger.json"))',
    'OWN <- file.path("cache", "q13")',
    'OUT <- file.path("docs", "research")',
    'FIT_JSON <- file.path(OUT, "q13_forecast_study_results.json")',
    'wj <- function(x, path, digits = 4) write(toJSON(x, auto_unbox = TRUE, digits = digits), path)',
    'pbp_path <- function(s) if (s %in% c(2026L, 2027L)) file.path(SHARED, sprintf("nba_pbp_%d.rds", s)) else',
    '  file.path(PBP_DIR, sprintf("pbp_%d.rds", s))',
    'get_tg <- function(s) {',
    '  f <- file.path(OWN, sprintf("tg_%d.rds", s))',
    '  if (file.exists(f)) return(readRDS(f))',
    '  r <- qf_team_games(readRDS(pbp_path(s)))',
    '  saveRDS(r, f)',
    '  r',
    '}',
    'parts <- lapply(2020:2025, get_tg)',
    'tg <- do.call(rbind, lapply(parts, `[[`, "tg"))',
    'samp <- sample(nrow(tg), 600)',
    'led <- fromJSON(LEDGER_PATH, simplifyVector = TRUE)',
    'ledger <- list(file = LEDGER_PATH, md5 = unname(tools::md5sum(LEDGER_PATH)), generated_at = led$generated_at)',
    'write.csv(tg[samp, ], file.path(OUT, "q13_forecast_holdout_games.csv"), row.names = FALSE)',
    'saveRDS(list(tg = tg), file.path(OWN, "holdout_objects.rds"))',
    'wj(list(issue = 559L, ledger = ledger), FIT_JSON)',
  ],
  'nba/tools/home_shape_study.R': [
    'set.seed(561)',
    'LEDGER_PATH <- Sys.getenv("HA_LEDGER", file.path("..", "..", "web", "public", "data", "forecast_ledger.json"))',
    'OWN <- file.path("cache", "ha")',
    'OUT <- file.path("docs", "research")',
    'wj <- function(x, path, digits = 4) write(toJSON(x, auto_unbox = TRUE, digits = digits), path)',
    'dry <- FALSE',
    'g <- readRDS(file.path(OWN, "games.rds"))',
    'best <- replicate(200, { dd <- sample(g$date, length(g$date), TRUE); mean(dd) })',
    'led <- fromJSON(LEDGER_PATH, simplifyVector = TRUE)',
    'write.csv(g, file.path(OUT, "home_advantage_by_season.csv"), row.names = FALSE)',
    'saveRDS(list(g = g), file.path(OWN, if (dry) "dry_objects.rds" else "holdout_objects.rds"))',
    'wj(list(ledger_md5 = unname(tools::md5sum(LEDGER_PATH)), best = best), file.path(OUT, "home_advantage_frozen.json"))',
  ],
  'nba/tools/prior_shape_study.R': [
    'LEDGER_FNS <- new.env()',
    'sys.source("tools/build_forecast_ledger.R", envir = LEDGER_FNS)',
    'set.seed(563)',
    'PRIMARY <- Sys.getenv("PS_PRIMARY", file.path("..", "..", "NBA Analytics"))',
    'TG_DIR <- Sys.getenv("PS_TG_DIR", file.path("cache", "ps563"))',
    'LEDGER_PATH <- file.path(PRIMARY, "web", "public", "data", "forecast_ledger.json")',
    'OWN <- file.path("cache", "ps563")',
    'OUT <- file.path("docs", "research")',
    'wj <- function(x, path) write(toJSON(x, auto_unbox = TRUE), path)',
    'load_tg <- function(seasons) do.call(rbind, lapply(seasons, function(s) readRDS(file.path(TG_DIR, sprintf("tg_%d.rds", s)))))',
    'tg <- load_tg(2019:2025)',
    'pick <- sample(nrow(tg), nrow(tg), TRUE)',
    'led <- fromJSON(LEDGER_PATH, simplifyVector = TRUE)',
    'ledger <- list(file = LEDGER_PATH, md5 = unname(tools::md5sum(LEDGER_PATH)))',
    'write.csv(tg[pick, ], file.path(OUT, "prior_season_holdout_games.csv"), row.names = FALSE)',
    'saveRDS(list(tg = tg), file.path(OWN, "holdout_objects.rds"))',
    'wj(list(ledger = ledger), file.path(OUT, "prior_season_study_results.json"))',
  ],
  'nba/tools/absence_shape_study.R': [
    'set.seed(569)',
    'PBP_DIR <- Sys.getenv("ABS_PBP_DIR", file.path("..", "fourth-quarter-556", "cache", "q4"))',
    'SHARED <- Sys.getenv("ABS_SHARED_CACHE", file.path("..", "..", "cache"))',
    'LEDGER_PATH <- Sys.getenv("ABS_LEDGER", file.path("..", "..", "web", "public", "data", "forecast_ledger.json"))',
    'OWN <- file.path("cache", "absence")',
    'OUT <- file.path("docs", "research")',
    'wj <- function(x, path, digits = 4) write(toJSON(x, auto_unbox = TRUE, digits = digits), path)',
    'pbp_path <- function(s) file.path(PBP_DIR, sprintf("pbp_%d.rds", s))',
    'get_season <- function(s) {',
    '  f <- file.path(OWN, sprintf("season_%d.rds", s))',
    '  if (file.exists(f)) return(readRDS(f))',
    '  out <- list(season = s, source = pbp_path(s))',
    '  saveRDS(out, f)',
    '  out',
    '}',
    'fit_glm <- function(X, y) {',
    '  f <- suppressWarnings(glm.fit(X, y, family = binomial()))',
    '  f$coefficients',
    '}',
    'S <- lapply(2020:2025, get_season)',
    'hand <- sample(seq_along(S), 3)',
    'write.csv(data.frame(hand = hand), file.path(OUT, "absence_forecast_handcheck_list.csv"), row.names = FALSE)',
    'led <- fromJSON(LEDGER_PATH, simplifyVector = TRUE)',
    'wj(list(ledger = list(file = LEDGER_PATH, md5 = unname(tools::md5sum(LEDGER_PATH)))), file.path(OUT, "absence_forecast_study_results.json"))',
  ],
};

test('NBA research study shapes (#560, #571, #572, #573) are no longer scanned', () => {
  for (const [relPath, lines] of Object.entries(STUDY_SHAPES)) {
    // the old rule (any writer call + any mention of the folder) selected these shapes
    const stripped = stripRCommentsPreserveLines(lines.join('\n'));
    assert.ok(WRITER_CALL_RE.test(stripped) && PUBLISHED_TARGET_RE.test(stripped), `${relPath} should match the old rule`);
    const verdict = classifyPublishedWriter(stripped, { fileExists: (f) => ['pbp_cache_utils.R', 'tools/build_forecast_ledger.R'].includes(f) });
    assert.equal(verdict.published, false, `${relPath}: ${verdict.reasons.join('; ')}`);
    assertNotScanned(relPath, lines);
  }
});

test('the same study shape that also writes published data is scanned and its RNG fails', () => {
  const lines = [
    ...STUDY_SHAPES['nba/tools/q13_shape_study.R'],
    'jsonlite::write_json(list(samp = samp), file.path(WEB_DATA_DIR, "q13_board.json"))',
  ];
  assertScannedAndFails('nba/tools/q13_shape_publisher.R', lines);
});

test('classifyPublishedWriter reports why a file stays a published writer', () => {
  const v = classifyPublishedWriter(stripRCommentsPreserveLines([
    'led <- jsonlite::fromJSON("web/public/data/a.json")',
    'p <- make_path()',
    'saveRDS(led, p)',
  ].join('\n')));
  assert.equal(v.published, true);
  assert.match(v.reasons.join('\n'), /saveRDS\(\) at line 3 has an unresolved target: p/);
  const none = classifyPublishedWriter('saveRDS(x, "cache/x.rds")\n');
  assert.equal(none.namesFolder, false);
  assert.equal(none.published, false);
});

// Adversarial shapes from the independent review of kailot-harris/front-office#494
// (pipes, non-root path parts, glue, shadowed locals, uncalled defaults,
// Sys.getenv, connections, helpers with unresolved paths, ...). The old rule
// scanned every name in OLD_RULE_SCANNED; the new rule must scan each of them
// too: it may only drop files it can prove write elsewhere.
const FX_RNG = 'x <- sample(10)';
const FX_ENTRY = 'saveRDS(x, file.path("cache", "entry.rds"))';
const FX_READ = 'led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "forecast_ledger.json"))';

const REVIEW_FIXTURES = {
  a01_paste0: [FX_RNG, 'out <- WEB_DATA_DIR', 'p <- paste0(out, "/a.json")', 'jsonlite::write_json(x, p)'],
  a02_sprintf_root: [FX_RNG, 'p <- sprintf("%s/a.json", WEB_DATA_DIR)', 'saveRDS(x, p)'],
  a02b_sprintf_nonroot_unknown: [FX_RNG, FX_READ, 'saveRDS(x, sprintf("./%s/a.rds", OUT_FROM_CONFIG))'],
  a03_glue_literal: [FX_RNG, 'jsonlite::write_json(x, glue::glue("{WEB_DATA_DIR}/a.json"))'],
  a03b_glue_var: [FX_RNG, 'out <- WEB_DATA_DIR', 'jsonlite::write_json(x, glue::glue("{out}/a.json"))'],
  a03c_glue_unknown_var: [FX_RNG, FX_READ, 'jsonlite::write_json(x, glue::glue("{OUT_FROM_CONFIG}/a.json"))'],
  a04_fn_arg_called: [FX_RNG, 'publish <- function(obj, path) jsonlite::write_json(obj, path)', 'publish(x, file.path(WEB_DATA_DIR, "a.json"))'],
  a04b_fn_arg_uncalled_literal_default: [FX_RNG, FX_READ, 'publish <- function(obj, path = file.path("cache", "a.json")) jsonlite::write_json(obj, path)'],
  a04c_fn_arg_uncalled_no_default: [FX_RNG, FX_READ, 'publish <- function(obj, path) jsonlite::write_json(obj, path)'],
  a05_getenv_default_published: [FX_RNG, 'out <- Sys.getenv("OUT_DIR", WEB_DATA_DIR)', 'jsonlite::write_json(x, file.path(out, "a.json"))'],
  a05b_getenv_no_default: [FX_RNG, FX_READ, 'out <- Sys.getenv("OUT_DIR")', 'jsonlite::write_json(x, file.path(out, "a.json"))'],
  a05c_getenv_literal_default: [FX_RNG, FX_READ, 'out <- Sys.getenv("OUT_DIR", "cache")', 'jsonlite::write_json(x, file.path(out, "a.json"))'],
  a06_sourced_var_folder_named: [FX_RNG, 'source("R/paths.R")', FX_READ, 'jsonlite::write_json(x, file.path(PUB_DIR, "a.json"))'],
  a06b_sourced_var_folder_not_named: [FX_RNG, 'source("R/paths.R")', 'jsonlite::write_json(x, file.path(PUB_DIR, "a.json"))'],
  a07_two_hops_file_path: [FX_RNG, 'd <- WEB_DATA_DIR', 'd2 <- file.path(d, "games")', 'for (id in c("g1", "g2")) jsonlite::write_json(x, file.path(d2, paste0(id, ".json")))'],
  a08_reassigned: [FX_RNG, 'out <- "cache"', 'saveRDS(x, file.path(out, "a.rds"))', 'out <- WEB_DATA_DIR', 'jsonlite::write_json(x, file.path(out, "a.json"))'],
  a09_multiline: [FX_RNG, 'jsonlite::write_json(', '  x,', '  file.path(', '    WEB_DATA_DIR,', '    "a.json"', '  ),', '  auto_unbox = TRUE', ')'],
  a10_lapply_lambda: [FX_RNG, 'paths <- file.path(WEB_DATA_DIR, c("a.json", "b.json"))', 'lapply(paths, function(p) jsonlite::write_json(x, p))'],
  a10b_walk_formula: [FX_RNG, 'paths <- file.path(WEB_DATA_DIR, c("a.json", "b.json"))', 'purrr::walk(paths, ~ jsonlite::write_json(x, .x))'],
  a10c_walk_backslash: [FX_RNG, 'paths <- file.path(WEB_DATA_DIR, c("a.json", "b.json"))', 'purrr::walk(paths, \\(p) saveRDS(x, p))'],
  a10d_walk2: [FX_RNG, 'paths <- file.path(WEB_DATA_DIR, c("a.json", "b.json"))', 'purrr::walk2(list(x, x), paths, function(o, p) jsonlite::write_json(o, p))'],
  a10e_map_fn_first: [FX_RNG, 'paths <- file.path(WEB_DATA_DIR, c("a.json", "b.json"))', 'Map(function(p, o) jsonlite::write_json(o, p), paths, list(x, x))'],
  a11_connection: [FX_RNG, 'con <- file(file.path(WEB_DATA_DIR, "a.txt"), "w")', 'writeLines(as.character(x), con)', 'close(con)'],
  a11b_connection_named_open_first: [FX_RNG, FX_READ, 'p <- file.path(OUT_FROM_CONFIG, "a.txt")', 'con <- file(open = "w", description = p)', 'writeLines(as.character(x), con)'],
  a12_atomic_wrapper_published_literal: [FX_RNG, 'source("R/atomic_write.R")', FX_ENTRY, 'write_json_atomic(list(x = x), file.path(WEB_DATA_DIR, "a.json"))'],
  a12b_atomic_wrapper_var: [FX_RNG, 'source("R/atomic_write.R")', FX_ENTRY, 'out <- file.path(WEB_DATA_DIR, "a.json")', 'write_json_atomic(list(x = x), out)'],
  a12c_atomic_wrapper_unresolved_target: [FX_RNG, 'source("R/atomic_write.R")', FX_ENTRY, FX_READ, 'out <- resolve_out()', 'write_json_atomic(list(x = x), out)'],
  a12d_atomic_wrapper_unknown_global: [FX_RNG, 'source("R/atomic_write.R")', FX_ENTRY, FX_READ, 'write_json_atomic(list(x = x), file.path(BOARD_DIR, "a.json"))'],
  a12e_atomic_wrapper_only_no_entry: [FX_RNG, 'source("R/atomic_write.R")', 'write_json_atomic(list(x = x), file.path(WEB_DATA_DIR, "a.json"))'],
  a13_write_csv: [FX_RNG, FX_ENTRY, 'write.csv(data.frame(x = x), file.path(WEB_DATA_DIR, "a.csv"))'],
  a13b_file_copy: [FX_RNG, FX_ENTRY, 'file.copy("cache/a.json", file.path(WEB_DATA_DIR, "a.json"), overwrite = TRUE)'],
  a13c_writeBin: [FX_RNG, FX_ENTRY, 'writeBin(serialize(x, NULL), file.path(WEB_DATA_DIR, "a.bin"))'],
  a13d_write_csv_no_entry: [FX_RNG, 'write.csv(data.frame(x = x), file.path(WEB_DATA_DIR, "a.csv"))'],
  a14_setwd: [FX_RNG, 'setwd(WEB_DATA_DIR)', 'jsonlite::write_json(x, "a.json")'],
  a14b_setwd_var: [FX_RNG, 'pub <- file.path("web", "public", "data")', 'old <- setwd(pub)', 'saveRDS(x, "a.rds")', 'setwd(old)'],
  a14c_with_dir: [FX_RNG, 'withr::with_dir(WEB_DATA_DIR, jsonlite::write_json(x, "a.json"))'],
  a15_reads_and_writes: [FX_RNG, FX_READ, 'led$x <- x', 'jsonlite::write_json(led, file.path(WEB_DATA_DIR, "forecast_ledger.json"))'],
  a16_pipe_writeLines: [FX_RNG, 'jsonlite::toJSON(x) |> writeLines(file.path(WEB_DATA_DIR, "a.json"))'],
  a16b_pipe_saveRDS: [FX_RNG, 'x %>% saveRDS(file.path(WEB_DATA_DIR, "a.rds"))'],
  a16c_pipe_write_csv_base: [FX_RNG, FX_ENTRY, 'data.frame(x = x) |> write.csv(file.path(WEB_DATA_DIR, "a.csv"))'],
  a16d_pipe_write_json: [FX_RNG, 'x |> jsonlite::write_json(file.path(WEB_DATA_DIR, "a.json"))'],
  a16e_pipe_writeLines_var: [FX_RNG, 'out <- file.path(WEB_DATA_DIR, "a.json")', 'jsonlite::toJSON(x) %>% writeLines(out)'],
  a17_local_shadow: [FX_RNG, 'path <- file.path(WEB_DATA_DIR, "a.json")', 'save_it <- function(obj) {', '  if (DRY_RUN) path <- tempfile()', '  jsonlite::write_json(obj, path)', '}', 'save_it(x)'],
  a18_nonroot_unknown: [FX_RNG, FX_READ, 'jsonlite::write_json(x, file.path("..", PUB_SUBDIR, "a.json"))'],
  a19_assign_global: [FX_RNG, 'out <- "cache"', 'init <- function() assign("out", WEB_DATA_DIR, envir = .GlobalEnv)', 'init()', 'jsonlite::write_json(x, file.path(out, "a.json"))'],
  a20_cat_file: [FX_RNG, FX_ENTRY, 'cat(x, file = file.path(WEB_DATA_DIR, "a.txt"))'],
  a21_do_call: [FX_RNG, FX_ENTRY, 'do.call(jsonlite::write_json, list(x, file.path(WEB_DATA_DIR, "a.json")))'],
  a22_list_field: [FX_RNG, 'paths <- list(board = file.path(WEB_DATA_DIR, "b.json"))', 'jsonlite::write_json(x, paths$board)', 'saveRDS(x, paths[["board"]])', 'writeLines("a", paths["board"])'],
  a23_env_field: [FX_RNG, 'cfg <- new.env()', 'cfg$out <- WEB_DATA_DIR', 'jsonlite::write_json(x, file.path(cfg$out, "a.json"))'],
  a24_switch: [FX_RNG, 'out <- switch(mode, pub = WEB_DATA_DIR, "cache")', 'jsonlite::write_json(x, file.path(out, "a.json"))'],
  a25_wrapper_dots: [FX_RNG, 'wj <- function(...) jsonlite::write_json(...)', 'wj(x, file.path(WEB_DATA_DIR, "a.json"))'],
  a26_wrapper_called_from_other_file_literal_default: [FX_RNG, FX_READ, 'export_board <- function(b, out_path = file.path("cache", "board.json")) {', '  jsonlite::write_json(b, out_path)', '}'],
  a27_rightassign: [FX_RNG, 'file.path(WEB_DATA_DIR, "a.json") -> out', 'jsonlite::write_json(x, out)'],
  a28_fn_returns_path: [FX_RNG, 'board_path <- function(id) file.path(WEB_DATA_DIR, paste0(id, ".json"))', 'jsonlite::write_json(x, board_path("g1"))'],
  a29_unknown_writer_unresolved_plus_mixed: [FX_RNG, FX_ENTRY, FX_READ, 'out <- cfg$out_dir', 'readr::write_csv(data.frame(x = x), out)'],
  a30_writeLines_named_con: [FX_RNG, 'writeLines(con = file.path(WEB_DATA_DIR, "a.txt"), text = "a")'],
  a31_ifelse_in_writer: [FX_RNG, 'jsonlite::write_json(x, if (dry) tempfile() else file.path(WEB_DATA_DIR, "a.json"))'],
  a32_mapply_writer: [FX_RNG, 'paths <- file.path(WEB_DATA_DIR, c("a.json", "b.json"))', 'mapply(jsonlite::write_json, list(x, x), paths)'],
  a33_lapply_writer_fn: [FX_RNG, 'paths <- file.path(WEB_DATA_DIR, c("a.rds", "b.rds"))', 'lapply(paths, saveRDS, object = x)'],
  a34_rename_tmp: [FX_RNG, 'tmp <- tempfile()', 'saveRDS(x, tmp)', 'file.rename(tmp, file.path(WEB_DATA_DIR, "a.rds"))'],
  a35_sprintf_pct_s_root_literal_dir: [FX_RNG, FX_READ, 'out_dir <- OUT_FROM_CONFIG', 'saveRDS(x, sprintf("cache/../%s/a.rds", out_dir))'],
};

const OLD_RULE_SCANNED = [
  'a01_paste0',
  'a02_sprintf_root',
  'a02b_sprintf_nonroot_unknown',
  'a03_glue_literal',
  'a03b_glue_var',
  'a03c_glue_unknown_var',
  'a04_fn_arg_called',
  'a04b_fn_arg_uncalled_literal_default',
  'a04c_fn_arg_uncalled_no_default',
  'a05_getenv_default_published',
  'a05b_getenv_no_default',
  'a05c_getenv_literal_default',
  'a06_sourced_var_folder_named',
  'a07_two_hops_file_path',
  'a08_reassigned',
  'a09_multiline',
  'a10_lapply_lambda',
  'a10b_walk_formula',
  'a10c_walk_backslash',
  'a10d_walk2',
  'a10e_map_fn_first',
  'a11_connection',
  'a11b_connection_named_open_first',
  'a12_atomic_wrapper_published_literal',
  'a12b_atomic_wrapper_var',
  'a12c_atomic_wrapper_unresolved_target',
  'a12d_atomic_wrapper_unknown_global',
  'a13_write_csv',
  'a13b_file_copy',
  'a13c_writeBin',
  'a14_setwd',
  'a14b_setwd_var',
  'a14c_with_dir',
  'a15_reads_and_writes',
  'a16_pipe_writeLines',
  'a16b_pipe_saveRDS',
  'a16c_pipe_write_csv_base',
  'a16d_pipe_write_json',
  'a16e_pipe_writeLines_var',
  'a17_local_shadow',
  'a18_nonroot_unknown',
  'a19_assign_global',
  'a20_cat_file',
  'a21_do_call',
  'a22_list_field',
  'a23_env_field',
  'a24_switch',
  'a25_wrapper_dots',
  'a26_wrapper_called_from_other_file_literal_default',
  'a27_rightassign',
  'a28_fn_returns_path',
  'a29_unknown_writer_unresolved_plus_mixed',
  'a30_writeLines_named_con',
  'a31_ifelse_in_writer',
  'a34_rename_tmp',
  'a35_sprintf_pct_s_root_literal_dir'
];

test('every adversarial review shape the old rule scanned is still scanned', () => {
  const files = { 'nba/build_ok.R': 'x <- 1 + 1\n' };
  for (const [name, lines] of Object.entries(REVIEW_FIXTURES)) files[`nba/tools/${name}.R`] = `${lines.join('\n')}\n`;
  withTempWorkspace(files, (root, allowPath) => {
    const res = runGuard({ rootDir: root, allowlistPath: allowPath });
    const scanned = new Set([...res.output.matchAll(/\[SCAN\] nba\/tools\/(\S+)\.R/g)].map((m) => m[1]));
    const missing = OLD_RULE_SCANNED.filter((n) => !scanned.has(n));
    assert.deepEqual(missing, [], `shapes the old rule scanned but the new rule drops: ${missing.join(', ')}`);
  });
});

// Round-2 review fixtures (front-office#492). The old rule scanned every b* and
// c* shape below; the new rule must too. d01 and d03 are research shapes that
// read the published folder and write only to cache/ and docs/: not scanned.
const FX_U = 'out <- resolve_out()';
const fxHelper = (call) => [FX_RNG, FX_ENTRY, FX_READ, FX_U, call];
const ROUND2_FIXTURES = {
  // --- pipes
  b01_pipe_comment_saveRDS: [FX_RNG, 'x |>  # write the board for the site', '  saveRDS(file.path(WEB_DATA_DIR, "a.rds"))'],
  b02_pipe_comment_writeLines: [FX_RNG, 'jsonlite::toJSON(x) %>%   # publish it', '  writeLines(file.path(WEB_DATA_DIR, "a.json"))'],
  b03_pipe_deep_indent: [FX_RNG, 'run <- function() {', '  if (TRUE) {', '    x |>', '                        saveRDS(file.path(WEB_DATA_DIR, "a.rds"))', '  }', '}', 'run()'],
  b04_pipe_blank_lines: [FX_RNG, 'x |>', ...Array(21).fill(''), 'saveRDS(file.path(WEB_DATA_DIR, "a.rds"))'],
  b05_magrittr_dot_writeLines: [FX_RNG, 'file.path(WEB_DATA_DIR, "stamp.txt") %>% writeLines("ok", .)'],
  b06_magrittr_dot_saveRDS: [FX_RNG, 'status <- "done"', 'file.path(WEB_DATA_DIR, "status.rds") %>% saveRDS(status, .)'],
  b07_native_placeholder: [FX_RNG, 'file.path(WEB_DATA_DIR, "a.rds") |> saveRDS(object = x, file = _)'],
  b08_tee_pipe: [FX_RNG, 'x %T>% saveRDS(file.path(WEB_DATA_DIR, "a.rds"))'],
  b09_false_pipe_null_coalesce: [FX_RNG, FX_ENTRY, FX_READ, 'out <- Sys.getenv("OUT")', 'res <- NULL %||% writeLines("ok", out)'],
  b10_nested_pipe_lambda: [FX_RNG, 'x |> (\\(d) saveRDS(d, file.path(WEB_DATA_DIR, "a.rds")))()'],
  // --- indirect writer calls
  b11_eval_parse_string: [FX_RNG, 'out <- file.path(WEB_DATA_DIR, "a.rds")', 'eval(parse(text = "saveRDS(x, out)"))'],
  b12_get_writer: [FX_RNG, FX_ENTRY, 'out <- file.path(WEB_DATA_DIR, "a.rds")', 'get("saveRDS")(x, out)'],
  b13_match_fun: [FX_RNG, FX_ENTRY, 'out <- file.path(WEB_DATA_DIR, "a.rds")', 'match.fun("saveRDS")(x, out)'],
  b14_backtick_writer: [FX_RNG, FX_ENTRY, '`saveRDS`(x, file.path(WEB_DATA_DIR, "a.rds"))'],
  b15_alias_writer: [FX_RNG, FX_ENTRY, 'w <- saveRDS', 'w(x, file.path(WEB_DATA_DIR, "a.rds"))'],
  b16_do_call_unresolved: [FX_RNG, FX_ENTRY, FX_READ, FX_U, 'do.call(saveRDS, list(x, out))'],
  b17_base_ns_writer: [FX_RNG, 'base::writeLines("a", file.path(WEB_DATA_DIR, "a.txt"))'],
  // --- literal paths that are the published folder but do not match the regex
  b18_here_here: [FX_RNG, FX_READ, 'saveRDS(x, here::here("web", "public", "data", "a.rds"))'],
  b19_fs_path: [FX_RNG, FX_READ, 'jsonlite::write_json(x, fs::path("web", "public", "data", "a.json"))'],
  b20_split_literal: [FX_RNG, FX_READ, 'saveRDS(x, file.path(paste0("web/pub", "lic/data"), "a.rds"))'],
  b21_gsub_literal: [FX_RNG, FX_READ, 'saveRDS(x, gsub("cache", "public", "web/cache/data/a.rds"))'],
  b22_dot_segment: [FX_RNG, FX_READ, 'saveRDS(x, "web/./public/data/a.rds")'],
  b23_setwd_here_relative: [FX_RNG, FX_READ, 'setwd(here::here("web", "public", "data"))', 'saveRDS(x, "a.rds")'],
  // --- resolver gaps
  b24_glue_custom_delims: [FX_RNG, 'out <- WEB_DATA_DIR', 'jsonlite::write_json(x, glue::glue("<<out>>/a.json", .open = "<<", .close = ">>"))'],
  b25_normalizePath_named_order: [FX_RNG, FX_READ, 'out <- Sys.getenv("OUT_DIR")', 'saveRDS(x, file.path(normalizePath(mustWork = FALSE, path = out), "a.rds"))'],
  b26_trimws_named: [FX_RNG, FX_READ, 'out <- Sys.getenv("OUT_DIR")', 'saveRDS(x, file.path(trimws(which = "both", x = out), "a.rds"))'],
  b27_sprintf_d_then_s_unknown: [FX_RNG, FX_READ, 'saveRDS(x, sprintf("%d/%s/a.rds", 3L, Sys.getenv("OUT")))'],
  b28_glue_named_binding_unknown: [FX_RNG, FX_READ, 'jsonlite::write_json(x, glue::glue("{d}/a.json", d = Sys.getenv("OUT")))'],
  // --- apply binding (new in this round)
  b29_reduce_init_lambda: [FX_RNG, 'pub <- file.path(WEB_DATA_DIR, c("a.rds", "b.rds"))', 'Reduce(function(acc, p) { saveRDS(x, p); acc }, pub, "")'],
  b30_reduce_init_named_fn: [FX_RNG, 'pub <- file.path(WEB_DATA_DIR, c("a.rds", "b.rds"))', 'save_step <- function(acc, p) { saveRDS(x, p); acc }', 'Reduce(save_step, pub, "")'],
  b31_vapply_funvalue: [FX_RNG, 'save_obj <- function(o, dir) { saveRDS(o, file.path(dir, "a.rds")); TRUE }', 'vapply(list(x), save_obj, NA, WEB_DATA_DIR)'],
  b32_iwalk_formula_pub: [FX_RNG, 'pub <- WEB_DATA_DIR', 'purrr::iwalk(list(a = x), ~ saveRDS(.x, file.path(pub, paste0(.y, ".rds"))))'],
  b33_pwalk_named_writer_unresolved: [FX_RNG, FX_ENTRY, FX_READ, 'paths <- cfg_paths()', 'purrr::pwalk(list(list(x), paths), saveRDS)'],
  b34_walk_named_writer_pub: [FX_RNG, FX_ENTRY, 'paths <- file.path(WEB_DATA_DIR, "a.rds")', 'purrr::walk(paths, saveRDS, object = x)'],
  b35_mapply_named_writer_unresolved: [FX_RNG, FX_ENTRY, FX_READ, 'paths <- cfg_paths()', 'mapply(saveRDS, list(x), paths)'],
  // --- scopes
  b36_local_block: [FX_RNG, 'local({', '  out <- WEB_DATA_DIR', '  saveRDS(x, file.path(out, "a.rds"))', '})'],
  b37_with_cfg: [FX_RNG, 'cfg <- list(out = WEB_DATA_DIR)', 'with(cfg, saveRDS(x, file.path(out, "a.rds")))'],
  b38_superassign: [FX_RNG, 'out <- "cache"', 'set_pub <- function() out <<- WEB_DATA_DIR', 'set_pub()', 'saveRDS(x, file.path(out, "a.rds"))'],
  b39_on_exit: [FX_RNG, 'on.exit(saveRDS(x, file.path(WEB_DATA_DIR, "a.rds")))'],
  b40_trycatch: [FX_RNG, 'tryCatch(jsonlite::write_json(x, file.path(WEB_DATA_DIR, "a.json")), error = function(e) NULL)'],
  b41_if_false: [FX_RNG, 'if (FALSE) saveRDS(x, file.path(WEB_DATA_DIR, "a.rds"))'],
  b42_r6_field: [FX_RNG, 'Board <- R6::R6Class("Board", public = list(out = NULL, save = function() saveRDS(x, self$out)))', 'b <- Board$new()', 'b$out <- file.path(WEB_DATA_DIR, "a.rds")', 'b$save()'],
  b43_multiline_comments_eq: [FX_RNG, 'out = WEB_DATA_DIR', 'saveRDS(  # object', '  x ,  # the data', '  file   =   file.path( out ,', '    # file name', '    "a.rds" )', ')'],
  b44_do_call_local_plus_direct: [FX_RNG, FX_READ, 'save_it <- function(obj, path) saveRDS(obj, path)', 'save_it(x, "cache/a.rds")', FX_U, 'do.call(save_it, list(x, out))'],
  b45_default_with_in_file_call: [FX_RNG, FX_READ, 'export_board <- function(b, out_path = file.path("cache", "board.json")) jsonlite::write_json(b, out_path)', 'export_board(x)'],
  // --- other sinks / inputs
  b46_sink_pub: [FX_RNG, FX_ENTRY, 'sink(file.path(WEB_DATA_DIR, "a.txt"))', 'print(x)', 'sink()'],
  b47_capture_output_pub: [FX_RNG, FX_ENTRY, 'capture.output(print(x), file = file.path(WEB_DATA_DIR, "a.txt"))'],
  b48_zip_pub: [FX_RNG, FX_ENTRY, 'zip(file.path(WEB_DATA_DIR, "a.zip"), "cache/a.rds")'],
  b49_withr_dir_pub: [FX_RNG, FX_ENTRY, 'withr::with_dir(WEB_DATA_DIR, saveRDS(x, "a.rds"))'],
  b50_commandArgs: [FX_RNG, FX_READ, 'args <- commandArgs(TRUE)', 'saveRDS(x, file.path(args[1], "a.rds"))'],
  b51_cfg_json: [FX_RNG, 'cfg <- jsonlite::fromJSON("config.json")', FX_READ, 'saveRDS(x, file.path(cfg$out, "a.rds"))'],
  b52_readline: [FX_RNG, FX_READ, 'out <- readline("dir? ")', 'saveRDS(x, file.path(out, "a.rds"))'],
  b53_writerish_call_result: [FX_RNG, FX_ENTRY, FX_READ, 'write_json_atomic(list(x = x), resolve_out())'],
  b54_writerish_index: [FX_RNG, FX_ENTRY, FX_READ, 'outs <- resolve_outs()', 'write_json_atomic(list(x = x), outs[1])'],
  b55_writerish_str_c: [FX_RNG, FX_ENTRY, FX_READ, 'write_json_atomic(list(x = x), stringr::str_c(resolve_dir(), "/a.json"))'],
  b56_writerish_index_pub: [FX_RNG, FX_ENTRY, 'outs <- file.path(WEB_DATA_DIR, "a.json")', 'write_json_atomic(list(x = x), outs[1])'],
  // --- finding 4 fxHelper names, unresolved path
  c01_publish: fxHelper('publish(x, out)'),
  c02_emit: fxHelper('emit(x, out)'),
  c03_atomic: fxHelper('atomic(x, out)'),
  c04_store_board: fxHelper('store_board(x, out)'),
  c05_dump_it: fxHelper('dump_it(x, out)'),
  c06_write_json_atomic: fxHelper('write_json_atomic(x, out)'),
  c07_writeJsonAtomic_camel: fxHelper('writeJsonAtomic(x, out)'),
  c08_saveBoard_camel: fxHelper('saveBoard(x, out)'),
  c09_to_site: fxHelper('to_site(x, out)'),
  c10_atomic_write_ns: fxHelper('fo::atomic_write(x, out)'),
  c11_sink_unresolved: fxHelper('sink(out); print(x); sink()'),
  c12_capture_output_unresolved: fxHelper('capture.output(print(x), file = out)'),
  c13_setwd_unresolved: fxHelper('setwd(out); jsonlite::write_json(x, "a.json")'),
  c14_with_dir_unresolved: fxHelper('withr::with_dir(out, saveRDS(x, "a.rds"))'),
  c15_unzip_unresolved: fxHelper('utils::unzip("cache/a.zip", exdir = out)'),
  c16_file_copy_unresolved: fxHelper('file.copy("cache/a.json", out)'),
};
const ROUND2_RESEARCH = {
  // --- NBA research shape (must NOT be scanned)
  d01_nba_research: [
    'ledger_path <- Sys.getenv("LEDGER_PATH", file.path("..", "..", "web", "public", "data", "forecast_ledger.json"))',
    'stopifnot(file.exists(ledger_path))',
    'message("reading ", ledger_path)',
    'led <- jsonlite::fromJSON(ledger_path)',
    'set.seed(1)',
    'boot <- replicate(200, mean(sample(led$p, replace = TRUE)))',
    'cache_dir <- file.path("cache", "research")',
    'dir.create(cache_dir, recursive = TRUE, showWarnings = FALSE)',
    'saveRDS(boot, file.path(cache_dir, "boot.rds"))',
    'out_dir <- file.path("docs", "research")',
    'jsonlite::write_json(list(m = mean(boot)), file.path(out_dir, "study.json"), auto_unbox = TRUE)',
    'writeLines(c("# Study", format(mean(boot))), file.path(out_dir, "study.md"))',
  ],
  d02_nba_research_env_cache: [
    'ledger_path <- Sys.getenv("LEDGER_PATH", file.path("..", "..", "web", "public", "data", "forecast_ledger.json"))',
    'CACHE_DIR <- Sys.getenv("STUDY_CACHE_DIR", "cache")',
    'led <- jsonlite::fromJSON(ledger_path)',
    'boot <- replicate(200, mean(sample(led$p, replace = TRUE)))',
    'saveRDS(boot, file.path(CACHE_DIR, "boot.rds"))',
    'jsonlite::write_json(list(m = mean(boot)), file.path("docs", "research", "study.json"))',
  ],
  d03_nba_research_pipe: [
    'ledger_path <- Sys.getenv("LEDGER_PATH", file.path("..", "..", "web", "public", "data", "forecast_ledger.json"))',
    'led <- jsonlite::fromJSON(ledger_path)',
    'boot <- replicate(200, mean(sample(led$p, replace = TRUE)))',
    'boot |> saveRDS(file.path("cache", "boot.rds"))',
    'list(m = mean(boot)) |> jsonlite::toJSON() |> writeLines(file.path("docs", "research", "study.json"))',
  ],
};

test('every round-2 review shape the old rule scanned is still scanned; research shapes are not', () => {
  const files = { 'nba/build_ok.R': 'x <- 1 + 1\n' };
  for (const [name, lines] of Object.entries({ ...ROUND2_FIXTURES, ...ROUND2_RESEARCH })) files[`nba/tools/${name}.R`] = `${lines.join('\n')}\n`;
  withTempWorkspace(files, (root, allowPath) => {
    const res = runGuard({ rootDir: root, allowlistPath: allowPath });
    const scanned = new Set([...res.output.matchAll(/\[SCAN\] nba\/tools\/(\S+)\.R/g)].map((m) => m[1]));
    const missing = Object.keys(ROUND2_FIXTURES).filter((n) => !scanned.has(n));
    assert.deepEqual(missing, [], `shapes the old rule scanned but the new rule drops: ${missing.join(', ')}`);
    assert.equal(Object.keys(ROUND2_FIXTURES).length, 72);
    for (const n of ['d01_nba_research', 'd03_nba_research_pipe']) assert.ok(!scanned.has(n), `${n} should not be scanned`);
  });
});

test('a wrapper parameter is unknown in a file other files source, and when a caller leaves it out', () => {
  const lines = [
    'led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "forecast_ledger.json"))',
    'wj <- function(x, path = file.path("cache", "d.json")) write(jsonlite::toJSON(x), path)',
    'wj(led, file.path("cache", "a.json"))',
  ];
  const src = stripRCommentsPreserveLines(`${lines.join('\n')}\n`);
  assert.equal(classifyPublishedWriter(src, { sourced: false }).published, false);
  assert.equal(classifyPublishedWriter(src, { sourced: true }).published, true);
  const omitted = stripRCommentsPreserveLines(`${[...lines, 'wj(led)'].join('\n')}\n`);
  assert.equal(classifyPublishedWriter(omitted, { sourced: false }).published, true);
  // the repository scan marks a file sourced when another R file of the sport names it
  withTempWorkspace({
    'nba/tools/study_wj.R': `${lines.join('\n')}\nsaveRDS(led, file.path("cache", "b.rds"))\n`,
    'nba/tools/runner.R': 'source("tools/study_wj.R")\n',
  }, (root, allowPath) => {
    const res = runGuard({ rootDir: root, allowlistPath: allowPath });
    assert.match(res.output, /\[SCAN\] nba\/tools\/study_wj\.R/);
  });
});

test('each fail-closed rule holds on its own (one shape per rule, checked by reason)', () => {
  const READ_PUB = 'led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "forecast_ledger.json"))';
  const classify = (lines) => classifyPublishedWriter(stripRCommentsPreserveLines(`${[READ_PUB, ...lines].join('\n')}\n`), { sourced: false });
  const has = (r, re) => r.reasons.some((x) => re.test(x));
  // a writer aliased: only the indirect-name rule sees it
  let r = classify(['w <- saveRDS', 'w(led, "cache/a.rds")']);
  assert.ok(has(r, /saveRDS used other than by a direct call/), r.reasons.join('; '));
  // code from a string
  r = classify(['eval(parse(text = "1 + 1"))', 'saveRDS(led, "cache/a.rds")']);
  assert.ok(has(r, /parse\(text = \) runs code/), r.reasons.join('; '));
  // a literal published path handed to an unknown helper (not a may-be-path value)
  r = classify(['p <- file.path("web", "public", "data", "a.json")', 'atomic(led, p)', 'saveRDS(led, "cache/a.rds")']);
  assert.ok(has(r, /published path passed to atomic\(\)/), r.reasons.join('; '));
  // a writing local function run through do.call(): its parameters are unknown there
  r = classify(['save_it <- function(obj, path) saveRDS(obj, path)', 'save_it(led, "cache/a.rds")', 'do.call(save_it, list(led, "cache/b.rds"))']);
  assert.ok(has(r, /save_it writes and is used other than by a direct call/), r.reasons.join('; '));
  // Reduce() does not bind its function's parameters in order: the target is unknown
  r = classify(['Reduce(function(acc, p) { saveRDS(led, p); acc }, c("cache/a.rds"), "cache/b.rds")']);
  assert.ok(r.writes.some((w) => w.fn === 'saveRDS' && w.verdict === 'unknown'), JSON.stringify(r.writes));
  // and the research shape stays out
  r = classify(['saveRDS(led, file.path("cache", "a.rds"))', 'jsonlite::write_json(list(n = nrow(led)), file.path("docs", "research", "a.json"))']);
  assert.equal(r.published, false, r.reasons.join('; '));
});

test('a name defined only in a sourced helper file is followed there', () => {
  const study = (name) => [
    'source("R/helpers.R")',
    'led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "forecast_ledger.json"))',
    `r <- helper_fit(led, ${name})`,
    'saveRDS(r, file.path("cache", "fit.rds"))',
  ].join('\n');
  withTempWorkspace({
    'nba/R/helpers.R': 'RULE <- c(25, 20, 15)\nOUT_DIR <- Sys.getenv("OUT_DIR")\nhelper_fit <- function(d, rule) d\n',
    'nba/tools/study_rule.R': `${study('RULE')}\n`,
    'nba/tools/study_out.R': `${study('OUT_DIR')}\n`,
    'nba/tools/study_nowhere.R': `${study('NOT_DEFINED_ANYWHERE')}\n`,
  }, (root, allowPath) => {
    const res = runGuard({ rootDir: root, allowlistPath: allowPath });
    assert.doesNotMatch(res.output, /\[SCAN\] nba\/tools\/study_rule\.R/);
    assert.match(res.output, /\[SCAN\] nba\/tools\/study_out\.R/);
    assert.match(res.output, /\[SCAN\] nba\/tools\/study_nowhere\.R/);
  });
});

// Round-3 review shapes (kailot-harris/front-office#494): every one can write published data
// and must be scanned. Accepted limits, not asserted here: e06_publish_compute_out_for, e29_recall_computed, e35b_getOption_computed, e46_unicode_escape, e46b_hex_escape, e50_sprintf_literal_folder.
const ROUND3_FIXTURES = {
  e01_resolve_out_cfg_helper: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","cfg <- list(season = 2026)","out <- resolve_out(cfg)","write_json_atomic(x, out)"],
  e02_resolve_out_cfg_saveRDS: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","cfg <- list(season = 2026)","out <- resolve_out(cfg)","saveRDS(x, out)"],
  e03_saveRDS_make_path: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","season <- 2026","saveRDS(x, make_path(season))"],
  e04_get_dir_commandArgs_helper: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","args <- commandArgs(TRUE)","p <- get_dir(args)","write_board(x, p)"],
  e05_write_json_pick_dir: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","i <- 1","jsonlite::write_json(x, file.path(pick_dir(i), \"a.json\"))"],
  e07_atomic_target_for_sport: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","sport <- \"nba\"","write_json_atomic(x, target_for(sport))"],
  e08_lapply_folder_to_helper: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","outs <- lapply(c(\"a.json\"), function(s) file.path(WEB_DATA_DIR, s))","write_json_atomic(x, outs[[1]])"],
  e09_local_fn_folder_to_helper: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","pub_path <- function(f) file.path(WEB_DATA_DIR, f)","write_json_atomic(x, pub_path(\"board.json\"))"],
  e10_sprintf_computed_helper: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","i <- 1","write_json_atomic(x, sprintf(\"%s/a.json\", get_dir(i)))"],
  e11_vapply_target_helper: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","paths <- vapply(c(\"a\", \"b\"), target_for, \"\")","write_json_atomic(x, paths[1])"],
  e12_format_env_helper: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","out <- Sys.getenv(\"OUT\")","write_json_atomic(x, format(out))"],
  e13_base_save_computed: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","season <- 2026","out <- out_for(season)","save(x, file = out)"],
  e14_fs_file_copy_computed: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","season <- 2026","fs::file_copy(\"cache/a.json\", out_for(season))"],
  e15_env_through_unknown: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","env <- Sys.getenv(\"OUT\")","write_board(x, out_dir(env))"],
  e16_computed_then_paste_helper: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","i <- 1","d <- pick_dir(i)","p <- paste0(d, \"/a.json\")","write_json_atomic(x, p)"],
  e16b_computed_then_paste_saveRDS: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","i <- 1","d <- pick_dir(i)","p <- paste0(d, \"/a.rds\")","saveRDS(x, p)"],
  e17_local_fn_folder_saveRDS: ["x <- sample(10)","pub_path <- function(f) file.path(WEB_DATA_DIR, f)","saveRDS(x, pub_path(\"a.rds\"))"],
  e18_yaml_write_computed: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","season <- 2026","yaml::write_yaml(x, out_for(season))"],
  e20_right_assign_after_pipe: ["x <- sample(10)","WEB_DATA_DIR |>","  file.path(\"a.rds\") -> out","saveRDS(x, out)"],
  e20b_right_assign_after_magrittr: ["x <- sample(10)","WEB_DATA_DIR %>%","  paste0(\"/a.json\") -> out","jsonlite::write_json(x, out)"],
  e21_eq_assign_in_parens: ["x <- sample(10)","out <- \"cache/a.rds\"","if ((out = file.path(WEB_DATA_DIR, \"a.rds\")) != \"\") saveRDS(x, out)"],
  e22_superassign_shadowed_local: ["x <- sample(10)","run <- function() {","  out <- \"cache\"","  set_pub <- function() out <<- WEB_DATA_DIR","  set_pub()","  saveRDS(x, file.path(out, \"a.rds\"))","}","run()"],
  e23_dots_forward_saveRDS: ["x <- sample(10)","save_all <- function(...) saveRDS(...)","save_all(x, file.path(WEB_DATA_DIR, \"a.rds\"))"],
  e23b_dots_forward_writeLines: ["x <- sample(10)","emit <- function(...) writeLines(...)","emit(\"ok\", file.path(WEB_DATA_DIR, \"stamp.txt\"))"],
  e24_rightsuperassign_in_fn: ["x <- sample(10)","out <- \"cache\"","set_pub <- function() WEB_DATA_DIR ->> out","set_pub()","saveRDS(x, file.path(out, \"a.rds\"))"],
  e25_list2env: ["x <- sample(10)","list2env(list(out = WEB_DATA_DIR), envir = environment())","saveRDS(x, file.path(out, \"a.rds\"))"],
  e26_assign_call: ["x <- sample(10)","out <- \"cache\"","assign(\"out\", WEB_DATA_DIR)","saveRDS(x, file.path(out, \"a.rds\"))"],
  e27_for_overwrite: ["x <- sample(10)","out <- \"cache\"","for (i in 1:2) {","  saveRDS(x, file.path(out, \"a.rds\"))","  out <- WEB_DATA_DIR","}"],
  e28_repeat_overwrite_in_fn: ["x <- sample(10)","run <- function() {","  out <- \"cache\"","  repeat {","    saveRDS(x, file.path(out, \"a.rds\"))","    out <- WEB_DATA_DIR","    if (TRUE) break","  }","}","run()"],
  e30_lazy_default_other_param: ["x <- sample(10)","f <- function(x, base = \"cache\", out = file.path(base, \"a.rds\")) saveRDS(x, out)","f(x, base = WEB_DATA_DIR)"],
  e31_s4_method: ["x <- sample(10)","setMethod(\"save_board\", \"Board\", function(object, path) saveRDS(object, path))","save_board(b, file.path(WEB_DATA_DIR, \"a.rds\"))"],
  e32_r6_method_computed: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","Board <- R6::R6Class(\"Board\", public = list(export = function(path) jsonlite::write_json(x, path)))","b <- Board$new()","season <- 2026","b$export(out_for(season))"],
  e33_on_exit_add: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","season <- 2026","out <- out_for(season)","on.exit(saveRDS(x, out), add = TRUE)"],
  e34_sys_setenv_then_helper: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","Sys.setenv(BOARD_OUT = file.path(WEB_DATA_DIR, \"board.json\"))","write_board(x)"],
  e35_options_channel: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","options(fo.out = WEB_DATA_DIR)","write_board(x)"],
  e36_symlink_from_temp_computed: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","tmp <- tempfile()","saveRDS(x, tmp)","season <- 2026","file.symlink(tmp, out_for(season))"],
  e37_rename_from_temp_computed: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","tmp <- tempfile()","saveRDS(x, tmp)","season <- 2026","file.rename(tmp, out_for(season))"],
  e38_copy_from_temp_pub: ["x <- sample(10)","tmp <- tempfile()","saveRDS(x, tmp)","file.copy(tmp, file.path(WEB_DATA_DIR, \"a.rds\"))"],
  e40_dotdot_prefix: ["x <- sample(10)","saveRDS(x, \"../web/public/data/a.rds\")"],
  e41_cache_dotdot: ["x <- sample(10)","saveRDS(x, \"cache/../web/public/data/a.rds\")"],
  e41b_dotdot_inside_folder: ["x <- sample(10)","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","saveRDS(x, \"web/public/../public/data/a.rds\")"],
  e42_absolute_windows: ["x <- sample(10)","saveRDS(x, \"C:/repo/nba/web/public/data/a.rds\")"],
  e43_backslashes: ["x <- sample(10)","saveRDS(x, \"web\\\\public\\\\data\\\\a.rds\")"],
  e44_mixed_case: ["x <- sample(10)","saveRDS(x, \"Web/Public/Data/a.rds\")"],
  e45_url_ish: ["x <- sample(10)","saveRDS(x, \"file:///C:/repo/web/public/data/a.rds\")"],
  e47_raw_string_with_quotes: ["x <- sample(10)","pat <- r\"([\"'])\"","saveRDS(x, file.path(WEB_DATA_DIR, \"a.rds\"))"],
  e47b_raw_string_quotes_unresolved: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","pat <- r\"([\"'])\"","out <- Sys.getenv(\"OUT\")","saveRDS(x, out)"],
  e48_raw_string_published: ["x <- sample(10)","saveRDS(x, r\"(web/public/data/a.rds)\")"],
  e49_string_hash: ["x <- sample(10)","saveRDS(x, \"cache/#/../../web/public/data/a.rds\")"],
  e49b_string_escaped_quote_hash: ["x <- sample(10)","msg <- \"say \\\"#\\\" here\"","saveRDS(x, file.path(WEB_DATA_DIR, \"a.rds\"))"],
  e50b_tolower_literal_folder: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","saveRDS(x, file.path(tolower(\"WEB\"), \"public\", \"data\", \"a.rds\"))"],
  e60_eval_parse_file_generated: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","code <- paste0(\"jsonlite::write_\", \"json(x, '\", WEB_DATA_DIR, \"/a.json')\")","writeLines(code, \"cache/gen.R\")","eval(parse(file = \"cache/gen.R\"))"],
  e61_source_generated: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","code <- paste0(\"jsonlite::write_\", \"json(x, '\", WEB_DATA_DIR, \"/a.json')\")","writeLines(code, \"cache/gen.R\")","source(\"cache/gen.R\")"],
  e62_sys_source_generated: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","code <- paste0(\"jsonlite::write_\", \"json(x, '\", WEB_DATA_DIR, \"/a.json')\")","writeLines(code, \"cache/gen.R\")","sys.source(\"cache/gen.R\", envir = environment())"],
  e63_eval_parse_positional: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","code <- paste0(\"jsonlite::write_\", \"json(x, '\", WEB_DATA_DIR, \"/a.json')\")","writeLines(code, \"cache/gen.R\")","eval(parse(\"cache/gen.R\"))"],
  e64_eval_parse_file_computed: ["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","f <- Sys.getenv(\"STEP\")","eval(parse(file = f))"],
};
const ROUND3_TREES = {
  j1_ext_fn_value: {"nba/R/paths.R":["pub_dir <- function() here::here(\"web\", \"public\", \"data\")","BOARD_OUT <- file.path(pub_dir(), \"board.json\")"],"nba/tools/study.R":["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","source(\"R/paths.R\")","write_json_atomic(x, BOARD_OUT)"]},
  j1b_ext_here_literal: {"nba/R/paths.R":["PUB <- here::here(\"web\", \"public\", \"data\")"],"nba/tools/study.R":["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","source(\"R/paths.R\")","write_json_atomic(x, file.path(PUB, \"board.json\"))"]},
  j2_decoy_mentioned_file: {"nba/R/config.R":["OUT <- \"cache\""],"nba/R/paths.R":["OUT <- file.path(\"web\", \"public\", \"data\")"],"nba/tools/study.R":["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","nm <- \"paths\"","source(file.path(\"R\", paste0(nm, \".R\")))","message(\"R/config.R\")","write_json_atomic(x, OUT)"]},
  j3_same_basename_fn_decoy: {"nba/R/paths.R":["OUT <- Sys.getenv(\"OUT\", \"web/public/data\")"],"nba/tools/legacy/paths.R":["OUT <- function() NULL"],"nba/tools/study.R":["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","source(\"R/paths.R\")","write_json_atomic(x, OUT)"]},
  j3b_same_basename_no_decoy: {"nba/R/paths.R":["OUT <- Sys.getenv(\"OUT\", \"web/public/data\")"],"nba/tools/study.R":["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","source(\"R/paths.R\")","write_json_atomic(x, OUT)"]},
  j4_ext_assign_in_fn: {"nba/R/paths.R":["OUT <- \"cache\"","use_site <- function() assign(\"OUT\", file.path(\"web\", \"public\", \"data\"), envir = globalenv())"],"nba/tools/study.R":["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","source(\"R/paths.R\")","use_site()","write_json_atomic(x, OUT)"]},
  j5_missing_file: {"nba/tools/study.R":["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","source(\"R/missing.R\")","write_json_atomic(x, OUT)"]},
  j6_other_sport_path: {"nba/R/paths.R":["OUT <- \"cache\""],"wnba/R/paths.R":["OUT <- file.path(\"web\", \"public\", \"data\")"],"nba/tools/study.R":["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","source(file.path(\"..\", \"..\", \"wnba\", \"R\", \"paths.R\"))","write_json_atomic(x, OUT)"]},
  j7_ext_conditional_twice: {"nba/R/paths.R":["if (interactive()) OUT <- \"cache\" else OUT <- Sys.getenv(\"OUT\")"],"nba/tools/study.R":["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","source(\"R/paths.R\")","write_json_atomic(x, OUT)"]},
  j8_ext_fn_computed_arg: {"nba/R/paths.R":["board_path <- function(season) file.path(\"web\", \"public\", \"data\", paste0(season, \".json\"))"],"nba/tools/study.R":["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","source(\"R/paths.R\")","season <- 2026","write_json_atomic(x, board_path(season))"]},
  j8b_ext_fn_literal_arg: {"nba/R/paths.R":["board_path <- function(season) file.path(\"web\", \"public\", \"data\", paste0(season, \".json\"))"],"nba/tools/study.R":["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","source(\"R/paths.R\")","write_json_atomic(x, board_path(2026))"]},
  j9_ext_superassign_in_fn: {"nba/R/paths.R":["OUT <- \"cache\"","use_site <- function() OUT <<- Sys.getenv(\"OUT\")"],"nba/tools/study.R":["x <- sample(10)","saveRDS(x, file.path(\"cache\", \"entry.rds\"))","led <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, \"forecast_ledger.json\"))","source(\"R/paths.R\")","use_site()","write_json_atomic(x, OUT)"]},
};

test('every round-3 review shape that can write published data is scanned', () => {
  const files = { 'nba/build_ok.R': 'x <- 1 + 1\n' };
  for (const [name, lines] of Object.entries(ROUND3_FIXTURES)) files[`nba/tools/${name}.R`] = `${lines.join('\n')}\n`;
  withTempWorkspace(files, (root, allowPath) => {
    const res = runGuard({ rootDir: root, allowlistPath: allowPath });
    const scanned = new Set([...res.output.matchAll(/\[SCAN\] nba\/tools\/(\S+)\.R/g)].map((m) => m[1]));
    const missing = Object.keys(ROUND3_FIXTURES).filter((n) => !scanned.has(n));
    assert.deepEqual(missing, [], `round-3 shapes not scanned: ${missing.join(', ')}`);
    assert.equal(Object.keys(ROUND3_FIXTURES).length, 56);
  });
});

test('every round-3 multi-file shape (names from other files) is scanned', () => {
  const missing = [];
  for (const [name, tree] of Object.entries(ROUND3_TREES)) {
    const files = { 'nba/build_ok.R': 'x <- 1 + 1\n' };
    for (const [rel, lines] of Object.entries(tree)) files[rel] = `${lines.join('\n')}\n`;
    withTempWorkspace(files, (root, allowPath) => {
      const res = runGuard({ rootDir: root, allowlistPath: allowPath });
      if (!/\[SCAN\] nba\/tools\/study\.R/.test(res.output)) missing.push(name);
    });
  }
  assert.deepEqual(missing, [], `round-3 trees not scanned: ${missing.join(', ')}`);
  assert.equal(Object.keys(ROUND3_TREES).length, 12);
});

test('round-3 rules each hold on their own', () => {
  const pub = (lines, opts = {}) => classifyPublishedWriter(stripRCommentsPreserveLines(lines.join('\n')), opts);
  // `...` forwarded to a writer
  assert.match(pub(['f <- function(...) saveRDS(...)', 'f(x, "cache/a.rds")', 'led <- fromJSON(file.path(WEB_DATA_DIR, "a.json"))']).reasons.join('\n'), /`\.\.\.` forwarded/);
  // a published value through `...` to a local writing function, with the writer's own target clean
  assert.match(pub(['f <- function(x, ...) { saveRDS(x, "cache/a.rds"); list(...) }', 'f(1, file.path(WEB_DATA_DIR, "a.rds"))']).reasons.join('\n'), /published path passed to the writing function f\(\)/);
  // <<- from a nested function taints by name
  assert.match(pub(['run <- function() {', '  out <- "cache"', '  g <- function() out <<- WEB_DATA_DIR', '  g()', '  saveRDS(x, file.path(out, "a.rds"))', '}']).reasons.join('\n'), /writes to the published folder/);
  // -> after a pipe, and = inside grouping parentheses
  assert.match(pub(['WEB_DATA_DIR |>', '  file.path("a.rds") -> out', 'saveRDS(x, out)']).reasons.join('\n'), /writes to the published folder/);
  assert.match(pub(['out <- "cache/a.rds"', 'if ((out = file.path(WEB_DATA_DIR, "a.rds")) != "") saveRDS(x, out)']).reasons.join('\n'), /writes to the published folder/);
  // an atomic writer's target must be proven clean
  assert.match(pub(['led <- fromJSON(file.path(WEB_DATA_DIR, "a.json"))', 'saveRDS(led, "cache/a.rds")', 'write_json_atomic(x, out_for(1))']).reasons.join('\n'), /write_json_atomic\(\) at line 3 has an unresolved target/);
  // a published value through a local function, and through Sys.setenv
  assert.match(pub(['p <- function(f) file.path(WEB_DATA_DIR, f)', 'saveRDS(x, "cache/a.rds")', 'write_json_atomic(x, p("a.json"))']).reasons.join('\n'), /writes to the published folder/);
  assert.match(pub(['saveRDS(x, "cache/a.rds")', 'Sys.setenv(OUT = file.path(WEB_DATA_DIR, "a.json"))']).reasons.join('\n'), /published path passed to Sys\.setenv\(\)/);
  // code from a file that is not a literal repo file
  const gen = ['saveRDS(x, "cache/a.rds")', 'led <- fromJSON(file.path(WEB_DATA_DIR, "a.json"))', 'source("cache/gen.R")'];
  assert.match(pub(gen, { fileExists: () => false }).reasons.join('\n'), /not a literal path to a file in the repo, run by source\(\)/);
  assert.equal(pub(gen, { fileExists: (f) => f === 'cache/gen.R' }).published, false);
  // a name from a sourced file never makes a target clean
  assert.match(pub(['source("R/p.R")', 'led <- fromJSON(file.path(WEB_DATA_DIR, "a.json"))', 'saveRDS(x, OUT)'], { fileExists: () => true, sourcedTexts: ['OUT <- "cache/a.rds"\n'] }).reasons.join('\n'), /unresolved target: OUT/);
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
