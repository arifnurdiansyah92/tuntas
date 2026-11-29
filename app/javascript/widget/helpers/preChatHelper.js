// Enabled pre-chat fields the visitor still has to answer. Details the contact already has, whether the website
// passed them (tuntasSettings.user / $tuntas.setUser) or an earlier form collected them, are not asked again.
// A contact that is identified, or has an email or phone number, keeps its name: the server ignores a new one.
export const getPendingPreChatFields = (
  preChatFields = [],
  currentUser = {}
) => {
  const hasEmail = !!currentUser.has_email;
  const hasPhoneNumber = !!currentUser.has_phone_number;
  const keepsName = !!(currentUser.identifier || hasEmail || hasPhoneNumber);

  return preChatFields.filter(field => {
    if (!field.enabled) return false;
    if (field.name === 'emailAddress') return !hasEmail;
    if (field.name === 'phoneNumber') return !hasPhoneNumber;
    if (field.name === 'fullName') return !keepsName;
    return true;
  });
};

// Labels the server stores for the standard fields of a new inbox. When an inbox still uses them, the widget shows
// its own translation instead, so an Indonesian widget does not ask for an "Email Id".
const DEFAULT_STANDARD_LABELS = {
  emailAddress: 'Email Id',
  fullName: 'Full name',
  phoneNumber: 'Phone number',
};

export const STANDARD_FIELD_I18N_KEYS = {
  emailAddress: 'EMAIL_ADDRESS',
  fullName: 'FULL_NAME',
  phoneNumber: 'PHONE_NUMBER',
};

export const usesDefaultLabel = ({ name, label, field_type: fieldType }) =>
  fieldType === 'standard' &&
  (!label || DEFAULT_STANDARD_LABELS[name] === label);
