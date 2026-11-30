# 10b_clusters_silhueta.R - diagnóstico: curva de silhueta com diferentes conjuntos de entradas (sem atraso).
# Uso (da raiz): Rscript ml/10b_clusters_silhueta.R
source("R/funcoes.R"); suppressPackageStartupMessages(library(cluster))
hh <- fread("ml/saidas/clusters_estabelecimentos.csv")
conj <- list(
  `todas (volume, habilitação, natureza, região, %IV, %hormônio)` = c("log_volume", "habilitacao", "natureza", "regiao_est", "pct_estadio_iv", "pct_hormonio"),
  `sem região` = c("log_volume", "habilitacao", "natureza", "pct_estadio_iv", "pct_hormonio"),
  `só numéricas (volume, %IV, %hormônio)` = c("log_volume", "pct_estadio_iv", "pct_hormonio"))
hh[, log_volume := log1p(volume)]
for (v in c("habilitacao", "natureza", "regiao_est")) set(hh, j = v, value = factor(hh[[v]]))
res <- rbindlist(lapply(names(conj), function(nm) {
  D <- daisy(hh[, conj[[nm]], with = FALSE], metric = "gower")
  rbindlist(lapply(2:12, function(k) { set.seed(20121122); data.table(entradas = nm, k = k, silhueta = pam(D, k, diss = TRUE)$silinfo$avg.width) }))
}))
print(dcast(res, k ~ entradas, value.var = "silhueta")[, lapply(.SD, function(x) round(x, 3))])
fwrite(res, "ml/saidas/clusters_silhueta_diagnostico.csv")
