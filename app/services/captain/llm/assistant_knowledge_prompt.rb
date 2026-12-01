# Prompt sections the V1 assistant reply carries beside its custom instructions: the assistant's response
# guidelines and guardrails, and the FAQs that match the customer's latest messages.
#
# The FAQs are retrieved up front because models often answer, or promise to "check" and stop, without
# calling the FAQ lookup tool; with the knowledge already in the prompt they answer from it.
class Captain::Llm::AssistantKnowledgePrompt
  KNOWLEDGE_LIMIT = 5
  QUERY_MESSAGES = 2
  KNOWLEDGE_INTRO = <<~TEXT.freeze
    FAQs most relevant to the customer's latest message, best match first. Answer from them directly.
    If they do not cover the question, search with the FAQ tool or hand off.
    Never tell the customer you will check or look something up later.
  TEXT

  def initialize(assistant:, query:)
    @assistant = assistant
    @query = query
  end

  def to_s
    rules_section + knowledge_section
  end

  private

  def rules_section
    list_section('Response Guidelines', @assistant.response_guidelines) +
      list_section('Guardrails - never violate', @assistant.guardrails)
  end

  def list_section(title, rules)
    rules = Array(rules).compact_blank
    return '' if rules.empty?

    "\n[#{title}]\n#{rules.map { |rule| "- #{rule}" }.join("\n")}\n"
  end

  def knowledge_section
    faqs = retrieved_faqs
    return '' if faqs.empty?

    entries = faqs.map { |faq| "Q: #{faq.question}\nA: #{faq.answer}" }.join("\n\n")
    "\n[Retrieved Knowledge]\n#{KNOWLEDGE_INTRO}#{entries}\n"
  end

  def retrieved_faqs
    return [] if @query.blank?

    @assistant.responses.approved.search(@query, limit: KNOWLEDGE_LIMIT).to_a
  rescue StandardError => e
    Rails.logger.warn("[Captain] knowledge prefetch failed (#{e.class}: #{e.message.to_s.truncate(120)})")
    []
  end
end
