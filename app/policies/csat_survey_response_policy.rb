class CsatSurveyResponsePolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || custom_role_permits?('report_manage')
  end

  def metrics?
    @account_user.administrator? || custom_role_permits?('report_manage')
  end

  def download?
    @account_user.administrator? || custom_role_permits?('report_manage')
  end
end

CsatSurveyResponsePolicy.prepend_mod_with('CsatSurveyResponsePolicy')
