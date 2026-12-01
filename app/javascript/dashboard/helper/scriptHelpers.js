import {
  ANALYTICS_IDENTITY,
  TUNTAS_RESET,
  TUNTAS_SET_USER,
} from '../constants/appEvents';
import AnalyticsHelper from './AnalyticsHelper';
import DashboardAudioNotificationHelper from './AudioAlerts/DashboardAudioNotificationHelper';
import { emitter } from 'shared/helpers/mitt';

export const initializeAnalyticsEvents = () => {
  AnalyticsHelper.init();
  emitter.on(ANALYTICS_IDENTITY, ({ user }) => {
    AnalyticsHelper.identify(user);
  });
};

// Audio alerts for a user who never changed them: ring for every conversation, even while the dashboard
// tab is in front, so a customer handed over by Tuntas AI is never missed. A choice the user made wins.
export const DEFAULT_AUDIO_ALERT_TYPE = 'all';
export const DEFAULT_ALWAYS_PLAY_AUDIO_ALERT = true;

export const initializeAudioAlerts = user => {
  const { ui_settings: uiSettings } = user || {};
  const {
    always_play_audio_alert: alwaysPlayAudioAlert,
    enable_audio_alerts: audioAlertType,
    alert_if_unread_assigned_conversation_exist: alertIfUnreadConversationExist,
    notification_tone: audioAlertTone,
    // UI Settings can be undefined initially as we don't send the
    // entire payload for the user during the signup process.
  } = uiSettings || {};

  DashboardAudioNotificationHelper.set({
    currentUser: user,
    audioAlertType: audioAlertType || DEFAULT_AUDIO_ALERT_TYPE,
    audioAlertTone: audioAlertTone || 'ding',
    alwaysPlayAudioAlert:
      alwaysPlayAudioAlert ?? DEFAULT_ALWAYS_PLAY_AUDIO_ALERT,
    alertIfUnreadConversationExist: alertIfUnreadConversationExist || false,
  });
};

export const initializeTuntasEvents = () => {
  emitter.on(TUNTAS_RESET, () => {
    if (window.$tuntas) {
      window.$tuntas.reset();
    }
  });
  emitter.on(TUNTAS_SET_USER, ({ user }) => {
    if (window.$tuntas) {
      window.$tuntas.setUser(user.email, {
        avatar_url: user.avatar_url,
        email: user.email,
        identifier_hash: user.hmac_identifier,
        name: user.name,
      });
      window.$tuntas.setCustomAttributes({
        signedUpAt: user.created_at,
        cloudCustomer: 'true',
        account_id: user.account_id,
      });
    }

    initializeAudioAlerts(user);
  });
};
