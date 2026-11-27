# frozen_string_literal: true

require 'agents'

# Apply the Captain credentials at boot when they are already configured; Llm::Config re-applies them
# whenever they change afterwards.
Rails.application.config.after_initialize do
  Llm::Config.initialize!
rescue StandardError => e
  # Expected before the database exists (db:create / first boot); Llm::Config retries on first use.
  Rails.logger.warn "Skipped configuring the LLM clients at boot: #{e.message}"
end
