# 11_clusters_regiao.R - D36: variante SEM região (PAM/Gower, k = 6) é a principal. Descreve, DEPOIS do agrupamento,
# a distribuição por região de cada cluster (estabelecimentos e pacientes) e sinaliza instabilidade / n pequeno.
# Uso (da raiz): Rscript ml/11_clusters_regiao.R
suppressPackageStartupMessages({ library(data.table); library(ggplot2) })
dout <- "ml/saidas"; dfig <- "ml/figuras"
e <- fread(file.path(dout, "clusters_estabelecimentos_sem_regiao.csv"), colClasses = list(character = "cnes"))
p <- fread(file.path(dout, "clusters_perfil_sem_regiao.csv"))
ROT <- c(`1` = "1 UNACON filantrópico", `2` = "2 CACON filantrópico, alto volume", `3` = "3 UNACON público",
         `4` = "4 CACON público, alto volume", `5` = "5 UNACON privado empresarial", `6` = "6 Sem habilitação oncológica")
reg <- c("Norte", "Nordeste", "Sudeste", "Sul", "Centro-Oeste")
e[, regiao_est := factor(regiao_est, levels = reg)]
t_est <- dcast(e[, .N, by = .(cluster, regiao_est)], cluster ~ regiao_est, value.var = "N", fill = 0, drop = FALSE)
t_pac <- dcast(e[, .(n = sum(n_pacientes)), by = .(cluster, regiao_est)], cluster ~ regiao_est, value.var = "n", fill = 0, drop = FALSE)
pct <- copy(t_pac); pct[, (reg) := lapply(.SD, function(x) x / rowSums(t_pac[, ..reg])), .SDcols = reg]
out <- merge(p[, .(cluster, n_estab, pacientes, atraso_ponderado, jaccard_bootstrap)],
             t_est[, c("cluster", reg), with = FALSE][, setnames(.SD, reg, paste0("estab_", reg))], by = "cluster")
out <- merge(out, pct[, setnames(.SD, reg, paste0("pct_pac_", reg))], by = "cluster")
out[, rotulo := ROT[as.character(cluster)]]
out[, alerta := fcase(jaccard_bootstrap < 0.6, sprintf("INSTÁVEL (Jaccard %.2f < 0,60; %d estabelecimentos): interpretar com cautela", jaccard_bootstrap, n_estab),
                      pacientes < 1000, sprintf("n pequeno (%d estabelecimentos, %d pacientes)", n_estab, pacientes), default = "")]
fwrite(out, file.path(dout, "clusters_principal_regiao.csv"))
print(out[, c("rotulo", "n_estab", "pacientes", "atraso_ponderado", "jaccard_bootstrap", paste0("estab_", reg), "alerta"), with = FALSE])
print(out[, c("rotulo", paste0("pct_pac_", reg)), with = FALSE][, lapply(.SD, function(x) if (is.numeric(x)) round(100 * x, 1) else x)])
lp <- melt(pct, id.vars = "cluster", variable.name = "regiao", value.name = "prop")[, rotulo := factor(ROT[as.character(cluster)], levels = rev(ROT))]
g <- ggplot(lp, aes(prop, rotulo, fill = factor(regiao, levels = reg))) + geom_col(width = 0.7) +
  scale_x_continuous(labels = scales::percent) + scale_fill_brewer(palette = "Set2") +
  labs(title = "Clusters de estabelecimentos (principal: PAM/Gower sem região, k = 6)",
       subtitle = "Distribuição das pacientes por região do estabelecimento (descrita após o agrupamento)\nCluster 4 instável (Jaccard 0,55); cluster 6 com n pequeno",
       x = "Pacientes", y = NULL, fill = "Região") + theme_minimal(base_size = 11) + theme(legend.position = "bottom")
ggsave(file.path(dfig, "clusters_principal_regiao.png"), g, width = 10, height = 5, dpi = 200, bg = "white")
