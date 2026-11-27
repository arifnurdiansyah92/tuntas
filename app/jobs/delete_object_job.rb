class DeleteObjectJob < ApplicationJob
  queue_as :low

  BATCH_SIZE = 5_000

  def perform(object, user = nil, ip = nil)
    # Pre-purge heavy associations for large objects to avoid
    # timeouts & race conditions due to destroy_async fan-out.
    purge_heavy_associations(object)
    # the explicit entry from process_post_deletion_tasks replaces the anonymous automatic one
    if user.present? && object.is_a?(Inbox)
      Inbox.without_auditing { object.destroy! }
    else
      object.destroy!
    end
    process_post_deletion_tasks(object, user, ip)
  end

  # Inbox and conversation deletions requested from the dashboard are recorded once, with who asked and
  # from where (the job runs outside the request, so the audit context has to be carried explicitly).
  def process_post_deletion_tasks(object, user, ip)
    return unless user.present? && audited_deletion?(object)

    AuditLog.create!(auditable: object, associated: object.account, action: 'destroy', user: user, username: user.uid,
                     remote_address: ip, audited_changes: object.attributes.except('created_at', 'updated_at'))
  end

  private

  def audited_deletion?(object)
    object.is_a?(Inbox) || object.is_a?(Conversation)
  end

  def heavy_associations
    {
      Account => %i[conversations contacts inboxes reporting_events],
      Inbox => %i[conversations contact_inboxes reporting_events]
    }.freeze
  end

  def purge_heavy_associations(object)
    klass = heavy_associations.keys.find { |k| object.is_a?(k) }
    return unless klass

    heavy_associations[klass].each do |assoc|
      next unless object.respond_to?(assoc)

      batch_destroy(object.public_send(assoc))
    end
  end

  def batch_destroy(relation)
    relation.find_in_batches(batch_size: BATCH_SIZE) do |batch|
      batch.each(&:destroy!)
    end
  end
end

DeleteObjectJob.prepend_mod_with('DeleteObjectJob')
