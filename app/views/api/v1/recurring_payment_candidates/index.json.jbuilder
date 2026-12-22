# frozen_string_literal: true

json.ranked @ranked do |entry, explanation|
  json.partial! "candidate", entry: entry, signals: explanation.signals, remaining: @remaining_by_entry[entry.id]
end

json.others @others do |entry|
  json.partial! "candidate", entry: entry, signals: {}, remaining: @remaining_by_entry[entry.id]
end
