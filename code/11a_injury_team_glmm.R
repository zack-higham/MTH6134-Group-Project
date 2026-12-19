# 11a_injury_team_glmm.R - Week 11, Q1 (Liri)
# Does injury risk vary between clubs after adjusting for player characteristics?
# Run from the project root with lme4 installed. See notes/decision-notes.md.

source("code/00_load_data.R")
library(lme4)

# Keep 04b's predictors in both models. The random intercept is a shared
# shift in log odds for teammates, assumed normal with mean zero.
injury_glm <- glm(injured ~ age + training_load + prev_injuries,
                  data = players, family = binomial, na.action = na.fail)
injury_glmm <- glmer(injured ~ age + training_load + prev_injuries + (1 | team),
                     data = players, family = binomial, na.action = na.fail,
                     nAGQ = 1)
stopifnot(injury_glm$converged, injury_glmm@optinfo$conv$opt == 0,
          nobs(injury_glm) == nobs(injury_glmm))

# 1. Test the variance component on the same likelihood scale as the GLM.
# The Laplace fit (nAGQ = 1) matches Working V3. Under H0 the variance is
# on the boundary. For a positive statistic use the 50:50 mixture of a
# point mass at zero and chi-squared(1). At zero the full tail is 1.
ll_glm <- as.numeric(logLik(injury_glm))
ll_glmm <- as.numeric(logLik(injury_glmm))
lrt <- 2 * (ll_glmm - ll_glm)
if (lrt < -1e-7) stop("GLMM likelihood is below the nested GLM. Check the fit.")
if (abs(lrt) < 1e-7) lrt <- 0
p_boundary <- if (lrt == 0) 1 else 0.5 * pchisq(lrt, df = 1, lower.tail = FALSE)

# Profile once for the team SD and the three slopes. A zero estimate can
# still have a positive upper limit with only 24 teams.
team_var <- as.numeric(VarCorr(injury_glmm)$team)
ci_glmm <- confint(injury_glmm, method = "profile", level = 0.95)
sd_row <- setdiff(rownames(ci_glmm), names(fixef(injury_glmm)))
stopifnot(length(sd_row) == 1L)
team_test <- data.frame(
  players = nobs(injury_glmm), teams = nlevels(players$team),
  team_variance = team_var, team_sd = sqrt(team_var),
  sd_lower_95 = ci_glmm[sd_row, 1], sd_upper_95 = ci_glmm[sd_row, 2],
  singular = isSingular(injury_glmm),
  logLik_glm = ll_glm, logLik_glmm = ll_glmm,
  lrt = lrt, p_boundary = p_boundary,
  aic_glm = AIC(injury_glm), aic_glmm = AIC(injury_glmm)
)
print(team_test, row.names = FALSE)

# 2. Odds ratios for a one-unit increase, holding the other predictors fixed.
# The GLMM comparison is within a club. Both intervals use profile likelihood.
slopes <- c("age", "training_load", "prev_injuries")
ci_glm <- confint(injury_glm, parm = slopes, level = 0.95)
odds_ratios <- data.frame(
  term = slopes,
  glm_or = exp(coef(injury_glm)[slopes]),
  glm_lower_95 = exp(ci_glm[slopes, 1]), glm_upper_95 = exp(ci_glm[slopes, 2]),
  glmm_or = exp(fixef(injury_glmm)[slopes]),
  glmm_lower_95 = exp(ci_glmm[slopes, 1]), glmm_upper_95 = exp(ci_glmm[slopes, 2]),
  row.names = NULL
)
print(odds_ratios, digits = 4, row.names = FALSE)

# 3. Compare observed counts with the sum of individual risks under 04b.
# Unlike 05d's common-rate check, this allows the player mix to vary by club.
# The fitted team intercepts are conditional modes. With variance zero,
# every intercept shrinks to zero, even for teams with unusual raw counts.
effects <- ranef(injury_glmm)$team
club <- players$team
team_fit <- data.frame(
  team = levels(club), n = as.integer(table(club)),
  injured = as.integer(tapply(players$injured, club, sum)),
  expected_glm = as.numeric(tapply(fitted(injury_glm), club, sum)),
  expected_glmm = as.numeric(tapply(fitted(injury_glmm), club, sum)),
  team_log_odds = effects[levels(club), "(Intercept)"]
)
team_fit$odds_multiplier <- exp(team_fit$team_log_odds)
team_fit <- team_fit[order(team_fit$injured - team_fit$expected_glm), ]
grantwick <- team_fit$team == "Grantwick FC"
stopifnot(sum(grantwick) == 1L, all(is.finite(team_fit$team_log_odds)))
print(team_fit[grantwick, ], row.names = FALSE)

write.csv(team_test, "outputs/injury_glmm_random_effect_test.csv", row.names = FALSE)
write.csv(odds_ratios, "outputs/injury_glmm_odds_ratios.csv", row.names = FALSE)
write.csv(team_fit, "outputs/injury_glmm_team_effects.csv", row.names = FALSE)

# A Q-Q plot of 24 identical team effects would be uninformative here.
# Show the observed and expected counts, ordered by their difference.
png("outputs/injury_glmm_team_fit.png", width = 1420, height = 1320, res = 145)
par(mar = c(3.6, 10, 5.7, 1.5), las = 1, family = "sans", fg = "#23384C",
    col.axis = "#23384C", col.lab = "#23384C")
y <- seq_len(nrow(team_fit))
xmax <- ceiling(max(team_fit$injured, team_fit$expected_glm))
plot(NA, xlim = c(-0.25, xmax + 0.45), ylim = c(0.3, length(y) + 0.7),
     xaxs = "i", yaxs = "i", axes = FALSE, xlab = "", ylab = "")
mtext("Number of injured players", side = 1, line = 1.7, cex = 0.95)
title("Injuries by club", adj = 0, line = 3.55, col.main = "#142D46", cex.main = 1.35)
mtext("Expected counts account for age, training load and previous injuries.",
      side = 3, adj = 0, line = 2.1, cex = 0.9)
ticks <- seq(0, xmax, 2)
abline(v = ticks, col = "#E3E9EE")
axis(1, at = ticks, tick = FALSE, line = -0.5)
axis(2, at = y, labels = team_fit$team, tick = FALSE, line = -0.35, cex.axis = 0.86)
segments(team_fit$expected_glm, y, team_fit$injured, y, lwd = 2.5,
         col = ifelse(grantwick, "#CA692C", "#B0C0CD"))
points(team_fit$expected_glm, y, pch = 21, bg = "white", col = "#027C78", lwd = 2, cex = 1.25)
points(team_fit$injured, y, pch = 19, col = "#173F67", cex = 0.95)
legend("topleft", inset = c(0, -0.06), xpd = NA, horiz = TRUE, bty = "n",
       legend = c("Observed", "Expected under the player model"),
       pch = c(19, 21), col = c("#173F67", "#027C78"), pt.bg = "white", pt.lwd = 2,
       cex = 0.85)
dev.off()
