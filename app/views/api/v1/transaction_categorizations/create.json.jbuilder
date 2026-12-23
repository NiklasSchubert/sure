# frozen_string_literal: true

json.categorized_transaction_ids @categorized_ids
json.skipped_transaction_ids @skipped_ids
json.uncategorized_count @uncategorized_count

if @rule
  json.rule do
    json.id @rule.id
    json.name @rule.name
  end
else
  json.rule nil
end
json.rule_failed @rule_failed

json.undo_token @undo_token
