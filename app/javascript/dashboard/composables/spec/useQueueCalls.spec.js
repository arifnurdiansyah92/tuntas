import {
  formatQueueNumber,
  formatWait,
  isHandedOffByAI,
  isQueueCalling,
  waitingSeconds,
} from '../useQueueCalls';
import { needsTakeOver } from '../useTakeOver';

const ME = 7;
const waiting = (overrides = {}) => ({
  id: 31,
  status: 'open',
  waiting_since: 1_700_000_000,
  agent_last_seen_at: 0,
  first_reply_created_at: 0,
  meta: {},
  ...overrides,
});

describe('isQueueCalling', () => {
  it('calls for an open, unassigned chat nobody has opened since it started waiting', () => {
    expect(isQueueCalling(waiting(), ME)).toBe(true);
  });

  it('calls for a chat assigned to the current agent', () => {
    expect(
      isQueueCalling(waiting({ meta: { assignee: { id: ME } } }), ME)
    ).toBe(true);
  });

  it('stays quiet for a chat assigned to another agent', () => {
    expect(
      isQueueCalling(waiting({ meta: { assignee: { id: 99 } } }), ME)
    ).toBe(false);
  });

  it('still calls when an agent bot holds the chat', () => {
    expect(
      isQueueCalling(
        waiting({ meta: { assignee: { id: 99 }, assignee_type: 'AgentBot' } }),
        ME
      )
    ).toBe(true);
  });

  it('stays quiet once an agent opened it after the wait started', () => {
    expect(
      isQueueCalling(waiting({ agent_last_seen_at: 1_700_000_100 }), ME)
    ).toBe(false);
  });

  it('stays quiet once a human replied, while Tuntas AI handles it, or when nobody waits', () => {
    expect(isQueueCalling(waiting({ first_reply_created_at: 1 }), ME)).toBe(
      false
    );
    expect(isQueueCalling(waiting({ status: 'pending' }), ME)).toBe(false);
    expect(isQueueCalling(waiting({ waiting_since: 0 }), ME)).toBe(false);
    expect(isQueueCalling(null, ME)).toBe(false);
  });
});

describe('queue call formatting', () => {
  it('pads the conversation number to three digits', () => {
    expect(formatQueueNumber(7)).toBe('#007');
    expect(formatQueueNumber(31)).toBe('#031');
    expect(formatQueueNumber(1204)).toBe('#1204');
  });

  it('formats the wait as minutes and seconds, with hours when needed', () => {
    expect(formatWait(0)).toBe('00:00');
    expect(formatWait(134)).toBe('02:14');
    expect(formatWait(3909)).toBe('1:05:09');
  });

  it('counts the wait from waiting_since', () => {
    expect(waitingSeconds(waiting(), 1_700_000_134 * 1000)).toBe(134);
    expect(waitingSeconds(waiting(), 1_699_999_000 * 1000)).toBe(0);
  });

  it('recognises a Tuntas AI handoff from the last message', () => {
    expect(
      isHandedOffByAI({
        last_non_activity_message: { sender_type: 'Captain::Assistant' },
      })
    ).toBe(true);
    expect(
      isHandedOffByAI({ last_non_activity_message: { sender_type: 'Contact' } })
    ).toBe(false);
  });
});

describe('needsTakeOver', () => {
  it('offers take over for chats Tuntas AI handles and open chats that are not yours', () => {
    expect(needsTakeOver({ id: 1, status: 'pending' }, ME)).toBe(true);
    expect(needsTakeOver({ id: 1, status: 'open', meta: {} }, ME)).toBe(true);
    expect(
      needsTakeOver(
        { id: 1, status: 'open', meta: { assignee: { id: 99 } } },
        ME
      )
    ).toBe(true);
  });

  it('does not offer it for your own, resolved or missing chats', () => {
    expect(
      needsTakeOver(
        { id: 1, status: 'open', meta: { assignee: { id: ME } } },
        ME
      )
    ).toBe(false);
    expect(needsTakeOver({ id: 1, status: 'resolved' }, ME)).toBe(false);
    expect(needsTakeOver({}, ME)).toBe(false);
  });
});
