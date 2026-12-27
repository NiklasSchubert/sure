# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/import_changes_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Import Changes', type: :request do
  let(:family) do
    Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y')
  end

  let(:user) do
    family.users.create!(
      email: 'api-import-changes-user@example.com',
      password: 'password123',
      password_confirmation: 'password123',
      role: 'admin'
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

  let(:account) do
    Account.create!(
      family: family,
      owner: user,
      name: 'Checking Account',
      balance: 1000,
      currency: 'USD',
      accountable: Depository.new
    )
  end

  let(:content) { "date,amount,category\n2024-05-15,-45.99,Groceries\n" }
  let(:import) do
    setup = Import::Setup.start!(family: family, type: 'TransactionImport', content: content, account: account)
    setup.configure!(
      'date_col_label' => 'date', 'amount_col_label' => 'amount', 'category_col_label' => 'category', 'date_format' => '%Y-%m-%d',
      'number_format' => '1,234.56', 'amount_type_strategy' => 'signed_amount', 'signage_convention' => 'inflows_positive'
    )
    setup.import
  end
  let(:id) { import.id }

  path '/api/v1/imports/{id}/overview' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    get 'Show an import of any kind with what the caller can do' do
      tags 'Imports'
      security [ { apiKeyAuth: [] } ]
      description 'Its state, what publishing will create, and the result.'
      produces 'application/json'

      response '200', 'import shown' do
        schema '$ref' => '#/components/schemas/AutomaticImportResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/imports/{id}/publish' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    post 'Publish an import that was set up' do
      tags 'Imports'
      security [ { apiKeyAuth: [] } ]
      description 'Runs in the background. Repeating the request does not import anything twice.'
      produces 'application/json'

      response '202', 'import queued, or already published' do
        schema '$ref' => '#/components/schemas/AutomaticImportResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'no write access to an account of the import, or a guest whose import brings new categories or tags' do
        before { import && user.update!(role: 'guest') }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'choices are open. error is one of not_publishable, too_many_rows, unsupported_type' do
        let(:id) { family.imports.create!(type: 'TransactionImport').id }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/imports/{id}/revert' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    post 'Undo a finished import' do
      tags 'Imports'
      security [ { apiKeyAuth: [] } ]
      description 'Removes what it added, in the background. The rows stay, to be published again or deleted.'
      produces 'application/json'

      response '202', 'undoing it was queued' do
        before { import.update!(status: :complete) }
        schema '$ref' => '#/components/schemas/AutomaticImportResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'no write access to an account of the import' do
        let(:import) { family.imports.create!(type: 'CategoryImport') }
        before { import && user.update!(role: 'guest') }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '409', 'the import is not finished' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/imports/{id}/cancel' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    post 'Give up on an import whose background job got lost' do
      tags 'Imports'
      security [ { apiKeyAuth: [] } ]
      description 'Only once nothing has happened for an hour. It can be tried again then.'
      produces 'application/json'

      response '200', 'import marked as failed' do
        before { import.update_columns(status: 'importing', updated_at: 2.hours.ago) }
        schema '$ref' => '#/components/schemas/AutomaticImportResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '409', 'the import is still running' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/imports/{id}' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    delete 'Delete an import that is not finished' do
      tags 'Imports'
      security [ { apiKeyAuth: [] } ]
      description 'Also deletes what an import that failed late had added.'
      produces 'application/json'

      response '204', 'import deleted' do
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '409', 'the import is finished or running' do
        before { import.update!(status: :complete) }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
