# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/recurring_suggestions_controller_test.rb.
RSpec.describe 'API V1 Recurring Suggestions', type: :request do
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
      email: 'api-suggestions-user@example.com',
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
      status: 'suggested',
      occurrence_count: 3,
      manual: false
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

    response '404', 'suggestion not found (error is record_not_found)' do
      let(:id) { SecureRandom.uuid }
      schema '$ref' => '#/components/schemas/ErrorResponse'
      run_test!
    end
  end

  path '/api/v1/recurring_suggestions' do
    get 'List detected bills and income that nobody reviewed yet' do
      tags 'Recurring Suggestions'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'
      parameter name: :page, in: :query, type: :integer, required: false,
                description: 'Page number (default: 1)'
      parameter name: :per_page, in: :query, type: :integer, required: false,
                description: 'Items per page (default: 25, max: 100)'

      response '200', 'suggestions listed' do
        schema '$ref' => '#/components/schemas/RecurringSuggestionCollection'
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

  path '/api/v1/recurring_suggestions/{id}/confirm' do
    parameter name: :id, in: :path, type: :string, description: 'Recurring transaction ID'

    post 'Confirm a suggestion' do
      tags 'Recurring Suggestions'
      security [ { apiKeyAuth: [] } ]
      description 'Makes it an active bill or income and links the payments it already had.'
      produces 'application/json'

      let(:id) { recurring_transaction.id }

      response '200', 'confirmed' do
        schema '$ref' => '#/components/schemas/RecurringSuggestion'
        run_test!
      end

      include_examples 'documented refusals'

      response '422', 'not a suggestion any more (error is invalid_state)' do
        before { recurring_transaction.update!(status: 'ended') }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/recurring_suggestions/{id}/dismiss' do
    parameter name: :id, in: :path, type: :string, description: 'Recurring transaction ID'

    post 'Dismiss a suggestion' do
      tags 'Recurring Suggestions'
      security [ { apiKeyAuth: [] } ]
      description 'Ends it. The pattern is not suggested again.'
      produces 'application/json'

      let(:id) { recurring_transaction.id }

      response '200', 'dismissed' do
        schema '$ref' => '#/components/schemas/RecurringSuggestion'
        run_test!
      end

      include_examples 'documented refusals'

      response '422', 'not a suggestion any more (error is invalid_state)' do
        before { recurring_transaction.update!(status: 'ended') }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
