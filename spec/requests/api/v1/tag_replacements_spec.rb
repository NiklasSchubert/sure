# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/tag_replacements_controller_test.rb.
RSpec.describe 'API V1 Tag Replacements', type: :request do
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
      email: 'api-tag-replacements-user@example.com',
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

  let!(:holiday) { family.tags.create!(name: 'Holiday', color: '#4da568') }
  let!(:travel) { family.tags.create!(name: 'Travel', color: '#6471eb') }

  path '/api/v1/tags/{tag_id}/replacement' do
    parameter name: :tag_id, in: :path, type: :string, description: 'ID of the tag to delete'

    let(:tag_id) { holiday.id }

    post 'Replace and delete a tag' do
      tags 'Tags'
      security [ { apiKeyAuth: [] } ]
      description 'Deletes the tag and gives everything that carries it the replacement instead. ' \
                  'To delete a tag without a replacement, use DELETE /api/v1/tags/{id}.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        '$ref' => '#/components/schemas/TagReplacementRequest'
      }

      let(:body) { { replacement_tag_id: travel.id } }

      response '204', 'tag replaced and deleted' do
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

      response '404', 'tag not found (error is not_found)' do
        let(:tag_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'missing or unknown replacement, the tag itself, or tags changed by another request; nothing is changed' do
        let(:body) { { replacement_tag_id: holiday.id } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
