# frozen_string_literal: true

json.match_count @match_count
json.visible_match_count @visible_match_count
json.sample @sample, partial: "api/v1/rule_applications/match", as: :match
