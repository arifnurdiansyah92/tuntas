class CategoryPolicy < ApplicationPolicy
  def index?
    @account.users.include?(@user)
  end

  def update?
    knowledge_base_manager?
  end

  def show?
    knowledge_base_manager?
  end

  def edit?
    knowledge_base_manager?
  end

  def create?
    knowledge_base_manager?
  end

  def destroy?
    knowledge_base_manager?
  end

  def reorder?
    knowledge_base_manager?
  end

  private

  def knowledge_base_manager?
    @account_user.administrator? || custom_role_permits?('knowledge_base_manage')
  end
end

CategoryPolicy.prepend_mod_with('CategoryPolicy')
