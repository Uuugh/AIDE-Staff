-- staff.db layout v2 (draft, 2026-12-22). Light: few columns; subject-specific data goes in meta (JSON).
CREATE TABLE jobs(
  job_id INTEGER PRIMARY KEY,
  parent_job_id INT REFERENCES jobs(job_id),      -- sub-job or retry of another job
  title TEXT, skill_name TEXT, git_commit_sha TEXT,
  type TEXT, difficulty INT, agent TEXT,
  assignment TEXT,                                -- the assignment as given (the saved prompt for the job)
  status TEXT,                                    -- backlog, waiting, running, waiting_approval, done, failed, closed
  model TEXT,
  time_start TEXT, time_finished TEXT, updated TEXT,
  meta TEXT CHECK(meta IS NULL OR json_valid(meta)));
CREATE TABLE job_steps(                               -- the workflow: ordered steps, one row per attempt
  step_id INTEGER PRIMARY KEY,
  job_id INT NOT NULL REFERENCES jobs(job_id),
  step_seq INT, step TEXT, gate TEXT,
  status TEXT,                                    -- waiting, running, waiting_approval, done, rejected
  redo_of_step_id INT REFERENCES job_steps(step_id), -- set on a redo
  model TEXT, session_id TEXT,                    -- who is doing it
  prompt TEXT,                                    -- exactly what was sent, so another model can continue
  output TEXT, evidence TEXT, reason TEXT,
  updated TEXT,                                   -- last activity: a script finds stalled work from this
  meta TEXT CHECK(meta IS NULL OR json_valid(meta)));
CREATE TABLE job_validations(                    -- the validation: one row per requirement
  validation_id INTEGER PRIMARY KEY,
  job_id INT NOT NULL REFERENCES jobs(job_id),
  requirement TEXT,
  kind TEXT CHECK(kind IN('mechanical','observable','judged')),
  status TEXT,                                    -- open, passed, failed, dropped (never deleted)
  evidence TEXT, updated TEXT,
  meta TEXT CHECK(meta IS NULL OR json_valid(meta)));
CREATE TABLE verdicts(                            -- every opinion on a validation; the final one is job_validations.status
  verdict_id INTEGER PRIMARY KEY,
  validation_id INT NOT NULL REFERENCES job_validations(validation_id),
  judge TEXT,                                     -- script name, model, or 'human'
  verdict TEXT, reason TEXT, at TEXT);
CREATE TABLE job_history(                             -- append-only log
  history_id INTEGER PRIMARY KEY,
  job_id INT REFERENCES jobs(job_id), step_id INT REFERENCES job_steps(step_id), validation_id INT REFERENCES job_validations(validation_id),
  ts TEXT, actor TEXT, level TEXT, event TEXT, text TEXT);
-- usage: react (what just happened) and predict (what will it cost)
CREATE TABLE usage_readings(                      -- what the provider says is left
  reading_id INTEGER PRIMARY KEY, provider TEXT, window TEXT, pct_left REAL, resets_at TEXT, at TEXT, source TEXT);
CREATE TABLE usage_runs(                          -- one row per model call-group on a task: cost, outcome
  run_id INTEGER PRIMARY KEY,
  step_id INT REFERENCES job_steps(step_id), job_id INT REFERENCES jobs(job_id),
  provider TEXT, model TEXT, type TEXT, difficulty INT,
  started TEXT, ended TEXT, cost_pct REAL, tokens INT,
  outcome TEXT,                                   -- ok, rate_limit, overload, error, stalled
  error TEXT, retry_after TEXT, quality INT,
  session_id TEXT, tok_start TEXT, tok_end TEXT);  -- tok_start/tok_end: JSON token totals, start and end of the run
CREATE TABLE quota_groups(                       -- DATA: which models share one usage ceiling (the only provider-specific "config")
  provider TEXT, model TEXT, group_name TEXT, unit TEXT, limit_per_window REAL, window TEXT,
  PRIMARY KEY(provider, model, window));         -- a model can draw on more than one window (Claude: five_hour AND weekly)
CREATE TABLE model_cooldowns(model TEXT PRIMARY KEY, until TEXT, reason TEXT);   -- reactive: skip this model until
CREATE TABLE usage_promos(                        -- a window where a provider counts usage at a different rate (holiday 2x: factor 0.5)
  promo_id INTEGER PRIMARY KEY, provider TEXT, starts TEXT, ends TEXT,
  factor REAL,                                    -- 0.5 = a run costs half as much of the limit
  note TEXT);
CREATE VIEW usage_estimates AS                    -- predictive: mean cost at the NORMAL rate by model, type, difficulty, with sample size
  SELECT r.model, r.type, r.difficulty, COUNT(*) AS n,
         AVG(r.cost_pct / COALESCE(p.factor,1)) AS mean_cost_pct, AVG(r.quality) AS mean_quality
  FROM usage_runs r LEFT JOIN usage_promos p ON p.provider=r.provider AND r.started BETWEEN p.starts AND p.ends
  WHERE r.outcome='ok' AND r.cost_pct IS NOT NULL GROUP BY r.model, r.type, r.difficulty;
CREATE TABLE job_dashboard(job_id INTEGER PRIMARY KEY REFERENCES jobs(job_id), cleared INT);
CREATE TABLE todo_item(item_id INTEGER PRIMARY KEY, pos INT, text TEXT, section TEXT, done INT, updated TEXT);
-- Moved in from TSV files (Job 81). requirements.tsv stays in git as an export of `requirements`.
CREATE TABLE decisions(decision_id INTEGER PRIMARY KEY, agent TEXT, date TEXT, status TEXT, superseded_by INT REFERENCES decisions(decision_id), title TEXT, tags TEXT, decision TEXT, why TEXT);
CREATE TABLE requirements(req_id INTEGER PRIMARY KEY, text TEXT, reason TEXT, applies_to TEXT, status TEXT, retired_by INT, validate TEXT);  -- retired_by: a decision number, no FK (the office has no decisions)
CREATE TABLE sandbox_calls(call_id INTEGER PRIMARY KEY, day TEXT, model TEXT, requests INT, job_id INT REFERENCES jobs(job_id), at TEXT);
