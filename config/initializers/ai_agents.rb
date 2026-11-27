# frozen_string_literal: true

require 'agents'

# Apply the Captain credentials at boot when they are already configured; Llm::Config re-applies them
# whenever they change afterwards.
Rails.application.config.after_initialize do
  Llm::Config.initialize!
rescue StandardError => e
  Rails.logger.error "Failed to configure the LLM clients: #{e.message}"
end
