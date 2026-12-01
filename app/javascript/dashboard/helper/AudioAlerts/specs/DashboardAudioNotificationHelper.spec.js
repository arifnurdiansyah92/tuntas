import { describe, it, expect, vi, beforeEach } from 'vitest';
import { DashboardAudioNotificationHelper } from '../DashboardAudioNotificationHelper';
import WindowVisibilityHelper from '../WindowVisibilityHelper';

vi.mock('dashboard/store', () => ({ default: {} }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('../faviconHelper', () => ({
  showBadgeOnFavicon: vi.fn(),
  initFaviconSwitcher: vi.fn(),
}));
vi.mock('../WindowVisibilityHelper', () => ({
  default: { isWindowVisible: vi.fn(() => false) },
}));

const ME = 7;
const conversation = (overrides = {}) => ({
  id: 42,
  status: 'open',
  meta: { assignee: { id: ME } },
  ...overrides,
});

describe('DashboardAudioNotificationHelper#onConversationNeedsAgent', () => {
  let helper;

  const configure = (audioAlertType, alwaysPlayAudioAlert = false) => {
    helper.notificationConfig = {
      ...helper.notificationConfig,
      audioAlertType: audioAlertType.split('+'),
      playAlertOnlyWhenHidden: !alwaysPlayAudioAlert,
    };
  };

  beforeEach(() => {
    vi.useFakeTimers();
    WindowVisibilityHelper.isWindowVisible.mockReturnValue(false);
    helper = new DashboardAudioNotificationHelper({});
    helper.store = {
      hasConversationPermission: () => true,
      isMessageFromCurrentConversation: vi.fn(() => false),
    };
    helper.currentUser = { id: ME };
    helper.playAudioAlert = vi.fn();
    configure('all');
  });

  it('rings when the AI hands a conversation to a human', () => {
    helper.onConversationNeedsAgent(conversation({ meta: {} }));

    expect(helper.playAudioAlert).toHaveBeenCalledTimes(1);
  });

  it('rings once for the handoff and the assignment that follows it', () => {
    helper.onConversationNeedsAgent(conversation());
    helper.onConversationNeedsAgent(conversation(), { assignedOnly: true });
    expect(helper.playAudioAlert).toHaveBeenCalledTimes(1);

    vi.advanceTimersByTime(10001);
    helper.onConversationNeedsAgent(conversation(), { assignedOnly: true });
    expect(helper.playAudioAlert).toHaveBeenCalledTimes(2);
  });

  it('stays quiet while the AI still holds the conversation', () => {
    helper.onConversationNeedsAgent(conversation({ status: 'pending' }));

    expect(helper.playAudioAlert).not.toHaveBeenCalled();
  });

  it('stays quiet when audio alerts are off', () => {
    configure('none');
    helper.onConversationNeedsAgent(conversation());

    expect(helper.playAudioAlert).not.toHaveBeenCalled();
  });

  it('rings an assignment only for the agent it was assigned to', () => {
    helper.onConversationNeedsAgent(
      conversation({ meta: { assignee: { id: 99 } } }),
      { assignedOnly: true }
    );
    expect(helper.playAudioAlert).not.toHaveBeenCalled();

    helper.onConversationNeedsAgent(conversation(), { assignedOnly: true });
    expect(helper.playAudioAlert).toHaveBeenCalledTimes(1);
  });

  it('follows the "assigned to me" setting for handoffs', () => {
    configure('mine');
    helper.onConversationNeedsAgent(conversation({ meta: {} }));
    expect(helper.playAudioAlert).not.toHaveBeenCalled();

    helper.onConversationNeedsAgent(conversation());
    expect(helper.playAudioAlert).toHaveBeenCalledTimes(1);
  });

  it('respects "only when the tab is hidden" and the open conversation', () => {
    WindowVisibilityHelper.isWindowVisible.mockReturnValue(true);
    helper.onConversationNeedsAgent(conversation());
    expect(helper.playAudioAlert).not.toHaveBeenCalled();

    configure('all', true);
    helper.store.isMessageFromCurrentConversation.mockReturnValue(true);
    helper.onConversationNeedsAgent(conversation());
    expect(helper.playAudioAlert).not.toHaveBeenCalled();

    helper.store.isMessageFromCurrentConversation.mockReturnValue(false);
    helper.onConversationNeedsAgent(conversation());
    expect(helper.playAudioAlert).toHaveBeenCalledTimes(1);
  });
});
