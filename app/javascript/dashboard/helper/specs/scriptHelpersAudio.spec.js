import { describe, it, expect, vi, beforeEach } from 'vitest';
import { initializeAudioAlerts } from '../scriptHelpers';
import DashboardAudioNotificationHelper from '../AudioAlerts/DashboardAudioNotificationHelper';

vi.mock('../AudioAlerts/DashboardAudioNotificationHelper', () => ({
  default: { set: vi.fn() },
}));
vi.mock('../AnalyticsHelper', () => ({ default: {} }));

describe('initializeAudioAlerts', () => {
  beforeEach(() => vi.clearAllMocks());

  it('rings for every conversation, even with the tab in front, by default', () => {
    initializeAudioAlerts({ id: 1, ui_settings: {} });

    expect(DashboardAudioNotificationHelper.set).toHaveBeenCalledWith(
      expect.objectContaining({
        audioAlertType: 'all',
        alwaysPlayAudioAlert: true,
        audioAlertTone: 'ding',
      })
    );
  });

  it('keeps the choices the user made', () => {
    initializeAudioAlerts({
      id: 1,
      ui_settings: {
        enable_audio_alerts: 'none',
        always_play_audio_alert: false,
      },
    });

    expect(DashboardAudioNotificationHelper.set).toHaveBeenCalledWith(
      expect.objectContaining({
        audioAlertType: 'none',
        alwaysPlayAudioAlert: false,
      })
    );
  });
});
