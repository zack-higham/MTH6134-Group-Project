# Reproduce every result and figure in the Ashford United report.
# Run from the folder that holds data/ with: Rscript --vanilla analysis.R
# Required packages: lme4, MASS, nnet and survival. Takes 2-3 minutes.
required_files <- file.path("data", c("league_players.csv",
  "ashford_matches.csv"))
if (!all(file.exists(required_files))) {
  stop("Run from the project root with the two CSVs in data/.")
}
for (pkg in c("lme4", "MASS", "nnet", "survival")) {
  if (!requireNamespace(pkg, quietly = TRUE)) stop("Install the R package ",
    pkg)
}
# clogit evaluates a coxph call, so attach survival in a fresh session.
library(survival)

# ---- Data ----------------------------------------------------------------
players <- read.csv("data/league_players.csv")
matches <- read.csv("data/ashford_matches.csv")
players$team <- factor(players$team)
players$position <- factor(players$position, levels = c("GK", "DEF", "MID",
  "FWD"))
players$minutes_k <- players$minutes_played / 1000
# Centre age at 25 and load at 3, so main effects describe a 25-year-old at
# load 3 once the two interact.
players$age_c <- players$age - 25
players$load_c <- players$training_load - 3
venues <- c("Home", "Away")
matches$home_away <- factor(matches$home_away, levels = venues)
matches$opponent <- factor(matches$opponent_rank)
matches$rank_band <- cut(matches$opponent_rank, breaks = c(0, 8, 16, 24))
matches$result <- ordered(sign(matches$goals_scored - matches$goals_conceded),
  levels = c(-1, 0, 1), labels = c("Loss", "Draw", "Win"))
matches$points <- c(0, 1, 3)[as.integer(matches$result)]
stopifnot(nrow(players) == 620, nlevels(players$team) == 24,
  nrow(matches) == 46, !anyNA(players), !anyNA(matches),
  all(table(matches$opponent, matches$home_away) == 1))
omit8 <- with(matches, home_away == "Home" & goals_scored == 8 &
  goals_conceded == 0)
stopifnot(sum(omit8) == 1)
no8 <- matches[!omit8, ]
no8pair <- matches[matches$opponent_rank != matches$opponent_rank[omit8], ]

# ---- Helper functions ----------------------------------------------------
fmt <- function(x, digits = 3) formatC(as.numeric(x), format = "f",
  digits = digits)
pct <- function(x, digits = 1) paste0(fmt(100 * x, digits), "\\%")
pval <- function(p) if (p < .001) "$<0.001$" else fmt(p)
probs95 <- c(.025, .975)
z <- qnorm(.975)
# Ratio and 95% profile-likelihood interval for one model term.
rr <- function(model, term) {
  ci <- suppressMessages(confint(model, parm = term))
  c(exp(unname(coef(model)[term])), exp(unname(ci)))
}
# Ratios use two decimals, or three where two would show a limit as 1.00.
fmt_ratio <- function(x) vapply(x, function(r)
  if (round(r, 2) == 1 && abs(r - 1) > 5e-4) fmt(r, 3) else fmt(r, 2),
  character(1))
ratio_text <- function(x) paste0(fmt_ratio(x[1]), " (", fmt_ratio(x[2]), "--",
  fmt_ratio(x[3]), ")")
# Likelihood-ratio test of two nested models.
lrt <- function(small, large) {
  ll <- logLik(large)
  ll0 <- logLik(small)
  d <- 2 * as.numeric(ll - ll0)
  df <- attr(ll, "df") - attr(ll0, "df")
  c(stat = d, df = df, p = pchisq(d, df, lower.tail = FALSE))
}

# ---- Exploration: players ------------------------------------------------
# Means of each measured characteristic for uninjured and injured players.
measures <- c("age", "training_load", "prev_injuries", "minutes_played", "bmi")
group_means <- sapply(players[measures], function(x) tapply(x,
  players$injured, mean))
print(round(group_means, 2))
position_profile <- aggregate(players[c("injured", measures)],
  players["position"], mean)
print(position_profile)
# Goalkeepers have the highest injury rate, load and injury history.
stopifnot(all(sapply(position_profile[c("injured", "training_load",
  "prev_injuries")], which.max) == 1))
# The numeric characteristics overlap very little.
numeric_cor <- cor(players[measures])
print(round(numeric_cor, 2))
# Injury rates with exact 95% intervals, by age and load, and by history.
age_group <- cut(players$age, c(-Inf, 22, 26, 30, Inf), labels = c("17-22",
  "23-26", "27-30", "31-36"))
high_load <- players$training_load >= 4
rate_ci <- function(y) {
  test <- binom.test(sum(y), length(y))
  c(cases = sum(y), n = length(y), rate = mean(y), low = test$conf.int[1],
    high = test$conf.int[2])
}
rates_age <- lapply(c(FALSE, TRUE), function(h) sapply(split(
  players$injured[high_load == h], age_group[high_load == h]), rate_ci))
rates_history <- sapply(split(players$injured, players$prev_injuries),
  rate_ci)
print(rates_age)
print(rates_history)
# Why minutes played makes a weaker question: little of it is explained.
minutes_position <- summary(lm(minutes_played ~ position,
  players))$r.squared
minutes_all <- summary(lm(minutes_played ~ position + age + training_load +
  prev_injuries + bmi, players))$r.squared

# ---- Exploration: matches ------------------------------------------------
goal_totals <- aggregate(cbind(goals_scored, goals_conceded) ~ home_away,
  matches, sum)
points <- tapply(matches$points, matches$home_away, sum)
points_band <- tapply(matches$points, list(matches$home_away,
  matches$rank_band), sum)
print(points_band)
# One row of the table of goals and results by opponent rank band.
band_summary <- function(venue, band) {
  d <- matches[matches$home_away == venue & as.integer(
    matches$rank_band) == band, ]
  paste0(fmt(mean(d$goals_scored), 2), " / ", fmt(mean(d$goals_conceded), 2),
    " & ", paste(rev(as.integer(table(d$result))), collapse = "/"), " & ",
    sum(d$points))
}
band_row <- function(band) paste(sum(as.integer(matches$rank_band) == band) /
  2, band_summary("Home", band), band_summary("Away", band), sep = " & ")

# ---- Question 1: injury model selection ----------------------------------
# Backward likelihood-ratio selection from all six characteristics.
injury_full <- glm(injured ~ position + age_c + minutes_k + load_c +
  prev_injuries + bmi, family = binomial, data = players)
injury_add <- injury_full
dropped <- data.frame(term = character(), stat = numeric(), df = numeric(),
  p = numeric())
repeat {
  tests <- drop1(injury_add, test = "Chisq")[-1, , drop = FALSE]
  k <- which.max(tests[["Pr(>Chi)"]])
  if (tests[["Pr(>Chi)"]][k] <= .05) break
  dropped[nrow(dropped) + 1L, ] <- list(rownames(tests)[k],
    tests[["LRT"]][k], tests[["Df"]][k], tests[["Pr(>Chi)"]][k])
  injury_add <- update(injury_add, paste(". ~ . -", rownames(tests)[k]))
}
aic_choice <- step(injury_full, direction = "backward", trace = 0)
stopifnot(setequal(attr(terms(injury_add), "term.labels"),
    attr(terms(aic_choice), "term.labels")),
  identical(dropped$term, c("minutes_k", "bmi", "position")))

# Test all 15 two-way interactions, with a Bonferroni correction.
pair_tests <- add1(injury_full, ~ .^2, test = "Chisq")[-1, ]
pair_p <- setNames(pair_tests[["Pr(>Chi)"]], rownames(pair_tests))
pair_adjusted <- p.adjust(pair_p, "bonferroni")
print(cbind(p = sort(pair_p), bonferroni = sort(pair_adjusted)))
stopifnot(length(pair_p) == 15,
  identical(names(which(pair_adjusted < .05)), "age_c:load_c"))
injury <- update(injury_add, . ~ . + age_c:load_c)

# With the interaction included, test the dropped terms and other forms.
extra_tests <- add1(injury, ~ . + position + minutes_k + bmi + I(age_c^2) +
  factor(training_load) + factor(prev_injuries) + age_c:prev_injuries,
  test = "Chisq")[-1, ]
print(extra_tests)
stopifnot(all(extra_tests[["Pr(>Chi)"]] > .15))
# The interaction does not rest on the 20 players at load 1, the youngest
# players or the club with the most injuries.
club_cases <- tapply(players$injured, players$team, sum)
keep_sets <- list(players$training_load > 1, players$age > 18,
  players$team != names(which.max(club_cases)))
robust_p <- vapply(keep_sets, function(keep) {
  d <- players[keep, ]
  lrt(update(injury_add, data = d), update(injury, data = d))[["p"]]
}, numeric(1))
print(robust_p)

# ---- Question 1: estimates -----------------------------------------------
# Odds ratios with profile intervals. Recentring age moves the load effect.
load_or_at <- function(at) {
  d <- transform(players, age_c = age - at)
  rr(update(injury, data = d), "load_c")
}
load_or <- lapply(c(20, 25, 30), load_or_at)
history_or <- rr(injury, "prev_injuries")
age_or <- rr(injury, "age_c")
# Estimated risk for a player with one previous injury.
risk_at <- function(model, age, load) {
  p <- predict(model, data.frame(age_c = age - 25, load_c = load - 3,
    prev_injuries = 1), type = "link", se.fit = TRUE)
  plogis(p$fit + c(0, -z, z) * p$se.fit)
}
risk_text <- function(r) paste0(pct(r[1], 0), " (", pct(r[2], 0), "--",
  pct(r[3], 0), ")")
older_heavy <- sum(players$age >= 30 & players$training_load == 5)

# ---- Question 1: checks --------------------------------------------------
# Influence: refit without each of the 620 players in turn, and record every
# odds ratio in the injury table and its approximate 95% interval.
contrasts_or <- rbind(history = c(0, 0, 0, 1, 0),
  load_age20 = c(0, 0, 1, 0, -5), load_age25 = c(0, 0, 1, 0, 0),
  load_age30 = c(0, 0, 1, 0, 5), age_load3 = c(0, 1, 0, 0, 0))
colnames(contrasts_or) <- names(coef(injury))
or_table <- function(model) {
  est <- drop(contrasts_or %*% coef(model))
  se <- sqrt(diag(contrasts_or %*% vcov(model) %*% t(contrasts_or)))
  exp(cbind(ratio = est, low = est - z * se, high = est + z * se))
}
all_or <- or_table(injury)
leave_one_out <- vapply(seq_len(nrow(players)), function(i)
  or_table(update(injury, data = players[-i, ])), all_or)
stopifnot(dim(leave_one_out)[3] == nrow(players))
ratio_shift <- abs(leave_one_out[, "ratio", ] / all_or[, "ratio"] - 1)
max_shift <- apply(ratio_shift, 1, max)
print(cbind(largest_shift = max_shift, player = apply(ratio_shift, 1,
  which.max)))
# Does any single removal move an interval across 1?
excludes_one <- function(low, high) low > 1 | high < 1
switches <- rowSums(excludes_one(leave_one_out[, "low", ],
  leave_one_out[, "high", ]) != excludes_one(all_or[, "low"],
  all_or[, "high"]))
print(switches)
stopifnot(all(switches[names(switches) != "load_age25"] == 0))

# Calibration: observed and predicted injuries in groups of similar risk.
risk_groups <- function(y, p, k) {
  r <- rank(p, ties.method = "first")
  bin <- (r - 1L) %/% (length(r) / k)
  cbind(n = rowsum(rep(1, length(y)), bin)[, 1], observed = rowsum(y,
    bin)[, 1], expected = rowsum(p, bin)[, 1], z = (rowsum(y - p, bin) /
    sqrt(rowsum(p * (1 - p), bin)))[, 1])
}
gap_stat <- function(y, p) vapply(c(5, 10, 20), function(k)
  sum(risk_groups(y, p, k)[, "z"]^2), numeric(1))
# Compare the gaps with 9,999 datasets simulated from the fitted model.
calibration_p <- function(model) {
  risk <- fitted(model)
  x <- model.matrix(model)
  target <- gap_stat(players$injured, risk)
  set.seed(20261219)
  sims <- replicate(9999L, {
    y <- rbinom(length(risk), 1, risk)
    gap_stat(y, glm.fit(x, y, family = binomial())$fitted.values)
  })
  (1 + rowSums(sims >= target)) / (1 + ncol(sims))
}
deciles <- risk_groups(players$injured, fitted(injury), 10)
print(deciles)
cal_p <- calibration_p(injury)
# Sensitivity: add the borderline load-by-history interaction.
injury_alt <- update(injury, . ~ . + load_c:prev_injuries)
load_history_test <- lrt(injury, injury_alt)
cal_alt <- calibration_p(injury_alt)
stopifnot(all(cal_alt > .5))
print(rbind(main = cal_p, with_load_history = cal_alt))
history_at_load <- function(load) {
  d <- transform(players, load_c = training_load - load)
  rr(update(injury_alt, data = d), "prev_injuries")
}

# Clubs: fixed effects, then a random intercept with a profiled interval.
club_fixed <- lrt(injury, update(injury, . ~ . + team))
injury_club <- lme4::glmer(injured ~ age_c * load_c + prev_injuries +
  (1 | team), data = players, family = binomial, nAGQ = 1)
club_ci <- suppressMessages(confint(injury_club, method = "profile"))
club_row <- setdiff(rownames(club_ci), names(lme4::fixef(injury_club)))
stopifnot(length(club_row) == 1L, lme4::isSingular(injury_club))
ashford <- players$team == "Ashford United"

# ---- Question 2: Poisson models for goals --------------------------------
goal_models <- function(response) {
  linear <- glm(reformulate(c("home_away", "opponent_rank"), response),
    family = poisson, data = matches)
  linear$call$formula <- formula(linear)
  logged <- update(linear, . ~ . - opponent_rank + log(opponent_rank))
  list(fit = linear, aic = AIC(linear, logged)$AIC,
    logged_venue = rr(logged, "home_awayAway"),
    interaction = lrt(linear, update(linear, . ~ home_away *
      opponent_rank))[["p"]],
    venue_test = lrt(update(linear, . ~ . - home_away), linear),
    rank_test = lrt(update(linear, . ~ . - opponent_rank), linear),

    phi = sum(residuals(linear, type = "pearson")^2) / df.residual(linear),
    cook = cooks.distance(linear),
    venue = rr(linear, "home_awayAway"), rank = rr(linear, "opponent_rank"))
}
scored <- goal_models("goals_scored")
allowed <- goal_models("goals_conceded")
stopifnot(all(round(scored$logged_venue[1] - scored$venue[1], 2) == 0),
  all(round(allowed$logged_venue - allowed$venue, 2) == 0))
# Residuals from the two models within a match, to justify separate models.
resid_cor <- cor(residuals(scored$fit, type = "pearson"),
  residuals(allowed$fit, type = "pearson"))

# Fit: simulate from each model and refit. A high deviance would show lack
# of fit. A low dispersion would show less variation than Poisson assumes.
poisson_check <- function(goal, replicates = 9999L) {
  x <- model.matrix(goal$fit)
  sims <- replicate(replicates, {
    y <- rpois(nrow(x), fitted(goal$fit))
    g <- glm.fit(x, y, family = poisson())
    c(g$deviance, sum((y - g$fitted.values)^2 / g$fitted.values) /
      g$df.residual)
  })
  c(lack_of_fit = (1 + sum(sims[1, ] >= deviance(goal$fit))) /
      (replicates + 1),
    low_variation = (1 + sum(sims[2, ] <= goal$phi)) / (replicates + 1))
}
set.seed(6134)
score_check <- poisson_check(scored)
allow_check <- poisson_check(allowed)
print(rbind(scored = score_check, conceded = allow_check))
# Conceding: estimate the variance scale and use a t interval.
allow_q <- update(allowed$fit, family = quasipoisson(link = "log"))
q_rr <- exp(coef(allow_q)[["home_awayAway"]] + c(0, qt(probs95,
  df.residual(allow_q))) * sqrt(vcov(allow_q)["home_awayAway",
  "home_awayAway"]))

# Influence: leave out the 8-0, its pair, or the top match for conceding.
scores_no8 <- update(scored$fit, data = no8)
no8_rank <- lrt(update(scores_no8, . ~ . - opponent_rank), scores_no8)
allowed_top <- which.max(allowed$cook)
allowed_loo <- update(allowed$fit, data = matches[-allowed_top, ])
# Same-opponent ratios condition on each pair total (exact limits).
paired_rate <- function(d, response) {
  goals <- tapply(d[[response]], d$home_away, sum)
  b <- binom.test(goals["Away"], sum(goals))
  c(goals["Away"] / goals["Home"], b$conf.int / (1 - b$conf.int))
}

# Check how much variation remains among opponents after allowing for rank.
# The random intercept is shared by the two matches with each opponent.
glmm_scored <- lme4::glmer(goals_scored ~ home_away + opponent_rank +
  (1 | opponent), family = poisson, data = matches)
glmm_allowed <- update(glmm_scored, goals_conceded ~ .)
score_glmm_var <- as.numeric(lme4::VarCorr(glmm_scored)$opponent)

allow_glmm_var <- as.numeric(lme4::VarCorr(glmm_allowed)$opponent)
stopifnot(allow_glmm_var < 1e-6)

# Expected goals against the 12th-ranked (mid-table) side.
mid <- data.frame(home_away = factor(venues, levels = venues),
  opponent_rank = 12)
mid_scored <- predict(scored$fit, mid, type = "response")
mid_allowed <- predict(allowed$fit, mid, type = "response")

# Home-minus-away goal gaps. Resample whole opponents, so that the two
# matches against each opponent stay together.
games <- merge(subset(matches, home_away == "Home"), subset(matches,
  home_away == "Away"), by = "opponent_rank", suffixes = c("_h", "_a"))
stopifnot(nrow(games) == 23L, !anyDuplicated(games$opponent_rank))
attack <- with(games, goals_scored_h - goals_scored_a)
defence <- with(games, goals_conceded_a - goals_conceded_h)
gaps <- cbind(net = attack + defence, attack = attack, defence = defence,
  contrast = attack - defence)
set.seed(6134)
gap_boot <- replicate(49999L, colMeans(gaps[sample(nrow(gaps),
  replace = TRUE), ]))
gap_ci <- apply(gap_boot, 1, quantile, probs = probs95)
gap_text <- function(k) paste(fmt(gap_ci[, k], 2), collapse = " to ")
print(gap_ci)

# ---- Question 3: ordered results -----------------------------------------
ordinal <- MASS::polr(result ~ home_away + opponent_rank, matches,
  Hess = TRUE)
ordinal_rank <- lrt(update(ordinal, . ~ . - opponent_rank), ordinal)
ordinal_venue <- lrt(update(ordinal, . ~ . - home_away), ordinal)
ordinal_inter <- lrt(ordinal, update(ordinal, . ~ home_away *
  opponent_rank))
ordinal_log <- update(ordinal, . ~ home_away + log(opponent_rank))
nominal <- nnet::multinom(result ~ home_away + opponent_rank, matches,
  trace = FALSE)

# Compare adjusted slopes at the two thresholds of the ordered outcome.
# Draw or better means avoiding defeat. Win means beating the opponent.
splits <- lapply(c("Draw", "Win"), function(at)
  glm(I(result >= at) ~ home_away + opponent_rank, binomial, matches))
cut_ratios <- function(term) vapply(splits, function(f)
  exp(coef(f)[[term]]), numeric(1))
cut_or <- cut_ratios("home_awayAway")
cut_rank <- cut_ratios("opponent_rank")
# Proportional odds test: likelihood ratio against a cumulative logit model
# with separate venue and rank slopes at each cut-off (2 more parameters).
# (polr and multinom are not nested, so they cannot be compared this way.)
po_x <- cbind(matches$home_away == "Away", matches$opponent_rank)
po_y <- as.integer(matches$result)
po_nll <- function(t) {
  f1 <- plogis(t[1] - po_x %*% t[3:4])
  f2 <- plogis(t[2] - po_x %*% t[5:6])
  pr <- cbind(f1, f2 - f1, 1 - f2)
  if (any(pr <= 0)) return(1e10)
  -sum(log(pr[cbind(seq_along(po_y), po_y)]))
}
po_fit <- optim(c(ordinal$zeta, coef(ordinal), coef(ordinal)), po_nll,
  method = "BFGS", control = list(maxit = 5000, reltol = 1e-12))
stopifnot(po_fit$convergence == 0)
po_lr <- 2 * (-po_fit$value - as.numeric(logLik(ordinal)))
po_p <- pchisq(po_lr, 2, lower.tail = FALSE)

# Fit: Pearson statistic in six venue-by-rank groups. Expected counts are
# small, so compare it with seasons simulated from the model and refitted.
groups <- interaction(matches$home_away, matches$rank_band)
grouped_x2 <- function(model, data) {
  expected <- rowsum(predict(model, type = "probs"), groups)
  observed <- rowsum(model.matrix(~ result - 1, data), groups)
  sum((observed - expected)^2 / expected)
}
ord_probs <- predict(ordinal, type = "probs")
simulate_fit <- function() {
  u <- runif(nrow(matches))
  y <- 1L + (u > ord_probs[, 1]) + (u > rowSums(ord_probs[, 1:2]))
  d <- matches
  d$result <- ordered(levels(matches$result)[y], levels = levels(
    matches$result))
  m <- tryCatch(suppressWarnings(update(ordinal, data = d, Hess = FALSE)),
    error = function(e) NULL)
  if (is.null(m) || m$convergence != 0L) return(NA_real_)
  grouped_x2(m, d)
}
set.seed(2026)
sim_x2 <- replicate(999L, simulate_fit())
sim_x2 <- sim_x2[is.finite(sim_x2)]
stopifnot(length(sim_x2) >= 950L)
ord_gof <- (1 + sum(sim_x2 >= grouped_x2(ordinal, matches))) /
  (1 + length(sim_x2))
top_home <- matches$home_away == "Home" & matches$opponent_rank <= 8
# Influence: refit without each of the 46 matches in turn.
venue_loo <- vapply(seq_len(nrow(matches)), function(i) exp(coef(update(
  ordinal, data = matches[-i, ]))[["home_awayAway"]]), numeric(1))
print(range(venue_loo))

# Chances at rank 12, with intervals from refits to resampled opponents.
nd <- function(venue, rank) data.frame(home_away = factor(venue,
  levels = venues), opponent_rank = rank)
p12 <- predict(ordinal, nd(venues, 12), type = "probs")
opponent_rows <- split(seq_len(nrow(matches)), matches$opponent)
rank_twelve_draw <- function() {
  d <- matches[unlist(sample(opponent_rows, replace = TRUE),
    use.names = FALSE), ]
  failed <- rep(NA_real_, length(p12))
  if (nlevels(droplevels(d$result)) < ncol(p12)) return(failed)
  fit <- tryCatch(suppressWarnings(update(ordinal, data = d, Hess = FALSE)),
    error = function(e) NULL)
  if (is.null(fit) || fit$convergence != 0L) return(failed)
  as.vector(predict(fit, nd(venues, 12), type = "probs"))
}
set.seed(6134)
boot12 <- t(replicate(4999L, rank_twelve_draw()))
colnames(boot12) <- as.vector(outer(venues, colnames(p12), paste0))
usable <- rowSums(is.finite(boot12)) == ncol(boot12)
stopifnot(mean(usable) >= .95)
boot12 <- boot12[usable, ]
ci12 <- apply(boot12, 2, quantile, probs = probs95)
chance_text <- setNames(paste0(pct(as.vector(p12)), " (", pct(ci12[1, ]),
  "--", pct(ci12[2, ]), ")"), paste0(colnames(boot12), "Interval"))
chance_short <- function(k) paste0(pct(as.vector(p12)[k], 0), " (",
  pct(ci12[1, k], 0), "--", pct(ci12[2, k], 0), ")")
win_gap_ci <- quantile(boot12[, "HomeWin"] - boot12[, "AwayWin"], probs95)

# Results implied by the two goal models (independent Poisson counts).
implied_win <- function(k) {
  g <- 0:20
  pr <- outer(dpois(g, mid_scored[k]), dpois(g, mid_allowed[k]))
  sum(pr[lower.tri(pr)])
}

# Same-opponent comparisons: full result (sign test), then wins only.
home_result <- with(matches[matches$home_away == "Home", ],
  setNames(result, opponent_rank))
away_result <- with(matches[matches$home_away == "Away", ],
  setNames(result, opponent_rank))[names(home_result)]
print(table(home_result, away_result))
home_better <- sum(home_result > away_result)
away_better <- sum(home_result < away_result)
paired_result <- binom.test(home_better, home_better + away_better)
home_only <- sum(home_result == "Win" & away_result != "Win")
away_only <- sum(away_result == "Win" & home_result != "Win")
paired_wins <- binom.test(away_only, home_only + away_only)
win_pair <- c(away_only / home_only, paired_wins$conf.int / (1 -
  paired_wins$conf.int))
# Conditional logistic regression gives the same paired odds ratio.
matches$win <- as.integer(matches$result == "Win")
m_clogit <- survival::clogit(win ~ home_away + strata(opponent_rank),
  method = "exact", data = matches)
stopifnot(abs(exp(coef(m_clogit)) - win_pair[1]) < 1e-6,
  home_better - home_only == 1, away_better == away_only,
  sum(home_result == "Draw" & away_result == "Loss") == 1)

# ---- Figures -------------------------------------------------------------
dir.create("figures", showWarnings = FALSE)
palette <- c("#15547A", "#B54725", "#007B68")
ink <- "#203A50"
open_png <- function(name, width, height, panels, mar) {
  png(file.path("figures", name), width = width, height = height,
    units = "in", res = 300, pointsize = 9)
  par(mfrow = c(1, panels), mar = mar, mgp = c(1.5, .4, 0), tcl = -.2,
    bty = "l", las = 1, cex = 1, col.axis = ink, col.lab = ink,
    col.main = ink, cex.main = 1, cex.axis = .92)
}
percent_axis <- function(at) axis(2, at = at, labels = paste0(100 * at, "%"))
band <- function(x, low, high, col) polygon(c(x, rev(x)), c(low, rev(high)),
  border = NA, col = adjustcolor(col, .15))

# Figure 1: the raw data behind the three questions.
open_png("exploration.png", 6.69, 1.7, 4, c(2.5, 2.9, 1.5, .3))
layout(matrix(1:4, 1), widths = c(1.3, 1, 1, 1))
par(cex = 1)
plot(NA, xlim = c(.7, 4.3), ylim = c(0, .8), xlab = "Age", ylab = "",
  xaxt = "n", yaxt = "n", main = "(a) Injured, by age and load")
axis(1, 1:4, labels = FALSE)
mtext(colnames(rates_age[[1]]), 1, line = .4, at = 1:4, cex = .85, col = ink)
percent_axis(c(0, .2, .4, .6, .8))
for (i in 1:2) {
  x <- 1:4 + c(-.09, .09)[i]
  segments(x, rates_age[[i]]["low", ], x, rates_age[[i]]["high", ],
    col = palette[i])
  lines(x, rates_age[[i]]["rate", ], type = "b", col = palette[i],
    pch = c(1, 17)[i], lty = i, lwd = 1.5)
}
legend("topleft", c("Load 1-3", "Load 4-5"), col = palette[1:2],
  pch = c(1, 17), lty = 1:2, bty = "n", cex = .9, inset = c(0, -.04))
plot(NA, xlim = c(-.3, 4.3), ylim = c(0, .8), xlab = "Previous injuries",
  ylab = "", yaxt = "n", main = "(b) By injury history")
percent_axis(c(0, .2, .4, .6, .8))
segments(0:4, rates_history["low", ], 0:4, rates_history["high", ],
  col = palette[3])
lines(0:4, rates_history["rate", ], type = "b", pch = 19, col = palette[3],
  lwd = 1.5)
for (j in 1:2) {
  counts <- table(matches$home_away, factor(matches[[c("goals_scored",
    "goals_conceded")[j]]], levels = 0:8))
  mids <- barplot(counts, beside = TRUE, col = palette[1:2], border = NA,
    ylim = c(0, 12), axisnames = FALSE, xlab = "Goals in a match",
    ylab = "", main = c("(c) Goals scored", "(d) Goals conceded")[j])
  axis(1, colMeans(mids), labels = 0:8, tick = FALSE, line = -.3)
  mtext("Matches", 2, line = 1.7, las = 0, col = ink)
  legend("topright", venues, fill = palette[1:2], border = NA, bty = "n",
    cex = .9)
}
dev.off()

# Figure 2: estimated injury risk, over the ages observed at each load.
open_png("injury.png", 5.2, 1.6, 1, c(2.5, 3.4, .4, .4))
plot(NA, xlim = range(players$age), ylim = c(0, 1), xlab = "Age (years)",
  ylab = "", yaxt = "n")
percent_axis((0:4) / 4)
mtext("Injury risk", 2, line = 2.5, las = 0, col = ink)
for (i in 1:3) {
  load <- c(1, 3, 5)[i]
  seen <- range(players$age[players$training_load == load])
  ages <- seq(seen[1], seen[2], by = .5)
  pr <- predict(injury, data.frame(age_c = ages - 25, load_c = load - 3,
    prev_injuries = 1), type = "link", se.fit = TRUE)
  band(ages, plogis(pr$fit - z * pr$se.fit), plogis(pr$fit + z * pr$se.fit),
    palette[i])
  lines(ages, plogis(pr$fit), col = palette[i], lwd = 2, lty = i)
}
legend("topleft", paste("Training load", c(1, 3, 5)), col = palette,
  lwd = 2, lty = 1:3, bty = "n", inset = c(.01, -.03))
dev.off()

# Figure 3: fitted goals with observed rank-band means.
ranks <- 1:24
open_png("goals.png", 5.7, 1.65, 2, c(2.5, 2.9, 1.5, .4))
for (j in 1:2) {
  fit <- list(scored$fit, allowed$fit)[[j]]
  response <- c("goals_scored", "goals_conceded")[j]
  plot(NA, xlim = range(ranks), ylim = c(0, 5), xlab = "Opponent rank",
    ylab = "Goals per match", main = c("Scored", "Conceded")[j])
  for (i in 1:2) {
    pr <- predict(fit, nd(venues[i], ranks), type = "link", se.fit = TRUE)
    band(ranks, exp(pr$fit - z * pr$se.fit), exp(pr$fit + z * pr$se.fit),
      palette[i])
    lines(ranks, exp(pr$fit), col = palette[i], lwd = 2, lty = i)
    d <- matches[matches$home_away == venues[i], ]
    points(tapply(d$opponent_rank, d$rank_band, mean), tapply(d[[response]],
      d$rank_band, mean), col = palette[i], pch = i, lwd = 1.3)
  }
  legend(c("topleft", "topright")[j], venues, col = palette[1:2], lwd = 2,
    lty = 1:2, pch = 1:2, bty = "n")
}
dev.off()

# Figure 4: fitted result probabilities with observed proportions.
open_png("outcomes.png", 5.7, 1.85, 2, c(2.5, 3.4, 1.5, .4))
par(oma = c(1.2, 0, 0, 0))
for (venue in venues) {
  pr <- predict(ordinal, nd(venue, ranks), type = "probs")
  matplot(ranks, pr, type = "l", lwd = 2, lty = 1:3, col = palette,
    xlab = "Opponent rank", ylab = "", ylim = c(0, 1), yaxt = "n",
    main = venue)
  percent_axis(c(0, .25, .5, .75, 1))
  mtext("Probability", 2, line = 2.5, las = 0, col = ink)
  d <- matches[matches$home_away == venue, ]
  share <- prop.table(table(d$rank_band, d$result), 1)
  for (j in 1:3) points(tapply(d$opponent_rank, d$rank_band, mean),
    share[, j], col = palette[j], pch = j, lwd = 1.3)
}
par(xpd = NA)
legend(grconvertX(.5, "ndc", "user"), grconvertY(-.035, "ndc", "user"),
  colnames(pr), col = palette, lty = 1:3, lwd = 2, pch = 1:3, bty = "n",
  horiz = TRUE, xjust = .5, yjust = 0, text.width = 3.5, x.intersp = .6)
dev.off()

# Figure S1: standardised gaps in ten groups of similar injury risk.
open_png("supp_injury_binned.png", 5.2, 2, 1, c(2.5, 2.9, .4, .4))
plot(1:10, deciles[, "z"], type = "h", lwd = 2, col = palette[1],
  xlab = "Group of fitted risk (lowest to highest)", ylab = "",
  xaxt = "n", ylim = c(-2.5, 3.2))
mtext("Standardised gap", 2, line = 1.7, las = 0, col = ink)
axis(1, 1:10)
abline(h = c(-2, 0, 2), col = "grey55", lty = c(2, 1, 2))
points(1:10, deciles[, "z"], pch = 19, col = palette[1])
text(1.1, deciles[1, "z"], paste(deciles[1, "observed"], "observed,",
  fmt(deciles[1, "expected"], 1), "predicted"), pos = 4, col = palette[1])
dev.off()

# Figure S2: residual checks for both goal models, and influence on scoring.
# Randomised quantile residuals (Dunn and Smyth) are exactly normal if a
# Poisson model is right, so a normal Q-Q plot can judge them even for
# small counts. They use their own seed, restored afterwards.
quantile_resid <- function(fit) {
  y <- fit$y
  mu <- fitted(fit)
  qnorm(runif(length(y), ppois(y - 1, mu), ppois(y, mu)))
}
saved_seed <- .Random.seed
set.seed(46)
qres <- list(scored = quantile_resid(scored$fit),
  allowed = quantile_resid(allowed$fit))
assign(".Random.seed", saved_seed, envir = globalenv())
qres_sw <- sapply(qres, function(r) shapiro.test(r)$p.value)
print(qres_sw)
open_png("supp_goals_influence.png", 6.69, 2, 3, c(2.5, 2.9, 1.5, .4))
plot(fitted(scored$fit), residuals(scored$fit), pch = 1, col = palette[1],
  xlim = range(fitted(scored$fit), fitted(allowed$fit)), ylim = c(-2.5, 4),
  xlab = "Fitted goals per match", ylab = "", main = "(a) Residuals")
points(fitted(allowed$fit), residuals(allowed$fit), pch = 2,
  col = palette[2])
abline(h = 0, col = "grey55")
mtext("Deviance residual", 2, line = 1.9, las = 0, col = ink)
legend("topleft", c("Scored", "Conceded"), pch = 1:2, col = palette[1:2],
  bty = "n")
qq <- lapply(qres, qqnorm, plot.it = FALSE)
plot(qq$scored, pch = 1, col = palette[1], xlim = c(-2.5, 2.5),
  ylim = c(-3, 3), xlab = "Normal quantile", ylab = "",
  main = "(b) Normal Q-Q")
points(qq$allowed, pch = 2, col = palette[2])
abline(0, 1, col = "grey55")
mtext("Quantile residual", 2, line = 1.9, las = 0, col = ink)
plot(scored$cook, type = "h", lwd = 2, col = palette[1 + omit8],
  ylim = c(0, .75), xlab = "Match (order in data)", ylab = "",
  main = "(c) Influence, scored")
mtext("Cook's distance", 2, line = 1.9, las = 0, col = ink)
text(which(omit8), scored$cook[omit8], "8-0", pos = 4, col = palette[2])
dev.off()

# ---- Values used in the report -------------------------------------------
means <- function(v, digits) fmt(group_means[c("1", "0"), v], digits)
age_rate <- function(high, k) pct(rates_age[[high + 1]]["rate", k], 0)
v <- c(
  # Data and exploration
  PlayerN = nrow(players), ClubN = nlevels(players$team),
  MatchN = nrow(matches), OpponentN = nlevels(matches$opponent),
  AgeMin = min(players$age), AgeMax = max(players$age),
  InjuryN = sum(players$injured), InjuryPct = pct(mean(players$injured)),
  AgeInj = means("age", 1)[1], AgeUninj = means("age", 1)[2],
  LoadInj = means("training_load", 1)[1],
  LoadUninj = means("training_load", 1)[2],
  PrevInj = means("prev_injuries", 1)[1],
  PrevUninj = means("prev_injuries", 1)[2],
  MinInj = format(round(group_means["1", "minutes_played"]), big.mark = ","),
  MinUninj = format(round(group_means["0", "minutes_played"]),
    big.mark = ","),
  BmiInj = means("bmi", 1)[1], BmiUninj = means("bmi", 1)[2],
  HistNone = pct(rates_history["rate", "0"], 0),
  HistFour = pct(rates_history["rate", "4"], 0),
  YoungLow = age_rate(FALSE, 1), YoungHigh = age_rate(TRUE, 1),
  OldLow = age_rate(FALSE, 4), OldHigh = age_rate(TRUE, 4),
  OldHighCount = paste(rates_age[[2]]["cases", 4], "of",
    rates_age[[2]]["n", 4]),
  GkRate = pct(position_profile$injured[1], 0),
  BmiCor = fmt(max(abs(numeric_cor["bmi", colnames(numeric_cor) !=
    "bmi"])), 2),
  MinutesPosition = pct(minutes_position, 0), MinutesAll = pct(minutes_all, 0),
  Strong = band_row(1), Middle = band_row(2), Lower = band_row(3),
  ScoredHomeTotal = goal_totals$goals_scored[1],
  ScoredAwayTotal = goal_totals$goals_scored[2],
  AllowedHomeTotal = goal_totals$goals_conceded[1],
  AllowedAwayTotal = goal_totals$goals_conceded[2],
  PointsHome = points[["Home"]], PointsAway = points[["Away"]],
  PointsGap = points[["Home"]] - points[["Away"]],
  PointsTopGap = points_band["Home", 1] - points_band["Away", 1],
  # Question 1
  InjuryDropP = paste(vapply(dropped$p, pval, character(1)),
    collapse = ", "),
  InjuryDropStat = paste(c(fmt(dropped$stat[1], 3), fmt(dropped$stat[2:3],
    2)), collapse = ", "),
  AicFull = fmt(AIC(injury_full), 1), AicAdd = fmt(AIC(injury_add), 1),
  AicInt = fmt(AIC(injury), 1), AicAlt = fmt(AIC(injury_alt), 1),
  AgeLoadBonf = pval(pair_adjusted[["age_c:load_c"]]),
  RobustMaxP = pval(max(robust_p)),
  InjuryHistory = ratio_text(history_or),
  HistoryPct = pct(history_or[1] - 1, 0),
  HistoryPctInterval = paste(pct(history_or[2] - 1, 0), "to",
    pct(history_or[3] - 1, 0)),
  LoadOrTwenty = ratio_text(load_or[[1]]),
  LoadOrTwentyFive = ratio_text(load_or[[2]]),
  LoadOrThirty = ratio_text(load_or[[3]]), InjuryAge = ratio_text(age_or),
  RiskTwentyLow = risk_text(risk_at(injury, 20, 3)),
  RiskTwentyHigh = risk_text(risk_at(injury, 20, 5)),
  RiskThirtyLow = risk_text(risk_at(injury, 30, 3)),
  RiskThirtyHigh = risk_text(risk_at(injury, 30, 5)),
  RiskThirtyAlt = risk_text(risk_at(injury_alt, 30, 5)),
  LoadOneN = sum(players$training_load == 1), OlderHeavyN = older_heavy,
  AgeLoadStat = fmt(lrt(injury_add, injury)["stat"], 2),
  LoadHistoryStat = fmt(load_history_test["stat"], 2),
  LowBinObs = deciles[1, "observed"], LowBinN = deciles[1, "n"],
  LowBinFit = fmt(deciles[1, "expected"], 1),
  CalFive = pval(cal_p[1]), CalTen = pval(cal_p[2]),
  CalTwenty = pval(cal_p[3]),
  LoadHistoryP = pval(load_history_test["p"]),
  HistoryLoadThree = ratio_text(history_at_load(3)),
  HistoryLoadFive = ratio_text(history_at_load(5)),
  MaxShift = pct(max(max_shift)),
  ClubFixedP = pval(club_fixed["p"]), ClubSDMax = fmt(club_ci[club_row, 2], 2),
  AshfordObs = sum(players$injured[ashford]),
  AshfordExp = fmt(sum(fitted(injury)[ashford]), 1),
  # Question 2
  NetGap = fmt(mean(gaps[, "net"]), 2), NetGapInterval = gap_text("net"),
  AttackGap = fmt(mean(attack), 2), AttackGapInterval = gap_text("attack"),
  DefenceGap = fmt(mean(defence), 2),
  DefenceGapInterval = gap_text("defence"),
  Contrast = fmt(mean(gaps[, "contrast"]), 2),
  ContrastInterval = paste0("$", fmt(gap_ci[1, "contrast"], 2), "$ to ",
    fmt(gap_ci[2, "contrast"], 2)),
  ResidCor = fmt(resid_cor, 2),
  ScoreVenueP = pval(scored$venue_test["p"]),
  ScoreRankP = pval(scored$rank_test["p"]),
  AllowVenueP = fmt(allowed$venue_test["p"], 4),
  AllowRankP = pval(allowed$rank_test["p"]),
  ScoreInteraction = pval(scored$interaction),
  AllowInteraction = pval(allowed$interaction),
  ScoreAIC = fmt(scored$aic[1], 1), ScoreLogAIC = fmt(scored$aic[2], 1),
  AllowAIC = fmt(allowed$aic[1], 1), AllowLogAIC = fmt(allowed$aic[2], 1),
  ScoreVenue = ratio_text(scored$venue), ScoreRank = ratio_text(scored$rank),
  AllowVenue = ratio_text(allowed$venue),
  AllowRank = ratio_text(allowed$rank),
  ScorePair = ratio_text(paired_rate(matches, "goals_scored")),
  AllowPair = ratio_text(paired_rate(matches, "goals_conceded")),
  ScorePairNoEight = ratio_text(paired_rate(no8pair, "goals_scored")),
  ScoreNoEight = ratio_text(rr(scores_no8, "home_awayAway")),
  AllowNoTop = ratio_text(rr(allowed_loo, "home_awayAway")),
  NoEightRankP = pval(no8_rank["p"]),
  MidScoredHome = fmt(mid_scored[1], 2), MidScoredAway = fmt(mid_scored[2],
    2),
  MidAllowedHome = fmt(mid_allowed[1], 2),
  MidAllowedAway = fmt(mid_allowed[2], 2),
  ScorePhi = fmt(scored$phi, 2), AllowPhi = fmt(allowed$phi, 2),
  ScoreFitP = pval(score_check["lack_of_fit"]),
  AllowLowPct = pct(allow_check["low_variation"]),
  QuasiAllowed = ratio_text(q_rr),
  ScoreCook = fmt(max(scored$cook), 2),
  NextScoreCook = fmt(sort(scored$cook, decreasing = TRUE)[2], 2),
  ScoreGlmmVar = fmt(score_glmm_var, 2),
  AllowGlmmVar = fmt(allow_glmm_var, 2),
  ScoreVenueStat = fmt(scored$venue_test["stat"], 2),
  ScoreRankStat = fmt(scored$rank_test["stat"], 2),
  AllowVenueStat = fmt(allowed$venue_test["stat"], 2),
  AllowRankStat = fmt(allowed$rank_test["stat"], 2),
  OrdVenueStat = fmt(ordinal_venue["stat"], 2),
  OrdRankStat = fmt(ordinal_rank["stat"], 2),
  # Question 3
  OrdVenueP = pval(ordinal_venue["p"]), OrdRankP = pval(ordinal_rank["p"]),
  OrdInteraction = pval(ordinal_inter["p"]),
  OrdAic = fmt(AIC(ordinal), 1), OrdLogAic = fmt(AIC(ordinal_log), 1),
  MultAic = fmt(AIC(nominal), 1),
  OrdVenue = ratio_text(rr(ordinal, "home_awayAway")),
  OrdRank = ratio_text(rr(ordinal, "opponent_rank")),
  CutAvoid = fmt(cut_or[1], 2), AvoidRank = fmt(cut_rank[1], 2),
  WinRank = fmt(cut_rank[2], 2),
  CutWin = fmt(cut_or[2], 2), PoLr = fmt(po_lr, 2), PoP = pval(po_p),
  QresSwScored = pval(qres_sw[["scored"]]),
  QresSwAllowed = pval(qres_sw[["allowed"]]),
  DrawN = sum(matches$result == "Draw"),
  chance_text, HomeWinShort = chance_short(5), AwayWinShort = chance_short(6),
  WinGap = fmt(100 * (p12[1, "Win"] - p12[2, "Win"]), 0),
  WinGapInterval = paste(fmt(100 * win_gap_ci, 0), collapse = " to "),
  ImpliedHomeWin = pct(implied_win(1), 0),
  ImpliedAwayWin = pct(implied_win(2), 0),
  OrdGof = pval(ord_gof), TopObs = sum(matches$result[top_home] == "Win"),
  TopFit = fmt(sum(ord_probs[top_home, "Win"]), 1), TopN = sum(top_home),
  VenueLooLow = fmt(min(venue_loo), 2), VenueLooHigh = fmt(max(venue_loo), 2),
  HomeBetter = home_better, AwayBetter = away_better,
  PairedResultP = pval(paired_result$p.value),
  HomeOnly = home_only, AwayOnly = away_only, WinPair = ratio_text(win_pair),
  WinPairP = pval(paired_wins$p.value)
)
# Names are the LaTeX commands used in main.tex.
stopifnot(all(grepl("^[A-Za-z]+$", names(v))), !anyDuplicated(names(v)),
  !anyNA(v))
writeLines(sprintf("\\newcommand{\\%s}{%s}", names(v), v),
  "report-values.tex")
write.csv(data.frame(label = names(v), value = unname(v)),
  "report-values.csv", row.names = FALSE)
print(sessionInfo())
