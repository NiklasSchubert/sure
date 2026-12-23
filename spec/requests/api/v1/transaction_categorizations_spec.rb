# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/transaction_categorizations_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Transaction Categorization', type: :request do
  let(:family) do
    Family.create!(
      name: 'API Family',
      currency: 'USD',
      locale: 'en',
      date_format: '%m-%d-%Y'
    )
  end

  let(:user) do
    family.users.create!(
      email: 'api-categorization-user@example.com',
      password: 'password123',
      password_confirmation: 'password123'
    )
  end

  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.create!(
      user: user,
      name: 'API Docs Key',
      key: key,
      scopes: %w[read_write],
      source: 'web'
    )
  end

  let(:'X-Api-Key') { api_key.plain_key }

  let(:checking) do
    Account.create!(
      family: family,
      owner: user,
      name: 'Checking Account',
      balance: 1000,
      currency: 'USD',
      accountable: Depository.create!
    )
  end

  let(:category) { family.categories.create!(name: 'Groceries', color: '#407706', lucide_icon: 'shopping-bag') }

  let!(:transaction) do
    checking.entries.create!(
      name: 'Bakery',
      date: Date.current,
      amount: 4,
      currency: 'USD',
      entryable: Transaction.new
    ).transaction
  end

  path '/api/v1/transactions/categorize' do
    get 'List uncategorized transactions in groups of similar ones' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Groups the uncategorized transactions the user may categorize by merchant or name, ' \
                  'and by income and expense, largest group first.'
      produces 'application/json'
      parameter name: :limit, in: :query, type: :integer, required: false, description: 'Number of groups (default: 10, max: 20)'
      parameter name: :offset, in: :query, type: :integer, required: false, description: 'Groups to leave out at the start (default: 0)'

      response '200', 'groups returned' do
        schema '$ref' => '#/components/schemas/CategorizationGroups'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { 'invalid' }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    post 'Give uncategorized transactions a category' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Categorizes those of the transactions that still have no category, all or none of them, ' \
                  'and creates a rule on request. The rule runs with every account sync.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :categorization, in: :body, schema: { '$ref' => '#/components/schemas/CategorizationRequest' }

      let(:categorization) do
        {
          categorization: {
            category_id: category.id,
            transaction_ids: [ transaction.id ],
            create_rule: true,
            grouping_key: 'Bakery',
            transaction_type: 'expense'
          }
        }
      end

      response '200', 'transactions categorized' do
        schema '$ref' => '#/components/schemas/Categorization'
        run_test!
      end

      response '403', 'read-only key (insufficient_scope), or a guest asked for a rule (forbidden)' do
        before { user.update_columns(role: 'guest') }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'invalid input (validation_failed) or nothing could be saved (categorize_failed)' do
        let(:categorization) { { categorization: { category_id: SecureRandom.uuid, transaction_ids: [ transaction.id ] } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/transactions/categorize/matches' do
    get 'Preview what a rule text matches' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Returns the uncategorized transactions whose name contains the text as a group of their own.'
      produces 'application/json'
      parameter name: :grouping_key, in: :query, type: :string, required: true
      parameter name: :transaction_type, in: :query, required: true, schema: { type: :string, enum: %w[income expense] }

      let(:grouping_key) { 'Bakery' }
      let(:transaction_type) { 'expense' }

      response '200', 'matching transactions returned' do
        schema '$ref' => '#/components/schemas/CategorizationGroup'
        run_test!
      end

      response '422', 'invalid input (validation_failed)' do
        let(:transaction_type) { 'transfer' }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/transactions/categorize/undo' do
    post 'Take back a categorization' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Removes the category again, restores the protection from syncs as it was before, and deletes ' \
                  'the rule created along with it. What rules did to the transactions in the meantime stays.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :undo, in: :body, schema: {
        type: :object,
        required: %w[undo_token],
        properties: { undo_token: { type: :string } }
      }

      let(:undo_token) do
        categorizer = Transaction::QuickCategorizer.new(family, family.entries)
        snapshots = categorizer.categorize_uncategorized!([ transaction.id ], category)
        Transaction::CategorizationUndo.token_for(user: user, category: category, snapshots: snapshots)
      end
      let(:undo) { { undo_token: undo_token } }

      response '200', 'categorization taken back' do
        schema '$ref' => '#/components/schemas/CategorizationUndo'
        run_test!
      end

      response '422', 'the token has expired or belongs to another user (undo_expired), or nothing could be saved (undo_failed)' do
        let(:undo_token) { 'invalid' }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
