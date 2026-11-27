require 'rails_helper'

RSpec.describe Captain::Llm::UpdateEmbeddingJob do
  let(:assistant) { create(:captain_assistant) }
  let(:embedding) { Array.new(1536, 0.1) }
  let(:embedding_service) { instance_double(Captain::Llm::EmbeddingService, get_embedding: embedding) }

  before { allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service) }

  it 'stores the embedding of the FAQ text' do
    response = create(:captain_assistant_response, assistant: assistant, question: 'When will it ship?', answer: 'In 2 days',
                                                   embedding: nil)

    described_class.perform_now(response)

    expect(embedding_service).to have_received(:get_embedding).with("When will it ship?\nIn 2 days")
    expect(response.reload.embedding).to be_present
  end

  describe 'FAQ callbacks' do
    it 'embeds a new FAQ' do
      expect do
        create(:captain_assistant_response, assistant: assistant, embedding: nil)
      end.to have_enqueued_job(described_class)
    end

    it 're-embeds an FAQ whose answer changes' do
      response = create(:captain_assistant_response, assistant: assistant)

      expect { response.update!(answer: 'A better answer') }.to have_enqueued_job(described_class).with(response)
    end

    it 'skips FAQs created with their embedding' do
      expect do
        create(:captain_assistant_response, assistant: assistant)
      end.not_to have_enqueued_job(described_class)
    end
  end
end
