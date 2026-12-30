# Ashford United | Final draft combining V8 and Test V9.
# Run in the folder containing data/ with the command below.
# Rscript --vanilla "Reproducible report files.R"
# Install lme4, MASS, nnet and survival before the first run.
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
players <- read.csv("data/league_players.csv")
matches <- read.csv("data/ashford_matches.csv")
players$team <- factor(players$team)
players$position <- factor(players$position, levels = c("GK", "DEF", "MID",
  "FWD"))
players$minutes_k <- players$minutes_played / 1000
matches$home_away <- factor(matches$home_away, levels = c("Home", "Away"))
matches$opponent <- factor(matches$opponent_rank)
matches$rank_band <- cut(matches$opponent_rank, breaks = c(0, 8, 16, 24))
matches$result <- ordered(sign(matches$goals_scored - matches$goals_conceded),
                          levels = c(-1, 0, 1), labels = c("Loss", "Draw",
                            "Win"))
stopifnot(nrow(players) == 620, nlevels(players$team) == 24,
          nrow(matches) == 46, all(table(matches$opponent,
            matches$home_away) == 1))
omit8 <- with(matches, home_away == "Home" & goals_scored == 8 &
  goals_conceded == 0)
stopifnot(sum(omit8) == 1)
no8 <- matches[!omit8, ]
no8pair <- matches[matches$opponent_rank != matches$opponent_rank[omit8], ]

# Format probability and ratio estimates for the report.
fmt <- function(x, digits = 3) formatC(as.numeric(x), format = "f",
  digits = digits)
pct <- function(x, digits = 1) paste0(fmt(100 * x, digits), "\\%")
pval <- function(p) if (p < .001) "$<0.001$" else fmt(p)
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
lrt <- function(small, large) {
  ll <- logLik(large)
  ll0 <- logLik(small)
  d <- 2 * as.numeric(ll - ll0)
  df <- attr(ll, "df") - attr(ll0, "df")
  c(stat = d, df = df, p = pchisq(d, df, lower.tail = FALSE))
}

# Q1. Candidate predictors, backward LRT selection, and club variation.
injury_full <- glm(injured ~ position + age + minutes_k + training_load +
                     prev_injuries + bmi, family = binomial, data = players)
injury <- injury_full
dropped <- data.frame(term = character(), stat = numeric(), df = integer(),
                      p = numeric())
repeat {
  tests <- drop1(injury, test = "Chisq")[-1, , drop = FALSE]
  if (!nrow(tests)) break
  k <- which.max(tests[["Pr(>Chi)"]])
  if (tests[["Pr(>Chi)"]][k] <= .05) break
  term <- rownames(tests)[k]
  dropped[nrow(dropped) + 1L, ] <- list(term, tests[["LRT"]][k],
                                        tests[["Df"]][k],
                                          tests[["Pr(>Chi)"]][k])
  injury <- update(injury, paste(". ~ . -", term))
}
aic_injury <- step(injury_full, direction = "backward", trace = 0)
stopifnot(identical(formula(injury), formula(aic_injury)),
          identical(dropped$term, c("minutes_k", "bmi", "position")),
          setequal(attr(terms(injury), "term.labels"),
                   c("age", "training_load", "prev_injuries")))

# Check whether the load association varies by age. This was suggested
# by the observed data, so all intervals condition on the chosen model.
# Centre age at 25 and load at 3. The main effects then give the age
# and load log odds ratios for a 25-year-old at load 3.
players$age_c <- players$age - 25
players$load_c <- players$training_load - 3
injury_add <- glm(injured ~ age_c + load_c + prev_injuries, binomial,
  data = players)
stopifnot(abs(logLik(injury_add) - logLik(injury)) < 1e-8)
injury_int <- update(injury_add, . ~ . + age_c:load_c)
age_load_test <- lrt(injury_add, injury_int)
load_prev_test <- lrt(injury_int, update(injury_int, . ~ . +
  load_c:prev_injuries))
# Recheck linearity and equal steps after adding the interaction.
curved <- update(injury_int, . ~ . + I(age_c^2))
by_level <- glm(injured ~ age_c * factor(load_c) + prev_injuries,
                family = binomial, data = players)
by_history <- update(injury_int, . ~ . - prev_injuries +
                       factor(prev_injuries))
shape_p <- c(lrt(injury_int, curved)["p"], lrt(injury_int, by_level)["p"],
             lrt(injury_int, by_history)["p"])
print(shape_p)
aic_add <- AIC(injury_add); aic_int <- AIC(injury_int)
# Check whether the interaction depends on load 1, the youngest players
# or the club with the highest injury rate.
robust_p <- c(
  no_load1 = lrt(update(injury_add, data = subset(players, training_load > 1)),
    update(injury_int, data = subset(players, training_load > 1)))["p"],
  no_under19 = lrt(update(injury_add, data = subset(players, age > 18)),
    update(injury_int, data = subset(players, age > 18)))["p"],
  no_grantwick = lrt(update(injury_add, data = subset(players,
    !grepl("^Grantwick", team))), update(injury_int, data = subset(players,
    !grepl("^Grantwick", team))))["p"])
print(list(age_load = age_load_test, load_prev = load_prev_test,
           aic = c(aic_add, aic_int), robust_p = robust_p))
# Profile the load odds ratio after centring age at each target.
load_or_at <- function(a) {
  d <- transform(players, age_c = age - a)
  rr(update(injury_int, data = d), "load_c")
}
load_or_ages <- lapply(c(20, 25, 30), load_or_at)

# Risk for one previous injury, load 3 versus 5, at ages 20, 25 and 30.
risk_grid <- expand.grid(load = c(3, 5), age = c(20, 25, 30))
risk_fit <- predict(injury_int, data.frame(age_c = risk_grid$age - 25,
  load_c = risk_grid$load - 3, prev_injuries = 1), type = "link",
  se.fit = TRUE)
risk_text <- function(i) {
  lim <- plogis(risk_fit$fit[i] + qnorm(c(.025, .975)) * risk_fit$se.fit[i])
  paste0(pct(plogis(risk_fit$fit[i]), 0), " (", paste(pct(lim, 0),
    collapse = "--"), ")")
}
# Difference in risks at age 30, high versus moderate training load.
# The two predictions share coefficients. Use their joint covariance.
profiles <- data.frame(age_c = 5, load_c = c(0, 2), prev_injuries = 1)
Z <- model.matrix(delete.response(terms(injury_int)), profiles)
prob <- plogis(drop(Z %*% coef(injury_int)))
gradient <- Z * (prob * (1 - prob))
g <- gradient[2, ] - gradient[1, ]
gap_se <- sqrt(drop(t(g) %*% vcov(injury_int) %*% g))
risk_gap <- diff(prob)
risk_ci <- risk_gap + qnorm(c(.025, .975)) * gap_se
older_heavy <- sum(players$age >= 30 & players$training_load == 5)
# Discrimination (AUC) as a rank statistic, for both models.
auc <- function(f) {
  r <- rank(f); n1 <- sum(players$injured); n0 <- nrow(players) - n1
  (sum(r[players$injured == 1]) - n1 * (n1 + 1) / 2) / (n1 * n0)
}
auc_add <- auc(fitted(injury_add)); auc_int <- auc(fitted(injury_int))
# Ashford United's injuries against the model's expectation.
ashford <- players$team == "Ashford United"
stopifnot(sum(ashford) == 25)
ashford_obs <- sum(players$injured[ashford])
ashford_exp <- sum(fitted(injury_int)[ashford])
# Exploration: completeness, age, position and injury-history rates.
stopifnot(!anyNA(players), !anyNA(matches))
position_rates <- tapply(players$injured, players$position, mean)
history_rates <- tapply(players$injured, pmin(players$prev_injuries, 2), mean)
age_load_bands <- with(players, table(cut(age, c(-Inf, 22, 26, 30, Inf)),
  training_load >= 4))
age_load_cases <- with(players, tapply(injured, list(cut(age, c(-Inf, 22, 26,
  30, Inf)), training_load >= 4), sum))
age_load_cell <- function(i, high) paste0(age_load_cases[i, high + 1], "/",
  age_load_bands[i, high + 1], " (", pct(age_load_cases[i, high + 1] /
  age_load_bands[i, high + 1]), ")")
injury_or <- lapply(c("prev_injuries", "load_c", "age_c"), function(
  t) rr(injury_int, t))
injury_club_fixed <- update(injury_int, . ~ . + team)
club_fixed <- lrt(injury_int, injury_club_fixed)
injury_club <- lme4::glmer(injured ~ age_c * load_c + prev_injuries + (
  1 | team),
                           data = players, family = binomial, nAGQ = 1)
club_var <- as.numeric(lme4::VarCorr(injury_club)$team)
club_singular <- lme4::isSingular(injury_club)
# As in 11a, profile the club standard deviation, even at zero variance.
club_ci <- suppressMessages(confint(injury_club, method = "profile"))
sd_row <- setdiff(rownames(club_ci), names(lme4::fixef(injury_club)))
stopifnot(length(sd_row) == 1L)
club_max <- club_ci[sd_row, 2]
club_or <- exp(lme4::fixef(injury_club)[-1])
glm_or <- exp(coef(injury_int)[names(club_or)])
stopifnot(all(round(club_or, 3) == round(glm_or, 3)))

print(exp(cbind(GLMM = lme4::fixef(injury_club), GLM = coef(injury_int))))

# Observed versus fitted across ten approximately equal-size risk bins.
risk <- fitted(injury_int)
risk_bin <- cut(rank(risk, ties.method = "first"), breaks = 10)
bin_n <- as.integer(table(risk_bin))
bin_obs <- as.numeric(tapply(players$injured, risk_bin, sum))
bin_fit <- as.numeric(tapply(risk, risk_bin, sum))
bin_sd <- sqrt(as.numeric(tapply(risk * (1 - risk), risk_bin, sum)))
bin_z <- (bin_obs - bin_fit) / bin_sd
# Is the observed discrepancy sensitive to how risks are grouped?
# Refit the selected model under independent Bernoulli simulations.
# Retain input order for ties, as in the plot. No reselection is done.
check_bins <- function(y, p) {
  r <- rank(p, ties.method = "first")
  vapply(c(5L, 10L, 20L), function(k) {
    bin <- (r - 1L) %/% (length(r) / k)
    z <- rowsum(y - p, bin) / sqrt(rowsum(p * (1 - p), bin))
    sum(z^2)
  }, numeric(1))
}
target <- check_bins(players$injured, risk)
stopifnot(abs(target[2] - sum(bin_z^2)) < 1e-8)
X <- model.matrix(injury_int)
set.seed(20261219)
cal <- replicate(9999L, {
  y <- rbinom(length(risk), 1, risk)
  fit <- glm.fit(X, y, family = binomial())
  stopifnot(fit$converged)
  check_bins(y, fit$fitted.values)
})
cal_p <- (1 + rowSums(cal >= target)) / (1 + ncol(cal))
print(data.frame(groups = c(5, 10, 20), discrepancy = target, p = cal_p))
support <- with(players, table(training_load, prev_injuries))
print(support)

inj_cook <- max(cooks.distance(injury_int))
# Delete every player in turn, holding the model structure fixed.
# Compare the five odds ratios in Table 3, including the age contrasts.
inj_loo_shift <- max(vapply(seq_len(nrow(X)), function(i) {
  fit <- glm.fit(X[-i, ], players$injured[-i], family = binomial())
  stopifnot(fit$converged)
  delta <- fit$coefficients - coef(injury_int)
  shifts <- c(delta["prev_injuries"], delta["age_c"],
              delta["load_c"] + c(-5, 0, 5) * delta["age_c:load_c"])
  max(abs(exp(shifts) - 1))
}, numeric(1)))

# Extra exploratory checks and all 15 two-way interactions.
minutes_r2 <- summary(lm(minutes_k ~ position, players))$r.squared
bmi_r <- cor(players$bmi, players[c("age", "minutes_k", "training_load",
                                    "prev_injuries", "injured")])
# Fit each interaction in turn with all six main effects.
pair_tests <- add1(injury_full, ~ .^2, test = "Chisq")[-1, ]
pair_p <- setNames(pair_tests[["Pr(>Chi)"]], rownames(pair_tests))
pair_adjusted <- p.adjust(pair_p, "bonferroni")
age_load_adj <- pair_adjusted[["age:training_load"]]
stopifnot(length(pair_p) == 15, sum(pair_adjusted < .05) == 1)
# Repeat 10-fold CV 20 times, holding the selected formula fixed.
set.seed(620)
cv_auc <- mean(replicate(20, {
  fold <- sample(rep(1:10, length.out = nrow(players)))
  score <- numeric(nrow(players))
  for (k in 1:10) score[fold == k] <- predict(update(injury_int,
    data = players[fold != k, ]), players[fold == k, ])
  auc(score)
}))
minutes_all_r2 <- summary(lm(minutes_k ~ position + age + training_load +
                             prev_injuries + bmi, players))$r.squared
bmi_max <- max(abs(bmi_r))
# Compare the largest club discrepancy with a refitted null distribution.
club_gap <- function(y, p) {
  r <- rowsum(y - p, players$team)
  v <- rowsum(p * (1 - p), players$team)
  drop(r / sqrt(v))
}
club_z <- club_gap(players$injured, risk)
grantwick_z <- club_z[["Grantwick FC"]]
set.seed(6134)
club_max_sim <- replicate(1999L, {
  y <- rbinom(length(risk), 1, risk)
  fit <- glm.fit(X, y, family = binomial())
  stopifnot(fit$converged)
  max(abs(club_gap(y, fit$fitted.values)))
})
club_p <- (1 + sum(club_max_sim >= max(abs(club_z)))) /
          (1 + length(club_max_sim))
print(c(minutes_r2, minutes_all_r2, bmi_max, age_load_adj, cv_auc,
        grantwick_z, club_p))

# Sensitivity to a second interaction. Rebuild the ten bins for each fit.
extended <- update(injury_int, . ~ . + load_c:prev_injuries)
ext_prob <- fitted(extended)
ext_x <- model.matrix(extended)
ext_target <- check_bins(players$injured, ext_prob)[2]
set.seed(6134)
ext_sim <- replicate(1999L, {
  y <- rbinom(length(ext_prob), 1, ext_prob)
  f <- glm.fit(ext_x, y, family = binomial())
  stopifnot(f$converged)
  check_bins(y, f$fitted.values)[2]
})
ext_p <- (1 + sum(ext_sim >= ext_target)) / (1 + length(ext_sim))

alt_risk <- plogis(predict(extended,
  data.frame(age_c = 5, load_c = c(0, 2), prev_injuries = 1)))
alt_aic <- AIC(extended)
print(c(alt_risk, alt_aic, ext_p))

print(sort(club_z))
# Q2. Equal-length matches, with separate Poisson models for each goal count.
goal_models <- function(response) {
  linear <- glm(reformulate(c("home_away", "opponent_rank"), response),
                family = poisson, data = matches)
  linear$call$formula <- formula(linear)
  logged <- update(linear, . ~ . - opponent_rank + log(opponent_rank))
  interacted <- update(linear, . ~ home_away * opponent_rank)
  inter <- lrt(linear, interacted)
  out <- list(fit = linear, aic = AIC(linear, logged),
              interaction = inter,
              venue_test = lrt(update(linear, . ~ . - home_away), linear),
              rank_test = lrt(update(linear, . ~ . - opponent_rank), linear),
              phi = sum(residuals(linear, type = "pearson")^2) / df.residual(
                linear),
              dev = deviance(linear), df = df.residual(linear),
              cook = max(cooks.distance(linear)),
              influential = which.max(cooks.distance(linear)),
              venue = rr(linear, "home_awayAway"),
              rank = rr(linear, "opponent_rank"))
  out
}
scored <- goal_models("goals_scored")
allowed <- goal_models("goals_conceded")
scores_no8 <- update(scored$fit, data = no8)

# Adapt the 05e dispersion check to goals conceded. The mean model stays
# fixed. Use an estimated variance scale and a t interval on the log scale.
allow_q <- update(allowed$fit, family = quasipoisson(link = "log"))
q_term <- "home_awayAway"
q_beta <- unname(coef(allow_q)[q_term])
q_se <- sqrt(vcov(allow_q)[q_term, q_term])
q_limits <- q_beta + qt(c(.025, .975), df.residual(allow_q)) * q_se
q_rr <- exp(c(q_beta, q_limits))
stopifnot(abs(q_rr[1] - allowed$venue[1]) < 1e-7,
          abs(summary(allow_q)$dispersion - allowed$phi) < 1e-5)
print(list(quasi_conceded_rr = q_rr, dispersion = allowed$phi))

# --- Repo 11b_goals_opponent_glmm.R (Poisson GLMM with random opponent effect)
m_glmm <- lme4::glmer(goals_scored ~ home_away + opponent_rank + (1 |
  opponent),
                      family = poisson, data = matches, nAGQ = 25)
marginal_loglik <- function(beta, sigma, data, X) {
  eta <- drop(X %*% beta)
  sum(sapply(split(seq_len(nrow(data)), data$opponent), function(i) {
    f <- function(u) sapply(u, function(uu)
      prod(dpois(data$goals_scored[i], exp(eta[i] + uu))) * dnorm(uu, 0,
        sigma))
    log(integrate(f, -Inf, Inf)$value)
  }))
}
sigma_hat <- sqrt(as.numeric(lme4::VarCorr(m_glmm)$opponent))
ll_glmm <- marginal_loglik(lme4::fixef(m_glmm), sigma_hat, matches,
                           model.matrix(scored$fit))
ll_glm  <- as.numeric(logLik(scored$fit))
lrt_re <- max(0, 2 * (ll_glmm - ll_glm))
p_re <- if (lrt_re < 1e-10) {
  1
} else {
  0.5 * pchisq(lrt_re, 1, lower.tail = FALSE)
}
# Conditional on each pair's total, away goals have a common binomial
# share under the model. Pool the totals and transform share to ratio.
paired_rate <- function(d, response) {
  goals <- tapply(d[[response]], d$home_away, sum)
  b <- binom.test(goals["Away"], sum(goals))
  c(goals["Away"] / goals["Home"], b$conf.int / (1 - b$conf.int))
}
paired_scored <- paired_rate(matches, "goals_scored")
paired_no8 <- paired_rate(no8pair, "goals_scored")
paired_allowed <- paired_rate(matches, "goals_conceded")
allowed_loo <- update(allowed$fit, data = matches[-allowed$influential, ])
allowed_log <- update(allowed$fit, . ~ . - opponent_rank + log(opponent_rank))

# Simulate under each fitted Poisson model and refit before comparing
# deviances.
set.seed(6134)
poisson_check <- function(model, replicates = 999L) {
  mf <- model.frame(model)
  x <- model.matrix(model)
  sim_dev <- replicate(replicates, {
    y <- rpois(nrow(mf), fitted(model))
    glm.fit(x, y, family = poisson())$deviance
  })
  (1 + sum(sim_dev >= deviance(model))) / (replicates + 1)
}
score_gof <- poisson_check(scored$fit)
allow_gof <- poisson_check(allowed$fit)
goal_means <- aggregate(cbind(goals_scored, goals_conceded) ~ home_away,
  matches, mean)
goal_totals <- aggregate(cbind(goals_scored, goals_conceded) ~ home_away,
  matches, sum)
# Expected goals against the 12th-ranked (mid-table) side.
mid <- data.frame(home_away = factor(c("Home", "Away"), levels = c("Home",
  "Away")), opponent_rank = 12)
mid_scored <- predict(scored$fit, mid, type = "response")
mid_allowed <- predict(allowed$fit, mid, type = "response")
# Check linear association of residuals within the same match.
resid_cor <- cor(residuals(scored$fit, type = "pearson"),
  residuals(allowed$fit, type = "pearson"))
# Random opponent effect for goals conceded, as for scoring.
m_glmm_allowed <- lme4::glmer(goals_conceded ~ home_away + opponent_rank +
  (1 | opponent), family = poisson, data = matches, nAGQ = 25)
allow_glmm_var <- as.numeric(lme4::VarCorr(m_glmm_allowed)$opponent)
# The scoring rank test without the 8-0.
no8_rank <- lrt(update(scores_no8, . ~ . - opponent_rank), scores_no8)
# Q3. Ordered outcomes, PO check (09a), clogit (09c), and paired tests.
ordinal <- MASS::polr(result ~ home_away + opponent_rank, matches, Hess = TRUE)
ordinal_inter <- update(ordinal, . ~ home_away * opponent_rank)
ordinal_rank <- lrt(update(ordinal, . ~ . - opponent_rank), ordinal)
ordinal_venue <- lrt(update(ordinal, . ~ . - home_away), ordinal)
ordinal_inter_test <- lrt(ordinal, ordinal_inter)
nominal <- nnet::multinom(result ~ home_away + opponent_rank, matches,
  trace = FALSE)

# The two model families are not nested. Compare AIC, then inspect
# the two cumulative splits directly to check proportional odds.
cut1 <- glm(I(result != "Loss") ~ home_away + opponent_rank, binomial,
  data = matches)
cut2 <- glm(I(result == "Win") ~ home_away + opponent_rank, binomial,
  data = matches)
cut1_venue <- rr(cut1, "home_awayAway")
cut2_venue <- rr(cut2, "home_awayAway")
cut1_rank <- rr(cut1, "opponent_rank")
cut2_rank <- rr(cut2, "opponent_rank")

# Compare both predictors across the two cumulative splits.
print(rbind(avoid_loss = c(cut1_venue, cut1_rank),
            win = c(cut2_venue, cut2_rank)))
matches$win <- as.integer(matches$result == "Win")

# --- Repo 09c_win_conditional_logistic.R (stratified by opponent_rank) ---
m_clogit <- survival::clogit(win ~ home_away + strata(opponent_rank),
                             method = "exact", data = matches)
raw_results <- xtabs(~ home_away + result, data = matches)
# Proportional-odds test: likelihood ratio against a cumulative logit model
# with separate venue and rank slopes at each cut-off (2 extra parameters).
po_x <- cbind(matches$home_away == "Away", matches$opponent_rank)
po_y <- as.integer(matches$result)
po_nll <- function(t) {
  f1 <- plogis(t[1] - po_x %*% t[3:4]); f2 <- plogis(t[2] - po_x %*% t[5:6])
  pr <- cbind(f1, f2 - f1, 1 - f2)
  if (any(pr <= 0)) return(1e10)
  -sum(log(pr[cbind(seq_along(po_y), po_y)]))
}
po_start <- c(ordinal$zeta, coef(ordinal), coef(ordinal))
po_fit <- optim(po_start, po_nll, method = "BFGS",
  control = list(maxit = 5000, reltol = 1e-12))
stopifnot(po_fit$convergence == 0)
po_lr <- 2 * (-po_fit$value - as.numeric(logLik(ordinal)))
po_p <- pchisq(po_lr, 2, lower.tail = FALSE)
# League points (3 for a win, 1 for a draw) by venue.
points <- tapply(3 * (matches$result == "Win") + (matches$result == "Draw"),
  matches$home_away, sum)
# Home wins against the top eight: observed and fitted.
top_home <- matches$home_away == "Home" & matches$opponent_rank <= 8
top_obs <- mean(matches$result[top_home] == "Win")
top_fit <- mean(predict(ordinal, type = "probs")[top_home, "Win"])
# Cross-check: results implied by the two goal models (independent Poisson
# counts) against the ordinal model, at rank 12.
implied <- function(l1, l2) {
  g <- 0:20; pr <- outer(dpois(g, l1), dpois(g, l2))
  c(Loss = sum(pr[upper.tri(pr)]), Draw = sum(diag(pr)),
    Win = sum(pr[lower.tri(pr)]))
}
implied_home <- implied(mid_scored[1], mid_allowed[1])
implied_away <- implied(mid_scored[2], mid_allowed[2])
print(list(po_lr = po_lr, po_p = po_p, points = points, top = c(top_obs,
  top_fit), implied = rbind(implied_home, implied_away)))
groups <- interaction(matches$home_away, matches$rank_band)
obs <- rowsum(model.matrix(~ result - 1, matches), groups)
pred <- rowsum(predict(ordinal, type = "probs"), groups)
ord_x2 <- sum((obs - pred)^2 / pred)
# Small expected counts make a chi-squared reference unreliable.
# Hold the design fixed. Simulate from the fitted probabilities and
# refit before computing each grouped Pearson statistic.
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
  expected <- rowsum(predict(m, type = "probs"), groups)
  observed <- rowsum(model.matrix(~ result - 1, d), groups)
  sum((observed - expected)^2 / expected)
}
set.seed(2026)
sim_x2 <- replicate(999L, simulate_fit())
sim_x2 <- sim_x2[is.finite(sim_x2)]
stopifnot(length(sim_x2) >= 950L)
ord_gof <- (1 + sum(sim_x2 >= ord_x2)) / (1 + length(sim_x2))
o_home <- c("Home", "Away")
rank_values <- sort(unique(matches$opponent_rank))
nd <- function(venue, rank) data.frame(
  home_away = factor(venue, levels = o_home), opponent_rank = rank)
rank_twelve <- nd(o_home, 12)
p12 <- predict(ordinal, rank_twelve, type = "probs")
ordinal_no8 <- update(ordinal, data = no8)
# Is the spread of goals conceded smaller than under a Poisson model?
# Keep the match design fixed and refit after each simulation.
set.seed(6134)
allow_X <- model.matrix(allowed$fit)
allow_mu <- fitted(allowed$fit)
sim_phi <- replicate(9999L, {
  y <- rpois(length(allow_mu), allow_mu)
  fit <- glm.fit(allow_X, y, family = poisson())
  stopifnot(fit$converged)
  mu <- fit$fitted.values
  sum((y - mu)^2 / mu) / fit$df.residual
})
phi_hits <- sum(sim_phi <= allowed$phi)
phi_p <- (1 + phi_hits) / (1 + length(sim_phi))

# Compare rank scales and omit each match once.
ord_log <- update(ordinal, . ~ home_away + log(opponent_rank))
ord_loo <- vapply(seq_len(nrow(matches)), function(i) {
  m <- update(ordinal, data = matches[-i, ], Hess = FALSE)
  stopifnot(m$convergence == 0L)
  exp(coef(m)[["home_awayAway"]])
}, numeric(1))
print(c(pearson = allowed$phi, hits = phi_hits, p = phi_p,
        raw_AIC = AIC(ordinal), log_AIC = AIC(ord_log),
        min_OR = min(ord_loo), max_OR = max(ord_loo)))


# Refit after sampling whole opponents so both fixtures travel together.
opponent_rows <- split(seq_len(nrow(matches)), matches$opponent)
rank_twelve_draw <- function() {
  rows <- unlist(sample(opponent_rows, replace = TRUE), use.names = FALSE)
  sample_matches <- matches[rows, ]
  unavailable <- rep(NA_real_, length(p12) + 1L)
  if (nlevels(droplevels(sample_matches$result)) < ncol(p12)) return(
    unavailable)
  fit <- tryCatch(suppressWarnings(update(ordinal, data = sample_matches,
                                          Hess = FALSE)),
                  error = function(error) NULL)
  if (is.null(fit) || fit$convergence != 0L) return(unavailable)
  c(as.vector(predict(fit, rank_twelve, type = "probs")),
    exp(unname(coef(fit)["home_awayAway"])))
}
set.seed(6134)
rank_twelve_boot <- t(replicate(4999L, rank_twelve_draw()))
colnames(rank_twelve_boot) <- c(as.vector(outer(o_home, colnames(p12),
  paste, sep = ".")), "venue_OR")
usable <- rowSums(is.finite(rank_twelve_boot)) == ncol(rank_twelve_boot)
stopifnot(mean(usable) >= .95)
rank_twelve_boot <- rank_twelve_boot[usable, , drop = FALSE]
probs95 <- c(.025, .975)
venue_boot_ci <- quantile(rank_twelve_boot[, "venue_OR"], probs95)
prob_ci <- apply(rank_twelve_boot[, seq_along(p12)], 2, quantile,
                 probs = probs95)
win_gap <- p12[1, "Win"] - p12[2, "Win"]
win_gap_ci <- quantile(rank_twelve_boot[, "Home.Win"] - rank_twelve_boot[,
  "Away.Win"],
                       probs = probs95)
rank_twelve_report <- vapply(seq_along(p12), function(i) {
  paste0(pct(p12[i]), " (", paste(pct(prob_ci[, i]), collapse = "--"), ")")
}, character(1))
names(rank_twelve_report) <- paste0(as.vector(outer(o_home, colnames(p12),
  paste0)),
                                    "Interval")

# Compare the ordered outcomes without assigning distances between categories.
home_result <- with(matches[matches$home_away == "Home", ],
                    setNames(result, opponent_rank))
away_result <- with(matches[matches$home_away == "Away", ],
                    setNames(result, opponent_rank))[names(home_result)]
home_better <- sum(home_result > away_result)
away_better <- sum(home_result < away_result)
same_result <- sum(home_result == away_result)
paired_result <- binom.test(home_better, home_better + away_better, p = .5)

# Separate win-only comparison for the binary contrast.
home_wins <- home_result == "Win"
away_wins <- away_result == "Win"
home_only <- sum(home_wins & !away_wins)
away_only <- sum(away_wins & !home_wins)
paired_wins <- binom.test(away_only, home_only + away_only, p = .5)
paired_win_or <- c(away_only / home_only,
                   paired_wins$conf.int / (1 - paired_wins$conf.int))
print(table(home_result, away_result))
clogit_or <- exp(coef(m_clogit))
stopifnot(abs(unname(clogit_or) - paired_win_or[1]) < 1e-6,
          sum(home_result == "Draw" & away_result == "Loss") == 1,
          sum(home_result == "Loss" & away_result == "Draw") == 0)
# Rank bands in the descriptive table also locate the points in Figs 2 and 3.
band_summary <- function(venue, band) {
  d <- matches[matches$home_away == venue & as.integer(
    matches$rank_band) == band, ]
  paste0(fmt(mean(d$goals_scored), 2), " / ", fmt(mean(d$goals_conceded), 2),
         " & ", paste(rev(as.integer(table(d$result))), collapse = "/"),
         " & ", sum(3 * (d$result == "Win") + (d$result == "Draw")))
}
band_row <- function(band) {
  paste(sum(as.integer(matches$rank_band) == band)/2,
        band_summary("Home",band), band_summary("Away",band), sep = " & ")
}
print(list(ordinal_fit = ord_x2, p = ord_gof, win_gap = win_gap,
           win_gap_ci = win_gap_ci, successful_refits = sum(usable)))

# Decompose the home advantage in goal difference on a common scale.
# Opponent resampling preserves both fixtures and both goal counts.
home <- subset(matches, home_away == "Home")
away <- subset(matches, home_away == "Away")
games <- merge(home, away, by = "opponent_rank", suffixes = c("_h", "_a"))
stopifnot(nrow(games) == 23L, !anyDuplicated(games$opponent_rank))
attack <- with(games, goals_scored_h - goals_scored_a)
defence <- with(games, goals_conceded_a - goals_conceded_h)
contrast <- attack - defence

keep <- games$opponent_rank != matches$opponent_rank[omit8]
print(c(attack = mean(attack), defence = mean(defence),
        difference = mean(contrast),
        attack_no24 = mean(attack[keep]), defence_no24 = mean(defence[keep])))

# Report figures. Generate every panel from the fitted objects above.
dir.create("figures", showWarnings = FALSE)
plot_col <- c("#15547A", "#B54725", "#007B68")
par_report <- function(two = TRUE) {
  par(mfrow = c(1, if(two) 2 else 1), mar = c(3.65, 4.6, if(two) 1.6 else .6,
    .65),
      mgp = c(2.35, .45, 0), tcl = -.25, bty = "l", las = 1,
        col.axis = "#203A50",
      col.lab = "#203A50", col.main = "#163A54", cex.main = 1.04)
}
z <- qnorm(.975)
png("figures/injury.png", width = 1480, height = 500, res = 240,
  pointsize = 13)
par_report(FALSE)
plot(range(players$age), c(0, 1), type = "n", xlab = "Age (years)",
     ylab = "Injury risk", yaxt = "n")
axis(2, at = (0:4)/4, labels = paste0(0:4 * 25, "%"))
for (i in 1:3) {
  load <- c(1, 3, 5)[i]
  # Restrict lines to the observed age range at each load.
  ages <- seq(min(players$age[players$training_load == load]),
              max(players$age[players$training_load == load]), by = .5)
  pr <- predict(injury_int, data.frame(age_c = ages - 25, load_c = load - 3,
    prev_injuries = 1), type = "link", se.fit = TRUE)
  polygon(c(ages, rev(ages)),
          plogis(c(pr$fit - z * pr$se.fit, rev(pr$fit + z * pr$se.fit))),
          border = NA, col = adjustcolor(plot_col[i], .14))
  lines(ages, plogis(pr$fit), col = plot_col[i], lwd = 2.4, lty = i)
}
legend("topleft", paste("Training load", c(1, 3, 5)), col = plot_col,
       lwd = 2.4, lty = 1:3, bty = "n", inset = c(0, -.02))
dev.off()

png("figures/goals.png", width = 1560, height = 510, res = 240, pointsize = 13)
par_report()
for (j in 1:2) {
  fit <- list(scored$fit, allowed$fit)[[j]]
  response <- c("goals_scored", "goals_conceded")[j]
  ranks <- seq(min(rank_values), max(rank_values))
  plot(range(ranks), c(0, 5.3), type = "n", xlab = "Opponent rank",
       ylab = "Goals per match", main = c("Scored", "Conceded")[j])
  for (i in 1:2) {
    pr <- predict(fit, nd(o_home[i], ranks), type = "link", se.fit = TRUE)
    polygon(c(ranks, rev(ranks)),
            exp(c(pr$fit - z * pr$se.fit, rev(pr$fit + z * pr$se.fit))),
            border = NA, col = adjustcolor(plot_col[i], .16))
    lines(ranks, exp(pr$fit), col = plot_col[i], lwd = 2.4, lty = i)
    observed <- matches[matches$home_away == o_home[i], ]
    centres <- tapply(observed$opponent_rank, observed$rank_band, mean)
    band_means <- tapply(observed[[response]], observed$rank_band, mean)
    points(centres, band_means, col = plot_col[i], pch = c(1, 2)[i], lwd = 1.3)
  }
  # Keep the legend clear of the shaded bands.
  legend(c("topleft", "topright")[j], o_home, col = plot_col[1:2], lwd = 2,
         lty = 1:2, pch = c(1, 2), bty = "n")
}
dev.off()

png("figures/outcomes.png", width = 1560, height = 580, res = 240,
  pointsize = 13)
par_report()
par(oma = c(1.3, 0, 0, 0))
for (venue in o_home) {
  pr <- predict(ordinal, nd(venue, rank_values), type = "probs")
  matplot(rank_values, pr, type = "l", lwd = 2.4, lty = 1:3, col = plot_col,
          xlab = "Opponent rank", ylab = "", ylim = c(0, 1.04),
            yaxs = "i", yaxt = "n",
          main = venue)
  mtext("Probability", side = 2, line = 3.05, las = 0)
  axis(2, at = c(0, .5, 1), labels = c("0%", "50%", "100%"))
  observed <- matches[matches$home_away == venue, ]
  centres <- tapply(observed$opponent_rank, observed$rank_band, mean)
  band_prop <- prop.table(table(observed$rank_band, observed$result), 1)
  for (j in 1:3) points(centres, band_prop[, j], col = plot_col[j], pch = j)
}
# One legend below both panels, so it covers no curve or symbol.
par(xpd = NA)
legend(grconvertX(.5, "ndc", "user"), grconvertY(0, "ndc", "user"),
  colnames(pr), col = plot_col, lty = 1:3, lwd = 2, pch = 1:3, bty = "n",
  horiz = TRUE, xjust = .5, yjust = 0, seg.len = 1.6, text.width = 5.5,
  x.intersp = .5)
dev.off()

# Figure S1 uses exactly the same bins and variance as the text.
png("figures/supp_injury_binned.png", width = 1480, height = 560,
    res = 240, pointsize = 14)
par_report(FALSE)
plot(1:10, bin_z, type = "n", xlab = "Fitted risk group (lowest to highest)",
     ylab = "Standardised gap", xaxt = "n", ylim = c(-2.5,3.35))
axis(1, at = 1:10)
abline(h = 0, col = "grey55")
abline(h = c(-2,2), col = "grey50", lty = 2)
segments(1:10, 0, 1:10, bin_z, col = plot_col[1], lwd = 2)
points(1:10, bin_z, pch = 19, col = plot_col[1])
text(1, bin_z[1], paste(bin_obs[1], "observed,", fmt(bin_fit[1], 2),
  "expected"),
     pos = 4, col = plot_col[1])
dev.off()

# Figure S2. Influence of a single game on the scoring model.
png("figures/supp_goals_influence.png", width = 1560, height = 560,
    res = 240, pointsize = 14)
par_report(FALSE)
values <- cooks.distance(scored$fit)
plot(values, type = "h", col = plot_col[1 + omit8], lwd = 2,
     ylim = c(0, 1.1 * max(values)), xlab = "Match (order in the data file)",
     ylab = "Cook\x27s distance")
text(which(omit8), values[omit8], "8-0", pos = 4, col = plot_col[2])
dev.off()

# Opponent-bootstrap intervals for the home-minus-away goal gaps in the
# executive summary. Resample whole opponents; both matches stay together.
set.seed(6134)
gap_boot <- replicate(49999L, {
  i <- sample(nrow(games), replace = TRUE)
  c(net = mean(attack[i] + defence[i]), attack = mean(attack[i]),
    defence = mean(defence[i]))
})
gap_ci <- apply(gap_boot, 1, quantile, probs = c(.025, .975))
contrast_ci <- quantile(gap_boot["attack", ] - gap_boot["defence", ], probs95)

gap_text <- function(k) paste(fmt(gap_ci[, k], 2), collapse = " to ")
# Largest standardised gap outside the lowest risk group (Figure S1), and the
# second-largest Cook's distance in the scoring model (Figure S2).
other_bin_max <- max(abs(bin_z[-1]))
score_cooks <- sort(cooks.distance(scored$fit), decreasing = TRUE)
print(list(gap_ci = gap_ci, other_bin_max = other_bin_max,
           next_cook = score_cooks[2]))

# Write LaTeX inputs so the figures, tables and text can be regenerated.
v <- c(
  AgeLoadBonf = pval(age_load_adj), AucCv = fmt(cv_auc, 2),
  MinutesAll = pct(minutes_all_r2, 0), MinutesPos = pct(minutes_r2, 0),
  BmiMax = fmt(bmi_max, 3), AltAic = fmt(alt_aic, 1), AltP = pval(ext_p),
  AltHigh = pct(alt_risk[2], 0), GrantZ = fmt(grantwick_z, 2),
  ClubMaxP = pval(club_p), PhiHits = phi_hits, PhiP = fmt(phi_p, 4),
  PhiPct = pct(phi_hits / length(sim_phi)), OrdLogAic = fmt(AIC(ord_log), 2),
  OrdLooMin = fmt(min(ord_loo), 2), OrdLooMax = fmt(max(ord_loo), 2),
  ShapeAge = pval(shape_p[1]), ShapeLoad = pval(shape_p[2]),
  ShapeHistory = pval(shape_p[3]), RiskGap = fmt(100 * risk_gap, 1),
  RiskBounds = paste(fmt(100 * risk_ci, 1), collapse = " to "),
  RiskLow = pct(prob[1], 0), RiskHigh = pct(prob[2], 0),
  HistoryPct = pct(injury_or[[1]][1] - 1, 0),
  AgeLoadP = pval(age_load_test["p"]), AicAdd = fmt(aic_add, 1),
  AicInt = fmt(aic_int, 1), LoadPrevP = pval(load_prev_test["p"]),
  RobustMaxP = pval(max(robust_p)),
  LoadOrTwenty = ratio_text(load_or_ages[[1]]),
  LoadOrTwentyFive = ratio_text(load_or_ages[[2]]),
  LoadOrThirty = ratio_text(load_or_ages[[3]]),
  RiskTwentyLow = risk_text(1), RiskTwentyHigh = risk_text(2),
  RiskTwentyFiveLow = risk_text(3), RiskTwentyFiveHigh = risk_text(4),
  RiskThirtyLow = risk_text(5), RiskThirtyHigh = risk_text(6),
  OlderHeavyN = older_heavy,
  AucAdd = fmt(auc_add, 2), AucInt = fmt(auc_int, 2),
  AshfordObs = ashford_obs, AshfordExp = fmt(ashford_exp, 2),
  AgeMedian = median(players$age), AgeMin = min(players$age),
  AgeMax = max(players$age),
  PosLow = pct(min(position_rates)), PosHigh = pct(max(position_rates)),
  HistNone = pct(history_rates[1]), HistTwoPlus = pct(history_rates[3]),
  BandYoungLow = age_load_cell(1, FALSE), BandYoungHigh = age_load_cell(1, TRUE),
  BandMidLow = age_load_cell(2, FALSE), BandMidHigh = age_load_cell(2, TRUE),
  BandLateLow = age_load_cell(3, FALSE), BandLateHigh = age_load_cell(3, TRUE),
  BandOldLow = age_load_cell(4, FALSE), BandOldHigh = age_load_cell(4, TRUE),
  ScoredHomeTotal = goal_totals$goals_scored[1],
  ScoredAwayTotal = goal_totals$goals_scored[2],
  AllowedHomeTotal = goal_totals$goals_conceded[1],
  AllowedAwayTotal = goal_totals$goals_conceded[2],
  MidScoredHome = fmt(mid_scored[1], 2), MidScoredAway = fmt(mid_scored[2], 2),
  MidAllowedHome = fmt(mid_allowed[1], 2),
  MidAllowedAway = fmt(mid_allowed[2], 2),
  ResidCor = fmt(resid_cor, 2), AllowGlmmVar = fmt(allow_glmm_var, 3),
  NoEightRankP = pval(no8_rank["p"]),
  PoLr = fmt(po_lr, 2), PoP = pval(po_p),
  PointsHome = points[["Home"]], PointsAway = points[["Away"]],
  TopObs = pct(top_obs, 1), TopFit = pct(top_fit, 0),
  ImpliedHomeWin = pct(implied_home[["Win"]], 0),
  ImpliedAwayWin = pct(implied_away[["Win"]], 0),
  LowExpectedPct = pct(bin_fit[1] / bin_n[1]),
  LowObservedPct = pct(bin_obs[1] / bin_n[1]),
  RankAvoidOR = fmt(cut1_rank[1], 2), RankWinOR = fmt(cut2_rank[1], 2),
  AwayAvoidOR = fmt(cut1_venue[1], 2), AwayWinOR = fmt(cut2_venue[1], 2),
  NetGapInterval = gap_text("net"), AttackGapInterval = gap_text("attack"),
  DefenceGapInterval = gap_text("defence"),
  OtherBinMax = fmt(other_bin_max, 2), NextScoreCook = fmt(score_cooks[2], 2),
  ClubSDMax = fmt(club_max),
  CalFive = pval(cal_p[1]), CalTen = pval(cal_p[2]),
  CalTwenty = pval(cal_p[3]), SparseN = unname(support["5", "4"]),
  NetGap = fmt(mean(attack + defence), 2), AttackGap = fmt(mean(attack), 2),
  DefenceGap = fmt(mean(defence), 2), Contrast = fmt(mean(contrast), 2),
  ContrastLow = fmt(contrast_ci[1], 2),
  ContrastHigh = fmt(contrast_ci[2], 2),
  AttackOmit = fmt(mean(attack[keep]), 2),
  DefenceOmit = fmt(mean(defence[keep]), 2),
  VenueBootLow = fmt(venue_boot_ci[1]), VenueBootHigh = fmt(venue_boot_ci[2]),
  PlayerN = nrow(players), ClubN = nlevels(players$team),
  TeamSizeMin = min(table(players$team)), TeamSizeMax = max(table(players$team)),
  OwnRank = setdiff(1:24, rank_values), AshfordN = sum(ashford),
  MatchN = nrow(matches), OpponentN = nlevels(matches$opponent),
  InjuryPct = pct(mean(players$injured)),
  InjuryDropP = paste(vapply(dropped$p, pval, character(1)), collapse = ", "),
  InjuryAicFull = fmt(AIC(injury_full), 1), InjuryAicFinal = fmt(AIC(injury),
    1),
  InjuryHistory = ratio_text(injury_or[[1]]), InjuryLoad = ratio_text(
    injury_or[[2]]),
  InjuryAge = ratio_text(injury_or[[3]]),
  QuasiAllowed = ratio_text(q_rr),
  VenueTestPrecise = fmt(allowed$venue_test["p"], 4),
  ClubFixedP = pval(club_fixed["p"]),
  InjuryCook = fmt(inj_cook, 3), InjuryBin = fmt(max(abs(bin_z)), 2),
  InjuryShift = pct(inj_loo_shift),
  HomeScored = fmt(goal_means$goals_scored[1], 2), AwayScored = fmt(
    goal_means$goals_scored[2], 2),
  HomeAllowed = fmt(goal_means$goals_conceded[1], 2), AwayAllowed = fmt(
    goal_means$goals_conceded[2], 2),
  ScoreInteraction = pval(scored$interaction["p"]), AllowInteraction = pval(
    allowed$interaction["p"]),
  ScoreRankP = pval(scored$rank_test["p"]), AllowRankP = pval(
    allowed$rank_test["p"]),
  ScoreVenueP = pval(scored$venue_test["p"]), AllowVenueP = pval(
    allowed$venue_test["p"]),
  ScoreAIC = fmt(scored$aic$AIC[1], 2), ScoreLogAIC = fmt(scored$aic$AIC[2],
    2),
  AllowAIC = fmt(allowed$aic$AIC[1], 2), AllowLogAIC = fmt(
    allowed$aic$AIC[2], 2),
  ScorePhi = fmt(scored$phi, 2), AllowPhi = fmt(allowed$phi, 2),
  ScoreFitP = pval(score_gof), AllowFitP = pval(allow_gof),
  ScoreDev = fmt(scored$dev, 1), AllowDev = fmt(allowed$dev, 1),
    GoalDf = scored$df,
  ScoreVenue = ratio_text(scored$venue), AllowVenue = ratio_text(
    allowed$venue),
  ScoreRank = ratio_text(scored$rank), AllowRank = ratio_text(allowed$rank),
  ScoreNoEight = ratio_text(rr(scores_no8, "home_awayAway")),
  ScoreGlmmVar = fmt(sigma_hat^2, 3), ScoreGlmmLrt = fmt(lrt_re, 2),
    ScoreGlmmP = pval(p_re),
  AllowNoInfluential = ratio_text(rr(allowed_loo, "home_awayAway")),
  AllowLogVenue = ratio_text(rr(allowed_log, "home_awayAway")),
  ScorePair = ratio_text(paired_scored), ScorePairNoEight = ratio_text(
    paired_no8),
  AllowPair = ratio_text(paired_allowed), ScoreCook = fmt(scored$cook, 2),
  AllowCook = fmt(allowed$cook, 2),
    AllowInfluentialRank = matches$opponent_rank[allowed$influential],
  OrdVenue = ratio_text(rr(ordinal, "home_awayAway")),
  OrdRank = ratio_text(rr(ordinal, "opponent_rank")),
  OrdVenueP = pval(ordinal_venue["p"]), OrdRankP = pval(ordinal_rank["p"]),
  OrdInteraction = pval(ordinal_inter_test["p"]),
  OrdAic = fmt(AIC(ordinal), 2), MultAic = fmt(AIC(nominal), 2),
  OrdGof = pval(ord_gof), OrdSim = length(sim_x2),
  LowBinObs = bin_obs[1],
  LowBinFit = fmt(bin_fit[1],2), LowBinN = bin_n[1],
  Strong = band_row(1), Middle = band_row(2), Lower = band_row(3),
  InjuryN = sum(players$injured),
  CutOne = ratio_text(cut1_venue),
  CutTwo = ratio_text(cut2_venue),

  RankAvoid = ratio_text(cut1_rank), RankWin = ratio_text(cut2_rank),
  ClogitAway = fmt(clogit_or, 2),
  OrdFit = fmt(ord_x2, 2), OrdSmall = sum(pred < 5),
  OrdNoEight = fmt(exp(coef(ordinal_no8)[["home_awayAway"]]), 3),
  HomeWin = pct(p12[1, "Win"], 0), AwayWin = pct(p12[2, "Win"], 0),
  rank_twelve_report,
  WinGap = fmt(100 * win_gap, 1),
  WinGapInterval = paste(fmt(100 * win_gap_ci, 1), collapse = "--"),
  BootstrapFits = format(sum(usable), big.mark = ","),
  RawHome = paste(raw_results["Home", c("Win", "Draw", "Loss")],
    collapse = "/"),
  RawAway = paste(raw_results["Away", c("Win", "Draw", "Loss")],
    collapse = "/"),
  DrawN = sum(raw_results[, "Draw"]), DiscordantN = home_only + away_only,
  HomeOnly = home_only, AwayOnly = away_only,
  HomeBetter = home_better, AwayBetter = away_better, SameResult = same_result,
  PairedResultP = pval(paired_result$p.value),
  WinPair = ratio_text(paired_win_or), WinPairP = pval(paired_wins$p.value)
)
# Names are the LaTeX controls used in main.tex.
stopifnot(all(grepl("^[A-Za-z]+$", names(v))), !anyDuplicated(names(v)),
  !anyNA(v))
writeLines(sprintf("\\newcommand{\\%s}{%s}", names(v), v), "report-values.tex")
write.csv(data.frame(label = names(v), value = unname(v)),
          "report-values.csv", row.names = FALSE)
print(sessionInfo())
