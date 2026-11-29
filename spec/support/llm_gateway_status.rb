# Llm::GatewayStatus keeps its marks in Redis, which the suite does not reset between examples: a gateway failure one
# example provokes must not make Tuntas AI hand off in the next one. Cleared before each example, so it runs ahead of
# any expectation an example sets on Redis::Alfred.
RSpec.configure do |config|
  config.before do
    Redis::Alfred.scan_each(match: format(Llm::GatewayStatus::KEY, endpoint: '*')) { |key| Redis::Alfred.delete(key) }
  end
end
