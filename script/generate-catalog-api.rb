#!/usr/bin/env ruby
# frozen_string_literal: true

# Generates the offering data, page stubs and API stubs that Jekyll then builds.
#
# This is the ONE place that knows where the catalog lives. Nothing it writes is
# committed (see .gitignore) -- catalog-source/ is the source of truth and
# everything else is derived on every build.
#
# Usage:
#   script/generate-catalog-api.rb                 # internal build: everything
#   script/generate-catalog-api.rb --public-only   # public build: see below
#   script/generate-catalog-api.rb --template      # stubs, no source needed
#
# --public-only drops every offering whose visibility is not `public` AND strips
# the field keys marked `internal: true` in _config.yml. It strips rather than
# hides them because the JSON API is published from the same _site as the HTML:
# a field left in the data is public whether or not a template prints it.
#
# --template exists so a fork or a docs-only change can build green with no
# catalog source present.

require "fileutils"
require "json"
require "pathname"
require "set"
require "yaml"

ROOT = Pathname(__dir__).parent.freeze

SOURCE_ITEMS = (ROOT/"catalog-source/items").freeze
DATA_DIR     = (ROOT/"_data/catalog").freeze
API_DIR      = (ROOT/"api/catalog").freeze
PAGE_DIR     = (ROOT/"catalog").freeze

PUBLIC_ONLY   = ARGV.include?("--public-only")
USE_TEMPLATES = ARGV.include?("--template")

# Scalars every offering must carry.
REQUIRED_KEYS = %w[name title summary].freeze

# Lists every offering must carry, non-empty. `exclusions` is required on
# purpose: most scope disputes are about what someone assumed was included, and
# an offering that has not stated its limits is not ready to quote from.
REQUIRED_LISTS = %w[deliverables exclusions].freeze

# Keys under `fields:` that must be present and must match a list in _config.yml.
ENUM_FIELDS = {
  "status"           => "statuses",
  "visibility"       => "visibilities",
  "engagement_model" => "engagement_models",
}.freeze

LIST_KEYS = %w[deliverables exclusions prerequisites related tags].freeze

TEMPLATE_ITEMS = [
  {
    "name"         => "example-offering",
    "title"        => "Example Offering",
    "summary"      => "Template placeholder used when building without catalog source.",
    "fields"       => {
      "status" => "draft", "visibility" => "internal", "engagement_model" => "fixed-fee"
    },
    "deliverables" => ["Placeholder deliverable"],
    "exclusions"   => ["Placeholder exclusion"],
  },
].freeze

class GenerationError < StandardError; end

def config
  @config ||= YAML.load_file(ROOT/"_config.yml", aliases: true).fetch("catalog")
end

def allowed(list_key)
  (config[list_key] || {}).keys
end

# Field keys that must not survive a public build.
def internal_field_keys
  @internal_field_keys ||= (config["fields"] || []).select { |f| f["internal"] }.map { |f| f.fetch("key") }
end

# Jekyll exposes _data/catalog/<slug>.json as site.data.catalog["<slug>"], so the
# slug must be a safe filename AND a safe Liquid hash key.
def slugify(name)
  slug = name.to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
  raise GenerationError, "cannot derive a slug from name #{name.inspect}" if slug.empty?

  slug
end

def load_items
  return TEMPLATE_ITEMS.map(&:dup) if USE_TEMPLATES

  raise GenerationError, "missing catalog source directory: #{SOURCE_ITEMS}" unless SOURCE_ITEMS.directory?

  files = Pathname.glob(SOURCE_ITEMS/"*.{yml,yaml}").sort
  raise GenerationError, "no offerings found in #{SOURCE_ITEMS}" if files.empty?

  files.map do |file|
    item = YAML.load_file(file, aliases: true)
    raise GenerationError, "#{file}: expected a YAML mapping" unless item.is_a?(Hash)

    validate_item! item, file
    item
  end
end

def validate_item!(item, file)
  where = file.basename

  REQUIRED_KEYS.each do |key|
    value = item[key]
    raise GenerationError, "#{where}: missing required key #{key.inspect}" if value.nil? || value.to_s.strip.empty?
  end

  REQUIRED_LISTS.each do |key|
    value = item[key]
    unless value.is_a?(Array) && value.any? { |v| !v.to_s.strip.empty? }
      raise GenerationError,
            "#{where}: #{key.inspect} must be a non-empty list. " \
            "An offering with no stated #{key} is not ready to quote from."
    end
  end

  fields = item["fields"]
  raise GenerationError, "#{where}: `fields` must be a mapping" unless fields.is_a?(Hash)

  ENUM_FIELDS.each do |field_key, config_key|
    value = fields[field_key]
    permitted = allowed(config_key)

    if value.nil? || value.to_s.strip.empty?
      raise GenerationError,
            "#{where}: fields.#{field_key} is required; one of #{permitted.join(', ')}"
    end

    next if permitted.empty? || permitted.include?(value.to_s)

    raise GenerationError,
          "#{where}: fields.#{field_key} #{value.inspect} is not one of " \
          "#{permitted.join(', ')} (see `catalog.#{config_key}` in _config.yml)"
  end
end

def build_records(items)
  seen = {}

  records = items.filter_map do |item|
    slug = slugify(item.fetch("name"))

    if (previous = seen[slug])
      raise GenerationError, "duplicate slug #{slug.inspect} from #{previous.inspect} and #{item['name'].inspect}"
    end
    seen[slug] = item.fetch("name")

    fields = (item["fields"] || {}).dup

    # Drop the whole offering before anything else touches it.
    next nil if PUBLIC_ONLY && fields["visibility"].to_s != "public"

    fields.reject! { |key, _| internal_field_keys.include?(key) } if PUBLIC_ONLY

    record = {
      "slug"    => slug,
      "name"    => item.fetch("name"),
      "title"   => item.fetch("title"),
      "summary" => item.fetch("summary").to_s.strip,
      "fields"  => fields,
    }
    record["problem"] = item["problem"].to_s.strip if item["problem"]
    LIST_KEYS.each { |key| record[key] = item[key] || [] }
    record["links"] = item["links"] || []
    record["generated_date"] = Time.now.utc.strftime("%F")
    record
  end

  if records.empty?
    raise GenerationError,
          "no offerings left to publish" + (PUBLIC_ONLY ? " (every offering is internal)" : "")
  end

  resolve_cross_references! records
  records
end

# `prerequisites` and `related` name other offerings by slug.
#
# In a full build an unknown slug is a source error and stops the build. In a
# public build, a reference to an internal offering is EXPECTED and is pruned:
# left alone it would print that offering's slug on a public page and ship it in
# the public API, which leaks the name of something meant to stay internal.
def resolve_cross_references!(records)
  published = records.map { |r| r.fetch("slug") }.to_set

  records.each do |record|
    %w[prerequisites related].each do |key|
      refs = record[key] || []

      unless PUBLIC_ONLY
        unknown = refs.reject { |ref| published.include?(ref.to_s) }
        unless unknown.empty?
          raise GenerationError,
                "#{record.fetch('slug')}: #{key} references unknown " \
                "#{unknown.length == 1 ? 'offering' : 'offerings'} " \
                "#{unknown.map(&:inspect).join(', ')}"
        end
        next
      end

      record[key] = refs.select { |ref| published.include?(ref.to_s) }
    end
  end
end

def write_data(records)
  FileUtils.rm_rf DATA_DIR
  FileUtils.mkdir_p DATA_DIR
  records.each { |r| (DATA_DIR/"#{r.fetch('slug')}.json").write("#{JSON.pretty_generate(r)}\n") }
end

# Page and API stubs carry only front matter; the layouts do the rendering.
# This is why two layouts can produce an unbounded number of pages.
def write_stubs(records)
  [PAGE_DIR, API_DIR].each do |dir|
    FileUtils.rm_rf dir
    FileUtils.mkdir_p dir
  end

  records.each do |record|
    slug = record.fetch("slug")

    (PAGE_DIR/"#{slug}.html").write(<<~FRONTMATTER)
      ---
      layout: catalog_item
      slug: #{slug}
      title: #{record.fetch('title').to_json}
      permalink: /catalog/#{slug}/
      ---
    FRONTMATTER

    (API_DIR/"#{slug}.json").write(<<~FRONTMATTER)
      ---
      layout: catalog_item_json
      slug: #{slug}
      permalink: /api/catalog/#{slug}.json
      ---
    FRONTMATTER
  end
end

begin
  records = build_records(load_items)
  write_data records
  write_stubs records

  mode = if USE_TEMPLATES then " (template mode)"
         elsif PUBLIC_ONLY then " (public build: internal offerings and fields stripped)"
         else " (internal build)"
         end
  puts "Generated #{records.count} #{records.count == 1 ? 'offering' : 'offerings'}#{mode}."
rescue GenerationError => e
  abort "catalog generation failed: #{e.message}"
rescue JSON::ParserError, Psych::SyntaxError => e
  abort "catalog generation failed: could not parse source: #{e.message}"
end
