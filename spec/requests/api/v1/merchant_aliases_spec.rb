# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/merchant_aliases_controller_test.rb.
RSpec.describe 'API V1 Merchant Aliases', type: :request do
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
      email: 'api-merchant-aliases-user@example.com',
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

  let(:bakery) { family.merchants.create!(name: 'Bakery', color: '#e99537') }

  let!(:payment) do
    checking.entries.create!(
      name: 'BAKERY 0815',
      date: Date.current,
      amount: 4.6,
      currency: 'USD',
      entryable: Transaction.new
    ).transaction
  end

  let!(:bakery_alias) do
    family.merchant_aliases.create!(match_kind: 'contains', name: 'bakery', merchant: bakery, origin: 'user')
  end

  path '/api/v1/merchant_aliases' do
    get 'List merchant aliases' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Names that stand for a merchant of the family, by merchant. A sync, or the AI, that reports such a ' \
                  'name assigns that merchant instead. An exact name wins over the start of one, that over a part, and the ' \
                  'longer text over the shorter; two as good for different merchants assign none. Every merge of merchants adds one per source.'
      produces 'application/json'

      response '200', 'merchant aliases listed' do
        schema '$ref' => '#/components/schemas/MerchantAliasCollection'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    post 'Create a merchant alias' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Applies to new transactions only. See existing_transactions for the others. Recurring transactions ' \
                  'stay with their merchant and still find the payments.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        '$ref' => '#/components/schemas/MerchantAliasWriteRequest'
      }

      let(:body) { { merchant_alias: { match_kind: 'starts_with', name: 'Corner Bakery', merchant_id: bakery.id } } }

      response '201', 'merchant alias created' do
        schema '$ref' => '#/components/schemas/MerchantAlias'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or guest user' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'name missing, too short or taken, unknown match_kind or merchant; nothing is changed' do
        let(:body) { { merchant_alias: { match_kind: 'contains', name: 'BAKERY', merchant_id: bakery.id } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/merchant_aliases/{id}' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Merchant alias ID'

    let(:id) { bakery_alias.id }

    patch 'Update a merchant alias' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Changes the attributes that are sent. Its origin becomes user.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        '$ref' => '#/components/schemas/MerchantAliasWriteRequest'
      }

      let(:body) { { merchant_alias: { name: 'bakeries' } } }

      response '200', 'merchant alias updated' do
        schema '$ref' => '#/components/schemas/MerchantAlias'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or guest user' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'merchant alias not found (error is not_found)' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'name missing, too short or taken, unknown match_kind or merchant; nothing is changed' do
        let(:body) { { merchant_alias: { name: '' } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    delete 'Delete a merchant alias' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Stops future matches. Transactions it matched keep their merchant unless undo is true.'
      produces 'application/json'
      parameter name: :undo, in: :query, type: :boolean, required: false,
                description: 'Also gives matched transactions their previous merchants back'

      response '204', 'merchant alias deleted' do
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or guest user' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'merchant alias not found (error is not_found)' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/merchant_aliases/{merchant_alias_id}/existing_transactions' do
    parameter name: :merchant_alias_id, in: :path, type: :string, required: true, description: 'Merchant alias ID'

    let(:merchant_alias_id) { bakery_alias.id }

    get 'Preview what a merchant alias changes' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Only transactions whose merchant the user may change, without those whose merchant a person or a rule set.'
      produces 'application/json'

      response '200', 'preview' do
        schema '$ref' => '#/components/schemas/MerchantAliasPreview'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'guest user' do
        before { user.update!(role: 'guest') }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'merchant alias not found (error is not_found)' do
        let(:merchant_alias_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    post 'Apply a merchant alias to existing transactions' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Changes the transactions of the preview.'
      produces 'application/json'

      response '200', 'applied' do
        schema '$ref' => '#/components/schemas/MerchantAliasChange'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or guest user' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'merchant alias not found (error is not_found)' do
        let(:merchant_alias_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    delete 'Undo the matches of a merchant alias' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Gives transactions that still have the matched merchant their original one back, or none when it no longer exists. ' \
                  'They are not matched again on their own.'
      produces 'application/json'

      response '200', 'undone' do
        schema '$ref' => '#/components/schemas/MerchantAliasChange'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or guest user' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'merchant alias not found (error is not_found)' do
        let(:merchant_alias_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/transactions/{transaction_id}/merchant_match' do
    parameter name: :transaction_id, in: :path, type: :string, required: true, description: 'Transaction ID'

    let(:transaction_id) { payment.id }

    get 'Tell why a transaction has its merchant' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'merchant_match is null unless the merchant was matched automatically and is still the same.'
      produces 'application/json'

      before { bakery_alias.existing_transactions(user).apply! }

      response '200', 'merchant match' do
        schema '$ref' => '#/components/schemas/TransactionMerchantMatch'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'transaction not found' do
        let(:transaction_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    delete 'Undo the automatic match of a transaction' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Gives the previous merchant back, or none when it no longer exists, and keeps syncs, rules and the AI from changing it again.'
      produces 'application/json'

      before { bakery_alias.existing_transactions(user).apply! }

      response '200', 'undone, answers with the transaction' do
        schema '$ref' => '#/components/schemas/Transaction'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or an account the user may not annotate' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'transaction not found' do
        let(:transaction_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'no automatic match to undo (error is no_match)' do
        before { bakery_alias.undo_and_destroy!(user) }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
