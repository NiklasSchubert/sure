# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/merchant_suggestions_controller_test.rb.
RSpec.describe 'API V1 Merchant Suggestions', type: :request do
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
      email: 'api-merchant-suggestions-user@example.com',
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

  let!(:rewe) { family.merchants.create!(name: 'Rewe', color: '#e99537') }
  let(:branch) { family.merchants.create!(name: 'REWE Berlin Mitte', color: '#e99537') }

  let!(:payment) do
    checking.entries.create!(
      name: 'REWE Berlin Mitte',
      date: Date.current,
      amount: 4.6,
      currency: 'USD',
      entryable: Transaction.new(merchant: branch)
    )
  end

  let(:answer) { { merchant_id: branch.id, suggested_id: rewe.id } }

  path '/api/v1/merchant_suggestions' do
    get 'List merchant suggestions' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Pairs of merchants that are probably the same: names that begin like a well-known brand, and names that ' \
                  'look alike. An answer is remembered, so nothing is asked twice.'
      produces 'application/json'

      response '200', 'merchant suggestions listed' do
        schema '$ref' => '#/components/schemas/MerchantSuggestionCollection'
        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { nil }
        run_test!
      end
    end
  end

  path '/api/v1/merchant_suggestions/merge' do
    post 'Merge the merchants of a suggestion' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Merges the merchant into the suggested one, or into target_id, which also declines the suggested one. ' \
                  'The rules of POST /api/v1/merchants/merge apply.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :answer, in: :body, required: true, schema: {
        allOf: [
          { '$ref' => '#/components/schemas/MerchantSuggestionAnswer' },
          {
            type: :object,
            properties: { target_id: { type: :string, format: :uuid, description: 'Another merchant the user chose instead' } }
          }
        ]
      }

      response '200', 'the merchant that stays' do
        schema '$ref' => '#/components/schemas/MerchantSuggestionMerchant'
        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { nil }
        run_test!
      end

      response '403', 'read-only key or guest' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        run_test!
      end

      response '404', 'one of the merchants not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:answer) { { merchant_id: SecureRandom.uuid, suggested_id: rewe.id } }
        run_test!
      end

      response '422', 'both merchants have the same bill' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        before do
          [ rewe, branch ].each do |merchant|
            family.recurring_transactions.create!(
              account: checking, merchant: merchant, amount: 4.6, currency: 'USD', expected_day_of_month: 1,
              last_occurrence_date: Date.current, next_expected_date: 1.month.from_now.to_date, status: 'active'
            )
          end
        end
        run_test!
      end
    end
  end

  path '/api/v1/merchant_suggestions/reject' do
    post 'Decline a merchant suggestion' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Remembers that the two are not the same merchant.'
      consumes 'application/json'
      parameter name: :answer, in: :body, required: true, schema: { '$ref' => '#/components/schemas/MerchantSuggestionAnswer' }

      response '204', 'declined' do
        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { nil }
        run_test!
      end

      response '403', 'read-only key or guest' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        run_test!
      end

      response '404', 'one of the merchants not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:answer) { { merchant_id: SecureRandom.uuid, suggested_id: rewe.id } }
        run_test!
      end
    end
  end

  path '/api/v1/merchant_matching' do
    patch 'Switch the recognition of brands' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Whether known spellings of a brand get the merchant the family has for it without asking. Turning it on ' \
                  'also matches existing transactions, in the background.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :setting, in: :body, required: true, schema: {
        type: :object,
        required: %w[auto_merge],
        properties: { auto_merge: { type: :boolean } }
      }
      let(:setting) { { auto_merge: false } }

      response '200', 'switched' do
        schema type: :object, required: %w[auto_merge], properties: { auto_merge: { type: :boolean } }
        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { nil }
        run_test!
      end

      response '403', 'read-only key or guest' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        run_test!
      end

      response '422', 'not true or false' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:setting) { { auto_merge: 'maybe' } }
        run_test!
      end
    end
  end
end
