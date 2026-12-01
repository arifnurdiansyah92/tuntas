class Captain::Llm::AssistantChatService
  include Integrations::LlmInstrumentation

  DEFAULT_TEMPERATURE = 0.5
  RESPONSE_KEYS = %w[reply answer message content text output].freeze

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
      # Some models return an empty reply now and then; in JSON mode DeepSeek sometimes emits only whitespace.
      # An empty reply hands the customer to a human, so ask once more first, without JSON mode (the prompt
      # still asks for JSON, and a plain-text reply is used as is).
      next reply if reply['response'].present? || handed_off?

      retry_chat = build_chat(model, json_mode: false)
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

  def build_chat(model, json_mode: true)
    chat = Llm::Config.chat(model: model).with_temperature(temperature)
    chat = chat.with_params(response_format: { type: 'json_object' }) if json_mode
    chat = chat.with_instructions(system_prompt)
    chat = chat.on_end_message { |message| record_generation(chat, message) }
    @assistant.send(:agent_tools).reduce(chat) { |current_chat, tool| current_chat.with_tool(wrap_tool(tool)) }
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
    prompt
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
    content = response.content
    parsed = content.is_a?(Hash) ? content : JSON.parse(content.to_s.strip.delete_prefix('```json').delete_suffix('```'))
    return { 'response' => content.to_s } unless parsed.is_a?(Hash)

    with_response_key(parsed)
  rescue JSON::ParserError
    { 'response' => content }
  end

  # Models do not always keep to the "response" key the prompt asks for (some answer {"reply": ...} after
  # a tool call). Never "reasoning": that one is not for the customer.
  def with_response_key(parsed)
    return parsed if parsed['response'].present?

    key = RESPONSE_KEYS.find { |candidate| parsed[candidate].is_a?(String) && parsed[candidate].present? }
    key ? parsed.merge('response' => parsed[key]) : parsed
  end
end
