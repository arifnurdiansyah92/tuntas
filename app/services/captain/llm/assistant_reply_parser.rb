# Turns a V1 assistant model reply into { 'response' => customer text, ... }.
#
# The prompt asks for {"response": ..., "reasoning": ...}, but the model writes it as plain text (no JSON mode, see
# AssistantChatService#build_chat) and does not always keep to it: some wrap it in ```json fences or put prose around
# it, leave line breaks unescaped inside strings or a trailing comma, use another key ({"reply": ...}) or other quotes,
# and some (DeepSeek via OpenAI-compatible gateways) append their native tool-call markup (</｜｜DSML｜｜ invoke> ...)
# after the JSON. Nothing but the customer text may reach the customer: never the reasoning, the raw JSON, or tool-call
# markup. Text that looks like such JSON but has no readable reply yields no response at all.
class Captain::Llm::AssistantReplyParser
  # In order of preference; never "reasoning".
  RESPONSE_KEYS = %w[response reply answer message content text output].freeze
  # Native tool-call markup some models leak into the text (DeepSeek DSML, generic <tool_call> blocks).
  TOOL_MARKUP = %r{</?\s*[｜|]+\s*DSML\s*[｜|]+[^>]*>|<tool_call>.*?</tool_call>|</?tool_call>}m
  # A JSON-like reply rather than plain text: it opens with a brace (or a fence) or names a reply key in quotes.
  ENVELOPE = /\A(?:```\w*\s*)?\{|["'“”](?:#{RESPONSE_KEYS.join('|')}|reasoning)["'“”]\s*:/i

  def self.parse(content)
    new(content).parse
  end

  def initialize(content)
    @content = content
  end

  def parse
    return with_response(@content) if @content.is_a?(Hash)

    text = @content.to_s.gsub(TOOL_MARKUP, '').strip
    parsed = parse_json(text)
    return with_response(parsed) if parsed.is_a?(Hash)
    return { 'response' => text } unless text.match?(ENVELOPE)

    { 'response' => loose_response(text) }
  end

  private

  def parse_json(text)
    try_parse(text.delete_prefix('```json').delete_prefix('```').delete_suffix('```').strip) ||
      try_parse(first_json_object(text))
  end

  def try_parse(json)
    json.present? ? JSON.parse(json, allow_control_characters: true, allow_trailing_comma: true) : nil
  rescue JSON::ParserError
    nil
  end

  # The reply string of JSON that does not parse (cut off, single or curly quotes, unquoted keys), or nil. The key must
  # open the object or follow a comma, so words inside the reasoning ("the answer: ...") are never taken for it.
  def loose_response(text)
    RESPONSE_KEYS.each do |key|
      match = text.match(/(?:\A|[{,])\s*["'“”]?#{key}["'“”]?\s*:\s*(?:"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)'|“([^”]*)”)/im)
      return unescape(match.captures.compact.first) if match
    end
    nil
  end

  def unescape(value)
    JSON.parse(%("#{value}"), allow_control_characters: true)
  rescue JSON::ParserError
    value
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

  # The reply as text: the first reply key holding a string (or a list of strings, one per line). Anything else, such
  # as a nested object, is not a reply.
  def with_response(parsed)
    parsed = parsed.transform_keys { |key| key.to_s.downcase }
    reply = RESPONSE_KEYS.lazy.map { |key| text_value(parsed[key]) }.find(&:present?)
    parsed.merge('response' => reply)
  end

  def text_value(value)
    case value
    when String then value
    when Array then value.grep(String).join("\n")
    end
  end
end
