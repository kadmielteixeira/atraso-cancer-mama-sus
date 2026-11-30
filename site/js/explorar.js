// explorar.js — mapa por UF e município, filtros, busca, cartão e tabela.
(async function () {
  const S = window.S60;
  const [geo, mun, nomesL, malhaUF, malhaMun] = await Promise.all([
    S.carregar("geo_resumo", ["n", "pct", "ic_inf", "ic_sup", "mediana", "suprimido"]),
    S.carregar("municipios", ["n", "pct", "ic_inf", "ic_sup", "mediana", "pct_eb"]),
    S.carregar("municipios_nomes"),
    S.json("geo/ufs.geojson"), S.json("geo/municipios.geojson")]);
  const nomes = new Map(nomesL.map(d => [d.cod_mun, d]));
  const rotMun = d => `${d.name_muni} (${d.abbrev_state})`;
  const estado = { nivel: "Estados", periodo: "Total", tipo: "Todos", fin: "Todos", suave: true, busca: "", hover: null };

  S.radio("c-nivel", "Mapa por", ["Estados", "Municípios"], estado.nivel, v => { estado.nivel = v; estado.hover = null; montarBusca(); tudo(); });
  S.select("c-periodo", "Período do diagnóstico", S.PERIODOS, estado.periodo, v => { estado.periodo = v; tudo(); });
  S.select("c-tipo", "Tipo de terapia", S.TIPOS, estado.tipo, v => { estado.tipo = v; tudo(); });
  S.select("c-fin", "Finalidade", S.FINS, estado.fin, v => { estado.fin = v; tudo(); });
  function montarBusca() {
    const ufs = estado.nivel === "Estados";
    S.texto("c-busca", ufs ? "Buscar estado" : "Buscar município", ufs ? "ex.: Amazonas ou AM" : "ex.: Campinas",
      ufs ? Object.keys(S.UF_NOME).map(k => `${S.UF_NOME[k]} (${k})`) : [...nomes.values()].map(rotMun),
      v => { estado.busca = v.trim().toLowerCase(); cartao(); });
    estado.busca = "";
    const suave = S.el("c-suave"); suave.innerHTML = "";
    if (!ufs) S.caixaSel("c-suave", "Taxa suavizada (empirical Bayes)", estado.suave, v => { estado.suave = v; tudo(); });
  }

  let porUF, porMun, media;
  function filtrar() {
    const f = d => d.periodo === estado.periodo && d.tipo === estado.tipo && d.fin === estado.fin;
    porUF = new Map(geo.filter(d => d.nivel === "UF" && d.var === "Todos" && f(d)).map(d => [d.geo, d]));
    porMun = new Map(mun.filter(f).map(d => [d.cod_mun, d]));
    const br = geo.find(d => d.nivel === "BR" && d.var === "Todos" && f(d));
    media = br && br.pct != null ? br.pct : 44.2;
  }
  const linha = d => estado.nivel === "Estados" ? porUF.get(d.properties.abbrev_state) : porMun.get(d.properties.cod_mun);
  const valor = d => { const r = linha(d); if (!r) return null; return estado.nivel === "Municípios" && estado.suave ? r.pct_eb : r.pct; };
  const nomeF = d => estado.nivel === "Estados" ? S.UF_NOME[d.properties.abbrev_state] : rotMun(d.properties);

  function mapa() {
    const feats = estado.nivel === "Estados" ? malhaUF.features : malhaMun.features;
    const w = Math.min(S.largura("g-mapa"), 760);
    const fig = Plot.plot({
      width: w, height: Math.round(w * 0.95), style: { fontFamily: "Source Sans 3, Arial, sans-serif", fontSize: "13px" },
      projection: { type: "mercator", domain: malhaUF },
      color: { type: "linear", domain: [20, media, 75], range: [S.AZ, "#F2F2F2", S.LA], clamp: true, unknown: S.CINZA,
        legend: true, width: Math.min(w, 360), label: "% que começou depois de 60 dias (centro = Brasil)", tickFormat: d => Math.round(d) + "%" },
      marks: [
        Plot.geo(feats, { fill: valor, stroke: "white", strokeWidth: estado.nivel === "Estados" ? 0.8 : 0.08 }),
        Plot.geo(malhaUF, { stroke: "#222", strokeWidth: 0.6 }),
        Plot.geo(feats, Plot.pointer(Plot.centroid({ stroke: "#000", strokeWidth: 2 }))),
        Plot.tip(feats, Plot.pointer(Plot.centroid({ title: d => { const v = valor(d);
          return `${nomeF(d)}\n${v == null ? "dados insuficientes ou protegidos" : S.f1(v) + "% depois de 60 dias"}`; } })))
      ]
    });
    fig.addEventListener("input", () => { estado.hover = fig.value; if (!estado.busca) cartao(); });
    S.desenhar("g-mapa", fig);
  }

  function cartao() {
    let nome = null, r = null, eMun = false;
    const b = estado.busca;
    if (estado.nivel === "Estados") {
      let uf = null;
      if (b) uf = Object.keys(S.UF_NOME).find(k => k.toLowerCase() === b || S.UF_NOME[k].toLowerCase() === b || `${S.UF_NOME[k]} (${k})`.toLowerCase() === b);
      else if (estado.hover) uf = estado.hover.properties.abbrev_state;
      if (uf) { nome = `${S.UF_NOME[uf]} (${uf})`; r = porUF.get(uf); }
    } else {
      let cod = null; eMun = true;
      if (b) { const m = [...nomes.values()].find(d => rotMun(d).toLowerCase() === b || d.name_muni.toLowerCase() === b); if (m) cod = m.cod_mun; }
      else if (estado.hover) cod = estado.hover.properties.cod_mun;
      if (cod) { const n = nomes.get(cod); nome = n ? rotMun(n) : cod; r = porMun.get(cod); }
    }
    let h;
    if (!nome) h = `<span class="muted">Toque ou passe o mouse em um ${estado.nivel === "Estados" ? "estado" : "município"} do mapa, ou use a busca, para ver os números.</span>`;
    else if (!r) h = `<div class="nome">${nome}</div><div class="muted">Dados insuficientes ou protegidos neste filtro (menos de 10 pacientes ou grupo pequeno demais).</div>`;
    else h = `<div class="nome">${nome}</div><div class="big">${S.pct(r.pct)}</div>
      <div>começaram o tratamento depois de 60 dias (IC 95%: ${S.f1(r.ic_inf)}–${S.f1(r.ic_sup)})</div>
      <div class="muted">${S.f0(r.n)} mulheres · mediana de ${S.f0(r.mediana)} dias até o início${eMun ? ` · taxa suavizada: ${S.pct(r.pct_eb)}` : ""} · Brasil no mesmo filtro: ${S.pct(media)}</div>`;
    S.html("cartao", `<div class="selcard">${h}</div>`);
  }

  function tab() {
    if (estado.nivel === "Estados") {
      const ls = [...porUF.values()].map(d => ({ uf: `${S.UF_NOME[d.geo]} (${d.geo})`, reg: d.pai, n: d.n, pct: d.pct, ic: d.pct == null ? "" : `${S.f1(d.ic_inf)}–${S.f1(d.ic_sup)}`, med: d.mediana }));
      S.tabela("t-tabela", ls, [{ k: "uf", t: "Estado" }, { k: "reg", t: "Região" }, { k: "n", t: "Mulheres", num: true, f: S.f0 },
        { k: "pct", t: "% > 60 dias", num: true, f: S.f1 }, { k: "ic", t: "IC 95%" }, { k: "med", t: "Mediana (dias)", num: true, f: S.f0 }], { ordem: "pct", max: 27 });
    } else {
      const ls = [...porMun.values()].map(d => { const n = nomes.get(d.cod_mun);
        return { m: n ? n.name_muni : d.cod_mun, uf: n ? n.abbrev_state : "", n: d.n, pct: d.pct, ic: `${S.f1(d.ic_inf)}–${S.f1(d.ic_sup)}`, eb: d.pct_eb, med: d.mediana }; });
      S.tabela("t-tabela", ls, [{ k: "m", t: "Município" }, { k: "uf", t: "UF" }, { k: "n", t: "Mulheres", num: true, f: S.f0 },
        { k: "pct", t: "% > 60 dias", num: true, f: S.f1 }, { k: "ic", t: "IC 95%" }, { k: "eb", t: "Suavizada (%)", num: true, f: S.f1 },
        { k: "med", t: "Mediana (dias)", num: true, f: S.f0 }], { ordem: "n", max: 15 });
    }
  }

  function tudo() { filtrar(); mapa(); cartao(); tab(); }
  montarBusca(); tudo();
  window.addEventListener("resize", () => { clearTimeout(window._rz); window._rz = setTimeout(mapa, 250); });
})();
