import { resolveVisit, startVisitSession, STALE_TAB_MS } from '../visitSession';

const memoryStorage = () => {
  const data = {};
  return {
    getItem: key => (key in data ? data[key] : null),
    setItem: (key, value) => {
      data[key] = String(value);
    },
    removeItem: key => {
      delete data[key];
    },
  };
};

describe('resolveVisit', () => {
  const now = 1_000_000;

  it('starts a new visit when there is none', () => {
    const visit = resolveVisit({
      visit: null,
      tabId: 't1',
      isRefresh: false,
      now,
    });
    expect(visit.id).toBeTruthy();
    expect(visit.tabs).toEqual({ t1: now });
  });

  it('continues the visit on a refresh of the same tab', () => {
    const stored = { id: 'v1', tabs: {} };
    const visit = resolveVisit({
      visit: stored,
      tabId: 't1',
      isRefresh: true,
      now,
    });
    expect(visit.id).toBe('v1');
  });

  it('joins the visit while another tab of the site is open', () => {
    const stored = { id: 'v1', tabs: { t2: now - 1000 } };
    const visit = resolveVisit({
      visit: stored,
      tabId: 't1',
      isRefresh: false,
      now,
    });
    expect(visit.id).toBe('v1');
    expect(visit.tabs).toEqual({ t2: now - 1000, t1: now });
  });

  it('starts a new visit once every tab was closed', () => {
    const stored = { id: 'v1', tabs: {} };
    const visit = resolveVisit({
      visit: stored,
      tabId: 't1',
      isRefresh: false,
      now,
    });
    expect(visit.id).not.toBe('v1');
  });

  it('ignores tabs that stopped beating (crashed or killed)', () => {
    const stored = { id: 'v1', tabs: { t2: now - STALE_TAB_MS - 1 } };
    const visit = resolveVisit({
      visit: stored,
      tabId: 't1',
      isRefresh: false,
      now,
    });
    expect(visit.id).not.toBe('v1');
    expect(visit.tabs).toEqual({ t1: now });
  });
});

describe('startVisitSession', () => {
  let local;

  beforeEach(() => {
    local = memoryStorage();
  });

  it('keeps the visit across a refresh but not after closing the only tab', () => {
    const tab = memoryStorage();
    const first = startVisitSession('tok', { local, session: tab });
    const firstId = first.id;
    window.dispatchEvent(new Event('pagehide'));

    // Refresh: same tab, sessionStorage kept.
    const refreshed = startVisitSession('tok', { local, session: tab });
    expect(refreshed.id).toBe(firstId);
    window.dispatchEvent(new Event('pagehide'));

    // Tab closed, site opened again in a new tab: new sessionStorage.
    const reopened = startVisitSession('tok', {
      local,
      session: memoryStorage(),
    });
    expect(reopened.id).not.toBe(firstId);
  });

  it('shares the visit with a second tab opened while the first is still open', () => {
    const first = startVisitSession('tok', { local, session: memoryStorage() });
    const second = startVisitSession('tok', {
      local,
      session: memoryStorage(),
    });
    expect(second.id).toBe(first.id);
  });

  it('returns null when storage is blocked', () => {
    const blocked = {
      getItem: () => {
        throw new Error('blocked');
      },
      setItem: () => {
        throw new Error('blocked');
      },
    };
    expect(startVisitSession('tok', { local, session: blocked })).toBeNull();
  });
});
