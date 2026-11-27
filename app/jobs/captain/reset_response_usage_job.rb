# Captain response quotas are monthly: every account's response count starts over on the 1st.
class Captain::ResetResponseUsageJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    Account.where("(custom_attributes ->> 'captain_responses_usage')::integer > 0").find_each(&:reset_response_usage)
  end
end
