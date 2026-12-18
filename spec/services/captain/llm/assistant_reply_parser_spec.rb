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

  # Without JSON mode the model writes the JSON itself; none of these may reach the customer as raw JSON.
  context 'with JSON the model wrote loosely' do
    it 'reads line breaks left unescaped inside a string' do
      expect(parse("{\"response\": \"Halo kak,\nsilakan login ulang.\", \"reasoning\": \"FAQ\"}")['response'])
        .to eq("Halo kak,\nsilakan login ulang.")
      expect(parse("```\n{\"response\": \"Halo\nkak\", \"reasoning\": \"r\"}\n```")['response']).to eq("Halo\nkak")
    end

    it 'reads a trailing comma, also under another reply key' do
      expect(parse('{"reply": "Pakai Authenticator", "reasoning": "r",}')['response']).to eq('Pakai Authenticator')
    end

    it 'reads the JSON out of prose around it' do
      expect(parse('Baik kak. {"response": "Halo", "reasoning": "r"} semoga membantu')['response']).to eq('Halo')
      expect(parse("Berikut jawabannya:\n```json\n{\"response\": \"Halo\"}\n```")['response']).to eq('Halo')
    end

    it 'reads single quotes, curly quotes and unquoted keys' do
      expect(parse("{'response': 'Halo kak', 'reasoning': 'r'}")['response']).to eq('Halo kak')
      expect(parse('{“response”: “Halo kak”, “reasoning”: “r”}')['response']).to eq('Halo kak')
      expect(parse('{response: "Halo kak", reasoning: "r"}')['response']).to eq('Halo kak')
    end

    it 'reads a capitalised key and joins a list of lines' do
      expect(parse('{"Response": "Halo", "Reasoning": "r"}')['response']).to eq('Halo')
      expect(parse('{"response": ["Halo kak", "Coba login ulang"], "reasoning": "r"}')['response']).to eq("Halo kak\nCoba login ulang")
    end

    it 'sends nothing when the JSON has no readable reply' do
      ['{"response": "Halo kak, ini', '{"response": {"text": "Halo"}, "reasoning": "r"}', '{"response": null, "reasoning": "r"}',
       "{\"reasoning\": \"cek FAQ\",\n\"response\": ", "{\"reasoning\": \"the answer: 'pakai QR'\", \"response\": \"Halo"].each do |content|
        expect(parse(content)['response']).to be_nil, content
      end
    end
  end

  it 'uses a plain-text reply as is' do
    expect(parse('Bisa, Steam Deck aman.')['response']).to eq('Bisa, Steam Deck aman.')
  end

  it 'passes a Hash reply through' do
    expect(parse({ 'response' => 'Halo' })['response']).to eq('Halo')
  end
end
