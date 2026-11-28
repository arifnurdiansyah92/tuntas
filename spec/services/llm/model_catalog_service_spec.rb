require 'rails_helper'

RSpec.describe Llm::ModelCatalogService do
  subject(:result) { described_class.new(api_key: api_key, endpoint: endpoint).perform }

  let(:api_key) { 'sk-test' }
  let(:endpoint) { 'https://llm.example.id/' }
  let(:models_url) { 'https://llm.example.id/v1/models' }
  let(:json) { { 'Content-Type' => 'application/json' } }

  it 'lists the models sorted and de-duplicated, sending the API key as a bearer token' do
    stub_request(:get, models_url)
      .with(headers: { 'Authorization' => 'Bearer sk-test' })
      .to_return(status: 200, headers: json,
                 body: { data: [{ id: 'gpt-4.1' }, { id: 'text-embedding-3-small' }, { id: 'gpt-4.1' }] }.to_json)

    expect(result).to eq(ok: true, api_base: 'https://llm.example.id/v1', models: %w[gpt-4.1 text-embedding-3-small])
  end

  it 'checks OpenAI when no endpoint is given' do
    stub_request(:get, 'https://api.openai.com/v1/models').to_return(status: 200, headers: json, body: { data: [] }.to_json)

    expect(described_class.new(api_key: api_key, endpoint: '').perform).to include(ok: true, api_base: 'https://api.openai.com/v1')
  end

  it 'does not add /v1 twice' do
    stub_request(:get, models_url).to_return(status: 200, headers: json, body: { data: [{ id: 'llama3.1' }] }.to_json)

    expect(described_class.new(api_key: api_key, endpoint: 'https://llm.example.id/v1').perform[:models]).to eq(['llama3.1'])
  end

  it 'accepts the bare model array some servers return' do
    stub_request(:get, models_url).to_return(status: 200, headers: json, body: [{ id: 'mistral-small' }].to_json)

    expect(result[:models]).to eq(['mistral-small'])
  end

  context 'without an API key' do
    let(:api_key) { ' ' }

    it 'sends no Authorization header' do
      stub_request(:get, models_url)
        .with { |request| !request.headers.key?('Authorization') }
        .to_return(status: 200, headers: json, body: { data: [{ id: 'llama3.1' }] }.to_json)

      expect(result[:ok]).to be(true)
    end
  end

  it 'explains a rejected API key with the provider message' do
    stub_request(:get, models_url)
      .to_return(status: 401, headers: json, body: { error: { message: 'Incorrect API key provided.' } }.to_json)

    expect(result).to include(ok: false, error: 'The endpoint rejected the API key (HTTP 401): Incorrect API key provided.')
  end

  it 'points at the URL when the endpoint has no model list' do
    stub_request(:get, models_url).to_return(status: 404, body: 'Not Found')

    expect(result[:error]).to start_with('No model list at https://llm.example.id/v1/models (HTTP 404).')
  end

  it 'reports other HTTP errors' do
    stub_request(:get, models_url).to_return(status: 503, headers: json, body: { message: 'overloaded' }.to_json)

    expect(result[:error]).to eq('https://llm.example.id/v1/models answered HTTP 503: overloaded')
  end

  it 'rejects an answer that is not a model list' do
    stub_request(:get, models_url).to_return(status: 200, body: '<html>Welcome</html>')

    expect(result[:error]).to eq('https://llm.example.id/v1/models answered, but not with an OpenAI-compatible model list.')
  end

  it 'reports a timeout' do
    stub_request(:get, models_url).to_timeout

    expect(result[:error]).to eq('No answer from https://llm.example.id/v1 within 10 seconds.')
  end

  it 'reports a refused connection' do
    stub_request(:get, models_url).to_raise(Errno::ECONNREFUSED)

    expect(result[:error]).to start_with('Could not connect to https://llm.example.id/v1: ')
  end

  it 'refuses endpoints that are not http(s) URLs without calling them' do
    expect(described_class.new(api_key: api_key, endpoint: 'ftp://llm.example.id').perform)
      .to include(ok: false, error: 'The endpoint must be an http:// or https:// URL (got ftp://llm.example.id/v1).')
    expect(described_class.new(api_key: api_key, endpoint: 'not a url').perform[:ok]).to be(false)
  end
end
