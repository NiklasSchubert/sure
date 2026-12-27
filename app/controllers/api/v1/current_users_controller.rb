# frozen_string_literal: true

# The signed-in user's own profile and preferences, by the web's rules.
class Api::V1::CurrentUsersController < Api::V1::BaseController
  include Api::V1::SettingChanges

  TEXTS = %i[first_name last_name].freeze
  PREFERENCES = %i[show_split_grouped show_balance_updates].freeze
  SWITCHES = [ *PREFERENCES, :rule_prompts_disabled, :preview_features_enabled, :ai_enabled ].freeze

  before_action :ensure_read_scope, only: :show
  before_action :ensure_write_scope, only: :update
  before_action :set_user

  # GET /api/v1/users/me
  def show
  end

  # PATCH /api/v1/users/me
  def update
    changes = setting_changes
    if changes.key?(:ai_enabled) && @user.guest?
      return render_forbidden("Guests cannot switch AI on or off")
    end
    if changes[:ai_enabled] && !@user.ai_available?
      return render_forbidden("AI is not available for your account", code: "ai_unavailable")
    end

    save(changes)
    render :show
  end

  private

    def setting_changes
      changes = params.expect(user: [ *TEXTS, :locale, :default_account_order, *SWITCHES ])
      require_text(changes, TEXTS)
      require_booleans(changes, SWITCHES)
      require_choice(changes, :default_account_order, AccountOrder::ORDERS.keys)
      require_choice(changes, :locale, [ nil, @user.locale, *choice_values(helpers.language_options) ])
      changes
    end

    def save(changes)
      User.transaction do
        @user.with_locked_preferences do |preferences|
          preferences.merge!(changes.slice(*PREFERENCES).to_h)
          @user.assign_attributes(changes.except(*PREFERENCES, :preview_features_enabled))
        end
        if changes.key?(:preview_features_enabled)
          @user.update_preview_features_enabled(changes[:preview_features_enabled])
        end
      end
    end
end
