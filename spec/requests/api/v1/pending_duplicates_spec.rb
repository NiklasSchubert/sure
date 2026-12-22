# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/pending_duplicates_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Transaction Pending Duplicate', type: :request do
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
      email: 'api-pending-duplicate-user@example.com',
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

  let!(:booking) do
    checking.entries.create!(
      name: 'RESTAURANT INC',
      date: Date.current,
      amount: 46,
      currency: 'USD',
      entryable: Transaction.new
    ).transaction
  end

  let(:suggestion) { { 'potential_posted_match' => { 'entry_id' => booking.entry.id } } }

  let!(:hold) do
    checking.entries.create!(
      name: 'Restaurant hold',
      date: 2.days.ago.to_date,
      amount: 40,
      currency: 'USD',
      entryable: Transaction.new(extra: { 'simplefin' => { 'pending' => true } }.merge(suggestion))
    ).transaction
  end

  let(:transaction_id) { hold.id }

  path '/api/v1/transactions/{transaction_id}/pending_duplicate' do
    parameter name: :transaction_id, in: :path, type: :string, description: 'ID of the pending transaction'

    get 'List what a pending transaction could be merged with' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Returns the posted transaction the pending one has probably been booked as, if ' \
                  'there is a suggestion, and a page of posted transactions to choose from instead.'
      produces 'application/json'
      parameter name: :page, in: :query, type: :integer, required: false, description: 'Page of the candidates (default: 1)'
      parameter name: :per_page, in: :query, type: :integer, required: false, description: 'Candidates per page (default: 25, max: 100)'

      response '200', 'suggestion and candidates returned' do
        schema '$ref' => '#/components/schemas/PendingDuplicate'
        run_test!
      end

      response '404', 'transaction not found' do
        let(:transaction_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    post 'Merge a pending transaction into its posted one' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Deletes the pending transaction and returns the posted one, which keeps its name, ' \
                  'amount and merchant. It takes over notes, tags and attachments, and also date and ' \
                  'category unless it is protected from sync, for example because the user edited it. ' \
                  'A transfer the pending transaction belongs to is deleted with its fee transactions. ' \
                  'A repeated request answers 404, as the pending transaction is gone.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :pending_duplicate, in: :body, schema: { '$ref' => '#/components/schemas/PendingDuplicateMergeRequest' }

      let(:pending_duplicate) { { pending_duplicate: { posted_transaction_id: booking.id } } }

      response '200', 'transactions merged' do
        schema '$ref' => '#/components/schemas/Transaction'
        run_test!
      end

      response '404', 'pending transaction not found' do
        let(:transaction_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'no or no eligible posted transaction given (validation_failed, invalid_posted_transaction), ' \
                      'the transaction is not pending (not_pending), or the merge was refused (merge_failed)' do
        let(:pending_duplicate) { { pending_duplicate: { posted_transaction_id: SecureRandom.uuid } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    delete 'Dismiss the suggested posted transaction' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Keeps both transactions and returns the pending one. The suggestion does not come back.'
      produces 'application/json'

      response '200', 'suggestion dismissed' do
        schema '$ref' => '#/components/schemas/Transaction'
        run_test!
      end

      response '422', 'there is no suggestion (no_suggestion) or it could not be dismissed (dismiss_failed)' do
        let(:suggestion) { {} }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
