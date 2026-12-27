class Settings::PreferencesController < ApplicationController
  layout "settings"

  def show
    @user = Current.user
    @family_members = @user.budget_share_candidates
    @budget_shares = @user.budget_shares_given.index_by(&:viewer_id)
    if @user.preview_features_enabled?
      @web_push_public_key = WebPush::Client.vapid[:public_key] if WebPush::Client.configured?
      @web_push_registrations = @user.web_push_subscriptions.where(session: Current.session).pluck(:id, :endpoint_digest).to_h
    end
  end

  # Writes per-user boolean preferences stored in the JSONB `users.preferences`
  # column. Mirrors Settings::AppearancesController#update so the toggle card on
  # the Preferences page can submit directly without going through the broader
  # UsersController#update flow (which expects a full user form payload).
  def update
    @user = Current.user
    user_params = params.permit(user: [ :preview_features_enabled, :push_budget_warnings_enabled ]).fetch(:user, {})

    @user.update_preview_features_enabled(user_params[:preview_features_enabled]) if user_params.key?(:preview_features_enabled)
    if user_params.key?(:push_budget_warnings_enabled) && @user.preview_features_enabled?
      @user.with_locked_preferences do |updated_prefs|
        updated_prefs["push_budget_warnings_enabled"] =
          ActiveModel::Type::Boolean.new.cast(user_params[:push_budget_warnings_enabled])
      end
    end

    redirect_to settings_preferences_path
  end
end
