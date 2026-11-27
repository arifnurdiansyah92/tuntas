# == Schema Information
#
# Table name: captain_assistant_responses
#
#  id                :bigint           not null, primary key
#  answer            :text             not null
#  edited            :boolean          default(FALSE), not null
#  embedding         :vector(1536)
#  question          :string           not null
#  status            :integer          default("approved"), not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :bigint           not null
#  assistant_id      :bigint           not null
#  documentable_id   :bigint
#  documentable_type :string
#
class Captain::AssistantResponse < ApplicationRecord
  self.table_name = 'captain_assistant_responses'

  has_neighbors :embedding

  belongs_to :assistant, class_name: 'Captain::Assistant', inverse_of: :responses
  belongs_to :account
  belongs_to :documentable, polymorphic: true, optional: true

  enum :status, { pending: 0, approved: 1 }

  validates :question, presence: true
  validates :answer, presence: true
  validate :validate_assistant_account

  before_validation :ensure_account
  after_commit :update_embedding, on: %i[create update], if: :embedding_outdated?

  SEARCH_RESULT_LIMIT = 5

  def self.search(query)
    embedding = Captain::Llm::EmbeddingService.new.get_embedding(query)
    return [] if embedding.blank?

    approved.nearest_neighbors(:embedding, embedding, distance: 'cosine').limit(SEARCH_RESULT_LIMIT)
  end

  # Text the FAQ is embedded from (Captain::Llm::ConversationFaqService embeds suggestions the same way).
  def embedding_text
    "#{question}\n#{answer}"
  end

  private

  # FAQ search (and Captain's FAQ lookup) only finds responses with an embedding of their current text.
  def embedding_outdated?
    (saved_change_to_question? || saved_change_to_answer?) && !saved_change_to_embedding?
  end

  def update_embedding
    Captain::Llm::UpdateEmbeddingJob.perform_later(self)
  end

  def ensure_account
    self.account ||= assistant&.account
  end

  def validate_assistant_account
    return if assistant.blank? || account.blank?
    return if assistant.account_id == account_id

    errors.add(:assistant, 'is invalid')
  end
end
