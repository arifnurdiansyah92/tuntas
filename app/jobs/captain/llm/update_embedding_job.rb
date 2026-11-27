# Embeds an FAQ's current text so FAQ search can find it.
class Captain::Llm::UpdateEmbeddingJob < ApplicationJob
  queue_as :low

  def perform(response)
    embedding = Captain::Llm::EmbeddingService.new(account_id: response.account_id).get_embedding(response.embedding_text)
    response.update_column(:embedding, embedding) if embedding.present? # rubocop:disable Rails/SkipsModelValidations
  end
end
