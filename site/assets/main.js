// Earshot landing page: background audio waves, mic before/after, EQ, reveals, EN/DE.
(() => {
  const reduce = matchMedia("(prefers-reduced-motion: reduce)").matches;

  // ---------- background: flowing audio waves that react to scroll and pointer ----------
  const cv = document.getElementById("waves"), ctx = cv.getContext("2d");
  let W = 0, H = 0, dpr = 1, scrollY = 0, mx = 0.5, my = 0.3, t = 0;
  function size() { dpr = Math.min(devicePixelRatio || 1, 2); W = cv.width = innerWidth * dpr; H = cv.height = innerHeight * dpr; }
  size(); addEventListener("resize", size);
  addEventListener("scroll", () => { scrollY = window.scrollY; }, { passive: true });
  const glow = document.querySelector(".glow");
  addEventListener("pointermove", e => {
    mx = e.clientX / innerWidth; my = e.clientY / innerHeight;
    glow.style.left = e.clientX + "px"; glow.style.top = e.clientY + "px";
  }, { passive: true });
  const lines = [
    { c: "127,212,255", a: .22, f: 1.6, s: .55, y: .32, amp: 60 },
    { c: "139,123,255", a: .18, f: 2.3, s: -.4, y: .5, amp: 80 },
    { c: "62,230,168", a: .12, f: 3.1, s: .7, y: .68, amp: 45 },
    { c: "127,212,255", a: .10, f: 4.2, s: -.9, y: .82, amp: 30 },
  ];
  const dots = Array.from({ length: 46 }, () => ({ x: Math.random(), y: Math.random(), r: Math.random() * 1.6 + .4, v: Math.random() * .25 + .05 }));
  function frame() {
    t += 0.012;
    ctx.clearRect(0, 0, W, H);
    const sp = scrollY * 0.0016;
    for (const L of lines) {
      ctx.beginPath();
      const baseY = (L.y + Math.sin(t * .3 + L.f) * .02) * H - sp * 60 * dpr;
      for (let x = 0; x <= W; x += 6 * dpr) {
        const u = x / W;
        const env = 0.55 + 0.45 * Math.sin(u * Math.PI);                 // softer at the edges
        const near = 1 + 1.4 * Math.exp(-((u - mx) ** 2) / .02) * (1 - Math.abs(my - L.y));   // pointer excites the string
        const y = baseY + env * near * L.amp * dpr * (
          Math.sin(u * L.f * 6.28 + t * L.s * 3 + sp) * .6 +
          Math.sin(u * L.f * 15 - t * 2.1) * .25 +
          Math.sin(u * 40 + t * 5) * .08);
        x ? ctx.lineTo(x, y) : ctx.moveTo(x, y);
      }
      ctx.strokeStyle = `rgba(${L.c},${L.a})`; ctx.lineWidth = 1.6 * dpr; ctx.stroke();
    }
    for (const d of dots) {
      d.y -= d.v * 0.0012; if (d.y < -0.02) { d.y = 1.02; d.x = Math.random(); }
      ctx.beginPath(); ctx.arc(d.x * W, ((d.y - sp * .05) % 1 + 1) % 1 * H, d.r * dpr, 0, 6.28);
      ctx.fillStyle = "rgba(180,220,255,.35)"; ctx.fill();
    }
    if (!reduce) requestAnimationFrame(frame);
  }
  frame();

  // ---------- EQ bars (hero + headphones section) ----------
  document.querySelectorAll(".hero-eq b").forEach((b, i) => {
    b.style.animationDuration = (0.45 + Math.random() * 0.6) + "s"; b.style.animationDelay = (-i * 0.13) + "s";
  });
  const eq = document.getElementById("eq");
  if (eq) for (let i = 0; i < 10; i++) {
    const b = document.createElement("b");
    b.style.animationDuration = (0.5 + Math.random() * 0.7) + "s"; b.style.animationDelay = (-Math.random()) + "s";
    eq.appendChild(b);
  }

  // ---------- mic before/after waveforms ----------
  const waves = [...document.querySelectorAll("canvas.wave")];
  function drawWave(c, ph) {
    const g = c.getContext("2d"), w = c.width = c.clientWidth * dpr, h = c.height = c.clientHeight * dpr;
    const noisy = c.dataset.noise === "1";
    g.clearRect(0, 0, w, h);
    const grad = g.createLinearGradient(0, 0, w, 0);
    if (noisy) { grad.addColorStop(0, "rgba(255,122,107,.9)"); grad.addColorStop(1, "rgba(255,170,120,.9)"); }
    else { grad.addColorStop(0, "rgba(127,212,255,1)"); grad.addColorStop(1, "rgba(62,230,168,1)"); }
    g.fillStyle = grad;
    const n = 120, bw = w / n;
    for (let i = 0; i < n; i++) {
      const u = i / n + ph * 0.05;
      // speech-like envelope: syllables with pauses between words
      const word = Math.max(0, Math.sin(u * 9.0) ) ** 1.5 * (0.6 + 0.4 * Math.sin(u * 37 + 1));
      const noise = noisy ? 0.22 + 0.12 * Math.sin(i * 12.9898 + ph * 7) * Math.sin(i * 78.233 + ph * 3) : 0.015;
      const v = Math.min(1, word * (noisy ? .8 : .9) + noise);
      const bh = Math.max(2 * dpr, v * h * 0.86);
      g.fillRect(i * bw + bw * .2, (h - bh) / 2, bw * .6, bh);
    }
  }
  let ph = 0;
  function waveLoop() { ph += 0.04; waves.forEach(c => drawWave(c, ph)); if (!reduce) setTimeout(() => requestAnimationFrame(waveLoop), 50); }
  waveLoop();

  // ---------- processing chain lights up stage by stage ----------
  const chain = [...document.querySelectorAll(".chain li")];
  let step = 0;
  if (chain.length && !reduce) setInterval(() => {
    chain.forEach((li, i) => li.classList.toggle("on", i <= step % (chain.length + 3) && step % (chain.length + 3) < chain.length + 1));
    step++;
  }, 420);
  else chain.forEach(li => li.classList.add("on"));

  // ---------- reveal on scroll, number bars ----------
  const io = new IntersectionObserver(es => es.forEach(e => {
    if (!e.isIntersecting) return;
    e.target.classList.add("in");
    e.target.querySelectorAll(".bar").forEach(bar => {
      const a = +bar.dataset.a, b = +bar.dataset.b, max = 70;
      const ia = bar.querySelector("i.a"), ib = bar.querySelector("i.b");
      ia.style.width = `calc((100% - 70px) * ${a / max})`; ia.dataset.v = a.toFixed(1) + " dB";
      ib.style.width = `calc((100% - 70px) * ${b / max})`; ib.dataset.v = b.toFixed(1) + " dB";
    });
    io.unobserve(e.target);
  }), { threshold: 0.15 });
  document.querySelectorAll(".reveal").forEach(el => io.observe(el));

  // card spotlight
  document.querySelectorAll(".card").forEach(c => c.addEventListener("pointermove", e => {
    const r = c.getBoundingClientRect();
    c.style.setProperty("--mx", (e.clientX - r.left) + "px"); c.style.setProperty("--my", (e.clientY - r.top) + "px");
  }));

  // ---------- German / English ----------
  const de = {
    "nav.mic": "Mikrofon", "nav.headphones": "Kopfhörer", "nav.menubar": "Menüleiste", "nav.install": "Installation",
    "hero.eyebrow": "Kostenlos · Open Source · Von Apple notarisiert",
    "hero.title": "Dein PlayStation-Link-Headset.<br><span class=\"grad\">Endlich zu Hause auf dem Mac.</span>",
    "hero.lead": "Earshot macht Pulse Elite und Pulse Explore unter macOS nativ: Lautstärketasten, die funktionieren, ein Mikrofon mit Echtzeit-Rauschunterdrückung, ein 10-Band-EQ, Mithören und eine Menüleiste voller Schnelleinstellungen.",
    "cta.download": "Für macOS laden", "cta.source": "Quellcode ansehen",
    "hero.fine": "macOS 13 oder neuer · Apple Silicon und Intel · Kein Konto, kein Tracking",
    "p1.t": "Lautstärketasten taten nichts", "p1.d": "Der Adapter meldet sich ohne Lautstärke- und Stummregler. Earshot ergänzt sie, damit Tasten, Kontrollzentrum und Systemeinstellungen funktionieren.",
    "p2.t": "Das Mikro war roh und verrauscht", "p2.d": "Lüfter, Tastatur und Raumhall gingen direkt in Discord. Jetzt reinigt eine Echtzeit-Kette deine Stimme, bevor jemand sie hört.",
    "p3.t": "Du hast dich selbst nicht gehört", "p3.d": "Mithören spielt deine Stimme ins Headset zurück, damit du bei Anrufen nicht mehr schreist.",
    "mic.k": "Mikrofon", "mic.t": "Klingt wie im Studio. Auch mit laufendem Ventilator.",
    "mic.d": "Jedes Wort läuft in Echtzeit durch acht Stufen, in etwa 30 ms. Jede lässt sich abschalten, im A/B-Vergleich anhören und live beobachten.",
    "chain.1": "Hochpass", "chain.2": "Rauschunterdrückung", "chain.3": "Gate", "chain.4": "Auto-Pegel", "chain.5": "Kompressor", "chain.6": "De-Esser", "chain.7": "Stimm-EQ", "chain.8": "Limiter",
    "mic.presets": "Voreinstellungen: Party-Chat · Discord / Anrufe · Neutral · Streaming",
    "ab.before": "Vorher", "ab.after": "Nachher",
    "num.t": "Gemessen, nicht versprochen", "num.d": "Abstand zwischen Stimme und Hintergrund (höher ist besser), roh vs. Voreinstellung Party-Chat, in Testszenen.",
    "num.fan": "Ventilator", "num.keys": "Tastatur", "num.quiet": "Leiser Sprecher", "num.ess": "Zischlaute", "num.raw": "Roh",
    "hp.k": "Kopfhörer", "hp.t": "Stell ein, was du hörst.",
    "hp.d": "Ein 10-Band-EQ mit Voreinstellungen für Schritte, Musik, Filme und späte Abende. Crossfeed gegen Ermüdung, Balance, Mono und ein Limiter, der deine Ohren vor plötzlichen Spitzen schützt.",
    "hp.1": "Voreinstellungen: Linear, Bass-Boost, FPS, Musik, Filme, Sprache, Höhen, Nacht",
    "hp.2": "Schaltet beim Einstecken des Adapters aufs Headset um und beim Abziehen zurück",
    "hp.3": "44,1 und 48 kHz ohne Umrechnung",
    "mb.k": "Menüleiste", "mb.t": "Alles einen Klick entfernt.",
    "mb.d": "Schnelleinstellungen für Stumm, Rauschunterdrückung, Mithören und EQ. Insights zeigen, wie lange du gehört und gesprochen hast, wie laut es war und wie viel Rauschen Earshot entfernt hat. ⌥⌘M schaltet dein Mikro in jeder App stumm.",
    "mb.note": "Insights bleiben auf deinem Mac. Screenshot mit Beispieldaten.",
    "in.t": "In einer Minute startklar.", "in.1t": "Laden", "in.1d": "DMG öffnen und Earshot in den Programme-Ordner ziehen.",
    "in.2t": "Treiber installieren", "in.2d": "In der Menüleiste auf „Treiber installieren“ klicken und dein Mac-Passwort eingeben. Der Ton pausiert zwei Sekunden.",
    "in.3t": "Einstecken & reden", "in.3d": "Earshot schaltet aufs Headset um. In Discord, Zoom oder OBS „Earshot Mic“ wählen.",
    "os.k": "Open Source", "os.t": "Kostenlos, MIT-Lizenz, kein Tracking.",
    "os.d": "Die App hat überhaupt keinen Netzwerkzugriff. Jede Zeile liegt auf <a href=\"https://github.com/farazfarid/Earshot\">GitHub</a>. Aufgebaut auf der Treiber-Architektur von <a href=\"https://github.com/dinoblack/Eolyra\">Eolyra</a> (MIT) und <a href=\"https://github.com/xiph/rnnoise\">RNNoise</a> (BSD-3).",
    "q1": "Welche Headsets funktionieren?", "a1": "Pulse Elite und Pulse Explore über den PlayStation-Link-USB-Adapter. Für Bluetooth brauchst du Earshot nicht.",
    "q2": "Werden Headset-Tasten und Akkustand angezeigt?", "a2": "Noch nicht. Das Steuerprotokoll des Adapters ist nicht dokumentiert; daran wird offen gearbeitet.",
    "q3": "Wie entferne ich Earshot?", "a3": "Einstellungen → Allgemein → Treiber entfernen, danach die App in den Papierkorb ziehen.",
    "q4": "Ist das von Sony?", "a4": "Nein. Earshot ist ein unabhängiges Projekt und nicht mit Sony Interactive Entertainment verbunden.",
    "foot.disclaimer": "Earshot ist nicht mit Sony Interactive Entertainment verbunden und wird von Sony weder unterstützt noch gesponsert. PlayStation, PlayStation Link, Pulse Elite und Pulse Explore sind Marken ihrer jeweiligen Inhaber.",
  };
  const en = {};
  document.querySelectorAll("[data-i18n]").forEach(el => en[el.dataset.i18n] = el.textContent);
  document.querySelectorAll("[data-i18n-html]").forEach(el => en[el.dataset.i18nHtml] = el.innerHTML);
  function setLang(l) {
    const d = l === "de" ? de : en;
    document.documentElement.lang = l;
    document.querySelectorAll("[data-i18n]").forEach(el => { const v = d[el.dataset.i18n]; if (v) el.textContent = v; });
    document.querySelectorAll("[data-i18n-html]").forEach(el => { const v = d[el.dataset.i18nHtml]; if (v) el.innerHTML = v; });
    document.getElementById("lang").textContent = l === "de" ? "EN" : "DE";
    try { localStorage.setItem("lang", l); } catch {}
  }
  let lang = "en";
  try { lang = localStorage.getItem("lang") || ((navigator.language || "").startsWith("de") ? "de" : "en"); } catch {}
  if (lang === "de") setLang("de");
  document.getElementById("lang").addEventListener("click", () => setLang(document.documentElement.lang === "de" ? "en" : "de"));
})();
