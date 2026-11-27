# Wraps every Captain task (each subclass of Captain::BaseTaskService prepends it): a task only runs while
# the account has Captain tasks enabled and response credits left, and every successful result consumes
# one credit. Calls that do not count toward usage (the account's own OpenAI key, or subclasses opting out
# through counts_toward_usage?) are neither gated nor counted.
module Captain::TaskUsageTracking
  def perform
    return captain_disabled_error unless captain_tasks_enabled?
    return { error: I18n.t('captain.copilot_limit'), error_code: 429 } if counts_toward_usage? && response_credits_exhausted?

    result = super
    account.increment_response_usage if counts_toward_usage? && successful_result?(result)
    result
  end

  private

  def captain_disabled_error
    { error: I18n.t(TuntasApp.tuntas_cloud? ? 'captain.upgrade' : 'captain.disabled'), error_code: 403 }
  end

  def response_credits_exhausted?
    account.usage_limits.dig(:captain, :responses, :current_available).to_i <= 0
  end

  def successful_result?(result)
    result.is_a?(Hash) && result[:error].blank? && result[:message].present?
  end
end
