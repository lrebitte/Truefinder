// Demonstração animada do Truefinder (topo do site). Dados fictícios.
(() => {
  const demo = document.getElementById('demo');
  if (!demo) return;
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return; // fica a tela parada

  const $ = (s) => demo.querySelector(s);
  const cursor = $('#demo-cursor');
  const ghost = $('#demo-ghost');
  const caption = document.getElementById('demo-caption');
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  // Só anima quando a demonstração está visível (economiza bateria e CPU).
  let visible = false;
  new IntersectionObserver((e) => { visible = e[0].isIntersecting; }, { threshold: 0.25 }).observe(demo);
  const waitVisible = async () => { while (!visible || document.hidden) await sleep(300); };

  const show = (name) => demo.querySelectorAll('.pane').forEach((p) => p.classList.toggle('on', p.dataset.pane === name));
  const side = (go) => demo.querySelectorAll('.m-side .it').forEach((i) => i.classList.toggle('on', i.dataset.go === go));
  const say = async (html) => { caption.style.opacity = 0; await sleep(220); caption.innerHTML = html; caption.style.opacity = 1; };
  const sep = '<span class="sep">›</span>';
  const header = (title, icon, path, status) => {
    $('#demo-tab-title').textContent = title;
    $('#demo-tab-icon').className = icon;
    $('#demo-path').innerHTML = '▭ ' + sep + ' ' + path.join(' ' + sep + ' ');
    $('#demo-status').textContent = status;
  };

  const point = (el, dx = 0.5, dy = 0.5) => {
    const r = el.getBoundingClientRect(), m = demo.getBoundingClientRect();
    if (!r.width || !r.height) return null; // escondido (ex.: painel lateral no celular)
    return [r.left - m.left + r.width * dx, r.top - m.top + r.height * dy];
  };
  const moveTo = async (el, dx, dy) => {
    const p = point(el, dx, dy);
    cursor.classList.toggle('hidden', !p);   // alvo escondido (ex.: painel lateral no celular): some o cursor
    if (p) cursor.style.transform = `translate(${p[0]}px, ${p[1]}px)`;
    await sleep(p ? 800 : 400);
    return !!p;
  };
  const click = async () => { cursor.classList.add('clicking'); await sleep(150); cursor.classList.remove('clicking'); await sleep(150); };
  const type = async (text) => {
    const box = $('#demo-search'), t = $('#demo-search-text');
    box.classList.add('typing'); t.textContent = '';
    for (const ch of text) { t.textContent += ch; await sleep(70 + Math.random() * 50); }
  };
  const clearSearch = () => {
    const t = $('#demo-search-text');
    $('#demo-search').classList.remove('typing');
    t.textContent = t.dataset.placeholder;
  };
  const bars = (on) => demo.querySelectorAll('.bar i[data-w]').forEach((i) => { i.style.width = on ? i.dataset.w : '0'; });
  const draw = () => {
    demo.querySelectorAll('.draw').forEach((el) => {
      const len = el.getTotalLength();
      el.style.transition = 'none';
      el.style.strokeDasharray = len;
      el.style.strokeDashoffset = len;
      el.getBoundingClientRect();
      el.style.transition = 'stroke-dashoffset 1.8s ease';
      el.style.strokeDashoffset = 0;
    });
    demo.querySelectorAll('.fade-in').forEach((el) => el.classList.add('show'));
  };
  const resetDraw = () => demo.querySelectorAll('.fade-in').forEach((el) => el.classList.remove('show'));

  async function scene() {
    // 1) Pasta em Detalhes
    header('Projetos', 'fi', ['Macintosh HD', 'Usuários', 'voce', 'Projetos'], '10 itens · 1 item selecionado · 2,4 MB');
    show('files'); side('files'); clearSearch(); $('#demo-row-sel').classList.add('sel');
    await say('Abas, árvore de pastas e lista em Detalhes — <b>como no Windows</b>.');
    await sleep(1600);

    // 2) Busca
    await moveTo($('#demo-search'), 0.25); await click();
    await say('Pesquise no <b>nome e dentro dos arquivos</b>, em todas as subpastas.');
    await type('contrato tipo:pdf');
    await sleep(350);
    show('searching'); $('#demo-status').textContent = 'Pesquisando…';
    await sleep(1100);
    const rows = $('.stagger'); rows.classList.remove('show');
    header('Resultados da pesquisa', 'si', ['voce', 'Resultados da pesquisa'], '4 itens · por relevância');
    show('results'); await sleep(50); rows.classList.add('show');
    await sleep(2600);

    // 3) Uso do disco
    await moveTo(demo.querySelector('[data-go="disk"]'), 0.3); await click();
    clearSearch(); bars(false); $('#demo-actionbar').classList.remove('show'); $('#demo-du-sel').classList.remove('sel');
    header('Uso do disco', 'si', ['voce', 'Uso do disco'], 'Analisado há 2 minutos');
    show('disk'); side('disk');
    await say('Descubra <b>quem ocupa espaço</b> no disco.');
    await sleep(250); bars(true);
    await sleep(1300);
    await moveTo($('#demo-du-sel'), 0.35); await click();
    $('#demo-du-sel').classList.add('sel'); $('#demo-actionbar').classList.add('show');
    await say('Selecione e libere espaço — com confirmação e <b>⌘Z para desfazer</b>.');
    await sleep(2400);

    // 4) Monitor
    await moveTo(demo.querySelector('[data-go="monitor"]'), 0.3); await click();
    resetDraw();
    header('Monitor', 'si', ['Monitor'], 'Atualiza a cada 1,5 s');
    show('monitor'); side('monitor');
    await say('CPU, memória, disco e rede <b>ao vivo</b>.');
    draw();
    for (const v of [23, 31, 27, 19, 24]) { await sleep(600); $('#demo-cpu').textContent = v + '%'; $('#demo-cpu-big').textContent = v + '%'; }
    await sleep(600);

    // 5) Mesa de trabalho + arrastar
    await moveTo(demo.querySelector('[data-go="desk"]'), 0.3); await click();
    const target = $('#demo-desk-new'); target.classList.remove('show');
    header('Mesa de trabalho', 'si', ['voce', 'Mesa de trabalho'], 'Organize arrastando');
    show('desk'); side('desk');
    await say('Sua <b>Mesa de trabalho</b>: apps, pastas e seções suas — organize arrastando.');
    await sleep(900);
    const start = point($('.demo-stage'), 0.82, 0.12), end = point(target, 0.5, 0.4);
    if (start && end) {
      cursor.classList.remove('hidden');
      cursor.style.transform = `translate(${start[0]}px, ${start[1]}px)`; await sleep(800);
      ghost.style.display = 'flex'; ghost.style.transition = 'none';
      ghost.style.transform = `translate(${start[0] + 14}px, ${start[1] + 12}px)`;
      ghost.getBoundingClientRect(); ghost.style.transition = '';
      $('#demo-desk-section').classList.add('target');
      cursor.style.transform = `translate(${end[0]}px, ${end[1]}px)`;
      ghost.style.transform = `translate(${end[0] + 14}px, ${end[1] + 12}px)`;
      await sleep(850);
      ghost.style.display = 'none';
    }
    $('#demo-desk-section').classList.remove('target');
    target.classList.add('show');
    await sleep(2400);

    // Volta para a pasta
    await moveTo(demo.querySelector('[data-go="files"]'), 0.4); await click();
  }

  (async () => {
    const c = point($('.demo-stage'), 0.6, 0.55);   // começa no meio da janela
    if (c) cursor.style.transform = `translate(${c[0]}px, ${c[1]}px)`;
    await sleep(600);
    for (;;) { await waitVisible(); await scene(); }
  })();
})();
