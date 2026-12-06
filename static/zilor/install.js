(() => {
  'use strict';
  let promptEvent = null;
  const notice = document.getElementById('install-notice');
  const guide = document.getElementById('install-guide');
  const installed = () => matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
  const isiOS = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  const showNotice = () => {
    if (!installed() && !sessionStorage.getItem('zilor-install-dismissed')) notice.hidden = false;
  };
  const openGuide = () => {
    document.getElementById('install-guide-text').textContent = installed()
      ? 'A Zilor EDU já está instalada neste dispositivo.'
      : isiOS
        ? 'No Safari, toque em Compartilhar e escolha Adicionar à Tela de Início.'
        : 'Abra o menu do navegador e selecione Instalar aplicativo ou Adicionar à tela inicial.';
    guide.showModal();
  };
  async function requestInstall() {
    if (!promptEvent) { openGuide(); return; }
    const event = promptEvent; promptEvent = null;
    try { await event.prompt(); const choice = await event.userChoice; if (choice.outcome === 'accepted') notice.hidden = true; }
    catch { openGuide(); }
  }
  window.addEventListener('beforeinstallprompt', e => {
    e.preventDefault(); promptEvent = e; showNotice();
  });
  window.addEventListener('appinstalled', () => { notice.hidden = true; promptEvent = null; });
  document.getElementById('install-button').addEventListener('click', requestInstall);
  document.getElementById('install-confirm').addEventListener('click', requestInstall);
  document.getElementById('install-dismiss').addEventListener('click', () => {
    notice.hidden = true; sessionStorage.setItem('zilor-install-dismissed', '1');
  });
  if (isiOS && !installed()) window.addEventListener('load', () => setTimeout(showNotice, 1500));
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('/sw.js', {scope: '/'}).catch(() => {});
  }
})();
