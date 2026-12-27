# frozen_string_literal: true

if estimate
  json.ai_estimate do
    json.model estimate.model
    json.cost_usd estimate.cost&.to_s
  end
else
  json.ai_estimate nil
end
