# frozen_string_literal: true

ActiveRecord::Schema[7.1].define(version: 2026_12_01_000000) do
  create_table "approvals", id: :uuid, force: :cascade do |t|
    t.uuid "project_id", null: false
    t.uuid "organization_id", null: false
  end

  create_table "invoices", id: :uuid, force: :cascade do |t|
    t.string "identifier", null: false
    t.references "organization", type: :uuid, null: false
  end

  create_table "neeto_payments_engine_payments", id: :uuid, force: :cascade do |t|
    t.uuid "organization_id"
  end

  create_table "organizations", id: :uuid, force: :cascade do |t|
    t.string "subdomain", null: false
  end

  create_table "users", id: :uuid, force: :cascade do |t|
    t.string "email", null: false
    t.uuid "organization_role_id"
  end

  create_table "legacy_bills", id: :uuid, force: :cascade do |t|
    t.uuid "organization_id", null: false
  end
end
