# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/account_forms_controller_test.rb.
RSpec.describe 'API V1 Account Form', type: :request do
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
      email: 'api-account-forms-user@example.com',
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

  path '/api/v1/account_form' do
    get 'List the choices of the account forms' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'The account types with their subtypes, the currencies and the other choices for creating and changing accounts.'
      produces 'application/json'
      parameter name: :locale, in: :query, required: false, schema: { type: :string },
                description: 'Language of the labels, such as de. Without it Accept-Language decides.'

      response '200', 'choices returned' do
        schema '$ref' => '#/components/schemas/AccountForm'
        run_test!
      end
    end
  end
end
