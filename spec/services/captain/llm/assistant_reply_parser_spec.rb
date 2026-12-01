require 'rails_helper'

RSpec.describe Captain::Llm::AssistantReplyParser do
  def parse(content)
    described_class.parse(content)
  end

  it 'reads the JSON the prompt asks for' do
    expect(parse('{"response": "Halo!", "reasoning": "greeting"}')).to include('response' => 'Halo!')
  end

  it 'reads JSON wrapped in a code fence' do
    expect(parse("```json\n{\"response\": \"Halo!\"}\n```")['response']).to eq('Halo!')
  end

  it 'falls back to another reply key, never the reasoning' do
    expect(parse('{"reply": "Pakai Authenticator", "reasoning": "x"}')['response']).to eq('Pakai Authenticator')
    expect(parse('{"reasoning": "only reasoning"}')['response']).to be_nil
  end

  it 'drops native tool-call markup a model appends after the JSON' do
    content = '{"response": "Pilih opsi Authenticator {bukan email}.", "reasoning": "FAQ FC 27"}' \
              "</｜｜DSML｜｜ parameter>\n</｜｜DSML｜｜ invoke>\n</｜｜DSML｜｜ calls>"

    expect(parse(content)['response']).to eq('Pilih opsi Authenticator {bukan email}.')
  end

  it 'ignores text after the JSON object, including braces and escaped quotes inside strings' do
    content = '{"response": "Klik \"Buat Kode\" {lalu} salin", "reasoning": "r"} (tool call gagal)'

    expect(parse(content)['response']).to eq('Klik "Buat Kode" {lalu} salin')
  end

  it 'keeps only the response of a cut-off reply' do
    content = '{"response": "Kode 5 huruf itu kode Authenticator.\nLangsung pakai ya.", "reasoning": "kode email itu 6 dig'

    expect(parse(content)['response']).to eq("Kode 5 huruf itu kode Authenticator.\nLangsung pakai ya.")
  end

  it 'uses a plain-text reply as is' do
    expect(parse('Bisa, Steam Deck aman.')['response']).to eq('Bisa, Steam Deck aman.')
  end

  it 'passes a Hash reply through' do
    expect(parse({ 'response' => 'Halo' })['response']).to eq('Halo')
  end
end
