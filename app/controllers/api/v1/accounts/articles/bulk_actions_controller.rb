class Api::V1::Accounts::Articles::BulkActionsController < Api::V1::Accounts::BaseController
  before_action :portal
  before_action :check_authorization
  before_action :set_articles, only: [:update_status, :update_category, :delete_articles]

  # Queues a Captain translation of each article into another portal locale (one job per article).
  # Existing translations are reported as a conflict unless `force` is set.
  def translate
    error = translation_request_error
    return render_could_not_create_error(error) if error

    articles = @portal.articles.where(id: params[:ids])
    return render_could_not_create_error(I18n.t('portals.articles.no_articles_found')) if articles.none?

    duplicates = existing_translations(articles)
    return render json: { duplicate_articles: duplicates }, status: :conflict if duplicates.present? && !force?

    enqueue_translations(articles)
    head :ok
  end

  def update_status
    return render_could_not_create_error(I18n.t('portals.articles.no_articles_found')) if @articles.none?
    return render_could_not_create_error(I18n.t('portals.articles.invalid_status')) unless Article.statuses.key?(params[:status])

    ActiveRecord::Base.transaction do
      @articles.find_each { |article| article.update!(status: params[:status]) }
    end
    head :ok
  rescue ActiveRecord::RecordInvalid => e
    render_could_not_create_error(e.message)
  end

  def update_category
    return render_could_not_create_error(I18n.t('portals.articles.no_articles_found')) if @articles.none?
    return render_could_not_create_error(I18n.t('portals.articles.category_not_found')) unless category_valid?

    ActiveRecord::Base.transaction do
      @articles.find_each { |article| article.update!(category_id: params[:category_id]) }
    end
    head :ok
  rescue ActiveRecord::RecordInvalid => e
    render_could_not_create_error(e.message)
  end

  def delete_articles
    return render_could_not_create_error(I18n.t('portals.articles.no_articles_found')) if @articles.none?

    @articles.destroy_all
    head :ok
  end

  private

  def portal
    @portal ||= Current.account.portals.find_by!(slug: params[:portal_id])
  end

  def check_authorization
    authorize(Article, :create?)
  end

  def set_articles
    @articles = @portal.articles.where(id: params[:ids])
  end

  def category_valid?
    @portal.categories.exists?(id: params[:category_id])
  end

  def translation_request_error
    return I18n.t('portals.articles.captain_not_available') unless Current.account.feature_enabled?('captain_tasks')
    return I18n.t('portals.articles.locale_not_available') unless @portal.allowed_locale_codes.include?(params[:locale])

    I18n.t('portals.articles.category_not_found') unless translation_category_valid?
  end

  def existing_translations(articles)
    @portal.articles.where(locale: params[:locale], associated_article_id: articles.select(:id))
           .as_json(only: %i[id title associated_article_id])
  end

  def enqueue_translations(articles)
    category_id = params[:category_id].presence&.to_i
    articles.each do |article|
      Captain::Articles::TranslateJob.perform_later(Current.account, article.id, params[:locale], category_id, Current.user)
    end
  end

  def translation_category_valid?
    params[:category_id].blank? || @portal.categories.exists?(id: params[:category_id], locale: params[:locale])
  end

  def force?
    ActiveModel::Type::Boolean.new.cast(params[:force])
  end
end
Api::V1::Accounts::Articles::BulkActionsController.prepend_mod_with('Api::V1::Accounts::Articles::BulkActionsController')
