# Turns a V1 assistant model reply into { 'response' => customer text, ... }.
#
# The prompt asks for {"response": ..., "reasoning": ...}, but models do not always keep to it: some wrap it in
# ```json fences, some use another key ({"reply": ...}), and some (DeepSeek via OpenAI-compatible gateways) append
# their native tool-call markup (</｜｜DSML｜｜ invoke> ...) after the JSON. Nothing but the customer text may
# reach the customer: never the reasoning, the raw JSON, or tool-call markup.
class Captain::Llm::AssistantReplyParser
  RESPONSE_KEYS = %w[reply answer message content text output].freeze
  # Native tool-call markup some models leak into the text (DeepSeek DSML, generic <tool_call> blocks).
  TOOL_MARKUP = %r{</?\s*[｜|]+\s*DSML\s*[｜|]+[^>]*>|<tool_call>.*?</tool_call>|</?tool_call>}m

  def self.parse(content)
    new(content).parse
  end

  def initialize(content)
    @content = content
  end

  def parse
    return with_response_key(@content) if @content.is_a?(Hash)

    text = @content.to_s.gsub(TOOL_MARKUP, '').strip
    parsed = parse_json(text)
    return with_response_key(parsed) if parsed.is_a?(Hash)

    { 'response' => response_value(text) || text }
  end

  private

  def parse_json(text)
    try_parse(text.delete_prefix('```json').delete_prefix('```').delete_suffix('```').strip) ||
      try_parse(first_json_object(text))
  end

  def try_parse(json)
    json.present? ? JSON.parse(json) : nil
  rescue JSON::ParserError
    nil
  end

  # A cut-off reply ({"response": "...", "reasoning": "...  never closed): keep only the response string.
  def response_value(text)
    match = text.match(/"response"\s*:\s*("(?:[^"\\]|\\.)*")/m)
    match ? JSON.parse(match[1]) : nil
  rescue JSON::ParserError
    nil
  end

  # The shortest text from the first "{" to a "}" that parses as a JSON object, so whatever follows the JSON
  # is ignored. Replies are short, so trying each closing brace is cheap.
  def first_json_object(text)
    start = text.index('{')
    return if start.nil?

    (start...text.length).each do |index|
      next unless text[index] == '}'

      candidate = text[start..index]
      return candidate if try_parse(candidate).is_a?(Hash)
    end
    nil
  end

  # Never "reasoning": that one is not for the customer.
  def with_response_key(parsed)
    return parsed if parsed['response'].present?

    key = RESPONSE_KEYS.find { |candidate| parsed[candidate].is_a?(String) && parsed[candidate].present? }
    key ? parsed.merge('response' => parsed[key]) : parsed
  end
end
