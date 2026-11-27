class ReportPolicy < ApplicationPolicy
  def view?
    @account_user.administrator? || custom_role_permits?('report_manage')
  end
end

ReportPolicy.prepend_mod_with('ReportPolicy')
