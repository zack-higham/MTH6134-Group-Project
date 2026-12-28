# Decision notes

Every analytical decision: **what** we decided, **when**, **why**, and what
alternatives we considered. Newest weeks at the bottom.

---

## Week 2 — Exploration and normal linear regression

### 12/10/2026 — Variable classification

| Variable | Dataset | Type |
|---|---|---|
| team | Players | Nominal categorical (24 levels, grouping variable) |
| position | Players | Nominal categorical (GK, DEF, MID, FWD); GK is the baseline |
| age | Players | Continuous (recorded in whole years) |
| minutes_played | Players | Continuous, capped at 3960 |
| training_load | Players | Ordinal (1–5) |
| prev_injuries | Players | Count (0–4) |
| bmi | Players | Continuous |
| injured | Players | Binary |
| home_away | Matches | Binary categorical; Home is the baseline |
| goals_scored | Matches | Count |
| goals_conceded | Matches | Count |
| opponent_rank | Matches | Ordinal (1–24), treated as numeric |

Derived in `00_load_data.R`: `goal_diff = goals_scored − goals_conceded`, and
`result` (L < D < W, ordered).

### Players dataset findings (Yousuf)
- 620 players, 24 clubs, no missing values.
- Overall injury rate 18.5%. By position, GK has the highest rate (27%).
- Injury rate rises with previous injuries: 11% (0), 19% (1), 28% (2), 39% (3), 43% (4).
- Injury rate is higher at training load 4–5 (~26%) than at 1–3 (11–16%).
- Injury rate varies by team, from 8% (Moorfield, Penwick) to 44% (Grantwick).
- 16 players sit at the 3960-minute ceiling, 12 of them goalkeepers.
- Explanatory variables are close to uncorrelated (largest |r| = 0.21, training_load vs minutes_played).

### Ashford matches findings (Liha)
- Home record W15 D5 L3. Away record W7 D6 L10.
- Mean goals scored: 1.74 at home vs 0.87 away. Mean conceded: 0.57 at home vs 1.09 away.
- Goals scored rise against weaker opponents (r = +0.34 with opponent rank). Goals conceded fall (r = −0.38).
- Every opponent appears twice (home and away), so the data are paired by opponent.

### 12/10/2026 — The 8–0 match
**Decision:** keep the 8–0 home win v the rank-24 side.
**Why:** there is no evidence it is a data error. Removing it would be a judgement
we can't justify.
**Note:** it is the only reason goals_scored looks overdispersed. With it, the
variance is 2.0 against a mean of 1.30. Without it, the variance is 1.0 against a
mean of 1.16. Influence to be checked in week 5.

### Linear model for minutes_played (Vish)
**Model:** `minutes_played ~ position + age + training_load + bmi + prev_injuries` (R² = 0.28).
- Position dominates. Compared with GK: DEF −580, MID −900, FWD −1200 minutes.
- Each extra training-load level is associated with ~145 more minutes.
- Age, bmi and prev_injuries are not significant (p > 0.5) and are candidates to drop.
- Injuries is not included as a predictor because an injury directly causes a drop in minutes played, distorting the data. 

**Decision:** treat `training_load` as numeric.
**Why:** the factor version is not a significant improvement (F = 0.43 on 3 df, p = 0.73).

**Alternative considered:** BMI as the response variable, factor with 5 levels (3 extra parameters).
-There are 0 statistically significant variables when considering BMI as the response variable, p value > 0.05. 
-Logically, injuries are a consequence of physical status hence it would be a circular model. Therefore minutes played should be the response variable, BMI is better as an explanatory variable. 

**Limitation:** the ceiling at 3960 minutes (mostly goalkeepers) shows in the
residual plots. A normal linear model doesn't respect an upper limit.

---

## Week 3 — Responses vs explanatory variables

### Roles of variables (Liri)

The distribution listed for a response determines the proposed model family.
Predictors do not have to follow the response distribution; their entries below
describe their observed data type and likely empirical distribution.

| Variable | Role | Type | Likely distribution |
|---|---|---|---|
| team | Grouping variable | Nominal categorical (24 clubs) | Multinomial categorical |
| position | Explanatory | Nominal categorical (GK, DEF, MID, FWD) | Multinomial categorical |
| age | Explanatory | Continuous, recorded in whole years | Empirical continuous |
| minutes_played | Response in week 2; otherwise explanatory/exposure for injury | Bounded continuous | Ceiling-affected at 3960 |
| training_load | Explanatory | Ordinal (1–5) | Ordered discrete |
| prev_injuries | Explanatory for `injured` | Count (0–4) | Right-skewed count |
| bmi | Explanatory | Continuous | Empirical continuous |
| injured | Response | Binary (0/1) | Bernoulli; binomial when aggregated |
| home_away | Explanatory (matches) | Binary categorical | Binary categorical |
| goals_scored | Response | Count | Poisson candidate |
| goals_conceded | Response | Count | Poisson candidate |
| opponent_rank | Explanatory (matches) | Ordinal (1–24), treated as numeric | Ordered discrete |
| result | Response (derived) | Ordered categorical (L < D < W) | Ordinal categorical |

### Planned model for each response (Liri)

| Response | Outcome type | Model | Link | Coefficients mean | Week |
|---|---|---|---|---|---|
| injured | Binary | Binomial GLM | logit | log-odds / odds ratios | 4 |
| goals_scored, goals_conceded | Count | Poisson GLM | log | log-rate / rate ratios | 6 |
| result (W/D/L) | Ordinal | Ordinal (proportional odds) model | logit | cumulative log-odds | 10 |
| injured, players within teams | Binary, grouped | Binomial GLMM, random team effect | logit | conditional log-odds | 11 |

**Injury.** `injured` is a binary outcome, so a binomial GLM with a logit link
keeps fitted probabilities between zero and one. A coefficient is the change in
log-odds for a one-unit predictor increase (or relative to a reference category),
and its exponential is an odds ratio. Candidate predictors are position, age,
minutes played, training load, previous injuries and BMI because they represent
player role, exposure, workload, injury history and physiology.

**Goals scored and conceded.** These are non-negative counts, so Poisson GLMs
with log links are the starting models. A coefficient is a change in the log
expected goal count and its exponential is a rate ratio. `home_away` represents
venue and `opponent_rank` represents opposition strength. Dispersion must be
checked because a variance much larger than the mean would make the plain
Poisson model unsuitable.

**Match result.** `result` has a natural order (loss < draw < win) without equal
spacing, so an ordinal proportional-odds model is more suitable than treating it
as continuous. With a logit link, coefficients describe cumulative log-odds and
exponentiated coefficients are cumulative odds ratios, subject to the
proportional-odds assumption. Venue and opponent rank are the planned predictors
for the same reasons as in the goal models.

**Players grouped within teams.** Players at the same club may share training,
medical and selection environments, so their injury outcomes may be correlated.
A binomial GLMM with a random intercept for team can represent this clustering
without estimating 23 separate fixed team coefficients. Fixed-effect
coefficients are conditional log-odds, holding the team effect constant; their
exponentials are conditional odds ratios.

### 12/10/2026 — Why GLMs rather than linear models (Zack)
- **Goals:**
  - The LM gives no negative fitted values, but predicts only ~0.08 goals for an
    away game v the top side (Poisson GLM: ~0.43), and its prediction intervals go
    below zero.
  - Residual variance is ~3× larger at home than away, which breaks the
    constant-variance assumption.
  - The Poisson GLM respects that goals are non-negative counts whose variance
    rises with the mean.
  - Pearson dispersion ≈ 0.99 with home_away and opponent_rank in the model, so
    plain Poisson looks adequate.
- **Injured:** the LM gives 3 fitted "probabilities" below 0, and its residuals
  fall in two bands, so they cannot be normal. The logistic GLM keeps every
  fitted probability in (0, 1).

**Decision:** use GLMs (binomial for binary, Poisson for counts) for the main
responses from week 4 onwards.

---

## Week 4 — Binomial regression

### 12/10/2026 — Plan
**Primary binary response:** `injured` (players data).
**Secondary binary response:** `win = (result == "W")` (Ashford matches, 22/46 wins).
**Link:** logit by default, so coefficients are odds ratios. Probit and cloglog
to be compared in `04c`.
**Main model fitted by:** Yousuf (`04a`).

**Starting model:**
`injured ~ position + age + minutes_played + training_load + prev_injuries + bmi`

### Decisions to record this week (fill in as completed)
- [x] Final injury model: terms kept: (age, training_load & prev_injuries) and dropped, with test results (`04b`, Liha)
- [x] training_load numeric (chosen) vs factor in the logistic model (`04b`, Liha)
- [x] prev_injuries numeric (chosen) vs factor (`04b`, Liha)
- [x] Extensions rejected all of the following: age², interactions, log(minutes), link function (`04c`, Vish)
- [x] Team effect: likelihood ratio test result, and note for week 11 GLMM (`04d`, Liri)
- [x] Ashford win model results and small-sample caveat (`04e`, Zack)

The reasoning for each decision is in the dated entries below.

### 19/10/2026 — Full logistic model for injury (Yousuf, `04a`)
*Recorded by Zack (19/10/2026) from Yousuf's script; the model is Yousuf's.
Yousuf to check and reword.*

**Model:** `injured ~ position + age + minutes_per_1000 + training_load +
prev_injuries + bmi`, binomial GLM with logit link, GK baseline. Minutes were
rescaled to units of 1,000 so the odds ratio is readable.
**Why this model:** `injured` is binary, so a binomial GLM keeps fitted
probabilities in (0, 1) and the logit link gives odds ratios (week 3 decision).
All six candidate predictors from the week 3 roles table are included as the
starting point for model selection in `04b`.

| Term | Odds ratio | 95% CI | LRT p (given the other terms) |
|---|---|---|---|
| prev_injuries (per injury) | 1.66 | 1.39 to 1.99 | < 0.001 |
| age (per year) | 1.11 | 1.05 to 1.18 | < 0.001 |
| training_load (per level) | 1.35 | 1.08 to 1.69 | 0.008 |
| minutes (per 1,000) | 1.01 | 0.70 to 1.45 | 0.96 |
| bmi (per unit) | 0.96 | 0.83 to 1.11 | 0.58 |
| position (DEF / MID / FWD vs GK) | 0.56 / 0.65 / 0.59 | all CIs include 1 | 0.51 (3 df) |

- Holding the other terms fixed, previous injuries, age and training load are
  associated with higher odds of injury. Minutes, bmi and position show no
  evidence of association.
- Goalkeepers have the highest raw injury rate (27%), but the position effect
  disappears once the other variables are accounted for.
- Yousuf compared two term orders with `anova()`. Sequential tests depend on the
  order (position p = 0.25 entered first, 0.51 entered last), so the table uses
  `drop1()` tests, which don't.
- His low/medium/high training-load groups come out as 1–3, 4 and 5, because
  most players are on loads 2–4; injury rates 14%, 26%, 26%.

**Output:** `injury_full_odds_ratios.csv`.

### 14/10/2026 — Model selection and final injury model (Liha, `04b`)
*Recorded by Zack (19/10/2026) from the FINDING comment in Liha's script.
Liha to check.*

**Decision:** the final injury model is
`injured ~ age + training_load + prev_injuries`.
**How:** starting from Yousuf's full model, backward elimination by likelihood
ratio test (drop the term with the largest p, stop when every p < 0.05). `step()`
by AIC selects the same model.

| Dropped (in order) | LRT p when dropped |
|---|---|
| minutes | 0.96 |
| bmi | 0.58 |
| position (3 df) | 0.43 |

- AIC falls from 554.2 (full model) to 547.3 (final model).
- **training_load kept numeric:** the 5-level factor version is no
  improvement (LRT p = 0.24).
- **prev_injuries kept numeric:** the factor version is no improvement
  (full-model LRT p = 0.77).
- **Interpretation:** holding the other terms fixed, each extra previous injury
  is associated with the odds of injury being multiplied by 1.67 (95% CI 1.40
  to 2.00); each extra training-load level by 1.38 (1.11 to 1.71); each extra
  year of age by 1.11 (1.05 to 1.18).
- **Position:** goalkeepers have the highest raw rate (27%), but with only 62
  goalkeepers the data can't distinguish a real position effect from chance.

**Alternatives considered:** keeping position for context; factor versions of
training_load and prev_injuries.
**Output:** `injury_drop1_full.csv`, `injury_final_odds_ratios.csv`.

### 18/10/2026 — Extensions to the final injury model (Vish, `04c`)
*Recorded by Zack (19/10/2026) from Vish's script comments. Vish to check.*

**Decision:** keep Liha's final model unchanged, with the logit link. Every
extension was tested against it with a likelihood ratio test (or AIC for the
link functions) and rejected.

| Extension | Test | Result |
|---|---|---|
| age² (non-linear age) | LRT | p = 0.40 |
| training_load × prev_injuries | LRT | p = 0.12 |
| position × training_load | Interaction only, both main effects retained | 3 df, p = 0.906 (corrected 19/12) |
| log(minutes_played + 1) as an additional predictor | LRT, AIC | p = 0.52, AIC 548.8 vs 547.3. Both models use the logit link. |
| Probit link | AIC | 549.0 vs 547.3 (logit) |
| Cloglog link | AIC | 546.1 vs 547.3 (logit) |

- No evidence of curvature in age or of either interaction.
- Minutes played, even on the log scale, adds nothing once age, training load
  and previous injuries are in the model.
- The three links fit almost equally well (AIC differences under 2) and give
  nearly identical fitted probabilities (`link_functions_comparisons.png`).
  Logit is kept because its coefficients are odds ratios.
- **Note:** `position * training_load` also adds position as a main effect, so
  that test covers both. The interaction alone, given position, gives p = 0.91;
  the conclusion is the same.

**Output:** `injury_extensions_comparison.csv`, `link_functions_comparisons.png`.

### 16/10/2026 — Grouped binomial models and team effect (Liri, `04d`)

**Team-level grouped model.** Injury counts and squad sizes were aggregated for
the 24 teams and fitted as `cbind(injured, n - injured) ~ 1`. Raw injury rates
ranged from 8.3% (Moorfield and Penwick) to 44.4% (Grantwick), compared with the
overall fitted rate of 18.5%. Despite that range, the grouped model gives
residual deviance 24.12 on 23 df (ratio 1.05, p = 0.397) and Pearson dispersion
1.12. There is therefore no clear evidence of extra-binomial variation at team
level in these data.

**Fixed team effect.** Team was added to Person 2's final individual model,
`injured ~ age + training_load + prev_injuries`. Adding 23 team coefficients
reduced deviance by 20.88 on 23 df (likelihood-ratio p = 0.588) and increased AIC
from 547.27 to 572.39. **Decision:** do not keep team as a fixed effect because
it adds many parameters without improving fit. A random team intercept remains
a more parsimonious way to revisit possible clustering in the week 11 GLMM.
With only about 24–28 players per team, absence of evidence here should not be
treated as proof that clubs have identical underlying injury risks.

**Position-level grouped model.** A grouped binomial model with position as the
predictor exactly reproduced the raw injury proportions: DEF 15.7%, FWD 18.4%,
GK 27.4%, and MID 18.9% (differences only at numerical rounding precision).
This occurs because fitting one probability for each of four groups makes this
four-cell model saturated; it is a check that grouped successes/failures were
constructed correctly, not evidence that every position difference is real.

**Outputs:** `injury_team_grouped.csv`, `injury_team_grouped_gof.csv`,
`injury_team_lrt.csv`, and `injury_position_grouped.csv`.

### 15/10/2026 — Ashford win model (Zack, `04e`)
**Model:** `win ~ home_away + opponent_rank`, binomial GLM with logit link, where
`win = (result == "W")`. A binomial GLM suits a 0/1 response because it keeps
fitted probabilities in (0, 1); the logit link gives odds ratios.

| Term | Odds ratio | 95% CI | LRT (1 df) | p |
|---|---|---|---|---|
| Away (vs Home) | 0.20 | 0.05 to 0.72 | 6.15 | 0.013 |
| Opponent rank (+1 place) | 1.09 | 1.00 to 1.21 | 3.58 | 0.059 |

CIs are profile-likelihood intervals on the log-odds scale, exponentiated.

- Holding opponent rank fixed, playing away is associated with the odds of an
  Ashford win being multiplied by about 0.20 (95% CI 0.05 to 0.72). The LRT
  rejects removing home_away at the 5% level (p = 0.013), so we keep it.
- Holding venue fixed, each place lower the opponent finished is associated with
  the odds of winning being multiplied by about 1.09 (95% CI 1.00 to 1.21).
  The LRT gives p = 0.059, so there is only weak evidence for this term at the
  5% level. Across the whole table (rank 1 to 24) that is an odds ratio of
  about 1.09^23 ≈ 7.6.
- **Decision:** keep both terms for now. opponent_rank is borderline on the LRT,
  but AIC prefers keeping it (60.4 with it vs 62.0 without), it is the obvious
  measure of opposition strength, and it is clearly associated with goals
  scored and conceded (week 2). Alternative considered: home_away only.

**Caveats:**
- Only 46 matches and 22 wins, so the intervals are wide.
- The data are paired: each opponent is played twice, home and away. The
  model treats the 46 matches as independent, which ignores this.
- `win` collapses draws and losses together. The ordinal model (week 10) uses
  the full W/D/L outcome.
- Ashford's own rank is absent from opponent_rank (they finished 9th, so no
  opponent has rank 9).

**Goodness of fit:** the response is 0/1, so residual deviance (54.4 on 43 df) is
not a goodness-of-fit test. Instead, matches were grouped by venue and opponent
rank band (1–8, 9–16, 17–24; the middle band is effectively 10–16). Observed and
fitted win proportions agree closely in all six cells. Every Pearson residual
is within ±0.8 and none exceeds 2. Pearson X² = 1.19 over the six cells. With
only 7–8 matches per cell this is descriptive, not a formal test.
Table: `outputs/win_grouped_check.csv`.

**Outputs:** `win_odds_ratios.csv`, `win_drop1_lrt.csv`, `win_grouped_check.csv`,
`win_predicted_probabilities.csv`, `win_prob_by_rank.png`.

### 15/10/2026 — Predicted injury probability plot (Zack, `04e`)
- Uses Liha's final injury model from `04b`: `injured ~ age + training_load + prev_injuries`.
- Predicted probability plotted against prev_injuries (0–4) for each training
  load (1–5), at the median age (25).
- Example: a 25-year-old with no previous injuries on load 1 has a predicted
  injury probability of 0.06 (95% CI 0.03 to 0.10). With 4 previous injuries on
  load 5 it is 0.62 (95% CI 0.46 to 0.76).
- Only 21 players have 4 previous injuries, so the right-hand end of the plot is
  the least certain.
- 95% bands were computed on the log-odds scale with `predict(se.fit = TRUE)` and
  transformed with `plogis()`, so they stay within (0, 1).

**Outputs:** `injury_predicted_probabilities.csv`, `injury_prob_by_prev_injuries.png`.

### 15/10/2026 — Workspace: run_all.R (Zack)
Added `run_all.R`. It runs every numbered script in `code/` in order, each in
its own environment, and reports any that fail. Un-numbered drafts in `code/`
are kept but skipped. Use it from a fresh R session before
each lecturer check.

### 15/10/2026 — Workspace tidy-up: renamed files (Zack)
**What:** files whose names didn't follow the agreed naming were renamed. No
file's content was changed except where noted. The only deletion was the
comment-only test file below. *(Correction, 19/10/2026: this entry originally
said no file was deleted.)*

| Old name | New name | Why |
|---|---|---|
| `code/Normal linear regression (week 2&3).R` | `code/drafts/02_linear_model_draft.R` | Spaces and brackets in the name; it is a draft of `02_linear_model.R` |
| `outputs/Plot of lm1 (mins played = pos + age + training+ bmi + prev_injuries).png` | `outputs/lm1_residuals_vs_fitted.png` | Spaces and symbols in the name; it is the lm1 residuals vs fitted plot |
| `outputs/drop1_results.csv` | `outputs/lm1_drop1_results.csv` | Name didn't say which model; matches the other `lm1_*` outputs |

**Why `code/drafts/`:** the brief says to keep all code, including discarded
attempts. A separate folder keeps the drafts without `run_all.R` trying to run
them. The draft's commented-out `write.csv` lines still mention the old output
name; they were left as written.

**Small fixes to make every script run:**
- `04b_injury_model_selection.R`: deleted line 72, which contained the text
  "Add Person 2 injury model selection" (a commit message pasted into the
  script). It caused a syntax error. No R code was changed.
- `03a_variable_roles.R`: header comment corrected from `03_variable_roles.R`
  to the file's actual name.

**Test file:** `code/test2.R` contained only a comment (`#hi zack`) and no
analysis code, so it was deleted rather than kept.

**Alternatives considered:** moving Vish's draft into `02_linear_model.R` (left for
Vish, since it is his work and needs edits to run).

**Outputs committed:** after the fixes, every numbered script was run from a
fresh session and the 25 outputs that existed only locally were committed, so
`outputs/` now matches `outputs/README.md`.

### 15/10/2026 — `02_linear_model.R`: Vish's work moved into place (edit by Zack)
**This is an edit, not new analysis. The model, the tests, the comments and
the conclusions are all Vish's.**

**What:** Vish's week 2 analysis was in his own file (now
`code/drafts/02_linear_model_draft.R`), while `02_linear_model.R` was still the
starter template. His code was copied into `02_linear_model.R` with only these
changes, so it runs from the project folder:
- added `source("code/00_load_data.R")` and used `players` instead of
  `league_players`;
- removed `setwd()` with a personal OneDrive path;
- un-commented his two `write.csv` lines, saving the drop1 table as
  `lm1_drop1_results.csv`;
- added a note that the scripts use GK as the baseline position (his comment
  says defender), and a TODO for the empty bmi section. Both are marked [Zack].

**Kept, not deleted:** his original file (unchanged) and the old starter, both
in `code/drafts/`. His hand-edited coefficient table, which includes his written
interpretation of every term, was renamed `lm1_coefficients_annotated.csv` so
the script's plain table (`lm1_coefficients.csv`, the name in the week 2
instructions) doesn't overwrite it.

**Why:** the brief requires everything to run from the folder as submitted, and
the week 4 email asked for these TODOs to be finished.

**Note for the report:** his annotated table uses defenders as the baseline;
the scripts use goalkeepers. The fitted model is the same and the numbers agree
once the baseline is accounted for (GK +580 vs DEF matches DEF −580 vs GK).

### 15/10/2026 — `code/drafts/` removed (Zack)
**What:** deleted the `code/drafts/` folder and its two files:
- `02_linear_model_draft.R`: Vish's original week 2 file. All of its analysis
  is in `02_linear_model.R` (see the entry above).
- `02_linear_model_starter.R`: the original starter template for
  `02_linear_model.R`, superseded by Vish's work.

**Why:** keep `code/` to one script per task. Both files were fully superseded,
and keeping a duplicate of Vish's code next to the working version risked the
two drifting apart.

**Kept:** the brief asks for all code, including discarded attempts, to be kept.
Both files are preserved unchanged in the git history at commit `6fc4269`:
https://github.com/zack-higham/mth6134-group-project/tree/6fc4269/code/drafts

**Alternative considered:** keeping them in `code/drafts/` (the previous
arrangement).

*Reversed on 19/10/2026: see below.*

### 19/10/2026 — `code/drafts/` restored (Zack)
**What:** restored `code/drafts/02_linear_model_draft.R` (Vish's original week 2
file) and `code/drafts/02_linear_model_starter.R` (the old starter), unchanged,
from commit `6fc4269`.
**Why:** the brief and our workspace rules say to keep all code, including
superseded attempts, in the workspace itself. Git history alone isn't enough,
because the workspace is checked as a folder. `run_all.R` only runs numbered
files directly in `code/`, so the drafts are kept without being run.
**Alternative considered:** leaving them only in git history (the 15/10
decision above).

### 19/10/2026 — Yousuf's week 4 script renamed and made to run (edit by Zack)
**This is an edit, not new analysis. The model and code are Yousuf's.**

**What:** Yousuf uploaded his week 4 model as `code/Statistical Modelling
week4.R` (commit `8144dbc`). It was renamed to `code/04a_injury_logistic.R` in a
commit of its own, so the history shows it is the same file. A second commit
then:
- added `source("code/00_load_data.R")` (the original read from an object
  `league_players` that is never created, so it stopped at line 5);
- replaced `league_players` with `players`, the loader's name;
- added a section marked [Zack] at the end with `drop1()` tests and a written
  interpretation of each term, which the week 4 task asked for. Yousuf to
  review and reword.

All changes are listed in the script's header. His original version is
unchanged in the git history at `8144dbc`.
**Why:** the script didn't run and wasn't picked up by `run_all.R`, which only
runs files starting with a number.
**Alternative considered:** keeping both files side by side; not done, because
the renamed file contains all of Yousuf's code unchanged.

### 19/10/2026 — Week 4 workspace check (Zack)
- All 12 numbered scripts run cleanly from a fresh session with
  `source("run_all.R")`, and their outputs match the committed files.
- Every model was refitted independently and the numbers in these notes were
  checked against it.
- Notes, READMEs and project status updated to cover weeks 2–4.

### 2026-10-26 05b: Grouped goodness of fit, final injury model (Liha, Person 2)

**What was done**
Script: code/05b_injury_grouped_gof.R. Final model from 04b: injured ~ age + training_load + prev_injuries (logistic regression, 620 players).

**GOF method and why the deviance can't be used**
For player-level 0/1 data the residual deviance is not a valid goodness-of-fit test (slides 5 and 7), because each player's residual can take only two values and the deviance does not follow a chi-squared distribution. I grouped players by training_load x prev_injuries instead, giving 23 non-empty cells out of a possible 25 (training_load 1 has no players with 3 or 4 previous injuries). For each cell:
- observed = number injured;
- expected = sum of the final model's fitted probabilities;
- residual = (O - E) / sqrt(sum of p(1 - p)).

Cells with |residual| > 2 are flagged. Cells are flagged "small" if the expected injured or expected not-injured count is below 5, or the cell has fewer than 10 players (my own rule of thumb, based on the usual chi-squared guideline in slide 5).

Alternative considered: residual deviance on the player-level fit (rejected, invalid for binary data).

**Result**
1 of 23 cells has |residual| > 2: training_load 1, prev_injuries 0 (14 players; observed 3, expected 0.68, residual +2.89). The model under-predicts injuries in this cell. The cell is small (expected count below 1), so the residual is unreliable, and with 23 cells about one value beyond +/-2 is expected by chance alone. No other cell exceeds +/-2.

The next largest residual is training_load 5, prev_injuries 4 (-1.91; only 2 players, 0 observed, 1.29 expected). At training_load 4, the cells with 2, 3 and 4 previous injuries all have observed above expected (10 vs 7.0, 8 vs 5.8, 4 vs 2.8; residuals +1.36, +1.23, +1.09). This is a mild pattern inside +/-2 and I did not treat it as misfit.

Overall: no clear evidence of lack of fit. This is weak evidence that the model fits, not proof, since many cells are small.

**Small and badly fitted cells**
11 of 23 cells are flagged small. All four prev_injuries = 4 cells are among them (training_load 2, 3, 4, 5 with 3, 11, 5 and 2 players; residuals -1.33, +0.02, +1.09, -1.91), so their residuals are unreliable and should not be over-read. The one cell beyond +/-2 is also small.

**Optional: grouped refit with age in bands**
Age bands <=22, 23-26, 27-30, 31+; model cbind(injured, n - injured) ~ age_band + training_load + prev_injuries on 78 cells.
- Residual deviance 74.3 on 72 df (p = 0.40).
- Pearson X2 70.3 on 72 df (p = 0.54).
- No evidence of lack of fit, but all 78 cells are small (slide 5 caveat), so the chi-squared approximation is unreliable and the test has low power. These p-values should not be read as showing the model fits well.

Odds ratios from this grouped model (95% CI; these come from the age-band model, not the final player-level model): 23-26 vs <=22: 1.29 (0.70 to 2.36); 27-30 vs <=22: 2.14 (1.15 to 3.99); 31+ vs <=22: 3.47 (1.60 to 7.53); training_load per unit: 1.37 (1.10 to 1.70); prev_injuries per extra injury: 1.68 (1.40 to 2.01). Older age (27+), higher training load and more previous injuries are associated with higher odds of injury. The 23-26 band is not clearly different from <=22 (its interval includes 1), and the 31+ interval is wide, so that estimate is imprecise.

**Decision**
Keep the final injury model unchanged, and keep all players in the data (nothing was refitted without any points, since no cell gave strong evidence of misfit). The flagged cell (training_load 1, prev_injuries 0) is noted but not acted on because it is tiny. Results describe associations, not causal effects.

**Outputs saved**
outputs/injury_grouped_obs_vs_fitted.csv, outputs/injury_grouped_fit.png, outputs/injury_grouped_age_band_gof.csv, outputs/injury_grouped_age_band_cells.csv, outputs/injury_grouped_age_band_or.csv


---

## Week 5 — Residuals and diagnostics

### 20/10/2026 — Poisson goals model: influence of the 8–0 match (Zack, `05e`)
**Model:** `goals_scored ~ home_away + opponent_rank`, Poisson, log link, all 46
matches. goals_scored is a count, and every row is one 90-minute match, so no
offset is needed.

**Fit on all 46 matches:**
- Away v home: rate ratio 0.50 (95% CI 0.29 to 0.84), LRT p = 0.009.
- Opponent rank: rate ratio 1.056 per place (1.017 to 1.098), LRT p = 0.004.
  From rank 1 to rank 24 this is about 3.5 times as many expected goals.

**Goodness of fit and dispersion:**
- Deviance 49.8 on 43 df (p = 0.22). Every fitted mean is between 0.4 and 3.0,
  so the chi-squared approximation is rough and this is a guide only.
- Pearson dispersion 0.99: no overdispersion. A quasipoisson fit gives the same
  conclusions (standard errors × 0.995), so a negative binomial model is not
  needed.

**Residuals:** no curvature or funnelling. Two matches have |standardised
deviance residual| > 2: the 8–0 (+2.61) and a 0–0 home draw v rank 18 (−2.15).
Neither exceeds 3, and about two values beyond ±2 are expected in 46 matches.

**Leverage and influence:**
- Average leverage p/n = 0.065. The 8–0 has the highest leverage (0.162),
  followed by the 2–0 home win v rank 23 (0.136).
- Cook's distance: 0.64 for the 8–0; every other match is below 0.08.

**Refit without the 8–0 (sensitivity fit; the match stays in the data):**

| Term | All 46 matches | Without the 8–0 |
|---|---|---|
| Away v home, rate ratio (95% CI) | 0.50 (0.29 to 0.84), p = 0.009 | 0.59 (0.33 to 1.02), p = 0.058 |
| Opponent rank, rate ratio per place | 1.056 (1.017 to 1.098), p = 0.004 | 1.034 (0.993 to 1.078), p = 0.10 |
| Pearson dispersion | 0.99 | 0.78 |

The directions don't change, but the evidence for both terms goes from strong to
weak. Leaving out each of the other 45 matches in turn keeps both p-values below
0.05, so the 8–0 is the only match the conclusions depend on.

**Decision:** keep the 8–0 in the data. There is no evidence it is an error; it
is a genuine result. Report the main fit on all 46 matches with the without-8–0
fit alongside as a sensitivity analysis, and say that the strength of evidence
for both effects rests heavily on this one match. This settles the week 2 item
"influence to be checked in week 5" (see 12/10/2026 — The 8–0 match).
**Alternatives considered:** deleting the match (no justification);
quasipoisson or negative binomial (not needed, dispersion ≈ 1).
**Caveat:** the matches are paired by opponent (each side played home and
away), which this model doesn't account for.

**Outputs:** `goals_poisson_rate_ratios.csv`, `goals_diagnostics_table.csv`,
`goals_residuals.png`, `goals_leverage_cooks.png`, `goals_8nil_influence.csv`,
`goals_8nil_fit_summary.csv`, `goals_8nil_fitted_curves.png`,
`goals_8nil_predictions.csv`, `goals_leave_one_out.csv`,
`goals_poisson_vs_quasi.csv`.

### 26/10/2026 — Ashford win model diagnostics (Vish, `05c`)
*Written up by Zack (05/11) from the comments in `05c`. Vish to check and
reword.*

**Model:** `win ~ home_away + opponent_rank` from `04e` (binomial, logit link,
46 matches, 22 wins).

**Residual plots:** residuals v fitted fall in two bands because the response is
0 or 1, so the smoothed curve isn't informative. The Q-Q plot can't be used to
check normality for binary data.

**Leverage:** average leverage p/n = 3/46 = 0.065; 19 matches are above it.
Match 1 (home v the rank-1 side) has the highest leverage.

**Cook's distance:** all matches are below 0.1, well under the 2p/n = 0.13
rule of thumb used in the script. No single match strongly distorts the
estimates. The largest is match 27 (2–1 away win v rank 6, Cook's distance
0.097).

**Refit without match 27** (odds ratios with 95% Wald CIs):

| Term | All 46 matches | Without match 27 |
|---|---|---|
| Away v home | 0.205 (0.055 to 0.762) | 0.157 (0.038 to 0.640) |
| Opponent rank, per place | 1.092 (0.993 to 1.202) | 1.113 (1.005 to 1.233) |

Both effects get slightly stronger without match 27, and the CI for opponent
rank no longer includes 1.
*[Zack check, 05/11]:* the LRT for opponent rank goes from p = 0.059 (all
matches) to p = 0.029 without match 27. So, like the 8–0 in the goals model,
one match decides whether the rank effect counts as weak or moderate evidence,
here in the other direction. Worth a sentence in the report if the win model is
used.

**The 8–0 match (row 8):** leverage 0.077 (above average, because the opponent
is rank 24) but Cook's distance only 0.006. The response is win/not win, so an
8–0 counts the same as a 1–0 and can't distort the win model the way it does
the goals model.

**Decision:** keep the win model and all 46 matches unchanged; report the
match 27 refit as a sensitivity check.
**Note for the report:** `05c` uses Wald CIs (`confint.default`) while `04e`
uses profile-likelihood CIs (`confint`), so the full-model intervals differ
slightly (e.g. away 0.055–0.762 here v 0.050–0.723 in `04e`). Use one type
consistently in the report.

**Outputs:** `win_diagnostics.png`, `win_cooks.png`,
`win_influence_comparison.csv`.

### 29/10/2026 — Changes to `02` and `04c` after the week 4 check (Vish)
*Written up by Zack (05/11) from the commits. Vish to check.*
- `04c`: the comment "p = 0.4 > 0.005" corrected to 0.05; the log(minutes)
  comment now gives the AIC values (548.8 v 547.3) instead of "identical".
- `02_linear_model.R`: position explicitly relevelled to GK; the coefficient
  table, with one written interpretation per term, is now saved by the script
  as `lm1_coefficients_annotated.csv` (previously saved by hand with DEF as the
  baseline and the interpretations one row off). The "AIC is high" comment is
  gone.
- **Side effects to fix (Vish):**
  - the script no longer writes `lm1_coefficients.csv`, so the committed copy
    is from the earlier version of the script;
  - the drop1 table is written to `outputs/drop1_results.csv` again, not
    `lm1_drop1_results.csv` (the 15/10 rename), so a run creates a duplicate
    file under the old name. Change line 52 back to `lm1_drop1_results.csv`;
  - one comment still says "uses defender as the base position"; it is GK.
- **`05c` (Vish):** add `source("code/00_load_data.R")` at the top; the
  script currently fails when run on its own (see the 05/11 workspace check).

### 05/11/2026 — Week 5 tasks not yet done
- `05a`: residuals, leverage and Cook's distance for the final injury model
  (the player-level diagnostics; Liha's `05b` covers the grouped goodness of
  fit).
- `05d`: diagnostics for the linear model for minutes, in particular the
  3960-minute ceiling.
No owner yet.

### 09/11/2026 — Grouped binomial diagnostics (Liri, `05d`)

**Team-level model.** Standardised deviance residuals were calculated for the
24 team groups from the intercept-only grouped binomial model in `04d`.
Grantwick was the only team outside ±2: 12 injuries among 27 players (44.4%),
with a standardised deviance residual of 3.15 (corrected on 19/12, see the
[grouped residual check](#grouped-residuals)). No team was below −2. The overall model
still has residual deviance 24.12 on 23 df (p = 0.397), so one conspicuous team
does not amount to evidence of general overdispersion across all clubs.

**Decision:** retain every team. Grantwick is a genuine observed group, not a
recording error, and removing it just because its injury rate is high would be
unjustified. Its residual supports revisiting team heterogeneity with the
planned random-intercept GLMM in week 11, even though the week 4 overall test
did not detect extra-binomial variation.

**Position × training-load cells.** The 620 players were grouped into all 20
position-by-training-load cells. The additive grouped model
`cbind(injured, not_injured) ~ position + training_load` has five parameters,
so average leverage is p/n = 5/20 = 0.25. No standardised deviance residual
exceeded ±2 and no cell exceeded the common 2p/n leverage rule (0.50). The QQ
plot was reasonably straight and the residual-versus-fitted plot showed no
clear curvature or funnel pattern.

The largest Cook's distance was 0.122 for MID/load 2 (3 injuries among 42
players), which is not a small cell. A sensitivity refit without that cell
reduced the training-load odds ratio from 1.40 (95% CI 1.14–1.72) to 1.33
(1.07–1.65); the positive association remained. All position confidence
intervals included 1 in both fits. **Decision:** the substantive conclusions
do not depend on the most influential cell, so all cells remain in the main
analysis.

**Outputs:** `team_grouped_diagnostics.csv`, `team_residuals.png`,
`position_load_cell_diagnostics.csv`, `position_load_diagnostics.png`, and
`position_load_influence_comparison.csv`.

---

## Week 6

### 09/11/2026 — Injury × previous injuries × training load (Liri, `06d`)

**Bands:** previous injuries were grouped as 0, 1 and 2+; training load was
grouped as 1–3 and 4–5. These are the group-agreed cut points: counts for 3 and
4 previous injuries are too small separately, while the training split follows
the exploratory difference seen in `01a`. The original variables and shared
data loader were not changed.

**Log-linear selection:** the saturated model was fitted to the 3 × 2 × 2
table. The three-way interaction was not supported (G² = 2.59 on 2 df,
p = 0.274), so it was dropped. In the all-two-way model:

- injury × training load remained necessary given previous injuries
  (G² = 11.39 on 1 df, p = 0.00074);
- injury × previous injuries remained necessary given training load
  (G² = 29.19 on 2 df, p < 0.000001);
- previous injuries × training load was weak (G² = 0.44 on 2 df, p = 0.803),
  but was retained because their joint margin is fixed when injury is treated
  as the response.

**Final model:** all three pairwise interactions, but no three-way interaction:
`Freq ~ prev_band*load_band + prev_band*injured + load_band*injured`.
Residual deviance was 2.59 on 2 df (p = 0.274), and every absolute Pearson
residual was below 0.74, giving no evidence of lack of fit.

The equivalent grouped binomial model is
`cbind(injured, not_injured) ~ prev_band + load_band`. Its coefficients equal
the injury interactions in the log-linear model to numerical precision. The
conditional odds ratios were:

| Comparison | Odds ratio | 95% CI |
|---|---:|---:|
| Previous injuries: 1 v 0 | 2.00 | 1.17–3.41 |
| Previous injuries: 2+ v 0 | 3.91 | 2.37–6.51 |
| Training load: 4–5 v 1–3 | 2.07 | 1.36–3.15 |

Thus higher previous-injury and training-load bands are associated with higher
odds of current injury; this is observational evidence and not a causal claim.

**Graph and collapsibility:** the retained pairwise terms give a complete
triangle among previous injuries, training load and injury. The graph therefore
does not encode the conditional-independence condition needed for exact
collapsibility; omission of the three-way interaction itself is not represented
by a missing edge. Nevertheless, the predictor-band association is weak
(Pearson X² = 1.52 on 2 df, p = 0.468), and marginal and conditional odds
ratios differed by at most about 1.5%. They are approximately, but not
guaranteed exactly, collapsible in these data.

**Comparison with `04b`:** a banded version of the `04b` model retaining age
gave ORs 2.03, 3.98 and 2.06 for the three comparisons above, almost identical
to the table model's 2.00, 3.91 and 2.07. Small differences arise because the
table model omits age and because banding discards within-band information. The
original `04b` per-unit odds ratios are not directly comparable with band odds
ratios.

**Outputs:** `table_prev_load_injured.csv`, `injury_loglinear_tests.csv`,
`loglinear_obs_vs_fitted.csv`, `loglinear_binomial_equivalence.csv`,
`injury_loglinear_odds_ratios.csv`, `injury_marginal_vs_conditional_or.csv`,
`injury_banded_04b_comparison.csv`, and `independence_graph_injury.png`.

### 26/10/2026 — Home/away × result contingency table (Zack, `06e`)
**Question:** is Ashford's result (W/D/L) associated with venue, and does that
hold once opponent strength is allowed for?

**Two-way table (46 matches):**

|  | L | D | W |
|---|---|---|---|
| Home | 3 | 5 | 15 |
| Away | 10 | 6 | 7 |

- Pearson X² = 6.77 on 2 df, p = 0.034. All expected counts ≥ 5.5, so the
  approximation is reasonable. Evidence that the result distribution differs
  by venue, mainly wins v losses (draws are close to expected).
- As a log-linear model: the home_away:result term gives LRT 7.04 on 2 df,
  p = 0.030. home_away stays in every model because the design fixes 23 home
  and 23 away matches.
- Odds ratios, away v home: win rather than loss 0.14 (95% CI 0.02 to 0.62);
  draw rather than loss 0.36 (0.06 to 2.01), no clear difference.
- Collapsing D and L into "not win", the log-linear interaction equals the
  home_away coefficient of a logistic model for win (OR 0.23, venue alone).
  `04e` gives 0.20 because it also adjusts for opponent rank.

**Three-way table, opponent-rank band × venue × result (exploratory):**
- Rank bands as in the `04e` grouped check. rank_band:home_away is fixed by
  design and kept in every model.
- Three-way interaction: LRT 1.48 on 4 df, p = 0.83, dropped.
- rank_band:result: LRT 7.97 on 4 df, p = 0.093, dropped (weak evidence only).
- home_away:result: still needed given rank band (LRT 7.92 on 2 df,
  p = 0.019), so venue and result are not conditionally independent given
  opponent strength.
- **Final model:** `Freq ~ rank_band*home_away + home_away*result`,
  deviance 9.45 on 8 df (p = 0.31), AIC 76.06 (v 76.09 with all two-way terms).
- Its independence graph is rank_band — home_away — result, so the venue-result
  odds ratios are the same whether or not we condition on rank band
  (collapsibility). Adjusting for rank band in the all-two-way model makes the
  away effect on wins slightly stronger (OR 0.10), not weaker.
- 16 of 18 expected counts are below 5, so the three-way p-values are
  approximate.

**Decision:** report the 2 × 3 venue × result table as the main contingency
analysis, with the three-way table as support that opponent strength doesn't
explain the home advantage. Banding throws away information, so the weak
rank_band:result evidence isn't evidence that rank doesn't matter (`04e`, with
rank as a number, gave p = 0.059).
**Alternatives considered:** a logistic model for win only (loses the draw
category); treating result as ordinal (planned for week 10).
**Caveats:** small sample; matches paired by opponent; the log-linear model
ignores the L < D < W ordering.

**Outputs:** `table_venue_result.csv`, `venue_result_tests.csv`,
`venue_result_odds_ratios.csv`, `venue_win_loglinear_vs_logistic.csv`,
`venue_result_loglinear_selection.csv`, `table_rank_venue_result.csv`,
`venue_result_marginal_vs_conditional_or.csv`, `venue_result_by_rank.png`.

### 05/11/2026 — Week 6 Poisson tasks not yet done
`05e` fits the Poisson model for goals scored. goals_conceded has not been
modelled yet. No owner yet.

---

### 05/11/2026 — Weeks 5–6 workspace check (Zack)
- **`run_all.R` changed:** it now clears the global environment before each
  script. Each script loads the data with `source("code/00_load_data.R")`,
  which writes to the global environment, so until now a script that forgot
  the loader still ran on the previous script's data, and the
  "own environment" check in `run_all.R` didn't catch it.
- **`05c` fails when run on its own:** it has no
  `source("code/00_load_data.R")` line, so `matches` doesn't exist
  ("object 'matches' not found"). It passed before only because of the problem
  above. **Vish to add the loader line at the top of `05c`.**
- With that one exception, all numbered scripts run from a fresh session, and
  re-running them reproduces the committed outputs (the only differences are
  line endings and the last decimal place). `01b` and `04b` need the tidyverse
  installed.
- `05c` also plots to the default device before calling `png()` (lines 8–9),
  which leaves an `Rplots.pdf` in the project folder when run outside RStudio;
  `Rplots.pdf` is now in `.gitignore`.
- The 05c model was refitted independently and the numbers above checked
  against it.
- who-did-what: week 5–6 rows added. Rows for other members were written from
  the commit history and are marked for the owner to check.

---

## Weeks 5–8: entries added 19/11/2026

Entries for other members' work were written up by Zack from their scripts
and commits, and are marked for the owner to check. Each owner should correct
anything that doesn't match what they decided.

### 08/11/2026 — Minutes linear model: the 3960 ceiling (Vish, `05d_minutes_diagnostics.R`) *(written up by Zack from the script; Vish to check)*
- **Model:** `lm1` from `02` (GK baseline), unchanged.
- **Residuals:** the Q-Q plot is S-shaped (heavier tails than normal). The 16
  players at the 3960-minute ceiling (12 GKs) are highlighted; their minutes
  are capped, so the data are censored at 3960 and the normality assumption
  doesn't hold at the top end.
- **Influence:** two players have Cook's distance > 0.02 and neither is at
  the ceiling: row 531 (a GK with 1,705 minutes) and row 43 (a FWD with 105
  minutes). Unusual usage, not errors; kept.
- **Sensitivity:** refit without the 16 ceiling players. Position effects
  shrink (v GK: DEF −580 → −452, MID −902 → −764, FWD −1202 → −1055 minutes);
  training_load is almost unchanged (+145 → +142 per level); age, bmi and
  prev_injuries still have CIs that include 0.
- **Decision:** keep all players in `lm1`; the ceiling is a limitation of the
  linear model. Dropping ceiling players is a sensitivity check only, because
  it removes the highest values and so biases the position effects towards 0.
- **Follow-up:** a model for censored data (e.g. Tobit, `survival::survreg`)
  is the natural "specialised model" for week 10 (`10b`).
- Note: two scripts now start with `05d` (this one and Liri's grouped
  diagnostics). Both run; the names just don't follow the one-letter-per-task
  rule.

### 07–08/11/2026 — Fixes after the week 5–6 check (Vish)
- `05c` now loads the data itself, so it runs on its own (checked 19/11).
- `05c` CIs changed from Wald (`confint.default`) to profile likelihood
  (`confint`), matching `04e`. The committed `win_influence_comparison.csv`
  matches the new code.
- `02`: drop1 table written to `lm1_drop1_results.csv` again; baseline
  comment corrected to GK. All the 05/11 action points for Vish are closed.

### 06/11/2026 — Goals scored: Poisson model selection (Zack, `06b`)
**Question:** 05e fitted and diagnosed `goals_scored ~ home_away +
opponent_rank` but did no model selection. Is that the right model?
- Poisson, log link, no offset (every row is one 90-minute match).
- **Interaction home_away:opponent_rank:** LRT 0.36 on 1 df, p = 0.55; AIC
  133.43 → 135.07. Not needed: the venue effect is taken as the same
  (multiplicative) at every opponent rank.
- **Linear v log(opponent_rank):** not nested (same number of parameters), so
  compared by AIC: 133.43 (linear) v 136.05 (log). In the model containing
  both, log(rank) adds nothing given linear rank (LRT 0.76, 1 df, p = 0.38);
  linear given log, LRT 3.38, p = 0.066. **Linear rank kept.**
- **Final model terms:** home_away LRT 6.80 (1 df, p = 0.009); opponent_rank
  LRT 8.26 (1 df, p = 0.004). Both kept. Away v home RR 0.50 (95% CI
  0.29–0.84); rank RR 1.056 per place (1.017–1.098). Same as 05e.
- **Without the 8–0:** the same model is chosen (interaction p = 0.85), but
  linear and log rank are now almost tied (AIC 122.10 v 122.59), so the
  preference for linear rank rests partly on the 8–0. Linear kept for
  continuity with 04e and 05e.
- **Caveat:** matches are paired by opponent (see the week 9 plan below).

### 06/11/2026 — Age band × previous-injury band × injured (Zack, `08d`)
**Question:** with injured as the response, is injury associated with age and
previous injuries in the 4 × 4 × 2 table, and is the log-linear model the same
as the grouped logistic model?
- Age bands as in 05b (≤22, 23–26, 27–30, 31+); previous-injury bands 0, 1,
  2, 3+. No empty cells; smallest cell n = 3.
- **injured is the response,** so the age_band × prev_band margin is fixed
  and `age_band*prev_band` stays in every log-linear model (week 8, slide 40),
  whatever its p-value.
- **Equivalence:** `Freq ~ age_band*prev_band + age_band*injured +
  prev_band*injured` gives exactly the same estimates, SEs and deviance (2.15
  on 9 df) as `cbind(injured, n − injured) ~ age_band + prev_band`.
- **Three-way term** (= the age × prev interaction in the logistic model):
  LRT 2.15 on 9 df, p = 0.99. Dropped. Goodness of fit of the final model:
  deviance 2.15 on 9 df, p = 0.99; largest |Pearson residual| 0.68.
- **Two-way terms with injured:** age band LRT 14.91 on 3 df (p = 0.002);
  prev band LRT 34.34 on 3 df (p < 0.001). Both kept. Independence graph is
  a triangle, so nothing is collapsible.
- **Odds ratios** (each adjusted for the other band): age v ≤22: 1.34
  (0.74–2.49), 2.30 (1.25–4.35), 3.66 (1.69–7.96); previous injuries v 0:
  2.04 (1.19–3.49), 3.16 (1.74–5.72), 6.08 (3.17–11.71).
- **Comparison with 04b:** the band ORs rise roughly evenly, consistent with
  04b's single OR per year (1.11) and per previous injury (1.67), e.g.
  1.11^12 ≈ 3.5 v 3.66 here. **Decision:** 04b's numeric terms describe these
  data well with fewer parameters; 08d supports the 04b model rather than
  replacing it.
- **Caveats:** several expected counts < 5; banding loses information;
  training_load not included.

### 09/11/2026 — Final injury model diagnostics and position × injury (Yousuf, `code/Week4 and Week5.R`) *(written up by Zack from the script; Yousuf to check)*
**Status (updated 22/11/2026):** done; now `05a` and `08a`, see the 22/11 entry below. Original status: the script doesn't run from a fresh session. It uses
`league_players`, but `00_load_data.R` creates `players`, and the grouped
logistic model in section 3 uses `injury_counts`, which is never created. Its
name doesn't start with a number, so `run_all.R` skips it, and none of its
outputs are committed. The numbers below were checked by running a temporary
copy with those two lines fixed (not committed); they match Yousuf's comments.

**Part 1 = the open `05a` task (player-level diagnostics, final injury model
`injured ~ age + training_load + prev_injuries`):**
- 26 players have |standardised deviance residual| > 2. All 26 were injured
  with fitted probabilities 4–13%.
- 54 players have leverage above 2p/n = 0.013.
- Largest Cook's distances are all small (0.022–0.025), rows 238, 281, 546,
  169, 101; all injured, low fitted probability.
- Refit without those five: ORs age 1.11 → 1.14, training_load 1.38 → 1.52,
  prev_injuries 1.67 → 1.76; all CIs still above 1.
- **Decision (Yousuf):** keep all 620 players; conclusions unchanged.
- **Comment (Zack):** with a binary response, large positive residuals for
  injured low-risk players are expected rather than a sign of misfit, and
  removing only injured low-risk players is bound to strengthen the ORs, so
  the refit is a weak check. A binned residual plot (residuals averaged within
  bins of fitted probability) would be the better check for 05a; Liha's 05b
  already covers grouped goodness of fit.

**Part 2 = position × injury (week 8 contingency tables, planned `08a`):**
- 4 × 2 table: Pearson X² = 4.38 on 3 df, p = 0.22. No evidence that injury
  rate differs by position, consistent with 04a/04b (position dropped,
  p = 0.43).
- Grouped logistic `~ position` and log-linear `Freq ~ position*injured`
  compared (same test).
- Three-way table with previous-injury band (0, 1, 2+): three-way term LRT
  3.96 on 6 df (p = 0.68), dropped; position:injured then LRT 4.06 on 3 df
  (p = 0.25), dropped; prev_band:injured LRT 30.2 on 2 df (p < 0.001), kept.
  position:prev_band (p = 0.014) is part of the explanatory margin and stays
  in either way (slide 40).
- Marginal position ORs v GK: DEF 0.49 (0.26–0.98), MID 0.62 (0.32–1.21),
  FWD 0.60 (0.30–1.22), plus within-band (partial) ORs. Only the DEF interval
  excludes 1, and the overall 3-df test is p = 0.22, so this is not evidence
  of a position effect on its own.

**To do (Yousuf):** rename to `05a_injury_diagnostics.R` (Part 1) and
`08a_position_injury_table.R` (Part 2), with `source("code/00_load_data.R")`
at the top and `players` in place of `league_players`; create
`injury_counts` before it's used; delete the duplicate `write.csv` of
`injury_unusual_players.csv`; run each from a fresh session and commit the
outputs. Keep this file in `code/drafts/` as the original.

### 22/11/2026 — 05a and 08a now run (Yousuf)
**What:** split `code/Week4 and Week5.R` into `05a_injury_diagnostics.R`
(Part 1) and `08a_position_injury_table.R` (Part 2). Both source
`00_load_data.R` and use `players`; `08a` now creates `injury_counts`
(injured and not injured by position) before the grouped logistic model. The
duplicate `write.csv` and repeated model fits were removed; the analysis is
otherwise unchanged. The original is kept in `code/drafts/`. Both scripts run
from a fresh session and in `run_all.R`, and every number in the 09/11 entry
above is reproduced. Outputs committed (listed in `outputs/README.md`).

**New in 05a, binned residual plot:** response residuals (injured − fitted
probability) averaged within 24 bins of fitted probability (about √620 ≈ 25
bins cut at quantiles; fewer because of tied fitted values, 21–30 players per
bin), with ±2 SE bands, SE = √(p̄(1 − p̄)/n_bin).
- 2 of 24 bins (8%) lie outside ±2 SE, both at fitted probability < 0.10 and
  both positive; about 1 in 20 is expected by chance.
- No systematic pattern: bin averages fall either side of 0 across the range.
- **Decision:** no evidence of lack of fit for the final model, in agreement
  with Liha's grouped goodness of fit (05b). This replaces the
  \|residual\| > 2 list as the main fit check; the influence refit is kept
  as a sensitivity check, with the caveat in Zack's comment above.

**Outputs:** `injury_binned_residuals.png`, `injury_binned_residuals.csv`.

### 19/11/2026 — Weeks 6–8 workspace check (Zack)
- All 21 numbered scripts run from a fresh session with `source("run_all.R")`
  (R 4.3.3; `01b` and `04b` need the tidyverse, as before). `05c` now
  passes on its own.
- Re-running reproduces the committed outputs (differences only in line
  endings and the last decimal place). Regenerated outputs not committed.
- `05c`'s committed `win_influence_comparison.csv` is out of date (Wald
  CIs; see Vish's 07–08/11 entry).
- `code/Week4 and Week5.R` fails (see Yousuf's entry above) and isn't run by
  `run_all.R`.
- Open from earlier checks: Yousuf to review the [Zack] section of 04a and
  the 04a entry, and fix the date on his week 4 row; Liha to check her 05b row
  and fix the date on her week 4 row. goals_conceded still not modelled.

### 19/11/2026 — Week 9 plan: ordinal and matched-pairs models
From the week 9 lecture (proportional odds, matched pairs, Bradley–Terry):
- **Result (L < D < W) is ordinal.** 06e treated it as nominal and 04e
  collapsed it to win/not win. A proportional-odds model (`MASS::polr`) uses
  the ordering with one venue and one rank coefficient. Check the
  proportional-odds assumption with the cumulative-logit differences
  (slides 11–13) and against a multinomial fit (`nnet::multinom`).
- **The match data are matched pairs.** Ashford play each of the 23 opponents
  once at home and once away (checked: every opponent_rank appears exactly
  twice, once each venue). So home v away can be compared within opponent:
  McNemar's test (win at home v win away), the 3 × 3 home-result × away-result
  square table (symmetry, quasi-symmetry, marginal homogeneity), and
  conditional logistic regression with opponent as the stratum
  (`survival::clogit`). This addresses the "paired by opponent" caveat in
  04e, 05e, 06b and 06e directly.
- **Bradley–Terry:** considered for the record. We only have Ashford's
  fixtures, not the whole league, so every "contest" involves Ashford. A BT
  model would then just be a logistic model for Ashford winning with one
  parameter per opponent (23, each from two matches), and the basic model
  doesn't allow draws (11 of 46 matches). Its home-advantage version (order
  effect δ) is in effect the venue term in 04e, with opponent_rank standing in
  for opponent ability. Liri to confirm and write the decision.
- Owners are in `notes/project-status.md`.

### 23/11/2026 — Paired goals within opponent (`09d`, Liri)

**Question.** Does Ashford score at a different rate away than at home when
the same opponent is compared? Every opponent has one home and one away
fixture, giving 23 matched pairs.

**Model choice.** We fitted a Poisson log-linear model with venue and a
separate fixed intercept for each opponent. The venue coefficient is therefore
estimated within opponents rather than by assuming opponent rank has a linear
effect. Conditional on each pair's total goals, the equivalent model is an
intercept-only grouped binomial model for away goals versus home goals.

**Results.** Ashford scored 40 goals at home and 20 away. The paired
away/home rate ratio was **0.500** (95% profile CI **0.287–0.844**); the venue
LRT was **6.796 on 1 df, p = 0.0091**. The Poisson and conditional-binomial
log estimates were identical (-0.693147). Updated 19/12 for conditional fit.
Ranks 3 and 15 had zero Ashford goals across their two fixtures. The 21
informative opponent totals give deviance 20.176 on 20 df, rough p = 0.447
and Pearson dispersion 0.803. Without rank 24, 20 totals give 19 df and
dispersion 0.817. Small totals make asymptotic tests approximate.

**8–0 sensitivity.** A matched analysis requires both fixtures, so the
opponent pair containing the 8–0 was omitted as a pair. Across the remaining
22 pairs, the away/home rate ratio was **0.531** (95% CI **0.289–0.944**),
with **LRT = 4.666 on 1 df, p = 0.0308**. The away disadvantage therefore
remains in the paired sensitivity analysis. The earlier 05e/06b sensitivity
that removes only the 8–0 match and assumes a linear rank effect gives RR
0.586 (0.330–1.017); it is not a complete-pair comparison.

**Bradley–Terry decision.** Ashford’s fixtures form a connected star. The
basic win/loss model needs an extension for 11 draws. Opponents with only
draws or one-sided results may lack finite ability estimates. Home advantage
would be an order effect. The count analysis keeps scoring in drawn matches
and directly addresses the question.

**Decision.** Use the paired Poisson result as the within-opponent check for
the goals question, report the complete-pair 8–0 sensitivity alongside it,
and describe venue as associated with scoring rather than causal.

**Outputs:** `goals_paired_by_opponent.csv`, `goals_paired_results.csv`,
`goals_paired_model_equivalence.csv`, `goals_paired_fit_checks.csv`, and
`goals_paired_home_vs_away.png`.

### 26/11/2026 — Ashford results: proportional-odds model (Zack, `09a`)

**Question (report Q3).** How do venue and opponent strength shift Ashford's
chances of losing, drawing and winning? `result` is ordered (L < D < W), so a
proportional-odds model uses the ordering with one coefficient per term.
06e treated it as nominal (two ORs per term) and 04e collapsed it to win /
not win.

**Sign convention.** `MASS::polr` fits logit P(result ≤ j) = ζj − η. A
positive coefficient moves results towards W, and exp(β) is the odds ratio
for a *better* result (W v D or L, and equally D or W v L).

**Model selection** (`result_ordinal_selection.csv`, `result_ordinal_lrt.csv`):

| Model | Deviance | AIC |
|---|---|---|
| 1 | 96.79 | 100.79 |
| home_away | 89.82 | 95.82 |
| opponent_rank | 90.50 | 96.50 |
| **home_away + opponent_rank** | **82.87** | **90.87** |
| home_away × opponent_rank | 82.60 | 92.60 |
| home_away + log(opponent_rank) | 83.14 | 91.14 |

- Drop home_away: LRT 7.63 on 1 df, p = 0.006. Drop opponent_rank: LRT 6.94
  on 1 df, p = 0.008. Add interaction: LRT 0.28 on 1 df, p = 0.60.
- **Decision:** keep both main effects; no interaction (no evidence that the
  venue effect depends on opponent strength); linear rank, as in 06b.

**Results** (95% profile CIs, `result_ordinal_odds_ratios.csv`):
- Away v home: OR 0.190 (0.052–0.625). For a given opponent rank, the odds of
  a better result away are about a fifth of those at home (odds of a worse
  result about 5.3 times higher, CI 1.6–19).
- Opponent rank: OR 1.125 (1.030–1.240) per place further down the table
  (about 3.2 times for 10 places).
- Fitted probabilities (`result_ordinal_predicted_probs.csv`): v rank 12,
  P(W) 0.64 home v 0.26 away, P(L) 0.13 v 0.44, P(D) 0.23 v 0.30. v rank 1:
  P(W) 0.33 v 0.09. v rank 24: P(W) 0.88 v 0.59.

**Proportional-odds checks** (updated 19/12):
- Empirical cumulative logits: home − away difference −1.63 at L|D and −1.46
  at D|W (model: −1.66). By rank band the two cut points move in the same
  direction (band 1–8 to 17–24: 1.95 and 1.02), with 14–16 matches per band.
- Separate binary logits at each cut: away −2.01 and −1.59, rank 0.163 and
  0.088. These slopes are correlated because the same games enter both fits.
- The ordinal and baseline-category multinomial models are non-nested.
  Compare their AIC values (90.87 and 93.11). The ordinal fit provides a
  simpler description. Neither this comparison nor the two binary fits
  establishes that the assumption holds.

**Fit and influence:**
- Observed v fitted L/D/W counts in 6 venue × rank-band groups: X² = 4.65 on
  about 8 df, p = 0.79 (small expected counts, so rough).
- Links: logit 90.87, probit 90.42, cloglog 92.10, loglog 89.44 (AIC). Not
  distinguishable; logit kept for ORs.
- Leave-one-out: away OR stays in 0.15–0.21, rank OR in 1.11–1.15. Most
  influential is match 15 (home 0–1 v rank 11). The 8–0 has almost no
  influence (away OR 0.197 without it), because an ordinal model counts it as
  one win. Contrast with the goals model (05e, Cook's 0.64).

**Comparison across Q3 analyses** (`result_away_or_comparison.csv`).
The away odds ratios are 0.190 (ordinal), 0.205 (binary win) and 0.273
(matched win). The last estimate uses only 14 discordant opponents.
The exact 95% interval spans 0.049–1.032. The profile intervals in the
first two rows use all 46 fixtures and a linear rank effect.

**Decision:** `09a` is the main model for Q3 in the report (Figure 3:
`result_ordinal_fitted_probs.png`; Table 3: `result_away_or_comparison.csv`).
Report as associations, not causes.

### 26/11/2026 — Goals scored: GLMM with a random opponent effect (Zack, `11b`)

**Why.** Each opponent is played twice, so the two matches may be correlated
beyond opponent_rank. Model: `glmer(goals_scored ~ home_away + opponent_rank
+ (1 | opponent), family = poisson, nAGQ = 25)`. AGQ rather than Laplace
because there are only 2 observations per opponent.

**Likelihood scale.** The earlier run gave a raw AGQ log likelihood
of −24.3. On 19/12 with `lme4` 2.1-0 it was −63.145. To keep the comparison
independent of reporting conventions, integrate the Poisson probabilities
over each random effect on the GLM scale. The resulting log likelihood
was −63.145 in both checks. Laplace gives a similar test statistic (1.21).

**Results** (`goals_glmm_random_effect_test.csv`, `goals_glmm_rate_ratios.csv`):
- Opponent variance 0.108 (SD 0.33). LRT v GLM 1.14 on 1 df; variance on the
  boundary, so p halved: **p = 0.14**. No evidence the random effect is
  needed.
- Away RR 0.500 (0.287–0.844), identical in the GLM (06b), the GLMM, and
  Liri's fixed-opponent paired model (09d). Expected: each opponent has one
  home and one away match, so venue is balanced within opponent.
- Rank RR 1.052 (1.006–1.099) in the GLMM v 1.056 (1.017–1.098) in the GLM.
- Without the 8–0 the variance is estimated as 0 (singular fit) and the GLMM
  equals the GLM (away 0.586, rank 1.034). The non-zero variance comes from
  the rank-24 pair (8–0 and 3–1, 11 goals v 4.5 expected); its predicted
  effect is u = 1.08, next largest about ±0.5.
- Pearson dispersion 0.70; no |residual| > 2 (`goals_glmm_diagnostics.png`).

**Decision:** keep the 06b GLM as the main goals-scored model. In the report,
one sentence: allowing for opponent (GLMM or 09d's paired model) leaves the
away RR at 0.50. **Alternative considered:** a GLMM for goals conceded, not
done here because goals conceded (06a) is Liha's and not yet modelled.

### 26/11/2026 — Week 9–11 workspace check (Zack)
- All 27 numbered scripts (incl. new `09a`, `11b`) run from a fresh session
  with `source("run_all.R")` (R 4.3.3; `lme4` installed). Regenerated
  outputs from others' scripts not committed.
- Re-running reproduces the committed outputs to rounding, except:
  - **`05c` (Vish):** committed `win_influence_comparison.csv` still has the
    old Wald CIs and no 8–0 column. Vish's current code (22/11) produces
    profile CIs plus a "No_Match8" column (e.g. away 0.205, 0.050–0.723).
    **Vish to re-run 05c and commit the output.**
  - **`05d_grouped_diagnostics` (Liri):** Grantwick was 3.15 on the re-run
    and 3.54 in the committed column. The separate Pearson column was 3.46
    in both. [Resolved on 19/12](#grouped-residuals).
- Still open: `06a`, `09b` (Liha; no commits since 26/10), `11a` (Liri),
  Yousuf's review of the [Zack] section in `04a` and week 4 row date, Liha's
  week 4 row date, Vish's 09c who-did-what row and decision note.

## Week 12 and report preparation

<a id="three-questions"></a>
### 07/12/2026 — The three report questions (group)

*Recorded by Zack on 28/12/2026.*

**Decision.** All five of us agreed the three questions on Monday 7 December:

1. **Injury risk.** Which player characteristics are associated with injury
   risk, and does risk vary between clubs beyond them?
2. **Ashford's goals.** Is the home advantage about scoring more, conceding
   less, or both, and how does it depend on opponent strength?
3. **Ashford's results.** How do venue and opponent strength shift the
   chances of winning, drawing and losing?

**Why.** We had sufficient data and content to answer each of these.

**Alternatives considered.** We turned down the other questions because there
was not enough to say about them. The other candidates, with the points noted
in our list of options (30/11), were:

- **Minutes played** (`02`, `05d_minutes`): mainly a position story, and it
  would need a censored model to be done properly. `10b` was therefore not
  needed for the report.
- **Injury risk by playing position** (`08a`): quick to answer, but probably
  too simple to stand alone. It could sit inside question 1.
- **Home v away against the same opponent** (`09c`, `09d`): could be a check
  inside question 2 or 3, which is how the report uses it.

<a id="working-v3"></a>
### 18/12/2026 — Working V3 on Overleaf

Liri requested a separate draft so the group could compare it with Vish’s
Working V2. Codex prepared V3 from the group’s analyses. These are draft
choices for review, pending agreement by the group.

- **Injury risk.** The larger observed load gap among players with previous
  injuries prompted an interaction check. V3 keeps the additive logit model.
  There was little evidence for age squared (p = 0.400), load × injury
  history (p = 0.119) or load × position (p = 0.906). For the last test,
  both models include position, so only the interaction is tested. These
  checks build on Vish’s additions to V2. At age 25 and load 3, fitted
  risk rises from 10.0% to 23.6% for zero versus two previous injuries.
  Figure S1 uses the same ten risk groups as the text. The lowest had
  8 injuries among 62 players against 3.23 expected.
- **Goals.** Table 4 distinguishes dropping the 8–0 alone from dropping
  both fixtures against that opponent. The second check retains complete
  pairs. Its away/home scoring ratio was 0.531 (exact 95% interval
  0.277–0.986). Both analyses condition on pair totals. V3 uses
  exact binomial limits while `09d` uses profile likelihood (0.289–0.944).
- **Results.** The cumulative and multinomial logit models are non-nested,
  so V3 compares AIC and examines the two cumulative splits. For grouped
  fit, 16 of 18 expected counts were below five. Refitting 999 simulated
  seasons gave an upper-tail proportion of 0.862. The paired sign test
  counts one home draw against an away loss that the win-only test omits.
  This explains the difference between p = 0.035 and p = 0.057.
- **Reproduction.** The single R appendix loads `survival` before calling
  `clogit`. From the project root, save the code from page 6 onwards as
  `analysis.R` and run `Rscript --vanilla analysis.R` with the two original
  CSVs in `data/`. The figure and table files are generated by that script.

<a id="grouped-residuals"></a>
### 19/12/2026 — Grouped residuals and reproducibility checks

Liri requested follow-up on the 26/11 discrepancy. Codex verified that
`rstandard.glm` defaults to Pearson in R 4.6.1. In both original CSVs, the column labelled standardised deviance
contained standardised Pearson residuals.
For Grantwick FC (12 injuries in 27 players), the three values are:

| Output column | Definition | Value |
|---|---|---:|
| `std_deviance_residual` | Deviance residual divided by √(1 − leverage) | 3.151 |
| `std_pearson_residual` | Pearson residual divided by √(1 − leverage) | 3.540 |
| `pearson_residual` | Unstandardised Pearson residual | 3.462 |

The grouped `05d` script now sets both types explicitly for teams and
position × load cells. Use standardised deviance for plots and flags,
consistent with V3’s grouped calculation. Grantwick remains the only team
outside ±2. No position × load cell exceeds that threshold. Keep all groups.
This check uses the common team rate, separate from V3’s player risk bins.

**Automated checks run locally by Codex (R 4.6.1).** In a clean copy of
`0922187` with this fix, `source("run_all.R")` returned OK for all 27 scripts.
Package build warnings (R 4.6.2) and a singular fit message in `11b` were
observed. The two residual types were independently recalculated for all
24 teams and 20 cells. A separate run of the code extracted from the V3
PDF with the repository CSVs reproduced all 126 result entries and all
five plots. The checks cover the grouped correction and V3, with no
changes to other members’ scripts or outputs.

<a id="injury-team-glmm"></a>
### 19/12/2026 — Week 11 injury model with a random club intercept (11a)

**Decision.** Keep the `04b` logistic model for Q1. Adding a random club
intercept left the estimated odds ratios unchanged to three decimal places
and raised AIC from 547.27 to 549.27. The simpler model describes the
association with each player characteristic just as well in these data.

| Increase, holding the other predictors fixed | GLM odds ratio (95% CI) | GLMM odds ratio (95% CI) |
|---|---:|---:|
| One year of age | 1.111 (1.050–1.177) | 1.111 (1.050–1.177) |
| One training-load level | 1.377 (1.111–1.714) | 1.377 (1.111–1.714) |
| One previous injury | 1.667 (1.396–1.997) | 1.667 (1.396–1.997) |

Both models use all 620 players and profile-likelihood intervals. The GLMM
compares players within a club. It allows teammates to share an unobserved
shift in log odds, using one variance parameter across 24 clubs. This
complements the 23 club indicators tested in `04d` (p = 0.588).

**Variance check.** With the Laplace fit (`nAGQ = 1`, as in V3), the two
log-likelihoods were both −269.635. The optimiser converged at zero club
variance, which explains the singular-fit message. Variance cannot be
negative. The usual boundary approximation puts half the null probability
at zero and half on a chi-squared distribution with one degree of freedom.
For a positive statistic we halve the usual upper-tail probability. Here the
statistic is zero to numerical precision, so the tail including zero gives
p = 1. The approximate 95% profile interval for the **club standard
deviation** is 0 to 0.456 on the log-odds scale. Some club variation remains
plausible.

**Grantwick FC.** Of 27 players, 12 were injured. Summing the fitted player
risks gives 6.24 expected injuries, the largest observed excess in the
[club comparison](../outputs/injury_glmm_team_fit.png). The earlier
[3.15 residual](#grouped-residuals) compares Grantwick with a single
league-wide rate. The new comparison adjusts for player characteristics.
One large gap can occur even when the model finds little evidence of
clustering across the league. At the zero variance estimate, every club's
predicted intercept shift is zero, including Grantwick's (odds multiplier
1.00). Retain all clubs.

**Reproducibility.** From the project root with `lme4` installed, run
`source("code/11a_injury_team_glmm.R")`. Codex tested the standalone script
with an empty outputs folder and ran `source("run_all.R")` separately in a
fresh R 4.6.1 session. All 28 scripts passed. The three CSVs and plot were
identical across runs. A separate nine-point quadrature fit gave the same
zero variance and odds ratios to three decimal places. The variance and
boundary test agree with Working V3.

<a id="dec19-review"></a>
### 19/12/2026 — Reproducibility review across the weekly analyses

Liri requested a cross-check against the draft and raw data. Codex made
and tested these corrections. The earlier entries record the original
analyses and the state of the files on their respective dates.

- `02` clarifies the zero-covariate intercept. Removing capped players in
  `05d_minutes` **widens** each position interval. The sample composition
  changes, especially for keepers. The ceiling alone cannot establish censoring.
- `04c` now tests just the interaction. The earlier 6 df result included
  position main effects. The additive injury model is unchanged.
- `05a`, `05e` and `06e` specify standardised deviance residuals explicitly.
  All three tables now reproduce the saved values on R 4.6.1. In `05b` all
  78 age-band cells have at least one small expected count. Use caution.
- `05c` now exports the two profile-interval sensitivity comparisons.
  Match 27 has Cook’s distance 0.0965. Rank p-values were 0.0586 overall,
  0.0290 without match 27 and 0.0806 without match 8. Retain all fixtures.
- `09c` distinguishes exact conditional likelihood from exact inference.
  The matched win odds are 3/11. Wald limits are 0.076–0.978, but the exact
  two-sided binomial p-value is 0.0574. Prefer the exact comparison given
  the small number of discordant pairs.
- `09a` and `11b` now calculate comparison estimates from the supplied
  fixtures. No pre-existing output tables are required. All 28 numbered
  scripts ran in a fresh session without an outputs folder and separately
  with empty output folders. An isolated deliberate failure confirmed that
  the runner continues through the remaining scripts and returns an error.

<a id="goals-conceded"></a>
### 28/12/2026 — Goals conceded: model used in the report

*Written up by Zack (with Claude) from the report script. The model is part
of the group's Overleaf draft. The earliest copy on record is the group draft
of 15/12 (see who-did-what). There is no separate `06a` script.*

**Model.** `goals_conceded ~ home_away + opponent_rank`, Poisson with log
link, the same form as goals scored (`06b`).

- **Selection.** No evidence of a venue × rank interaction (p = 0.715). Rank
  (p = 0.027) is kept. Venue is borderline (p = 0.050) and is also
  kept. Log rank has a slightly lower AIC (100.79 v
  101.85) and leaves the venue estimate unchanged. Linear rank is used.
- **Results (95% CI).** Away v home rate ratio 1.923 (1.001–3.875): at the
  same opponent rank, Ashford conceded nearly twice as often away. Each place
  lower in the table: 0.949 (0.905–0.994), about 5% fewer conceded.
- **Paired check.** Within the same opponents the ratio is again 1.923, but
  the interval includes 1 (0.947–4.093). The evidence on conceding is weaker
  than the evidence on scoring.
- **Fit.** Pearson dispersion 0.57: conceded goals vary less than a Poisson
  model assumes, so its intervals are probably wider than necessary. Largest
  Cook's distance 0.06.

<a id="working-v5"></a>
### 28/12/2026 — Working V5: changes from V4

Zack requested V5 after having V4 marked against the brief. Claude made the
edits. The models, figures and all V4 values are unchanged, and the narrative
is still 4 pages. **V5 is a draft for the group to review.**

- **Figures S1 and S2 stay in the appendix.** Removing them was considered,
  to avoid a possible fifth page. The QM+ guidance allows one or two
  supplementary diagnostic plots outside the page limit, provided the main
  text describes and interprets them. V5 adds a sentence on each: the other
  nine risk groups are within 1.35 standard deviations (S1), and no match
  other than the 8–0 has a Cook's distance above 0.08 (S2).
- **Executive summary.** Now gives 95% intervals. The home advantage is 1.39
  goals per game in goal difference (0.70 to 2.13): 0.87 more scored (0.30 to
  1.48) and 0.52 fewer conceded (0.13 to 0.91).
- **Method for those intervals.** Percentile bootstrap, 49,999 resamples of
  whole opponents, so that each home and away pair stays together. The
  report does not claim that either scoring or conceding contributed more.
- **Choice of questions.** The introduction now says why the three questions
  were chosen. Claude's first wording gave reasons that the group had not
  recorded, so Zack asked for it to match the project's records. It now
  gives the reason [agreed on 7 December](#three-questions): sufficient data
  and content, with other candidates turned down for lack of enough to say.
- **Conclusions.** Now restate the main findings with numbers and list the
  limitations.
- **Code.** The report script gained about 20 lines that calculate the new
  values.

<a id="working-v7"></a>
### 28/12/2026 — Working V7: age × training load added to the injury model

V6 followed V5 (script by Liri with Codex, branch `report-v6`). The group then
suggested improvements to V6. Zack requested one combined plan and a V7 that
carries it out. Claude checked the suggested statistics against the data and
made the changes. **V7 is a draft for the group to re-mark.** All values
below are from the V7 script.

**Q1 model.** `injured ~ age * training_load + prev_injuries`. This replaces
the additive `04b` model in the report. The weekly scripts and the earlier
entries still describe the additive model.

- **Why.** The group's improvement lists pointed out that V6 had not tested the
  age × training load interaction. It improves the fit: p < 0.001, and AIC
  falls from 547.3 to 535.3. It was found while checking the first model,
  not planned in advance, and the report says so.
- **Robustness.** It holds without load-1 players, without players aged 18
  or under, and without Grantwick.
- **What changes.** Load no longer has one odds ratio for everyone. Per extra
  load level it is 0.71 (0.47–1.07) at age 20, 1.24 (0.99–1.56) at 25 and
  2.17 (1.54–3.05) at 30. Each previous injury is 1.69 (1.41–2.03).
- **Alternative considered.** Adding load × previous injuries as well was
  borderline (p = 0.061), so it was left out.
- **Fit.** The simulation check still shows a mismatch with 10 risk groups
  (p = 0.015), but not with 5 or 20 (p = 0.737 and 0.155). Risks for the
  lowest-risk players are probably too low. The report keeps that warning.
- **Ashford.** 4 injuries among 25 players, against 4.05 expected.

**Q2 and Q3.** Both are kept, and each has its own job. Q2 asks whether home
advantage was seen in scoring, conceding or both. Q3 asks whether it changed
results. The report says that they use the same 46 matches. As a cross-check,
the Q2 goal models imply a 62% home and 27% away chance of winning against
the 12th-ranked side, against 64% and 26% from the Q3 model.

**Proportional odds.** Likelihood-ratio test against a model with separate
venue and rank effects at each cut-off: 2.59 on 2 df, p = 0.274. This is a
nested comparison, unlike the earlier one with the multinomial model. With few
draws it has little power.

**9,999 simulations.** The count stays in the text. Leaving it only in the
code was considered. The p-value is (1 + count) / (9,999 + 1), so 9,999 runs
give a round denominator of 10,000.

<a id="working-v8"></a>
### 28/12/2026 — Working V8: corrections, question justification and exploration

V7 was marked against the brief with Claude. Zack then asked for V8, and
Claude made the changes. **V8 is a draft for the group to check.** All values
are from the V8 `analysis.R`.

**Base.** V8 is built on V7, not V6. V6 leaves out the age × training load
interaction (p = 0.0002, AIC 547.3 to 535.3). Three things V6 did better were
brought back: the linear v log rank comparison, the dispersion for both goal
models, and why the 12–3 and 11–3 paired splits differ.

**Error corrected.** V7 said no single player moved any odds ratio by over
2.1%. Its code only left out the player with the largest Cook's distance. V8
refits the model without each of the 620 players in turn. The largest change is
6.2% (load at age 20, player in row 238). At age 30 it is 5.1%. The interval
for load at age 25 (0.99–1.56) is borderline and excludes 1 in 19 of the 620
refits. No other interval changes whether it includes 1. The result was
confirmed with a separate calculation outside R.

**Question justification.** The report now argues that each question is useful
to the club, supported by the data, and not settled by simple averages. This is
the case for the questions as presented in the report. It is not a record of
the discussion on 7 December, which is [logged separately](#three-questions).

**Exploration.** New Figure 1 (injury rates by age, load and history; goal
counts by venue), a comparison of injured and uninjured players on every
measured characteristic, and points by opponent rank band in Table 1.

**Injury model.**
- Same model as V7: `injured ~ age * training_load + prev_injuries`.
- All 15 two-way interactions were tested. Only age × load survives a
  Bonferroni correction (corrected p = 0.004). Position × age (p = 0.011) and
  age × BMI (p = 0.020) do not.
- Load × previous injuries was left out again (LRT p = 0.061) but is now
  reported as a sensitivity check. It lowers AIC to 533.8 and removes the
  mismatch with 10 risk groups (p = 0.015 to 0.58). Risk at age 30 and load 5
  stays at 55%.
- The example player is now 30, not 32. Nobody aged 32 trained at load 5.

**Goals conceded.** The V7 fit check (p = 0.976) only looked for too much
variation. Conceding varies less than Poisson assumes: 0.4% of simulated
datasets had a dispersion as low as 0.57.

**Results.** The paired tests differ by one opponent (home draw, away loss),
not because too few pairs were informative. Causal wording was removed.

**Appendix.** Figure S2 now shows Cook's distance only, as the text never used
the leverage panel.

**Carried over from V7.** The 9,999-simulation count is still in the text. The
load odds ratio at age 30 is still 2.17, with an interval of 1.56–3.08 in V8
against 1.54–3.05 in V7.
