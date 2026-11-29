import { getPendingPreChatFields, usesDefaultLabel } from '../preChatHelper';

const field = (name, overrides = {}) => ({
  name,
  label: name,
  field_type: 'standard',
  enabled: true,
  required: true,
  ...overrides,
});

const fields = [
  field('fullName'),
  field('emailAddress'),
  field('phoneNumber', { required: false }),
  field('order_id', { field_type: 'conversation_attribute' }),
];

const names = list => list.map(item => item.name);

describe('#getPendingPreChatFields', () => {
  it('asks an anonymous visitor every enabled field', () => {
    expect(names(getPendingPreChatFields(fields, {}))).toEqual([
      'fullName',
      'emailAddress',
      'phoneNumber',
      'order_id',
    ]);
  });

  it('skips disabled fields', () => {
    const list = [field('fullName', { enabled: false }), field('order_id')];
    expect(names(getPendingPreChatFields(list, {}))).toEqual(['order_id']);
  });

  it('skips what the website already passed for a logged-in customer', () => {
    const currentUser = {
      identifier: 'customer-42',
      has_email: true,
      has_phone_number: true,
    };
    expect(names(getPendingPreChatFields(fields, currentUser))).toEqual([
      'order_id',
    ]);
  });

  it('keeps asking for the phone number when only the email is known', () => {
    expect(names(getPendingPreChatFields(fields, { has_email: true }))).toEqual(
      ['phoneNumber', 'order_id']
    );
  });

  it('returns nothing to ask when every enabled field is known', () => {
    const list = [field('fullName'), field('emailAddress')];
    expect(getPendingPreChatFields(list, { has_email: true })).toEqual([]);
  });
});

describe('#usesDefaultLabel', () => {
  it('detects the labels a new inbox starts with', () => {
    expect(usesDefaultLabel(field('emailAddress', { label: 'Email Id' }))).toBe(
      true
    );
    expect(usesDefaultLabel(field('fullName', { label: 'Full name' }))).toBe(
      true
    );
  });

  it('keeps labels the admin wrote and custom attribute labels', () => {
    expect(
      usesDefaultLabel(field('emailAddress', { label: 'Email kantor' }))
    ).toBe(false);
    expect(
      usesDefaultLabel(
        field('order_id', { field_type: 'conversation_attribute', label: '' })
      )
    ).toBe(false);
  });
});
