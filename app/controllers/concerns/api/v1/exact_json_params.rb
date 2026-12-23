# frozen_string_literal: true

# Ruby's JSON parser reads a number with a fraction or an exponent as a Float,
# which keeps about 15 significant digits, so an amount of 10000000000000.0001
# reaches params as 10000000000000.0 before any validation can see it. For
# endpoints that store amounts, exact_json_param reads the request body again
# with those numbers as BigDecimal. Other bodies are used as Rails parsed them:
# their numbers arrive as strings and lose nothing.
module Api::V1::ExactJsonParams
  extend ActiveSupport::Concern

  private

    def exact_json_param(key)
      body = exact_json_body
      return params[key] unless body.is_a?(Hash)

      exact = body[key.to_s]
      exact.is_a?(Hash) ? ActionController::Parameters.new(exact) : exact
    end

    def exact_json_body
      return unless request.media_type == Mime[:json].to_s

      JSON.parse(request.raw_post, decimal_class: BigDecimal)
    rescue JSON::ParserError
      nil
    end
end
