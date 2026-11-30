// painel.js — página inicial: mapa de pontos (município ou região de saúde), placar, visões, filtros, ficha e tabela.
// D3 v7 + SVG + d3-zoom. Só dados agregados e protegidos (D47, D50); nada individual. Correções de D52.
(async function () {
  const S = window.S60;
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
  // códigos do SIA para regiões administrativas do DF (5300xx) não têm centroide no IBGE:
  // entram em volta do centroide de Brasília, identificados pelo código
  const df = ce.find(r => r.cod_mun === "530010");
  if (df) { const extras = Object.keys(M).filter(c => c.startsWith("53") && !ce.some(r => r.cod_mun === c)).sort();
    extras.forEach((c, i) => { const a = 2 * Math.PI * i / extras.length;
      ce.push({ cod_mun: c, nome_mun: `DF, região administrativa (código ${c})`, uf: "DF", rs: df.rs, nome_rs: df.nome_rs, lon: df.lon + 0.22 * Math.cos(a), lat: df.lat + 0.18 * Math.sin(a) }); }); }
  const C = new Map(ce.map(r => [r.cod_mun, r]));
  const UFS = Object.keys(S.UF_NOME).sort((a, b) => S.UF_NOME[a].localeCompare(S.UF_NOME[b], "pt-BR"));
  const featUF = new Map(ufs.features.map(f => [f.properties.abbrev_state, f]));
  // regiões de saúde: centroide = média dos centroides dos municípios (geografia pública)
  const RS = new Map();
  ce.forEach(c => { if (!c.rs || /999$/.test(c.rs)) return; const r = RS.get(c.rs) || { id: c.rs, nome: c.nome_rs, uf: c.uf, lon: 0, lat: 0, k: 0 };
    r.lon += c.lon; r.lat += c.lat; r.k++; RS.set(c.rs, r); });
  RS.forEach(r => { r.lon /= r.k; r.lat /= r.k; });
  const ANOS = { "Total": [2009, 2024], "2009–2013": [2009, 2013], "2014–2018": [2014, 2018], "2019–2021": [2019, 2021], "2022–2025": [2022, 2024] };
  const mortMedia = (local, per) => { const [a, b] = ANOS[per]; const v = mort.filter(r => r.local === local && r.ano >= a && r.ano <= b && r.preliminar !== "TRUE" && r.taxa != null);
    return v.length ? d3.mean(v, r => r.taxa) : null; };
  const PER_ORD = ["2009–2013", "2014–2018", "2019–2021", "2022–2025", "Total"];
  const PER_ROT = { "2009–2013": "2009–13", "2014–2018": "2014–18", "2019–2021": "2019–21", "2022–2025": "2022–25", "Total": "Total" };
  const CORES = [S.AZ, "#8FB0E0", "#A6A6A6", "#F4B266", S.LA];
  const VIS = [
    { k: "atraso", t: "Atraso", leg: "% que começou depois de 60 dias", passos: [3, 10], un: "%", fmt: v => S.f1(v) + "%" },
    { k: "dias", t: "Dias até o tratamento", leg: "mediana de dias até o início", passos: [5, 15], un: " dias", fmt: v => S.f0(v) + " dias" },
    { k: "fora", t: "Tratadas fora do município", leg: "% tratada fora do município onde mora", passos: [3, 10], un: "%", fmt: v => S.f1(v) + "%" },
    { k: "mudanca", t: "Mudança no tempo", leg: "variação da % > 60 dias, 2014–18 → 2022–25", passos: [3, 10], un: " pp", fmt: v => (v > 0 ? "+" : "") + S.f1(v) + " pp" },
    { k: "mort", t: "Mortalidade", leg: "óbitos por 100 mil mulheres (padronizada), por estado", passos: [0.5, 1.5], un: "", fmt: v => S.f1(v) + " por 100 mil" }];
  const est = { v: "atraso", p: "Total", u: "mun", sel: { nivel: "BR" } };
  const V = () => VIS.find(x => x.k === est.v);
  const perEf = () => est.v === "mudanca" ? "Total" : est.p;

  // ---------------- linhas e valores
  const linhaGeo = (nivel, id, per) => (G[nivel] && G[nivel][id] && G[nivel][id][per]) || null;
  const linhaMun = (cod, per) => (M[cod] && M[cod][per]) || null;
  const linhaU = (u, id, per) => u === "mun" ? linhaMun(id, per) : linhaGeo("RS", id, per);
  // cor: taxa suavizada (empirical Bayes) nos municípios, nas visões de atraso; bruta no resto (D52)
  function valorCor(u, id) {
    const eb = u === "mun";
    if (est.v === "mudanca") { const a = linhaU(u, id, "2014–2018"), b = linhaU(u, id, "2022–2025"); if (!a || !b) return null;
      const va = eb ? a.pct_eb : a.pct, vb = eb ? b.pct_eb : b.pct; return va == null || vb == null ? null : vb - va; }
    const r = linhaU(u, id, est.p); if (!r) return null;
    if (est.v === "atraso") return eb ? r.pct_eb : r.pct;
    if (est.v === "dias") return r.mediana;
    if (est.v === "fora") return r.fora_pct;
    return null;
  }
  // valores exibidos (tabela/ficha): taxa bruta
  function valorBruto(nivel, id) {
    if (est.v === "mort") return nivel === "UF" || nivel === "BR" ? mortMedia(nivel === "BR" ? "Brasil" : id, est.p) : null;
    const lin = p => nivel === "MUN" ? linhaMun(id, p) : linhaGeo(nivel, id, p);
    if (est.v === "mudanca") { const a = lin("2014–2018"), b = lin("2022–2025"); return a && b && a.pct != null && b.pct != null ? b.pct - a.pct : null; }
    const r = lin(est.p); if (!r) return null;
    return est.v === "atraso" ? r.pct : est.v === "dias" ? r.mediana : r.fora_pct;
  }
  const nU = (u, id) => { const r = linhaU(u, id, est.v === "mudanca" ? "2022–2025" : est.p); return r ? r.n : null; };
  const centro = () => est.v === "mudanca" ? 0 : (valorBruto("BR", "BR") != null ? valorBruto("BR", "BR") : 0);
  function cortes() { const c = centro(), [a, b] = V().passos; return [c - b, c - a, c + a, c + b]; }
  function classe(v) { const k = cortes(); return v < k[0] ? 0 : v < k[1] ? 1 : v <= k[2] ? 2 : v < k[3] ? 3 : 4; }
  const cor = v => v == null ? null : CORES[classe(v)];

  // ---------------- controles: visões, unidade, período, estado, busca
  const visBox = S.el("visoes");
  VIS.forEach(v => { const b = document.createElement("button"); b.type = "button"; b.className = "chip"; b.textContent = v.t; b.dataset.k = v.k; b.setAttribute("role", "tab");
    b.addEventListener("click", () => { est.v = v.k; atualizar(); }); visBox.appendChild(b); });
  const segU = S.el("sel-unidade");
  [["mun", "Município"], ["rs", "Região de saúde"]].forEach(([k, t]) => { const b = document.createElement("button"); b.type = "button"; b.textContent = t; b.dataset.u = k;
    b.setAttribute("role", "radio"); b.addEventListener("click", () => { est.u = k; desenharPontos(); if (est.sel.nivel === "MUN" || est.sel.nivel === "RS") selecionar(subirSel(), false); else atualizar(); });
    segU.appendChild(b); });
  const selP = S.el("sel-periodo");
  PER_ORD.forEach(p => { const o = document.createElement("option"); o.value = p; o.textContent = PER_ROT[p]; selP.appendChild(o); });
  selP.addEventListener("change", () => { est.p = selP.value; atualizar(); });
  const selUF = S.el("sel-uf");
  selUF.innerHTML = `<option value="">Brasil (todos)</option>` + UFS.map(u => `<option value="${u}">${S.UF_NOME[u]}</option>`).join("");
  selUF.addEventListener("change", () => { selecionar(selUF.value ? { nivel: "UF", id: selUF.value } : { nivel: "BR" }, true); fecharFiltros(); });
  const opcoes = [{ t: "Brasil", s: { nivel: "BR" } }].concat(S.REGIOES.map(r => ({ t: "Região " + r, s: { nivel: "REG", id: r } })),
    UFS.map(u => ({ t: `${S.UF_NOME[u]} (${u})`, s: { nivel: "UF", id: u } })),
    [...RS.values()].map(r => ({ t: `Região de saúde ${r.nome} (${r.uf})`, s: { nivel: "RS", id: r.id } })),
    ce.map(r => ({ t: `${r.nome_mun} (${r.uf})`, s: { nivel: "MUN", id: r.cod_mun } })));
  const mapaBusca = new Map(opcoes.map(o => [o.t.toLowerCase(), o.s]));
  S.el("busca-lista").innerHTML = opcoes.map(o => `<option value="${o.t.replace(/"/g, "&quot;")}">`).join("");
  const busca = S.el("busca");
  function buscar() { const q = busca.value.trim().toLowerCase(); if (!q) return;
    let s = mapaBusca.get(q); if (!s) { const o = opcoes.find(x => x.t.toLowerCase().startsWith(q)) || opcoes.find(x => x.t.toLowerCase().includes(q)); if (o) s = o.s; }
    if (s) { if (s.nivel === "RS" && est.u !== "rs") { est.u = "rs"; desenharPontos(); } if (s.nivel === "MUN" && est.u !== "mun") { est.u = "mun"; desenharPontos(); }
      selecionar(s, true); busca.blur(); fecharFiltros(); } }
  busca.addEventListener("change", buscar);
  busca.addEventListener("keydown", e => { if (e.key === "Enter") { e.preventDefault(); buscar(); } });
  // janela de filtros (celular)
  const fp = S.el("filtros-painel"), btnF = S.el("btn-filtros");
  function fecharFiltros() { fp.classList.remove("aberto"); btnF.setAttribute("aria-expanded", "false"); }
  btnF.addEventListener("click", () => { const ab = !fp.classList.contains("aberto"); fp.classList.toggle("aberto", ab); btnF.setAttribute("aria-expanded", ab); });
  S.el("fp-fechar").addEventListener("click", fecharFiltros);

  // ---------------- mapa
  const wrap = S.el("mapa-wrap"), svg = d3.select("#mapa"), dica = S.el("dica");
  const mqCel = window.matchMedia("(max-width: 768px)");
  let W, H, proj, path, g, gUF, gVazio, gPts, zoom, kAtual = 1, rEsc, qt, unidades = [], comVAtual = [];
  const EXP = 0.35;   // raio na tela = raio_base × k^0,35: aproximar separa os pontos (D53)
  const rTela = n => rEsc(n) * Math.pow(kAtual, EXP);
  const maxN = Math.max(d3.max(pm.filter(r => r.periodo === "Total"), r => r.n) || 1000, 1000);
  function montarMapa() {
    W = wrap.clientWidth; H = wrap.clientHeight; svg.selectAll("*").remove(); kAtual = 1;
    proj = d3.geoMercator().fitExtent([[8, 8], [W - 8, H - 8]], ufs); path = d3.geoPath(proj);
    g = svg.append("g"); gUF = g.append("g"); gVazio = g.append("g"); gPts = g.append("g");
    gUF.selectAll("path").data(ufs.features).join("path").attr("d", path).attr("vector-effect", "non-scaling-stroke");
    rEsc = d3.scaleSqrt().domain([10, maxN]).range([2.2, 20]).clamp(true);
    zoom = d3.zoom().scaleExtent([1, 60]).translateExtent([[-W, -H], [2 * W, 2 * H]])
      .filter(e => e.type.startsWith("touch") ? e.touches.length >= 2 : (!e.ctrlKey || e.type === "wheel") && !e.button)
      .on("zoom", e => { g.attr("transform", e.transform); kAtual = e.transform.k; raios(); esconderDica(); });
    svg.call(zoom).on("dblclick.zoom", null);
    svg.style("touch-action", mqCel.matches ? "pan-y" : "none");
    // toque/clique: todos os pontos cujo círculo contém o ponto tocado; 1 → seleciona; 2+ → mini-lista (D53)
    svg.on("click", e => { fecharEscolha();
      const sob = sobOPonteiro(e), nuc = nucleo(e, sob);
      if (sob.length === 1) selecionar({ nivel: est.u === "mun" ? "MUN" : "RS", id: sob[0].id }, false);
      else if (nuc) selecionar({ nivel: est.u === "mun" ? "MUN" : "RS", id: nuc.id }, false);   // toque no miolo de um só ponto
      else if (sob.length > 1) abrirEscolha(e, sob);
      else { const u = maisProximo(e, 14); if (u) selecionar({ nivel: est.u === "mun" ? "MUN" : "RS", id: u.id }, false);
        else if (est.v === "mort") { const f = ufSob(e); if (f) selecionar({ nivel: "UF", id: f }, true); }
        else if (est.sel.nivel === "MUN" || est.sel.nivel === "RS") fecharFicha(); } });
    svg.on("mousemove", e => { if (mqCel.matches) return; const sob = sobOPonteiro(e), nuc = nucleo(e, sob); const u = nuc || (sob.length ? sob[sob.length - 1] : maisProximo(e, 8));
      if (u) { const v = valorBruto(est.u === "mun" ? "MUN" : "RS", u.id), n = nU(est.u, u.id);
        mostrarDica(e, `<b>${u.nome}</b><br>${v == null ? "sem dados suficientes" : V().fmt(v)}${n && v != null ? "<br>" + S.f0(n) + " mulheres" : ""}${sob.length > 1 ? `<br><i>+ ${sob.length - 1} ${sob.length - 1 === 1 ? "município" : "municípios"} aqui (clique para escolher)</i>` : ""}`); }
      else if (est.v === "mort") { const f = ufSob(e); if (f) { const v = valorBruto("UF", f); mostrarDica(e, `<b>${S.UF_NOME[f]}</b><br>${v == null ? "sem valor" : V().fmt(v)}`); } else esconderDica(); }
      else esconderDica(); });
    svg.on("mouseleave", esconderDica);
    let tAviso; svg.node().addEventListener("touchmove", e => { if (e.touches.length === 1) { const a = S.el("aviso-toque"); a.classList.add("visivel"); clearTimeout(tAviso); tAviso = setTimeout(() => a.classList.remove("visivel"), 1600); } }, { passive: true });
    desenharPontos();
  }
  function ufSob(e) { const [x, y] = d3.pointer(e, g.node()); const ll = proj.invert([x, y]); const f = ufs.features.find(f => d3.geoContains(f, ll)); return f ? f.properties.abbrev_state : null; }
  // pontos com valor cujo círculo (na tela) contém o ponteiro, na ordem de desenho (o último fica por cima)
  function sobOPonteiro(e) { if (est.v === "mort") return []; const [x, y] = d3.pointer(e, g.node()); const tol = 2 / kAtual;
    return comVAtual.filter(d => Math.hypot(d.x - x, d.y - y) <= rTela(d.n) / kAtual + tol); }
  // miolo: se o toque cai na metade central de um ponto (distância ≤ 50% do raio), ele é o escolhido (D53)
  function nucleo(e, sob) { if (sob.length < 2) return null; const [x, y] = d3.pointer(e, g.node());
    const rel = d => Math.hypot(d.x - x, d.y - y) / (rTela(d.n) / kAtual);   // distância ao centro em proporção ao raio
    const n = sob.filter(d => rel(d) <= 0.5);
    return n.length ? n.reduce((m, d) => rel(d) < rel(m) ? d : m) : null; }   // vários miolos: vale o centro mais próximo do toque
  function maisProximo(e, px) { if (est.v === "mort" || !qt) return null; const [x, y] = d3.pointer(e, g.node()); return qt.find(x, y, px / Math.sqrt(kAtual)) || null; }
  function desenharPontos() {
    if (!proj) return;
    unidades = (est.u === "mun" ? ce.map(c => ({ id: c.cod_mun, nome: `${c.nome_mun} (${c.uf})`, uf: c.uf, lon: c.lon, lat: c.lat }))
      : [...RS.values()].map(r => ({ id: r.id, nome: `${r.nome} (${r.uf})`, uf: r.uf, lon: r.lon, lat: r.lat })))
      .map(d => { const xy = proj([d.lon, d.lat]); return Object.assign(d, { x: xy[0], y: xy[1] }); });
    qt = d3.quadtree().x(d => d.x).y(d => d.y).addAll(unidades);
  }
  function raios() {
    gVazio.selectAll("circle").attr("r", d => (d.id === idSel() ? 4 : 1) / kAtual);
    gPts.selectAll("circle").attr("r", d => rTela(d.n) / kAtual);
  }
  function pintar() {
    const mortV = est.v === "mort";
    gUF.selectAll("path")
      .attr("fill", f => mortV ? (v => v == null ? "#EEE" : cor(v))(valorBruto("UF", f.properties.abbrev_state)) : "#FAFAFA")
      .attr("stroke", f => (est.sel.nivel === "UF" && est.sel.id === f.properties.abbrev_state) || (est.sel.nivel === "REG" && S.UF_REGIAO[f.properties.abbrev_state] === est.sel.id) ? "#111" : "#9a9a9a")
      .attr("stroke-width", f => est.sel.nivel === "UF" && est.sel.id === f.properties.abbrev_state ? 2.2 : 0.8);
    const comV = [], semV = [];
    unidades.forEach(d => { const v = valorCor(est.u, d.id), n = nU(est.u, d.id); if (v == null || !n) semV.push(d); else comV.push(Object.assign({}, d, { v, n })); });
    comV.sort((a, b) => b.n - a.n);       // do maior para o menor: os pequenos ficam por cima
    comVAtual = comV;
    gVazio.style("display", mortV ? "none" : null).selectAll("circle").data(semV, d => d.id).join("circle")
      .attr("cx", d => d.x).attr("cy", d => d.y).attr("fill", "#D9D9D9").attr("stroke", "none").style("pointer-events", "none");
    gPts.style("display", mortV ? "none" : null).selectAll("circle").data(comV, d => d.id).join("circle")
      .attr("cx", d => d.x).attr("cy", d => d.y).attr("fill", d => cor(d.v)).attr("fill-opacity", 0.85)
      .attr("stroke", "#FFFFFF").attr("stroke-width", 0.6).attr("vector-effect", "non-scaling-stroke").style("pointer-events", "none").order();
    raios(); destaque(); legenda(comV.length);
  }
  // seleção: destaque no próprio ponto (contorno #111 de 2 px, à frente); os demais ficam mais claros (D53)
  function idSel() { const nivelU = est.u === "mun" ? "MUN" : "RS"; return est.sel.nivel === nivelU ? est.sel.id : null; }
  function destaque() {
    const id = idSel();
    gPts.selectAll("circle").attr("fill-opacity", d => id == null || d.id === id ? 0.85 : 0.35)
      .attr("stroke", d => d.id === id ? "#111" : "#FFFFFF").attr("stroke-width", d => d.id === id ? 2 : 0.6);
    gVazio.selectAll("circle").attr("fill", d => d.id === id ? "#fff" : "#D9D9D9").attr("stroke", d => d.id === id ? "#111" : "none").attr("stroke-width", d => d.id === id ? 2 : 0);
    if (id != null) { gPts.selectAll("circle").filter(d => d.id === id).raise(); gVazio.selectAll("circle").filter(d => d.id === id).raise(); }
    raios();
  }
  // mini-lista para escolher entre pontos sobrepostos
  const esc = document.createElement("div"); esc.className = "escolha"; esc.id = "escolha"; esc.setAttribute("role", "dialog"); esc.setAttribute("aria-label", "Escolha o município");
  wrap.appendChild(esc);
  function fecharEscolha() { esc.classList.remove("aberta"); }
  function abrirEscolha(e, sob) {
    const itens = sob.slice().sort((a, b) => b.n - a.n).slice(0, 8);
    const per = perEf(), lin = id => est.u === "mun" ? linhaMun(id, per) : linhaGeo("RS", id, per);
    esc.innerHTML = `<div class="esc-topo"><b>${sob.length} ${est.u === "mun" ? "municípios" : "regiões"} aqui</b><button class="fechar" aria-label="Fechar">×</button></div>
      <ul>${itens.map(d => { const r = lin(d.id); return `<li><button data-id="${d.id}"><span class="esc-nome">${d.nome}</span><span class="esc-num">${S.f0(r ? r.n : null)} mulheres · ${r && r.pct != null ? S.f1(r.pct) + "%" : "—"} &gt; 60 dias</span></button></li>`; }).join("")}</ul>
      ${sob.length > 8 ? `<div class="esc-mais">+ ${sob.length - 8}: aproxime o mapa para separar</div>` : ""}`;
    if (mqCel.matches) { if (esc.parentElement !== document.body) document.body.appendChild(esc); esc.style.left = esc.style.top = ""; }
    else { if (esc.parentElement !== wrap) wrap.appendChild(esc); const r = wrap.getBoundingClientRect();
      let x = e.clientX - r.left + 12, y = e.clientY - r.top + 12; if (x + 300 > r.width) x = Math.max(8, e.clientX - r.left - 312); if (y + 330 > r.height) y = Math.max(8, r.height - 340);
      esc.style.left = x + "px"; esc.style.top = y + "px"; }
    esc.classList.add("aberta");
    esc.querySelector(".fechar").addEventListener("click", ev => { ev.stopPropagation(); fecharEscolha(); });
    esc.querySelectorAll("button[data-id]").forEach(b => b.addEventListener("click", ev => { ev.stopPropagation(); fecharEscolha();
      selecionar({ nivel: est.u === "mun" ? "MUN" : "RS", id: b.dataset.id }, false); }));
  }
  document.addEventListener("click", ev => { if (esc.classList.contains("aberta") && !esc.contains(ev.target) && !svg.node().contains(ev.target)) fecharEscolha(); });
  // gancho de teste: centraliza num município com zoom k
  window.painelZoom = (cod, k) => { const d = unidades.find(x => x.id === cod); if (!d) return false;
    svg.call(zoom.transform, d3.zoomIdentity.translate(W / 2 - k * d.x, H / 2 - k * d.y).scale(k)); return true; };
  function mostrarDica(e, h) { const r = wrap.getBoundingClientRect(); dica.innerHTML = h; dica.style.display = "block";
    let x = e.clientX - r.left + 14, y = e.clientY - r.top + 14; if (x + 240 > r.width) x = e.clientX - r.left - 250; if (y + 80 > r.height) y = e.clientY - r.top - 80;
    dica.style.left = x + "px"; dica.style.top = y + "px"; }
  function esconderDica() { dica.style.display = "none"; }
  function zoomPara(feats) {
    if (!feats.length) { svg.transition().duration(500).call(zoom.transform, d3.zoomIdentity); return; }
    const b = path.bounds({ type: "FeatureCollection", features: feats });
    const sc = Math.min(40, 0.9 / Math.max((b[1][0] - b[0][0]) / W, (b[1][1] - b[0][1]) / H));
    svg.transition().duration(600).call(zoom.transform, d3.zoomIdentity.translate(W / 2 - sc * (b[0][0] + b[1][0]) / 2, H / 2 - sc * (b[0][1] + b[1][1]) / 2).scale(sc));
  }
  S.el("z-mais").addEventListener("click", () => svg.transition().duration(250).call(zoom.scaleBy, 1.6));
  S.el("z-menos").addEventListener("click", () => svg.transition().duration(250).call(zoom.scaleBy, 1 / 1.6));
  S.el("z-reset").addEventListener("click", () => selecionar({ nivel: "BR" }, true));

  function legenda(nCom) {
    const k = cortes(), f = v => S.f1(v).replace(/,0$/, "") + V().un;
    const rot = [`< ${f(k[0])}`, `${f(k[0])} a ${f(k[1])}`, `${f(k[1])} a ${f(k[2])} (perto ${est.v === "mudanca" ? "de 0" : "do Brasil"})`, `${f(k[2])} a ${f(k[3])}`, `≥ ${f(k[3])}`];
    const unid = est.u === "mun" ? "municípios" : "regiões de saúde";
    S.html("legenda", `<span class="classes">${rot.map((r, i) => `<span class="cl"><i style="background:${CORES[i]}"></i>${r}</span>`).join("")}</span>
      <span>${est.v === "mort" ? "cor do estado = " + V().leg : `cor = ${V().leg}${est.u === "mun" && (est.v === "atraso" || est.v === "mudanca") ? " (suavizada)" : ""} · tamanho = nº de mulheres`}</span>
      ${est.v === "mort" ? "" : `<span class="cl"><i class="sd"></i>sem dados suficientes</span><span><b>${S.f0(nCom)}</b> ${unid} com dados (período ${PER_ROT[perEf()]})</span>`}
      ${mqCel.matches && est.v !== "mort" ? "<span>· dois dedos movem o mapa</span>" : ""}`);
  }

  // ---------------- placar
  function nomeSel(s) { if (s.nivel === "BR") return "Brasil"; if (s.nivel === "REG") return "Região " + s.id; if (s.nivel === "UF") return `${S.UF_NOME[s.id]} (${s.id})`;
    if (s.nivel === "RS") { const r = RS.get(s.id); return r ? `${r.nome} (${r.uf})` : s.id; }
    const c = C.get(s.id); return c ? `${c.nome_mun} (${c.uf})` : s.id; }
  const linhaSel = (s, per) => s.nivel === "MUN" ? linhaMun(s.id, per) : linhaGeo(s.nivel, s.nivel === "BR" ? "BR" : s.id, per);
  function placar() {
    const s = est.sel, per = perEf(), r = linhaSel(s, per), br = linhaGeo("BR", "BR", per);
    S.el("pl-onde").textContent = nomeSel(s) + " · " + PER_ROT[per];
    const dif = r && r.pct != null && br ? r.pct - br.pct : null;
    const cards = [
      { v: r && r.pct != null ? S.f1(r.pct) + "%" : "—", r: r ? "começaram depois de 60 dias" : "sem dados suficientes", lar: true },
      { v: r ? S.f0(r.n) : "—", r: "mulheres" },
      { v: r && r.mediana != null ? S.f0(r.mediana) : "—", r: "dias (mediana) até o início" },
      { v: s.nivel === "BR" ? (br && br.fora_pct != null ? S.f0(br.fora_pct) + "%" : "—") : dif == null ? "—" : (dif > 0 ? "+" : "") + S.f1(dif) + " pp",
        r: s.nivel === "BR" ? "trataram fora do município" : `vs Brasil (${br ? S.f1(br.pct) + "%" : "—"})`, lar: s.nivel !== "BR" && dif != null && dif > 0 }];
    S.html("placar", cards.map(c => `<div class="pc${c.lar ? " lar" : ""}"><span class="v">${c.v}</span><span class="r">${c.r}</span></div>`).join(""));
  }

  // ---------------- tabela (ausentes sempre por último)
  let mostrar = 10;
  function linhasTabela() {
    const s = est.sel, per = perEf();
    const mk = (nome, r, v, sel, alvo) => ({ nome, n: r ? r.n : null, pct: r ? r.pct : null, med: r ? r.mediana : null, fora: r ? r.fora_pct : null, v, sel, alvo });
    if (s.nivel === "BR" || s.nivel === "REG") return UFS.filter(u => s.nivel === "BR" || S.UF_REGIAO[u] === s.id)
      .map(u => mk(`${S.UF_NOME[u]} (${u})`, linhaGeo("UF", u, per), valorBruto("UF", u), false, { nivel: "UF", id: u }));
    const uf = s.nivel === "UF" ? s.id : s.nivel === "RS" ? (RS.get(s.id) || {}).uf : (C.get(s.id) || {}).uf;
    if (est.u === "rs") return [...RS.values()].filter(r => r.uf === uf && linhaGeo("RS", r.id, per))
      .map(r => mk(r.nome, linhaGeo("RS", r.id, per), valorBruto("RS", r.id), s.nivel === "RS" && s.id === r.id, { nivel: "RS", id: r.id }));
    return ce.filter(c => c.uf === uf && linhaMun(c.cod_mun, per)).map(c => mk(c.nome_mun, linhaMun(c.cod_mun, per), valorBruto("MUN", c.cod_mun), s.nivel === "MUN" && s.id === c.cod_mun, { nivel: "MUN", id: c.cod_mun }));
  }
  function tabela() {
    const ls = linhasTabela(), sub = !(est.sel.nivel === "BR" || est.sel.nivel === "REG");
    const extra = est.v === "mudanca" ? "Mudança (pp)" : est.v === "mort" && !sub ? "Mortalidade" : null;
    const chave = est.v === "atraso" ? "pct" : est.v === "dias" ? "med" : est.v === "fora" ? "fora" : "v";
    ls.sort((a, b) => { const x = a[chave], y = b[chave]; if (x == null && y == null) return (b.n || 0) - (a.n || 0); if (x == null) return 1; if (y == null) return -1; return y - x; });
    const iSel = ls.findIndex(l => l.sel); if (iSel >= mostrar) mostrar = iSel + 1;
    const vis = ls.slice(0, mostrar);
    const local = sub ? (est.u === "rs" ? "Região de saúde" : "Município") : "Estado";
    const th = `<tr><th>${local}</th><th style="text-align:right">Mulheres</th><th style="text-align:right">% &gt; 60 dias</th><th class="col-extra" style="text-align:right">Mediana (dias)</th><th class="col-extra" style="text-align:right">Fora do município</th>${extra ? `<th class="col-extra" style="text-align:right">${extra}</th>` : ""}</tr>`;
    const tr = vis.map((l, i) => `<tr data-i="${i}" class="${l.sel ? "sel" : ""}" tabindex="0"><td>${l.nome}</td><td style="text-align:right">${S.f0(l.n)}</td><td style="text-align:right">${l.pct == null ? "—" : S.f1(l.pct)}</td>
      <td class="col-extra" style="text-align:right">${S.f0(l.med)}</td><td class="col-extra" style="text-align:right">${l.fora == null ? "—" : S.f1(l.fora) + "%"}</td>${extra ? `<td class="col-extra" style="text-align:right">${l.v == null ? "—" : V().fmt(l.v).replace(" por 100 mil", "")}</td>` : ""}</tr>`).join("");
    const ufT = est.sel.nivel === "UF" ? est.sel.id : est.sel.nivel === "RS" ? (RS.get(est.sel.id) || {}).uf : (C.get(est.sel.id) || {}).uf;
    const titulo = sub ? `${est.u === "rs" ? "Regiões de saúde" : "Municípios"} de ${S.UF_NOME[ufT]} com dados` : (est.sel.nivel === "REG" ? `Estados da região ${est.sel.id}` : "Estados");
    S.html("tabela", `<div class="fonte">${titulo} · ${ls.length} · ${PER_ROT[perEf()]} · taxa bruta</div>
      <div class="tabwrap"><table class="table table-sm tab-dados"><thead>${th}</thead><tbody>${tr}</tbody></table></div>
      ${ls.length > mostrar ? `<button class="btn btn-outline-primary" id="ver-mais" style="min-height:44px">${sub ? (est.u === "rs" ? "Ver mais regiões" : "Ver mais cidades") : "Ver mais"}</button>` : ""}`);
    S.el("tabela").querySelectorAll("tbody tr").forEach(t => { const f = () => selecionar(vis[+t.dataset.i].alvo, true);
      t.addEventListener("click", f); t.addEventListener("keydown", e => { if (e.key === "Enter") f(); }); });
    const vm = S.el("ver-mais"); if (vm) vm.addEventListener("click", () => { mostrar += 20; tabela(); });
  }

  // ---------------- ficha (município ou região de saúde)
  const ficha = S.el("ficha");
  const fpCasa = fp.parentElement;   // no celular, ficha e filtros saem do contêiner (elementos fixos ficam presos nele)
  function posicionarFicha() {
    if (mqCel.matches) { if (ficha.parentElement !== document.body) document.body.appendChild(ficha); if (fp.parentElement !== document.body) document.body.appendChild(fp); }
    else { if (ficha.parentElement !== wrap) wrap.appendChild(ficha); if (fp.parentElement !== fpCasa) fpCasa.appendChild(fp); } }
  posicionarFicha();
  function subirSel() { const s = est.sel; if (s.nivel === "MUN") { const c = C.get(s.id); return c ? { nivel: "UF", id: c.uf } : { nivel: "BR" }; }
    if (s.nivel === "RS") { const r = RS.get(s.id); return r ? { nivel: "UF", id: r.uf } : { nivel: "BR" }; } return s; }
  function fecharFicha() { ficha.classList.remove("aberta"); ficha.style.transform = ""; if (est.sel.nivel === "MUN" || est.sel.nivel === "RS") selecionar(subirSel(), false); }
  S.el("ficha-fechar").addEventListener("click", e => { e.stopPropagation(); fecharFicha(); });
  // arrastar para baixo fecha a ficha (celular)
  let y0 = null;
  ficha.addEventListener("touchstart", e => { y0 = ficha.scrollTop <= 0 ? e.touches[0].clientY : null; }, { passive: true });
  ficha.addEventListener("touchmove", e => { if (y0 == null) return; const dy = e.touches[0].clientY - y0; if (dy > 0) ficha.style.transform = `translateY(${dy}px)`; }, { passive: true });
  ficha.addEventListener("touchend", e => { if (y0 == null) return; const dy = e.changedTouches[0].clientY - y0; y0 = null; if (dy > 90) fecharFicha(); else ficha.style.transform = ""; });
  function barra(rot, v, cr) { return `<span>${rot}</span><span class="b"><span style="width:${v == null ? 0 : Math.min(100, v)}%;background:${cr}"></span></span><span style="text-align:right">${v == null ? "—" : S.f1(v) + "%"}</span>`; }
  function abrirFicha(s) {
    const per = perEf(), eMun = s.nivel === "MUN";
    const info = eMun ? C.get(s.id) : RS.get(s.id); if (!info) return;
    const uf = info.uf, r = linhaSel(s, per), u = linhaGeo("UF", uf, per), br = linhaGeo("BR", "BR", per);
    const nome = eMun ? info.nome_mun : info.nome;
    const rsTxt = eMun && info.nome_rs ? " · " + (/^regi/i.test(info.nome_rs) ? info.nome_rs.replace(/^Região/i, "Região de saúde") : "Região de saúde " + info.nome_rs) : "";
    let h = `<h2>${nome}</h2><div class="muted">${eMun ? "" : "Região de saúde · "}${S.UF_NOME[uf]} (${uf})${rsTxt} · ${PER_ROT[per]}</div>`;
    if (!r) h += `<p class="muted" style="margin-top:10px">Sem dados suficientes neste período: menos de 10 pacientes ou valor protegido para não revelar grupos pequenos.</p>`;
    else {
      h += `<div class="big">${S.f1(r.pct)}%</div><div>começaram depois de 60 dias (IC 95%: ${S.f1(r.ic_inf)}–${S.f1(r.ic_sup)})</div>
        <div class="muted">${S.f0(r.n)} mulheres · mediana de ${S.f0(r.mediana)} dias até o início${eMun && r.pct_eb != null ? ` · taxa suavizada (cor do mapa): ${S.f1(r.pct_eb)}%` : ""}</div>
        <h3>Comparação (% &gt; 60 dias)</h3><div class="cmp">${barra(eMun ? "Município" : "Região", r.pct, S.LA)}${barra(uf, u ? u.pct : null, "#888")}${barra("Brasil", br ? br.pct : null, S.AZ)}</div>
        <h3>Tratadas fora do município</h3><div>${r.fora_pct == null ? '<span class="muted">sem dados suficientes</span>' : `<b>${S.f1(r.fora_pct)}%</b>${r.dist_med != null ? ` · distância mediana de ${S.f0(r.dist_med)} km` : ""}`}</div>`;
    }
    if (eMun) { const dest = (D[s.id] || []).slice(0, 3);
      h += `<h3>Principais hospitais de destino (2009–2025)</h3>` + (dest.length ? `<ol class="dest">${dest.map(d => `<li>${d.nome_estab || "CNES " + d.cnes} · ${S.f0(d.n)} mulheres · ${S.f1(d.pct)}% &gt; 60 dias</li>`).join("")}</ol>`
        : `<p class="muted">Nenhum fluxo publicável (grupos pequenos).</p>`); }
    h += `<h3>Por período (% &gt; 60 dias)</h3><div id="mini-serie"></div>`;
    S.html("ficha-corpo", h); ficha.classList.add("aberta"); ficha.style.transform = ""; ficha.scrollTop = 0;
    const serie = ["2009–2013", "2014–2018", "2019–2021", "2022–2025"].map(p => ({ p: PER_ROT[p], v: (linhaSel(s, p) || {}).pct }));
    const pts = serie.filter(x => x.v != null), w = Math.max(240, Math.min(320, ficha.clientWidth - 30));
    S.desenhar("mini-serie", Plot.plot({ width: w, height: 120, marginLeft: 34, marginBottom: 24, x: { domain: serie.map(x => x.p), label: null }, y: { domain: [0, 100], label: null, ticks: 3, grid: true, tickFormat: d => d + "%" },
      marks: [Plot.ruleY([linhaGeo("BR", "BR", "Total").pct], { stroke: S.AZ, strokeDasharray: "3,3" }), Plot.line(pts, { x: "p", y: "v", stroke: S.LA, strokeWidth: 2.5 }),
        Plot.dot(pts, { x: "p", y: "v", fill: S.LA, r: 4 }), Plot.text(pts, { x: "p", y: "v", text: d => S.f0(d.v), dy: -10, fontSize: 11 })],
      caption: pts.length < 4 ? "Períodos sem ponto: dados insuficientes." : null }));
  }

  // ---------------- seleção, URL e atualização
  function selecionar(s, comZoom) {
    est.sel = s; mostrar = 10;
    if (s.nivel !== "MUN" && s.nivel !== "RS") { ficha.classList.remove("aberta"); ficha.style.transform = ""; }
    const ufSel = s.nivel === "UF" ? s.id : s.nivel === "MUN" ? (C.get(s.id) || {}).uf : s.nivel === "RS" ? (RS.get(s.id) || {}).uf : "";
    selUF.value = ufSel || "";
    if (comZoom) {
      if (s.nivel === "BR") zoomPara([]);
      else if (s.nivel === "REG") zoomPara(UFS.filter(u => S.UF_REGIAO[u] === s.id).map(u => featUF.get(u)).filter(Boolean));
      else zoomPara([featUF.get(ufSel)].filter(Boolean));
    }
    if (s.nivel === "MUN" || s.nivel === "RS") abrirFicha(s);
    atualizar();
    if (!comZoom && (s.nivel === "MUN" || s.nivel === "RS")) mostrarAcimaDaFicha(s.id);
  }
  // celular: a ficha sobe de baixo e cobriria o ponto; desloca o mapa para o ponto ficar acima dela
  function mostrarAcimaDaFicha(id) {
    if (!mqCel.matches || !ficha.classList.contains("aberta")) return;
    const d = unidades.find(x => x.id === id); if (!d) return;
    const t = d3.zoomTransform(svg.node()), m = wrap.getBoundingClientRect(), topo = ficha.getBoundingClientRect().top;
    const yTela = m.top + t.applyY(d.y), xTela = m.left + t.applyX(d.x);
    const alvoY = (Math.max(m.top, 0) + Math.min(topo, m.bottom)) / 2, alvoX = m.left + m.width / 2;
    if (yTela < topo - 24 && yTela > Math.max(m.top, 0) + 24) return;
    svg.transition().duration(350).call(zoom.translateBy, (alvoX - xTela) / t.k, (alvoY - yTela) / t.k);
  }
  function hash() {
    const p = new URLSearchParams(); p.set("v", est.v); p.set("p", est.p); if (est.u === "rs") p.set("u", "rs");
    const k = { UF: "uf", REG: "reg", MUN: "mun", RS: "rs" }[est.sel.nivel]; if (k) p.set(k, est.sel.id);
    history.replaceState(null, "", "#" + p.toString());
  }
  function atualizar() {
    visBox.querySelectorAll(".chip").forEach(b => { b.classList.toggle("ativo", b.dataset.k === est.v); b.setAttribute("aria-selected", b.dataset.k === est.v); });
    segU.querySelectorAll("button").forEach(b => { b.classList.toggle("ativo", b.dataset.u === est.u); b.setAttribute("aria-checked", b.dataset.u === est.u); });
    selP.value = est.p; selP.disabled = est.v === "mudanca"; selP.title = est.v === "mudanca" ? "A mudança compara 2014–18 com 2022–25" : "";
    pintar(); placar(); tabela(); hash();
    if ((est.sel.nivel === "MUN" || est.sel.nivel === "RS") && ficha.classList.contains("aberta")) abrirFicha(est.sel);
  }
  function deHash(h, comZoom) {
    const q = new URLSearchParams(h.includes("=") ? h : "");
    if (VIS.some(v => v.k === q.get("v"))) est.v = q.get("v");
    if (PER_ORD.includes(q.get("p"))) est.p = q.get("p");
    est.u = q.get("u") === "rs" || q.get("rs") ? "rs" : "mun";
    let s0 = { nivel: "BR" };
    if (q.get("uf") && S.UF_NOME[q.get("uf")]) s0 = { nivel: "UF", id: q.get("uf") };
    if (q.get("reg") && S.REGIOES.includes(q.get("reg"))) s0 = { nivel: "REG", id: q.get("reg") };
    if (q.get("mun") && C.get(q.get("mun"))) { s0 = { nivel: "MUN", id: q.get("mun") }; est.u = "mun"; }
    if (q.get("rs") && RS.get(q.get("rs"))) s0 = { nivel: "RS", id: q.get("rs") };
    fecharFiltros(); desenharPontos(); selecionar(s0, comZoom);
  }

  montarMapa();
  const h0 = location.hash.replace(/^#/, "");
  if (h0 === "como-ler" || h0 === "fontes") { S.abrirModal(h0); history.replaceState(null, "", location.pathname); }
  deHash(h0, true);
  document.querySelectorAll('a[href$="index.html#como-ler"], a[href$="index.html#fontes"]').forEach(a => a.addEventListener("click", e => { e.preventDefault(); S.abrirModal(a.getAttribute("href").split("#")[1]); }));
  window.addEventListener("hashchange", () => { const h = location.hash.replace("#", ""); if (h === "como-ler" || h === "fontes") { S.abrirModal(h); hash(); } else if (h.includes("=")) deHash(h, true); });
  let rz, larg0 = window.innerWidth;
  window.addEventListener("resize", () => { clearTimeout(rz); rz = setTimeout(() => { if (Math.abs(window.innerWidth - larg0) < 2 && mqCel.matches) return; larg0 = window.innerWidth;
    posicionarFicha(); montarMapa(); atualizar(); }, 250); });
})();
