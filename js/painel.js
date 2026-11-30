// painel.js — página inicial: mapa de pontos (1 ponto = 1 município), placar, visões, ficha e tabela.
// D3 v7 + SVG + d3-zoom. Dados agregados e protegidos (D47, D50); nada individual.
(async function () {
  const S = window.S60, CINZA = "#E6E6E6";
  const [pg, pm, pd, ce, mort, ufs] = await Promise.all([
    S.carregar("painel_geo", ["n", "pct", "ic_inf", "ic_sup", "mediana", "fora_pct", "dist_med"]),
    S.carregar("painel_municipios", ["n", "pct", "ic_inf", "ic_sup", "mediana", "pct_eb", "fora_pct", "dist_med"]),
    S.carregar("painel_destinos", ["n", "pct"]),
    S.carregar("painel_centroides", ["lon", "lat"]),
    S.carregar("mortalidade_taxas", ["ano", "taxa", "obitos"]),
    S.json("geo/ufs.geojson")]);

  // ---------------- índices
  const G = {}; pg.forEach(r => { ((G[r.nivel] = G[r.nivel] || {})[r.geo] = G[r.nivel][r.geo] || {})[r.periodo] = r; });
  const M = {}; pm.forEach(r => { (M[r.cod_mun] = M[r.cod_mun] || {})[r.periodo] = r; });
  const D = {}; pd.forEach(r => { (D[r.cod_mun] = D[r.cod_mun] || []).push(r); });
  const C = new Map(ce.map(r => [r.cod_mun, r]));
  const UFS = Object.keys(S.UF_NOME).sort((a, b) => S.UF_NOME[a].localeCompare(S.UF_NOME[b], "pt-BR"));
  const featUF = new Map(ufs.features.map(f => [f.properties.abbrev_state, f]));
  const ANOS = { "Total": [2009, 2024], "2009–2013": [2009, 2013], "2014–2018": [2014, 2018], "2019–2021": [2019, 2021], "2022–2025": [2022, 2024] };
  const mortMedia = (local, per) => { const [a, b] = ANOS[per]; const v = mort.filter(r => r.local === local && r.ano >= a && r.ano <= b && r.preliminar !== "TRUE" && r.taxa != null);
    return v.length ? d3.mean(v, r => r.taxa) : null; };

  const PER_ORD = ["2009–2013", "2014–2018", "2019–2021", "2022–2025", "Total"];
  const PER_ROT = { "2009–2013": "2009–13", "2014–2018": "2014–18", "2019–2021": "2019–21", "2022–2025": "2022–25", "Total": "Total" };
  const VIS = [
    { k: "atraso", t: "Atraso", leg: "cor = % que começou depois de 60 dias", dom: [15, 80], fmt: v => S.f1(v) + "%" },
    { k: "dias", t: "Dias até o tratamento", leg: "cor = mediana de dias até o início", dom: [25, 110], fmt: v => S.f0(v) + " dias" },
    { k: "fora", t: "Tratadas fora do município", leg: "cor = % tratada fora do município onde mora", dom: [0, 100], fmt: v => S.f1(v) + "%" },
    { k: "mudanca", t: "Mudança no tempo", leg: "cor = variação da % > 60 dias de 2014–18 para 2022–25 (pontos percentuais)", dom: [-20, 20], fmt: v => (v > 0 ? "+" : "") + S.f1(v) + " pp" },
    { k: "mort", t: "Mortalidade", leg: "cor do estado = óbitos por câncer de mama por 100 mil mulheres (padronizada por idade)", dom: [8, 18], fmt: v => S.f1(v) + " por 100 mil" }];
  const est = { v: "atraso", p: "Total", sel: { nivel: "BR" } };

  // ---------------- valores por visão
  const linhaGeo = (nivel, id, per) => (G[nivel] && G[nivel][id] && G[nivel][id][per]) || null;
  const linhaMun = (cod, per) => (M[cod] && M[cod][per]) || null;
  function valorRow(r1, r2018, r2022, local) {
    if (est.v === "atraso") return r1 ? r1.pct : null;
    if (est.v === "dias") return r1 ? r1.mediana : null;
    if (est.v === "fora") return r1 ? r1.fora_pct : null;
    if (est.v === "mudanca") return r2018 && r2022 && r2018.pct != null && r2022.pct != null ? r2022.pct - r2018.pct : null;
    return null;
  }
  const valorMun = cod => valorRow(linhaMun(cod, est.p), linhaMun(cod, "2014–2018"), linhaMun(cod, "2022–2025"));
  function valorGeo(nivel, id) {
    if (est.v === "mort") return mortMedia(nivel === "BR" ? "Brasil" : id, est.p);
    return valorRow(linhaGeo(nivel, id, est.p), linhaGeo(nivel, id, "2014–2018"), linhaGeo(nivel, id, "2022–2025"));
  }
  const nMun = cod => { const r = linhaMun(cod, est.v === "mudanca" ? "2022–2025" : est.p); return r ? r.n : null; };
  const centro = () => est.v === "mudanca" ? 0 : (valorGeo("BR", "BR") != null ? valorGeo("BR", "BR") : 0);
  function escala() {
    const V = VIS.find(x => x.k === est.v), c = centro();
    const lo = Math.min(V.dom[0], c - 1), hi = Math.max(V.dom[1], c + 1);
    const it = t => t < 0.5 ? d3.interpolateRgb(S.AZ, CINZA)(t * 2) : d3.interpolateRgb(CINZA, S.LA)((t - 0.5) * 2);
    const s = d3.scaleDiverging(it).domain([lo, c, hi]).clamp(true);
    return { s, lo, c, hi, V };
  }

  // ---------------- controles
  const visBox = S.el("visoes");
  VIS.forEach(v => { const b = document.createElement("button"); b.type = "button"; b.className = "chip"; b.textContent = v.t; b.dataset.k = v.k; b.setAttribute("role", "tab");
    b.addEventListener("click", () => { est.v = v.k; tudo(); }); visBox.appendChild(b); });
  const selP = S.el("sel-periodo");
  PER_ORD.forEach(p => { const o = document.createElement("option"); o.value = p; o.textContent = PER_ROT[p]; selP.appendChild(o); });
  selP.addEventListener("change", () => { est.p = selP.value; tudo(); });
  const selUF = S.el("sel-uf");
  selUF.innerHTML = `<option value="">Escolha um estado</option>` + UFS.map(u => `<option value="${u}">${S.UF_NOME[u]}</option>`).join("");
  selUF.addEventListener("change", () => { if (selUF.value) selecionar({ nivel: "UF", id: selUF.value }, true); else selecionar({ nivel: "BR" }, true); });
  // busca: cidades, estados e regiões
  const opcoes = [{ t: "Brasil", s: { nivel: "BR" } }].concat(S.REGIOES.map(r => ({ t: "Região " + r, s: { nivel: "REG", id: r } })),
    UFS.map(u => ({ t: `${S.UF_NOME[u]} (${u})`, s: { nivel: "UF", id: u } })),
    ce.map(r => ({ t: `${r.nome_mun} (${r.uf})`, s: { nivel: "MUN", id: r.cod_mun } })));
  const mapaBusca = new Map(opcoes.map(o => [o.t.toLowerCase(), o.s]));
  S.el("busca-lista").innerHTML = opcoes.map(o => `<option value="${o.t.replace(/"/g, "&quot;")}">`).join("");
  const busca = S.el("busca");
  function buscar() { const q = busca.value.trim().toLowerCase(); if (!q) return;
    let s = mapaBusca.get(q);
    if (!s) { const o = opcoes.find(x => x.t.toLowerCase().startsWith(q)); if (o) s = o.s; }
    if (s) { selecionar(s, true); busca.blur(); } }
  busca.addEventListener("change", buscar);
  busca.addEventListener("keydown", e => { if (e.key === "Enter") { e.preventDefault(); buscar(); } });

  // ---------------- mapa
  const wrap = S.el("mapa-wrap"), svg = d3.select("#mapa"), dica = S.el("dica");
  let W, H, proj, path, g, gUF, gPts, gSel, zoom, kAtual = 1, rEsc;
  const maxN = d3.max(pm.filter(r => r.periodo === "Total"), r => r.n) || 1000;
  function montarMapa() {
    W = wrap.clientWidth; H = wrap.clientHeight; svg.selectAll("*").remove();
    proj = d3.geoMercator().fitExtent([[12, 12], [W - 12, H - 12]], ufs); path = d3.geoPath(proj);
    g = svg.append("g"); gUF = g.append("g"); gPts = g.append("g"); gSel = g.append("g");
    gUF.selectAll("path").data(ufs.features).join("path").attr("d", path).attr("vector-effect", "non-scaling-stroke")
      .on("click", (e, f) => { if (est.v === "mort") selecionar({ nivel: "UF", id: f.properties.abbrev_state }, true); })
      .on("mousemove", (e, f) => { if (est.v !== "mort") return; const u = f.properties.abbrev_state; const v = valorGeo("UF", u);
        mostrarDica(e, `<b>${S.UF_NOME[u]}</b><br>${v == null ? "sem valor" : VIS[4].fmt(v)}`); })
      .on("mouseleave", esconderDica);
    rEsc = d3.scaleSqrt().domain([10, maxN]).range([2, 20]).clamp(true);
    const pts = ce.map(r => { const xy = proj([r.lon, r.lat]); return { cod: r.cod_mun, x: xy[0], y: xy[1] }; });
    gPts.selectAll("circle").data(pts, d => d.cod).join("circle").attr("cx", d => d.x).attr("cy", d => d.y).attr("vector-effect", "non-scaling-stroke")
      .on("mousemove", (e, d) => { const c = C.get(d.cod), v = valorMun(d.cod), n = nMun(d.cod), V = VIS.find(x => x.k === est.v);
        mostrarDica(e, `<b>${c.nome_mun} (${c.uf})</b><br>${v == null ? "sem valor publicado" : V.fmt(v)}${n ? "<br>" + S.f0(n) + " mulheres" : ""}`); })
      .on("mouseleave", esconderDica)
      .on("click", (e, d) => { e.stopPropagation(); selecionar({ nivel: "MUN", id: d.cod }, false); });
    zoom = d3.zoom().scaleExtent([1, 60]).translateExtent([[-W, -H], [2 * W, 2 * H]])
      .on("zoom", e => { g.attr("transform", e.transform); kAtual = e.transform.k; raios(); esconderDica(); });
    svg.call(zoom).on("dblclick.zoom", null);
    svg.on("click", () => { if (est.sel.nivel === "MUN") fecharFicha(); });
  }
  function raios() {
    const k = Math.sqrt(kAtual);
    gPts.selectAll("circle").attr("r", d => { const n = nMun(d.cod), v = valorMun(d.cod); return (v == null ? (n ? rEsc(n) : 1.8) : rEsc(n)) / k; });
    gSel.selectAll("circle").attr("r", d => (rEsc(nMun(d.cod) || 10) + 4) / k);
  }
  function pintar() {
    const E = escala(), mortV = est.v === "mort";
    gUF.selectAll("path").attr("fill", f => mortV ? (v => v == null ? CINZA : E.s(v))(valorGeo("UF", f.properties.abbrev_state)) : "#FAFAFA")
      .attr("stroke", f => (est.sel.nivel === "UF" && est.sel.id === f.properties.abbrev_state) || (est.sel.nivel === "REG" && S.UF_REGIAO[f.properties.abbrev_state] === est.sel.id) ? "#111" : "#9a9a9a")
      .attr("stroke-width", f => est.sel.nivel === "UF" && est.sel.id === f.properties.abbrev_state ? 2.2 : 0.8)
      .style("cursor", mortV ? "pointer" : "default");
    gPts.style("display", mortV ? "none" : null);
    const ord = gPts.selectAll("circle").data().slice().sort((a, b) => (nMun(b.cod) || 0) - (nMun(a.cod) || 0)).map(d => d.cod);
    const pos = new Map(ord.map((c, i) => [c, i]));
    gPts.selectAll("circle").sort((a, b) => pos.get(a.cod) - pos.get(b.cod))
      .attr("fill", d => { const v = valorMun(d.cod); return v == null ? "none" : E.s(v); })
      .attr("fill-opacity", 0.9)
      .attr("stroke", d => valorMun(d.cod) == null ? "#b5b5b5" : "#fff")
      .attr("stroke-width", d => valorMun(d.cod) == null ? 0.8 : 0.5)
      .style("cursor", "pointer");
    raios(); anel(); legenda(E);
  }
  function anel() {
    const s = est.sel.nivel === "MUN" && C.get(est.sel.id) ? [est.sel.id] : [];
    gSel.selectAll("circle").data(s.map(c => { const r = C.get(c); const xy = proj([r.lon, r.lat]); return { cod: c, x: xy[0], y: xy[1] }; }), d => d.cod)
      .join("circle").attr("cx", d => d.x).attr("cy", d => d.y).attr("fill", "none").attr("stroke", "#111").attr("stroke-width", 2.5).attr("vector-effect", "non-scaling-stroke").style("pointer-events", "none");
    raios();
  }
  function mostrarDica(e, h) { const r = wrap.getBoundingClientRect(); dica.innerHTML = h; dica.style.display = "block";
    let x = e.clientX - r.left + 14, y = e.clientY - r.top + 14; if (x + 240 > r.width) x = e.clientX - r.left - 250; if (y + 80 > r.height) y = e.clientY - r.top - 80;
    dica.style.left = x + "px"; dica.style.top = y + "px"; }
  function esconderDica() { dica.style.display = "none"; }
  function zoomPara(feats) {
    if (!feats.length) { svg.transition().duration(500).call(zoom.transform, d3.zoomIdentity); return; }
    const b = path.bounds({ type: "FeatureCollection", features: feats });
    const sc = Math.min(40, 0.88 / Math.max((b[1][0] - b[0][0]) / W, (b[1][1] - b[0][1]) / H));
    const t = d3.zoomIdentity.translate(W / 2 - sc * (b[0][0] + b[1][0]) / 2, H / 2 - sc * (b[0][1] + b[1][1]) / 2).scale(sc);
    svg.transition().duration(600).call(zoom.transform, t);
  }
  S.el("z-mais").addEventListener("click", () => svg.transition().duration(250).call(zoom.scaleBy, 1.6));
  S.el("z-menos").addEventListener("click", () => svg.transition().duration(250).call(zoom.scaleBy, 1 / 1.6));
  S.el("z-reset").addEventListener("click", () => selecionar({ nivel: "BR" }, true));

  function legenda(E) {
    const grad = `linear-gradient(to right, ${S.AZ}, ${CINZA}, ${S.LA})`;
    const lab = v => E.V.fmt(v).replace(" por 100 mil", "").replace(" dias", "");
    const centroTxt = est.v === "mudanca" ? "0" : "Brasil " + lab(E.c);
    S.html("legenda", `<span class="escala"><span class="barra" style="background:${grad}"></span><span class="rot"><span>${lab(E.lo)}</span><span>${centroTxt}</span><span>${lab(E.hi)}</span></span></span>
      <span>${est.v === "mort" ? "" : "1 ponto = 1 município · tamanho = nº de mulheres · "}${E.V.leg}</span>
      ${est.v === "mort" ? "" : '<span><svg width="12" height="12" aria-hidden="true"><circle cx="6" cy="6" r="4.5" fill="none" stroke="#9a9a9a" stroke-width="1.3"/></svg> sem valor publicado</span>'}`);
  }

  // ---------------- placar
  function nomeSel(s) { if (s.nivel === "BR") return "Brasil"; if (s.nivel === "REG") return "Região " + s.id; if (s.nivel === "UF") return `${S.UF_NOME[s.id]} (${s.id})`;
    const c = C.get(s.id); return c ? `${c.nome_mun} (${c.uf})` : s.id; }
  function placar() {
    const s = est.sel, per = est.v === "mudanca" ? "Total" : est.p;
    const r = s.nivel === "MUN" ? linhaMun(s.id, per) : linhaGeo(s.nivel, s.nivel === "BR" ? "BR" : s.id, per);
    const br = linhaGeo("BR", "BR", per);
    S.el("pl-onde").textContent = nomeSel(s) + " · " + PER_ROT[per];
    const dif = r && r.pct != null && br ? r.pct - br.pct : null;
    const cards = [
      { v: r && r.pct != null ? S.f1(r.pct) + "%" : "—", r: "começaram depois de 60 dias", lar: true },
      { v: r ? S.f0(r.n) : "—", r: "mulheres" },
      { v: r && r.mediana != null ? S.f0(r.mediana) : "—", r: "dias (mediana) até o início" },
      { v: s.nivel === "BR" ? (br && br.fora_pct != null ? S.f0(br.fora_pct) + "%" : "—") : dif == null ? "—" : (dif > 0 ? "+" : "") + S.f1(dif) + " pp",
        r: s.nivel === "BR" ? "trataram fora do município" : `vs Brasil (${br ? S.f1(br.pct) + "%" : "—"})`, lar: s.nivel !== "BR" && dif != null && dif > 0 }];
    if (!r) cards[0].r = "sem valor publicado (grupo pequeno ou protegido)";
    S.html("placar", cards.map(c => `<div class="pc${c.lar ? " lar" : ""}"><span class="v">${c.v}</span><span class="r">${c.r}</span></div>`).join(""));
  }

  // ---------------- tabela
  let mostrar = 10;
  function linhasTabela() {
    const s = est.sel, per = est.v === "mudanca" ? "Total" : est.p;
    const mk = (nome, r, v, sel, alvo) => ({ nome, n: r ? r.n : null, pct: r ? r.pct : null, med: r ? r.mediana : null, fora: r ? r.fora_pct : null, v, sel, alvo });
    if (s.nivel === "BR" || s.nivel === "REG") return UFS.filter(u => s.nivel === "BR" || S.UF_REGIAO[u] === s.id)
      .map(u => mk(`${S.UF_NOME[u]} (${u})`, linhaGeo("UF", u, per), valorGeo("UF", u), false, { nivel: "UF", id: u }));
    const uf = s.nivel === "UF" ? s.id : (C.get(s.id) || {}).uf;
    return ce.filter(c => c.uf === uf && linhaMun(c.cod_mun, per)).map(c => mk(c.nome_mun, linhaMun(c.cod_mun, per), valorMun(c.cod_mun), s.nivel === "MUN" && s.id === c.cod_mun, { nivel: "MUN", id: c.cod_mun }));
  }
  function tabela() {
    const ls = linhasTabela(), muni = est.sel.nivel === "UF" || est.sel.nivel === "MUN";
    const V = VIS.find(x => x.k === est.v);
    const extra = est.v === "mudanca" ? "Mudança (pp)" : est.v === "mort" && !muni ? "Mortalidade" : null;
    const chave = est.v === "atraso" ? "pct" : est.v === "dias" ? "med" : est.v === "fora" ? "fora" : "v";
    ls.sort((a, b) => (b[chave] == null) - (a[chave] == null) || (b[chave] || 0) - (a[chave] || 0));
    const iSel = ls.findIndex(l => l.sel); if (iSel >= mostrar) mostrar = iSel + 1;
    const vis = ls.slice(0, mostrar);
    const th = `<tr><th>${muni ? "Município" : "Estado"}</th><th style="text-align:right">Mulheres</th><th style="text-align:right">% &gt; 60 dias</th><th style="text-align:right">Mediana (dias)</th><th style="text-align:right">Fora do município</th>${extra ? `<th style="text-align:right">${extra}</th>` : ""}</tr>`;
    const tr = vis.map((l, i) => `<tr data-i="${i}" class="${l.sel ? "sel" : ""}" tabindex="0"><td>${l.nome}</td><td style="text-align:right">${S.f0(l.n)}</td><td style="text-align:right">${l.pct == null ? "—" : S.f1(l.pct)}</td>
      <td style="text-align:right">${S.f0(l.med)}</td><td style="text-align:right">${l.fora == null ? "—" : S.f1(l.fora) + "%"}</td>${extra ? `<td style="text-align:right">${l.v == null ? "—" : V.fmt(l.v).replace(" por 100 mil", "")}</td>` : ""}</tr>`).join("");
    const titulo = muni ? `Municípios de ${S.UF_NOME[est.sel.nivel === "UF" ? est.sel.id : (C.get(est.sel.id) || {}).uf]} com valor publicado` : (est.sel.nivel === "REG" ? `Estados da região ${est.sel.id}` : "Estados");
    S.html("tabela", `<div class="fonte">${titulo} · ${ls.length} ${muni ? "municípios" : "estados"} · ${PER_ROT[est.v === "mudanca" ? "Total" : est.p]}</div>
      <div class="tabwrap"><table class="table table-sm tab-dados"><thead>${th}</thead><tbody>${tr}</tbody></table></div>
      ${ls.length > mostrar ? `<button class="btn btn-outline-primary" id="ver-mais" style="min-height:44px">${muni ? "Ver mais cidades" : "Ver mais"}</button>` : ""}`);
    S.el("tabela").querySelectorAll("tbody tr").forEach(t => { const f = () => selecionar(vis[+t.dataset.i].alvo, true);
      t.addEventListener("click", f); t.addEventListener("keydown", e => { if (e.key === "Enter") f(); }); });
    const vm = S.el("ver-mais"); if (vm) vm.addEventListener("click", () => { mostrar += 20; tabela(); });
  }

  // ---------------- ficha do município
  const ficha = S.el("ficha");
  // no celular a ficha vira janela que sobe de baixo: precisa sair do contêiner do mapa
  const mqCel = window.matchMedia("(max-width: 700px)");
  function posicionarFicha() { if (mqCel.matches) { if (ficha.parentElement !== document.body) document.body.appendChild(ficha); }
    else if (ficha.parentElement !== wrap) wrap.appendChild(ficha); }
  posicionarFicha(); mqCel.addEventListener("change", posicionarFicha);
  function fecharFicha() { ficha.classList.remove("aberta"); if (est.sel.nivel === "MUN") { const c = C.get(est.sel.id); selecionar(c ? { nivel: "UF", id: c.uf } : { nivel: "BR" }, false); } }
  S.el("ficha-fechar").addEventListener("click", e => { e.stopPropagation(); fecharFicha(); });
  function barra(rot, v, cor) { return `<span>${rot}</span><span class="b"><span style="width:${v == null ? 0 : Math.min(100, v)}%;background:${cor}"></span></span><span style="text-align:right">${v == null ? "—" : S.f1(v) + "%"}</span>`; }
  function abrirFicha(cod) {
    const c = C.get(cod); if (!c) return;
    const per = est.v === "mudanca" ? "Total" : est.p, r = linhaMun(cod, per), u = linhaGeo("UF", c.uf, per), br = linhaGeo("BR", "BR", per);
    const serie = ["2009–2013", "2014–2018", "2019–2021", "2022–2025"].map(p => ({ p: PER_ROT[p], v: (linhaMun(cod, p) || {}).pct }));
    const dest = (D[cod] || []).slice(0, 3);
    let h = `<h2>${c.nome_mun}</h2><div class="muted">${S.UF_NOME[c.uf]} (${c.uf})${c.nome_rs ? " · " + (/^regi/i.test(c.nome_rs) ? c.nome_rs.replace(/^Região/i, "Região de saúde") : "Região de saúde " + c.nome_rs) : ""} · ${PER_ROT[per]}</div>`;
    if (!r) h += `<p class="muted" style="margin-top:10px">Sem valor publicado neste período: menos de 10 pacientes ou valor protegido para não revelar grupos pequenos.</p>`;
    else {
      h += `<div class="big">${S.f1(r.pct)}%</div><div>começaram depois de 60 dias (IC 95%: ${S.f1(r.ic_inf)}–${S.f1(r.ic_sup)})</div>
        <div class="muted">${S.f0(r.n)} mulheres · mediana de ${S.f0(r.mediana)} dias até o início</div>
        <h3>Comparação (% &gt; 60 dias)</h3><div class="cmp">${barra("Município", r.pct, S.LA)}${barra(c.uf, u ? u.pct : null, "#888")}${barra("Brasil", br ? br.pct : null, S.AZ)}</div>
        <h3>Tratadas fora do município</h3><div>${r.fora_pct == null ? '<span class="muted">valor protegido (grupo pequeno)</span>' : `<b>${S.f1(r.fora_pct)}%</b>${r.dist_med != null ? ` · distância mediana de ${S.f0(r.dist_med)} km` : ""}`}</div>`;
    }
    h += `<h3>Principais hospitais de destino (2009–2025)</h3>` + (dest.length ? `<ol class="dest">${dest.map(d => `<li>${d.nome_estab || "CNES " + d.cnes} · ${S.f0(d.n)} mulheres · ${S.f1(d.pct)}% &gt; 60 dias</li>`).join("")}</ol>`
      : `<p class="muted">Nenhum fluxo publicável (grupos pequenos).</p>`);
    h += `<h3>Por período (% &gt; 60 dias)</h3><div id="mini-serie"></div>`;
    S.html("ficha-corpo", h); ficha.classList.add("aberta");
    const pts = serie.filter(s => s.v != null);
    const fig = Plot.plot({ width: 290, height: 120, marginLeft: 34, marginBottom: 24, x: { domain: serie.map(s => s.p), label: null }, y: { domain: [0, 100], label: null, ticks: 3, grid: true, tickFormat: d => d + "%" },
      marks: [Plot.line(pts, { x: "p", y: "v", stroke: S.LA, strokeWidth: 2.5 }), Plot.dot(pts, { x: "p", y: "v", fill: S.LA, r: 4 }),
        Plot.text(pts, { x: "p", y: "v", text: d => S.f0(d.v), dy: -10, fontSize: 11 }),
        br ? Plot.ruleY([linhaGeo("BR", "BR", "Total").pct], { stroke: S.AZ, strokeDasharray: "3,3" }) : null],
      caption: pts.length < 4 ? "Períodos sem ponto: valor protegido." : null });
    S.desenhar("mini-serie", fig);
  }

  // ---------------- seleção, URL e atualização
  function selecionar(s, comZoom) {
    est.sel = s; mostrar = 10;
    if (s.nivel !== "MUN") ficha.classList.remove("aberta");
    selUF.value = s.nivel === "UF" ? s.id : s.nivel === "MUN" ? ((C.get(s.id) || {}).uf || "") : "";
    if (comZoom) {
      if (s.nivel === "BR") zoomPara([]);
      else if (s.nivel === "REG") zoomPara(UFS.filter(u => S.UF_REGIAO[u] === s.id).map(u => featUF.get(u)).filter(Boolean));
      else if (s.nivel === "UF") zoomPara([featUF.get(s.id)].filter(Boolean));
      else { const c = C.get(s.id); if (c) zoomPara([featUF.get(c.uf)].filter(Boolean)); }
    }
    if (s.nivel === "MUN") abrirFicha(s.id);
    atualizar();
  }
  function hash() {
    const p = new URLSearchParams(); p.set("v", est.v); p.set("p", est.p);
    if (est.sel.nivel === "UF") p.set("uf", est.sel.id); if (est.sel.nivel === "REG") p.set("reg", est.sel.id); if (est.sel.nivel === "MUN") p.set("mun", est.sel.id);
    history.replaceState(null, "", "#" + p.toString());
  }
  function atualizar() {
    visBox.querySelectorAll(".chip").forEach(b => { b.classList.toggle("ativo", b.dataset.k === est.v); b.setAttribute("aria-selected", b.dataset.k === est.v); });
    selP.value = est.p; selP.disabled = est.v === "mudanca"; selP.title = est.v === "mudanca" ? "A mudança compara 2014–18 com 2022–25" : "";
    pintar(); placar(); tabela(); hash();
    if (est.sel.nivel === "MUN" && ficha.classList.contains("aberta")) abrirFicha(est.sel.id);
  }
  function tudo() { atualizar(); }

  // estado inicial pela URL (#v=atraso&p=Total&uf=SP | mun=355030 | reg=Sul)
  montarMapa();
  const h0 = location.hash.replace(/^#/, "");
  if (h0 === "como-ler" || h0 === "fontes") { S.abrirModal(h0); history.replaceState(null, "", location.pathname); }
  function deHash(h, comZoom) {
    const q = new URLSearchParams(h.includes("=") ? h : "");
    if (VIS.some(v => v.k === q.get("v"))) est.v = q.get("v");
    if (PER_ORD.includes(q.get("p"))) est.p = q.get("p");
    let s0 = { nivel: "BR" };
    if (q.get("uf") && S.UF_NOME[q.get("uf")]) s0 = { nivel: "UF", id: q.get("uf") };
    if (q.get("reg") && S.REGIOES.includes(q.get("reg"))) s0 = { nivel: "REG", id: q.get("reg") };
    if (q.get("mun") && C.get(q.get("mun"))) s0 = { nivel: "MUN", id: q.get("mun") };
    selecionar(s0, comZoom);
  }
  deHash(h0, true);
  // links da barra superior que abrem as janelas na própria página
  document.querySelectorAll('a[href$="index.html#como-ler"], a[href$="index.html#fontes"]').forEach(a => a.addEventListener("click", e => {
    e.preventDefault(); S.abrirModal(a.getAttribute("href").split("#")[1]); }));
  window.addEventListener("hashchange", () => { const h = location.hash.replace("#", ""); if (h === "como-ler" || h === "fontes") { S.abrirModal(h); hash(); } else if (h.includes("=")) deHash(h, true); });
  let rz; window.addEventListener("resize", () => { clearTimeout(rz); rz = setTimeout(() => { montarMapa(); pintar(); }, 250); });
})();
