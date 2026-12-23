# frozen_string_literal: true

# Looks securities up at the configured providers, as the web's ticker field does.
class Api::V1::SecuritySearchesController < Api::V1::BaseController
  MAX_QUERY_LENGTH = 100

  before_action :ensure_read_scope

  # GET /api/v1/security_search
  def show
    query = params[:q].to_s.strip
    return render_validation_error("q must have between 1 and #{MAX_QUERY_LENGTH} characters") unless query.length.between?(1, MAX_QUERY_LENGTH)

    @provider_available = Security.providers.any?
    @options = Security.search_provider(query, country_code: current_resource_owner.family.country.presence).map(&:to_combobox_option)

    render :show
  end
end
