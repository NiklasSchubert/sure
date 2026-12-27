# frozen_string_literal: true

require 'rails_helper'

RSpec.configure do |config|
  config.openapi_root = Rails.root.join('docs', 'api').to_s
  reset_count_keys = Family::FinancialDataReset::STATUS_COUNT_KEYS.map(&:to_s)
  budget_owner_schema = {
    type: :object,
    nullable: true,
    description: 'Null for the household budget. For a personal budget, the family member it belongs to: ' \
                 'the caller, or a member who shared their budget with the caller.',
    required: %w[id name],
    properties: {
      id: { type: :string, format: :uuid },
      name: { type: :string }
    }
  }

  config.openapi_specs = {
    'openapi.yaml' => {
      openapi: '3.0.3',
      info: {
        title: 'Sure API',
        version: 'v1',
        description: 'OpenAPI documentation generated from executable request specs.'
      },
      servers: [
        {
          url: 'https://app.sure.am',
          description: 'Production'
        },
        {
          url: 'http://localhost:3000',
          description: 'Local development'
        }
      ],
      components: {
        securitySchemes: {
          apiKeyAuth: {
            type: :apiKey,
            name: 'X-Api-Key',
            in: :header,
            description: 'API key for authentication. Generate one from your account settings.'
          },
          financekitPublisher: {
            type: :http,
            scheme: :bearer,
            bearerFormat: 'opaque publisher credential',
            description: 'Revocable credential restricted to one FinanceKit publisher upload URL.'
          },
          oauth2: {
            type: :oauth2,
            flows: {
              authorizationCode: {
                authorizationUrl: '/oauth/authorize',
                tokenUrl: '/oauth/token',
                scopes: {
                  read: 'Read access',
                  read_write: 'Read and write access'
                }
              }
            }
          }
        },
        schemas: {
          Version: {
            type: :object,
            additionalProperties: false,
            required: %w[version commit_sha],
            properties: {
              version: { type: :string, description: 'Running Sure version, without a v prefix.' },
              commit_sha: { type: :string, nullable: true, description: 'Build commit SHA, or null when unavailable.' }
            }
          },
          SplitRequest: {
            type: :object,
            required: %w[split],
            properties: {
              split: {
                type: :object,
                required: %w[splits],
                properties: {
                  splits: {
                    type: :array,
                    minItems: 1,
                    description: 'Child transactions. Amounts must sum exactly to the parent amount.',
                    items: {
                      type: :object,
                      required: %w[amount],
                      properties: {
                        name: { type: :string, nullable: true, description: 'Defaults to the parent name when omitted' },
                        amount: { type: :string, description: 'Same sign convention as the transaction amount' },
                        category_id: { type: :string, nullable: true },
                        merchant_id: { type: :string, nullable: true, description: "Omitted or null, the child takes the parent's merchant" },
                        tag_ids: { type: :array, items: { type: :string }, nullable: true, description: 'No tags when omitted' },
                        excluded: { type: :boolean, nullable: true }
                      }
                    }
                  }
                }
              }
            }
          },
          Split: {
            type: :object,
            required: %w[transaction_id amount amount_decimal amount_cents currency children],
            properties: {
              transaction_id: { type: :string },
              amount: { type: :string, description: 'Formatted parent amount, rounded for display' },
              amount_decimal: { type: :string, description: 'Exact stored amount; children must sum to this' },
              amount_cents: { type: :integer, description: 'Absolute amount in minor units' },
              currency: { type: :string },
              children: { type: :array, items: { '$ref' => '#/components/schemas/SplitChild' } }
            }
          },
          SplitChild: {
            allOf: [
              { '$ref' => '#/components/schemas/Transaction' },
              {
                type: :object,
                required: %w[amount_decimal excluded],
                properties: {
                  amount_decimal: { type: :string, description: 'Exact stored amount; send this back when replacing the split' },
                  excluded: { type: :boolean, description: 'Whether this child is excluded from totals' }
                }
              }
            ]
          },
          Pagination: {
            type: :object,
            required: %w[page per_page total_count total_pages],
            properties: {
              page: { type: :integer, minimum: 1 },
              per_page: { type: :integer, minimum: 1 },
              total_count: { type: :integer, minimum: 0 },
              total_pages: { type: :integer, minimum: 0 }
            }
          },
          AccountStatementAccount: {
            type: :object,
            required: %w[id name currency],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              currency: { type: :string }
            }
          },
          AccountStatement: {
            type: :object,
            required: %w[id filename content_type byte_size content_sha256 review_status created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              filename: { type: :string },
              content_type: { type: :string },
              byte_size: { type: :integer, minimum: 1 },
              content_sha256: { type: :string, description: 'SHA-256 of the file (lowercase hex); the vault stores each file once per family' },
              review_status: { type: :string, enum: %w[unmatched linked rejected] },
              period_start_on: { type: :string, format: :date, nullable: true },
              period_end_on: { type: :string, format: :date, nullable: true },
              currency: { type: :string, nullable: true },
              opening_balance: { type: :string, nullable: true },
              closing_balance: { type: :string, nullable: true },
              institution_name_hint: { type: :string, nullable: true },
              account_name_hint: { type: :string, nullable: true },
              account_last4_hint: { type: :string, nullable: true },
              manageable: { type: :boolean, description: 'Whether the caller may edit, link and delete the statement' },
              account: {
                allOf: [ { '$ref' => '#/components/schemas/AccountStatementAccount' } ],
                nullable: true,
                description: 'Account the statement is linked to'
              },
              suggested_account: {
                allOf: [ { '$ref' => '#/components/schemas/AccountStatementAccount' } ],
                nullable: true,
                description: 'Account the vault suggests for an unlinked statement; linking it is confirmed in the app'
              },
              match_confidence: { type: :number, nullable: true, minimum: 0, maximum: 1 },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          AccountStatementResponse: {
            type: :object,
            required: %w[data meta],
            properties: {
              data: { '$ref' => '#/components/schemas/AccountStatement' },
              meta: {
                type: :object,
                required: %w[duplicate],
                properties: {
                  duplicate: { type: :boolean, description: 'True when the uploaded file was already in the vault; the existing statement is returned and nothing is created' }
                }
              }
            }
          },
          AccountStatementReconciliationResponse: {
            type: :object,
            required: %w[data],
            properties: {
              data: {
                type: :object,
                required: %w[currency checks],
                properties: {
                  currency: { type: :string },
                  checks: {
                    type: :array,
                    description: 'Empty without a linked account, a period, a balance on the statement or one of the account for these days',
                    items: {
                      type: :object,
                      required: %w[key matched statement_amount ledger_amount difference],
                      properties: {
                        key: { type: :string, enum: %w[opening_balance closing_balance period_movement] },
                        matched: { type: :boolean },
                        statement_amount: { type: :string },
                        ledger_amount: { type: :string },
                        difference: { type: :string }
                      }
                    }
                  }
                }
              }
            }
          },
          AccountStatementCollection: {
            type: :object,
            required: %w[data meta],
            properties: {
              data: {
                type: :array,
                maxItems: 100,
                items: { '$ref' => '#/components/schemas/AccountStatement' }
              },
              meta: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          FamilyExportFile: {
            type: :object,
            required: %w[attached],
            properties: {
              attached: { type: :boolean },
              byte_size: { type: :integer, nullable: true, minimum: 0 },
              content_type: { type: :string, nullable: true }
            }
          },
          FamilyExport: {
            type: :object,
            required: %w[id status filename downloadable file created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              status: { type: :string, enum: %w[pending processing completed failed] },
              filename: { type: :string },
              downloadable: { type: :boolean },
              download_path: { type: :string, nullable: true },
              file: { '$ref' => '#/components/schemas/FamilyExportFile' },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          FamilyExportResponse: {
            type: :object,
            required: %w[data],
            properties: {
              data: { '$ref' => '#/components/schemas/FamilyExport' }
            }
          },
          FamilyExportCollection: {
            type: :object,
            required: %w[data meta],
            properties: {
              data: {
                type: :array,
                maxItems: 100,
                items: { '$ref' => '#/components/schemas/FamilyExport' }
              },
              meta: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          AutomaticImportMoney: {
            type: :object,
            required: %w[amount currency formatted],
            properties: {
              amount: { type: :string },
              currency: { type: :string },
              formatted: { type: :string }
            }
          },
          AutomaticImportPreview: {
            type: :object,
            required: %w[start_date end_date totals accounts updated_transactions_count doubled_transactions_count new_categories new_tags sample_transactions],
            properties: {
              start_date: { type: :string, format: :date },
              end_date: { type: :string, format: :date },
              totals: {
                type: :array,
                description: 'One entry per currency',
                items: {
                  type: :object,
                  required: %w[income expenses],
                  properties: {
                    income: { '$ref' => '#/components/schemas/AutomaticImportMoney' },
                    expenses: { '$ref' => '#/components/schemas/AutomaticImportMoney' }
                  }
                }
              },
              accounts: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[id name hidden transactions_count],
                  properties: {
                    id: { type: :string, format: :uuid, nullable: true, description: 'Null for an account the import creates and for a hidden one' },
                    name: { type: :string, nullable: true },
                    hidden: { type: :boolean, description: 'Whether the caller has no access to the account. It is named as in the file, and its transactions are not compared' },
                    transactions_count: { type: :integer, minimum: 1 }
                  }
                }
              },
              updated_transactions_count: { type: :integer, minimum: 0, description: 'Rows merged into a transaction that is already there' },
              doubled_transactions_count: {
                type: :integer,
                minimum: 0,
                description: 'Rows added a second time, because the transaction that is already there was synced from a provider or belongs to a split'
              },
              new_categories: { type: :array, items: { type: :string }, description: 'Names of the categories the import creates' },
              new_tags: { type: :array, items: { type: :string }, description: 'Names of the tags the import creates' },
              sample_transactions: {
                type: :array,
                maxItems: 5,
                items: {
                  type: :object,
                  required: %w[date name amount income],
                  properties: {
                    date: { type: :string, format: :date },
                    name: { type: :string },
                    amount: { '$ref' => '#/components/schemas/AutomaticImportMoney' },
                    income: { type: :boolean },
                    account_name: { type: :string, nullable: true },
                    category_name: { type: :string, nullable: true }
                  }
                }
              }
            }
          },
          AutomaticImport: {
            type: :object,
            required: %w[id type status created_at transactions_count publishable data_committed supported permissions],
            properties: {
              id: { type: :string, format: :uuid },
              type: { type: :string },
              supported: { type: :boolean, description: 'Whether the API can set up and publish this kind of import' },
              permissions: {
                type: :object,
                description: 'What the caller can do with the import now',
                required: %w[change publish revert delete cancel],
                properties: %w[change publish revert delete cancel].index_with { { type: :boolean } }
              },
              counts: {
                type: :object,
                nullable: true,
                description: 'How many records of each kind publishing creates. Only while the import can be published',
                additionalProperties: { type: :integer }
              },
              revert_counts: {
                type: :object,
                nullable: true,
                description: 'What undoing the import removes. Null until something was saved',
                required: %w[transactions accounts entries_in_accounts],
                properties: {
                  transactions: { type: :integer, minimum: 0, description: 'In accounts that stay' },
                  accounts: { type: :integer, minimum: 0, description: 'Accounts the import created' },
                  entries_in_accounts: { type: :integer, minimum: 0, description: 'All entries of these accounts, also those added later' }
                }
              },
              status: { type: :string, enum: %w[pending importing complete failed reverting revert_failed] },
              error: { type: :string, nullable: true },
              created_at: { type: :string, format: :'date-time' },
              transactions_count: { type: :integer, minimum: 0, description: 'Rows of the file' },
              publishable: { type: :boolean },
              data_committed: { type: :boolean, description: 'Whether transactions were saved. Can be true for a failed import, when only a later step failed' },
              preview: {
                allOf: [ { '$ref' => '#/components/schemas/AutomaticImportPreview' } ],
                nullable: true,
                description: 'Only for transactions, while the import can be published'
              },
              result: {
                type: :object,
                nullable: true,
                description: 'Only once transactions were saved',
                required: %w[new_transactions_count account_ids],
                properties: {
                  new_transactions_count: { type: :integer, minimum: 0, description: 'The others updated transactions that were already there' },
                  start_date: { type: :string, format: :date, nullable: true },
                  account_ids: { type: :array, items: { type: :string, format: :uuid } }
                }
              }
            }
          },
          AutomaticImportResponse: {
            type: :object,
            required: %w[data],
            properties: {
              data: { '$ref' => '#/components/schemas/AutomaticImport' }
            }
          },
          ImportSetupResponse: {
            type: :object,
            required: %w[data],
            properties: {
              data: {
                type: :object,
                required: %w[id type status changeable file columns formats date_formats number_formats configuration row_fields rows_count invalid_rows_count mapping_steps],
                properties: {
                  id: { type: :string, format: :uuid },
                  type: { type: :string, enum: Import::Setup::TYPES },
                  status: { type: :string, enum: %w[pending importing complete failed reverting revert_failed] },
                  changeable: { type: :boolean },
                  account: {
                    type: :object,
                    nullable: true,
                    description: 'Account all rows go into. Left out when the caller has no access to it',
                    properties: { id: { type: :string, format: :uuid }, name: { type: :string } }
                  },
                  file: {
                    type: :object,
                    required: %w[col_sep rows_to_skip rows_count max_rows_count columns],
                    properties: {
                      col_sep: { type: :string, enum: [ ',', ';' ] },
                      rows_to_skip: { type: :integer, minimum: 0, description: 'Lines above the header' },
                      rows_count: { type: :integer, minimum: 0 },
                      max_rows_count: { type: :integer, minimum: 1 },
                      columns: {
                        type: :array,
                        items: {
                          type: :object,
                          required: %w[name samples date_formats],
                          properties: {
                            name: { type: :string },
                            samples: { type: :array, items: { type: :string } },
                            date_formats: { type: :array, items: { type: :string }, description: 'Formats that can read the samples as dates' },
                            distinct_values: {
                              type: :array, items: { type: :string }, nullable: true,
                              description: "Every value of the column, null when there are more than #{Import::Setup::MAX_DISTINCT_VALUES}"
                            }
                          }
                        }
                      }
                    }
                  },
                  columns: {
                    type: :array,
                    description: 'What a column of the file has to be chosen for. The choice is named <name>_col_label',
                    items: {
                      type: :object,
                      required: %w[name required],
                      properties: { name: { type: :string }, required: { type: :boolean } }
                    }
                  },
                  formats: { type: :array, items: { type: :string }, description: 'Further choices this kind of import has' },
                  date_formats: {
                    type: :array,
                    items: {
                      type: :object,
                      required: %w[format label],
                      properties: { format: { type: :string }, label: { type: :string } }
                    }
                  },
                  number_formats: { type: :array, items: { type: :string } },
                  configuration: { type: :object, additionalProperties: true, description: 'The choices so far' },
                  template: {
                    type: :object,
                    nullable: true,
                    description: 'The last finished import of this kind, whose choices can be taken over',
                    properties: { created_at: { type: :string, format: :'date-time' } }
                  },
                  row_fields: {
                    type: :array,
                    items: {
                      type: :object,
                      required: %w[name editable],
                      properties: { name: { type: :string }, editable: { type: :boolean } }
                    }
                  },
                  rows_count: { type: :integer, minimum: 0, description: 'Rows read with the choices. 0 before the first time' },
                  invalid_rows_count: { type: :integer, minimum: 0 },
                  mapping_steps: {
                    type: :array,
                    items: {
                      type: :object,
                      required: %w[name values_count open_values_count],
                      properties: {
                        name: { type: :string, enum: %w[categories tags accounts account_types] },
                        values_count: { type: :integer, minimum: 0 },
                        open_values_count: { type: :integer, minimum: 0, description: 'Values that keep the import from being published' }
                      }
                    }
                  }
                }
              }
            }
          },
          ImportSetupRow: {
            type: :object,
            required: %w[id row_number values invalid_fields extra_values errors],
            properties: {
              id: { type: :string, format: :uuid },
              row_number: { type: :integer, minimum: 1 },
              values: { type: :object, additionalProperties: { type: :string } },
              invalid_fields: { type: :array, items: { type: :string } },
              extra_values: { type: :boolean, description: 'Whether it is invalid because the file has more values in this row than columns' },
              errors: { type: :array, items: { type: :string } }
            }
          },
          ImportSetupMapping: {
            type: :object,
            required: %w[id value rows_count create open],
            properties: {
              id: { type: :string, format: :uuid },
              value: { type: :string, description: 'As the file writes it. Empty for rows without one' },
              rows_count: { type: :integer, minimum: 0 },
              create: { type: :boolean, description: 'Whether publishing creates a record of this name' },
              target: {
                type: :object,
                nullable: true,
                description: 'Null also for an account the caller cannot see',
                properties: { id: { type: :string }, name: { type: :string } }
              },
              open: { type: :boolean, description: 'Whether it keeps the import from being published' }
            }
          },
          ErrorResponse: {
            type: :object,
            required: %w[error],
            properties: {
              error: { type: :string },
              message: { type: :string, nullable: true },
              details: {
                oneOf: [
                  { type: :array, items: { type: :string } },
                  { type: :object }
                ],
                nullable: true
              },
              errors: {
                type: :array,
                items: { type: :string },
                nullable: true,
                description: 'Validation error messages (alternative to details used by trades, valuations, etc.)'
              }
            }
          },
          ErrorResponseWithImportId: {
            type: :object,
            required: %w[error import_id],
            properties: {
              error: { type: :string },
              message: { type: :string, nullable: true },
              import_id: {
                type: :string,
                format: :uuid,
                description: 'Import ID preserved for retry or inspection after upload succeeds but publish fails'
              }
            }
          },
          MfaRequiredResponse: {
            type: :object,
            required: %w[error mfa_required],
            properties: {
              error: { type: :string },
              mfa_required: { type: :boolean }
            }
          },
          ToolCall: {
            type: :object,
            required: %w[id function_name function_arguments created_at],
            properties: {
              id: { type: :string, format: :uuid },
              function_name: { type: :string },
              function_arguments: { type: :object, additionalProperties: true },
              function_result: { type: :object, additionalProperties: true, nullable: true },
              created_at: { type: :string, format: :'date-time' }
            }
          },
          Message: {
            type: :object,
            required: %w[id type role content created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              type: { type: :string, enum: %w[user_message assistant_message] },
              role: { type: :string, enum: %w[user assistant] },
              content: { type: :string },
              model: { type: :string, nullable: true },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' },
              tool_calls: {
                type: :array,
                items: { '$ref' => '#/components/schemas/ToolCall' },
                nullable: true
              }
            }
          },
          MessageResponse: {
            allOf: [
              { '$ref' => '#/components/schemas/Message' },
              {
                type: :object,
                required: %w[chat_id],
                properties: {
                  chat_id: { type: :string, format: :uuid },
                  ai_response_status: { type: :string, enum: %w[pending complete failed], nullable: true },
                  ai_response_message: { type: :string, nullable: true }
                }
              }
            ]
          },
          ChatResource: {
            type: :object,
            required: %w[id title created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              title: { type: :string },
              error: { type: :string, nullable: true },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          ChatSummary: {
            allOf: [
              { '$ref' => '#/components/schemas/ChatResource' },
              {
                type: :object,
                required: %w[message_count],
                properties: {
                  message_count: { type: :integer, minimum: 0 },
                  last_message_at: { type: :string, format: :'date-time', nullable: true }
                }
              }
            ]
          },
          ChatDetail: {
            allOf: [
              { '$ref' => '#/components/schemas/ChatResource' },
              {
                type: :object,
                required: %w[messages],
                properties: {
                  messages: {
                    type: :array,
                    items: { '$ref' => '#/components/schemas/Message' }
                  },
                  pagination: {
                    '$ref' => '#/components/schemas/Pagination',
                    nullable: true
                  }
                }
              }
            ]
          },
          ChatCollection: {
            type: :object,
            required: %w[chats pagination],
            properties: {
              chats: {
                type: :array,
                items: { '$ref' => '#/components/schemas/ChatSummary' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          Insight: {
            type: :object,
            required: %w[id type title body priority status subject],
            properties: {
              id: { type: :string, format: :uuid },
              type: { type: :string },
              title: { type: :string },
              body: { type: :string },
              priority: { type: :string, enum: %w[high medium low] },
              status: { type: :string, enum: %w[active read] },
              generated_at: { type: :string, format: :'date-time', nullable: true },
              subject: { '$ref' => '#/components/schemas/InsightSubject' }
            }
          },
          InsightSubject: {
            type: :object,
            description: 'What the insight is about, for linking to it. Fields that do not apply to its type are null or empty.',
            required: %w[account_id categories start_date end_date],
            properties: {
              account_id: { type: :string, format: :uuid, nullable: true },
              categories: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[id name],
                  properties: {
                    id: { type: :string, format: :uuid },
                    name: { type: :string }
                  }
                }
              },
              start_date: { type: :string, format: :date, nullable: true },
              end_date: { type: :string, format: :date, nullable: true }
            }
          },
          InsightCollection: {
            type: :object,
            required: %w[insights],
            properties: {
              insights: { type: :array, items: { '$ref' => '#/components/schemas/Insight' } }
            }
          },
          PushSubscriptionRegistration: {
            type: :object, required: %w[token environment platform],
            properties: {
              token: { type: :string, maxLength: 2048, pattern: "^(?:[0-9a-fA-F]{2})+$" },
              environment: { type: :string, enum: %w[sandbox production] },
              platform: { type: :string, enum: %w[ios] },
              device_key: { type: :string, pattern: '^[0-9a-f]{64}$', description: 'Optional 256-bit installation secret, unique per server and kept in device secure storage. Required proof to replace another user’s registration for this device. Never returned.' }
            }
          },
          PushSubscription: {
            type: :object,
            required: %w[id environment platform last_registered_at],
            properties: {
              id: { type: :string, format: :uuid },
              environment: { type: :string, enum: %w[sandbox production] },
              platform: { type: :string, enum: %w[ios] },
              last_registered_at: { type: :string, format: :'date-time' }
            }
          },
          RetryResponse: {
            type: :object,
            required: %w[message message_id],
            properties: {
              message: { type: :string },
              message_id: { type: :string, format: :uuid }
            }
          },
          Account: {
            type: :object,
            required: %w[id name account_type],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              account_type: { type: :string, nullable: true },
              status: { type: :string }
            }
          },
          AccountDetail: {
            type: :object,
            required: %w[id name balance balance_cents cash_balance cash_balance_cents currency classification account_type status exclude_from_reports created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              balance: { type: :string },
              balance_cents: { type: :integer, description: 'Signed balance in minor currency units' },
              cash_balance: { type: :string },
              cash_balance_cents: { type: :integer, description: 'Signed cash balance in minor currency units' },
              currency: { type: :string },
              classification: { type: :string },
              account_type: { type: :string, nullable: true },
              subtype: { type: :string, nullable: true },
              status: { type: :string, enum: %w[active draft disabled pending_deletion] },
              exclude_from_reports: { type: :boolean, readOnly: true, description: 'Whether this account is excluded from financial reports' },
              institution_name: { type: :string, nullable: true },
              institution_domain: { type: :string, nullable: true },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          AccountCollection: {
            type: :object,
            required: %w[accounts pagination],
            properties: {
              accounts: {
                type: :array,
                items: { '$ref' => '#/components/schemas/AccountDetail' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          FamilySettings: {
            type: :object,
            required: %w[id currency locale date_format month_start_day moniker default_account_sharing custom_enabled_currencies enabled_currencies personal_budgets household_budget_enabled investment_contributions_as_spending manual_reconciliation auto_generate_transaction_names role changeable_fields created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string, nullable: true },
              currency: { type: :string },
              locale: { type: :string },
              date_format: { type: :string },
              country: { type: :string, nullable: true },
              timezone: { type: :string, nullable: true },
              month_start_day: { type: :integer, minimum: 1, maximum: 28 },
              moniker: { type: :string, enum: Family::MONIKERS },
              default_account_sharing: { type: :string, enum: %w[shared private] },
              custom_enabled_currencies: { type: :boolean },
              enabled_currencies: {
                type: :array,
                items: { type: :string }
              },
              personal_budgets: { type: :boolean },
              household_budget_enabled: { type: :boolean },
              investment_contributions_as_spending: { type: :boolean },
              manual_reconciliation: { type: :boolean },
              auto_generate_transaction_names: { type: :boolean },
              role: { type: :string, enum: User.roles.keys, description: 'Role of the signed-in user' },
              changeable_fields: {
                type: :array,
                items: { type: :string },
                description: 'Fields the signed-in user may change'
              },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          CurrentUser: {
            type: :object,
            required: %w[id email unconfirmed_email first_name last_name display_name role ui_layout picture_id locale default_account_order show_split_grouped show_balance_updates rule_prompts_disabled preview_features_enabled ai_available ai_enabled changeable_fields],
            properties: {
              id: { type: :string, format: :uuid },
              email: { type: :string },
              unconfirmed_email: { type: :string, nullable: true, description: 'New address that waits for its confirmation' },
              first_name: { type: :string, nullable: true },
              last_name: { type: :string, nullable: true },
              display_name: { type: :string },
              role: { type: :string, enum: User.roles.keys },
              ui_layout: { type: :string, enum: User.ui_layouts.keys },
              picture_id: { type: :string, nullable: true, description: 'Changes with the picture, null without one' },
              locale: { type: :string, nullable: true, description: 'Language of the web app, null for the language of the browser' },
              default_account_order: { type: :string },
              show_split_grouped: { type: :boolean },
              show_balance_updates: { type: :boolean },
              rule_prompts_disabled: { type: :boolean },
              preview_features_enabled: { type: :boolean },
              ai_available: { type: :boolean, description: 'Whether the server offers AI to this user' },
              ai_enabled: { type: :boolean, description: 'Whether AI is on and available' },
              changeable_fields: { type: :array, items: { type: :string } }
            }
          },
          UserSecurity: {
            type: :object,
            required: %w[has_password password_changeable two_factor_enabled two_factor_available sso_identities sso_disconnectable],
            properties: {
              has_password: { type: :boolean, description: 'Two-factor sign-in needs a password' },
              password_changeable: { type: :boolean, description: 'False where only SSO signs in' },
              two_factor_enabled: { type: :boolean },
              two_factor_available: { type: :boolean, description: 'False for the shared demo household' },
              sso_identities: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[id name email last_used_at],
                  properties: {
                    id: { type: :string, format: :uuid },
                    name: { type: :string, description: 'Name of the provider' },
                    email: { type: :string, nullable: true },
                    last_used_at: { type: :string, format: :'date-time', nullable: true }
                  }
                }
              },
              sso_disconnectable: { type: :boolean, description: 'False while an SSO account is the only way to sign in' }
            }
          },
          TokenPair: {
            type: :object,
            required: %w[access_token refresh_token token_type expires_in created_at],
            properties: {
              access_token: { type: :string },
              refresh_token: { type: :string },
              token_type: { type: :string },
              expires_in: { type: :integer },
              created_at: { type: :integer }
            }
          },
          TwoFactorSetup: {
            type: :object,
            required: %w[secret otpauth_url],
            properties: {
              secret: { type: :string },
              otpauth_url: { type: :string, description: 'Opens an authenticator app' }
            }
          },
          TwoFactorBackupCodes: {
            type: :object,
            required: %w[backup_codes],
            properties: {
              backup_codes: { type: :array, items: { type: :string } }
            }
          },
          FamilyMembers: {
            type: :object,
            required: %w[family_members],
            properties: {
              family_members: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[id name role removable],
                  properties: {
                    id: { type: :string, format: :uuid },
                    name: { type: :string },
                    role: { type: :string, enum: User.roles.keys },
                    removable: { type: :boolean, description: 'Whether the signed-in user may remove this member' }
                  }
                }
              }
            }
          },
          FamilyInvitations: {
            type: :object,
            required: %w[family_invitations offered_roles],
            properties: {
              family_invitations: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[id email role expires_at url],
                  properties: {
                    id: { type: :string, format: :uuid },
                    email: { type: :string },
                    role: { type: :string, enum: Invitation::ROLES },
                    expires_at: { type: :string, format: :'date-time' },
                    url: { type: :string, nullable: true, description: 'Link to pass on, on a self-hosted server only' }
                  }
                }
              },
              offered_roles: {
                type: :array,
                items: { type: :string, enum: Invitation::ROLES },
                description: 'Roles the signed-in user can invite as, empty when only admins may invite'
              }
            }
          },
          FamilyInvitationResults: {
            type: :object,
            required: %w[results],
            properties: {
              results: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[email status detail],
                  properties: {
                    email: { type: :string },
                    status: { type: :string, enum: %w[sent link_only invalid], description: 'link_only: invited, but no mail was sent' },
                    detail: { type: :string, nullable: true, description: 'Why it is invalid' }
                  }
                }
              }
            }
          },
          SampleDataResetResponse: {
            type: :object,
            required: %w[message status],
            properties: {
              message: { type: :string },
              status: { type: :string, enum: %w[queued] }
            }
          },
          SettingChoice: {
            type: :object,
            required: %w[value label],
            properties: {
              value: { type: :string },
              label: { type: :string }
            }
          },
          SettingChoices: {
            type: :object,
            required: %w[languages timezones countries date_formats currencies account_orders],
            properties: %i[languages timezones countries date_formats currencies account_orders].index_with do
              { type: :array, items: { '$ref' => '#/components/schemas/SettingChoice' } }
            end
          },
          SettingsPages: {
            type: :object,
            required: %w[settings_pages],
            properties: {
              settings_pages: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[key label path],
                  properties: { key: { type: :string }, label: { type: :string }, path: { type: :string } }
                }
              }
            }
          },
          AiPrompt: {
            type: :object,
            required: %w[key title subtitle provider text default_text custom warning],
            properties: {
              key: { type: :string, enum: Family::AiPromptable::KEYS },
              title: { type: :string },
              subtitle: { type: :string },
              provider: { type: :string, nullable: true, description: 'Null for prompts that every provider gets' },
              text: { type: :string, description: 'The text in use' },
              default_text: { type: :string },
              custom: { type: :boolean },
              warning: { type: :string, nullable: true }
            }
          },
          AiPrompts: {
            type: :object,
            required: %w[max_length prompts],
            properties: {
              max_length: { type: :integer },
              prompts: { type: :array, items: { '$ref' => '#/components/schemas/AiPrompt' } }
            }
          },
          ClassifierRule: {
            type: :object,
            required: %w[id name label hint active exists],
            properties: {
              id: { type: :string, enum: Family::CLASSIFIER_ACTION_TYPES },
              name: { type: :string },
              label: { type: :string },
              hint: { type: :string },
              active: { type: :boolean },
              exists: { type: :boolean, description: 'False once the rule was deleted' }
            }
          },
          ClassifierRules: {
            type: :object,
            required: %w[classifier_rules],
            properties: {
              classifier_rules: { type: :array, items: { '$ref' => '#/components/schemas/ClassifierRule' } }
            }
          },
          AiUsageCost: {
            type: :object,
            required: %w[name cost],
            properties: { name: { type: :string }, cost: { type: :number, description: 'US dollars' } }
          },
          AiUsageCall: {
            type: :object,
            required: %w[id created_at operation model status requests_count prompt_tokens completion_tokens estimated_cost],
            properties: {
              id: { type: :string, format: :uuid },
              created_at: { type: :string, format: :'date-time' },
              operation: { type: :string },
              model: { type: :string },
              status: { type: :string, enum: LlmUsage.statuses.keys },
              requests_count: { type: :integer },
              prompt_tokens: { type: :integer },
              completion_tokens: { type: :integer },
              estimated_cost: { type: :number, nullable: true, description: 'US dollars; null when the price is unknown' }
            }
          },
          AiUsage: {
            type: :object,
            required: %w[start_date end_date prices_checked_on total_calls total_requests calls_with_cost total_prompt_tokens total_completion_tokens total_tokens total_cost avg_cost by_operation by_model calls],
            properties: {
              start_date: { type: :string, format: :date },
              end_date: { type: :string, format: :date },
              prices_checked_on: { type: :string, format: :date },
              total_calls: { type: :integer },
              total_requests: { type: :integer },
              calls_with_cost: { type: :integer },
              total_prompt_tokens: { type: :integer },
              total_completion_tokens: { type: :integer },
              total_tokens: { type: :integer },
              total_cost: { type: :number, description: 'US dollars' },
              avg_cost: { type: :number, description: 'US dollars per call with a known price' },
              by_operation: { type: :array, items: { '$ref' => '#/components/schemas/AiUsageCost' } },
              by_model: { type: :array, items: { '$ref' => '#/components/schemas/AiUsageCost' } },
              calls: { type: :array, items: { '$ref' => '#/components/schemas/AiUsageCall' }, description: 'The latest 100' }
            }
          },
          InstanceSettingField: {
            type: :object,
            required: %w[key kind label hint value placeholder choices minimum maximum fixed present],
            properties: {
              key: { type: :string },
              kind: { type: :string, enum: %w[switch text url secret number decimal time choice choices] },
              label: { type: :string },
              hint: { type: :string, nullable: true },
              value: {
                nullable: true,
                description: 'True or false for a switch, a list for choices, a number or text for the rest. Always null for a secret; a URL comes without its credentials.',
                oneOf: [ { type: :boolean }, { type: :number }, { type: :string }, { type: :array, items: { type: :string } } ]
              },
              placeholder: { type: :string, nullable: true },
              choices: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[value label hint],
                  properties: { value: { type: :string }, label: { type: :string }, hint: { type: :string, nullable: true } }
                }
              },
              minimum: { type: :number, nullable: true },
              maximum: { type: :number, nullable: true },
              fixed: { type: :boolean, description: 'Set by an environment variable, so it cannot be changed' },
              present: { type: :boolean, description: 'Whether something is set, also for a secret' }
            }
          },
          InstanceSettingAction: {
            type: :object,
            required: %w[key label hint confirm_title confirm_body destructive],
            properties: {
              key: { type: :string },
              label: { type: :string },
              hint: { type: :string, nullable: true },
              confirm_title: { type: :string },
              confirm_body: { type: :string },
              destructive: { type: :boolean }
            }
          },
          InstanceSettingGroup: {
            type: :object,
            required: %w[key title note fields actions],
            properties: {
              key: { type: :string, enum: InstanceSettings::GROUPS },
              title: { type: :string },
              note: { type: :string, nullable: true },
              fields: { type: :array, items: { '$ref' => '#/components/schemas/InstanceSettingField' } },
              actions: { type: :array, items: { '$ref' => '#/components/schemas/InstanceSettingAction' } }
            }
          },
          InstanceSettings: {
            type: :object,
            required: %w[groups],
            properties: {
              groups: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[key title],
                  properties: { key: { type: :string, enum: InstanceSettings::GROUPS }, title: { type: :string } }
                }
              }
            }
          },
          InstanceSettingChange: {
            type: :object,
            required: %w[group notice],
            properties: {
              group: { allOf: [ { '$ref' => '#/components/schemas/InstanceSettingGroup' } ], nullable: true, description: 'The group as it is now' },
              notice: { type: :string, nullable: true, description: 'What the user should know, in the language asked for' }
            }
          },
          InviteCode: {
            type: :object,
            required: %w[id token created_at],
            properties: {
              id: { type: :string, format: :uuid },
              token: { type: :string },
              created_at: { type: :string, format: :'date-time' }
            }
          },
          InviteCodes: {
            type: :object,
            required: %w[invite_codes],
            properties: {
              invite_codes: { type: :array, items: { '$ref' => '#/components/schemas/InviteCode' } }
            }
          },
          BudgetSharePermission: {
            type: :object,
            required: %w[id name permission],
            properties: {
              id: { type: :string, format: :uuid, description: 'The other member' },
              name: { type: :string },
              permission: { type: :string, enum: BudgetShare::PERMISSIONS, nullable: true, description: 'Null without access' }
            }
          },
          BudgetSharePermissions: {
            type: :object,
            required: %w[budget_shares],
            properties: {
              budget_shares: { type: :array, items: { '$ref' => '#/components/schemas/BudgetSharePermission' } }
            }
          },
          BudgetSummary: {
            type: :object,
            required: %w[id start_date end_date name owner currency initialized current created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              start_date: { type: :string, format: :date },
              end_date: { type: :string, format: :date },
              name: { type: :string },
              owner: budget_owner_schema,
              currency: { type: :string },
              initialized: { type: :boolean },
              current: { type: :boolean },
              budgeted_spending: { type: :string, nullable: true },
              budgeted_spending_cents: { type: :integer, nullable: true },
              expected_income: { type: :string, nullable: true },
              expected_income_cents: { type: :integer, nullable: true },
              allocated_spending: { type: :string },
              allocated_spending_cents: { type: :integer },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          Budget: {
            type: :object,
            required: %w[id start_date end_date name owner currency initialized current created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              start_date: { type: :string, format: :date },
              end_date: { type: :string, format: :date },
              name: { type: :string },
              owner: budget_owner_schema,
              currency: { type: :string },
              initialized: { type: :boolean },
              current: { type: :boolean },
              budgeted_spending: { type: :string, nullable: true },
              budgeted_spending_cents: { type: :integer, nullable: true },
              expected_income: { type: :string, nullable: true },
              expected_income_cents: { type: :integer, nullable: true },
              allocated_spending: { type: :string },
              allocated_spending_cents: { type: :integer },
              actual_spending: { type: :string },
              actual_spending_cents: { type: :integer },
              actual_income: { type: :string },
              actual_income_cents: { type: :integer },
              available_to_spend: { type: :string },
              available_to_spend_cents: { type: :integer },
              available_to_allocate: { type: :string },
              available_to_allocate_cents: { type: :integer },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          BudgetCollection: {
            type: :object,
            required: %w[budgets pagination],
            properties: {
              budgets: {
                type: :array,
                items: { '$ref' => '#/components/schemas/BudgetSummary' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          BudgetCategorySummary: {
            type: :object,
            required: %w[id budget_id currency subcategory inherits_parent_budget rollover_enabled category created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              budget_id: { type: :string, format: :uuid },
              currency: { type: :string },
              subcategory: { type: :boolean },
              inherits_parent_budget: { type: :boolean },
              rollover_enabled: { type: :boolean },
              budgeted_spending: { type: :string },
              budgeted_spending_cents: { type: :integer },
              display_budgeted_spending: { type: :string },
              display_budgeted_spending_cents: { type: :integer },
              category: {
                type: :object,
                required: %w[id name color lucide_icon],
                properties: {
                  id: { type: :string, format: :uuid },
                  name: { type: :string },
                  color: { type: :string },
                  lucide_icon: { type: :string },
                  parent_id: { type: :string, format: :uuid, nullable: true }
                }
              },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          BudgetCategory: {
            type: :object,
            required: %w[id budget_id currency subcategory inherits_parent_budget rollover_enabled category created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              budget_id: { type: :string, format: :uuid },
              currency: { type: :string },
              subcategory: { type: :boolean },
              inherits_parent_budget: { type: :boolean },
              rollover_enabled: { type: :boolean },
              budgeted_spending: { type: :string },
              budgeted_spending_cents: { type: :integer },
              display_budgeted_spending: { type: :string },
              display_budgeted_spending_cents: { type: :integer },
              actual_spending: { type: :string },
              actual_spending_cents: { type: :integer },
              rolled_over_amount: { type: :string },
              rolled_over_amount_cents: { type: :integer },
              available_to_spend: { type: :string },
              available_to_spend_cents: { type: :integer },
              category: {
                type: :object,
                required: %w[id name color lucide_icon],
                properties: {
                  id: { type: :string, format: :uuid },
                  name: { type: :string },
                  color: { type: :string },
                  lucide_icon: { type: :string },
                  parent_id: { type: :string, format: :uuid, nullable: true }
                }
              },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          BudgetCategoryCollection: {
            type: :object,
            required: %w[budget_categories pagination],
            properties: {
              budget_categories: {
                type: :array,
                items: { '$ref' => '#/components/schemas/BudgetCategorySummary' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          BudgetMoveResult: {
            type: :object,
            required: %w[budget budget_categories],
            properties: {
              budget: { '$ref' => '#/components/schemas/Budget' },
              budget_categories: {
                type: :array,
                description: 'Every line whose amounts can have changed: both categories, their parents and the ' \
                             'other subcategories of those parents.',
                items: { '$ref' => '#/components/schemas/BudgetCategory' }
              }
            }
          },
          BudgetRolloverResult: {
            type: :object,
            required: %w[budget_categories],
            properties: {
              budget_categories: {
                type: :array,
                description: 'Every line of this budget whose amounts can have changed: the category, its parent and ' \
                             'the other subcategories of that parent. Later budgets can have changed too.',
                items: { '$ref' => '#/components/schemas/BudgetCategory' }
              }
            }
          },
          BudgetCopyOption: {
            type: :object,
            required: %w[owner target source],
            properties: {
              owner: budget_owner_schema,
              target: {
                type: :object,
                description: 'The budget that would be set up.',
                required: %w[id name start_date end_date],
                properties: {
                  id: { type: :string, format: :uuid, nullable: true, description: 'Null while the month has no budget.' },
                  name: { type: :string },
                  start_date: { type: :string, format: :date },
                  end_date: { type: :string, format: :date }
                }
              },
              source: {
                type: :object,
                description: 'The last earlier budget of the same owner that was set up.',
                required: %w[id name start_date end_date],
                properties: {
                  id: { type: :string, format: :uuid },
                  name: { type: :string },
                  start_date: { type: :string, format: :date },
                  end_date: { type: :string, format: :date }
                }
              }
            }
          },
          BudgetCopyOptionCollection: {
            type: :object,
            required: %w[personal_budgets budget_copies],
            properties: {
              personal_budgets: {
                type: :boolean,
                description: 'Whether members have budgets of their own next to the household budget.'
              },
              budget_copies: {
                type: :array,
                items: { '$ref' => '#/components/schemas/BudgetCopyOption' }
              }
            }
          },
          Balance: {
            type: :object,
            required: %w[id date currency flows_factor balance balance_cents start_balance start_balance_cents end_balance end_balance_cents account created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              date: { type: :string, format: :date },
              currency: { type: :string },
              flows_factor: { type: :number, format: :float },
              balance: { type: :string },
              balance_cents: { type: :integer, description: 'Balance in currency minor units' },
              cash_balance: { type: :string, nullable: true },
              cash_balance_cents: { type: :integer, nullable: true, description: 'Cash balance in currency minor units' },
              start_cash_balance: { type: :string },
              start_cash_balance_cents: { type: :integer, description: 'Starting cash balance in currency minor units' },
              start_non_cash_balance: { type: :string },
              start_non_cash_balance_cents: { type: :integer, description: 'Starting non-cash balance in currency minor units' },
              start_balance: { type: :string },
              start_balance_cents: { type: :integer, description: 'Starting total balance in currency minor units' },
              cash_inflows: { type: :string },
              cash_inflows_cents: { type: :integer, description: 'Cash inflows in currency minor units' },
              cash_outflows: { type: :string },
              cash_outflows_cents: { type: :integer, description: 'Cash outflows in currency minor units' },
              non_cash_inflows: { type: :string },
              non_cash_inflows_cents: { type: :integer, description: 'Non-cash inflows in currency minor units' },
              non_cash_outflows: { type: :string },
              non_cash_outflows_cents: { type: :integer, description: 'Non-cash outflows in currency minor units' },
              net_market_flows: { type: :string },
              net_market_flows_cents: { type: :integer, description: 'Net market flows in currency minor units' },
              cash_adjustments: { type: :string },
              cash_adjustments_cents: { type: :integer, description: 'Cash adjustments in currency minor units' },
              non_cash_adjustments: { type: :string },
              non_cash_adjustments_cents: { type: :integer, description: 'Non-cash adjustments in currency minor units' },
              end_cash_balance: { type: :string },
              end_cash_balance_cents: { type: :integer, description: 'Ending cash balance in currency minor units' },
              end_non_cash_balance: { type: :string },
              end_non_cash_balance_cents: { type: :integer, description: 'Ending non-cash balance in currency minor units' },
              end_balance: { type: :string },
              end_balance_cents: { type: :integer, description: 'Ending total balance in currency minor units' },
              account: { '$ref' => '#/components/schemas/BalanceAccount' },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          BalanceAccount: {
            type: :object,
            required: %w[id name account_type],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              account_type: { type: :string, nullable: true }
            }
          },
          BalanceCollection: {
            type: :object,
            required: %w[balances pagination],
            properties: {
              balances: {
                type: :array,
                items: { '$ref' => '#/components/schemas/Balance' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          Category: {
            type: :object,
            required: %w[id name color icon],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              color: { type: :string },
              icon: { type: :string }
            }
          },
          CategoryParent: {
            type: :object,
            required: %w[id name],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string }
            }
          },
          CategoryDetail: {
            type: :object,
            required: %w[id name color icon subcategories_count created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              color: { type: :string },
              icon: { type: :string },
              parent: { '$ref' => '#/components/schemas/CategoryParent', nullable: true },
              subcategories_count: { type: :integer, minimum: 0 },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          CategoryCollection: {
            type: :object,
            required: %w[categories pagination],
            properties: {
              categories: {
                type: :array,
                items: { '$ref' => '#/components/schemas/CategoryDetail' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          CategoryCreateRequest: {
            type: :object,
            required: %w[category],
            properties: {
              category: {
                type: :object,
                required: %w[name],
                properties: {
                  name: { type: :string, description: 'Category name (required, unique within family)' },
                  color: { type: :string, description: 'Hex color code (e.g. #22c55e). Defaults to #6172F3 if omitted; subcategories inherit parent color.' },
                  icon: { type: :string, description: 'Lucide icon name (e.g. "coffee"). Auto-suggested from the name when omitted.' },
                  parent_id: { type: :string, format: :uuid, nullable: true, description: 'Parent category ID. Must belong to the same family. Categories support up to 2 levels of nesting.' }
                }
              }
            }
          },
          CategoryUpdateRequest: {
            type: :object,
            required: %w[category],
            properties: {
              category: {
                type: :object,
                properties: {
                  name: { type: :string, description: 'Category name, unique within the family' },
                  color: { type: :string, description: 'Hex color code. Passed on to subcategories. Ignored for a category with a parent, which takes over the color of the parent when it is saved.' },
                  icon: { type: :string, description: 'Lucide icon name (e.g. "coffee"). An empty value keeps the current icon.' },
                  parent_id: { type: :string, format: :uuid, nullable: true, description: 'Parent category ID, or null to make it a top-level category' }
                }
              }
            }
          },
          CategoryMergeRequest: {
            type: :object,
            required: %w[target_id source_ids],
            properties: {
              target_id: { type: :string, format: :uuid, description: 'Category that stays' },
              source_ids: {
                type: :array,
                minItems: 1,
                items: { type: :string, format: :uuid },
                description: 'Categories that are merged into the target and deleted'
              }
            }
          },
          Merchant: {
            type: :object,
            required: %w[id name],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              logo_url: { type: :string, format: :uri, nullable: true, description: 'Merchant logo URL, or null when absent. Uploaded logos, and the copy the server stored of the website\'s logo, use GET /api/v1/merchants/{id}/logo with normal API read authentication and a version query that changes with the picture. Third-party URLs require no Sure credentials. Brandfetch URLs use the current instance settings.' }
            }
          },
          MerchantDetail: {
            type: :object,
            required: %w[id name type created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              logo_url: { type: :string, format: :uri, nullable: true, description: 'Merchant logo URL, or null when absent. Uploaded logos, and the copy the server stored of the website\'s logo, use GET /api/v1/merchants/{id}/logo with normal API read authentication and a version query that changes with the picture. Third-party URLs require no Sure credentials. Brandfetch URLs use the current instance settings.' },
              type: { type: :string, enum: %w[FamilyMerchant ProviderMerchant] },
              has_uploaded_logo: { type: :boolean, description: 'Whether the family uploaded the logo, so that it can be removed. Only from the list and from create, update, merge and the logo endpoints.' },
              color: { type: :string, nullable: true, description: 'Hex color code, null for a ProviderMerchant. Only from the list and from create, update and merge.' },
              website_url: { type: :string, nullable: true, description: 'Only from the list and from create, update and merge' },
              source: { type: :string, nullable: true, description: 'Where a ProviderMerchant comes from (e.g. "plaid"), null for a FamilyMerchant. Only from the list and from create, update and merge.' },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          MerchantAlias: {
            type: :object,
            required: %w[id match_kind name origin merchant created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              match_kind: { type: :string, enum: %w[exact starts_with contains] },
              name: { type: :string, description: 'Compared without regard to case, full or half width, and repeated spaces' },
              origin: { type: :string, enum: %w[merge user brand], description: 'merge when remembered from merged merchants, brand when the name is a known spelling of a brand the family has a merchant for. Only those of the user also look at the transaction name when there is no merchant.' },
              merchant: { '$ref' => '#/components/schemas/Merchant' },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          MerchantAliasCollection: {
            type: :object,
            required: %w[can_change auto_merge merchant_aliases],
            properties: {
              can_change: { type: :boolean, description: 'False for guests' },
              auto_merge: { type: :boolean, description: 'Whether known spellings of brands get the same merchant without asking' },
              merchant_aliases: { type: :array, items: { '$ref' => '#/components/schemas/MerchantAlias' } }
            }
          },
          MerchantAliasWriteRequest: {
            type: :object,
            required: %w[merchant_alias],
            properties: {
              merchant_alias: {
                type: :object,
                description: 'All three are required on create.',
                properties: {
                  match_kind: { type: :string, enum: %w[exact starts_with contains] },
                  name: { type: :string, maxLength: 255, description: 'Unique within the family per match_kind' },
                  merchant_id: { type: :string, format: :uuid, description: 'One of the merchants in the list of merchants' }
                }
              }
            }
          },
          MerchantAliasPreview: {
            type: :object,
            required: %w[matching_count matched_count transactions],
            properties: {
              matching_count: { type: :integer, description: 'How many existing transactions applying would change' },
              matched_count: { type: :integer, description: 'How many transactions have their merchant because of it, which undoing would change' },
              transactions: {
                type: :array,
                description: 'The newest 50 that applying would change',
                items: {
                  allOf: [
                    { '$ref' => '#/components/schemas/TransferTransactionSide' },
                    {
                      type: :object,
                      required: %w[merchant_name],
                      properties: {
                        merchant_name: { type: :string, nullable: true, description: 'The current merchant' }
                      }
                    }
                  ]
                }
              }
            }
          },
          MerchantAliasChange: {
            type: :object,
            required: %w[changed_count],
            properties: {
              changed_count: { type: :integer, description: 'How many transactions got another merchant' }
            }
          },
          TransactionMerchantMatch: {
            type: :object,
            required: %w[can_undo merchant_match merchant_suggestion],
            properties: {
              can_undo: { type: :boolean, description: 'Whether the user may change the merchant of the transaction' },
              merchant_match: {
                type: :object,
                nullable: true,
                required: %w[match_kind name matched_on original_merchant_name via_merchant_name origin confidence],
                properties: {
                  match_kind: { type: :string, enum: %w[exact starts_with contains] },
                  name: { type: :string, description: 'The text of the merchant alias at that time' },
                  matched_on: { type: :string, enum: %w[merchant_name transaction_name] },
                  original_merchant_name: { type: :string, nullable: true, description: 'The merchant found by the bank or the AI, null when only the transaction name matched' },
                  via_merchant_name: { type: :string, nullable: true, description: 'The merchant a remembered merge led to, when the rule matched its name' },
                  origin: { type: :string, nullable: true, enum: [ 'brand', nil ], description: 'brand when the name was recognized as a known spelling of a brand, otherwise null' },
                  confidence: { type: :string, nullable: true, enum: [ 'certain', nil ], description: 'How sure the recognition of a brand is. Anything less than certain is only suggested.' }
                }
              },
              merchant_suggestion: {
                nullable: true,
                allOf: [ { '$ref' => '#/components/schemas/MerchantSuggestion' } ],
                description: 'What to ask about the merchant of the transaction'
              }
            }
          },
          MerchantSuggestionMerchant: {
            type: :object,
            required: %w[id name type logo_url color website_url source],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              type: { type: :string, enum: %w[FamilyMerchant ProviderMerchant], description: 'Merging a FamilyMerchant into another merchant deletes it' },
              logo_url: { type: :string, nullable: true },
              color: { type: :string, nullable: true },
              website_url: { type: :string, nullable: true },
              source: { type: :string, nullable: true }
            }
          },
          MerchantSuggestion: {
            type: :object,
            required: %w[brand transactions_count merchant target],
            properties: {
              brand: { type: :string, nullable: true, description: 'The brand both names probably stand for, null when the names only look alike or that of target also stands for something else' },
              transactions_count: { type: :integer, description: 'How many transactions of the merchant the user can see' },
              merchant: { '$ref' => '#/components/schemas/MerchantSuggestionMerchant' },
              target: { '$ref' => '#/components/schemas/MerchantSuggestionMerchant' }
            }
          },
          MerchantSuggestionCollection: {
            type: :object,
            required: %w[can_change total_count merchant_suggestions],
            properties: {
              can_change: { type: :boolean, description: 'False for guests, who get no suggestions' },
              total_count: { type: :integer },
              merchant_suggestions: {
                type: :array,
                description: 'The 50 with the most transactions. More follow once these are answered.',
                items: { '$ref' => '#/components/schemas/MerchantSuggestion' }
              }
            }
          },
          MerchantSuggestionAnswer: {
            type: :object,
            required: %w[merchant_id suggested_id],
            properties: {
              merchant_id: { type: :string, format: :uuid, description: 'The merchant of the suggestion' },
              suggested_id: { type: :string, format: :uuid, description: 'The target of the suggestion' }
            }
          },
          MerchantWriteRequest: {
            type: :object,
            required: %w[merchant],
            properties: {
              merchant: {
                type: :object,
                properties: {
                  name: { type: :string, description: 'Merchant name, unique within the family. Required on create.' },
                  color: { type: :string, description: 'Hex color code. A new merchant without one gets a random color, an existing one keeps its color.' },
                  website_url: { type: :string, nullable: true, description: 'Website the logo is taken from. An empty value removes it.' }
                }
              }
            }
          },
          MerchantMergeRequest: {
            type: :object,
            required: %w[target_id source_ids],
            properties: {
              target_id: { type: :string, format: :uuid, description: 'Merchant that stays' },
              source_ids: {
                type: :array,
                minItems: 1,
                items: { type: :string, format: :uuid },
                description: 'Merchants that are merged into the target'
              }
            }
          },
          MerchantImportResult: {
            type: :object,
            required: %w[imported skipped merchants],
            properties: {
              imported: { type: :integer, description: 'Number of merchants successfully created' },
              skipped: { type: :integer, description: 'Number of rows skipped (duplicates or invalid)' },
              merchants: { type: :array, items: { '$ref' => '#/components/schemas/MerchantDetail' } }
            }
          },
          Tag: {
            type: :object,
            required: %w[id name color],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              color: { type: :string }
            }
          },
          TagDetail: {
            type: :object,
            required: %w[id name color can_edit created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              color: { type: :string },
              can_edit: { type: :boolean, description: 'Whether the user may change the tags. False for guests.' },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          TagCollection: {
            type: :array,
            items: { '$ref' => '#/components/schemas/TagDetail' }
          },
          TagReplacementRequest: {
            type: :object,
            required: %w[replacement_tag_id],
            properties: {
              replacement_tag_id: { type: :string, format: :uuid, description: 'Tag that takes the place of the deleted one' }
            }
          },
          RuleAction: {
            type: :object,
            required: %w[id action_type created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              action_type: { type: :string },
              value: { type: :string, nullable: true, description: 'Ids of tags are separated by commas. A split is JSON with its rows under `splits`.' },
              value_label: { type: :string, nullable: true, description: 'Names of the choices. Null without a value, or when the user cannot see the choice.' },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          RuleCondition: {
            type: :object,
            required: %w[id condition_type operator sub_conditions created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              condition_type: { type: :string },
              operator: { type: :string },
              value: { type: :string, nullable: true },
              value_label: { type: :string, nullable: true, description: 'Name of the choice. Null without a value, or when the user cannot see the choice.' },
              sub_conditions: {
                type: :array,
                items: { '$ref' => '#/components/schemas/RuleCondition' }
              },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          Rule: {
            type: :object,
            required: %w[id resource_type active position stop_processing apply_immediately conditions actions definition_version created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string, nullable: true },
              resource_type: { type: :string, enum: %w[transaction] },
              active: { type: :boolean },
              effective_date: { type: :string, format: :date, nullable: true },
              position: { type: :integer, description: 'Run order within the family; rules run from the lowest position up and the top rule wins per attribute' },
              rule_group_id: { type: :string, format: :uuid, nullable: true },
              stop_processing: { type: :boolean, description: 'When true, rules further down do not change transactions this rule matches' },
              apply_immediately: { type: :boolean, description: 'When true, the rule also runs right after a transaction is created or edited by hand, in a bulk edit, in Categorize, via the API or by the assistant (splits, transfers and conversions to trades wait for the nightly run); otherwise it only runs on the nightly and sync runs' },
              conditions: {
                type: :array,
                items: { '$ref' => '#/components/schemas/RuleCondition' }
              },
              actions: {
                type: :array,
                items: { '$ref' => '#/components/schemas/RuleAction' }
              },
              definition_version: { type: :string, description: 'Differs once any condition or action does. Send it back to change them.' },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          RuleResponse: {
            type: :object,
            required: %w[data],
            properties: {
              data: { '$ref' => '#/components/schemas/Rule' }
            }
          },
          RuleCollection: {
            type: :object,
            required: %w[data meta],
            properties: {
              data: {
                type: :array,
                items: { '$ref' => '#/components/schemas/Rule' }
              },
              meta: {
                type: :object,
                required: %w[current_page total_pages total_count per_page],
                properties: {
                  current_page: { type: :integer },
                  next_page: { type: :integer, nullable: true },
                  prev_page: { type: :integer, nullable: true },
                  total_pages: { type: :integer },
                  total_count: { type: :integer },
                  per_page: { type: :integer }
                }
              }
            }
          },
          RuleDefinition: {
            type: :object,
            description: 'A list replaces the one the rule has. An entry with the id of a current one changes that one and may leave out what stays as it is.',
            properties: {
              name: { type: :string, nullable: true },
              active: { type: :boolean, description: 'New rules are off unless this is true.' },
              effective_date: { type: :string, format: :date, nullable: true, description: 'Only transactions from this day on are touched.' },
              stop_processing: { type: :boolean },
              apply_immediately: { type: :boolean },
              rule_group_id: { type: :string, format: :uuid, nullable: true },
              new_rule_group_name: { type: :string, description: 'Puts the rule into the group with this name, which is created if missing.' },
              definition_version: {
                type: :string,
                description: 'Of the rule the new conditions or actions were made from. Needed to change either of them; 409 rule_changed when the rule has others by now.'
              },
              conditions: {
                type: :array,
                description: 'All of them have to match.',
                items: {
                  type: :object,
                  properties: {
                    id: { type: :string, format: :uuid },
                    condition_type: { type: :string, description: 'One of rule_options, or compound for a group of sub_conditions.' },
                    operator: { type: :string, description: 'One of rule_options. For compound: and, or.' },
                    value: { type: :string, nullable: true },
                    sub_conditions: {
                      type: :array,
                      description: 'Only for compound. They cannot be nested further.',
                      items: {
                        type: :object,
                        properties: {
                          id: { type: :string, format: :uuid },
                          condition_type: { type: :string },
                          operator: { type: :string },
                          value: { type: :string, nullable: true }
                        }
                      }
                    }
                  }
                }
              },
              actions: {
                type: :array,
                items: {
                  type: :object,
                  properties: {
                    id: { type: :string, format: :uuid },
                    action_type: { type: :string },
                    value: {
                      nullable: true,
                      description: 'An array of ids for tags.',
                      oneOf: [ { type: :string }, { type: :array, items: { type: :string } } ]
                    },
                    split_rows: {
                      type: :array,
                      description: 'Only for split_transaction, in place of a value.',
                      items: {
                        type: :object,
                        properties: {
                          type: { type: :string, enum: %w[fixed percentage] },
                          name: { type: :string },
                          share: { type: :string, description: 'An amount, or percent of what the fixed amounts leave.' },
                          category_id: { type: :string, format: :uuid, nullable: true },
                          merchant_id: { type: :string, format: :uuid, nullable: true },
                          tag_ids: { type: :array, items: { type: :string, format: :uuid } }
                        }
                      }
                    }
                  }
                }
              }
            }
          },
          RuleSaved: {
            type: :object,
            required: %w[data notification_baseline_timed_out],
            properties: {
              data: { '$ref' => '#/components/schemas/Rule' },
              notification_baseline_timed_out: {
                type: :boolean,
                description: 'The rule was left off, because checking which transactions it already matches took too long. Its email action would report all of them.'
              }
            }
          },
          RuleLayout: {
            type: :object,
            required: %w[data],
            properties: {
              data: {
                type: :object,
                required: %w[can_edit items],
                properties: {
                  can_edit: { type: :boolean, description: 'False for guests.' },
                  items: {
                    type: :array,
                    description: 'Groups, and rules without one, in the order they run in.',
                    items: {
                      type: :object,
                      required: %w[key group rules],
                      properties: {
                        key: { type: :string, description: 'For changing the order.' },
                        group: {
                          type: :object,
                          nullable: true,
                          required: %w[id name],
                          properties: {
                            id: { type: :string, format: :uuid },
                            name: { type: :string }
                          }
                        },
                        rules: { type: :array, items: { '$ref' => '#/components/schemas/Rule' } }
                      }
                    }
                  }
                }
              }
            }
          },
          RuleChoice: {
            type: :object,
            required: %w[value label],
            properties: {
              value: { type: :string },
              label: { type: :string }
            }
          },
          RuleOptions: {
            type: :object,
            required: %w[data],
            properties: {
              data: {
                type: :object,
                required: %w[conditions compound_operators actions split rule_groups],
                properties: {
                  conditions: {
                    type: :array,
                    items: {
                      type: :object,
                      required: %w[condition_type label value_type operators choices],
                      properties: {
                        condition_type: { type: :string },
                        label: { type: :string },
                        value_type: { type: :string, enum: %w[text number select] },
                        operators: {
                          type: :array,
                          items: {
                            type: :object,
                            required: %w[value label needs_value],
                            properties: {
                              value: { type: :string },
                              label: { type: :string },
                              needs_value: { type: :boolean }
                            }
                          }
                        },
                        choices: { type: :array, items: { '$ref' => '#/components/schemas/RuleChoice' } }
                      }
                    }
                  },
                  compound_operators: { type: :array, items: { type: :string, enum: %w[and or] } },
                  actions: {
                    type: :array,
                    items: {
                      type: :object,
                      required: %w[action_type label value_type choices],
                      properties: {
                        action_type: { type: :string },
                        label: { type: :string },
                        value_type: { type: :string, enum: %w[select multi_select function text split] },
                        choices: { type: :array, items: { '$ref' => '#/components/schemas/RuleChoice' } }
                      }
                    }
                  },
                  split: {
                    type: :object,
                    required: %w[types min_rows max_rows merchants],
                    properties: {
                      types: { type: :array, items: { type: :string, enum: %w[fixed percentage] } },
                      min_rows: { type: :integer },
                      max_rows: { type: :integer },
                      merchants: { type: :array, items: { '$ref' => '#/components/schemas/RuleChoice' } }
                    }
                  },
                  rule_groups: {
                    type: :array,
                    items: { '$ref' => '#/components/schemas/RuleGroup' }
                  }
                }
              }
            }
          },
          RuleGroup: {
            type: :object,
            required: %w[id name],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string }
            }
          },
          RuleMatch: {
            type: :object,
            required: %w[id date name amount amount_decimal currency account_name],
            properties: {
              id: { type: :string, format: :uuid },
              date: { type: :string, format: :date },
              name: { type: :string },
              amount: { type: :string },
              amount_decimal: { type: :string, description: 'Exact amount. Negative for income.' },
              currency: { type: :string },
              account_name: { type: :string },
              category_name: { type: :string, nullable: true },
              merchant_name: { type: :string, nullable: true }
            }
          },
          RulePreview: {
            type: :object,
            required: %w[match_count visible_match_count sample],
            properties: {
              match_count: { type: :integer, nullable: true, description: 'Matches in the whole family. Null when checking a pattern took too long.' },
              visible_match_count: { type: :integer, nullable: true, description: 'Matches in accounts the user can see.' },
              sample: { type: :array, description: 'The newest visible matches, at most 25.', items: { '$ref' => '#/components/schemas/RuleMatch' } }
            }
          },
          RuleAiEstimate: {
            type: :object,
            nullable: true,
            description: 'Null when no AI is involved.',
            required: %w[model cost_usd],
            properties: {
              model: { type: :string, nullable: true, description: 'Null when no provider is set up.' },
              cost_usd: { type: :string, nullable: true, description: 'Null when the price is unknown.' }
            }
          },
          RuleRun: {
            type: :object,
            required: %w[id rule_id rule_name execution_type status transactions_queued transactions_processed transactions_modified pending_jobs_count executed_at rule created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              rule_id: { type: :string, format: :uuid },
              rule_name: { type: :string, nullable: true },
              execution_type: { type: :string, enum: %w[manual scheduled immediate] },
              status: { type: :string, enum: %w[pending success failed] },
              transactions_queued: { type: :integer, minimum: 0 },
              transactions_processed: { type: :integer, minimum: 0 },
              transactions_modified: { type: :integer, minimum: 0 },
              pending_jobs_count: { type: :integer, minimum: 0 },
              executed_at: { type: :string, format: :'date-time' },
              error_message: { type: :string, nullable: true },
              rule: {
                type: :object,
                nullable: true,
                required: %w[id resource_type active],
                properties: {
                  id: { type: :string, format: :uuid },
                  name: { type: :string, nullable: true },
                  resource_type: { type: :string },
                  active: { type: :boolean }
                }
              },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          RuleRunResponse: {
            type: :object,
            required: %w[data],
            properties: {
              data: { '$ref' => '#/components/schemas/RuleRun' }
            }
          },
          RuleRunCollection: {
            type: :object,
            required: %w[data meta],
            properties: {
              data: {
                type: :array,
                items: { '$ref' => '#/components/schemas/RuleRun' }
              },
              meta: {
                type: :object,
                required: %w[current_page total_pages total_count per_page],
                properties: {
                  current_page: { type: :integer },
                  next_page: { type: :integer, nullable: true },
                  prev_page: { type: :integer, nullable: true },
                  total_pages: { type: :integer },
                  total_count: { type: :integer },
                  per_page: { type: :integer }
                }
              }
            }
          },
          Transfer: {
            type: :object,
            required: %w[id status amount currency],
            properties: {
              id: { type: :string, format: :uuid },
              status: {
                type: :string,
                enum: %w[pending confirmed],
                description: 'A pending auto-match leaves both transactions as they were until it is confirmed or rejected.'
              },
              amount: { type: :string },
              currency: { type: :string },
              other_account: { '$ref' => '#/components/schemas/Account', nullable: true }
            }
          },
          RecurringTransaction: {
            type: :object,
            required: %w[id amount amount_cents currency expected_day_of_month last_occurrence_date next_expected_date status occurrence_count manual created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              amount: { type: :string },
              amount_cents: { type: :integer, description: 'Amount in currency minor units' },
              currency: { type: :string },
              expected_day_of_month: { type: :integer, minimum: 1, maximum: 31 },
              last_occurrence_date: { type: :string, format: :date },
              next_expected_date: { type: :string, format: :date },
              status: { type: :string, enum: %w[suggested active paused inactive ended] },
              occurrence_count: { type: :integer, minimum: 0 },
              name: { type: :string, nullable: true },
              manual: { type: :boolean },
              payment_url: { type: :string, nullable: true, description: 'Link to the biller portal where this bill is paid. Only http and https are accepted; a bare host is stored as https.' },
              autopay: { type: :boolean, description: 'Whether this bill pays itself automatically.' },
              notes: { type: :string, nullable: true, description: 'Free-text notes shown alongside the bill.' },
              bill_type: { type: :string, enum: %w[bill subscription installment income transfer other], description: 'What kind of obligation this is.' },
              category_id: { type: :string, format: :uuid, nullable: true },
              anchor_date: { type: :string, format: :date, nullable: true, description: 'Reference occurrence that phases every-N cadences.' },
              weekend_adjust: { type: :string, enum: %w[none skip before after] },
              end_mode: { type: :string, enum: %w[never on_date after_count] },
              end_on: { type: :string, format: :date, nullable: true },
              end_after_count: { type: :integer, nullable: true },
              renews_on: { type: :string, format: :date, nullable: true },
              trial_ends_on: { type: :string, format: :date, nullable: true },
              cancelled_on: { type: :string, format: :date, nullable: true },
              recurrence_rules: {
                type: :array,
                description: 'Repetition patterns; multiple rows express semimonthly and similar multi-pattern cadences. Empty means legacy monthly on expected_day_of_month.',
                items: {
                  type: :object,
                  properties: {
                    frequency: { type: :string, enum: %w[weekly monthly yearly] },
                    interval: { type: :integer },
                    day_of_month: { type: :integer, nullable: true, description: '-1 means the last day of the month.' },
                    weekday: { type: :integer, nullable: true },
                    weekday_ordinal: { type: :integer, nullable: true, description: '-1 means the last such weekday.' },
                    month_of_year: { type: :integer, nullable: true }
                  }
                }
              },
              expected_amount_min: { type: :string, nullable: true },
              expected_amount_min_cents: { type: :integer, nullable: true, description: 'Minimum expected amount in currency minor units' },
              expected_amount_max: { type: :string, nullable: true },
              expected_amount_max_cents: { type: :integer, nullable: true, description: 'Maximum expected amount in currency minor units' },
              expected_amount_avg: { type: :string, nullable: true },
              expected_amount_avg_cents: { type: :integer, nullable: true, description: 'Average expected amount in currency minor units' },
              account: { '$ref' => '#/components/schemas/Account', nullable: true },
              merchant: { '$ref' => '#/components/schemas/Merchant', nullable: true },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          DeclaredBill: {
            allOf: [
              { '$ref' => '#/components/schemas/RecurringTransaction' },
              {
                type: :object,
                required: %w[display_name amount_decimal next_due_date reference_only frequency_preset],
                properties: {
                  display_name: { type: :string, description: "The bill's own name, or its merchant's when it has none" },
                  amount_decimal: {
                    type: :string,
                    description: 'Exact stored amount as an unrounded, locale-independent decimal string. Negative for income.'
                  },
                  next_due_date: { type: :string, format: :date },
                  bank_reference: { type: :string, nullable: true },
                  reference_only: { type: :boolean },
                  frequency_preset: {
                    type: :string,
                    enum: %w[once monthly weekly biweekly semimonthly quarterly semiannual annual interval custom],
                    description: 'custom is a schedule no preset can express; sending it back keeps the schedule'
                  },
                  frequency_day_of_month: { type: :integer, nullable: true, description: '-1 means the last day of the month.' },
                  frequency_second_day_of_month: { type: :integer, nullable: true, description: 'For semimonthly' },
                  frequency_weekday: { type: :integer, nullable: true, description: '0 is Sunday.' },
                  frequency_month_of_year: { type: :integer, nullable: true },
                  frequency_interval: { type: :integer, nullable: true, description: 'For interval' },
                  frequency_interval_unit: { type: :string, enum: %w[weekly monthly yearly], nullable: true },
                  frequency_once_on: {
                    type: :string,
                    format: :date,
                    nullable: true,
                    description: 'The date of a one-off. For any other schedule, the date switching to once would start from.'
                  }
                }
              }
            ]
          },
          RecurringTransactionCollection: {
            type: :object,
            required: %w[recurring_transactions pagination],
            properties: {
              recurring_transactions: {
                type: :array,
                items: { '$ref' => '#/components/schemas/RecurringTransaction' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          RecurringOccurrence: {
            type: :object,
            required: %w[id recurring_transaction_id name bill_type due_on effective_due_on snoozed_until status state currency minor_unit_conversion
                         expected_amount expected_amount_cents paid_amount paid_amount_cents remaining_amount remaining_amount_cents
                         amount_overridden autopay payment_url can_change account merchant payments],
            properties: {
              id: { type: :string, format: :uuid },
              recurring_transaction_id: { type: :string, format: :uuid },
              name: { type: :string, description: 'The name of the bill, or its merchant when it has none.' },
              bill_type: { type: :string, enum: %w[bill subscription installment income transfer other] },
              due_on: { type: :string, format: :date },
              effective_due_on: { type: :string, format: :date, description: 'The later of due_on and snoozed_until. Lists and the state go by it.' },
              snoozed_until: { type: :string, format: :date, nullable: true },
              status: { type: :string, enum: %w[scheduled paid skipped missed] },
              state: {
                type: :string,
                enum: %w[upcoming due partial overdue paused paid skipped missed],
                description: 'The status, with an open occurrence told apart by its dates and payments. Overdue ' \
                             'starts after the grace period and wins over partial; paused means the bill is not active.'
              },
              currency: { type: :string },
              minor_unit_conversion: {
                type: :integer,
                description: 'Minor units in one unit of the currency; divide the *_cents values by it. Not always a ' \
                             'power of ten, and other currency tables may differ: HUF has 1 here.'
              },
              expected_amount: { type: :string },
              expected_amount_cents: { type: :integer, description: 'Expected amount in currency minor units' },
              paid_amount: { type: :string },
              paid_amount_cents: { type: :integer, description: 'Sum of the confirmed payments in currency minor units' },
              remaining_amount: { type: :string },
              remaining_amount_cents: { type: :integer, description: 'What is left to pay in currency minor units, never negative' },
              amount_overridden: {
                type: :boolean,
                description: 'Whether the occurrence has an expected amount of its own instead of following the bill. ' \
                             'Set by override_amount, and by a payment, closing or a later price change.'
              },
              autopay: { type: :boolean },
              payment_url: { type: :string, nullable: true },
              can_change: { type: :boolean, description: 'Whether the caller may change the occurrence: the account is writable, or there is none.' },
              account: { '$ref' => '#/components/schemas/Account', nullable: true },
              merchant: { '$ref' => '#/components/schemas/Merchant', nullable: true },
              payments: {
                type: :array,
                items: { '$ref' => '#/components/schemas/RecurringPayment' },
                description: 'Confirmed payments and suggested ones, oldest first. Only confirmed ones count in paid_amount. ' \
                             'Leaves out suggestions whose transaction the caller may not see.'
              },
              recorded_payment_id: {
                type: :string,
                format: :uuid,
                description: 'Only in the answer to mark_paid and to recording a payment. Pass the one of mark_paid to reopen as discard_payment_id to undo.'
              }
            }
          },
          RecurringPayment: {
            type: :object,
            required: %w[id state paid_on amount amount_cents linked match_confidence match_reasons transaction],
            properties: {
              id: { type: :string, format: :uuid },
              state: { type: :string, enum: %w[suggested confirmed], description: 'A suggested payment waits for confirm or reject.' },
              paid_on: { type: :string, format: :date },
              amount: { type: :string, description: 'What the payment settles of the occurrence, in the currency of the occurrence' },
              amount_cents: { type: :integer, description: 'Amount in currency minor units, scaled by minor_unit_conversion of the occurrence' },
              linked: { type: :boolean, description: 'Whether a transaction is linked, even if the caller may not see it.' },
              match_confidence: { type: :number, nullable: true, description: '0 to 1, only for payments found by matching' },
              match_reasons: { '$ref' => '#/components/schemas/RecurringMatchReasons' },
              transaction: {
                allOf: [ { '$ref' => '#/components/schemas/RecurringPaymentTransaction' } ],
                nullable: true,
                description: 'Null when none is linked, or when its account is not shared with the caller.'
              }
            }
          },
          RecurringMatchReasons: {
            type: :array,
            items: { type: :string, enum: Api::V1::BillChanges::MATCH_REASONS },
            description: 'What speaks for the match: the same merchant, a known name, the same transfer, the bank reference ' \
                         'in the note, or an amount or date near the expected one.'
          },
          RecurringPaymentTransaction: {
            type: :object,
            required: %w[id name date amount amount_cents currency minor_unit_conversion account],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              date: { type: :string, format: :date },
              amount: { type: :string },
              amount_cents: { type: :integer, description: 'Amount in minor units of its own currency. Positive is an outflow, negative an inflow.' },
              currency: { type: :string },
              minor_unit_conversion: { type: :integer, description: 'Minor units in one unit of the currency; divide the *_cents values by it.' },
              account: { '$ref' => '#/components/schemas/Account' }
            }
          },
          RecurringPaymentCandidate: {
            allOf: [
              { '$ref' => '#/components/schemas/RecurringPaymentTransaction' },
              {
                type: :object,
                required: %w[match_reasons remaining_amount remaining_amount_cents],
                properties: {
                  match_reasons: { '$ref' => '#/components/schemas/RecurringMatchReasons' },
                  remaining_amount: { type: :string, nullable: true },
                  remaining_amount_cents: {
                    type: :integer,
                    nullable: true,
                    description: 'What other bills leave of the transaction. Null when none uses it, 0 when it cannot be linked.'
                  }
                }
              }
            ]
          },
          RecurringPaymentCandidates: {
            type: :object,
            required: %w[ranked others],
            properties: {
              ranked: {
                type: :array,
                items: { '$ref' => '#/components/schemas/RecurringPaymentCandidate' },
                description: 'Likely payments, best first. Empty when searching.'
              },
              others: {
                type: :array,
                items: { '$ref' => '#/components/schemas/RecurringPaymentCandidate' },
                description: 'Up to 15 further transactions around the due date, or the ones found, by nearness of the amount.'
              }
            }
          },
          RecurringSuggestion: {
            allOf: [
              { '$ref' => '#/components/schemas/RecurringTransaction' },
              {
                type: :object,
                required: %w[display_name minor_unit_conversion can_change],
                properties: {
                  display_name: { type: :string, nullable: true, description: 'The name, or that of the merchant when it has none.' },
                  minor_unit_conversion: { type: :integer, description: 'Minor units in one unit of the currency; divide the *_cents values by it.' },
                  can_change: { type: :boolean, description: 'Whether the caller may confirm or dismiss it.' }
                }
              }
            ]
          },
          RecurringSuggestionCollection: {
            type: :object,
            required: %w[recurring_suggestions pagination],
            properties: {
              recurring_suggestions: {
                type: :array,
                items: { '$ref' => '#/components/schemas/RecurringSuggestion' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          RecurringOccurrenceCollection: {
            type: :object,
            required: %w[recurring_occurrences pagination],
            properties: {
              recurring_occurrences: {
                type: :array,
                items: { '$ref' => '#/components/schemas/RecurringOccurrence' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          Transaction: {
            type: :object,
            required: %w[id entry_id date amount amount_decimal currency name classification kind excluded split_parent split_child pending transfer_hint possible_duplicate account tags created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              entry_id: {
                type: :string,
                format: :uuid,
                description: 'Id of the underlying entry. Web routes for a single transaction, such as /transactions/{entry_id}, use this id rather than id.'
              },
              date: { type: :string, format: :date },
              amount: { type: :string, description: 'Formatted amount, rounded to the currency display precision' },
              amount_decimal: {
                type: :string,
                description: 'Exact stored amount as an unrounded, locale-independent decimal string. Positive is an outflow, negative an inflow.'
              },
              currency: { type: :string },
              name: { type: :string },
              notes: { type: :string, nullable: true },
              external_id: { type: :string, nullable: true },
              source: { type: :string, nullable: true },
              user_modified: { type: :boolean },
              classification: { type: :string },
              kind: {
                type: :string,
                enum: Transaction.kinds.keys,
                description: 'How budgets and reports treat the transaction. loan_payment counts as an expense; ' \
                             'investment_contribution does too when the family counts investment contributions as ' \
                             'spending, and is otherwise reported as invested and left out of spending and income; ' \
                             'funds_movement, cc_payment and one_time are left out of budget totals.'
              },
              excluded: { type: :boolean, description: 'Whether the transaction is excluded from budget and report totals. Splitting a transaction marks it excluded.' },
              split_parent: { type: :boolean, description: 'Whether the transaction has been split; its amount is then carried by its split children.' },
              split_child: { type: :boolean, description: 'Whether the transaction is one part of a split; only that split can change or delete it.' },
              pending: { type: :boolean, description: 'Whether the bank reports the transaction as pending, that is not booked yet.' },
              investment_activity_label: {
                type: :string,
                nullable: true,
                description: 'Investment activity of a brokerage cash row, such as Dividend, Interest or Fee'
              },
              provider_type: {
                type: :string,
                nullable: true,
                description: "The importing provider's type for the row, such as IBKR's \"Withholding Tax\", when one is recorded. For CoinSpot, Sure sets it from the kind of movement."
              },
              security_id: {
                type: :string,
                format: :uuid,
                nullable: true,
                description: 'Sure security the row relates to (for example the one that paid a dividend), when the importer recorded it. GET /api/v1/securities/{id} finds it only if an account holds or has traded it.'
              },
              exchange_rate: {
                type: :number,
                nullable: true,
                description: "Rate from the transaction's currency to the account's currency stored on it. Null when none is stored or the transaction is in the account's currency."
              },
              amount_currency: {
                type: :string,
                description: 'Currency of the amount, always the same as currency on a transaction.'
              },
              account: { '$ref' => '#/components/schemas/Account' },
              category: { '$ref' => '#/components/schemas/Category', nullable: true },
              merchant: { '$ref' => '#/components/schemas/Merchant', nullable: true },
              tags: {
                type: :array,
                items: { '$ref' => '#/components/schemas/Tag' }
              },
              transfer: { '$ref' => '#/components/schemas/Transfer', nullable: true },
              transfer_hint: {
                type: :boolean,
                description: 'Whether an opposite transaction in another account the user can write to could make this one a transfer; the web list then shows a "Transfer?" hint.'
              },
              possible_duplicate: {
                type: :boolean,
                description: 'Whether this pending transaction has probably been booked as another one, which the user has not dismissed; the web list then shows a "Duplicate?" hint. GET /api/v1/transactions/{transaction_id}/pending_duplicate returns that transaction.'
              },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          TransactionCollection: {
            type: :object,
            required: %w[transactions pagination],
            properties: {
              transactions: {
                type: :array,
                items: { '$ref' => '#/components/schemas/Transaction' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          TransferMatchOptions: {
            type: :object,
            required: %w[candidates accounts],
            properties: {
              candidates: {
                type: :array,
                description: 'Opposite transactions in accounts the user can write to that could pair with this one.',
                items: {
                  type: :object,
                  required: %w[transaction days_apart previously_rejected],
                  properties: {
                    transaction: { '$ref' => '#/components/schemas/TransferTransactionSide' },
                    days_apart: { type: :integer, minimum: 0 },
                    previously_rejected: { type: :boolean, description: 'Whether this pair was rejected before, as an auto-match or with "Not a transfer".' }
                  }
                }
              },
              accounts: {
                type: :array,
                description: 'Accounts the user can write to where the missing side of the transfer can be booked instead.',
                items: {
                  type: :object,
                  required: %w[id name account_type currency],
                  properties: {
                    id: { type: :string, format: :uuid },
                    name: { type: :string },
                    account_type: { type: :string },
                    currency: { type: :string }
                  }
                }
              }
            }
          },
          TransferMatchRequest: {
            type: :object,
            required: %w[transfer_match],
            properties: {
              transfer_match: {
                type: :object,
                description: 'Exactly one of counterpart_transaction_id or target_account_id.',
                properties: {
                  counterpart_transaction_id: { type: :string, format: :uuid, description: 'A candidate transaction to pair with.' },
                  target_account_id: { type: :string, format: :uuid, description: 'An account to book the missing side in.' }
                }
              }
            }
          },
          CategorizationGroup: {
            type: :object,
            required: %w[name grouping_key transaction_type transactions_count totals transactions],
            properties: {
              name: { type: :string },
              grouping_key: { type: :string, description: 'The text a rule for this group looks for in transaction names.' },
              transaction_type: { type: :string, enum: %w[income expense] },
              transactions_count: { type: :integer, description: 'All transactions of the group, also those left out of transactions.' },
              totals: {
                type: :array,
                description: 'Total of the whole group per currency.',
                items: {
                  type: :object,
                  required: %w[currency amount amount_cents],
                  properties: {
                    currency: { type: :string },
                    amount: { type: :string },
                    amount_cents: { type: :integer, description: 'Unsigned amount in currency minor units' }
                  }
                }
              },
              transactions: {
                type: :array,
                description: 'Newest first, at most 100.',
                items: { '$ref' => '#/components/schemas/TransferTransactionSide' }
              }
            }
          },
          CategorizationGroups: {
            type: :object,
            required: %w[uncategorized_count recent_category_ids can_create_rules has_more groups],
            properties: {
              uncategorized_count: { type: :integer, description: 'Uncategorized transactions in all groups.' },
              recent_category_ids: {
                type: :array,
                description: 'Categories the family picked last, latest first.',
                items: { type: :string, format: :uuid }
              },
              can_create_rules: { type: :boolean, description: 'False for guests.' },
              has_more: { type: :boolean, description: 'Whether there are groups after these.' },
              groups: { type: :array, items: { '$ref' => '#/components/schemas/CategorizationGroup' } }
            }
          },
          CategorizationRequest: {
            type: :object,
            required: %w[categorization],
            properties: {
              categorization: {
                type: :object,
                required: %w[category_id transaction_ids],
                properties: {
                  category_id: { type: :string, format: :uuid },
                  transaction_ids: { type: :array, minItems: 1, maxItems: 100, items: { type: :string, format: :uuid } },
                  create_rule: { type: :boolean, description: 'Also create a rule that gives the category to transactions of this type whose name contains grouping_key. Not for guests.' },
                  grouping_key: { type: :string, description: 'Required with create_rule.' },
                  transaction_type: { type: :string, enum: %w[income expense], description: 'Required with create_rule.' }
                }
              }
            }
          },
          Categorization: {
            type: :object,
            required: %w[categorized_transaction_ids skipped_transaction_ids uncategorized_count rule rule_failed undo_token],
            properties: {
              categorized_transaction_ids: { type: :array, items: { type: :string, format: :uuid } },
              skipped_transaction_ids: {
                type: :array,
                description: 'Transactions left alone, because they are gone, got a category meanwhile or may not be changed by the user.',
                items: { type: :string, format: :uuid }
              },
              uncategorized_count: { type: :integer },
              rule: {
                type: :object,
                nullable: true,
                required: %w[id name],
                properties: {
                  id: { type: :string, format: :uuid },
                  name: { type: :string }
                }
              },
              rule_failed: { type: :boolean, description: 'Whether the transactions were categorized, but the requested rule could not be created.' },
              undo_token: { type: :string, nullable: true, description: 'Takes the categorization back within an hour. Null when nothing was categorized.' }
            }
          },
          CategorizationUndo: {
            type: :object,
            required: %w[restored_transaction_ids skipped_transaction_ids rule_kept rule_had_run uncategorized_count],
            properties: {
              restored_transaction_ids: { type: :array, items: { type: :string, format: :uuid } },
              skipped_transaction_ids: {
                type: :array,
                description: 'Transactions left alone, because their category changed again or the user may no longer change them.',
                items: { type: :string, format: :uuid }
              },
              rule_kept: { type: :boolean, description: 'Whether the rule created with it stays, because it was edited since.' },
              rule_had_run: { type: :boolean, description: 'Whether that rule has run already. Other transactions it categorized keep the category.' },
              uncategorized_count: { type: :integer }
            }
          },
          PendingDuplicate: {
            type: :object,
            required: %w[transaction in_transfer can_merge can_dismiss suggestion candidates pagination],
            properties: {
              transaction: { '$ref' => '#/components/schemas/TransferTransactionSide' },
              in_transfer: { type: :boolean, description: 'Whether the transaction is one side of a transfer, also an unconfirmed one. Merging deletes that transfer and its fee transactions.' },
              can_merge: { type: :boolean, description: 'Whether the transaction is pending and the user may merge it.' },
              can_dismiss: { type: :boolean, description: 'Whether the user may dismiss the suggestion.' },
              suggestion: {
                allOf: [ { '$ref' => '#/components/schemas/TransferTransactionSide' } ],
                nullable: true,
                description: 'The posted transaction this one has probably been booked as. Null without a suggestion, or when it was dismissed.'
              },
              candidates: {
                type: :array,
                description: 'Posted transactions of the same account and currency to merge with, newest first, without the fees of its own transfer. Empty unless the transaction is pending.',
                items: { '$ref' => '#/components/schemas/TransferTransactionSide' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          PendingDuplicateMergeRequest: {
            type: :object,
            required: %w[pending_duplicate],
            properties: {
              pending_duplicate: {
                type: :object,
                required: %w[posted_transaction_id],
                properties: {
                  posted_transaction_id: { type: :string, format: :uuid, description: 'The suggested transaction or one of the candidates.' }
                }
              }
            }
          },
          TransferTransactionSide: {
            type: :object,
            required: %w[id entry_id date amount amount_cents currency name kind account],
            properties: {
              id: { type: :string, format: :uuid },
              entry_id: { type: :string, format: :uuid },
              date: { type: :string, format: :date },
              amount: { type: :string },
              amount_cents: { type: :integer, description: 'Signed amount in currency minor units' },
              currency: { type: :string },
              name: { type: :string },
              kind: { type: :string },
              account: {
                type: :object,
                required: %w[id name account_type],
                properties: {
                  id: { type: :string, format: :uuid },
                  name: { type: :string },
                  account_type: { type: :string, nullable: true }
                }
              }
            }
          },
          TransferDecision: {
            type: :object,
            required: %w[id status date amount amount_cents currency transfer_type inflow_transaction outflow_transaction created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              status: { type: :string, enum: %w[pending confirmed] },
              date: { type: :string, format: :date },
              amount: { type: :string },
              amount_cents: { type: :integer, description: 'Absolute transfer amount in currency minor units' },
              currency: { type: :string },
              transfer_type: { type: :string, enum: %w[transfer liability_payment loan_payment] },
              notes: { type: :string, nullable: true },
              source_fee_amount: { type: :string, nullable: true, description: 'Fee charged to the source account' },
              source_fee_currency: { type: :string, nullable: true },
              destination_fee_amount: { type: :string, nullable: true, description: 'Fee deducted from the destination account' },
              destination_fee_currency: { type: :string, nullable: true },
              inflow_transaction: { '$ref' => '#/components/schemas/TransferTransactionSide' },
              outflow_transaction: { '$ref' => '#/components/schemas/TransferTransactionSide' },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          TransferDetails: {
            type: :object,
            required: %w[id status transfer_type notes outflow_transaction inflow_transaction fee_transactions category_editable category tag_ids investment_contribution_switchable investment_contribution can_update can_update_tags can_remove can_mark_as_recurring transactions],
            properties: {
              id: { type: :string, format: :uuid },
              status: { type: :string, enum: %w[pending confirmed] },
              transfer_type: { type: :string, enum: %w[transfer liability_payment loan_payment] },
              notes: { type: :string, nullable: true },
              outflow_transaction: {
                nullable: true,
                description: 'Null when its account is not shared with the user.',
                allOf: [ { '$ref' => '#/components/schemas/TransferTransactionSide' } ]
              },
              inflow_transaction: {
                nullable: true,
                description: 'Null when its account is not shared with the user.',
                allOf: [ { '$ref' => '#/components/schemas/TransferTransactionSide' } ]
              },
              fee_transactions: { type: :array, items: { '$ref' => '#/components/schemas/TransferTransactionSide' } },
              category_editable: { type: :boolean, description: 'False for transfers that budgets leave out, which take no category.' },
              category: {
                type: :object,
                nullable: true,
                properties: { id: { type: :string, format: :uuid }, name: { type: :string } }
              },
              tag_ids: { type: :array, items: { type: :string, format: :uuid } },
              investment_contribution_switchable: { type: :boolean },
              investment_contribution: { type: :boolean, description: 'Whether the transfer counts as an investment contribution.' },
              can_update: { type: :boolean },
              can_update_tags: { type: :boolean },
              can_remove: { type: :boolean },
              can_mark_as_recurring: { type: :boolean },
              transactions: {
                type: :array,
                description: 'Both sides and the fees, as far as the user can see their accounts.',
                items: { '$ref' => '#/components/schemas/Transaction' }
              }
            }
          },
          TransferRemoval: {
            type: :object,
            required: %w[transactions removed_transaction_ids],
            properties: {
              transactions: {
                type: :array,
                description: 'The former sides of the transfer, as far as the user can see their accounts.',
                items: { '$ref' => '#/components/schemas/Transaction' }
              },
              removed_transaction_ids: { type: :array, description: 'The deleted fees.', items: { type: :string, format: :uuid } }
            }
          },
          CurrencyExchangeRate: {
            type: :object,
            required: %w[from to date rate],
            properties: {
              from: { type: :string },
              to: { type: :string },
              date: { type: :string, format: :date },
              rate: { type: :string, description: 'Exact decimal: units of `to` for one unit of `from`.' }
            }
          },
          TransferDecisionCollection: {
            type: :object,
            required: %w[transfers pagination],
            properties: {
              transfers: {
                type: :array,
                items: { '$ref' => '#/components/schemas/TransferDecision' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          RejectedTransfer: {
            type: :object,
            required: %w[id inflow_transaction outflow_transaction created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              inflow_transaction: { '$ref' => '#/components/schemas/TransferTransactionSide' },
              outflow_transaction: { '$ref' => '#/components/schemas/TransferTransactionSide' },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          RejectedTransferCollection: {
            type: :object,
            required: %w[rejected_transfers pagination],
            properties: {
              rejected_transfers: {
                type: :array,
                items: { '$ref' => '#/components/schemas/RejectedTransfer' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          AccountChoice: {
            type: :object,
            required: %w[value label],
            properties: { value: { type: :string }, label: { type: :string } }
          },
          AccountForm: {
            type: :object,
            required: %w[default_currency default_opening_balance_date earliest_date currencies account_types rate_types
                         day_count_conventions insurance_rate_types tax_treatments cost_basis_methods area_units
                         mileage_units max_term_months tags],
            properties: {
              default_currency: { type: :string },
              default_opening_balance_date: { type: :string, format: :date },
              earliest_date: { type: :string, format: :date },
              currencies: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[code name],
                  properties: { code: { type: :string }, name: { type: :string } }
                }
              },
              account_types: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[account_type label classification subtype_groups],
                  properties: {
                    account_type: { type: :string },
                    label: { type: :string },
                    classification: { type: :string, enum: %w[asset liability] },
                    subtype_groups: {
                      type: :array,
                      items: {
                        type: :object,
                        required: %w[label subtypes],
                        properties: {
                          label: { type: :string, nullable: true },
                          subtypes: { type: :array, items: { '$ref' => '#/components/schemas/AccountChoice' } }
                        }
                      }
                    }
                  }
                }
              },
              rate_types: { type: :array, items: { '$ref' => '#/components/schemas/AccountChoice' } },
              day_count_conventions: { type: :array, items: { '$ref' => '#/components/schemas/AccountChoice' } },
              insurance_rate_types: { type: :array, items: { '$ref' => '#/components/schemas/AccountChoice' } },
              tax_treatments: { type: :array, items: { '$ref' => '#/components/schemas/AccountChoice' } },
              cost_basis_methods: { type: :array, items: { '$ref' => '#/components/schemas/AccountChoice' } },
              area_units: { type: :array, items: { '$ref' => '#/components/schemas/AccountChoice' } },
              mileage_units: { type: :array, items: { '$ref' => '#/components/schemas/AccountChoice' } },
              max_term_months: { type: :integer },
              tags: {
                type: :array,
                description: 'For the purchase costs of a property',
                items: {
                  type: :object,
                  required: %w[id name],
                  properties: { id: { type: :string, format: :uuid }, name: { type: :string } }
                }
              }
            }
          },
          AccountDetails: {
            type: :object,
            required: %w[id name account_type status currency balance balance_decimal linked permission is_default logo
                         abilities type_details],
            properties: {
              id: { type: :string, format: :uuid },
              name: { type: :string },
              account_type: { type: :string },
              subtype: { type: :string, nullable: true },
              classification: { type: :string },
              status: { type: :string },
              currency: { type: :string },
              balance: { type: :string },
              balance_decimal: { type: :string },
              exclude_from_reports: { type: :boolean },
              institution_name: { type: :string, nullable: true },
              institution_domain: { type: :string, nullable: true },
              notes: { type: :string, nullable: true },
              linked: { type: :boolean, description: 'Whether a provider keeps the account up to date' },
              provider_name: { type: :string, nullable: true },
              enable_category_matcher: { type: :boolean, nullable: true, description: 'Null when the provider does not support it' },
              cost_basis_method: { type: :string, enum: %w[average fifo], nullable: true, description: 'Null for accounts without trades' },
              is_default: { type: :boolean, description: 'Whether the user has new transactions go here by default' },
              permission: { type: :string, enum: %w[owner full_control read_write read_only] },
              logo: {
                type: :object,
                required: %w[url removable],
                properties: {
                  url: { type: :string, nullable: true, description: 'A logo the server stores uses GET /api/v1/accounts/{account_id}/logo with normal API authentication. Other URLs require no Sure credentials.' },
                  removable: { type: :boolean }
                }
              },
              abilities: {
                type: :object,
                description: 'What the user may do with the account',
                required: %w[edit delete unlink set_default reconcile],
                properties: {
                  edit: { type: :boolean },
                  delete: { type: :boolean },
                  unlink: { type: :boolean },
                  set_default: { type: :boolean },
                  reconcile: { type: :boolean }
                }
              },
              type_details: { type: :object, description: 'The fields of the account type, named as in AccountWriteRequest. The purchase_date of a property whose setup is not finished is sent as opening_balance_date.', additionalProperties: true },
              warning: { type: :string, nullable: true, description: 'What could not be applied although the account was saved' },
              card_settings: {
                type: :object,
                nullable: true,
                description: 'Only for credit cards',
                properties: {
                  treat_balance_as_available_credit: { type: :boolean, nullable: true, description: 'Null when the provider does not support it' },
                  has_balance_sign: { type: :boolean },
                  balance_sign_override: { type: :string, enum: %w[credit debt], nullable: true }
                }
              }
            }
          },
          AccountWriteRequest: {
            type: :object,
            required: %w[account],
            properties: {
              account: {
                type: :object,
                properties: {
                  account_type: { type: :string, description: 'Required on create, ignored afterwards' },
                  name: { type: :string, description: 'Required on create' },
                  balance: { type: :string, description: 'Plain decimal, such as "1234.56". Required on create. For a property its purchase price then, its market value later.' },
                  currency: { type: :string, description: 'Defaults to the currency of the family' },
                  opening_balance_date: { type: :string, format: :date, description: 'On create, and with the balance that finishes the setup of a property. Defaults to two years ago; for a property it is the purchase date and defaults to today.' },
                  subtype: { type: :string, nullable: true },
                  institution_name: { type: :string, nullable: true },
                  institution_domain: { type: :string, nullable: true },
                  notes: { type: :string, nullable: true },
                  exclude_from_reports: { type: :boolean },
                  enable_category_matcher: { type: :boolean, description: 'Only on update, where the provider supports it' },
                  cost_basis_method: { type: :string, enum: %w[average fifo], description: 'Only on update, for accounts with trades' },
                  type_details: {
                    type: :object,
                    additionalProperties: true,
                    description: 'Loan: initial_balance, interest_rate, rate_type, down_payment, start_date, term_months, day_count_convention, insurance_rate, insurance_rate_type, principal_only_transfers, rate_changes (effective_date and rate; an update also needs the rate_schedule_snapshot they were read with). Credit card: available_credit, minimum_payment, apr, annual_fee, expiration_date, statement_close_day, due_day. Vehicle: make, model, year, mileage_value, mileage_unit, initial_balance, and on update initial_balance_shown and purchase_date. Property: year_built, area_value, area_unit, cost_tag_id, address (line1, line2, locality, region, country, postal_code). Crypto: tax_treatment.'
                  },
                  card_settings: {
                    type: :object,
                    description: 'Only on update of a connected credit card',
                    properties: {
                      treat_balance_as_available_credit: { type: :boolean },
                      balance_sign_override: { type: :string, enum: %w[credit debt], nullable: true }
                    }
                  }
                }
              }
            }
          },
          AccountReconciliationRequest: {
            type: :object,
            required: %w[reconciled_status],
            properties: { reconciled_status: { type: :string, enum: %w[unreconciled cleared reconciled] } }
          },
          AccountReconciliationResult: {
            type: :object,
            required: %w[updated],
            properties: { updated: { type: :integer, description: 'Number of transactions' } }
          },
          AccountOrder: {
            type: :object,
            required: %w[manual account_ids],
            properties: {
              manual: { type: :boolean },
              account_ids: {
                type: :object,
                description: 'Account IDs in order, by account type',
                additionalProperties: { type: :array, items: { type: :string, format: :uuid } }
              }
            }
          },
          AccountOrderRequest: {
            type: :object,
            required: %w[account_type account_ids],
            properties: {
              account_type: { type: :string },
              account_ids: { type: :array, items: { type: :string, format: :uuid } }
            }
          },
          AccountSharing: {
            type: :object,
            required: %w[owner_name can_manage permission include_in_finances permissions members],
            properties: {
              owner_name: { type: :string, nullable: true },
              can_manage: { type: :boolean },
              permission: { type: :string, enum: %w[owner full_control read_write read_only] },
              include_in_finances: { type: :boolean, nullable: true, description: 'Null for the owner' },
              permissions: { type: :array, items: { type: :string } },
              members: {
                type: :array,
                description: 'The other members of the family. Empty unless the user owns the account.',
                items: {
                  type: :object,
                  required: %w[user_id name shared permission],
                  properties: {
                    user_id: { type: :string, format: :uuid },
                    name: { type: :string },
                    shared: { type: :boolean },
                    permission: { type: :string, enum: %w[full_control read_write read_only], nullable: true }
                  }
                }
              }
            }
          },
          AccountSharingRequest: {
            type: :object,
            required: %w[members],
            properties: {
              members: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[user_id shared],
                  properties: {
                    user_id: { type: :string, format: :uuid },
                    shared: { type: :boolean },
                    permission: { type: :string, enum: %w[full_control read_write read_only], description: 'Defaults to the present one, or read_only' }
                  }
                }
              }
            }
          },
          AccountFinanceInclusionRequest: {
            type: :object,
            required: %w[include_in_finances],
            properties: { include_in_finances: { type: :boolean } }
          },
          AccountLogoCandidates: {
            type: :object,
            required: %w[candidates],
            properties: {
              candidates: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[choice label image current],
                  properties: {
                    choice: { type: :string },
                    label: { type: :string },
                    image: { type: :string, description: 'A data URL or the URL of the image' },
                    current: { type: :boolean }
                  }
                }
              }
            }
          },
          AccountRecalculation: {
            type: :object,
            required: %w[id status in_progress],
            properties: {
              id: { type: :string, format: :uuid, nullable: true, description: 'Null when the account was never recalculated.' },
              status: { type: :string, nullable: true, enum: [ 'pending', 'syncing', 'completed', 'failed', 'stale', nil ] },
              in_progress: { type: :boolean }
            }
          },
          AccountValuation: {
            type: :object,
            required: %w[id date amount currency kind notes],
            properties: {
              id: { type: :string, format: :uuid },
              date: { type: :string, format: :date },
              amount: { type: :string, description: 'Decimal string in major units' },
              currency: { type: :string },
              kind: { type: :string, enum: %w[reconciliation opening_anchor current_anchor] },
              notes: { type: :string, nullable: true }
            }
          },
          AccountValuationCollection: {
            type: :object,
            required: %w[account valuations pagination],
            properties: {
              account: {
                type: :object,
                required: %w[id balance currency can_edit can_add],
                properties: {
                  id: { type: :string, format: :uuid },
                  balance: { type: :string, description: 'Decimal string in major units' },
                  currency: { type: :string },
                  can_edit: { type: :boolean, description: 'Whether the user may change the valuations.' },
                  can_add: { type: :boolean, description: 'Whether the web offers a new balance: not when a provider reports it.' }
                }
              },
              valuations: { type: :array, items: { '$ref' => '#/components/schemas/AccountValuation' } },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          ValuationPreviewRequest: {
            type: :object,
            required: %w[valuation],
            properties: {
              valuation: {
                type: :object,
                required: %w[amount date],
                properties: {
                  amount: { type: :string, description: 'Decimal string in major units of the account currency' },
                  date: { type: :string, format: :date, description: 'Not in the future' },
                  valuation_id: { type: :string, format: :uuid, description: 'The valuation to change. Leave out for a new one.' }
                }
              }
            }
          },
          ValuationPreview: {
            type: :object,
            required: %w[date currency new_balance old_balance holdings_value cash_balance replaces],
            properties: {
              date: { type: :string, format: :date },
              currency: { type: :string },
              new_balance: { type: :string },
              old_balance: { type: :string, nullable: true, description: 'The balance calculated so far for that date, or for the current date of the valuation to change. Null when there is none.' },
              holdings_value: { type: :string, nullable: true, description: 'Investment accounts only' },
              cash_balance: { type: :string, nullable: true, description: 'Investment accounts only' },
              replaces: {
                type: :object,
                nullable: true,
                description: 'The valuation of the same date that saving overwrites.',
                required: %w[id amount kind],
                properties: {
                  id: { type: :string, format: :uuid },
                  amount: { type: :string },
                  kind: { type: :string }
                }
              }
            }
          },
          Valuation: {
            type: :object,
            required: %w[id date amount currency kind account created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              date: { type: :string, format: :date },
              amount: { type: :string },
              currency: { type: :string },
              notes: { type: :string, nullable: true },
              kind: { type: :string },
              account: { '$ref' => '#/components/schemas/Account' },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          ValuationCollection: {
            type: :object,
            required: %w[valuations pagination],
            properties: {
              valuations: {
                type: :array,
                items: { '$ref' => '#/components/schemas/Valuation' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          DeleteResponse: {
            type: :object,
            required: %w[message],
            properties: {
              message: { type: :string }
            }
          },
          ImportConfiguration: {
            type: :object,
            properties: {
              date_col_label: { type: :string, nullable: true },
              amount_col_label: { type: :string, nullable: true },
              name_col_label: { type: :string, nullable: true },
              category_col_label: { type: :string, nullable: true },
              tags_col_label: { type: :string, nullable: true },
              notes_col_label: { type: :string, nullable: true },
              account_col_label: { type: :string, nullable: true },
              date_format: { type: :string, nullable: true },
              number_format: { type: :string, nullable: true },
              signage_convention: { type: :string, nullable: true }
            }
          },
          ImportStats: {
            type: :object,
            required: %w[rows_count valid_rows_count invalid_rows_count mappings_count unassigned_mappings_count],
            properties: {
              rows_count: { type: :integer, minimum: 0 },
              valid_rows_count: { type: :integer, minimum: 0 },
              invalid_rows_count: { type: :integer, minimum: 0 },
              mappings_count: { type: :integer, minimum: 0 },
              unassigned_mappings_count: { type: :integer, minimum: 0 }
            }
          },
          ImportVerificationReadback: {
            type: :object,
            description: 'SureImport only. Expected NDJSON counts compared to family-scoped database readback after publish.',
            properties: {
              status: { type: :string, enum: %w[not_verified matched mismatch failed reverted] },
              checked_at: { type: :string, format: :'date-time', nullable: true },
              expected_record_counts: {
                type: :object,
                additionalProperties: { type: :integer }
              },
              before_counts: {
                type: :object,
                additionalProperties: { type: :integer }
              },
              after_counts: {
                type: :object,
                additionalProperties: { type: :integer }
              },
              actual_delta_counts: {
                type: :object,
                additionalProperties: { type: :integer }
              },
              checked_counts: {
                type: :object,
                additionalProperties: { type: :integer }
              },
              mismatches: {
                type: :object,
                additionalProperties: {
                  type: :object,
                  required: %w[expected actual],
                  properties: {
                    expected: { type: :integer },
                    actual: { type: :integer }
                  }
                }
              },
              error: { type: :string, nullable: true }
            }
          },
          ImportVerification: {
            type: :object,
            description: 'SureImport only. Captured at upload and completed after import publish.',
            required: %w[expected_record_counts readback],
            properties: {
              expected_record_counts: {
                type: :object,
                additionalProperties: { type: :integer }
              },
              readback: { '$ref' => '#/components/schemas/ImportVerificationReadback' }
            }
          },
          ImportPreflightContent: {
            type: :object,
            required: %w[filename content_type byte_size],
            properties: {
              filename: { type: :string },
              content_type: { type: :string },
              byte_size: { type: :integer, minimum: 0 }
            }
          },
          ImportPreflightError: {
            type: :object,
            required: %w[code message],
            properties: {
              code: { type: :string },
              message: { type: :string }
            }
          },
          ImportPreflightStats: {
            type: :object,
            required: %w[rows_count],
            properties: {
              rows_count: {
                type: :integer,
                minimum: 0,
                description: 'CSV parsed non-header rows, or nonblank Sure NDJSON lines.'
              },
              valid_rows_count: {
                type: :integer,
                minimum: 0,
                description: 'SureImport only. Valid NDJSON records.'
              },
              invalid_rows_count: {
                type: :integer,
                minimum: 0,
                description: 'SureImport only. Invalid NDJSON records. CSV malformed content returns a 422 instead.'
              },
              entity_counts: {
                type: :object,
                additionalProperties: { type: :integer },
                nullable: true
              },
              record_type_counts: {
                type: :object,
                additionalProperties: { type: :integer },
                nullable: true
              }
            }
          },
          ImportPreflight: {
            type: :object,
            required: %w[type valid content stats errors warnings],
            properties: {
              type: { type: :string, enum: Import::Preflight::IMPORT_TYPES },
              valid: { type: :boolean },
              content: { '$ref' => '#/components/schemas/ImportPreflightContent' },
              stats: { '$ref' => '#/components/schemas/ImportPreflightStats' },
              headers: {
                type: :array,
                items: { type: :string },
                nullable: true
              },
              required_headers: {
                type: :array,
                items: { type: :string },
                nullable: true
              },
              missing_required_headers: {
                type: :array,
                items: { type: :string },
                nullable: true
              },
              errors: {
                type: :array,
                items: { '$ref' => '#/components/schemas/ImportPreflightError' }
              },
              warnings: {
                type: :array,
                items: { type: :string }
              }
            }
          },
          ImportPreflightResponse: {
            type: :object,
            required: %w[data],
            properties: {
              data: { '$ref' => '#/components/schemas/ImportPreflight' }
            }
          },
          ImportStatusSummary: {
            type: :object,
            required: %w[uploaded configured terminal],
            properties: {
              uploaded: { type: :boolean },
              configured: { type: :boolean },
              terminal: { type: :boolean }
            }
          },
          ImportStatusDetail: {
            allOf: [
              { '$ref' => '#/components/schemas/ImportStatusSummary' },
              {
                type: :object,
                required: %w[cleaned publishable revertable],
                properties: {
                  cleaned: { type: :boolean },
                  publishable: { type: :boolean },
                  revertable: { type: :boolean }
                }
              }
            ]
          },
          ImportSummary: {
            type: :object,
            required: %w[id type status created_at updated_at status_detail],
            properties: {
              id: { type: :string, format: :uuid },
              type: { type: :string, enum: Import::TYPES },
              status: { type: :string, enum: %w[pending complete importing reverting revert_failed failed] },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' },
              account_id: { type: :string, format: :uuid, nullable: true },
              rows_count: { type: :integer, minimum: 0 },
              error: { type: :string, nullable: true },
              status_detail: { '$ref' => '#/components/schemas/ImportStatusSummary' }
            }
          },
          ImportDetail: {
            type: :object,
            required: %w[id type status created_at updated_at status_detail configuration stats],
            properties: {
              id: { type: :string, format: :uuid },
              type: { type: :string, enum: Import::TYPES },
              status: { type: :string, enum: %w[pending complete importing reverting revert_failed failed] },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' },
              account_id: { type: :string, format: :uuid, nullable: true },
              error: { type: :string, nullable: true },
              status_detail: { '$ref' => '#/components/schemas/ImportStatusDetail' },
              configuration: { '$ref' => '#/components/schemas/ImportConfiguration' },
              stats: { '$ref' => '#/components/schemas/ImportStats' },
              verification: { '$ref' => '#/components/schemas/ImportVerification' }
            }
          },
          ImportCollection: {
            type: :object,
            required: %w[data meta],
            properties: {
              data: {
                type: :array,
                items: { '$ref' => '#/components/schemas/ImportSummary' }
              },
              meta: {
                type: :object,
                required: %w[current_page total_pages total_count per_page],
                properties: {
                  current_page: { type: :integer, minimum: 1 },
                  next_page: { type: :integer, nullable: true },
                  prev_page: { type: :integer, nullable: true },
                  total_pages: { type: :integer, minimum: 0 },
                  total_count: { type: :integer, minimum: 0 },
                  per_page: { type: :integer, minimum: 1 }
                }
              }
            }
          },
          ImportResponse: {
            type: :object,
            required: %w[data],
            properties: {
              data: { '$ref' => '#/components/schemas/ImportDetail' }
            }
          },
          ImportSessionChunk: {
            type: :object,
            required: %w[id sequence status rows_count summary created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              sequence: { type: :integer, minimum: 1 },
              client_chunk_id: { type: :string, nullable: true },
              status: { type: :string, enum: %w[pending importing complete failed] },
              rows_count: { type: :integer, minimum: 0 },
              summary: {
                type: :object,
                additionalProperties: {
                  type: :object,
                  additionalProperties: { type: :integer }
                }
              },
              error: {
                type: :object,
                nullable: true,
                additionalProperties: true
              },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          ImportSession: {
            type: :object,
            required: %w[id type status chunks_count summary chunks created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              type: { type: :string, enum: %w[SureImport] },
              status: { type: :string, enum: %w[pending importing complete failed] },
              client_session_id: { type: :string, nullable: true },
              expected_chunks: { type: :integer, nullable: true, minimum: 1 },
              chunks_count: { type: :integer, minimum: 0 },
              summary: {
                type: :object,
                additionalProperties: {
                  type: :object,
                  additionalProperties: { type: :integer }
                }
              },
              error: {
                type: :object,
                nullable: true,
                additionalProperties: true
              },
              chunks: {
                type: :array,
                items: { '$ref' => '#/components/schemas/ImportSessionChunk' }
              },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          ImportSessionResponse: {
            type: :object,
            required: %w[data],
            properties: {
              data: { '$ref' => '#/components/schemas/ImportSession' }
            }
          },
          ProviderConnectionInstitution: {
            type: :object,
            required: %w[name],
            properties: {
              name: { type: :string, nullable: true },
              domain: { type: :string, nullable: true },
              url: { type: :string, nullable: true }
            }
          },
          ProviderConnectionAccounts: {
            type: :object,
            required: %w[total_count linked_count unlinked_count],
            properties: {
              total_count: { type: :integer, minimum: 0 },
              linked_count: { type: :integer, minimum: 0 },
              unlinked_count: { type: :integer, minimum: 0 }
            }
          },
          ProviderConnectionSyncLatest: {
            type: :object,
            required: %w[id status created_at],
            properties: {
              id: { type: :string, format: :uuid },
              status: { type: :string },
              created_at: { type: :string, format: :'date-time' },
              syncing_at: { type: :string, format: :'date-time', nullable: true },
              completed_at: { type: :string, format: :'date-time', nullable: true },
              failed_at: { type: :string, format: :'date-time', nullable: true },
              error: {
                type: :object,
                nullable: true,
                description: "Sanitized latest sync error summary. Null when the latest sync is not failed or stale, or was cancelled.",
                required: %w[present],
                properties: {
                  present: { type: :boolean, description: "Always true when this object is present." },
                  message: { type: :string, nullable: true, description: "Stable sanitized error category message; raw provider error text is never exposed." }
                }
              }
            }
          },
          ProviderConnectionSync: {
            type: :object,
            required: %w[syncing],
            properties: {
              syncing: { type: :boolean },
              status_summary: { type: :string, nullable: true },
              last_synced_at: { type: :string, format: :'date-time', nullable: true },
              latest: {
                allOf: [ { '$ref' => '#/components/schemas/ProviderConnectionSyncLatest' } ],
                nullable: true
              }
            }
          },
          ProviderConnectionSchedule: {
            type: :object,
            required: %w[sync_interval_minutes next_sync_at],
            properties: {
              sync_interval_minutes: { type: :integer, enum: SyncSchedule::INTERVALS, nullable: true, description: 'Null with the usual sync only' },
              next_sync_at: { type: :string, format: :'date-time', nullable: true }
            }
          },
          ProviderConnectionControls: {
            type: :object,
            description: 'What the signed-in user may do with the connection',
            required: %w[can_sync can_cancel can_schedule sync_interval_minutes next_sync_at],
            properties: {
              can_sync: { type: :boolean, description: 'False also where a sync needs a login in the browser' },
              can_cancel: { type: :boolean, description: 'Whether the latest sync runs and may be cancelled' },
              can_schedule: { type: :boolean },
              sync_interval_minutes: { type: :integer, enum: SyncSchedule::INTERVALS, nullable: true, description: 'Null with the usual sync only' },
              next_sync_at: { type: :string, format: :'date-time', nullable: true }
            }
          },
          ProviderConnection: {
            type: :object,
            required: %w[id provider provider_type name status requires_update credentials_configured scheduled_for_deletion pending_account_setup institution accounts sync visible controls created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              provider: { type: :string },
              provider_type: { type: :string },
              name: { type: :string },
              status: { type: :string, nullable: true },
              requires_update: { type: :boolean, nullable: true, description: "False when the provider item does not expose this status." },
              credentials_configured: { type: :boolean, nullable: true, description: "False when credential readiness is unknown." },
              scheduled_for_deletion: { type: :boolean, nullable: true, description: "False when the provider item does not expose this status." },
              pending_account_setup: { type: :boolean, nullable: true, description: "False when account setup state is unknown." },
              institution: { '$ref' => '#/components/schemas/ProviderConnectionInstitution' },
              accounts: { '$ref' => '#/components/schemas/ProviderConnectionAccounts' },
              sync: { '$ref' => '#/components/schemas/ProviderConnectionSync' },
              visible: { type: :boolean, description: 'Whether the web shows this connection to the signed-in user beside their accounts' },
              controls: { '$ref' => '#/components/schemas/ProviderConnectionControls' },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          ProviderConnectionCollection: {
            type: :object,
            required: %w[data],
            properties: {
              data: {
                type: :array,
                items: { '$ref' => '#/components/schemas/ProviderConnection' }
              }
            }
          },
          ImportRowMapping: {
            type: :object,
            required: %w[key type value create_when_empty creatable mappable],
            properties: {
              key: { type: :string, nullable: true },
              type: { type: :string },
              value: { type: :string, nullable: true },
              create_when_empty: { type: :boolean },
              creatable: { type: :boolean },
              mappable: {
                type: :object,
                nullable: true,
                properties: {
                  id: { type: :string, format: :uuid },
                  type: { type: :string },
                  name: { type: :string, nullable: true }
                }
              }
            }
          },
          ImportRowDiagnostic: {
            type: :object,
            required: %w[id row_number valid errors fields mappings],
            properties: {
              id: { type: :string, format: :uuid },
              row_number: { type: :integer, minimum: 1 },
              valid: { type: :boolean },
              errors: {
                type: :array,
                items: { type: :string }
              },
              fields: {
                type: :object,
                properties: {
                  account: { type: :string, nullable: true },
                  date: { type: :string, nullable: true },
                  qty: { type: :string, nullable: true },
                  ticker: { type: :string, nullable: true },
                  exchange_operating_mic: { type: :string, nullable: true },
                  price: { type: :string, nullable: true },
                  amount: { type: :string, nullable: true },
                  currency: { type: :string, nullable: true },
                  name: { type: :string, nullable: true },
                  category: { type: :string, nullable: true },
                  tags: { type: :string, nullable: true },
                  entity_type: { type: :string, nullable: true },
                  notes: { type: :string, nullable: true },
                  active: { type: :boolean, nullable: true },
                  effective_date: { type: :string, nullable: true },
                  conditions: { type: :string, nullable: true },
                  actions: { type: :string, nullable: true }
                }
              },
              mappings: {
                type: :object,
                properties: {
                  account: { '$ref' => '#/components/schemas/ImportRowMapping' },
                  category: { '$ref' => '#/components/schemas/ImportRowMapping' },
                  account_type: { '$ref' => '#/components/schemas/ImportRowMapping' },
                  tags: {
                    type: :array,
                    items: { '$ref' => '#/components/schemas/ImportRowMapping' }
                  }
                }
              }
            }
          },
          ImportRowDiagnosticCollection: {
            type: :object,
            required: %w[data meta],
            properties: {
              data: {
                type: :array,
                items: { '$ref' => '#/components/schemas/ImportRowDiagnostic' }
              },
              meta: {
                type: :object,
                required: %w[current_page total_pages total_count per_page],
                properties: {
                  current_page: { type: :integer, minimum: 1 },
                  next_page: { type: :integer, nullable: true },
                  prev_page: { type: :integer, nullable: true },
                  total_pages: { type: :integer, minimum: 0 },
                  total_count: { type: :integer, minimum: 0 },
                  per_page: { type: :integer, minimum: 1 }
                }
              }
            }
          },
          SyncableSummary: {
            type: :object,
            required: %w[type id],
            properties: {
              type: { type: :string },
              id: { type: :string, format: :uuid },
              name: { type: :string, nullable: true }
            }
          },
          SyncErrorSummary: {
            type: :object,
            required: %w[message],
            properties: {
              message: { type: :string }
            }
          },
          SyncResource: {
            type: :object,
            required: %w[id status in_progress terminal syncable children_count created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              status: { type: :string, enum: %w[pending syncing completed failed stale] },
              in_progress: { type: :boolean },
              terminal: { type: :boolean },
              syncable: { '$ref' => '#/components/schemas/SyncableSummary' },
              parent_id: { type: :string, format: :uuid, nullable: true },
              children_count: { type: :integer, minimum: 0 },
              window_start_date: { type: :string, format: :date, nullable: true },
              window_end_date: { type: :string, format: :date, nullable: true },
              pending_at: { type: :string, format: :'date-time', nullable: true },
              syncing_at: { type: :string, format: :'date-time', nullable: true },
              completed_at: { type: :string, format: :'date-time', nullable: true },
              failed_at: { type: :string, format: :'date-time', nullable: true },
              error: { nullable: true, allOf: [ { '$ref' => '#/components/schemas/SyncErrorSummary' } ] },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          SyncResponse: {
            type: :object,
            required: %w[data],
            properties: {
              data: { nullable: true, allOf: [ { '$ref' => '#/components/schemas/SyncResource' } ] }
            }
          },
          PresenceSyncResult: {
            type: :object,
            required: %w[status],
            properties: {
              status: {
                type: :string,
                enum: %w[started fresh unavailable],
                description: 'started: a sync runs. fresh: the last one is too recent to start another. unavailable: no sync can run on the user\'s behalf, so none was started.'
              },
              sync_id: { type: :string, format: :uuid, description: 'The started sync, readable at GET /api/v1/syncs/{id}. Only when started.' },
              last_sync_age_seconds: { type: :integer, minimum: 0, description: 'Only when fresh.' },
              retry_after_seconds: { type: :integer, minimum: 0, description: 'Seconds until a request without force can start a sync. When started or fresh.' },
              reason: {
                type: :string,
                enum: %w[no_public_ip no_enable_banking_connection psu_headers_unsatisfiable],
                description: 'Only when unavailable.'
              }
            }
          },
          SyncCollection: {
            type: :object,
            required: %w[data meta],
            properties: {
              data: {
                type: :array,
                maxItems: 100,
                items: { '$ref' => '#/components/schemas/SyncResource' }
              },
              meta: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          AccountTrade: {
            type: :object,
            required: %w[id date name amount currency qty price fee price_currency investment_activity_label notes excluded linked security],
            properties: {
              id: { type: :string, format: :uuid },
              date: { type: :string, format: :date },
              name: { type: :string },
              amount: { type: :string, description: 'Signed decimal string, positive when money leaves the account' },
              currency: { type: :string, description: 'Currency of the amount' },
              qty: { type: :string, description: 'Signed decimal string, negative for a sale, zero for dividends, interest and fees' },
              price: { type: :string, description: 'Decimal string, per share' },
              fee: { type: :string, description: 'Decimal string' },
              price_currency: { type: :string, description: 'Currency of price and fee' },
              investment_activity_label: { type: :string, nullable: true },
              notes: { type: :string, nullable: true },
              excluded: { type: :boolean, description: 'Whether the trade is left out of reports' },
              linked: { type: :boolean, description: 'Whether a provider imported the trade' },
              security: {
                type: :object,
                nullable: true,
                description: 'Null when the trade is about cash',
                required: %w[id ticker name],
                properties: {
                  id: { type: :string, format: :uuid },
                  ticker: { type: :string },
                  name: { type: :string, nullable: true }
                }
              }
            }
          },
          AccountTradeCollection: {
            type: :object,
            required: %w[account securities trades pagination],
            properties: {
              account: {
                type: :object,
                required: %w[id currency can_edit can_add],
                properties: {
                  id: { type: :string, format: :uuid },
                  currency: { type: :string },
                  can_edit: { type: :boolean, description: 'Whether the user may change the trades.' },
                  can_add: { type: :boolean, description: 'Whether the web offers a new trade.' }
                }
              },
              securities: {
                type: :array,
                description: 'Securities the account has held, to choose from for dividends and interest.',
                items: {
                  type: :object,
                  required: %w[id ticker name],
                  properties: {
                    id: { type: :string, format: :uuid },
                    ticker: { type: :string },
                    name: { type: :string, nullable: true }
                  }
                }
              },
              trades: { type: :array, items: { '$ref' => '#/components/schemas/AccountTrade' } },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          AccountTradeUpdateRequest: {
            type: :object,
            required: %w[trade],
            properties: {
              trade: {
                type: :object,
                description: 'What is left out stays as it is.',
                properties: {
                  date: { type: :string, format: :date },
                  notes: { type: :string, nullable: true },
                  excluded: { type: :boolean },
                  nature: { type: :string, enum: %w[outflow inflow], description: 'outflow for a purchase, inflow for a sale' },
                  qty: { type: :string, description: 'Positive decimal string' },
                  price: { type: :string, description: 'Decimal string of at least 0' },
                  fee: { type: :string, description: 'Decimal string of at least 0' },
                  amount: { type: :string, description: 'Without its sign, and only for a trade without a quantity. For others it follows from quantity, price and fee.' }
                }
              }
            }
          },
          SecuritySearch: {
            type: :object,
            required: %w[provider_available securities],
            properties: {
              provider_available: { type: :boolean, description: 'False when no provider is set up. A trade then needs manual_ticker.' },
              securities: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[id ticker name exchange_name currency isin price_provider],
                  properties: {
                    id: { type: :string, description: 'What POST /api/v1/trades takes as ticker' },
                    ticker: { type: :string },
                    name: { type: :string, nullable: true },
                    exchange_name: { type: :string, nullable: true },
                    currency: { type: :string, nullable: true },
                    isin: { type: :string, nullable: true },
                    price_provider: { type: :string, nullable: true }
                  }
                }
              }
            }
          },
          Trade: {
            type: :object,
            required: %w[id date amount currency name qty price account created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              date: { type: :string, format: :date },
              amount: { type: :string },
              currency: { type: :string },
              name: { type: :string },
              notes: { type: :string, nullable: true },
              qty: { type: :string },
              price: { type: :string },
              investment_activity_label: { type: :string, nullable: true },
              fee: { type: :string, description: 'Fee charged on the trade, formatted like price' },
              fee_decimal: { type: :string, description: 'Fee as the exact stored, unrounded, locale-independent decimal string. A purchase fee adds to the cost and a sale fee comes off the proceeds' },
              exchange_rate: {
                type: :number,
                nullable: true,
                description: "Rate to the account's currency stored on the trade, such as one reported by the provider. The cost basis applies it to price and fee, from currency; the cash balance applies it to amount, from amount_currency. The two match unless an edit changed only the amount's currency. It was recorded for currency; when amount_currency differs, the cash balance reuses it unchanged. Null when none is stored or both currencies are the account's."
              },
              amount_currency: {
                type: :string,
                description: "Currency of the trade's amount (the entry's), which the cash balance converts from with exchange_rate. It can differ from currency, the trade's own."
              },
              lot_source_trade_id: { type: :string, format: :uuid, nullable: true, description: 'For a sale, the trade whose lot it names to sell from first. It applies only while the account sells by FIFO; an account that sells by average keeps it but sells from the pooled average.' },
              account: { '$ref' => '#/components/schemas/Account' },
              security: {
                type: :object,
                nullable: true,
                properties: {
                  id: { type: :string, format: :uuid },
                  ticker: { type: :string },
                  name: { type: :string, nullable: true }
                }
              },
              category: {
                type: :object,
                nullable: true,
                properties: {
                  id: { type: :string, format: :uuid },
                  name: { type: :string }
                }
              },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          TradeCollection: {
            type: :object,
            required: %w[trades pagination],
            properties: {
              trades: {
                type: :array,
                items: { '$ref' => '#/components/schemas/Trade' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          Holding: {
            type: :object,
            required: %w[id date qty price amount currency account security created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              date: { type: :string, format: :date },
              qty: { type: :string, description: 'Quantity of shares held' },
              price: { type: :string, description: 'Formatted price per share' },
              amount: { type: :string },
              currency: { type: :string },
              cost_basis_source: { type: :string, nullable: true },
              account: { '$ref' => '#/components/schemas/Account' },
              security: {
                type: :object,
                required: %w[id ticker name],
                properties: {
                  id: { type: :string, format: :uuid },
                  ticker: { type: :string },
                  name: { type: :string, nullable: true }
                }
              },
              avg_cost: { type: :string, nullable: true },
              lots: {
                type: :array,
                nullable: true,
                description: "The position's open lots, the opening lot first and then by acquisition. Present only on the position's latest row, while its lots add up to the holding; null otherwise.",
                items: { '$ref' => '#/components/schemas/HoldingLot' }
              },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          HoldingLot: {
            type: :object,
            required: %w[id opening qty manual_cost],
            properties: {
              id: { type: :string, format: :uuid },
              opening: { type: :boolean, description: 'Units held before the first imported trade' },
              acquired_on: { type: :string, format: :date, nullable: true, description: 'Null for the opening lot' },
              qty: { type: :string, description: 'Units of the lot still held' },
              unit_cost: { type: :string, nullable: true, description: 'Formatted cost per unit; null when unknown' },
              manual_cost: { type: :boolean, description: 'Whether the cost was set by the user' },
              trade_id: { type: :string, format: :uuid, nullable: true, description: 'The trade that acquired the lot; null for the opening lot' }
            }
          },
          HoldingCollection: {
            type: :object,
            required: %w[holdings pagination],
            properties: {
              holdings: {
                type: :array,
                items: { '$ref' => '#/components/schemas/Holding' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          Security: {
            type: :object,
            required: %w[id ticker kind offline created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              ticker: { type: :string },
              name: { type: :string, nullable: true },
              kind: { type: :string, enum: %w[standard cash] },
              country_code: { type: :string, nullable: true },
              exchange_mic: { type: :string, nullable: true },
              exchange_acronym: { type: :string, nullable: true },
              exchange_operating_mic: { type: :string, nullable: true },
              exchange_name: { type: :string, nullable: true },
              offline: { type: :boolean },
              offline_reason: { type: :string, nullable: true },
              website_url: { type: :string, nullable: true },
              logo_url: { type: :string, nullable: true },
              first_provider_price_on: { type: :string, format: :date, nullable: true },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          SecurityCollection: {
            type: :object,
            required: %w[securities pagination],
            properties: {
              securities: {
                type: :array,
                items: { '$ref' => '#/components/schemas/Security' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          SecurityPrice: {
            type: :object,
            required: %w[id date price price_amount currency provisional carried_forward security created_at updated_at],
            properties: {
              id: { type: :string, format: :uuid },
              date: { type: :string, format: :date },
              price: { type: :string, description: 'Formatted security price' },
              price_amount: { type: :string, description: 'Exact decimal security price' },
              currency: { type: :string },
              provisional: { type: :boolean },
              carried_forward: { type: :boolean, description: 'The price repeats an earlier one: no quote was available for this date. A non-provisional price stored before this field was added reads false even when it repeats an earlier one' },
              security: {
                type: :object,
                required: %w[id ticker],
                properties: {
                  id: { type: :string, format: :uuid },
                  ticker: { type: :string },
                  name: { type: :string, nullable: true },
                  exchange_operating_mic: { type: :string, nullable: true }
                }
              },
              created_at: { type: :string, format: :'date-time' },
              updated_at: { type: :string, format: :'date-time' }
            }
          },
          SecurityPriceCollection: {
            type: :object,
            required: %w[security_prices pagination],
            properties: {
              security_prices: {
                type: :array,
                items: { '$ref' => '#/components/schemas/SecurityPrice' }
              },
              pagination: { '$ref' => '#/components/schemas/Pagination' }
            }
          },
          SecurityPriceImportRequest: {
            type: :object,
            required: %w[security_id prices],
            properties: {
              security_id: { type: :string, format: :uuid, description: 'An offline security no provider has ever matched (no offline_reason or price_provider), traded in an account the caller can write to, or held in a linked one' },
              prices: {
                type: :array,
                minItems: 1,
                maxItems: 1000,
                description: 'Daily closes, all in one currency. A date already stored is replaced.',
                items: {
                  type: :object,
                  required: %w[date price currency],
                  properties: {
                    date: { type: :string, format: :date, description: 'Not after today in the family time zone' },
                    price: { type: :string, description: 'Positive decimal with at most 4 decimal places', example: '12.3400' },
                    currency: { type: :string, description: "ISO 4217 code; must match the security's existing prices, or the caller's trades in it" }
                  }
                }
              }
            }
          },
          SecurityPriceImportResult: {
            type: :object,
            required: %w[security_id currency created updated start_date end_date],
            properties: {
              security_id: { type: :string, format: :uuid },
              currency: { type: :string },
              created: { type: :integer },
              updated: { type: :integer },
              start_date: { type: :string, format: :date },
              end_date: { type: :string, format: :date }
            }
          },
          SecurityPriceImportError: {
            type: :object,
            required: %w[error errors],
            properties: {
              error: { type: :string },
              message: { type: :string },
              errors: {
                type: :array,
                items: {
                  type: :object,
                  required: %w[index message],
                  properties: {
                    index: { type: :integer, nullable: true, description: 'Position of the offending row in prices, or null for the request as a whole' },
                    message: { type: :string }
                  }
                }
              }
            }
          },
          Money: {
            type: :object,
            required: %w[amount currency formatted],
            properties: {
              amount: { type: :string, description: 'Numeric amount as string' },
              currency: { type: :string, description: 'ISO 4217 currency code' },
              formatted: { type: :string, description: 'Locale-formatted money string' }
            }
          },
          FinancialPeriod: {
            type: :object, required: %w[start_date end_date],
            properties: { start_date: { type: :string, format: :date }, end_date: { type: :string, format: :date } }
          },
          SpendingPoint: {
            type: :object, required: %w[date amount],
            properties: { date: { type: :string, format: :date }, amount: { type: :string, description: 'Cumulative decimal amount in family currency' } }
          },
          CashFlowSankey: {
            type: :object, required: %w[basis income spending net_savings nodes links],
            description: 'Refunds net within each category. Parent direct amounts exclude child totals before partitioning by direction. Graph income/spending may differ from gross monthly totals; net savings agrees. Decimal strings retain FX precision. Empty flow has empty nodes and links.',
            properties: {
              basis: { type: :string, enum: %w[net_by_category net_by_account], description: 'net_by_account (group_by=account) replaces the Cash Flow node with one account node per account, each balanced by Surplus or Deficit. Where an account in surplus paid one in deficit by confirmed transfer in the period, that amount is a link between the two account nodes instead' },
              income: { type: :string }, spending: { type: :string }, net_savings: { type: :string },
              invested: { type: :string, description: "Money moved into investment accounts, shown as its own node. Zero unless the family does not count investing as spending" },
              nodes: { type: :array, items: {
                type: :object, required: %w[id name kind value percentage category_id filter_value color],
                properties: {
                  id: { type: :string, description: 'Stable direction-prefixed category identifier or structural identifier' },
                  name: { type: :string }, kind: { type: :string, enum: %w[income expense cash_flow account surplus deficit invested] },
                  value: { type: :string, description: 'Nonnegative decimal in envelope currency' },
                  percentage: { type: :string, description: 'Percentage of parent, or side total for root categories; structural balancing nodes use central capacity' },
                  category_id: { type: :string, format: :uuid, nullable: true },
                  filter_value: { type: :string, nullable: true, description: 'Web transaction category filter; null means no category drill-down' },
                  color: { type: :string, nullable: true, description: 'User category color; structural colors belong to the client' }
                }
              } },
              links: { type: :array, items: {
                type: :object, required: %w[source target value percentage],
                properties: {
                  source: { type: :integer, minimum: 0, description: 'Zero-based nodes index' },
                  target: { type: :integer, minimum: 0, description: 'Zero-based nodes index' },
                  value: { type: :string, description: 'Positive decimal in envelope currency' }, percentage: { type: :string }
                }
              } }
            }
          },
          CashFlowGraph: {
            type: :object, required: %w[as_of time_zone currency period sankey],
            properties: {
              as_of: { type: :string, format: :date }, time_zone: { type: :string }, currency: { type: :string },
              period: { '$ref' => '#/components/schemas/FinancialPeriod' },
              sankey: { '$ref' => '#/components/schemas/CashFlowSankey' }
            }
          },
          SpendingVsNormalCategory: {
            type: :object, required: %w[id name color filter_value total normal change ratio],
            properties: {
              id: { type: :string, format: :uuid, nullable: true, description: 'Null for the synthetic Uncategorized category. A parent\'s own spending is listed among its subcategories with the parent\'s id' },
              name: { type: :string }, color: { type: :string, nullable: true },
              filter_value: { type: :string, description: 'Value for the transactions category filter' },
              total: { type: :string, description: 'Net spending in the period (expense minus refunds), at least zero' },
              normal: { type: :string, nullable: true, description: 'Finished period: net spending over the baseline period, scaled to the period length. Unfinished period (in_progress): average net spending over the same number of days from earlier month starts. Null without enough history' },
              change: { type: :string, nullable: true, description: 'total minus normal' },
              ratio: { type: :string, nullable: true, description: 'Fractional change against normal (0.5 = 50% more). Null without a positive normal' },
              direct: { type: :boolean, description: 'Present on subcategories only: true for the parent\'s own spending, booked on the parent rather than a subcategory' },
              subcategories: { type: :array, items: { '$ref' => '#/components/schemas/SpendingVsNormalCategory' }, description: 'Present on parent categories only; adds up to the parent total' }
            }
          },
          SpendingVsNormal: {
            type: :object, required: %w[currency period in_progress baseline_period comparable total normal_total categories],
            properties: {
              currency: { type: :string },
              period: { '$ref' => '#/components/schemas/FinancialPeriod' },
              in_progress: { type: :boolean, description: 'The period has not ended: it is cut to today, and normal is the average of the same number of days from each of up to 12 earlier month starts' },
              baseline_period: {
                type: :object, nullable: true, required: %w[start_date end_date],
                properties: { start_date: { type: :string, format: :date }, end_date: { type: :string, format: :date } },
                description: 'Up to a year before the period, from the first counted transaction. Null with under 28 days of history'
              },
              comparable: { type: :boolean },
              total: { type: :string }, normal_total: { type: :string, nullable: true },
              categories: { type: :array, items: { '$ref' => '#/components/schemas/SpendingVsNormalCategory' }, description: 'Parent categories, largest total first' }
            }
          },
          CashFlow: {
            type: :object,
            required: %w[month as_of time_zone currency period income spending net_savings savings_rate spending_comparison],
            properties: {
              month: { type: :string, format: :date }, as_of: { type: :string, format: :date },
              time_zone: { type: :string }, currency: { type: :string },
              period: { '$ref' => '#/components/schemas/FinancialPeriod' },
              income: { type: :string }, spending: { type: :string }, net_savings: { type: :string },
              sankey: { '$ref' => '#/components/schemas/CashFlowSankey' },
              savings_rate: { type: :string, nullable: true, description: 'Percentage points; null when income is nonpositive. May be negative.' },
              spending_comparison: {
                type: :object,
                required: %w[previous_period current_total comparison_total comparison_end_date delta current previous],
                properties: {
                  previous_period: { '$ref' => '#/components/schemas/FinancialPeriod' },
                  current_total: { type: :string }, comparison_total: { type: :string }, delta: { type: :string },
                  comparison_end_date: { type: :string, format: :date },
                  current: { type: :array, items: { '$ref' => '#/components/schemas/SpendingPoint' } },
                  previous: { type: :array, items: { '$ref' => '#/components/schemas/SpendingPoint' } }
                }
              }
            }
          },
          BalanceSheet: {
            type: :object,
            required: %w[currency net_worth assets liabilities],
            properties: {
              currency: { type: :string, description: 'Family primary currency' },
              net_worth: { '$ref' => '#/components/schemas/Money' },
              assets: { '$ref' => '#/components/schemas/Money' },
              liabilities: { '$ref' => '#/components/schemas/Money' }
            }
          },
          SuccessMessage: {
            type: :object,
            required: %w[message],
            properties: {
              message: { type: :string }
            }
          },
          ResetInitiatedResponse: {
            type: :object,
            required: %w[message status job_id family_id status_url],
            properties: {
              message: { type: :string },
              status: { type: :string, enum: %w[queued] },
              job_id: {
                type: :string,
                description: 'Informational Active Job identifier returned by the queue adapter; reset status is family-scoped, not job-scoped.'
              },
              family_id: { type: :string, format: :uuid, description: 'UUID of the family being reset.' },
              status_url: { type: :string }
            }
          },
          ResetStatusResponse: {
            type: :object,
            required: %w[status family_id reset_complete counts],
            properties: {
              status: {
                type: :string,
                enum: %w[complete data_remaining],
                description: 'Counts-based family reset status at response time.'
              },
              family_id: { type: :string, format: :uuid, description: 'UUID of the family whose reset target counts were checked.' },
              reset_complete: {
                type: :boolean,
                description: 'True when all reset target counts are zero at response time. This is a family data snapshot, not a durable per-job completion record.'
              },
              counts: {
                type: :object,
                required: reset_count_keys,
                additionalProperties: { type: :integer, minimum: 0 },
                properties: reset_count_keys.index_with { { type: :integer, minimum: 0 } }
              }
            }
          }
        }
      }
    }
  }

  config.openapi_specs["openapi.yaml"][:components][:schemas].merge!(
    JSON.parse(Rails.root.join("docs/api/financekit/schemas.json").read)
  )

  config.openapi_format = :yaml
end
