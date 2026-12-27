# frozen_string_literal: true

json.data do
  json.can_edit @can_edit
  json.items @items do |item|
    json.key item.key
    if item.group?
      json.group do
        json.id item.group.id
        json.name item.group.name
      end
    else
      json.group nil
    end
    json.rules(item.group? ? item.rules : [ item.rule ]) do |rule|
      json.partial! "api/v1/rules/rule", rule: rule
    end
  end
end
