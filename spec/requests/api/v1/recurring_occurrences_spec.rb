# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/recurring_occurrences_controller_test.rb.
RSpec.describe 'API V1 Recurring Occurrences', type: :request do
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
      email: 'api-occurrences-user@example.com',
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
      manual: true
    )
  end

  let(:occurrence) { recurring_transaction.recurring_occurrences.open_status.order(:due_on).first }
  let(:id) { occurrence.id }

  path '/api/v1/recurring_occurrences' do
    get 'List the occurrences of the Bills overview' do
      tags 'Recurring Occurrences'
      security [ { apiKeyAuth: [] } ]
      description 'Open occurrences of bills due up to 90 days ahead, and those paid or skipped this month, ' \
                  'by effective due date. Needs preview features enabled for the user.'
      produces 'application/json'
      parameter name: :page, in: :query, type: :integer, required: false,
                description: 'Page number (default: 1)'
      parameter name: :per_page, in: :query, type: :integer, required: false,
                description: 'Items per page (default: 25, max: 100)'

      response '200', 'occurrences listed' do
        schema '$ref' => '#/components/schemas/RecurringOccurrenceCollection'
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
    end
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

    response '404', 'occurrence not found (error is record_not_found)' do
      let(:id) { SecureRandom.uuid }
      schema '$ref' => '#/components/schemas/ErrorResponse'
      run_test!
    end
  end

  path '/api/v1/recurring_occurrences/{id}/mark_paid' do
    parameter name: :id, in: :path, type: :string, description: 'Occurrence ID'

    post 'Mark an occurrence as paid' do
      tags 'Recurring Occurrences'
      security [ { apiKeyAuth: [] } ]
      description 'Records a payment without a transaction for what is left, and closes the occurrence.'
      produces 'application/json'

      response '200', 'marked as paid' do
        schema '$ref' => '#/components/schemas/RecurringOccurrence'
        run_test!
      end

      include_examples 'documented refusals'

      response '422', 'already closed (error is invalid_state)' do
        before { occurrence.skip! }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/recurring_occurrences/{id}/skip' do
    parameter name: :id, in: :path, type: :string, description: 'Occurrence ID'

    post 'Skip an occurrence' do
      tags 'Recurring Occurrences'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '200', 'skipped' do
        schema '$ref' => '#/components/schemas/RecurringOccurrence'
        run_test!
      end

      include_examples 'documented refusals'

      response '422', 'already closed (error is invalid_state)' do
        before { occurrence.skip! }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/recurring_occurrences/{id}/reopen' do
    parameter name: :id, in: :path, type: :string, description: 'Occurrence ID'

    post 'Reopen a paid or skipped occurrence' do
      tags 'Recurring Occurrences'
      security [ { apiKeyAuth: [] } ]
      description 'Payments stay on the occurrence, so one that was paid opens with nothing left to pay unless ' \
                  'discard_payment_id names the payment mark_paid recorded. The expected amount stays too, unless ' \
                  'restore_amount is true.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: false, schema: {
        type: :object,
        properties: {
          discard_payment_id: {
            type: :string,
            format: :uuid,
            nullable: true,
            description: 'A payment without a transaction to remove along with reopening, from recorded_payment_id. ' \
                         'Any other id is ignored.'
          },
          restore_amount: {
            type: :boolean,
            description: 'Lets the occurrence follow the amount of its bill again, which marking paid and skipping end. ' \
                         'To undo either, send true if amount_overridden was false before.'
          }
        }
      }

      let(:body) { {} }

      response '200', 'reopened' do
        before { occurrence.skip! }
        schema '$ref' => '#/components/schemas/RecurringOccurrence'
        run_test!
      end

      include_examples 'documented refusals'

      response '422', 'already open (error is invalid_state)' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/recurring_occurrences/{id}/snooze' do
    parameter name: :id, in: :path, type: :string, description: 'Occurrence ID'

    patch 'Snooze an occurrence' do
      tags 'Recurring Occurrences'
      security [ { apiKeyAuth: [] } ]
      description 'Moves the effective due date without changing the schedule. A date up to due_on ends the snooze.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[until],
        properties: { until: { type: :string, format: :date } }
      }

      let(:body) { { until: (occurrence.due_on + 7).iso8601 } }

      response '200', 'snoozed' do
        schema '$ref' => '#/components/schemas/RecurringOccurrence'
        run_test!
      end

      include_examples 'documented refusals'

      response '422', 'invalid date (validation_failed), or already closed (invalid_state)' do
        let(:body) { { until: 'soon' } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/recurring_occurrences/{id}/override_amount' do
    parameter name: :id, in: :path, type: :string, description: 'Occurrence ID'

    patch 'Change the expected amount of one occurrence' do
      tags 'Recurring Occurrences'
      security [ { apiKeyAuth: [] } ]
      description 'The bill and its other occurrences keep their amount.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[amount],
        properties: {
          amount: { type: :number, minimum: 0, description: 'In major units of the currency of the occurrence' }
        }
      }

      let(:body) { { amount: 92.5 } }

      response '200', 'amount changed' do
        schema '$ref' => '#/components/schemas/RecurringOccurrence'
        run_test!
      end

      include_examples 'documented refusals'

      response '422', 'blank or invalid amount (validation_failed), or already closed (invalid_state)' do
        let(:body) { { amount: nil } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
