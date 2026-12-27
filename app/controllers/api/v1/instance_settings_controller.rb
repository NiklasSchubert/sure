# frozen_string_literal: true

# The self-hosting settings as a described form: the server names the groups,
# fields and choices, so a client shows new settings without an update.
class Api::V1::InstanceSettingsController < Api::V1::BaseController
  include Api::V1::Administration

  before_action :ensure_read_scope, only: %i[index show]
  before_action :ensure_write_scope, except: %i[index show]
  before_action :ensure_mobile_app, except: %i[index show]
  before_action :ensure_self_hosted
  before_action :ensure_admin
  before_action :set_group, except: :index

  rescue_from Setting::ValidationError, with: ->(error) { render_validation_error(error.message) }

  # GET /api/v1/instance_settings
  def index
    render_json({ groups: instance_settings.group_titles.map { |key, title| { key: key, title: title } } })
  end

  # GET /api/v1/instance_settings/:group
  def show
    render_json(group_json(@group))
  end

  # PATCH /api/v1/instance_settings/:group
  def update
    entered = params[:setting]
    is_single = entered.is_a?(ActionController::Parameters) && entered.keys.one?
    return render_validation_error("setting must hold one field and its value") unless is_single

    key = entered.keys.first
    change_field(key) { |field| instance_settings.save(field, entered.to_unsafe_h[key]) }
  end

  # DELETE /api/v1/instance_settings/:group/secrets/:key
  def remove_secret
    change_field(params[:key], kind: "secret") { |field| instance_settings.remove(field) }
  end

  # POST /api/v1/instance_settings/:group/actions/:key
  def run_action
    action = @group.actions.find { |candidate| candidate.key == params[:key] }
    raise ActiveRecord::RecordNotFound unless action

    render_group(instance_settings.run(action))
  end

  private

    def instance_settings
      @instance_settings ||= InstanceSettings.new(current_resource_owner)
    end

    def set_group
      @group = instance_settings.find_group(params[:group])
      raise ActiveRecord::RecordNotFound unless @group
    end

    def change_field(key, kind: nil)
      field = @group.fields.find { |candidate| candidate.key == key && (kind.nil? || candidate.kind == kind) }
      raise ActiveRecord::RecordNotFound unless field
      return render_validation_error("#{key} is fixed by an environment variable") if field.fixed

      render_group(yield(field))
    end

    # The whole group, as one setting can show or hide others
    def render_group(notice)
      group = instance_settings.find_group(@group.key)
      render_json({ group: group && group_json(group), notice: notice })
    end

    def group_json(group)
      group.to_h.merge(fields: group.fields.map { |field| field_json(field) }, actions: group.actions.map(&:to_h))
    end

    def field_json(field)
      field.to_h.merge(choices: field.choices.map(&:to_h))
    end
end
