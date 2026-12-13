# Shared steps for importing a public trade listing into reference_bottles.
#
# A subclass says where its rows come from (#fetch) and what each becomes
# (#build: a hash of attributes, or a reason it is left out). The whole list
# is read before anything is written, so a network failure changes nothing.
# Rows are upserted on (source, source_ref) in batches; a row that has left
# the source is kept. Running it again changes only what the source changed.
module Bottles
  module Reference
    class Importer
      BATCH = 500
      COMPARED = %w[name raw_name producer category style age proof size_ml].freeze

      Result = Struct.new(:source, :read, :created, :updated, :unchanged, :skipped, keyword_init: true) do
        def kept = created + updated + unchanged

        def to_s
          left_out = skipped.sort_by { |_, n| -n }.map { |why, n| "#{n} #{why}" }.join(", ").presence || "none"
          "#{read} rows read, #{created} created, #{updated} updated, #{unchanged} unchanged, " \
            "#{skipped.values.sum} left out (#{left_out})"
        end
      end

      def self.call(...) = new(...).call

      def initialize(client: Socrata.new)
        @client = client
      end

      def call
        Rails.logger.info "Reference bottle import (#{source}) started"
        rows = fetch
        skipped = Hash.new(0)
        built = {}
        rows.each do |row|
          attrs = build(row)
          next skipped[attrs] += 1 if attrs.is_a?(String)

          skipped["listed twice"] += 1 if built.key?(attrs[:source_ref])
          built[attrs[:source_ref]] = attrs
        end
        result = write(built.values, read: rows.size, skipped: skipped)
        Rails.logger.info "Reference bottle import (#{source}) finished: #{result}"
        result
      rescue Socrata::Error, ActiveRecord::ActiveRecordError => e
        Rails.logger.error "Reference bottle import (#{source}) failed: #{e.class}: #{e.message}"
        raise
      end

      private

      attr_reader :client

      def write(rows, read:, skipped:)
        existing = ReferenceBottle.where(source: source).pluck(:source_ref, *COMPARED)
                                  .to_h { |ref, *values| [ ref, COMPARED.zip(values).to_h ] }
        result = Result.new(source: source, read: read, created: 0, updated: 0, unchanged: 0, skipped: skipped)
        changed = rows.filter_map do |attrs|
          row = complete(attrs)
          before = existing[row[:source_ref]]
          if before.nil? then result.created += 1
          elsif COMPARED.any? { |column| before[column] != row[column.to_sym] } then result.updated += 1
          else
            result.unchanged += 1
            next
          end
          row
        end

        now = Time.current
        changed.each_slice(BATCH) do |batch|
          ReferenceBottle.transaction do
            ReferenceBottle.upsert_all(batch.map { |row| row.merge(created_at: now, updated_at: now) },
                                       unique_by: %i[source source_ref], update_only: COMPARED + %w[name_key],
                                       record_timestamps: false)
            # upsert_all leaves updated_at alone on a conflict with update_only.
            ReferenceBottle.where(source: source, source_ref: batch.map { |row| row[:source_ref] }).update_all(updated_at: now)
          end
        end
        result
      end

      # Every column the upsert writes, in one shape (upsert_all needs the
      # same keys on every row).
      def complete(attrs)
        name = attrs.fetch(:name)
        { source: source, source_ref: attrs.fetch(:source_ref), name: name, raw_name: attrs.fetch(:raw_name),
          name_key: NameKey.key(name), producer: attrs[:producer].presence, category: attrs[:category].presence,
          style: attrs[:style], age: attrs[:age], proof: attrs[:proof]&.to_d&.round(1), size_ml: attrs[:size_ml] }
      end
    end
  end
end
