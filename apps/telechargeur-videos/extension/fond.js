// Tâche de fond : repère les flux vidéo que les lecteurs des pages chargent (HLS .m3u8, DASH .mpd, MP4, WebM).
// Ces adresses servent de « secours » quand le site n'est pas reconnu directement.
const MOTIF_FLUX = /\.(m3u8|mpd|mp4|webm|m4v|mov)(\?|#|$)/i;
const MOTIF_MORCEAU = /(\.ts|\.m4s|\.aac)(\?|$)|[?&](range|bytestart)=|\/seg[-_]?\d|frag(ment)?[-_]?\d|chunk[-_]?\d/i;
const MAX_PAR_ONGLET = 25;

async function lire(tabId) {
  const cle = "flux_" + tabId;
  return (await chrome.storage.session.get(cle))[cle] || [];
}

async function ecrire(tabId, liste) {
  await chrome.storage.session.set({ ["flux_" + tabId]: liste.slice(-MAX_PAR_ONGLET) });
}

chrome.webRequest.onBeforeRequest.addListener(
  (details) => {
    if (details.tabId < 0 || !MOTIF_FLUX.test(details.url) || MOTIF_MORCEAU.test(details.url)) return;
    lire(details.tabId).then((liste) => {
      if (liste.some((f) => f.url === details.url)) return;
      const type = (details.url.match(MOTIF_FLUX) || [])[1].toLowerCase();
      liste.push({ url: details.url, type, moment: Date.now() });
      return ecrire(details.tabId, liste);
    });
  },
  { urls: ["<all_urls>"], types: ["media", "xmlhttprequest", "other"] }
);

// Nouvelle page dans l'onglet : on oublie les flux de la page précédente.
chrome.tabs.onUpdated.addListener((tabId, info) => {
  if (info.url) chrome.storage.session.remove("flux_" + tabId);
});
chrome.tabs.onRemoved.addListener((tabId) => chrome.storage.session.remove("flux_" + tabId));
