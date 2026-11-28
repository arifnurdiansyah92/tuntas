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
  EMBEDDING_DIMENSIONS = 1536
  KEYWORD_SEARCH_TERMS = 10
  # What embedding the query can raise when the endpoint has no (working) embedding model.
  EMBEDDING_ERRORS = [RubyLLM::Error, RubyLLM::ModelNotFoundError, RubyLLM::ConfigurationError, Faraday::Error].freeze

  # Approved FAQs closest to the query by embedding. When the query cannot be embedded (an endpoint without an
  # embedding model, or one with another vector size), falls back to a keyword match, so the assistant still
  # finds the FAQs that use the customer's words instead of failing its reply.
  def self.search(query, limit: SEARCH_RESULT_LIMIT)
    embedding = Captain::Llm::EmbeddingService.new.get_embedding(query)
    return keyword_search(query, limit: limit) unless embedding.is_a?(Array) && embedding.size == EMBEDDING_DIMENSIONS

    approved.nearest_neighbors(:embedding, embedding, distance: 'cosine').limit(limit)
  rescue *EMBEDDING_ERRORS => e
    Rails.logger.warn("[Captain] FAQ search falls back to keywords (#{e.class}: #{e.message.to_s.truncate(120)})")
    keyword_search(query, limit: limit)
  end

  # Full-text match on question and answer (prefix match per word, language-neutral), best matches first.
  def self.keyword_search(query, limit: SEARCH_RESULT_LIMIT)
    terms = query.to_s.downcase.scan(/[\p{L}\p{N}]{3,}/).uniq.first(KEYWORD_SEARCH_TERMS)
    return none if terms.empty?

    tsquery = terms.map { |term| "#{term}:*" }.join(' | ')
    document = "to_tsvector('simple', question || ' ' || answer)"
    approved.where("#{document} @@ to_tsquery('simple', ?)", tsquery)
            .order(Arel.sql(sanitize_sql_array(["ts_rank(#{document}, to_tsquery('simple', ?)) DESC", tsquery])))
            .limit(limit)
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
