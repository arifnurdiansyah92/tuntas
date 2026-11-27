class Internal::CheckNewVersionsJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    return unless Rails.env.production?

    @instance_info = TuntasHub.sync_with_hub
    update_version_info
  end

  private

  def update_version_info
    # sync_with_hub returns nil while hub telemetry is off (the default) or unreachable.
    version = @instance_info&.dig('version')
    return if version.blank?

    ::Redis::Alfred.set(::Redis::Alfred::LATEST_TUNTAS_VERSION, version)
  end
end

Internal::CheckNewVersionsJob.prepend_mod_with('Internal::CheckNewVersionsJob')
