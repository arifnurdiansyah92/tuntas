module Concerns::Agentable
  extend ActiveSupport::Concern

  DEFAULT_TEMPERATURE = 0.5

  def agent
    model = agent_model
    Agents::Agent.new(
      name: agent_name,
      instructions: method(:agent_instructions).to_proc,
      tools: agent_tools,
      model: model,
      temperature: agent_temperature,
      response_schema: agent_response_schema,
      **Llm::Config.registry_options(model)
    )
  end

  def agent_instructions(run_context = nil)
    context = prompt_context
    context = context.merge(run_context_state(run_context)) if run_context
    Captain::PromptRenderer.render(template_name, context)
  end

  private

  def run_context_state(run_context)
    state = run_context.context[:state] || {}
    {
      conversation: state[:conversation] || {},
      contact: state[:contact],
      campaign: state[:campaign] || {}
    }
  end

  def agent_name
    raise NotImplementedError, "#{self.class.name} must implement agent_name"
  end

  def prompt_context
    raise NotImplementedError, "#{self.class.name} must implement prompt_context"
  end

  def agent_tools
    []
  end

  def agent_temperature
    value = respond_to?(:temperature) ? temperature : nil
    (value.presence || DEFAULT_TEMPERATURE).to_f
  end

  def agent_model
    Llm::FeatureRouter.model_with_installation_default(feature: 'assistant', account: account)
  end

  def template_name
    self.class.name.underscore
  end

  def agent_response_schema
    Captain::ResponseSchema
  end
end
