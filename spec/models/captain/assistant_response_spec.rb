require 'rails_helper'

RSpec.describe Captain::AssistantResponse, type: :model do
  describe 'account validation' do
    it 'uses the assistant account when the account is not set' do
      assistant = create(:captain_assistant)
      assistant_response = build(:captain_assistant_response, assistant: assistant, account: nil)

      expect(assistant_response).to be_valid
      expect(assistant_response.account).to eq(assistant.account)
    end

    it 'rejects an assistant from another account' do
      account = create(:account)
      assistant_response = build(:captain_assistant_response, account: account)

      expect(assistant_response).not_to be_valid
      expect(assistant_response.errors[:assistant]).to include('is invalid')
    end
  end

  describe '.search' do
    let(:assistant) { create(:captain_assistant) }
    let(:embedding_service) { instance_double(Captain::Llm::EmbeddingService) }
    let!(:shipping) do
      create(:captain_assistant_response, assistant: assistant,
                                          question: 'Berapa ongkos kirim ke Bandung?',
                                          answer: 'Ongkir ke Bandung Rp12.000, gratis untuk belanja di atas Rp200.000.')
    end
    let!(:payment) do
      create(:captain_assistant_response, assistant: assistant,
                                          question: 'Metode pembayaran apa saja?', answer: 'Transfer bank, QRIS, dan COD.')
    end

    before do
      create(:captain_assistant_response, assistant: create(:captain_assistant), question: 'Ongkir ke Bandung?', answer: 'Lain akun')
      allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
    end

    it 'falls back to a keyword match when the endpoint has no embedding model' do
      allow(embedding_service).to receive(:get_embedding)
        .and_raise(RubyLLM::BadRequestError.new(nil, 'No credentials for provider: openai'))

      expect(assistant.responses.search('ongkir bandung').to_a).to eq([shipping])
    end

    it 'falls back when the embedding size does not fit the database column' do
      allow(embedding_service).to receive(:get_embedding).and_return(Array.new(768, 0.1))

      expect(assistant.responses.search('pembayaran pakai QRIS').to_a).to eq([payment])
    end

    it 'ranks the FAQ matching more of the words first' do
      allow(embedding_service).to receive(:get_embedding).and_raise(Faraday::ConnectionFailed, 'refused')

      expect(assistant.responses.search('bayar transfer bank atau ongkir').first).to eq(payment)
    end

    it 'finds nothing for a query without usable words' do
      allow(embedding_service).to receive(:get_embedding).and_raise(Faraday::ConnectionFailed, 'refused')

      expect(assistant.responses.search('?? !!').to_a).to be_empty
    end

    it 'leaves unapproved FAQs out' do
      payment.update!(status: :pending)
      allow(embedding_service).to receive(:get_embedding).and_raise(Faraday::ConnectionFailed, 'refused')

      expect(assistant.responses.search('pembayaran').to_a).to be_empty
    end
  end
end
