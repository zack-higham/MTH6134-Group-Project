source("code/00_load_data.R")
library(survival)

#Step 1: Prepare binary win outcome & inspect discordant pairs ---
matches$win = as.integer(matches$result == "W")

# Reshape to wide format by opponent_rank to see discordant pairs directly
# Discordant pairs have one win and one non-win.
wide_matches = reshape(
  matches[, c("opponent_rank", "home_away", "win")],
  idvar = "opponent_rank",
  timevar = "home_away",
  direction = "wide"
)
pair_tab = table(Home_Win = wide_matches$win.Home, Away_Win = wide_matches$win.Away)
print(pair_tab)

# FINDING: Cross-tabulating the 23 pairs shows how many opponents had discordant outcomes. 
# (won at home but lost/drew away, or vice versa) vs concordant outcomes
# (won/failed to win both). Only discordant pairs contribute info to the conditional likelihood.

#Step 2: Fit Conditional Logistic Regression (stratified by opponent_rank) ---
# Ensure Home is the baseline reference level so home_awayAway gives Away vs Home OR
matches$home_away = relevel(factor(matches$home_away), ref = "Home")

m_clogit <- clogit(win ~ home_away + strata(opponent_rank), 
                   method = "exact", 
                   data = matches)
summary(m_clogit)

# Exact conditional likelihood, with a large-sample Wald interval.
or_est <- exp(coef(m_clogit))
ci_est <- exp(confint(m_clogit))
# Exact two-sided test and interval for the odds of an away-only win
# relative to a home-only win among discordant opponents.
away_only <- pair_tab["0", "1"]
home_only <- pair_tab["1", "0"]
exact <- binom.test(away_only, away_only + home_only)
exact_odds <- exact$conf.int / (1 - exact$conf.int)
stopifnot(abs(or_est - away_only / home_only) < 1e-6)

# Extract both LRT and Score test (Score test = McNemar's chi-squared without continuity correction)
lrt_stat   <- as.numeric(summary(m_clogit)$logtest["test"])
lrt_pval   <- as.numeric(summary(m_clogit)$logtest["pvalue"])
score_stat <- as.numeric(summary(m_clogit)$sctest["test"])
score_pval <- as.numeric(summary(m_clogit)$sctest["pvalue"])

results_df <- data.frame(
  Term        = names(coef(m_clogit)),
  OR          = or_est,
  CI_Lower    = ci_est[1],
  CI_Upper    = ci_est[2],
  LRT_Chisq   = lrt_stat,
  LRT_p       = lrt_pval,
  Score_Chisq = score_stat,
  Score_p     = score_pval,
  df          = 1,
  Exact_Lower = exact_odds[1],
  Exact_Upper = exact_odds[2],
  Exact_p     = exact$p.value
)

print(results_df)
write.csv(results_df, "outputs/win_conditional_logistic.csv", row.names = FALSE)


# There were 3 away-only wins and 11 home-only wins (OR 0.273).
# CI_Lower/Upper are Wald limits (0.076, 0.978). The asymptotic
# likelihood-ratio and score tests give p = 0.0275 and 0.0325.
# With only 14 discordant pairs, report the exact binomial comparison
# (95% interval 0.049 to 1.032, p = 0.0574). The direction is consistent
# with the rank-adjusted win model, with substantial uncertainty.
