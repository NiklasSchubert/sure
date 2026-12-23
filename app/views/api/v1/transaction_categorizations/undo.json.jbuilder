# frozen_string_literal: true

json.restored_transaction_ids @result.restored_ids
json.skipped_transaction_ids @result.skipped_ids
json.rule_kept @result.rule_kept
json.rule_had_run @result.rule_had_run
json.uncategorized_count @uncategorized_count
