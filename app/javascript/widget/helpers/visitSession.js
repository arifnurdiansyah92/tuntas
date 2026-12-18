// A "visit" is one stay on the website, like a tawk.to session: it survives page refreshes and spans every tab of the
// site that is open at the same time, and it ends once all of them are closed. The widget sends the visit id with each
// request; a customer's message in a new visit starts a new chat (which rings for the team) instead of continuing the
// previous one, unless that chat is still going: waiting for the team's reply or active more recently than Tuntas AI
// closes an idle chat, an hour by default (see Widget::ConversationVisitService). The earlier chats stay visible as
// history.
//
// Every open tab keeps a heartbeat in localStorage and removes it when the page goes away. A page load continues the
// stored visit when it is a refresh of a tab that was already in it (the tab id lives in sessionStorage, which survives
// a refresh but not closing the tab) or when another tab of the visit is still alive.
import getUuid from './uuid';

export const VISIT_HEADER = 'X-Tuntas-Visit';
export const HEARTBEAT_MS = 15000;
export const STALE_TAB_MS = 45000;

const storageKey = websiteToken => `tuntas_visit_${websiteToken || 'widget'}`;
const tabKey = websiteToken => `tuntas_visit_tab_${websiteToken || 'widget'}`;

const newId = () =>
  window.crypto?.randomUUID
    ? window.crypto.randomUUID()
    : `${getUuid()}-${Date.now().toString(36)}`;

const readVisit = (storage, key) => {
  try {
    const visit = JSON.parse(storage.getItem(key) || 'null');
    if (
      visit &&
      typeof visit.id === 'string' &&
      visit.tabs &&
      typeof visit.tabs === 'object'
    ) {
      return visit;
    }
  } catch (error) {
    // A corrupt entry starts a new visit.
  }
  return null;
};

const liveTabs = (tabs, now) =>
  Object.fromEntries(
    Object.entries(tabs).filter(([, beat]) => now - beat < STALE_TAB_MS)
  );

// Decides the visit for this page load. Pure, so it can be tested without timers.
export const resolveVisit = ({ visit, tabId, isRefresh, now }) => {
  const tabs = visit ? liveTabs(visit.tabs, now) : {};
  delete tabs[tabId];
  const continues = visit && (isRefresh || Object.keys(tabs).length > 0);
  return {
    id: continues ? visit.id : newId(),
    tabs: { ...(continues ? tabs : {}), [tabId]: now },
  };
};

export const startVisitSession = (
  websiteToken,
  { local = window.localStorage, session = window.sessionStorage } = {}
) => {
  const key = storageKey(websiteToken);
  let tabId;
  let isRefresh = false;
  try {
    tabId = session.getItem(tabKey(websiteToken));
    isRefresh = Boolean(tabId);
    if (!tabId) {
      tabId = newId();
      session.setItem(tabKey(websiteToken), tabId);
    }
  } catch (error) {
    // Storage is blocked (e.g. third-party cookies off): no visit id, so chats continue as before.
    return null;
  }

  const write = visit => {
    try {
      local.setItem(key, JSON.stringify(visit));
    } catch (error) {
      // Ignore a full or blocked storage.
    }
  };

  const visit = resolveVisit({
    visit: readVisit(local, key),
    tabId,
    isRefresh,
    now: Date.now(),
  });
  write(visit);

  // Another tab may have started a new visit meanwhile; the stored one wins so all tabs share it.
  const beat = () => {
    const now = Date.now();
    const stored = readVisit(local, key);
    const current = stored || visit;
    if (stored) visit.id = stored.id;
    write({
      id: current.id,
      tabs: { ...liveTabs(current.tabs, now), [tabId]: now },
    });
  };
  const leave = () => {
    const stored = readVisit(local, key);
    if (!stored) return;
    delete stored.tabs[tabId];
    write(stored);
  };

  window.setInterval(beat, HEARTBEAT_MS);
  window.addEventListener('pagehide', leave);
  // A page restored from the back/forward cache rejoins its visit.
  window.addEventListener('pageshow', event => {
    if (event.persisted) beat();
  });

  return {
    get id() {
      const stored = readVisit(local, key);
      return stored ? stored.id : visit.id;
    },
  };
};
