// Bouton « Téléchargeur de vidéos » : détecte les vidéos de la page ouverte
// et demande au service local (logiciel sur le PC) de les télécharger.
const SERVICE = "http://127.0.0.1:47800";
const $ = (id) => document.getElementById(id);
let cookiesPage = [];

async function appeler(chemin, donnees = {}) {
  const r = await fetch(SERVICE + chemin, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(donnees),
  });
  if (!r.ok) throw new Error("Erreur du service (" + r.status + ")");
  return r.json();
}

function afficherEtat(texte, erreur = false) {
  const e = $("etat");
  e.textContent = texte;
  e.className = "etat" + (erreur ? " erreur" : "");
  e.hidden = !texte;
}

function duree(sec) {
  if (!sec) return "";
  sec = Math.round(sec);
  const h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60), s = sec % 60;
  return (h ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(s).padStart(2, "0");
}

// Liens présents dans la page : la page elle-même, les lecteurs vidéo, les lecteurs intégrés.
function lirePage() {
  const liens = [location.href];
  const ajoute = (u) => {
    try {
      const x = new URL(u, location.href);
      if (x.protocol === "http:" || x.protocol === "https:") liens.push(x.href);
    } catch (e) { /* lien invalide */ }
  };
  document.querySelectorAll("video, video source").forEach((v) => ajoute(v.currentSrc || v.src));
  document.querySelectorAll("iframe").forEach((f) => {
    const r = f.getBoundingClientRect();
    if (r.width >= 200 && r.height >= 120) ajoute(f.src);
  });
  document.querySelectorAll('meta[property="og:video"], meta[property="og:video:url"], meta[property="og:video:secure_url"]')
    .forEach((m) => ajoute(m.content));
  const image = document.querySelector('meta[property="og:image"]');
  return { liens: [...new Set(liens)], image: image ? image.content : null };
}

// Flux repérés pendant la lecture (voir fond.js) : on garde les plus utiles.
async function lireFlux(tab) {
  const cle = "flux_" + tab.id;
  const liste = (await chrome.storage.session.get(cle))[cle] || [];
  const note = (f) => (f.type === "m3u8" || f.type === "mpd" ? 2 : 0) + (/master|playlist|manifest/i.test(f.url) ? 1 : 0);
  const vus = new Set();
  return liste
    .filter((f) => { const p = f.url.split("?")[0]; if (vus.has(p)) return false; vus.add(p); return true; })
    .sort((a, b) => note(b) - note(a))
    .slice(0, 3);
}

// Cookies de la fenêtre où se trouve l'onglet (navigation privée comprise),
// pour les sites où l'on est connecté. Ils ne sont envoyés qu'au logiciel sur ce PC.
async function lireCookies(tab, liens) {
  const magasins = await chrome.cookies.getAllCookieStores();
  const magasin = magasins.find((m) => m.tabIds.includes(tab.id));
  const tous = new Map();
  const origines = [...new Set(liens.map((l) => { try { return new URL(l).origin; } catch (e) { return null; } }).filter(Boolean))];
  for (const origine of origines) {
    const liste = await chrome.cookies.getAll({ url: origine, storeId: magasin ? magasin.id : undefined });
    for (const c of liste) tous.set(c.domain + "|" + c.path + "|" + c.name, c);
  }
  return [...tous.values()].map((c) => ({
    domain: c.domain, hostOnly: c.hostOnly, path: c.path, secure: c.secure,
    expirationDate: c.expirationDate, name: c.name, value: c.value,
  }));
}

function afficherVideos(videos) {
  const ul = $("videos");
  ul.innerHTML = "";
  for (const v of videos) {
    const li = document.createElement("li");
    const img = document.createElement("img");
    if (v.miniature) img.src = v.miniature;
    img.alt = "";
    const infos = document.createElement("div");
    infos.className = "infos";
    const titre = document.createElement("div");
    titre.className = "titre";
    titre.textContent = v.titre;
    titre.title = v.titre;
    const details = document.createElement("div");
    details.className = "details";
    details.textContent = [v.site, duree(v.duree)].filter(Boolean).join(" · ");
    if (v.flux) details.title = v.lien;
    const boutons = document.createElement("div");
    boutons.className = "boutons";
    for (const [choix, texte, classe] of [["les2", "MP4 + MP3", "principal"], ["mp4", "MP4", ""], ["mp3", "MP3", ""]]) {
      const b = document.createElement("button");
      b.textContent = texte;
      if (classe) b.className = classe;
      b.addEventListener("click", () => telecharger(v, choix, b));
      boutons.append(b);
    }
    infos.append(titre, details, boutons);
    li.append(img, infos);
    ul.append(li);
  }
}

async function telecharger(video, choix, bouton) {
  bouton.disabled = true;
  try {
    await appeler("/telecharger", {
      lien: video.lien, titre: video.titre, choix, cookies: cookiesPage,
      flux: !!video.flux, referer: video.referer || null,
    });
    suivre();
  } catch (e) {
    afficherEtat("Impossible de lancer le téléchargement : " + e.message, true);
  } finally {
    setTimeout(() => { bouton.disabled = false; }, 1500);
  }
}

let minuterie = null;
async function suivre() {
  try {
    const { travaux } = await appeler("/travaux");
    const ul = $("travaux");
    ul.innerHTML = "";
    $("bloc-travaux").hidden = travaux.length === 0;
    let actifs = 0;
    for (const t of travaux) {
      if (t.etat === "en cours" || t.etat === "en attente") actifs++;
      const li = document.createElement("li");
      li.className = t.etat === "terminé" ? "termine" : t.etat === "échec" ? "echec" : "";
      const titre = document.createElement("div");
      titre.className = "titre";
      titre.textContent = t.titre;
      const message = document.createElement("div");
      message.className = "message";
      message.textContent = (t.etat === "échec" ? "Échec : " : "") + t.message;
      li.append(titre, message);
      if (t.etat === "en cours" || t.etat === "en attente") {
        const barre = document.createElement("div");
        barre.className = "barre";
        const plein = document.createElement("div");
        plein.style.width = (t.pourcent || 0) + "%";
        barre.append(plein);
        li.append(barre);
      }
      ul.append(li);
    }
    clearTimeout(minuterie);
    if (actifs) minuterie = setTimeout(suivre, 1000);
  } catch (e) { /* le service s'est arrêté */ }
}

async function demarrer() {
  $("ouvrir").addEventListener("click", () => appeler("/ouvrir").catch(() => {}));

  try {
    await appeler("/ping");
  } catch (e) {
    // Service arrêté : Chrome le démarre tout seul (programme hote_chrome du logiciel).
    afficherEtat("Démarrage du service…");
    let ok = false;
    try {
      const r = await chrome.runtime.sendNativeMessage("fr.karapps.telechargeur", { demarrer: true });
      ok = !!(r && r.ok);
    } catch (err) { /* hôte non déclaré : relancer installer.bat */ }
    if (!ok) {
      afficherEtat("Impossible de démarrer le service du logiciel. Relance « installer.bat » "
        + "dans le dossier du logiciel (une seule fois), puis réessaie.", true);
      return;
    }
    afficherEtat("");
  }
  suivre();

  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  if (!tab || !/^https?:/.test(tab.url || "")) {
    afficherEtat("Ouvre d'abord la page d'une vidéo.", true);
    return;
  }

  let liens = [tab.url], image = null;
  try {
    const [resultat] = await chrome.scripting.executeScript({ target: { tabId: tab.id }, func: lirePage });
    if (resultat && resultat.result) ({ liens, image } = resultat.result);
  } catch (e) { /* page protégée : on garde au moins l'adresse de la page */ }

  let flux = [];
  try { flux = await lireFlux(tab); } catch (e) { flux = []; }

  try {
    cookiesPage = await lireCookies(tab, liens.concat(flux.map((f) => f.url)));
  } catch (e) { cookiesPage = []; }

  // Les flux du lecteur s'affichent tout de suite, la recherche par le logiciel prend quelques secondes.
  const videosFlux = flux.map((f, i) => ({
    lien: f.url, flux: true, referer: tab.url, miniature: image,
    titre: (tab.title || "Vidéo") + (flux.length > 1 ? " (" + (i + 1) + ")" : ""),
    site: "Flux du lecteur (" + f.type.toUpperCase() + ")",
  }));
  if (videosFlux.length) afficherVideos(videosFlux);

  try {
    const { videos } = await appeler("/detecter", { liens, cookies: cookiesPage });
    const toutes = videos.concat(videosFlux);
    if (!toutes.length) {
      afficherEtat("Aucune vidéo trouvée. Lance la lecture de la vidéo quelques secondes, puis rouvre ce bouton.", true);
      return;
    }
    afficherEtat("");
    afficherVideos(toutes);
  } catch (e) {
    afficherEtat("La recherche des vidéos a échoué : " + e.message, true);
  }
}

demarrer();
