# frozen_string_literal: true

json.id @user.id
json.email @user.email
json.unconfirmed_email @user.unconfirmed_email
json.first_name @user.first_name
json.last_name @user.last_name
json.display_name @user.display_name
json.role @user.role
json.ui_layout @user.ui_layout
json.picture_id @user.profile_image.blob&.id
json.locale @user.locale
json.default_account_order @user.default_account_order
json.show_split_grouped @user.show_split_grouped?
json.show_balance_updates @user.show_balance_updates?
json.rule_prompts_disabled @user.rule_prompts_disabled
json.preview_features_enabled @user.preview_features_enabled?
json.ai_available @user.ai_available?
json.ai_enabled @user.ai_enabled?
json.changeable_fields @user.changeable_settings
