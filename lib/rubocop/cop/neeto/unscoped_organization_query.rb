# frozen_string_literal: true

require "active_support/core_ext/string/inflections"

module RuboCop
  module Cop
    module Neeto
      # Records of a table with an `organization_id` column belong to one
      # workspace. Querying them straight off the model class reaches the
      # records of every workspace, so a lookup by an id or identifier from the
      # request can read or change another workspace's data. Query them through
      # the organization instead.
      #
      # The cop reads the tables that have an `organization_id` column from
      # `SchemaFile` and does nothing when the file is missing. A model maps to
      # its table with Rails' default inflection; set `TableNames` for models
      # with a custom table name. `FlaggedModels` are always checked and
      # `IgnoredModels` never are.
      #
      # When an unscoped lookup is intended, for example a public link found by
      # its access token, disable the cop on that line and give the reason.
      #
      # @example UnscopedOrganizationQuery: true (default)
      #   # bad
      #   Invoice.where(identifier: params[:ids])
      #
      #   # bad
      #   Invoice.find_by_identifier!(identifier)
      #
      #   # bad
      #   Approval.includes(:project).find(params[:id])
      #
      #   # good
      #   @organization.invoices.where(identifier: params[:ids])
      #
      #   # good
      #   current_user.approvals.includes(:project).find(params[:id])
      #
      #   # good
      #   Invoice.find_by!(access_token: params[:token]) # rubocop:disable Neeto/UnscopedOrganizationQuery -- public link
      #
      class UnscopedOrganizationQuery < Base
        MSG = "`%<model>s` belongs to an organization. Query it through the organization " \
              "(`@organization.%<association>s`), or add " \
              "`# rubocop:disable Neeto/UnscopedOrganizationQuery -- <reason>` when an unscoped query is intended."

        QUERY_METHODS = %i[
          where find find_by find_by! find_sole_by find_each find_in_batches in_batches all
          pluck pick ids exists? count sum first first! last last! take take! sole
          update_all delete_all destroy_all delete_by destroy_by
          find_or_create_by find_or_create_by! find_or_initialize_by
          to_a load records each map size any? none? empty? maximum minimum average calculate
        ].to_set.freeze

        CHAIN_METHODS = %i[
          includes joins left_joins left_outer_joins preload eager_load references order reorder
          select distinct limit offset group having unscoped readonly lock with
        ].to_set.freeze

        # A query passed to one of these narrows the relation it is called on,
        # so it is as scoped as that relation. `or` widens it, so it is not here.
        SUBQUERY_METHODS = %i[where merge and not rewhere excluding without].to_set.freeze

        # Calls whose `organization_id:` argument keeps only one workspace's rows.
        FILTER_METHODS = %i[
          where rewhere find_by find_by! find_sole_by exists? sole delete_by destroy_by
          find_or_create_by find_or_create_by! find_or_initialize_by
        ].to_set.freeze

        ORGANIZATION_KEYS = %i[organization_id organization].to_set.freeze

        DYNAMIC_FINDER = /\Afind_(?:all_)?by_\w+!?\z/
        TABLE = /^\s*create_table "([^"]+)"(.*?)^\s*end$/m
        ORGANIZATION_COLUMN = /^\s*t\.(?:\w+ "organization_id"|references "organization"|belongs_to "organization")/

        def self.schema_cache
          @_schema_cache ||= {}
        end

        def on_send(node)
          return unless node.receiver&.const_type?

          model = node.receiver.const_name
          return unless organization_scoped?(model)

          query = query_in_chain(node)
          return if query.nil? || filters_by_organization?(node) || subquery?(node)

          association = model.demodulize.underscore.pluralize
          add_offense(query, message: format(MSG, model:, association:))
        end

        private

          def query_method?(name)
            QUERY_METHODS.include?(name) || DYNAMIC_FINDER.match?(name)
          end

          # The first query in the chain that starts on the model, such as
          # `.find` in `Approval.includes(:project).find(id)`.
          def query_in_chain(node)
            chain(node).each do |call|
              return call if query_method?(call.method_name)
              return unless CHAIN_METHODS.include?(call.method_name)
            end
            nil
          end

          # The calls chained on `node`, `node` included.
          def chain(node)
            calls = [node]
            calls << calls.last.parent while chained?(calls.last)
            calls
          end

          def chained?(call)
            parent = call.parent
            parent&.send_type? && parent.receiver.equal?(call)
          end

          # `TimeEntry.where(organization_id: id)` is already scoped, unless a
          # later call such as `unscope` drops the filter.
          def filters_by_organization?(node)
            chain(node).reverse_each do |call|
              return false if drops_organization_filter?(call)
              return true if FILTER_METHODS.include?(call.method_name) && organization_filter?(call)
            end
            false
          end

          # `unscoped`, `unscope(:where)`, `unscope(where: :organization_id)`,
          # `except(:where)` and an `only` without `:where`.
          def drops_organization_filter?(call)
            parts = call.arguments.flat_map { |argument| argument.hash_type? ? [] : symbols(argument) }
            case call.method_name
            when :unscoped then true
            when :unscope then parts.include?(:where) || unscoped_where_columns(call).intersect?(ORGANIZATION_KEYS.to_a)
            when :except then parts.include?(:where)
            when :only then !parts.include?(:where)
            else false
            end
          end

          # The columns in `unscope(where: ...)`.
          def unscoped_where_columns(call)
            call.arguments.select(&:hash_type?).flat_map(&:pairs)
              .select { |pair| pair.key.sym_type? && pair.key.value == :where }
              .flat_map { |pair| symbols(pair.value) }
          end

          def symbols(node)
            node.each_node(:sym).map(&:value)
          end

          def organization_filter?(call)
            call.arguments.any? do |argument|
              argument.hash_type? && argument.keys.any? { |key| key.sym_type? && ORGANIZATION_KEYS.include?(key.value) }
            end
          end

          # `@organization.time_entries.where(user_id: User.where(active: true))`
          def subquery?(node)
            outer = chain(node).last.parent
            outer = outer.parent while outer&.pair_type? || outer&.hash_type?
            return false unless outer&.send_type? && SUBQUERY_METHODS.include?(outer.method_name)

            root = outer
            root = root.receiver while root.respond_to?(:receiver) && root.receiver
            !root.const_type?
          end

          def organization_scoped?(model)
            return false if Array(cop_config["IgnoredModels"]).include?(model)
            return true if Array(cop_config["FlaggedModels"]).include?(model)

            table_names_for(model).any? { |table| organization_tables.include?(table) }
          end

          # A namespaced model uses its module's table name prefix when the
          # module sets one (`NeetoPaymentsEngine::Payment` and
          # `neeto_payments_engine_payments`), and no prefix otherwise.
          def table_names_for(model)
            custom = cop_config["TableNames"] || {}
            return [custom[model]] if custom.key?(model)

            [model.underscore.tr("/", "_").pluralize, model.demodulize.underscore.pluralize].uniq
          end

          def organization_tables
            path = File.expand_path(cop_config.fetch("SchemaFile", "db/schema.rb"), config.base_dir_for_path_parameters)
            return Set.new unless File.file?(path)

            self.class.schema_cache[[path, File.mtime(path)]] ||=
              File.read(path, encoding: Encoding::UTF_8)
                .scan(TABLE).filter_map { |table, body| table if ORGANIZATION_COLUMN.match?(body) }.to_set
          end
      end
    end
  end
end
