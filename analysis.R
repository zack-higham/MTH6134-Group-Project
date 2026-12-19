# Reproduce the Ashford United report from the two shared CSVs.
# Run from the project root with Rscript --vanilla analysis.R.
# Required packages: lme4, MASS, nnet and survival.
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
ratio_text <- function(x) paste0(fmt(x[1]), " (", fmt(x[2]), "--", fmt(x[3]),
  ")")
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

# --- Repo 04c_injury_extensions.R ---
m_age_squared <- update(injury, . ~ . + I(age**2))
lrt_age_sq <- anova(injury, m_age_squared, test = "Chisq")

int_1 <- update(injury, . ~ . + training_load:prev_injuries)
lrt_int1 <- anova(injury, int_1, test = "Chisq")

int_2 <- update(injury, . ~ . + position * training_load)
position_main <- update(injury, . ~ . + position)
lrt_int2 <- anova(position_main, int_2, test = "Chisq")

m_log <- glm(injured ~ age + training_load + prev_injuries + log(
  minutes_played + 1),
             family = binomial(link = "logit"), data = players)
lrt_log_min <- anova(injury, m_log, test = "Chisq")

m_probit <- glm(formula(injury), family = binomial(link = "probit"),
  data = players)
m_cloglog <- glm(formula(injury), family = binomial(link = "cloglog"),
  data = players)
extension_summary <- data.frame(
  Model = c("Logit (Base)", "Probit", "Cloglog"),
  AIC = c(AIC(injury), AIC(m_probit), AIC(m_cloglog)),
  ResidualDeviance = c(deviance(injury), deviance(m_probit), deviance(
    m_cloglog))
)
print(extension_summary)

# A level-by-level alternative checks the equal-step assumption.
factor_load <- update(injury, . ~ . - training_load + factor(training_load))
load_check <- lrt(injury, factor_load)
profile_data <- data.frame(age = 25, training_load = 3, prev_injuries = c(0,
  2))
profile_fit <- predict(injury, profile_data, type = "link", se.fit = TRUE)
injury_risk <- function(i) {
  limits <- plogis(profile_fit$fit[i] + qnorm(c(.025, .975)) *
    profile_fit$se.fit[i])
  paste0(pct(plogis(profile_fit$fit[i])), " (", paste(pct(limits),
    collapse = "--"), ")")
}
injury_or <- lapply(c("prev_injuries", "training_load", "age"), function(
  t) rr(injury, t))
injury_club_fixed <- update(injury, . ~ . + team)
club_fixed <- lrt(injury, injury_club_fixed)
injury_club <- lme4::glmer(injured ~ age + training_load + prev_injuries + (
  1 | team),
                           data = players, family = binomial, nAGQ = 1)
club_var <- as.numeric(lme4::VarCorr(injury_club)$team)
club_singular <- lme4::isSingular(injury_club)
club_lrt <- max(0, unname(lrt(injury, injury_club)["stat"]))
club_boundary <- if (club_lrt < 1e-7) 1 else .5 * pchisq(club_lrt, 1,
  lower.tail = FALSE)
# As in 11a, profile the club standard deviation, even at zero variance.
club_ci <- suppressMessages(confint(injury_club, method = "profile"))
sd_row <- setdiff(rownames(club_ci), names(lme4::fixef(injury_club)))
stopifnot(length(sd_row) == 1L)
club_max <- club_ci[sd_row, 2]
club_or <- exp(lme4::fixef(injury_club)[-1])
glm_or <- exp(coef(injury)[names(club_or)])
stopifnot(all(round(club_or, 3) == round(glm_or, 3)))

# Compare fitted conditional club effects and coefficients with the GLM.
print(lme4::ranef(injury_club)$team)
print(exp(cbind(GLMM = lme4::fixef(injury_club), GLM = coef(injury))))

# The Grantwick diagnostic is from the separate common-rate grouped model.
clubs <- aggregate(injured ~ team, players, sum)
clubs$n <- as.integer(table(players$team)[as.character(clubs$team)])
club_constant <- glm(cbind(injured, n - injured) ~ 1, binomial, data = clubs)
clubs$std_dev <- residuals(club_constant, type = "deviance") /
  sqrt(1 - hatvalues(club_constant))
grant <- clubs[grepl("^Grantwick", clubs$team), ]
stopifnot(nrow(grant) == 1L)
by_history <- tapply(players$injured, players$prev_injuries, mean)
by_load <- tapply(players$injured, players$training_load, mean)
# Pool the sparse injury-history tail for the descriptive table.
injury_groups <- transform(players,
                           load_band = factor(ifelse(training_load <= 3,
                             "1-3", "4-5")),
                           history_band = factor(pmin(prev_injuries, 2),
                             levels = 0:2,
                                                 labels = c("0", "1", "2+")))
injury_group_n <- xtabs(~ load_band + history_band, data = injury_groups)
injury_group_cases <- xtabs(injured ~ load_band + history_band,
  data = injury_groups)
injury_cell <- function(load, history) {
  cases <- injury_group_cases[load, history]
  n <- injury_group_n[load, history]
  paste0(cases, "/", n, " (", pct(cases / n), ")")
}
age_bands <- cut(players$age, c(-Inf, 22, 26, 30, Inf),
                 labels = c("22 or younger", "23--26", "27--30",
                   "31 or older"))
age_rates <- tapply(players$injured, age_bands, mean)
age_counts <- table(age_bands)
# Observed versus fitted across ten approximately equal-size risk bins.
risk <- fitted(injury)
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
X <- model.matrix(injury)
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

inj_cook <- max(cooks.distance(injury))
inj_loo <- update(injury, data = players[-which.max(cooks.distance(injury)), ])
inj_loo_shift <- max(abs(exp(coef(inj_loo)[-1] - coef(injury)[-1]) - 1))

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

# --- Repo 05e_goals_influence.R (Part 7: quasipoisson sensitivity check) ---
m_goals_q <- glm(goals_scored ~ home_away + opponent_rank,
                 family = quasipoisson, data = matches)
se_compare <- data.frame(
  term       = names(coef(scored$fit)),
  estimate   = round(coef(scored$fit), 4),
  se_poisson = round(sqrt(diag(vcov(scored$fit))), 4),
  se_quasi   = round(sqrt(diag(vcov(m_goals_q))), 4),
  row.names  = NULL
)
se_compare$ratio <- round(se_compare$se_quasi / se_compare$se_poisson, 3)
print(se_compare)

# --- Repo 11b_goals_opponent_glmm.R (Poisson GLMM with random opponent effect)
# ---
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
m_glmm_no8 <- lme4::glmer(goals_scored ~ home_away + opponent_rank + (1 |
  opponent),
                          family = poisson, data = no8, nAGQ = 25)
glmm_no8_singular <- lme4::isSingular(m_glmm_no8)
print(c(opp_var_agq = sigma_hat^2, opp_sd_agq = sigma_hat,
        lrt_re = lrt_re, p_re = p_re, no8_singular = glmm_no8_singular))

# Same-opponent check conditions away the opponent intercepts.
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
print(scored[c("aic", "interaction", "venue_test", "rank_test", "phi", "dev",
  "df")])
print(allowed[c("aic", "interaction", "venue_test", "rank_test", "phi",
  "dev", "df", "cook",
                "influential", "venue", "rank")])
print(c(club_var = club_var, club_lrt = club_lrt, boundary_p = club_boundary,
        singular = club_singular, grantwick = grant$std_dev))
print(c(bin_z = bin_z, injury_cook = inj_cook))
print(dropped)
print(rr(allowed_loo, "home_awayAway"))

# Q3. Ordered outcomes, PO check (09a), clogit (09c), and win diagnostics
# (05c).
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

# --- Repo 05c_win_diagnostics.R (win/not-win influence & Match 8/27 refits) ---
matches$win <- as.integer(matches$result == "Win")
m_win_no27 <- update(cut2, subset = -27)
m_win_no8  <- update(cut2, subset = -8)
# Compare win model coefficients after excluding influential observations
win_sensitivity <- rbind(
  Original = exp(coef(cut2)),
  Excluding_Match_27 = exp(coef(m_win_no27)),
  Excluding_Match_8 = exp(coef(m_win_no8))
)
print(win_sensitivity)
cut2_cook_max <- max(cooks.distance(cut2))
cut2_row8_cook <- cooks.distance(cut2)[8]
cut2_row8_hat  <- hatvalues(cut2)[8]

# --- Repo 09c_win_conditional_logistic.R (stratified by opponent_rank) ---
m_clogit <- survival::clogit(win ~ home_away + strata(opponent_rank),
                             method = "exact", data = matches)
clogit_or <- exp(coef(m_clogit))
clogit_ci <- exp(confint(m_clogit))
clogit_lrt_p <- as.numeric(summary(m_clogit)$logtest["pvalue"])
clogit_score_p <- as.numeric(summary(m_clogit)$sctest["pvalue"])

raw_results <- xtabs(~ home_away + result, data = matches)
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
stopifnot(abs(unname(clogit_or) - paired_win_or[1]) < 1e-6,
          sum(home_result == "Draw" & away_result == "Loss") == 1,
          sum(home_result == "Loss" & away_result == "Draw") == 0)
# Rank bands in the descriptive table also locate the points in Figs 2 and 3.
band_summary <- function(venue, band) {
  d <- matches[matches$home_away == venue & as.integer(
    matches$rank_band) == band, ]
  paste0(fmt(mean(d$goals_scored), 2), " / ", fmt(mean(d$goals_conceded), 2),
         " & ", paste(rev(as.integer(table(d$result))), collapse = "/"))
}
band_row <- function(band) {
  paste(sum(as.integer(matches$rank_band) == band)/2,
        band_summary("Home",band), band_summary("Away",band), sep = " & ")
}
print(list(ord_aic = AIC(ordinal, nominal),
           grouped_fit_p = ord_gof,
           ord_fit = ord_x2, ord_inter = ordinal_inter_test,
           ord_venue = ordinal_venue, ord_rank = ordinal_rank,
           cut2_cook_max = cut2_cook_max, cut2_row8_cook = cut2_row8_cook,
           clogit = c(OR = clogit_or, lower = clogit_ci[1],
             upper = clogit_ci[2],
                      lrt_p = clogit_lrt_p, score_p = clogit_score_p),
           exact_result = paired_result, exact_win = paired_wins,
           p12 = p12, p12_ci = prob_ci,
           bootstrap_success = sum(usable), bootstrap_attempts = length(
             usable),
           win_gap = win_gap, win_gap_ci = win_gap_ci))

# Decompose the home advantage in goal difference on a common scale.
# Opponent resampling preserves both fixtures and both goal counts.
home <- subset(matches, home_away == "Home")
away <- subset(matches, home_away == "Away")
games <- merge(home, away, by = "opponent_rank", suffixes = c("_h", "_a"))
stopifnot(nrow(games) == 23L, !anyDuplicated(games$opponent_rank))
attack <- with(games, goals_scored_h - goals_scored_a)
defence <- with(games, goals_conceded_a - goals_conceded_h)
contrast <- attack - defence
set.seed(6134)
contrast_boot <- replicate(49999L, mean(sample(contrast, replace = TRUE)))
contrast_ci <- quantile(contrast_boot, c(.025, .975))
keep <- games$opponent_rank != 24
print(c(attack = mean(attack), defence = mean(defence),
        difference = mean(contrast), contrast_ci,
        attack_no24 = mean(attack[keep]), defence_no24 = mean(defence[keep])))
print(table(home = home_result, away = away_result))

# PDF figures. Generate every panel from the fitted objects above.
dir.create("figures", showWarnings = FALSE)
palette <- c("#15547A", "#B54725", "#007B68")
par_report <- function(two = TRUE) {
  par(mfrow = c(1, if(two) 2 else 1), mar = c(3.45, 4.1, if(two) 1.6 else .6,
    .65),
      mgp = c(2.35, .45, 0), tcl = -.25, bty = "l", las = 1,
        col.axis = "#203A50",
      col.lab = "#203A50", col.main = "#163A54", cex.main = 1.04)
}
z <- qnorm(.975)
png("figures/injury.png", width = 1480, height = 490, res = 240,
  pointsize = 12)
par_report(FALSE)
history <- sort(unique(players$prev_injuries))
plot(range(history), c(0, .9), type = "n", xlab = "Previous injuries",
     ylab = "Injury risk", xaxt = "n")
axis(1, at = history)
for (i in 1:2) {
  load <- c(1, 5)[i]
  # Only plot histories seen at this load, across all ages.
  seen <- history[support[as.character(load), ] > 0]
  pr <- predict(injury, data.frame(age = 25, training_load = load,
                                   prev_injuries = seen), type = "link",
                                     se.fit = TRUE)
  polygon(c(seen, rev(seen)),
          plogis(c(pr$fit - z * pr$se.fit, rev(pr$fit + z * pr$se.fit))),
          border = NA, col = adjustcolor(palette[i], .16))
  lines(seen, plogis(pr$fit), col = palette[i], lwd = 2, lty = i)
  points(seen, plogis(pr$fit), col = palette[i], pch = c(16, 17)[i])
}
legend("topleft", c("Training load 1", "Training load 5"), col = palette[1:2],
       pch = c(16, 17), lwd = 2, lty = 1:2, bty = "n")
dev.off()

png("figures/goals.png", width = 1560, height = 503, res = 240, pointsize = 12)
par_report()
for (j in 1:2) {
  fit <- list(scored$fit, allowed$fit)[[j]]
  response <- c("goals_scored", "goals_conceded")[j]
  ranks <- seq(min(rank_values), max(rank_values))
  plot(range(ranks), c(0, 5.1), type = "n", xlab = "Opponent rank",
       ylab = "Goals per match", main = c("Scored", "Conceded")[j])
  for (i in 1:2) {
    pr <- predict(fit, nd(o_home[i], ranks), type = "link", se.fit = TRUE)
    polygon(c(ranks, rev(ranks)),
            exp(c(pr$fit - z * pr$se.fit, rev(pr$fit + z * pr$se.fit))),
            border = NA, col = adjustcolor(palette[i], .16))
    lines(ranks, exp(pr$fit), col = palette[i], lwd = 2, lty = i)
    observed <- matches[matches$home_away == o_home[i], ]
    centres <- tapply(observed$opponent_rank, observed$rank_band, mean)
    band_means <- tapply(observed[[response]], observed$rank_band, mean)
    points(centres, band_means, col = palette[i], pch = c(1, 2)[i], lwd = 1.3)
  }
  legend("topleft", o_home, col = palette[1:2], lwd = 2, lty = 1:2, bty = "n")
}
dev.off()

png("figures/outcomes.png", width = 1560, height = 490, res = 240,
  pointsize = 12)
par_report()
for (venue in o_home) {
  pr <- predict(ordinal, nd(venue, rank_values), type = "probs")
  matplot(rank_values, pr, type = "l", lwd = 2, lty = 1:3, col = palette,
          xlab = "Opponent rank", ylab = "Probability", ylim = c(0, 1.36),
            yaxs = "i", yaxt = "n",
          main = venue)
  axis(2, at = seq(0,1,.5))
  observed <- matches[matches$home_away == venue, ]
  centres <- tapply(observed$opponent_rank, observed$rank_band, mean)
  band_prop <- prop.table(table(observed$rank_band, observed$result), 1)
  for (j in 1:3) points(centres, band_prop[, j], col = palette[j], pch = j)
  legend("top", colnames(pr), col = palette, lty = 1:3, lwd = 2,
         horiz = TRUE, bty = "n", cex = 1, x.intersp = .5, seg.len = 1.45)
}
dev.off()

# Figure S1 uses exactly the same bins and variance as the text.
png("figures/supp_injury_binned.png", width = 1480, height = 525,
    res = 240, pointsize = 12)
par_report(FALSE)
plot(1:10, bin_z, type = "n", xlab = "Fitted risk group (lowest to highest)",
     ylab = "Standardised gap", xaxt = "n", ylim = c(-2.5,3.35))
axis(1, at = 1:10)
abline(h = 0, col = "grey55")
abline(h = c(-2,2), col = "grey50", lty = 2)
segments(1:10, 0, 1:10, bin_z, col = palette[1], lwd = 2)
points(1:10, bin_z, pch = 19, col = palette[1])
text(1, bin_z[1], paste(bin_obs[1], "observed,", fmt(bin_fit[1], 2),
  "expected"),
     pos = 4, col = palette[1])
dev.off()

# Figure S2 highlights the same match on each scale.
png("figures/supp_goals_influence.png", width = 1560, height = 585,
    res = 240, pointsize = 12)
par_report()
for (measure in c("Leverage", "Cook\x27s distance")) {
  values <- if (measure == "Leverage") hatvalues(scored$fit) else
    cooks.distance(scored$fit)
  plot(values, type = "h", col = palette[1 + omit8], lwd = 2,
       ylim = c(0, 1.15 * max(values)), xlab = "Match number", ylab = measure)
  text(which(omit8), values[omit8], "8-0", pos = 4, col = palette[2])
}
dev.off()

# Write LaTeX inputs so the figures, tables and text can be regenerated.
v <- c(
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
  MatchN = nrow(matches), OpponentN = nlevels(matches$opponent),
  InjuryPct = pct(mean(players$injured)),

  LowerLoadZero = injury_cell("1-3", "0"), HigherLoadZero = injury_cell(
    "4-5", "0"),
  LowerLoadOne = injury_cell("1-3", "1"), HigherLoadOne = injury_cell("4-5",
    "1"),
  LowerLoadSeveral = injury_cell("1-3", "2+"),
    HigherLoadSeveral = injury_cell("4-5", "2+"),
  AgeYoung = pct(age_rates[1]), AgeYoungN = unname(age_counts[1]),
  AgeOld = pct(age_rates[4]), AgeOldN = unname(age_counts[4]),
  InjuryDropP = paste(vapply(dropped$p, pval, character(1)), collapse = ", "),
  InjuryAicFull = fmt(AIC(injury_full), 1), InjuryAicFinal = fmt(AIC(injury),
    1),
  InjuryHistory = ratio_text(injury_or[[1]]), InjuryLoad = ratio_text(
    injury_or[[2]]),
  InjuryAge = ratio_text(injury_or[[3]]),
  InjuryAgeSqP = pval(lrt_age_sq[2, "Pr(>Chi)"]),
  InjuryIntLoadPrevP = pval(lrt_int1[2, "Pr(>Chi)"]),
  InjuryIntPosLoadP = pval(lrt_int2[2, "Pr(>Chi)"]),
  InjuryLogMinP = pval(lrt_log_min[2, "Pr(>Chi)"]),
  ClubFixedP = pval(club_fixed["p"]),
  ClubVar = fmt(club_var, 4), ClubLR = fmt(club_lrt, 3), ClubP = pval(
    club_boundary),
  GrantwickZ = fmt(grant$std_dev, 2), GrantwickCases = grant$injured,
    GrantwickN = grant$n,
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
  AgeProfileLow = injury_risk(1), AgeProfileHigh = injury_risk(2),
  LoadCheck = pval(load_check["p"]), LowBinObs = bin_obs[1],
  LowBinFit = fmt(bin_fit[1],2), LowBinN = bin_n[1],
  Strong = band_row(1), Middle = band_row(2), Lower = band_row(3),
  InjuryN = sum(players$injured),
  CutOne = ratio_text(cut1_venue),
  CutTwo = ratio_text(cut2_venue),
  CutOneRank = fmt(cut1_rank[1], 2), CutTwoRank = fmt(cut2_rank[1], 2),
  CutTwoCookMax = fmt(cut2_cook_max, 4), CutTwoRowEightCook = fmt(
    cut2_row8_cook, 5),
  ClogitAway = fmt(clogit_or, 3),
  OrdFit = fmt(ord_x2, 2), OrdSmall = sum(pred < 5),
  OrdNoEight = fmt(exp(coef(ordinal_no8)[["home_awayAway"]]), 3),
  HomeTwelve = paste(pct(p12[1, ], 0), collapse = ", "),
  AwayTwelve = paste(pct(p12[2, ], 0), collapse = ", "),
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
