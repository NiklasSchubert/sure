# frozen_string_literal: true

json.can_update can_update?

# The web says nothing about an excluded transaction's protection: excluding it
# protects it anyway.
json.protected_from_sync @entry.protected_from_sync? && !@entry.excluded?
json.locked_fields @entry.locked_field_names

json.takes_activity_label takes_activity_label?
json.investment_activity_label @entry.transaction.investment_activity_label
json.activity_labels Transaction::ACTIVITY_LABELS
