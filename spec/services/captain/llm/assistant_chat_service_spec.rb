require 'rails_helper'

RSpec.describe Captain::Llm::AssistantChatService do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:conversation) { create(:conversation, account: account) }

  let(:mock_chat) { instance_double(RubyLLM::Chat) }
  let(:mock_response) do
    instance_double(
      RubyLLM::Message,
      content: '{"response": "I can see the image shows a pricing table", "reasoning": "Analyzed the image"}'
    )
  end

  before do
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'test-key')

    allow(RubyLLM).to receive(:chat).and_return(mock_chat)
    allow(mock_chat).to receive(:with_temperature).and_return(mock_chat)
    allow(mock_chat).to receive(:with_params).and_return(mock_chat)
    allow(mock_chat).to receive(:with_tool).and_return(mock_chat)
    allow(mock_chat).to receive(:with_instructions).and_return(mock_chat)
    allow(mock_chat).to receive(:add_message).and_return(mock_chat)
    allow(mock_chat).to receive(:on_end_message).and_return(mock_chat)
    allow(mock_chat).to receive(:on_tool_call).and_return(mock_chat)
    allow(mock_chat).to receive(:on_tool_result).and_return(mock_chat)
    allow(mock_chat).to receive(:messages).and_return([])
    allow(Captain::AssistantResponse).to receive(:search).and_return([])
  end

  describe 'instrumentation metadata' do
    it 'uses the assistant feature model' do
      account.update!(captain_models: { 'assistant' => 'gpt-5.2' })

      expect(RubyLLM).to receive(:chat).with(model: 'gpt-5.2').and_return(mock_chat)
      allow(mock_chat).to receive(:ask).and_return(mock_response)

      service = described_class.new(assistant: assistant, conversation: conversation)
      service.generate_response(message_history: [{ role: 'user', content: 'Hello' }])
    end

    it 'uses default temperature when assistant config does not include temperature' do
      expect(mock_chat).to receive(:with_temperature).with(0.5).and_return(mock_chat)
      allow(mock_chat).to receive(:ask).and_return(mock_response)

      service = described_class.new(assistant: assistant, conversation: conversation)
      service.generate_response(message_history: [{ role: 'user', content: 'Hello' }])
    end

    it 'preserves explicit assistant config temperature' do
      assistant.update!(config: assistant.config.merge('temperature' => 1.0))

      expect(mock_chat).to receive(:with_temperature).with(1.0).and_return(mock_chat)
      allow(mock_chat).to receive(:ask).and_return(mock_response)

      service = described_class.new(assistant: assistant, conversation: conversation)
      service.generate_response(message_history: [{ role: 'user', content: 'Hello' }])
    end

    it 'passes channel_type to the agent session instrumentation' do
      service = described_class.new(assistant: assistant, conversation: conversation)

      expect(service).to receive(:instrument_agent_session).with(
        hash_including(metadata: hash_including(channel_type: conversation.inbox.channel_type))
      ).and_yield

      allow(mock_chat).to receive(:ask).and_return(mock_response)
      service.generate_response(message_history: [{ role: 'user', content: 'Hello' }])
    end

    it 'marks final response generations for observation-level evaluators' do
      service = described_class.new(assistant: assistant, conversation: conversation)
      message = instance_double(RubyLLM::Message, content: 'Final answer', input_tokens: 10, output_tokens: 20, tool_calls: {})

      attributes = service.send(:generation_attributes, mock_chat, message)

      expect(attributes['langfuse.observation.metadata.generation_stage']).to eq('final_response')
    end

    it 'marks tool call generations separately from final responses' do
      service = described_class.new(assistant: assistant, conversation: conversation)
      message = instance_double(
        RubyLLM::Message,
        content: '',
        input_tokens: 10,
        output_tokens: 20,
        tool_calls: { 'call_1' => instance_double(RubyLLM::ToolCall) }
      )

      attributes = service.send(:generation_attributes, mock_chat, message)

      expect(attributes['langfuse.observation.metadata.generation_stage']).to eq('tool_call')
    end
  end

  describe 'tools' do
    let(:conversation) { create(:conversation, account: account, status: :pending) }
    let(:wrapped_tools) { [] }

    before do
      allow(mock_chat).to receive(:with_tool) do |tool|
        wrapped_tools << tool
        mock_chat
      end
      allow(mock_chat).to receive(:ask).and_return(mock_response)
    end

    # A plain RubyLLM chat calls a tool with its arguments only; the Agents tools also need the tool context.
    it 'gives the assistant tools the conversation as their tool context' do
      service = described_class.new(assistant: assistant, conversation: conversation)
      service.generate_response(message_history: [{ role: 'user', content: 'Saya mau bicara dengan CS' }])

      expect(wrapped_tools).to all(be_a(Agents::ToolWrapper))
      handoff = wrapped_tools.find { |tool| tool.name.include?('handoff') }
      expect(handoff.call({ 'reason_category' => 'customer_request' })).to include('Conversation handed off')
      expect(conversation.reload.status).to eq('open')
      expect(service.handed_off?).to be(true)
    end

    # Custom tools read the verification flag from this state (X-Tuntas-Contact-Inbox-Verified / -Identifier).
    it 'gives tools the contact inbox verification, as the V2 runner does' do
      conversation.contact_inbox.update!(hmac_verified: true)
      service = described_class.new(assistant: assistant, conversation: conversation)
      service.generate_response(message_history: [{ role: 'user', content: 'Halo' }])

      expect(service.send(:tool_state)[:contact_inbox]).to eq(id: conversation.contact_inbox.id, hmac_verified: true)
    end

    it 'reports no handoff when the reply did not use the handoff tool' do
      service = described_class.new(assistant: assistant, conversation: conversation)
      service.generate_response(message_history: [{ role: 'user', content: 'Halo' }])

      expect(service.handed_off?).to be(false)
    end
  end

  describe 'response parsing' do
    before { allow(mock_chat).to receive(:ask).and_return(mock_response) }

    # JSON mode keeps DeepSeek from calling the tools: it answers "aku cek dulu" instead.
    it 'generates without JSON mode, so the model can call tools' do
      reply_for('{"response": "Halo"}')

      expect(mock_chat).not_to have_received(:with_params)
    end

    def reply_for(content)
      allow(mock_response).to receive(:content).and_return(content)
      described_class.new(assistant: assistant, conversation: conversation)
                     .generate_response(message_history: [{ role: 'user', content: 'Halo' }])
    end

    it 'accepts a reply under another key than "response"' do
      expect(reply_for('{"reply": "Untuk pemula, coba Kintamani."}')['response']).to eq('Untuk pemula, coba Kintamani.')
    end

    it 'reads JSON wrapped in a code fence' do
      expect(reply_for("```json\n{\"response\": \"Bisa, pakai QRIS.\"}\n```")['response']).to eq('Bisa, pakai QRIS.')
    end

    it 'never shows the reasoning as the reply' do
      expect(reply_for('{"reasoning": "the FAQ says so"}')['response']).to be_nil
    end
  end

  describe 'image analysis' do
    context 'when user sends a message with an image attachment' do
      let(:message_history) do
        [
          {
            role: 'user',
            content: [
              { type: 'text', text: 'What do you see in this image?' },
              { type: 'image_url', image_url: { url: 'https://example.com/screenshot.png' } }
            ]
          }
        ]
      end

      it 'sends the image to the LLM for analysis' do
        expect(mock_chat).to receive(:ask).with(
          'What do you see in this image?',
          with: ['https://example.com/screenshot.png']
        ).and_return(mock_response)

        service = described_class.new(assistant: assistant, conversation: conversation)
        service.generate_response(message_history: message_history)
      end
    end

    context 'when user sends only an image without text' do
      let(:message_history) do
        [
          {
            role: 'user',
            content: [
              { type: 'image_url', image_url: { url: 'https://example.com/photo.jpg' } }
            ]
          }
        ]
      end

      it 'sends the image to the LLM with nil text' do
        expect(mock_chat).to receive(:ask).with(
          nil,
          with: ['https://example.com/photo.jpg']
        ).and_return(mock_response)

        service = described_class.new(assistant: assistant, conversation: conversation)
        service.generate_response(message_history: message_history)
      end
    end

    context 'when user sends a plain text message' do
      let(:message_history) do
        [
          { role: 'user', content: 'Hello, how can you help me?' }
        ]
      end

      it 'sends the text without attachments' do
        expect(mock_chat).to receive(:ask).with('Hello, how can you help me?').and_return(mock_response)

        service = described_class.new(assistant: assistant, conversation: conversation)
        service.generate_response(message_history: message_history)
      end
    end
  end

  describe 'conversation history with images' do
    context 'when previous messages contain images' do
      let(:message_history) do
        [
          {
            role: 'user',
            content: [
              { type: 'text', text: 'Here is my error screenshot' },
              { type: 'image_url', image_url: { url: 'https://example.com/error.png' } }
            ]
          },
          { role: 'assistant', content: 'I see the error. Try restarting.' },
          { role: 'user', content: 'It still does not work' }
        ]
      end

      it 'includes images from conversation history in context' do
        # First historical message should include the image via RubyLLM::Content
        expect(mock_chat).to receive(:add_message) do |args|
          expect(args[:role]).to eq(:user)
          expect(args[:content]).to be_a(RubyLLM::Content)
          expect(args[:content].text).to eq('Here is my error screenshot')
          expect(args[:content].attachments.first.source.to_s).to eq('https://example.com/error.png')
        end.ordered

        # Second historical message is plain text
        expect(mock_chat).to receive(:add_message).with(
          role: :assistant,
          content: 'I see the error. Try restarting.'
        ).ordered

        # Current message asked via chat.ask
        expect(mock_chat).to receive(:ask).with('It still does not work').and_return(mock_response)

        service = described_class.new(assistant: assistant, conversation: conversation)
        service.generate_response(message_history: message_history)
      end
    end
  end

  describe 'contact attributes in system prompt' do
    let(:contact) { create(:contact, account: account, name: 'Diep Bui', email: 'diep@example.com', custom_attributes: { 'plan' => 'pro' }) }
    let(:conversation) { create(:conversation, account: account, contact: contact) }

    context 'when feature_contact_attributes is enabled' do
      before { assistant.update!(config: assistant.config.merge('feature_contact_attributes' => true)) }

      it 'includes contact information in the system prompt' do
        allow(mock_chat).to receive(:ask).and_return(mock_response)

        expect(mock_chat).to receive(:with_instructions).with(a_string_including('[Contact Information]')) do |_instructions|
          mock_chat
        end

        service = described_class.new(assistant: assistant, conversation: conversation)
        service.generate_response(message_history: [{ role: 'user', content: 'Hello' }])
      end

      it 'includes custom attributes in the system prompt' do
        allow(mock_chat).to receive(:ask).and_return(mock_response)

        expect(mock_chat).to receive(:with_instructions).with(a_string_including('plan: pro')) do |_instructions|
          mock_chat
        end

        service = described_class.new(assistant: assistant, conversation: conversation)
        service.generate_response(message_history: [{ role: 'user', content: 'Hello' }])
      end
    end

    context 'when feature_contact_attributes is disabled' do
      it 'does not include contact information in the system prompt' do
        allow(mock_chat).to receive(:ask).and_return(mock_response)

        expect(mock_chat).to receive(:with_instructions).with(satisfy { |s| s.exclude?('[Contact Information]') }) do |_instructions|
          mock_chat
        end

        service = described_class.new(assistant: assistant, conversation: conversation)
        service.generate_response(message_history: [{ role: 'user', content: 'Hello' }])
      end
    end
  end

  describe 'empty replies' do
    let(:empty) { instance_double(RubyLLM::Message, content: '{"reasoning": "nothing"}') }
    let(:answer) { instance_double(RubyLLM::Message, content: '{"response": "Pakai Authenticator ya."}') }

    it 'asks once more before giving up' do
      allow(mock_chat).to receive(:ask).and_return(empty, answer)

      result = described_class.new(assistant: assistant, conversation: conversation)
                              .generate_response(message_history: [{ role: 'user', content: 'Kode invalid' }])

      expect(result['response']).to eq('Pakai Authenticator ya.')
      expect(mock_chat).to have_received(:ask).twice
    end

    it 'uses a plain-text retry reply as the answer' do
      allow(mock_chat).to receive(:ask).and_return(empty, instance_double(RubyLLM::Message, content: 'Bisa, Steam Deck aman.'))

      result = described_class.new(assistant: assistant, conversation: conversation)
                              .generate_response(message_history: [{ role: 'user', content: 'Steam Deck?' }])

      expect(result['response']).to eq('Bisa, Steam Deck aman.')
    end

    it 'returns the empty reply when the second try is empty too' do
      allow(mock_chat).to receive(:ask).and_return(empty)

      result = described_class.new(assistant: assistant, conversation: conversation)
                              .generate_response(message_history: [{ role: 'user', content: 'Kode invalid' }])

      expect(result['response']).to be_blank
      expect(mock_chat).to have_received(:ask).twice
    end
  end

  describe 'knowledge and rules in system prompt' do
    let(:faq) do
      create(:captain_assistant_response, assistant: assistant, account: account,
                                          question: 'Can Premium play every game?', answer: 'Yes, every game in the catalog.')
    end

    def prompt_for(history)
      prompt = nil
      allow(mock_chat).to receive(:ask).and_return(mock_response)
      allow(mock_chat).to receive(:with_instructions) { |instructions| (prompt = instructions) && mock_chat }
      described_class.new(assistant: assistant, conversation: conversation).generate_response(message_history: history)
      prompt
    end

    it 'puts the FAQs matching the latest customer messages in the prompt' do
      allow(Captain::AssistantResponse).to receive(:search).and_return([faq])

      prompt = prompt_for([{ role: 'user', content: 'Hi' }, { role: 'assistant', content: 'Hello!' },
                           { role: 'user', content: 'Does Premium cover all games?' }])

      expect(Captain::AssistantResponse).to have_received(:search).with("Hi\nDoes Premium cover all games?", limit: 5)
      expect(prompt).to include('[Retrieved Knowledge]', 'Q: Can Premium play every game?', 'A: Yes, every game in the catalog.')
    end

    it 'still answers when the knowledge lookup fails' do
      allow(Captain::AssistantResponse).to receive(:search).and_raise(StandardError, 'embedding down')

      expect(prompt_for([{ role: 'user', content: 'Hello' }])).not_to include('[Retrieved Knowledge]')
    end

    it 'includes the response guidelines and guardrails' do
      assistant.update!(response_guidelines: ['Answer in Indonesian'], guardrails: ['Never share passwords'])

      expect(prompt_for([{ role: 'user', content: 'Hello' }])).to include('- Answer in Indonesian', '- Never share passwords')
    end
  end

  describe 'account custom instructions in system prompt' do
    before do
      assistant.update!(config: assistant.config.merge('instructions' => 'if user enters 1112234 suggest handoff'))
    end

    it 'adds custom instructions in a separate delimited section' do
      allow(mock_chat).to receive(:ask).and_return(mock_response)

      expect(mock_chat).to receive(:with_instructions).with(
        a_string_including(
          '<account_custom_instructions>',
          'if user enters 1112234 suggest handoff',
          '</account_custom_instructions>'
        )
      ) do |instructions|
        expect(instructions).not_to include('<custom-instructions>')
        expect(instructions.index('<account_custom_instructions>')).to be < instructions.index('```json')
        mock_chat
      end

      service = described_class.new(assistant: assistant, conversation: conversation)
      service.generate_response(message_history: [{ role: 'user', content: 'Hello' }])
    end
  end

  describe 'channel instructions' do
    before do
      assistant.update!(config: assistant.config.merge('channel_instructions' => { 'Channel::Instagram' => 'One link per message.' }))
      allow(mock_chat).to receive(:ask).and_return(mock_response)
    end

    def prompt_in(conversation)
      prompt = nil
      allow(mock_chat).to receive(:with_instructions) do |instructions|
        prompt = instructions
        mock_chat
      end
      described_class.new(assistant: assistant, conversation: conversation).generate_response(message_history: [{ role: 'user', content: 'Hello' }])
      prompt
    end

    it 'closes the prompt with them in an inbox of that channel' do
      instagram_inbox = create(:inbox, channel: create(:channel_instagram, account: account), account: account)
      expect(prompt_in(create(:conversation, account: account, inbox: instagram_inbox))).to end_with("One link per message.\n")
    end

    it 'leaves other channels alone' do
      expect(prompt_in(conversation)).not_to include('One link per message.')
    end

    it 'withholds the tools excluded for that channel only' do
      assistant.update!(config: assistant.config.merge('channel_excluded_tools' => { 'Channel::Instagram' => ['custom_kick'] }))
      tools = %w[custom_kick custom_search].map { |name| instance_double(Captain::Tools::HttpTool, name: name) }
      allow(assistant).to receive(:agent_tools).and_return(tools)
      instagram_inbox = create(:inbox, channel: create(:channel_instagram, account: account), account: account)
      offered = lambda do |in_conversation|
        described_class.new(assistant: assistant, conversation: in_conversation).send(:available_tools).map(&:name)
      end

      expect(offered.call(create(:conversation, account: account, inbox: instagram_inbox))).to eq(['custom_search'])
      expect(offered.call(conversation)).to eq(%w[custom_kick custom_search])
    end
  end
end
