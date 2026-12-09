// Earshot landing page: scroll reveals, measured bars, nav border, EN/DE.
(() => {
  // ---------- reveals (staggered per parent) ----------
  const groups = new Map();
  document.querySelectorAll(".reveal").forEach(el => {
    const p = el.parentElement, n = groups.get(p) || 0;
    el.style.setProperty("--i", n); groups.set(p, n + 1);
  });
  const io = new IntersectionObserver(entries => {
    for (const e of entries) if (e.isIntersecting) { e.target.classList.add("in"); io.unobserve(e.target); }
  }, { rootMargin: "0px 0px -8% 0px", threshold: 0.08 });
  document.querySelectorAll(".reveal").forEach(el => io.observe(el));

  // ---------- measured bars ----------
  const max = 70;
  const bars = document.querySelectorAll(".bar");
  bars.forEach(b => { b.querySelector("b").textContent = "+" + (b.dataset.b - b.dataset.a).toFixed(1) + " dB"; });
  const bio = new IntersectionObserver(entries => {
    for (const e of entries) if (e.isIntersecting) {
      e.target.querySelectorAll(".bar").forEach(b => {
        b.querySelector("i.a").style.transform = `scaleX(${b.dataset.a / max})`;
        b.querySelector("i.b").style.transform = `scaleX(${b.dataset.b / max})`;
      });
      bio.unobserve(e.target);
    }
  }, { threshold: 0.3 });
  const barsBox = document.querySelector(".bars");
  if (barsBox) bio.observe(barsBox);

  // ---------- nav border after scrolling ----------
  const nav = document.querySelector(".nav");
  const top = document.createElement("div");
  top.style.cssText = "position:absolute;top:0;height:8px;width:1px";
  document.body.prepend(top);
  new IntersectionObserver(([e]) => nav.classList.toggle("scrolled", !e.isIntersecting)).observe(top);

  // ---------- language ----------
  const de = {
    "nav.features": "Funktionen", "nav.headset": "Headset", "nav.mic": "Mikrofon", "nav.install": "Installation",
    "cta.short": "Laden", "cta.download": "Für macOS laden", "cta.source": "Quellcode ansehen",
    "hero.new": "Neu", "hero.badge": "Version 1.1 steuert das Headset selbst",
    "hero.title": "Dein PlayStation-Link-Headset, zu Hause auf dem Mac.",
    "hero.lead": "Earshot ist eine kostenlose Menüleisten-App mit Audiotreiber für Pulse Elite und Pulse Explore. Akkustand, Headset-EQ und Mithören, Lautstärketasten, die funktionieren, und ein Mikrofon, das Tastatur und Lüfter herausfiltert.",
    "hero.meta": "macOS 13 oder neuer · Apple Silicon und Intel · Von Apple notarisiert",
    "spec.1": "Latenz der Mikrofonkette", "spec.2": "ohne Umrechnung", "spec.3": "Konten, Werbung oder Tracking", "spec.4": "Open Source",
    "ft.k": "Funktionen", "ft.t": "Alles, was dem Adapter auf macOS gefehlt hat.",
    "b1.tag": "Headset", "b1.t": "Das Headset selbst steuern",
    "b1.d": "Earshot spricht mit dem Adapter wie der offizielle Treiber. Du siehst den Akku, wechselst den Headset-EQ, passt die drei Audiomodi an und stellst das verzögerungsfreie Mithören des Headsets ein.",
    "b2.tag": "Stumm", "b2.t": "Eine Stummschaltung für alles", "b2.d": "Die Taste am Headset, die Menüleiste und das Tastenkürzel bleiben gleich.",
    "b3.tag": "Lautstärke", "b3.t": "Lautstärketasten, die funktionieren",
    "b3.d": "Der Adapter meldet sich ohne Lautstärkeregler. Earshot ergänzt sie für Tastatur, Kontrollzentrum und Systemeinstellungen.",
    "b4.tag": "Mikrofon", "b4.t": "Deine Stimme, ohne den Raum",
    "b4.d": "Acht Stufen laufen in Echtzeit, bevor Discord, Zoom oder OBS dich hören. Jede lässt sich abschalten und im A/B-Vergleich anhören.",
    "chain.1": "Hochpass", "chain.2": "Rauschunterdrückung", "chain.3": "Gate", "chain.4": "Pegelautomatik",
    "chain.5": "Kompressor", "chain.6": "De-Esser", "chain.7": "Stimm-EQ", "chain.8": "Limiter",
    "b5.tag": "Kopfhörer", "b5.t": "10-Band-EQ auf dem Mac",
    "b5.d": "Voreinstellungen für Schritte, Musik, Filme und späte Abende, dazu Crossfeed und ein Limiter gegen plötzliche Spitzen.",
    "b6.tag": "Updates", "b6.t": "Immer die neueste Version",
    "b6.d": "Earshot prüft GitHub auf neue Versionen, kontrolliert Apples Signatur und installiert sie mit einem Klick.",
    "num.k": "Gemessen", "num.t": "Klarere Stimme in jeder Testszene.",
    "num.d": "Abstand zwischen Stimme und Hintergrund in dB, Mikrofon roh gegen die Voreinstellung Party-Chat. Mehr ist besser.",
    "num.fan": "Lüfter", "num.keys": "Tastatur", "num.quiet": "Leise Stimme", "num.ess": "Zischlaute", "num.raw": "Roh",
    "mb.k": "Menüleiste", "mb.t": "Alles einen Klick entfernt.",
    "mb.d": "Schnelleinstellungen für Stummschaltung, Rauschunterdrückung, Mithören und beide Equalizer. Insights zeigen, wie lange du zugehört und gesprochen hast, wie laut es war und wie viel Rauschen Earshot entfernt hat. Sie verlassen deinen Mac nie.",
    "in.k": "Installation", "in.t": "In einer Minute startklar.",
    "in.1t": "Laden", "in.1d": "DMG öffnen und Earshot in „Programme“ ziehen.",
    "in.2t": "Treiber installieren", "in.2d": "In der Menüleiste auf „Treiber installieren“ klicken und das Mac-Passwort eingeben. Der Ton pausiert zwei Sekunden.",
    "in.3t": "Einstecken und loslegen", "in.3d": "Earshot schaltet auf das Headset um. In Discord, Zoom oder OBS „Earshot Mic“ wählen.",
    "os.k": "Open Source", "os.t": "Kostenlos, MIT-Lizenz, ohne Tracking.",
    "os.d": "Jede Zeile auf <a href=\"https://github.com/farazfarid/Earshot\">GitHub</a> lesen. Aufgebaut auf der Treiber-Architektur von <a href=\"https://github.com/dinoblack/Eolyra\">Eolyra</a> (MIT) und <a href=\"https://github.com/xiph/rnnoise\">RNNoise</a> (BSD-3).",
    "q1": "Welche Headsets funktionieren?", "a1": "Pulse Elite und Pulse Explore über den PlayStation-Link-USB-Adapter. Für Bluetooth brauchst du Earshot nicht.",
    "q2": "Zeigt Earshot Akku und Headset-EQ?", "a2": "Ja, seit Version 1.1. Earshot liest Akku, Stummtaste, Lautstärke, Mithören und den EQ des Headsets über den Adapter und kann sie ändern.",
    "q3": "Geht die App ins Internet?", "a3": "Nur um bei GitHub nach einer neuen Version zu fragen. Sie sendet keine persönlichen Daten, und du kannst die Update-Prüfung in den Einstellungen abschalten.",
    "q4": "Wie entferne ich es?", "a4": "Einstellungen → Allgemein → Treiber entfernen, danach die App in den Papierkorb ziehen.",
    "q5": "Ist das von Sony?", "a5": "Nein. Earshot ist ein unabhängiges Projekt und nicht mit Sony Interactive Entertainment verbunden.",
    "end.t": "Gib deinem Headset eine richtige Mac-App.", "end.meta": "Kostenlos · macOS 13 oder neuer",
    "foot.disclaimer": "Earshot ist nicht mit Sony Interactive Entertainment verbunden und wird von Sony weder unterstützt noch gesponsert. PlayStation, PlayStation Link, Pulse Elite und Pulse Explore sind Marken ihrer jeweiligen Inhaber.",
  };
  const en = {};
  document.querySelectorAll("[data-i18n]").forEach(el => en[el.dataset.i18n] = el.textContent);
  document.querySelectorAll("[data-i18n-html]").forEach(el => en[el.dataset.i18nHtml] = el.innerHTML);
  const btn = document.getElementById("lang");
  function setLang(l) {
    const d = l === "de" ? de : en;
    document.documentElement.lang = l;
    document.querySelectorAll("[data-i18n]").forEach(el => { const v = d[el.dataset.i18n]; if (v) el.textContent = v; });
    document.querySelectorAll("[data-i18n-html]").forEach(el => { const v = d[el.dataset.i18nHtml]; if (v) el.innerHTML = v; });
    btn.textContent = l === "de" ? "EN" : "DE";
    try { localStorage.setItem("lang", l); } catch {}
  }
  let lang = "en";
  try { lang = localStorage.getItem("lang") || ((navigator.language || "").startsWith("de") ? "de" : "en"); } catch {}
  if (lang === "de") setLang("de");
  btn.addEventListener("click", () => setLang(document.documentElement.lang === "de" ? "en" : "de"));
})();
