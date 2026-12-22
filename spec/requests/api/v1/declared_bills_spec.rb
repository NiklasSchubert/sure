# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/declared_bills_controller_test.rb.
RSpec.describe 'API V1 Declared Bills', type: :request do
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
      email: 'api-declared-bill-user@example.com',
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

  let(:recurring_transaction) do
    family.recurring_transactions.create!(
      account: account,
      name: 'Streaming Service',
      amount: 19.99,
      currency: 'USD',
      expected_day_of_month: 15,
      last_occurrence_date: Date.current - 30,
      next_expected_date: Date.current + 1,
      status: 'active',
      manual: true
    )
  end

  let(:id) { recurring_transaction.id }

  presets = %w[once monthly weekly biweekly semimonthly quarterly semiannual annual interval]
  shared_properties = {
    name: { type: :string },
    amount: { type: :string, description: 'Positive decimal with at most 4 decimal places; the sign for income is set by the server' },
    account_id: { type: :string, format: :uuid, nullable: true, description: 'An account the user can write to; blank for any account' },
    category_id: { type: :string, format: :uuid, nullable: true, description: 'Ignored for income' },
    payment_url: { type: :string, nullable: true, description: 'Only http and https are accepted; a bare host is stored as https.' },
    autopay: { type: :boolean },
    notes: { type: :string, nullable: true },
    bank_reference: { type: :string, nullable: true, description: 'Stable text from the payment note, 3 to 100 characters. Needs an account.' },
    reference_only: { type: :boolean, description: 'Match payments by the bank reference alone' },
    frequency_interval: { type: :integer, minimum: 1, maximum: 99, description: 'For interval' },
    frequency_interval_unit: { type: :string, enum: %w[weekly monthly yearly], description: 'For interval' }
  }.freeze

  path '/api/v1/declared_bills' do
    post 'Create a recurring bill or income' do
      tags 'Declared Bills'
      security [ { apiKeyAuth: [] } ]
      description 'Creates an active recurring transaction with a schedule. The first due date gives the ' \
                  'day, weekday and month the frequency needs.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        properties: {
          declared_bill: {
            type: :object,
            properties: shared_properties.merge(
              currency: { type: :string, description: "Defaults to the account's currency, then the family's" },
              first_due_on: { type: :string, format: :date },
              frequency_preset: { type: :string, enum: presets, default: 'monthly' },
              is_income: { type: :boolean, default: false }
            ),
            required: %w[name amount first_due_on]
          }
        },
        required: %w[declared_bill]
      }

      let(:body) do
        {
          declared_bill: {
            name: 'Rent', amount: '950.00', account_id: account.id,
            first_due_on: (Date.current + 5).iso8601, frequency_preset: 'monthly'
          }
        }
      end

      response '201', 'bill created' do
        schema '$ref' => '#/components/schemas/DeclaredBill'
        run_test!
      end

      response '400', 'declared_bill is missing' do
        let(:body) { {} }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, preview features off (feature_disabled) or recurring transactions off (recurring_disabled)' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'a field is invalid, or the bill already exists' do
        let(:body) { { declared_bill: { name: 'Rent', amount: '0', first_due_on: Date.current.iso8601 } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/declared_bills/{id}' do
    parameter name: :id, in: :path, type: :string, description: 'Recurring transaction ID'

    get 'Show a recurring bill or income for editing' do
      tags 'Declared Bills'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '200', 'bill found' do
        schema '$ref' => '#/components/schemas/DeclaredBill'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'preview features off (feature_disabled) or recurring transactions off (recurring_disabled)' do
        before { family.update!(recurring_transactions_disabled: true) }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'bill not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    patch 'Update a recurring bill or income' do
      tags 'Declared Bills'
      security [ { apiKeyAuth: [] } ]
      description 'Changes the given fields only. A new amount applies to what is due from now on. The currency ' \
                  'cannot change. A changed schedule is kept from automatic detection. The frequency_ details ' \
                  'need frequency_preset beside them.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        properties: {
          declared_bill: {
            type: :object,
            properties: shared_properties.merge(
              bill_type: { type: :string, enum: %w[bill subscription installment other], description: 'Fixed for income and transfers' },
              end_after_count: { type: :integer, nullable: true, minimum: 1, maximum: 600, description: 'Number of payments of an installment plan' },
              renews_on: { type: :string, format: :date, nullable: true },
              trial_ends_on: { type: :string, format: :date, nullable: true },
              cancelled_on: { type: :string, format: :date, nullable: true },
              frequency_preset: { type: :string, enum: [ *presets, 'custom' ], description: 'custom keeps the schedule as it is' },
              frequency_day_of_month: { type: :integer, minimum: -1, maximum: 31, description: '-1 means the last day of the month.' },
              frequency_second_day_of_month: { type: :integer, minimum: -1, maximum: 31, description: 'For semimonthly' },
              frequency_weekday: { type: :integer, minimum: 0, maximum: 6, description: '0 is Sunday. Needed for weekly and biweekly.' },
              frequency_month_of_year: { type: :integer, minimum: 1, maximum: 12, description: 'For annual and yearly intervals' },
              frequency_once_on: { type: :string, format: :date, description: 'For once. Fixed once the payment is recorded.' }
            )
          }
        },
        required: %w[declared_bill]
      }

      let(:body) { { declared_bill: { amount: '21.99', frequency_preset: 'weekly', frequency_weekday: 5 } } }

      response '200', 'bill updated' do
        schema '$ref' => '#/components/schemas/DeclaredBill'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, no write access to the account, preview features off or recurring transactions off' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'bill not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'a field is invalid; nothing is saved' do
        let(:body) { { declared_bill: { frequency_preset: 'weekly' } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    delete 'Delete a recurring bill or income' do
      tags 'Declared Bills'
      security [ { apiKeyAuth: [] } ]
      description 'Deletes a manual one. A detected one gets the status ended instead, so that detection ' \
                  'does not suggest it again.'
      produces 'application/json'

      response '200', 'bill deleted' do
        schema '$ref' => '#/components/schemas/SuccessMessage'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or no write access to the account' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'bill not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
