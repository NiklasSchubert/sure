# frozen_string_literal: true

require "test_helper"

class Api::V1::CategoryChangesControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @user.api_keys.active.destroy_all
    @headers = api_headers(create_api_key(@user, scopes: [ "read_write" ]))
    @read_only_headers = api_headers(create_api_key(@user, scopes: [ "read" ], source: "mobile"))

    @parent = create_category("Invented Parent", color: "#111111")
    @child = create_category("Invented Child", parent: @parent)
    @other = create_category("Invented Other", color: "#222222")
    @foreign = create_category("Foreign", family: families(:empty))
    @transaction = create_transaction(account: accounts(:depository), category: @parent).transaction
    @child_transaction = create_transaction(account: accounts(:depository), category: @child).transaction
  end

  # Update

  test "update changes name, color and icon and answers like create" do
    change @other, name: "Renamed", color: "#333333", icon: "coffee"

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal %w[color created_at icon id name parent subcategories_count updated_at], body.keys.sort
    assert_equal [ @other.id, "Renamed", "#333333", "coffee", nil ], body.values_at("id", "name", "color", "icon", "parent")

    @other.reload
    assert_equal [ "Renamed", "#333333", "coffee" ], [ @other.name, @other.color, @other.lucide_icon ]
  end

  test "update passes a parent's new color on to its subcategories" do
    change @parent, color: "#444444"

    assert_response :success
    assert_equal "#444444", @child.reload.color
  end

  test "update sets a parent and takes over its color" do
    change @other, parent_id: @parent.id

    assert_response :success
    assert_equal @parent.id, JSON.parse(response.body).dig("parent", "id")
    assert_equal @parent, @other.reload.parent
    assert_equal @parent.color, @other.color
  end

  test "update removes the parent with null or an empty string" do
    [ nil, "" ].each do |empty|
      @child.update!(parent: @parent)
      change @child, parent_id: empty

      assert_response :success
      assert_nil JSON.parse(response.body)["parent"]
      assert_nil @child.reload.parent_id
    end
  end

  test "update keeps the parent when it is not sent" do
    change @child, name: "Renamed"

    assert_response :success
    assert_equal @parent, @child.reload.parent
  end

  test "update rejects parents the web does not offer" do
    [ @foreign.id, SecureRandom.uuid, "not-a-uuid", @other.id, @child.id ].each do |parent_id|
      assert_no_changes -> { @other.reload.attributes } do
        change @other, parent_id: parent_id
      end
      assert_unprocessable
    end

    # Would nest its own subcategories a third level deep
    change @parent, parent_id: @other.id
    assert_unprocessable
    assert_nil @parent.reload.parent_id
  end

  test "update rejects invalid values" do
    [ { name: "" }, { name: @parent.name }, { color: "red" } ].each do |attributes|
      assert_no_changes -> { @other.reload.attributes } do
        change @other, **attributes
      end
      assert_unprocessable
    end
  end

  test "update answers 400 without a category payload" do
    patch api_v1_category_url(@other), params: {}, headers: @headers, as: :json

    assert_response :bad_request
  end

  test "update, delete and merge work while categories are locked" do
    @family.update!(categories_locked: true)

    change @other, name: "Renamed"
    assert_response :success
    merge target: @other, sources: [ @child ]
    assert_response :success
    remove @other
    assert_response :no_content
  end

  # Delete

  test "delete leaves transactions uncategorized and subcategories at the top level" do
    budget_category = create_budget_category(@parent, 50)

    remove @parent

    assert_response :no_content
    assert_not Category.exists?(@parent.id)
    assert_not BudgetCategory.exists?(budget_category.id)
    assert_nil @transaction.reload.category_id
    assert_nil @child.reload.parent_id
    assert_equal @child, @child_transaction.reload.category
  end

  test "delete moves only the category's own transactions to the replacement" do
    deleted_line = create_budget_category(@parent, 50)
    replacement_line = create_budget_category(@other, 20)

    remove @parent, replacement: @other

    assert_response :no_content
    assert_not Category.exists?(@parent.id)
    assert_equal @other, @transaction.reload.category
    assert_equal @child, @child_transaction.reload.category
    assert_not BudgetCategory.exists?(deleted_line.id)
    assert_equal 20, replacement_line.reload.budgeted_spending
  end

  test "delete accepts a subcategory of the deleted category as replacement" do
    remove @parent, replacement: @child

    assert_response :no_content
    assert_equal @child, @transaction.reload.category
    assert_nil @child.reload.parent_id
  end

  test "delete changes nothing when the replacement is unknown, foreign or the category itself" do
    [ SecureRandom.uuid, "not-a-uuid", @foreign.id, @parent.id ].each do |replacement_id|
      assert_nothing_changed do
        delete api_v1_category_url(@parent), params: { replacement_category_id: replacement_id }, headers: @headers
      end
      assert_unprocessable
    end
  end

  test "delete rolls back the reassignment when destroying fails" do
    Category.any_instance.stubs(:destroy!).raises(ActiveRecord::RecordNotDestroyed.new("cannot destroy", @parent))

    assert_nothing_changed { remove @parent, replacement: @other }
    assert_unprocessable
  end

  # Merge

  test "merge moves transactions, budgets and subcategories to the target" do
    second_source = create_category("Second Source")
    second_transaction = create_transaction(account: accounts(:depository), category: second_source).transaction
    target_line = create_budget_category(@other, 20)
    source_line = create_budget_category(@parent, 50)

    merge target: @other, sources: [ @parent, second_source ]

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal @other.id, body["id"]
    assert_equal 1, body["subcategories_count"]

    assert_not Category.exists?(id: [ @parent.id, second_source.id ])
    assert_equal [ @other ], [ @transaction, second_transaction ].map { |transaction| transaction.reload.category }.uniq
    assert_equal @other, @child.reload.parent
    assert_equal @child, @child_transaction.reload.category
    assert_equal 70, target_line.reload.budgeted_spending
    assert_not BudgetCategory.exists?(source_line.id)
  end

  test "merge changes nothing when any id is unknown or foreign" do
    [ SecureRandom.uuid, "not-a-uuid", @foreign.id ].each do |bad_id|
      assert_nothing_changed { merge_ids @other.id, [ @parent.id, bad_id ] }
      assert_unprocessable

      assert_nothing_changed { merge_ids bad_id, [ @parent.id ] }
      assert_unprocessable
    end
  end

  test "merge takes a source sent twice as one" do
    [ [ @child.id, @child.id ], [ @parent.id, @parent.id.upcase ] ].each do |source_ids|
      assert_difference "Category.count", -1 do
        merge_ids @other.id, source_ids
      end
      assert_response :success
    end
  end

  test "merge changes nothing when a source is deleted meanwhile" do
    Category::Merger.any_instance.stubs(:merge_budget_categories).raises(ActiveRecord::RecordNotFound)

    assert_nothing_changed { merge target: @other, sources: [ @parent ] }
    assert_unprocessable
  end

  test "merge needs sources and a target outside of them" do
    [ nil, [], [ @other.id ], [ @parent.id, @other.id ] ].each do |source_ids|
      assert_nothing_changed { merge_ids @other.id, source_ids }
      assert_unprocessable
    end

    merge_ids nil, [ @parent.id ]
    assert_unprocessable
  end

  test "merge rejects hierarchies the merger does not allow" do
    subcategory_elsewhere = create_category("Elsewhere", parent: @other)

    [ @child, subcategory_elsewhere ].each do |target|
      assert_nothing_changed { merge target: target, sources: [ @parent ] }
      assert_unprocessable
    end
  end

  test "merge rolls back every source when destroying one fails" do
    create_budget_category(@other, 20)
    create_budget_category(@parent, 50)
    Category.any_instance.stubs(:destroy!).raises(ActiveRecord::RecordNotDestroyed.new("cannot destroy", @parent))

    assert_nothing_changed { merge target: @other, sources: [ @parent ] }
    assert_unprocessable
  end

  test "merge undoes the sources before the one that fails" do
    last_source = create_category("Last Source")
    create_budget_category(@other, 20)
    create_budget_category(last_source, 30)
    BudgetCategory.any_instance.stubs(:destroy!).raises(ActiveRecord::RecordNotDestroyed.new("cannot destroy", nil))

    assert_nothing_changed { merge target: @other, sources: [ @parent, last_source ] }
    assert_unprocessable
  end

  # Access

  # Clients take a 404 without the not_found code for a server lacking the endpoint.
  test "answers 404 with the not_found code for missing and foreign categories" do
    [ SecureRandom.uuid, "not-a-uuid", @foreign.id ].each do |id|
      patch api_v1_category_url(id), params: { category: { name: "Taken over" } }, headers: @headers, as: :json
      assert_response :not_found
      assert_equal "not_found", JSON.parse(response.body)["error"]

      delete api_v1_category_url(id), headers: @headers
      assert_response :not_found
      assert_equal "not_found", JSON.parse(response.body)["error"]
    end

    assert_equal "Foreign", @foreign.reload.name
  end

  test "read-only keys cannot write" do
    assert_every_write_forbidden(@read_only_headers, "insufficient_scope")
  end

  test "guests cannot write" do
    guest_headers = api_headers(create_api_key(family_guest, scopes: [ "read_write" ]))

    assert_every_write_forbidden(guest_headers, "forbidden")
  end

  test "requires authentication" do
    patch api_v1_category_url(@other), params: { category: { name: "Renamed" } }, as: :json
    assert_response :unauthorized
    delete api_v1_category_url(@other)
    assert_response :unauthorized
    post merge_api_v1_categories_url, params: { target_id: @other.id, source_ids: [ @parent.id ] }, as: :json
    assert_response :unauthorized
  end

  private

    def change(category, headers: @headers, **attributes)
      patch api_v1_category_url(category), params: { category: attributes }, headers: headers, as: :json
    end

    def remove(category, replacement: nil, headers: @headers)
      delete api_v1_category_url(category), params: { replacement_category_id: replacement&.id }.compact, headers: headers
    end

    def merge(target:, sources:, headers: @headers)
      merge_ids(target.id, sources.map(&:id), headers: headers)
    end

    def merge_ids(target_id, source_ids, headers: @headers)
      post merge_api_v1_categories_url, params: { target_id: target_id, source_ids: source_ids }, headers: headers, as: :json
    end

    def assert_every_write_forbidden(headers, error)
      assert_nothing_changed do
        [
          -> { change @other, name: "Renamed", headers: headers },
          -> { remove @other, headers: headers },
          -> { merge target: @other, sources: [ @parent ], headers: headers }
        ].each do |write|
          write.call
          assert_response :forbidden
          assert_equal error, JSON.parse(response.body)["error"]
        end
      end
    end

    def assert_unprocessable
      assert_response :unprocessable_entity
      body = JSON.parse(response.body)
      assert_equal "unprocessable_entity", body["error"]
      assert_equal body["errors"].join(", "), body["message"]
      assert body["message"].present?
    end

    def assert_nothing_changed(&block)
      state = lambda do
        [
          Category.order(:id).pluck(:id, :name, :parent_id),
          Transaction.order(:id).pluck(:id, :category_id),
          BudgetCategory.order(:id).pluck(:id, :category_id, :budgeted_spending)
        ]
      end
      assert_no_changes(state, &block)
    end

    def create_category(name, family: @family, **attributes)
      family.categories.create!(name: name, color: "#000000", lucide_icon: "shapes", **attributes)
    end

    def create_budget_category(category, amount)
      @budget ||= @family.budgets.create!(start_date: 2.months.from_now.beginning_of_month,
                                          end_date: 2.months.from_now.end_of_month, currency: "USD")
      @budget.budget_categories.create!(category: category, budgeted_spending: amount, currency: "USD")
    end

    def create_api_key(user, scopes:, source: "web")
      api_key = ApiKey.create!(user: user, name: "Test #{scopes.first} key", scopes: scopes, source: source,
                               display_key: "test_#{SecureRandom.hex(8)}")
      Redis.new.del("api_rate_limit:#{api_key.id}")
      api_key
    end
end
