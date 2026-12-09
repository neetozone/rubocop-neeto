# frozen_string_literal: true

RSpec.describe RuboCop::Cop::Neeto::UnscopedOrganizationQuery, :config do
  let(:schema_file) { File.expand_path("../../../../fixtures/db/schema.rb", __FILE__) }
  let(:extra_config) { {} }
  let(:cop_config) { { "Enabled" => true, "SchemaFile" => schema_file }.merge(extra_config) }

  def message(model, association)
    format(described_class::MSG, model:, association:)
  end

  it "registers an offense for where on a model with an organization_id column" do
    expect_offense(<<~RUBY, msg: message("Invoice", "invoices"))
      invoices = Invoice.where(identifier: ids)
                 ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
    RUBY
  end

  it "registers an offense for find, find_by and dynamic finders" do
    expect_offense(<<~RUBY, msg: message("Invoice", "invoices"))
      Invoice.find(params[:id])
      ^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
      Invoice.find_by!(identifier: identifier)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
      Invoice.find_by_identifier!(identifier)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
      Invoice.update_all(status: :void)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
    RUBY
  end

  it "registers one offense on the query at the end of a chain" do
    expect_offense(<<~RUBY, msg: message("Approval", "approvals"))
      Approval.includes(approval_includes).find(params[:id])
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
    RUBY
  end

  it "registers an offense for a table referencing organization with t.references" do
    expect_offense(<<~RUBY, msg: message("Invoice", "invoices"))
      ::Invoice.where(identifier: ids).destroy_all
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
    RUBY
  end

  it "maps namespaced models to their prefixed table" do
    expect_offense(<<~RUBY, msg: message("NeetoPaymentsEngine::Payment", "payments"))
      NeetoPaymentsEngine::Payment.find_by(id: id)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
    RUBY
  end

  it "does not register an offense for queries through the organization" do
    expect_no_offenses(<<~RUBY)
      @organization.invoices.where(identifier: ids)
      organization.invoices.find(params[:id])
      current_user.approvals.includes(:project).find(params[:id])
    RUBY
  end

  it "does not register an offense for a query that filters by organization" do
    expect_no_offenses(<<~RUBY)
      Invoice.where(organization_id: @organization.id, identifier: ids)
      Approval.joins(:project).exists?(id: id, organization: organization)
    RUBY
  end

  it "registers an offense when the organization filter selects or changes other workspaces" do
    expect_offense(<<~RUBY, msg: message("Invoice", "invoices"))
      Invoice.where.not(organization_id: organization.id).find(params[:id])
      ^^^^^^^^^^^^^ %{msg}
      Invoice.update_all(organization_id: target_id)
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
    RUBY
  end

  it "registers an offense when a later call drops the organization filter" do
    expect_offense(<<~RUBY, msg: message("Invoice", "invoices"))
      Invoice.where(organization_id: organization.id).unscope(where: :organization_id).find(params[:id])
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
      Invoice.where(organization_id: organization.id).unscope(:where).first
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
      Invoice.where(organization_id: organization.id).except(:where).first
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
      Invoice.where(organization_id: organization.id).only(:order).first
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
      Invoice.where(organization_id: organization.id).unscoped.first
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
    RUBY
  end

  it "does not register an offense when a later call keeps the organization filter" do
    expect_no_offenses(<<~RUBY)
      Invoice.where(organization_id: organization.id).unscope(:order).find(id)
      Invoice.where(organization_id: organization.id).unscope(where: :status).find(id)
      Invoice.where(organization_id: organization.id).except(:order).first
      Invoice.where(organization_id: organization.id).only(:where).first
    RUBY
  end

  it "does not register an offense for deletions that filter by organization" do
    expect_no_offenses(<<~RUBY)
      Invoice.delete_by(organization_id: organization.id, id: ids)
      Invoice.destroy_by(organization: organization, id: ids)
    RUBY
  end

  it "registers an offense for records loaded through a builder chain" do
    expect_offense(<<~RUBY, msg: message("Invoice", "invoices"))
      Invoice.order(:id).to_a
      ^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
      Invoice.select(:identifier).each { |invoice| invoice }
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
    RUBY
  end

  it "registers an offense for a query passed to or" do
    expect_offense(<<~RUBY, msg: message("Invoice", "invoices"))
      @organization.invoices.or(Invoice.where(identifier: ids))
                                ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
    RUBY
  end

  it "does not register an offense for a subquery that narrows a scoped relation" do
    expect_no_offenses(<<~RUBY)
      @organization.approvals.where(project_id: Invoice.where(status: :paid).select(:project_id))
      @organization.approvals.merge(Invoice.where(status: :paid))
    RUBY
  end

  it "registers an offense for a subquery of an unscoped relation" do
    expect_offense(<<~RUBY, msg: message("Invoice", "invoices"))
      Project.where(id: Invoice.where(identifier: ids).select(:project_id))
                        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ %{msg}
    RUBY
  end

  it "does not register an offense for models without an organization_id column" do
    expect_no_offenses(<<~RUBY)
      Organization.find_by!(subdomain: subdomain)
      User.where(email: email)
      Project.find(params[:id])
    RUBY
  end

  it "does not register an offense for a chain without a query" do
    expect_no_offenses(<<~RUBY)
      Invoice.new(identifier: identifier)
      Invoice.includes(:client)
      Invoice.statuses
    RUBY
  end

  it "does not register an offense when the schema file is missing" do
    cop_config["SchemaFile"] = "missing/schema.rb"
    expect_no_offenses(<<~RUBY)
      Invoice.where(identifier: ids)
    RUBY
  end

  context "with TableNames" do
    let(:extra_config) { { "TableNames" => { "Bill" => "legacy_bills", "Invoice" => "organizations" } } }

    it "uses the configured table" do
      expect_offense(<<~RUBY, msg: message("Bill", "bills"))
        Bill.where(id: ids)
        ^^^^^^^^^^^^^^^^^^^ %{msg}
        Invoice.where(id: ids)
      RUBY
    end
  end

  context "with FlaggedModels and IgnoredModels" do
    let(:extra_config) { { "FlaggedModels" => ["User"], "IgnoredModels" => ["Invoice"] } }

    it "always flags and never flags the listed models" do
      expect_offense(<<~RUBY, msg: message("User", "users"))
        User.find(params[:id])
        ^^^^^^^^^^^^^^^^^^^^^^ %{msg}
        Invoice.find(params[:id])
      RUBY
    end
  end
end
