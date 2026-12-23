# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/family_export_changes_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Family Export Changes', type: :request do
  let(:family) do
    Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y')
  end

  let(:user) do
    family.users.create!(
      email: 'api-export-changes-user@example.com',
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

  let(:family_export) { family.family_exports.create!(status: 'completed') }
  let(:lost_export) { family.family_exports.create!(status: 'processing', updated_at: 2.hours.ago) }
  let(:id) { family_export.id }

  path '/api/v1/family_exports/{id}' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    delete 'Delete a family export and its file' do
      tags 'Family Exports'
      security [ { apiKeyAuth: [] } ]
      description 'Requires a family admin.'
      produces 'application/json'

      response '204', 'export deleted' do
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'not a family admin' do
        before { family_export && user.update!(role: 'member') }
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

  path '/api/v1/family_exports/{id}/cancel' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    post 'Give up on a family export whose job was lost' do
      tags 'Family Exports'
      security [ { apiKeyAuth: [] } ]
      description 'Marks an export as failed that has made no progress for an hour. Requires a family admin.'
      produces 'application/json'

      response '200', 'export marked as failed' do
        let(:id) { lost_export.id }
        schema '$ref' => '#/components/schemas/FamilyExportResponse'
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

      response '409', 'the export is finished or may still finish' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
