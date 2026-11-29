# == Schema Information
#
# Table name: contact_inboxes
#
#  id              :bigint           not null, primary key
#  hmac_verified   :boolean          default(FALSE)
#  identity_source :string
#  pubsub_token    :string
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  contact_id      :bigint
#  inbox_id        :bigint
#  source_id       :text             not null
#
# Indexes
#
#  index_contact_inboxes_on_contact_id              (contact_id)
#  index_contact_inboxes_on_inbox_id                (inbox_id)
#  index_contact_inboxes_on_inbox_id_and_source_id  (inbox_id,source_id) UNIQUE
#  index_contact_inboxes_on_pubsub_token            (pubsub_token) UNIQUE
#  index_contact_inboxes_on_source_id               (source_id)
#

class ContactInbox < ApplicationRecord
  include Pubsubable
  include RegexHelper

  # How the website widget learned who the visitor in this session is, weakest first:
  # pre_chat_form      - the visitor typed their details in the pre-chat form
  # website_unverified - the website passed its logged-in customer (setUser / tuntasSettings.user) without identifier_hash
  # website_verified   - the same, with a valid identifier_hash (also sets hmac_verified)
  # Agents see it as meta.identity_source on the conversation.
  IDENTITY_SOURCES = %w[pre_chat_form website_unverified website_verified].freeze

  validates :inbox_id, presence: true
  validates :contact_id, presence: true
  validates :source_id, presence: true
  validates :identity_source, inclusion: { in: IDENTITY_SOURCES }, allow_nil: true
  validate :valid_source_id_format?

  belongs_to :contact
  belongs_to :inbox

  has_many :conversations, dependent: :destroy_async

  # contact_inboxes that are not associated with any conversation
  scope :stale_without_conversations, lambda { |time_period|
    left_joins(:conversations)
      .where('contact_inboxes.created_at < ?', time_period)
      .where(conversations: { contact_id: nil })
  }

  def webhook_data
    {
      id: id,
      contact: contact.try(:webhook_data),
      inbox: inbox.webhook_data,
      account: inbox.account.webhook_data,
      current_conversation: current_conversation.try(:webhook_data),
      source_id: source_id
    }
  end

  def current_conversation
    conversations.last
  end

  # A session only moves to a stronger source: a pre-chat form filled after a website login keeps the login.
  def record_identity_source!(source)
    return if identity_source.present? && IDENTITY_SOURCES.index(identity_source) >= IDENTITY_SOURCES.index(source)

    update!(identity_source: source)
  end

  private

  def validate_twilio_source_id
    # https://www.twilio.com/docs/glossary/what-e164#regex-matching-for-e164
    if inbox.channel.medium == 'sms' && !TWILIO_CHANNEL_SMS_REGEX.match?(source_id)
      errors.add(:source_id, "invalid source id for twilio sms inbox. valid Regex #{TWILIO_CHANNEL_SMS_REGEX}")
    elsif inbox.channel.medium == 'whatsapp' && !TWILIO_CHANNEL_WHATSAPP_REGEX.match?(source_id)
      errors.add(:source_id, "invalid source id for twilio whatsapp inbox. valid Regex #{TWILIO_CHANNEL_WHATSAPP_REGEX}")
    end
  end

  def validate_whatsapp_source_id
    return if WHATSAPP_CHANNEL_REGEX.match?(source_id)

    errors.add(:source_id, "invalid source id for whatsapp inbox. valid Regex #{WHATSAPP_CHANNEL_REGEX}")
  end

  def valid_source_id_format?
    validate_twilio_source_id if inbox.channel_type == 'Channel::TwilioSms'
    validate_whatsapp_source_id if inbox.channel_type == 'Channel::Whatsapp'
  end
end
