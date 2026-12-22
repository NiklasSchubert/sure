# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/sync_presences_controller_test.rb.
RSpec.describe 'API V1 Sync Presence', type: :request do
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
      email: 'api-sync-presence-user@example.com',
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

  let(:body) { { force: false } }

  path '/api/v1/sync/presence' do
    post 'Report that the user is present and sync their banks' do
      tags 'Syncs'
      security [ { apiKeyAuth: [] } ]
      description 'Starts a family sync whose Enable Banking fetches carry the IP address and ' \
                  'user agent of this request, so the banks count them as made by the user. ' \
                  'At most one sync starts every 30 minutes, or every 2 minutes with force. ' \
                  'Nothing is started when the fetches could not be made on the user\'s behalf.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: false, schema: {
        type: :object,
        properties: {
          force: { type: :boolean, default: false, description: 'The user asked for the sync, for example by pulling to refresh.' }
        }
      }

      response '202', 'sync started' do
        schema '$ref' => '#/components/schemas/PresenceSyncResult'
        run_test! skip: 'Documentation only; behavior covered by Minitest'
      end

      response '200', 'no sync started: the last one is fresh, or none is available' do
        schema '$ref' => '#/components/schemas/PresenceSyncResult'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
