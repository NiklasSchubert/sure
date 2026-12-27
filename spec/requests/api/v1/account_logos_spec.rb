# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/account_logos_controller_test.rb.
RSpec.describe 'API V1 Account Logo', type: :request do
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
      email: 'api-account-logos-user@example.com',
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
      accountable: Depository.create!
    )
  end

  let(:account_id) { account.id }

  path '/api/v1/accounts/{account_id}/logo' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    get 'Show the uploaded or picked logo of an account' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'The image itself. The logo url of an account points here when the server stores the logo.'
      produces 'image/png'

      response '200', 'image returned' do
        before do
          account.logo.attach(
            io: File.open(Rails.root.join('test/fixtures/files/square-placeholder.png')),
            filename: 'logo.png', content_type: 'image/png'
          )
        end

        metadata[:response][:content] = { 'image/png' => { schema: { type: :string, format: :binary } } }
        run_test!
      end

      response '404', 'no logo' do
        run_test!
      end
    end

    post 'Upload or pick the logo of an account' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'Send an image as file, or the choice of one of the candidates. For the owner and shares with full control. ' \
                  'Properties have no logo.'
      consumes 'multipart/form-data'
      produces 'application/json'
      parameter name: :file, in: :formData, required: false, schema: { type: :string, format: :binary },
                description: 'PNG, JPEG, GIF, WebP or ICO of at most 1 MB'
      parameter name: :choice, in: :formData, required: false, schema: { type: :string }

      response '200', 'logo changed' do
        let(:file) { Rack::Test::UploadedFile.new(Rails.root.join('test/fixtures/files/square-placeholder.png'), 'image/png') }
        let(:choice) { nil }
        schema '$ref' => '#/components/schemas/AccountDetails'
        run_test!
      end

      response '422', 'no image' do
        let(:file) { nil }
        let(:choice) { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    delete 'Remove the logo of an account' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'Goes back to the automatic logo.'
      produces 'application/json'

      response '200', 'logo removed' do
        schema '$ref' => '#/components/schemas/AccountDetails'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/accounts/{account_id}/logo/candidates' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    get 'Find logos for an account' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'Searches the icon services and app stores for the institution domain of the account, which can take some seconds. For the owner and shares with full control.'
      produces 'application/json'

      response '200', 'candidates returned' do
        schema '$ref' => '#/components/schemas/AccountLogoCandidates'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
