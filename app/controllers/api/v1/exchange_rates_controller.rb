# frozen_string_literal: true

# The rate the web's transfer form fills in between two currencies.
class Api::V1::ExchangeRatesController < Api::V1::BaseController
  before_action :ensure_read_scope

  # GET /api/v1/exchange_rate?from=EUR&to=USD&date=2026-12-23
  def show
    from = parse_currency(:from)
    to = parse_currency(:to)
    date = params[:date].present? ? parse_date(params[:date]) : Date.current
    return render_validation_error("from and to must be currency codes") unless from && to
    return render_validation_error("date must be an ISO 8601 date (YYYY-MM-DD)") unless date

    rate = from == to ? BigDecimal(1) : find_rate(from:, to:, date:)
    return render_unavailable unless rate&.positive?

    render_json({ from: from, to: to, date: date, rate: rate.to_s("F") })
  end

  private

    def parse_currency(key)
      code = params[key]
      Money::Currency.new(code).iso_code if code.is_a?(String) && code.present?
    rescue Money::Currency::UnknownCurrencyError
      nil
    end

    def find_rate(from:, to:, date:)
      ExchangeRate.find_or_fetch_rate(from: from, to: to, date: date)&.rate&.to_d
    rescue StandardError => e
      Rails.logger.warn("Could not fetch exchange rate #{from}/#{to} on #{date}: #{e.class}")
      nil
    end

    def render_unavailable
      message = "No exchange rate found for these currencies and this date"
      render_json({ error: "exchange_rate_unavailable", message: message }, status: :not_found)
    end
end
