# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/recurring_payments_controller_test.rb and
# test/controllers/api/v1/recurring_payment_candidates_controller_test.rb.
RSpec.describe 'API V1 Recurring Payments', type: :request do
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
      email: 'api-payments-user@example.com',
      password: 'password123',
      password_confirmation: 'password123',
      preferences: { 'preview_features_enabled' => true }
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

  let(:read_only_api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.create!(
      user: user,
      name: 'Read Only Docs Key',
      key: key,
      scopes: %w[read],
      source: 'mobile'
    )
  end

  let(:'X-Api-Key') { api_key.plain_key }

  let(:account) do
    Account.create!(
      family: family,
      owner: user,
      name: 'Checking Account',
      balance: 1000,
      currency: 'USD',
      accountable: Depository.create!
    )
  end

  let!(:recurring_transaction) do
    family.recurring_transactions.create!(
      account: account,
      name: 'Electricity',
      amount: 80,
      currency: 'USD',
      expected_day_of_month: 15,
      last_occurrence_date: 1.month.ago.to_date,
      next_expected_date: Date.current,
      status: 'active',
      occurrence_count: 3,
      manual: true
    )
  end

  let(:occurrence) { recurring_transaction.recurring_occurrences.open_status.order(:due_on).first }

  let(:entry) do
    account.entries.create!(
      name: 'Electricity',
      date: Date.current,
      amount: 80,
      currency: 'USD',
      entryable: Transaction.new
    )
  end

  let(:suggestion) do
    RecurringTransaction::Allocator.new(occurrence).allocate_matched!(
      entry: entry, state: 'suggested', confidence: 0.7, signals: { name: 0.35, amount: 0.3 }
    )
  end

  shared_examples 'documented refusals' do
    response '401', 'unauthorized' do
      let(:'X-Api-Key') { nil }
      schema '$ref' => '#/components/schemas/ErrorResponse'
      run_test!
    end

    response '403', 'read-only key, no write access to the account, or bills switched off' do
      let(:'X-Api-Key') { read_only_api_key.plain_key }
      schema '$ref' => '#/components/schemas/ErrorResponse'
      run_test!
    end

    response '404', 'payment not found (error is record_not_found)' do
      let(:id) { SecureRandom.uuid }
      schema '$ref' => '#/components/schemas/ErrorResponse'
      run_test!
    end
  end

  path '/api/v1/recurring_occurrences/{id}/payment_candidates' do
    parameter name: :id, in: :path, type: :string, description: 'Occurrence ID'

    get 'List transactions that could be the payment' do
      tags 'Recurring Payments'
      security [ { apiKeyAuth: [] } ]
      description 'Transactions of the account of the bill, or of every visible account when it has none, in its currency and ' \
                  'direction. Those the matcher recognizes come first.'
      produces 'application/json'
      parameter name: :q, in: :query, type: :string, required: false,
                description: 'Searches names and notes regardless of the date'

      let(:id) { occurrence.id }

      response '200', 'candidates listed' do
        before { entry }
        schema '$ref' => '#/components/schemas/RecurringPaymentCandidates'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'preview features off (feature_disabled), or switched off for the family (recurring_disabled)' do
        before { family.update!(recurring_transactions_disabled: true) }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'occurrence not found (error is record_not_found)' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/recurring_occurrences/{id}/payments' do
    parameter name: :id, in: :path, type: :string, description: 'Occurrence ID'

    post 'Record a payment' do
      tags 'Recurring Payments'
      security [ { apiKeyAuth: [] } ]
      description 'Links a transaction, or records a payment without one. The occurrence closes once its payments cover it. ' \
                  'A linked transaction without a category gets the one of the bill if the caller may annotate it.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        properties: {
          transaction_id: { type: :string, format: :uuid, nullable: true },
          amount: {
            type: :number,
            nullable: true,
            description: 'In major units of the currency of the occurrence. Required without a transaction; with one it ' \
                         'defaults to what the transaction can cover.'
          },
          paid_on: {
            type: :string,
            format: :date,
            nullable: true,
            description: 'Defaults to the date of the transaction, or today.'
          }
        }
      }

      let(:id) { occurrence.id }
      let(:body) { { transaction_id: entry.entryable_id } }

      response '201', 'payment recorded' do
        schema '$ref' => '#/components/schemas/RecurringOccurrence'
        run_test!
      end

      include_examples 'documented refusals'

      response '422', 'invalid amount or date (validation_failed), already closed (invalid_state), no such transaction ' \
                      '(transaction_not_found), or one that cannot pay it (already_allocated, entry_exhausted, ' \
                      'split_counterpart_allocated, over_allocation, missing_rate)' do
        let(:body) { { transaction_id: entry.entryable_id, amount: 100 } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/recurring_payments/{id}' do
    parameter name: :id, in: :path, type: :string, description: 'Payment ID'

    delete 'Unlink a payment' do
      tags 'Recurring Payments'
      security [ { apiKeyAuth: [] } ]
      description 'Removes the payment but not its transaction, which keeps its category. Reopens an occurrence that its payments ' \
                  'had closed; one marked paid by a user stays closed.'
      produces 'application/json'

      let(:id) { suggestion.id }

      response '200', 'unlinked' do
        schema '$ref' => '#/components/schemas/RecurringOccurrence'
        run_test!
      end

      include_examples 'documented refusals'
    end
  end

  path '/api/v1/recurring_payments/{id}/confirm' do
    parameter name: :id, in: :path, type: :string, description: 'Payment ID'

    post 'Confirm a suggested payment' do
      tags 'Recurring Payments'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      let(:id) { suggestion.id }

      response '200', 'confirmed' do
        schema '$ref' => '#/components/schemas/RecurringOccurrence'
        run_test!
      end

      include_examples 'documented refusals'

      response '422', 'not a suggestion any more, or the bill was skipped (error is invalid_state)' do
        before { suggestion.update!(state: 'confirmed') }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/recurring_payments/{id}/reject' do
    parameter name: :id, in: :path, type: :string, description: 'Payment ID'

    post 'Reject a suggested payment' do
      tags 'Recurring Payments'
      security [ { apiKeyAuth: [] } ]
      description 'The transaction is not suggested for this bill again.'
      produces 'application/json'

      let(:id) { suggestion.id }

      response '200', 'rejected' do
        schema '$ref' => '#/components/schemas/RecurringOccurrence'
        run_test!
      end

      include_examples 'documented refusals'

      response '422', 'not a suggestion any more (error is invalid_state)' do
        before { suggestion.update!(state: 'confirmed') }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
