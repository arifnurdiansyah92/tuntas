class Captain::Llm::AssistantChatService
  include Integrations::LlmInstrumentation

  DEFAULT_TEMPERATURE = 0.5

  def initialize(assistant:, conversation: nil, source: nil)
    @assistant = assistant
    @conversation = conversation
    @source = source
  end

  def generate_response(message_history:, additional_message: nil)
    model = Llm::FeatureRouter.resolve(feature: 'assistant', account: @assistant.account).fetch(:model)

    instrument_agent_session(session_instrumentation_params(model)) do
      @knowledge_query = knowledge_query(message_history)
      chat = build_chat(model)
      history = additional_message.present? ? message_history + [{ role: 'user', content: additional_message }] : message_history
      replay_history(chat, history[0...-1])
      reply = parse_response(ask_current_message(chat, history.last))
      # An empty reply (nothing, only reasoning, or JSON too broken to read) hands the customer to a human, and models
      # return one now and then, so ask once more first.
      next reply if reply['response'].present? || handed_off?

      retry_chat = build_chat(model)
      replay_history(retry_chat, history[0...-1])
      parse_response(ask_current_message(retry_chat, history.last))
    end
  end

  # Whether the handoff tool handed the conversation to a human while the reply was generated.
  def handed_off?
    tool_state[:handoff_completed].present?
  end

  private

  def session_instrumentation_params(model)
    metadata = { source: @source }.compact
    if @conversation.present?
      metadata[:conversation_id] = @conversation.id
      metadata[:channel_type] = @conversation.inbox.channel_type
    end

    {
      account_id: @assistant.account_id,
      assistant_id: @assistant.id,
      model: model,
      metadata: metadata
    }
  end

  # No JSON mode (response_format json_object), although the prompt asks for JSON: in JSON mode DeepSeek says it will
  # check ("aku cek dulu") instead of calling the tool (0 of 9 tool calls in production, 9 of 9 without), and it now
  # and then emits only whitespace. AssistantReplyParser reads the plain-text, fenced or loose JSON that comes back.
  def build_chat(model)
    chat = Llm::Config.chat(model: model).with_temperature(temperature)
    chat = chat.with_instructions(system_prompt)
    chat = chat.on_end_message { |message| record_generation(chat, message) }
    available_tools.reduce(chat) { |current_chat, tool| current_chat.with_tool(wrap_tool(tool)) }
  end

  def available_tools
    excluded_tools = @assistant.channel_excluded_tools(@conversation&.inbox)
    @assistant.send(:agent_tools).reject { |tool| excluded_tools.include?(tool.name) }
  end

  # The assistant's tools are Agents tools that take a tool context (the conversation, the contact and shared
  # state). A plain RubyLLM chat calls tools without one, so wrap them the way the Agents runner does.
  def wrap_tool(tool)
    Agents::ToolWrapper.new(tool, tool_run_context)
  end

  def tool_run_context
    @tool_run_context ||= Agents::RunContext.new({ state: initial_tool_state })
  end

  def tool_state
    tool_run_context.context[:state]
  end

  # The same state the V2 agent runner gives its tools.
  def initial_tool_state
    state = { account_id: @assistant.account_id, assistant_id: @assistant.id, assistant_config: @assistant.config }
    return state if @conversation.blank?

    state[:conversation] = Captain::Assistant::AgentRunnerService::CONVERSATION_STATE_ATTRIBUTES
                           .index_with { |attribute| @conversation.public_send(attribute) }
    state[:channel_type] = @conversation.inbox.channel_type
    contact_inbox = @conversation.contact_inbox
    state[:contact_inbox] = { id: contact_inbox.id, hmac_verified: contact_inbox.hmac_verified } if contact_inbox.present?
    contact = @conversation.contact
    if contact.present?
      state[:contact] = Captain::Assistant::AgentRunnerService::CONTACT_STATE_ATTRIBUTES
                        .index_with { |attribute| contact.public_send(attribute) }
    end
    state
  end

  def record_generation(chat, message)
    generation_attributes(chat, message)
  end

  def generation_attributes(_chat, message)
    stage = message.tool_calls.present? ? 'tool_call' : 'final_response'
    {
      'langfuse.observation.metadata.generation_stage' => stage,
      'gen_ai.usage.input_tokens' => message.input_tokens,
      'gen_ai.usage.output_tokens' => message.output_tokens
    }
  end

  def temperature
    (@assistant.config['temperature'].presence || DEFAULT_TEMPERATURE).to_f
  end

  def system_prompt
    prompt = Captain::Llm::SystemPromptsService.assistant_response_generator(
      @assistant.name,
      @assistant.config['instructions']
    )
    prompt += Captain::Llm::AssistantKnowledgePrompt.new(assistant: @assistant, query: @knowledge_query).to_s
    prompt += contact_information_section if @assistant.config['feature_contact_attributes']
    prompt + channel_instructions_section
  end

  # Placed last so it outranks instructions and FAQs written for other channels.
  def channel_instructions_section
    instructions = @assistant.channel_instructions(@conversation&.inbox)
    return '' if instructions.blank?

    "\n[Channel Instructions]\nThese override everything above wherever they differ.\n#{instructions}\n"
  end

  # The customer's last few messages, so a short follow-up ("berapa harganya?") keeps its topic.
  def knowledge_query(message_history)
    message_history.select { |message| message[:role].to_s == 'user' }
                   .last(Captain::Llm::AssistantKnowledgePrompt::QUERY_MESSAGES)
                   .filter_map { |message| extract_content(message).first.presence }
                   .join("\n")
  end

  def contact_information_section
    contact = @conversation&.contact
    return '' if contact.blank?

    attributes = ["name: #{contact.name}", "email: #{contact.email}"]
    contact.custom_attributes.to_h.each { |key, value| attributes << "#{key}: #{value}" }

    "\n[Contact Information]\n#{attributes.join("\n")}\n"
  end

  def replay_history(chat, history)
    history.each do |message|
      role = message[:role].to_sym
      text, images = extract_content(message)
      if images.any?
        chat.add_message(role: role, content: RubyLLM::Content.new(text, images))
      else
        chat.add_message(role: role, content: text)
      end
    end
  end

  def ask_current_message(chat, message)
    text, images = extract_content(message)
    if images.any?
      chat.ask(text, with: images)
    else
      chat.ask(text)
    end
  end

  def extract_content(message)
    content = message[:content]
    return [content, []] unless content.is_a?(Array)

    text = content.find { |part| part[:type] == 'text' }&.dig(:text)
    images = content.select { |part| part[:type] == 'image_url' }.map { |part| part.dig(:image_url, :url) }
    [text, images]
  end

  def parse_response(response)
    Captain::Llm::AssistantReplyParser.parse(response.content)
  end
end
