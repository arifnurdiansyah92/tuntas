import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';

// Taking over a chat: an agent makes it theirs in one step. A chat Tuntas AI is handling (pending) is opened first,
// which stops the AI from replying; then the chat is assigned to the agent.
export const needsTakeOver = (conversation, currentUserId) => {
  if (!conversation?.id) return false;
  if (conversation.status === 'pending') return true;
  if (conversation.status !== 'open') return false;
  const assignee = conversation.meta?.assignee;
  if (!assignee) return true;
  return (
    conversation.meta?.assignee_type === 'AgentBot' ||
    assignee.id !== currentUserId
  );
};

export function useTakeOver() {
  const store = useStore();
  const { t } = useI18n();
  const currentUser = useMapGetter('getCurrentUser');

  const takeOver = async conversation => {
    if (!conversation?.id) return;
    try {
      if (conversation.status === 'pending') {
        await store.dispatch('toggleStatus', {
          conversationId: conversation.id,
          status: 'open',
        });
      }
      const { avatar_url: thumbnail, ...user } = currentUser.value || {};
      const agent = { ...user, thumbnail };
      store.dispatch('setCurrentChatAssignee', {
        conversationId: conversation.id,
        assignee: agent,
        assigneeType: 'User',
      });
      await store.dispatch('assignAgent', {
        conversationId: conversation.id,
        agentId: agent.id,
      });
      useAlert(t('CONVERSATION.TAKE_OVER.SUCCESS'));
    } catch (error) {
      useAlert(t('CONVERSATION.TAKE_OVER.ERROR'));
    }
  };

  return {
    takeOver,
    needsTakeOver: conversation =>
      needsTakeOver(conversation, currentUser.value?.id),
  };
}
